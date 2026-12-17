package body PSX.Video.MDEC
  with SPARK_Mode => On
is
   --  PSX MDEC / IEEE 1180 1D 8-point IDCT basis matrix scaled by 16384 (2^14):
   --  C(u, x) = round(16384 * alpha(u) * cos((2*x + 1) * u * pi / 16))
   --  where alpha(0) = sqrt(1/8), alpha(u>0) = sqrt(2/8) = 0.5.
   --  Index is u * 8 + x (u = frequency 0..7, x = spatial 0..7).
   subtype Basis_Val is I32 range -8035 .. 8035;
   type Basis_Matrix is array (0 .. 7, 0 .. 7) of Basis_Val;

   IDCT_Basis : constant Basis_Matrix :=
     (0 => ( 5793,  5793,  5793,  5793,  5793,  5793,  5793,  5793),
      1 => ( 8035,  6811,  4551,  1598, -1598, -4551, -6811, -8035),
      2 => ( 7568,  3135, -3135, -7568, -7568, -3135,  3135,  7568),
      3 => ( 6811, -1598, -8035, -4551,  4551,  8035,  1598, -6811),
      4 => ( 5793, -5793, -5793,  5793,  5793, -5793, -5793,  5793),
      5 => ( 4551, -8035,  1598,  6811, -6811, -1598,  8035, -4551),
      6 => ( 3135, -7568,  7568, -3135, -3135,  7568, -7568,  3135),
      7 => ( 1598, -4551,  6811, -8035,  8035, -6811,  4551, -1598));

   function Clamp_Coeff (V : I32) return I32 is
     (if V < -1024 then -1024
      elsif V > 1023 then 1023
      else V)
     with Global => null,
          Post   => Clamp_Coeff'Result in -1024 .. 1023;

   function Clamp_Spatial (V : I64) return Spatial_Sample is
     (if V < -128 then -128
      elsif V > 127 then 127
      else Spatial_Sample (V))
     with Global => null;

   function Round_Div_131072 (V : I64) return I64 is
     (if V >= 0 then (V + 65536) / 131072
      else -((-V + 65536) / 131072))
     with Global => null,
          Pre    => V in -10_000_000_000 .. 10_000_000_000;

   procedure Dequantize_Block
     (ZigZag_In : Block_Coeffs;
      Q_Scale   : Quant_Scale_Type;
      Q_Matrix  : Quant_Matrix;
      Freq_Out  : out Block_Coeffs)
   is
      Raw  : I32;
      Val  : I32;
      Dest : Coeff_Index;
   begin
      Freq_Out := (others => 0);

      --  DC coefficient (k = 0): multiplied by Q_Matrix(0), not by Q_Scale
      Raw := Clamp_Coeff (ZigZag_In (0));
      Val := Raw * I32 (Q_Matrix (0));
      Freq_Out (0) := Clamp_Coeff (Val);

      --  AC coefficients (k = 1 .. 63)
      for K in 1 .. 63 loop
         Raw  := Clamp_Coeff (ZigZag_In (K));
         Dest := ZigZag_Scan (K);
         if Raw /= 0 then
            pragma Assert (Raw in -1024 .. 1023);
            if Q_Scale = 0 then
               Val := Raw * 2;
            else
               --  PSX MDEC: (Raw * Q_Matrix(Dest) * Q_Scale + 4) / 8
               --  Bounded: |Raw|<=1024, Q<=255, Q_Scale<=63 => |Prod|<=16,450,560
               Val := (Raw * I32 (Q_Matrix (Dest))) * I32 (Q_Scale);
               pragma Assert (Val in -16_450_560 .. 16_450_560);
               if Val >= 0 then
                  Val := (Val + 4) / 8;
               else
                  Val := -((-Val + 4) / 8);
               end if;
            end if;
            Freq_Out (Dest) := Clamp_Coeff (Val);
         end if;
         pragma Loop_Invariant
           (for all M in Coeff_Index => Freq_Out (M) in -1024 .. 1023);
         pragma Loop_Invariant
           (if (for all M in Coeff_Index => ZigZag_In (M) = 0) then
              (for all M in Coeff_Index => Freq_Out (M) = 0));
      end loop;
   end Dequantize_Block;

   procedure IDCT_8x8
     (Freq_In    : Block_Coeffs;
      Pixels_Out : out Block_Pixels)
   is
      subtype Temp_Coeff is I32 range -32_768 .. 32_767;
      type Temp_Block is array (Coeff_Index) of Temp_Coeff;

      Temp : Temp_Block := (others => 0);
      Sum  : I32;
      Sum2 : I64;
      C    : I32;
   begin
      Pixels_Out := (others => 0);

      --  Pass 1: 1D IDCT across rows (horizontal)
      for Row in 0 .. 7 loop
         pragma Loop_Invariant
           (if (for all K in Coeff_Index => Freq_In (K) = 0) then
              (for all K in Coeff_Index => Temp (K) = 0));
         for X in 0 .. 7 loop
            pragma Loop_Invariant
              (if (for all K in Coeff_Index => Freq_In (K) = 0) then
                 (for all K in Coeff_Index => Temp (K) = 0));
            Sum := 0;
            for U in 0 .. 7 loop
               C := Clamp_Coeff (Freq_In (Row * 8 + U));
               --  |C| <= 1024, |Basis| <= 8035 => |term| <= 8,227,840; 8 terms <= 65.8M
               Sum := Sum + C * IDCT_Basis (U, X);
               pragma Loop_Invariant
                 (Sum in -(I32 (U + 1) * 8_227_840) .. I32 (U + 1) * 8_227_840);
               pragma Loop_Invariant
                 (if (for all K in Coeff_Index => Freq_In (K) = 0) then Sum = 0);
            end loop;
            --  Keep 3 fractional bits (scale = 2^3 -> divide by 2^11 = 2048) for precision
            if Sum >= 0 then
               Temp (Row * 8 + X) := (Sum + 1024) / 2048;
            else
               Temp (Row * 8 + X) := -((-Sum + 1024) / 2048);
            end if;
         end loop;
      end loop;

      --  Pass 2: 1D IDCT down columns (vertical) in 64-bit accumulator without
      --  intermediate clamping or double-rounding.
      for Col in 0 .. 7 loop
         pragma Loop_Invariant
           (if (for all K in Coeff_Index => Freq_In (K) = 0) then
              (for all K in Coeff_Index => Pixels_Out (K) = 0));
         for Y in 0 .. 7 loop
            pragma Loop_Invariant
              (if (for all K in Coeff_Index => Freq_In (K) = 0) then
                 (for all K in Coeff_Index => Pixels_Out (K) = 0));
            Sum2 := 0;
            for V in 0 .. 7 loop
               --  |Temp| <= 32,768, |Basis| <= 8035 => |term| <= 263,290,880; 8 terms <= 2.11B
               Sum2 := Sum2 + I64 (Temp (V * 8 + Col)) * I64 (IDCT_Basis (V, Y));
               pragma Loop_Invariant
                 (Sum2 in -(I64 (V + 1) * 263_290_880) .. I64 (V + 1) * 263_290_880);
               pragma Loop_Invariant
                 (if (for all K in Coeff_Index => Freq_In (K) = 0) then Sum2 = 0);
            end loop;
            --  Single-step symmetric rounding by 2^(14 + 3) = 131072
            Pixels_Out (Y * 8 + Col) := Clamp_Spatial (Round_Div_131072 (Sum2));
         end loop;
      end loop;
   end IDCT_8x8;

   procedure Decode_Block
     (ZigZag_In  : Block_Coeffs;
      Q_Scale    : Quant_Scale_Type;
      Q_Matrix   : Quant_Matrix;
      Pixels_Out : out Block_Pixels)
   is
      Freq : Block_Coeffs;
   begin
      Dequantize_Block (ZigZag_In, Q_Scale, Q_Matrix, Freq);
      IDCT_8x8 (Freq, Pixels_Out);
   end Decode_Block;

end PSX.Video.MDEC;
