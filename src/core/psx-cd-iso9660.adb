with PSX.Endian;

package body PSX.CD.ISO9660
  with SPARK_Mode => On
is
   procedure Parse_PVD
     (Sector_Data : Byte_Array;
      Info        : out PVD_Info;
      Status      : out Status_Code)
   is
   begin
      Info := (others => <>);
      if Sector_Data'Length < 2048 then
         Status := Truncated_Input;
         return;
      end if;

      --  Type = 1 (PVD), Identifier = "CD001", Version = 1
      if Sector_Data (0) /= 1
        or else Sector_Data (1) /= Character'Pos ('C')
        or else Sector_Data (2) /= Character'Pos ('D')
        or else Sector_Data (3) /= Character'Pos ('0')
        or else Sector_Data (4) /= Character'Pos ('0')
        or else Sector_Data (5) /= Character'Pos ('1')
        or else Sector_Data (6) /= 1
      then
         Status := Invalid_Header;
         return;
      end if;

      for I in 0 .. 31 loop
         declare
            C : constant U8 := Sector_Data (40 + I);
         begin
            if C >= 32 and then C <= 126 then
               Info.Volume_ID (I + 1) := Character'Val (C);
            else
               Info.Volume_ID (I + 1) := ' ';
            end if;
         end;
      end loop;

      Info.Volume_Sectors := PSX.Endian.Read_U32_LE (Sector_Data, 80);
      --  Root Directory Record starts at offset 156: LBA at +2 (158), Size at +10 (166)
      Info.Root_Dir_LBA   := PSX.Endian.Read_U32_LE (Sector_Data, 158);
      Info.Root_Dir_Size  := PSX.Endian.Read_U32_LE (Sector_Data, 166);
      Info.Valid          := True;
      Status              := Ok;
   end Parse_PVD;

   procedure Parse_Directory_Sector
     (Sector_Data : Byte_Array;
      Entries     : out Dir_Entry_Array;
      Count       : out Natural;
      Status      : out Status_Code)
   is
      Pos      : Natural := 0;
      Limit    : constant Natural := Natural'Min (Sector_Data'Length, Form1_Data_Size);
      Rec_Len  : Natural;
      Id_Len   : Natural;
      Flags    : U8;
      Ent      : Dir_Entry;
      Copy_Len : Natural;
      SU_Off   : Natural;
      SU_Len   : Natural;
   begin
      Entries := (others => (others => <>));
      Count   := 0;

      if Sector_Data'Length < 34 then
         Status := Truncated_Input;
         return;
      end if;

      while Pos < Limit loop
         pragma Loop_Invariant (Count <= Entries'Length);
         pragma Loop_Invariant (Pos <= Limit);
         pragma Loop_Variant (Increases => Pos);
         Rec_Len := Natural (Sector_Data (Pos));
         if Rec_Len = 0 then
            exit;
         end if;
         if Rec_Len < 34 or else Pos + Rec_Len > Limit then
            exit;
         end if;

         Id_Len := Natural (Sector_Data (Pos + 32));
         if 33 + Id_Len <= Rec_Len then
            --  Skip "." (0x00) and ".." (0x01) special directory entries
            if not (Id_Len = 1 and then (Sector_Data (Pos + 33) = 0 or else Sector_Data (Pos + 33) = 1)) then
               if Count < Entries'Length then
                  Ent := (others => <>);
                  Ent.Start_LBA    := PSX.Endian.Read_U32_LE (Sector_Data, Pos + 2);
                  Ent.Data_Size    := PSX.Endian.Read_U32_LE (Sector_Data, Pos + 10);
                  Flags            := Sector_Data (Pos + 25);
                  Ent.Is_Directory := (Flags and 16#02#) /= 0;

                  Copy_Len := Natural'Min (Id_Len, Max_Name_Len);
                  for I in 0 .. Copy_Len - 1 loop
                     declare
                        C : constant U8 := Sector_Data (Pos + 33 + I);
                     begin
                        if C = Character'Pos (';') then
                           --  Strip ISO-9660 ";1" version suffix
                           Copy_Len := I;
                           exit;
                        elsif C >= 32 and then C <= 126 then
                           Ent.Name (I + 1) := Character'Val (C);
                        else
                           Ent.Name (I + 1) := '_';
                        end if;
                     end;
                  end loop;
                  Ent.Name_Len := Copy_Len;

                  --  Check CD-XA System Use Extension (14 bytes at even boundary after ID)
                  SU_Off := 33 + Id_Len + (if (Id_Len mod 2) = 0 then 1 else 0);
                  if SU_Off <= Rec_Len then
                     SU_Len := Rec_Len - SU_Off;
                     if SU_Len >= 14
                       and then Sector_Data (Pos + SU_Off + 6) = Character'Pos ('X')
                       and then Sector_Data (Pos + SU_Off + 7) = Character'Pos ('A')
                     then
                        Ent.Has_XA_Ext     := True;
                        Ent.XA_File_Number := Sector_Data (Pos + SU_Off + 8);
                        declare
                           Attr_Hi : constant U8 := Sector_Data (Pos + SU_Off + 4);
                        begin
                           Ent.XA_Interleaved := (Attr_Hi and 16#20#) /= 0;
                        end;
                     end if;
                  end if;

                  Entries (Count) := Ent;
                  Count := Count + 1;
               else
                  Status := Buffer_Too_Small;
                  return;
               end if;
            end if;
         end if;

         Pos := Pos + Rec_Len;
      end loop;

      Status := Ok;
   end Parse_Directory_Sector;

end PSX.CD.ISO9660;
