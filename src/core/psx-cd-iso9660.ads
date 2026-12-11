package PSX.CD.ISO9660
  with SPARK_Mode => On
is
   PVD_Sector_LBA : constant Sector_Index := 16;

   Max_Name_Len       : constant := 64;
   Max_Entries_Per_Sec : constant := 64;

   type PVD_Info is record
      Valid          : Boolean := False;
      Volume_ID      : String (1 .. 32) := (others => ' ');
      Volume_Sectors : U32 := 0;
      Root_Dir_LBA   : U32 := 0;
      Root_Dir_Size  : U32 := 0;
   end record;

   type Dir_Entry is record
      Name           : String (1 .. Max_Name_Len) := (others => ' ');
      Name_Len       : Natural := 0;
      Start_LBA      : U32     := 0;
      Data_Size      : U32     := 0;
      Is_Directory   : Boolean := False;
      Has_XA_Ext     : Boolean := False;
      XA_Interleaved : Boolean := False;
      XA_File_Number : U8      := 0;
   end record;

   type Dir_Entry_Array is array (Buffer_Index range <>) of Dir_Entry;

   --  Parse an ISO-9660 Primary Volume Descriptor from a 2048-byte Form 1 sector.
   procedure Parse_PVD
     (Sector_Data : Byte_Array;
      Info        : out PVD_Info;
      Status      : out Status_Code)
     with Global  => null,
          Depends => (Info   => Sector_Data,
                      Status => Sector_Data),
          Pre     => Sector_Data'First = 0;

   --  Parse directory records from a single 2048-byte ISO-9660 directory sector,
   --  skipping "." (0x00) and ".." (0x01) entries and stripping ";1" version suffixes.
   procedure Parse_Directory_Sector
     (Sector_Data : Byte_Array;
      Entries     : out Dir_Entry_Array;
      Count       : out Natural;
      Status      : out Status_Code)
     with Global  => null,
          Depends => (Entries => (Sector_Data, Entries),
                      Count   => (Sector_Data, Entries),
                      Status  => (Sector_Data, Entries)),
          Pre     => Sector_Data'First = 0
                     and then Entries'First = 0,
          Post    => Count <= Entries'Length;

end PSX.CD.ISO9660;
