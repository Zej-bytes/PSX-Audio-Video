with Ada.Streams.Stream_IO;
with Ada.Containers.Vectors;
with PSX.Audio;
with PSX.Output.AVI;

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

   --  Streaming 16-bit PCM WAV file writer (backpatches header on Close).
   type WAV_Writer is limited private;

   procedure Open_WAV
     (W           : in out WAV_Writer;
      Path        : String;
      Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Status      : out Status_Code);

   procedure Write_WAV_Samples
     (W       : in out WAV_Writer;
      Samples : I16_Array;
      Count   : Natural;
      Status  : out Status_Code);

   procedure Close_WAV (W : in out WAV_Writer; Status : out Status_Code);

   --  Streaming RIFF/AVI 1.0 writer with idx1 index and audio interleaving.
   type AVI_Writer is limited private;

   procedure Open_AVI
     (W      : in out AVI_Writer;
      Path   : String;
      Params : PSX.Output.AVI.AVI_Params;
      Status : out Status_Code);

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

private
   type WAV_Writer is limited record
      File        : Ada.Streams.Stream_IO.File_Type;
      Opened      : Boolean := False;
      Sample_Rate : PSX.Audio.Sample_Rate_Hz := 37800;
      Channels    : PSX.Audio.Channel_Count := 2;
      Data_Bytes  : U32 := 0;
   end record;

   type Idx1_Rec is record
      Is_Video    : Boolean := True;
      Movi_Offset : U32     := 0;
      Chunk_Size  : U32     := 0;
   end record;

   package Idx1_Vectors is new Ada.Containers.Vectors
     (Index_Type => Natural, Element_Type => Idx1_Rec);

   type AVI_Writer is limited record
      File         : Ada.Streams.Stream_IO.File_Type;
      Opened       : Boolean := False;
      Params       : PSX.Output.AVI.AVI_Params;
      Frame_Count  : U32 := 0;
      Audio_Bytes  : U32 := 0;
      Movi_Bytes   : U32 := 0;
      Index_List   : Idx1_Vectors.Vector;
   end record;

end PSX.IO.Files;