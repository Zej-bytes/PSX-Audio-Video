with AUnit.Assertions; use AUnit.Assertions;
with AUnit.Test_Caller;
with Interfaces; use Interfaces;
with PSX; use PSX;
with PSX.Endian;
with PSX.CD;
with PSX.Audio;
with PSX.Audio.XA;
with PSX.Audio.SPU;
with PSX.Output.WAV;

package body Test_Phase3 is

   package Caller is new AUnit.Test_Caller (Fixture);

   procedure Test_XA_4Bit_Stereo (T : in out Fixture) is
      pragma Unreferenced (T);
      Sec    : Byte_Array (0 .. PSX.CD.Form2_Data_Size - 1) := (others => 0);
      Coding : constant PSX.CD.XA_Coding_Info :=
        (Stereo => True, Half_Sample_Rate => False, Bits_Per_Sample_8 => False, Emphasis => False);
      State  : PSX.Audio.Stereo_ADPCM_State;
      PCM    : I16_Array (0 .. PSX.Audio.XA.Samples_Per_4Bit_Sector - 1);
      Count  : Natural;
      St     : Status_Code;
   begin
      --  Sound group 0: SU0 (L) filter=0 shift=10 (+1 -> +4); SU1 (R) filter=1 shift=10 (-1 -> -4)
      --  Param byte = (filter << 4) | shift
      Sec (4) := 16#0A#; -- L: filter 0, shift 10 (12 - 10 = 2 => nibble * 4)
      Sec (5) := 16#1A#; -- R: filter 1 (K0=60), shift 10
      --  Sample 0 in pair 0 (offset 16): low nibble = 1 (L=+4), high nibble = 0xF = -1 (R=-4)
      Sec (16) := 16#F1#;
      --  Sample 1 in pair 0 (offset 20): low nibble = 2 (L=+8), high nibble = 0 (R decays via K0=60/64)
      Sec (20) := 16#02#;

      PSX.Audio.Reset_State (State);
      PSX.Audio.XA.Decode_Sector (Sec, Coding, State, PCM, Count, St);
      Assert (St = Ok, "XA 4-bit stereo decode failed");
      Assert (Count = PSX.Audio.XA.Samples_Per_4Bit_Sector, "Expected 4032 samples");
      Assert (PCM (0) = 4, "L sample 0 expected 4");
      Assert (PCM (1) = -4, "R sample 0 expected -4");
      Assert (PCM (2) = 8, "L sample 1 expected 8");
      --  R sample 1 = 0 + ((-4 * 60 + 32) >> 6) = floor(-208 / 64) = -4
      Assert (PCM (3) = -4, "R sample 1 hardware IIR decay mismatch");
      --  Verify negative predictor arithmetic shift on larger magnitude (-100 * 60 / 64 = -93.75 -> -94)
      declare
         Neg_St  : PSX.Audio.ADPCM_Channel_State := (Old => -100, Older => 0);
         Neg_Out : I16;
      begin
         PSX.Audio.Step_ADPCM_Filter (0, 1, Neg_St, Neg_Out);
         Assert (Neg_Out = -94,
                 "Negative ADPCM predictor must floor-shift to -94, got" & I16'Image (Neg_Out));
      end;
   end Test_XA_4Bit_Stereo;

   procedure Test_XA_8Bit_Mono (T : in out Fixture) is
      pragma Unreferenced (T);
      Sec    : Byte_Array (0 .. PSX.CD.Form2_Data_Size - 1) := (others => 0);
      Coding : constant PSX.CD.XA_Coding_Info :=
        (Stereo => False, Half_Sample_Rate => True, Bits_Per_Sample_8 => True, Emphasis => False);
      State  : PSX.Audio.Stereo_ADPCM_State;
      PCM    : I16_Array (0 .. PSX.Audio.XA.Samples_Per_8Bit_Sector - 1);
      Count  : Natural;
      St     : Status_Code;
   begin
      Sec (4)  := 16#06#; -- filter 0, shift 6 (8 - 6 = 2 => byte * 4)
      Sec (16) := 10;     -- +10 * 4 = +40
      Sec (20) := 246;    -- -10 * 4 = -40

      PSX.Audio.Reset_State (State);
      PSX.Audio.XA.Decode_Sector (Sec, Coding, State, PCM, Count, St);
      Assert (St = Ok and then Count = 2016, "XA 8-bit mono decode failed");
      Assert (PCM (0) = 40 and then PCM (1) = -40, "XA 8-bit sample values mismatch");
   end Test_XA_8Bit_Mono;

   procedure Test_SPU_And_VAG (T : in out Fixture) is
      pragma Unreferenced (T);
      --  48-byte VAG header + 2 SPU blocks (32 bytes) = 80 bytes
      VAG   : Byte_Array (0 .. 79) := (others => 0);
      Info  : PSX.Audio.SPU.VAG_Info;
      State : PSX.Audio.ADPCM_Channel_State := (0, 0);
      PCM   : I16_Array (0 .. 55);
      Got   : Natural;
      St    : Status_Code;
   begin
      PSX.Endian.Write_U32_BE (VAG, 0, PSX.Audio.SPU.VAG_Magic_BE);
      PSX.Endian.Write_U32_BE (VAG, 4, 3);     -- version
      PSX.Endian.Write_U32_BE (VAG, 12, 32);   -- data size
      PSX.Endian.Write_U32_BE (VAG, 16, 22050); -- sample rate
      VAG (32) := Character'Pos ('T');
      VAG (33) := Character'Pos ('E');
      VAG (34) := Character'Pos ('S');
      VAG (35) := Character'Pos ('T');

      --  Block 0 at offset 48: filter=4 (SPU-only), shift=12 (factor 1), flags=0
      VAG (48) := 16#4C#;
      VAG (49) := 16#00#;
      VAG (50) := 16#21#; -- sample0 = +1, sample1 = +2 + (1*122+32)/64 = +4

      --  Block 1 at offset 64: flags=1 (Loop_End)
      VAG (64) := 16#0C#;
      VAG (65) := 16#01#;
      VAG (66) := 16#07#; -- sample0 = +7

      PSX.Audio.SPU.Parse_VAG_Header (VAG, Info, St);
      Assert (St = Ok and then Info.Sample_Rate = 22050 and then Info.Data_Size = 32,
              "VAG header parse failed");
      Assert (Info.Name (1 .. 4) = "TEST", "VAG name mismatch");

      PSX.Audio.SPU.Decode_Mono_Stream (VAG, Info.Data_Offset, 32, State, PCM, Got, St);
      Assert (St = Ok and then Got = 56, "SPU stream decode count mismatch");
      Assert (PCM (0) = 1 and then PCM (1) = 4, "SPU filter 4 prediction mismatch");
      Assert (PCM (28) = 7, "SPU block 1 sample mismatch");
   end Test_SPU_And_VAG;

   procedure Test_WAV_Header_And_PCM (T : in out Fixture) is
      pragma Unreferenced (T);
      Hdr : Byte_Array (0 .. 43);
      PCM : constant I16_Array (0 .. 1) := (16#1234#, -2);
      Raw : Byte_Array (0 .. 3);
      Cnt : Natural;
      St  : Status_Code;
   begin
      PSX.Output.WAV.Write_Header (37800, 2, 4000, Hdr, St);
      Assert (St = Ok, "WAV header write failed");
      Assert (Hdr (0) = Character'Pos ('R') and then Hdr (8) = Character'Pos ('W'),
              "RIFF/WAVE signature mismatch");
      Assert (PSX.Endian.Read_U32_LE (Hdr, 4) = 4036, "RIFF chunk size mismatch");
      Assert (PSX.Endian.Read_U32_LE (Hdr, 24) = 37800, "Sample rate mismatch");
      Assert (PSX.Endian.Read_U32_LE (Hdr, 28) = 37800 * 4, "Byte rate mismatch");

      PSX.Output.WAV.Serialize_PCM16 (PCM, 2, Raw, Cnt, St);
      Assert (St = Ok and then Cnt = 4, "Serialize_PCM16 failed");
      Assert (Raw (0) = 16#34# and then Raw (1) = 16#12#, "PCM positive sample mismatch");
      Assert (Raw (2) = 16#FE# and then Raw (3) = 16#FF#, "PCM -2 two's complement mismatch");
   end Test_WAV_Header_And_PCM;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Ret : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      Ret.Add_Test (Caller.Create ("CD-XA 4-bit Stereo ADPCM", Test_XA_4Bit_Stereo'Access));
      Ret.Add_Test (Caller.Create ("CD-XA 8-bit Mono ADPCM", Test_XA_8Bit_Mono'Access));
      Ret.Add_Test (Caller.Create ("SPU/VAG ADPCM & Filter 4", Test_SPU_And_VAG'Access));
      Ret.Add_Test (Caller.Create ("WAV Header & PCM16", Test_WAV_Header_And_PCM'Access));
      return Ret;
   end Suite;

end Test_Phase3;
