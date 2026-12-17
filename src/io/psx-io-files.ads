with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded;
with Ada.Containers.Vectors;
with PSX.Audio;
with PSX.Image;
with PSX.Output.AVI;
with PSX.Output.WAV;
with PSX.Output.Y4M;

package PSX.IO.Files is

   type Byte_Array_Access is access Byte_Array;
   procedure Free_Bytes (Ptr : in out Byte_Array_Access);

   --  Read an entire file into a newly allocated 0-based Byte_Array.
   procedure Read_Entire_File
     (Path   : String;
      Data   : out Byte_Array_Access;
      Status : out Status_Code);

   --  Write a 0-based Byte_Array to disk.
   procedure Write_Entire_File
     (Path   : String;
      Data   : Byte_Array;
      Status : out Status_Code);

   --  Streaming 16-bit / 24-bit PCM WAV file writer with optional RIFF smpl loop
   --  and LIST INFO metadata chunks (backpatches header on Close).
   type WAV_Writer is limited private;

   procedure Open_WAV
     (W               : in out WAV_Writer;
      Path            : String;
      Sample_Rate     : PSX.Audio.Sample_Rate_Hz;
      Channels        : PSX.Audio.Channel_Count;
      Status          : out Status_Code;
      Bits_Per_Sample : PSX.Output.WAV.WAV_Bit_Depth := 16);

   procedure Write_WAV_Samples
     (W       : in out WAV_Writer;
      Samples : I16_Array;
      Count   : Natural;
      Status  : out Status_Code);

   procedure Write_WAV_Samples_24
     (W       : in out WAV_Writer;
      Samples : I32_Array;
      Count   : Natural;
      Status  : out Status_Code);

   procedure Set_WAV_Loop
     (W          : in out WAV_Writer;
      Loop_Start : U32;
      Loop_End   : U32);

   procedure Set_WAV_Metadata
     (W         : in out WAV_Writer;
      Title     : String;
      Product   : String;
      Track_Str : String := "");

   procedure Close_WAV (W : in out WAV_Writer; Status : out Status_Code);

   --  Streaming RIFF/AVI 1.0 + OpenDML 2.0 (AVIX) writer with automatic
   --  section rollover so uncompressed 4x-upscaled AVIs (> 1 GiB / > 4 GiB)
   --  keep valid 64-bit OpenDML super-indexes across all media players.
   Default_OpenDML_Split_Bytes : constant U64 := 900_000_000;

   type AVI_Writer is limited private;

   procedure Open_AVI
     (W           : in out AVI_Writer;
      Path        : String;
      Params      : PSX.Output.AVI.AVI_Params;
      Status      : out Status_Code;
      OpenDML     : Boolean := False;
      Split_Bytes : U64     := Default_OpenDML_Split_Bytes);

   procedure Write_AVI_Video_RGB24
     (W      : in out AVI_Writer;
      RGB    : Byte_Array;
      Status : out Status_Code);

   procedure Write_AVI_Video_Encoded
     (W       : in out AVI_Writer;
      Payload : Byte_Array;
      Status  : out Status_Code);

   procedure Write_AVI_Audio_PCM16
     (W       : in out AVI_Writer;
      Samples : I16_Array;
      Count   : Natural;
      Status  : out Status_Code);

   procedure Close_AVI (W : in out AVI_Writer; Status : out Status_Code);

   --  Streaming uncompressed YUV4MPEG2 (.y4m) planar 4:4:4 archival video writer.
   type Y4M_Writer is limited private;

   procedure Open_Y4M
     (W          : in out Y4M_Writer;
      Path       : String;
      Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      FPS_Num    : PSX.Output.Y4M.Y4M_FPS_Dim;
      FPS_Den    : PSX.Output.Y4M.Y4M_FPS_Dim;
      Status     : out Status_Code;
      Aspect_Num : PSX.Output.Y4M.Y4M_SAR_Dim := 1;
      Aspect_Den : PSX.Output.Y4M.Y4M_SAR_Dim := 1);

   procedure Write_Y4M_Frame_RGB24
     (W      : in out Y4M_Writer;
      RGB    : Byte_Array;
      Status : out Status_Code);

   procedure Close_Y4M (W : in out Y4M_Writer; Status : out Status_Code);

