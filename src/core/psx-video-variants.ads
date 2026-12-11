with PSX.Audio;
with PSX.Video.BS;

package PSX.Video.Variants
  with SPARK_Mode => On
is
   --  Supported PlayStation 1 STR / FMV container variants (modeled after jPSXdec)
   type Video_Variant is
     (Variant_Standard_STR,
      Variant_FF7,
      Variant_FF8,
      Variant_FF9,
      Variant_Chrono_Cross,
      Variant_Lain,
      Variant_Crusader,
      Variant_Policenauts);

   function Variant_Short_Name (V : Video_Variant) return String
     with Global  => null,
          Depends => (Variant_Short_Name'Result => V),
          Post    => Variant_Short_Name'Result'Length <= 16;

   --  Returns the quantization matrix appropriate for V (e.g. Serial Experiments Lain
   --  uses a custom matrix; standard PS1 titles use MDEC.Default_Quant_Matrix).
   function Variant_Quant_Matrix (V : Video_Variant) return Quant_Matrix
     with Global  => null,
          Depends => (Variant_Quant_Matrix'Result => V);

   type Variant_Sector_Kind is
     (Sec_Not_Video,
      Sec_Video_Chunk,
      Sec_Embedded_Audio);

   type Variant_Sector_Info is record
      Kind              : Variant_Sector_Kind      := Sec_Not_Video;
      Variant           : Video_Variant            := Variant_Standard_STR;
      Chunk_Index       : Natural                  := 0;
      Chunk_Count       : Positive                 := 1;
      Frame_Number      : U32                      := 0;
      Width             : Video_Width              := 320;
      Height            : Video_Height             := 240;
      BS_Hdr            : PSX.Video.BS.BS_Header   := (others => <>);
      Payload_Offset    : Natural                  := 0;
      Payload_Len       : Natural                  := 0;
      Audio_Channel     : Natural                  := 0; -- 0 = Left, 1 = Right
      Audio_Sample_Rate : PSX.Audio.Sample_Rate_Hz := 44100;
   end record;

   --  Inspect a single CD-ROM sector user-data buffer (2048 or 2324 bytes)
   --  and classify whether it belongs to Standard STR or a known game-specific
   --  variant (FF7, FF8, FF9, Chrono Cross, Lain, Crusader, Policenauts).
   procedure Identify_Sector
     (Sector_Data : Byte_Array;
      Info        : out Variant_Sector_Info)
     with Global  => null,
          Depends => (Info => Sector_Data),
          Pre     => Sector_Data'First = 0,
          Post    => Info.Payload_Offset <= Sector_Data'Length
                     and then Info.Payload_Len <= Sector_Data'Length - Info.Payload_Offset;

end PSX.Video.Variants;
