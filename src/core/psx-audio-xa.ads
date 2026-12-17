with PSX.CD;

package PSX.Audio.XA
  with SPARK_Mode => On
is
   Sound_Groups_Per_Sector : constant := 18;
   Bytes_Per_Sound_Group   : constant := 128;
   XA_Audio_Payload_Bytes  : constant := Sound_Groups_Per_Sector * Bytes_Per_Sound_Group; -- 2304

   --  Total I16 samples (L+R combined if stereo) produced by one XA sector
   Samples_Per_4Bit_Sector : constant := 18 * 8 * 28; -- 4032
   Samples_Per_8Bit_Sector : constant := 18 * 4 * 28; -- 2016
   Max_Samples_Per_Sector  : constant := Samples_Per_4Bit_Sector;

   function Sample_Rate (Coding : PSX.CD.XA_Coding_Info) return Sample_Rate_Hz
     with Global  => null,
          Depends => (Sample_Rate'Result => Coding),
          Contract_Cases =>
            (Coding.Half_Sample_Rate     => Sample_Rate'Result = 18900,
             not Coding.Half_Sample_Rate => Sample_Rate'Result = 37800);

   function Sample_Rate (Coding : PSX.CD.XA_Coding_Info) return Sample_Rate_Hz is
     (if Coding.Half_Sample_Rate then 18900 else 37800);

   function Channels (Coding : PSX.CD.XA_Coding_Info) return Channel_Count
     with Global  => null,
          Depends => (Channels'Result => Coding),
          Contract_Cases =>
            (Coding.Stereo     => Channels'Result = 2,
             not Coding.Stereo => Channels'Result = 1);

   function Channels (Coding : PSX.CD.XA_Coding_Info) return Channel_Count is
     (if Coding.Stereo then 2 else 1);

   function Samples_In_Sector (Coding : PSX.CD.XA_Coding_Info) return Positive
     with Global  => null,
          Depends => (Samples_In_Sector'Result => Coding),
          Contract_Cases =>
            (Coding.Bits_Per_Sample_8     => Samples_In_Sector'Result = Samples_Per_8Bit_Sector,
             not Coding.Bits_Per_Sample_8 => Samples_In_Sector'Result = Samples_Per_4Bit_Sector);

   function Samples_In_Sector (Coding : PSX.CD.XA_Coding_Info) return Positive is
     (if Coding.Bits_Per_Sample_8 then Samples_Per_8Bit_Sector
      else Samples_Per_4Bit_Sector);

   --  Decode a single Mode 2 Form 2 XA audio sector payload (at least 2304 bytes)
   --  into signed 16-bit PCM samples (interleaved L, R if Coding.Stereo).
   procedure Decode_Sector
     (Sector_Data     : Byte_Array;
      Coding          : PSX.CD.XA_Coding_Info;
      State           : in out Stereo_ADPCM_State;
      Out_PCM         : out I16_Array;
      Samples_Written : out Natural;
      Status          : out Status_Code)
     with Global  => null,
          Depends => (State           => (Sector_Data, Coding, State, Out_PCM),
                      Out_PCM         => (Sector_Data, Coding, State, Out_PCM),
                      Samples_Written => (Sector_Data, Coding, Out_PCM),
                      Status          => (Sector_Data, Coding, Out_PCM)),
          Pre     => Sector_Data'First = 0
                     and then Out_PCM'First = 0,
          Post    => Samples_Written <= Out_PCM'Length
                     and then (if Status = Ok then
                                 Samples_Written = Samples_In_Sector (Coding)
                               else
                                 Samples_Written = 0);

end PSX.Audio.XA;
