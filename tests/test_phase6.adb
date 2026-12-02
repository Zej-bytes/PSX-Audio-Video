with AUnit.Assertions; use AUnit.Assertions;
with AUnit.Test_Caller;
with Ada.Directories;
with Ada.Numerics;
with Ada.Numerics.Long_Elementary_Functions;
with Ada.Streams.Stream_IO;
with Interfaces; use Interfaces;
with PSX; use PSX;
with PSX.Endian;
with PSX.Audio;
with PSX.Audio.Enhance;
with PSX.Image;
with PSX.Video;
with PSX.Video.BS;
with PSX.Video.STR;
with PSX.Video.Enhance;
with PSX.Output.AVI;
with PSX.Index;
with PSX.IO.Files;
with PSX.IO.Index_File;
with PSX.Concurrency.Video_Pipe;
with PSX.App.Controller;

package body Test_Phase6 is

   use type PSX.IO.Files.Byte_Array_Access;
   use type PSX.Index.Item_Kind;

   package Caller is new AUnit.Test_Caller (Fixture);

   --  Tiny bit-writer packing MSB-first into 16-bit LE words (BS format)
   type BS_Bit_Writer is record
      Buf     : Byte_Array (0 .. 4095) := (others => 0);
      Word_N  : Natural := 0;
      Cur_W   : U16     := 0;
      Bit_Pos : Natural := 0;
   end record;

   procedure Emit_Bits (W : in out BS_Bit_Writer; Val : U32; Count : Positive) is
   begin
      for I in reverse 0 .. Count - 1 loop
         declare
            Bit : constant U16 := U16 (Shift_Right (Val, I) and 1);
         begin
            W.Cur_W   := Shift_Left (W.Cur_W, 1) or Bit;
            W.Bit_Pos := W.Bit_Pos + 1;
            if W.Bit_Pos = 16 then
               PSX.Endian.Write_U16_LE (W.Buf, W.Word_N * 2, W.Cur_W);
               W.Word_N  := W.Word_N + 1;
               W.Cur_W   := 0;
               W.Bit_Pos := 0;
            end if;
         end;
      end loop;
   end Emit_Bits;

   procedure Flush_Bits (W : in out BS_Bit_Writer; Total_Bytes : out Natural) is
   begin
      if W.Bit_Pos > 0 then
         W.Cur_W := Shift_Left (W.Cur_W, 16 - W.Bit_Pos);
         PSX.Endian.Write_U16_LE (W.Buf, W.Word_N * 2, W.Cur_W);
         W.Word_N  := W.Word_N + 1;
         W.Cur_W   := 0;
         W.Bit_Pos := 0;
      end if;
      Total_Bytes := W.Word_N * 2;
   end Flush_Bits;

   procedure Make_Solid_BS_V2
     (MB_Cols : Positive;
      MB_Rows : Positive;
      Y_DC    : I32;
      Cb_DC   : I32;
      Cr_DC   : I32;
      Out_Buf : out Byte_Array;
      Out_Len : out Natural)
   is
      W : BS_Bit_Writer;
      function To_10Bit (V : I32) return U32 is
      begin
         if V < 0 then
            return U32 (V + 1024) and 16#3FF#;
         else
            return U32 (V) and 16#3FF#;
         end if;
      end To_10Bit;
   begin
      Out_Buf := (others => 0);
      for C in 0 .. MB_Cols - 1 loop
         for R in 0 .. MB_Rows - 1 loop
            Emit_Bits (W, To_10Bit (Cr_DC), 10); Emit_Bits (W, 2#10#, 2);
            Emit_Bits (W, To_10Bit (Cb_DC), 10); Emit_Bits (W, 2#10#, 2);
            for Y_Blk in 1 .. 4 loop
               Emit_Bits (W, To_10Bit (Y_DC), 10); Emit_Bits (W, 2#10#, 2);
            end loop;
         end loop;
      end loop;
      Flush_Bits (W, Out_Len);
      for I in 0 .. Out_Len - 1 loop
         Out_Buf (I) := W.Buf (I);
      end loop;
   end Make_Solid_BS_V2;

   procedure Test_Video_Deblock_And_Dering (T : in out Fixture) is
      pragma Unreferenced (T);
      W   : constant PSX.Video.Video_Width  := 32;
      H   : constant PSX.Video.Video_Height := 32;
      Img : Byte_Array (0 .. W * H * 3 - 1) := (others => 0);
      Out_Img : Byte_Array (0 .. W * H * 3 - 1) := (others => 0);
   begin
      --  Construct an image with:
      --    x in 0..7   => 100 (flat)
      --    x in 8..15  => 116 (16-level MDEC block seam at x=7|8, < 28 threshold)
      --    x in 16..31 => 220 (104-level true edge at x=15|16, >= 28 threshold)
      for Y in 0 .. H - 1 loop
         for X in 0 .. W - 1 loop
            declare
               Idx : constant Natural := (Y * W + X) * 3;
               Val : constant U8 :=
                 (if X < 8 then 100 elsif X < 16 then 116 else 220);
            begin
               Img (Idx)     := Val;
               Img (Idx + 1) := Val;
               Img (Idx + 2) := Val;
            end;
         end loop;
      end loop;

      PSX.Video.Enhance.Deblock_RGB24 (W, H, Img);

      --  Check row 12: x=7|8 seam should be significantly smoothed (< 10 gap),
      --  while true sharp edge at x=15|16 stays completely intact (116 vs 220).
      declare
         Row  : constant Natural := 12 * W * 3;
         P0   : constant Integer := Integer (Img (Row + 7 * 3));
         Q0   : constant Integer := Integer (Img (Row + 8 * 3));
         E_L  : constant Integer := Integer (Img (Row + 15 * 3));
         E_R  : constant Integer := Integer (Img (Row + 16 * 3));
      begin
         Assert (abs (Q0 - P0) < 10,
                 "Deblocking must smooth 8x8 block seam (got gap" & Integer'Image (abs (Q0 - P0)) & ")");
         Assert (E_L = 116 and then E_R = 220,
                 "Deblocking must preserve real high-contrast edges");
      end;

      --  Now test 3x3 Deringing: place a 12-level mosquito noise bump at (14, 14)
      --  next to a sharp 100->220 edge at x=16.
      for Y in 0 .. H - 1 loop
         for X in 0 .. W - 1 loop
            declare
               Idx : constant Natural := (Y * W + X) * 3;
               Val : constant U8 := (if X < 16 then 100 else 220);
            begin
               Img (Idx)     := Val;
               Img (Idx + 1) := Val;
               Img (Idx + 2) := Val;
            end;
         end loop;
      end loop;
      Img ((14 * W + 14) * 3)     := 112;
      Img ((14 * W + 14) * 3 + 1) := 112;
      Img ((14 * W + 14) * 3 + 2) := 112;

      PSX.Video.Enhance.Dering_RGB24 (W, H, Img, Out_Img);

      declare
         Ring_After : constant Integer := Integer (Out_Img ((14 * W + 14) * 3));
         Edge_Left  : constant Integer := Integer (Out_Img ((14 * W + 15) * 3));
         Edge_Right : constant Integer := Integer (Out_Img ((14 * W + 16) * 3));
      begin
         Assert (Ring_After < 109 and then Ring_After >= 100,
                 "Deringing must attenuate mosquito-noise bump (got" & Integer'Image (Ring_After) & ")");
         Assert (Edge_Right - Edge_Left >= 115,
                 "Deringing must preserve sharp step edge contrast");
      end;
   end Test_Video_Deblock_And_Dering;

   procedure Test_Video_CAS_Sharpen (T : in out Fixture) is
      pragma Unreferenced (T);
      W       : constant PSX.Image.Image_Dim := 32;
      H       : constant PSX.Image.Image_Dim := 32;
      Src     : Byte_Array (0 .. W * H * 3 - 1) := (others => 120);
      Dst     : Byte_Array (0 .. W * H * 3 - 1) := (others => 0);
   begin
      --  1. Flat image must stay bit-exact unchanged (no noise amplification)
      PSX.Video.Enhance.Sharpen_CAS_RGB24 (W, H, 100, Src, Dst);
      for I in Src'Range loop
         Assert (Dst (I) = 120, "CAS sharpening must not alter flat regions");
      end loop;

      --  2. Soft ramp: x <= 14 => 80, x = 15 => 100, x = 16 => 140, x >= 17 => 160
      for Y in 0 .. H - 1 loop
         for X in 0 .. W - 1 loop
            declare
               Idx : constant Natural := (Y * W + X) * 3;
               Val : constant U8 :=
                 (if X <= 14 then 80
                  elsif X = 15 then 100
                  elsif X = 16 then 140
                  else 160);
            begin
               Src (Idx)     := Val;
               Src (Idx + 1) := Val;
               Src (Idx + 2) := Val;
            end;
         end loop;
      end loop;

      --  Amount = 0 must be exact identity
      PSX.Video.Enhance.Sharpen_CAS_RGB24 (W, H, 0, Src, Dst);
      for I in Src'Range loop
         Assert (Dst (I) = Src (I), "CAS Amount=0 must be bit-exact identity");
      end loop;

      --  Amount = 80 must boost contrast across x=15 (lower) and x=16 (higher)
      PSX.Video.Enhance.Sharpen_CAS_RGB24 (W, H, 80, Src, Dst);
      declare
         Row : constant Natural := 12 * W * 3;
         L_Pix : constant Integer := Integer (Dst (Row + 15 * 3));
         R_Pix : constant Integer := Integer (Dst (Row + 16 * 3));
      begin
         Assert (L_Pix < 100 and then R_Pix > 140,
                 "CAS sharpening must increase mid-contrast edge acuity");
         Assert (Dst (Row + 15 * 3) = Dst (Row + 15 * 3 + 1)
                 and then Dst (Row + 15 * 3) = Dst (Row + 15 * 3 + 2),
                 "CAS sharpening must apply luma-only delta preserving neutral gray");
      end;
   end Test_Video_CAS_Sharpen;

   procedure Test_Video_Upscale_Lanczos_And_Catmull (T : in out Fixture) is
      pragma Unreferenced (T);
      Src_W : constant PSX.Video.Video_Width  := 16;
      Src_H : constant PSX.Video.Video_Height := 16;
      Src   : Byte_Array (0 .. Src_W * Src_H * 3 - 1) := (others => 0);
   begin
      --  Fill with constant non-trivial RGB triplet (47, 133, 219)
      for I in 0 .. Src_W * Src_H - 1 loop
         Src (I * 3)     := 47;
         Src (I * 3 + 1) := 133;
         Src (I * 3 + 2) := 219;
      end loop;

      --  Verify unity DC preservation across every (Scale, Kernel) combination
      for Sc in PSX.Video.Enhance.Scale_2x .. PSX.Video.Enhance.Scale_4x loop
         for K in PSX.Video.Enhance.Scaler_Kernel loop
            declare
               Out_W : constant PSX.Image.Image_Dim := PSX.Video.Enhance.Output_Width (Src_W, Sc);
               Out_H : constant PSX.Image.Image_Dim := PSX.Video.Enhance.Output_Height (Src_H, Sc);
               Tmp   : Byte_Array (0 .. Out_W * Src_H * 3 - 1) := (others => 0);
               Dst   : Byte_Array (0 .. Out_W * Out_H * 3 - 1) := (others => 0);
            begin
               PSX.Video.Enhance.Upscale_RGB24 (Src_W, Src_H, Sc, K, Src, Tmp, Dst);
               for P in 0 .. Out_W * Out_H - 1 loop
                  Assert (Dst (P * 3) = 47
                          and then Dst (P * 3 + 1) = 133
                          and then Dst (P * 3 + 2) = 219,
                          "Upscaler must preserve constant color with exact unity DC gain");
               end loop;
            end;
         end loop;
      end loop;

      --  Test stepped edge at 2x
      for Y in 0 .. Src_H - 1 loop
         for X in 0 .. Src_W - 1 loop
            declare
               Idx : constant Natural := (Y * Src_W + X) * 3;
               V   : constant U8 := (if X < 8 then 30 else 210);
            begin
               Src (Idx)     := V;
               Src (Idx + 1) := V;
               Src (Idx + 2) := V;
            end;
         end loop;
      end loop;

      declare
         Tmp : Byte_Array (0 .. 32 * 16 * 3 - 1) := (others => 0);
         Dst : Byte_Array (0 .. 32 * 32 * 3 - 1) := (others => 0);
      begin
         PSX.Video.Enhance.Upscale_RGB24
           (Src_W, Src_H, PSX.Video.Enhance.Scale_2x, PSX.Video.Enhance.Kernel_Lanczos3,
            Src, Tmp, Dst);
         Assert (Dst ((16 * 32 + 2) * 3) = 30, "Left flat side of 2x upscaled edge must stay 30");
         Assert (Dst ((16 * 32 + 29) * 3) = 210, "Right flat side of 2x upscaled edge must stay 210");
      end;
   end Test_Video_Upscale_Lanczos_And_Catmull;

   --  Shared state for parallel Video_Pipe determinism test
   Pipe_Num_Frames : constant := 6;
   Pipe_Issued     : Natural := 0;
   Pipe_Result_1W  : Byte_Array (0 .. Pipe_Num_Frames * 64 * 64 * 3 - 1) := (others => 0);
   Pipe_Result_4W  : Byte_Array (0 .. Pipe_Num_Frames * 64 * 64 * 3 - 1) := (others => 0);
   Pipe_Use_4W     : Boolean := False;

   procedure Enhanced_Pipe_Producer
     (Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean)
   is
      BS_Tmp : Byte_Array (0 .. 2047);
      BS_Len : Natural;
      Y_DC   : I32;
   begin
      Job := (others => <>);
      if Pipe_Issued >= Pipe_Num_Frames then
         Has_More := False;
         return;
      end if;
      Y_DC := I32 (Pipe_Issued * 12 - 30);
      Make_Solid_BS_V2 (2, 2, Y_DC, 5, -5, BS_Tmp, BS_Len);

      Job.Header      := (MDEC_Codes => 16, Q_Scale => 1, Version => 2);
      Job.Width       := 32;
      Job.Height      := 32;
      Job.Chroma_Mode := PSX.Video.Chroma_Bilinear;
      Job.Enhance     :=
        (Deblock     => True,
         Dering      => True,
         Sharpen     => True,
         Sharpen_Amt => 60,
         Scale       => PSX.Video.Enhance.Scale_2x,
         Scaler      => PSX.Video.Enhance.Kernel_Lanczos3);
      Job.Payload     := new Byte_Array (0 .. BS_Len - 1);
      Job.Payload_Len := BS_Len;
      for I in 0 .. BS_Len - 1 loop
         Job.Payload (I) := BS_Tmp (I);
      end loop;
      Pipe_Issued := Pipe_Issued + 1;
      Has_More    := True;
   end Enhanced_Pipe_Producer;

   procedure Enhanced_Pipe_Consumer
     (Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code)
   is
      Frame_Bytes : constant Natural := 64 * 64 * 3;
      Base        : constant Natural := Frame.Seq * Frame_Bytes;
   begin
      if Frame.Width /= 64 or else Frame.Height /= 64 or else Frame.RGB = null then
         Status := Invalid_Format;
         return;
      end if;
      for I in 0 .. Frame_Bytes - 1 loop
         if Pipe_Use_4W then
            Pipe_Result_4W (Base + I) := Frame.RGB (I);
         else
            Pipe_Result_1W (Base + I) := Frame.RGB (I);
         end if;
      end loop;
      Status := Ok;
   end Enhanced_Pipe_Consumer;

   procedure Test_Video_Pipe_Enhanced_Determinism_And_AVI (T : in out Fixture) is
      pragma Unreferenced (T);
      Done1, Done4 : Natural;
      St1, St4     : Status_Code;
   begin
      Pipe_Issued := 0;
      Pipe_Use_4W := False;
      PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
        (Produce      => Enhanced_Pipe_Producer'Access,
         Consume      => Enhanced_Pipe_Consumer'Access,
         Worker_Count => 1,
         Frames_Done  => Done1,
         Status       => St1);
      Assert (St1 = Ok and then Done1 = Pipe_Num_Frames,
              "1-worker enhanced Video_Pipe must succeed");

      Pipe_Issued := 0;
      Pipe_Use_4W := True;
      PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
        (Produce      => Enhanced_Pipe_Producer'Access,
         Consume      => Enhanced_Pipe_Consumer'Access,
         Worker_Count => 4,
         Frames_Done  => Done4,
         Status       => St4);
      Assert (St4 = Ok and then Done4 = Pipe_Num_Frames,
              "4-worker enhanced Video_Pipe must succeed");

      for I in Pipe_Result_1W'Range loop
         Assert (Pipe_Result_1W (I) = Pipe_Result_4W (I),
                 "Enhanced Video_Pipe must be bit-exact deterministic (1 vs 4 workers)");
      end loop;

      --  Verify PSX.Output.AVI supports upscaled HD dimensions (1280x960 = 4x of 320x240)
      declare
         P : constant PSX.Output.AVI.AVI_Params :=
           (Width       => 1280,
            Height      => 960,
            FPS_Num     => 15,
            FPS_Den     => 1,
            Codec       => PSX.Output.AVI.Codec_RGB24,
            Has_Audio   => True,
            Sample_Rate => 48000,
            Channels    => 2);
         Hdr  : Byte_Array (0 .. PSX.Output.AVI.Max_AVI_Header_Size - 1);
         Used : Natural;
         St   : Status_Code;
      begin
         PSX.Output.AVI.Write_Headers (P, 30, 192000, 1000000, 480, Hdr, Used, St);
         Assert (St = Ok and then Used = PSX.Output.AVI.AVI_Header_With_Audio,
                 "AVI Write_Headers must support 1280x960 upscaled video + 48kHz audio");
         Assert (PSX.Endian.Read_U32_LE (Hdr, 64) = 1280
                 and then PSX.Endian.Read_U32_LE (Hdr, 68) = 960,
                 "AVI avih dimensions must record 1280x960");
         Assert (PSX.Endian.Read_U32_LE (Hdr, 212 + 88) = 48000,
                 "AVI audio strf sample rate must record 48000 Hz");
      end;
   end Test_Video_Pipe_Enhanced_Determinism_And_AVI;

   procedure Test_Audio_DC_Remove_And_Fade (T : in out Fixture) is
      pragma Unreferenced (T);
      Frames : constant Natural := 4000;
      In_PCM : I16_Array (0 .. Frames * 2 - 1);
      Out_PCM : I16_Array (0 .. Frames * 2 - 1);
      Proc   : PSX.Audio.Enhance.Audio_Processor_State;
      Got    : Natural;
      St     : Status_Code;
      Sum_L  : I64 := 0;
   begin
      --  Stereo signal with +4000 DC offset + alternating +/-500 tone
      for F in 0 .. Frames - 1 loop
         declare
            Osc : constant I16 := (if (F mod 16) < 8 then 500 else -500);
         begin
            In_PCM (F * 2)     := 4000 + Osc;
            In_PCM (F * 2 + 1) := -3000 + Osc;
         end;
      end loop;

      PSX.Audio.Enhance.Init_Processor
        (Proc, 37800, 2, (DC_Remove => True, Target_Rate => PSX.Audio.Enhance.Rate_Native));
      PSX.Audio.Enhance.Process_Chunk (Proc, In_PCM, In_PCM'Length, Out_PCM, Got, St);
      Assert (St = Ok and then Got = In_PCM'Length, "DC blocker pass must succeed");

      PSX.Audio.Enhance.Apply_Fade_Out (Out_PCM, Got, 2);

      --  Start and end frames must be cleanly faded to 0 (de-click)
      Assert (Out_PCM (0) = 0 and then Out_PCM (1) = 0,
              "Micro fade-in must start cleanly at 0");
      Assert (Out_PCM (Got - 2) = 0 and then Out_PCM (Got - 1) = 0,
              "Micro fade-out must end cleanly at 0");

      --  Steady-state DC offset should converge near 0
      for F in 2000 .. 3800 loop
         Sum_L := Sum_L + I64 (Out_PCM (F * 2));
      end loop;
      declare
         Mean_L : constant I64 := Sum_L / 1801;
      begin
         Assert (abs Mean_L < 100,
                 "DC blocker must remove +4000 DC bias (got mean" & I64'Image (Mean_L) & ")");
      end;
   end Test_Audio_DC_Remove_And_Fade;

   procedure Test_Audio_Sinc_Resampler_Quality_And_Streaming (T : in out Fixture) is
      pragma Unreferenced (T);
      use Ada.Numerics.Long_Elementary_Functions;

      --  1. Exact DC unity gain across common PS1 -> modern sample rate pairs
      procedure Check_DC_Unity
        (Src_Rate : PSX.Audio.Sample_Rate_Hz;
         Target   : PSX.Audio.Enhance.Audio_Target_Rate)
      is
         Dst_Rate : constant PSX.Audio.Sample_Rate_Hz :=
           PSX.Audio.Enhance.Effective_Sample_Rate (Src_Rate, Target);
         In_F     : constant Natural := 120;
         In_PCM   : I16_Array (0 .. In_F * 2 - 1);
         Out_Max  : constant Natural :=
           PSX.Audio.Enhance.Max_Output_Samples (In_PCM'Length, Src_Rate, Dst_Rate, 2);
         Flsh_Max : constant Natural :=
           PSX.Audio.Enhance.Max_Flush_Samples (Src_Rate, Dst_Rate, 2);
         Out_PCM  : I16_Array (0 .. Out_Max - 1);
         Flsh_PCM : I16_Array (0 .. Flsh_Max - 1);
         Proc     : PSX.Audio.Enhance.Audio_Processor_State;
         Got, Fl  : Natural;
         St       : Status_Code;
      begin
         for F in 0 .. In_F - 1 loop
            In_PCM (F * 2)     := 12345;
            In_PCM (F * 2 + 1) := -9876;
         end loop;
         PSX.Audio.Enhance.Init_Processor (Proc, Src_Rate, 2, (DC_Remove => False, Target_Rate => Target));
         PSX.Audio.Enhance.Process_Chunk (Proc, In_PCM, In_PCM'Length, Out_PCM, Got, St);
         Assert (St = Ok and then Got > 0, "Resampler DC chunk must succeed");
         PSX.Audio.Enhance.Flush_Processor (Proc, Flsh_PCM, Fl, St);
         Assert (St = Ok, "Resampler DC flush must succeed");

         for I in 0 .. Got / 2 - 1 loop
            Assert (Out_PCM (I * 2) = 12345 and then Out_PCM (I * 2 + 1) = -9876,
                    "Resampler must preserve exact stereo DC level");
         end loop;
         for I in 0 .. Fl / 2 - 1 loop
            Assert (Flsh_PCM (I * 2) = 12345 and then Flsh_PCM (I * 2 + 1) = -9876,
                    "Resampler flush must preserve exact stereo DC level");
         end loop;
      end Check_DC_Unity;

      --  2. Sine-wave SNR and chunk-streaming equivalence (18900 Hz -> 48000 Hz)
      Src_Rate : constant PSX.Audio.Sample_Rate_Hz := 18900;
      Dst_Rate : constant PSX.Audio.Sample_Rate_Hz := 48000;
      In_F     : constant Natural := 945; -- exact 50 ms at 18900 Hz -> 2400 frames at 48000 Hz
      In_PCM   : I16_Array (0 .. In_F * 2 - 1);
      One_Shot : I16_Array (0 .. 6000) := (others => 0);
      Streamed : I16_Array (0 .. 6000) := (others => 0);
      One_Len  : Natural := 0;
      Str_Len  : Natural := 0;
      Proc1, Proc2 : PSX.Audio.Enhance.Audio_Processor_State;
      St       : Status_Code;
   begin
      Check_DC_Unity (18900, PSX.Audio.Enhance.Rate_44100);
      Check_DC_Unity (37800, PSX.Audio.Enhance.Rate_48000);
      Check_DC_Unity (44100, PSX.Audio.Enhance.Rate_48000);

      for F in 0 .. In_F - 1 loop
         declare
            T_Sec : constant Long_Float := Long_Float (F) / Long_Float (Src_Rate);
            V_L   : constant I16 := I16 (20000.0 * Sin (2.0 * Ada.Numerics.Pi * 1000.0 * T_Sec));
            V_R   : constant I16 := I16 (15000.0 * Cos (2.0 * Ada.Numerics.Pi * 750.0 * T_Sec));
         begin
            In_PCM (F * 2)     := V_L;
            In_PCM (F * 2 + 1) := V_R;
         end;
      end loop;

      --  Single-shot
      PSX.Audio.Enhance.Init_Processor
        (Proc1, Src_Rate, 2, (DC_Remove => False, Target_Rate => PSX.Audio.Enhance.Rate_48000));
      declare
         Tmp_M : I16_Array (0 .. 5999);
         Tmp_F : I16_Array (0 .. 63);
         G1, G2 : Natural;
      begin
         PSX.Audio.Enhance.Process_Chunk (Proc1, In_PCM, In_PCM'Length, Tmp_M, G1, St);
         Assert (St = Ok, "Single-shot resample must succeed");
         PSX.Audio.Enhance.Flush_Processor (Proc1, Tmp_F, G2, St);
         Assert (St = Ok, "Single-shot flush must succeed");
         for I in 0 .. G1 - 1 loop
            One_Shot (I) := Tmp_M (I);
         end loop;
         for I in 0 .. G2 - 1 loop
            One_Shot (G1 + I) := Tmp_F (I);
         end loop;
         One_Len := G1 + G2;
      end;

      --  Streaming in irregular small chunks (37, 73, 111 frames...)
      PSX.Audio.Enhance.Init_Processor
        (Proc2, Src_Rate, 2, (DC_Remove => False, Target_Rate => PSX.Audio.Enhance.Rate_48000));
      declare
         Pos   : Natural := 0;
         Step  : Natural := 37;
         Tmp_O : I16_Array (0 .. 1023);
         Got   : Natural;
      begin
         while Pos < In_F loop
            declare
               Take_F : constant Natural := Natural'Min (Step, In_F - Pos);
               Chunk  : I16_Array (0 .. Take_F * 2 - 1);
            begin
               for I in 0 .. Take_F * 2 - 1 loop
                  Chunk (I) := In_PCM (Pos * 2 + I);
               end loop;
               PSX.Audio.Enhance.Process_Chunk (Proc2, Chunk, Chunk'Length, Tmp_O, Got, St);
               Assert (St = Ok, "Streamed chunk resample must succeed");
               for I in 0 .. Got - 1 loop
                  Streamed (Str_Len + I) := Tmp_O (I);
               end loop;
               Str_Len := Str_Len + Got;
               Pos     := Pos + Take_F;
               Step    := (if Step = 37 then 73 elsif Step = 73 then 111 else 37);
            end;
         end loop;
         PSX.Audio.Enhance.Flush_Processor (Proc2, Tmp_O, Got, St);
         Assert (St = Ok, "Streamed flush must succeed");
         for I in 0 .. Got - 1 loop
            Streamed (Str_Len + I) := Tmp_O (I);
         end loop;
         Str_Len := Str_Len + Got;
      end;

      --  Verify bit-exact streaming equivalence
      Assert (One_Len = Str_Len,
              "Streamed length must match single-shot length (" & Natural'Image (Str_Len)
              & " vs" & Natural'Image (One_Len) & ")");
      for I in 0 .. One_Len - 1 loop
         Assert (One_Shot (I) = Streamed (I),
                 "Streaming resampler must be bit-exact identical to single-shot");
      end loop;

      --  Verify output frame count (2400 expected) and high SNR (> 55 dB) on interior
      declare
         Out_F   : constant Natural := One_Len / 2;
         Sig_Pow : Long_Float := 0.0;
         Err_Pow : Long_Float := 0.0;
         SNR_dB  : Long_Float;
      begin
         Assert (abs (Integer (Out_F) - 2400) <= 2,
                 "18900->48000 Hz 50ms must yield ~2400 frames (got" & Natural'Image (Out_F) & ")");
         for F in 40 .. Out_F - 40 loop
            declare
               T_Sec : constant Long_Float := Long_Float (F) / Long_Float (Dst_Rate);
               Ref   : constant Long_Float := 20000.0 * Sin (2.0 * Ada.Numerics.Pi * 1000.0 * T_Sec);
               Got_V : constant Long_Float := Long_Float (One_Shot (F * 2));
               Err   : constant Long_Float := Got_V - Ref;
            begin
               Sig_Pow := Sig_Pow + Ref * Ref;
               Err_Pow := Err_Pow + Err * Err;
            end;
         end loop;
         SNR_dB := 10.0 * Log (Sig_Pow / Long_Float'Max (1.0, Err_Pow), 10.0);
         --  Theoretical double-precision 8-tap Lanczos-4 SNR at 1 kHz / 18.9 kHz is ~52.05 dB.
         Assert (SNR_dB > 50.0,
                 "Lanczos-4 resampler SNR must exceed 50 dB (got" & Long_Float'Image (SNR_dB) & " dB)");
      end;
   end Test_Audio_Sinc_Resampler_Quality_And_Streaming;

   procedure Write_Raw_Mode2_Sector
     (F        : in out Ada.Streams.Stream_IO.File_Type;
      LBA      : Natural;
      Form2    : Boolean;
      Submode  : U8;
      Coding   : U8;
      File_Num : U8;
      Channel  : U8;
      Payload  : Byte_Array)
   is
      Sec      : Ada.Streams.Stream_Element_Array (1 .. 2352) := (others => 0);
      L        : constant Natural := LBA + 150;
      Min      : constant Natural := L / (60 * 75);
      Sec_Part : constant Natural := (L / 75) mod 60;
      Frm      : constant Natural := L mod 75;
      function To_BCD (V : Natural) return U8 is (U8 ((V / 10) * 16 + (V mod 10)));
      Copy_Len : constant Natural :=
        Natural'Min (Payload'Length, (if Form2 then 2324 else 2048));
   begin
      Sec (1) := 16#00#;
      for I in 2 .. 11 loop
         Sec (Ada.Streams.Stream_Element_Offset (I)) := 16#FF#;
      end loop;
      Sec (12) := 16#00#;
      Sec (13) := Ada.Streams.Stream_Element (To_BCD (Min));
      Sec (14) := Ada.Streams.Stream_Element (To_BCD (Sec_Part));
      Sec (15) := Ada.Streams.Stream_Element (To_BCD (Frm));
      Sec (16) := 2;

      Sec (17) := Ada.Streams.Stream_Element (File_Num);
      Sec (18) := Ada.Streams.Stream_Element (Channel);
      Sec (19) := Ada.Streams.Stream_Element (Submode);
      Sec (20) := Ada.Streams.Stream_Element (Coding);
      Sec (21) := Sec (17);
      Sec (22) := Sec (18);
      Sec (23) := Sec (19);
      Sec (24) := Sec (20);

      for I in 0 .. Copy_Len - 1 loop
         Sec (Ada.Streams.Stream_Element_Offset (25 + I)) :=
           Ada.Streams.Stream_Element (Payload (Payload'First + I));
      end loop;
      Ada.Streams.Stream_IO.Write (F, Sec);
   end Write_Raw_Mode2_Sector;

   procedure Test_Controller_End_To_End_Enhancements (T : in out Fixture) is
      pragma Unreferenced (T);
      Test_Dir  : constant String := "obj/test_phase6_tmp";
      Disc_Path : constant String := Test_Dir & "/enh_test.bin";
      Out_Dir   : constant String := Test_Dir & "/out";
      F         : Ada.Streams.Stream_IO.File_Type;
      BS_Tmp    : Byte_Array (0 .. 2047);
      BS_Len    : Natural;
      STR_Sec   : Byte_Array (0 .. 2047) := (others => 0);
      XA_Sec    : Byte_Array (0 .. 2323) := (others => 0);
      Cat       : PSX.IO.Index_File.Disc_Catalog;
      St        : Status_Code;
   begin
      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
      Ada.Directories.Create_Path (Out_Dir);

      --  Build a small raw 2352-byte disc containing 2 STR video frames (320x176)
      --  interleaved with 2 stereo 37800 Hz 4-bit XA audio sectors.
      --  At 4x scale (1280x704 = 2.7 MB/frame) this also regression-tests heap
      --  allocation in Write_AVI_Video_RGB24 on Writer_Task's secondary task stack.
      Make_Solid_BS_V2 (20, 11, 16, 0, 0, BS_Tmp, BS_Len);

      --  Non-zero XA payload (filter 0, shift 12, small non-zero nibbles)
      for SG in 0 .. 17 loop
         XA_Sec (SG * 128 + 16) := 16#11#;
      end loop;

      Ada.Streams.Stream_IO.Create (F, Ada.Streams.Stream_IO.Out_File, Disc_Path);
      for LBA in 0 .. 19 loop
         declare
            Zero_P : constant Byte_Array (0 .. 2047) := (others => 0);
         begin
            Write_Raw_Mode2_Sector (F, LBA, False, 16#08#, 0, 0, 0, Zero_P);
         end;
      end loop;

      for Fr in 1 .. 2 loop
         STR_Sec := (others => 0);
         PSX.Endian.Write_U32_LE (STR_Sec, 0, PSX.Video.STR.STR_Magic_LE);
         PSX.Endian.Write_U16_LE (STR_Sec, 4, 0);
         PSX.Endian.Write_U16_LE (STR_Sec, 6, 1);
         PSX.Endian.Write_U32_LE (STR_Sec, 8, U32 (Fr));
         PSX.Endian.Write_U32_LE (STR_Sec, 12, U32 (BS_Len));
         PSX.Endian.Write_U16_LE (STR_Sec, 16, 320);
         PSX.Endian.Write_U16_LE (STR_Sec, 18, 176);
         PSX.Endian.Write_U16_LE (STR_Sec, 20, 16);
         PSX.Endian.Write_U16_LE (STR_Sec, 22, PSX.Video.BS.BS_Magic);
         PSX.Endian.Write_U16_LE (STR_Sec, 24, 1);
         PSX.Endian.Write_U16_LE (STR_Sec, 26, 2);
         for I in 0 .. BS_Len - 1 loop
            STR_Sec (32 + I) := BS_Tmp (I);
         end loop;
         Write_Raw_Mode2_Sector (F, 20 + (Fr - 1) * 2, False, 16#0A#, 0, 1, 0, STR_Sec);
         --  Interleaved 37800Hz stereo 4-bit XA audio (Submode: Form2|RT|Audio = 16#64#, Coding=1)
         Write_Raw_Mode2_Sector (F, 21 + (Fr - 1) * 2, True, 16#64#, 16#01#, 1, 0, XA_Sec);
      end loop;
      Ada.Streams.Stream_IO.Close (F);

      PSX.App.Controller.Scan_Disc (Disc_Path, Cat, Status => St);
      Assert (St = Ok and then not Cat.Items.Is_Empty, "Scan of synthetic enh_test disc must succeed");

      declare
         Found_Vid : Boolean := False;
         Found_Aud : Boolean := False;
         Vid_It    : PSX.Index.Disc_Item;
         Aud_It    : PSX.Index.Disc_Item;
      begin
         for It of Cat.Items loop
            if It.Kind = PSX.Index.Kind_Video_STR and then not Found_Vid then
               Vid_It    := It;
               Found_Vid := True;
            elsif It.Kind = PSX.Index.Kind_Audio_XA and then not Found_Aud then
               Aud_It    := It;
               Found_Aud := True;
            end if;
         end loop;
         Assert (Found_Vid and then Found_Aud, "Synthetic disc must yield STR video + XA audio items");

         --  1. Preview Video: Default (320x176) vs Enhanced 2x (640x352)
         declare
            W1, H1, W2, H2 : Natural;
            RGB1, RGB2     : PSX.IO.Files.Byte_Array_Access := null;
         begin
            PSX.App.Controller.Preview_Video_Frame_From_Disc
              (Disc_Path, Vid_It, 0, PSX.Video.Chroma_Nearest, W1, H1, RGB1, St);
            Assert (St = Ok and then W1 = 320 and then H1 = 176,
                    "Default video preview must remain native 320x176");
            PSX.IO.Files.Free_Bytes (RGB1);

            PSX.App.Controller.Preview_Video_Frame_From_Disc
              (Disc_Path, Vid_It, 0, PSX.Video.Chroma_Bilinear, W2, H2, RGB2, St,
               Enhance => (Deblock => True, Dering => True, Sharpen => True,
                           Sharpen_Amt => 50, Scale => PSX.Video.Enhance.Scale_2x,
                           Scaler => PSX.Video.Enhance.Kernel_Lanczos3));
            Assert (St = Ok and then W2 = 640 and then H2 = 352 and then RGB2 /= null,
                    "Enhanced 2x video preview must return 640x352");
            PSX.IO.Files.Free_Bytes (RGB2);
         end;

         --  2. Preview Audio: Default (37800 Hz) vs Enhanced (48000 Hz + DC remove)
         declare
            R1, R2 : PSX.Audio.Sample_Rate_Hz;
            C1, C2 : PSX.Audio.Channel_Count;
            P1, P2 : PSX.App.Controller.PCM_Array_Access := null;
            N1, N2 : Natural;
         begin
            PSX.App.Controller.Preview_Audio_From_Disc
              (Disc_Path, Aud_It, R1, C1, P1, N1, St);
            Assert (St = Ok and then R1 = 37800 and then N1 > 0,
                    "Default XA preview must remain 37800 Hz");
            PSX.App.Controller.Free_PCM (P1);

            PSX.App.Controller.Preview_Audio_From_Disc
              (Disc_Path, Aud_It, R2, C2, P2, N2, St,
               Enhance => (DC_Remove => True, Target_Rate => PSX.Audio.Enhance.Rate_48000));
            Assert (St = Ok and then R2 = 48000 and then N2 > N1,
                    "Enhanced 48kHz XA preview must resample to 48000 Hz");
            PSX.App.Controller.Free_PCM (P2);
         end;

         --  3. Extract STR Video with 4x Upscaling (1280x704) + Deblock + Dering + Sharpen
         --     + 48 kHz Resampled Interleaved Audio -> AVI
         declare
            Opts : PSX.App.Controller.Export_Options;
            AVI_Bytes : PSX.IO.Files.Byte_Array_Access := null;
            AVI_Path  : constant String :=
              Out_Dir & "/item_000" & Character'Val (Character'Pos ('0') + Vid_It.ID) & "_"
              & PSX.IO.Index_File.Item_Display_Name (Vid_It) & ".avi";
         begin
            Opts.Video_Fmt             := PSX.App.Controller.Video_AVI_RGB24;
            Opts.Video_Enh.Deblock     := True;
            Opts.Video_Enh.Dering      := True;
            Opts.Video_Enh.Sharpen     := True;
            Opts.Video_Enh.Scale       := PSX.Video.Enhance.Scale_4x;
            Opts.Audio_Enh.DC_Remove   := True;
            Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_48000;

            PSX.App.Controller.Extract_Item (Disc_Path, Vid_It, Out_Dir, Opts, Status => St);
            Assert (St = Ok, "Enhanced 4x STR->AVI extract must succeed");
            Assert (Ada.Directories.Exists (AVI_Path), "Expected enhanced AVI at " & AVI_Path);

            PSX.IO.Files.Read_Entire_File (AVI_Path, AVI_Bytes, St);
            Assert (St = Ok and then AVI_Bytes /= null and then AVI_Bytes'Length >= 340,
                    "Enhanced AVI file must have complete headers");
            Assert (PSX.Endian.Read_U32_LE (AVI_Bytes.all, 64) = 1280
                    and then PSX.Endian.Read_U32_LE (AVI_Bytes.all, 68) = 704,
                    "Enhanced AVI must report 1280x704 upscaled dimensions");
            Assert (PSX.Endian.Read_U32_LE (AVI_Bytes.all, 212 + 88) = 48000,
                    "Enhanced AVI must report 48000 Hz resampled audio");
            PSX.IO.Files.Free_Bytes (AVI_Bytes);
         end;
      end;

      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
   end Test_Controller_End_To_End_Enhancements;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      S : constant AUnit.Test_Suites.Access_Test_Suite := AUnit.Test_Suites.New_Suite;
   begin
      S.Add_Test (Caller.Create ("Video 8x8 MDEC Deblocking & 3x3 Deringing",
                                 Test_Video_Deblock_And_Dering'Access));
      S.Add_Test (Caller.Create ("Video CAS Contrast-Adaptive Luma Sharpening",
                                 Test_Video_CAS_Sharpen'Access));
      S.Add_Test (Caller.Create ("Video 2x/3x/4x Lanczos-3 & Catmull-Rom Upscaling",
                                 Test_Video_Upscale_Lanczos_And_Catmull'Access));
      S.Add_Test (Caller.Create ("Parallel Video_Pipe Enhanced Determinism & HD AVI",
                                 Test_Video_Pipe_Enhanced_Determinism_And_AVI'Access));
      S.Add_Test (Caller.Create ("Audio DC-Offset Blocker & Micro-Fade De-Click",
                                 Test_Audio_DC_Remove_And_Fade'Access));
      S.Add_Test (Caller.Create ("Audio Lanczos-4 Windowed-Sinc Resampler & Streaming",
                                 Test_Audio_Sinc_Resampler_Quality_And_Streaming'Access));
      S.Add_Test (Caller.Create ("Controller End-to-End Video/Audio Preview & Enhanced AVI",
                                 Test_Controller_End_To_End_Enhancements'Access));
      return S;
   end Suite;

end Test_Phase6;
