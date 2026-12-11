with PSX.Endian;

package body PSX.Output.BMP
  with SPARK_Mode => On
is
   procedure Write_BMP_Header
     (Out_Buf    : in out Byte_Array;
      Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      BPP        : U16;
      Pixel_Size : U32)
     with Global => null,
          Pre    => Out_Buf'First = 0
                    and then Out_Buf'Length >= BMP_Header_Size
                    and then Pixel_Size <= U32'Last - BMP_Header_Size
   is
      File_Size : constant U32 := BMP_Header_Size + Pixel_Size;
   begin
      --  BITMAPFILEHEADER (14 bytes)
      Out_Buf (0) := Character'Pos ('B');
      Out_Buf (1) := Character'Pos ('M');
      PSX.Endian.Write_U32_LE (Out_Buf, 2, File_Size);
      PSX.Endian.Write_U32_LE (Out_Buf, 6, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 10, BMP_Header_Size);

      --  BITMAPINFOHEADER (40 bytes)
      PSX.Endian.Write_U32_LE (Out_Buf, 14, 40);
      PSX.Endian.Write_U32_LE (Out_Buf, 18, U32 (Width));
      PSX.Endian.Write_U32_LE (Out_Buf, 22, U32 (Height)); -- positive = bottom-up
      PSX.Endian.Write_U16_LE (Out_Buf, 26, 1);            -- planes
      PSX.Endian.Write_U16_LE (Out_Buf, 28, BPP);
      PSX.Endian.Write_U32_LE (Out_Buf, 30, 0);            -- BI_RGB
      PSX.Endian.Write_U32_LE (Out_Buf, 34, Pixel_Size);
      PSX.Endian.Write_U32_LE (Out_Buf, 38, 2835);         -- 72 DPI X
      PSX.Endian.Write_U32_LE (Out_Buf, 42, 2835);         -- 72 DPI Y
      PSX.Endian.Write_U32_LE (Out_Buf, 46, 0);
      PSX.Endian.Write_U32_LE (Out_Buf, 50, 0);
   end Write_BMP_Header;

   procedure Encode_RGBA
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      RGBA       : Byte_Array;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
   is
      Pix_Bytes : constant Natural := Width * Height * 4;
      Total     : constant Natural := BMP_Header_Size + Pix_Bytes;
   begin
      Out_Buf    := (others => 0);
      Bytes_Used := 0;

      if RGBA'Length < Pix_Bytes then
         Status := Truncated_Input;
         return;
      end if;
      if Out_Buf'Length < Total then
         Status := Buffer_Too_Small;
         return;
      end if;

      Write_BMP_Header (Out_Buf, Width, Height, 32, U32 (Pix_Bytes));

      for Y in 0 .. Height - 1 loop
         declare
            Src_Row : constant Natural := (Height - 1 - Y) * Width * 4;
            Dst_Row : constant Natural := BMP_Header_Size + Y * Width * 4;
         begin
            for X in 0 .. Width - 1 loop
               declare
                  S : constant Natural := Src_Row + X * 4;
                  D : constant Natural := Dst_Row + X * 4;
               begin
                  Out_Buf (D)     := RGBA (S + 2); -- B
                  Out_Buf (D + 1) := RGBA (S + 1); -- G
                  Out_Buf (D + 2) := RGBA (S);     -- R
                  Out_Buf (D + 3) := RGBA (S + 3); -- A
               end;
            end loop;
         end;
      end loop;

      Bytes_Used := Total;
      Status     := Ok;
   end Encode_RGBA;

   procedure Encode_RGB
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      RGB        : Byte_Array;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
   is
      Stride    : constant Positive := Row_Stride_24 (Width);
      Pix_Bytes : constant Natural  := Stride * Height;
      Total     : constant Natural  := BMP_Header_Size + Pix_Bytes;
      In_Bytes  : constant Natural  := Width * Height * 3;
   begin
      Out_Buf    := (others => 0);
      Bytes_Used := 0;

      if RGB'Length < In_Bytes then
         Status := Truncated_Input;
         return;
      end if;
      if Out_Buf'Length < Total then
         Status := Buffer_Too_Small;
         return;
      end if;

      Write_BMP_Header (Out_Buf, Width, Height, 24, U32 (Pix_Bytes));

      for Y in 0 .. Height - 1 loop
         declare
            Src_Row : constant Natural := (Height - 1 - Y) * Width * 3;
            Dst_Row : constant Natural := BMP_Header_Size + Y * Stride;
         begin
            for X in 0 .. Width - 1 loop
               declare
                  S : constant Natural := Src_Row + X * 3;
                  D : constant Natural := Dst_Row + X * 3;
               begin
                  Out_Buf (D)     := RGB (S + 2); -- B
                  Out_Buf (D + 1) := RGB (S + 1); -- G
                  Out_Buf (D + 2) := RGB (S);     -- R
               end;
            end loop;
         end;
      end loop;

      Bytes_Used := Total;
      Status     := Ok;
   end Encode_RGB;

end PSX.Output.BMP;