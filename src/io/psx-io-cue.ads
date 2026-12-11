with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with PSX.CD;

package PSX.IO.CUE is

   Max_Tracks : constant := 99;

   type Track_Kind is
     (Track_Mode2_2352,
      Track_Mode2_2336,
      Track_Mode1_2352,
      Track_Mode1_2048,
      Track_Audio,
      Track_Unknown);

   type CUE_Track is record
      Number           : Positive := 1;
      Kind             : Track_Kind := Track_Unknown;
      Data_File        : Unbounded_String := Null_Unbounded_String;
      Start_MSF        : PSX.CD.MSF_Address := (0, 0, 0);
      Start_LBA        : Natural := 0;
      Has_Pre_Emphasis : Boolean := False;
   end record;

   type Track_Array is array (Positive range <>) of CUE_Track;

   type CUE_Sheet is record
      Track_Count : Natural := 0;
      Tracks      : Track_Array (1 .. Max_Tracks);
   end record;

   --  Parse a .CUE file on disk and resolve relative FILE references
   --  against the CUE file's directory.
   procedure Parse_File
     (CUE_Path : String;
      Sheet    : out CUE_Sheet;
      Status   : out Status_Code);

   function Track_Sector_Format (Kind : Track_Kind) return PSX.CD.Sector_Format;

end PSX.IO.CUE;
