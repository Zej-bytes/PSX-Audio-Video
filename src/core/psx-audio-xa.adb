package body PSX.Audio.XA
  with SPARK_Mode => On
is
   function Sign_Extend_4 (Nibble : U8) return I32 is
     (if (Nibble and 16#08#) /= 0 then I32 (Nibble and 16#0F#) - 16
      else I32 (Nibble and 16#0F#))
     with Global => null;

   function Sign_Extend_8 (B : U8) return I32 is
     (if B >= 128 then I32 (B) - 256 else I32 (B))
     with Global => null;

   type Shift_Pow2_Table is array (0 .. 12) of I32;
   Pow2_Table : constant Shift_Pow2_Table :=
     (1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096);

   function Shift_Left_I32 (V : I32; Amount : Natural) return I32
     with Global => null,
          Pre    => V in -128 .. 127 and then Amount <= 12,
          Post   => Shift_Left_I32'Result in -524_288 .. 524_288
   is
   begin
      return V * Pow2_Table (Amount);
   end Shift_Left_I32;

   procedure Decode_Sector
     (Sector_Data     : Byte_Array;
      Coding          : PSX.CD.XA_Coding_Info;
      State           : in out Stereo_ADPCM_State;
      Out_PCM         : out I16_Array;
      Samples_Written : out Natural;
      Status          : out Status_Code)
   is
      Need_Samples : constant Positive := Samples_In_Sector (Coding);
      Out_Pos      : Natural := 0;
   begin
      Out_PCM         := (others => 0);
      Samples_Written := 0;

      if Sector_Data'Length < XA_Audio_Payload_Bytes then
         Status := Truncated_Input;
         return;
      end if;
      if Out_PCM'Length < Need_Samples then
         Status := Buffer_Too_Small;
         return;
      end if;

      if not Coding.Bits_Per_Sample_8 then
         --  4-bit CD-XA ADPCM: 18 sound groups x 8 sound units x 28 samples
         for SG in 0 .. Sound_Groups_Per_Sector - 1 loop
            pragma Loop_Invariant (Out_Pos = SG * 224);
            declare
               SG_Base : constant Natural := SG * Bytes_Per_Sound_Group;
            begin
               if Coding.Stereo then
                  --  4 stereo pairs: (SU=0 L, SU=1 R), (2,3), (4,5), (6,7)
                  for Pair in 0 .. 3 loop
                     pragma Loop_Invariant (Out_Pos = (SG * 4 + Pair) * 56);
                     declare
                        SU_L   : constant Natural := Pair * 2;
                        SU_R   : constant Natural := Pair * 2 + 1;
                        P_L    : constant U8 := Sector_Data (SG_Base + 4 + SU_L);
                        P_R    : constant U8 := Sector_Data (SG_Base + 4 + SU_R);
                        Sh_L   : Natural := Natural (P_L and 16#0F#);
                        Sh_R   : Natural := Natural (P_R and 16#0F#);
                        Flt_L  : constant Filter_Index := Natural (Shift_Right (P_L, 4) and 16#03#);
                        Flt_R  : constant Filter_Index := Natural (Shift_Right (P_R, 4) and 16#03#);
                        S_L, S_R : I16;
                     begin
                        if Sh_L > 12 then
                           Sh_L := 9;
                        end if;
                        if Sh_R > 12 then
                           Sh_R := 9;
                        end if;

                        for I in 0 .. 27 loop
                           pragma Loop_Invariant (Out_Pos = (SG * 4 + Pair) * 56 + I * 2);
                           declare
                              B    : constant U8 := Sector_Data (SG_Base + 16 + I * 4 + Pair);
                              D_L  : constant I32 := Shift_Left_I32 (Sign_Extend_4 (B and 16#0F#), 12 - Sh_L);
                              D_R  : constant I32 := Shift_Left_I32 (Sign_Extend_4 (Shift_Right (B, 4)), 12 - Sh_R);
                           begin
                              Step_ADPCM_Filter (D_L, Flt_L, State.Left, S_L);
                              Step_ADPCM_Filter (D_R, Flt_R, State.Right, S_R);
                              Out_PCM (Out_Pos)     := S_L;
                              Out_PCM (Out_Pos + 1) := S_R;
                              Out_Pos := Out_Pos + 2;
                           end;
                        end loop;
                     end;
                  end loop;
               else
                  --  Mono: 8 sequential sound units
                  for SU in 0 .. 7 loop
                     pragma Loop_Invariant (Out_Pos = (SG * 8 + SU) * 28);
                     declare
                        Param : constant U8 := Sector_Data (SG_Base + 4 + SU);
                        Sh    : Natural := Natural (Param and 16#0F#);
                        Flt   : constant Filter_Index := Natural (Shift_Right (Param, 4) and 16#03#);
                        Byte_Col : constant Natural := SU / 2;
                        High_Nib : constant Boolean := (SU mod 2) = 1;
                        Sample   : I16;
                     begin
                        if Sh > 12 then
                           Sh := 9;
                        end if;

                        for I in 0 .. 27 loop
                           pragma Loop_Invariant (Out_Pos = (SG * 8 + SU) * 28 + I);
                           declare
                              B   : constant U8 := Sector_Data (SG_Base + 16 + I * 4 + Byte_Col);
                              Nib : constant U8 := (if High_Nib then Shift_Right (B, 4) else (B and 16#0F#));
                              D   : constant I32 := Shift_Left_I32 (Sign_Extend_4 (Nib), 12 - Sh);
                           begin
                              Step_ADPCM_Filter (D, Flt, State.Left, Sample);
                              Out_PCM (Out_Pos) := Sample;
                              Out_Pos := Out_Pos + 1;
                           end;
                        end loop;
                     end;
                  end loop;
               end if;
            end;
         end loop;
      else
         --  8-bit CD-XA ADPCM: 18 sound groups x 4 sound units x 28 samples
         for SG in 0 .. Sound_Groups_Per_Sector - 1 loop
            pragma Loop_Invariant (Out_Pos = SG * 112);
            declare
               SG_Base : constant Natural := SG * Bytes_Per_Sound_Group;
            begin
               if Coding.Stereo then
                  for Pair in 0 .. 1 loop
                     pragma Loop_Invariant (Out_Pos = (SG * 2 + Pair) * 56);
                     declare
                        SU_L  : constant Natural := Pair * 2;
                        SU_R  : constant Natural := Pair * 2 + 1;
                        P_L   : constant U8 := Sector_Data (SG_Base + 4 + SU_L);
                        P_R   : constant U8 := Sector_Data (SG_Base + 4 + SU_R);
                        Sh_L  : Natural := Natural (P_L and 16#0F#);
                        Sh_R  : Natural := Natural (P_R and 16#0F#);
                        Flt_L : constant Filter_Index := Natural (Shift_Right (P_L, 4) and 16#03#);
                        Flt_R : constant Filter_Index := Natural (Shift_Right (P_R, 4) and 16#03#);
                        S_L, S_R : I16;
                     begin
                        if Sh_L > 8 then
                           Sh_L := 8;
                        end if;
                        if Sh_R > 8 then
                           Sh_R := 8;
                        end if;

                        for I in 0 .. 27 loop
                           pragma Loop_Invariant (Out_Pos = (SG * 2 + Pair) * 56 + I * 2);
                           declare
                              B_L : constant U8 := Sector_Data (SG_Base + 16 + I * 4 + SU_L);
                              B_R : constant U8 := Sector_Data (SG_Base + 16 + I * 4 + SU_R);
                              D_L : constant I32 := Shift_Left_I32 (Sign_Extend_8 (B_L), 8 - Sh_L);
                              D_R : constant I32 := Shift_Left_I32 (Sign_Extend_8 (B_R), 8 - Sh_R);
                           begin
                              Step_ADPCM_Filter (D_L, Flt_L, State.Left, S_L);
                              Step_ADPCM_Filter (D_R, Flt_R, State.Right, S_R);
                              Out_PCM (Out_Pos)     := S_L;
                              Out_PCM (Out_Pos + 1) := S_R;
                              Out_Pos := Out_Pos + 2;
                           end;
                        end loop;
                     end;
                  end loop;
               else
                  for SU in 0 .. 3 loop
                     pragma Loop_Invariant (Out_Pos = (SG * 4 + SU) * 28);
                     declare
                        Param  : constant U8 := Sector_Data (SG_Base + 4 + SU);
                        Sh     : Natural := Natural (Param and 16#0F#);
                        Flt    : constant Filter_Index := Natural (Shift_Right (Param, 4) and 16#03#);
                        Sample : I16;
                     begin
                        if Sh > 8 then
                           Sh := 8;
                        end if;

                        for I in 0 .. 27 loop
                           pragma Loop_Invariant (Out_Pos = (SG * 4 + SU) * 28 + I);
                           declare
                              B : constant U8 := Sector_Data (SG_Base + 16 + I * 4 + SU);
                              D : constant I32 := Shift_Left_I32 (Sign_Extend_8 (B), 8 - Sh);
                           begin
                              Step_ADPCM_Filter (D, Flt, State.Left, Sample);
                              Out_PCM (Out_Pos) := Sample;
                              Out_Pos := Out_Pos + 1;
                           end;
                        end loop;
                     end;
                  end loop;
               end if;
            end;
         end loop;
      end if;

      Samples_Written := Out_Pos;
      Status          := Ok;
   end Decode_Sector;

end PSX.Audio.XA;
