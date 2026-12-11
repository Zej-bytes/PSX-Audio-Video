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
          Pre     => V <= 31;

   function Expand_5_To_8 (V : U8) return U8 is
     (U8 ((U16 (V) * 255 + 15) / 31));

   --  Decode a 16-bit PSX color (bit 15 = STP, 14..10 = B, 9..5 = G, 4..0 = R).
   function Decode_PSX_Color_16 (Raw : U16; Mode : Alpha_Mode) return RGBA_Pixel
     with Global  => null,
          Depends => (Decode_PSX_Color_16'Result => (Raw, Mode));

end PSX.Image;
