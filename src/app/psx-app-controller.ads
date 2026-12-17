with Ada.Containers.Vectors;
with PSX.Audio;
with PSX.Audio.Enhance;
with PSX.Image;
with PSX.Video;
with PSX.Video.Enhance;
with PSX.Index;
with PSX.IO.Disc;
with PSX.IO.Files;
with PSX.IO.Index_File;
with PSX.Concurrency;

package PSX.App.Controller is

   type Image_Output_Format is (Image_PNG, Image_BMP);
   type Video_Output_Format is (Video_AVI_RGB24, Video_PNG_Seq, Video_BMP_Seq, Video_Y4M);

   type Export_Options is record
      Image_Fmt     : Image_Output_Format                   := Image_PNG;
      Video_Fmt     : Video_Output_Format                   := Video_AVI_RGB24;
      Palette_Idx   : Natural                               := 0;
      All_Palettes  : Boolean                               := False;
      Alpha         : PSX.Image.Alpha_Mode                  := PSX.Image.Alpha_PSX_Transparency;
      Chroma        : PSX.Video.Chroma_Upsample_Mode        := PSX.Video.Chroma_Nearest;
      Video_Enh     : PSX.Video.Enhance.Video_Enhance_Options :=
        PSX.Video.Enhance.Default_Video_Enhance;
      Audio_Enh     : PSX.Audio.Enhance.Audio_Enhance_Options :=
        PSX.Audio.Enhance.Default_Audio_Enhance;
      Preserve_Tree : Boolean                               := False;
      Skip_Existing : Boolean                               := False;
      Y4M_To_Stdout : Boolean                               := False;
      Jobs          : Natural                               := 0; -- 0 = auto CPU count
   end record;

   package Sector_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Natural,
      Element_Type => Sector_Index);

   type Video_Frame_Index is record
      Item_ID       : Natural := 0;
      Frame_Sectors : Sector_Vectors.Vector;
   end record;

   type Standalone_Media_Kind is
     (Standalone_Unknown,
      Standalone_Image_TIM,
      Standalone_Image_BS,
      Standalone_Audio_VAG);

   type PCM_Array_Access is access I16_Array;
   procedure Free_PCM (Ptr : in out PCM_Array_Access);

   --  Scan a disc image concurrently (double-buffered read-ahead).
   procedure Scan_Disc
     (Disc_Path : String;
      Catalog   : out PSX.IO.Index_File.Disc_Catalog;
      Cancel    : PSX.Concurrency.Cancel_Token_Access := null;
      Progress  : PSX.Concurrency.Progress_Monitor_Access := null;
      Status    : out Status_Code);

   --  Extract a single indexed media item (TIM, XA, SPU/VAG, CD-DA, STR/variant, or raw ISO file).
   procedure Extract_Item
     (Disc_Path   : String;
      Item        : PSX.Index.Disc_Item;
      Out_Dir     : String;
      Opts        : Export_Options;
      Cancel      : PSX.Concurrency.Cancel_Token_Access := null;
      Progress    : PSX.Concurrency.Progress_Monitor_Access := null;
      Status      : out Status_Code;
      Parent_Path : String := "");

   --  Extract all media items (TIM, XA, STR/variants) concurrently via Batch_Pool.
   procedure Extract_All_Media
     (Disc_Path : String;
      Catalog   : PSX.IO.Index_File.Disc_Catalog;
      Out_Dir   : String;
      Opts      : Export_Options;
      Cancel    : PSX.Concurrency.Cancel_Token_Access := null;
      Progress  : PSX.Concurrency.Progress_Monitor_Access := null;
      Succeeded : out Natural;
      Failed    : out Natural;
      Status    : out Status_Code);

   --  Convert a standalone PlayStation file (.TIM, .VAG, .XA, .BS, .STR).
   procedure Convert_Standalone
     (Input_Path  : String;
      Output_Path : String;
      Opts        : Export_Options;
      Cancel      : PSX.Concurrency.Cancel_Token_Access := null;
      Progress    : PSX.Concurrency.Progress_Monitor_Access := null;
      Status      : out Status_Code);

   --  Live GUI preview decoders (return newly allocated RGBA/RGB/PCM buffers)
   procedure Preview_TIM_From_Disc
     (Disc_Path   : String;
      Item        : PSX.Index.Disc_Item;
      Palette_Idx : Natural;
      Alpha       : PSX.Image.Alpha_Mode;
      Width       : out Natural;
      Height      : out Natural;
      Palettes    : out Positive;
      RGBA_Out    : out PSX.IO.Files.Byte_Array_Access;
      Status      : out Status_Code);

   procedure Preview_Video_Frame_From_Disc
     (Disc_Path  : String;
      Item       : PSX.Index.Disc_Item;
      Frame_Idx  : Natural;
      Chroma     : PSX.Video.Chroma_Upsample_Mode;
      Width      : out Natural;
      Height     : out Natural;
      RGB_Out    : out PSX.IO.Files.Byte_Array_Access;
      Status     : out Status_Code;
      Enhance    : PSX.Video.Enhance.Video_Enhance_Options :=
        PSX.Video.Enhance.Default_Video_Enhance);

   type Abort_Check_Fn is access function return Boolean;

   procedure Build_Video_Frame_Index
     (Disc_Path : String;
      Item      : PSX.Index.Disc_Item;
      Index     : out Video_Frame_Index;
      Status    : out Status_Code);

   --  Single-pass bulk-read video frame indexer + interleaved audio decoder using an
   --  already-open Disc_Reader. Checks Should_Abort between 256-sector chunks so callers
   --  can cancel immediately when the user switches items.
   procedure Index_And_Decode_Video_Audio_With_Disc
     (D            : in out PSX.IO.Disc.Disc_Reader;
      Item         : PSX.Index.Disc_Item;
      Index        : out Video_Frame_Index;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz;
      Channels     : out PSX.Audio.Channel_Count;
      PCM_Out      : out PCM_Array_Access;
      Sample_Count : out Natural;
      Status       : out Status_Code;
      Enhance      : PSX.Audio.Enhance.Audio_Enhance_Options :=
        PSX.Audio.Enhance.Default_Audio_Enhance;
      Should_Abort : Abort_Check_Fn := null);

   procedure Preview_Video_Frame_At_Sector_With_Disc
     (D          : in out PSX.IO.Disc.Disc_Reader;
      Item       : PSX.Index.Disc_Item;
      Start_Sec  : Sector_Index;
      Chroma     : PSX.Video.Chroma_Upsample_Mode;
      Width      : out Natural;
      Height     : out Natural;
      RGB_Out    : out PSX.IO.Files.Byte_Array_Access;
      Status     : out Status_Code;
      Enhance    : PSX.Video.Enhance.Video_Enhance_Options :=
        PSX.Video.Enhance.Default_Video_Enhance);

   procedure Preview_Video_Frame_At_Sector
     (Disc_Path  : String;
      Item       : PSX.Index.Disc_Item;
      Start_Sec  : Sector_Index;
      Chroma     : PSX.Video.Chroma_Upsample_Mode;
      Width      : out Natural;
      Height     : out Natural;
      RGB_Out    : out PSX.IO.Files.Byte_Array_Access;
      Status     : out Status_Code;
      Enhance    : PSX.Video.Enhance.Video_Enhance_Options :=
        PSX.Video.Enhance.Default_Video_Enhance);

   procedure Preview_Video_Audio_From_Disc
     (Disc_Path    : String;
      Item         : PSX.Index.Disc_Item;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz;
      Channels     : out PSX.Audio.Channel_Count;
      PCM_Out      : out PCM_Array_Access;
      Sample_Count : out Natural;
      Status       : out Status_Code;
      Enhance      : PSX.Audio.Enhance.Audio_Enhance_Options :=
        PSX.Audio.Enhance.Default_Audio_Enhance);

   procedure Preview_Audio_From_Disc
     (Disc_Path    : String;
      Item         : PSX.Index.Disc_Item;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz;
      Channels     : out PSX.Audio.Channel_Count;
      PCM_Out      : out PCM_Array_Access;
      Sample_Count : out Natural;
      Status       : out Status_Code;
      Enhance      : PSX.Audio.Enhance.Audio_Enhance_Options :=
        PSX.Audio.Enhance.Default_Audio_Enhance);

   procedure Preview_Standalone_File
     (File_Path    : String;
      Palette_Idx  : Natural;
      Alpha        : PSX.Image.Alpha_Mode;
      Chroma       : PSX.Video.Chroma_Upsample_Mode;
      Video_Enh    : PSX.Video.Enhance.Video_Enhance_Options;
      Audio_Enh    : PSX.Audio.Enhance.Audio_Enhance_Options;
      Media_Kind   : out Standalone_Media_Kind;
      Width        : out Natural;
      Height       : out Natural;
      Palettes     : out Positive;
      RGBA_Out     : out PSX.IO.Files.Byte_Array_Access;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz;
      Channels     : out PSX.Audio.Channel_Count;
      PCM_Out      : out PCM_Array_Access;
      Sample_Count : out Natural;
      Status       : out Status_Code);

end PSX.App.Controller;
