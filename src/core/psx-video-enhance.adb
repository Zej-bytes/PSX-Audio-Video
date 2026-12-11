with PSX.Video.Color_LUT;

package body PSX.Video.Enhance
  with SPARK_Mode => On
is
   --  Integer Rec.601 luminance approximation in 0 .. 255
   function Luma_RGB (R, G, B : U8) return I32 is
     ((77 * I32 (R) + 150 * I32 (G) + 29 * I32 (B) + 128) / 256)
     with Global => null,
          Post   => Luma_RGB'Result in 0 .. 255,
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

   subtype Filter_Coord is Integer range -32 .. 16_384;

   function Clamp_Coord (Pos : Filter_Coord; Limit : Positive) return Natural is
     (if Pos < 0 then 0
      elsif Pos >= Limit then Limit - 1
      else Natural (Pos))
     with Global => null,
          Post   => Clamp_Coord'Result < Limit,
          Inline;

   function Round_Div_I32 (Num : I32; Den : I32) return I32 is
     (if Num >= 0 then (Num + Den / 2) / Den
      else -(((-Num) + Den / 2) / Den))
     with Global => null,
          Pre    => Den > 0 and then Num > I32'First + Den and then Num < I32'Last - Den,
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

         --  Stronger step allowance when the boundary looks like a clean flat step
         Max_D := (D_Edge + 1) / 2;
         Flat  := (D_P <= Flat_Thresh and then D_Q <= Flat_Thresh);

         for C in 0 .. 2 loop
            declare
               P1    : constant I32 := I32 (RGB (I_P1 + C));
               P0    : constant I32 := I32 (RGB (I_P0 + C));
               Q0    : constant I32 := I32 (RGB (I_Q0 + C));
               Q1    : constant I32 := I32 (RGB (I_Q1 + C));
               Raw_D : constant I32 := Round_Div_I32 (4 * (Q0 - P0) + (P1 - Q1), 8);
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
                        pragma Loop_Invariant (Sum_W in 32 .. 32 + I32 (DY + 1) * 48);
                        pragma Loop_Invariant (Sum_R in 0 .. (32 + I32 (DY + 1) * 48) * 255);
                        pragma Loop_Invariant (Sum_G in 0 .. (32 + I32 (DY + 1) * 48) * 255);
                        pragma Loop_Invariant (Sum_B in 0 .. (32 + I32 (DY + 1) * 48) * 255);
                        for DX in -1 .. 1 loop
                           pragma Loop_Invariant
                             (Sum_W in 32 .. 32 + I32 (DY + 1) * 48 + I32 (DX + 1) * 16);
                           pragma Loop_Invariant
                             (Sum_R in 0 .. (32 + I32 (DY + 1) * 48 + I32 (DX + 1) * 16) * 255);
                           pragma Loop_Invariant
                             (Sum_G in 0 .. (32 + I32 (DY + 1) * 48 + I32 (DX + 1) * 16) * 255);
                           pragma Loop_Invariant
                             (Sum_B in 0 .. (32 + I32 (DY + 1) * 48 + I32 (DX + 1) * 16) * 255);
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
                                   (if DX = 0 or else DY = 0 then 2 else 1);
                                 RW    : constant I32 := Range_Weight (Abs_I32 (NY - CY));
                                 W     : constant I32 := Spat * RW;
                              begin
                                 pragma Assert (W in 0 .. 16);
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
   subtype Tap_Coeff is I32 range -256 .. 1024;
   type Tap6_Array is array (0 .. 5) of Tap_Coeff;
   type Tap4_Array is array (0 .. 3) of Tap_Coeff;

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

   subtype Temp_I16 is I32 range -32_768 .. 32_767;

   function Clamp_Temp_I16 (V : I32) return Temp_I16 is
     (if V < -32_768 then -32_768
      elsif V > 32_767 then 32_767
      else V)
     with Global => null,
          Inline;

   procedure Store_Temp_I16
     (Buf  : in out Byte_Array;
      Idx  : Natural;
      Val  : Temp_I16)
     with Global => null,
          Pre    => Buf'First = 0 and then Buf'Length >= 2 and then Idx <= Buf'Length - 2,
          Inline
   is
      Biased : constant U32 := U32 (Val + 32_768);
   begin
      Buf (Idx)     := U8 (Biased and 16#FF#);
      Buf (Idx + 1) := U8 (Shift_Right (Biased, 8) and 16#FF#);
   end Store_Temp_I16;

   function Load_Temp_I16
     (Buf : Byte_Array;
      Idx : Natural) return Temp_I16
     with Global => null,
          Pre    => Buf'First = 0 and then Buf'Length >= 2 and then Idx <= Buf'Length - 2,
          Inline
   is
   begin
      return I32 (Buf (Idx)) + I32 (Buf (Idx + 1)) * 256 - 32_768;
   end Load_Temp_I16;

   subtype Tap_Prod is I32 range -33_554_432 .. 33_554_432;

   function Mul_Tap (W : Tap_Coeff; V : Temp_I16) return Tap_Prod
     with Global => null,
          Inline
   is
   begin
      return W * V;
   end Mul_Tap;

   function Dot6_Temp
     (Taps : Tap6_Array;
      V0, V1, V2, V3, V4, V5 : Temp_I16) return I32
     with Global => null,
          Post   => Dot6_Temp'Result in -201_326_592 .. 201_326_592,
          Inline
   is
      P0 : constant Tap_Prod := Mul_Tap (Taps (0), V0);
      P1 : constant Tap_Prod := Mul_Tap (Taps (1), V1);
      P2 : constant Tap_Prod := Mul_Tap (Taps (2), V2);
      P3 : constant Tap_Prod := Mul_Tap (Taps (3), V3);
      P4 : constant Tap_Prod := Mul_Tap (Taps (4), V4);
      P5 : constant Tap_Prod := Mul_Tap (Taps (5), V5);
   begin
      return (P0 + P1) + (P2 + P3) + (P4 + P5);
   end Dot6_Temp;

   function Dot4_Temp
     (Taps : Tap4_Array;
      V0, V1, V2, V3 : Temp_I16) return I32
     with Global => null,
          Post   => Dot4_Temp'Result in -134_217_728 .. 134_217_728,
          Inline
   is
      P0 : constant Tap_Prod := Mul_Tap (Taps (0), V0);
      P1 : constant Tap_Prod := Mul_Tap (Taps (1), V1);
      P2 : constant Tap_Prod := Mul_Tap (Taps (2), V2);
      P3 : constant Tap_Prod := Mul_Tap (Taps (3), V3);
   begin
      return (P0 + P1) + (P2 + P3);
   end Dot4_Temp;

   function Row_Byte_Off
     (Pos    : Filter_Coord;
      Limit  : Video_Height;
      Stride : Natural) return Natural
     with Global => null,
          Pre    => Stride <= PSX.Image.Max_Image_Dim * 6,
          Post   => Row_Byte_Off'Result <= (Limit - 1) * Stride,
          Inline
   is
      Y : constant Natural := Clamp_Coord (Pos, Limit);
   begin
      return Y * Stride;
   end Row_Byte_Off;

   function Clamp_Linear_12 (V : I32) return PSX.Video.Color_LUT.Linear_12 is
     (if V <= 0 then 0
      elsif V >= 4095 then 4095
      else V)
     with Global => null,
          Inline;

   --  Pass 1 helper: Horizontal scaling (Src_W x Src_H -> Dst_W x Src_H signed I16 into Temp_RGB)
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
      Dst_W     : constant Positive := Src_W * Mult;
      Src_Row_B : constant Natural  := Src_W * 3;
      Tmp_Row_B : constant Natural  := Dst_W * 6;
      H_Div     : constant I32      := (if Linear_Light then 256 else 16);

      function Sample_In (V : U8) return I32 is
        (if Linear_Light then PSX.Video.Color_LUT.To_Linear_12 (V)
         else I32 (V))
        with Global => (Input => Linear_Light),
             Post   => Sample_In'Result in 0 .. 4095,
             Inline;
   begin
      pragma Assert (Dst_W = Output_Width (Src_W, Scale));
      pragma Assert (Temp_RGB'Length >= Src_H * Tmp_Row_B);

      for Y in 0 .. Src_H - 1 loop
         declare
            Src_Y_Off : constant Natural := Y * Src_Row_B;
            Tmp_Y_Off : constant Natural := Y * Tmp_Row_B;
         begin
            for DX in 0 .. Dst_W - 1 loop
               declare
                  Q     : constant Filter_Coord := Filter_Coord (DX / Mult);
                  Phase : constant Natural      := DX mod Mult;
                  Base  : constant Filter_Coord := Q + Phase_Base_Offset (Scale, Phase);
                  Out_I : constant Natural      := Tmp_Y_Off + DX * 6;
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
                              SX  : constant Natural := Clamp_Coord (Base + T - 2, Src_W);
                              S_I : constant Natural := Src_Y_Off + SX * 3;
                              W   : constant I32     := Taps (T);
                           begin
                              Sum_R := Sum_R + W * Sample_In (Src_RGB (S_I));
                              Sum_G := Sum_G + W * Sample_In (Src_RGB (S_I + 1));
                              Sum_B := Sum_B + W * Sample_In (Src_RGB (S_I + 2));
                           end;
                           pragma Loop_Invariant
                             (Sum_R in -(I32 (T + 1) * 1_048_576) .. I32 (T + 1) * 4_194_304);
                           pragma Loop_Invariant
                             (Sum_G in -(I32 (T + 1) * 1_048_576) .. I32 (T + 1) * 4_194_304);
                           pragma Loop_Invariant
                             (Sum_B in -(I32 (T + 1) * 1_048_576) .. I32 (T + 1) * 4_194_304);
                        end loop;
                     end;
                  else
                     declare
                        Taps : constant Tap4_Array := Get_Catmull_Taps (Scale, Phase);
                     begin
                        for T in 0 .. 3 loop
                           declare
                              SX  : constant Natural := Clamp_Coord (Base + T - 1, Src_W);
                              S_I : constant Natural := Src_Y_Off + SX * 3;
                              W   : constant I32     := Taps (T);
                           begin
                              Sum_R := Sum_R + W * Sample_In (Src_RGB (S_I));
                              Sum_G := Sum_G + W * Sample_In (Src_RGB (S_I + 1));
                              Sum_B := Sum_B + W * Sample_In (Src_RGB (S_I + 2));
                           end;
                           pragma Loop_Invariant
                             (Sum_R in -(I32 (T + 1) * 1_048_576) .. I32 (T + 1) * 4_194_304);
                           pragma Loop_Invariant
                             (Sum_G in -(I32 (T + 1) * 1_048_576) .. I32 (T + 1) * 4_194_304);
                           pragma Loop_Invariant
                             (Sum_B in -(I32 (T + 1) * 1_048_576) .. I32 (T + 1) * 4_194_304);
                        end loop;
                     end;
                  end if;

                  Store_Temp_I16 (Temp_RGB, Out_I,     Clamp_Temp_I16 (Round_Div_I32 (Sum_R, H_Div)));
                  Store_Temp_I16 (Temp_RGB, Out_I + 2, Clamp_Temp_I16 (Round_Div_I32 (Sum_G, H_Div)));
                  Store_Temp_I16 (Temp_RGB, Out_I + 4, Clamp_Temp_I16 (Round_Div_I32 (Sum_B, H_Div)));
               end;
            end loop;
         end;
      end loop;
   end Upscale_Horizontal;

   --  Pass 2 helper: Vertical scaling (Dst_W x Src_H signed I16 -> Dst_W x Dst_H U8 into Dst_RGB)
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
                    and then Dst_RGB'Length >= Output_Width (Src_W, Scale) * Output_Height (Src_H, Scale) * 3
   is
      Mult      : constant Positive := Scale_Multiplier (Scale);
      Dst_W     : constant Positive := Src_W * Mult;
      Dst_H     : constant Positive := Src_H * Mult;
      Dst_Row_B : constant Natural  := Dst_W * 3;
      Tmp_Row_B : constant Natural  := Dst_Row_B * 2;
      V_Div     : constant I32      := (if Linear_Light then 4096 else 65_536);

      function Sample_Out (V : I32) return U8 is
        (if Linear_Light then PSX.Video.Color_LUT.From_Linear_12 (Clamp_Linear_12 (V))
         else Clamp_U8 (V))
        with Global => (Input => Linear_Light),
             Inline;
   begin
      Dst_RGB := (others => 0);

      pragma Assert (Dst_W = Output_Width (Src_W, Scale));
      pragma Assert (Dst_H = Output_Height (Src_H, Scale));
      pragma Assert (Temp_RGB'Length >= Src_H * Tmp_Row_B);
      pragma Assert (Dst_RGB'Length >= Dst_H * Dst_Row_B);

      for DY in 0 .. Dst_H - 1 loop
         declare
            Q         : constant Filter_Coord := Filter_Coord (DY / Mult);
            Phase     : constant Natural      := DY mod Mult;
            Base      : constant Filter_Coord := Q + Phase_Base_Offset (Scale, Phase);
            Dst_Y_Off : constant Natural      := DY * Dst_Row_B;
         begin
            pragma Assert (Dst_Y_Off <= Dst_H * Dst_Row_B - Dst_Row_B);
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

   --  Stage 3: Separable polyphase spatial upscaling with signed 16-bit H->V intermediate
   --  precision (eliminates negative-lobe clamping and double 8-bit quantization) and
   --  optional 12-bit linear-light sRGB filtering.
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
      Do_Sharp  : constant Boolean := Opts.Sharpen and then Opts.Sharpen_Amt > 0;
   begin
      if not Is_Enabled (Opts) then
         Dst_RGB := (others => 0);
         for I in 0 .. Nat_Bytes - 1 loop
            Dst_RGB (I) := Src_RGB (I);
         end loop;
         return;
      end if;

      --  Stage 1 & 2: Deblock / Dering at native resolution, skipping redundant full-frame copies
      if Opts.Deblock then
         for I in 0 .. Nat_Bytes - 1 loop
            Work_A (I) := Src_RGB (I);
         end loop;
         Deblock_RGB24 (Src_W, Src_H, Work_A);
         if Opts.Dering then
            if Opts.Scale = Scale_1x and then not Do_Sharp then
               Dering_RGB24 (Src_W, Src_H, Work_A, Dst_RGB);
               return;
            end if;
            Dering_RGB24 (Src_W, Src_H, Work_A, Work_B);
            for I in 0 .. Nat_Bytes - 1 loop
               Work_A (I) := Work_B (I);
            end loop;
         end if;
      elsif Opts.Dering then
         if Opts.Scale = Scale_1x and then not Do_Sharp then
            Dering_RGB24 (Src_W, Src_H, Src_RGB, Dst_RGB);
            return;
         end if;
         Dering_RGB24 (Src_W, Src_H, Src_RGB, Work_A);
      elsif Opts.Scale /= Scale_1x then
         if Do_Sharp then
            Upscale_RGB24
              (Src_W, Src_H, Opts.Scale, Opts.Scaler, Src_RGB, Work_B, Work_A,
               Linear_Light => Opts.Linear_Light);
            Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Work_A, Dst_RGB);
         else
            Upscale_RGB24
              (Src_W, Src_H, Opts.Scale, Opts.Scaler, Src_RGB, Work_B, Dst_RGB,
               Linear_Light => Opts.Linear_Light);
         end if;
         return;
      elsif Do_Sharp then
         Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Src_RGB, Dst_RGB);
         return;
      else
         Dst_RGB := (others => 0);
         return;
      end if;

      --  Stage 3 & 4: Upscale and/or CAS Sharpen (from Work_A) into Dst_RGB.
      --  When both Upscale and Sharpen are active, stage the small native-res frame
      --  (Nat_Bytes) into Dst_RGB -> upscale into Work_A -> sharpen into Dst_RGB,
      --  avoiding a full upscaled-size (4x..16x larger) frame copy.
      if Opts.Scale /= Scale_1x then
         if Do_Sharp then
            Dst_RGB := (others => 0);
            for I in 0 .. Nat_Bytes - 1 loop
               Dst_RGB (I) := Work_A (I);
            end loop;
            Upscale_RGB24
              (Src_W, Src_H, Opts.Scale, Opts.Scaler, Dst_RGB (0 .. Nat_Bytes - 1), Work_B, Work_A,
               Linear_Light => Opts.Linear_Light);
            Sharpen_CAS_RGB24 (Out_W, Out_H, Opts.Sharpen_Amt, Work_A, Dst_RGB);
         else
            Upscale_RGB24
              (Src_W, Src_H, Opts.Scale, Opts.Scaler, Work_A, Work_B, Dst_RGB,
               Linear_Light => Opts.Linear_Light);
         end if;
      elsif Do_Sharp then
         Sharpen_CAS_RGB24 (Src_W, Src_H, Opts.Sharpen_Amt, Work_A, Dst_RGB);
      else
         Dst_RGB := (others => 0);
         for I in 0 .. Nat_Bytes - 1 loop
            Dst_RGB (I) := Work_A (I);
         end loop;
      end if;
   end Enhance_RGB24;

end PSX.Video.Enhance;
