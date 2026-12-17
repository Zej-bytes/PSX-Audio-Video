package PSX.Image
  with SPARK_Mode => On,
       Pure
is
   --  Max supported PSX/TIM/STR image dimension (PSX VRAM is 1024x512;
   --  allow up to 4096x4096 safely without 32-bit pixel buffer overflow).
   Max_Image_Dim : constant := 4096;
   subtype Image_Dim is Positive range 1 .. Max_Image_Dim;

   type RGBA_Pixel is record
      R : U8 := 0;
      G : U8 := 0;
      B : U8 := 0;
      A : U8 := 255;
   end record;

   type Alpha_Mode is
     (Alpha_Opaque,
      Alpha_PSX_Transparency,
      Alpha_STP_Only);

   --  Convert 5-bit PlayStation color channel (0..31) to 8-bit (0..255)
   --  with hardware-accurate rounding: (V * 255 + 15) / 31.
   function Expand_5_To_8 (V : U8) return U8
     with Global  => null,
          Depends => (Expand_5_To_8'Result => V),
          Pre     => V <= 31,
          Post    => Expand_5_To_8'Result = U8 ((U16 (V) * 255 + 15) / 31)
                     and then (if V = 0 then Expand_5_To_8'Result = 0)
                     and then (if V = 31 then Expand_5_To_8'Result = 255);

   function Expand_5_To_8 (V : U8) return U8 is
     (U8 ((U16 (V) * 255 + 15) / 31));

   --  Decode a 16-bit PSX color (bit 15 = STP, 14..10 = B, 9..5 = G, 4..0 = R).
   function Decode_PSX_Color_16 (Raw : U16; Mode : Alpha_Mode) return RGBA_Pixel
     with Global  => null,
          Depends => (Decode_PSX_Color_16'Result => (Raw, Mode)),
          Post    => Decode_PSX_Color_16'Result.R = Expand_5_To_8 (U8 (Raw and 16#1F#))
                     and then Decode_PSX_Color_16'Result.G =
                                Expand_5_To_8 (U8 (Shift_Right (Raw, 5) and 16#1F#))
                     and then Decode_PSX_Color_16'Result.B =
                                Expand_5_To_8 (U8 (Shift_Right (Raw, 10) and 16#1F#))
                     and then Decode_PSX_Color_16'Result.A in 0 | 128 | 255
                     and then (if Mode = Alpha_Opaque then
                                 Decode_PSX_Color_16'Result.A = 255)
                     and then (if Mode = Alpha_STP_Only then
                                 Decode_PSX_Color_16'Result.A =
                                   (if (Raw and 16#8000#) /= 0 then 128 else 255));

end PSX.Image;
