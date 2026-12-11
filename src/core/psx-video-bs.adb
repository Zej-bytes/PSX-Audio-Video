with PSX.Endian;
with PSX.Bitstream;
with PSX.Video.YCbCr;

package body PSX.Video.BS
  with SPARK_Mode => On
is
   type VLC_Entry is record
      Code  : U32     := 0;
      Bits  : Natural := 0; -- bits excluding sign bit
      Run   : Natural := 0;
      Level : I32     := 0; -- positive magnitude
   end record;

   --  Complete MPEG-1 Table B.14 AC VLC table (111 non-escape entries)
   --  Used by PlayStation 1 BS v1, v2, and v3 bitstreams.
   type VLC_Table_Type is array (Positive range <>) of VLC_Entry;

   AC_VLC_Table : constant VLC_Table_Type :=
     (--  2..7 prefix bits (+ 1 sign bit)
      (2#11#,       2,  0,  1),
      (2#011#,      3,  1,  1),
      (2#0100#,     4,  0,  2),
      (2#0101#,     4,  2,  1),
      (2#00101#,    5,  0,  3),
      (2#00111#,    5,  3,  1),
      (2#00110#,    5,  4,  1),
      (2#000110#,   6,  1,  2),
      (2#000111#,   6,  5,  1),
      (2#000101#,   6,  6,  1),
      (2#000100#,   6,  7,  1),
      (2#0000110#,  7,  0,  4),
      (2#0000100#,  7,  2,  2),
      (2#0000111#,  7,  8,  1),
      (2#0000101#,  7,  9,  1),
      --  8 prefix bits (+ 1 sign bit)
      (2#00100110#, 8,  0,  5),
      (2#00100001#, 8,  0,  6),
      (2#00100101#, 8,  1,  3),
      (2#00100100#, 8,  3,  2),
      (2#00100111#, 8, 10,  1),
      (2#00100011#, 8, 11,  1),
      (2#00100010#, 8, 12,  1),
      (2#00100000#, 8, 13,  1),
      --  10 prefix bits (+ 1 sign bit)
      (2#0000001010#, 10,  0,  7),
      (2#0000001100#, 10,  1,  4),
      (2#0000001011#, 10,  2,  3),
      (2#0000001111#, 10,  4,  2),
      (2#0000001001#, 10,  5,  2),
      (2#0000001110#, 10, 14,  1),
      (2#0000001101#, 10, 15,  1),
      (2#0000001000#, 10, 16,  1),
      --  12 prefix bits (+ 1 sign bit)
      (2#000000011101#, 12,  0,  8),
      (2#000000011000#, 12,  0,  9),
      (2#000000010011#, 12,  0, 10),
      (2#000000010000#, 12,  0, 11),
      (2#000000011011#, 12,  1,  5),
      (2#000000010100#, 12,  2,  4),
      (2#000000011100#, 12,  3,  3),
      (2#000000010010#, 12,  4,  3),
      (2#000000011110#, 12,  6,  2),
      (2#000000010101#, 12,  7,  2),
      (2#000000010001#, 12,  8,  2),
      (2#000000011111#, 12, 17,  1),
      (2#000000011010#, 12, 18,  1),
      (2#000000011001#, 12, 19,  1),
      (2#000000010111#, 12, 20,  1),
      (2#000000010110#, 12, 21,  1),
      --  13 prefix bits (+ 1 sign bit)
      (2#0000000011010#, 13,  0, 12),
      (2#0000000011001#, 13,  0, 13),
      (2#0000000011000#, 13,  0, 14),
      (2#0000000010111#, 13,  0, 15),
      (2#0000000010110#, 13,  1,  6),
      (2#0000000010101#, 13,  1,  7),
      (2#0000000010100#, 13,  2,  5),
      (2#0000000010011#, 13,  3,  4),
      (2#0000000010010#, 13,  5,  3),
      (2#0000000010001#, 13,  9,  2),
      (2#0000000010000#, 13, 10,  2),
      (2#0000000011111#, 13, 22,  1),
      (2#0000000011110#, 13, 23,  1),
      (2#0000000011101#, 13, 24,  1),
      (2#0000000011100#, 13, 25,  1),
      (2#0000000011011#, 13, 26,  1),
      --  14 prefix bits (+ 1 sign bit)
      (2#00000000011111#, 14,  0, 16),
      (2#00000000011110#, 14,  0, 17),
      (2#00000000011101#, 14,  0, 18),
      (2#00000000011100#, 14,  0, 19),
      (2#00000000011011#, 14,  0, 20),
      (2#00000000011010#, 14,  0, 21),
      (2#00000000011001#, 14,  0, 22),
      (2#00000000011000#, 14,  0, 23),
      (2#00000000010111#, 14,  0, 24),
      (2#00000000010110#, 14,  0, 25),
      (2#00000000010101#, 14,  0, 26),
      (2#00000000010100#, 14,  0, 27),
      (2#00000000010011#, 14,  0, 28),
      (2#00000000010010#, 14,  0, 29),
      (2#00000000010001#, 14,  0, 30),
      (2#00000000010000#, 14,  0, 31),
      --  15 prefix bits (+ 1 sign bit)
      (2#000000000011111#, 15,  1,  8),
      (2#000000000011110#, 15,  1,  9),
      (2#000000000011101#, 15,  1, 10),
      (2#000000000011100#, 15,  1, 11),
      (2#000000000011011#, 15,  1, 12),
      (2#000000000011010#, 15,  1, 13),
      (2#000000000011001#, 15,  1, 14),
      (2#000000000011000#, 15,  0, 32),
      (2#000000000010111#, 15,  0, 33),
      (2#000000000010110#, 15,  0, 34),
      (2#000000000010101#, 15,  0, 35),
      (2#000000000010100#, 15,  0, 36),
      (2#000000000010011#, 15,  0, 37),
      (2#000000000010010#, 15,  0, 38),
      (2#000000000010001#, 15,  0, 39),
      (2#000000000010000#, 15,  0, 40),
      --  16 prefix bits (+ 1 sign bit)
      (2#0000000000011111#, 16, 27,  1),
      (2#0000000000011110#, 16, 28,  1),
      (2#0000000000011101#, 16, 29,  1),
      (2#0000000000011100#, 16, 30,  1),
      (2#0000000000011011#, 16, 31,  1),
      (2#0000000000011010#, 16, 11,  2),
      (2#0000000000011001#, 16, 12,  2),
      (2#0000000000011000#, 16, 13,  2),
      (2#0000000000010111#, 16, 14,  2),
      (2#0000000000010110#, 16, 15,  2),
      (2#0000000000010101#, 16, 16,  2),
      (2#0000000000010100#, 16,  6,  3),
      (2#0000000000010011#, 16,  1, 15),
      (2#0000000000010010#, 16,  1, 16),
      (2#0000000000010001#, 16,  1, 17),
      (2#0000000000010000#, 16,  1, 18));

   procedure Parse_Header
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Header       : out BS_Header;
      Status       : out Status_Code)
   is
      Magic : U16;
      Q     : U16;
      Ver   : U16;
   begin
      Header := (others => <>);
      if Data'Length - Start_Offset < BS_Header_Size then
         Status := Truncated_Input;
         return;
      end if;

      Header.MDEC_Codes := PSX.Endian.Read_U16_LE (Data, Start_Offset);
      Magic             := PSX.Endian.Read_U16_LE (Data, Start_Offset + 2);
      Q                 := PSX.Endian.Read_U16_LE (Data, Start_Offset + 4);
      Ver               := PSX.Endian.Read_U16_LE (Data, Start_Offset + 6);

      if Magic /= BS_Magic then
         Status := Invalid_Header;
         return;
      end if;
      if Ver < 1 or else Ver > 3 then
         Status := Unsupported_Variant;
         return;
      end if;
      if Q > 63 then
         Status := Invalid_Header;
         return;
      end if;

      Header.Q_Scale := PSX.Video.MDEC.Quant_Scale_Type (Q);
      Header.Version := BS_Version_Type (Ver);
      Status         := Ok;
   end Parse_Header;

   --  Decode BS v3 differential DC magnitude using MPEG-1 Table B.12 (luma)
   --  or Table B.13 (chroma).
   procedure Read_V3_DC_Delta
     (R         : in out PSX.Bitstream.Reader;
      Data      : Byte_Array;
      Is_Chroma : Boolean;
      Delta_Val : out I32;
      Status    : out Status_Code)
     with Global => null,
          Pre    => Data'First = 0
                    and then R.Byte_Pos <= Data'Length
                    and then R.Bit_Cnt <= 64,
          Post   => R.Byte_Pos <= Data'Length
                    and then R.Bit_Cnt <= 64
   is
      Size : Natural;
      Bit  : U32;
      Raw  : U32;
      Half : U32;
      Full : U32;
   begin
      Delta_Val := 0;

      if not Is_Chroma then
         --  MPEG-1 Luma DC size VLC (Table B.12)
         PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
         if Status /= Ok then
            return;
         end if;
         if Bit = 0 then
            PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
            if Status /= Ok then
               return;
            end if;
            if Bit = 0 then
               Size := 1; -- 00
            else
               Size := 2; -- 01
            end if;
         else
            PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
            if Status /= Ok then
               return;
            end if;
            if Bit = 0 then
               PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
               if Status /= Ok then
                  return;
               end if;
               if Bit = 0 then
                  Size := 0; -- 100
               else
                  Size := 3; -- 101
               end if;
            else
               --  Count consecutive 1s starting after "11" -> 110=4, 1110=5, ..., 1111110=8
               Size := 4;
               loop
                  pragma Loop_Invariant (Size in 4 .. 8);
                  pragma Loop_Invariant (R.Byte_Pos <= Data'Length and then R.Bit_Cnt <= 64);
                  pragma Loop_Variant (Increases => Size);
                  PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
                  if Status /= Ok then
                     return;
                  end if;
                  exit when Bit = 0;
                  if Size = 8 then
                     Delta_Val := 0;
                     Status    := Corrupt_Bitstream;
                     return;
                  end if;
                  Size := Size + 1;
               end loop;
            end if;
         end if;
      else
         --  MPEG-1 Chroma DC size VLC (Table B.13): 00=0, 01=1, 10=2, 110=3, 1110=4, ...
         PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
         if Status /= Ok then
            return;
         end if;
         if Bit = 0 then
            PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
            if Status /= Ok then
               return;
            end if;
            Size := (if Bit = 0 then 0 else 1);
         else
            PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
            if Status /= Ok then
               return;
            end if;
            if Bit = 0 then
               Size := 2; -- 10
            else
               Size := 3;
               loop
                  pragma Loop_Invariant (Size in 3 .. 8);
                  pragma Loop_Invariant (R.Byte_Pos <= Data'Length and then R.Bit_Cnt <= 64);
                  pragma Loop_Variant (Increases => Size);
                  PSX.Bitstream.Read_Bits (R, Data, 1, Bit, Status);
                  if Status /= Ok then
                     return;
                  end if;
                  exit when Bit = 0;
                  if Size = 8 then
                     Delta_Val := 0;
                     Status    := Corrupt_Bitstream;
                     return;
                  end if;
                  Size := Size + 1;
               end loop;
            end if;
         end if;
      end if;

      if Size = 0 then
         Delta_Val := 0;
         Status    := Ok;
         return;
      end if;

      pragma Assert (Size in 1 .. 8);
      PSX.Bitstream.Read_Bits (R, Data, Size, Raw, Status);
      if Status /= Ok then
         return;
      end if;

      Half := U32 (2 ** (Size - 1));
      Full := U32 (2 ** Size - 1);
      if Raw < Half then
         Delta_Val := I32 (Raw) - I32 (Full);
      else
         Delta_Val := I32 (Raw);
      end if;
      Status := Ok;
   end Read_V3_DC_Delta;

   --  Decode a single 8x8 zig-zag coefficient block from the BS bitstream.
   procedure Decode_ZigZag_Block
     (R         : in out PSX.Bitstream.Reader;
      Data      : Byte_Array;
      Version   : BS_Version_Type;
      Is_Chroma : Boolean;
      Prev_DC   : in out I32;
      Coeffs    : out Block_Coeffs;
      Status    : out Status_Code)
     with Global => null,
          Pre    => Data'First = 0
                    and then R.Byte_Pos <= Data'Length
                    and then R.Bit_Cnt <= 64,
          Post   => R.Byte_Pos <= Data'Length
                    and then R.Bit_Cnt <= 64
   is
      DC_Val  : I32;
      K       : Natural := 0;
      Peek16  : U32;
      Avail   : Natural;
      Matched : Boolean;
      Run_Val : Natural;
      Lvl_Val : I32;
      Sign_B  : U32;
      Raw_Run : U32;
      Esc_Lvl : I32;
      Tmp_St  : Status_Code;
   begin
      Coeffs := (others => 0);

      --  1. Read DC coefficient
      if Version = 3 then
         Read_V3_DC_Delta (R, Data, Is_Chroma, DC_Val, Status);
         if Status /= Ok then
            return;
         end if;
         --  In BS v3, DC differentials have 8-bit MPEG-1 precision and must be
         --  multiplied by 4 to reach 10-bit signed PSX MDEC precision (-512..511),
         --  wrapping modulo 1024 exactly like PS1 DecDCTvlc hardware.
         if Prev_DC >= -512 and then Prev_DC <= 511
           and then DC_Val >= -255 and then DC_Val <= 255
         then
            DC_Val := Prev_DC + DC_Val * 4;
         else
            DC_Val := 0;
         end if;
         pragma Assert (DC_Val in -1532 .. 1531);
         DC_Val := ((DC_Val + 512) mod 1024) - 512;
         Prev_DC := DC_Val;
      else
         PSX.Bitstream.Read_Signed_Bits (R, Data, 10, DC_Val, Status);
         if Status /= Ok then
            return;
         end if;
      end if;
      Coeffs (0) := DC_Val;

      --  2. Read AC (run, level) VLC codes until EOB ("10")
      for AC_Step in 1 .. 65 loop
         pragma Loop_Invariant (K <= 64);
         pragma Loop_Invariant (R.Byte_Pos <= Data'Length and then R.Bit_Cnt <= 64);
         PSX.Bitstream.Refill (R, Data, 32);
         Avail := R.Bit_Cnt;
         if Avail < 2 then
            Status := Ok; -- Graceful end if padded at end of frame
            return;
         end if;

         --  Check EOB = "10" (2 bits)
         PSX.Bitstream.Peek_Bits (R, Data, 2, Peek16, Tmp_St);
         if Tmp_St /= Ok then
            Status := Ok;
            return;
         end if;
         if Peek16 = 2#10# then
            PSX.Bitstream.Skip_Bits (R, Data, 2, Status);
            return;
         end if;

         --  Check ESCAPE = "000001" (6 bits)
         Matched := False;
         if Avail >= 6 then
            PSX.Bitstream.Peek_Bits (R, Data, 6, Peek16, Tmp_St);
            if Tmp_St = Ok and then Peek16 = 2#000001# then
               PSX.Bitstream.Skip_Bits (R, Data, 6, Status);
               if Status /= Ok then
                  return;
               end if;
               PSX.Bitstream.Read_Bits (R, Data, 6, Raw_Run, Status);
               if Status /= Ok then
                  return;
               end if;
               PSX.Bitstream.Read_Signed_Bits (R, Data, 10, Esc_Lvl, Status);
               if Status /= Ok then
                  return;
               end if;
               if K <= 63 then
                  if Natural (Raw_Run) <= 63 - K then
                     K := K + 1 + Natural (Raw_Run);
                     if K <= 63 then
                        Coeffs (K) := Esc_Lvl;
                     end if;
                  else
                     K := 64;
                  end if;
               end if;
               Matched := True;
            end if;
         end if;

         if not Matched then
            --  Search AC VLC table
            Run_Val := 0;
            Lvl_Val := 0;

            for Idx in AC_VLC_Table'Range loop
               pragma Loop_Invariant (R.Byte_Pos <= Data'Length and then R.Bit_Cnt <= 64);
               declare
                  E : VLC_Entry renames AC_VLC_Table (Idx);
               begin
                  if Avail >= E.Bits + 1 then
                     PSX.Bitstream.Peek_Bits (R, Data, E.Bits, Peek16, Tmp_St);
                     if Tmp_St = Ok and then Peek16 = E.Code then
                        PSX.Bitstream.Skip_Bits (R, Data, E.Bits, Status);
                        if Status /= Ok then
                           return;
                        end if;
                        PSX.Bitstream.Read_Bits (R, Data, 1, Sign_B, Status);
                        if Status /= Ok then
                           return;
                        end if;
                        Run_Val := E.Run;
                        Lvl_Val := (if Sign_B = 1 then -E.Level else E.Level);
                        Matched := True;
                        exit;
                     end if;
                  end if;
               end;
            end loop;

            if not Matched then
               Status := Corrupt_Bitstream;
               return;
            end if;

            if K <= 63 then
               if Run_Val <= 63 - K then
                  K := K + 1 + Run_Val;
                  if K <= 63 then
                     Coeffs (K) := Lvl_Val;
                  end if;
               else
                  K := 64;
               end if;
            end if;
         end if;
      end loop;

      --  All 63 AC slots exceeded without an EOB ("10") terminator.
      Status := Corrupt_Bitstream;
   end Decode_ZigZag_Block;

   procedure Decode_Bitstream_RGB24
     (Bitstream_Data : Byte_Array;
      Start_Offset   : Natural;
      Byte_Len       : Natural;
      Header         : BS_Header;
      Width          : Video_Width;
      Height         : Video_Height;
      Q_Matrix       : Quant_Matrix;
      Chroma_Mode    : Chroma_Upsample_Mode;
      RGB_Out        : out Byte_Array;
      Status         : out Status_Code)
   is
      Req_Bytes : constant Natural := Width * Height * 3;
      MB_Cols   : constant Positive := (Width + 15) / 16;
      MB_Rows   : constant Positive := (Height + 15) / 16;
      R         : PSX.Bitstream.Reader;
      Prev_Y    : I32 := 0;
      Prev_Cb   : I32 := 0;
      Prev_Cr   : I32 := 0;
      MB        : Macroblock_Blocks;
      ZZ        : Block_Coeffs;
      Blk_St    : Status_Code;

      --  Sub-slice view anchored at 0 via copy-free offset or local slice:
      --  To keep Bitstream_Data'First = 0 cleanly in SPARK, track R.Byte_Pos
      --  starting at Start_Offset with end limit Start_Offset + Byte_Len.
      End_Offset : constant Natural := Start_Offset + Byte_Len;
   begin
      RGB_Out := (others => 0);
      if RGB_Out'Length < Req_Bytes then
         Status := Buffer_Too_Small;
         return;
      end if;
      if Byte_Len = 0 then
         Status := Truncated_Input;
         return;
      end if;

      PSX.Bitstream.Init (R, PSX.Bitstream.Word16_LE_MSB_First);
      R.Byte_Pos := Start_Offset;

      --  PSX MDEC emits macroblocks in COLUMN-MAJOR order (top-to-bottom, left-to-right)!
      for MB_Col in 0 .. MB_Cols - 1 loop
         pragma Loop_Invariant (R.Byte_Pos <= End_Offset and then R.Bit_Cnt <= 64);
         for MB_Row in 0 .. MB_Rows - 1 loop
            pragma Loop_Invariant (R.Byte_Pos <= End_Offset and then R.Bit_Cnt <= 64);
            if MB_Col < Max_MB_Cols and then MB_Row < Max_MB_Rows then
               --  Block 0: Cr
               Decode_ZigZag_Block
                 (R, Bitstream_Data (0 .. End_Offset - 1),
                  Header.Version, True, Prev_Cr, ZZ, Blk_St);
               if Blk_St /= Ok then
                  Status := Blk_St;
                  return;
               end if;
               PSX.Video.MDEC.Decode_Block (ZZ, Header.Q_Scale, Q_Matrix, MB.Cr);

               --  Block 1: Cb
               Decode_ZigZag_Block
                 (R, Bitstream_Data (0 .. End_Offset - 1),
                  Header.Version, True, Prev_Cb, ZZ, Blk_St);
               if Blk_St /= Ok then
                  Status := Blk_St;
                  return;
               end if;
               PSX.Video.MDEC.Decode_Block (ZZ, Header.Q_Scale, Q_Matrix, MB.Cb);

               --  Block 2: Y0 (top-left)
               Decode_ZigZag_Block
                 (R, Bitstream_Data (0 .. End_Offset - 1),
                  Header.Version, False, Prev_Y, ZZ, Blk_St);
               if Blk_St /= Ok then
                  Status := Blk_St;
                  return;
               end if;
               PSX.Video.MDEC.Decode_Block (ZZ, Header.Q_Scale, Q_Matrix, MB.Y0);

               --  Block 3: Y1 (top-right)
               Decode_ZigZag_Block
                 (R, Bitstream_Data (0 .. End_Offset - 1),
                  Header.Version, False, Prev_Y, ZZ, Blk_St);
               if Blk_St /= Ok then
                  Status := Blk_St;
                  return;
               end if;
               PSX.Video.MDEC.Decode_Block (ZZ, Header.Q_Scale, Q_Matrix, MB.Y1);

               --  Block 4: Y2 (bottom-left)
               Decode_ZigZag_Block
                 (R, Bitstream_Data (0 .. End_Offset - 1),
                  Header.Version, False, Prev_Y, ZZ, Blk_St);
               if Blk_St /= Ok then
                  Status := Blk_St;
                  return;
               end if;
               PSX.Video.MDEC.Decode_Block (ZZ, Header.Q_Scale, Q_Matrix, MB.Y2);

               --  Block 5: Y3 (bottom-right)
               Decode_ZigZag_Block
                 (R, Bitstream_Data (0 .. End_Offset - 1),
                  Header.Version, False, Prev_Y, ZZ, Blk_St);
               if Blk_St /= Ok then
                  Status := Blk_St;
                  return;
               end if;
               PSX.Video.MDEC.Decode_Block (ZZ, Header.Q_Scale, Q_Matrix, MB.Y3);

               if Chroma_Mode = Chroma_Bilinear then
                  PSX.Video.YCbCr.Stage_Macroblock_YCbCr420
                    (MB           => MB,
                     MB_Col       => MB_Col,
                     MB_Row       => MB_Row,
                     Frame_Width  => Width,
                     Frame_Height => Height,
                     Frame_Buf    => RGB_Out);
               else
                  PSX.Video.YCbCr.Blit_Macroblock_RGB24
                    (MB           => MB,
                     MB_Col       => MB_Col,
                     MB_Row       => MB_Row,
                     Frame_Width  => Width,
                     Frame_Height => Height,
                     Mode         => Chroma_Mode,
                     RGB_Frame    => RGB_Out);
               end if;
            end if;
         end loop;
      end loop;

      if Chroma_Mode = Chroma_Bilinear then
         PSX.Video.YCbCr.Convert_Staged_YCbCr_Bilinear_RGB24
           (Frame_Width  => Width,
            Frame_Height => Height,
            Frame_Buf    => RGB_Out);
      end if;

      Status := Ok;
   end Decode_Bitstream_RGB24;

   procedure Decode_Frame_RGB24
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Byte_Len     : Natural;
      Width        : Video_Width;
      Height       : Video_Height;
      Q_Matrix     : Quant_Matrix;
      Chroma_Mode  : Chroma_Upsample_Mode;
      RGB_Out      : out Byte_Array;
      Status       : out Status_Code)
   is
      Hdr : BS_Header;
   begin
      RGB_Out := (others => 0);
      if Byte_Len < BS_Header_Size then
         Status := Truncated_Input;
         return;
      end if;

      Parse_Header (Data, Start_Offset, Hdr, Status);
      if Status /= Ok then
         return;
      end if;

      Decode_Bitstream_RGB24
        (Bitstream_Data => Data,
         Start_Offset   => Start_Offset + BS_Header_Size,
         Byte_Len       => Byte_Len - BS_Header_Size,
         Header         => Hdr,
         Width          => Width,
         Height         => Height,
         Q_Matrix       => Q_Matrix,
         Chroma_Mode    => Chroma_Mode,
         RGB_Out        => RGB_Out,
         Status         => Status);
   end Decode_Frame_RGB24;

end PSX.Video.BS;
