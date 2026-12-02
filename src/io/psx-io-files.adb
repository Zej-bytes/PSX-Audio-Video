with Ada.Directories;
with Ada.Streams; use Ada.Streams;
with Ada.Unchecked_Deallocation;
with PSX.Endian;
with PSX.Output.WAV;

package body PSX.IO.Files is

   package SIO renames Ada.Streams.Stream_IO;

   procedure Dealloc is new Ada.Unchecked_Deallocation (Byte_Array, Byte_Array_Access);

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
      Chunk_Max : constant := 65536;
      SEA       : Stream_Element_Array (1 .. Chunk_Max);
      Pos       : Natural := 0;
   begin
      while Pos < Len loop
         declare
            Take : constant Natural := Natural'Min (Chunk_Max, Len - Pos);
         begin
            for I in 0 .. Take - 1 loop
               SEA (Stream_Element_Offset (I + 1)) :=
                 Stream_Element (Data (Data'First + Pos + I));
            end loop;
            SIO.Write (F, SEA (1 .. Stream_Element_Offset (Take)));
            Pos := Pos + Take;
         end;
      end loop;
   end Write_Raw_Bytes;

   procedure Read_Entire_File
     (Path   : String;
      Data   : out Byte_Array_Access;
      Status : out Status_Code)
   is
      Chunk_Max : constant := 65536;
      F         : SIO.File_Type;
      Size      : Natural;
      SEA       : Stream_Element_Array (1 .. Chunk_Max);
      Last      : Stream_Element_Offset;
      Pos       : Natural := 0;
   begin
      Data := null;
      if not Ada.Directories.Exists (Path) then
         Status := IO_Error;
         return;
      end if;

      Size := Natural (Ada.Directories.Size (Path));
      Data := new Byte_Array (0 .. (if Size = 0 then 0 else Size - 1));
      if Size = 0 then
         Data (0) := 0;
         Status   := Truncated_Input;
         return;
      end if;

      SIO.Open (F, SIO.In_File, Path, Form => "shared=yes");
      while Pos < Size loop
         declare
            Want : constant Natural := Natural'Min (Chunk_Max, Size - Pos);
         begin
            SIO.Read (F, SEA (1 .. Stream_Element_Offset (Want)), Last);
            exit when Last = 0;
            for I in 0 .. Natural (Last) - 1 loop
               Data (Pos + I) := U8 (SEA (Stream_Element_Offset (I + 1)));
            end loop;
            Pos := Pos + Natural (Last);
         end;
      end loop;
      SIO.Close (F);
      Status := Ok;
   exception
      when others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         Free_Bytes (Data);
         Status := IO_Error;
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
      when others =>
         if SIO.Is_Open (F) then
            SIO.Close (F);
         end if;
         Status := IO_Error;
   end Write_Entire_File;

   procedure Open_WAV
     (W           : in out WAV_Writer;
      Path        : String;
      Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Status      : out Status_Code)
   is
      Hdr : Byte_Array (0 .. PSX.Output.WAV.WAV_Header_Size - 1);
      St  : Status_Code;
   begin
      if W.Opened then
         Close_WAV (W, St);
      end if;
      SIO.Create (W.File, SIO.Out_File, Path);
      W.Opened      := True;
      W.Sample_Rate := Sample_Rate;
      W.Channels    := Channels;
      W.Data_Bytes  := 0;

      PSX.Output.WAV.Write_Header (Sample_Rate, Channels, 0, Hdr, St);
      Write_Raw_Bytes (W.File, Hdr, Hdr'Length);
      Status := Ok;
   exception
      when others =>
         if SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.Opened := False;
         Status   := IO_Error;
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
      if not W.Opened then
         Status := IO_Error;
         return;
      end if;
      if Count = 0 then
         Status := Ok;
         return;
      end if;
      Buf := new Byte_Array (0 .. Natural'Max (1, Count * 2) - 1);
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
      when others =>
         Free_Bytes (Buf);
         Status := IO_Error;
   end Write_WAV_Samples;

   procedure Close_WAV (W : in out WAV_Writer; Status : out Status_Code) is
      Hdr : Byte_Array (0 .. PSX.Output.WAV.WAV_Header_Size - 1);
      St  : Status_Code;
   begin
      if not W.Opened then
         Status := Ok;
         return;
      end if;
      PSX.Output.WAV.Write_Header (W.Sample_Rate, W.Channels, W.Data_Bytes, Hdr, St);
      SIO.Set_Index (W.File, 1);
      Write_Raw_Bytes (W.File, Hdr, Hdr'Length);
      SIO.Close (W.File);
      W.Opened := False;
      Status   := Ok;
   exception
      when others =>
         if SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.Opened := False;
         Status   := IO_Error;
   end Close_WAV;

   procedure Open_AVI
     (W      : in out AVI_Writer;
      Path   : String;
      Params : PSX.Output.AVI.AVI_Params;
      Status : out Status_Code)
   is
      Hdr  : Byte_Array (0 .. PSX.Output.AVI.Max_AVI_Header_Size - 1);
      Used : Natural;
      St   : Status_Code;
   begin
      if W.Opened then
         Close_AVI (W, St);
      end if;
      SIO.Create (W.File, SIO.Out_File, Path);
      W.Opened      := True;
      W.Params      := Params;
      W.Frame_Count := 0;
      W.Audio_Bytes := 0;
      W.Movi_Bytes  := 0;
      W.Index_List.Clear;

      PSX.Output.AVI.Write_Headers (Params, 0, 0, 0, 0, Hdr, Used, St);
      Write_Raw_Bytes (W.File, Hdr, Used);
      Status := Ok;
   exception
      when others =>
         if SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.Opened := False;
         Status   := IO_Error;
   end Open_AVI;

   procedure Write_Chunk
     (W        : in out AVI_Writer;
      Is_Video : Boolean;
      Payload  : Byte_Array;
      Len      : Natural)
   is
      Ch_Hdr : Byte_Array (0 .. 7);
      Pad    : constant Byte_Array (0 .. 0) := (0 => 0);
      Offset : constant U32 := W.Movi_Bytes + 4; -- offset relative to 'movi'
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

      W.Movi_Bytes := W.Movi_Bytes + 8 + U32 (Len);
      if (Len mod 2) = 1 then
         Write_Raw_Bytes (W.File, Pad, 1);
         W.Movi_Bytes := W.Movi_Bytes + 1;
      end if;

      W.Index_List.Append
        ((Is_Video    => Is_Video,
          Movi_Offset => Offset,
          Chunk_Size  => U32 (Len)));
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
      BGR := new Byte_Array
        (0 .. PSX.Output.AVI.RGB24_Frame_Bytes (W.Params.Width, W.Params.Height) - 1);
      PSX.Output.AVI.Convert_RGB24_To_AVI_BGR24
        (W.Params.Width, W.Params.Height, RGB, BGR.all, Used, St);
      if St /= Ok then
         Free_Bytes (BGR);
         Status := St;
         return;
      end if;
      Write_Chunk (W, True, BGR.all, Used);
      Free_Bytes (BGR);
      W.Frame_Count := W.Frame_Count + 1;
      Status        := Ok;
   exception
      when others =>
         Free_Bytes (BGR);
         Status := IO_Error;
   end Write_AVI_Video_RGB24;

   procedure Write_AVI_Video_Encoded
     (W       : in out AVI_Writer;
      Payload : Byte_Array;
      Status  : out Status_Code)
   is
   begin
      if not W.Opened then
         Status := IO_Error;
         return;
      end if;
      Write_Chunk (W, True, Payload, Payload'Length);
      W.Frame_Count := W.Frame_Count + 1;
      Status        := Ok;
   exception
      when others =>
         Status := IO_Error;
   end Write_AVI_Video_Encoded;

   procedure Write_AVI_Audio_PCM16
     (W       : in out AVI_Writer;
      Samples : I16_Array;
      Count   : Natural;
      Status  : out Status_Code)
   is
      Buf  : Byte_Array_Access := null;
      Used : Natural;
      St   : Status_Code;
   begin
      if not W.Opened then
         Status := IO_Error;
         return;
      end if;
      if Count = 0 then
         Status := Ok;
         return;
      end if;
      Buf := new Byte_Array (0 .. Natural'Max (1, Count * 2) - 1);
      PSX.Output.WAV.Serialize_PCM16 (Samples, Count, Buf.all, Used, St);
      if St /= Ok then
         Free_Bytes (Buf);
         Status := St;
         return;
      end if;
      Write_Chunk (W, False, Buf.all, Used);
      Free_Bytes (Buf);
      W.Audio_Bytes := W.Audio_Bytes + U32 (Used);
      Status        := Ok;
   exception
      when others =>
         Free_Bytes (Buf);
         Status := IO_Error;
   end Write_AVI_Audio_PCM16;

   procedure Close_AVI (W : in out AVI_Writer; Status : out Status_Code) is
      Idx_Count : constant Natural := Natural (W.Index_List.Length);
      Idx_Bytes : constant U32 := U32 (Idx_Count) * 16;
      Idx_Hdr   : Byte_Array (0 .. 7);
      Ent       : Byte_Array (0 .. 15);
      Hdr       : Byte_Array (0 .. PSX.Output.AVI.Max_AVI_Header_Size - 1);
      Used      : Natural;
      St        : Status_Code;
   begin
      if not W.Opened then
         Status := Ok;
         return;
      end if;

      --  Append idx1 chunk at end of movi
      if Idx_Count > 0 then
         Idx_Hdr (0) := Character'Pos ('i');
         Idx_Hdr (1) := Character'Pos ('d');
         Idx_Hdr (2) := Character'Pos ('x');
         Idx_Hdr (3) := Character'Pos ('1');
         PSX.Endian.Write_U32_LE (Idx_Hdr, 4, Idx_Bytes);
         Write_Raw_Bytes (W.File, Idx_Hdr, 8);
         for I in 0 .. Idx_Count - 1 loop
            declare
               R : constant Idx1_Rec := W.Index_List.Element (I);
            begin
               PSX.Output.AVI.Format_Index_Entry (R.Is_Video, R.Movi_Offset, R.Chunk_Size, Ent);
               Write_Raw_Bytes (W.File, Ent, 16);
            end;
         end loop;
      end if;

      --  Backpatch RIFF/AVI headers at file start
      PSX.Output.AVI.Write_Headers
        (P            => W.Params,
         Total_Frames => W.Frame_Count,
         Audio_Bytes  => W.Audio_Bytes,
         Movi_Bytes   => W.Movi_Bytes,
         Idx1_Bytes   => Idx_Bytes,
         Out_Buf      => Hdr,
         Bytes_Used   => Used,
         Status       => St);
      SIO.Set_Index (W.File, 1);
      Write_Raw_Bytes (W.File, Hdr, Used);
      SIO.Close (W.File);
      W.Opened := False;
      W.Index_List.Clear;
      Status := Ok;
   exception
      when others =>
         if SIO.Is_Open (W.File) then
            SIO.Close (W.File);
         end if;
         W.Opened := False;
         Status   := IO_Error;
   end Close_AVI;

end PSX.IO.Files;