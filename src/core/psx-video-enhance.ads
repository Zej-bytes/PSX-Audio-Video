with PSX.Image;

package PSX.Video.Enhance
  with SPARK_Mode => On
is
   type Scale_Factor is (Scale_1x, Scale_2x, Scale_3x, Scale_4x);
   type Scaler_Kernel is (Kernel_Lanczos3, Kernel_Catmull_Rom);
   subtype Sharpen_Amount is Natural range 0 .. 100;

   type Video_Enhance_Options is record
      Deblock      : Boolean        := False;
      Dering       : Boolean        := False;
      Sharpen      : Boolean        := False;
      Sharpen_Amt  : Sharpen_Amount := 50;
      Scale        : Scale_Factor   := Scale_1x;
      Scaler       : Scaler_Kernel  := Kernel_Lanczos3;
      Linear_Light : Boolean        := False;
   end record;

   Default_Video_Enhance : constant Video_Enhance_Options := (others => <>);

   function Scale_Multiplier (S : Scale_Factor) return Positive is
     (case S is
        when Scale_1x => 1,
        when Scale_2x => 2,
        when Scale_3x => 3,
        when Scale_4x => 4)
     with Global  => null,
          Depends => (Scale_Multiplier'Result => S);

   function Is_Enabled (Opts : Video_Enhance_Options) return Boolean is
     (Opts.Deblock
      or else Opts.Dering
      or else (Opts.Sharpen and then Opts.Sharpen_Amt > 0)
      or else Opts.Scale /= Scale_1x)
     with Global  => null,
          Depends => (Is_Enabled'Result => Opts);

   function Output_Width
     (W     : Video_Width;
      Scale : Scale_Factor) return PSX.Image.Image_Dim is
     (PSX.Image.Image_Dim (W * Scale_Multiplier (Scale)))
     with Global  => null,
          Depends => (Output_Width'Result => (W, Scale));

   function Output_Height
     (H     : Video_Height;
      Scale : Scale_Factor) return PSX.Image.Image_Dim is
     (PSX.Image.Image_Dim (H * Scale_Multiplier (Scale)))
     with Global  => null,
          Depends => (Output_Height'Result => (H, Scale));

   --  Stage 1: In-place adaptive 8x8 MDEC deblocking filter at native resolution.
   --  Smooths horizontal and vertical 8-pixel DCT block boundaries while
   --  preserving genuine high-contrast edges.
   procedure Deblock_RGB24
     (Width  : Video_Width;
      Height : Video_Height;
      RGB    : in out Byte_Array)
     with Global  => null,
          Depends => (RGB =>+ (Width, Height)),
          Pre     => RGB'First = 0
                     and then RGB'Length >= Width * Height * 3;

   --  Stage 2: 3x3 edge-preserving range-weighted deringing filter (suppresses
   --  MDEC mosquito noise halos around sharp edges without blurring them).
   procedure Dering_RGB24
     (Width   : Video_Width;
      Height  : Video_Height;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array)
     with Global  => null,
          Depends => (Dst_RGB => (Width, Height, Src_RGB, Dst_RGB)),
          Pre     => Src_RGB'First = 0
                     and then Dst_RGB'First = 0
                     and then Src_RGB'Length >= Width * Height * 3
                     and then Dst_RGB'Length >= Width * Height * 3;

   --  Stage 3: Separable polyphase spatial upscaling (2x, 3x, or 4x) using
   --  precomputed normalized Lanczos-3 (6-tap) or Catmull-Rom (4-tap) kernels
   --  with signed 16-bit intermediate H->V precision (no negative-lobe clipping)
   --  and optional IEC 61966-2-1 12-bit linear-light scaling.
   --  Temp_RGB must hold at least Output_Width(Src_W, Scale) * Src_H * 6 bytes
   --  when Scale /= Scale_1x (satisfied automatically by Output_Width * Output_Height * 3).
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

   --  Stage 4: Contrast-adaptive luma sharpening (CAS-style) at arbitrary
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

   --  Run the complete opt-in video enhancement pipeline:
   --    Deblock (native) -> Dering (native) -> Upscale (2x..4x) -> CAS Sharpen (output).
   --  Work_A and Work_B are caller-provided scratch buffers (each at least
   --  Output_Width * Output_Height * 3 bytes) so this procedure remains heap-free
   --  and Global => null for parallel execution inside Video_Pipe workers.
   procedure Enhance_RGB24
     (Src_W   : Video_Width;
      Src_H   : Video_Height;
      Opts    : Video_Enhance_Options;
      Src_RGB : Byte_Array;
      Work_A  : in out Byte_Array;
      Work_B  : in out Byte_Array;
      Dst_RGB : out Byte_Array)
     with Global  => null,
          Depends => (Work_A  =>+ (Src_W, Src_H, Opts, Src_RGB, Work_B, Dst_RGB),
                      Work_B  =>+ (Src_W, Src_H, Opts, Src_RGB, Work_A, Dst_RGB),
                      Dst_RGB => (Src_W, Src_H, Opts, Src_RGB, Work_A, Work_B, Dst_RGB)),
          Pre    => Src_RGB'First = 0
                    and then Work_A'First = 0
                    and then Work_B'First = 0
                    and then Dst_RGB'First = 0
                    and then Src_RGB'Length >= Src_W * Src_H * 3
                    and then Work_A'Length >=
                               Output_Width (Src_W, Opts.Scale) * Output_Height (Src_H, Opts.Scale) * 3
                    and then Work_B'Length >=
                               Output_Width (Src_W, Opts.Scale) * Output_Height (Src_H, Opts.Scale) * 3
                    and then Dst_RGB'Length >=
                               Output_Width (Src_W, Opts.Scale) * Output_Height (Src_H, Opts.Scale) * 3;

end PSX.Video.Enhance;
