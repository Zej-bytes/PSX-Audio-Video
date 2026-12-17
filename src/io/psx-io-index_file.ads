with Ada.Containers.Vectors;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with PSX.CD;
with PSX.Index;

package PSX.IO.Index_File is

   package Item_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Natural,
      Element_Type => PSX.Index.Disc_Item,
      "="          => PSX.Index."=");

   type Disc_Catalog is record
      Disc_Path       : Unbounded_String := Null_Unbounded_String;
      Volume_ID       : Unbounded_String := Null_Unbounded_String;
      Sector_Fmt      : PSX.CD.Sector_Format := PSX.CD.Fmt_Raw_2352;
      Total_Sectors   : Sector_Count := 0;
      Truncated_Items : Natural := 0;
      Items           : Item_Vectors.Vector;
   end record;

   procedure Save_Index
     (Path    : String;
      Catalog : Disc_Catalog;
      Status  : out Status_Code);

   procedure Load_Index
     (Path    : String;
      Catalog : out Disc_Catalog;
      Status  : out Status_Code);

   function Item_Display_Name (Item : PSX.Index.Disc_Item) return String;

end PSX.IO.Index_File;