private
   type WAV_Writer is limited record
      File            : Ada.Streams.Stream_IO.File_Type;
      Opened          : Boolean := False;
      Sample_Rate     : PSX.Audio.Sample_Rate_Hz := 37800;
      Channels        : PSX.Audio.Channel_Count := 2;
      Bits_Per_Sample : PSX.Output.WAV.WAV_Bit_Depth := 16;
      Data_Bytes      : U32 := 0;
      Has_Loop        : Boolean := False;
      Loop_Start      : U32 := 0;
      Loop_End        : U32 := 0;
      Has_Meta        : Boolean := False;
      Meta_Title      : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
      Meta_Product    : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
      Meta_Track      : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
   end record;

   type Idx1_Rec is record
      Is_Video    : Boolean := True;
      Movi_Offset : U32     := 0;
      Chunk_Size  : U32     := 0;
   end record;

   package Idx1_Vectors is new Ada.Containers.Vectors
     (Index_Type => Natural, Element_Type => Idx1_Rec);

   type Std_Idx_Rec is record
      Rel_Data_Offset : U32 := 0;
      Chunk_Size      : U32 := 0;
   end record;

   package Std_Idx_Vectors is new Ada.Containers.Vectors
     (Index_Type => Natural, Element_Type => Std_Idx_Rec);

   type AVI_Writer is limited record
      File                 : Ada.Streams.Stream_IO.File_Type;
      Out_Path             : Ada.Strings.Unbounded.Unbounded_String :=
        Ada.Strings.Unbounded.Null_Unbounded_String;
      Opened               : Boolean := False;
      Params               : PSX.Output.AVI.AVI_Params;
      OpenDML_Active       : Boolean := False;
      In_Ext_Section       : Boolean := False;
      Split_Limit          : U64 := Default_OpenDML_Split_Bytes;
      File_Pos             : U64 := 0;
      Total_Frames         : U64 := 0;
      Riff0_Frames         : U64 := 0;
      Audio_Bytes          : U64 := 0;
      Section_Riff_Pos     : U64 := 0;
      Section_Movi_Hdr_Pos : U64 := 0;
      Section_Base_Offset  : U64 := 0;
      Section_Movi_Bytes   : U64 := 0;
      Section_Vid_Dur      : U64 := 0;
      Section_Aud_Dur      : U64 := 0;
      Riff0_Movi_Bytes     : U32 := 0;
      Riff0_Idx1_Bytes     : U32 := 0;
      Index_List           : Idx1_Vectors.Vector;
      Sec_Vid_List         : Std_Idx_Vectors.Vector;
      Sec_Aud_List         : Std_Idx_Vectors.Vector;
      Video_Super          : PSX.Output.AVI.Super_Index_Array
        (0 .. PSX.Output.AVI.Max_Super_Index_Entries - 1);
      Video_Super_Cnt      : PSX.Output.AVI.Super_Index_Count := 0;
      Audio_Super          : PSX.Output.AVI.Super_Index_Array
        (0 .. PSX.Output.AVI.Max_Super_Index_Entries - 1);
      Audio_Super_Cnt      : PSX.Output.AVI.Super_Index_Count := 0;
   end record;

   type Y4M_Writer is limited record
      File      : Ada.Streams.Stream_IO.File_Type;
      Opened    : Boolean := False;
      To_Stdout : Boolean := False;
      Width     : PSX.Image.Image_Dim := 320;
      Height    : PSX.Image.Image_Dim := 240;
      YUV_Buf   : Byte_Array_Access := null;
   end record;

end PSX.IO.Files;