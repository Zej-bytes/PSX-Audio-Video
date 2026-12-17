with PSX.Video.Color_LUT;
with PSX.Video.Scaler_LUT;

package body PSX.Video.Enhance
  with SPARK_Mode => On
is
   subtype Filter_Coord is I32 range -4 .. 4104;
   subtype Tap_Coeff    is PSX.Video.Scaler_LUT.Tap_Coeff;
   subtype Tap6_Array   is PSX.Video.Scaler_LUT.Tap6_Array;
   subtype Tap4_Array   is PSX.Video.Scaler_LUT.Tap4_Array;

   function Output_Width
     (W    : Video_Width;
      H    : Video_Height;
      Opts : Video_Enhance_Options) return PSX.Image.Image_Dim
   is
      BW : constant Positive := W * Scale_Multiplier (Opts.Scale);
      BH : constant Positive := H * Scale_Multiplier (Opts.Scale);
   begin
      if not Opts.Aspect_4_3 then
         return PSX.Image.Image_Dim (BW);
      end if;
      if BW * 3 < BH * 4 then
         declare
            Wide_Even : constant Positive := ((BH * 4 + 3) / 6) * 2;
            Clamped   : constant Positive := Natural'Min (PSX.Image.Max_Image_Dim, Wide_Even);
         begin
            return PSX.Image.Image_Dim (Natural'Max (BW, Clamped));
         end;
      else
         return PSX.Image.Image_Dim (BW);
      end if;
   end Output_Width;

   function Output_Height
     (W    : Video_Width;
      H    : Video_Height;
      Opts : Video_Enhance_Options) return PSX.Image.Image_Dim
   is
      BW : constant Positive := W * Scale_Multiplier (Opts.Scale);
      BH : constant Positive := H * Scale_Multiplier (Opts.Scale);
   begin
      if not Opts.Aspect_4_3 then
         return PSX.Image.Image_Dim (BH);
      end if;
      if BW * 3 > BH * 4 then
         declare
            Tall_Even : constant Positive := ((BW * 3 + 4) / 8) * 2;
            Clamped   : constant Positive := Natural'Min (PSX.Image.Max_Image_Dim, Tall_Even);
         begin
            return PSX.Image.Image_Dim (Natural'Max (BH, Clamped));
         end;
      else
         return PSX.Image.Image_Dim (BH);
      end if;
   end Output_Height;

   function Scratch_Bytes
     (Src_W : Video_Width;
      Src_H : Video_Height;
      Opts  : Video_Enhance_Options) return Positive
   is
      Out_W  : constant PSX.Image.Image_Dim := Output_Width (Src_W, Src_H, Opts);
      Out_H  : constant PSX.Image.Image_Dim := Output_Height (Src_W, Src_H, Opts);
      Out_B  : constant Positive := Out_W * Out_H * 3;
      Temp_B : constant Positive := Out_W * Src_H * 6;
   begin
      return Positive'Max (Out_B, Temp_B);
   end Scratch_Bytes;

   function Luma_RGB (R, G, B : U8) return I32 is
     ((77 * I32 (R) + 150 * I32 (G) + 29 * I32 (B) + 128) / 256)
     with Global => null,
          Post   => Luma_RGB'Result in 0 .. 255,
          Inline;

   function Abs_I32 (V : I32) return I32 is
     (if V < 0 then -V else V)
     with Global => null,
          Pre    => V > I32'First,
          Post   => Abs_I32'Result >= 0,
          Inline;

   function Clamp_Range (V, Lo, Hi : I32) return I32 is
     (if V < Lo then Lo elsif V > Hi then Hi else V)
     with Global => null,
          Pre    => Lo <= Hi,
          Post   => Clamp_Range'Result in Lo .. Hi,
          Inline;

   function Clamp_Coord (Pos : Filter_Coord; Limit : Positive) return Natural is
     (if Pos < 0 then 0
      elsif Pos >= Filter_Coord (Limit) then Limit - 1
      else Natural (Pos))
     with Global => null,
          Pre    => Limit <= 4096,
          Post   => Clamp_Coord'Result < Limit,
          Inline;

   function Round_Div_I32 (Num : I32; Den : I32) return I32 is
     (if Num >= 0 then (Num + Den / 2) / Den
      else -((-Num + Den / 2) / Den))
     with Global => null,
          Pre    => Den > 0 and then Num > I32'First + Den and then Num < I32'Last - Den,
          Inline;

   --  Stage 1: In-place QP-adaptive 8x8 MDEC deblocking filter (horizontal + vertical passes)
   procedure Deblock_RGB24
     (Width   : Video_Width;
      Height  : Video_Height;
      RGB     : in out Byte_Array;
      Q_Scale : Quant_Hint := 8)
   is
      --  At Q_Scale = 8 (typical PS1 FMV baseline): Edge=28, Inner=14, Flat=7.
      Edge_Thresh  : constant I32 := Clamp_Range (12 + I32 (Q_Scale) * 2, 12, 64);
      Inner_Thresh : constant I32 := Edge_Thresh / 2;
      Flat_Thresh  : constant I32 := Edge_Thresh / 4;

      procedure Filter_4_Pixels (I_P1, I_P0, I_Q0, I_Q1 : Natural)
        with Global => (Input  => (Edge_Thresh, Inner_Thresh, Flat_Thresh),
                        In_Out => RGB),
             Pre    => RGB'First = 0
                       and then RGB'Length >= 3
                       and then I_P1 <= RGB'Length - 3
                       and then I_P0 <= RGB'Length - 3
                       and then I_Q0 <= RGB'Length - 3
                       and then I_Q1 <= RGB'Length - 3
      is
         Y_P1   : constant I32 := Luma_RGB (RGB (I_P1), RGB (I_P1 + 1), RGB (I_P1 + 2));
         Y_P0   : constant I32 := Luma_RGB (RGB (I_P0), RGB (I_P0 + 1), RGB (I_P0 + 2));
         Y_Q0   : constant I32 := Luma_RGB (RGB (I_Q0), RGB (I_Q0 + 1), RGB (I_Q0 + 2));
         Y_Q1   : constant I32 := Luma_RGB (RGB (I_Q1), RGB (I_Q1 + 1), RGB (I_Q1 + 2));
         D_Edge : constant I32 := Abs_I32 (Y_P0 - Y_Q0);
         D_P    : constant I32 := Abs_I32 (Y_P1 - Y_P0);
         D_Q    : constant I32 := Abs_I32 (Y_Q1 - Y_Q0);
         Max_D  : I32;
         Flat   : Boolean;
      begin
         if D_Edge = 0 or else D_Edge >= Edge_Thresh then
            return;
         end if;
         if D_P >= Inner_Thresh or else D_Q >= Inner_Thresh then
            return;
         end if;

         Max_D := (D_Edge + 1) / 2;
         Flat  := (D_P <= Flat_Thresh and then D_Q <= Flat_Thresh);

         for C in 0 .. 2 loop
            declare
               P1      : constant I32 := I32 (RGB (I_P1 + C));
               P0      : constant I32 := I32 (RGB (I_P0 + C));
               Q0      : constant I32 := I32 (RGB (I_Q0 + C));
               Q1      : constant I32 := I32 (RGB (I_Q1 + C));
               Raw_D   : constant I32 := Round_Div_I32 (4 * (Q0 - P0) + (P1 - Q1), 8);
               Delta_C : constant I32 := Clamp_Range (Raw_D, -Max_D, Max_D);
               Half_D  : constant I32 := Delta_C / 2;
            begin
               RGB (I_P0 + C) := Clamp_U8 (P0 + Delta_C);
               RGB (I_Q0 + C) := Clamp_U8 (Q0 - Delta_C);
               if Flat then
                  RGB (I_P1 + C) := Clamp_U8 (P1 + Half_D);
                  RGB (I_Q1 + C) := Clamp_U8 (Q1 - Half_D);
               end if;
            end;
         end loop;
      end Filter_4_Pixels;

      Row_Stride : constant Natural := Width * 3;
      X_Edge     : Natural;
      Y_Edge     : Natural;
   begin
      --  1a. Filter vertical 8x8 block boundaries (x = 8, 16, ...)
      X_Edge := 8;
      while X_Edge + 1 < Width loop
         pragma Loop_Invariant (X_Edge >= 8 and then X_Edge < Width - 1);
         pragma Loop_Variant (Increases => X_Edge);
         for Y in 0 .. Height - 1 loop
            declare
               Row_Base : constant Natural := Y * Row_Stride;
            begin
               pragma Assert (Row_Base <= Height * Row_Stride - Row_Stride);
               Filter_4_Pixels
                 (I_P1 => Row_Base + (X_Edge - 2) * 3,
                  I_P0 => Row_Base + (X_Edge - 1) * 3,
                  I_Q0 => Row_Base + X_Edge * 3,
                  I_Q1 => Row_Base + (X_Edge + 1) * 3);
            end;
         end loop;
         X_Edge := X_Edge + 8;
      end loop;

      --  1b. Filter horizontal 8x8 block boundaries (y = 8, 16, ...)
      Y_Edge := 8;
      while Y_Edge + 1 < Height loop
         pragma Loop_Invariant (Y_Edge >= 8 and then Y_Edge < Height - 1);
         pragma Loop_Variant (Increases => Y_Edge);
         for X in 0 .. Width - 1 loop
            declare
               Col_Off : constant Natural := X * 3;
            begin
               Filter_4_Pixels
                 (I_P1 => (Y_Edge - 2) * Row_Stride + Col_Off,
                  I_P0 => (Y_Edge - 1) * Row_Stride + Col_Off,
                  I_Q0 => Y_Edge * Row_Stride + Col_Off,
                  I_Q1 => (Y_Edge + 1) * Row_Stride + Col_Off);
            end;
         end loop;
         Y_Edge := Y_Edge + 8;
      end loop;
   end Deblock_RGB24;

   --  Stage 2: 3x3 CDEF-style directional edge-preserving deringing filter
   procedure Dering_RGB24
     (Width   : Video_Width;
      Height  : Video_Height;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array;
      Q_Scale : Quant_Hint := 8)
   is
      type Edge_Dir is (Dir_H, Dir_V, Dir_D1, Dir_D2);

      --  At Q_Scale = 8: T1=8, T2=16, T3=24, T4=32.
      T1 : constant I32 := Clamp_Range (4 + I32 (Q_Scale) / 2, 4, 16);
      T2 : constant I32 := T1 * 2;
      T3 : constant I32 := T1 * 3;
      T4 : constant I32 := T1 * 4;

      function Range_Weight (Diff : I32) return I32 is
        (if Diff <= T1 then 8
         elsif Diff <= T2 then 5
         elsif Diff <= T3 then 2
         elsif Diff <= T4 then 1
         else 0)
        with Global => (Input => (T1, T2, T3, T4)),
             Post   => Range_Weight'Result in 0 .. 8,
             Inline;

      function Is_Along_Dir (DX, DY : Filter_Coord; D : Edge_Dir) return Boolean is
        (case D is
           when Dir_H  => DY = 0 and then DX /= 0,
           when Dir_V  => DX = 0 and then DY /= 0,
           when Dir_D1 => DX = DY and then DX /= 0,
           when Dir_D2 => DX = -DY and then DX /= 0)
        with Global => null,
             Inline;

      Row_Stride : constant Natural := Width * 3;
   begin
      Dst_RGB := (others => 0);

      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            declare
               C_Idx : constant Natural := Y * Row_Stride + X * 3;
            begin
               if Y = 0 or else Y = Height - 1 or else X = 0 or else X = Width - 1 then
                  Dst_RGB (C_Idx)     := Src_RGB (C_Idx);
                  Dst_RGB (C_Idx + 1) := Src_RGB (C_Idx + 1);
                  Dst_RGB (C_Idx + 2) := Src_RGB (C_Idx + 2);
               else
                  declare
                     CR   : constant U8  := Src_RGB (C_Idx);
                     CG   : constant U8  := Src_RGB (C_Idx + 1);
                     CB   : constant U8  := Src_RGB (C_Idx + 2);
                     CY   : constant I32 := Luma_RGB (CR, CG, CB);
                     I_L  : constant Natural := C_Idx - 3;
                     I_R  : constant Natural := C_Idx + 3;
                     I_U  : constant Natural := C_Idx - Row_Stride;
                     I_D  : constant Natural := C_Idx + Row_Stride;
                     I_UL : constant Natural := I_U - 3;
                     I_UR : constant Natural := I_U + 3;
                     I_DL : constant Natural := I_D - 3;
                     I_DR : constant Natural := I_D + 3;
                  begin
                     pragma Assert (I_DR + 2 < Width * Height * 3);
                     declare
                        Var_H  : constant I32 :=
                       Abs_I32 (Luma_RGB (Src_RGB (I_L), Src_RGB (I_L + 1), Src_RGB (I_L + 2)) - CY)
                       + Abs_I32 (Luma_RGB (Src_RGB (I_R), Src_RGB (I_R + 1), Src_RGB (I_R + 2)) - CY);
                     Var_V  : constant I32 :=
                       Abs_I32 (Luma_RGB (Src_RGB (I_U), Src_RGB (I_U + 1), Src_RGB (I_U + 2)) - CY)
                       + Abs_I32 (Luma_RGB (Src_RGB (I_D), Src_RGB (I_D + 1), Src_RGB (I_D + 2)) - CY);
                     Var_D1 : constant I32 :=
                       Abs_I32 (Luma_RGB (Src_RGB (I_UL), Src_RGB (I_UL + 1), Src_RGB (I_UL + 2)) - CY)
                       + Abs_I32 (Luma_RGB (Src_RGB (I_DR), Src_RGB (I_DR + 1), Src_RGB (I_DR + 2)) - CY);
                     Var_D2 : constant I32 :=
                       Abs_I32 (Luma_RGB (Src_RGB (I_UR), Src_RGB (I_UR + 1), Src_RGB (I_UR + 2)) - CY)
                       + Abs_I32 (Luma_RGB (Src_RGB (I_DL), Src_RGB (I_DL + 1), Src_RGB (I_DL + 2)) - CY);
                     Best_Dir : Edge_Dir := Dir_H;
                     Best_Var : I32      := Var_H;
                     Sum_R : I32 := 32 * I32 (CR);
                     Sum_G : I32 := 32 * I32 (CG);
                     Sum_B : I32 := 32 * I32 (CB);
                     Sum_W : I32 := 32;
                  begin
                     if Var_V < Best_Var then
                        Best_Dir := Dir_V;
                        Best_Var := Var_V;
                     end if;
                     if Var_D1 < Best_Var then
                        Best_Dir := Dir_D1;
                        Best_Var := Var_D1;
                     end if;
                     if Var_D2 < Best_Var then
                        Best_Dir := Dir_D2;
                     end if;

                     for DY in Filter_Coord range -1 .. 1 loop
                        pragma Loop_Invariant (Sum_W in 32 .. 32 + I32 (DY + 1) * 72);
                        pragma Loop_Invariant (Sum_R in 0 .. (32 + I32 (DY + 1) * 72) * 255);
                        pragma Loop_Invariant (Sum_G in 0 .. (32 + I32 (DY + 1) * 72) * 255);
                        pragma Loop_Invariant (Sum_B in 0 .. (32 + I32 (DY + 1) * 72) * 255);
                        for DX in Filter_Coord range -1 .. 1 loop
                           pragma Loop_Invariant
                             (Sum_W in 32 .. 32 + I32 (DY + 1) * 72 + I32 (DX + 1) * 24);
                           pragma Loop_Invariant
                             (Sum_R in 0 .. (32 + I32 (DY + 1) * 72 + I32 (DX + 1) * 24) * 255);
                           pragma Loop_Invariant
                             (Sum_G in 0 .. (32 + I32 (DY + 1) * 72 + I32 (DX + 1) * 24) * 255);
                           pragma Loop_Invariant
                             (Sum_B in 0 .. (32 + I32 (DY + 1) * 72 + I32 (DX + 1) * 24) * 255);
                           if DX /= 0 or else DY /= 0 then
                              declare
                                 N_Idx : constant Natural :=
                                   Natural (Filter_Coord (Y) + DY) * Row_Stride
                                   + Natural (Filter_Coord (X) + DX) * 3;
                                 NR    : constant U8  := Src_RGB (N_Idx);
                                 NG    : constant U8  := Src_RGB (N_Idx + 1);
                                 NB    : constant U8  := Src_RGB (N_Idx + 2);
                                 NY    : constant I32 := Luma_RGB (NR, NG, NB);
                                 Spat  : constant I32 :=
                                   (if Is_Along_Dir (DX, DY, Best_Dir) then 3
                                    elsif DX = 0 or else DY = 0 then 2
                                    else 1);
                                 RW    : constant I32 := Range_Weight (Abs_I32 (NY - CY));
                                 W     : constant I32 := Spat * RW;
                              begin
                                 pragma Assert (W in 0 .. 24);
                                 if W > 0 then
                                    Sum_R := Sum_R + W * I32 (NR);
                                    Sum_G := Sum_G + W * I32 (NG);
                                    Sum_B := Sum_B + W * I32 (NB);
                                    Sum_W := Sum_W + W;
                                 end if;
                              end;
                           end if;
                        end loop;
                     end loop;

                        Dst_RGB (C_Idx)     := Clamp_U8 ((Sum_R + Sum_W / 2) / Sum_W);
                        Dst_RGB (C_Idx + 1) := Clamp_U8 ((Sum_G + Sum_W / 2) / Sum_W);
                        Dst_RGB (C_Idx + 2) := Clamp_U8 ((Sum_B + Sum_W / 2) / Sum_W);
                     end;
                  end;
               end if;
            end;
         end loop;
      end loop;
   end Dering_RGB24;

   function Phase_Base_Offset (Scale : Scale_Factor; Phase : Natural) return Filter_Coord is
     (case Scale is
        when Scale_1x => 0,
        when Scale_2x => (if Phase = 0 then -1 else 0),
        when Scale_3x => (if Phase = 0 then -1 else 0),
        when Scale_4x => (if Phase <= 1 then -1 else 0))
     with Global => null,
          Pre    => Phase < Scale_Multiplier (Scale),
          Post   => Phase_Base_Offset'Result in -1 .. 0,
          Inline;

   function Get_Lanczos_Taps (Scale : Scale_Factor; Phase : Natural) return Tap6_Array is
     (case Scale is
        when Scale_1x => (0, 0, 1024, 0, 0, 0),
        when Scale_2x => PSX.Video.Scaler_LUT.Get_Lanczos_2x (Phase),
        when Scale_3x => PSX.Video.Scaler_LUT.Get_Lanczos_3x (Phase),
        when Scale_4x => PSX.Video.Scaler_LUT.Get_Lanczos_4x (Phase))
     with Global => null,
          Pre    => Phase < Scale_Multiplier (Scale),
          Inline;

   function Get_Catmull_Taps (Scale : Scale_Factor; Phase : Natural) return Tap4_Array is
     (case Scale is
        when Scale_1x => (0, 1024, 0, 0),
        when Scale_2x => PSX.Video.Scaler_LUT.Get_Catmull_2x (Phase),
        when Scale_3x => PSX.Video.Scaler_LUT.Get_Catmull_3x (Phase),
        when Scale_4x => PSX.Video.Scaler_LUT.Get_Catmull_4x (Phase))
     with Global => null,
          Pre    => Phase < Scale_Multiplier (Scale),
          Inline;

   function Clamp_Temp_I16 (V : I32) return I16 is
     (if V < -32768 then -32768
      elsif V > 32767 then 32767
      else I16 (V))
     with Global => null,
          Inline;

   procedure Store_Temp_I16
     (Buf : in out Byte_Array;
      Off : Natural;
      Val : I16)
     with Global => null,
          Pre    => Buf'First = 0
                    and then Buf'Length >= 2
                    and then Off <= Buf'Length - 2,
          Inline
   is
      Raw : constant U16 := (if Val < 0 then U16 (I32 (Val) + 65536) else U16 (Val));
   begin
      Buf (Off)     := U8 (Raw and 16#FF#);
      Buf (Off + 1) := U8 (Shift_Right (Raw, 8) and 16#FF#);
   end Store_Temp_I16;

   function Load_Temp_I16
     (Buf : Byte_Array;
      Off : Natural) return I32
     with Global => null,
          Pre    => Buf'First = 0
                    and then Buf'Length >= 2
                    and then Off <= Buf'Length - 2,
          Post   => Load_Temp_I16'Result in -32768 .. 32767,
          Inline
   is
      Raw : constant I32 := I32 (Buf (Off)) + I32 (Buf (Off + 1)) * 256;
   begin
      return (if Raw >= 32768 then Raw - 65536 else Raw);
   end Load_Temp_I16;

   function Mul_Tap (W : Tap_Coeff; V : I32) return I32 is
     (W * V)
     with Global => null,
          Pre    => V in -32768 .. 32767,
          Post   => Mul_Tap'Result in -33_554_432 .. 33_554_432,
          Inline;

   function Dot6_Temp
     (T : Tap6_Array;
      V0, V1, V2, V3, V4, V5 : I32) return I32 is
     (Mul_Tap (T (0), V0) + Mul_Tap (T (1), V1) + Mul_Tap (T (2), V2)
      + Mul_Tap (T (3), V3) + Mul_Tap (T (4), V4) + Mul_Tap (T (5), V5))
     with Global => null,
          Pre    => V0 in -32768 .. 32767
                    and then V1 in -32768 .. 32767
                    and then V2 in -32768 .. 32767
                    and then V3 in -32768 .. 32767
                    and then V4 in -32768 .. 32767
                    and then V5 in -32768 .. 32767,
          Post   => Dot6_Temp'Result in -201_326_592 .. 201_326_592,
          Inline;

   function Dot4_Temp
     (T : Tap4_Array;
      V0, V1, V2, V3 : I32) return I32 is
     (Mul_Tap (T (0), V0) + Mul_Tap (T (1), V1) + Mul_Tap (T (2), V2) + Mul_Tap (T (3), V3))
     with Global => null,
          Pre    => V0 in -32768 .. 32767
                    and then V1 in -32768 .. 32767
                    and then V2 in -32768 .. 32767
                    and then V3 in -32768 .. 32767,
          Post   => Dot4_Temp'Result in -134_217_728 .. 134_217_728,
          Inline;

   function Row_Byte_Off
     (Row_Pos   : Filter_Coord;
      Src_H     : Video_Height;
      Tmp_Row_B : Positive) return Natural
     with Global => null,
          Pre    => Tmp_Row_B <= 4096 * 6,
          Post   => Row_Byte_Off'Result <= (Src_H - 1) * Tmp_Row_B,
          Inline
   is
      Clamped : constant Natural := Clamp_Coord (Row_Pos, Src_H);
   begin
      return Clamped * Tmp_Row_B;
   end Row_Byte_Off;

   function Clamp_Linear_12 (V : I32) return PSX.Video.Color_LUT.Linear_12 is
     (if V < 0 then 0
      elsif V > 4095 then 4095
      else PSX.Video.Color_LUT.Linear_12 (V))
     with Global => null,
          Inline;

   --  General rational horizontal pass: Src_W x Src_H -> Dst_W x Src_H (signed 16-bit Temp)
   procedure Resample_Horizontal
     (Src_W        : Video_Width;
      Src_H        : Video_Height;
      Dst_W        : PSX.Image.Image_Dim;
      Kernel       : Scaler_Kernel;
      Src_RGB      : Byte_Array;
      Temp_RGB     : in out Byte_Array;
      Linear_Light : Boolean)
     with Global => null,
          Pre    => Src_RGB'First = 0
                    and then Temp_RGB'First = 0
                    and then Dst_W >= Src_W
                    and then Src_RGB'Length >= Src_W * Src_H * 3
                    and then Temp_RGB'Length >= Dst_W * Src_H * 6
   is
      Src_Row_B : constant Positive := Src_W * 3;
      Tmp_Row_B : constant Positive := Dst_W * 6;
      H_Div     : constant I32      := (if Linear_Light then 256 else 16);

      function Sample_In (V : U8) return I32 is
        (if Linear_Light then PSX.Video.Color_LUT.To_Linear_12 (V)
         else I32 (V))
        with Global => (Input => Linear_Light),
             Post   => Sample_In'Result in 0 .. 4095,
             Inline;
   begin
      for Y in 0 .. Src_H - 1 loop
         declare
            Src_Y_Off : constant Natural := Y * Src_Row_B;
            Tmp_Y_Off : constant Natural := Y * Tmp_Row_B;
         begin
            for DX in 0 .. Dst_W - 1 loop
               declare
                  Shifted_Num : constant I32 :=
                    (I32 (2 * DX + 1) * I32 (Src_W) + I32 (Dst_W)) * 32;
                  Q_Shifted   : constant I32 :=
                    (Shifted_Num + I32 (Dst_W)) / (2 * I32 (Dst_W));
                  Base        : constant Filter_Coord :=
                    Clamp_Range (Q_Shifted / 32 - 1, -1, Filter_Coord (Src_W));
                  Phase       : constant PSX.Video.Scaler_LUT.Phase_33 :=
                    PSX.Video.Scaler_LUT.Phase_33 (Q_Shifted mod 32);
                  Dst_Off     : constant Natural      := Tmp_Y_Off + DX * 6;
               begin
                  if Kernel = Kernel_Lanczos3 then
                     declare
                        Taps : constant Tap6_Array := PSX.Video.Scaler_LUT.Get_Lanczos_33 (Phase);
                        SX0  : constant Natural := Src_Y_Off + Clamp_Coord (Base - 2, Src_W) * 3;
                        SX1  : constant Natural := Src_Y_Off + Clamp_Coord (Base - 1, Src_W) * 3;
                        SX2  : constant Natural := Src_Y_Off + Clamp_Coord (Base,     Src_W) * 3;
                        SX3  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 1, Src_W) * 3;
                        SX4  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 2, Src_W) * 3;
                        SX5  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 3, Src_W) * 3;
                     begin
                        for C in 0 .. 2 loop
                           declare
                              Sum : constant I32 := Dot6_Temp
                                (Taps,
                                 Sample_In (Src_RGB (SX0 + C)),
                                 Sample_In (Src_RGB (SX1 + C)),
                                 Sample_In (Src_RGB (SX2 + C)),
                                 Sample_In (Src_RGB (SX3 + C)),
                                 Sample_In (Src_RGB (SX4 + C)),
                                 Sample_In (Src_RGB (SX5 + C)));
                           begin
                              Store_Temp_I16
                                (Temp_RGB, Dst_Off + C * 2,
                                 Clamp_Temp_I16 (Round_Div_I32 (Sum, H_Div)));
                           end;
                        end loop;
                     end;
                  else
                     declare
                        Taps : constant Tap4_Array := PSX.Video.Scaler_LUT.Get_Catmull_33 (Phase);
                        SX0  : constant Natural := Src_Y_Off + Clamp_Coord (Base - 1, Src_W) * 3;
                        SX1  : constant Natural := Src_Y_Off + Clamp_Coord (Base,     Src_W) * 3;
                        SX2  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 1, Src_W) * 3;
                        SX3  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 2, Src_W) * 3;
                     begin
                        for C in 0 .. 2 loop
                           declare
                              Sum : constant I32 := Dot4_Temp
                                (Taps,
                                 Sample_In (Src_RGB (SX0 + C)),
                                 Sample_In (Src_RGB (SX1 + C)),
                                 Sample_In (Src_RGB (SX2 + C)),
                                 Sample_In (Src_RGB (SX3 + C)));
                           begin
                              Store_Temp_I16
                                (Temp_RGB, Dst_Off + C * 2,
                                 Clamp_Temp_I16 (Round_Div_I32 (Sum, H_Div)));
                           end;
                        end loop;
                     end;
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Resample_Horizontal;

   --  General rational vertical pass: Dst_W x Src_H (signed 16-bit Temp) -> Dst_W x Dst_H RGB24
   procedure Resample_Vertical
     (Dst_W        : PSX.Image.Image_Dim;
      Src_H        : Video_Height;
      Dst_H        : PSX.Image.Image_Dim;
      Kernel       : Scaler_Kernel;
      Temp_RGB     : Byte_Array;
      Dst_RGB      : out Byte_Array;
      Linear_Light : Boolean)
     with Global => null,
          Pre    => Temp_RGB'First = 0
                    and then Dst_RGB'First = 0
                    and then Dst_H >= Src_H
                    and then Temp_RGB'Length >= Dst_W * Src_H * 6
                    and then Dst_RGB'Length >= Dst_W * Dst_H * 3
   is
      Dst_Row_B : constant Positive := Dst_W * 3;
      Tmp_Row_B : constant Positive := Dst_W * 6;
      V_Div     : constant I32      := (if Linear_Light then 4096 else 65_536);

      function Sample_Out (V : I32) return U8 is
        (if Linear_Light then PSX.Video.Color_LUT.From_Linear_12 (Clamp_Linear_12 (V))
         else Clamp_U8 (V))
        with Global => (Input => Linear_Light),
             Inline;
   begin
      Dst_RGB := (others => 0);

      for DY in 0 .. Dst_H - 1 loop
         declare
            Shifted_Num : constant I32 :=
              (I32 (2 * DY + 1) * I32 (Src_H) + I32 (Dst_H)) * 32;
            Q_Shifted   : constant I32 :=
              (Shifted_Num + I32 (Dst_H)) / (2 * I32 (Dst_H));
            Base        : constant Filter_Coord :=
              Clamp_Range (Q_Shifted / 32 - 1, -1, Filter_Coord (Src_H));
            Phase       : constant PSX.Video.Scaler_LUT.Phase_33 :=
              PSX.Video.Scaler_LUT.Phase_33 (Q_Shifted mod 32);
            Dst_Y_Off   : constant Natural      := DY * Dst_Row_B;
         begin
            if Kernel = Kernel_Lanczos3 then
               declare
                  Taps : constant Tap6_Array := PSX.Video.Scaler_LUT.Get_Lanczos_33 (Phase);
                  SY0  : constant Natural := Row_Byte_Off (Base - 2, Src_H, Tmp_Row_B);
                  SY1  : constant Natural := Row_Byte_Off (Base - 1, Src_H, Tmp_Row_B);
                  SY2  : constant Natural := Row_Byte_Off (Base,     Src_H, Tmp_Row_B);
                  SY3  : constant Natural := Row_Byte_Off (Base + 1, Src_H, Tmp_Row_B);
                  SY4  : constant Natural := Row_Byte_Off (Base + 2, Src_H, Tmp_Row_B);
                  SY5  : constant Natural := Row_Byte_Off (Base + 3, Src_H, Tmp_Row_B);
               begin
                  for X_Ch in 0 .. Dst_Row_B - 1 loop
                     declare
                        Ch_Off : constant Natural := X_Ch * 2;
                        Sum    : constant I32 := Dot6_Temp
                          (Taps,
                           Load_Temp_I16 (Temp_RGB, SY0 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY1 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY2 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY3 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY4 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY5 + Ch_Off));
                     begin
                        Dst_RGB (Dst_Y_Off + X_Ch) := Sample_Out (Round_Div_I32 (Sum, V_Div));
                     end;
                  end loop;
               end;
            else
               declare
                  Taps : constant Tap4_Array := PSX.Video.Scaler_LUT.Get_Catmull_33 (Phase);
                  SY0  : constant Natural := Row_Byte_Off (Base - 1, Src_H, Tmp_Row_B);
                  SY1  : constant Natural := Row_Byte_Off (Base,     Src_H, Tmp_Row_B);
                  SY2  : constant Natural := Row_Byte_Off (Base + 1, Src_H, Tmp_Row_B);
                  SY3  : constant Natural := Row_Byte_Off (Base + 2, Src_H, Tmp_Row_B);
               begin
                  for X_Ch in 0 .. Dst_Row_B - 1 loop
                     declare
                        Ch_Off : constant Natural := X_Ch * 2;
                        Sum    : constant I32 := Dot4_Temp
                          (Taps,
                           Load_Temp_I16 (Temp_RGB, SY0 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY1 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY2 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY3 + Ch_Off));
                     begin
                        Dst_RGB (Dst_Y_Off + X_Ch) := Sample_Out (Round_Div_I32 (Sum, V_Div));
                     end;
                  end loop;
               end;
            end if;
         end;
      end loop;
   end Resample_Vertical;

   --  Fast exact integer horizontal pass
   procedure Upscale_Horizontal
     (Src_W        : Video_Width;
      Src_H        : Video_Height;
      Scale        : Scale_Factor;
      Kernel       : Scaler_Kernel;
      Src_RGB      : Byte_Array;
      Temp_RGB     : in out Byte_Array;
      Linear_Light : Boolean)
     with Global => null,
          Pre    => Scale /= Scale_1x
                    and then Src_RGB'First = 0
                    and then Temp_RGB'First = 0
                    and then Src_RGB'Length >= Src_W * Src_H * 3
                    and then Temp_RGB'Length >= Output_Width (Src_W, Scale) * Src_H * 6
   is
      Mult      : constant Positive := Scale_Multiplier (Scale);
      Dst_W     : constant PSX.Image.Image_Dim := Output_Width (Src_W, Scale);
      Src_Row_B : constant Positive := Src_W * 3;
      Tmp_Row_B : constant Positive := Dst_W * 6;
      H_Div     : constant I32      := (if Linear_Light then 256 else 16);

      function Sample_In (V : U8) return I32 is
        (if Linear_Light then PSX.Video.Color_LUT.To_Linear_12 (V)
         else I32 (V))
        with Global => (Input => Linear_Light),
             Post   => Sample_In'Result in 0 .. 4095,
             Inline;
   begin
      for Y in 0 .. Src_H - 1 loop
         declare
            Src_Y_Off : constant Natural := Y * Src_Row_B;
            Tmp_Y_Off : constant Natural := Y * Tmp_Row_B;
         begin
            for DX in 0 .. Dst_W - 1 loop
               declare
                  Q       : constant Natural      := DX / Mult;
                  Phase   : constant Natural      := DX mod Mult;
                  Base    : constant Filter_Coord := Filter_Coord (Q) + Phase_Base_Offset (Scale, Phase);
                  Dst_Off : constant Natural      := Tmp_Y_Off + DX * 6;
               begin
                  if Kernel = Kernel_Lanczos3 then
                     declare
                        Taps : constant Tap6_Array := Get_Lanczos_Taps (Scale, Phase);
                        SX0  : constant Natural := Src_Y_Off + Clamp_Coord (Base - 2, Src_W) * 3;
                        SX1  : constant Natural := Src_Y_Off + Clamp_Coord (Base - 1, Src_W) * 3;
                        SX2  : constant Natural := Src_Y_Off + Clamp_Coord (Base,     Src_W) * 3;
                        SX3  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 1, Src_W) * 3;
                        SX4  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 2, Src_W) * 3;
                        SX5  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 3, Src_W) * 3;
                     begin
                        for C in 0 .. 2 loop
                           declare
                              Sum : constant I32 := Dot6_Temp
                                (Taps,
                                 Sample_In (Src_RGB (SX0 + C)),
                                 Sample_In (Src_RGB (SX1 + C)),
                                 Sample_In (Src_RGB (SX2 + C)),
                                 Sample_In (Src_RGB (SX3 + C)),
                                 Sample_In (Src_RGB (SX4 + C)),
                                 Sample_In (Src_RGB (SX5 + C)));
                           begin
                              Store_Temp_I16
                                (Temp_RGB, Dst_Off + C * 2,
                                 Clamp_Temp_I16 (Round_Div_I32 (Sum, H_Div)));
                           end;
                        end loop;
                     end;
                  else
                     declare
                        Taps : constant Tap4_Array := Get_Catmull_Taps (Scale, Phase);
                        SX0  : constant Natural := Src_Y_Off + Clamp_Coord (Base - 1, Src_W) * 3;
                        SX1  : constant Natural := Src_Y_Off + Clamp_Coord (Base,     Src_W) * 3;
                        SX2  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 1, Src_W) * 3;
                        SX3  : constant Natural := Src_Y_Off + Clamp_Coord (Base + 2, Src_W) * 3;
                     begin
                        for C in 0 .. 2 loop
                           declare
                              Sum : constant I32 := Dot4_Temp
                                (Taps,
                                 Sample_In (Src_RGB (SX0 + C)),
                                 Sample_In (Src_RGB (SX1 + C)),
                                 Sample_In (Src_RGB (SX2 + C)),
                                 Sample_In (Src_RGB (SX3 + C)));
                           begin
                              Store_Temp_I16
                                (Temp_RGB, Dst_Off + C * 2,
                                 Clamp_Temp_I16 (Round_Div_I32 (Sum, H_Div)));
                           end;
                        end loop;
                     end;
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Upscale_Horizontal;

   --  Fast exact integer vertical pass
   procedure Upscale_Vertical
     (Src_W        : Video_Width;
      Src_H        : Video_Height;
      Scale        : Scale_Factor;
      Kernel       : Scaler_Kernel;
      Temp_RGB     : Byte_Array;
      Dst_RGB      : out Byte_Array;
      Linear_Light : Boolean)
     with Global => null,
          Pre    => Scale /= Scale_1x
                    and then Temp_RGB'First = 0
                    and then Dst_RGB'First = 0
                    and then Temp_RGB'Length >= Output_Width (Src_W, Scale) * Src_H * 6
                    and then Dst_RGB'Length >=
                               Output_Width (Src_W, Scale) * Output_Height (Src_H, Scale) * 3
   is
      Mult      : constant Positive := Scale_Multiplier (Scale);
      Dst_W     : constant PSX.Image.Image_Dim := Output_Width (Src_W, Scale);
      Dst_H     : constant PSX.Image.Image_Dim := Output_Height (Src_H, Scale);
      Dst_Row_B : constant Positive := Dst_W * 3;
      Tmp_Row_B : constant Positive := Dst_W * 6;
      V_Div     : constant I32      := (if Linear_Light then 4096 else 65_536);

      function Sample_Out (V : I32) return U8 is
        (if Linear_Light then PSX.Video.Color_LUT.From_Linear_12 (Clamp_Linear_12 (V))
         else Clamp_U8 (V))
        with Global => (Input => Linear_Light),
             Inline;
   begin
      Dst_RGB := (others => 0);

      for DY in 0 .. Dst_H - 1 loop
         declare
            Q         : constant Natural      := DY / Mult;
            Phase     : constant Natural      := DY mod Mult;
            Base      : constant Filter_Coord := Filter_Coord (Q) + Phase_Base_Offset (Scale, Phase);
            Dst_Y_Off : constant Natural      := DY * Dst_Row_B;
         begin
            pragma Assert (Dst_Y_Off + Dst_Row_B <= Dst_W * Dst_H * 3);
            if Kernel = Kernel_Lanczos3 then
               declare
                  Taps : constant Tap6_Array := Get_Lanczos_Taps (Scale, Phase);
                  SY0  : constant Natural := Row_Byte_Off (Base - 2, Src_H, Tmp_Row_B);
                  SY1  : constant Natural := Row_Byte_Off (Base - 1, Src_H, Tmp_Row_B);
                  SY2  : constant Natural := Row_Byte_Off (Base,     Src_H, Tmp_Row_B);
                  SY3  : constant Natural := Row_Byte_Off (Base + 1, Src_H, Tmp_Row_B);
                  SY4  : constant Natural := Row_Byte_Off (Base + 2, Src_H, Tmp_Row_B);
                  SY5  : constant Natural := Row_Byte_Off (Base + 3, Src_H, Tmp_Row_B);
               begin
                  for X_Ch in 0 .. Dst_Row_B - 1 loop
                     declare
                        Ch_Off : constant Natural := X_Ch * 2;
                        Sum    : constant I32 := Dot6_Temp
                          (Taps,
                           Load_Temp_I16 (Temp_RGB, SY0 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY1 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY2 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY3 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY4 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY5 + Ch_Off));
                     begin
                        Dst_RGB (Dst_Y_Off + X_Ch) := Sample_Out (Round_Div_I32 (Sum, V_Div));
                     end;
                  end loop;
               end;
            else
               declare
                  Taps : constant Tap4_Array := Get_Catmull_Taps (Scale, Phase);
                  SY0  : constant Natural := Row_Byte_Off (Base - 1, Src_H, Tmp_Row_B);
                  SY1  : constant Natural := Row_Byte_Off (Base,     Src_H, Tmp_Row_B);
                  SY2  : constant Natural := Row_Byte_Off (Base + 1, Src_H, Tmp_Row_B);
                  SY3  : constant Natural := Row_Byte_Off (Base + 2, Src_H, Tmp_Row_B);
               begin
                  for X_Ch in 0 .. Dst_Row_B - 1 loop
                     declare
                        Ch_Off : constant Natural := X_Ch * 2;
                        Sum    : constant I32 := Dot4_Temp
                          (Taps,
                           Load_Temp_I16 (Temp_RGB, SY0 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY1 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY2 + Ch_Off),
                           Load_Temp_I16 (Temp_RGB, SY3 + Ch_Off));
                     begin
                        Dst_RGB (Dst_Y_Off + X_Ch) := Sample_Out (Round_Div_I32 (Sum, V_Div));
                     end;
                  end loop;
               end;
            end if;
         end;
      end loop;
   end Upscale_Vertical;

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
   is
   begin
      if Dst_W = Src_W and then Dst_H = Src_H then
         Dst_RGB := (others => 0);
         for I in 0 .. Src_W * Src_H * 3 - 1 loop
            Dst_RGB (I) := Src_RGB (I);
         end loop;
         return;
      end if;

      Resample_Horizontal (Src_W, Src_H, Dst_W, Kernel, Src_RGB, Temp_RGB, Linear_Light);
      Resample_Vertical (Dst_W, Src_H, Dst_H, Kernel, Temp_RGB, Dst_RGB, Linear_Light);
   end Resample_RGB24;

   procedure Upscale_RGB24
     (Src_W        : Video_Width;
      Src_H        : Video_Height;
      Scale        : Scale_Factor;
      Kernel       : Scaler_Kernel;
      Src_RGB      : Byte_Array;
      Temp_RGB     : in out Byte_Array;
      Dst_RGB      : out Byte_Array;
      Linear_Light : Boolean := False)
   is
   begin
      if Scale = Scale_1x then
         Dst_RGB := (others => 0);
         for I in 0 .. Src_W * Src_H * 3 - 1 loop
            Dst_RGB (I) := Src_RGB (I);
         end loop;
         return;
      end if;

      Upscale_Horizontal (Src_W, Src_H, Scale, Kernel, Src_RGB, Temp_RGB, Linear_Light);
      Upscale_Vertical (Src_W, Src_H, Scale, Kernel, Temp_RGB, Dst_RGB, Linear_Light);
   end Upscale_RGB24;

   --  Stage 4: Hue-safe luminance-only 4x4 tile CLAHE (split into Build + Apply for lean proofs)
   subtype CLAHE_Tile_Idx is Natural range 0 .. 3;
   type CLAHE_LUT_Array   is array (CLAHE_Tile_Idx, CLAHE_Tile_Idx, U8) of U8;

   procedure Build_CLAHE_LUTs
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      Src_RGB : Byte_Array;
      LUT     : out CLAHE_LUT_Array)
     with Global => null,
          Pre    => Src_RGB'First = 0
                    and then Src_RGB'Length >= Width * Height * 3
   is
      type Hist_Array is array (U8) of I64;
      Hist       : Hist_Array;
      Row_Stride : constant Positive := Width * 3;
      Max_Tile_N : constant I64 := 4096 * 4096;
   begin
      LUT := (others => (others => (others => 0)));

      for TY in CLAHE_Tile_Idx loop
         declare
            Y0 : constant Natural := (TY * Height) / 4;
            Y1 : constant Natural := ((TY + 1) * Height) / 4;
         begin
            for TX in CLAHE_Tile_Idx loop
               declare
                  X0      : constant Natural := (TX * Width) / 4;
                  X1      : constant Natural := ((TX + 1) * Width) / 4;
                  Tile_N  : I64 := 0;
                  Clip    : I64;
                  Excess  : I64 := 0;
                  Add_All : I64;
                  Rem_Bin : I64;
                  CDF     : I64 := 0;
               begin
                  Hist := (others => 0);
                  for Y in Y0 .. Y1 - 1 loop
                     pragma Loop_Invariant (Tile_N in 0 .. I64 (Y - Y0) * 4096);
                     pragma Loop_Invariant (for all K in U8 => Hist (K) in 0 .. Tile_N);
                     for X in X0 .. X1 - 1 loop
                        pragma Loop_Invariant
                          (Tile_N in 0 .. I64 (Y - Y0) * 4096 + I64 (X - X0));
                        pragma Loop_Invariant (for all K in U8 => Hist (K) in 0 .. Tile_N);
                        declare
                           Off : constant Natural := Y * Row_Stride + X * 3;
                           YV  : constant U8 :=
                             U8 (Luma_RGB (Src_RGB (Off), Src_RGB (Off + 1), Src_RGB (Off + 2)));
                        begin
                           Hist (YV) := Hist (YV) + 1;
                           Tile_N    := Tile_N + 1;
                        end;
                     end loop;
                  end loop;

                  pragma Assert (Tile_N in 0 .. Max_Tile_N);
                  if Tile_N = 0 then
                     for B in U8 loop
                        LUT (TY, TX, B) := B;
                     end loop;
                  else
                     --  Coupled clip limit: 2.5x uniform tile density
                     Clip := I64'Max (2, (Tile_N * 5) / 512);
                     for B in U8 loop
                        pragma Loop_Invariant (Excess in 0 .. I64 (B) * Max_Tile_N);
                        pragma Loop_Invariant (for all K in U8 => Hist (K) in 0 .. Max_Tile_N);
                        if Hist (B) > Clip then
                           Excess   := Excess + (Hist (B) - Clip);
                           Hist (B) := Clip;
                        end if;
                     end loop;

                     Add_All := Excess / 256;
                     Rem_Bin := Excess mod 256;
                     pragma Assert (Add_All in 0 .. Max_Tile_N);
                     for B in U8 loop
                        pragma Loop_Invariant (for all K in U8 => Hist (K) in 0 .. Max_Tile_N * 2);
                        declare
                           Inc : constant I64 :=
                             Add_All + (if I64 (B) < Rem_Bin then 1 else 0);
                        begin
                           Hist (B) := Hist (B) + Inc;
                        end;
                     end loop;

                     for B in U8 loop
                        pragma Loop_Invariant (CDF in 0 .. I64 (B) * (Max_Tile_N * 2));
                        CDF := CDF + Hist (B);
                        declare
                           Eq_I64  : constant I64 :=
                             (if CDF >= Tile_N then 255
                              else (CDF * 255 + Tile_N / 2) / Tile_N);
                           Eq_U8   : constant U8  :=
                             (if Eq_I64 < 0 then 0 elsif Eq_I64 > 255 then 255 else U8 (Eq_I64));
                           --  50% archival blend with identity prevents flat-frame washout
                           Blended : constant U8  := U8 ((Natural (B) + Natural (Eq_U8) + 1) / 2);
                        begin
                           LUT (TY, TX, B) := Blended;
                        end;
                     end loop;
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Build_CLAHE_LUTs;

   procedure Apply_CLAHE_LUTs
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      LUT     : CLAHE_LUT_Array;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array)
     with Global => null,
          Pre    => Src_RGB'First = 0
                    and then Dst_RGB'First = 0
                    and then Src_RGB'Length >= Width * Height * 3
                    and then Dst_RGB'Length >= Width * Height * 3
   is
      function Bilinear_U8
        (L00, L10, L01, L11 : U8;
         WX, WY             : I32) return I32
        with Global => null,
             Pre    => WX in 0 .. 255 and then WY in 0 .. 255,
             Post   => Bilinear_U8'Result in 0 .. 255,
             Inline
      is
         Top : constant I32 := I32 (L00) * (256 - WX) + I32 (L10) * WX;
         Bot : constant I32 := I32 (L01) * (256 - WX) + I32 (L11) * WX;
      begin
         pragma Assert (Top in 0 .. 65_280 and then Bot in 0 .. 65_280);
         return Clamp_Range (Round_Div_I32 (Top * (256 - WY) + Bot * WY, 65_536), 0, 255);
      end Bilinear_U8;

      Row_Stride : constant Positive := Width * 3;
   begin
      Dst_RGB := (others => 0);

      for Y in 0 .. Height - 1 loop
         declare
            GY  : constant I32 :=
              Clamp_Range (((I32 (Y) * 2 + 1) * 4 * 256) / (2 * I32 (Height)) - 128, 0, 3 * 256);
            TY0 : constant CLAHE_Tile_Idx := CLAHE_Tile_Idx (GY / 256);
            TY1 : constant CLAHE_Tile_Idx := (if TY0 < 3 then TY0 + 1 else 3);
            WY  : constant I32            := GY mod 256;
         begin
            for X in 0 .. Width - 1 loop
               declare
                  GX   : constant I32 :=
                    Clamp_Range (((I32 (X) * 2 + 1) * 4 * 256) / (2 * I32 (Width)) - 128, 0, 3 * 256);
                  TX0  : constant CLAHE_Tile_Idx := CLAHE_Tile_Idx (GX / 256);
                  TX1  : constant CLAHE_Tile_Idx := (if TX0 < 3 then TX0 + 1 else 3);
                  WX   : constant I32            := GX mod 256;
                  Off  : constant Natural        := Y * Row_Stride + X * 3;
                  R    : constant U8             := Src_RGB (Off);
                  G    : constant U8             := Src_RGB (Off + 1);
                  B    : constant U8             := Src_RGB (Off + 2);
                  YO   : constant I32            := Luma_RGB (R, G, B);
                  Y_U8 : constant U8             := U8 (YO);
                  YN   : constant I32            :=
                    Bilinear_U8
                      (LUT (TY0, TX0, Y_U8), LUT (TY0, TX1, Y_U8),
                       LUT (TY1, TX0, Y_U8), LUT (TY1, TX1, Y_U8), WX, WY);
               begin
                  if R = G and then G = B then
                     Dst_RGB (Off)     := U8 (YN);
                     Dst_RGB (Off + 1) := U8 (YN);
                     Dst_RGB (Off + 2) := U8 (YN);
                  elsif YO = 0 then
                     Dst_RGB (Off)     := 0;
                     Dst_RGB (Off + 1) := 0;
                     Dst_RGB (Off + 2) := 0;
                  else
                     Dst_RGB (Off)     := Clamp_U8 (Round_Div_I32 (I32 (R) * YN, YO));
                     Dst_RGB (Off + 1) := Clamp_U8 (Round_Div_I32 (I32 (G) * YN, YO));
                     Dst_RGB (Off + 2) := Clamp_U8 (Round_Div_I32 (I32 (B) * YN, YO));
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Apply_CLAHE_LUTs;

   procedure CLAHE_RGB24
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array)
   is
      Total_B : constant Positive := Width * Height * 3;
      LUT     : CLAHE_LUT_Array;
   begin
      if Width < 8 or else Height < 8 then
         Dst_RGB := (others => 0);
         for I in 0 .. Total_B - 1 loop
            Dst_RGB (I) := Src_RGB (I);
         end loop;
         return;
      end if;

      Build_CLAHE_LUTs (Width, Height, Src_RGB, LUT);
      Apply_CLAHE_LUTs (Width, Height, LUT, Src_RGB, Dst_RGB);
   end CLAHE_RGB24;

   --  Stage 5: Contrast-adaptive luma sharpening (CAS-style)
   procedure Sharpen_CAS_RGB24
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      Amount  : Sharpen_Amount;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array)
   is
      Row_Stride : constant Natural := Width * 3;
      Total_B    : constant Natural := Width * Height * 3;
      Peak_Scale : constant I32 := (I32 (Amount) * 46 + 50) / 100;
   begin
      Dst_RGB := (others => 0);

      if Amount = 0 or else Width < 3 or else Height < 3 then
         for I in 0 .. Total_B - 1 loop
            Dst_RGB (I) := Src_RGB (I);
         end loop;
         return;
      end if;

      for Y in 0 .. Height - 1 loop
         for X in 0 .. Width - 1 loop
            declare
               C_Idx : constant Natural := Y * Row_Stride + X * 3;
            begin
               if Y = 0 or else Y = Height - 1 or else X = 0 or else X = Width - 1 then
                  Dst_RGB (C_Idx)     := Src_RGB (C_Idx);
                  Dst_RGB (C_Idx + 1) := Src_RGB (C_Idx + 1);
                  Dst_RGB (C_Idx + 2) := Src_RGB (C_Idx + 2);
               else
                  declare
                     N_Idx : constant Natural := C_Idx - Row_Stride;
                     S_Idx : constant Natural := C_Idx + Row_Stride;
                     W_Idx : constant Natural := C_Idx - 3;
                     E_Idx : constant Natural := C_Idx + 3;

                     YC : constant I32 := Luma_RGB (Src_RGB (C_Idx), Src_RGB (C_Idx + 1), Src_RGB (C_Idx + 2));
                     YN : constant I32 := Luma_RGB (Src_RGB (N_Idx), Src_RGB (N_Idx + 1), Src_RGB (N_Idx + 2));
                     YS : constant I32 := Luma_RGB (Src_RGB (S_Idx), Src_RGB (S_Idx + 1), Src_RGB (S_Idx + 2));
                     YW : constant I32 := Luma_RGB (Src_RGB (W_Idx), Src_RGB (W_Idx + 1), Src_RGB (W_Idx + 2));
                     YE : constant I32 := Luma_RGB (Src_RGB (E_Idx), Src_RGB (E_Idx + 1), Src_RGB (E_Idx + 2));

                     Min_Y    : constant I32 := I32'Min (YC, I32'Min (I32'Min (YN, YS), I32'Min (YW, YE)));
                     Max_Y    : constant I32 := I32'Max (YC, I32'Max (I32'Max (YN, YS), I32'Max (YW, YE)));
                     Range_Y  : constant I32 := Max_Y - Min_Y;
                     Headroom : constant I32 := I32'Min (Min_Y, 255 - Max_Y);
                     Denom    : constant I32 := I32'Max (1, Max_Y);
                     Amp_256  : constant I32 :=
                       (if Range_Y <= 2 or else Headroom <= 0 then 0
                        else I32'Min (256, (Headroom * 256) / Denom));
                     W_Neg    : constant I32 := (Amp_256 * Peak_Scale) / 256;
                     HP_Luma  : constant I32 := 4 * YC - (YN + YS + YW + YE);
                     Norm_Den : constant I32 := I32'Max (64, 256 - 4 * W_Neg);
                     Delta_Y  : constant I32 :=
                       (if HP_Luma >= 0 then (W_Neg * HP_Luma + Norm_Den / 2) / Norm_Den
                        else -((W_Neg * (-HP_Luma) + Norm_Den / 2) / Norm_Den));
                     Clamped_DY : constant I32 := Clamp_Range (Delta_Y, -40, 40);
                  begin
                     Dst_RGB (C_Idx)     := Clamp_U8 (I32 (Src_RGB (C_Idx)) + Clamped_DY);
                     Dst_RGB (C_Idx + 1) := Clamp_U8 (I32 (Src_RGB (C_Idx + 1)) + Clamped_DY);
                     Dst_RGB (C_Idx + 2) := Clamp_U8 (I32 (Src_RGB (C_Idx + 2)) + Clamped_DY);
                  end;
               end if;
            end;
         end loop;
      end loop;
   end Sharpen_CAS_RGB24;

   --  Stage 6: Out-of-loop gradient de-banding with deterministic TPDF dither
   procedure Deband_RGB24
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      Frame_Seed : U32;
      Src_RGB    : Byte_Array;
      Dst_RGB    : out Byte_Array)
   is
      Row_Stride : constant Positive := Width * 3;
   begin
      Dst_RGB := (others => 0);

      for Y in 0 .. Height - 1 loop
         declare
            Y_Up : constant Natural := Clamp_Coord (Filter_Coord (Y) - 4, Height) * Row_Stride;
            Y_Dn : constant Natural := Clamp_Coord (Filter_Coord (Y) + 4, Height) * Row_Stride;
            Y_C  : constant Natural := Y * Row_Stride;
         begin
            for X in 0 .. Width - 1 loop
               declare
                  X_L   : constant Natural := Clamp_Coord (Filter_Coord (X) - 4, Width) * 3;
                  X_R   : constant Natural := Clamp_Coord (Filter_Coord (X) + 4, Width) * 3;
                  X_C   : constant Natural := X * 3;
                  C_Idx : constant Natural := Y_C + X_C;
                  I0    : constant Natural := Y_C + X_L;
                  I1    : constant Natural := Y_C + X_R;
                  I2    : constant Natural := Y_Up + X_C;
                  I3    : constant Natural := Y_Dn + X_C;
                  CR    : constant I32 := I32 (Src_RGB (C_Idx));
                  CG    : constant I32 := I32 (Src_RGB (C_Idx + 1));
                  CB    : constant I32 := I32 (Src_RGB (C_Idx + 2));
                  AR    : constant I32 :=
                    (I32 (Src_RGB (I0)) + I32 (Src_RGB (I1))
                     + I32 (Src_RGB (I2)) + I32 (Src_RGB (I3)) + 2) / 4;
                  AG    : constant I32 :=
                    (I32 (Src_RGB (I0 + 1)) + I32 (Src_RGB (I1 + 1))
                     + I32 (Src_RGB (I2 + 1)) + I32 (Src_RGB (I3 + 1)) + 2) / 4;
                  AB    : constant I32 :=
                    (I32 (Src_RGB (I0 + 2)) + I32 (Src_RGB (I1 + 2))
                     + I32 (Src_RGB (I2 + 2)) + I32 (Src_RGB (I3 + 2)) + 2) / 4;
                  Max_D : constant I32 :=
                    I32'Max (Abs_I32 (CR - AR), I32'Max (Abs_I32 (CG - AG), Abs_I32 (CB - AB)));
               begin
                  if Max_D >= 1 and then Max_D <= 6 then
                     declare
                        H0   : constant U32 :=
                          U32 (X) * 374_761_393 + U32 (Y) * 668_265_263 + Frame_Seed * 2_147_483_647;
                        H1   : constant U32 := (H0 xor Shift_Right (H0, 13)) * 1_274_126_177;
                        H2   : constant U32 := H1 xor Shift_Right (H1, 16);
                        Dith : constant I32 :=
                          I32 (H2 and 1) - I32 (Shift_Right (H2, 1) and 1);
                     begin
                        Dst_RGB (C_Idx)     := Clamp_U8 (AR + Dith);
                        Dst_RGB (C_Idx + 1) := Clamp_U8 (AG + Dith);
                        Dst_RGB (C_Idx + 2) := Clamp_U8 (AB + Dith);
                     end;
                  else
                     Dst_RGB (C_Idx)     := Src_RGB (C_Idx);
                     Dst_RGB (C_Idx + 1) := Src_RGB (C_Idx + 1);
                     Dst_RGB (C_Idx + 2) := Src_RGB (C_Idx + 2);
                  end if;
               end;
            end loop;
         end;
      end loop;
   end Deband_RGB24;

   --  Stage 7: 3-frame SAD-gated temporal flicker reduction (MCTF-style)
   procedure Temporal_Filter_3_RGB24
     (Width    : PSX.Image.Image_Dim;
      Height   : PSX.Image.Image_Dim;
      Prev_RGB : Byte_Array;
      Curr_RGB : Byte_Array;
      Next_RGB : Byte_Array;
      Dst_RGB  : out Byte_Array)
   is
      Row_Stride : constant Positive := Width * 3;
      BY         : Natural := 0;
   begin
      Dst_RGB := (others => 0);

      while BY < Height loop
         pragma Loop_Invariant (BY < Height);
         pragma Loop_Variant (Increases => BY);
         declare
            Y_End : constant Natural := Natural'Min (BY + 8, Height);
            BX    : Natural := 0;
         begin
            while BX < Width loop
               pragma Loop_Invariant (BX < Width);
               pragma Loop_Variant (Increases => BX);
               declare
                  X_End    : constant Natural := Natural'Min (BX + 8, Width);
                  SAD_P    : I32 := 0;
                  SAD_N    : I32 := 0;
                  Pix_Cnt  : Natural := 0;
                  Use_Prev : Boolean;
                  Use_Next : Boolean;
               begin
                  for Y in BY .. Y_End - 1 loop
                     pragma Loop_Invariant (Pix_Cnt <= (Y - BY) * 8);
                     pragma Loop_Invariant (SAD_P in 0 .. I32 (Pix_Cnt) * 255);
                     pragma Loop_Invariant (SAD_N in 0 .. I32 (Pix_Cnt) * 255);
                     for X in BX .. X_End - 1 loop
                        pragma Loop_Invariant (Pix_Cnt <= (Y - BY) * 8 + (X - BX));
                        pragma Loop_Invariant (SAD_P in 0 .. I32 (Pix_Cnt) * 255);
                        pragma Loop_Invariant (SAD_N in 0 .. I32 (Pix_Cnt) * 255);
                        declare
                           Off : constant Natural := Y * Row_Stride + X * 3;
                           YP  : constant I32 := Luma_RGB (Prev_RGB (Off), Prev_RGB (Off + 1), Prev_RGB (Off + 2));
                           YC  : constant I32 := Luma_RGB (Curr_RGB (Off), Curr_RGB (Off + 1), Curr_RGB (Off + 2));
                           YN  : constant I32 := Luma_RGB (Next_RGB (Off), Next_RGB (Off + 1), Next_RGB (Off + 2));
                        begin
                           SAD_P   := SAD_P + Abs_I32 (YP - YC);
                           SAD_N   := SAD_N + Abs_I32 (YN - YC);
                           Pix_Cnt := Pix_Cnt + 1;
                        end;
                     end loop;
                  end loop;

                  Use_Prev := (Pix_Cnt > 0 and then SAD_P <= I32 (Pix_Cnt) * 24);
                  Use_Next := (Pix_Cnt > 0 and then SAD_N <= I32 (Pix_Cnt) * 24);

                  for Y in BY .. Y_End - 1 loop
                     for X in BX .. X_End - 1 loop
                        declare
                           Off : constant Natural := Y * Row_Stride + X * 3;
                           PR  : constant I32 := I32 (Prev_RGB (Off));
                           PG  : constant I32 := I32 (Prev_RGB (Off + 1));
                           PB  : constant I32 := I32 (Prev_RGB (Off + 2));
                           CR  : constant I32 := I32 (Curr_RGB (Off));
                           CG  : constant I32 := I32 (Curr_RGB (Off + 1));
                           CB  : constant I32 := I32 (Curr_RGB (Off + 2));
                           NR  : constant I32 := I32 (Next_RGB (Off));
                           NG  : constant I32 := I32 (Next_RGB (Off + 1));
                           NB  : constant I32 := I32 (Next_RGB (Off + 2));
                           DP  : constant I32 := I32'Max (Abs_I32 (PR - CR), I32'Max (Abs_I32 (PG - CG), Abs_I32 (PB - CB)));
                           DN  : constant I32 := I32'Max (Abs_I32 (NR - CR), I32'Max (Abs_I32 (NG - CG), Abs_I32 (NB - CB)));
                           WP  : constant I32 := (if Use_Prev and then DP < 24 then 24 - DP else 0);
                           WN  : constant I32 := (if Use_Next and then DN < 24 then 24 - DN else 0);
                           WC  : constant I32 := 32;
                           WS  : constant I32 := WC + WP + WN;
                        begin
                           pragma Assert (WP in 0 .. 24 and then WN in 0 .. 24 and then WS in 32 .. 80);
                           Dst_RGB (Off)     := Clamp_U8 (Round_Div_I32 (WP * PR + WC * CR + WN * NR, WS));
                           Dst_RGB (Off + 1) := Clamp_U8 (Round_Div_I32 (WP * PG + WC * CG + WN * NG, WS));
                           Dst_RGB (Off + 2) := Clamp_U8 (Round_Div_I32 (WP * PB + WC * CB + WN * NB, WS));
                        end;
                     end loop;
                  end loop;
                  BX := X_End;
               end;
            end loop;
            BY := Y_End;
         end;
      end loop;
   end Temporal_Filter_3_RGB24;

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
   is
      Nat_Bytes  : constant Positive := Src_W * Src_H * 3;
      Out_W      : constant PSX.Image.Image_Dim := Output_Width (Src_W, Src_H, Opts);
      Out_H      : constant PSX.Image.Image_Dim := Output_Height (Src_W, Src_H, Opts);
      Out_Bytes  : constant Positive := Out_W * Out_H * 3;
      Need_Scale : constant Boolean  := (Out_W /= Src_W) or else (Out_H /= Src_H);
      Do_CLAHE   : constant Boolean  := Opts.Contrast_CLAHE;
      Do_Sharp   : constant Boolean  := Opts.Sharpen and then Opts.Sharpen_Amt > 0;
      Do_Deband  : constant Boolean  := Opts.Deband;
      Has_Post   : constant Boolean  := Do_CLAHE or else Do_Sharp or else Do_Deband;
      Has_Work   : Boolean := False;
      In_A       : Boolean := True;
   begin
      if not Is_Spatial_Enabled (Opts) then
         Dst_RGB := (others => 0);
         for I in 0 .. Nat_Bytes - 1 loop
            pragma Loop_Invariant
              (for all K in 0 .. I - 1 => Dst_RGB (K) = Src_RGB (K));
            Dst_RGB (I) := Src_RGB (I);
         end loop;
         return;
      end if;

      --  Stages 1 & 2: Native-resolution Deblock & CDEF-style directional Dering
      if Opts.Deblock then
         for I in 0 .. Nat_Bytes - 1 loop
            Work_A (I) := Src_RGB (I);
         end loop;
         Deblock_RGB24 (Src_W, Src_H, Work_A, Q_Scale => Q_Scale);
         Has_Work := True;
         In_A     := True;
         if Opts.Dering then
            if not Need_Scale and then not Has_Post then
               Dering_RGB24 (Src_W, Src_H, Work_A, Dst_RGB, Q_Scale => Q_Scale);
               return;
            end if;
            Dering_RGB24 (Src_W, Src_H, Work_A, Work_B, Q_Scale => Q_Scale);
            for I in 0 .. Nat_Bytes - 1 loop
               Work_A (I) := Work_B (I);
            end loop;
         end if;
      elsif Opts.Dering then
         if not Need_Scale and then not Has_Post then
            Dering_RGB24 (Src_W, Src_H, Src_RGB, Dst_RGB, Q_Scale => Q_Scale);
            return;
         end if;
         Dering_RGB24 (Src_W, Src_H, Src_RGB, Work_A, Q_Scale => Q_Scale);
         Has_Work := True;
         In_A     := True;
      end if;

      --  Stage 3: Spatial scaling / 4:3 CRT aspect correction (into Dst_RGB if final, else Work_A)
      if Need_Scale then
         declare
            Use_Int : constant Boolean := not Opts.Aspect_4_3 and then Opts.Scale /= Scale_1x;
         begin
            if not Has_Post then
               if Has_Work and then Use_Int then
                  Upscale_RGB24
                    (Src_W, Src_H, Opts.Scale, Opts.Scaler, Work_A, Work_B, Dst_RGB,
                     Linear_Light => Opts.Linear_Light);
               elsif Has_Work then
                  Resample_RGB24
                    (Src_W, Src_H, Out_W, Out_H, Opts.Scaler, Work_A, Work_B, Dst_RGB,
                     Linear_Light => Opts.Linear_Light);
               elsif Use_Int then
                  Upscale_RGB24
                    (Src_W, Src_H, Opts.Scale, Opts.Scaler, Src_RGB, Work_B, Dst_RGB,
                     Linear_Light => Opts.Linear_Light);
               else
                  Resample_RGB24
                    (Src_W, Src_H, Out_W, Out_H, Opts.Scaler, Src_RGB, Work_B, Dst_RGB,
                     Linear_Light => Opts.Linear_Light);
               end if;
               return;
            end if;

            if Has_Work then
               --  Stage small native-res frame into Dst_RGB -> Resample into Work_A
               Dst_RGB := (others => 0);
               for I in 0 .. Nat_Bytes - 1 loop
                  Dst_RGB (I) := Work_A (I);
               end loop;
               if Use_Int then
                  Upscale_RGB24
                    (Src_W, Src_H, Opts.Scale, Opts.Scaler, Dst_RGB (0 .. Nat_Bytes - 1), Work_B, Work_A,
                     Linear_Light => Opts.Linear_Light);
               else
                  Resample_RGB24
                    (Src_W, Src_H, Out_W, Out_H, Opts.Scaler, Dst_RGB (0 .. Nat_Bytes - 1), Work_B, Work_A,
                     Linear_Light => Opts.Linear_Light);
               end if;
            elsif Use_Int then
               Upscale_RGB24
                 (Src_W, Src_H, Opts.Scale, Opts.Scaler, Src_RGB, Work_B, Work_A,
                  Linear_Light => Opts.Linear_Light);
               Has_Work := True;
            else
               Resample_RGB24
                 (Src_W, Src_H, Out_W, Out_H, Opts.Scaler, Src_RGB, Work_B, Work_A,
                  Linear_Light => Opts.Linear_Light);
               Has_Work := True;
            end if;
            In_A := True;
         end;
      end if;

      --  Stage 4: Hue-safe luminance-only CLAHE
      if Do_CLAHE then
         if not Do_Sharp and then not Do_Deband then
            if not Has_Work then
               CLAHE_RGB24 (Out_W, Out_H, Src_RGB, Dst_RGB);
            elsif In_A then
               CLAHE_RGB24 (Out_W, Out_H, Work_A, Dst_RGB);
            else
               CLAHE_RGB24 (Out_W, Out_H, Work_B, Dst_RGB);
            end if;
            return;
         end if;

         if not Has_Work then
            CLAHE_RGB24 (Out_W, Out_H, Src_RGB, Work_A);
            Has_Work := True;
            In_A     := True;
         elsif In_A then
            CLAHE_RGB24 (Out_W, Out_H, Work_A, Work_B);
            In_A := False;
         else
            CLAHE_RGB24 (Out_W, Out_H, Work_B, Work_A);
            In_A := True;
         end if;
      end if;

      --  Stage 5: Contrast-adaptive luma sharpening (CAS)
      if Do_Sharp then
         if not Do_Deband then
            if not Has_Work then
               Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Src_RGB, Dst_RGB);
            elsif In_A then
               Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Work_A, Dst_RGB);
            else
               Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Work_B, Dst_RGB);
            end if;
            return;
         end if;

         if not Has_Work then
            Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Src_RGB, Work_A);
            Has_Work := True;
            In_A     := True;
         elsif In_A then
            Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Work_A, Work_B);
            In_A := False;
         else
            Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Work_B, Work_A);
            In_A := True;
         end if;
      end if;

      --  Stage 6: Out-of-loop gradient de-banding
      if Do_Deband then
         if not Has_Work then
            Deband_RGB24 (Out_W, Out_H, Frame_Seed, Src_RGB, Dst_RGB);
         elsif In_A then
            Deband_RGB24 (Out_W, Out_H, Frame_Seed, Work_A, Dst_RGB);
         else
            Deband_RGB24 (Out_W, Out_H, Frame_Seed, Work_B, Dst_RGB);
         end if;
         return;
      end if;

      --  Only Deblock ran (no Dering, Scale, or Post stages): copy Work_A -> Dst_RGB
      Dst_RGB := (others => 0);
      if Has_Work then
         for I in 0 .. Out_Bytes - 1 loop
            Dst_RGB (I) := (if In_A then Work_A (I) else Work_B (I));
         end loop;
      end if;
   end Enhance_RGB24;

end PSX.Video.Enhance;
