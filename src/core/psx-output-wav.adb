with PSX.Endian;

package body PSX.Output.WAV
  with SPARK_Mode => On
is
   procedure Write_Header
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Data_Bytes  : U32;
      Out_Buf     : out Byte_Array;
      Status      : out Status_Code)
   is
      Block_Align : constant U16 := U16 (Channels) * 2;
      Byte_Rate   : constant U32 := U32 (Sample_Rate) * U32 (Block_Align);
      Riff_Size   : constant U32 :=
        (if Data_Bytes <= U32'Last - 36 then Data_Bytes + 36 else U32'Last);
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
      PSX.Endian.Write_U16_LE (Out_Buf, 34, 16); -- 16 bits/sample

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

end PSX.Output.WAV;