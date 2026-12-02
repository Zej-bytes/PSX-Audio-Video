with PSX.Image; use PSX.Image;

package PSX.Output.PNG
  with SPARK_Mode => On
is
   --  Pure SPARK PNG encoder (zero external dependencies).
   --  Uses standard zlib stored deflate blocks (valid RFC 1950/1951 PNG)
   --  with IEEE CRC-32 and Adler-32 checksums.

   type PNG_Color_Mode is (Color_RGB24, Color_RGBA32);

   function Max_Encoded_Size
     (Width  : Image_Dim;
      Height : Image_Dim;
      Mode   : PNG_Color_Mode) return Positive
     with Global => null,
          Post   => Max_Encoded_Size'Result >= 72;

   function CRC32 (Data : Byte_Array; Start_Idx : Natural; Len : Natural) return U32
     with Global => null,
          Pre    => Data'First = 0
                    and then Start_Idx <= Data'Length
                    and then Len <= Data'Length - Start_Idx;

   procedure Encode
     (Width      : Image_Dim;
      Height     : Image_Dim;
      Mode       : PNG_Color_Mode;
      Pixels     : Byte_Array;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global => null,
          Pre    => Pixels'First = 0
                    and then Out_Buf'First = 0,
          Post   => Bytes_Used <= Out_Buf'Length;

end PSX.Output.PNG;