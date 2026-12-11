with Ada.Characters.Handling;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Unchecked_Deallocation;
with PSX.Video.Variants;

package body PSX.App.Catalog_Filter is

   package SF renames Ada.Strings.Fixed;
   use type PSX.Index.Item_Kind;

   function Filter_Label (F : File_Type_Filter) return String is
   begin
      case F is
         when Filter_All        => return "All Types";
         when Filter_Video_STR  => return "Video (STR)";
         when Filter_Audio_All  => return "Audio (All)";
         when Filter_Audio_XA   => return "Audio - XA";
         when Filter_Audio_CDDA => return "Audio - CD-DA";
         when Filter_Audio_SPU  => return "Audio - SPU";
         when Filter_Image_TIM  => return "Images (TIM)";
         when Filter_ISO_File   => return "ISO Files";
      end case;
   end Filter_Label;

   function Matches_Type
     (Kind   : PSX.Index.Item_Kind;
      Filter : File_Type_Filter) return Boolean
   is
   begin
      case Filter is
         when Filter_All =>
            return True;
         when Filter_Video_STR =>
            return Kind = PSX.Index.Kind_Video_STR;
         when Filter_Audio_All =>
            return Kind = PSX.Index.Kind_Audio_XA
              or else Kind = PSX.Index.Kind_Audio_CDDA
              or else Kind = PSX.Index.Kind_Audio_SPU;
         when Filter_Audio_XA =>
            return Kind = PSX.Index.Kind_Audio_XA;
         when Filter_Audio_CDDA =>
            return Kind = PSX.Index.Kind_Audio_CDDA;
         when Filter_Audio_SPU =>
            return Kind = PSX.Index.Kind_Audio_SPU;
         when Filter_Image_TIM =>
            return Kind = PSX.Index.Kind_Image_TIM;
         when Filter_ISO_File =>
            return Kind = PSX.Index.Kind_ISO_File;
      end case;
   end Matches_Type;

   function Format_List_Entry (It : PSX.Index.Disc_Item) return String is
      Indent : constant String := (if It.Parent_ID >= 0 then "  |- " else "");
      Name   : constant String := PSX.IO.Index_File.Item_Display_Name (It);
   begin
      case It.Kind is
         when PSX.Index.Kind_ISO_File =>
            return "[ISO] " & Name & " (LBA "
              & SF.Trim (Sector_Index'Image (It.Start_Sector), Ada.Strings.Both) & ")";
         when PSX.Index.Kind_Video_STR =>
            return Indent & "[VID:" & PSX.Video.Variants.Variant_Short_Name (It.Variant) & "] "
              & SF.Trim (Natural'Image (It.Width), Ada.Strings.Both) & "x"
              & SF.Trim (Natural'Image (It.Height), Ada.Strings.Both)
              & " (" & SF.Trim (Natural'Image (It.Frame_Count), Ada.Strings.Both) & "f)";
         when PSX.Index.Kind_Audio_XA =>
            return Indent & "[XA] " & SF.Trim (Natural'Image (It.Sample_Rate), Ada.Strings.Both) & "Hz "
              & SF.Trim (Natural'Image (It.Channels), Ada.Strings.Both) & "ch (F"
              & SF.Trim (U8'Image (It.XA_File_Number), Ada.Strings.Both) & "/C"
              & SF.Trim (U8'Image (It.XA_Channel), Ada.Strings.Both) & ")";
         when PSX.Index.Kind_Image_TIM =>
            return Indent & "[TIM] " & SF.Trim (Natural'Image (It.Width), Ada.Strings.Both) & "x"
              & SF.Trim (Natural'Image (It.Height), Ada.Strings.Both)
              & " (" & SF.Trim (Positive'Image (It.TIM_Palettes), Ada.Strings.Both) & " pal)";
         when PSX.Index.Kind_Audio_CDDA =>
            return "[CDDA] " & Name & " (44100Hz 2ch PCM)";
         when PSX.Index.Kind_Audio_SPU =>
            return Indent & "[SPU] " & Name;
      end case;
   end Format_List_Entry;

   function Is_Space (C : Character) return Boolean is
     (C = ' ' or else C = ASCII.HT or else C = ASCII.CR or else C = ASCII.LF);

   function Matches_Query (Haystack : String; Query : String) return Boolean is
      Low_Hay : constant String := Ada.Characters.Handling.To_Lower (Haystack);
      Low_Q   : constant String := Ada.Characters.Handling.To_Lower (Query);
      Pos     : Natural := Low_Q'First;
      Tok_End : Natural;
   begin
      while Pos <= Low_Q'Last loop
         while Pos <= Low_Q'Last and then Is_Space (Low_Q (Pos)) loop
            Pos := Pos + 1;
         end loop;
         exit when Pos > Low_Q'Last;

         Tok_End := Pos;
         while Tok_End <= Low_Q'Last and then not Is_Space (Low_Q (Tok_End)) loop
            Tok_End := Tok_End + 1;
         end loop;

         if Ada.Strings.Fixed.Index (Low_Hay, Low_Q (Pos .. Tok_End - 1)) = 0 then
            return False;
         end if;
         Pos := Tok_End;
      end loop;
      return True;
   end Matches_Query;

   function Matches_Any_Term (Haystack : String; Query : String) return Boolean is
      Low_Hay : constant String := Ada.Characters.Handling.To_Lower (Haystack);
      Low_Q   : constant String := Ada.Characters.Handling.To_Lower (Query);
      Pos     : Natural := Low_Q'First;
      Tok_End : Natural;
   begin
      while Pos <= Low_Q'Last loop
         while Pos <= Low_Q'Last and then Is_Space (Low_Q (Pos)) loop
            Pos := Pos + 1;
         end loop;
         exit when Pos > Low_Q'Last;

         Tok_End := Pos;
         while Tok_End <= Low_Q'Last and then not Is_Space (Low_Q (Tok_End)) loop
            Tok_End := Tok_End + 1;
         end loop;

         if Ada.Strings.Fixed.Index (Low_Hay, Low_Q (Pos .. Tok_End - 1)) > 0 then
            return True;
         end if;
         Pos := Tok_End;
      end loop;
      return False;
   end Matches_Any_Term;

   procedure Filter_Catalog
     (Catalog       : PSX.IO.Index_File.Disc_Catalog;
      Type_Filter   : File_Type_Filter;
      Search_Query  : String;
      Visible       : out Index_Vectors.Vector;
      Exclude_Query : String := "")
   is
      Count       : constant Natural := Natural (Catalog.Items.Length);
      Trimmed_Q   : constant String  := SF.Trim (Search_Query, Ada.Strings.Both);
      Trimmed_Ex  : constant String  := SF.Trim (Exclude_Query, Ada.Strings.Both);
      Has_Query   : constant Boolean := Trimmed_Q'Length > 0;
      Has_Exclude : constant Boolean := Trimmed_Ex'Length > 0;
      Max_Item_ID : Natural := 0;
   begin
      Visible.Clear;
      if Count = 0 then
         return;
      end if;

      if not Has_Query and then not Has_Exclude then
         for I in 0 .. Count - 1 loop
            if Matches_Type (Catalog.Items.Element (I).Kind, Type_Filter) then
               Visible.Append (I);
            end if;
         end loop;
         return;
      end if;

      --  Build an O(1) ID -> index map (bounded to 65535) so parent ISO names
      --  can be included in search text without O(N^2) scanning.
      for I in 0 .. Count - 1 loop
         declare
            Item_ID : constant Natural := Catalog.Items.Element (I).ID;
         begin
            if Item_ID <= 65535 and then Item_ID > Max_Item_ID then
               Max_Item_ID := Item_ID;
            end if;
         end;
      end loop;

      declare
         type Idx_Map_Array is array (Natural range <>) of Integer;
         type Idx_Map_Access is access Idx_Map_Array;
         procedure Free_Idx_Map is new Ada.Unchecked_Deallocation (Idx_Map_Array, Idx_Map_Access);

         ID_To_Idx : Idx_Map_Access := new Idx_Map_Array (0 .. Max_Item_ID);

         function Parent_Display_Name (Parent_ID : Integer) return String is
         begin
            if Parent_ID < 0 then
               return "";
            end if;
            if Parent_ID <= Max_Item_ID and then ID_To_Idx (Parent_ID) >= 0 then
               return PSX.IO.Index_File.Item_Display_Name
                 (Catalog.Items.Element (ID_To_Idx (Parent_ID)));
            end if;
            for J in 0 .. Count - 1 loop
               if Catalog.Items.Element (J).ID = Parent_ID then
                  return PSX.IO.Index_File.Item_Display_Name (Catalog.Items.Element (J));
               end if;
            end loop;
            return "";
         end Parent_Display_Name;
      begin
         ID_To_Idx.all := (others => -1);
         for I in 0 .. Count - 1 loop
            declare
               Item_ID : constant Natural := Catalog.Items.Element (I).ID;
            begin
               if Item_ID <= Max_Item_ID then
                  ID_To_Idx (Item_ID) := I;
               end if;
            end;
         end loop;

         for I in 0 .. Count - 1 loop
            declare
               It : constant PSX.Index.Disc_Item := Catalog.Items.Element (I);
            begin
               if Matches_Type (It.Kind, Type_Filter) then
                  declare
                     Haystack : constant String :=
                       Format_List_Entry (It) & " "
                       & PSX.IO.Index_File.Item_Display_Name (It) & " #"
                       & SF.Trim (Natural'Image (It.ID), Ada.Strings.Both) & " "
                       & Parent_Display_Name (It.Parent_ID);
                  begin
                     if (not Has_Query or else Matches_Query (Haystack, Trimmed_Q))
                       and then (not Has_Exclude or else not Matches_Any_Term (Haystack, Trimmed_Ex))
                     then
                        Visible.Append (I);
                     end if;
                  end;
               end if;
            end;
         end loop;
         Free_Idx_Map (ID_To_Idx);
      exception
         when others =>
            Free_Idx_Map (ID_To_Idx);
            raise;
      end;
   end Filter_Catalog;

end PSX.App.Catalog_Filter;
