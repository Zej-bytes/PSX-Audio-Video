with PSX.Image;

package PSX.Output.PNG
  with SPARK_Mode => On
is
   --  Pure SPARK PNG encoder (zero external dependencies).
   --  Uses PNG Sub scanline filtering with RFC 1951 fixed-Huffman LZ77 deflate
   --  compression (with automatic uncompressed stored-block fallback when
   --  incompressible), IEEE CRC-32, and Adler-32 checksums.

   type PNG_Color_Mode is (Color_RGB24, Color_RGBA32);

   function Max_Encoded_Size
     (Width  : PSX.Image.Image_Dim;
      Height : PSX.Image.Image_Dim;
      Mode   : PNG_Color_Mode) return Positive
     with Global  => null,
          Depends => (Max_Encoded_Size'Result => (Width, Height, Mode)),
          Post    => Max_Encoded_Size'Result >= 72;

   function CRC32 (Data : Byte_Array; Start_Idx : Natural; Len : Natural) return U32
     with Global  => null,
          Depends => (CRC32'Result => (Data, Start_Idx, Len)),
          Pre     => Data'First = 0
                     and then Start_Idx <= Data'Length
                     and then Len <= Data'Length - Start_Idx;

   procedure Encode
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      Mode       : PNG_Color_Mode;
      Pixels     : Byte_Array;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf    => (Width, Height, Mode, Pixels, Out_Buf),
                      Bytes_Used => (Width, Height, Mode, Pixels, Out_Buf),
                      Status     => (Width, Height, Mode, Pixels, Out_Buf)),
          Pre     => Pixels'First = 0
                     and then Out_Buf'First = 0,
          Post    => Bytes_Used <= Out_Buf'Length;

end PSX.Output.PNG;