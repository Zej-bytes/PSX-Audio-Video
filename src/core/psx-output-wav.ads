with PSX.Audio;

package PSX.Output.WAV
  with SPARK_Mode => On
is
   WAV_Header_Size   : constant := 44;
   SMPL_Chunk_Size   : constant := 68; -- "smpl" (8) + 36 header + 24 single loop
   Max_LIST_Info_Size : constant := 256;

   subtype WAV_Bit_Depth is Positive
     with Static_Predicate => WAV_Bit_Depth in 16 | 24;

   subtype PCM24_Sample is I32 range -8_388_608 .. 8_388_607;

   --  Write a 44-byte RIFF/WAVE 16-bit or 24-bit signed PCM header into Out_Buf (0..43).
   --  Extra_Chunk_Bytes accounts for trailing RIFF chunks (smpl, LIST INFO) appended after data.
   procedure Write_Header
     (Sample_Rate       : PSX.Audio.Sample_Rate_Hz;
      Channels          : PSX.Audio.Channel_Count;
      Data_Bytes        : U32;
      Out_Buf           : out Byte_Array;
      Status            : out Status_Code;
      Bits_Per_Sample   : WAV_Bit_Depth := 16;
      Extra_Chunk_Bytes : U32 := 0)
     with Global  => null,
          Depends => (Out_Buf => (Sample_Rate, Channels, Data_Bytes, Out_Buf,
                                  Bits_Per_Sample, Extra_Chunk_Bytes),
                      Status  => Out_Buf),
          Pre     => Out_Buf'First = 0,
          Post    => (if Status = Ok then Out_Buf'Length >= WAV_Header_Size);

   --  Serialize I16 PCM samples into little-endian 16-bit bytes.
   procedure Serialize_PCM16
     (Samples    : I16_Array;
      Count      : Natural;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf    => (Samples, Count, Out_Buf),
                      Bytes_Used => (Count, Out_Buf),
                      Status     => (Count, Out_Buf)),
          Pre     => Samples'First = 0
                     and then Out_Buf'First = 0
                     and then Count <= Samples'Length,
          Post    => Bytes_Used <= Out_Buf'Length;

   --  Serialize signed 24-bit PCM samples (clamped to -8388608 .. 8388607) into
   --  packed 3-byte little-endian PCM24 bytes.
   procedure Serialize_PCM24
     (Samples    : I32_Array;
      Count      : Natural;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf    => (Samples, Count, Out_Buf),
                      Bytes_Used => (Count, Out_Buf),
                      Status     => (Count, Out_Buf)),
          Pre     => Samples'First = 0
                     and then Out_Buf'First = 0
                     and then Count <= Samples'Length,
          Post    => Bytes_Used <= Out_Buf'Length;

   --  Format a standard 68-byte RIFF 'smpl' sampler chunk encoding one forward
   --  hardware loop (Loop_Start .. Loop_End in sample frames).
   procedure Format_SMPL_Chunk
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Loop_Start  : U32;
      Loop_End    : U32;
      Out_Buf     : out Byte_Array;
      Bytes_Used  : out Natural)
     with Global  => null,
          Depends => (Out_Buf    => (Sample_Rate, Loop_Start, Loop_End, Out_Buf),
                      Bytes_Used => null),
          Pre     => Out_Buf'First = 0
                     and then Out_Buf'Length >= SMPL_Chunk_Size
                     and then Loop_End >= Loop_Start,
          Post    => Bytes_Used = SMPL_Chunk_Size;

   --  Format a standard RIFF 'LIST' 'INFO' metadata chunk carrying optional
   --  INAM (title), IPRD (product/disc), and ITRK (track number) subchunks.
   --  Strings longer than 64 characters are truncated cleanly; output is always even-sized.
   procedure Format_LIST_INFO_Chunk
     (Title      : String;
      Product    : String;
      Track_Str  : String;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural)
     with Global  => null,
          Depends => (Out_Buf    => (Title, Product, Track_Str, Out_Buf),
                      Bytes_Used => (Title, Product, Track_Str)),
          Pre     => Out_Buf'First = 0
                     and then Out_Buf'Length >= Max_LIST_Info_Size,
          Post    => Bytes_Used <= Max_LIST_Info_Size
                     and then Bytes_Used mod 2 = 0;

end PSX.Output.WAV;
