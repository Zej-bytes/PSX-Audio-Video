with Ada.Streams;
with Ada.Directories;
with Ada.Characters.Handling;
with PSX.IO.Diag;

package body PSX.IO.Disc is

   package SIO renames Ada.Streams.Stream_IO;
   use type Ada.Streams.Stream_Element_Offset;

   function Ends_With_CUE (Path : String) return Boolean is
      Up : constant String := Ada.Characters.Handling.To_Upper (Path);
   begin
      return Up'Length >= 4 and then Up (Up'Last - 3 .. Up'Last) = ".CUE";
   end Ends_With_CUE;

   procedure Open
     (D      : in out Disc_Reader;
      Path   : String;
      Status : out Status_Code)
   is
      Target_Path : Unbounded_String := To_Unbounded_String (Path);
      Force_Fmt   : Boolean := False;
      Forced_Fmt  : PSX.CD.Sector_Format := PSX.CD.Fmt_ISO_2048;
      Probe_Len   : constant Natural := PSX.CD.Sector_Size_MDF_2448 * 2;
      Probe_SEA   : Ada.Streams.Stream_Element_Array (1 .. Ada.Streams.Stream_Element_Offset (Probe_Len));
      Last_Read   : Ada.Streams.Stream_Element_Offset;
      Probe_Bytes : Byte_Array (0 .. Probe_Len - 1) := (others => 0);
      File_Size   : U64;
   begin
      Close (D);

      if Ends_With_CUE (Path) then
         declare
            S : Status_Code;
         begin
            PSX.IO.CUE.Parse_File (Path, D.Sheet, S);
            if S /= Ok or else D.Sheet.Track_Count = 0 then
               Status := S;
               return;
            end if;
            Target_Path := D.Sheet.Tracks (1).Data_File;
            Forced_Fmt  := PSX.IO.CUE.Track_Sector_Format (D.Sheet.Tracks (1).Kind);
            Force_Fmt   := True;
         end;
      end if;

      declare
         Actual_Path : constant String := To_String (Target_Path);
      begin
         if not Ada.Directories.Exists (Actual_Path) then
            Status := IO_Error;
            return;
         end if;

         File_Size := U64 (Ada.Directories.Size (Actual_Path));
         SIO.Open (D.File, SIO.In_File, Actual_Path, Form => "shared=yes");
         SIO.Read (D.File, Probe_SEA, Last_Read);
         declare
            Got : constant Natural := Natural (Last_Read);
         begin
            for I in 0 .. Got - 1 loop
               Probe_Bytes (I) := U8 (Probe_SEA (Ada.Streams.Stream_Element_Offset (I + 1)));
            end loop;

            --  Transparent ECM v1.0 ("ECM\0") support!
            if Got >= 4 and then PSX.IO.ECM.Is_ECM_Header (Probe_Bytes (0 .. 3)) then
               SIO.Close (D.File);
               PSX.IO.ECM.Open (D.ECM, Actual_Path, Status);
               if Status /= Ok then
                  Close (D);
                  return;
               end if;
               D.Use_ECM    := True;
               D.Opened     := True;
               D.Img_Path   := Target_Path;
               D.File_Bytes := PSX.IO.ECM.Output_Size (D.ECM);
               D.Fmt        := PSX.CD.Fmt_Raw_2352;
               declare
                  Cnt : constant U64 := D.File_Bytes / U64 (PSX.CD.Sector_Size_Raw_2352);
               begin
                  if Cnt > U64 (Sector_Count'Last) then
                     D.Sec_Count := Sector_Count'Last;
                  else
                     D.Sec_Count := Sector_Count (Cnt);
                  end if;
               end;
               Status := Ok;
               return;
            end if;

            D.Use_ECM    := False;
            D.Opened     := True;
            D.Img_Path   := Target_Path;
            D.File_Bytes := File_Size;

            if Force_Fmt then
               D.Fmt := Forced_Fmt;
            else
               D.Fmt := PSX.CD.Detect_Format (Probe_Bytes (0 .. Got - 1), File_Size);
            end if;
         end;

         declare
            Sec_Sz : constant U64 := U64 (PSX.CD.Bytes_Per_Sector (D.Fmt));
            Cnt    : constant U64 := File_Size / Sec_Sz;
         begin
            if Cnt = 0 then
               Close (D);
               Status := Truncated_Input;
               return;
            elsif Cnt > U64 (Sector_Count'Last) then
               D.Sec_Count := Sector_Count'Last;
            else
               D.Sec_Count := Sector_Count (Cnt);
            end if;
         end;

         Status := Ok;
      end;
   exception
      when E : others =>
         Close (D);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "Disc.Open");
   end Open;

   procedure Close (D : in out Disc_Reader) is
   begin
      if D.Use_ECM then
         PSX.IO.ECM.Close (D.ECM);
         D.Use_ECM := False;
      end if;
      if SIO.Is_Open (D.File) then
         SIO.Close (D.File);
      end if;
      D.Opened            := False;
      D.Sec_Count         := 0;
      D.File_Bytes        := 0;
      D.Sheet.Track_Count := 0;
   end Close;

   function Is_Open (D : Disc_Reader) return Boolean is (D.Opened);
   function Is_ECM (D : Disc_Reader) return Boolean is (D.Use_ECM);
   function Format (D : Disc_Reader) return PSX.CD.Sector_Format is (D.Fmt);
   function Sector_Size (D : Disc_Reader) return PSX.CD.Raw_Sector_Size is
     (PSX.CD.Bytes_Per_Sector (D.Fmt));
   function Total_Sectors (D : Disc_Reader) return Sector_Count is (D.Sec_Count);
   function Backing_Path (D : Disc_Reader) return String is (To_String (D.Img_Path));
   function Track_Count (D : Disc_Reader) return Natural is (D.Sheet.Track_Count);
   function Get_Track (D : Disc_Reader; Index : Positive) return PSX.IO.CUE.CUE_Track is
     (D.Sheet.Tracks (Index));

   procedure Read_Sector
     (D      : in out Disc_Reader;
      Index  : Sector_Index;
      Buffer : out PSX.CD.Sector_Buffer;
      Status : out Status_Code)
   is
      Sec_Sz : constant Positive := PSX.CD.Bytes_Per_Sector (D.Fmt);
      Pos    : U64;
      Got    : Natural;
   begin
      Buffer := (others => 0);
      if not D.Opened then
         Status := IO_Error;
         return;
      end if;
      if Index >= D.Sec_Count then
         Status := Out_Of_Range;
         return;
      end if;

      if D.Use_ECM then
         Pos := U64 (Index) * U64 (Sec_Sz);
         PSX.IO.ECM.Read_At (D.ECM, Pos, Buffer (0 .. Sec_Sz - 1), Got, Status);
         if Status = Ok and then Got < Sec_Sz then
            Status := Truncated_Input;
         end if;
         return;
      end if;

      declare
         SEA  : Ada.Streams.Stream_Element_Array (1 .. Ada.Streams.Stream_Element_Offset (Sec_Sz));
         Last : Ada.Streams.Stream_Element_Offset;
      begin
         Pos := U64 (Index) * U64 (Sec_Sz) + 1;
         SIO.Set_Index (D.File, SIO.Positive_Count (Pos));
         SIO.Read (D.File, SEA, Last);
         if Natural (Last) < Sec_Sz then
            Status := Truncated_Input;
            return;
         end if;
         for I in 0 .. Sec_Sz - 1 loop
            Buffer (I) := U8 (SEA (Ada.Streams.Stream_Element_Offset (I + 1)));
         end loop;
         Status := Ok;
      end;
   exception
      when E : others =>
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "Disc.Read_Sector");
   end Read_Sector;

   procedure Read_Sectors_Bulk
     (D           : in out Disc_Reader;
      Start_Index : Sector_Index;
      Count       : Positive;
      Out_Buf     : out Byte_Array;
      Sectors_Got : out Natural;
      Status      : out Status_Code)
   is
      Sec_Sz     : constant Positive := PSX.CD.Bytes_Per_Sector (D.Fmt);
      Avail      : Natural;
      To_Read    : Natural;
      Byte_Count : Natural;
      Pos        : U64;
      Got_Bytes  : Natural;
   begin
      Out_Buf     := (others => 0);
      Sectors_Got := 0;
      if not D.Opened then
         Status := IO_Error;
         return;
      end if;
      if Start_Index >= D.Sec_Count then
         Status := Ok;
         return;
      end if;

      Avail   := D.Sec_Count - Start_Index;
      To_Read := Natural'Min (Count, Avail);
      if Out_Buf'Length / Sec_Sz < To_Read then
         To_Read := Out_Buf'Length / Sec_Sz;
      end if;
      if To_Read = 0 then
         Status := Buffer_Too_Small;
         return;
      end if;

      Byte_Count := To_Read * Sec_Sz;

      if D.Use_ECM then
         Pos := U64 (Start_Index) * U64 (Sec_Sz);
         PSX.IO.ECM.Read_At
           (D.ECM, Pos,
            Out_Buf (Out_Buf'First .. Out_Buf'First + Byte_Count - 1),
            Got_Bytes, Status);
         Sectors_Got := Got_Bytes / Sec_Sz;
         return;
      end if;

      --  Chunked 4 KB read keeps worker task stack frames compact
      declare
         Chunk_Max : constant := 4096;
         SEA       : Ada.Streams.Stream_Element_Array (1 .. Chunk_Max);
         Last      : Ada.Streams.Stream_Element_Offset;
         Got_Total : Natural := 0;
      begin
         Pos := U64 (Start_Index) * U64 (Sec_Sz) + 1;
         SIO.Set_Index (D.File, SIO.Positive_Count (Pos));
         while Got_Total < Byte_Count loop
            declare
               Want : constant Natural := Natural'Min (Chunk_Max, Byte_Count - Got_Total);
            begin
               SIO.Read (D.File, SEA (1 .. Ada.Streams.Stream_Element_Offset (Want)), Last);
               exit when Last = 0;
               for I in 0 .. Natural (Last) - 1 loop
                  Out_Buf (Out_Buf'First + Got_Total + I) :=
                    U8 (SEA (Ada.Streams.Stream_Element_Offset (I + 1)));
               end loop;
               Got_Total := Got_Total + Natural (Last);
               exit when Natural (Last) < Want;
            end;
         end loop;
         Sectors_Got := Got_Total / Sec_Sz;
      end;
      Status := Ok;
   exception
      when E : others =>
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "Disc.Read_Sectors_Bulk");
   end Read_Sectors_Bulk;

end PSX.IO.Disc;
