with Ada.Streams.Stream_IO;
with Ada.Containers.Vectors;

package PSX.IO.ECM is

   --  Transparent random-access reader for Neill Corlett ECM v1.0 ("ECM\0")
   --  compressed CD-ROM images (.ecm or renamed .bin). Reconstructs exact
   --  2352-byte CD-ROM sectors on demand without unpacking to disk.

   type ECM_Reader is limited private;

   function Is_ECM_Header (Data : Byte_Array) return Boolean;

   procedure Open
     (R      : in out ECM_Reader;
      Path   : String;
      Status : out Status_Code);

   procedure Close (R : in out ECM_Reader);

   function Is_Open (R : ECM_Reader) return Boolean;
   function Output_Size (R : ECM_Reader) return U64;

   --  Read Out_Buf'Length virtual decompressed bytes starting at Out_Offset.
   procedure Read_At
     (R          : in out ECM_Reader;
      Out_Offset : U64;
      Out_Buf    : out Byte_Array;
      Bytes_Got  : out Natural;
      Status     : out Status_Code);

private
   type ECM_Run is record
      Out_Start : U64 := 0; -- Byte offset in reconstructed .bin
      Out_Len   : U64 := 0; -- Byte length in reconstructed .bin
      In_Offset : U64 := 0; -- Byte offset of payload inside .ecm file
      Kind      : U8  := 0; -- 0=literal, 1=Mode1(2352/2051), 2=M2F1(2336/2052), 3=M2F2(2336/2328)
   end record;

   package Run_Vectors is new Ada.Containers.Vectors
     (Index_Type => Natural, Element_Type => ECM_Run);

   type ECM_Reader is limited record
      File      : Ada.Streams.Stream_IO.File_Type;
      Opened    : Boolean := False;
      Total_Out : U64     := 0;
      Runs      : Run_Vectors.Vector;
   end record;

end PSX.IO.ECM;
