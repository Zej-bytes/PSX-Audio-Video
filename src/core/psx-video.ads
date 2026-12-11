with PSX.Image;

package PSX.Video
  with SPARK_Mode => On,
       Pure
is
   --  Maximum PS1 FMV frame dimensions (hardware max is typically 320x240 or 640x480)
   Max_Video_Width  : constant := 640;
   Max_Video_Height : constant := 480;

   subtype Video_Width  is Positive range 16 .. Max_Video_Width;
   subtype Video_Height is Positive range 16 .. Max_Video_Height;

   --  Macroblock count bounds (each macroblock is 16x16 pixels)
   Max_MB_Cols : constant := Max_Video_Width / 16;  -- 40
   Max_MB_Rows : constant := Max_Video_Height / 16; -- 30

   subtype MB_Col_Count is Positive range 1 .. Max_MB_Cols;
   subtype MB_Row_Count is Positive range 1 .. Max_MB_Rows;

   --  64 coefficients per 8x8 DCT/IDCT block
   subtype Coeff_Index is Natural range 0 .. 63;
   type Block_Coeffs   is array (Coeff_Index) of I32;
   type Quant_Matrix   is array (Coeff_Index) of U8;

   --  8x8 spatial block output after IDCT (-128 .. 127)
   subtype Spatial_Sample is I16 range -128 .. 127;
   type Block_Pixels      is array (Coeff_Index) of Spatial_Sample;

   --  A 16x16 macroblock in PSX MDEC order: Cr, Cb, Y0 (TL), Y1 (TR), Y2 (BL), Y3 (BR)
   type Macroblock_Blocks is record
      Cr : Block_Pixels := (others => 0);
      Cb : Block_Pixels := (others => 0);
      Y0 : Block_Pixels := (others => 0);
      Y1 : Block_Pixels := (others => 0);
      Y2 : Block_Pixels := (others => 0);
      Y3 : Block_Pixels := (others => 0);
   end record;

   type Chroma_Upsample_Mode is (Chroma_Nearest, Chroma_Bilinear);

   --  CD-ROM speed for sector-rate FPS calculations
   type Disc_Speed is (Speed_1X, Speed_2X);

   function Sectors_Per_Second (Speed : Disc_Speed) return Positive is
     (case Speed is
        when Speed_1X => 75,
        when Speed_2X => 150)
     with Global  => null,
          Depends => (Sectors_Per_Second'Result => Speed);

   --  Validate that a frame fits within PSX.Image bounds too
   pragma Compile_Time_Error
     (Max_Video_Width > PSX.Image.Max_Image_Dim
      or else Max_Video_Height > PSX.Image.Max_Image_Dim,
      "Video dimensions must fit within PSX.Image.Max_Image_Dim");

end PSX.Video;
