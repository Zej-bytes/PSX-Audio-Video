with PSX.Image;

package PSX.Output.BMP
  with SPARK_Mode => On
is
   BMP_Header_Size : constant := 54; -- 14-byte BITMAPFILEHEADER + 40-byte BITMAPINFOHEADER

   function Row_Stride_24 (Width : PSX.Image.Image_Dim) return Positive
     with Global  => null,
          Depends => (Row_Stride_24'Result => Width);

   function Row_Stride_24 (Width : PSX.Image.Image_Dim) return Positive is
     (((Width * 3 + 3) / 4) * 4);

   function Encoded_Size_32 (Width, Height : PSX.Image.Image_Dim) return Positive
     with Global  => null,
          Depends => (Encoded_Size_32'Result => (Width, Height));

   function Encoded_Size_32 (Width, Height : PSX.Image.Image_Dim) return Positive is
     (BMP_Header_Size + Width * Height * 4);

   function Encoded_Size_24 (Width, Height : PSX.Image.Image_Dim) return Positive
     with Global  => null,
          Depends => (Encoded_Size_24'Result => (Width, Height));

   function Encoded_Size_24 (Width, Height : PSX.Image.Image_Dim) return Positive is
     (BMP_Header_Size + Row_Stride_24 (Width) * Height);

   --  Encode tightly packed top-down RGBA (4 bytes/pixel) to standard 32-bit BGRA BMP.
   procedure Encode_RGBA
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      RGBA       : Byte_Array;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf    => (Width, Height, RGBA, Out_Buf),
                      Bytes_Used => (Width, Height, RGBA, Out_Buf),
                      Status     => (Width, Height, RGBA, Out_Buf)),
          Pre     => RGBA'First = 0
                     and then Out_Buf'First = 0,
          Post    => Bytes_Used <= Out_Buf'Length;

   --  Encode tightly packed top-down RGB (3 bytes/pixel) to standard 24-bit BGR BMP.
   procedure Encode_RGB
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      RGB        : Byte_Array;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf    => (Width, Height, RGB, Out_Buf),
                      Bytes_Used => (Width, Height, RGB, Out_Buf),
                      Status     => (Width, Height, RGB, Out_Buf)),
          Pre     => RGB'First = 0
                     and then Out_Buf'First = 0,
          Post    => Bytes_Used <= Out_Buf'Length;

end PSX.Output.BMP;