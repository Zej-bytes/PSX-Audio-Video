with PSX.Endian;

package body PSX.Output.PNG
  with SPARK_Mode => On
is
   Max_Deflate_Block : constant := 65535;
   Max_LZ_Distance   : constant := 32768;
   Max_LZ_Match      : constant := 258;
   Adler_Mod         : constant U32 := 65521;

   function Bytes_Per_Pixel (Mode : PNG_Color_Mode) return Positive is
     (case Mode is
        when Color_RGB24  => 3,
        when Color_RGBA32 => 4)
     with Global => null;

   function Max_Encoded_Size
     (Width  : PSX.Image.Image_Dim;
      Height : PSX.Image.Image_Dim;
      Mode   : PNG_Color_Mode) return Positive
   is
      BPP        : constant Positive := Bytes_Per_Pixel (Mode);
      Raw_Bytes  : constant Natural  := (1 + Width * BPP) * Height;
      Num_Blocks : constant Positive := (Raw_Bytes / Max_Deflate_Block) + 1;
      Zlib_Bytes : constant Positive := 2 + Raw_Bytes + Num_Blocks * 5 + 4;
   begin
      --  8 (sig) + 25 (IHDR) + 12 (IDAT framing) + Zlib_Bytes + 12 (IEND)
      return 8 + 25 + 12 + Zlib_Bytes + 12;
   end Max_Encoded_Size;

   function CRC32 (Data : Byte_Array; Start_Idx : Natural; Len : Natural) return U32 is
      C : U32 := 16#FFFF_FFFF#;
   begin
      for I in 0 .. Len - 1 loop
         C := C xor U32 (Data (Start_Idx + I));
         for Bit in 0 .. 7 loop
            if (C and 1) /= 0 then
               C := Shift_Right (C, 1) xor 16#EDB8_8320#;
            else
               C := Shift_Right (C, 1);
            end if;
         end loop;
      end loop;
      return C xor 16#FFFF_FFFF#;
   end CRC32;

   procedure Append_Byte
     (Out_Buf : in out Byte_Array;
      Pos     : in out Natural;
      B       : U8)
     with Global => null,
          Pre    => Out_Buf'First = 0
                    and then Pos < Out_Buf'Length,
          Post   => Pos = Pos'Old + 1
   is
   begin
      Out_Buf (Pos) := B;
      Pos := Pos + 1;
   end Append_Byte;

   subtype Bit_Width is Positive range 1 .. 15;
   subtype Match_Len_Range is Positive range 3 .. Max_LZ_Match;
   subtype Match_Dist_Range is Positive range 1 .. Max_LZ_Distance;

   function Reverse_Bits (Code : U32; Width : Bit_Width) return U32
     with Global => null
   is
      Src : U32 := Code;
      Res : U32 := 0;
   begin
      for I in 1 .. Width loop
         Res := Shift_Left (Res, 1) or (Src and 1);
         Src := Shift_Right (Src, 1);
      end loop;
      return Res;
   end Reverse_Bits;

   type Len_Table_Entry is record
      Base  : Match_Len_Range;
      Extra : Natural range 0 .. 5;
   end record;

   type Len_Table_Type is array (Natural range 0 .. 28) of Len_Table_Entry;

   Len_Table : constant Len_Table_Type :=
     (0  => (3, 0),   1  => (4, 0),   2  => (5, 0),   3  => (6, 0),
      4  => (7, 0),   5  => (8, 0),   6  => (9, 0),   7  => (10, 0),
      8  => (11, 1),  9  => (13, 1),  10 => (15, 1),  11 => (17, 1),
      12 => (19, 2),  13 => (23, 2),  14 => (27, 2),  15 => (31, 2),
      16 => (35, 3),  17 => (43, 3),  18 => (51, 3),  19 => (59, 3),
      20 => (67, 4),  21 => (83, 4),  22 => (99, 4),  23 => (115, 4),
      24 => (131, 5), 25 => (163, 5), 26 => (195, 5), 27 => (227, 5),
      28 => (258, 0));

   type Dist_Table_Entry is record
      Base  : Match_Dist_Range;
      Extra : Natural range 0 .. 13;
   end record;

   type Dist_Table_Type is array (Natural range 0 .. 29) of Dist_Table_Entry;

   Dist_Table : constant Dist_Table_Type :=
     (0  => (1, 0),      1  => (2, 0),      2  => (3, 0),      3  => (4, 0),
      4  => (5, 1),      5  => (7, 1),      6  => (9, 2),      7  => (13, 2),
      8  => (17, 3),     9  => (25, 3),     10 => (33, 4),     11 => (49, 4),
      12 => (65, 5),     13 => (97, 5),     14 => (129, 6),    15 => (193, 6),
      16 => (257, 7),    17 => (385, 7),    18 => (513, 8),    19 => (769, 8),
      20 => (1025, 9),   21 => (1537, 9),   22 => (2049, 10),  23 => (3073, 10),
      24 => (4097, 11),  25 => (6145, 11),  26 => (8193, 12),  27 => (12289, 12),
      28 => (16385, 13), 29 => (24577, 13));

   type Bit_Writer is record
      Pos        : Natural := 0;
      Limit      : Natural := 0;
      Bit_Buf    : U32     := 0;
      Bit_Cnt    : Natural range 0 .. 24 := 0;
      Overflowed : Boolean := False;
   end record;

   procedure Put_Bits
     (BW      : in out Bit_Writer;
      Out_Buf : in out Byte_Array;
      Val     : U32;
      Count   : Bit_Width)
     with Global => null,
          Pre    => Out_Buf'First = 0
                    and then BW.Limit <= Out_Buf'Length
                    and then BW.Pos <= BW.Limit
                    and then BW.Bit_Cnt <= 7,
          Post   => BW.Limit = BW.Limit'Old
                    and then BW.Pos >= BW.Pos'Old
                    and then BW.Pos <= BW.Limit
                    and then BW.Bit_Cnt <= 7
   is
      Masked : constant U32 := Val and (Shift_Left (U32 (1), Count) - 1);
   begin
      if BW.Overflowed then
         return;
      end if;
      BW.Bit_Buf := BW.Bit_Buf or Shift_Left (Masked, BW.Bit_Cnt);
      BW.Bit_Cnt := BW.Bit_Cnt + Count;
      while BW.Bit_Cnt >= 8 loop
         pragma Loop_Invariant (BW.Pos >= BW.Pos'Loop_Entry);
         pragma Loop_Invariant (BW.Pos <= BW.Limit);
         pragma Loop_Invariant (BW.Bit_Cnt <= 22);
         pragma Loop_Variant (Decreases => BW.Bit_Cnt);
         if BW.Pos < BW.Limit then
            Out_Buf (BW.Pos) := U8 (BW.Bit_Buf and 16#FF#);
            BW.Pos     := BW.Pos + 1;
            BW.Bit_Buf := Shift_Right (BW.Bit_Buf, 8);
            BW.Bit_Cnt := BW.Bit_Cnt - 8;
         else
            BW.Overflowed := True;
            BW.Bit_Buf    := 0;
            BW.Bit_Cnt    := 0;
            exit;
         end if;
      end loop;
   end Put_Bits;

   procedure Emit_Fixed_Sym
     (BW      : in out Bit_Writer;
      Out_Buf : in out Byte_Array;
      Sym     : Natural)
     with Global => null,
          Pre    => Sym <= 285
                    and then Out_Buf'First = 0
                    and then BW.Limit <= Out_Buf'Length
                    and then BW.Pos <= BW.Limit
                    and then BW.Bit_Cnt <= 7,
          Post   => BW.Limit = BW.Limit'Old
                    and then BW.Pos >= BW.Pos'Old
                    and then BW.Pos <= BW.Limit
                    and then BW.Bit_Cnt <= 7
   is
   begin
      if Sym <= 143 then
         Put_Bits (BW, Out_Buf, Reverse_Bits (U32 (48 + Sym), 8), 8);
      elsif Sym <= 255 then
         Put_Bits (BW, Out_Buf, Reverse_Bits (U32 (400 + (Sym - 144)), 9), 9);
      elsif Sym <= 279 then
         Put_Bits (BW, Out_Buf, Reverse_Bits (U32 (Sym - 256), 7), 7);
      else
         Put_Bits (BW, Out_Buf, Reverse_Bits (U32 (192 + (Sym - 280)), 8), 8);
      end if;
   end Emit_Fixed_Sym;

   procedure Emit_Match
     (BW      : in out Bit_Writer;
      Out_Buf : in out Byte_Array;
      Len     : Match_Len_Range;
      Dist    : Match_Dist_Range)
     with Global => null,
          Pre    => Out_Buf'First = 0
                    and then BW.Limit <= Out_Buf'Length
                    and then BW.Pos <= BW.Limit
                    and then BW.Bit_Cnt <= 7,
          Post   => BW.Limit = BW.Limit'Old
                    and then BW.Pos >= BW.Pos'Old
                    and then BW.Pos <= BW.Limit
                    and then BW.Bit_Cnt <= 7
   is
      L_Idx : Natural range 0 .. 28 := 0;
      D_Idx : Natural range 0 .. 29 := 0;
   begin
      for I in 0 .. 28 loop
         pragma Loop_Invariant (Len >= Len_Table (L_Idx).Base);
         if Len >= Len_Table (I).Base then
            L_Idx := I;
         end if;
      end loop;

      Emit_Fixed_Sym (BW, Out_Buf, 257 + L_Idx);
      if Len_Table (L_Idx).Extra > 0 then
         Put_Bits (BW, Out_Buf, U32 (Len - Len_Table (L_Idx).Base), Len_Table (L_Idx).Extra);
      end if;

      for I in 0 .. 29 loop
         pragma Loop_Invariant (Dist >= Dist_Table (D_Idx).Base);
         if Dist >= Dist_Table (I).Base then
            D_Idx := I;
         end if;
      end loop;

      Put_Bits (BW, Out_Buf, Reverse_Bits (U32 (D_Idx), 5), 5);
      if Dist_Table (D_Idx).Extra > 0 then
         Put_Bits (BW, Out_Buf, U32 (Dist - Dist_Table (D_Idx).Base), Dist_Table (D_Idx).Extra);
      end if;
   end Emit_Match;

   --  Compute byte Idx of the PNG Sub-filtered (filter type 1) scanline stream
   --  directly from Pixels with zero scratch memory.
   function Sub_Filtered_Byte
     (Pixels : Byte_Array;
      Width  : PSX.Image.Image_Dim;
      Height : PSX.Image.Image_Dim;
      BPP    : Positive;
      Idx    : Natural) return U8
     with Global => null,
          Pre    => Pixels'First = 0
                    and then BPP in 3 .. 4
                    and then Pixels'Length >= Width * Height * BPP
                    and then Idx < (1 + Width * BPP) * Height
   is
      Pix_Row_Bytes  : constant Positive := Width * BPP;
      Scanline_Bytes : constant Positive := 1 + Pix_Row_Bytes;
      Row            : constant Natural  := Idx / Scanline_Bytes;
      Col            : constant Natural  := Idx mod Scanline_Bytes;
   begin
      if Col = 0 then
         return 1; -- PNG Filter Type 1 (Sub)
      end if;
      declare
         Pix_Col : constant Natural := Col - 1;
         Row_Off : constant Natural := Row * Pix_Row_Bytes;
         Cur_Idx : constant Natural := Row_Off + Pix_Col;
         Cur_Val : U8;
      begin
         pragma Assert (Row <= Height - 1);
         pragma Assert (Pix_Col <= Pix_Row_Bytes - 1);
         pragma Assert (Row_Off <= (Height - 1) * Pix_Row_Bytes);
         pragma Assert (Cur_Idx < Height * Pix_Row_Bytes);
         Cur_Val := Pixels (Cur_Idx);
         if Pix_Col < BPP then
            return Cur_Val;
         else
            return Cur_Val - Pixels (Cur_Idx - BPP);
         end if;
      end;
   end Sub_Filtered_Byte;

   procedure Emit_Compressed_Stream
     (Pixels     : Byte_Array;
      Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      BPP        : Positive;
      Out_Buf    : in out Byte_Array;
      Start_Pos  : Natural;
      Limit_Pos  : Natural;
      End_Pos    : out Natural;
      S1         : out U32;
      S2         : out U32;
      Overflowed : out Boolean)
     with Global => null,
          Pre    => Pixels'First = 0
                    and then Out_Buf'First = 0
                    and then BPP in 3 .. 4
                    and then Pixels'Length >= Width * Height * BPP
                    and then Limit_Pos <= Out_Buf'Length
                    and then Start_Pos <= Limit_Pos,
          Post   => End_Pos >= Start_Pos
                    and then End_Pos <= Limit_Pos
   is
      Pix_Row_Bytes  : constant Positive := Width * BPP;
      Scanline_Bytes : constant Positive := 1 + Pix_Row_Bytes;
      Raw_Total      : constant Natural  := Scanline_Bytes * Height;
      type Cand_Array is array (1 .. 4) of Positive;
      Candidates     : constant Cand_Array := (1, BPP, 2 * BPP, Scanline_Bytes);
      BW             : Bit_Writer :=
        (Pos => Start_Pos, Limit => Limit_Pos, Bit_Buf => 0, Bit_Cnt => 0, Overflowed => False);
      Idx            : Natural := 0;
   begin
      S1 := 1;
      S2 := 0;

      --  BFINAL=1, BTYPE=01 -> 3-bit LSB-first header = 2#011# = 3.
      Put_Bits (BW, Out_Buf, 3, 3);

      while Idx < Raw_Total and then not BW.Overflowed loop
         pragma Loop_Invariant (BW.Limit = Limit_Pos);
         pragma Loop_Invariant (BW.Pos >= Start_Pos);
         pragma Loop_Invariant (BW.Pos <= Limit_Pos);
         pragma Loop_Invariant (BW.Bit_Cnt <= 7);
         pragma Loop_Variant (Increases => Idx);

         declare
            Max_M     : constant Natural := Natural'Min (Max_LZ_Match, Raw_Total - Idx);
            Best_Len  : Natural := 0;
            Best_Dist : Match_Dist_Range := 1;
         begin
            if Max_M >= 3 then
               for C in Candidates'Range loop
                  pragma Loop_Invariant (Best_Len <= Max_M);
                  declare
                     D : constant Positive := Candidates (C);
                     M : Natural := 0;
                  begin
                     if D <= Max_LZ_Distance and then D <= Idx then
                        while M < Max_M loop
                           pragma Loop_Invariant (M < Max_M);
                           pragma Loop_Variant (Increases => M);
                           exit when Sub_Filtered_Byte (Pixels, Width, Height, BPP, Idx + M)
                                  /= Sub_Filtered_Byte (Pixels, Width, Height, BPP, Idx - D + M);
                           M := M + 1;
                        end loop;
                        if M >= 3 and then M > Best_Len then
                           Best_Len  := M;
                           Best_Dist := D;
                           exit when Best_Len = Max_M;
                        end if;
                     end if;
                  end;
               end loop;
            end if;

            if Best_Len >= 3 then
               Emit_Match (BW, Out_Buf, Best_Len, Best_Dist);
               for K in 0 .. Best_Len - 1 loop
                  declare
                     FB : constant U8 := Sub_Filtered_Byte (Pixels, Width, Height, BPP, Idx + K);
                  begin
                     S1 := (S1 + U32 (FB)) mod Adler_Mod;
                     S2 := (S2 + S1) mod Adler_Mod;
                  end;
               end loop;
               Idx := Idx + Best_Len;
            else
               declare
                  FB : constant U8 := Sub_Filtered_Byte (Pixels, Width, Height, BPP, Idx);
               begin
                  Emit_Fixed_Sym (BW, Out_Buf, Natural (FB));
                  S1 := (S1 + U32 (FB)) mod Adler_Mod;
                  S2 := (S2 + S1) mod Adler_Mod;
               end;
               Idx := Idx + 1;
            end if;
         end;
      end loop;

      if not BW.Overflowed then
         Emit_Fixed_Sym (BW, Out_Buf, 256);
         if not BW.Overflowed and then BW.Bit_Cnt > 0 then
            if BW.Pos < BW.Limit then
               Out_Buf (BW.Pos) := U8 (BW.Bit_Buf and 16#FF#);
               BW.Pos := BW.Pos + 1;
            else
               BW.Overflowed := True;
            end if;
         end if;
      end if;

      End_Pos    := BW.Pos;
      Overflowed := BW.Overflowed;
   end Emit_Compressed_Stream;

   procedure Emit_Stored_Byte
     (Out_Buf       : in out Byte_Array;
      Pos           : in out Natural;
      Remaining_Raw : in out Natural;
      Block_Left    : in out Natural;
      S1            : in out U32;
      S2            : in out U32;
      B             : U8)
     with Global => null,
          Pre    => Out_Buf'First = 0
                    and then Remaining_Raw > 0
                    and then Out_Buf'Length >= 6
                    and then Pos <= Out_Buf'Length - 6,
          Post   => Pos >= Pos'Old + 1
                    and then Pos <= Out_Buf'Length
   is
      Blk_Len  : Natural;
      Is_Final : U8;
      Len_U16  : U16;
      NLen_U16 : U16;
   begin
      if Block_Left = 0 then
         Blk_Len  := Natural'Min (Remaining_Raw, Max_Deflate_Block);
         Is_Final := (if Blk_Len = Remaining_Raw then 1 else 0);
         Len_U16  := U16 (Blk_Len);
         NLen_U16 := not Len_U16;
         Append_Byte (Out_Buf, Pos, Is_Final);
         Append_Byte (Out_Buf, Pos, U8 (Len_U16 and 16#FF#));
         Append_Byte (Out_Buf, Pos, U8 (Shift_Right (Len_U16, 8) and 16#FF#));
         Append_Byte (Out_Buf, Pos, U8 (NLen_U16 and 16#FF#));
         Append_Byte (Out_Buf, Pos, U8 (Shift_Right (NLen_U16, 8) and 16#FF#));
         Block_Left := Blk_Len;
      end if;

      Append_Byte (Out_Buf, Pos, B);
      Block_Left    := Block_Left - 1;
      Remaining_Raw := Remaining_Raw - 1;

      S1 := (S1 + U32 (B)) mod Adler_Mod;
      S2 := (S2 + S1) mod Adler_Mod;
   end Emit_Stored_Byte;

   procedure Encode
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      Mode       : PNG_Color_Mode;
      Pixels     : Byte_Array;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
   is
      BPP              : constant Positive := Bytes_Per_Pixel (Mode);
      Pix_Row_Bytes    : constant Positive := Width * BPP;
      Scanline_Bytes   : constant Positive := 1 + Pix_Row_Bytes;
      Raw_Total        : constant Natural  := Scanline_Bytes * Height;
      Req_Out          : constant Positive := Max_Encoded_Size (Width, Height, Mode);
      Pos              : Natural;
      IDAT_Len_Pos     : Natural;
      IDAT_Type_Pos    : Natural;
      Zlib_Data_Start  : Natural;
      Stored_Limit     : Natural;
      S1               : U32;
      S2               : U32;
      Overflowed       : Boolean;
      Remaining_Raw    : Natural;
      Block_Left       : Natural;
      IHDR_CRC         : U32;
      IDAT_CRC         : U32;
      IEND_CRC         : U32;
      IDAT_Payload_Len : Natural;
   begin
      Out_Buf    := (others => 0);
      Bytes_Used := 0;

      if Pixels'Length < Width * Height * BPP then
         Status := Truncated_Input;
         return;
      end if;
      if Out_Buf'Length < Req_Out then
         Status := Buffer_Too_Small;
         return;
      end if;

      --  1. PNG 8-byte signature
      Out_Buf (0) := 137; Out_Buf (1) := 80; Out_Buf (2) := 78; Out_Buf (3) := 71;
      Out_Buf (4) := 13;  Out_Buf (5) := 10; Out_Buf (6) := 26; Out_Buf (7) := 10;
      Pos := 8;

      --  2. IHDR chunk (13-byte payload)
      PSX.Endian.Write_U32_BE (Out_Buf, Pos, 13);
      Pos := Pos + 4;
      Out_Buf (Pos)     := Character'Pos ('I');
      Out_Buf (Pos + 1) := Character'Pos ('H');
      Out_Buf (Pos + 2) := Character'Pos ('D');
      Out_Buf (Pos + 3) := Character'Pos ('R');
      PSX.Endian.Write_U32_BE (Out_Buf, Pos + 4, U32 (Width));
      PSX.Endian.Write_U32_BE (Out_Buf, Pos + 8, U32 (Height));
      Out_Buf (Pos + 12) := 8; -- 8 bits/channel
      Out_Buf (Pos + 13) := (if Mode = Color_RGBA32 then 6 else 2);
      Out_Buf (Pos + 14) := 0; -- deflate
      Out_Buf (Pos + 15) := 0; -- adaptive filter
      Out_Buf (Pos + 16) := 0; -- no interlace
      IHDR_CRC := CRC32 (Out_Buf, Pos, 17);
      Pos := Pos + 17;
      PSX.Endian.Write_U32_BE (Out_Buf, Pos, IHDR_CRC);
      Pos := Pos + 4;

      --  3. IDAT chunk header (length backpatched after zlib stream)
      IDAT_Len_Pos := Pos;
      Pos := Pos + 4;
      IDAT_Type_Pos := Pos;
      Out_Buf (Pos)     := Character'Pos ('I');
      Out_Buf (Pos + 1) := Character'Pos ('D');
      Out_Buf (Pos + 2) := Character'Pos ('A');
      Out_Buf (Pos + 3) := Character'Pos ('T');
      Pos := Pos + 4;

      --  Zlib header: CMF=0x78 (deflate, 32K window), FLG=0x01 (check bits valid)
      Append_Byte (Out_Buf, Pos, 16#78#);
      Append_Byte (Out_Buf, Pos, 16#01#);
      Zlib_Data_Start := Pos;
      Stored_Limit    := Out_Buf'Length - 20;

      Emit_Compressed_Stream
        (Pixels     => Pixels,
         Width      => Width,
         Height     => Height,
         BPP        => BPP,
         Out_Buf    => Out_Buf,
         Start_Pos  => Zlib_Data_Start,
         Limit_Pos  => Stored_Limit,
         End_Pos    => Pos,
         S1         => S1,
         S2         => S2,
         Overflowed => Overflowed);

      --  Fallback to uncompressed RFC 1951 stored blocks if data was incompressible
      if Overflowed then
         Pos           := Zlib_Data_Start;
         S1            := 1;
         S2            := 0;
         Remaining_Raw := Raw_Total;
         Block_Left    := 0;

         for Y in 0 .. Height - 1 loop
            pragma Loop_Invariant (Pos >= IDAT_Type_Pos + 4);
            pragma Loop_Invariant (Pos <= Out_Buf'Length);
            if Remaining_Raw > 0 and then Pos <= Out_Buf'Length - 6 then
               Emit_Stored_Byte (Out_Buf, Pos, Remaining_Raw, Block_Left, S1, S2, 0);
            else
               Status := Buffer_Too_Small;
               return;
            end if;

            declare
               Row_Start : constant Natural := Y * Pix_Row_Bytes;
            begin
               pragma Assert (Row_Start <= (Height - 1) * Pix_Row_Bytes);
               for X in 0 .. Pix_Row_Bytes - 1 loop
                  pragma Loop_Invariant (Pos >= IDAT_Type_Pos + 4);
                  pragma Loop_Invariant (Pos <= Out_Buf'Length);
                  if Remaining_Raw > 0 and then Pos <= Out_Buf'Length - 6 then
                     Emit_Stored_Byte
                       (Out_Buf, Pos, Remaining_Raw, Block_Left, S1, S2, Pixels (Row_Start + X));
                  else
                     Status := Buffer_Too_Small;
                     return;
                  end if;
               end loop;
            end;
         end loop;
      end if;

      --  Zlib Adler-32 trailer (big-endian)
      if Pos > Out_Buf'Length - 20 then
         Status := Buffer_Too_Small;
         return;
      end if;
      PSX.Endian.Write_U32_BE (Out_Buf, Pos, Shift_Left (S2, 16) or S1);
      Pos := Pos + 4;

      IDAT_Payload_Len := Pos - (IDAT_Type_Pos + 4);
      PSX.Endian.Write_U32_BE (Out_Buf, IDAT_Len_Pos, U32 (IDAT_Payload_Len));
      IDAT_CRC := CRC32 (Out_Buf, IDAT_Type_Pos, 4 + IDAT_Payload_Len);
      PSX.Endian.Write_U32_BE (Out_Buf, Pos, IDAT_CRC);
      Pos := Pos + 4;

      --  4. IEND chunk
      PSX.Endian.Write_U32_BE (Out_Buf, Pos, 0);
      Pos := Pos + 4;
      Out_Buf (Pos)     := Character'Pos ('I');
      Out_Buf (Pos + 1) := Character'Pos ('E');
      Out_Buf (Pos + 2) := Character'Pos ('N');
      Out_Buf (Pos + 3) := Character'Pos ('D');
      IEND_CRC := CRC32 (Out_Buf, Pos, 4);
      Pos := Pos + 4;
      PSX.Endian.Write_U32_BE (Out_Buf, Pos, IEND_CRC);
      Pos := Pos + 4;

      Bytes_Used := Pos;
      Status     := Ok;
   end Encode;

end PSX.Output.PNG;
