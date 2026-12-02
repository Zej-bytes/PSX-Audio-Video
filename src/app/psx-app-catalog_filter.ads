with Ada.Containers.Vectors;
with PSX.Index;
with PSX.IO.Index_File;

package PSX.App.Catalog_Filter is

   type File_Type_Filter is
     (Filter_All,
      Filter_Video_STR,
      Filter_Audio_All,
      Filter_Audio_XA,
      Filter_Audio_CDDA,
      Filter_Audio_SPU,
      Filter_Image_TIM,
      Filter_ISO_File);

   package Index_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Natural,
      Element_Type => Natural);

   function Filter_Label (F : File_Type_Filter) return String;

   function Matches_Type
     (Kind   : PSX.Index.Item_Kind;
      Filter : File_Type_Filter) return Boolean;

   function Format_List_Entry (It : PSX.Index.Disc_Item) return String;

   --  Case-insensitive multi-term substring match (all whitespace-separated
   --  tokens in Query must occur in Haystack).
   function Matches_Query (Haystack : String; Query : String) return Boolean;

   --  Case-insensitive multi-term exclusion check (returns True if ANY
   --  whitespace-separated token in Query occurs in Haystack).
   function Matches_Any_Term (Haystack : String; Query : String) return Boolean;

   --  Populate Visible with 0-based indices into Catalog.Items that match
   --  Type_Filter and Search_Query while NOT matching Exclude_Query (matched
   --  against list entry, item display name, item ID, and parent ISO filename).
   procedure Filter_Catalog
     (Catalog       : PSX.IO.Index_File.Disc_Catalog;
      Type_Filter   : File_Type_Filter;
      Search_Query  : String;
      Visible       : out Index_Vectors.Vector;
      Exclude_Query : String := "");

end PSX.App.Catalog_Filter;
