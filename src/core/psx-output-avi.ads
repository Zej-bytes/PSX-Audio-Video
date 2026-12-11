with PSX.Image;
with PSX.Audio;

package PSX.Output.AVI
  with SPARK_Mode => On
is
   --  Pure SPARK RIFF/AVI 1.0 + OpenDML 2.0 (AVIX) header & frame formatter:
   --    - Uncompressed 24-bit BGR video ("DIB ") + optional 16-bit PCM audio
   --    - Motion-JPEG video ("MJPG") + optional 16-bit PCM audio
   --    - Standard AVI 1.0 headers (< 1 GiB) and OpenDML 2.0 AVIX (> 1 GiB / > 4 GiB)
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

   --  Header size before the first chunk inside LIST 'movi' (AVI 1.0):
   --  Video-only = 224 bytes; Video+Audio = 340 bytes.
   AVI_Header_Video_Only : constant := 224;
   AVI_Header_With_Audio : constant := 340;
   Max_AVI_Header_Size   : constant := AVI_Header_With_Audio;

   --  OpenDML 2.0 constants (each super-index slot reserves up to 512 RIFF sections
   --  x ~858 MiB ≈ 439 GiB max output size).
   Max_Super_Index_Entries       : constant := 512;
   OpenDML_Indx_Slot_Bytes       : constant := 32 + Max_Super_Index_Entries * 16;
   OpenDML_List_Bytes            : constant := 268;
   AVI_OpenDML_Header_Video_Only : constant :=
     AVI_Header_Video_Only + OpenDML_Indx_Slot_Bytes + OpenDML_List_Bytes;
   AVI_OpenDML_Header_With_Audio : constant :=
     AVI_Header_With_Audio + 2 * OpenDML_Indx_Slot_Bytes + OpenDML_List_Bytes;
   Max_OpenDML_Header_Size       : constant := AVI_OpenDML_Header_With_Audio;

   Std_Index_Header_Bytes        : constant := 32;
   Std_Index_Entry_Bytes         : constant := 8;
   AVIX_Header_Size              : constant := 24;

   subtype Super_Index_Count is Natural range 0 .. Max_Super_Index_Entries;

   type Super_Index_Entry is record
      Chunk_Offset : U64 := 0;
      Chunk_Size   : U32 := 0;
      Duration     : U32 := 0;
   end record;

   type Super_Index_Array is array (Buffer_Index range <>) of Super_Index_Entry;

   function Header_Size (P : AVI_Params) return Positive is
     (if P.Has_Audio then AVI_Header_With_Audio else AVI_Header_Video_Only)
     with Global  => null,
          Depends => (Header_Size'Result => P);

   function OpenDML_Header_Size (P : AVI_Params) return Positive is
     (if P.Has_Audio then AVI_OpenDML_Header_With_Audio else AVI_OpenDML_Header_Video_Only)
     with Global  => null,
          Depends => (OpenDML_Header_Size'Result => P);

   function Row_Stride_24 (Width : PSX.Image.Image_Dim) return Positive is
     (((Width * 3 + 3) / 4) * 4)
     with Global  => null,
          Depends => (Row_Stride_24'Result => Width);

   function RGB24_Frame_Bytes
     (Width  : PSX.Image.Image_Dim;
      Height : PSX.Image.Image_Dim) return Positive is
     (Row_Stride_24 (Width) * Height)
     with Global  => null,
          Depends => (RGB24_Frame_Bytes'Result => (Width, Height));

   --  Write (or backpatch) standard RIFF/AVI 1.0 + hdrl + LIST 'movi' prefix.
   procedure Write_Headers
     (P             : AVI_Params;
      Total_Frames  : U32;
      Audio_Bytes   : U32;
      Movi_Bytes    : U32;
      Idx1_Bytes    : U32;
      Out_Buf       : out Byte_Array;
      Bytes_Used    : out Natural;
      Status        : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf    => (P, Total_Frames, Audio_Bytes, Movi_Bytes, Idx1_Bytes, Out_Buf),
                      Bytes_Used => (P, Out_Buf),
                      Status     => (P, Out_Buf)),
          Pre     => Out_Buf'First = 0,
          Post    => Bytes_Used <= Out_Buf'Length;

   --  Write (or backpatch) OpenDML 2.0 RIFF 'AVI ' + hdrl (indx + odml/dmlh) + LIST 'movi' prefix.
   procedure Write_OpenDML_Headers
     (P                 : AVI_Params;
      Riff0_Frames      : U32;
      Total_Frames      : U32;
      Audio_Bytes       : U64;
      Riff0_Movi_Bytes  : U32;
      Riff0_Idx1_Bytes  : U32;
      Video_Super       : Super_Index_Array;
      Video_Super_Count : Super_Index_Count;
      Audio_Super       : Super_Index_Array;
      Audio_Super_Count : Super_Index_Count;
      Out_Buf           : out Byte_Array;
      Bytes_Used        : out Natural;
      Status            : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf    => (P, Riff0_Frames, Total_Frames, Audio_Bytes,
                                     Riff0_Movi_Bytes, Riff0_Idx1_Bytes,
                                     Video_Super, Video_Super_Count,
                                     Audio_Super, Audio_Super_Count, Out_Buf),
                      Bytes_Used => (P, Out_Buf),
                      Status     => (P, Out_Buf)),
          Pre     => Out_Buf'First = 0
                     and then Video_Super'First = 0
                     and then Audio_Super'First = 0
                     and then Video_Super_Count <= Video_Super'Length
                     and then Audio_Super_Count <= Audio_Super'Length,
          Post    => Bytes_Used <= Out_Buf'Length;

   --  Write (or backpatch) an extension RIFF 'AVIX' + LIST 'movi' 24-byte header.
   procedure Write_AVIX_Headers
     (Movi_Bytes : U32;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf    => (Movi_Bytes, Out_Buf),
                      Bytes_Used => Out_Buf,
                      Status     => Out_Buf),
          Pre     => Out_Buf'First = 0,
          Post    => Bytes_Used <= Out_Buf'Length;

   --  Convert top-down tightly packed RGB24 into bottom-up 4-byte-aligned BGR24
   --  for AVI "00dc" DIB frame chunks.
   procedure Convert_RGB24_To_AVI_BGR24
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      RGB_In     : Byte_Array;
      BGR_Out    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global  => null,
          Depends => (BGR_Out    => (Width, Height, RGB_In, BGR_Out),
                      Bytes_Used => (Width, Height, RGB_In, BGR_Out),
                      Status     => (Width, Height, RGB_In, BGR_Out)),
          Pre     => RGB_In'First = 0
                     and then BGR_Out'First = 0,
          Post    => Bytes_Used <= BGR_Out'Length;

   --  Format a 16-byte idx1 entry (FourCC, Flags, Offset_From_Movi, Size).
   procedure Format_Index_Entry
     (Is_Video    : Boolean;
      Movi_Offset : U32;
      Chunk_Size  : U32;
      Out_Entry   : out Byte_Array)
     with Global  => null,
          Depends => (Out_Entry =>+ (Is_Video, Movi_Offset, Chunk_Size)),
          Pre     => Out_Entry'First = 0 and then Out_Entry'Length >= 16;

   --  Format a 32-byte OpenDML standard index chunk header ('ix00' / 'ix01' + AVISTDINDEX).
   procedure Format_Std_Index_Header
     (Is_Video    : Boolean;
      Entry_Count : U32;
      Base_Offset : U64;
      Out_Buf     : out Byte_Array)
     with Global  => null,
          Depends => (Out_Buf =>+ (Is_Video, Entry_Count, Base_Offset)),
          Pre     => Out_Buf'First = 0
                     and then Out_Buf'Length >= Std_Index_Header_Bytes
                     and then Entry_Count <= (U32'Last - 24) / Std_Index_Entry_Bytes;

   --  Format an 8-byte OpenDML standard index entry (Rel_Data_Offset, Chunk_Size).
   procedure Format_Std_Index_Entry
     (Rel_Data_Offset : U32;
      Chunk_Size      : U32;
      Is_Keyframe     : Boolean;
      Out_Entry       : out Byte_Array)
     with Global  => null,
          Depends => (Out_Entry =>+ (Rel_Data_Offset, Chunk_Size, Is_Keyframe)),
          Pre     => Out_Entry'First = 0 and then Out_Entry'Length >= Std_Index_Entry_Bytes;

end PSX.Output.AVI;