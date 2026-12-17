package PSX.Image.TIM
  with SPARK_Mode => On
is
   TIM_Magic : constant U32 := 16#0000_0010#;

   type TIM_BPP is
     (BPP_4_CLUT,
      BPP_8_CLUT,
      BPP_15_Direct,
      BPP_24_Direct);

   type TIM_Info is record
      BPP              : TIM_BPP   := BPP_15_Direct;
      Has_CLUT         : Boolean   := False;
      CLUT_VRAM_X      : U16       := 0;
      CLUT_VRAM_Y      : U16       := 0;
      CLUT_Width       : Natural   := 0; -- in 16-bit colors
      CLUT_Height      : Natural   := 0; -- number of palettes
      CLUT_Data_Offset : Natural   := 0;
      CLUT_Data_Size   : Natural   := 0;
      Img_VRAM_X       : U16       := 0;
      Img_VRAM_Y       : U16       := 0;
      Img_Raw_W        : Natural   := 0; -- in 16-bit halfwords
      Width            : Image_Dim := 1;
      Height           : Image_Dim := 1;
      Img_Data_Offset  : Natural   := 0;
      Img_Data_Size    : Natural   := 0;
      Total_Size       : Natural   := 0;
   end record;

   --  Parse and strictly validate a TIM header starting at Data (Start_Offset).
   --  Suitable both for standalone .TIM files and sector scanning inside discs.
   procedure Parse_Header
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Info         : out TIM_Info;
      Status       : out Status_Code)
     with Global  => null,
          Depends => (Info   => (Data, Start_Offset),
                      Status => (Data, Start_Offset)),
          Pre     => Data'First = 0
                     and then Start_Offset <= Data'Length,
          Post    => (if Status = Ok then
                        Info.Total_Size <= Data'Length - Start_Offset
                        and then Info.Img_Data_Offset >= Start_Offset
                        and then Info.Img_Data_Offset <= Data'Length
                        and then Info.Img_Data_Size <= Data'Length - Info.Img_Data_Offset
                        and then (if Info.Has_CLUT then
                                    Info.CLUT_Data_Offset >= Start_Offset
                                    and then Info.CLUT_Data_Offset <= Data'Length
                                    and then Info.CLUT_Data_Size <= Data'Length - Info.CLUT_Data_Offset
                                    and then Info.CLUT_Height >= 1
                                    and then Info.CLUT_Width >= 1));

   --  Parse and strictly validate a TIM header starting at Data (Start_Offset)
   --  without requiring the entire pixel payload to reside in Data (for
   --  detecting multi-sector TIM images during single-sector disc scanning).
   procedure Parse_Header_Prefix
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Info         : out TIM_Info;
      Status       : out Status_Code)
     with Global  => null,
          Depends => (Info   => (Data, Start_Offset),
                      Status => (Data, Start_Offset)),
          Pre     => Data'First = 0
                     and then Start_Offset <= Data'Length,
          Post    => (if Status = Ok then
                    Info.Total_Size <= 2_097_152
                    and then Info.CLUT_Height <= 512);

   --  Number of selectable palettes in Info (1 for direct color or single CLUT).
   function Palette_Count (Info : TIM_Info) return Positive
     with Global  => null,
          Depends => (Palette_Count'Result => Info),
          Post    => Palette_Count'Result =
                       (if Info.Has_CLUT and then Info.CLUT_Height > 0
                        then Info.CLUT_Height else 1);

   function Palette_Count (Info : TIM_Info) return Positive is
     (if Info.Has_CLUT and then Info.CLUT_Height > 0 then Info.CLUT_Height else 1);

   --  Decode a parsed TIM image into tightly packed RGBA (4 bytes/pixel).
   procedure Decode_RGBA
     (Data          : Byte_Array;
      Info          : TIM_Info;
      Palette_Index : Natural;
      Mode          : Alpha_Mode;
      Pixels        : out Byte_Array;
      Status        : out Status_Code)
     with Global  => null,
          Depends => (Pixels => (Data, Info, Palette_Index, Mode, Pixels),
                      Status => (Info, Pixels)),
          Pre     => Data'First = 0
                     and then Pixels'First = 0
                     and then Info.Img_Data_Offset <= Data'Length
                     and then Info.Img_Data_Size <= Data'Length - Info.Img_Data_Offset
                     and then (if Info.Has_CLUT then
                                 Info.CLUT_Data_Offset <= Data'Length
                                 and then Info.CLUT_Data_Size <= Data'Length - Info.CLUT_Data_Offset);

end PSX.Image.TIM;
