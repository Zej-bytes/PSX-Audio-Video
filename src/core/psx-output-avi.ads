with PSX.Image;
with PSX.Audio;

package PSX.Output.AVI
  with SPARK_Mode => On
is
   --  Pure SPARK RIFF/AVI 1.0 header & frame formatter supporting:
   --    - Uncompressed 24-bit BGR video ("DIB ") + optional 16-bit PCM audio
   --    - Motion-JPEG video ("MJPG") + optional 16-bit PCM audio
   type AVI_Video_Codec is (Codec_RGB24, Codec_MJPG);

   type AVI_Params is record
      Width        : PSX.Image.Image_Dim    := 320;
      Height       : PSX.Image.Image_Dim    := 240;
      FPS_Num      : Positive               := 15;
      FPS_Den      : Positive               := 1;
      Codec        : AVI_Video_Codec        := Codec_RGB24;
      Has_Audio    : Boolean                := False;
      Sample_Rate  : PSX.Audio.Sample_Rate_Hz := 37800;
      Channels     : PSX.Audio.Channel_Count  := 2;
   end record;

   --  Header size before the first chunk inside LIST 'movi':
   --  Video-only = 224 bytes; Video+Audio = 340 bytes.
   AVI_Header_Video_Only : constant := 224;
   AVI_Header_With_Audio : constant := 340;
   Max_AVI_Header_Size   : constant := AVI_Header_With_Audio;

   function Header_Size (P : AVI_Params) return Positive is
     (if P.Has_Audio then AVI_Header_With_Audio else AVI_Header_Video_Only)
     with Global => null;

   function Row_Stride_24 (Width : PSX.Image.Image_Dim) return Positive is
     (((Width * 3 + 3) / 4) * 4)
     with Global => null;

   function RGB24_Frame_Bytes
     (Width  : PSX.Image.Image_Dim;
      Height : PSX.Image.Image_Dim) return Positive is
     (Row_Stride_24 (Width) * Height)
     with Global => null;

   --  Write (or backpatch) the complete RIFF/AVI + hdrl + LIST 'movi' prefix.
   procedure Write_Headers
     (P             : AVI_Params;
      Total_Frames  : U32;
      Audio_Bytes   : U32;
      Movi_Bytes    : U32;
      Idx1_Bytes    : U32;
      Out_Buf       : out Byte_Array;
      Bytes_Used    : out Natural;
      Status        : out Status_Code)
     with Global => null,
          Pre    => Out_Buf'First = 0,
          Post   => Bytes_Used <= Out_Buf'Length;

   --  Convert top-down tightly packed RGB24 into bottom-up 4-byte-aligned BGR24
   --  for AVI "00dc" DIB frame chunks.
   procedure Convert_RGB24_To_AVI_BGR24
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      RGB_In     : Byte_Array;
      BGR_Out    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global => null,
          Pre    => RGB_In'First = 0
                    and then BGR_Out'First = 0,
          Post   => Bytes_Used <= BGR_Out'Length;

   --  Format a 16-byte idx1 entry (FourCC, Flags, Offset_From_Movi, Size).
   procedure Format_Index_Entry
     (Is_Video    : Boolean;
      Movi_Offset : U32;
      Chunk_Size  : U32;
      Out_Entry   : out Byte_Array)
     with Global => null,
          Pre    => Out_Entry'First = 0 and then Out_Entry'Length >= 16;

end PSX.Output.AVI;