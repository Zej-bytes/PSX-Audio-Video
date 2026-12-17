with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with PSX.CD;
with PSX.IO.CUE;
with PSX.IO.ECM;

package PSX.IO.Disc is

   type Disc_Reader is limited private;

   --  Open a disc image (.BIN, .ISO, .MDF, .IMG, .ECM, or ECM-compressed .BIN)
   --  or a multi-track .CUE sheet.
   procedure Open
     (D      : in out Disc_Reader;
      Path   : String;
      Status : out Status_Code);

   procedure Close (D : in out Disc_Reader);

   function Is_Open (D : Disc_Reader) return Boolean;
   function Is_ECM (D : Disc_Reader) return Boolean;
   function Format (D : Disc_Reader) return PSX.CD.Sector_Format;
   function Sector_Size (D : Disc_Reader) return PSX.CD.Raw_Sector_Size;
   function Total_Sectors (D : Disc_Reader) return Sector_Count;
   function Backing_Path (D : Disc_Reader) return String;

   --  CUE multi-track metadata (for Red Book CD-DA audio tracks)
   function Track_Count (D : Disc_Reader) return Natural;
   function Get_Track (D : Disc_Reader; Index : Positive) return PSX.IO.CUE.CUE_Track;

   --  Read a single raw sector at 0-based Index into Buffer (0 .. Sector_Size - 1).
   procedure Read_Sector
     (D      : in out Disc_Reader;
      Index  : Sector_Index;
      Buffer : out PSX.CD.Sector_Buffer;
      Status : out Status_Code);

   --  Bulk contiguous read of Count sectors starting at Start_Index into Out_Buf.
   --  Zero-initializes Out_Buf and fills Out_Buf (Out_Buf'First .. Out_Buf'First + Sectors_Got * Sector_Size (D) - 1).
   procedure Read_Sectors_Bulk
     (D           : in out Disc_Reader;
      Start_Index : Sector_Index;
      Count       : Positive;
      Out_Buf     : out Byte_Array;
      Sectors_Got : out Natural;
      Status      : out Status_Code);

private
   type Disc_Reader is limited record
      File       : Ada.Streams.Stream_IO.File_Type;
      ECM        : PSX.IO.ECM.ECM_Reader;
      Use_ECM    : Boolean := False;
      Opened     : Boolean := False;
      Img_Path   : Unbounded_String := Null_Unbounded_String;
      Fmt        : PSX.CD.Sector_Format := PSX.CD.Fmt_ISO_2048;
      Sec_Count  : Sector_Count := 0;
      File_Bytes : U64 := 0;
      Sheet      : PSX.IO.CUE.CUE_Sheet;
   end record;

end PSX.IO.Disc;
