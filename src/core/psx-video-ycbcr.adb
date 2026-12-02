package body PSX.Video.YCbCr
  with SPARK_Mode => On
is
   procedure YCbCr_To_RGB
     (Y_Val  : Spatial_Sample;
      Cb_Val : Spatial_Sample;
      Cr_Val : Spatial_Sample;
      R      : out U8;
      G      : out U8;
      B      : out U8)
   is
      Y  : constant I32 := I32 (Y_Val) + 128;
      Cb : constant I32 := I32 (Cb_Val);
      Cr : constant I32 := I32 (Cr_Val);
      --  Rec.601 fixed-point (scaled by 1024):
      --  R = Y + 1.402 * Cr           (1436 / 1024)
      --  G = Y - 0.344136 * Cb - 0.714136 * Cr (352 / 1024, 731 / 1024)
      --  B = Y + 1.772 * Cb           (1815 / 1024)
      R_Raw : constant I32 := Y + (1436 * Cr + 512) / 1024;
      G_Raw : constant I32 := Y - (352 * Cb + 731 * Cr + 512) / 1024;
      B_Raw : constant I32 := Y + (1815 * Cb + 512) / 1024;
   begin
      R := Clamp_U8 (R_Raw);
      G := Clamp_U8 (G_Raw);
      B := Clamp_U8 (B_Raw);
   end YCbCr_To_RGB;

   function Sample_Chroma_Bilinear
     (Plane : Block_Pixels;
      LX    : Natural;
      LY    : Natural) return Spatial_Sample
     with Global => null,
          Pre    => LX <= 15 and then LY <= 15
   is
      --  Map luma coordinate 0..15 to chroma 0..7 with 2x bilinear weights
      CX0 : constant Natural := (if LX = 0 then 0 else (LX - 1) / 2);
      CX1 : constant Natural := Natural'Min (CX0 + 1, 7);
      CY0 : constant Natural := (if LY = 0 then 0 else (LY - 1) / 2);
      CY1 : constant Natural := Natural'Min (CY0 + 1, 7);
      WX  : constant I32     := (if LX = 0 or else LX = 15 then 0
                                 elsif (LX mod 2) = 1 then 1 else 3);
      WY  : constant I32     := (if LY = 0 or else LY = 15 then 0
                                 elsif (LY mod 2) = 1 then 1 else 3);
      C00 : constant I32 := I32 (Plane (CY0 * 8 + CX0));
      C10 : constant I32 := I32 (Plane (CY0 * 8 + CX1));
      C01 : constant I32 := I32 (Plane (CY1 * 8 + CX0));
      C11 : constant I32 := I32 (Plane (CY1 * 8 + CX1));
      Top : constant I32 := C00 * (4 - WX) + C10 * WX;
      Bot : constant I32 := C01 * (4 - WX) + C11 * WX;
      Val : constant I32 := (Top * (4 - WY) + Bot * WY + 8) / 16;
   begin
      if Val < -128 then
         return -128;
      elsif Val > 127 then
         return 127;
      else
         return Spatial_Sample (Val);
      end if;
   end Sample_Chroma_Bilinear;

   procedure Blit_Macroblock_RGB24
     (MB           : Macroblock_Blocks;
      MB_Col       : Natural;
      MB_Row       : Natural;
      Frame_Width  : Video_Width;
      Frame_Height : Video_Height;
      Mode         : Chroma_Upsample_Mode;
      RGB_Frame    : in out Byte_Array)
   is
      Base_X : constant Natural := MB_Col * 16;
      Base_Y : constant Natural := MB_Row * 16;
      Y_Val  : Spatial_Sample;
      Cb_Val : Spatial_Sample;
      Cr_Val : Spatial_Sample;
      R, G, B : U8;
   begin
      if Base_X >= Frame_Width or else Base_Y >= Frame_Height then
         return;
      end if;

      for LY in 0 .. 15 loop
         if Base_Y + LY < Frame_Height then
            for LX in 0 .. 15 loop
               if Base_X + LX < Frame_Width then
                  --  Select luma quadrant: Y0 (TL), Y1 (TR), Y2 (BL), Y3 (BR)
                  if LY < 8 then
                     if LX < 8 then
                        Y_Val := MB.Y0 (LY * 8 + LX);
                     else
                        Y_Val := MB.Y1 (LY * 8 + (LX - 8));
                     end if;
                  else
                     if LX < 8 then
                        Y_Val := MB.Y2 ((LY - 8) * 8 + LX);
                     else
                        Y_Val := MB.Y3 ((LY - 8) * 8 + (LX - 8));
                     end if;
                  end if;

                  if Mode = Chroma_Nearest then
                     Cb_Val := MB.Cb ((LY / 2) * 8 + (LX / 2));
                     Cr_Val := MB.Cr ((LY / 2) * 8 + (LX / 2));
                  else
                     Cb_Val := Sample_Chroma_Bilinear (MB.Cb, LX, LY);
                     Cr_Val := Sample_Chroma_Bilinear (MB.Cr, LX, LY);
                  end if;

                  YCbCr_To_RGB (Y_Val, Cb_Val, Cr_Val, R, G, B);

                  declare
                     Dst : constant Natural :=
                       ((Base_Y + LY) * Frame_Width + (Base_X + LX)) * 3;
                  begin
                     RGB_Frame (Dst)     := R;
                     RGB_Frame (Dst + 1) := G;
                     RGB_Frame (Dst + 2) := B;
                  end;
               end if;
            end loop;
         end if;
      end loop;
   end Blit_Macroblock_RGB24;

end PSX.Video.YCbCr;
