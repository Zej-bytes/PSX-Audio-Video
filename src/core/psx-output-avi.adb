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
      Hdr_Len      : constant Positive := Header_Size (P);
      Frame_Bytes  : constant U32 := U32 (RGB24_Frame_Bytes (P.Width, P.Height));
      US_Per_Frame_64 : constant U64 :=
        (U64 (1_000_000) * U64 (P.FPS_Den)) / U64 (P.FPS_Num);
      US_Per_Frame    : constant U32 :=
        (if US_Per_Frame_64 > U64 (U32'Last) then U32'Last else U32 (US_Per_Frame_64));
      Streams_Cnt  : constant U32 := (if P.Has_Audio then 2 else 1);
      Block_Align  : constant U16 := U16 (P.Channels) * 2;
      Audio_Samples : constant U32 := Audio_Bytes / U32 (Block_Align);
      --  hdrl list content = 'hdrl'(4) + avih(64) + strl_vid(124) [+ strl_aud(116)]
      Hdrl_Size    : constant U32 := (if P.Has_Audio then 308 else 192);
      Movi_List_Sz : constant U32 :=
        (if Movi_Bytes <= U32'Last - 4 then Movi_Bytes + 4 else U32'Last);
      Idx1_Total   : constant U32 :=
        (if Idx1_Bytes > 0 and then Idx1_Bytes <= U32'Last - 8 then Idx1_Bytes + 8 else 0);
      Max_BPS_64   : constant U64 := U64 (Frame_Bytes) * U64 (P.FPS_Num);
      Max_BPS      : constant U32 :=
        (if Max_BPS_64 > U64 (U32'Last) then U32'Last else U32 (Max_BPS_64));
      Riff_Payload : U64;
      Pos          : Natural;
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

      --  0: RIFF <size> AVI
      Put_FourCC (Out_Buf, 0, 'R', 'I', 'F', 'F');
      PSX.Endian.Write_U32_LE (Out_Buf, 4, U32 (Riff_Payload));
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
      PSX.Endian.Write_U32_LE (Out_Buf, 48, Total_Frames);
      PSX.Endian.Write_U32_LE (Out_Buf, 52, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 56, Streams_Cnt);
      PSX.Endian.Write_U32_LE (Out_Buf, 60, Frame_Bytes);
      PSX.Endian.Write_U32_LE (Out_Buf, 64, U32 (P.Width));
      PSX.Endian.Write_U32_LE (Out_Buf, 68, U32 (P.Height));

      --  88: LIST 116 strl (video: 8 + 116 = 124 bytes, ends at 212)
      Put_FourCC (Out_Buf, 88, 'L', 'I', 'S', 'T');
      PSX.Endian.Write_U32_LE (Out_Buf, 92, 116);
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
      PSX.Endian.Write_U32_LE (Out_Buf, 116, 0);              -- flags
      PSX.Endian.Write_U32_LE (Out_Buf, 120, 0);              -- priority/lang
      PSX.Endian.Write_U32_LE (Out_Buf, 124, 0);              -- initial frames
      PSX.Endian.Write_U32_LE (Out_Buf, 128, U32 (P.FPS_Den)); -- scale
      PSX.Endian.Write_U32_LE (Out_Buf, 132, U32 (P.FPS_Num)); -- rate
      PSX.Endian.Write_U32_LE (Out_Buf, 136, 0);              -- start
      PSX.Endian.Write_U32_LE (Out_Buf, 140, Total_Frames);   -- length
      PSX.Endian.Write_U32_LE (Out_Buf, 144, Frame_Bytes);    -- suggested buffer
      PSX.Endian.Write_U32_LE (Out_Buf, 148, 0);              -- quality
      PSX.Endian.Write_U32_LE (Out_Buf, 152, 0);              -- sample size (0 = variable/frame)
      PSX.Endian.Write_U16_LE (Out_Buf, 160, U16 (P.Width));  -- rcFrame.right
      PSX.Endian.Write_U16_LE (Out_Buf, 162, U16 (P.Height)); -- rcFrame.bottom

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
      Pos := 212;

      if P.Has_Audio then
         --  212: LIST 108 strl (audio: 8 + 108 = 116 bytes, ends at 328)
         Put_FourCC (Out_Buf, Pos, 'L', 'I', 'S', 'T');
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 4, 108);
         Put_FourCC (Out_Buf, Pos + 8, 's', 't', 'r', 'l');

         --  strh (64 bytes, Pos+12 .. Pos+75)
         Put_FourCC (Out_Buf, Pos + 12, 's', 't', 'r', 'h');
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 16, 56);
         Put_FourCC (Out_Buf, Pos + 20, 'a', 'u', 'd', 's');
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 24, 0);
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 40, U32 (Block_Align)); -- scale
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 44, U32 (P.Sample_Rate) * U32 (Block_Align)); -- rate
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 52, Audio_Samples); -- length in samples
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 56, U32 (P.Sample_Rate) * U32 (Block_Align) / 2);
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 64, U32 (Block_Align)); -- sample size

         --  strf WAVEFORMATEX (18B payload + 2B pad? Standard 16B PCM + 2B cbSize = 18B;
         --  use 32B? Actually 16B PCM WAVEFORMATEX => 8 + 16 = 24B, wait:
         --  4 ('strl') + 64 ('strh') + 26 ('strf' 18B) = 94; let's use 18B + 22B? No:
         --  Keep exact math: 4 + 64 + (8 + 18) = 94, or 16B PCM: 4 + 64 + (8 + 16) = 92!
         --  Let's write 16B PCM WAVEFORMATEX + 16B JUNK padding so size = 4 + 64 + 24 + 16 = 108!)
         Put_FourCC (Out_Buf, Pos + 76, 's', 't', 'r', 'f');
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 80, 16);
         PSX.Endian.Write_U16_LE (Out_Buf, Pos + 84, 1); -- WAVE_FORMAT_PCM
         PSX.Endian.Write_U16_LE (Out_Buf, Pos + 86, U16 (P.Channels));
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 88, U32 (P.Sample_Rate));
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 92, U32 (P.Sample_Rate) * U32 (Block_Align));
         PSX.Endian.Write_U16_LE (Out_Buf, Pos + 96, Block_Align);
         PSX.Endian.Write_U16_LE (Out_Buf, Pos + 98, 16);

         Put_FourCC (Out_Buf, Pos + 100, 'J', 'U', 'N', 'K');
         PSX.Endian.Write_U32_LE (Out_Buf, Pos + 104, 8);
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
         PSX.Endian.Write_U32_LE (Out_Entry, 4, 16#0000_0010#); -- AVIIF_KEYFRAME
      else
         Put_FourCC (Out_Entry, 0, '0', '1', 'w', 'b');
         PSX.Endian.Write_U32_LE (Out_Entry, 4, 0);
      end if;
      PSX.Endian.Write_U32_LE (Out_Entry, 8, Movi_Offset);
      PSX.Endian.Write_U32_LE (Out_Entry, 12, Chunk_Size);
   end Format_Index_Entry;

end PSX.Output.AVI;