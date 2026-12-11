with PSX.Endian;

package body PSX.Output.PNG
  with SPARK_Mode => On
is
   Max_Deflate_Block : constant := 65535;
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

   procedure Encode
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      Mode       : PNG_Color_Mode;
      Pixels     : Byte_Array;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
   is
      BPP            : constant Positive := Bytes_Per_Pixel (Mode);
      Pix_Row_Bytes  : constant Positive := Width * BPP;
      Scanline_Bytes : constant Positive := 1 + Pix_Row_Bytes;
      Raw_Total      : constant Natural  := Scanline_Bytes * Height;
      Req_Out        : constant Positive := Max_Encoded_Size (Width, Height, Mode);
      Pos            : Natural;

      IDAT_Len_Pos   : Natural;
      IDAT_Type_Pos  : Natural;
      S1             : U32 := 1;
      S2             : U32 := 0;

      --  Track current deflate stored block header
      Remaining_Raw  : Natural := Raw_Total;
      Block_Left     : Natural := 0;

      procedure Emit_Deflate_Byte (B : U8)
        with Global => (In_Out => (Out_Buf, Pos, Remaining_Raw, Block_Left, S1, S2)),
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
      end Emit_Deflate_Byte;

      IHDR_CRC : U32;
      IDAT_CRC : U32;
      IEND_CRC : U32;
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

      for Y in 0 .. Height - 1 loop
         pragma Loop_Invariant (Pos >= IDAT_Type_Pos + 4);
         pragma Loop_Invariant (Pos <= Out_Buf'Length);
         --  Filter byte 0 (None)
         if Remaining_Raw > 0 and then Pos <= Out_Buf'Length - 6 then
            Emit_Deflate_Byte (0);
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
                  Emit_Deflate_Byte (Pixels (Row_Start + X));
               else
                  Status := Buffer_Too_Small;
                  return;
               end if;
            end loop;
         end;
      end loop;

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