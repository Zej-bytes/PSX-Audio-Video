package body PSX.Video.Enhance
  with SPARK_Mode => On
is
   --  Integer Rec.601 luminance approximation in 0 .. 255
   function Luma_RGB (R, G, B : U8) return I32 is
     ((77 * I32 (R) + 150 * I32 (G) + 29 * I32 (B) + 128) / 256)
     with Global => null,
          Inline;

   function Abs_I32 (V : I32) return I32 is
     (if V < 0 then -V else V)
     with Global => null,
          Pre    => V > I32'First,
          Inline;

   function Clamp_Range (V, Lo, Hi : I32) return I32 is
     (if V < Lo then Lo elsif V > Hi then Hi else V)
     with Global => null,
          Pre    => Lo <= Hi,
          Inline;

   function Clamp_Coord (Pos : Integer; Limit : Positive) return Natural is
     (if Pos < 0 then 0
      elsif Pos >= Limit then Limit - 1
      else Natural (Pos))
     with Global => null,
          Inline;

   --  Stage 1: Adaptive 8x8 MDEC deblocking filter
   procedure Deblock_RGB24
     (Width  : Video_Width;
      Height : Video_Height;
      RGB    : in out Byte_Array)
   is
      --  Thresholds tuned for PS1 MDEC 8x8 quantization boundaries:
      --  Smooth block steps up to 28 luma levels when interior slopes are flat (< 14).
      Edge_Thresh  : constant I32 := 28;
      Inner_Thresh : constant I32 := 14;
      Flat_Thresh  : constant I32 := 7;

      procedure Filter_4_Pixels (I_P1, I_P0, I_Q0, I_Q1 : Natural)
        with Global => (In_Out => RGB),
             Pre    => RGB'First = 0
                       and then I_P1 + 2 < RGB'Length
                       and then I_P0 + 2 < RGB'Length
                       and then I_Q0 + 2 < RGB'Length
                       and then I_Q1 + 2 < RGB'Length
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

         --  Stronger step allowance when the boundary looks like a clean flat step
         Max_D := (D_Edge + 1) / 2;
         Flat  := (D_P <= Flat_Thresh and then D_Q <= Flat_Thresh);

         for C in 0 .. 2 loop
            declare
               P1    : constant I32 := I32 (RGB (I_P1 + C));
               P0    : constant I32 := I32 (RGB (I_P0 + C));
               Q0    : constant I32 := I32 (RGB (I_Q0 + C));
               Q1    : constant I32 := I32 (RGB (I_Q1 + C));
               Raw_D : constant I32 := (4 * (Q0 - P0) + (P1 - Q1) + 4) / 8;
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
         for Y in 0 .. Height - 1 loop
            declare
               Row_Base : constant Natural := Y * Row_Stride;
            begin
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

   --  Stage 2: 3x3 edge-preserving range-weighted deringing filter
   procedure Dering_RGB24
     (Width   : Video_Width;
      Height  : Video_Height;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array)
   is
      function Range_Weight (Diff : I32) return I32 is
        (if Diff <= 8 then 8
         elsif Diff <= 16 then 5
         elsif Diff <= 24 then 2
         elsif Diff <= 32 then 1
         else 0)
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
                     CR    : constant U8  := Src_RGB (C_Idx);
                     CG    : constant U8  := Src_RGB (C_Idx + 1);
                     CB    : constant U8  := Src_RGB (C_Idx + 2);
                     CY    : constant I32 := Luma_RGB (CR, CG, CB);
                     Sum_R : I32 := 32 * I32 (CR); -- center spatial=4 * range=8
                     Sum_G : I32 := 32 * I32 (CG);
                     Sum_B : I32 := 32 * I32 (CB);
                     Sum_W : I32 := 32;
                  begin
                     for DY in -1 .. 1 loop
                        for DX in -1 .. 1 loop
                           if DX /= 0 or else DY /= 0 then
                              declare
                                 N_Idx : constant Natural :=
                                   Natural (Integer (Y) + DY) * Row_Stride
                                   + Natural (Integer (X) + DX) * 3;
                                 NR    : constant U8  := Src_RGB (N_Idx);
                                 NG    : constant U8  := Src_RGB (N_Idx + 1);
                                 NB    : constant U8  := Src_RGB (N_Idx + 2);
                                 NY    : constant I32 := Luma_RGB (NR, NG, NB);
                                 Spat  : constant I32 :=
                                   (if DX = 0 or else DY = 0 then 2 else 1);
                                 RW    : constant I32 := Range_Weight (Abs_I32 (NY - CY));
                                 W     : constant I32 := Spat * RW;
                              begin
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
               end if;
            end;
         end loop;
      end loop;
   end Dering_RGB24;

   --  Precomputed polyphase filter tables (scale = 1024, exact sum = 1024)
   --  For dst coordinate d = q * S + p (p in 0 .. S-1):
   --    src_pos = (d + 0.5) / S - 0.5 = q + ((p + 0.5) / S - 0.5)
   --    base    = q + Base_Off(S, p)
   --  Lanczos-3 uses 6 taps at base + k for k in -2 .. 3.
   --  Catmull-Rom uses 4 taps at base + k for k in -1 .. 2.
   type Tap6_Array is array (0 .. 5) of I32;
   type Tap4_Array is array (0 .. 3) of I32;

   type Lanczos_2x_Table is array (0 .. 1) of Tap6_Array;
   type Lanczos_3x_Table is array (0 .. 2) of Tap6_Array;
   type Lanczos_4x_Table is array (0 .. 3) of Tap6_Array;

   Lanczos_2x : constant Lanczos_2x_Table :=
     (0 => ( 8,  -70, 278, 913, -136, 31),
      1 => (31, -136, 913, 278,  -70,  8));

   Lanczos_3x : constant Lanczos_3x_Table :=
     (0 => (13,  -96,  392, 833, -150, 32),
      1 => ( 0,    0, 1024,   0,    0,  0),
      2 => (32, -150,  833, 392,  -96, 13));

   Lanczos_4x : constant Lanczos_4x_Table :=
     (0 => (16, -109, 450, 788, -152, 31),
      1 => ( 2,  -31, 124, 995,  -87, 21),
      2 => (21,  -87, 995, 124,  -31,  2),
      3 => (31, -152, 788, 450, -109, 16));

   type Catmull_2x_Table is array (0 .. 1) of Tap4_Array;
   type Catmull_3x_Table is array (0 .. 2) of Tap4_Array;
   type Catmull_4x_Table is array (0 .. 3) of Tap4_Array;

   Catmull_2x : constant Catmull_2x_Table :=
     (0 => (-24, 232, 888, -72),
      1 => (-72, 888, 232, -24));

   Catmull_3x : constant Catmull_3x_Table :=
     (0 => (-38,  341, 797, -76),
      1 => (  0, 1024,   0,   0),
      2 => (-76,  797, 341, -38));

   Catmull_4x : constant Catmull_4x_Table :=
     (0 => (-45, 399, 745, -75),
      1 => ( -7,  93, 987, -49),
      2 => (-49, 987,  93,  -7),
      3 => (-75, 745, 399, -45));

   function Phase_Base_Offset (Scale : Scale_Factor; Phase : Natural) return Integer is
     (case Scale is
        when Scale_1x => 0,
        when Scale_2x => (if Phase = 0 then -1 else 0),
        when Scale_3x => (if Phase = 0 then -1 else 0),
        when Scale_4x => (if Phase <= 1 then -1 else 0))
     with Global => null,
          Pre    => Phase < Scale_Multiplier (Scale),
          Inline;

   function Get_Lanczos_Taps (Scale : Scale_Factor; Phase : Natural) return Tap6_Array is
     (case Scale is
        when Scale_1x => (0, 0, 1024, 0, 0, 0),
        when Scale_2x => Lanczos_2x (Phase),
        when Scale_3x => Lanczos_3x (Phase),
        when Scale_4x => Lanczos_4x (Phase))
     with Global => null,
          Pre    => Phase < Scale_Multiplier (Scale),
          Inline;

   function Get_Catmull_Taps (Scale : Scale_Factor; Phase : Natural) return Tap4_Array is
     (case Scale is
        when Scale_1x => (0, 1024, 0, 0),
        when Scale_2x => Catmull_2x (Phase),
        when Scale_3x => Catmull_3x (Phase),
        when Scale_4x => Catmull_4x (Phase))
     with Global => null,
          Pre    => Phase < Scale_Multiplier (Scale),
          Inline;

   function Round_Div_1024 (V : I32) return U8 is
     (if V <= 0 then 0
      else Clamp_U8 ((V + 512) / 1024))
     with Global => null,
          Inline;

   --  Stage 3: Separable polyphase spatial upscaling
   procedure Upscale_RGB24
     (Src_W    : Video_Width;
      Src_H    : Video_Height;
      Scale    : Scale_Factor;
      Kernel   : Scaler_Kernel;
      Src_RGB  : Byte_Array;
      Temp_RGB : in out Byte_Array;
      Dst_RGB  : out Byte_Array)
   is
      Mult      : constant Positive := Scale_Multiplier (Scale);
      Dst_W     : constant Positive := Src_W * Mult;
      Dst_H     : constant Positive := Src_H * Mult;
      Src_Row_B : constant Natural  := Src_W * 3;
      Dst_Row_B : constant Natural  := Dst_W * 3;
   begin
      Dst_RGB := (others => 0);

      if Scale = Scale_1x then
         for I in 0 .. Src_W * Src_H * 3 - 1 loop
            Dst_RGB (I) := Src_RGB (I);
         end loop;
         return;
      end if;

      --  Pass 1: Horizontal scaling (Src_W x Src_H -> Dst_W x Src_H into Temp_RGB)
      for Y in 0 .. Src_H - 1 loop
         declare
            Src_Y_Off : constant Natural := Y * Src_Row_B;
            Tmp_Y_Off : constant Natural := Y * Dst_Row_B;
         begin
            for DX in 0 .. Dst_W - 1 loop
               declare
                  Q     : constant Integer := Integer (DX / Mult);
                  Phase : constant Natural := DX mod Mult;
                  Base  : constant Integer := Q + Phase_Base_Offset (Scale, Phase);
                  Out_I : constant Natural := Tmp_Y_Off + DX * 3;
                  Sum_R : I32 := 0;
                  Sum_G : I32 := 0;
                  Sum_B : I32 := 0;
               begin
                  if Kernel = Kernel_Lanczos3 then
                     declare
                        Taps : constant Tap6_Array := Get_Lanczos_Taps (Scale, Phase);
                     begin
                        for T in 0 .. 5 loop
                           declare
                              SX   : constant Natural := Clamp_Coord (Base + T - 2, Src_W);
                              S_I  : constant Natural := Src_Y_Off + SX * 3;
                              W    : constant I32     := Taps (T);
                           begin
                              Sum_R := Sum_R + W * I32 (Src_RGB (S_I));
                              Sum_G := Sum_G + W * I32 (Src_RGB (S_I + 1));
                              Sum_B := Sum_B + W * I32 (Src_RGB (S_I + 2));
                           end;
                        end loop;
                     end;
                  else
                     declare
                        Taps : constant Tap4_Array := Get_Catmull_Taps (Scale, Phase);
                     begin
                        for T in 0 .. 3 loop
                           declare
                              SX   : constant Natural := Clamp_Coord (Base + T - 1, Src_W);
                              S_I  : constant Natural := Src_Y_Off + SX * 3;
                              W    : constant I32     := Taps (T);
                           begin
                              Sum_R := Sum_R + W * I32 (Src_RGB (S_I));
                              Sum_G := Sum_G + W * I32 (Src_RGB (S_I + 1));
                              Sum_B := Sum_B + W * I32 (Src_RGB (S_I + 2));
                           end;
                        end loop;
                     end;
                  end if;

                  Temp_RGB (Out_I)     := Round_Div_1024 (Sum_R);
                  Temp_RGB (Out_I + 1) := Round_Div_1024 (Sum_G);
                  Temp_RGB (Out_I + 2) := Round_Div_1024 (Sum_B);
               end;
            end loop;
         end;
      end loop;

      --  Pass 2: Vertical scaling (Dst_W x Src_H -> Dst_W x Dst_H into Dst_RGB)
      for DY in 0 .. Dst_H - 1 loop
         declare
            Q     : constant Integer := Integer (DY / Mult);
            Phase : constant Natural := DY mod Mult;
            Base  : constant Integer := Q + Phase_Base_Offset (Scale, Phase);
            Dst_Y_Off : constant Natural := DY * Dst_Row_B;
         begin
            if Kernel = Kernel_Lanczos3 then
               declare
                  Taps : constant Tap6_Array := Get_Lanczos_Taps (Scale, Phase);
                  SY0  : constant Natural := Clamp_Coord (Base - 2, Src_H) * Dst_Row_B;
                  SY1  : constant Natural := Clamp_Coord (Base - 1, Src_H) * Dst_Row_B;
                  SY2  : constant Natural := Clamp_Coord (Base,     Src_H) * Dst_Row_B;
                  SY3  : constant Natural := Clamp_Coord (Base + 1, Src_H) * Dst_Row_B;
                  SY4  : constant Natural := Clamp_Coord (Base + 2, Src_H) * Dst_Row_B;
                  SY5  : constant Natural := Clamp_Coord (Base + 3, Src_H) * Dst_Row_B;
               begin
                  for X_Byte in 0 .. Dst_Row_B - 1 loop
                     declare
                        Sum : constant I32 :=
                          Taps (0) * I32 (Temp_RGB (SY0 + X_Byte))
                          + Taps (1) * I32 (Temp_RGB (SY1 + X_Byte))
                          + Taps (2) * I32 (Temp_RGB (SY2 + X_Byte))
                          + Taps (3) * I32 (Temp_RGB (SY3 + X_Byte))
                          + Taps (4) * I32 (Temp_RGB (SY4 + X_Byte))
                          + Taps (5) * I32 (Temp_RGB (SY5 + X_Byte));
                     begin
                        Dst_RGB (Dst_Y_Off + X_Byte) := Round_Div_1024 (Sum);
                     end;
                  end loop;
               end;
            else
               declare
                  Taps : constant Tap4_Array := Get_Catmull_Taps (Scale, Phase);
                  SY0  : constant Natural := Clamp_Coord (Base - 1, Src_H) * Dst_Row_B;
                  SY1  : constant Natural := Clamp_Coord (Base,     Src_H) * Dst_Row_B;
                  SY2  : constant Natural := Clamp_Coord (Base + 1, Src_H) * Dst_Row_B;
                  SY3  : constant Natural := Clamp_Coord (Base + 2, Src_H) * Dst_Row_B;
               begin
                  for X_Byte in 0 .. Dst_Row_B - 1 loop
                     declare
                        Sum : constant I32 :=
                          Taps (0) * I32 (Temp_RGB (SY0 + X_Byte))
                          + Taps (1) * I32 (Temp_RGB (SY1 + X_Byte))
                          + Taps (2) * I32 (Temp_RGB (SY2 + X_Byte))
                          + Taps (3) * I32 (Temp_RGB (SY3 + X_Byte));
                     begin
                        Dst_RGB (Dst_Y_Off + X_Byte) := Round_Div_1024 (Sum);
                     end;
                  end loop;
               end;
            end if;
         end;
      end loop;
   end Upscale_RGB24;

   --  Stage 4: Contrast-adaptive luma sharpening (CAS-style)
   procedure Sharpen_CAS_RGB24
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      Amount  : Sharpen_Amount;
      Src_RGB : Byte_Array;
      Dst_RGB : out Byte_Array)
   is
      Row_Stride : constant Natural := Width * 3;
      Total_B    : constant Natural := Width * Height * 3;
      --  Peak negative lobe weight at Amount = 100 is -0.18 (approx -46 / 256 per cardinal tap)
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

                     Min_Y : constant I32 := I32'Min (YC, I32'Min (I32'Min (YN, YS), I32'Min (YW, YE)));
                     Max_Y : constant I32 := I32'Max (YC, I32'Max (I32'Max (YN, YS), I32'Max (YW, YE)));
                     Range_Y : constant I32 := Max_Y - Min_Y;
                     Headroom : constant I32 := I32'Min (Min_Y, 255 - Max_Y);
                     Denom    : constant I32 := I32'Max (1, Max_Y);
                     --  Adaptive weight in 0 .. Peak_Scale (scaled by 256):
                     --  Zero in flat areas (Range_Y <= 2) so noise is never amplified;
                     --  automatically attenuated near 0 or 255 to avoid clipping halos.
                     Amp_256  : constant I32 :=
                       (if Range_Y <= 2 or else Headroom <= 0 then 0
                        else I32'Min (256, (Headroom * 256) / Denom));
                     W_Neg    : constant I32 := (Amp_256 * Peak_Scale) / 256;
                     --  High-pass luma delta: 4*YC - (YN + YS + YW + YE)
                     HP_Luma  : constant I32 := 4 * YC - (YN + YS + YW + YE);
                     --  Normalized sharpen delta = (W_Neg * HP_Luma) / (256 - 4 * W_Neg)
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

   procedure Enhance_RGB24
     (Src_W   : Video_Width;
      Src_H   : Video_Height;
      Opts    : Video_Enhance_Options;
      Src_RGB : Byte_Array;
      Work_A  : in out Byte_Array;
      Work_B  : in out Byte_Array;
      Dst_RGB : out Byte_Array)
   is
      Nat_Bytes : constant Natural := Src_W * Src_H * 3;
      Out_W     : constant PSX.Image.Image_Dim := Output_Width (Src_W, Opts.Scale);
      Out_H     : constant PSX.Image.Image_Dim := Output_Height (Src_H, Opts.Scale);
      Out_Bytes : constant Natural := Out_W * Out_H * 3;
      Do_Sharp  : constant Boolean := Opts.Sharpen and then Opts.Sharpen_Amt > 0;
   begin
      Dst_RGB := (others => 0);

      if not Is_Enabled (Opts) then
         for I in 0 .. Nat_Bytes - 1 loop
            Dst_RGB (I) := Src_RGB (I);
         end loop;
         return;
      end if;

      --  Copy native source into Work_A
      for I in 0 .. Nat_Bytes - 1 loop
         Work_A (I) := Src_RGB (I);
      end loop;

      --  Stage 1: Deblock at native 8x8 MDEC grid (in-place on Work_A)
      if Opts.Deblock then
         Deblock_RGB24 (Src_W, Src_H, Work_A);
      end if;

      --  Stage 2: Dering at native resolution (Work_A -> Work_B -> copy back to Work_A)
      if Opts.Dering then
         Dering_RGB24 (Src_W, Src_H, Work_A, Work_B);
         for I in 0 .. Nat_Bytes - 1 loop
            Work_A (I) := Work_B (I);
         end loop;
      end if;

      --  Stage 3 & 4: Upscale and/or CAS Sharpen into Dst_RGB
      if Opts.Scale /= Scale_1x then
         if Do_Sharp then
            --  Upscale Work_A -> Dst_RGB (using Work_B as temp), copy to Work_A, sharpen -> Dst_RGB
            Upscale_RGB24 (Src_W, Src_H, Opts.Scale, Opts.Scaler, Work_A, Work_B, Dst_RGB);
            for I in 0 .. Out_Bytes - 1 loop
               Work_A (I) := Dst_RGB (I);
            end loop;
            Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Work_A, Dst_RGB);
         else
            Upscale_RGB24 (Src_W, Src_H, Opts.Scale, Opts.Scaler, Work_A, Work_B, Dst_RGB);
         end if;
      elsif Do_Sharp then
         Sharpen_CAS_RGB24 (Src_W, Src_H, Opts.Sharpen_Amt, Work_A, Dst_RGB);
      else
         for I in 0 .. Nat_Bytes - 1 loop
            Dst_RGB (I) := Work_A (I);
         end loop;
      end if;
   end Enhance_RGB24;

end PSX.Video.Enhance;
