package body PSX.Video.YCbCr
  with SPARK_Mode => On
is
   function Round_Div_I32 (Num : I32; Den : I32) return I32 is
     (if Num >= 0 then (Num + Den / 2) / Den
      else -((-Num + Den / 2) / Den))
     with Global => null,
          Pre    => Den > 0 and then Num > I32'First + Den and then Num < I32'Last - Den,
          Inline;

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
      R_Raw : constant I32 := Y + Round_Div_I32 (1436 * Cr, 1024);
      G_Raw : constant I32 := Y - Round_Div_I32 (352 * Cb + 731 * Cr, 1024);
      B_Raw : constant I32 := Y + Round_Div_I32 (1815 * Cb, 1024);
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
      Val : constant I32 := Round_Div_I32 (Top * (4 - WY) + Bot * WY, 16);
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
            declare
               Y_Pix : constant Natural := Base_Y + LY;
            begin
               for LX in 0 .. 15 loop
                  if Base_X + LX < Frame_Width then
                     declare
                        X_Pix : constant Natural := Base_X + LX;
                     begin
                        --  Select luma quadrant: Y0 (TL), Y1 (TR), Y2 (BL), Y3 (BR)
                        if LY < 8 and then LX < 8 then
                           Y_Val := MB.Y0 (LY * 8 + LX);
                        elsif LY < 8 then
                           Y_Val := MB.Y1 (LY * 8 + (LX - 8));
                        elsif LX < 8 then
                           Y_Val := MB.Y2 ((LY - 8) * 8 + LX);
                        else
                           Y_Val := MB.Y3 ((LY - 8) * 8 + (LX - 8));
                        end if;

                        if Mode = Chroma_Nearest then
                           Cb_Val := MB.Cb ((LY / 2) * 8 + (LX / 2));
                           Cr_Val := MB.Cr ((LY / 2) * 8 + (LX / 2));
                        else
                           Cb_Val := Sample_Chroma_Bilinear (MB.Cb, LX, LY);
                           Cr_Val := Sample_Chroma_Bilinear (MB.Cr, LX, LY);
                        end if;

                        YCbCr_To_RGB (Y_Val, Cb_Val, Cr_Val, R, G, B);

                        pragma Assert (Y_Pix * Frame_Width + X_Pix <= Frame_Width * Frame_Height - 1);
                        declare
                           Dst : constant Natural :=
                             (Y_Pix * Frame_Width + X_Pix) * 3;
                        begin
                           pragma Assert (Dst + 2 < Frame_Width * Frame_Height * 3);
                           RGB_Frame (Dst)     := R;
                           RGB_Frame (Dst + 1) := G;
                           RGB_Frame (Dst + 2) := B;
                        end;
                     end;
                  end if;
               end loop;
            end;
         end if;
      end loop;
   end Blit_Macroblock_RGB24;

   procedure Stage_Macroblock_YCbCr420
     (MB           : Macroblock_Blocks;
      MB_Col       : Natural;
      MB_Row       : Natural;
      Frame_Width  : Video_Width;
      Frame_Height : Video_Height;
      Frame_Buf    : in out Byte_Array)
   is
      Base_X : constant Natural := MB_Col * 16;
      Base_Y : constant Natural := MB_Row * 16;
      Y_Val  : Spatial_Sample;
      Cb_Val : Spatial_Sample;
      Cr_Val : Spatial_Sample;
   begin
      if Base_X >= Frame_Width or else Base_Y >= Frame_Height then
         return;
      end if;

      for LY in 0 .. 15 loop
         if Base_Y + LY < Frame_Height then
            declare
               Y_Pix : constant Natural := Base_Y + LY;
            begin
               for LX in 0 .. 15 loop
                  if Base_X + LX < Frame_Width then
                     declare
                        X_Pix : constant Natural := Base_X + LX;
                        Dst   : constant Natural := (Y_Pix * Frame_Width + X_Pix) * 3;
                     begin
                        if LY < 8 and then LX < 8 then
                           Y_Val := MB.Y0 (LY * 8 + LX);
                        elsif LY < 8 then
                           Y_Val := MB.Y1 (LY * 8 + (LX - 8));
                        elsif LX < 8 then
                           Y_Val := MB.Y2 ((LY - 8) * 8 + LX);
                        else
                           Y_Val := MB.Y3 ((LY - 8) * 8 + (LX - 8));
                        end if;

                        Cb_Val := MB.Cb ((LY / 2) * 8 + (LX / 2));
                        Cr_Val := MB.Cr ((LY / 2) * 8 + (LX / 2));

                        pragma Assert (Dst + 2 < Frame_Width * Frame_Height * 3);
                        Frame_Buf (Dst)     := U8 (I32 (Y_Val) + 128);
                        Frame_Buf (Dst + 1) := U8 (I32 (Cb_Val) + 128);
                        Frame_Buf (Dst + 2) := U8 (I32 (Cr_Val) + 128);
                     end;
                  end if;
               end loop;
            end;
         end if;
      end loop;
   end Stage_Macroblock_YCbCr420;

   procedure Convert_Staged_YCbCr_Bilinear_RGB24
     (Frame_Width  : Video_Width;
      Frame_Height : Video_Height;
      Frame_Buf    : in out Byte_Array)
   is
      Max_CW : constant Positive := Max_Video_Width / 2;
      subtype Chroma_X_Range is Natural range 0 .. Max_CW - 1;
      subtype Row_Slot       is Natural range 0 .. 1;
      type Chroma_Row_Cache  is array (Row_Slot, Chroma_X_Range) of Spatial_Sample;

      CW        : constant Positive := (Frame_Width + 1) / 2;
      CH        : constant Positive := (Frame_Height + 1) / 2;
      Row_Cb    : Chroma_Row_Cache := (others => (others => 0));
      Row_Cr    : Chroma_Row_Cache := (others => (others => 0));
      Loaded_CY : Natural;

      procedure Load_Chroma_Row (CY : Natural; Slot : Row_Slot)
        with Global => (Input    => (Frame_Buf, Frame_Width, CW),
                        Proof_In => (Frame_Height, CH),
                        In_Out   => (Row_Cb, Row_Cr)),
             Pre    => CY < CH
                       and then Frame_Buf'First = 0
                       and then Frame_Buf'Length >= Frame_Width * Frame_Height * 3
      is
         Src_Y : constant Natural := CY * 2;
      begin
         pragma Assert (Src_Y < Frame_Height);
         for CX in 0 .. CW - 1 loop
            declare
               Src_X : constant Natural := CX * 2;
               Off   : constant Natural := (Src_Y * Frame_Width + Src_X) * 3;
            begin
               pragma Assert (Src_X < Frame_Width);
               pragma Assert (Off + 2 < Frame_Width * Frame_Height * 3);
               Row_Cb (Slot, CX) := Spatial_Sample (I32 (Frame_Buf (Off + 1)) - 128);
               Row_Cr (Slot, CX) := Spatial_Sample (I32 (Frame_Buf (Off + 2)) - 128);
            end;
         end loop;
      end Load_Chroma_Row;

      function Interp_Chroma
        (Cache    : Chroma_Row_Cache;
         S0, S1   : Row_Slot;
         CX0, CX1 : Chroma_X_Range;
         WX, WY   : I32) return Spatial_Sample
        with Global => null,
             Pre    => WX in 0 .. 3 and then WY in 0 .. 3
      is
         C00 : constant I32 := I32 (Cache (S0, CX0));
         C10 : constant I32 := I32 (Cache (S0, CX1));
         C01 : constant I32 := I32 (Cache (S1, CX0));
         C11 : constant I32 := I32 (Cache (S1, CX1));
         Top : constant I32 := C00 * (4 - WX) + C10 * WX;
         Bot : constant I32 := C01 * (4 - WX) + C11 * WX;
         Val : constant I32 := Round_Div_I32 (Top * (4 - WY) + Bot * WY, 16);
      begin
         if Val < -128 then
            return -128;
         elsif Val > 127 then
            return 127;
         else
            return Spatial_Sample (Val);
         end if;
      end Interp_Chroma;
   begin
      Load_Chroma_Row (0, 0);
      Loaded_CY := 0;

      for Y in 0 .. Frame_Height - 1 loop
         pragma Loop_Invariant (Loaded_CY < CH);
         declare
            CY0 : constant Natural := (if Y = 0 then 0 else (Y - 1) / 2);
            CY1 : constant Natural := Natural'Min (CY0 + 1, CH - 1);
            WY  : constant I32     :=
              (if Y = 0 or else Y = Frame_Height - 1 then 0
               elsif (Y mod 2) = 1 then 1 else 3);
            S0  : constant Row_Slot := CY0 mod 2;
            S1  : constant Row_Slot := CY1 mod 2;
         begin
            if CY1 > Loaded_CY then
               Load_Chroma_Row (CY1, S1);
               Loaded_CY := CY1;
            end if;

            for X in 0 .. Frame_Width - 1 loop
               declare
                  CX0     : constant Chroma_X_Range := (if X = 0 then 0 else (X - 1) / 2);
                  CX1     : constant Chroma_X_Range := Natural'Min (CX0 + 1, CW - 1);
                  WX      : constant I32 :=
                    (if X = 0 or else X = Frame_Width - 1 then 0
                     elsif (X mod 2) = 1 then 1 else 3);
                  Dst     : constant Natural := (Y * Frame_Width + X) * 3;
                  Y_Val   : Spatial_Sample;
                  Cb_Val  : Spatial_Sample;
                  Cr_Val  : Spatial_Sample;
                  R, G, B : U8;
               begin
                  pragma Assert (Dst + 2 < Frame_Width * Frame_Height * 3);
                  Y_Val  := Spatial_Sample (I32 (Frame_Buf (Dst)) - 128);
                  Cb_Val := Interp_Chroma (Row_Cb, S0, S1, CX0, CX1, WX, WY);
                  Cr_Val := Interp_Chroma (Row_Cr, S0, S1, CX0, CX1, WX, WY);
                  YCbCr_To_RGB (Y_Val, Cb_Val, Cr_Val, R, G, B);
                  Frame_Buf (Dst)     := R;
                  Frame_Buf (Dst + 1) := G;
                  Frame_Buf (Dst + 2) := B;
               end;
            end loop;
         end;
      end loop;
   end Convert_Staged_YCbCr_Bilinear_RGB24;

end PSX.Video.YCbCr;
