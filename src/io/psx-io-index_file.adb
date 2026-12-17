with Ada.Directories;
with Ada.IO_Exceptions;
with Ada.Text_IO;
with PSX.IO.Diag;
with Ada.Strings;
with Ada.Strings.Fixed;
with PSX.Audio;
with PSX.Image.TIM;
with PSX.Video;
with PSX.Video.Variants;

package body PSX.IO.Index_File is

   package SF renames Ada.Strings.Fixed;

   function Sanitize_Field (S : String) return String is
      Out_S : String := S;
   begin
      for I in Out_S'Range loop
         if Out_S (I) = '|'
           or else Out_S (I) = ASCII.CR
           or else Out_S (I) = ASCII.LF
         then
            Out_S (I) := '_';
         end if;
      end loop;
      return Out_S;
   end Sanitize_Field;

   function Item_Display_Name (Item : PSX.Index.Disc_Item) return String is
   begin
      if Item.Name_Len = 0 then
         return "ITEM";
      else
         return Item.Name (1 .. Item.Name_Len);
      end if;
   end Item_Display_Name;

   procedure Save_Index
     (Path    : String;
      Catalog : Disc_Catalog;
      Status  : out Status_Code)
   is
      F : Ada.Text_IO.File_Type;
   begin
      Ada.Text_IO.Create (F, Ada.Text_IO.Out_File, Path);
      Ada.Text_IO.Put_Line (F, "PSXIDX v1");
      Ada.Text_IO.Put_Line (F, "DISC|" & Sanitize_Field (To_String (Catalog.Disc_Path)));
      Ada.Text_IO.Put_Line (F, "VOL|" & Sanitize_Field (To_String (Catalog.Volume_ID)));
      Ada.Text_IO.Put_Line (F, "FMT|" & PSX.CD.Sector_Format'Image (Catalog.Sector_Fmt));
      Ada.Text_IO.Put_Line (F, "SECTORS|" & SF.Trim (Sector_Count'Image (Catalog.Total_Sectors), Ada.Strings.Both));
      if Catalog.Truncated_Items > 0 then
         Ada.Text_IO.Put_Line
           (F, "TRUNCATED|" & SF.Trim (Natural'Image (Catalog.Truncated_Items), Ada.Strings.Both));
      end if;

      for I in 0 .. Natural (Catalog.Items.Length) - 1 loop
         declare
            It : constant PSX.Index.Disc_Item := Catalog.Items.Element (I);
         begin
            Ada.Text_IO.Put_Line
              (F,
               "ITEM|"
               & SF.Trim (Natural'Image (It.ID), Ada.Strings.Both) & "|"
               & SF.Trim (Integer'Image (It.Parent_ID), Ada.Strings.Both) & "|"
               & PSX.Index.Item_Kind'Image (It.Kind) & "|"
               & Sanitize_Field (Item_Display_Name (It)) & "|"
               & SF.Trim (Sector_Index'Image (It.Start_Sector), Ada.Strings.Both) & "|"
               & SF.Trim (Sector_Index'Image (It.End_Sector), Ada.Strings.Both) & "|"
               & SF.Trim (U64'Image (It.Byte_Size), Ada.Strings.Both) & "|"
               & PSX.Video.Variants.Video_Variant'Image (It.Variant) & "|"
               & SF.Trim (Natural'Image (It.Width), Ada.Strings.Both) & "|"
               & SF.Trim (Natural'Image (It.Height), Ada.Strings.Both) & "|"
               & SF.Trim (Natural'Image (It.Frame_Count), Ada.Strings.Both) & "|"
               & SF.Trim (Positive'Image (It.FPS_Num), Ada.Strings.Both) & "|"
               & SF.Trim (PSX.Audio.Sample_Rate_Hz'Image (It.Sample_Rate), Ada.Strings.Both) & "|"
               & SF.Trim (PSX.Audio.Channel_Count'Image (It.Channels), Ada.Strings.Both) & "|"
               & SF.Trim (Positive'Image (It.Bits_Per_Sample), Ada.Strings.Both) & "|"
               & SF.Trim (U8'Image (It.XA_File_Number), Ada.Strings.Both) & "|"
               & SF.Trim (U8'Image (It.XA_Channel), Ada.Strings.Both) & "|"
               & SF.Trim (Natural'Image (It.TIM_Offset), Ada.Strings.Both) & "|"
               & PSX.Image.TIM.TIM_BPP'Image (It.TIM_BPP) & "|"
               & SF.Trim (Positive'Image (It.TIM_Palettes), Ada.Strings.Both) & "|"
               & SF.Trim (Natural'Image (It.CDDA_Track), Ada.Strings.Both));
         end;
      end loop;

      Ada.Text_IO.Close (F);
      Status := Ok;
   exception
      when E : others =>
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "Index_File.Save_Index");
   end Save_Index;

   use type PSX.Index.Item_Kind;

   function Valid_Loaded_Item (It : PSX.Index.Disc_Item) return Boolean is
   begin
      if not It.Kind'Valid
        or else not It.Variant'Valid
        or else not It.TIM_BPP'Valid
        or else not It.Parent_ID'Valid
        or else not It.Sample_Rate'Valid
        or else not It.Channels'Valid
        or else not It.Name_Len'Valid
        or else not It.Width'Valid
        or else not It.Height'Valid
        or else not It.Bits_Per_Sample'Valid
        or else not It.TIM_Offset'Valid
        or else not It.TIM_Palettes'Valid
      then
         return False;
      end if;
      if It.End_Sector < It.Start_Sector then
         return False;
      end if;
      case It.Kind is
         when PSX.Index.Kind_Image_TIM =>
            return It.Width >= 1
              and then It.Height >= 1
              and then It.Byte_Size <= 16 * 1024 * 1024;
         when PSX.Index.Kind_Video_STR =>
            return It.Width in 16 .. PSX.Video.Max_Video_Width
              and then It.Height in 16 .. PSX.Video.Max_Video_Height
              and then It.FPS_Num <= 240;
         when PSX.Index.Kind_Audio_SPU =>
            return It.Byte_Size <= 16 * 1024 * 1024 + 48;
         when others =>
            return True;
      end case;
   end Valid_Loaded_Item;

   function Next_Field (Line : String; Pos : in out Positive) return String is
      Sep : Natural;
   begin
      if Pos > Line'Last then
         return "";
      end if;
      Sep := Ada.Strings.Fixed.Index (Line (Pos .. Line'Last), "|");
      if Sep = 0 then
         declare
            R : constant String := Line (Pos .. Line'Last);
         begin
            Pos := Line'Last + 1;
            return R;
         end;
      else
         declare
            R : constant String := Line (Pos .. Sep - 1);
         begin
            Pos := Sep + 1;
            return R;
         end;
      end if;
   end Next_Field;

   procedure Load_Index
     (Path    : String;
      Catalog : out Disc_Catalog;
      Status  : out Status_Code)
   is
      F : Ada.Text_IO.File_Type;
   begin
      Catalog.Disc_Path       := Null_Unbounded_String;
      Catalog.Volume_ID       := Null_Unbounded_String;
      Catalog.Sector_Fmt      := PSX.CD.Fmt_Raw_2352;
      Catalog.Total_Sectors   := 0;
      Catalog.Truncated_Items := 0;
      Catalog.Items.Clear;

      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Path);
      if Ada.Text_IO.End_Of_File (F) then
         Ada.Text_IO.Close (F);
         Status := Invalid_Header;
         return;
      end if;

      declare
         Magic : constant String := SF.Trim (Ada.Text_IO.Get_Line (F), Ada.Strings.Both);
      begin
         if Magic /= "PSXIDX v1" then
            Ada.Text_IO.Close (F);
            Status := Invalid_Header;
            return;
         end if;
      end;

      while not Ada.Text_IO.End_Of_File (F) loop
         declare
            Line : constant String := Ada.Text_IO.Get_Line (F);
            Pos  : Positive := Line'First;
            Tag  : constant String := Next_Field (Line, Pos);
         begin
            begin
               if Tag = "DISC" then
                  Catalog.Disc_Path := To_Unbounded_String (Next_Field (Line, Pos));
               elsif Tag = "VOL" then
                  Catalog.Volume_ID := To_Unbounded_String (Next_Field (Line, Pos));
               elsif Tag = "FMT" then
                  Catalog.Sector_Fmt := PSX.CD.Sector_Format'Value (Next_Field (Line, Pos));
               elsif Tag = "SECTORS" then
                  Catalog.Total_Sectors := Sector_Count'Value (Next_Field (Line, Pos));
               elsif Tag = "TRUNCATED" then
                  Catalog.Truncated_Items := Natural'Value (Next_Field (Line, Pos));
               elsif Tag = "ITEM" then
                  declare
                     It       : PSX.Index.Disc_Item := (others => <>);
                     Name_Str : Unbounded_String;
                  begin
                     It.ID           := Natural'Value (Next_Field (Line, Pos));
                     It.Parent_ID    := Integer'Value (Next_Field (Line, Pos));
                     It.Kind         := PSX.Index.Item_Kind'Value (Next_Field (Line, Pos));
                     Name_Str        := To_Unbounded_String (Next_Field (Line, Pos));
                     declare
                        S   : constant String := To_String (Name_Str);
                        Len : constant Natural := Natural'Min (S'Length, PSX.Index.Max_Item_Name);
                     begin
                        It.Name_Len := Len;
                        for K in 0 .. Len - 1 loop
                           It.Name (K + 1) := S (S'First + K);
                        end loop;
                     end;
                     It.Start_Sector    := Sector_Index'Value (Next_Field (Line, Pos));
                     It.End_Sector      := Sector_Index'Value (Next_Field (Line, Pos));
                     It.Byte_Size       := U64'Value (Next_Field (Line, Pos));
                     It.Variant         := PSX.Video.Variants.Video_Variant'Value (Next_Field (Line, Pos));
                     It.Width           := PSX.Index.Item_Dim'Value (Next_Field (Line, Pos));
                     It.Height          := PSX.Index.Item_Dim'Value (Next_Field (Line, Pos));
                     It.Frame_Count     := Natural'Value (Next_Field (Line, Pos));
                     It.FPS_Num         := Positive'Value (Next_Field (Line, Pos));
                     It.Sample_Rate     := PSX.Audio.Sample_Rate_Hz'Value (Next_Field (Line, Pos));
                     It.Channels        := PSX.Audio.Channel_Count'Value (Next_Field (Line, Pos));
                     declare
                        Raw_Bits : constant Positive := Positive'Value (Next_Field (Line, Pos));
                     begin
                        if Raw_Bits not in 4 | 8 | 16 then
                           Ada.Text_IO.Close (F);
                           Status := Invalid_Format;
                           return;
                        end if;
                        It.Bits_Per_Sample := Raw_Bits;
                     end;
                     It.XA_File_Number  := U8'Value (Next_Field (Line, Pos));
                     It.XA_Channel      := U8'Value (Next_Field (Line, Pos));
                     It.TIM_Offset      := PSX.Index.Sector_Byte_Off'Value (Next_Field (Line, Pos));
                     It.TIM_BPP         := PSX.Image.TIM.TIM_BPP'Value (Next_Field (Line, Pos));
                     It.TIM_Palettes    := PSX.Index.TIM_Palette_Cnt'Value (Next_Field (Line, Pos));
                     declare
                        Trk_Str : constant String := Next_Field (Line, Pos);
                     begin
                        if Trk_Str'Length > 0 then
                           It.CDDA_Track := Natural'Value (Trk_Str);
                        end if;
                     end;
                     if not Valid_Loaded_Item (It)
                       or else Natural (Catalog.Items.Length) >= PSX.Index.Max_Index_Items
                     then
                        Ada.Text_IO.Close (F);
                        Status := Invalid_Format;
                        return;
                     end if;
                     Catalog.Items.Append (It);
                  end;
               end if;
            exception
               when others =>
                  if Ada.Text_IO.Is_Open (F) then
                     Ada.Text_IO.Close (F);
                  end if;
                  Status := Invalid_Format;
                  return;
            end;
         end;
      end loop;

      Ada.Text_IO.Close (F);

      --  Portable .idx fallback: if the stored Disc_Path moved, look for the same
      --  disc filename next to the .idx file.
      if Length (Catalog.Disc_Path) > 0 then
         declare
            Orig : constant String := To_String (Catalog.Disc_Path);
         begin
            if not Ada.Directories.Exists (Orig) then
               declare
                  Last_Sep : Natural := 0;
               begin
                  for K in Orig'Range loop
                     if Orig (K) = '\' or else Orig (K) = '/' then
                        Last_Sep := K;
                     end if;
                  end loop;
                  declare
                     Base_Name : constant String :=
                       (if Last_Sep >= Orig'First and then Last_Sep < Orig'Last
                        then Orig (Last_Sep + 1 .. Orig'Last)
                        else Orig);
                     Idx_Dir   : constant String := Ada.Directories.Containing_Directory (Path);
                     Sibling   : constant String :=
                       (if Idx_Dir'Length > 0 then Ada.Directories.Compose (Idx_Dir, Base_Name)
                        else Base_Name);
                  begin
                     if Base_Name'Length > 0 and then Ada.Directories.Exists (Sibling) then
                        Catalog.Disc_Path := To_Unbounded_String (Sibling);
                     end if;
                  end;
               exception
                  when Ada.IO_Exceptions.Name_Error
                     | Ada.IO_Exceptions.Use_Error =>
                     --  rationale: best-effort sibling disc lookup; preserve original Disc_Path on path error
                     Catalog.Disc_Path := To_Unbounded_String (Orig);
               end;
            end if;
         end;
      end if;

      Status := Ok;
   exception
      when E : others =>
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "Index_File.Load_Index");
   end Load_Index;

end PSX.IO.Index_File;
