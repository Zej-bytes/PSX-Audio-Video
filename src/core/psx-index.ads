with PSX.CD;
with PSX.Audio;
with PSX.Image.TIM;
with PSX.Video;
with PSX.Video.Variants;

package PSX.Index
  with SPARK_Mode => On
is
   Max_Item_Name : constant := 64;
   Max_Index_Items : constant := 4096;
   Max_Active_XA   : constant := 32;

   type Item_Kind is
     (Kind_ISO_File,
      Kind_Video_STR,
      Kind_Audio_XA,
      Kind_Audio_SPU,
      Kind_Audio_CDDA,
      Kind_Image_TIM);

   No_Parent_ID : constant Integer := -1;
   subtype Item_Link_ID is Integer range No_Parent_ID .. Natural'Last;

   type Disc_Item is record
      ID               : Natural := 0;
      Parent_ID        : Item_Link_ID := No_Parent_ID; -- -1 = root / unreferenced
      Kind             : Item_Kind := Kind_ISO_File;
      Name             : String (1 .. Max_Item_Name) := (others => ' ');
      Name_Len         : Natural := 0;
      Start_Sector     : Sector_Index := 0;
      End_Sector       : Sector_Index := 0;
      Byte_Size        : U64 := 0;
      --  Video metadata
      Variant          : PSX.Video.Variants.Video_Variant := PSX.Video.Variants.Variant_Standard_STR;
      Width            : Natural := 0;
      Height           : Natural := 0;
      Frame_Count      : Natural := 0;
      FPS_Num          : Positive := 15;
      FPS_Den          : Positive := 1;
      --  Audio metadata
      Sample_Rate      : PSX.Audio.Sample_Rate_Hz := 37800;
      Channels         : PSX.Audio.Channel_Count  := 2;
      Bits_Per_Sample  : Positive := 4;
      XA_File_Number   : U8 := 0;
      XA_Channel       : U8 := 0;
      CDDA_Track       : Natural := 0;
      --  Image metadata
      TIM_Offset       : Natural := 0;
      TIM_BPP          : PSX.Image.TIM.TIM_BPP := PSX.Image.TIM.BPP_15_Direct;
      TIM_Palettes     : Positive := 1;
   end record;

   type Disc_Item_Array is array (Buffer_Index range <>) of Disc_Item;

   type Active_XA_Tracker is record
      Active         : Boolean := False;
      File_Number    : U8 := 0;
      Channel        : U8 := 0;
      Start_Sector   : Sector_Index := 0;
      Last_Sector    : Sector_Index := 0;
      Sector_Hits    : Natural := 0;
      Coding         : PSX.CD.XA_Coding_Info := (others => False);
   end record;

   type Active_XA_Array is array (0 .. Max_Active_XA - 1) of Active_XA_Tracker;

   type Active_Video_Tracker is record
      Active            : Boolean := False;
      Variant           : PSX.Video.Variants.Video_Variant := PSX.Video.Variants.Variant_Standard_STR;
      Start_Sector      : Sector_Index := 0;
      Last_Sector       : Sector_Index := 0;
      Width             : PSX.Video.Video_Width := 320;
      Height            : PSX.Video.Video_Height := 240;
      Last_Frame_Number : U32 := 0;
      Frame_Count       : Natural := 0;
   end record;

   --  Stateful jPSXdec-style SectorClaimSystem pipeline (caller-owned -> SPARK pure).
   type Claim_Pipeline is record
      XA_Streams : Active_XA_Array;
      Video      : Active_Video_Tracker;
      Next_ID    : Natural := 1;
   end record;

   procedure Init_Pipeline (P : out Claim_Pipeline)
     with Global  => null,
          Depends => (P => null);

   --  Feed one parsed CD-ROM sector into the claim pipeline.
   --  Discovered items (TIMs immediately, or closed STR/XA streams on discontinuity)
   --  are appended to Catalog (Catalog_Count incremented safely up to Catalog'Length).
   procedure Feed_Sector
     (P             : in out Claim_Pipeline;
      Sector_Num    : Sector_Index;
      Parsed        : PSX.CD.Parsed_Sector;
      Raw_Sector    : Byte_Array;
      Catalog       : in out Disc_Item_Array;
      Catalog_Count : in out Natural)
     with Global  => null,
          Depends => (P             =>+ (Sector_Num, Parsed, Raw_Sector, Catalog, Catalog_Count),
                      Catalog       =>+ (P, Sector_Num, Parsed, Raw_Sector, Catalog_Count),
                      Catalog_Count =>+ (P, Sector_Num, Parsed, Raw_Sector, Catalog)),
          Pre     => Raw_Sector'First = 0
                     and then Catalog'First = 0
                     and then Catalog_Count <= Catalog'Length
                     and then Parsed.Data_Offset <= Raw_Sector'Length
                     and then Parsed.Data_Length <= Raw_Sector'Length - Parsed.Data_Offset,
          Post    => Catalog_Count <= Catalog'Length;

   --  Flush any still-open STR video or XA audio streams at end-of-disc.
   procedure Flush_Pipeline
     (P             : in out Claim_Pipeline;
      Catalog       : in out Disc_Item_Array;
      Catalog_Count : in out Natural)
     with Global  => null,
          Depends => (P             =>+ (Catalog, Catalog_Count),
                      Catalog       =>+ (P, Catalog_Count),
                      Catalog_Count =>+ (P, Catalog)),
          Pre     => Catalog'First = 0
                     and then Catalog_Count <= Catalog'Length,
          Post    => Catalog_Count <= Catalog'Length;

   --  Link child media items (STR, XA, TIM) to their enclosing ISO-9660 file
   --  items by sector range containment.
   procedure Link_Hierarchy
     (Catalog       : in out Disc_Item_Array;
      Catalog_Count : Natural)
     with Global  => null,
          Depends => (Catalog =>+ Catalog_Count),
          Pre     => Catalog'First = 0
                     and then Catalog_Count <= Catalog'Length;

end PSX.Index;
