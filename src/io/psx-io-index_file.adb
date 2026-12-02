with Ada.Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with PSX.Audio;
with PSX.Image.TIM;
with PSX.Video.Variants;

package body PSX.IO.Index_File is

   use Ada.Strings;
   use Ada.Strings.Fixed;

   function Item_Display_Name (Item : PSX.Index.Disc_Item) return String is
   begin
      if Item.Name_Len = 0 then
         return "ITEM";
      else
         return Item.Name (1 .. Natural'Min (Item.Name_Len, PSX.Index.Max_Item_Name));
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
      Ada.Text_IO.Put_Line (F, "DISC|" & To_String (Catalog.Disc_Path));
      Ada.Text_IO.Put_Line (F, "VOL|" & To_String (Catalog.Volume_ID));
      Ada.Text_IO.Put_Line (F, "FMT|" & PSX.CD.Sector_Format'Image (Catalog.Sector_Fmt));
      Ada.Text_IO.Put_Line (F, "SECTORS|" & Trim (Sector_Count'Image (Catalog.Total_Sectors), Both));

      for I in 0 .. Natural (Catalog.Items.Length) - 1 loop
         declare
            It : constant PSX.Index.Disc_Item := Catalog.Items.Element (I);
         begin
            Ada.Text_IO.Put_Line
              (F,
               "ITEM|"
               & Trim (Natural'Image (It.ID), Both) & "|"
               & Trim (Integer'Image (It.Parent_ID), Both) & "|"
               & PSX.Index.Item_Kind'Image (It.Kind) & "|"
               & Item_Display_Name (It) & "|"
               & Trim (Sector_Index'Image (It.Start_Sector), Both) & "|"
               & Trim (Sector_Index'Image (It.End_Sector), Both) & "|"
               & Trim (U64'Image (It.Byte_Size), Both) & "|"
               & PSX.Video.Variants.Video_Variant'Image (It.Variant) & "|"
               & Trim (Natural'Image (It.Width), Both) & "|"
               & Trim (Natural'Image (It.Height), Both) & "|"
               & Trim (Natural'Image (It.Frame_Count), Both) & "|"
               & Trim (Positive'Image (It.FPS_Num), Both) & "|"
               & Trim (PSX.Audio.Sample_Rate_Hz'Image (It.Sample_Rate), Both) & "|"
               & Trim (PSX.Audio.Channel_Count'Image (It.Channels), Both) & "|"
               & Trim (Positive'Image (It.Bits_Per_Sample), Both) & "|"
               & Trim (U8'Image (It.XA_File_Number), Both) & "|"
               & Trim (U8'Image (It.XA_Channel), Both) & "|"
               & Trim (Natural'Image (It.TIM_Offset), Both) & "|"
               & PSX.Image.TIM.TIM_BPP'Image (It.TIM_BPP) & "|"
               & Trim (Positive'Image (It.TIM_Palettes), Both) & "|"
               & Trim (Natural'Image (It.CDDA_Track), Both));
         end;
      end loop;

      Ada.Text_IO.Close (F);
      Status := Ok;
   exception
      when others =>
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
         Status := IO_Error;
   end Save_Index;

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
      Catalog.Disc_Path     := Null_Unbounded_String;
      Catalog.Volume_ID     := Null_Unbounded_String;
      Catalog.Sector_Fmt    := PSX.CD.Fmt_Raw_2352;
      Catalog.Total_Sectors := 0;
      Catalog.Items.Clear;

      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Path);
      if Ada.Text_IO.End_Of_File (F) then
         Ada.Text_IO.Close (F);
         Status := Invalid_Header;
         return;
      end if;

      declare
         Magic : constant String := Trim (Ada.Text_IO.Get_Line (F), Both);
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
            if Tag = "DISC" then
               Catalog.Disc_Path := To_Unbounded_String (Next_Field (Line, Pos));
            elsif Tag = "VOL" then
               Catalog.Volume_ID := To_Unbounded_String (Next_Field (Line, Pos));
            elsif Tag = "FMT" then
               Catalog.Sector_Fmt := PSX.CD.Sector_Format'Value (Next_Field (Line, Pos));
            elsif Tag = "SECTORS" then
               Catalog.Total_Sectors := Sector_Count'Value (Next_Field (Line, Pos));
            elsif Tag = "ITEM" then
               declare
                  It : PSX.Index.Disc_Item := (others => <>);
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
                  It.Width           := Natural'Value (Next_Field (Line, Pos));
                  It.Height          := Natural'Value (Next_Field (Line, Pos));
                  It.Frame_Count     := Natural'Value (Next_Field (Line, Pos));
                  It.FPS_Num         := Positive'Value (Next_Field (Line, Pos));
                  It.Sample_Rate     := PSX.Audio.Sample_Rate_Hz'Value (Next_Field (Line, Pos));
                  It.Channels        := PSX.Audio.Channel_Count'Value (Next_Field (Line, Pos));
                  It.Bits_Per_Sample := Positive'Value (Next_Field (Line, Pos));
                  It.XA_File_Number  := U8'Value (Next_Field (Line, Pos));
                  It.XA_Channel      := U8'Value (Next_Field (Line, Pos));
                  It.TIM_Offset      := Natural'Value (Next_Field (Line, Pos));
                  It.TIM_BPP         := PSX.Image.TIM.TIM_BPP'Value (Next_Field (Line, Pos));
                  It.TIM_Palettes    := Positive'Value (Next_Field (Line, Pos));
                  declare
                     Trk_Str : constant String := Next_Field (Line, Pos);
                  begin
                     if Trk_Str'Length > 0 then
                        It.CDDA_Track := Natural'Value (Trk_Str);
                     end if;
                  end;
                  Catalog.Items.Append (It);
               end;
            end if;
         end;
      end loop;

      Ada.Text_IO.Close (F);
      Status := Ok;
   exception
      when others =>
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
         Status := IO_Error;
   end Load_Index;

end PSX.IO.Index_File;
