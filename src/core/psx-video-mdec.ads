package PSX.Video.MDEC
  with SPARK_Mode => On
is
   --  Standard PlayStation 1 MDEC quantization table (zig-zag order indices map to spatial)
   Default_Quant_Matrix : constant Quant_Matrix :=
     (2,  16, 19, 22, 26, 27, 29, 34,
      16, 16, 22, 24, 27, 29, 34, 37,
      19, 22, 26, 27, 29, 34, 34, 38,
      22, 22, 26, 27, 29, 34, 37, 40,
      22, 26, 27, 29, 32, 35, 40, 48,
      26, 27, 29, 32, 35, 40, 48, 58,
      26, 27, 29, 34, 38, 46, 56, 69,
      27, 29, 35, 38, 46, 56, 69, 83);

   --  Standard MPEG-1 / PSX zig-zag scan order: ZigZag(scan_pos) = spatial_idx (row*8 + col)
   type ZigZag_Table is array (Coeff_Index) of Coeff_Index;

   ZigZag_Scan : constant ZigZag_Table :=
     (0,  1,  8, 16,  9,  2,  3, 10,
      17, 24, 32, 25, 18, 11,  4,  5,
      12, 19, 26, 33, 40, 48, 41, 34,
      27, 20, 13,  6,  7, 14, 21, 28,
      35, 42, 49, 56, 57, 50, 43, 36,
      29, 22, 15, 23, 30, 37, 44, 51,
      58, 59, 52, 45, 38, 31, 39, 46,
      53, 60, 61, 54, 47, 55, 62, 63);

   subtype Quant_Scale_Type is Natural range 0 .. 63;

   --  Dequantize raw zig-zag ordered DCT coefficients into spatial 8x8 frequency grid
   --  following PlayStation 1 MDEC hardware scaling rules.
   procedure Dequantize_Block
     (ZigZag_In : Block_Coeffs;
      Q_Scale   : Quant_Scale_Type;
      Q_Matrix  : Quant_Matrix;
      Freq_Out  : out Block_Coeffs)
     with Global  => null,
          Depends => (Freq_Out => (ZigZag_In, Q_Scale, Q_Matrix)),
          Post    => (for all K in Coeff_Index => Freq_Out (K) in -1024 .. 1023)
                     and then (if (for all K in Coeff_Index => ZigZag_In (K) = 0) then
                                 (for all K in Coeff_Index => Freq_Out (K) = 0));

   --  Exact separable 8x8 integer Inverse Discrete Cosine Transform (IDCT)
   --  matching PSX MDEC scale table (14-bit fixed-point cosine basis).
   --  Produces clamped Spatial_Sample (-128 .. 127) values.
   procedure IDCT_8x8
     (Freq_In    : Block_Coeffs;
      Pixels_Out : out Block_Pixels)
     with Global  => null,
          Depends => (Pixels_Out => Freq_In),
          Post    => (if (for all K in Coeff_Index => Freq_In (K) = 0) then
                        (for all K in Coeff_Index => Pixels_Out (K) = 0));

   --  Convenience: dequantize and run 8x8 IDCT in one step.
   procedure Decode_Block
     (ZigZag_In  : Block_Coeffs;
      Q_Scale    : Quant_Scale_Type;
      Q_Matrix   : Quant_Matrix;
      Pixels_Out : out Block_Pixels)
     with Global  => null,
          Depends => (Pixels_Out => (ZigZag_In, Q_Scale, Q_Matrix)),
          Post    => (if (for all K in Coeff_Index => ZigZag_In (K) = 0) then
                        (for all K in Coeff_Index => Pixels_Out (K) = 0));

end PSX.Video.MDEC;
