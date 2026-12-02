with AUnit.Assertions; use AUnit.Assertions;
with AUnit.Test_Caller;
with Interfaces; use Interfaces;
with PSX; use PSX;
with PSX.Endian;
with PSX.Image; use PSX.Image;
with PSX.Image.TIM;
with PSX.Output.BMP;
with PSX.Output.PNG;

package body Test_Phase2 is

   package Caller is new AUnit.Test_Caller (Fixture);

   function Make_PSX_Color (R5, G5, B5 : U8; STP : Boolean := False) return U16 is
      V : U16 := U16 (R5 and 16#1F#)
                 or Shift_Left (U16 (G5 and 16#1F#), 5)
                 or Shift_Left (U16 (B5 and 16#1F#), 10);
   begin
      if STP then
         V := V or 16#8000#;
      end if;
      return V;
   end Make_PSX_Color;

   procedure Test_TIM_4BPP_MultiCLUT (T : in out Fixture) is
      pragma Unreferenced (T);
      --  4x2 4bpp TIM with 2 CLUT palettes (each 16 colors = 32 bytes; 2 rows = 64 bytes)
      --  Header: 8B | CLUT block: 12 + 64 = 76B | Img block: 12 + (1 halfword * 2 rows * 2) = 16B
      --  Total = 100 bytes
      TIM  : Byte_Array (0 .. 99) := (others => 0);
      Info : PSX.Image.TIM.TIM_Info;
      Pix  : Byte_Array (0 .. 4 * 2 * 4 - 1);
      St   : Status_Code;
   begin
      PSX.Endian.Write_U32_LE (TIM, 0, PSX.Image.TIM.TIM_Magic);
      PSX.Endian.Write_U32_LE (TIM, 4, 16#08#); -- 4bpp (0) + Has_CLUT (8)

      --  CLUT block at offset 8
      PSX.Endian.Write_U32_LE (TIM, 8, 76);
      PSX.Endian.Write_U16_LE (TIM, 16, 16); -- width=16 colors
      PSX.Endian.Write_U16_LE (TIM, 18, 2);  -- height=2 palettes
      --  Palette 0: index 0 = black (STP=0), index 1 = pure red (31,0,0)
      PSX.Endian.Write_U16_LE (TIM, 20 + 0, Make_PSX_Color (0, 0, 0, False));
      PSX.Endian.Write_U16_LE (TIM, 20 + 2, Make_PSX_Color (31, 0, 0, False));
      --  Palette 1 (at +32): index 0 = pure green (0,31,0), index 1 = pure blue (0,0,31,STP=1)
      PSX.Endian.Write_U16_LE (TIM, 20 + 32 + 0, Make_PSX_Color (0, 31, 0, False));
      PSX.Endian.Write_U16_LE (TIM, 20 + 32 + 2, Make_PSX_Color (0, 0, 31, True));

      --  Image block at offset 84: 4px wide (1 halfword), 2px high -> 4 bytes data
      PSX.Endian.Write_U32_LE (TIM, 84, 16);
      PSX.Endian.Write_U16_LE (TIM, 92, 1); -- 1 halfword = 4 pixels at 4bpp
      PSX.Endian.Write_U16_LE (TIM, 94, 2); -- height 2
      --  Row 0: byte0 = 0x10 (px0=0, px1=1), byte1 = 0x01 (px2=1, px3=0)
      TIM (96) := 16#10#;
      TIM (97) := 16#01#;
      TIM (98) := 16#11#;
      TIM (99) := 16#00#;

      PSX.Image.TIM.Parse_Header (TIM, 0, Info, St);
      Assert (St = Ok, "TIM 4bpp parse failed");
      Assert (Info.Width = 4 and then Info.Height = 2, "TIM 4bpp dims mismatch");
      Assert (PSX.Image.TIM.Palette_Count (Info) = 2, "Expected 2 palettes");
      Assert (Info.Total_Size = 100, "Total size mismatch");

      --  Decode palette 0 with PSX transparency
      PSX.Image.TIM.Decode_RGBA (TIM, Info, 0, Alpha_PSX_Transparency, Pix, St);
      Assert (St = Ok, "Decode palette 0 failed");
      Assert (Pix (0) = 0 and then Pix (3) = 0, "Px(0,0) black STP=0 should be transparent");
      Assert (Pix (4) = 255 and then Pix (5) = 0 and then Pix (7) = 255, "Px(1,0) should be red");

      --  Decode palette 1
      PSX.Image.TIM.Decode_RGBA (TIM, Info, 1, Alpha_PSX_Transparency, Pix, St);
      Assert (St = Ok, "Decode palette 1 failed");
      Assert (Pix (1) = 255 and then Pix (3) = 255, "Pal1 Px(0,0) should be opaque green");
      Assert (Pix (6) = 255 and then Pix (7) = 128, "Pal1 Px(1,0) should be semi-transparent blue");
   end Test_TIM_4BPP_MultiCLUT;

   procedure Test_TIM_8BPP (T : in out Fixture) is
      pragma Unreferenced (T);
      --  2x2 8bpp TIM with 1 CLUT (256 colors = 512B).
      --  Header 8 + CLUT (12+512=524) + Img (12+4=16) = 548B
      TIM  : Byte_Array (0 .. 547) := (others => 0);
      Info : PSX.Image.TIM.TIM_Info;
      Pix  : Byte_Array (0 .. 2 * 2 * 4 - 1);
      St   : Status_Code;
   begin
      PSX.Endian.Write_U32_LE (TIM, 0, PSX.Image.TIM.TIM_Magic);
      PSX.Endian.Write_U32_LE (TIM, 4, 16#09#); -- 8bpp (1) + Has_CLUT (8)
      PSX.Endian.Write_U32_LE (TIM, 8, 524);
      PSX.Endian.Write_U16_LE (TIM, 16, 256);
      PSX.Endian.Write_U16_LE (TIM, 18, 1);
      PSX.Endian.Write_U16_LE (TIM, 20 + 200 * 2, Make_PSX_Color (31, 31, 0, False));

      PSX.Endian.Write_U32_LE (TIM, 532, 16);
      PSX.Endian.Write_U16_LE (TIM, 540, 1); -- 1 halfword = 2px at 8bpp
      PSX.Endian.Write_U16_LE (TIM, 542, 2);
      TIM (544) := 200;

      PSX.Image.TIM.Parse_Header (TIM, 0, Info, St);
      Assert (St = Ok and then Info.Width = 2 and then Info.Height = 2, "8bpp header failed");
      PSX.Image.TIM.Decode_RGBA (TIM, Info, 0, Alpha_Opaque, Pix, St);
      Assert (St = Ok, "8bpp decode failed");
      Assert (Pix (0) = 255 and then Pix (1) = 255 and then Pix (2) = 0, "8bpp yellow mismatch");
   end Test_TIM_8BPP;

   procedure Test_TIM_15BPP_And_24BPP (T : in out Fixture) is
      pragma Unreferenced (T);
      --  15bpp 2x1 TIM: 8 + 12 + 4 = 24B
      TIM15 : Byte_Array (0 .. 23) := (others => 0);
      --  24bpp 2x1 TIM: 2px * 3B = 6B = 3 halfwords. 8 + 12 + 6 = 26B
      TIM24 : Byte_Array (0 .. 25) := (others => 0);
      Info  : PSX.Image.TIM.TIM_Info;
      Pix   : Byte_Array (0 .. 2 * 1 * 4 - 1);
      St    : Status_Code;
   begin
      PSX.Endian.Write_U32_LE (TIM15, 0, PSX.Image.TIM.TIM_Magic);
      PSX.Endian.Write_U32_LE (TIM15, 4, 2); -- 15bpp no CLUT
      PSX.Endian.Write_U32_LE (TIM15, 8, 16);
      PSX.Endian.Write_U16_LE (TIM15, 16, 2);
      PSX.Endian.Write_U16_LE (TIM15, 18, 1);
      PSX.Endian.Write_U16_LE (TIM15, 20, Make_PSX_Color (0, 31, 31, False));
      PSX.Endian.Write_U16_LE (TIM15, 22, Make_PSX_Color (31, 0, 31, False));

      PSX.Image.TIM.Parse_Header (TIM15, 0, Info, St);
      Assert (St = Ok and then Info.Width = 2 and then Info.Height = 1, "15bpp header failed");
      PSX.Image.TIM.Decode_RGBA (TIM15, Info, 0, Alpha_Opaque, Pix, St);
      Assert (St = Ok and then Pix (0) = 0 and then Pix (1) = 255 and then Pix (2) = 255,
              "15bpp cyan mismatch");
      Assert (Pix (4) = 255 and then Pix (5) = 0 and then Pix (6) = 255,
              "15bpp magenta mismatch");

      PSX.Endian.Write_U32_LE (TIM24, 0, PSX.Image.TIM.TIM_Magic);
      PSX.Endian.Write_U32_LE (TIM24, 4, 3); -- 24bpp
      PSX.Endian.Write_U32_LE (TIM24, 8, 18);
      PSX.Endian.Write_U16_LE (TIM24, 16, 3); -- 3 halfwords = 6 bytes = 2 pixels
      PSX.Endian.Write_U16_LE (TIM24, 18, 1);
      TIM24 (20) := 12; TIM24 (21) := 34; TIM24 (22) := 56;
      TIM24 (23) := 78; TIM24 (24) := 90; TIM24 (25) := 123;

      PSX.Image.TIM.Parse_Header (TIM24, 0, Info, St);
      Assert (St = Ok and then Info.Width = 2 and then Info.Height = 1, "24bpp header failed");
      PSX.Image.TIM.Decode_RGBA (TIM24, Info, 0, Alpha_Opaque, Pix, St);
      Assert (St = Ok and then Pix (0) = 12 and then Pix (1) = 34 and then Pix (2) = 56
              and then Pix (4) = 78 and then Pix (5) = 90 and then Pix (6) = 123,
              "24bpp pixel mismatch");
   end Test_TIM_15BPP_And_24BPP;

   procedure Test_BMP_And_PNG_Encoding (T : in out Fixture) is
      pragma Unreferenced (T);
      RGBA : constant Byte_Array (0 .. 15) :=
        (255, 0, 0, 255,   0, 255, 0, 255,
         0, 0, 255, 255,   255, 255, 255, 128);
      BMP_Buf  : Byte_Array (0 .. PSX.Output.BMP.Encoded_Size_32 (2, 2) - 1);
      PNG_Buf  : Byte_Array (0 .. PSX.Output.PNG.Max_Encoded_Size (2, 2, PSX.Output.PNG.Color_RGBA32) - 1);
      Used     : Natural;
      St       : Status_Code;
      CRC_Test : constant Byte_Array (0 .. 8) :=
        (Character'Pos ('1'), Character'Pos ('2'), Character'Pos ('3'),
         Character'Pos ('4'), Character'Pos ('5'), Character'Pos ('6'),
         Character'Pos ('7'), Character'Pos ('8'), Character'Pos ('9'));
   begin
      --  Standard IEEE CRC-32 check vector: CRC32("123456789") = 0xCBF43926
      Assert (PSX.Output.PNG.CRC32 (CRC_Test, 0, 9) = 16#CBF4_3926#,
              "IEEE CRC-32 check vector failed");

      PSX.Output.BMP.Encode_RGBA (2, 2, RGBA, BMP_Buf, Used, St);
      Assert (St = Ok and then Used = 54 + 16, "BMP32 encode failed");
      Assert (BMP_Buf (0) = Character'Pos ('B') and then BMP_Buf (1) = Character'Pos ('M'),
              "BMP magic missing");
      --  Bottom-up: first pixel in BMP data is bottom-left (0,1) = blue (B=255,G=0,R=0,A=255)
      Assert (BMP_Buf (54) = 255 and then BMP_Buf (55) = 0 and then BMP_Buf (56) = 0,
              "BMP bottom-up BGRA order mismatch");

      PSX.Output.PNG.Encode (2, 2, PSX.Output.PNG.Color_RGBA32, RGBA, PNG_Buf, Used, St);
      Assert (St = Ok and then Used > 57, "PNG encode failed");
      Assert (PNG_Buf (0) = 137 and then PNG_Buf (1) = 80 and then PNG_Buf (2) = 78
              and then PNG_Buf (3) = 71, "PNG signature mismatch");
      --  Verify IEND chunk is at end
      Assert (PNG_Buf (Used - 8) = Character'Pos ('I')
              and then PNG_Buf (Used - 7) = Character'Pos ('E')
              and then PNG_Buf (Used - 6) = Character'Pos ('N')
              and then PNG_Buf (Used - 5) = Character'Pos ('D'),
              "PNG IEND trailer missing");
   end Test_BMP_And_PNG_Encoding;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Ret : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      Ret.Add_Test (Caller.Create ("TIM 4bpp Multi-CLUT & STP", Test_TIM_4BPP_MultiCLUT'Access));
      Ret.Add_Test (Caller.Create ("TIM 8bpp CLUT", Test_TIM_8BPP'Access));
      Ret.Add_Test (Caller.Create ("TIM 15bpp & 24bpp Direct", Test_TIM_15BPP_And_24BPP'Access));
      Ret.Add_Test (Caller.Create ("BMP32 & Pure SPARK PNG", Test_BMP_And_PNG_Encoding'Access));
      return Ret;
   end Suite;

end Test_Phase2;
