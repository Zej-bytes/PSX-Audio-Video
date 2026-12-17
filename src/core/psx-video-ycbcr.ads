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
                      B => (Y_Val, Cb_Val)),
          Post    => (if Cb_Val = 0 and then Cr_Val = 0 then
                        R = U8 (I32 (Y_Val) + 128)
                        and then G = U8 (I32 (Y_Val) + 128)
                        and then B = U8 (I32 (Y_Val) + 128));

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

   --  Stage a decoded 16x16 macroblock's unsigned-biased (Y+128, Cb+128, Cr+128)
   --  samples into Frame_Buf for full-frame cross-macroblock bilinear chroma upsampling.
   procedure Stage_Macroblock_YCbCr420
     (MB           : Macroblock_Blocks;
      MB_Col       : Natural;
      MB_Row       : Natural;
      Frame_Width  : Video_Width;
      Frame_Height : Video_Height;
      Frame_Buf    : in out Byte_Array)
     with Global  => null,
          Depends => (Frame_Buf =>+ (MB, MB_Col, MB_Row, Frame_Width, Frame_Height)),
          Pre     => Frame_Buf'First = 0
                     and then Frame_Buf'Length >= Frame_Width * Frame_Height * 3
                     and then MB_Col < Max_MB_Cols
                     and then MB_Row < Max_MB_Rows;

   --  Convert a staged full-frame YCbCr buffer in-place to RGB24 using true
   --  cross-macroblock centered 4:2:0 bilinear chroma upsampling via a 2-row
   --  sliding chroma cache (eliminating 16x16 macroblock chroma seams with
   --  only 2.5 KB of stack and zero extra heap allocation).
   procedure Convert_Staged_YCbCr_Bilinear_RGB24
     (Frame_Width  : Video_Width;
      Frame_Height : Video_Height;
      Frame_Buf    : in out Byte_Array)
     with Global  => null,
          Depends => (Frame_Buf =>+ (Frame_Width, Frame_Height)),
          Pre     => Frame_Buf'First = 0
                     and then Frame_Buf'Length >= Frame_Width * Frame_Height * 3;

end PSX.Video.YCbCr;
