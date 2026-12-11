with PSX.Audio;

package PSX.Output.WAV
  with SPARK_Mode => On
is
   WAV_Header_Size : constant := 44;

   --  Write a 44-byte RIFF/WAVE 16-bit signed PCM header into Out_Buf (0..43).
   procedure Write_Header
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Data_Bytes  : U32;
      Out_Buf     : out Byte_Array;
      Status      : out Status_Code)
     with Global  => null,
          Depends => (Out_Buf => (Sample_Rate, Channels, Data_Bytes, Out_Buf),
                      Status  => Out_Buf),
          Pre     => Out_Buf'First = 0,
          Post    => (if Status = Ok then Out_Buf'Length >= WAV_Header_Size);

   --  Serialize I16 PCM samples into little-endian bytes.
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

end PSX.Output.WAV;