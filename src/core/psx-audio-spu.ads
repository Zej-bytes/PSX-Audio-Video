package PSX.Audio.SPU
  with SPARK_Mode => On
is
   SPU_Block_Bytes    : constant := 16;
   Samples_Per_Block  : constant := 28;
   VAG_Header_Bytes   : constant := 48;

   --  Big-endian "VAGp" magic
   VAG_Magic_BE : constant U32 := 16#5641_4770#;

   type SPU_Flags is record
      Loop_End    : Boolean := False; -- bit 0
      Loop_Repeat : Boolean := False; -- bit 1
      Loop_Start  : Boolean := False; -- bit 2
   end record;

   type Loop_Info is record
      Has_Loop   : Boolean := False;
      Loop_Start : U32     := 0; -- first sample index of loop
      Loop_End   : U32     := 0; -- last sample index of loop (inclusive)
   end record;

   --  Scan 16-byte SPU ADPCM block flag headers to locate hardware loop boundaries
   --  (Loop_Start bit 2 = 0x04, Loop_End + Loop_Repeat bits 0..1 = 0x03) in sample units.
   procedure Scan_Stream_Loop
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Byte_Len     : Natural;
      Info         : out Loop_Info)
     with Global  => null,
          Depends => (Info => (Data, Start_Offset, Byte_Len)),
          Pre     => Data'First = 0
                     and then Start_Offset <= Data'Length
                     and then Byte_Len <= Data'Length - Start_Offset,
          Post    => (if Info.Has_Loop then Info.Loop_End >= Info.Loop_Start);

   type VAG_Info is record
      Version     : U32            := 0;
      Data_Size   : U32            := 0;
      Sample_Rate : Sample_Rate_Hz := 44100;
      Channels    : Channel_Count  := 1;
      Name        : String (1 .. 16) := (others => ' ');
      Data_Offset : Natural        := VAG_Header_Bytes;
   end record;

   --  Parse a 48-byte PlayStation .VAG file header.
   procedure Parse_VAG_Header
     (Data   : Byte_Array;
      Info   : out VAG_Info;
      Status : out Status_Code)
     with Global  => null,
          Depends => (Info   => Data,
                      Status => Data),
          Pre     => Data'First = 0,
          Post    => (if Status = Ok then Info.Data_Offset = VAG_Header_Bytes);

   --  Parse and strictly validate a 48-byte PlayStation .VAG header at Offset
   --  inside a CD-ROM sector buffer (rejects false-positive "VAGp" matches).
   procedure Parse_VAG_Header_At
     (Data   : Byte_Array;
      Offset : Natural;
      Info   : out VAG_Info;
      Status : out Status_Code)
     with Global  => null,
          Depends => (Info   => (Data, Offset),
                      Status => (Data, Offset)),
          Pre     => Data'First = 0
                     and then Offset <= Data'Length,
          Post    => (if Status = Ok then
                         Info.Data_Offset = VAG_Header_Bytes
                         and then Info.Data_Size >= SPU_Block_Bytes
                         and then Info.Data_Size <= 16 * 1024 * 1024);

   --  Decode one 16-byte SPU ADPCM block into 28 signed 16-bit PCM samples.
   procedure Decode_Block
     (Data       : Byte_Array;
      Offset     : Natural;
      State      : in out ADPCM_Channel_State;
      Out_PCM    : in out I16_Array;
      Out_Offset : Natural;
      Flags      : out SPU_Flags)
     with Global  => null,
          Depends => (State   => (Data, Offset, State),
                      Out_PCM =>+ (Data, Offset, State, Out_Offset),
                      Flags   => (Data, Offset)),
          Pre     => Data'First = 0
                    and then Out_PCM'First = 0
                    and then Data'Length >= SPU_Block_Bytes
                    and then Offset <= Data'Length - SPU_Block_Bytes
                    and then Out_PCM'Length >= Samples_Per_Block
                    and then Out_Offset <= Out_PCM'Length - Samples_Per_Block;

   --  Decode a contiguous mono SPU ADPCM stream until EOF or Loop_End flag.
   procedure Decode_Mono_Stream
     (Data            : Byte_Array;
      Start_Offset    : Natural;
      Byte_Len        : Natural;
      State           : in out ADPCM_Channel_State;
      Out_PCM         : out I16_Array;
      Samples_Written : out Natural;
      Status          : out Status_Code)
     with Global  => null,
          Depends => (State           => (Data, Start_Offset, Byte_Len, State, Out_PCM),
                      Out_PCM         => (Data, Start_Offset, Byte_Len, State, Out_PCM),
                      Samples_Written => (Data, Start_Offset, Byte_Len, Out_PCM),
                      Status          => (Data, Start_Offset, Byte_Len, Out_PCM)),
          Pre     => Data'First = 0
                    and then Out_PCM'First = 0
                    and then Start_Offset <= Data'Length
                    and then Byte_Len <= Data'Length - Start_Offset,
          Post    => Samples_Written <= Out_PCM'Length;

   --  Decode all (Byte_Len / 16) raw SPU ADPCM blocks continuously without
   --  stopping on hardware DMA loop flags (used for Square FF8/FF9/CC movie
   --  audio sectors so L/R sample alignment and phase stay exact).
   procedure Decode_Raw_Blocks
     (Data            : Byte_Array;
      Start_Offset    : Natural;
      Byte_Len        : Natural;
      State           : in out ADPCM_Channel_State;
      Out_PCM         : out I16_Array;
      Samples_Written : out Natural;
      Status          : out Status_Code)
     with Global  => null,
          Depends => (State           => (Data, Start_Offset, Byte_Len, State, Out_PCM),
                      Out_PCM         => (Data, Start_Offset, Byte_Len, State, Out_PCM),
                      Samples_Written => (Byte_Len, Out_PCM),
                      Status          => (Byte_Len, Out_PCM)),
          Pre     => Data'First = 0
                    and then Out_PCM'First = 0
                    and then Start_Offset <= Data'Length
                    and then Byte_Len <= Data'Length - Start_Offset,
          Post    => Samples_Written <= Out_PCM'Length;

end PSX.Audio.SPU;
