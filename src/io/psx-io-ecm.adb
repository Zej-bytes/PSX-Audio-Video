with Ada.Directories;
with Ada.Streams;
with Ada.Unchecked_Deallocation;
with PSX.IO.Diag;

package body PSX.IO.ECM is

   package SIO renames Ada.Streams.Stream_IO;
   use type Ada.Streams.Stream_Element_Offset;

   type Stream_Buf_Access is access Ada.Streams.Stream_Element_Array;
   procedure Dealloc_Stream_Buf is new Ada.Unchecked_Deallocation
     (Ada.Streams.Stream_Element_Array, Stream_Buf_Access);

   procedure Free_Buf (Ptr : in out Stream_Buf_Access) is
   begin
      if Ptr /= null then
         Dealloc_Stream_Buf (Ptr);
      end if;
   end Free_Buf;

   Sync_Bytes : constant Byte_Array (0 .. 11) :=
     (16#00#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#,
      16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#00#);

   function Is_ECM_Header (Data : Byte_Array) return Boolean is
   begin
      return Data'Length >= 4
        and then Data (Data'First) = Character'Pos ('E')
        and then Data (Data'First + 1) = Character'Pos ('C')
        and then Data (Data'First + 2) = Character'Pos ('M')
        and then Data (Data'First + 3) = 0;
   end Is_ECM_Header;

   function Out_Unit_Size (Kind : U8) return U64 is
   begin
      case Kind is
         when 0      => return 1;
         when 1      => return 2352;
         when 2 | 3  => return 2336;
         when others => return 1;
      end case;
   end Out_Unit_Size;

   function In_Unit_Size (Kind : U8) return U64 is
   begin
      case Kind is
         when 0      => return 1;
         when 1      => return 2051; -- 3B MSF + 2048B Mode 1 data
         when 2      => return 2052; -- 4B XA subheader + 2048B Mode 2 Form 1 data
         when 3      => return 2328; -- 4B XA subheader + 2324B Mode 2 Form 2 data
         when others => return 1;
      end case;
   end In_Unit_Size;

   procedure Open
     (R      : in out ECM_Reader;
      Path   : String;
      Status : out Status_Code)
   is
      File_Size : U64;
      --  Heap-allocated 1 MB sequential scanner buffer (avoids 1 MB stack frame on worker tasks)
      Buf_Size  : constant Natural := 1024 * 1024;
      Buf       : Stream_Buf_Access := null;
      Buf_Start : U64 := 0;
      Buf_Len   : Natural := 0;
      Cur_In    : U64 := 0;
      Cur_Out   : U64 := 0;

      procedure Ensure_Available (Need : Natural; Ok_Read : out Boolean) is
         Last : Ada.Streams.Stream_Element_Offset;
      begin
         if Cur_In >= Buf_Start
           and then Cur_In - Buf_Start + U64 (Need) <= U64 (Buf_Len)
         then
            Ok_Read := True;
            return;
         end if;
         if Cur_In >= File_Size then
            Ok_Read := False;
            return;
         end if;
         SIO.Set_Index (R.File, SIO.Positive_Count (Cur_In + 1));
         SIO.Read (R.File, Buf.all, Last);
         Buf_Start := Cur_In;
         Buf_Len   := Natural (Last);
         Ok_Read   := Buf_Len >= Need;
      end Ensure_Available;

      function Next_Byte (Valid : out Boolean) return U8 is
         Ok_R : Boolean;
         Idx  : Ada.Streams.Stream_Element_Offset;
      begin
         Ensure_Available (1, Ok_R);
         if not Ok_R then
            Valid := False;
            return 0;
         end if;
         Idx    := Ada.Streams.Stream_Element_Offset (Cur_In - Buf_Start + 1);
         Cur_In := Cur_In + 1;
         Valid  := True;
         return U8 (Buf (Idx));
      end Next_Byte;

      H0, H1, H2, H3 : U8;
      Ok_B           : Boolean;
   begin
      Close (R);

      if not Ada.Directories.Exists (Path) then
         Status := IO_Error;
         return;
      end if;

      File_Size := U64 (Ada.Directories.Size (Path));
      if File_Size < 8 then
         Status := Invalid_Header;
         return;
      end if;

      Buf := new Ada.Streams.Stream_Element_Array (1 .. Ada.Streams.Stream_Element_Offset (Buf_Size));
      SIO.Open (R.File, SIO.In_File, Path, Form => "shared=yes");
      R.Opened := True;
      R.Runs.Clear;
      R.Runs.Reserve_Capacity (65536);

      H0 := Next_Byte (Ok_B);
      if not Ok_B then Free_Buf (Buf); Close (R); Status := Invalid_Header; return; end if;
      H1 := Next_Byte (Ok_B);
      if not Ok_B then Free_Buf (Buf); Close (R); Status := Invalid_Header; return; end if;
      H2 := Next_Byte (Ok_B);
      if not Ok_B then Free_Buf (Buf); Close (R); Status := Invalid_Header; return; end if;
      H3 := Next_Byte (Ok_B);
      if not Ok_B
        or else H0 /= Character'Pos ('E')
        or else H1 /= Character'Pos ('C')
        or else H2 /= Character'Pos ('M')
        or else H3 /= 0
      then
         Free_Buf (Buf);
         Close (R);
         Status := Invalid_Header;
         return;
      end if;

      declare
         Max_ECM_Runs : constant := 2_000_000;
         Saw_End      : Boolean := False;
      begin
         loop
            declare
               C       : U8;
               Kind    : U8;
               Num     : U32;
               Bits    : Natural := 5;
               Cont_N  : Natural := 0;
               Count   : U64;
               Pay_In  : U64;
               Pay_Out : U64;
            begin
               C := Next_Byte (Ok_B);
               exit when not Ok_B;

               Kind := C and 16#03#;
               Num  := U32 (Shift_Right (C, 2) and 16#1F#);
               while (C and 16#80#) /= 0 loop
                  Cont_N := Cont_N + 1;
                  if Cont_N > 5 then
                     Free_Buf (Buf);
                     Close (R);
                     Status := Invalid_Format;
                     return;
                  end if;
                  C := Next_Byte (Ok_B);
                  exit when not Ok_B;
                  if Bits < 32 then
                     if Bits = 26 and then (C and 16#40#) /= 0 then
                        Free_Buf (Buf);
                        Close (R);
                        Status := Invalid_Format;
                        return;
                     end if;
                     Num := Num or Shift_Left (U32 (C and 16#7F#), Bits);
                  end if;
                  Bits := Bits + 7;
               end loop;
               exit when not Ok_B;

               --  0xFFFFFFFF marks end-of-ECM (followed by 4-byte EDC)
               if Num = 16#FFFF_FFFF# then
                  Saw_End := True;
                  exit;
               end if;

               if Natural (R.Runs.Length) >= Max_ECM_Runs then
                  Free_Buf (Buf);
                  Close (R);
                  Status := Out_Of_Range;
                  return;
               end if;

               Count   := U64 (Num) + 1;
               Pay_In  := Count * In_Unit_Size (Kind);
               Pay_Out := Count * Out_Unit_Size (Kind);

               if Pay_In > File_Size - Cur_In or else Pay_Out > U64'Last - Cur_Out then
                  Free_Buf (Buf);
                  Close (R);
                  Status := Truncated_Input;
                  return;
               end if;

               R.Runs.Append
                 ((Out_Start => Cur_Out,
                   Out_Len   => Pay_Out,
                   In_Offset => Cur_In,
                   Kind      => Kind));

               Cur_In  := Cur_In + Pay_In;
               Cur_Out := Cur_Out + Pay_Out;
            end;
         end loop;

         Free_Buf (Buf);
         R.Total_Out := Cur_Out;
         if not Saw_End or else R.Total_Out = 0 then
            Close (R);
            Status := (if not Saw_End then Truncated_Input else Invalid_Format);
            return;
         end if;
      end;

      Status := Ok;
   exception
      when E : others =>
         Free_Buf (Buf);
         Close (R);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "ECM.Open");
   end Open;

   procedure Close (R : in out ECM_Reader) is
   begin
      if R.Opened then
         if SIO.Is_Open (R.File) then
            SIO.Close (R.File);
         end if;
         R.Opened := False;
      end if;
      R.Total_Out := 0;
      R.Runs.Clear;
   end Close;

   function Is_Open (R : ECM_Reader) return Boolean is (R.Opened);
   function Output_Size (R : ECM_Reader) return U64 is (R.Total_Out);

   function Find_Run (R : ECM_Reader; Out_Offset : U64) return Integer is
      Lo  : Integer := 0;
      Hi  : Integer := Integer (R.Runs.Length) - 1;
      Mid : Integer;
      Run : ECM_Run;
   begin
      while Lo <= Hi loop
         Mid := Lo + (Hi - Lo) / 2;
         Run := R.Runs.Element (Mid);
         if Out_Offset < Run.Out_Start then
            Hi := Mid - 1;
         elsif Out_Offset >= Run.Out_Start + Run.Out_Len then
            Lo := Mid + 1;
         else
            return Mid;
         end if;
      end loop;
      return -1;
   end Find_Run;

   procedure Read_File_Slice
     (F      : in out SIO.File_Type;
      Offset : U64;
      Dest   : out Byte_Array;
      Len    : Natural)
   is
      Chunk_Max : constant := 4096;
      Chunk     : Ada.Streams.Stream_Element_Array (1 .. Chunk_Max);
      Pos       : Natural := 0;
      Last      : Ada.Streams.Stream_Element_Offset;
   begin
      Dest := (others => 0);
      if Len = 0 then
         return;
      end if;
      SIO.Set_Index (F, SIO.Positive_Count (Offset + 1));
      while Pos < Len loop
         declare
            Want : constant Natural := Natural'Min (Len - Pos, Chunk_Max);
         begin
            SIO.Read (F, Chunk (1 .. Ada.Streams.Stream_Element_Offset (Want)), Last);
            exit when Last = 0;
            for I in 0 .. Natural (Last) - 1 loop
               Dest (Dest'First + Pos + I) := U8 (Chunk (Ada.Streams.Stream_Element_Offset (I + 1)));
            end loop;
            Pos := Pos + Natural (Last);
            exit when Natural (Last) < Want;
         end;
      end loop;
   end Read_File_Slice;

   procedure Reconstruct_Unit
     (F        : in out SIO.File_Type;
      Kind     : U8;
      In_Off   : U64;
      Unit_Buf : out Byte_Array)
   is
      Raw : Byte_Array (0 .. 2351);
   begin
      Unit_Buf := (others => 0);
      case Kind is
         when 1 =>
            --  Mode 1: 2051 stored (3B MSF + 2048B data) -> 2352B output
            Read_File_Slice (F, In_Off, Raw, 2051);
            for I in 0 .. 11 loop
               Unit_Buf (I) := Sync_Bytes (I);
            end loop;
            Unit_Buf (12) := Raw (0);
            Unit_Buf (13) := Raw (1);
            Unit_Buf (14) := Raw (2);
            Unit_Buf (15) := 1; -- Mode 1
            for I in 0 .. 2047 loop
               Unit_Buf (16 + I) := Raw (3 + I);
            end loop;

         when 2 =>
            --  Mode 2 Form 1: 2052 stored (4B subheader + 2048B data) -> 2336B output
            Read_File_Slice (F, In_Off, Raw, 2052);
            for I in 0 .. 3 loop
               Unit_Buf (I)     := Raw (I);
               Unit_Buf (4 + I) := Raw (I);
            end loop;
            for I in 0 .. 2047 loop
               Unit_Buf (8 + I) := Raw (4 + I);
            end loop;

         when 3 =>
            --  Mode 2 Form 2: 2328 stored (4B subheader + 2324B data) -> 2336B output
            Read_File_Slice (F, In_Off, Raw, 2328);
            for I in 0 .. 3 loop
               Unit_Buf (I)     := Raw (I);
               Unit_Buf (4 + I) := Raw (I);
            end loop;
            for I in 0 .. 2323 loop
               Unit_Buf (8 + I) := Raw (4 + I);
            end loop;

         when others =>
            null;
      end case;
   end Reconstruct_Unit;

   procedure Read_At
     (R          : in out ECM_Reader;
      Out_Offset : U64;
      Out_Buf    : out Byte_Array;
      Bytes_Got  : out Natural;
      Status     : out Status_Code)
   is
      Pos      : Natural := 0;
      Cur_Out  : U64     := Out_Offset;
      Run_Idx  : Integer;
      Unit_Buf : Byte_Array (0 .. 2351);
   begin
      Out_Buf   := (others => 0);
      Bytes_Got := 0;

      if not R.Opened then
         Status := IO_Error;
         return;
      end if;
      if Out_Offset >= R.Total_Out then
         Status := Ok;
         return;
      end if;

      Run_Idx := Find_Run (R, Cur_Out);
      while Pos < Out_Buf'Length
        and then Cur_Out < R.Total_Out
        and then Run_Idx >= 0
        and then Run_Idx < Integer (R.Runs.Length)
      loop
         declare
            Run      : constant ECM_Run := R.Runs.Element (Run_Idx);
            Rel_Out  : constant U64 := Cur_Out - Run.Out_Start;
            Rem_Run  : constant U64 := Run.Out_Len - Rel_Out;
            Want_Now : constant Natural :=
              Natural (U64'Min (U64 (Out_Buf'Length - Pos), Rem_Run));
         begin
            if Run.Kind = 0 then
               --  Literal bytes: direct slice read
               Read_File_Slice
                 (R.File, Run.In_Offset + Rel_Out,
                  Out_Buf (Out_Buf'First + Pos .. Out_Buf'First + Pos + Want_Now - 1),
                  Want_Now);
               Pos     := Pos + Want_Now;
               Cur_Out := Cur_Out + U64 (Want_Now);
            else
               declare
                  Out_U    : constant U64 := Out_Unit_Size (Run.Kind);
                  In_U     : constant U64 := In_Unit_Size (Run.Kind);
                  Unit_Idx : constant U64 := Rel_Out / Out_U;
                  In_Unit  : constant Natural := Natural (Rel_Out mod Out_U);
                  Take     : constant Natural :=
                    Natural'Min (Want_Now, Natural (Out_U) - In_Unit);
               begin
                  Reconstruct_Unit
                    (R.File, Run.Kind, Run.In_Offset + Unit_Idx * In_U, Unit_Buf);
                  for I in 0 .. Take - 1 loop
                     Out_Buf (Out_Buf'First + Pos + I) := Unit_Buf (In_Unit + I);
                  end loop;
                  Pos     := Pos + Take;
                  Cur_Out := Cur_Out + U64 (Take);
               end;
            end if;

            if Cur_Out >= Run.Out_Start + Run.Out_Len then
               Run_Idx := Run_Idx + 1;
            end if;
         end;
      end loop;

      Bytes_Got := Pos;
      Status    := Ok;
   exception
      when E : others =>
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "ECM.Read_At");
   end Read_At;

end PSX.IO.ECM;
