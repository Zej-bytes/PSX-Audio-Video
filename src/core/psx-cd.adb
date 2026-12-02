package body PSX.CD
  with SPARK_Mode => On
is
   Sync_Pattern : constant Byte_Array (0 .. 11) :=
     (16#00#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#,
      16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#FF#, 16#00#);

   function Has_CD_Sync (Data : Byte_Array; Offset : Natural) return Boolean is
   begin
      for I in 0 .. 11 loop
         if Data (Offset + I) /= Sync_Pattern (I) then
            return False;
         end if;
      end loop;
      return True;
   end Has_CD_Sync;

   procedure Decode_BCD
     (Raw   : U8;
      Value : out U8;
      Valid : out Boolean)
   is
      Hi : constant U8 := Shift_Right (Raw, 4);
      Lo : constant U8 := Raw and 16#0F#;
   begin
      if Hi <= 9 and then Lo <= 9 then
         Value := Hi * 10 + Lo;
         Valid := True;
      else
         Value := 0;
         Valid := False;
      end if;
   end Decode_BCD;

   function MSF_To_LBA (Addr : MSF_Address) return Integer is
      M : constant Integer := Integer (Addr.Minute);
      S : constant Integer := Integer (Addr.Second);
      F : constant Integer := Integer (Addr.Frame);
   begin
      return ((M * 60) + S) * 75 + F - 150;
   end MSF_To_LBA;

   function Parse_Submode (B : U8) return XA_Submode is
   begin
      return
        (End_Of_Record => (B and 16#01#) /= 0,
         Video         => (B and 16#02#) /= 0,
         Audio         => (B and 16#04#) /= 0,
         Data          => (B and 16#08#) /= 0,
         Trigger       => (B and 16#10#) /= 0,
         Form_2        => (B and 16#20#) /= 0,
         Real_Time     => (B and 16#40#) /= 0,
         End_Of_File   => (B and 16#80#) /= 0);
   end Parse_Submode;

   function Parse_Coding_Info (B : U8) return XA_Coding_Info is
   begin
      return
        (Stereo            => (B and 16#01#) /= 0,
         Half_Sample_Rate  => (B and 16#04#) /= 0,
         Bits_Per_Sample_8 => (B and 16#10#) /= 0,
         Emphasis          => (B and 16#40#) /= 0);
   end Parse_Coding_Info;

   procedure Parse_XA_Subheader
     (Raw    : Byte_Array;
      Offset : Natural;
      Sub    : out XA_Subheader)
     with Global => null,
          Pre    => Raw'First = 0
                    and then Raw'Length >= 8
                    and then Offset <= Raw'Length - 8
   is
      F1 : constant U8 := Raw (Offset);
      C1 : constant U8 := Raw (Offset + 1);
      S1 : constant U8 := Raw (Offset + 2);
      K1 : constant U8 := Raw (Offset + 3);
      F2 : constant U8 := Raw (Offset + 4);
      C2 : constant U8 := Raw (Offset + 5);
      S2 : constant U8 := Raw (Offset + 6);
      K2 : constant U8 := Raw (Offset + 7);
   begin
      Sub :=
        (Valid       => (F1 = F2 and then C1 = C2 and then S1 = S2 and then K1 = K2),
         File_Number => F1,
         Channel     => C1,
         Submode_Raw => S1,
         Coding_Raw  => K1,
         Submode     => Parse_Submode (S1),
         Coding      => Parse_Coding_Info (K1));
   end Parse_XA_Subheader;

   procedure Parse_Sector
     (Raw    : Byte_Array;
      Fmt    : Sector_Format;
      Result : out Parsed_Sector)
   is
      M_Val, S_Val, F_Val : U8;
      M_Ok, S_Ok, F_Ok    : Boolean;
      Mode_Byte           : U8;
   begin
      Result :=
        (Has_Sync    => False,
         Has_Header  => False,
         MSF         => (0, 0, 0),
         Mode        => Mode_Unknown,
         Subheader   => (others => <>),
         Data_Offset => 0,
         Data_Length => 0);

      case Fmt is
         when Fmt_ISO_2048 =>
            Result.Mode        := Mode_2_Form_1;
            Result.Data_Offset := 0;
            Result.Data_Length := Form1_Data_Size;

         when Fmt_Mode2_2336 =>
            Parse_XA_Subheader (Raw, 0, Result.Subheader);
            if Result.Subheader.Valid and then Result.Subheader.Submode.Form_2 then
               Result.Mode        := Mode_2_Form_2;
               Result.Data_Offset := 8;
               Result.Data_Length := Form2_Data_Size;
            else
               Result.Mode        := Mode_2_Form_1;
               Result.Data_Offset := 8;
               Result.Data_Length := Form1_Data_Size;
            end if;

         when Fmt_Raw_2352 | Fmt_Raw_2448 =>
            Result.Has_Sync := Has_CD_Sync (Raw, 0);
            if not Result.Has_Sync then
               --  Could be raw CD-DA audio sector (no sync header)
               Result.Mode        := Mode_Audio_CDDA;
               Result.Data_Offset := 0;
               Result.Data_Length := Sector_Size_Raw_2352;
               return;
            end if;

            Result.Has_Header := True;
            Decode_BCD (Raw (12), M_Val, M_Ok);
            Decode_BCD (Raw (13), S_Val, S_Ok);
            Decode_BCD (Raw (14), F_Val, F_Ok);
            if M_Ok and then S_Ok and then F_Ok then
               Result.MSF := (Minute => M_Val, Second => S_Val, Frame => F_Val);
            end if;

            Mode_Byte := Raw (15);
            if Mode_Byte = 1 then
               Result.Mode        := Mode_1;
               Result.Data_Offset := 16;
               Result.Data_Length := Form1_Data_Size;
            elsif Mode_Byte = 2 then
               Parse_XA_Subheader (Raw, 16, Result.Subheader);
               if Result.Subheader.Valid then
                  if Result.Subheader.Submode.Form_2 then
                     Result.Mode        := Mode_2_Form_2;
                     Result.Data_Offset := 24;
                     Result.Data_Length := Form2_Data_Size;
                  else
                     Result.Mode        := Mode_2_Form_1;
                     Result.Data_Offset := 24;
                     Result.Data_Length := Form1_Data_Size;
                  end if;
               else
                  Result.Mode        := Mode_2_Formless;
                  Result.Data_Offset := 16;
                  Result.Data_Length := 2336;
               end if;
            else
               Result.Mode        := Mode_Unknown;
               Result.Data_Offset := 16;
               Result.Data_Length := 2048;
            end if;
      end case;
   end Parse_Sector;

   function Detect_Format (Header_Bytes : Byte_Array; File_Size : U64) return Sector_Format is
      Sync_0    : constant Boolean :=
        Header_Bytes'Length >= 12 and then Has_CD_Sync (Header_Bytes, 0);
      Sync_2352 : constant Boolean :=
        Header_Bytes'Length >= Sector_Size_Raw_2352 + 12
        and then Has_CD_Sync (Header_Bytes, Sector_Size_Raw_2352);
      Sync_2448 : constant Boolean :=
        Header_Bytes'Length >= Sector_Size_MDF_2448 + 12
        and then Has_CD_Sync (Header_Bytes, Sector_Size_MDF_2448);
   begin
      if Sync_0 and then Sync_2448 then
         return Fmt_Raw_2448;
      elsif Sync_0 and then Sync_2352 then
         return Fmt_Raw_2352;
      elsif Sync_0 then
         --  Single-sector raw image fallback using file size divisibility
         if File_Size > 0 and then (File_Size mod Sector_Size_MDF_2448) = 0 then
            return Fmt_Raw_2448;
         else
            return Fmt_Raw_2352;
         end if;
      else
         if File_Size > 0
           and then (File_Size mod Sector_Size_ISO_2048) = 0
         then
            return Fmt_ISO_2048;
         elsif File_Size > 0
           and then (File_Size mod Sector_Size_M2_2336) = 0
         then
            return Fmt_Mode2_2336;
         elsif File_Size > 0
           and then (File_Size mod Sector_Size_MDF_2448) = 0
         then
            return Fmt_Raw_2448;
         elsif File_Size > 0
           and then (File_Size mod Sector_Size_Raw_2352) = 0
         then
            return Fmt_Raw_2352;
         else
            return Fmt_ISO_2048;
         end if;
      end if;
   end Detect_Format;

end PSX.CD;
