with PSX.Endian;

package body PSX.Audio.SPU
  with SPARK_Mode => On
is
   function Sign_Extend_4 (Nibble : U8) return I32 is
     (if (Nibble and 16#08#) /= 0 then I32 (Nibble and 16#0F#) - 16
      else I32 (Nibble and 16#0F#))
     with Global => null;

   type Shift_Pow2_Table is array (0 .. 12) of I32;
   Pow2_Table : constant Shift_Pow2_Table :=
     (1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096);

   function Shift_Left_4 (V : I32; Amount : Natural) return I32
     with Global => null,
          Pre    => V in -8 .. 7 and then Amount <= 12,
          Post   => Shift_Left_4'Result in -32_768 .. 32_767
   is
   begin
      return V * Pow2_Table (Amount);
   end Shift_Left_4;

   procedure Parse_VAG_Header
     (Data   : Byte_Array;
      Info   : out VAG_Info;
      Status : out Status_Code)
   is
      Magic : U32;
      Rate  : U32;
      Ch    : U8;
   begin
      Info := (others => <>);
      if Data'Length < VAG_Header_Bytes then
         Status := Truncated_Input;
         return;
      end if;

      Magic := PSX.Endian.Read_U32_BE (Data, 0);
      if Magic /= VAG_Magic_BE then
         Status := Invalid_Header;
         return;
      end if;

      Info.Version   := PSX.Endian.Read_U32_BE (Data, 4);
      Info.Data_Size := PSX.Endian.Read_U32_BE (Data, 12);
      Rate           := PSX.Endian.Read_U32_BE (Data, 16);
      if Rate >= 1000 and then Rate <= 96000 then
         Info.Sample_Rate := Sample_Rate_Hz (Rate);
      else
         Info.Sample_Rate := 44100;
      end if;

      Ch := Data (30);
      if Ch = 2 then
         Info.Channels := 2;
      else
         Info.Channels := 1;
      end if;

      for I in 0 .. 15 loop
         declare
            C : constant U8 := Data (32 + I);
         begin
            if C >= 32 and then C <= 126 then
               Info.Name (I + 1) := Character'Val (C);
            else
               Info.Name (I + 1) := ' ';
            end if;
         end;
      end loop;

      Info.Data_Offset := VAG_Header_Bytes;
      Status           := Ok;
   end Parse_VAG_Header;

   procedure Parse_VAG_Header_At
     (Data   : Byte_Array;
      Offset : Natural;
      Info   : out VAG_Info;
      Status : out Status_Code)
   is
      Magic    : U32;
      Ver      : U32;
      Size_Val : U32;
      Rate     : U32;
      Ch       : U8;
      Max_VAG  : constant U32 := 16 * 1024 * 1024;
   begin
      Info := (others => <>);
      if Data'Length - Offset < VAG_Header_Bytes then
         Status := Truncated_Input;
         return;
      end if;

      Magic := PSX.Endian.Read_U32_BE (Data, Offset);
      if Magic /= VAG_Magic_BE then
         Status := Invalid_Header;
         return;
      end if;

      Ver      := PSX.Endian.Read_U32_BE (Data, Offset + 4);
      Size_Val := PSX.Endian.Read_U32_BE (Data, Offset + 12);
      Rate     := PSX.Endian.Read_U32_BE (Data, Offset + 16);
      Ch       := Data (Offset + 30);

      --  Strict sanity bounds to prevent false positives in raw sector scans
      if Ver > 16#0001_0000#
        or else Size_Val < SPU_Block_Bytes
        or else Size_Val > Max_VAG
        or else (Size_Val mod SPU_Block_Bytes) /= 0
        or else Rate < 4000
        or else Rate > 48000
        or else (Ch /= 0 and then Ch /= 1 and then Ch /= 2)
      then
         Status := Invalid_Header;
         return;
      end if;

      Info.Version     := Ver;
      Info.Data_Size   := Size_Val;
      Info.Sample_Rate := Sample_Rate_Hz (Rate);
      Info.Channels    := (if Ch = 2 then 2 else 1);

      for I in 0 .. 15 loop
         declare
            C : constant U8 := Data (Offset + 32 + I);
         begin
            if C >= 32 and then C <= 126 then
               Info.Name (I + 1) := Character'Val (C);
            else
               Info.Name (I + 1) := ' ';
            end if;
         end;
      end loop;

      Info.Data_Offset := VAG_Header_Bytes;
      Status           := Ok;
   end Parse_VAG_Header_At;

   procedure Decode_Block_Samples
     (Data       : Byte_Array;
      Offset     : Natural;
      State      : in out ADPCM_Channel_State;
      Out_PCM    : in out I16_Array;
      Out_Offset : Natural)
     with Global  => null,
          Depends => (State   =>+ (Data, Offset),
                      Out_PCM =>+ (Data, Offset, State, Out_Offset)),
          Pre     => Data'First = 0
                    and then Out_PCM'First = 0
                    and then Data'Length >= SPU_Block_Bytes
                    and then Offset <= Data'Length - SPU_Block_Bytes
                    and then Out_PCM'Length >= Samples_Per_Block
                    and then Out_Offset <= Out_PCM'Length - Samples_Per_Block
   is
      Param    : constant U8 := Data (Offset);
      Shift    : Natural := Natural (Param and 16#0F#);
      Flt_Raw  : constant Natural := Natural (Shift_Right (Param, 4) and 16#0F#);
      Flt      : constant Filter_Index := (if Flt_Raw <= 4 then Flt_Raw else 0);
      Sample   : I16;
   begin
      if Shift > 12 then
         Shift := 9;
      end if;

      for I in 0 .. 13 loop
         declare
            B     : constant U8 := Data (Offset + 2 + I);
            Lo_D  : constant I32 := Shift_Left_4 (Sign_Extend_4 (B and 16#0F#), 12 - Shift);
            Hi_D  : constant I32 := Shift_Left_4 (Sign_Extend_4 (Shift_Right (B, 4)), 12 - Shift);
         begin
            Step_ADPCM_Filter (Lo_D, Flt, State, Sample);
            Out_PCM (Out_Offset + I * 2) := Sample;

            Step_ADPCM_Filter (Hi_D, Flt, State, Sample);
            Out_PCM (Out_Offset + I * 2 + 1) := Sample;
         end;
      end loop;
   end Decode_Block_Samples;

   procedure Scan_Stream_Loop
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Byte_Len     : Natural;
      Info         : out Loop_Info)
   is
      Num_Blocks : constant Natural := Byte_Len / SPU_Block_Bytes;
      Have_Start : Boolean := False;
      Start_Smp  : U32 := 0;
   begin
      Info := (Has_Loop => False, Loop_Start => 0, Loop_End => 0);

      for B in 0 .. Num_Blocks - 1 loop
         pragma Loop_Invariant (U64 (B) * U64 (Samples_Per_Block) <= U64 (U32'Last));
         pragma Loop_Invariant (if Have_Start then Start_Smp <= U32 (B) * U32 (Samples_Per_Block));
         declare
            Off    : constant Natural := Start_Offset + B * SPU_Block_Bytes;
            Flag_B : constant U8 := Data (Off + 1);
            Is_End : constant Boolean := (Flag_B and 16#01#) /= 0;
            Is_Rep : constant Boolean := (Flag_B and 16#02#) /= 0;
            Is_St  : constant Boolean := (Flag_B and 16#04#) /= 0;
            Blk_S0 : constant U64 := U64 (B) * U64 (Samples_Per_Block);
            Blk_S1 : constant U64 := Blk_S0 + U64 (Samples_Per_Block - 1);
         begin
            exit when Blk_S1 > U64 (U32'Last);
            if Is_St and then not Have_Start then
               Start_Smp  := U32 (Blk_S0);
               Have_Start := True;
            end if;
            if Is_End then
               if Is_Rep then
                  Info :=
                    (Has_Loop   => True,
                     Loop_Start => (if Have_Start then Start_Smp else 0),
                     Loop_End   => U32 (Blk_S1));
               end if;
               exit;
            end if;
         end;
      end loop;
   end Scan_Stream_Loop;

   procedure Decode_Block
     (Data       : Byte_Array;
      Offset     : Natural;
      State      : in out ADPCM_Channel_State;
      Out_PCM    : in out I16_Array;
      Out_Offset : Natural;
      Flags      : out SPU_Flags)
   is
      Flag_B : constant U8 := Data (Offset + 1);
   begin
      Flags :=
        (Loop_End    => (Flag_B and 16#01#) /= 0,
         Loop_Repeat => (Flag_B and 16#02#) /= 0,
         Loop_Start  => (Flag_B and 16#04#) /= 0);

      Decode_Block_Samples
        (Data       => Data,
         Offset     => Offset,
         State      => State,
         Out_PCM    => Out_PCM,
         Out_Offset => Out_Offset);
   end Decode_Block;

   procedure Decode_Mono_Stream
     (Data            : Byte_Array;
      Start_Offset    : Natural;
      Byte_Len        : Natural;
      State           : in out ADPCM_Channel_State;
      Out_PCM         : out I16_Array;
      Samples_Written : out Natural;
      Status          : out Status_Code)
   is
      Num_Blocks : constant Natural := Byte_Len / SPU_Block_Bytes;
      Out_Pos    : Natural := 0;
      Flags      : SPU_Flags;
   begin
      Out_PCM := (others => 0);

      for B in 0 .. Num_Blocks - 1 loop
         pragma Loop_Invariant (Out_Pos <= Out_PCM'Length);
         if Out_PCM'Length - Out_Pos < Samples_Per_Block then
            Samples_Written := Out_Pos;
            Status          := Buffer_Too_Small;
            return;
         end if;

         Decode_Block
           (Data       => Data,
            Offset     => Start_Offset + B * SPU_Block_Bytes,
            State      => State,
            Out_PCM    => Out_PCM,
            Out_Offset => Out_Pos,
            Flags      => Flags);
         Out_Pos := Out_Pos + Samples_Per_Block;

         if Flags.Loop_End and then not Flags.Loop_Repeat then
            exit;
         end if;
      end loop;

      Samples_Written := Out_Pos;
      Status          := Ok;
   end Decode_Mono_Stream;

   procedure Decode_Raw_Blocks
     (Data            : Byte_Array;
      Start_Offset    : Natural;
      Byte_Len        : Natural;
      State           : in out ADPCM_Channel_State;
      Out_PCM         : out I16_Array;
      Samples_Written : out Natural;
      Status          : out Status_Code)
   is
      Num_Blocks : constant Natural := Byte_Len / SPU_Block_Bytes;
      Out_Pos    : Natural := 0;
   begin
      Out_PCM := (others => 0);

      for B in 0 .. Num_Blocks - 1 loop
         pragma Loop_Invariant (Out_Pos <= Out_PCM'Length);
         if Out_PCM'Length - Out_Pos < Samples_Per_Block then
            Samples_Written := Out_Pos;
            Status          := Buffer_Too_Small;
            return;
         end if;

         Decode_Block_Samples
           (Data       => Data,
            Offset     => Start_Offset + B * SPU_Block_Bytes,
            State      => State,
            Out_PCM    => Out_PCM,
            Out_Offset => Out_Pos);
         Out_Pos := Out_Pos + Samples_Per_Block;
      end loop;

      Samples_Written := Out_Pos;
      Status          := Ok;
   end Decode_Raw_Blocks;

end PSX.Audio.SPU;
