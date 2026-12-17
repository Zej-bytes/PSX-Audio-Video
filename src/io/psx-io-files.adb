with Ada.Directories;
with PSX.IO.Diag;
with Ada.Streams;
with Ada.Unchecked_Deallocation;
with Interfaces.C;
with System;
with PSX.Endian;

package body PSX.IO.Files is

   package SIO renames Ada.Streams.Stream_IO;
   use type Ada.Streams.Stream_Element_Offset;
   use type Ada.Directories.File_Size;

   procedure Dealloc is new Ada.Unchecked_Deallocation (Byte_Array, Byte_Array_Access);

   type Stream_Array_Access is access Ada.Streams.Stream_Element_Array;
   procedure Dealloc_SEA is new Ada.Unchecked_Deallocation
     (Ada.Streams.Stream_Element_Array, Stream_Array_Access);

   procedure Free_Bytes (Ptr : in out Byte_Array_Access) is
   begin
      if Ptr /= null then
         Dealloc (Ptr);
      end if;
   end Free_Bytes;

   procedure Write_Raw_Bytes
     (F    : in out SIO.File_Type;
      Data : Byte_Array;
      Len  : Natural)
   is
      Chunk_Max : constant := 4096;
      SEA       : Ada.Streams.Stream_Element_Array (1 .. Chunk_Max);
      Pos       : Natural := 0;
   begin
      while Pos < Len loop
         declare
            Take : constant Natural := Natural'Min (Chunk_Max, Len - Pos);
         begin
            for I in 0 .. Take - 1 loop
               SEA (Ada.Streams.Stream_Element_Offset (I + 1)) :=
                 Ada.Streams.Stream_Element (Data (Data'First + Pos + I));
            end loop;
            SIO.Write (F, SEA (1 .. Ada.Streams.Stream_Element_Offset (Take)));
            Pos := Pos + Take;
         end;
      end loop;
   end Write_Raw_Bytes;

   procedure Read_Entire_File
     (Path   : String;
      Data   : out Byte_Array_Access;
      Status : out Status_Code)
   is
      Max_File_Bytes : constant Ada.Directories.File_Size := 256 * 1024 * 1024;
      Chunk_Max      : constant := 4096;
      F              : SIO.File_Type;
      Raw_Size       : Ada.Directories.File_Size;
      Size           : Natural;
      SEA            : Ada.Streams.Stream_Element_Array (1 .. Chunk_Max);
      Last           : Ada.Streams.Stream_Element_Offset;
      Pos            : Natural := 0;
   begin
      Data := null;
      if Path'Length = 0 or else not Ada.Directories.Exists (Path) then
         Status := IO_Error;
         return;
      end if;

      Raw_Size := Ada.Directories.Size (Path);
      if Raw_Size = 0 then
         Status := Truncated_Input;
         return;
      elsif Raw_Size > Max_File_Bytes then
         Status := Out_Of_Range;
         return;
      end if;

      Size := Natural (Raw_Size);
      Data := new Byte_Array (0 .. Size - 1);

      SIO.Open (F, SIO.In_File, Path, Form => "shared=yes");
      while Pos < Size loop
         declare
            Want : constant Natural := Natural'Min (Chunk_Max, Size - Pos);
         begin
            SIO.Read (F, SEA (1 .. Ada.Streams.Stream_Element_Offset (Want)), Last);
            exit when Last = 0;
            for I in 0 .. Natural (Last) - 1 loop
               Data (Pos + I) := U8 (SEA (Ada.Streams.Stream_Element_Offset (I + 1)));
            end loop;
            Pos := Pos + Natural (Last);
         end;
      end loop;
      SIO.Close (F);
      if Pos < Size then
         Free_Bytes (Data);
         Status := Truncated_Input;
         return;
      end if;
      Status := Ok;
   exception
      when E : others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         Free_Bytes (Data);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Read_Entire_File;

   procedure Write_Entire_File
     (Path   : String;
      Data   : Byte_Array;
      Status : out Status_Code)
   is
      F : SIO.File_Type;
   begin
      SIO.Create (F, SIO.Out_File, Path);
      Write_Raw_Bytes (F, Data, Data'Length);
      SIO.Close (F);
      Status := Ok;
   exception
      when E : others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Write_Entire_File;

   procedure Open_WAV
     (W               : in out WAV_Writer;
      Path            : String;
      Sample_Rate     : PSX.Audio.Sample_Rate_Hz;
      Channels        : PSX.Audio.Channel_Count;
      Status          : out Status_Code;
      Bits_Per_Sample : PSX.Output.WAV.WAV_Bit_Depth := 16)
   is
      Hdr : Byte_Array (0 .. PSX.Output.WAV.WAV_Header_Size - 1);
      St  : Status_Code;
   begin
      if W.Opened then
         Close_WAV (W, St);
      end if;
      SIO.Create (W.File, SIO.Out_File, Path);
      W.Opened          := True;
      W.Sample_Rate     := Sample_Rate;
      W.Channels        := Channels;
      W.Bits_Per_Sample := Bits_Per_Sample;
      W.Data_Bytes      := 0;
      W.Has_Loop        := False;
      W.Loop_Start      := 0;
      W.Loop_End        := 0;
      W.Has_Meta        := False;
      W.Meta_Title      := Ada.Strings.Unbounded.Null_Unbounded_String;
      W.Meta_Product    := Ada.Strings.Unbounded.Null_Unbounded_String;
      W.Meta_Track      := Ada.Strings.Unbounded.Null_Unbounded_String;

      PSX.Output.WAV.Write_Header
        (Sample_Rate, Channels, 0, Hdr, St, Bits_Per_Sample => Bits_Per_Sample);
      if St /= Ok then
         SIO.Close (W.File);
         W.Opened := False;
         Status   := St;
         return;
      end if;
      Write_Raw_Bytes (W.File, Hdr, Hdr'Length);
      Status := Ok;
   exception
      when E : others =>
         if SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.Opened := False;
         Status   := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Open_WAV;

   procedure Write_WAV_Samples
     (W       : in out WAV_Writer;
      Samples : I16_Array;
      Count   : Natural;
      Status  : out Status_Code)
   is
      Buf  : Byte_Array_Access := null;
      Used : Natural;
      St   : Status_Code;
   begin
      if not W.Opened or else W.Bits_Per_Sample /= 16 then
         Status := IO_Error;
         return;
      end if;
      if Count = 0 then
         Status := Ok;
         return;
      end if;
      if Samples'First /= 0 or else Count > Samples'Length or else Count > Natural'Last / 2 then
         Status := Out_Of_Range;
         return;
      end if;
      if U32'Last - W.Data_Bytes < U32 (Count) * 2 then
         Status := Out_Of_Range;
         return;
      end if;
      Buf := new Byte_Array (0 .. Count * 2 - 1);
      PSX.Output.WAV.Serialize_PCM16 (Samples, Count, Buf.all, Used, St);
      if St /= Ok then
         Free_Bytes (Buf);
         Status := St;
         return;
      end if;
      Write_Raw_Bytes (W.File, Buf.all, Used);
      Free_Bytes (Buf);
      W.Data_Bytes := W.Data_Bytes + U32 (Used);
      Status       := Ok;
   exception
      when E : others =>
         Free_Bytes (Buf);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Write_WAV_Samples;

   procedure Write_WAV_Samples_24
     (W       : in out WAV_Writer;
      Samples : I32_Array;
      Count   : Natural;
      Status  : out Status_Code)
   is
      Buf  : Byte_Array_Access := null;
      Used : Natural;
      St   : Status_Code;
   begin
      if not W.Opened or else W.Bits_Per_Sample /= 24 then
         Status := IO_Error;
         return;
      end if;
      if Count = 0 then
         Status := Ok;
         return;
      end if;
      if Samples'First /= 0 or else Count > Samples'Length or else Count > Natural'Last / 3 then
         Status := Out_Of_Range;
         return;
      end if;
      if U32'Last - W.Data_Bytes < U32 (Count) * 3 then
         Status := Out_Of_Range;
         return;
      end if;
      Buf := new Byte_Array (0 .. Count * 3 - 1);
      PSX.Output.WAV.Serialize_PCM24 (Samples, Count, Buf.all, Used, St);
      if St /= Ok then
         Free_Bytes (Buf);
         Status := St;
         return;
      end if;
      Write_Raw_Bytes (W.File, Buf.all, Used);
      Free_Bytes (Buf);
      W.Data_Bytes := W.Data_Bytes + U32 (Used);
      Status       := Ok;
   exception
      when E : others =>
         Free_Bytes (Buf);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Write_WAV_Samples_24;

   procedure Set_WAV_Loop
     (W          : in out WAV_Writer;
      Loop_Start : U32;
      Loop_End   : U32)
   is
   begin
      if Loop_End >= Loop_Start then
         W.Has_Loop   := True;
         W.Loop_Start := Loop_Start;
         W.Loop_End   := Loop_End;
      end if;
   end Set_WAV_Loop;

   procedure Set_WAV_Metadata
     (W         : in out WAV_Writer;
      Title     : String;
      Product   : String;
      Track_Str : String := "")
   is
   begin
      W.Meta_Title   := Ada.Strings.Unbounded.To_Unbounded_String (Title);
      W.Meta_Product := Ada.Strings.Unbounded.To_Unbounded_String (Product);
      W.Meta_Track   := Ada.Strings.Unbounded.To_Unbounded_String (Track_Str);
      W.Has_Meta     := (Title'Length > 0 or else Product'Length > 0 or else Track_Str'Length > 0);
   end Set_WAV_Metadata;

   procedure Close_WAV (W : in out WAV_Writer; Status : out Status_Code) is
      Hdr         : Byte_Array (0 .. PSX.Output.WAV.WAV_Header_Size - 1);
      Pad         : constant Byte_Array (0 .. 0) := (0 => 0);
      Smpl_Buf    : Byte_Array (0 .. PSX.Output.WAV.SMPL_Chunk_Size - 1);
      Smpl_Used   : Natural := 0;
      Info_Buf    : Byte_Array (0 .. PSX.Output.WAV.Max_LIST_Info_Size - 1);
      Info_Used   : Natural := 0;
      Extra_Bytes : U32 := 0;
      St          : Status_Code;
   begin
      if not W.Opened then
         Status := Ok;
         return;
      end if;

      --  RIFF requires word-alignment before trailing chunks if data size is odd (e.g. mono 24-bit)
      if (W.Has_Loop or else W.Has_Meta) and then (W.Data_Bytes mod 2) = 1 then
         Write_Raw_Bytes (W.File, Pad, 1);
         Extra_Bytes := Extra_Bytes + 1;
      end if;

      if W.Has_Loop and then W.Loop_End >= W.Loop_Start then
         PSX.Output.WAV.Format_SMPL_Chunk
           (W.Sample_Rate, W.Loop_Start, W.Loop_End, Smpl_Buf, Smpl_Used);
         Write_Raw_Bytes (W.File, Smpl_Buf, Smpl_Used);
         Extra_Bytes := Extra_Bytes + U32 (Smpl_Used);
      end if;

      if W.Has_Meta then
         PSX.Output.WAV.Format_LIST_INFO_Chunk
           (Ada.Strings.Unbounded.To_String (W.Meta_Title),
            Ada.Strings.Unbounded.To_String (W.Meta_Product),
            Ada.Strings.Unbounded.To_String (W.Meta_Track),
            Info_Buf, Info_Used);
         if Info_Used > 0 then
            Write_Raw_Bytes (W.File, Info_Buf, Info_Used);
            Extra_Bytes := Extra_Bytes + U32 (Info_Used);
         end if;
      end if;

      PSX.Output.WAV.Write_Header
        (W.Sample_Rate, W.Channels, W.Data_Bytes, Hdr, St,
         Bits_Per_Sample   => W.Bits_Per_Sample,
         Extra_Chunk_Bytes => Extra_Bytes);
      if St /= Ok then
         SIO.Close (W.File);
         W.Opened := False;
         Status   := St;
         return;
      end if;
      SIO.Set_Index (W.File, 1);
      Write_Raw_Bytes (W.File, Hdr, Hdr'Length);
      SIO.Close (W.File);
      W.Opened := False;
      Status   := Ok;
   exception
      when E : others =>
         if SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.Opened := False;
         Status   := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Close_WAV;

   procedure Seek_Abs (F : in out SIO.File_Type; Abs_Offset : U64) is
   begin
      SIO.Set_Index (F, SIO.Positive_Count (Abs_Offset + 1));
   end Seek_Abs;

   procedure Reset_AVI_State (W : in out AVI_Writer) is
   begin
      W.Out_Path             := Ada.Strings.Unbounded.Null_Unbounded_String;
      W.OpenDML_Active       := False;
      W.In_Ext_Section       := False;
      W.Split_Limit          := Default_OpenDML_Split_Bytes;
      W.File_Pos             := 0;
      W.Total_Frames         := 0;
      W.Riff0_Frames         := 0;
      W.Audio_Bytes          := 0;
      W.Section_Riff_Pos     := 0;
      W.Section_Movi_Hdr_Pos := 0;
      W.Section_Base_Offset  := 0;
      W.Section_Movi_Bytes   := 0;
      W.Section_Vid_Dur      := 0;
      W.Section_Aud_Dur      := 0;
      W.Riff0_Movi_Bytes     := 0;
      W.Riff0_Idx1_Bytes     := 0;
      W.Index_List.Clear;
      W.Sec_Vid_List.Clear;
      W.Sec_Aud_List.Clear;
      W.Video_Super     := (others => (0, 0, 0));
      W.Video_Super_Cnt := 0;
      W.Audio_Super     := (others => (0, 0, 0));
      W.Audio_Super_Cnt := 0;
   end Reset_AVI_State;

   procedure Write_Idx1_Chunk
     (F         : in out SIO.File_Type;
      List      : Idx1_Vectors.Vector;
      Written   : out U64;
      Idx_Bytes : out U32)
   is
      Idx_Cnt  : constant Natural := Natural (List.Length);
      Batch_Sz : constant := 4096;
      Batch    : Byte_Array (0 .. Batch_Sz - 1);
      B_Pos    : Natural := 0;
      Idx_Hdr  : Byte_Array (0 .. 7);
      Ent      : Byte_Array (0 .. 15);
   begin
      if Idx_Cnt = 0 then
         Written   := 0;
         Idx_Bytes := 0;
         return;
      end if;

      Idx_Bytes := U32 (Idx_Cnt) * 16;
      Idx_Hdr (0) := Character'Pos ('i');
      Idx_Hdr (1) := Character'Pos ('d');
      Idx_Hdr (2) := Character'Pos ('x');
      Idx_Hdr (3) := Character'Pos ('1');
      PSX.Endian.Write_U32_LE (Idx_Hdr, 4, Idx_Bytes);
      Write_Raw_Bytes (F, Idx_Hdr, 8);

      for I in 0 .. Idx_Cnt - 1 loop
         declare
            R : constant Idx1_Rec := List.Element (I);
         begin
            PSX.Output.AVI.Format_Index_Entry (R.Is_Video, R.Movi_Offset, R.Chunk_Size, Ent);
            for K in 0 .. 15 loop
               Batch (B_Pos + K) := Ent (K);
            end loop;
            B_Pos := B_Pos + 16;
            if B_Pos = Batch_Sz then
               Write_Raw_Bytes (F, Batch, B_Pos);
               B_Pos := 0;
            end if;
         end;
      end loop;
      if B_Pos > 0 then
         Write_Raw_Bytes (F, Batch, B_Pos);
      end if;

      Written := 8 + U64 (Idx_Bytes);
   end Write_Idx1_Chunk;

   procedure Write_Std_Index_Chunk
     (W         : in out AVI_Writer;
      Is_Video  : Boolean;
      List      : Std_Idx_Vectors.Vector;
      Duration  : U64;
      Super_Arr : in out PSX.Output.AVI.Super_Index_Array;
      Super_Cnt : in out PSX.Output.AVI.Super_Index_Count;
      Status    : out Status_Code)
   is
      Cnt      : constant Natural := Natural (List.Length);
      Batch_Sz : constant := 4096;
      Batch    : Byte_Array (0 .. Batch_Sz - 1);
      B_Pos    : Natural := 0;
      Hdr32    : Byte_Array (0 .. PSX.Output.AVI.Std_Index_Header_Bytes - 1);
      Ent8     : Byte_Array (0 .. PSX.Output.AVI.Std_Index_Entry_Bytes - 1);
      Ix_Pos   : constant U64 := W.File_Pos;
      Ix_Tot64 : U64;
      Dur_U32  : U32;
   begin
      if Cnt = 0 then
         Status := Ok;
         return;
      end if;
      if Super_Cnt = PSX.Output.AVI.Max_Super_Index_Entries then
         Status := Out_Of_Range;
         return;
      end if;

      Ix_Tot64 := U64 (PSX.Output.AVI.Std_Index_Header_Bytes)
        + U64 (Cnt) * U64 (PSX.Output.AVI.Std_Index_Entry_Bytes);
      if Ix_Tot64 > U64 (U32'Last) then
         Status := Out_Of_Range;
         return;
      end if;

      PSX.Output.AVI.Format_Std_Index_Header
        (Is_Video    => Is_Video,
         Entry_Count => U32 (Cnt),
         Base_Offset => W.Section_Base_Offset,
         Out_Buf     => Hdr32);
      Write_Raw_Bytes (W.File, Hdr32, Hdr32'Length);

      for I in 0 .. Cnt - 1 loop
         declare
            E : constant Std_Idx_Rec := List.Element (I);
         begin
            PSX.Output.AVI.Format_Std_Index_Entry
              (Rel_Data_Offset => E.Rel_Data_Offset,
               Chunk_Size      => E.Chunk_Size,
               Is_Keyframe     => True,
               Out_Entry       => Ent8);
            for K in 0 .. PSX.Output.AVI.Std_Index_Entry_Bytes - 1 loop
               Batch (B_Pos + K) := Ent8 (K);
            end loop;
            B_Pos := B_Pos + PSX.Output.AVI.Std_Index_Entry_Bytes;
            if B_Pos = Batch_Sz then
               Write_Raw_Bytes (W.File, Batch, B_Pos);
               B_Pos := 0;
            end if;
         end;
      end loop;
      if B_Pos > 0 then
         Write_Raw_Bytes (W.File, Batch, B_Pos);
      end if;

      Dur_U32 := (if Duration > U64 (U32'Last) then U32'Last else U32 (Duration));
      Super_Arr (Super_Cnt) :=
        (Chunk_Offset => Ix_Pos,
         Chunk_Size   => U32 (Ix_Tot64),
         Duration     => Dur_U32);
      Super_Cnt := Super_Cnt + 1;

      W.Section_Movi_Bytes := W.Section_Movi_Bytes + Ix_Tot64;
      W.File_Pos           := W.File_Pos + Ix_Tot64;
      Status               := Ok;
   end Write_Std_Index_Chunk;

   procedure Upgrade_To_OpenDML (W : in out AVI_Writer; Status : out Status_Code) is
      Path      : constant String := Ada.Strings.Unbounded.To_String (W.Out_Path);
      Old_Hdr   : constant U64 := U64 (PSX.Output.AVI.Header_Size (W.Params));
      New_Hdr   : constant U64 := U64 (PSX.Output.AVI.OpenDML_Header_Size (W.Params));
      Delta_B   : constant U64 := New_Hdr - Old_Hdr;
      Old_End   : constant U64 := W.File_Pos;
      Block_Max : constant := 262_144;
      SEA       : Stream_Array_Access := null;
      R_File    : SIO.File_Type;
      W_File    : SIO.File_Type;
      Hdr       : Byte_Array_Access := null;
      Hdr_SEA   : Stream_Array_Access := null;
      Hdr_Used  : Natural := 0;
      Hdr_St    : Status_Code := Ok;
      Rem_B     : U64 := (if Old_End > Old_Hdr then Old_End - Old_Hdr else 0);
      Read_End  : U64 := Old_End;
      Last      : Ada.Streams.Stream_Element_Offset;
   begin
      if W.OpenDML_Active then
         Status := Ok;
         return;
      end if;

      SIO.Close (W.File);
      W.Opened := False;
      SIO.Open (R_File, SIO.In_File, Path, Form => "shared=no");
      SIO.Open (W_File, SIO.Out_File, Path, Form => "shared=no");
      SEA := new Ada.Streams.Stream_Element_Array (1 .. Block_Max);

      while Rem_B > 0 loop
         declare
            Take    : constant U64 := U64'Min (U64 (Block_Max), Rem_B);
            Src_Off : constant U64 := Read_End - Take;
            Dst_Off : constant U64 := Src_Off + Delta_B;
            Want    : constant Ada.Streams.Stream_Element_Offset :=
              Ada.Streams.Stream_Element_Offset (Take);
         begin
            SIO.Read (R_File, SEA (1 .. Want), Last, From => SIO.Positive_Count (Src_Off + 1));
            if Last /= Want then
               Dealloc_SEA (SEA);
               SIO.Close (R_File);
               SIO.Close (W_File);
               Status := IO_Error;
               return;
            end if;
            SIO.Write (W_File, SEA (1 .. Want), To => SIO.Positive_Count (Dst_Off + 1));
            Read_End := Src_Off;
            Rem_B    := Rem_B - Take;
         end;
      end loop;

      Dealloc_SEA (SEA);
      SIO.Close (R_File);

      Hdr := new Byte_Array (0 .. Integer (New_Hdr) - 1);
      PSX.Output.AVI.Write_OpenDML_Headers
        (P                 => W.Params,
         Riff0_Frames      => 0,
         Total_Frames      => 0,
         Audio_Bytes       => 0,
         Riff0_Movi_Bytes  => 0,
         Riff0_Idx1_Bytes  => 0,
         Video_Super       => W.Video_Super,
         Video_Super_Count => 0,
         Audio_Super       => W.Audio_Super,
         Audio_Super_Count => 0,
         Out_Buf           => Hdr.all,
         Bytes_Used        => Hdr_Used,
         Status            => Hdr_St);
      if Hdr_St /= Ok then
         Free_Bytes (Hdr);
         SIO.Close (W_File);
         Status := Hdr_St;
         return;
      end if;
      Hdr_SEA := new Ada.Streams.Stream_Element_Array
        (1 .. Ada.Streams.Stream_Element_Offset (Hdr_Used));
      for I in 0 .. Hdr_Used - 1 loop
         Hdr_SEA (Ada.Streams.Stream_Element_Offset (I + 1)) :=
           Ada.Streams.Stream_Element (Hdr (I));
      end loop;
      Free_Bytes (Hdr);
      SIO.Write (W_File, Hdr_SEA.all, To => 1);
      Dealloc_SEA (Hdr_SEA);
      SIO.Close (W_File);

      SIO.Open (W.File, SIO.Out_File, Path, Form => "shared=no");
      W.Opened := True;
      Seek_Abs (W.File, Old_End + Delta_B);

      W.OpenDML_Active       := True;
      W.Section_Movi_Hdr_Pos := New_Hdr - 12;
      W.Section_Base_Offset  := New_Hdr;
      W.File_Pos             := Old_End + Delta_B;
      Status                 := Ok;
   exception
      when E : others =>
         Dealloc_SEA (SEA);
         Dealloc_SEA (Hdr_SEA);
         Free_Bytes (Hdr);
         if SIO.Is_Open (R_File) then
            SIO.Close (R_File);
         end if;
         if SIO.Is_Open (W_File) then
            SIO.Close (W_File);
         end if;
         W.Opened := False;
         Status   := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Upgrade_To_OpenDML;

   procedure Finalize_OpenDML_Section (W : in out AVI_Writer; Status : out Status_Code) is
      Idx1_Written : U64 := 0;
      Idx1_Bytes   : U32 := 0;
      Avix_Hdr     : Byte_Array (0 .. PSX.Output.AVI.AVIX_Header_Size - 1);
      Avix_Used    : Natural := 0;
      St           : Status_Code := Ok;
   begin
      Write_Std_Index_Chunk
        (W         => W,
         Is_Video  => True,
         List      => W.Sec_Vid_List,
         Duration  => W.Section_Vid_Dur,
         Super_Arr => W.Video_Super,
         Super_Cnt => W.Video_Super_Cnt,
         Status    => St);
      if St /= Ok then
         Status := St;
         return;
      end if;

      if W.Params.Has_Audio then
         Write_Std_Index_Chunk
           (W         => W,
            Is_Video  => False,
            List      => W.Sec_Aud_List,
            Duration  => W.Section_Aud_Dur,
            Super_Arr => W.Audio_Super,
            Super_Cnt => W.Audio_Super_Cnt,
            Status    => St);
         if St /= Ok then
            Status := St;
            return;
         end if;
      end if;

      if not W.In_Ext_Section then
         W.Riff0_Movi_Bytes := U32 (W.Section_Movi_Bytes);
         Write_Idx1_Chunk (W.File, W.Index_List, Idx1_Written, Idx1_Bytes);
         W.Riff0_Idx1_Bytes := Idx1_Bytes;
         W.File_Pos         := W.File_Pos + Idx1_Written;
         W.Index_List.Clear;
      else
         PSX.Output.AVI.Write_AVIX_Headers
           (Movi_Bytes => U32 (W.Section_Movi_Bytes),
            Out_Buf    => Avix_Hdr,
            Bytes_Used => Avix_Used,
            Status     => St);
         if St /= Ok then
            Status := St;
            return;
         end if;
         Seek_Abs (W.File, W.Section_Riff_Pos);
         Write_Raw_Bytes (W.File, Avix_Hdr, Avix_Used);
         Seek_Abs (W.File, W.File_Pos);
      end if;

      Status := Ok;
   end Finalize_OpenDML_Section;

   procedure Start_Next_AVIX_Section (W : in out AVI_Writer; Status : out Status_Code) is
      Avix_Hdr  : Byte_Array (0 .. PSX.Output.AVI.AVIX_Header_Size - 1);
      Avix_Used : Natural := 0;
   begin
      PSX.Output.AVI.Write_AVIX_Headers (0, Avix_Hdr, Avix_Used, Status);
      if Status /= Ok then
         return;
      end if;
      W.Section_Riff_Pos     := W.File_Pos;
      W.Section_Movi_Hdr_Pos := W.File_Pos + 12;
      W.Section_Base_Offset  := W.File_Pos + U64 (Avix_Used);
      Write_Raw_Bytes (W.File, Avix_Hdr, Avix_Used);
      W.File_Pos             := W.File_Pos + U64 (Avix_Used);
      W.In_Ext_Section       := True;
      W.Section_Movi_Bytes   := 0;
      W.Section_Vid_Dur      := 0;
      W.Section_Aud_Dur      := 0;
      W.Sec_Vid_List.Clear;
      W.Sec_Aud_List.Clear;
      Status := Ok;
   end Start_Next_AVIX_Section;

   procedure Open_AVI
     (W           : in out AVI_Writer;
      Path        : String;
      Params      : PSX.Output.AVI.AVI_Params;
      Status      : out Status_Code;
      OpenDML     : Boolean := False;
      Split_Bytes : U64     := Default_OpenDML_Split_Bytes)
   is
      Min_Split : constant U64 := U64 (PSX.Output.AVI.OpenDML_Header_Size (Params)) + 1024;
      Hdr_Len   : constant Natural :=
        (if OpenDML then PSX.Output.AVI.OpenDML_Header_Size (Params)
         else PSX.Output.AVI.Header_Size (Params));
      Hdr       : Byte_Array_Access := null;
      Used      : Natural := 0;
      St        : Status_Code := Ok;
   begin
      if W.Opened then
         Close_AVI (W, St);
      end if;
      if Split_Bytes < Min_Split or else Split_Bytes > 1_800_000_000 then
         Status := Out_Of_Range;
         return;
      end if;

      SIO.Create (W.File, SIO.Out_File, Path, Form => "shared=no");
      Reset_AVI_State (W);
      W.Opened               := True;
      W.Out_Path             := Ada.Strings.Unbounded.To_Unbounded_String (Path);
      W.Params               := Params;
      W.OpenDML_Active       := OpenDML;
      W.Split_Limit          := Split_Bytes;
      W.Section_Riff_Pos     := 0;
      W.Section_Movi_Hdr_Pos := U64 (Hdr_Len) - 12;
      W.Section_Base_Offset  := U64 (Hdr_Len);
      W.File_Pos             := U64 (Hdr_Len);

      Hdr := new Byte_Array (0 .. Hdr_Len - 1);
      if OpenDML then
         PSX.Output.AVI.Write_OpenDML_Headers
           (P                 => Params,
            Riff0_Frames      => 0,
            Total_Frames      => 0,
            Audio_Bytes       => 0,
            Riff0_Movi_Bytes  => 0,
            Riff0_Idx1_Bytes  => 0,
            Video_Super       => W.Video_Super,
            Video_Super_Count => 0,
            Audio_Super       => W.Audio_Super,
            Audio_Super_Count => 0,
            Out_Buf           => Hdr.all,
            Bytes_Used        => Used,
            Status            => St);
      else
         PSX.Output.AVI.Write_Headers (Params, 0, 0, 0, 0, Hdr.all, Used, St);
      end if;
      if St /= Ok then
         Free_Bytes (Hdr);
         SIO.Close (W.File);
         W.Opened := False;
         Status   := St;
         return;
      end if;

      Write_Raw_Bytes (W.File, Hdr.all, Used);
      Free_Bytes (Hdr);
      Status := Ok;
   exception
      when E : others =>
         Free_Bytes (Hdr);
         if SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.Opened := False;
         Status   := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Open_AVI;

   procedure Write_Chunk
     (W         : in out AVI_Writer;
      Is_Video  : Boolean;
      Payload   : Byte_Array;
      Len       : Natural;
      Chunk_Dur : U64;
      Status    : out Status_Code)
   is
      Pad_Len     : constant U64 := U64 (Len mod 2);
      Chunk_Total : constant U64 := 8 + U64 (Len) + Pad_Len;
      Hdr_Reserve : constant U64 :=
        (if W.In_Ext_Section then U64 (PSX.Output.AVI.AVIX_Header_Size)
         else U64 (PSX.Output.AVI.OpenDML_Header_Size (W.Params)));
      Idx1_Proj   : constant U64 :=
        (if W.In_Ext_Section then 0
         else 8 + (U64 (W.Index_List.Length) + 1) * 16);
      Vid_Proj    : constant U64 :=
        U64 (PSX.Output.AVI.Std_Index_Header_Bytes)
        + (U64 (W.Sec_Vid_List.Length) + (if Is_Video then 1 else 0))
          * U64 (PSX.Output.AVI.Std_Index_Entry_Bytes);
      Aud_Proj    : constant U64 :=
        (if not W.Params.Has_Audio then 0
         else U64 (PSX.Output.AVI.Std_Index_Header_Bytes)
              + (U64 (W.Sec_Aud_List.Length) + (if not Is_Video then 1 else 0))
                * U64 (PSX.Output.AVI.Std_Index_Entry_Bytes));
      Min_Single  : constant U64 :=
        Hdr_Reserve + Chunk_Total
        + U64 (PSX.Output.AVI.Std_Index_Header_Bytes + PSX.Output.AVI.Std_Index_Entry_Bytes)
        + Idx1_Proj;
      Projected   : constant U64 :=
        Hdr_Reserve + W.Section_Movi_Bytes + Chunk_Total + Idx1_Proj + Vid_Proj + Aud_Proj;
      Ch_Hdr      : Byte_Array (0 .. 7);
      Pad         : constant Byte_Array (0 .. 0) := (0 => 0);
      St          : Status_Code := Ok;
   begin
      if W.In_Ext_Section and then Chunk_Total + 64 > W.Split_Limit then
         Status := Out_Of_Range;
         return;
      end if;
      if not W.In_Ext_Section and then W.Section_Movi_Bytes = 0 and then Min_Single > W.Split_Limit then
         Status := Out_Of_Range;
         return;
      end if;

      if Projected > W.Split_Limit and then W.Section_Movi_Bytes > 0 then
         if not W.OpenDML_Active then
            Upgrade_To_OpenDML (W, St);
            if St /= Ok then
               Status := St;
               return;
            end if;
         end if;
         Finalize_OpenDML_Section (W, St);
         if St /= Ok then
            Status := St;
            return;
         end if;
         Start_Next_AVIX_Section (W, St);
         if St /= Ok then
            Status := St;
            return;
         end if;
         if U64 (PSX.Output.AVI.AVIX_Header_Size) + Chunk_Total
              + U64 (PSX.Output.AVI.Std_Index_Header_Bytes + PSX.Output.AVI.Std_Index_Entry_Bytes)
            > W.Split_Limit
         then
            Status := Out_Of_Range;
            return;
         end if;
      end if;

      declare
         Movi_Off : constant U32 := U32 (W.Section_Movi_Bytes + 4);
         Rel_Data : constant U32 := U32 (W.Section_Movi_Bytes + 8);
      begin
         if Is_Video then
            Ch_Hdr (0) := Character'Pos ('0');
            Ch_Hdr (1) := Character'Pos ('0');
            Ch_Hdr (2) := Character'Pos ('d');
            Ch_Hdr (3) := Character'Pos ('c');
         else
            Ch_Hdr (0) := Character'Pos ('0');
            Ch_Hdr (1) := Character'Pos ('1');
            Ch_Hdr (2) := Character'Pos ('w');
            Ch_Hdr (3) := Character'Pos ('b');
         end if;
         PSX.Endian.Write_U32_LE (Ch_Hdr, 4, U32 (Len));
         Write_Raw_Bytes (W.File, Ch_Hdr, 8);
         Write_Raw_Bytes (W.File, Payload, Len);
         if Pad_Len = 1 then
            Write_Raw_Bytes (W.File, Pad, 1);
         end if;

         if not W.In_Ext_Section then
            W.Index_List.Append
              ((Is_Video    => Is_Video,
                Movi_Offset => Movi_Off,
                Chunk_Size  => U32 (Len)));
         end if;
         if Is_Video then
            W.Sec_Vid_List.Append ((Rel_Data_Offset => Rel_Data, Chunk_Size => U32 (Len)));
            W.Section_Vid_Dur := W.Section_Vid_Dur + Chunk_Dur;
         else
            W.Sec_Aud_List.Append ((Rel_Data_Offset => Rel_Data, Chunk_Size => U32 (Len)));
            W.Section_Aud_Dur := W.Section_Aud_Dur + Chunk_Dur;
         end if;

         W.Section_Movi_Bytes := W.Section_Movi_Bytes + Chunk_Total;
         W.File_Pos           := W.File_Pos + Chunk_Total;
      end;

      Status := Ok;
   end Write_Chunk;

   procedure Write_AVI_Video_RGB24
     (W      : in out AVI_Writer;
      RGB    : Byte_Array;
      Status : out Status_Code)
   is
      BGR  : Byte_Array_Access := null;
      Used : Natural;
      St   : Status_Code;
   begin
      if not W.Opened then
         Status := IO_Error;
         return;
      end if;
      if RGB'First /= 0
        or else RGB'Length < PSX.Output.AVI.RGB24_Frame_Bytes (W.Params.Width, W.Params.Height)
      then
         Status := Buffer_Too_Small;
         return;
      end if;
      BGR := new Byte_Array
        (0 .. PSX.Output.AVI.RGB24_Frame_Bytes (W.Params.Width, W.Params.Height) - 1);
      PSX.Output.AVI.Convert_RGB24_To_AVI_BGR24
        (W.Params.Width, W.Params.Height, RGB, BGR.all, Used, St);
      if St /= Ok then
         Free_Bytes (BGR);
         Status := St;
         return;
      end if;
      Write_Chunk (W, True, BGR.all, Used, 1, St);
      Free_Bytes (BGR);
      if St /= Ok then
         Status := St;
         return;
      end if;
      W.Total_Frames := W.Total_Frames + 1;
      if not W.In_Ext_Section then
         W.Riff0_Frames := W.Riff0_Frames + 1;
      end if;
      Status := Ok;
   exception
      when E : others =>
         Free_Bytes (BGR);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Write_AVI_Video_RGB24;

   procedure Write_AVI_Video_Encoded
     (W       : in out AVI_Writer;
      Payload : Byte_Array;
      Status  : out Status_Code)
   is
      St : Status_Code := Ok;
   begin
      if not W.Opened then
         Status := IO_Error;
         return;
      end if;
      Write_Chunk (W, True, Payload, Payload'Length, 1, St);
      if St /= Ok then
         Status := St;
         return;
      end if;
      W.Total_Frames := W.Total_Frames + 1;
      if not W.In_Ext_Section then
         W.Riff0_Frames := W.Riff0_Frames + 1;
      end if;
      Status := Ok;
   exception
      when E : others =>
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Write_AVI_Video_Encoded;

   procedure Write_AVI_Audio_PCM16
     (W       : in out AVI_Writer;
      Samples : I16_Array;
      Count   : Natural;
      Status  : out Status_Code)
   is
      Block_Align : constant Natural := Natural (W.Params.Channels) * 2;
      Buf         : Byte_Array_Access := null;
      Used        : Natural;
      St          : Status_Code;
   begin
      if not W.Opened then
         Status := IO_Error;
         return;
      end if;
      if Count = 0 then
         Status := Ok;
         return;
      end if;
      if Samples'First /= 0 or else Count > Samples'Length or else Count > Natural'Last / 2 then
         Status := Out_Of_Range;
         return;
      end if;
      Buf := new Byte_Array (0 .. Count * 2 - 1);
      PSX.Output.WAV.Serialize_PCM16 (Samples, Count, Buf.all, Used, St);
      if St /= Ok then
         Free_Bytes (Buf);
         Status := St;
         return;
      end if;
      Write_Chunk (W, False, Buf.all, Used, U64 (Used / Block_Align), St);
      Free_Bytes (Buf);
      if St /= Ok then
         Status := St;
         return;
      end if;
      W.Audio_Bytes := W.Audio_Bytes + U64 (Used);
      Status        := Ok;
   exception
      when E : others =>
         Free_Bytes (Buf);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Write_AVI_Audio_PCM16;

   procedure Close_AVI (W : in out AVI_Writer; Status : out Status_Code) is
      Hdr          : Byte_Array_Access := null;
      Hdr_Len      : Natural;
      Used         : Natural := 0;
      St           : Status_Code := Ok;
      Idx1_Written : U64 := 0;
      Idx1_Bytes   : U32 := 0;
   begin
      if not W.Opened then
         Status := Ok;
         return;
      end if;

      if not W.OpenDML_Active then
         Write_Idx1_Chunk (W.File, W.Index_List, Idx1_Written, Idx1_Bytes);
         Hdr_Len := PSX.Output.AVI.Header_Size (W.Params);
         Hdr     := new Byte_Array (0 .. Hdr_Len - 1);
         PSX.Output.AVI.Write_Headers
           (P            => W.Params,
            Total_Frames => U32 (U64'Min (W.Total_Frames, U64 (U32'Last))),
            Audio_Bytes  => U32 (U64'Min (W.Audio_Bytes, U64 (U32'Last))),
            Movi_Bytes   => U32 (W.Section_Movi_Bytes),
            Idx1_Bytes   => Idx1_Bytes,
            Out_Buf      => Hdr.all,
            Bytes_Used   => Used,
            Status       => St);
      else
         Finalize_OpenDML_Section (W, St);
         if St /= Ok then
            if SIO.Is_Open (W.File) then
               SIO.Close (W.File);
            end if;
            W.Opened := False;
            Reset_AVI_State (W);
            Status := St;
            return;
         end if;

         Hdr_Len := PSX.Output.AVI.OpenDML_Header_Size (W.Params);
         Hdr     := new Byte_Array (0 .. Hdr_Len - 1);
         PSX.Output.AVI.Write_OpenDML_Headers
           (P                 => W.Params,
            Riff0_Frames      => U32 (U64'Min (W.Riff0_Frames, U64 (U32'Last))),
            Total_Frames      => U32 (U64'Min (W.Total_Frames, U64 (U32'Last))),
            Audio_Bytes       => W.Audio_Bytes,
            Riff0_Movi_Bytes  => W.Riff0_Movi_Bytes,
            Riff0_Idx1_Bytes  => W.Riff0_Idx1_Bytes,
            Video_Super       => W.Video_Super,
            Video_Super_Count => W.Video_Super_Cnt,
            Audio_Super       => W.Audio_Super,
            Audio_Super_Count => W.Audio_Super_Cnt,
            Out_Buf           => Hdr.all,
            Bytes_Used        => Used,
            Status            => St);
      end if;

      if St /= Ok then
         Free_Bytes (Hdr);
         SIO.Close (W.File);
         W.Opened := False;
         Reset_AVI_State (W);
         Status := St;
         return;
      end if;

      SIO.Set_Index (W.File, 1);
      Write_Raw_Bytes (W.File, Hdr.all, Used);
      Free_Bytes (Hdr);
      SIO.Close (W.File);
      W.Opened := False;
      Reset_AVI_State (W);
      Status := Ok;
   exception
      when E : others =>
         Free_Bytes (Hdr);
         if SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.Opened := False;
         Reset_AVI_State (W);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Close_AVI;

   function C_Setmode (FD : Interfaces.C.int; Mode : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => C, External_Name => "_setmode";

   function C_Write
     (FD    : Interfaces.C.int;
      Buf   : System.Address;
      Count : Interfaces.C.unsigned) return Interfaces.C.int
     with Import, Convention => C, External_Name => "_write";

   O_BINARY : constant Interfaces.C.int := 16#8000#;

   procedure Write_Stdout_Bytes
     (Data   : Byte_Array;
      Len    : Natural;
      Status : out Status_Code)
   is
      use type Interfaces.C.int;
      Offset : Natural := 0;
   begin
      Status := Ok;
      while Offset < Len loop
         declare
            Chunk : constant Natural := Natural'Min (65536, Len - Offset);
            Wrote : constant Interfaces.C.int :=
              C_Write (1, Data (Data'First + Offset)'Address, Interfaces.C.unsigned (Chunk));
         begin
            if Wrote <= 0 then
               Status := IO_Error;
               return;
            end if;
            Offset := Offset + Natural (Wrote);
         end;
      end loop;
   end Write_Stdout_Bytes;

   procedure Open_Y4M
     (W          : in out Y4M_Writer;
      Path       : String;
      Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      FPS_Num    : PSX.Output.Y4M.Y4M_FPS_Dim;
      FPS_Den    : PSX.Output.Y4M.Y4M_FPS_Dim;
      Status     : out Status_Code;
      Aspect_Num : PSX.Output.Y4M.Y4M_SAR_Dim := 1;
      Aspect_Den : PSX.Output.Y4M.Y4M_SAR_Dim := 1)
   is
      Hdr     : Byte_Array (0 .. PSX.Output.Y4M.Max_Header_Size - 1);
      Used    : Natural := 0;
      St      : Status_Code := Ok;
      Use_Out : constant Boolean := (Path = "-");
   begin
      if W.Opened then
         Close_Y4M (W, St);
      end if;

      PSX.Output.Y4M.Format_Stream_Header
        (Width      => Width,
         Height     => Height,
         FPS_Num    => FPS_Num,
         FPS_Den    => FPS_Den,
         Aspect_Num => Aspect_Num,
         Aspect_Den => Aspect_Den,
         Out_Buf    => Hdr,
         Bytes_Used => Used);

      if Use_Out then
         declare
            Prev_Mode : constant Interfaces.C.int := C_Setmode (1, O_BINARY);
            pragma Unreferenced (Prev_Mode);
         begin
            Write_Stdout_Bytes (Hdr, Used, St);
            if St /= Ok then
               Status := St;
               return;
            end if;
         end;
      else
         SIO.Create (W.File, SIO.Out_File, Path, Form => "shared=no");
         Write_Raw_Bytes (W.File, Hdr, Used);
      end if;

      Free_Bytes (W.YUV_Buf);
      W.YUV_Buf   := new Byte_Array (0 .. PSX.Output.Y4M.Frame_Payload_Bytes (Width, Height) - 1);
      W.Width     := Width;
      W.Height    := Height;
      W.To_Stdout := Use_Out;
      W.Opened    := True;
      Status      := Ok;
   exception
      when E : others =>
         Free_Bytes (W.YUV_Buf);
         if not Use_Out and then SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.To_Stdout := False;
         W.Opened    := False;
         Status      := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Open_Y4M;

   procedure Write_Y4M_Frame_RGB24
     (W      : in out Y4M_Writer;
      RGB    : Byte_Array;
      Status : out Status_Code)
   is
      Need : constant Positive := PSX.Output.Y4M.Frame_Payload_Bytes (W.Width, W.Height);
      FHdr : Byte_Array (0 .. PSX.Output.Y4M.Frame_Header_Size - 1);
      St   : Status_Code := Ok;
   begin
      if not W.Opened or else W.YUV_Buf = null then
         Status := IO_Error;
         return;
      end if;
      if RGB'First /= 0 or else RGB'Length < Need or else W.YUV_Buf'Length < Need then
         Status := Buffer_Too_Small;
         return;
      end if;

      PSX.Output.Y4M.Format_Frame_Header (FHdr);
      PSX.Output.Y4M.Convert_RGB24_To_YCbCr444 (W.Width, W.Height, RGB, W.YUV_Buf.all);
      if W.To_Stdout then
         Write_Stdout_Bytes (FHdr, PSX.Output.Y4M.Frame_Header_Size, St);
         if St /= Ok then
            Status := St;
            return;
         end if;
         Write_Stdout_Bytes (W.YUV_Buf.all, Need, Status);
      else
         Write_Raw_Bytes (W.File, FHdr, PSX.Output.Y4M.Frame_Header_Size);
         Write_Raw_Bytes (W.File, W.YUV_Buf.all, Need);
         Status := Ok;
      end if;
   exception
      when E : others =>
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Write_Y4M_Frame_RGB24;

   procedure Close_Y4M (W : in out Y4M_Writer; Status : out Status_Code) is
   begin
      Free_Bytes (W.YUV_Buf);
      if not W.Opened then
         Status := Ok;
         return;
      end if;
      if not W.To_Stdout and then SIO.Is_Open (W.File) then
         SIO.Close (W.File);
      end if;
      W.To_Stdout := False;
      W.Opened    := False;
      Status      := Ok;
   exception
      when E : others =>
         Free_Bytes (W.YUV_Buf);
         if not W.To_Stdout and then SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.To_Stdout := False;
         W.Opened    := False;
         Status      := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.IO.Files");
   end Close_Y4M;

end PSX.IO.Files;