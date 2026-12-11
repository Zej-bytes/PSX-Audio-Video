with PSX.Endian;

package body PSX.Output.WAV
  with SPARK_Mode => On
is
   procedure Write_Header
     (Sample_Rate       : PSX.Audio.Sample_Rate_Hz;
      Channels          : PSX.Audio.Channel_Count;
      Data_Bytes        : U32;
      Out_Buf           : out Byte_Array;
      Status            : out Status_Code;
      Bits_Per_Sample   : WAV_Bit_Depth := 16;
      Extra_Chunk_Bytes : U32 := 0)
   is
      Bytes_Per_Sample : constant U16 := U16 (Bits_Per_Sample / 8);
      Block_Align      : constant U16 := U16 (Channels) * Bytes_Per_Sample;
      Byte_Rate        : constant U32 := U32 (Sample_Rate) * U32 (Block_Align);
      Riff_64          : constant U64 := 36 + U64 (Data_Bytes) + U64 (Extra_Chunk_Bytes);
      Riff_Size        : constant U32 :=
        (if Riff_64 <= U64 (U32'Last) then U32 (Riff_64) else U32'Last);
   begin
      Out_Buf := (others => 0);
      if Out_Buf'Length < WAV_Header_Size then
         Status := Buffer_Too_Small;
         return;
      end if;

      Out_Buf (0) := Character'Pos ('R');
      Out_Buf (1) := Character'Pos ('I');
      Out_Buf (2) := Character'Pos ('F');
      Out_Buf (3) := Character'Pos ('F');
      PSX.Endian.Write_U32_LE (Out_Buf, 4, Riff_Size);

      Out_Buf (8)  := Character'Pos ('W');
      Out_Buf (9)  := Character'Pos ('A');
      Out_Buf (10) := Character'Pos ('V');
      Out_Buf (11) := Character'Pos ('E');

      Out_Buf (12) := Character'Pos ('f');
      Out_Buf (13) := Character'Pos ('m');
      Out_Buf (14) := Character'Pos ('t');
      Out_Buf (15) := Character'Pos (' ');
      PSX.Endian.Write_U32_LE (Out_Buf, 16, 16); -- PCM fmt chunk size
      PSX.Endian.Write_U16_LE (Out_Buf, 20, 1);  -- PCM format
      PSX.Endian.Write_U16_LE (Out_Buf, 22, U16 (Channels));
      PSX.Endian.Write_U32_LE (Out_Buf, 24, U32 (Sample_Rate));
      PSX.Endian.Write_U32_LE (Out_Buf, 28, Byte_Rate);
      PSX.Endian.Write_U16_LE (Out_Buf, 32, Block_Align);
      PSX.Endian.Write_U16_LE (Out_Buf, 34, U16 (Bits_Per_Sample));

      Out_Buf (36) := Character'Pos ('d');
      Out_Buf (37) := Character'Pos ('a');
      Out_Buf (38) := Character'Pos ('t');
      Out_Buf (39) := Character'Pos ('a');
      PSX.Endian.Write_U32_LE (Out_Buf, 40, Data_Bytes);

      Status := Ok;
   end Write_Header;

   procedure Serialize_PCM16
     (Samples    : I16_Array;
      Count      : Natural;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
   is
      V : I32;
      U : U16;
   begin
      Out_Buf    := (others => 0);
      Bytes_Used := 0;

      if Count > Out_Buf'Length / 2 then
         Status := Buffer_Too_Small;
         return;
      end if;

      for I in 0 .. Count - 1 loop
         V := I32 (Samples (I));
         if V < 0 then
            U := U16 (V + 65536);
         else
            U := U16 (V);
         end if;
         PSX.Endian.Write_U16_LE (Out_Buf, I * 2, U);
      end loop;

      Bytes_Used := Count * 2;
      Status     := Ok;
   end Serialize_PCM16;

   procedure Serialize_PCM24
     (Samples    : I32_Array;
      Count      : Natural;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural;
      Status     : out Status_Code)
   is
      V : I32;
      U : U32;
   begin
      Out_Buf    := (others => 0);
      Bytes_Used := 0;

      if Count > Out_Buf'Length / 3 then
         Status := Buffer_Too_Small;
         return;
      end if;

      for I in 0 .. Count - 1 loop
         V := Samples (I);
         if V < -8_388_608 then
            V := -8_388_608;
         elsif V > 8_388_607 then
            V := 8_388_607;
         end if;
         if V < 0 then
            U := U32 (V + 16_777_216);
         else
            U := U32 (V);
         end if;
         Out_Buf (I * 3)     := U8 (U and 16#FF#);
         Out_Buf (I * 3 + 1) := U8 (Shift_Right (U, 8) and 16#FF#);
         Out_Buf (I * 3 + 2) := U8 (Shift_Right (U, 16) and 16#FF#);
      end loop;

      Bytes_Used := Count * 3;
      Status     := Ok;
   end Serialize_PCM24;

   procedure Format_SMPL_Chunk
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Loop_Start  : U32;
      Loop_End    : U32;
      Out_Buf     : out Byte_Array;
      Bytes_Used  : out Natural)
   is
      --  Sample period in nanoseconds: round(1e9 / Sample_Rate)
      Period_NS : constant U32 :=
        U32 ((U64 (1_000_000_000) + U64 (Sample_Rate / 2)) / U64 (Sample_Rate));
   begin
      Out_Buf := (others => 0);
      Out_Buf (0) := Character'Pos ('s');
      Out_Buf (1) := Character'Pos ('m');
      Out_Buf (2) := Character'Pos ('p');
      Out_Buf (3) := Character'Pos ('l');
      PSX.Endian.Write_U32_LE (Out_Buf, 4, 60);         -- chunk payload = 36 + 24
      PSX.Endian.Write_U32_LE (Out_Buf, 8, 0);          -- Manufacturer
      PSX.Endian.Write_U32_LE (Out_Buf, 12, 0);         -- Product
      PSX.Endian.Write_U32_LE (Out_Buf, 16, Period_NS); -- Sample Period (ns)
      PSX.Endian.Write_U32_LE (Out_Buf, 20, 60);        -- MIDI Unity Note (Middle C)
      PSX.Endian.Write_U32_LE (Out_Buf, 24, 0);         -- MIDI Pitch Fraction
      PSX.Endian.Write_U32_LE (Out_Buf, 28, 0);         -- SMPTE Format
      PSX.Endian.Write_U32_LE (Out_Buf, 32, 0);         -- SMPTE Offset
      PSX.Endian.Write_U32_LE (Out_Buf, 36, 1);         -- Num Sample Loops = 1
      PSX.Endian.Write_U32_LE (Out_Buf, 40, 0);         -- Sampler Data = 0
      --  Loop 0 (24 bytes at offset 44..67):
      PSX.Endian.Write_U32_LE (Out_Buf, 44, 0);          -- Cue Point ID
      PSX.Endian.Write_U32_LE (Out_Buf, 48, 0);          -- Type = 0 (Forward)
      PSX.Endian.Write_U32_LE (Out_Buf, 52, Loop_Start); -- Start sample
      PSX.Endian.Write_U32_LE (Out_Buf, 56, Loop_End);   -- End sample
      PSX.Endian.Write_U32_LE (Out_Buf, 60, 0);          -- Fraction
      PSX.Endian.Write_U32_LE (Out_Buf, 64, 0);          -- Play Count (0 = infinite)
      Bytes_Used := SMPL_Chunk_Size;
   end Format_SMPL_Chunk;

   procedure Append_Info_Subchunk
     (Out_Buf        : in out Byte_Array;
      Pos            : in out Natural;
      C0, C1, C2, C3 : Character;
      Text           : String)
     with Global  => null,
          Depends => (Out_Buf =>+ (Pos, C0, C1, C2, C3, Text),
                      Pos     =>+ Text),
          Pre     => Out_Buf'First = 0
                     and then Out_Buf'Length >= Max_LIST_Info_Size
                     and then Pos <= Max_LIST_Info_Size - 74
                     and then Pos mod 2 = 0,
          Post    => Pos >= Pos'Old
                     and then Pos <= Pos'Old + 74
                     and then Pos <= Max_LIST_Info_Size
                     and then Pos mod 2 = 0
   is
      Take     : constant Natural := Natural'Min (Text'Length, 64);
      Data_Len : constant Natural := Take + 1; -- include NUL terminator
      Pad_Byte : constant Natural := Data_Len mod 2;
   begin
      if Take = 0 then
         return;
      end if;

      Out_Buf (Pos)     := Character'Pos (C0);
      Out_Buf (Pos + 1) := Character'Pos (C1);
      Out_Buf (Pos + 2) := Character'Pos (C2);
      Out_Buf (Pos + 3) := Character'Pos (C3);
      PSX.Endian.Write_U32_LE (Out_Buf, Pos + 4, U32 (Data_Len));
      Pos := Pos + 8;

      for I in 0 .. Take - 1 loop
         pragma Loop_Invariant (Pos = Pos'Loop_Entry + I);
         declare
            Ch : constant Character := Text (Text'First + I);
         begin
            if Character'Pos (Ch) in 32 .. 126 then
               Out_Buf (Pos) := U8 (Character'Pos (Ch));
            else
               Out_Buf (Pos) := Character'Pos (' ');
            end if;
         end;
         Pos := Pos + 1;
      end loop;

      Out_Buf (Pos) := 0;
      Pos := Pos + 1;
      if Pad_Byte = 1 then
         Out_Buf (Pos) := 0;
         Pos := Pos + 1;
      end if;
   end Append_Info_Subchunk;

   procedure Format_LIST_INFO_Chunk
     (Title      : String;
      Product    : String;
      Track_Str  : String;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural)
   is
      Pos : Natural := 12; -- 8-byte "LIST" + size + 4-byte "INFO"
   begin
      Out_Buf := (others => 0);
      if Title'Length = 0 and then Product'Length = 0 and then Track_Str'Length = 0 then
         Bytes_Used := 0;
         return;
      end if;

      Out_Buf (0)  := Character'Pos ('L');
      Out_Buf (1)  := Character'Pos ('I');
      Out_Buf (2)  := Character'Pos ('S');
      Out_Buf (3)  := Character'Pos ('T');
      Out_Buf (8)  := Character'Pos ('I');
      Out_Buf (9)  := Character'Pos ('N');
      Out_Buf (10) := Character'Pos ('F');
      Out_Buf (11) := Character'Pos ('O');

      --  Each subchunk takes at most 8 + 64 + 1 + 1 = 74 bytes (3 * 74 + 12 = 234 <= 256)
      Append_Info_Subchunk (Out_Buf, Pos, 'I', 'N', 'A', 'M', Title);
      Append_Info_Subchunk (Out_Buf, Pos, 'I', 'P', 'R', 'D', Product);
      Append_Info_Subchunk (Out_Buf, Pos, 'I', 'T', 'R', 'K', Track_Str);

      if Pos = 12 then
         Bytes_Used := 0;
         return;
      end if;

      PSX.Endian.Write_U32_LE (Out_Buf, 4, U32 (Pos - 8));
      Bytes_Used := Pos;
   end Format_LIST_INFO_Chunk;

end PSX.Output.WAV;
