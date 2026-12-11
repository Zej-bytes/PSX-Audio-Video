with PSX.Video.MDEC;

package PSX.Video.BS
  with SPARK_Mode => On
is
   BS_Magic : constant U16 := 16#3800#;
   BS_Header_Size : constant := 8;

   subtype BS_Version_Type is Positive range 1 .. 3;

   type BS_Header is record
      MDEC_Codes : U16                       := 0;
      Q_Scale    : PSX.Video.MDEC.Quant_Scale_Type := 1;
      Version    : BS_Version_Type           := 2;
   end record;

   --  Parse an 8-byte PlayStation BS frame header at Data (Start_Offset .. +7).
   procedure Parse_Header
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Header       : out BS_Header;
      Status       : out Status_Code)
     with Global  => null,
          Depends => (Header => (Data, Start_Offset),
                      Status => (Data, Start_Offset)),
          Pre     => Data'First = 0
                     and then Start_Offset <= Data'Length,
          Post    => (if Status = Ok then
                        Data'Length - Start_Offset >= BS_Header_Size);

   --  Decode a complete BS v1/v2/v3 bitstream frame (including 8-byte header
   --  at Start_Offset) into a tightly packed RGB24 frame buffer.
   --  Stateless (Global => null) so multiple Ada worker tasks can decode
   --  independent frames in parallel with zero lock contention.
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
     with Global  => null,
          Depends => (RGB_Out => (Data, Start_Offset, Byte_Len, Width, Height,
                                  Q_Matrix, Chroma_Mode, RGB_Out),
                      Status  => (Data, Start_Offset, Byte_Len, Width, Height,
                                  RGB_Out)),
          Pre     => Data'First = 0
                     and then RGB_Out'First = 0
                     and then Start_Offset <= Data'Length
                     and then Byte_Len <= Data'Length - Start_Offset,
          Post    => (if Status = Ok then
                        Byte_Len >= BS_Header_Size
                        and then RGB_Out'Length >= Width * Height * 3);

   --  Decode a BS bitstream where the 8-byte header has already been parsed
   --  externally (used by game-specific variants such as FF7/FF8/FF9/Lain).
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
     with Global  => null,
          Depends => (RGB_Out => (Bitstream_Data, Start_Offset, Byte_Len,
                                  Header, Width, Height, Q_Matrix,
                                  Chroma_Mode, RGB_Out),
                      Status  => (Bitstream_Data, Start_Offset, Byte_Len,
                                  Header, Width, Height, RGB_Out)),
          Pre     => Bitstream_Data'First = 0
                     and then RGB_Out'First = 0
                     and then Start_Offset <= Bitstream_Data'Length
                     and then Byte_Len <= Bitstream_Data'Length - Start_Offset,
          Post    => (if Status = Ok then
                        Byte_Len > 0
                        and then RGB_Out'Length >= Width * Height * 3);

end PSX.Video.BS;
