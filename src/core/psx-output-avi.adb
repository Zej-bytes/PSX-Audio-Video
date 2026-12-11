with PSX.Endian;

package body PSX.Output.AVI
  with SPARK_Mode => On
is
   procedure Put_FourCC
     (Buf    : in out Byte_Array;
      Offset : Natural;
      C0, C1, C2, C3 : Character)
     with Global => null,
          Pre    => Buf'First = 0
                    and then Buf'Length >= 4
                    and then Offset <= Buf'Length - 4
   is
   begin
      Buf (Offset)     := Character'Pos (C0);
      Buf (Offset + 1) := Character'Pos (C1);
      Buf (Offset + 2) := Character'Pos (C2);
      Buf (Offset + 3) := Character'Pos (C3);
   end Put_FourCC;

   procedure Write_RIFF_And_AVIH
     (P            : AVI_Params;
      Riff_Payload : U32;
      Hdrl_Size    : U32;
      AVIH_Frames  : U32;
      Out_Buf      : in out Byte_Array)
     with Global => null,
          Pre    => Out_Buf'First = 0 and then Out_Buf'Length >= 88
   is
      Frame_Bytes     : constant U32 := U32 (RGB24_Frame_Bytes (P.Width, P.Height));
      US_Per_Frame_64 : constant U64 :=
        (U64 (1_000_000) * U64 (P.FPS_Den)) / U64 (P.FPS_Num);
      US_Per_Frame    : constant U32 :=
        (if US_Per_Frame_64 > U64 (U32'Last) then U32'Last else U32 (US_Per_Frame_64));
      Streams_Cnt     : constant U32 := (if P.Has_Audio then 2 else 1);
      Max_BPS_64      : constant U64 :=
        (U64 (Frame_Bytes) * U64 (P.FPS_Num)) / U64 (P.FPS_Den);
      Max_BPS         : constant U32 :=
        (if Max_BPS_64 > U64 (U32'Last) then U32'Last else U32 (Max_BPS_64));
   begin
      --  0: RIFF <size> AVI
      Put_FourCC (Out_Buf, 0, 'R', 'I', 'F', 'F');
      PSX.Endian.Write_U32_LE (Out_Buf, 4, Riff_Payload);
      Put_FourCC (Out_Buf, 8, 'A', 'V', 'I', ' ');

      --  12: LIST <Hdrl_Size> hdrl
      Put_FourCC (Out_Buf, 12, 'L', 'I', 'S', 'T');
      PSX.Endian.Write_U32_LE (Out_Buf, 16, Hdrl_Size);
      Put_FourCC (Out_Buf, 20, 'h', 'd', 'r', 'l');

      --  24: avih (56 bytes payload => 64 bytes total, ends at 88)
      Put_FourCC (Out_Buf, 24, 'a', 'v', 'i', 'h');
      PSX.Endian.Write_U32_LE (Out_Buf, 28, 56);
      PSX.Endian.Write_U32_LE (Out_Buf, 32, US_Per_Frame);
      PSX.Endian.Write_U32_LE (Out_Buf, 36, Max_BPS);
      PSX.Endian.Write_U32_LE (Out_Buf, 40, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 44, 16#0000_0110#); -- AVIF_HASINDEX | AVIF_ISINTERLEAVED
      PSX.Endian.Write_U32_LE (Out_Buf, 48, AVIH_Frames);
      PSX.Endian.Write_U32_LE (Out_Buf, 52, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 56, Streams_Cnt);
      PSX.Endian.Write_U32_LE (Out_Buf, 60, Frame_Bytes);
      PSX.Endian.Write_U32_LE (Out_Buf, 64, U32 (P.Width));
      PSX.Endian.Write_U32_LE (Out_Buf, 68, U32 (P.Height));
   end Write_RIFF_And_AVIH;

   procedure Write_Video_STRL_Core
     (P              : AVI_Params;
      Strl_List_Size : U32;
      Vid_Length     : U32;
      Out_Buf        : in out Byte_Array)
     with Global => null,
          Pre    => Out_Buf'First = 0 and then Out_Buf'Length >= 212
   is
      Frame_Bytes : constant U32 := U32 (RGB24_Frame_Bytes (P.Width, P.Height));
   begin
      --  88: LIST <Strl_List_Size> strl (base prefix = 124 bytes, ends at 212)
      Put_FourCC (Out_Buf, 88, 'L', 'I', 'S', 'T');
      PSX.Endian.Write_U32_LE (Out_Buf, 92, Strl_List_Size);
      Put_FourCC (Out_Buf, 96, 's', 't', 'r', 'l');

      --  100: strh (56B payload => 64B, ends at 164)
      Put_FourCC (Out_Buf, 100, 's', 't', 'r', 'h');
      PSX.Endian.Write_U32_LE (Out_Buf, 104, 56);
      Put_FourCC (Out_Buf, 108, 'v', 'i', 'd', 's');
      if P.Codec = Codec_MJPG then
         Put_FourCC (Out_Buf, 112, 'M', 'J', 'P', 'G');
      else
         Put_FourCC (Out_Buf, 112, 'D', 'I', 'B', ' ');
      end if;
      PSX.Endian.Write_U32_LE (Out_Buf, 116, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 120, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 124, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 128, U32 (P.FPS_Den));
      PSX.Endian.Write_U32_LE (Out_Buf, 132, U32 (P.FPS_Num));
      PSX.Endian.Write_U32_LE (Out_Buf, 136, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 140, Vid_Length);
      PSX.Endian.Write_U32_LE (Out_Buf, 144, Frame_Bytes);
      PSX.Endian.Write_U32_LE (Out_Buf, 148, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 152, 0);
      PSX.Endian.Write_U16_LE (Out_Buf, 160, U16 (P.Width));
      PSX.Endian.Write_U16_LE (Out_Buf, 162, U16 (P.Height));

      --  164: strf BITMAPINFOHEADER (40B payload => 48B, ends at 212)
      Put_FourCC (Out_Buf, 164, 's', 't', 'r', 'f');
      PSX.Endian.Write_U32_LE (Out_Buf, 168, 40);
      PSX.Endian.Write_U32_LE (Out_Buf, 172, 40);
      PSX.Endian.Write_U32_LE (Out_Buf, 176, U32 (P.Width));
      PSX.Endian.Write_U32_LE (Out_Buf, 180, U32 (P.Height));
      PSX.Endian.Write_U16_LE (Out_Buf, 184, 1);
      PSX.Endian.Write_U16_LE (Out_Buf, 186, 24);
      if P.Codec = Codec_MJPG then
         Put_FourCC (Out_Buf, 188, 'M', 'J', 'P', 'G');
      else
         PSX.Endian.Write_U32_LE (Out_Buf, 188, 0); -- BI_RGB
      end if;
      PSX.Endian.Write_U32_LE (Out_Buf, 192, Frame_Bytes);
   end Write_Video_STRL_Core;

   procedure Write_Audio_STRL_Core
     (P              : AVI_Params;
      Strl_List_Size : U32;
      Audio_Samples  : U32;
      Offset         : Natural;
      Out_Buf        : in out Byte_Array)
     with Global => null,
          Pre    => Out_Buf'First = 0
                    and then Out_Buf'Length >= 116
                    and then Offset <= Out_Buf'Length - 116
   is
      Block_Align : constant U16 := U16 (P.Channels) * 2;
   begin
      --  LIST <Strl_List_Size> strl (audio prefix = 116 bytes)
      Put_FourCC (Out_Buf, Offset, 'L', 'I', 'S', 'T');
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 4, Strl_List_Size);
      Put_FourCC (Out_Buf, Offset + 8, 's', 't', 'r', 'l');

      --  strh (64 bytes, Offset+12 .. Offset+75)
      Put_FourCC (Out_Buf, Offset + 12, 's', 't', 'r', 'h');
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 16, 56);
      Put_FourCC (Out_Buf, Offset + 20, 'a', 'u', 'd', 's');
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 24, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 40, U32 (Block_Align));
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 44, U32 (P.Sample_Rate) * U32 (Block_Align));
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 52, Audio_Samples);
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 56, U32 (P.Sample_Rate) * U32 (Block_Align) / 2);
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 64, U32 (Block_Align));

      --  strf WAVEFORMATEX (16B PCM payload => 24B) + 16B JUNK padding
      Put_FourCC (Out_Buf, Offset + 76, 's', 't', 'r', 'f');
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 80, 16);
      PSX.Endian.Write_U16_LE (Out_Buf, Offset + 84, 1); -- WAVE_FORMAT_PCM
      PSX.Endian.Write_U16_LE (Out_Buf, Offset + 86, U16 (P.Channels));
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 88, U32 (P.Sample_Rate));
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 92, U32 (P.Sample_Rate) * U32 (Block_Align));
      PSX.Endian.Write_U16_LE (Out_Buf, Offset + 96, Block_Align);
      PSX.Endian.Write_U16_LE (Out_Buf, Offset + 98, 16);

      Put_FourCC (Out_Buf, Offset + 100, 'J', 'U', 'N', 'K');
      PSX.Endian.Write_U32_LE (Out_Buf, Offset + 104, 8);
   end Write_Audio_STRL_Core;

   procedure Write_Indx_Slot
     (Is_Video    : Boolean;
      Entries     : Super_Index_Array;
      Entry_Count : Super_Index_Count;
      Offset      : Natural;
      Out_Buf     : in out Byte_Array)
     with Global => null,
          Pre    => Out_Buf'First = 0
                    and then Out_Buf'Length >= OpenDML_Indx_Slot_Bytes
                    and then Offset <= Out_Buf'Length - OpenDML_Indx_Slot_Bytes
                    and then Entries'First = 0
                    and then Entry_Count <= Entries'Length
   is
   begin
      if Entry_Count = 0 then
         Put_FourCC (Out_Buf, Offset, 'J', 'U', 'N', 'K');
         PSX.Endian.Write_U32_LE (Out_Buf, Offset + 4, U32 (OpenDML_Indx_Slot_Bytes - 8));
         return;
      end if;

      declare
         Payload_Len : constant Natural := 24 + Entry_Count * 16;
         Indx_Total  : constant Natural := 8 + Payload_Len;
      begin
         Put_FourCC (Out_Buf, Offset, 'i', 'n', 'd', 'x');
         PSX.Endian.Write_U32_LE (Out_Buf, Offset + 4, U32 (Payload_Len));
         PSX.Endian.Write_U16_LE (Out_Buf, Offset + 8, 4); -- wLongsPerEntry
         Out_Buf (Offset + 10) := 0;                       -- bIndexSubType
         Out_Buf (Offset + 11) := 0;                       -- AVI_INDEX_OF_INDEXES
         PSX.Endian.Write_U32_LE (Out_Buf, Offset + 12, U32 (Entry_Count));
         if Is_Video then
            Put_FourCC (Out_Buf, Offset + 16, '0', '0', 'd', 'c');
         else
            Put_FourCC (Out_Buf, Offset + 16, '0', '1', 'w', 'b');
         end if;

         for I in 0 .. Entry_Count - 1 loop
            declare
               E_Off : constant Natural := Offset + 32 + I * 16;
            begin
               PSX.Endian.Write_U32_LE
                 (Out_Buf, E_Off, U32 (Entries (I).Chunk_Offset and 16#FFFF_FFFF#));
               PSX.Endian.Write_U32_LE
                 (Out_Buf, E_Off + 4, U32 (Shift_Right (Entries (I).Chunk_Offset, 32)));
               PSX.Endian.Write_U32_LE (Out_Buf, E_Off + 8, Entries (I).Chunk_Size);
               PSX.Endian.Write_U32_LE (Out_Buf, E_Off + 12, Entries (I).Duration);
            end;
         end loop;

         if Indx_Total < OpenDML_Indx_Slot_Bytes then
            declare
               Rem_Bytes : constant Natural := OpenDML_Indx_Slot_Bytes - Indx_Total;
            begin
               Put_FourCC (Out_Buf, Offset + Indx_Total, 'J', 'U', 'N', 'K');
               PSX.Endian.Write_U32_LE (Out_Buf, Offset + Indx_Total + 4, U32 (Rem_Bytes - 8));
            end;
         end if;
      end;
   end Write_Indx_Slot;

   procedure Write_Headers
     (P             : AVI_Params;
      Total_Frames  : U32;
      Audio_Bytes   : U32;
      Movi_Bytes    : U32;
      Idx1_Bytes    : U32;
      Out_Buf       : out Byte_Array;
      Bytes_Used    : out Natural;
      Status        : out Status_Code)
   is
      Hdr_Len       : constant Positive := Header_Size (P);
      Block_Align   : constant U16 := U16 (P.Channels) * 2;
      Audio_Samples : constant U32 := Audio_Bytes / U32 (Block_Align);
      Hdrl_Size     : constant U32 := (if P.Has_Audio then 308 else 192);
      Movi_List_Sz  : constant U32 :=
        (if Movi_Bytes <= U32'Last - 4 then Movi_Bytes + 4 else U32'Last);
      Idx1_Total    : constant U32 :=
        (if Idx1_Bytes > 0 and then Idx1_Bytes <= U32'Last - 8 then Idx1_Bytes + 8 else 0);
      Riff_Payload  : U64;
      Pos           : Natural;
   begin
      Out_Buf    := (others => 0);
      Bytes_Used := 0;

      if Out_Buf'Length < Hdr_Len then
         Status := Buffer_Too_Small;
         return;
      end if;

      Riff_Payload := U64 (Hdr_Len - 8) + U64 (Movi_Bytes) + U64 (Idx1_Total);
      if Riff_Payload > U64 (U32'Last) then
         Riff_Payload := U64 (U32'Last);
      end if;

      Write_RIFF_And_AVIH (P, U32 (Riff_Payload), Hdrl_Size, Total_Frames, Out_Buf);
      Write_Video_STRL_Core (P, 116, Total_Frames, Out_Buf);
      Pos := 212;

      if P.Has_Audio then
         Write_Audio_STRL_Core (P, 108, Audio_Samples, Pos, Out_Buf);
         Pos := Pos + 116; -- 328
      end if;

      --  LIST <Movi_List_Sz> movi (12 bytes -> ends at 224 or 340)
      Put_FourCC (Out_Buf, Pos, 'L', 'I', 'S', 'T');
      PSX.Endian.Write_U32_LE (Out_Buf, Pos + 4, Movi_List_Sz);
      Put_FourCC (Out_Buf, Pos + 8, 'm', 'o', 'v', 'i');
      Pos := Pos + 12;

      Bytes_Used := Pos;
      Status     := Ok;
   end Write_Headers;

   procedure Write_OpenDML_Headers
     (P                 : AVI_Params;
      Riff0_Frames      : U32;
      Total_Frames      : U32;
      Audio_Bytes       : U64;
      Riff0_Movi_Bytes  : U32;
      Riff0_Idx1_Bytes  : U32;
      Video_Super       : Super_Index_Array;
      Video_Super_Count : Super_Index_Count;
      Audio_Super       : Super_Index_Array;
      Audio_Super_Count : Super_Index_Count;
      Out_Buf           : out Byte_Array;
      Bytes_Used        : out Natural;
      Status            : out Status_Code)
   is
      Hdr_Len          : constant Positive := OpenDML_Header_Size (P);
      Block_Align      : constant U16 := U16 (P.Channels) * 2;
      Audio_Samples_64 : constant U64 := Audio_Bytes / U64 (Block_Align);
      Audio_Samples    : constant U32 :=
        (if Audio_Samples_64 > U64 (U32'Last) then U32'Last else U32 (Audio_Samples_64));
      Hdrl_Size        : constant U32 :=
        (if P.Has_Audio
         then 308 + 2 * U32 (OpenDML_Indx_Slot_Bytes) + U32 (OpenDML_List_Bytes)
         else 192 + U32 (OpenDML_Indx_Slot_Bytes) + U32 (OpenDML_List_Bytes));
      Movi_List_Sz     : constant U32 :=
        (if Riff0_Movi_Bytes <= U32'Last - 4 then Riff0_Movi_Bytes + 4 else U32'Last);
      Idx1_Total       : constant U32 :=
        (if Riff0_Idx1_Bytes > 0 and then Riff0_Idx1_Bytes <= U32'Last - 8
         then Riff0_Idx1_Bytes + 8 else 0);
      Riff_Payload     : U64;
      Pos              : Natural;
   begin
      Out_Buf    := (others => 0);
      Bytes_Used := 0;

      if Out_Buf'Length < Hdr_Len then
         Status := Buffer_Too_Small;
         return;
      end if;

      Riff_Payload := U64 (Hdr_Len - 8) + U64 (Riff0_Movi_Bytes) + U64 (Idx1_Total);
      if Riff_Payload > U64 (U32'Last) then
         Riff_Payload := U64 (U32'Last);
      end if;

      Write_RIFF_And_AVIH (P, U32 (Riff_Payload), Hdrl_Size, Riff0_Frames, Out_Buf);
      Write_Video_STRL_Core (P, U32 (116 + OpenDML_Indx_Slot_Bytes), Total_Frames, Out_Buf);
      Pos := 212;

      Write_Indx_Slot (True, Video_Super, Video_Super_Count, Pos, Out_Buf);
      Pos := Pos + OpenDML_Indx_Slot_Bytes;

      if P.Has_Audio then
         Write_Audio_STRL_Core
           (P, U32 (108 + OpenDML_Indx_Slot_Bytes), Audio_Samples, Pos, Out_Buf);
         Pos := Pos + 116;
         Write_Indx_Slot (False, Audio_Super, Audio_Super_Count, Pos, Out_Buf);
         Pos := Pos + OpenDML_Indx_Slot_Bytes;
      end if;

      --  LIST 260 'odml' -> 'dmlh' 248 bytes (total frames across all RIFF sections)
      Put_FourCC (Out_Buf, Pos, 'L', 'I', 'S', 'T');
      PSX.Endian.Write_U32_LE (Out_Buf, Pos + 4, 260);
      Put_FourCC (Out_Buf, Pos + 8, 'o', 'd', 'm', 'l');
      Put_FourCC (Out_Buf, Pos + 12, 'd', 'm', 'l', 'h');
      PSX.Endian.Write_U32_LE (Out_Buf, Pos + 16, 248);
      PSX.Endian.Write_U32_LE (Out_Buf, Pos + 20, Total_Frames);
      Pos := Pos + OpenDML_List_Bytes;

      --  LIST <Movi_List_Sz> movi
      Put_FourCC (Out_Buf, Pos, 'L', 'I', 'S', 'T');
      PSX.Endian.Write_U32_LE (Out_Buf, Pos + 4, Movi_List_Sz);
      Put_FourCC (Out_Buf, Pos + 8, 'm', 'o', 'v', 'i');
      Pos := Pos + 12;

      Bytes_Used := Pos;
      Status     := Ok;
   end Write_OpenDML_Headers;

   procedure Write_AVIX_Headers
     (Movi_Bytes : U32;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
   is
      Movi_List_Sz : constant U32 :=
        (if Movi_Bytes <= U32'Last - 4 then Movi_Bytes + 4 else U32'Last);
      Riff_Payload : constant U32 :=
        (if Movi_Bytes <= U32'Last - 16 then Movi_Bytes + 16 else U32'Last);
   begin
      Out_Buf    := (others => 0);
      Bytes_Used := 0;

      if Out_Buf'Length < AVIX_Header_Size then
         Status := Buffer_Too_Small;
         return;
      end if;

      Put_FourCC (Out_Buf, 0, 'R', 'I', 'F', 'F');
      PSX.Endian.Write_U32_LE (Out_Buf, 4, Riff_Payload);
      Put_FourCC (Out_Buf, 8, 'A', 'V', 'I', 'X');
      Put_FourCC (Out_Buf, 12, 'L', 'I', 'S', 'T');
      PSX.Endian.Write_U32_LE (Out_Buf, 16, Movi_List_Sz);
      Put_FourCC (Out_Buf, 20, 'm', 'o', 'v', 'i');

      Bytes_Used := AVIX_Header_Size;
      Status     := Ok;
   end Write_AVIX_Headers;

   procedure Convert_RGB24_To_AVI_BGR24
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      RGB_In     : Byte_Array;
      BGR_Out    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
   is
      Stride   : constant Positive := Row_Stride_24 (Width);
      Out_Need : constant Natural  := Stride * Height;
      In_Need  : constant Natural  := Width * Height * 3;
   begin
      BGR_Out    := (others => 0);
      Bytes_Used := 0;

      if RGB_In'Length < In_Need then
         Status := Truncated_Input;
         return;
      end if;
      if BGR_Out'Length < Out_Need then
         Status := Buffer_Too_Small;
         return;
      end if;

      for Y in 0 .. Height - 1 loop
         declare
            Src_Row : constant Natural := (Height - 1 - Y) * Width * 3;
            Dst_Row : constant Natural := Y * Stride;
         begin
            for X in 0 .. Width - 1 loop
               declare
                  S : constant Natural := Src_Row + X * 3;
                  D : constant Natural := Dst_Row + X * 3;
               begin
                  BGR_Out (D)     := RGB_In (S + 2);
                  BGR_Out (D + 1) := RGB_In (S + 1);
                  BGR_Out (D + 2) := RGB_In (S);
               end;
            end loop;
         end;
      end loop;

      Bytes_Used := Out_Need;
      Status     := Ok;
   end Convert_RGB24_To_AVI_BGR24;

   procedure Format_Index_Entry
     (Is_Video    : Boolean;
      Movi_Offset : U32;
      Chunk_Size  : U32;
      Out_Entry   : out Byte_Array)
   is
   begin
      Out_Entry := (others => 0);
      if Is_Video then
         Put_FourCC (Out_Entry, 0, '0', '0', 'd', 'c');
      else
         Put_FourCC (Out_Entry, 0, '0', '1', 'w', 'b');
      end if;
      PSX.Endian.Write_U32_LE (Out_Entry, 4, 16#0000_0010#); -- AVIIF_KEYFRAME
      PSX.Endian.Write_U32_LE (Out_Entry, 8, Movi_Offset);
      PSX.Endian.Write_U32_LE (Out_Entry, 12, Chunk_Size);
   end Format_Index_Entry;

   procedure Format_Std_Index_Header
     (Is_Video    : Boolean;
      Entry_Count : U32;
      Base_Offset : U64;
      Out_Buf     : out Byte_Array)
   is
      Payload_Bytes : constant U32 := 24 + Entry_Count * U32 (Std_Index_Entry_Bytes);
   begin
      Out_Buf := (others => 0);
      if Is_Video then
         Put_FourCC (Out_Buf, 0, 'i', 'x', '0', '0');
      else
         Put_FourCC (Out_Buf, 0, 'i', 'x', '0', '1');
      end if;
      PSX.Endian.Write_U32_LE (Out_Buf, 4, Payload_Bytes);
      PSX.Endian.Write_U16_LE (Out_Buf, 8, 2); -- wLongsPerEntry
      Out_Buf (10) := 0;                       -- bIndexSubType
      Out_Buf (11) := 1;                       -- AVI_INDEX_OF_CHUNKS
      PSX.Endian.Write_U32_LE (Out_Buf, 12, Entry_Count);
      if Is_Video then
         Put_FourCC (Out_Buf, 16, '0', '0', 'd', 'c');
      else
         Put_FourCC (Out_Buf, 16, '0', '1', 'w', 'b');
      end if;
      PSX.Endian.Write_U32_LE (Out_Buf, 20, U32 (Base_Offset and 16#FFFF_FFFF#));
      PSX.Endian.Write_U32_LE (Out_Buf, 24, U32 (Shift_Right (Base_Offset, 32)));
      PSX.Endian.Write_U32_LE (Out_Buf, 28, 0);
   end Format_Std_Index_Header;

   procedure Format_Std_Index_Entry
     (Rel_Data_Offset : U32;
      Chunk_Size      : U32;
      Is_Keyframe     : Boolean;
      Out_Entry       : out Byte_Array)
   is
      Encoded_Size : constant U32 :=
        (if Is_Keyframe then Chunk_Size and 16#7FFF_FFFF# else Chunk_Size or 16#8000_0000#);
   begin
      Out_Entry := (others => 0);
      PSX.Endian.Write_U32_LE (Out_Entry, 0, Rel_Data_Offset);
      PSX.Endian.Write_U32_LE (Out_Entry, 4, Encoded_Size);
   end Format_Std_Index_Entry;

end PSX.Output.AVI;