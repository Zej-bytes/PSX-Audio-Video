with PSX.Endian;
with PSX.Video.MDEC;
with PSX.Video.STR;

package body PSX.Video.Variants
  with SPARK_Mode => On
is
   --  Serial Experiments Lain uses a higher-detail custom quantization matrix
   Lain_Quant_Matrix : constant Quant_Matrix :=
     (2,  12, 14, 17, 20, 22, 24, 28,
      12, 14, 17, 19, 22, 24, 28, 31,
      14, 17, 20, 22, 24, 28, 29, 33,
      17, 19, 22, 24, 26, 29, 32, 35,
      18, 22, 24, 26, 28, 31, 35, 42,
      22, 24, 26, 28, 31, 35, 42, 50,
      22, 24, 26, 29, 33, 40, 48, 58,
      24, 26, 30, 33, 40, 48, 58, 70);

   --  Game-specific sector header signatures
   AKAO_Magic_BE       : constant U32 := 16#414B_414F#; -- Square "AKAO" audio header
   FF8_Magic_SMJ1_BE   : constant U32 := 16#534D_4A01#; -- Real FF8 video sector ("SMJ\x01")
   FF8_Magic_SMJ0_BE   : constant U32 := 16#534D_4A00#; -- FF8 audio sector variant ("SMJ\x00")
   FF8_Magic_SMN1_BE   : constant U32 := 16#534D_4E01#; -- Real FF8 left audio sector ("SMN\x01")
   FF8_Magic_SMR1_BE   : constant U32 := 16#534D_5201#; -- Real FF8 right audio sector ("SMR\x01")
   FF8_Magic_BE        : constant U32 := 16#534D_4A50#; -- Synthetic/Square "SMJP"
   FF9_Real_Magic_LE   : constant U32 := 16#0008_0160#; -- Real FF9 multiplexed sector (chunks 0..1 audio)
   FF9_Video_Magic_LE  : constant U32 := 16#0001_0160#; -- FF9 multiplexed video / CC audio
   FF9_Audio_Magic_LE  : constant U32 := 16#0002_0160#; -- FF9 synthetic AKAO/SPU audio
   CC_Audio_0_LE       : constant U32 := 16#0000_0160#; -- Chrono Cross / Legend of Mana audio
   CC_Audio_2_LE       : constant U32 := 16#0100_0160#;
   CC_Audio_3_LE       : constant U32 := 16#0101_0160#;
   CC_Magic_LE         : constant U32 := 16#8001_0161#; -- Chrono Cross video variant
   Lain_Magic_LE       : constant U32 := 16#8001_0162#; -- Lain custom STR video
   Crusader_Magic_BE   : constant U32 := 16#4D44_4543#; -- "MDEC"
   Policenauts_Magic   : constant U32 := 16#504F_4C49#; -- "POLI"

   function Variant_Short_Name (V : Video_Variant) return String is
   begin
      case V is
         when Variant_Standard_STR => return "STR";
         when Variant_FF7          => return "FF7";
         when Variant_FF8          => return "FF8";
         when Variant_FF9          => return "FF9";
         when Variant_Chrono_Cross => return "ChronoCross";
         when Variant_Lain         => return "Lain";
         when Variant_Crusader     => return "Crusader";
         when Variant_Policenauts  => return "Policenauts";
      end case;
   end Variant_Short_Name;

   function Variant_Quant_Matrix (V : Video_Variant) return Quant_Matrix is
   begin
      if V = Variant_Lain then
         return Lain_Quant_Matrix;
      else
         return PSX.Video.MDEC.Default_Quant_Matrix;
      end if;
   end Variant_Quant_Matrix;

   function Valid_Dims (W, H : U16) return Boolean is
     (Natural (W) >= 16 and then Natural (W) <= Max_Video_Width
      and then Natural (H) >= 16 and then Natural (H) <= Max_Video_Height)
     with Global => null;

   procedure Identify_Sector
     (Sector_Data : Byte_Array;
      Info        : out Variant_Sector_Info)
   is
      Std_Hdr : PSX.Video.STR.STR_Sector_Header;
      St      : Status_Code;
      M_LE    : U32;
      M_BE    : U32;
      W_Raw   : U16;
      H_Raw   : U16;
      C_Idx   : U16;
      C_Cnt   : U16;
      BS_Hdr  : PSX.Video.BS.BS_Header;
   begin
      Info := (others => <>);
      if Sector_Data'Length < 48 then
         return;
      end if;

      --  1. Check Standard STR (and FF7 camera-STR sub-variant)
      PSX.Video.STR.Parse_Sector_Header (Sector_Data, Std_Hdr, St);
      if St = Ok then
         Info.Kind           := Sec_Video_Chunk;
         Info.Chunk_Index    := Std_Hdr.Chunk_Index;
         Info.Chunk_Count    := Std_Hdr.Chunk_Count;
         Info.Frame_Number   := Std_Hdr.Frame_Number;
         Info.Width          := Std_Hdr.Width;
         Info.Height         := Std_Hdr.Height;
         Info.BS_Hdr         := Std_Hdr.BS_Hdr;
         Info.Payload_Offset := PSX.Video.STR.STR_Header_Size;
         Info.Payload_Len    :=
           Natural'Min (Sector_Data'Length - PSX.Video.STR.STR_Header_Size,
                        PSX.Video.STR.STR_Chunk_Payload);

         --  FF7 camera-enabled FMVs embed a non-zero camera marker at bytes 28..31
         --  with 320x224 or 320x160 resolution
         if PSX.Endian.Read_U32_LE (Sector_Data, 28) = 16#0000_0028#
           and then Std_Hdr.Width = 320
           and then (Std_Hdr.Height = 224 or else Std_Hdr.Height = 160)
         then
            Info.Variant := Variant_FF7;
         else
            Info.Variant := Variant_Standard_STR;
         end if;
         return;
      end if;

      M_LE := PSX.Endian.Read_U32_LE (Sector_Data, 0);
      M_BE := PSX.Endian.Read_U32_BE (Sector_Data, 0);

      --  2a. Real Final Fantasy VIII ("SMJ\x01" video / "SMN\x01" left & "SMR\x01" right audio)
      --  Audio sector layout (Mode 2 Form 1, 2048 bytes):
      --    0..3:   "SMN\x01" (left) or "SMR\x01" (right) [or "SMJ\x00"]
      --    4:      sector index in frame (0 = left, 1 = right)
      --    5:      total sectors in frame minus 1 (9 for video+audio, 1 for audio-only)
      --    6..7:   frame number (U16 LE)
      --    256..259: "AKAO"
      --    288..291: audio byte length (U32 LE, typically 1680 = 105 SPU-ADPCM blocks)
      --    368..2047: raw SPU-ADPCM data (44100 Hz)
      if M_BE = FF8_Magic_SMN1_BE
        or else M_BE = FF8_Magic_SMR1_BE
        or else M_BE = FF8_Magic_SMJ0_BE
        or else (Sector_Data (0) = Character'Pos ('S')
                 and then Sector_Data (1) = Character'Pos ('M')
                 and then Sector_Data (4) <= 1
                 and then Sector_Data'Length >= 368
                 and then PSX.Endian.Read_U32_BE (Sector_Data, 256) = AKAO_Magic_BE)
      then
         declare
            Ch_Idx : constant Natural :=
              (if M_BE = FF8_Magic_SMN1_BE then 0
               elsif M_BE = FF8_Magic_SMR1_BE then 1
               else Natural (Sector_Data (4) and 1));
            Frm_Num : constant U32 := U32 (PSX.Endian.Read_U16_LE (Sector_Data, 6));
            Pay_Off : Natural := 0;
            Pay_Len : Natural := 0;
         begin
            if Sector_Data'Length >= 368
              and then PSX.Endian.Read_U32_BE (Sector_Data, 256) = AKAO_Magic_BE
            then
               declare
                  Decl_Len  : constant U32 := PSX.Endian.Read_U32_LE (Sector_Data, 288);
                  Max_Avail : constant Natural := Sector_Data'Length - 368;
               begin
                  Pay_Off := 368;
                  if Decl_Len = 0 then
                     Pay_Len := 0;
                  elsif Decl_Len <= U32 (Max_Avail) then
                     Pay_Len := (Natural (Decl_Len) / 16) * 16;
                  else
                     Pay_Len := (Max_Avail / 16) * 16;
                  end if;
                  pragma Assert (Pay_Len <= Max_Avail);
               end;
            end if;

            Info :=
              (Kind              => Sec_Embedded_Audio,
               Variant           => Variant_FF8,
               Chunk_Index       => Ch_Idx,
               Chunk_Count       => 2,
               Frame_Number      => Frm_Num,
               Width             => 320,
               Height            => 224,
               BS_Hdr            => (others => <>),
               Payload_Offset    => Pay_Off,
               Payload_Len       => Pay_Len,
               Audio_Channel     => Ch_Idx,
               Audio_Sample_Rate => 44100);
            return;
         end;
      elsif M_BE = FF8_Magic_SMJ1_BE then
         declare
            Sec_In_Frm : constant Natural := Natural (Sector_Data (4));
            Tot_Minus1 : constant Natural := Natural (Sector_Data (5));
            Frm_Num_LE : constant U16     := PSX.Endian.Read_U16_LE (Sector_Data, 6);
            Vid_Chunks : Natural;
         begin
            if Sec_In_Frm >= 2
              and then Sec_In_Frm <= Tot_Minus1
              and then Tot_Minus1 < PSX.Video.STR.Max_Chunks_Per_Frame
            then
               Vid_Chunks := Tot_Minus1 - 1; -- chunks 2 .. Tot_Minus1
               if Vid_Chunks >= 1 then
                  --  First video chunk (Sec_In_Frm = 2) begins with 8-byte BS header at offset 8
                  if Sec_In_Frm = 2 then
                     PSX.Video.BS.Parse_Header (Sector_Data, 8, BS_Hdr, St);
                     if St /= Ok then
                        BS_Hdr := (MDEC_Codes => 0, Q_Scale => 1, Version => 2);
                     end if;
                  else
                     BS_Hdr := (MDEC_Codes => 0, Q_Scale => 1, Version => 2);
                  end if;
                  Info :=
                    (Kind              => Sec_Video_Chunk,
                     Variant           => Variant_FF8,
                     Chunk_Index       => Sec_In_Frm - 2,
                     Chunk_Count       => Positive (Vid_Chunks),
                     Frame_Number      => U32 (Frm_Num_LE),
                     Width             => 320,
                     Height            => 224,
                     BS_Hdr            => BS_Hdr,
                     Payload_Offset    => 8,
                     Payload_Len       => Natural'Min (Sector_Data'Length - 8, 2040),
                     Audio_Channel     => 0,
                     Audio_Sample_Rate => 44100);
                  return;
               end if;
            end if;
         end;
      end if;

      --  2b. Final Fantasy VIII synthetic/variant ("SMJP")
      if M_BE = FF8_Magic_BE then
         C_Idx := PSX.Endian.Read_U16_LE (Sector_Data, 4);
         C_Cnt := PSX.Endian.Read_U16_LE (Sector_Data, 6);
         W_Raw := PSX.Endian.Read_U16_LE (Sector_Data, 16);
         H_Raw := PSX.Endian.Read_U16_LE (Sector_Data, 18);
         if C_Cnt >= 1 and then Natural (C_Cnt) <= PSX.Video.STR.Max_Chunks_Per_Frame
           and then C_Idx < C_Cnt and then Valid_Dims (W_Raw, H_Raw)
         then
            PSX.Video.BS.Parse_Header (Sector_Data, 20, BS_Hdr, St);
            if St = Ok then
               Info :=
                 (Kind              => Sec_Video_Chunk,
                  Variant           => Variant_FF8,
                  Chunk_Index       => Natural (C_Idx),
                  Chunk_Count       => Positive (C_Cnt),
                  Frame_Number      => PSX.Endian.Read_U32_LE (Sector_Data, 8),
                  Width             => Video_Width (W_Raw),
                  Height            => Video_Height (H_Raw),
                  BS_Hdr            => BS_Hdr,
                  Payload_Offset    => 32,
                  Payload_Len       => Natural'Min (Sector_Data'Length - 32, 2016),
                  Audio_Channel     => 0,
                  Audio_Sample_Rate => 44100);
               return;
            end if;
         end if;
      end if;

      --  3a. Real Final Fantasy IX audio (0x00080160, chunks 0..1, AKAO at offset 128)
      --      and Chrono Cross / Legend of Mana audio (0x00000160..0x01010160, AKAO at 128)
      if M_LE = FF9_Real_Magic_LE then
         C_Idx := PSX.Endian.Read_U16_LE (Sector_Data, 4);
         C_Cnt := PSX.Endian.Read_U16_LE (Sector_Data, 6);
         if C_Cnt = 10 and then C_Idx <= 1 then
            declare
               Pay_Off : Natural := 0;
               Pay_Len : Natural := 0;
               Rate    : PSX.Audio.Sample_Rate_Hz := 48000;
            begin
               if Sector_Data'Length >= 208
                 and then PSX.Endian.Read_U32_BE (Sector_Data, 128) = AKAO_Magic_BE
               then
                  declare
                     Decl_Len  : constant U32 := PSX.Endian.Read_U32_LE (Sector_Data, 160);
                     Max_Avail : constant Natural := Sector_Data'Length - 208;
                  begin
                     Pay_Off := 208;
                     if Decl_Len = 0 then
                        Pay_Len := 0;
                     elsif Decl_Len <= U32 (Max_Avail) then
                        Pay_Len := (Natural (Decl_Len) / 16) * 16;
                     else
                        Pay_Len := (Max_Avail / 16) * 16;
                     end if;
                     pragma Assert (Pay_Len <= Max_Avail);
                     if Pay_Len > 0 and then Pay_Len <= 1680 then
                        Rate := 44100;
                     end if;
                  end;
               end if;
               Info :=
                 (Kind              => Sec_Embedded_Audio,
                  Variant           => Variant_FF9,
                  Chunk_Index       => Natural (C_Idx),
                  Chunk_Count       => 2,
                  Frame_Number      => PSX.Endian.Read_U32_LE (Sector_Data, 8),
                  Width             => 320,
                  Height            => 224,
                  BS_Hdr            => (others => <>),
                  Payload_Offset    => Pay_Off,
                  Payload_Len       => Pay_Len,
                  Audio_Channel     => Natural (C_Idx),
                  Audio_Sample_Rate => Rate);
               return;
            end;
         end if;
      elsif (M_LE = CC_Audio_0_LE or else M_LE = FF9_Video_Magic_LE
             or else M_LE = CC_Audio_2_LE or else M_LE = CC_Audio_3_LE)
        and then Sector_Data'Length >= 208
        and then PSX.Endian.Read_U32_BE (Sector_Data, 128) = AKAO_Magic_BE
      then
         C_Idx := PSX.Endian.Read_U16_LE (Sector_Data, 4);
         C_Cnt := PSX.Endian.Read_U16_LE (Sector_Data, 6);
         if C_Cnt = 2 and then C_Idx <= 1 then
            declare
               Decl_Len  : constant U32 := PSX.Endian.Read_U32_LE (Sector_Data, 160);
               Max_Avail : constant Natural := Sector_Data'Length - 208;
               Pay_Len   : Natural;
            begin
               if Decl_Len = 0 then
                  Pay_Len := 0;
               elsif Decl_Len <= U32 (Max_Avail) then
                  Pay_Len := (Natural (Decl_Len) / 16) * 16;
               else
                  Pay_Len := (Max_Avail / 16) * 16;
               end if;
               pragma Assert (Pay_Len <= Max_Avail);
               Info :=
                 (Kind              => Sec_Embedded_Audio,
                  Variant           => Variant_Chrono_Cross,
                  Chunk_Index       => Natural (C_Idx),
                  Chunk_Count       => 2,
                  Frame_Number      => U32 (PSX.Endian.Read_U16_LE (Sector_Data, 8)),
                  Width             => 320,
                  Height            => 224,
                  BS_Hdr            => (others => <>),
                  Payload_Offset    => 208,
                  Payload_Len       => Pay_Len,
                  Audio_Channel     => Natural (C_Idx),
                  Audio_Sample_Rate => 44100);
               return;
            end;
         end if;
      end if;

      --  3b. Final Fantasy IX synthetic/multiplexed video 0x00010160 / AKAO audio 0x00020160
      if M_LE = FF9_Audio_Magic_LE then
         Info.Kind           := Sec_Embedded_Audio;
         Info.Variant        := Variant_FF9;
         Info.Payload_Offset := 32;
         Info.Payload_Len    := 0;
         return;
      elsif M_LE = FF9_Video_Magic_LE then
         C_Idx := PSX.Endian.Read_U16_LE (Sector_Data, 4);
         C_Cnt := PSX.Endian.Read_U16_LE (Sector_Data, 6);
         W_Raw := PSX.Endian.Read_U16_LE (Sector_Data, 16);
         H_Raw := PSX.Endian.Read_U16_LE (Sector_Data, 18);
         if C_Cnt >= 1 and then Natural (C_Cnt) <= PSX.Video.STR.Max_Chunks_Per_Frame
           and then C_Idx < C_Cnt and then Valid_Dims (W_Raw, H_Raw)
         then
            PSX.Video.BS.Parse_Header (Sector_Data, 20, BS_Hdr, St);
            if St = Ok then
               Info :=
                 (Kind              => Sec_Video_Chunk,
                  Variant           => Variant_FF9,
                  Chunk_Index       => Natural (C_Idx),
                  Chunk_Count       => Positive (C_Cnt),
                  Frame_Number      => PSX.Endian.Read_U32_LE (Sector_Data, 8),
                  Width             => Video_Width (W_Raw),
                  Height            => Video_Height (H_Raw),
                  BS_Hdr            => BS_Hdr,
                  Payload_Offset    => 32,
                  Payload_Len       => Natural'Min (Sector_Data'Length - 32, 2016),
                  Audio_Channel     => 0,
                  Audio_Sample_Rate => 44100);
               return;
            end if;
         end if;
      end if;

      --  4. Chrono Cross / Serial Experiments Lain / Crusader / Policenauts
      if M_LE = CC_Magic_LE or else M_LE = Lain_Magic_LE
        or else M_BE = Crusader_Magic_BE or else M_BE = Policenauts_Magic
      then
         C_Idx := PSX.Endian.Read_U16_LE (Sector_Data, 4);
         C_Cnt := PSX.Endian.Read_U16_LE (Sector_Data, 6);
         W_Raw := PSX.Endian.Read_U16_LE (Sector_Data, 16);
         H_Raw := PSX.Endian.Read_U16_LE (Sector_Data, 18);
         if C_Cnt >= 1 and then Natural (C_Cnt) <= PSX.Video.STR.Max_Chunks_Per_Frame
           and then C_Idx < C_Cnt and then Valid_Dims (W_Raw, H_Raw)
         then
            PSX.Video.BS.Parse_Header (Sector_Data, 20, BS_Hdr, St);
            if St = Ok then
               declare
                  V : constant Video_Variant :=
                    (if M_LE = CC_Magic_LE then Variant_Chrono_Cross
                     elsif M_LE = Lain_Magic_LE then Variant_Lain
                     elsif M_BE = Crusader_Magic_BE then Variant_Crusader
                     else Variant_Policenauts);
               begin
                  Info :=
                    (Kind              => Sec_Video_Chunk,
                     Variant           => V,
                     Chunk_Index       => Natural (C_Idx),
                     Chunk_Count       => Positive (C_Cnt),
                     Frame_Number      => PSX.Endian.Read_U32_LE (Sector_Data, 8),
                     Width             => Video_Width (W_Raw),
                     Height            => Video_Height (H_Raw),
                     BS_Hdr            => BS_Hdr,
                     Payload_Offset    => 32,
                     Payload_Len       => Natural'Min (Sector_Data'Length - 32, 2016),
                     Audio_Channel     => 0,
                     Audio_Sample_Rate => 44100);
                  return;
               end;
            end if;
         end if;
      end if;
   end Identify_Sector;

end PSX.Video.Variants;
