with AUnit.Assertions; use AUnit.Assertions;
with AUnit.Test_Caller;
with Ada.Directories;
with Interfaces; use Interfaces;
with PSX; use PSX;
with PSX.Endian;
with PSX.Video;
with PSX.Video.MDEC;
with PSX.Video.YCbCr;
with PSX.Video.BS;
with PSX.Video.STR;
with PSX.Output.AVI;
with PSX.IO.Files;
with PSX.Concurrency.Video_Pipe;

package body Test_Phase4 is

   use type PSX.IO.Files.Byte_Array_Access;
   package Caller is new AUnit.Test_Caller (Fixture);

   --  Tiny helper bit-writer packing MSB-first into 16-bit LE words (BS format)
   type BS_Bit_Writer is record
      Buf     : Byte_Array (0 .. 4095) := (others => 0);
      Word_N  : Natural := 0;
      Cur_W   : U16     := 0;
      Bit_Pos : Natural := 0; -- 0..15 filled from MSB
   end record;

   procedure Emit_Bits (W : in out BS_Bit_Writer; Val : U32; Count : Positive) is
   begin
      for I in reverse 0 .. Count - 1 loop
         declare
            Bit : constant U16 := U16 (Shift_Right (Val, I) and 1);
         begin
            W.Cur_W   := Shift_Left (W.Cur_W, 1) or Bit;
            W.Bit_Pos := W.Bit_Pos + 1;
            if W.Bit_Pos = 16 then
               PSX.Endian.Write_U16_LE (W.Buf, W.Word_N * 2, W.Cur_W);
               W.Word_N  := W.Word_N + 1;
               W.Cur_W   := 0;
               W.Bit_Pos := 0;
            end if;
         end;
      end loop;
   end Emit_Bits;

   procedure Flush_Bits (W : in out BS_Bit_Writer; Total_Bytes : out Natural) is
   begin
      if W.Bit_Pos > 0 then
         W.Cur_W := Shift_Left (W.Cur_W, 16 - W.Bit_Pos);
         PSX.Endian.Write_U16_LE (W.Buf, W.Word_N * 2, W.Cur_W);
         W.Word_N  := W.Word_N + 1;
         W.Cur_W   := 0;
         W.Bit_Pos := 0;
      end if;
      Total_Bytes := W.Word_N * 2;
   end Flush_Bits;

   --  Build a valid BS v2 bitstream for a 16*Cols x 16*Rows solid-color frame
   procedure Make_Solid_BS_V2
     (MB_Cols  : Positive;
      MB_Rows  : Positive;
      Y_DC     : I32;
      Cb_DC    : I32;
      Cr_DC    : I32;
      Out_Buf  : out Byte_Array;
      Out_Len  : out Natural)
   is
      W : BS_Bit_Writer;
      function To_10Bit (V : I32) return U32 is
      begin
         if V < 0 then
            return U32 (V + 1024) and 16#3FF#;
         else
            return U32 (V) and 16#3FF#;
         end if;
      end To_10Bit;
   begin
      Out_Buf := (others => 0);
      for C in 0 .. MB_Cols - 1 loop
         for R in 0 .. MB_Rows - 1 loop
            --  Cr, Cb, Y0, Y1, Y2, Y3: 10-bit DC + 2-bit EOB ("10")
            Emit_Bits (W, To_10Bit (Cr_DC), 10); Emit_Bits (W, 2#10#, 2);
            Emit_Bits (W, To_10Bit (Cb_DC), 10); Emit_Bits (W, 2#10#, 2);
            for Y_Blk in 1 .. 4 loop
               Emit_Bits (W, To_10Bit (Y_DC), 10); Emit_Bits (W, 2#10#, 2);
            end loop;
         end loop;
      end loop;
      Flush_Bits (W, Out_Len);
      for I in 0 .. Out_Len - 1 loop
         Out_Buf (I) := W.Buf (I);
      end loop;
   end Make_Solid_BS_V2;

   procedure Test_MDEC_IDCT_And_YCbCr (T : in out Fixture) is
      pragma Unreferenced (T);
      ZZ   : PSX.Video.Block_Coeffs := (others => 0);
      Pix  : PSX.Video.Block_Pixels;
      R, G, B : U8;
   begin
      --  DC = 200, Q_Matrix(0) = 2 => Dequant DC = 400.
      --  In 8x8 orthonormal 2D IDCT: spatial = DC / 8 = 400 / 8 = 50.
      ZZ (0) := 200;
      PSX.Video.MDEC.Decode_Block (ZZ, 1, PSX.Video.MDEC.Default_Quant_Matrix, Pix);
      for I in PSX.Video.Coeff_Index loop
         Assert (Pix (I) >= 49 and then Pix (I) <= 51,
                 "Flat DC IDCT expected ~50, got" & PSX.Video.Spatial_Sample'Image (Pix (I)));
      end loop;

      --  YCbCr -> RGB checks:
      --  (Y=0, Cb=0, Cr=0) => mid gray (128, 128, 128)
      PSX.Video.YCbCr.YCbCr_To_RGB (0, 0, 0, R, G, B);
      Assert (R = 128 and then G = 128 and then B = 128, "Mid-gray YCbCr mismatch");

      --  (Y=127, Cb=0, Cr=0) => near white (255, 255, 255)
      PSX.Video.YCbCr.YCbCr_To_RGB (127, 0, 0, R, G, B);
      Assert (R = 255 and then G = 255 and then B = 255, "White YCbCr mismatch");

      --  Positive Cr -> red shift, Positive Cb -> blue shift
      PSX.Video.YCbCr.YCbCr_To_RGB (0, 0, 80, R, G, B);
      Assert (R > 220 and then G < 90 and then B = 128, "Red YCbCr tint mismatch");
      PSX.Video.YCbCr.YCbCr_To_RGB (0, 80, 0, R, G, B);
      Assert (B > 240 and then R = 128, "Blue YCbCr tint mismatch");

      --  Negative Cr/Cb symmetric rounding: Cr = -10 => 128 + round(-14.023) = 114 (not 115)
      PSX.Video.YCbCr.YCbCr_To_RGB (0, 0, -10, R, G, B);
      Assert (R = 114 and then G = 135 and then B = 128,
              "Negative Cr symmetric rounding mismatch: R=" & U8'Image (R) & " G=" & U8'Image (G));

      --  Bilinear chroma upsampling must preserve all 256 constant chroma planes identically
      --  (including all 128 negative values -128 .. -1).
      declare
         MB  : PSX.Video.Macroblock_Blocks;
         RGB_N : Byte_Array (0 .. 16 * 16 * 3 - 1) := (others => 0);
         RGB_B : Byte_Array (0 .. 16 * 16 * 3 - 1) := (others => 0);
      begin
         MB.Y0 := (others => 0);
         MB.Y1 := (others => 0);
         MB.Y2 := (others => 0);
         MB.Y3 := (others => 0);
         for C_Val in PSX.Video.Spatial_Sample loop
            MB.Cb := (others => C_Val);
            MB.Cr := (others => C_Val);
            PSX.Video.YCbCr.Blit_Macroblock_RGB24 (MB, 0, 0, 16, 16, PSX.Video.Chroma_Nearest, RGB_N);
            PSX.Video.YCbCr.Blit_Macroblock_RGB24 (MB, 0, 0, 16, 16, PSX.Video.Chroma_Bilinear, RGB_B);
            Assert (RGB_B = RGB_N,
                    "Constant bilinear chroma diverged from nearest at C="
                    & PSX.Video.Spatial_Sample'Image (C_Val));
         end loop;
      end;
   end Test_MDEC_IDCT_And_YCbCr;

   procedure Test_BS_V2_And_V3_Decode (T : in out Fixture) is
      pragma Unreferenced (T);
      BS_Pay : Byte_Array (0 .. 1023);
      BS_Len : Natural;
      Frame  : Byte_Array (0 .. 1031) := (others => 0);
      RGB    : Byte_Array (0 .. 16 * 16 * 3 - 1);
      St     : Status_Code;
   begin
      --  Test BS v2: 16x16 frame with Y_DC=+200 (~50 => Y=178), Cb=0, Cr=0
      Make_Solid_BS_V2 (1, 1, 200, 0, 0, BS_Pay, BS_Len);
      PSX.Endian.Write_U16_LE (Frame, 0, U16 (BS_Len / 2));
      PSX.Endian.Write_U16_LE (Frame, 2, PSX.Video.BS.BS_Magic);
      PSX.Endian.Write_U16_LE (Frame, 4, 1); -- Q_Scale=1
      PSX.Endian.Write_U16_LE (Frame, 6, 2); -- Version 2
      for I in 0 .. BS_Len - 1 loop
         Frame (8 + I) := BS_Pay (I);
      end loop;

      PSX.Video.BS.Decode_Frame_RGB24
        (Data         => Frame,
         Start_Offset => 0,
         Byte_Len     => 8 + BS_Len,
         Width        => 16,
         Height       => 16,
         Q_Matrix     => PSX.Video.MDEC.Default_Quant_Matrix,
         Chroma_Mode  => PSX.Video.Chroma_Nearest,
         RGB_Out      => RGB,
         Status       => St);
      Assert (St = Ok, "BS v2 decode failed");
      --  Expected RGB ~ (178, 178, 178)
      Assert (RGB (0) >= 176 and then RGB (0) <= 180
              and then RGB (1) = RGB (0) and then RGB (2) = RGB (0),
              "BS v2 decoded RGB luminance mismatch");

      --  Test BS v3 differential DC: 16x16 all zero deltas (Chroma DC=0 -> "00", Luma DC=0 -> "100", EOB="10")
      declare
         W      : BS_Bit_Writer;
         V3_Len : Natural;
         V3_Frm : Byte_Array (0 .. 127) := (others => 0);
      begin
         --  Cr (chroma delta 0 = "00" + EOB "10")
         Emit_Bits (W, 2#00#, 2); Emit_Bits (W, 2#10#, 2);
         --  Cb (chroma delta 0 = "00" + EOB "10")
         Emit_Bits (W, 2#00#, 2); Emit_Bits (W, 2#10#, 2);
         --  Y0..Y3 (luma delta 0 = "100" + EOB "10")
         for Y_Blk in 1 .. 4 loop
            Emit_Bits (W, 2#100#, 3); Emit_Bits (W, 2#10#, 2);
         end loop;
         Flush_Bits (W, V3_Len);

         PSX.Endian.Write_U16_LE (V3_Frm, 0, U16 (V3_Len / 2));
         PSX.Endian.Write_U16_LE (V3_Frm, 2, PSX.Video.BS.BS_Magic);
         PSX.Endian.Write_U16_LE (V3_Frm, 4, 1);
         PSX.Endian.Write_U16_LE (V3_Frm, 6, 3); -- Version 3
         for I in 0 .. V3_Len - 1 loop
            V3_Frm (8 + I) := W.Buf (I);
         end loop;

         PSX.Video.BS.Decode_Frame_RGB24
           (Data         => V3_Frm,
            Start_Offset => 0,
            Byte_Len     => 8 + V3_Len,
            Width        => 16,
            Height       => 16,
            Q_Matrix     => PSX.Video.MDEC.Default_Quant_Matrix,
            Chroma_Mode  => PSX.Video.Chroma_Bilinear,
            RGB_Out      => RGB,
            Status       => St);
         Assert (St = Ok, "BS v3 decode failed");
         Assert (RGB (0) = 128 and then RGB (1) = 128 and then RGB (2) = 128,
                 "BS v3 zero-DC gray mismatch");
      end;

      --  Test BS v3 non-zero differential DC (* 4 scaling to 10-bit MDEC precision):
      --  Y0 delta = +50 (size=6 VLC "11110" + 6 bits 2#110010#) => DC = +200 => RGB ~ 178.
      --  Y1..Y3 delta = 0 ("100") inherit Prev_Y = +200.
      declare
         W      : BS_Bit_Writer;
         V3_Len : Natural;
         V3_Frm : Byte_Array (0 .. 127) := (others => 0);
      begin
         Emit_Bits (W, 2#00#, 2); Emit_Bits (W, 2#10#, 2); -- Cr delta 0
         Emit_Bits (W, 2#00#, 2); Emit_Bits (W, 2#10#, 2); -- Cb delta 0
         Emit_Bits (W, 2#11110#, 5); Emit_Bits (W, 50, 6); Emit_Bits (W, 2#10#, 2); -- Y0 delta +50
         for Y_Blk in 2 .. 4 loop
            Emit_Bits (W, 2#100#, 3); Emit_Bits (W, 2#10#, 2); -- Y1..Y3 delta 0
         end loop;
         Flush_Bits (W, V3_Len);

         PSX.Endian.Write_U16_LE (V3_Frm, 0, U16 (V3_Len / 2));
         PSX.Endian.Write_U16_LE (V3_Frm, 2, PSX.Video.BS.BS_Magic);
         PSX.Endian.Write_U16_LE (V3_Frm, 4, 1);
         PSX.Endian.Write_U16_LE (V3_Frm, 6, 3);
         for I in 0 .. V3_Len - 1 loop
            V3_Frm (8 + I) := W.Buf (I);
         end loop;

         PSX.Video.BS.Decode_Frame_RGB24
           (Data         => V3_Frm,
            Start_Offset => 0,
            Byte_Len     => 8 + V3_Len,
            Width        => 16,
            Height       => 16,
            Q_Matrix     => PSX.Video.MDEC.Default_Quant_Matrix,
            Chroma_Mode  => PSX.Video.Chroma_Nearest,
            RGB_Out      => RGB,
            Status       => St);
         Assert (St = Ok, "BS v3 non-zero DC decode failed");
         Assert (RGB (0) >= 176 and then RGB (0) <= 180
                 and then RGB (1) = RGB (0) and then RGB (2) = RGB (0),
                 "BS v3 non-zero DC (*4) luminance mismatch");
      end;
   end Test_BS_V2_And_V3_Decode;

   --  Independent reference copy of MPEG-1 Table B.14 (dct_coeff_next, no sign
   --  bit), as used by PSX BS v1/v2/v3. Each VLC is decoded and compared with
   --  the same (run, level) pair written as an explicit 6+10-bit escape code.
   procedure Test_BS_AC_VLC_Table (T : in out Fixture) is
      pragma Unreferenced (T);

      type Ref_VLC is record
         Code  : U32;
         Bits  : Positive;
         Run   : Natural;
         Level : Positive;
      end record;
      type Ref_Table is array (Positive range <>) of Ref_VLC;

      Ref : constant Ref_Table :=
        ((16#03#,  2, 0,  1), (16#04#,  4, 0,  2), (16#05#,  5, 0,  3),
         (16#06#,  7, 0,  4), (16#26#,  8, 0,  5), (16#21#,  8, 0,  6),
         (16#0A#, 10, 0,  7), (16#1D#, 12, 0,  8), (16#18#, 12, 0,  9),
         (16#13#, 12, 0, 10), (16#10#, 12, 0, 11), (16#1A#, 13, 0, 12),
         (16#19#, 13, 0, 13), (16#18#, 13, 0, 14), (16#17#, 13, 0, 15),
         (16#1F#, 14, 0, 16), (16#1E#, 14, 0, 17), (16#1D#, 14, 0, 18),
         (16#1C#, 14, 0, 19), (16#1B#, 14, 0, 20), (16#1A#, 14, 0, 21),
         (16#19#, 14, 0, 22), (16#18#, 14, 0, 23), (16#17#, 14, 0, 24),
         (16#16#, 14, 0, 25), (16#15#, 14, 0, 26), (16#14#, 14, 0, 27),
         (16#13#, 14, 0, 28), (16#12#, 14, 0, 29), (16#11#, 14, 0, 30),
         (16#10#, 14, 0, 31), (16#18#, 15, 0, 32), (16#17#, 15, 0, 33),
         (16#16#, 15, 0, 34), (16#15#, 15, 0, 35), (16#14#, 15, 0, 36),
         (16#13#, 15, 0, 37), (16#12#, 15, 0, 38), (16#11#, 15, 0, 39),
         (16#10#, 15, 0, 40),
         (16#03#,  3, 1,  1), (16#06#,  6, 1,  2), (16#25#,  8, 1,  3),
         (16#0C#, 10, 1,  4), (16#1B#, 12, 1,  5), (16#16#, 13, 1,  6),
         (16#15#, 13, 1,  7), (16#1F#, 15, 1,  8), (16#1E#, 15, 1,  9),
         (16#1D#, 15, 1, 10), (16#1C#, 15, 1, 11), (16#1B#, 15, 1, 12),
         (16#1A#, 15, 1, 13), (16#19#, 15, 1, 14), (16#13#, 16, 1, 15),
         (16#12#, 16, 1, 16), (16#11#, 16, 1, 17), (16#10#, 16, 1, 18),
         (16#05#,  4, 2,  1), (16#04#,  7, 2,  2), (16#0B#, 10, 2,  3),
         (16#14#, 12, 2,  4), (16#14#, 13, 2,  5),
         (16#07#,  5, 3,  1), (16#24#,  8, 3,  2), (16#1C#, 12, 3,  3),
         (16#13#, 13, 3,  4),
         (16#06#,  5, 4,  1), (16#0F#, 10, 4,  2), (16#12#, 12, 4,  3),
         (16#07#,  6, 5,  1), (16#09#, 10, 5,  2), (16#12#, 13, 5,  3),
         (16#05#,  6, 6,  1), (16#1E#, 12, 6,  2), (16#14#, 16, 6,  3),
         (16#04#,  6, 7,  1), (16#15#, 12, 7,  2),
         (16#07#,  7, 8,  1), (16#11#, 12, 8,  2),
         (16#05#,  7, 9,  1), (16#11#, 13, 9,  2),
         (16#27#,  8, 10, 1), (16#10#, 13, 10, 2),
         (16#23#,  8, 11, 1), (16#1A#, 16, 11, 2),
         (16#22#,  8, 12, 1), (16#19#, 16, 12, 2),
         (16#20#,  8, 13, 1), (16#18#, 16, 13, 2),
         (16#0E#, 10, 14, 1), (16#17#, 16, 14, 2),
         (16#0D#, 10, 15, 1), (16#16#, 16, 15, 2),
         (16#08#, 10, 16, 1), (16#15#, 16, 16, 2),
         (16#1F#, 12, 17, 1), (16#1A#, 12, 18, 1), (16#19#, 12, 19, 1),
         (16#17#, 12, 20, 1), (16#16#, 12, 21, 1),
         (16#1F#, 13, 22, 1), (16#1E#, 13, 23, 1), (16#1D#, 13, 24, 1),
         (16#1C#, 13, 25, 1), (16#1B#, 13, 26, 1),
         (16#1F#, 16, 27, 1), (16#1E#, 16, 28, 1), (16#1D#, 16, 29, 1),
         (16#1C#, 16, 30, 1), (16#1B#, 16, 31, 1));

      subtype RGB_Frame is Byte_Array (0 .. 16 * 16 * 3 - 1);

      function To_10Bit (V : Integer) return U32 is
        (if V < 0 then U32 (V + 1024) and 16#3FF# else U32 (V) and 16#3FF#);

      --  Decode a 16x16 v2 frame whose Y0 block holds one AC coefficient,
      --  encoded either through the VLC table entry or via an escape code.
      function Decode_One (E : Ref_VLC; Negative, Escape : Boolean) return RGB_Frame is
         W     : BS_Bit_Writer;
         Len   : Natural;
         Frame : Byte_Array (0 .. 255) := (others => 0);
         RGB   : RGB_Frame;
         St    : Status_Code;
      begin
         Emit_Bits (W, 0, 10); Emit_Bits (W, 2#10#, 2); -- Cr
         Emit_Bits (W, 0, 10); Emit_Bits (W, 2#10#, 2); -- Cb
         Emit_Bits (W, 0, 10);                          -- Y0 DC
         if Escape then
            Emit_Bits (W, 2#000001#, 6);
            Emit_Bits (W, U32 (E.Run), 6);
            Emit_Bits (W, To_10Bit (if Negative then -E.Level else E.Level), 10);
         else
            Emit_Bits (W, E.Code, E.Bits);
            Emit_Bits (W, (if Negative then 1 else 0), 1);
         end if;
         Emit_Bits (W, 2#10#, 2);                       -- Y0 EOB
         for Y_Blk in 1 .. 3 loop
            Emit_Bits (W, 0, 10); Emit_Bits (W, 2#10#, 2);
         end loop;
         Flush_Bits (W, Len);

         PSX.Endian.Write_U16_LE (Frame, 0, U16 (Len / 2));
         PSX.Endian.Write_U16_LE (Frame, 2, PSX.Video.BS.BS_Magic);
         PSX.Endian.Write_U16_LE (Frame, 4, 16); -- Q_Scale=16 => visible AC energy
         PSX.Endian.Write_U16_LE (Frame, 6, 2);  -- Version 2
         for I in 0 .. Len - 1 loop
            Frame (8 + I) := W.Buf (I);
         end loop;

         PSX.Video.BS.Decode_Frame_RGB24
           (Data         => Frame,
            Start_Offset => 0,
            Byte_Len     => 8 + Len,
            Width        => 16,
            Height       => 16,
            Q_Matrix     => PSX.Video.MDEC.Default_Quant_Matrix,
            Chroma_Mode  => PSX.Video.Chroma_Nearest,
            RGB_Out      => RGB,
            Status       => St);
         Assert (St = Ok, "AC VLC frame decode failed (run" & Natural'Image (E.Run)
                 & ", level" & Positive'Image (E.Level) & ")");
         return RGB;
      end Decode_One;
   begin
      Assert (Ref'Length = 111, "Reference Table B.14 must have 111 entries");
      for E of Ref loop
         for Neg in Boolean loop
            Assert (Decode_One (E, Neg, Escape => False) = Decode_One (E, Neg, Escape => True),
                    "AC VLC mismatch for code" & U32'Image (E.Code) & "/" & Positive'Image (E.Bits)
                    & " bits: expected run" & Natural'Image (E.Run)
                    & ", level" & Positive'Image (E.Level));
         end loop;
      end loop;
   end Test_BS_AC_VLC_Table;

   procedure Test_STR_Assembly_And_AVI (T : in out Fixture) is
      pragma Unreferenced (T);
      Sec0     : Byte_Array (0 .. 2047) := (others => 0);
      Sec1     : Byte_Array (0 .. 2047) := (others => 0);
      BS_Pay   : Byte_Array (0 .. 1023);
      BS_Len   : Natural;
      Asm      : PSX.Video.STR.Frame_Assembler;
      Frm_Buf  : Byte_Array (0 .. 4095) := (others => 0);
      Complete : Boolean;
      Frm_Len  : Natural;
      RGB      : Byte_Array (0 .. 16 * 16 * 3 - 1);
      AVI_W    : PSX.IO.Files.AVI_Writer;
      AVI_Path : constant String := "obj/test_phase4.avi";
      St       : Status_Code;
   begin
      Make_Solid_BS_V2 (1, 1, 160, 0, 0, BS_Pay, BS_Len);

      --  Split frame across 2 STR chunks
      PSX.Endian.Write_U32_LE (Sec0, 0, PSX.Video.STR.STR_Magic_LE);
      PSX.Endian.Write_U16_LE (Sec0, 4, 0); -- chunk 0
      PSX.Endian.Write_U16_LE (Sec0, 6, 2); -- of 2
      PSX.Endian.Write_U32_LE (Sec0, 8, 1); -- frame 1
      PSX.Endian.Write_U32_LE (Sec0, 12, U32 (BS_Len));
      PSX.Endian.Write_U16_LE (Sec0, 16, 16);
      PSX.Endian.Write_U16_LE (Sec0, 18, 16);
      PSX.Endian.Write_U16_LE (Sec0, 20, U16 (BS_Len / 2));
      PSX.Endian.Write_U16_LE (Sec0, 22, PSX.Video.BS.BS_Magic);
      PSX.Endian.Write_U16_LE (Sec0, 24, 1);
      PSX.Endian.Write_U16_LE (Sec0, 26, 2);
      for I in 0 .. BS_Len - 1 loop
         Sec0 (32 + I) := BS_Pay (I);
      end loop;

      Sec1 := Sec0;
      PSX.Endian.Write_U16_LE (Sec1, 4, 1); -- chunk 1 of 2

      PSX.Video.STR.Reset_Assembler (Asm);
      PSX.Video.STR.Feed_Sector (Asm, 10, Sec0, Frm_Buf, Complete, Frm_Len, St);
      Assert (St = Ok and then not Complete, "Chunk 0 shouldn't finish frame");
      PSX.Video.STR.Feed_Sector (Asm, 11, Sec1, Frm_Buf, Complete, Frm_Len, St);
      Assert (St = Ok and then Complete and then Frm_Len = 4032, "Chunk 1 should complete frame");

      PSX.Video.BS.Decode_Bitstream_RGB24
        (Frm_Buf, 0, Frm_Len, Asm.BS_Hdr, Asm.Width, Asm.Height,
         PSX.Video.MDEC.Default_Quant_Matrix, PSX.Video.Chroma_Nearest, RGB, St);
      Assert (St = Ok, "Assembled STR frame decode failed");

      --  Write valid AVI file with 1 video frame + 1 audio chunk
      PSX.IO.Files.Open_AVI
        (AVI_W, AVI_Path,
         (Width       => 16,
          Height      => 16,
          FPS_Num     => 15,
          FPS_Den     => 1,
          Codec       => PSX.Output.AVI.Codec_RGB24,
          Has_Audio   => True,
          Sample_Rate => 37800,
          Channels    => 2),
         St);
      Assert (St = Ok, "Open_AVI failed");
      PSX.IO.Files.Write_AVI_Video_RGB24 (AVI_W, RGB, St);
      Assert (St = Ok, "Write_AVI_Video_RGB24 failed");
      declare
         PCM : constant I16_Array (0 .. 15) := (others => 1000);
      begin
         PSX.IO.Files.Write_AVI_Audio_PCM16 (AVI_W, PCM, 16, St);
         Assert (St = Ok, "Write_AVI_Audio_PCM16 failed");
      end;
      PSX.IO.Files.Close_AVI (AVI_W, St);
      Assert (St = Ok and then Ada.Directories.Exists (AVI_Path), "Close_AVI failed");

      declare
         AVI_Data : PSX.IO.Files.Byte_Array_Access;
      begin
         PSX.IO.Files.Read_Entire_File (AVI_Path, AVI_Data, St);
         Assert (St = Ok and then AVI_Data /= null, "Read AVI back failed");
         Assert (AVI_Data (0) = Character'Pos ('R') and then AVI_Data (8) = Character'Pos ('A'),
                 "AVI RIFF signature mismatch");
         Assert (PSX.Endian.Read_U32_LE (AVI_Data.all, 48) = 1, "AVI total frames should be 1");
         PSX.IO.Files.Free_Bytes (AVI_Data);
      end;

      if Ada.Directories.Exists (AVI_Path) then
         Ada.Directories.Delete_File (AVI_Path);
      end if;
   end Test_STR_Assembly_And_AVI;

   --  Bit-exact determinism test: 1 worker vs 4 parallel workers (Context'Class, zero globals)
   Total_Det_Frames : constant Natural := 24;

   type Det_Pipe_Context is limited new PSX.Concurrency.Video_Pipe.Frame_Pipeline_Context with record
      Prod_Idx   : Natural := 0;
      Active_AVI : PSX.IO.Files.AVI_Writer;
   end record;

   overriding procedure Produce_Frame
     (Ctx      : in out Det_Pipe_Context;
      Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code);

   overriding procedure Consume_Frame
     (Ctx    : in out Det_Pipe_Context;
      Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code);

   overriding procedure Produce_Frame
     (Ctx      : in out Det_Pipe_Context;
      Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code)
   is
      Buf   : Byte_Array (0 .. 1023);
      Len   : Natural;
      Y_DC  : I32;
      Cr_DC : I32;
   begin
      Job    := (others => <>);
      Status := Ok;
      if Ctx.Prod_Idx >= Total_Det_Frames then
         Has_More := False;
         return;
      end if;
      Y_DC  := -200 + I32 (Ctx.Prod_Idx) * 18;
      Cr_DC := -80 + I32 (Ctx.Prod_Idx) * 6;
      Make_Solid_BS_V2 (2, 2, Y_DC, 0, Cr_DC, Buf, Len);

      Job :=
        (Seq         => Ctx.Prod_Idx,
         Header      => (MDEC_Codes => U16 (Len / 2), Q_Scale => 1, Version => 2),
         Width       => 32,
         Height      => 32,
         Q_Matrix    => PSX.Video.MDEC.Default_Quant_Matrix,
         Chroma_Mode => PSX.Video.Chroma_Nearest,
         Enhance     => <>,
         Payload     => new Byte_Array (0 .. Len - 1),
         Payload_Len => Len,
         others      => <>);
      for I in 0 .. Len - 1 loop
         Job.Payload (I) := Buf (I);
      end loop;
      Ctx.Prod_Idx := Ctx.Prod_Idx + 1;
      Has_More := True;
   end Produce_Frame;

   overriding procedure Consume_Frame
     (Ctx    : in out Det_Pipe_Context;
      Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code)
   is
   begin
      PSX.IO.Files.Write_AVI_Video_RGB24 (Ctx.Active_AVI, Frame.RGB.all, Status);
   end Consume_Frame;

   procedure Test_Parallel_Video_Determinism (T : in out Fixture) is
      pragma Unreferenced (T);
      Path_1 : constant String := "obj/test_det_1.avi";
      Path_4 : constant String := "obj/test_det_4.avi";
      Done_1, Done_4 : Natural;
      St     : Status_Code;
      D1, D4 : PSX.IO.Files.Byte_Array_Access;
      Params : constant PSX.Output.AVI.AVI_Params :=
        (Width => 32, Height => 32, FPS_Num => 15, FPS_Den => 1,
         Codec => PSX.Output.AVI.Codec_RGB24, Has_Audio => False,
         Sample_Rate => 37800, Channels => 2);
   begin
      --  Run with 1 worker using local Context'Class
      declare
         Ctx_1 : Det_Pipe_Context;
      begin
         PSX.IO.Files.Open_AVI (Ctx_1.Active_AVI, Path_1, Params, St);
         Assert (St = Ok, "Open Path_1 failed");
         PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
           (Ctx          => Ctx_1,
            Worker_Count => 1,
            Frames_Done  => Done_1,
            Status       => St);
         Assert (St = Ok and then Done_1 = Total_Det_Frames, "1-worker decode failed");
         PSX.IO.Files.Close_AVI (Ctx_1.Active_AVI, St);
      end;

      --  Run with 4 parallel workers using independent local Context'Class
      declare
         Ctx_4 : Det_Pipe_Context;
      begin
         PSX.IO.Files.Open_AVI (Ctx_4.Active_AVI, Path_4, Params, St);
         Assert (St = Ok, "Open Path_4 failed");
         PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
           (Ctx          => Ctx_4,
            Worker_Count => 4,
            Frames_Done  => Done_4,
            Status       => St);
         Assert (St = Ok and then Done_4 = Total_Det_Frames, "4-worker decode failed");
         PSX.IO.Files.Close_AVI (Ctx_4.Active_AVI, St);
      end;

      --  Compare byte-for-byte
      PSX.IO.Files.Read_Entire_File (Path_1, D1, St);
      Assert (St = Ok and then D1 /= null, "Read Path_1 failed");
      PSX.IO.Files.Read_Entire_File (Path_4, D4, St);
      Assert (St = Ok and then D4 /= null, "Read Path_4 failed");
      Assert (D1'Length = D4'Length, "AVI file sizes differ between 1 and 4 workers");
      for I in D1'Range loop
         Assert (D1 (I) = D4 (I), "Byte mismatch between 1-worker and 4-worker AVI at" & Natural'Image (I));
      end loop;

      PSX.IO.Files.Free_Bytes (D1);
      PSX.IO.Files.Free_Bytes (D4);
      if Ada.Directories.Exists (Path_1) then
         Ada.Directories.Delete_File (Path_1);
      end if;
      if Ada.Directories.Exists (Path_4) then
         Ada.Directories.Delete_File (Path_4);
      end if;
   end Test_Parallel_Video_Determinism;

   procedure Test_OpenDML_Rollover_And_Upgrade (T : in out Fixture) is
      pragma Unreferenced (T);
      Path_Direct  : constant String := "obj/test_odml_direct.avi";
      Path_Upgrade : constant String := "obj/test_odml_upgrade.avi";
      Split_Sz     : constant U64 := 64_000;
      Total_F      : constant Natural := 24;
      Aud_Samples  : constant Natural := 2940 * 2;
      Params       : constant PSX.Output.AVI.AVI_Params :=
        (Width       => 16,
         Height      => 16,
         FPS_Num     => 15,
         FPS_Den     => 1,
         Codec       => PSX.Output.AVI.Codec_RGB24,
         Has_Audio   => True,
         Sample_Rate => 44100,
         Channels    => 2);
      RGB : Byte_Array (0 .. 16 * 16 * 3 - 1) := (others => 0);
      PCM : constant I16_Array (0 .. Aud_Samples - 1) := (others => 123);
      W1, W2 : PSX.IO.Files.AVI_Writer;
      D1, D2 : PSX.IO.Files.Byte_Array_Access := null;
      St     : Status_Code;

      procedure Write_Stream (W : in out PSX.IO.Files.AVI_Writer) is
      begin
         for F in 0 .. Total_F - 1 loop
            for I in RGB'Range loop
               RGB (I) := U8 ((F * 19 + I) mod 251);
            end loop;
            PSX.IO.Files.Write_AVI_Video_RGB24 (W, RGB, St);
            Assert (St = Ok, "OpenDML video write failed at frame" & Natural'Image (F));
            PSX.IO.Files.Write_AVI_Audio_PCM16 (W, PCM, Aud_Samples, St);
            Assert (St = Ok, "OpenDML audio write failed at frame" & Natural'Image (F));
         end loop;
         PSX.IO.Files.Close_AVI (W, St);
         Assert (St = Ok, "Close_AVI OpenDML failed");
      end Write_Stream;
   begin
      if Ada.Directories.Exists (Path_Direct) then
         Ada.Directories.Delete_File (Path_Direct);
      end if;
      if Ada.Directories.Exists (Path_Upgrade) then
         Ada.Directories.Delete_File (Path_Upgrade);
      end if;

      PSX.IO.Files.Open_AVI
        (W1, Path_Direct, Params, St, OpenDML => True, Split_Bytes => Split_Sz);
      Assert (St = Ok, "Open_AVI (OpenDML => True) failed");
      Write_Stream (W1);

      PSX.IO.Files.Open_AVI
        (W2, Path_Upgrade, Params, St, OpenDML => False, Split_Bytes => Split_Sz);
      Assert (St = Ok, "Open_AVI (OpenDML => False) failed");
      Write_Stream (W2);

      PSX.IO.Files.Read_Entire_File (Path_Direct, D1, St);
      Assert (St = Ok and then D1 /= null, "Read direct OpenDML AVI failed");
      PSX.IO.Files.Read_Entire_File (Path_Upgrade, D2, St);
      Assert (St = Ok and then D2 /= null, "Read upgraded OpenDML AVI failed");

      Assert (D1'Length = D2'Length, "Direct vs Upgraded OpenDML AVI length mismatch");
      for I in D1'Range loop
         Assert (D1 (I) = D2 (I),
                 "Direct vs Upgraded OpenDML byte mismatch at" & Natural'Image (I));
      end loop;

      --  Verify multi-RIFF structure ('AVI ' followed by >= 2 'AVIX' sections)
      declare
         Pos        : Natural := 0;
         Riff_Count : Natural := 0;
         Avix_Count : Natural := 0;
      begin
         while Pos + 12 <= D1'Length loop
            Assert (D1 (Pos) = Character'Pos ('R')
                    and then D1 (Pos + 1) = Character'Pos ('I')
                    and then D1 (Pos + 2) = Character'Pos ('F')
                    and then D1 (Pos + 3) = Character'Pos ('F'),
                    "Expected RIFF header at offset" & Natural'Image (Pos));
            declare
               Riff_Sz : constant U32 := PSX.Endian.Read_U32_LE (D1.all, Pos + 4);
            begin
               if Riff_Count = 0 then
                  Assert (D1 (Pos + 8) = Character'Pos ('A')
                          and then D1 (Pos + 9) = Character'Pos ('V')
                          and then D1 (Pos + 10) = Character'Pos ('I')
                          and then D1 (Pos + 11) = Character'Pos (' '),
                          "First RIFF must be 'AVI '");
               else
                  Assert (D1 (Pos + 8) = Character'Pos ('A')
                          and then D1 (Pos + 9) = Character'Pos ('V')
                          and then D1 (Pos + 10) = Character'Pos ('I')
                          and then D1 (Pos + 11) = Character'Pos ('X'),
                          "Extension RIFF must be 'AVIX'");
                  Avix_Count := Avix_Count + 1;
               end if;
               Riff_Count := Riff_Count + 1;
               Pos := Pos + 8 + Natural (Riff_Sz);
            end;
         end loop;
         Assert (Pos = D1'Length, "RIFF chain must terminate at exact EOF");
         Assert (Avix_Count >= 2, "Expected at least 2 AVIX extension sections");

         --  avih.dwTotalFrames = RIFF #0 frames (< Total_F), vid strh.dwLength = Total_F
         Assert (PSX.Endian.Read_U32_LE (D1.all, 48) < U32 (Total_F),
                 "avih.dwTotalFrames should count RIFF #0 only when AVIX is present");
         Assert (PSX.Endian.Read_U32_LE (D1.all, 140) = U32 (Total_F),
                 "Video strh.dwLength must match total frames across all RIFF sections");
         declare
            Vid_Ents : constant Natural := Natural (PSX.Endian.Read_U32_LE (D1.all, 212 + 12));
            Aud_Indx : constant Natural := 8436 + 116;
            Aud_Ents : constant Natural := Natural (PSX.Endian.Read_U32_LE (D1.all, Aud_Indx + 12));
            Sum_V    : Natural := 0;
            Sum_A    : Natural := 0;
         begin
            Assert (Vid_Ents >= 2 and then Vid_Ents <= Riff_Count,
                    "Video indx entry count out of range");
            Assert (Aud_Ents >= 2 and then Aud_Ents <= Riff_Count,
                    "Audio indx entry count out of range");
            for K in 0 .. Vid_Ents - 1 loop
               declare
                  Off : constant Natural :=
                    Natural (PSX.Endian.Read_U32_LE (D1.all, 212 + 32 + K * 16));
                  Dur : constant Natural :=
                    Natural (PSX.Endian.Read_U32_LE (D1.all, 212 + 32 + K * 16 + 12));
               begin
                  Assert (D1 (Off) = Character'Pos ('i')
                          and then D1 (Off + 1) = Character'Pos ('x')
                          and then D1 (Off + 2) = Character'Pos ('0')
                          and then D1 (Off + 3) = Character'Pos ('0'),
                          "Video indx offset must point to ix00");
                  Sum_V := Sum_V + Dur;
               end;
            end loop;
            for K in 0 .. Aud_Ents - 1 loop
               declare
                  Off : constant Natural :=
                    Natural (PSX.Endian.Read_U32_LE (D1.all, Aud_Indx + 32 + K * 16));
                  Dur : constant Natural :=
                    Natural (PSX.Endian.Read_U32_LE (D1.all, Aud_Indx + 32 + K * 16 + 12));
               begin
                  Assert (D1 (Off) = Character'Pos ('i')
                          and then D1 (Off + 1) = Character'Pos ('x')
                          and then D1 (Off + 2) = Character'Pos ('0')
                          and then D1 (Off + 3) = Character'Pos ('1'),
                          "Audio indx offset must point to ix01");
                  Sum_A := Sum_A + Dur;
               end;
            end loop;
            Assert (Sum_V = Total_F, "Sum of ix00 durations must equal total frames");
            Assert (Sum_A = Total_F * (Aud_Samples / 2),
                    "Sum of ix01 durations must equal total audio sample frames");
         end;

         declare
            Dmlh_Off : constant Natural :=
              PSX.Output.AVI.AVI_OpenDML_Header_With_Audio - 12 - 268 + 20;
         begin
            Assert (PSX.Endian.Read_U32_LE (D1.all, Dmlh_Off) = U32 (Total_F),
                    "odml/dmlh dwTotalFrames must match total frames across all sections");
         end;
      end;

      PSX.IO.Files.Free_Bytes (D1);
      PSX.IO.Files.Free_Bytes (D2);
      if Ada.Directories.Exists (Path_Direct) then
         Ada.Directories.Delete_File (Path_Direct);
      end if;
      if Ada.Directories.Exists (Path_Upgrade) then
         Ada.Directories.Delete_File (Path_Upgrade);
      end if;
   end Test_OpenDML_Rollover_And_Upgrade;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Ret : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      Ret.Add_Test (Caller.Create ("MDEC 8x8 IDCT & Rec.601 YCbCr", Test_MDEC_IDCT_And_YCbCr'Access));
      Ret.Add_Test (Caller.Create ("BS v2 & v3 Bitstream Decode", Test_BS_V2_And_V3_Decode'Access));
      Ret.Add_Test (Caller.Create ("BS AC VLC Table B.14 (all 111 codes)", Test_BS_AC_VLC_Table'Access));
      Ret.Add_Test (Caller.Create ("STR Chunk Assembly & AVI Mux", Test_STR_Assembly_And_AVI'Access));
      Ret.Add_Test (Caller.Create ("Parallel Video Pipe Determinism (1 vs 4 workers)",
                                   Test_Parallel_Video_Determinism'Access));
      Ret.Add_Test (Caller.Create ("OpenDML AVI 2.0 AVIX Rollover & Upgrade",
                                   Test_OpenDML_Rollover_And_Upgrade'Access));
      return Ret;
   end Suite;

end Test_Phase4;
