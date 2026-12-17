with PSX.Image;

package PSX.Video.Enhance
  with SPARK_Mode => On
is
   type Scale_Factor is (Scale_1x, Scale_2x, Scale_3x, Scale_4x);
   type Scaler_Kernel is (Kernel_Lanczos3, Kernel_Catmull_Rom);
   subtype Sharpen_Amount is Natural range 0 .. 100;
   subtype Quant_Hint     is Natural range 0 .. 63;

   type Video_Enhance_Options is record
      Deblock          : Boolean        := False;
      Dering           : Boolean        := False;
      Sharpen          : Boolean        := False;
      Sharpen_Amt      : Sharpen_Amount := 50;
      Scale            : Scale_Factor   := Scale_1x;
      Scaler           : Scaler_Kernel  := Kernel_Lanczos3;
      Linear_Light     : Boolean        := False;
      Aspect_4_3       : Boolean        := False;
      Contrast_CLAHE   : Boolean        := False;
      Deband           : Boolean        := False;
      Temporal_Denoise : Boolean        := False;
   end record;

   Default_Video_Enhance : constant Video_Enhance_Options := (others => <>);

   function Scale_Multiplier (S : Scale_Factor) return Positive is
     (case S is
        when Scale_1x => 1,
        when Scale_2x => 2,
        when Scale_3x => 3,
        when Scale_4x => 4)
     with Global  => null,
          Depends => (Scale_Multiplier'Result => S),
          Post    => Scale_Multiplier'Result in 1 .. 4;

   function Is_Spatial_Enabled (Opts : Video_Enhance_Options) return Boolean is
     (Opts.Deblock
      or else Opts.Dering
      or else (Opts.Sharpen and then Opts.Sharpen_Amt > 0)
      or else Opts.Scale /= Scale_1x
      or else Opts.Aspect_4_3
      or else Opts.Contrast_CLAHE
      or else Opts.Deband)
     with Global  => null,
          Depends => (Is_Spatial_Enabled'Result => Opts);

   function Is_Enabled (Opts : Video_Enhance_Options) return Boolean is
     (Is_Spatial_Enabled (Opts)
      or else Opts.Temporal_Denoise)
     with Global  => null,
          Depends => (Is_Enabled'Result => Opts),
          Post    => (if Is_Spatial_Enabled (Opts) then Is_Enabled'Result);

   function Output_Width
     (W     : Video_Width;
      Scale : Scale_Factor) return PSX.Image.Image_Dim is
     (PSX.Image.Image_Dim (W * Scale_Multiplier (Scale)))
     with Global  => null,
          Depends => (Output_Width'Result => (W, Scale)),
          Post    => Output_Width'Result = W * Scale_Multiplier (Scale);

   function Output_Height
     (H     : Video_Height;
      Scale : Scale_Factor) return PSX.Image.Image_Dim is
     (PSX.Image.Image_Dim (H * Scale_Multiplier (Scale)))
     with Global  => null,
          Depends => (Output_Height'Result => (H, Scale)),
          Post    => Output_Height'Result = H * Scale_Multiplier (Scale);

   --  Output dimensions accounting for both integer Scale and optional 4:3 CRT
   --  aspect-ratio correction (always stretches the shorter axis up to even 4:3,
   --  clamped to Max_Image_Dim, never discarding source pixels).
   function Output_Width
     (W    : Video_Width;
      H    : Video_Height;
      Opts : Video_Enhance_Options) return PSX.Image.Image_Dim
     with Global  => null,
          Depends => (Output_Width'Result => (W, H, Opts)),
          Post    => Output_Width'Result >= W
                     and then (if not Opts.Aspect_4_3 then
                                 Output_Width'Result = Output_Width (W, Opts.Scale));

   function Output_Height
     (W    : Video_Width;
      H    : Video_Height;
      Opts : Video_Enhance_Options) return PSX.Image.Image_Dim
     with Global  => null,
          Depends => (Output_Height'Result => (W, H, Opts)),
          Post    => Output_Height'Result >= H
                     and then (if not Opts.Aspect_4_3 then
                                 Output_Height'Result = Output_Height (H, Opts.Scale));

   --  Minimum byte length required for each scratch buffer (Work_A, Work_B)
   --  passed into Enhance_RGB24.
   function Scratch_Bytes
     (Src_W : Video_Width;
      Src_H : Video_Height;
      Opts  : Video_Enhance_Options) return Positive
     with Global  => null,
          Depends => (Scratch_Bytes'Result => (Src_W, Src_H, Opts)),
          Post    => Scratch_Bytes'Result >=
                       Output_Width (Src_W, Src_H, Opts)
                       * Output_Height (Src_W, Src_H, Opts) * 3
                     and then Scratch_Bytes'Result >=
                       Output_Width (Src_W, Src_H, Opts) * Src_H * 6;

   --  Stage 1: In-place QP-adaptive 8x8 MDEC deblocking filter at native resolution.
   --  Smooths horizontal and vertical 8-pixel DCT block boundaries with thresholds
   --  scaled to the frame's MDEC Q_Scale while preserving genuine high-contrast edges.
   procedure Deblock_RGB24
     (Width   : Video_Width;
      Height  : Video_Height;
      RGB     : in out Byte_Array;
      Q_Scale : Quant_Hint := 8)
     with Global  => null,
          Depends => (RGB =>+ (Width, Height, Q_Scale)),
          Pre     => RGB'First = 0
                     and then RGB'Length >= Width * Height * 3;

   --  Stage 2: 3x3 CDEF-style directional edge-preserving deringing filter
   --  (suppresses MDEC mosquito noise along dominant local edge directions).
   procedure Dering_RGB24
     (Width   : Video_Width;
      Height  : Video_Height;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array;
      Q_Scale : Quant_Hint := 8)
     with Global  => null,
          Depends => (Dst_RGB => (Width, Height, Src_RGB, Dst_RGB, Q_Scale)),
          Pre     => Src_RGB'First = 0
                     and then Dst_RGB'First = 0
                     and then Src_RGB'Length >= Width * Height * 3
                     and then Dst_RGB'Length >= Width * Height * 3;

   --  Stage 3a: General rational separable polyphase resampler (Src_W x Src_H -> Dst_W x Dst_H)
   --  using 33-phase unity-DC Lanczos-3 (6-tap) or Catmull-Rom (4-tap) kernels with
   --  signed 16-bit H->V intermediate precision and optional 12-bit linear-light sRGB.
   procedure Resample_RGB24
     (Src_W        : Video_Width;
      Src_H        : Video_Height;
      Dst_W        : PSX.Image.Image_Dim;
      Dst_H        : PSX.Image.Image_Dim;
      Kernel       : Scaler_Kernel;
      Src_RGB      : Byte_Array;
      Temp_RGB     : in out Byte_Array;
      Dst_RGB      : out Byte_Array;
      Linear_Light : Boolean := False)
     with Global  => null,
          Depends => (Temp_RGB =>+ (Src_W, Src_H, Dst_W, Dst_H, Kernel, Src_RGB, Linear_Light),
                      Dst_RGB  => (Src_W, Src_H, Dst_W, Dst_H, Kernel, Src_RGB, Temp_RGB, Dst_RGB,
                                   Linear_Light)),
          Pre     => Src_RGB'First = 0
                     and then Temp_RGB'First = 0
                     and then Dst_RGB'First = 0
                     and then Dst_W >= Src_W
                     and then Dst_H >= Src_H
                     and then Src_RGB'Length >= Src_W * Src_H * 3
                     and then Temp_RGB'Length >=
                                Dst_W * Src_H * 3
                                * (if Dst_W = Src_W and then Dst_H = Src_H then 1 else 2)
                     and then Dst_RGB'Length >= Dst_W * Dst_H * 3;

   --  Stage 3b: Integer 2x/3x/4x polyphase upscaler (fast wrapper over exact integer tables).
   procedure Upscale_RGB24
     (Src_W        : Video_Width;
      Src_H        : Video_Height;
      Scale        : Scale_Factor;
      Kernel       : Scaler_Kernel;
      Src_RGB      : Byte_Array;
      Temp_RGB     : in out Byte_Array;
      Dst_RGB      : out Byte_Array;
      Linear_Light : Boolean := False)
     with Global  => null,
          Depends => (Temp_RGB =>+ (Src_W, Src_H, Scale, Kernel, Src_RGB, Linear_Light),
                      Dst_RGB  => (Src_W, Src_H, Scale, Kernel, Src_RGB, Temp_RGB, Dst_RGB,
                                   Linear_Light)),
          Pre     => Src_RGB'First = 0
                     and then Temp_RGB'First = 0
                     and then Dst_RGB'First = 0
                     and then Src_RGB'Length >= Src_W * Src_H * 3
                     and then Temp_RGB'Length >=
                                Output_Width (Src_W, Scale) * Src_H * 3
                                * (if Scale = Scale_1x then 1 else 2)
                     and then Dst_RGB'Length >=
                                Output_Width (Src_W, Scale) * Output_Height (Src_H, Scale) * 3;

   --  Stage 4: Hue-safe luminance-only 4x4 tile CLAHE with coupled clip limit and
   --  bilinear inter-tile CDF interpolation (preserves neutral gray and RGB hue ratios).
   procedure CLAHE_RGB24
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array)
     with Global  => null,
          Depends => (Dst_RGB => (Width, Height, Src_RGB, Dst_RGB)),
          Pre     => Src_RGB'First = 0
                     and then Dst_RGB'First = 0
                     and then Src_RGB'Length >= Width * Height * 3
                     and then Dst_RGB'Length >= Width * Height * 3;

   --  Stage 5: Contrast-adaptive luma sharpening (CAS-style) at arbitrary
   --  output resolution (native or upscaled).
   procedure Sharpen_CAS_RGB24
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      Amount  : Sharpen_Amount;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array)
     with Global  => null,
          Depends => (Dst_RGB => (Width, Height, Amount, Src_RGB, Dst_RGB)),
          Pre     => Src_RGB'First = 0
                     and then Dst_RGB'First = 0
                     and then Src_RGB'Length >= Width * Height * 3
                     and then Dst_RGB'Length >= Width * Height * 3;

   --  Stage 6: Out-of-loop gradient de-banding with deterministic TPDF dither.
   --  Smooths shallow 8-bit Mach-band ramps while leaving flat regions and sharp edges intact.
   procedure Deband_RGB24
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      Frame_Seed : U32;
      Src_RGB    : Byte_Array;
      Dst_RGB    : out Byte_Array)
     with Global  => null,
          Depends => (Dst_RGB => (Width, Height, Frame_Seed, Src_RGB, Dst_RGB)),
          Pre     => Src_RGB'First = 0
                     and then Dst_RGB'First = 0
                     and then Src_RGB'Length >= Width * Height * 3
                     and then Dst_RGB'Length >= Width * Height * 3;

   --  Stage 7: 3-frame SAD-gated temporal flicker reduction (MCTF-style).
   --  Blends static 8x8 blocks across Prev/Curr/Next with per-pixel motion gating
   --  to suppress intra-only MDEC block pumping without ghosting moving objects.
   procedure Temporal_Filter_3_RGB24
     (Width    : PSX.Image.Image_Dim;
      Height   : PSX.Image.Image_Dim;
      Prev_RGB : Byte_Array;
      Curr_RGB : Byte_Array;
      Next_RGB : Byte_Array;
      Dst_RGB  : out Byte_Array)
     with Global  => null,
          Depends => (Dst_RGB => (Width, Height, Prev_RGB, Curr_RGB, Next_RGB, Dst_RGB)),
          Pre     => Prev_RGB'First = 0
                     and then Curr_RGB'First = 0
                     and then Next_RGB'First = 0
                     and then Dst_RGB'First = 0
                     and then Prev_RGB'Length >= Width * Height * 3
                     and then Curr_RGB'Length >= Width * Height * 3
                     and then Next_RGB'Length >= Width * Height * 3
                     and then Dst_RGB'Length >= Width * Height * 3;

   --  Run the complete opt-in single-frame spatial enhancement pipeline:
   --    Deblock -> Dering -> Resample (Scale/4:3) -> CLAHE -> CAS Sharpen -> Deband.
   --  Work_A and Work_B must each hold at least Scratch_Bytes (Src_W, Src_H, Opts) bytes
   --  (for Scale_2x..4x without Aspect_4_3 this equals Output_Width * Output_Height * 3).
   procedure Enhance_RGB24
     (Src_W      : Video_Width;
      Src_H      : Video_Height;
      Opts       : Video_Enhance_Options;
      Src_RGB    : Byte_Array;
      Work_A     : in out Byte_Array;
      Work_B     : in out Byte_Array;
      Dst_RGB    : out Byte_Array;
      Q_Scale    : Quant_Hint := 8;
      Frame_Seed : U32 := 0)
     with Global  => null,
          Depends => (Work_A  =>+ (Src_W, Src_H, Opts, Src_RGB, Work_B, Dst_RGB, Q_Scale),
                      Work_B  =>+ (Src_W, Src_H, Opts, Src_RGB, Work_A, Dst_RGB, Q_Scale),
                      Dst_RGB => (Src_W, Src_H, Opts, Src_RGB, Work_A, Work_B, Dst_RGB,
                                  Q_Scale, Frame_Seed)),
          Pre    => Src_RGB'First = 0
                    and then Work_A'First = 0
                    and then Work_B'First = 0
                    and then Dst_RGB'First = 0
                    and then Src_RGB'Length >= Src_W * Src_H * 3
                    and then Work_A'Length >=
                               Output_Width (Src_W, Src_H, Opts)
                               * Output_Height (Src_W, Src_H, Opts) * 3
                    and then Work_B'Length >=
                               (if Opts.Scale /= Scale_1x or else Opts.Aspect_4_3
                                then Scratch_Bytes (Src_W, Src_H, Opts)
                                else Output_Width (Src_W, Src_H, Opts)
                                     * Output_Height (Src_W, Src_H, Opts) * 3)
                    and then Dst_RGB'Length >=
                               Output_Width (Src_W, Src_H, Opts)
                               * Output_Height (Src_W, Src_H, Opts) * 3,
          Post   => (if not Is_Spatial_Enabled (Opts) then
                       (for all I in 0 .. Src_W * Src_H * 3 - 1 =>
                          Dst_RGB (I) = Src_RGB (I)));

end PSX.Video.Enhance;
