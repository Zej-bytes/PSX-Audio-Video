package PSX.CD
  with SPARK_Mode => On
is
   --  Standard CD-ROM image sector sizes
   Sector_Size_ISO_2048 : constant := 2048;  -- Mode 1 / Mode 2 Form 1 user data only
   Sector_Size_M2_2336  : constant := 2336;  -- Mode 2 without 12B sync + 4B header
   Sector_Size_Raw_2352 : constant := 2352;  -- Raw BIN/IMG CD-ROM sector
   Sector_Size_MDF_2448 : constant := 2448;  -- Raw 2352 + 96B subchannel R-W

   Max_Sector_Size   : constant := Sector_Size_MDF_2448;
   Form1_Data_Size   : constant := 2048;
   Form2_Data_Size   : constant := 2324;

   subtype Raw_Sector_Size is Positive range 2048 .. 2448
     with Static_Predicate =>
       Raw_Sector_Size in Sector_Size_ISO_2048 | Sector_Size_M2_2336
                        | Sector_Size_Raw_2352 | Sector_Size_MDF_2448;

   subtype Sector_Buffer is Byte_Array (0 .. Max_Sector_Size - 1);

   type Sector_Format is
     (Fmt_ISO_2048,
      Fmt_Mode2_2336,
      Fmt_Raw_2352,
      Fmt_Raw_2448);

   function Bytes_Per_Sector (Fmt : Sector_Format) return Raw_Sector_Size
     with Global  => null,
          Depends => (Bytes_Per_Sector'Result => Fmt),
          Post    => Bytes_Per_Sector'Result <= Max_Sector_Size;

   function Bytes_Per_Sector (Fmt : Sector_Format) return Raw_Sector_Size is
     (case Fmt is
        when Fmt_ISO_2048   => Sector_Size_ISO_2048,
        when Fmt_Mode2_2336 => Sector_Size_M2_2336,
        when Fmt_Raw_2352   => Sector_Size_Raw_2352,
        when Fmt_Raw_2448   => Sector_Size_MDF_2448);

   type Sector_Mode is
     (Mode_Unknown,
      Mode_Audio_CDDA,
      Mode_1,
      Mode_2_Formless,
      Mode_2_Form_1,
      Mode_2_Form_2);

   type MSF_Address is record
      Minute : U8 := 0;
      Second : U8 := 0;
      Frame  : U8 := 0;
   end record;

   type XA_Submode is record
      End_Of_Record : Boolean := False; -- bit 0
      Video         : Boolean := False; -- bit 1
      Audio         : Boolean := False; -- bit 2
      Data          : Boolean := False; -- bit 3
      Trigger       : Boolean := False; -- bit 4
      Form_2        : Boolean := False; -- bit 5 (0 = Form 1, 1 = Form 2)
      Real_Time     : Boolean := False; -- bit 6
      End_Of_File   : Boolean := False; -- bit 7
   end record;

   type XA_Coding_Info is record
      Stereo          : Boolean := False; -- bit 0 (0=Mono, 1=Stereo)
      Half_Sample_Rate : Boolean := False; -- bit 2 (0=37800Hz, 1=18900Hz)
      Bits_Per_Sample_8 : Boolean := False; -- bit 4 (0=4-bit, 1=8-bit)
      Emphasis        : Boolean := False; -- bit 6
   end record;

   type XA_Subheader is record
      Valid        : Boolean        := False;
      File_Number  : U8             := 0;
      Channel      : U8             := 0;
      Submode_Raw  : U8             := 0;
      Coding_Raw   : U8             := 0;
      Submode      : XA_Submode     := (others => False);
      Coding       : XA_Coding_Info := (others => False);
   end record;

   type Parsed_Sector is record
      Has_Sync    : Boolean      := False;
      Has_Header  : Boolean      := False;
      MSF         : MSF_Address  := (0, 0, 0);
      Mode        : Sector_Mode  := Mode_Unknown;
      Subheader   : XA_Subheader := (others => <>);
      Data_Offset : Natural      := 0;
      Data_Length : Natural      := 0;
   end record;

   --  Check whether Data (Offset .. Offset + 11) matches CD-ROM sync pattern
   --  00 FF FF FF FF FF FF FF FF FF FF 00.
   function Has_CD_Sync (Data : Byte_Array; Offset : Natural) return Boolean
     with Global  => null,
          Depends => (Has_CD_Sync'Result => (Data, Offset)),
          Pre     => Data'Length >= 12
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 11;

   --  Decode a BCD byte (0x00 .. 0x99) into binary 0 .. 99.
   procedure Decode_BCD
     (Raw   : U8;
      Value : out U8;
      Valid : out Boolean)
     with Global  => null,
          Depends => (Value => Raw,
                      Valid => Raw),
          Post    => (if Valid then
                        Value <= 99
                        and then Value = (Raw / 16) * 10 + (Raw mod 16)
                      else Value = 0);

   --  Exact range of MSF-to-LBA conversions (-150 .. 1,166,730)
   subtype LBA_Offset is Integer range -150 .. 1_166_730;

   --  Convert MSF to logical sector index (subtracting 2-second 150-sector lead-in).
   function MSF_To_LBA (Addr : MSF_Address) return LBA_Offset
     with Global  => null,
          Depends => (MSF_To_LBA'Result => Addr),
          Post    => MSF_To_LBA'Result =
                       ((LBA_Offset (Addr.Minute) * 60 + LBA_Offset (Addr.Second)) * 75
                        + LBA_Offset (Addr.Frame) - 150);

   --  Parse submode and coding info bytes.
   function Parse_Submode (B : U8) return XA_Submode
     with Global  => null,
          Depends => (Parse_Submode'Result => B);

   function Parse_Coding_Info (B : U8) return XA_Coding_Info
     with Global  => null,
          Depends => (Parse_Coding_Info'Result => B);

   --  Parse a single CD-ROM sector according to its known container format.
   --  Guarantees Data_Offset + Data_Length <= Bytes_Per_Sector (Fmt).
   procedure Parse_Sector
     (Raw    : Byte_Array;
      Fmt    : Sector_Format;
      Result : out Parsed_Sector)
     with Global  => null,
          Depends => (Result => (Raw, Fmt)),
          Pre     => Raw'First = 0
                     and then Raw'Length >= Bytes_Per_Sector (Fmt),
          Post    => Result.Data_Offset <= Bytes_Per_Sector (Fmt)
                     and then Result.Data_Length <= Bytes_Per_Sector (Fmt) - Result.Data_Offset
                     and then Result.Data_Length <= Max_Sector_Size;

   --  Detect sector format from the first >= 4896 bytes (2 max sectors) of a disc image.
   function Detect_Format (Header_Bytes : Byte_Array; File_Size : U64) return Sector_Format
     with Global  => null,
          Depends => (Detect_Format'Result => (Header_Bytes, File_Size)),
          Pre     => Header_Bytes'First = 0;

   --  Helper predicates on parsed sectors
   function Is_XA_Audio (S : Parsed_Sector) return Boolean
     with Global  => null,
          Depends => (Is_XA_Audio'Result => S);

   function Is_Mode2_Form1 (S : Parsed_Sector) return Boolean
     with Global  => null,
          Depends => (Is_Mode2_Form1'Result => S);

   function Is_Mode2_Form2 (S : Parsed_Sector) return Boolean
     with Global  => null,
          Depends => (Is_Mode2_Form2'Result => S);

   function Is_XA_Audio (S : Parsed_Sector) return Boolean is
     (S.Mode = Mode_2_Form_2
      and then S.Subheader.Valid
      and then S.Subheader.Submode.Audio
      and then S.Subheader.Submode.Real_Time
      and then S.Data_Length = Form2_Data_Size);

   function Is_Mode2_Form1 (S : Parsed_Sector) return Boolean is
     (S.Mode = Mode_2_Form_1 and then S.Data_Length = Form1_Data_Size);

   function Is_Mode2_Form2 (S : Parsed_Sector) return Boolean is
     (S.Mode = Mode_2_Form_2 and then S.Data_Length = Form2_Data_Size);

end PSX.CD;
