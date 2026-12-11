package PSX.Video.YCbCr
  with SPARK_Mode => On
is
   --  Convert a single PSX MDEC YCbCr triplet (all in -128 .. 127) to RGB24
   --  using jPSXdec's corrected Rec.601 / PSX MDEC color space conversion.
   procedure YCbCr_To_RGB
     (Y_Val  : Spatial_Sample;
      Cb_Val : Spatial_Sample;
      Cr_Val : Spatial_Sample;
      R      : out U8;
      G      : out U8;
      B      : out U8)
     with Global  => null,
          Depends => (R => (Y_Val, Cr_Val),
                      G => (Y_Val, Cb_Val, Cr_Val),
                      B => (Y_Val, Cb_Val));

   --  Write a decoded 16x16 macroblock (Cr, Cb, Y0, Y1, Y2, Y3) at macroblock
   --  coordinates (MB_Col, MB_Row) into a tightly packed RGB24 frame buffer
   --  of dimensions (Frame_Width x Frame_Height).
   --  Handles partial edge macroblocks cleanly if dimensions aren't multiples of 16.
   procedure Blit_Macroblock_RGB24
     (MB           : Macroblock_Blocks;
      MB_Col       : Natural;
      MB_Row       : Natural;
      Frame_Width  : Video_Width;
      Frame_Height : Video_Height;
      Mode         : Chroma_Upsample_Mode;
      RGB_Frame    : in out Byte_Array)
     with Global  => null,
          Depends => (RGB_Frame =>+ (MB, MB_Col, MB_Row, Frame_Width, Frame_Height, Mode)),
          Pre     => RGB_Frame'First = 0
                     and then RGB_Frame'Length >= Frame_Width * Frame_Height * 3
                     and then MB_Col < Max_MB_Cols
                     and then MB_Row < Max_MB_Rows;

end PSX.Video.YCbCr;
