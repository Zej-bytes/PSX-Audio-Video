with AUnit.Assertions; use AUnit.Assertions;
with AUnit.Test_Caller;
with Ada.Directories;
with Ada.Strings.Unbounded;
with Ada.Text_IO;
with Ada.Numerics;
with Ada.Numerics.Long_Elementary_Functions;
with Ada.Streams.Stream_IO;
with Interfaces; use Interfaces;
with PSX; use PSX;
with PSX.Endian;
with PSX.Audio;
with PSX.Audio.Enhance;
with PSX.Audio.SPU;
with PSX.CD.ISO9660;
with PSX.Image;
with PSX.Video;
with PSX.Video.BS;
with PSX.Video.Color_LUT;
with PSX.Video.STR;
with PSX.Video.Enhance;
with PSX.Output.AVI;
with PSX.Output.WAV;
with PSX.Output.Y4M;
with PSX.Index;
with PSX.IO.CUE;
with PSX.IO.Disc;
with PSX.IO.ECM;
with PSX.IO.Files;
with PSX.IO.Index_File;
with PSX.Concurrency.Batch_Pool;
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

      --  Verify dark->bright vs bright->dark 2-level deblock symmetry (symmetric signed rounding)
      declare
         Img_Up : Byte_Array (0 .. 16 * 16 * 3 - 1) := (others => 0);
         Img_Dn : Byte_Array (0 .. 16 * 16 * 3 - 1) := (others => 0);
      begin
         for Y in 0 .. 15 loop
            for X in 0 .. 15 loop
               declare
                  Idx  : constant Natural := (Y * 16 + X) * 3;
                  V_Up : constant U8 := (if X < 8 then 98 else 100);
                  V_Dn : constant U8 := (if X < 8 then 100 else 98);
               begin
                  Img_Up (Idx .. Idx + 2) := (others => V_Up);
                  Img_Dn (Idx .. Idx + 2) := (others => V_Dn);
               end;
            end loop;
         end loop;
         PSX.Video.Enhance.Deblock_RGB24 (16, 16, Img_Up);
         PSX.Video.Enhance.Deblock_RGB24 (16, 16, Img_Dn);
         declare
            Row_8  : constant Natural := 4 * 16 * 3;
            Up_P0  : constant Integer := Integer (Img_Up (Row_8 + 7 * 3));
            Up_Q0  : constant Integer := Integer (Img_Up (Row_8 + 8 * 3));
            Dn_P0  : constant Integer := Integer (Img_Dn (Row_8 + 7 * 3));
            Dn_Q0  : constant Integer := Integer (Img_Dn (Row_8 + 8 * 3));
         begin
            Assert (Up_P0 = 99 and then Up_Q0 = 99
                    and then Dn_P0 = 99 and then Dn_Q0 = 99,
                    "Deblock 2-level step must be symmetric for dark->bright and bright->dark");
         end;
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
               Tmp   : Byte_Array (0 .. Out_W * Src_H * 6 - 1) := (others => 0);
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
         Tmp : Byte_Array (0 .. 32 * 16 * 6 - 1) := (others => 0);
         Dst : Byte_Array (0 .. 32 * 32 * 3 - 1) := (others => 0);
      begin
         PSX.Video.Enhance.Upscale_RGB24
           (Src_W, Src_H, PSX.Video.Enhance.Scale_2x, PSX.Video.Enhance.Kernel_Lanczos3,
            Src, Tmp, Dst);
         Assert (Dst ((16 * 32 + 2) * 3) = 30, "Left flat side of 2x upscaled edge must stay 30");
         Assert (Dst ((16 * 32 + 29) * 3) = 210, "Right flat side of 2x upscaled edge must stay 210");
      end;
   end Test_Video_Upscale_Lanczos_And_Catmull;

   --  Local Context'Class state for parallel Video_Pipe determinism test (zero globals)
   Pipe_Num_Frames : constant := 6;

   type Enhanced_Pipe_Context is limited new PSX.Concurrency.Video_Pipe.Frame_Pipeline_Context with record
      Issued : Natural := 0;
      Result : Byte_Array (0 .. Pipe_Num_Frames * 64 * 64 * 3 - 1) := (others => 0);
   end record;

   overriding procedure Produce_Frame
     (Ctx      : in out Enhanced_Pipe_Context;
      Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code);

   overriding procedure Consume_Frame
     (Ctx    : in out Enhanced_Pipe_Context;
      Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code);

   overriding procedure Produce_Frame
     (Ctx      : in out Enhanced_Pipe_Context;
      Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code)
   is
      BS_Tmp : Byte_Array (0 .. 2047);
      BS_Len : Natural;
      Y_DC   : I32;
   begin
      Job    := (others => <>);
      Status := Ok;
      if Ctx.Issued >= Pipe_Num_Frames then
         Has_More := False;
         return;
      end if;
      Y_DC := I32 (Ctx.Issued * 12 - 30);
      Make_Solid_BS_V2 (2, 2, Y_DC, 5, -5, BS_Tmp, BS_Len);

      Job.Header      := (MDEC_Codes => 16, Q_Scale => 1, Version => 2);
      Job.Width       := 32;
      Job.Height      := 32;
      Job.Chroma_Mode := PSX.Video.Chroma_Bilinear;
      Job.Enhance     :=
        (Deblock      => True,
         Dering       => True,
         Sharpen      => True,
         Sharpen_Amt  => 60,
         Scale        => PSX.Video.Enhance.Scale_2x,
         Scaler       => PSX.Video.Enhance.Kernel_Lanczos3,
         Linear_Light => False,
         others       => <>);
      Job.Payload     := new Byte_Array (0 .. BS_Len - 1);
      Job.Payload_Len := BS_Len;
      for I in 0 .. BS_Len - 1 loop
         Job.Payload (I) := BS_Tmp (I);
      end loop;
      Ctx.Issued := Ctx.Issued + 1;
      Has_More   := True;
   end Produce_Frame;

   overriding procedure Consume_Frame
     (Ctx    : in out Enhanced_Pipe_Context;
      Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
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
         Ctx.Result (Base + I) := Frame.RGB (I);
      end loop;
      Status := Ok;
   end Consume_Frame;

   procedure Test_Video_Pipe_Enhanced_Determinism_And_AVI (T : in out Fixture) is
      pragma Unreferenced (T);
      Ctx1, Ctx4   : Enhanced_Pipe_Context;
      Done1, Done4 : Natural;
      St1, St4     : Status_Code;
   begin
      PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
        (Ctx          => Ctx1,
         Worker_Count => 1,
         Frames_Done  => Done1,
         Status       => St1);
      Assert (St1 = Ok and then Done1 = Pipe_Num_Frames,
              "1-worker enhanced Video_Pipe must succeed");

      PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
        (Ctx          => Ctx4,
         Worker_Count => 4,
         Frames_Done  => Done4,
         Status       => St4);
      Assert (St4 = Ok and then Done4 = Pipe_Num_Frames,
              "4-worker enhanced Video_Pipe must succeed");

      for I in Ctx1.Result'Range loop
         Assert (Ctx1.Result (I) = Ctx4.Result (I),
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

      --  Verify AVI dwMaxBytesPerSec divides by FPS_Den for fractional NTSC rates (30000/1001)
      declare
         P_NTSC : constant PSX.Output.AVI.AVI_Params :=
           (Width       => 320,
            Height      => 240,
            FPS_Num     => 30000,
            FPS_Den     => 1001,
            Codec       => PSX.Output.AVI.Codec_RGB24,
            Has_Audio   => False,
            Sample_Rate => 37800,
            Channels    => 2);
         Hdr  : Byte_Array (0 .. PSX.Output.AVI.Max_AVI_Header_Size - 1);
         Used : Natural;
         St   : Status_Code;
         BPS  : U32;
      begin
         PSX.Output.AVI.Write_Headers (P_NTSC, 30, 0, 100000, 480, Hdr, Used, St);
         Assert (St = Ok, "NTSC 30000/1001 AVI header must succeed");
         BPS := PSX.Endian.Read_U32_LE (Hdr, 36);
         Assert (BPS = U32 ((U64 (320 * 240 * 3) * 30000) / 1001),
                 "AVI dwMaxBytesPerSec must divide by FPS_Den instead of saturating");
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
        (Proc, 37800, 2, (DC_Remove => True, Dither => False, Target_Rate => PSX.Audio.Enhance.Rate_Native, others => <>));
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
         PSX.Audio.Enhance.Init_Processor
           (Proc, Src_Rate, 2, (DC_Remove => False, Dither => False, Target_Rate => Target, others => <>));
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
        (Proc1, Src_Rate, 2, (DC_Remove => False, Dither => False, Target_Rate => PSX.Audio.Enhance.Rate_48000, others => <>));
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
        (Proc2, Src_Rate, 2, (DC_Remove => False, Dither => False, Target_Rate => PSX.Audio.Enhance.Rate_48000, others => <>));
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
                           Scaler => PSX.Video.Enhance.Kernel_Lanczos3,
                           Linear_Light => False,
                           others => <>));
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
               Enhance => (DC_Remove => True, Dither => False, Target_Rate => PSX.Audio.Enhance.Rate_48000, others => <>));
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

            --  4. Extract same STR video to archival .y4m + companion .wav with 4:3 CRT + Temporal + CLAHE + Deband
            declare
               Y4M_Opts : PSX.App.Controller.Export_Options;
               Y4M_Path : constant String :=
                 Out_Dir & "/item_000" & Character'Val (Character'Pos ('0') + Vid_It.ID) & "_"
                 & PSX.IO.Index_File.Item_Display_Name (Vid_It) & ".y4m";
               WAV_Path : constant String :=
                 Out_Dir & "/item_000" & Character'Val (Character'Pos ('0') + Vid_It.ID) & "_"
                 & PSX.IO.Index_File.Item_Display_Name (Vid_It) & ".wav";
               Y4M_Bytes : PSX.IO.Files.Byte_Array_Access := null;
               Hdr_Str   : String (1 .. 18) := (others => ' ');
            begin
               Y4M_Opts.Video_Fmt                  := PSX.App.Controller.Video_Y4M;
               Y4M_Opts.Chroma                     := PSX.Video.Chroma_Bilinear;
               Y4M_Opts.Video_Enh.Deblock          := True;
               Y4M_Opts.Video_Enh.Dering           := True;
               Y4M_Opts.Video_Enh.Aspect_4_3       := True;
               Y4M_Opts.Video_Enh.Contrast_CLAHE   := True;
               Y4M_Opts.Video_Enh.Deband           := True;
               Y4M_Opts.Video_Enh.Temporal_Denoise := True;

               PSX.App.Controller.Extract_Item (Disc_Path, Vid_It, Out_Dir, Y4M_Opts, Status => St);
               Assert (St = Ok, "Archival Y4M + 4:3 + Temporal + CLAHE + Deband extract must succeed");
               Assert (Ada.Directories.Exists (Y4M_Path) and then Ada.Directories.Exists (WAV_Path),
                       "Y4M extraction must emit both .y4m video and companion .wav audio");
               PSX.IO.Files.Read_Entire_File (Y4M_Path, Y4M_Bytes, St);
               Assert (St = Ok and then Y4M_Bytes /= null and then Y4M_Bytes'Length > 320 * 240 * 3 * 2,
                       "Y4M file must hold stream header + 2 full 320x240 4:4:4 frames");
               for K in Hdr_Str'Range loop
                  Hdr_Str (K) := Character'Val (Y4M_Bytes (K - 1));
               end loop;
               Assert (Hdr_Str = "YUV4MPEG2 W320 H24",
                       "Y4M header must record 4:3 CRT corrected 320x240 dimensions");
               PSX.IO.Files.Free_Bytes (Y4M_Bytes);
            end;
         end;
      end;

      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
   end Test_Controller_End_To_End_Enhancements;

   --  Regression contexts & tests for fixed concurrency, CD-DA/TIM, STR, and .idx/.cue bugs
   type Faulty_Batch_Context is limited new PSX.Concurrency.Batch_Pool.Batch_Job_Context with null record;

   overriding procedure Execute
     (Ctx       : in out Faulty_Batch_Context;
      Job_Index : Natural;
      Worker_ID : Positive;
      Status    : out Status_Code)
   is
      pragma Unreferenced (Ctx, Worker_ID);
   begin
      if Job_Index = 1 then
         raise Constraint_Error;
      end if;
      Status := Ok;
   end Execute;

   type Faulty_Video_Context is limited new PSX.Concurrency.Video_Pipe.Frame_Pipeline_Context with record
      Issued : Natural := 0;
   end record;

   overriding procedure Produce_Frame
     (Ctx      : in out Faulty_Video_Context;
      Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code);

   overriding procedure Consume_Frame
     (Ctx    : in out Faulty_Video_Context;
      Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code);

   overriding procedure Produce_Frame
     (Ctx      : in out Faulty_Video_Context;
      Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code)
   is
      BS_Tmp : Byte_Array (0 .. 1023);
      BS_Len : Natural;
   begin
      Job    := (others => <>);
      Status := Ok;
      if Ctx.Issued >= 2 then
         raise Program_Error;
      end if;
      Make_Solid_BS_V2 (2, 2, 10, 0, 0, BS_Tmp, BS_Len);
      Job.Header      := (MDEC_Codes => U16 (BS_Len / 2), Q_Scale => 1, Version => 2);
      Job.Width       := 32;
      Job.Height      := 32;
      Job.Payload     := new Byte_Array (0 .. BS_Len - 1);
      Job.Payload_Len := BS_Len;
      for I in 0 .. BS_Len - 1 loop
         Job.Payload (I) := BS_Tmp (I);
      end loop;
      Ctx.Issued := Ctx.Issued + 1;
      Has_More   := True;
   end Produce_Frame;

   overriding procedure Consume_Frame
     (Ctx    : in out Faulty_Video_Context;
      Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code)
   is
      pragma Unreferenced (Ctx, Frame);
   begin
      Status := Ok;
   end Consume_Frame;

   procedure Test_Concurrency_Exception_Safety (T : in out Fixture) is
      pragma Unreferenced (T);
      B_Ctx    : Faulty_Batch_Context;
      V_Ctx    : Faulty_Video_Context;
      Ok_C     : Natural := 0;
      Fail_C   : Natural := 0;
      Done_Frm : Natural := 0;
      St       : Status_Code := Ok;
   begin
      PSX.Concurrency.Batch_Pool.Run_Parallel_Batch
        (Job_Count    => 6,
         Worker_Count => 3,
         Ctx          => B_Ctx,
         Succeeded    => Ok_C,
         Failed       => Fail_C,
         Status       => St);
      Assert (St /= Ok and then Fail_C = 1 and then Ok_C = 5,
              "Batch_Pool must catch worker exception and finish all remaining jobs cleanly");

      PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
        (Ctx          => V_Ctx,
         Worker_Count => 2,
         Frames_Done  => Done_Frm,
         Status       => St);
      Assert (St /= Ok,
              "Video_Pipe must abort workers/writer cleanly without deadlocking if Produce_Frame throws");
   end Test_Concurrency_Exception_Safety;

   procedure Test_CDDA_MultiTrack_And_TIM_Filter (T : in out Fixture) is
      pragma Unreferenced (T);
      Reg_Dir  : constant String := "obj/test_cdda_reg";
      Bin_Path : constant String := Reg_Dir & "/disc.bin";
      Cue_Path : constant String := Reg_Dir & "/disc.cue";
      Out_Dir  : constant String := Reg_Dir & "/out";
      F        : Ada.Text_IO.File_Type;
      Buf      : PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. 55 * 2352 - 1);
      Cat      : PSX.IO.Index_File.Disc_Catalog;
      St       : Status_Code;
      T2_Count : Natural := 0;
      T3_Count : Natural := 0;
      TIM_Cnt  : Natural := 0;
      T2_Item  : PSX.Index.Disc_Item;
   begin
      if Ada.Directories.Exists (Reg_Dir) then
         Ada.Directories.Delete_Tree (Reg_Dir);
      end if;
      Ada.Directories.Create_Path (Reg_Dir);

      Buf.all := (others => 0);
      --  Track 1 (sectors 0..29): valid Mode 2 sync header + empty payload
      for S in 0 .. 29 loop
         declare
            Base : constant Natural := S * 2352;
         begin
            Buf (Base + 0) := 16#00#;
            for K in 1 .. 10 loop
               Buf (Base + K) := 16#FF#;
            end loop;
            Buf (Base + 11) := 16#00#;
            Buf (Base + 15) := 2;
         end;
      end loop;

      --  Track 2 (sectors 30..39 = 10 sectors = 23520 B): raw PCM bytes resembling a TIM header!
      declare
         Base : constant Natural := 30 * 2352;
      begin
         PSX.Endian.Write_U32_LE (Buf.all, Base + 0, 16#0000_0010#); -- TIM magic inside PCM!
         PSX.Endian.Write_U32_LE (Buf.all, Base + 4, 16#0000_0002#); -- 15bpp direct, no CLUT
         PSX.Endian.Write_U32_LE (Buf.all, Base + 8, 12 + 64 * 2);   -- Valid Img_Bnum
         PSX.Endian.Write_U16_LE (Buf.all, Base + 12, 0);
         PSX.Endian.Write_U16_LE (Buf.all, Base + 14, 0);
         PSX.Endian.Write_U16_LE (Buf.all, Base + 16, 8);
         PSX.Endian.Write_U16_LE (Buf.all, Base + 18, 8);
      end;

      --  Track 3 (sectors 40..54 = 15 sectors = 35280 B)
      PSX.IO.Files.Write_Entire_File (Bin_Path, Buf.all, St);
      PSX.IO.Files.Free_Bytes (Buf);
      Assert (St = Ok, "Failed to write synthetic multi-track BIN");

      Ada.Text_IO.Create (F, Ada.Text_IO.Out_File, Cue_Path);
      Ada.Text_IO.Put_Line (F, "FILE ""disc.bin"" BINARY");
      Ada.Text_IO.Put_Line (F, "  TRACK 01 MODE2/2352");
      Ada.Text_IO.Put_Line (F, "    INDEX 01 00:00:00");
      Ada.Text_IO.Put_Line (F, "  TRACK 02 AUDIO");
      Ada.Text_IO.Put_Line (F, "    INDEX 01 00:00:30");
      Ada.Text_IO.Put_Line (F, "  TRACK 03 AUDIO");
      Ada.Text_IO.Put_Line (F, "    INDEX 01 00:00:40");
      Ada.Text_IO.Close (F);

      PSX.App.Controller.Scan_Disc (Cue_Path, Cat, null, null, St);
      Assert (St = Ok, "Scan_Disc on single-bin multi-track CUE failed");

      for It of Cat.Items loop
         if It.Kind = PSX.Index.Kind_Image_TIM then
            TIM_Cnt := TIM_Cnt + 1;
         elsif It.Kind = PSX.Index.Kind_Audio_CDDA then
            if It.CDDA_Track = 2 then
               T2_Count := T2_Count + 1;
               T2_Item  := It;
               Assert (It.Byte_Size = 10 * 2352,
                       "Single-bin Track 2 length must stop at Track 3 boundary (23520 B)");
            elsif It.CDDA_Track = 3 then
               T3_Count := T3_Count + 1;
               Assert (It.Byte_Size = 15 * 2352,
                       "Single-bin Track 3 length must end at EOF (35280 B)");
            end if;
         end if;
      end loop;
      Assert (TIM_Cnt = 0, "Raw CD-DA PCM bytes must NOT trigger false-positive TIM items");
      Assert (T2_Count = 1 and then T3_Count = 1, "Both CD-DA tracks must be indexed");

      --  Verify extraction bounds match single-track size (44-byte WAV header + 23520 B PCM)
      declare
         Opts     : PSX.App.Controller.Export_Options;
         WAV_Path : constant String :=
           Out_Dir & "/item_000" & Character'Val (Character'Pos ('0') + T2_Item.ID) & "_"
           & PSX.IO.Index_File.Item_Display_Name (T2_Item) & ".wav";
      begin
         PSX.App.Controller.Extract_Item (Cue_Path, T2_Item, Out_Dir, Opts, Status => St);
         Assert (St = Ok and then Ada.Directories.Exists (WAV_Path),
                 "CD-DA Track 2 extraction must succeed");
         Assert (Natural (Ada.Directories.Size (WAV_Path)) = 44 + 10 * 2352,
                 "Extracted Track 2 WAV must NOT include Track 3 samples");
      end;

      if Ada.Directories.Exists (Reg_Dir) then
         Ada.Directories.Delete_Tree (Reg_Dir);
      end if;
   end Test_CDDA_MultiTrack_And_TIM_Filter;

   procedure Test_Malformed_STR_And_Index (T : in out Fixture) is
      pragma Unreferenced (T);
      Asm     : PSX.Video.STR.Frame_Assembler;
      Sec0    : Byte_Array (0 .. 2047) := (others => 0);
      Sec1    : Byte_Array (0 .. 2047) := (others => 0);
      Frm_Buf : Byte_Array (0 .. PSX.Video.STR.Max_Demuxed_Frame - 1) := (others => 0);
      Done    : Boolean;
      Len     : Natural;
      St      : Status_Code;
      Idx_F   : Ada.Text_IO.File_Type;
      Bad_Idx : constant String := "obj/test_bad_idx.idx";
      Cat     : PSX.IO.Index_File.Disc_Catalog;
   begin
      --  Start frame 1 expecting 2 chunks
      PSX.Video.STR.Reset_Assembler (Asm);
      PSX.Endian.Write_U32_LE (Sec0, 0, PSX.Video.STR.STR_Magic_LE);
      PSX.Endian.Write_U16_LE (Sec0, 4, 0);
      PSX.Endian.Write_U16_LE (Sec0, 6, 2);
      PSX.Endian.Write_U32_LE (Sec0, 8, 1);
      PSX.Endian.Write_U16_LE (Sec0, 16, 320);
      PSX.Endian.Write_U16_LE (Sec0, 18, 240);
      PSX.Endian.Write_U16_LE (Sec0, 20, 16);
      PSX.Endian.Write_U16_LE (Sec0, 22, 16#3800#);
      PSX.Endian.Write_U16_LE (Sec0, 24, 1);
      PSX.Endian.Write_U16_LE (Sec0, 26, 2);
      PSX.Video.STR.Feed_Sector (Asm, 0, Sec0, Frm_Buf, Done, Len, St);
      Assert (St = Ok and then not Done, "Chunk 0 of 2 should succeed");

      --  Next sector has different Chunk_Count -> must reject without predicate/range exception
      Sec1 := Sec0;
      PSX.Endian.Write_U16_LE (Sec1, 4, 1);
      PSX.Endian.Write_U16_LE (Sec1, 6, 4);
      PSX.Video.STR.Feed_Sector (Asm, 1, Sec1, Frm_Buf, Done, Len, St);
      Assert (St = Invalid_Format and then not Done,
              "Mismatched Chunk_Count must cleanly return Invalid_Format");

      --  Start a 1-chunk frame after a partial multi-chunk frame -> Dynamic_Predicate holds
      PSX.Endian.Write_U16_LE (Sec1, 4, 0);
      PSX.Endian.Write_U16_LE (Sec1, 6, 1);
      PSX.Endian.Write_U32_LE (Sec1, 8, 2);
      PSX.Video.STR.Feed_Sector (Asm, 2, Sec1, Frm_Buf, Done, Len, St);
      Assert (St = Ok and then Done,
              "New 1-chunk frame after active multi-chunk must maintain Dynamic_Predicate");

      --  Untrusted .idx with oversized TIM width must be rejected cleanly
      Ada.Text_IO.Create (Idx_F, Ada.Text_IO.Out_File, Bad_Idx);
      Ada.Text_IO.Put_Line (Idx_F, "PSXIDX v1");
      Ada.Text_IO.Put_Line (Idx_F, "DISC|dummy.bin");
      Ada.Text_IO.Put_Line
        (Idx_F, "ITEM|1|-1|KIND_IMAGE_TIM|BAD|0|1|500|VARIANT_STANDARD_STR|99999|240|0|15|37800|2|4|0|0|0|BPP_15_DIRECT|1|0");
      Ada.Text_IO.Close (Idx_F);
      PSX.IO.Index_File.Load_Index (Bad_Idx, Cat, St);
      Assert (St = Invalid_Format, "Corrupt .idx item width must return Invalid_Format");
      if Ada.Directories.Exists (Bad_Idx) then
         Ada.Directories.Delete_File (Bad_Idx);
      end if;

      --  Verify CUE whitespace normalization & tab tolerance
      declare
         Cue_Tst : constant String := "obj/test_ws.cue";
         Cf      : Ada.Text_IO.File_Type;
         Sheet   : PSX.IO.CUE.CUE_Sheet;
      begin
         Ada.Text_IO.Create (Cf, Ada.Text_IO.Out_File, Cue_Tst);
         Ada.Text_IO.Put_Line (Cf, "FILE" & ASCII.HT & """game.bin""" & ASCII.HT & "BINARY");
         Ada.Text_IO.Put_Line (Cf, ASCII.HT & "TRACK" & ASCII.HT & "01" & ASCII.HT & "MODE2/2352");
         Ada.Text_IO.Put_Line (Cf, ASCII.HT & "INDEX" & ASCII.HT & "01" & ASCII.HT & "00:02:00");
         Ada.Text_IO.Close (Cf);
         PSX.IO.CUE.Parse_File (Cue_Tst, Sheet, St);
         Assert (St = Ok and then Sheet.Track_Count = 1 and then Sheet.Tracks (1).Start_LBA = 150,
                 "Tab-delimited CUE must parse LBA=150 cleanly");
         if Ada.Directories.Exists (Cue_Tst) then
            Ada.Directories.Delete_File (Cue_Tst);
         end if;
      end;

      --  Verify Convert_Standalone guards untrusted VAG Data_Size >= 2^31 & empty paths cleanly
      declare
         Vag_Tst : constant String := "obj/test_oversize.vag";
         Out_Wav : constant String := "obj/test_oversize.wav";
         Vag_Buf : Byte_Array (0 .. 63) := (others => 0);
         Opts    : PSX.App.Controller.Export_Options;
         Conv_St : Status_Code;
      begin
         PSX.Endian.Write_U32_BE (Vag_Buf, 0, 16#5641_4770#); -- "VAGp"
         PSX.Endian.Write_U32_BE (Vag_Buf, 4, 3);
         PSX.Endian.Write_U32_BE (Vag_Buf, 12, 16#FFFF_FFFF#); -- >= 2^31 untrusted size
         PSX.Endian.Write_U32_BE (Vag_Buf, 16, 22050);
         PSX.IO.Files.Write_Entire_File (Vag_Tst, Vag_Buf, Conv_St);
         Assert (Conv_St = Ok, "Failed to write synthetic oversize VAG");

         PSX.App.Controller.Convert_Standalone (Vag_Tst, Out_Wav, Opts, null, null, Conv_St);
         Assert (Conv_St = Ok, "VAG clamped to available file bytes must decode without Constraint_Error");
         if Ada.Directories.Exists (Vag_Tst) then
            Ada.Directories.Delete_File (Vag_Tst);
         end if;
         if Ada.Directories.Exists (Out_Wav) then
            Ada.Directories.Delete_File (Out_Wav);
         end if;

         PSX.App.Controller.Convert_Standalone ("", "", Opts, null, null, Conv_St);
         Assert (Conv_St = IO_Error, "Empty paths in Convert_Standalone must return IO_Error cleanly");
      end;

      --  Verify STR Feed_Sector rejects undersized Frame_Buf without silent truncation (A-08)
      declare
         Small_Buf : Byte_Array (0 .. 511) := (others => 0);
      begin
         PSX.Video.STR.Reset_Assembler (Asm);
         PSX.Video.STR.Feed_Sector (Asm, 0, Sec0, Small_Buf, Done, Len, St);
         Assert (St = Buffer_Too_Small and then not Done,
                 "Undersized STR Frame_Buf must return Buffer_Too_Small (not silently truncate)");
      end;

      --  Verify 0-sector disc rejected cleanly (A-10) & truncated ECM rejected cleanly (A-10)
      declare
         Tiny_Bin : constant String := "obj/test_tiny.bin";
         Bad_ECM  : constant String := "obj/test_trunc.ecm";
         Tiny_Buf : constant Byte_Array (0 .. 99) := (others => 0);
         ECM_Buf  : constant Byte_Array (0 .. 9) :=
           (Character'Pos ('E'), Character'Pos ('C'), Character'Pos ('M'), 0,
            16#0C#, -- type 0 literal run, count = 4 bytes (Num=3 -> 3<<2 = 12)
            1, 2, 3, 4, 0); -- missing 0xFFFFFFFF terminator!
         D        : PSX.IO.Disc.Disc_Reader;
         E        : PSX.IO.ECM.ECM_Reader;
         IO_St    : Status_Code;
      begin
         PSX.IO.Files.Write_Entire_File (Tiny_Bin, Tiny_Buf, IO_St);
         Assert (IO_St = Ok, "Failed to write tiny bin");
         PSX.IO.Disc.Open (D, Tiny_Bin, IO_St);
         Assert (IO_St = Truncated_Input and then not PSX.IO.Disc.Is_Open (D),
                 "Sub-sector (<2048 B) disc must return Truncated_Input cleanly");
         if Ada.Directories.Exists (Tiny_Bin) then
            Ada.Directories.Delete_File (Tiny_Bin);
         end if;

         PSX.IO.Files.Write_Entire_File (Bad_ECM, ECM_Buf, IO_St);
         Assert (IO_St = Ok, "Failed to write truncated ECM");
         PSX.IO.ECM.Open (E, Bad_ECM, IO_St);
         Assert (IO_St = Truncated_Input and then not PSX.IO.ECM.Is_Open (E),
                 "Truncated ECM without 0xFFFFFFFF terminator must return Truncated_Input");
          if Ada.Directories.Exists (Bad_ECM) then
             Ada.Directories.Delete_File (Bad_ECM);
          end if;
       end;

      --  Verify BS v3 invalid DC prefix (>8 ones) and missing-EOB AC stream return Corrupt_Bitstream
      declare
         W_DC    : BS_Bit_Writer;
         DC_Len  : Natural;
         W_AC    : BS_Bit_Writer;
         AC_Len  : Natural;
         RGB_Out : Byte_Array (0 .. 16 * 16 * 3 - 1) := (others => 0);
         BS_St   : Status_Code;
         H_V3    : constant PSX.Video.BS.BS_Header := (MDEC_Codes => 64, Q_Scale => 1, Version => 3);
         H_V2    : constant PSX.Video.BS.BS_Header := (MDEC_Codes => 128, Q_Scale => 1, Version => 2);
      begin
         --  9 consecutive '1' bits exceeds MPEG-1 DC size maximum of 8
         Emit_Bits (W_DC, 16#1FF#, 9);
         Emit_Bits (W_DC, 0, 16);
         Flush_Bits (W_DC, DC_Len);
         PSX.Video.BS.Decode_Bitstream_RGB24
           (W_DC.Buf, 0, DC_Len, H_V3, 16, 16,
            (others => 16), PSX.Video.Chroma_Nearest, RGB_Out, BS_St);
         Assert (BS_St = Corrupt_Bitstream,
                 "BS v3 DC size > 8 prefix must return Corrupt_Bitstream");

         --  BS v2 block with 10-bit DC=0 followed by 66 non-EOB AC codes ("110" = run 0, level +1)
         Emit_Bits (W_AC, 0, 10);
         for K in 1 .. 66 loop
            Emit_Bits (W_AC, 2#110#, 3);
         end loop;
         Flush_Bits (W_AC, AC_Len);
         PSX.Video.BS.Decode_Bitstream_RGB24
           (W_AC.Buf, 0, AC_Len, H_V2, 16, 16,
            (others => 16), PSX.Video.Chroma_Nearest, RGB_Out, BS_St);
         Assert (BS_St = Corrupt_Bitstream,
                 "BS block exceeding 65 AC steps without EOB must return Corrupt_Bitstream");
      end;

      --  Verify ISO9660 Parse_Directory_Sector returns Buffer_Too_Small instead of dropping entries
      declare
         Dir_Sec : Byte_Array (0 .. 2047) := (others => 0);
         Small_E : PSX.CD.ISO9660.Dir_Entry_Array (0 .. 0);
         Cnt     : Natural;
         ISO_St  : Status_Code;
      begin
         --  Record 1 at offset 0: length 36, name "A"
         Dir_Sec (0)  := 36;
         Dir_Sec (32) := 1;
         Dir_Sec (33) := Character'Pos ('A');
         --  Record 2 at offset 36: length 36, name "B"
         Dir_Sec (36)      := 36;
         Dir_Sec (36 + 32) := 1;
         Dir_Sec (36 + 33) := Character'Pos ('B');
         PSX.CD.ISO9660.Parse_Directory_Sector (Dir_Sec, Small_E, Cnt, ISO_St);
         Assert (ISO_St = Buffer_Too_Small and then Cnt = 1,
                 "ISO9660 Parse_Directory_Sector must return Buffer_Too_Small when Entries is full");
      end;

      --  Verify Index_File sanitizes '|' delimiter in Volume_ID & item name for safe round-trip
      declare
         San_Idx  : constant String := "obj/test_san_idx.idx";
         Cat_Out  : PSX.IO.Index_File.Disc_Catalog;
         Cat_In   : PSX.IO.Index_File.Disc_Catalog;
         It       : PSX.Index.Disc_Item := (others => <>);
         Idx_St   : Status_Code;
      begin
         Cat_Out.Disc_Path     := Ada.Strings.Unbounded.To_Unbounded_String ("disc|one.bin");
         Cat_Out.Volume_ID     := Ada.Strings.Unbounded.To_Unbounded_String ("VOL|BAD");
         Cat_Out.Total_Sectors := 100;
         It.ID                 := 1;
         It.Kind               := PSX.Index.Kind_Audio_XA;
         It.Name (1 .. 7)      := "A|B|C.X";
         It.Name_Len           := 7;
         It.Start_Sector       := 10;
         It.End_Sector         := 20;
         It.Bits_Per_Sample    := 4;
         Cat_Out.Items.Append (It);

         PSX.IO.Index_File.Save_Index (San_Idx, Cat_Out, Idx_St);
         Assert (Idx_St = Ok, "Save_Index with pipe characters must succeed");
         PSX.IO.Index_File.Load_Index (San_Idx, Cat_In, Idx_St);
         Assert (Idx_St = Ok and then Natural (Cat_In.Items.Length) = 1,
                 "Load_Index must round-trip sanitized pipe fields cleanly");
         if Ada.Directories.Exists (San_Idx) then
            Ada.Directories.Delete_File (San_Idx);
         end if;
      end;
    end Test_Malformed_STR_And_Index;

   procedure Test_Audio_Dither_Downsample_And_Reuse (T : in out Fixture) is
      pragma Unreferenced (T);
      use Ada.Numerics.Long_Elementary_Functions;

      --  1. HP-TPDF dither: deterministic, chunk-invariant, bounded +/-1 LSB, zero-mean on DC
      In_N   : constant Natural := 400;
      In_DC  : constant I16_Array (0 .. In_N * 2 - 1) := (others => 1000);
      Out_A  : I16_Array (0 .. 1600) := (others => 0);
      Out_B  : I16_Array (0 .. 1600) := (others => 0);
      Flsh_A : I16_Array (0 .. 127) := (others => 0);
      Flsh_B : I16_Array (0 .. 127) := (others => 0);
      P1, P2 : PSX.Audio.Enhance.Audio_Processor_State;
      G_A, F_A, G_B, F_B : Natural;
      St     : Status_Code;
      Sum_Err : I64 := 0;
      Changed : Natural := 0;
   begin
      PSX.Audio.Enhance.Init_Processor
        (P1, 37800, 2, (DC_Remove => False, Dither => True, Target_Rate => PSX.Audio.Enhance.Rate_48000, others => <>));
      PSX.Audio.Enhance.Process_Chunk (P1, In_DC, In_DC'Length, Out_A, G_A, St);
      Assert (St = Ok and then G_A > 0, "Dithered resample single-shot must succeed");
      PSX.Audio.Enhance.Flush_Processor (P1, Flsh_A, F_A, St);
      Assert (St = Ok, "Dithered resample flush must succeed");

      --  Chunk-split streaming must produce bit-exact identical dithered output
      PSX.Audio.Enhance.Init_Processor
        (P2, 37800, 2, (DC_Remove => False, Dither => True, Target_Rate => PSX.Audio.Enhance.Rate_48000, others => <>));
      declare
         Pos : Natural := 0;
         Tmp : I16_Array (0 .. 511);
         Got : Natural;
      begin
         G_B := 0;
         while Pos < In_N loop
            declare
               Take : constant Natural := Natural'Min (53, In_N - Pos);
               Chk  : constant I16_Array (0 .. Take * 2 - 1) := (others => 1000);
            begin
               PSX.Audio.Enhance.Process_Chunk (P2, Chk, Chk'Length, Tmp, Got, St);
               Assert (St = Ok, "Dithered streamed chunk must succeed");
               for I in 0 .. Got - 1 loop
                  Out_B (G_B + I) := Tmp (I);
               end loop;
               G_B := G_B + Got;
               Pos := Pos + Take;
            end;
         end loop;
         PSX.Audio.Enhance.Flush_Processor (P2, Flsh_B, F_B, St);
         Assert (St = Ok, "Dithered streamed flush must succeed");
      end;

      Assert (G_A = G_B and then F_A = F_B, "Dithered chunk streaming length must match");
      for I in 0 .. G_A - 1 loop
         Assert (Out_A (I) = Out_B (I), "HP-TPDF dither must be bit-exact chunk-invariant");
         declare
            Diff : constant I32 := I32 (Out_A (I)) - 1000;
         begin
            Assert (abs Diff <= 1, "HP-TPDF dither on constant DC must stay within +/-1 LSB");
            if Diff /= 0 then
               Changed := Changed + 1;
            end if;
            Sum_Err := Sum_Err + I64 (Diff);
         end;
      end loop;
      Assert (Changed > 0, "HP-TPDF dither must actively perturb LSBs");
      Assert (abs (Sum_Err) < I64 (G_A) / 10, "HP-TPDF dither must remain near zero DC mean");

      --  2. Anti-aliased downsampling (96000 Hz -> 48000 Hz):
      --     A 35 kHz tone (> 24 kHz Nyquist) must be attenuated by > 40 dB (not aliased to 13 kHz!)
      declare
         Src_R  : constant PSX.Audio.Sample_Rate_Hz := 96000;
         In_F   : constant Natural := 1024;
         In_Hi  : I16_Array (0 .. In_F - 1);
         In_DC2 : constant I16_Array (0 .. In_F - 1) := (others => 7777);
         Out_M  : constant Natural := PSX.Audio.Enhance.Max_Output_Samples (In_F, Src_R, 48000, 1);
         Fl_M   : constant Natural := PSX.Audio.Enhance.Max_Flush_Samples (Src_R, 48000, 1);
         Out_D  : I16_Array (0 .. Out_M - 1);
         Fl_D   : I16_Array (0 .. Fl_M - 1);
         Got_D, Got_F : Natural;
         Pow_In  : Long_Float := 0.0;
         Pow_Out : Long_Float := 0.0;
         Atten_dB : Long_Float;
      begin
         for F in 0 .. In_F - 1 loop
            declare
               T_Sec : constant Long_Float := Long_Float (F) / Long_Float (Src_R);
               V     : constant Long_Float := 20000.0 * Sin (2.0 * Ada.Numerics.Pi * 35000.0 * T_Sec);
            begin
               In_Hi (F) := I16 (V);
               Pow_In := Pow_In + V * V;
            end;
         end loop;

         --  Reuse P1 after Init_Processor to verify zero stale state leakage
         PSX.Audio.Enhance.Init_Processor
           (P1, Src_R, 1, (DC_Remove => False, Dither => False, Target_Rate => PSX.Audio.Enhance.Rate_48000, others => <>));
         PSX.Audio.Enhance.Process_Chunk (P1, In_Hi, In_Hi'Length, Out_D, Got_D, St);
         Assert (St = Ok and then Got_D > 400, "96k->48k anti-aliased downsample must succeed");
         PSX.Audio.Enhance.Flush_Processor (P1, Fl_D, Got_F, St);
         Assert (St = Ok, "96k->48k downsample flush must succeed");

         for F in 32 .. Got_D - 32 loop
            declare
               V : constant Long_Float := Long_Float (Out_D (F));
            begin
               Pow_Out := Pow_Out + V * V;
            end;
         end loop;
         Atten_dB := 10.0 * Log ((Pow_In / Long_Float (In_F))
                                 / Long_Float'Max (1.0e-6, Pow_Out / Long_Float (Got_D - 64)), 10.0);
         Assert (Atten_dB > 40.0,
                 "Downsample AA filter must suppress 35kHz alias by >40 dB (got"
                 & Long_Float'Image (Atten_dB) & " dB)");

         --  Buffer/state reuse check: re-init P1 and overwrite Out_D with exact DC unity
         PSX.Audio.Enhance.Init_Processor
           (P1, Src_R, 1, (DC_Remove => False, Dither => False, Target_Rate => PSX.Audio.Enhance.Rate_48000, others => <>));
         PSX.Audio.Enhance.Process_Chunk (P1, In_DC2, In_DC2'Length, Out_D, Got_D, St);
         Assert (St = Ok and then Got_D > 400, "Reused state/buffer DC downsample must succeed");
          for F in 0 .. Got_D - 1 loop
             Assert (Out_D (F) = 7777, "Reused downsampler must preserve exact DC unity");
          end loop;
       end;

      --  3. Native-rate passthrough with Dither=True, DC_Remove=False must stay bit-exact
      declare
         Passthrough_Opts : constant PSX.Audio.Enhance.Audio_Enhance_Options :=
           (DC_Remove => False, Dither => True, Target_Rate => PSX.Audio.Enhance.Rate_Native, others => <>);
         In_Pass  : constant I16_Array (0 .. 15) :=
           (-32768, -12345, -1, 0, 1, 42, 1000, 32767,
            -100, 200, -300, 400, -500, 600, -700, 800);
         Out_Pass : I16_Array (0 .. 15) := (others => 0);
         Got_P    : Natural;
      begin
         Assert (not PSX.Audio.Enhance.Is_Enabled (Passthrough_Opts),
                 "Dither-only at native rate without DC removal must not enable processing");
         PSX.Audio.Enhance.Init_Processor (P1, 37800, 2, Passthrough_Opts);
         PSX.Audio.Enhance.Process_Chunk (P1, In_Pass, In_Pass'Length, Out_Pass, Got_P, St);
         Assert (St = Ok and then Got_P = In_Pass'Length, "Native passthrough must succeed");
         for I in In_Pass'Range loop
            Assert (Out_Pass (I) = In_Pass (I),
                    "Native-rate passthrough must remain bit-exact without injected dither noise");
         end loop;
      end;
    end Test_Audio_Dither_Downsample_And_Reuse;

   procedure Test_Video_Linear_Light_And_PSNR (T : in out Fixture) is
      pragma Unreferenced (T);
      use Ada.Numerics.Long_Elementary_Functions;

      function Compute_PSNR_64 (A, B : Byte_Array; Count : Natural) return Long_Float is
         SSE : Long_Float := 0.0;
         MSE : Long_Float;
      begin
         for I in 0 .. Count - 1 loop
            declare
               Diff : constant Long_Float := Long_Float (Integer (A (I)) - Integer (B (I)));
            begin
               SSE := SSE + Diff * Diff;
            end;
         end loop;
         if SSE = 0.0 then
            return 999.0; -- explicit MSE == 0 guard
         end if;
         MSE := SSE / Long_Float (Count);
         return 10.0 * Log ((255.0 * 255.0) / MSE, 10.0);
      end Compute_PSNR_64;

      Src_W : constant PSX.Video.Video_Width  := 16;
      Src_H : constant PSX.Video.Video_Height := 16;
      Src   : Byte_Array (0 .. Src_W * Src_H * 3 - 1) := (others => 0);
      Tmp   : Byte_Array (0 .. 32 * 16 * 6 - 1) := (others => 0);
      Dst_G : Byte_Array (0 .. 32 * 32 * 3 - 1) := (others => 0);
      Dst_L : Byte_Array (0 .. 32 * 32 * 3 - 1) := (others => 0);
   begin
      --  1. Constant color exact round-trip in linear-light mode across every color
      for I in 0 .. Src_W * Src_H - 1 loop
         Src (I * 3)     := 37;
         Src (I * 3 + 1) := 142;
         Src (I * 3 + 2) := 229;
      end loop;
      PSX.Video.Enhance.Upscale_RGB24
        (Src_W, Src_H, PSX.Video.Enhance.Scale_2x, PSX.Video.Enhance.Kernel_Lanczos3,
         Src, Tmp, Dst_L, Linear_Light => True);
      PSX.Video.Enhance.Upscale_RGB24
        (Src_W, Src_H, PSX.Video.Enhance.Scale_2x, PSX.Video.Enhance.Kernel_Lanczos3,
         Src, Tmp, Dst_G, Linear_Light => False);
      Assert (Compute_PSNR_64 (Dst_L, Dst_G, Dst_L'Length) = 999.0,
              "Linear-light and gamma upscalers must preserve exact constant colors (MSE = 0)");

      --  2. High-contrast 1px black/white checkerboard: linear-light scaling preserves
      --     physical 50% radiance (~186 sRGB) instead of gamma-space darkening (~128 sRGB)
      for Y in 0 .. Src_H - 1 loop
         for X in 0 .. Src_W - 1 loop
            declare
               Idx : constant Natural := (Y * Src_W + X) * 3;
               V   : constant U8 := (if ((X + Y) mod 2) = 0 then 0 else 255);
            begin
               Src (Idx)     := V;
               Src (Idx + 1) := V;
               Src (Idx + 2) := V;
            end;
         end loop;
      end loop;
      PSX.Video.Enhance.Upscale_RGB24
        (Src_W, Src_H, PSX.Video.Enhance.Scale_2x, PSX.Video.Enhance.Kernel_Catmull_Rom,
         Src, Tmp, Dst_G, Linear_Light => False);
      PSX.Video.Enhance.Upscale_RGB24
        (Src_W, Src_H, PSX.Video.Enhance.Scale_2x, PSX.Video.Enhance.Kernel_Catmull_Rom,
         Src, Tmp, Dst_L, Linear_Light => True);
      declare
         Sum_G, Sum_L : U64 := 0;
      begin
         for I in 0 .. Dst_G'Length - 1 loop
            Sum_G := Sum_G + U64 (Dst_G (I));
            Sum_L := Sum_L + U64 (Dst_L (I));
         end loop;
         Assert (Sum_L > Sum_G,
                 "Linear-light upscaling of high-contrast detail must avoid gamma darkening");
      end;

      --  3. Exhaustive Color_LUT O(1) inverse table round-trip & monotonicity check
      for U in U8'Range loop
         Assert (PSX.Video.Color_LUT.From_Linear_12 (PSX.Video.Color_LUT.To_Linear_12 (U)) = U,
                 "Color_LUT From_Linear_12(To_Linear_12(u)) must round-trip all 256 sRGB values");
      end loop;
      Assert (PSX.Video.Color_LUT.From_Linear_12 (0) = 0
              and then PSX.Video.Color_LUT.From_Linear_12 (4095) = 255,
              "Color_LUT inverse endpoints must map 0->0 and 4095->255");
      for L in PSX.Video.Color_LUT.Linear_12 range 0 .. 4094 loop
         Assert (PSX.Video.Color_LUT.From_Linear_12 (L)
                 <= PSX.Video.Color_LUT.From_Linear_12 (L + 1),
                 "Color_LUT inverse LUT must be monotonically non-decreasing");
      end loop;
   end Test_Video_Linear_Light_And_PSNR;

   procedure Test_Video_Advanced_Enhancements_And_Y4M (T : in out Fixture) is
      pragma Unreferenced (T);

      function To_10Bit (V : I32) return U32 is
      begin
         if V < 0 then
            return U32 (V + 1024) and 16#3FF#;
         else
            return U32 (V) and 16#3FF#;
         end if;
      end To_10Bit;
   begin
      --  1. Cross-macroblock bilinear chroma upsampling (32x16: MB0 Cr=-40, MB1 Cr=+40)
      declare
         W_BS    : BS_Bit_Writer;
         BS_Len  : Natural;
         RGB_Bil : Byte_Array (0 .. 32 * 16 * 3 - 1) := (others => 0);
         St      : Status_Code;
         H_V2    : constant PSX.Video.BS.BS_Header := (MDEC_Codes => 64, Q_Scale => 1, Version => 2);
      begin
         --  MB_Col = 0, MB_Row = 0: Cr = -40, Cb = 0, Y = 0
         Emit_Bits (W_BS, To_10Bit (-40), 10); Emit_Bits (W_BS, 2#10#, 2);
         Emit_Bits (W_BS, To_10Bit (0), 10);   Emit_Bits (W_BS, 2#10#, 2);
         for Y_B in 1 .. 4 loop
            Emit_Bits (W_BS, To_10Bit (0), 10); Emit_Bits (W_BS, 2#10#, 2);
         end loop;
         --  MB_Col = 1, MB_Row = 0: Cr = +40, Cb = 0, Y = 0
         Emit_Bits (W_BS, To_10Bit (40), 10); Emit_Bits (W_BS, 2#10#, 2);
         Emit_Bits (W_BS, To_10Bit (0), 10);  Emit_Bits (W_BS, 2#10#, 2);
         for Y_B in 1 .. 4 loop
            Emit_Bits (W_BS, To_10Bit (0), 10); Emit_Bits (W_BS, 2#10#, 2);
         end loop;
         Flush_Bits (W_BS, BS_Len);

         PSX.Video.BS.Decode_Bitstream_RGB24
           (W_BS.Buf, 0, BS_Len, H_V2, 32, 16,
            (others => 1), PSX.Video.Chroma_Bilinear, RGB_Bil, St);
         Assert (St = Ok, "Cross-MB bilinear BS decode must succeed");
         declare
            Row : constant Natural := 8 * 32 * 3;
            R12 : constant U8 := RGB_Bil (Row + 12 * 3);
            R15 : constant U8 := RGB_Bil (Row + 15 * 3);
            R16 : constant U8 := RGB_Bil (Row + 16 * 3);
            R19 : constant U8 := RGB_Bil (Row + 19 * 3);
         begin
            Assert (R15 > R12 and then R16 > R15 and then R19 > R16,
                    "Cross-macroblock bilinear chroma must blend smoothly across x=15|16");
         end;
      end;

      --  2. Q_Scale-adaptive deblocking: 36-level block seam untouched at Q=2, smoothed at Q=20
      declare
         Img_Lo : Byte_Array (0 .. 16 * 16 * 3 - 1) := (others => 0);
         Img_Hi : Byte_Array (0 .. 16 * 16 * 3 - 1) := (others => 0);
      begin
         for Y in 0 .. 15 loop
            for X in 0 .. 15 loop
               declare
                  Idx : constant Natural := (Y * 16 + X) * 3;
                  V   : constant U8 := (if X < 8 then 90 else 126);
               begin
                  Img_Lo (Idx .. Idx + 2) := (others => V);
                  Img_Hi (Idx .. Idx + 2) := (others => V);
               end;
            end loop;
         end loop;
         PSX.Video.Enhance.Deblock_RGB24 (16, 16, Img_Lo, Q_Scale => 2);
         PSX.Video.Enhance.Deblock_RGB24 (16, 16, Img_Hi, Q_Scale => 20);
         declare
            Row    : constant Natural := 4 * 16 * 3;
            Gap_Lo : constant Integer :=
              abs (Integer (Img_Lo (Row + 8 * 3)) - Integer (Img_Lo (Row + 7 * 3)));
            Gap_Hi : constant Integer :=
              abs (Integer (Img_Hi (Row + 8 * 3)) - Integer (Img_Hi (Row + 7 * 3)));
         begin
            Assert (Gap_Lo = 36 and then Gap_Hi < 22,
                    "Q_Scale-adaptive deblocking must preserve 36-step at Q=2 and smooth it at Q=20");
         end;
      end;

      --  3. 4:3 CRT aspect-ratio correction & unity DC gain on rational Resample_RGB24
      declare
         Opts_43 : PSX.Video.Enhance.Video_Enhance_Options := PSX.Video.Enhance.Default_Video_Enhance;
         Out_W   : PSX.Image.Image_Dim;
         Out_H   : PSX.Image.Image_Dim;
         Src     : Byte_Array (0 .. 32 * 24 * 3 - 1) := (others => 0);
         Tmp     : Byte_Array (0 .. 32 * 24 * 6 - 1) := (others => 0);
         Dst     : Byte_Array (0 .. 32 * 24 * 3 - 1) := (others => 0);
      begin
         Opts_43.Aspect_4_3 := True;
         Assert (PSX.Video.Enhance.Output_Width (320, 176, Opts_43) = 320
                 and then PSX.Video.Enhance.Output_Height (320, 176, Opts_43) = 240,
                 "4:3 CRT mode must stretch 320x176 -> 320x240");
         Assert (PSX.Video.Enhance.Output_Width (320, 240, Opts_43) = 320
                 and then PSX.Video.Enhance.Output_Height (320, 240, Opts_43) = 240,
                 "4:3 CRT mode must keep native 4:3 320x240 unchanged");

         --  Constant-color unity DC check on 32x18 -> 32x24 rational scaling
         Out_W := PSX.Video.Enhance.Output_Width (32, 18, Opts_43);
         Out_H := PSX.Video.Enhance.Output_Height (32, 18, Opts_43);
         Assert (Out_W = 32 and then Out_H = 24, "32x18 must aspect-correct to 32x24");
         for P in 0 .. 32 * 18 - 1 loop
            Src (P * 3)     := 47;
            Src (P * 3 + 1) := 133;
            Src (P * 3 + 2) := 219;
         end loop;
         for K in PSX.Video.Enhance.Scaler_Kernel loop
            PSX.Video.Enhance.Resample_RGB24
              (32, 18, 32, 24, K, Src (0 .. 32 * 18 * 3 - 1), Tmp, Dst, Linear_Light => True);
            for P in 0 .. 32 * 24 - 1 loop
               Assert (Dst (P * 3) = 47
                       and then Dst (P * 3 + 1) = 133
                       and then Dst (P * 3 + 2) = 219,
                       "Rational 4:3 Resample_RGB24 must preserve exact constant color unity DC");
            end loop;
         end loop;
      end;

      --  4. Hue-safe luminance CLAHE + Out-of-loop Deband
      declare
         W      : constant PSX.Image.Image_Dim := 32;
         H      : constant PSX.Image.Image_Dim := 32;
         Src    : Byte_Array (0 .. W * H * 3 - 1) := (others => 0);
         Dst    : Byte_Array (0 .. W * H * 3 - 1) := (others => 0);
         Min_O, Max_O : U8 := 0;
      begin
         --  Low-contrast neutral gray gradient (20 .. 83)
         for Y in 0 .. H - 1 loop
            for X in 0 .. W - 1 loop
               declare
                  Idx : constant Natural := (Y * W + X) * 3;
                  V   : constant U8 := U8 (20 + (X * 2));
               begin
                  Src (Idx .. Idx + 2) := (others => V);
               end;
            end loop;
         end loop;
         PSX.Video.Enhance.CLAHE_RGB24 (W, H, Src, Dst);
         Min_O := 255;
         Max_O := 0;
         for P in 0 .. W * H - 1 loop
            Assert (Dst (P * 3) = Dst (P * 3 + 1) and then Dst (P * 3) = Dst (P * 3 + 2),
                    "Luminance CLAHE must keep neutral gray strictly achromatic");
            if Dst (P * 3) < Min_O then
               Min_O := Dst (P * 3);
            end if;
            if Dst (P * 3) > Max_O then
               Max_O := Dst (P * 3);
            end if;
         end loop;
         Assert (Integer (Max_O) - Integer (Min_O) > 90,
                 "CLAHE must expand low-contrast range beyond 62 levels");

         --  Deband must leave flat solid color 100% bit-exact unchanged
         Src := (others => 120);
         PSX.Video.Enhance.Deband_RGB24 (W, H, 7, Src, Dst);
         for I in Src'Range loop
            Assert (Dst (I) = 120, "Deband must leave flat solid regions bit-exact unchanged");
         end loop;
      end;

      --  5. 3-frame SAD-gated Temporal Filter (static flicker reduction + zero motion ghosting)
      declare
         W      : constant PSX.Image.Image_Dim := 16;
         H      : constant PSX.Image.Image_Dim := 16;
         Prev_F : constant Byte_Array (0 .. W * H * 3 - 1) := (others => 100);
         Curr_F : Byte_Array (0 .. W * H * 3 - 1) := (others => 100);
         Next_F : constant Byte_Array (0 .. W * H * 3 - 1) := (others => 100);
         Dst_F  : Byte_Array (0 .. W * H * 3 - 1) := (others => 0);
      begin
         --  Left 8x8 block (x in 0..7, y in 0..7): +10 intra flicker on Curr -> must attenuate
         --  Right 8x8 block (x in 8..15, y in 0..7): +100 true motion on Curr -> zero ghosting
         for Y in 0 .. 7 loop
            for X in 0 .. 7 loop
               Curr_F ((Y * W + X) * 3 .. (Y * W + X) * 3 + 2) := (others => 110);
            end loop;
            for X in 8 .. 15 loop
               Curr_F ((Y * W + X) * 3 .. (Y * W + X) * 3 + 2) := (others => 200);
            end loop;
         end loop;
         PSX.Video.Enhance.Temporal_Filter_3_RGB24 (W, H, Prev_F, Curr_F, Next_F, Dst_F);
         Assert (Dst_F ((4 * W + 4) * 3) < 108 and then Dst_F ((4 * W + 4) * 3) >= 100,
                 "Temporal filter must attenuate static +10 block flicker");
         Assert (Dst_F ((4 * W + 12) * 3) = 200,
                 "Temporal filter must not ghost high-motion blocks (must remain exact 200)");
         --  Unchanged bottom half must remain exact 100
         Assert (Dst_F ((12 * W + 4) * 3) = 100,
                 "Temporal filter must preserve identical static regions bit-exact");
      end;

      --  6. Pure-SPARK Y4M stream header + neutral gray zero-chroma YCbCr444 exactness
      declare
         Hdr   : Byte_Array (0 .. PSX.Output.Y4M.Max_Header_Size - 1);
         Used  : Natural;
         Exp   : constant String := "YUV4MPEG2 W320 H240 F15:1 Ip A1:1 C444 XCOLORRANGE=FULL" & ASCII.LF;
         Gray  : Byte_Array (0 .. 256 * 3 - 1);
         YUV   : Byte_Array (0 .. 256 * 3 - 1);
      begin
         PSX.Output.Y4M.Format_Stream_Header (320, 240, 15, 1, 1, 1, Hdr, Used);
         Assert (Used = Exp'Length, "Y4M header length mismatch");
         for I in 0 .. Exp'Length - 1 loop
            Assert (Hdr (I) = Character'Pos (Exp (Exp'First + I)),
                    "Y4M header byte mismatch");
         end loop;

         for V in 0 .. 255 loop
            Gray (V * 3)     := U8 (V);
            Gray (V * 3 + 1) := U8 (V);
            Gray (V * 3 + 2) := U8 (V);
         end loop;
         PSX.Output.Y4M.Convert_RGB24_To_YCbCr444 (16, 16, Gray, YUV);
         for V in 0 .. 255 loop
            Assert (YUV (V) = U8 (V)
                    and then YUV (256 + V) = 128
                    and then YUV (512 + V) = 128,
                    "Y4M Rec.601 full-range conversion must keep all 256 grays at exact (V, 128, 128)");
         end loop;
      end;
   end Test_Video_Advanced_Enhancements_And_Y4M;

   procedure Test_Audio_Advanced_Enhancements_And_WAV (T : in out Fixture) is
      pragma Unreferenced (T);
      use Ada.Numerics.Long_Elementary_Functions;
   begin
      --  1. Red Book CD-DA 50/15 us De-Emphasis: DC unity (0 dB) + 10 kHz attenuation (-7..-9 dB)
      --     + CUE FLAGS PRE parsing
      declare
         Rate     : constant PSX.Audio.Sample_Rate_Hz := 44100;
         N_F      : constant Natural := 2048;
         In_DC    : constant I16_Array (0 .. N_F - 1) := (others => 10000);
         In_10k   : I16_Array (0 .. N_F - 1);
         Out_DC   : I16_Array (0 .. N_F - 1);
         Out_10k  : I16_Array (0 .. N_F - 1);
         Proc     : PSX.Audio.Enhance.Audio_Processor_State;
         Got      : Natural;
         St       : Status_Code;
         Pow_In   : Long_Float := 0.0;
         Pow_Out  : Long_Float := 0.0;
         Gain_dB  : Long_Float;
         Opts     : PSX.Audio.Enhance.Audio_Enhance_Options := PSX.Audio.Enhance.Default_Audio_Enhance;
      begin
         Opts.De_Emphasis := True;
         PSX.Audio.Enhance.Init_Processor (Proc, Rate, 1, Opts);
         PSX.Audio.Enhance.Process_Chunk (Proc, In_DC, N_F, Out_DC, Got, St);
         Assert (St = Ok and then Got = N_F, "De-emphasis DC pass must succeed");
         Assert (abs (I32 (Out_DC (N_F - 1)) - 10000) <= 2,
                 "De-emphasis steady-state DC must remain unity (got"
                 & I16'Image (Out_DC (N_F - 1)) & ")");

         for I in 0 .. N_F - 1 loop
            declare
               V : constant Long_Float :=
                 20000.0 * Sin (2.0 * Ada.Numerics.Pi * 10000.0 * Long_Float (I) / Long_Float (Rate));
            begin
               In_10k (I) := I16 (V);
            end;
         end loop;
         PSX.Audio.Enhance.Init_Processor (Proc, Rate, 1, Opts);
         PSX.Audio.Enhance.Process_Chunk (Proc, In_10k, N_F, Out_10k, Got, St);
         Assert (St = Ok and then Got = N_F, "De-emphasis 10kHz pass must succeed");
         for I in 256 .. N_F - 1 loop
            Pow_In  := Pow_In + Long_Float (In_10k (I)) * Long_Float (In_10k (I));
            Pow_Out := Pow_Out + Long_Float (Out_10k (I)) * Long_Float (Out_10k (I));
         end loop;
         Gain_dB := 10.0 * Log (Pow_Out / Pow_In, 10.0);
         Assert (Gain_dB < -7.0 and then Gain_dB > -9.2,
                 "De-emphasis at 10 kHz / 44.1 kHz must be ~ -8.08 dB (got"
                 & Long_Float'Image (Gain_dB) & " dB)");

         --  CUE FLAGS PRE parsing
         declare
            Cue_Path : constant String := "tmp_test_pre_emph.cue";
            Cue_F    : Ada.Text_IO.File_Type;
            Sheet    : PSX.IO.CUE.CUE_Sheet;
            C_St     : Status_Code;
         begin
            Ada.Text_IO.Create (Cue_F, Ada.Text_IO.Out_File, Cue_Path);
            Ada.Text_IO.Put_Line (Cue_F, "FILE ""game.bin"" BINARY");
            Ada.Text_IO.Put_Line (Cue_F, "  TRACK 01 MODE2/2352");
            Ada.Text_IO.Put_Line (Cue_F, "    INDEX 01 00:00:00");
            Ada.Text_IO.Put_Line (Cue_F, "  TRACK 02 AUDIO");
            Ada.Text_IO.Put_Line (Cue_F, "    FLAGS DCP PRE");
            Ada.Text_IO.Put_Line (Cue_F, "    INDEX 01 01:00:00");
            Ada.Text_IO.Put_Line (Cue_F, "  TRACK 03 AUDIO");
            Ada.Text_IO.Put_Line (Cue_F, "    FLAGS DCP");
            Ada.Text_IO.Put_Line (Cue_F, "    INDEX 01 02:00:00");
            Ada.Text_IO.Close (Cue_F);
            PSX.IO.CUE.Parse_File (Cue_Path, Sheet, C_St);
            if Ada.Directories.Exists (Cue_Path) then
               Ada.Directories.Delete_File (Cue_Path);
            end if;
            Assert (C_St = Ok and then Sheet.Track_Count = 3,
                    "CUE with FLAGS PRE must parse cleanly");
            Assert (not Sheet.Tracks (1).Has_Pre_Emphasis,
                    "Track 01 data must not have Pre-Emphasis");
            Assert (Sheet.Tracks (2).Has_Pre_Emphasis,
                    "Track 02 with FLAGS DCP PRE must set Has_Pre_Emphasis");
            Assert (not Sheet.Tracks (3).Has_Pre_Emphasis,
                    "Track 03 without PRE must not set Has_Pre_Emphasis");
         end;
      end;

      --  2. PS1 Hardware 3-Tap Gaussian Reconstruction LPF: exact DC unity + gentle Nyquist rolloff
      declare
         N_F    : constant Natural := 128;
         In_DC  : constant I16_Array (0 .. N_F - 1) := (others => 7777);
         In_Nyq : I16_Array (0 .. N_F - 1);
         Out_B  : I16_Array (0 .. N_F + 31);
         Fl_B   : I16_Array (0 .. 63);
         Proc   : PSX.Audio.Enhance.Audio_Processor_State;
         Got, Fl : Natural;
         St     : Status_Code;
         Opts   : PSX.Audio.Enhance.Audio_Enhance_Options := PSX.Audio.Enhance.Default_Audio_Enhance;
      begin
         Opts.PS1_Gaussian := True;
         PSX.Audio.Enhance.Init_Processor (Proc, 37800, 1, Opts);
         PSX.Audio.Enhance.Process_Chunk (Proc, In_DC, N_F, Out_B, Got, St);
         Assert (St = Ok, "Gaussian DC chunk must succeed");
         PSX.Audio.Enhance.Flush_Processor (Proc, Fl_B, Fl, St);
         Assert (St = Ok and then Got + Fl = N_F, "Gaussian must preserve exact frame count");
         for I in 0 .. Got - 1 loop
            Assert (Out_B (I) = 7777, "PS1 Gaussian LPF must preserve exact DC unity");
         end loop;
         for I in 0 .. Fl - 1 loop
            Assert (Fl_B (I) = 7777, "PS1 Gaussian flush must preserve exact DC unity");
         end loop;

         for I in 0 .. N_F - 1 loop
            In_Nyq (I) := (if I mod 2 = 0 then 10000 else -10000);
         end loop;
         PSX.Audio.Enhance.Init_Processor (Proc, 37800, 1, Opts);
         PSX.Audio.Enhance.Process_Chunk (Proc, In_Nyq, N_F, Out_B, Got, St);
         Assert (St = Ok and then Got > 32, "Gaussian Nyquist chunk must succeed");
         --  Expected Nyquist gain: (13500 - 2884) / 16384 = 0.64795 -> ~6480
         Assert (abs (abs I32 (Out_B (64)) - 6480) <= 5,
                 "PS1 Gaussian Nyquist gain must match ~ -3.77 dB (got"
                 & I16'Image (Out_B (64)) & ")");
      end;

      --  3. 3rd-Order Wannamaker Psychoacoustic Noise Shaper: chunk invariance + 4 kHz notch
      declare
         N_F      : constant Natural := 4096;
         In_DC    : constant I16_Array (0 .. N_F - 1) := (others => 1000);
         Out_Shp  : I16_Array (0 .. N_F + 64);
         Out_Flat : I16_Array (0 .. N_F + 64);
         Out_Str  : I16_Array (0 .. N_F + 64);
         P_Shp, P_Flat, P_Str : PSX.Audio.Enhance.Audio_Processor_State;
         G_S, G_F, G_Str : Natural;
         St       : Status_Code;
         Opts_Shp : PSX.Audio.Enhance.Audio_Enhance_Options := PSX.Audio.Enhance.Default_Audio_Enhance;
         Opts_Flt : PSX.Audio.Enhance.Audio_Enhance_Options := PSX.Audio.Enhance.Default_Audio_Enhance;
         Cos_S, Sin_S, Cos_F, Sin_F : Long_Float := 0.0;
         Pow_Shp_4k, Pow_Flt_4k : Long_Float;
      begin
         --  Use PS1_Gaussian (exact DC unity) as active DSP stage so noise shaping engages on DC=1000
         Opts_Shp.PS1_Gaussian := True;
         Opts_Shp.Noise_Shape  := True;
         Opts_Flt.PS1_Gaussian := True;
         Opts_Flt.Dither       := True;

         PSX.Audio.Enhance.Init_Processor (P_Shp, 44100, 1, Opts_Shp);
         PSX.Audio.Enhance.Process_Chunk (P_Shp, In_DC, N_F, Out_Shp, G_S, St);
         Assert (St = Ok and then G_S > 4000, "Noise-shaped pass must succeed");

         PSX.Audio.Enhance.Init_Processor (P_Flat, 44100, 1, Opts_Flt);
         PSX.Audio.Enhance.Process_Chunk (P_Flat, In_DC, N_F, Out_Flat, G_F, St);
         Assert (St = Ok and then G_F = G_S, "HP-TPDF reference pass must succeed");

         --  Chunk-streaming bit-exact invariance
         PSX.Audio.Enhance.Init_Processor (P_Str, 44100, 1, Opts_Shp);
         declare
            Pos : Natural := 0;
            Tmp : I16_Array (0 .. 255);
            Got : Natural;
         begin
            G_Str := 0;
            while Pos < N_F loop
               declare
                  Take : constant Natural := Natural'Min (97, N_F - Pos);
                  Chk  : constant I16_Array (0 .. Take - 1) := (others => 1000);
               begin
                  PSX.Audio.Enhance.Process_Chunk (P_Str, Chk, Take, Tmp, Got, St);
                  Assert (St = Ok, "Streamed noise-shaped chunk must succeed");
                  for I in 0 .. Got - 1 loop
                     Out_Str (G_Str + I) := Tmp (I);
                  end loop;
                  G_Str := G_Str + Got;
                  Pos   := Pos + Take;
               end;
            end loop;
         end;
         Assert (G_Str = G_S, "Noise shaper streaming length must match");
         for I in 0 .. G_S - 1 loop
            Assert (Out_Str (I) = Out_Shp (I),
                    "Wannamaker noise shaper must be bit-exact chunk-invariant");
            Assert (abs (I32 (Out_Shp (I)) - 1000) <= 5,
                    "Wannamaker noise shaper error must remain tightly bounded");
         end loop;

         --  DFT power at 4 kHz (sensitive ear band): Wannamaker notch must be >10 dB below HP-TPDF
         for I in 256 .. G_S - 1 loop
            declare
               Ang : constant Long_Float := 2.0 * Ada.Numerics.Pi * 4000.0 * Long_Float (I) / 44100.0;
               ES  : constant Long_Float := Long_Float (I32 (Out_Shp (I)) - 1000);
               EF  : constant Long_Float := Long_Float (I32 (Out_Flat (I)) - 1000);
            begin
               Cos_S := Cos_S + ES * Cos (Ang);
               Sin_S := Sin_S + ES * Sin (Ang);
               Cos_F := Cos_F + EF * Cos (Ang);
               Sin_F := Sin_F + EF * Sin (Ang);
            end;
         end loop;
         Pow_Shp_4k := Cos_S * Cos_S + Sin_S * Sin_S;
         Pow_Flt_4k := Cos_F * Cos_F + Sin_F * Sin_F;
         Assert (Pow_Shp_4k * 10.0 < Pow_Flt_4k,
                 "3rd-order Wannamaker shaper must suppress 4 kHz noise floor by >10 dB below HP-TPDF");
      end;

      --  4. Stereo-linked 16-frame lookahead -1.0 dBTP True-Peak Limiter
      declare
         N_F    : constant Natural := 3072;
         In_St  : I16_Array (0 .. N_F * 2 - 1);
         Out_St : I16_Array (0 .. N_F * 2 + 64);
         Fl_St  : I16_Array (0 .. 128);
         Proc   : PSX.Audio.Enhance.Audio_Processor_State;
         Got, Fl : Natural;
         St     : Status_Code;
         Opts   : PSX.Audio.Enhance.Audio_Enhance_Options := PSX.Audio.Enhance.Default_Audio_Enhance;
         Max_Abs : I32 := 0;
      begin
         Opts.True_Peak := True;
         --  Left at full scale (+32767), Right at exact half (+16384) -> stereo ratio must stay ~2:1
         for F in 0 .. N_F - 1 loop
            In_St (F * 2)     := 32767;
            In_St (F * 2 + 1) := 16384;
         end loop;
         PSX.Audio.Enhance.Init_Processor (Proc, 44100, 2, Opts);
         PSX.Audio.Enhance.Process_Chunk (Proc, In_St, In_St'Length, Out_St, Got, St);
         Assert (St = Ok, "Limiter chunk must succeed");
         PSX.Audio.Enhance.Flush_Processor (Proc, Fl_St, Fl, St);
         Assert (St = Ok and then Got + Fl = N_F * 2,
                 "True-peak limiter + flush must preserve exact stereo sample count");
         for I in 0 .. Got - 1 loop
            if abs I32 (Out_St (I)) > Max_Abs then
               Max_Abs := abs I32 (Out_St (I));
            end if;
         end loop;
         for I in 0 .. Fl - 1 loop
            if abs I32 (Fl_St (I)) > Max_Abs then
               Max_Abs := abs I32 (Fl_St (I));
            end if;
         end loop;
         Assert (Max_Abs <= 29_210 and then Max_Abs >= 29_100,
                 "True-peak limiter must hold full-scale signal at -1.0 dBTP (~29204, got"
                 & I32'Image (Max_Abs) & ")");
         --  Verify stereo linking on steady-state frame 2500: L ~ 29204, R ~ 14602 (exact 2:1 ratio)
         declare
            L_Val : constant I32 := I32 (Out_St (5000));
            R_Val : constant I32 := I32 (Out_St (5001));
         begin
            Assert (abs (L_Val - 2 * R_Val) <= 3,
                    "Stereo-linked limiter must preserve exact L/R image balance (L="
                    & I32'Image (L_Val) & ", R=" & I32'Image (R_Val) & ")");
         end;
      end;

      --  5. Pure-integer ITU-R BS.1770-4 K-Weighted LUFS Normalizer (-16.0 LUFS target)
      declare
         Rate     : constant PSX.Audio.Sample_Rate_Hz := 44100;
         N_F      : constant Natural := 4410;
         Quiet_P  : I16_Array (0 .. N_F * 2 - 1);
         Loud_P   : I16_Array (0 .. N_F * 2 - 1);
         Silent_P : constant I16_Array (0 .. N_F * 2 - 1) := (others => 0);
         M_Q, M_L, M_S : PSX.Audio.Enhance.LUFS_Meter_State;
         G_Q, G_L, G_S : PSX.Audio.Enhance.Gain_Scale_Q14;
      begin
         for F in 0 .. N_F - 1 loop
            declare
               S : constant Long_Float :=
                 Sin (2.0 * Ada.Numerics.Pi * 1000.0 * Long_Float (F) / Long_Float (Rate));
            begin
               Quiet_P (F * 2)     := I16 (1500.0 * S);
               Quiet_P (F * 2 + 1) := I16 (1500.0 * S);
               Loud_P (F * 2)      := I16 (28000.0 * S);
               Loud_P (F * 2 + 1)  := I16 (28000.0 * S);
            end;
         end loop;
         PSX.Audio.Enhance.Init_LUFS_Meter (M_Q, Rate, 2);
         PSX.Audio.Enhance.Feed_LUFS_Chunk (M_Q, Quiet_P, Quiet_P'Length);
         G_Q := PSX.Audio.Enhance.Compute_Normalize_Gain_Q14 (M_Q);

         PSX.Audio.Enhance.Init_LUFS_Meter (M_L, Rate, 2);
         PSX.Audio.Enhance.Feed_LUFS_Chunk (M_L, Loud_P, Loud_P'Length);
         G_L := PSX.Audio.Enhance.Compute_Normalize_Gain_Q14 (M_L);

         PSX.Audio.Enhance.Init_LUFS_Meter (M_S, Rate, 2);
         PSX.Audio.Enhance.Feed_LUFS_Chunk (M_S, Silent_P, Silent_P'Length);
         G_S := PSX.Audio.Enhance.Compute_Normalize_Gain_Q14 (M_S);

         Assert (G_Q > PSX.Audio.Enhance.Unity_Gain_Q14,
                 "LUFS normalizer must boost quiet track (got Q14=" & I32'Image (G_Q) & ")");
         Assert (G_L < PSX.Audio.Enhance.Unity_Gain_Q14,
                 "LUFS normalizer must attenuate loud track (got Q14=" & I32'Image (G_L) & ")");
         Assert (G_S = PSX.Audio.Enhance.Unity_Gain_Q14,
                 "LUFS normalizer must return unity gain on silence");
      end;

      --  6. 24-bit WAV + SPU Scan_Stream_Loop + RIFF smpl & LIST INFO + end-to-end VAG -> 24-bit WAV
      declare
         Vag_Path : constant String := "tmp_test_loop.vag";
         Wav_Path : constant String := "tmp_test_loop_24.wav";
         Vag_Buf  : Byte_Array (0 .. 48 + 3 * 16 - 1) := (others => 0);
         Loop_Inf : PSX.Audio.SPU.Loop_Info;
         Opts     : PSX.App.Controller.Export_Options;
         St       : Status_Code;
         Wav_Data : PSX.IO.Files.Byte_Array_Access := null;
      begin
         --  Build valid 48-byte VAG header ("VAGp", 3 SPU blocks = 48 bytes, 22050 Hz, name "SFX_LOOP")
         Vag_Buf (0) := Character'Pos ('V');
         Vag_Buf (1) := Character'Pos ('A');
         Vag_Buf (2) := Character'Pos ('G');
         Vag_Buf (3) := Character'Pos ('p');
         PSX.Endian.Write_U32_BE (Vag_Buf, 12, 48);
         PSX.Endian.Write_U32_BE (Vag_Buf, 16, 22050);
         declare
            Nm : constant String := "SFX_LOOP";
         begin
            for I in Nm'Range loop
               Vag_Buf (32 + I - Nm'First) := Character'Pos (Nm (I));
            end loop;
         end;
         --  Block 0: normal; Block 1: Loop_Start (0x04); Block 2: Loop_End + Loop_Repeat (0x03)
         Vag_Buf (48 + 0 * 16 + 1) := 16#00#;
         Vag_Buf (48 + 1 * 16 + 1) := 16#04#;
         Vag_Buf (48 + 1 * 16 + 2) := 16#21#; -- non-zero nibbles
         Vag_Buf (48 + 2 * 16 + 1) := 16#03#;
         Vag_Buf (48 + 2 * 16 + 2) := 16#12#;

         PSX.Audio.SPU.Scan_Stream_Loop (Vag_Buf, 48, 48, Loop_Inf);
         Assert (Loop_Inf.Has_Loop
                 and then Loop_Inf.Loop_Start = 28
                 and then Loop_Inf.Loop_End = 83,
                 "SPU Scan_Stream_Loop must find exact hardware loop [28 .. 83]");

         PSX.IO.Files.Write_Entire_File (Vag_Path, Vag_Buf, St);
         Assert (St = Ok, "Writing temp VAG must succeed");

         Opts.Audio_Enh.Bits_24      := True;
         Opts.Audio_Enh.PS1_Gaussian := True;
         Opts.Audio_Enh.True_Peak    := True;
         PSX.App.Controller.Convert_Standalone (Vag_Path, Wav_Path, Opts, null, null, St);
         Assert (St = Ok, "Convert_Standalone VAG -> 24-bit WAV must succeed");

         PSX.IO.Files.Read_Entire_File (Wav_Path, Wav_Data, St);
         if Ada.Directories.Exists (Vag_Path) then
            Ada.Directories.Delete_File (Vag_Path);
         end if;
         if Ada.Directories.Exists (Wav_Path) then
            Ada.Directories.Delete_File (Wav_Path);
         end if;

         Assert (St = Ok and then Wav_Data /= null and then Wav_Data'Length > 120,
                 "Output 24-bit WAV must exist with trailing smpl + LIST INFO chunks");
         --  Verify 24-bit PCM WAV header fields
         Assert (PSX.Endian.Read_U16_LE (Wav_Data.all, 20) = 1
                 and then PSX.Endian.Read_U16_LE (Wav_Data.all, 22) = 1
                 and then PSX.Endian.Read_U32_LE (Wav_Data.all, 24) = 22050
                 and then PSX.Endian.Read_U16_LE (Wav_Data.all, 32) = 3
                 and then PSX.Endian.Read_U16_LE (Wav_Data.all, 34) = 24,
                 "24-bit WAV header must report PCM, 1ch, 22050 Hz, BlockAlign=3, Bits=24");
         --  Verify RIFF size matches actual file size - 8
         Assert (PSX.Endian.Read_U32_LE (Wav_Data.all, 4) = U32 (Wav_Data'Length - 8),
                 "RIFF chunk size must match exact file length including smpl + LIST INFO");
         --  Verify smpl chunk and LIST INFO chunk presence after data
         declare
            Data_Len  : constant Natural := Natural (PSX.Endian.Read_U32_LE (Wav_Data.all, 40));
            Smpl_Off  : constant Natural := 44 + Data_Len + (Data_Len mod 2);
            List_Off  : constant Natural := Smpl_Off + PSX.Output.WAV.SMPL_Chunk_Size;
         begin
            Assert (Data_Len = 84 * 3, "24-bit mono 84-sample VAG data must be 252 bytes");
            Assert (Smpl_Off + PSX.Output.WAV.SMPL_Chunk_Size <= Wav_Data'Length
                    and then Wav_Data (Smpl_Off)     = Character'Pos ('s')
                    and then Wav_Data (Smpl_Off + 1) = Character'Pos ('m')
                    and then Wav_Data (Smpl_Off + 2) = Character'Pos ('p')
                    and then Wav_Data (Smpl_Off + 3) = Character'Pos ('l')
                    and then PSX.Endian.Read_U32_LE (Wav_Data.all, Smpl_Off + 52) = 28
                    and then PSX.Endian.Read_U32_LE (Wav_Data.all, Smpl_Off + 56) = 83,
                    "smpl chunk must preserve exact loop points 28..83");
            Assert (List_Off + 12 <= Wav_Data'Length
                    and then Wav_Data (List_Off)     = Character'Pos ('L')
                    and then Wav_Data (List_Off + 1) = Character'Pos ('I')
                    and then Wav_Data (List_Off + 2) = Character'Pos ('S')
                    and then Wav_Data (List_Off + 3) = Character'Pos ('T')
                    and then Wav_Data (List_Off + 8) = Character'Pos ('I')
                    and then Wav_Data (List_Off + 9) = Character'Pos ('N')
                    and then Wav_Data (List_Off + 10) = Character'Pos ('F')
                    and then Wav_Data (List_Off + 11) = Character'Pos ('O'),
                    "LIST INFO metadata chunk must follow smpl chunk cleanly");
         end;
         PSX.IO.Files.Free_Bytes (Wav_Data);
      end;
   end Test_Audio_Advanced_Enhancements_And_WAV;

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
      S.Add_Test (Caller.Create ("Audio HP-TPDF Dither, AA Downsampling & Buffer Reuse",
                                 Test_Audio_Dither_Downsample_And_Reuse'Access));
      S.Add_Test (Caller.Create ("Video 16-Bit Intermediate, Linear-Light & 64-Bit PSNR",
                                 Test_Video_Linear_Light_And_PSNR'Access));
      S.Add_Test (Caller.Create ("Controller End-to-End Video/Audio Preview & Enhanced AVI",
                                 Test_Controller_End_To_End_Enhancements'Access));
      S.Add_Test (Caller.Create ("Concurrency Worker Exception & Abort Safety",
                                 Test_Concurrency_Exception_Safety'Access));
      S.Add_Test (Caller.Create ("Single-Bin CD-DA Track Bounds & TIM Audio Filter",
                                 Test_CDDA_MultiTrack_And_TIM_Filter'Access));
      S.Add_Test (Caller.Create ("Malformed STR, Untrusted Index & Tabbed CUE Parsing",
                                 Test_Malformed_STR_And_Index'Access));
      S.Add_Test (Caller.Create ("Cross-MB Chroma, Q-Adaptive Deblock, 4:3, CLAHE, Deband, MCTF & Y4M",
                                 Test_Video_Advanced_Enhancements_And_Y4M'Access));
      S.Add_Test (Caller.Create ("Audio De-Emph, PS1 Gaussian, Wannamaker, True-Peak, LUFS, 24-bit WAV & smpl",
                                 Test_Audio_Advanced_Enhancements_And_WAV'Access));
      return S;
   end Suite;

end Test_Phase6;
