with PSX.Video.BS;

package PSX.Video.STR
  with SPARK_Mode => On
is
   --  Standard PlayStation 1 STR video sector header (32 bytes at start of sector user data)
   STR_Header_Size   : constant := 32;
   STR_Chunk_Payload : constant := 2016; -- 2048 - 32
   STR_Magic_LE      : constant U32 := 16#8001_0160#;

   Max_Chunks_Per_Frame : constant := 64;
   Max_Demuxed_Frame    : constant := Max_Chunks_Per_Frame * STR_Chunk_Payload; -- 129,024 bytes

   subtype STR_Chunk_Count is Positive range 1 .. Max_Chunks_Per_Frame;

   type STR_Sector_Header is record
      Chunk_Index  : Natural := 0;
      Chunk_Count  : STR_Chunk_Count := 1;
      Frame_Number : U32 := 0;
      Demuxed_Size : U32 := 0;
      Width        : Video_Width := 320;
      Height       : Video_Height := 240;
      BS_Hdr       : PSX.Video.BS.BS_Header := (others => <>);
   end record;

   --  Parse and validate a standard 32-byte STR video sector header from Sector_Data (0..).
   procedure Parse_Sector_Header
     (Sector_Data : Byte_Array;
      Header      : out STR_Sector_Header;
      Status      : out Status_Code)
     with Global  => null,
          Depends => (Header => Sector_Data,
                      Status => Sector_Data),
          Pre     => Sector_Data'First = 0,
          Post    => (if Status = Ok then
                        Header.Chunk_Index < Header.Chunk_Count);

   --  Stateful multi-sector STR frame assembler (caller-owned state -> thread-safe).
   type Frame_Assembler is record
      Active           : Boolean := False;
      Frame_Number     : U32 := 0;
      Expected_Chunks  : STR_Chunk_Count := 1;
      Next_Chunk       : Natural := 0;
      Width            : Video_Width := 320;
      Height           : Video_Height := 240;
      BS_Hdr           : PSX.Video.BS.BS_Header := (others => <>);
      Bytes_Filled     : Natural := 0;
      First_Sector     : Sector_Index := 0;
      Last_Sector      : Sector_Index := 0;
   end record
     with Dynamic_Predicate => Frame_Assembler.Next_Chunk <= Frame_Assembler.Expected_Chunks;

   procedure Reset_Assembler (A : out Frame_Assembler)
     with Global  => null,
          Depends => (A => null),
          Post    => not A.Active
                     and then A.Next_Chunk = 0
                     and then A.Bytes_Filled = 0;

   --  Feed one standard STR sector payload (2048 bytes) into the assembler.
   --  When the final chunk arrives, Frame_Complete := True and Frame_Buf (0 .. Frame_Len - 1)
   --  holds the reassembled BS bitstream (without the 8-byte BS header, which is in A.BS_Hdr).
   procedure Feed_Sector
     (A              : in out Frame_Assembler;
      Sector_Num     : Sector_Index;
      Sector_Data    : Byte_Array;
      Frame_Buf      : in out Byte_Array;
      Frame_Complete : out Boolean;
      Frame_Len      : out Natural;
      Status         : out Status_Code)
     with Global  => null,
          Depends => (A              =>+ (Sector_Num, Sector_Data, Frame_Buf),
                      Frame_Buf      =>+ (A, Sector_Data),
                      Frame_Complete => (A, Sector_Data, Frame_Buf),
                      Frame_Len      => (A, Sector_Data, Frame_Buf),
                      Status         => (A, Sector_Data, Frame_Buf)),
          Pre     => Sector_Data'First = 0
                     and then Frame_Buf'First = 0,
          Post    => Frame_Len <= Frame_Buf'Length
                     and then (if Frame_Complete then
                                 Status = Ok
                                 and then not A.Active
                                 and then A.Next_Chunk = A.Expected_Chunks
                                 and then Frame_Len = A.Bytes_Filled)
                     and then (if Status /= Ok then
                                 not Frame_Complete and then Frame_Len = 0);

end PSX.Video.STR;
