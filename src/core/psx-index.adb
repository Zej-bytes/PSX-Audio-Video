with PSX.Audio.SPU;
with PSX.Audio.XA;
with PSX.Endian;

package body PSX.Index
  with SPARK_Mode => On
is
   use type PSX.CD.Sector_Mode;
   use type PSX.Video.Variants.Variant_Sector_Kind;
   use type PSX.Video.Variants.Video_Variant;
   --  Maximum sector gap before considering an interleaved XA/STR stream ended
   Max_Stream_Gap : constant := 64;

   procedure Set_Item_Name (Item : in out Disc_Item; S : String)
     with Global => null
   is
      Len : constant Natural := Natural'Min (S'Length, Max_Item_Name);
   begin
      Item.Name     := (others => ' ');
      Item.Name_Len := Len;
      for I in 0 .. Len - 1 loop
         Item.Name (I + 1) := S (S'First + I);
      end loop;
   end Set_Item_Name;

   procedure Append_Item
     (P             : in out Claim_Pipeline;
      Item          : Disc_Item;
      Catalog       : in out Disc_Item_Array;
      Catalog_Count : in out Natural)
     with Global => null,
          Pre    => Catalog'First = 0 and then Catalog_Count <= Catalog'Length,
          Post   => Catalog_Count <= Catalog'Length
                    and then Catalog_Count >= Catalog_Count'Old
                    and then P.Video = P.Video'Old
                    and then P.XA_Streams = P.XA_Streams'Old
   is
      Entry_Item : Disc_Item := Item;
   begin
      if Catalog_Count < Catalog'Length then
         Entry_Item.ID := P.Next_ID;
         if P.Next_ID < Natural'Last then
            P.Next_ID := P.Next_ID + 1;
         end if;
         Catalog (Catalog_Count) := Entry_Item;
         Catalog_Count           := Catalog_Count + 1;
      elsif P.Truncated_Count < Natural'Last then
         P.Truncated_Count := P.Truncated_Count + 1;
      end if;
   end Append_Item;

   procedure Flush_Video
     (P             : in out Claim_Pipeline;
      Catalog       : in out Disc_Item_Array;
      Catalog_Count : in out Natural)
     with Global => null,
          Pre    => Catalog'First = 0 and then Catalog_Count <= Catalog'Length,
          Post   => Catalog_Count <= Catalog'Length
                    and then Catalog_Count >= Catalog_Count'Old
                    and then not P.Video.Active
   is
      Item    : Disc_Item := (others => <>);
      Est_FPS : Positive := 15;
   begin
      if not P.Video.Active then
         return;
      end if;

      if P.Video.Frame_Count >= 1 then
         declare
            Span_64 : constant U64 :=
              (if P.Video.Last_Sector >= P.Video.Start_Sector
               then U64 (P.Video.Last_Sector - P.Video.Start_Sector) + 1
               else 1);
         begin
            --  Estimate 2X CD-ROM frame rate (150 sectors/sec)
            if P.Video.Frame_Count > 1 then
               declare
                  Calc_64 : constant U64 := (U64 (P.Video.Frame_Count) * 150) / Span_64;
               begin
                  if Calc_64 >= 5 and then Calc_64 <= 60 then
                     Est_FPS := Positive (Calc_64);
                  end if;
               end;
            end if;
         end;

         Item.Kind         := Kind_Video_STR;
         Item.Start_Sector := P.Video.Start_Sector;
         Item.End_Sector   := P.Video.Last_Sector;
         Item.Variant      := P.Video.Variant;
         Item.Width        := P.Video.Width;
         Item.Height       := P.Video.Height;
         Item.Frame_Count  := P.Video.Frame_Count;
         Item.FPS_Num      := Est_FPS;
         Item.FPS_Den      := 1;
         Set_Item_Name (Item, "VIDEO_" & PSX.Video.Variants.Variant_Short_Name (P.Video.Variant));
         Append_Item (P, Item, Catalog, Catalog_Count);
      end if;

      P.Video.Active := False;
   end Flush_Video;

   procedure Flush_XA_Slot
     (P             : in out Claim_Pipeline;
      Slot          : Natural;
      Catalog       : in out Disc_Item_Array;
      Catalog_Count : in out Natural)
     with Global => null,
          Pre    => Slot < Max_Active_XA
                    and then Catalog'First = 0
                    and then Catalog_Count <= Catalog'Length,
          Post   => Catalog_Count <= Catalog'Length
                    and then Catalog_Count >= Catalog_Count'Old
                    and then not P.XA_Streams (Slot).Active
                    and then P.Video.Active = P.Video.Active'Old
   is
      Tr   : Active_XA_Tracker renames P.XA_Streams (Slot);
      Item : Disc_Item := (others => <>);
   begin
      if not Tr.Active then
         return;
      end if;

      if Tr.Sector_Hits >= 1 then
         Item.Kind            := Kind_Audio_XA;
         Item.Start_Sector    := Tr.Start_Sector;
         Item.End_Sector      := Tr.Last_Sector;
         Item.Byte_Size       := U64 (Tr.Sector_Hits) * U64 (PSX.CD.Form2_Data_Size);
         Item.Sample_Rate     := PSX.Audio.XA.Sample_Rate (Tr.Coding);
         Item.Channels        := PSX.Audio.XA.Channels (Tr.Coding);
         Item.Bits_Per_Sample := (if Tr.Coding.Bits_Per_Sample_8 then 8 else 4);
         Item.XA_File_Number  := Tr.File_Number;
         Item.XA_Channel      := Tr.Channel;
         Set_Item_Name (Item, "XA_AUDIO");
         Append_Item (P, Item, Catalog, Catalog_Count);
      end if;

      Tr.Active := False;
   end Flush_XA_Slot;

   procedure Init_Pipeline (P : out Claim_Pipeline) is
   begin
      P := (XA_Streams      => (others => (others => <>)),
            Video           => (others => <>),
            Next_ID         => 1,
            Truncated_Count => 0);
   end Init_Pipeline;

   procedure Feed_Sector
     (P             : in out Claim_Pipeline;
      Sector_Num    : Sector_Index;
      Parsed        : PSX.CD.Parsed_Sector;
      Raw_Sector    : Byte_Array;
      Catalog       : in out Disc_Item_Array;
      Catalog_Count : in out Natural)
   is
      Data_Len : constant Natural := Parsed.Data_Length;
      Data_Off : constant Natural := Parsed.Data_Offset;
      V_Info   : PSX.Video.Variants.Variant_Sector_Info;
   begin
      --  Expire stale XA streams
      for S in 0 .. Max_Active_XA - 1 loop
         pragma Loop_Invariant (Catalog_Count <= Catalog'Length);
         pragma Loop_Invariant (Catalog_Count >= Catalog_Count'Loop_Entry);
         if P.XA_Streams (S).Active
           and then Sector_Num > P.XA_Streams (S).Last_Sector
           and then Sector_Num - P.XA_Streams (S).Last_Sector > Max_Stream_Gap
         then
            Flush_XA_Slot (P, S, Catalog, Catalog_Count);
         end if;
      end loop;

      --  Expire stale Video stream
      if P.Video.Active
        and then Sector_Num > P.Video.Last_Sector
        and then Sector_Num - P.Video.Last_Sector > Max_Stream_Gap
      then
         Flush_Video (P, Catalog, Catalog_Count);
      end if;

      if Data_Len = 0 then
         return;
      end if;

      --  1. Claim CD-XA Audio sector (Mode 2 Form 2 Real-Time Audio)
      if PSX.CD.Is_XA_Audio (Parsed) then
         declare
            subtype Active_XA_Link is Integer range -1 .. Max_Active_XA - 1;
            F_Num : constant U8 := Parsed.Subheader.File_Number;
            Ch    : constant U8 := Parsed.Subheader.Channel;
            Found : Active_XA_Link := -1;
            Free  : Active_XA_Link := -1;
         begin
            for S in 0 .. Max_Active_XA - 1 loop
               if P.XA_Streams (S).Active
                 and then P.XA_Streams (S).File_Number = F_Num
                 and then P.XA_Streams (S).Channel = Ch
               then
                  Found := S;
                  exit;
               elsif not P.XA_Streams (S).Active and then Free = -1 then
                  Free := S;
               end if;
            end loop;

            if Found >= 0 then
               P.XA_Streams (Found).Last_Sector := Sector_Num;
               if P.XA_Streams (Found).Sector_Hits < Natural'Last then
                  P.XA_Streams (Found).Sector_Hits := P.XA_Streams (Found).Sector_Hits + 1;
               end if;
               if Parsed.Subheader.Submode.End_Of_File then
                  Flush_XA_Slot (P, Found, Catalog, Catalog_Count);
               end if;
            elsif Free >= 0 then
               P.XA_Streams (Free) :=
                 (Active       => True,
                  File_Number  => F_Num,
                  Channel      => Ch,
                  Start_Sector => Sector_Num,
                  Last_Sector  => Sector_Num,
                  Sector_Hits  => 1,
                  Coding       => Parsed.Subheader.Coding);
               if Parsed.Subheader.Submode.End_Of_File then
                  Flush_XA_Slot (P, Free, Catalog, Catalog_Count);
               end if;
            end if;
         end;
         return;
      end if;

      if Parsed.Mode = PSX.CD.Mode_Audio_CDDA then
         return;
      end if;

      --  Extract 0-based view of sector user data into local bounded buffer
      declare
         User_Buf : Byte_Array (0 .. Data_Len - 1);
      begin
         for I in 0 .. Data_Len - 1 loop
            User_Buf (I) := Raw_Sector (Data_Off + I);
         end loop;

         --  2. Claim Standard STR or Game-Specific Video sector
         PSX.Video.Variants.Identify_Sector (User_Buf, V_Info);
         if V_Info.Kind = PSX.Video.Variants.Sec_Video_Chunk then
            if P.Video.Active
              and then P.Video.Variant = V_Info.Variant
              and then P.Video.Width = V_Info.Width
              and then P.Video.Height = V_Info.Height
              and then V_Info.Frame_Number >= P.Video.Last_Frame_Number
              and then V_Info.Frame_Number - P.Video.Last_Frame_Number <= 16
            then
               P.Video.Last_Sector := Sector_Num;
               if V_Info.Chunk_Index = 0
                 and then V_Info.Frame_Number /= P.Video.Last_Frame_Number
               then
                  P.Video.Last_Frame_Number := V_Info.Frame_Number;
                  if P.Video.Frame_Count < Natural'Last then
                     P.Video.Frame_Count := P.Video.Frame_Count + 1;
                  end if;
               end if;
            else
               Flush_Video (P, Catalog, Catalog_Count);
               P.Video :=
                 (Active            => True,
                  Variant           => V_Info.Variant,
                  Start_Sector      => Sector_Num,
                  Last_Sector       => Sector_Num,
                  Width             => V_Info.Width,
                  Height            => V_Info.Height,
                  Last_Frame_Number => V_Info.Frame_Number,
                  Frame_Count       => 1);
            end if;
            return;
         end if;

         --  3. Scan Form 1 / Mode 1 sectors for embedded TIM images and SPU VAGp sounds
         if Parsed.Mode in PSX.CD.Mode_1 | PSX.CD.Mode_2_Form_1
           and then Data_Len >= 20
         then
            declare
               Off      : Natural := 0;
               TIM_Info : PSX.Image.TIM.TIM_Info;
               TIM_St   : Status_Code;
               VAG_Inf  : PSX.Audio.SPU.VAG_Info;
               VAG_St   : Status_Code;
               Item     : Disc_Item;
               Span_Sec : Natural;
               Word_LE  : U32;
               Word_BE  : U32;
            begin
               while Off <= Data_Len - 20 loop
                  pragma Loop_Invariant (Catalog_Count <= Catalog'Length);
         pragma Loop_Invariant (Catalog_Count >= Catalog_Count'Loop_Entry);
                  pragma Loop_Invariant (Off <= Data_Len - 20);
                  pragma Loop_Variant (Increases => Off);
                  Word_LE := PSX.Endian.Read_U32_LE (User_Buf, Off);
                  Word_BE := PSX.Endian.Read_U32_BE (User_Buf, Off);

                  if Word_LE = PSX.Image.TIM.TIM_Magic then
                     PSX.Image.TIM.Parse_Header_Prefix (User_Buf, Off, TIM_Info, TIM_St);
                     if TIM_St = Ok and then TIM_Info.Total_Size >= 24 then
                        Span_Sec :=
                          Natural ((U64 (Off) + U64 (TIM_Info.Total_Size) + 2047) / 2048);
                        Item := (others => <>);
                        Item.Kind         := Kind_Image_TIM;
                        Item.Start_Sector := Sector_Num;
                        Item.End_Sector   :=
                          (if Span_Sec > 1 and then Sector_Num <= Sector_Index'Last - (Span_Sec - 1)
                           then Sector_Num + (Span_Sec - 1)
                           else Sector_Num);
                        Item.Byte_Size    := U64 (TIM_Info.Total_Size);
                        Item.Width        := TIM_Info.Width;
                        Item.Height       := TIM_Info.Height;
                        Item.TIM_Offset   := Off;
                        Item.TIM_BPP      := TIM_Info.BPP;
                        Item.TIM_Palettes := PSX.Image.TIM.Palette_Count (TIM_Info);
                        Set_Item_Name (Item, "TIM_IMAGE");
                        Append_Item (P, Item, Catalog, Catalog_Count);
                        declare
                           Step : constant Natural :=
                             ((TIM_Info.Total_Size + 3) / 4) * 4;
                        begin
                           if Step <= Data_Len - Off then
                              Off := Off + Step;
                           else
                              --  Multi-sector TIM fills the rest of this sector
                              exit;
                           end if;
                        end;
                     else
                        Off := Off + 4;
                     end if;
                  elsif Word_BE = PSX.Audio.SPU.VAG_Magic_BE
                    and then Data_Len - Off >= PSX.Audio.SPU.VAG_Header_Bytes
                  then
                     PSX.Audio.SPU.Parse_VAG_Header_At (User_Buf, Off, VAG_Inf, VAG_St);
                     if VAG_St = Ok then
                        declare
                           Total_VAG : constant U64 :=
                             U64 (PSX.Audio.SPU.VAG_Header_Bytes) + U64 (VAG_Inf.Data_Size);
                           Name_End  : Natural range 0 .. 16 := 0;
                        begin
                           Span_Sec := Natural ((U64 (Off) + Total_VAG + 2047) / 2048);
                           Item := (others => <>);
                           Item.Kind            := Kind_Audio_SPU;
                           Item.Start_Sector    := Sector_Num;
                           Item.End_Sector      :=
                             (if Span_Sec > 1 and then Sector_Num <= Sector_Index'Last - (Span_Sec - 1)
                              then Sector_Num + (Span_Sec - 1)
                              else Sector_Num);
                           Item.Byte_Size       := Total_VAG;
                           Item.Sample_Rate     := VAG_Inf.Sample_Rate;
                           Item.Channels        := VAG_Inf.Channels;
                           Item.Bits_Per_Sample := 4;
                           Item.TIM_Offset      := Off;
                           for K in VAG_Inf.Name'Range loop
                              if VAG_Inf.Name (K) /= ' ' then
                                 Name_End := K;
                              end if;
                           end loop;
                           if Name_End > 0 then
                              Set_Item_Name (Item, VAG_Inf.Name (1 .. Name_End));
                           else
                              Set_Item_Name (Item, "SPU_VAG");
                           end if;
                           Append_Item (P, Item, Catalog, Catalog_Count);
                           if Total_VAG <= U64 (Data_Len - Off) then
                              declare
                                 Step : constant Positive :=
                                   Positive (((Total_VAG + 3) / 4) * 4);
                              begin
                                 if Step <= Data_Len - Off then
                                    Off := Off + Step;
                                 else
                                    exit;
                                 end if;
                              end;
                           else
                              exit;
                           end if;
                        end;
                     else
                        Off := Off + 4;
                     end if;
                  else
                     Off := Off + 4;
                  end if;
               end loop;
            end;
         end if;
      end;
   end Feed_Sector;

   procedure Flush_Pipeline
     (P             : in out Claim_Pipeline;
      Catalog       : in out Disc_Item_Array;
      Catalog_Count : in out Natural)
   is
   begin
      Flush_Video (P, Catalog, Catalog_Count);
      for S in 0 .. Max_Active_XA - 1 loop
         pragma Loop_Invariant (Catalog_Count <= Catalog'Length);
         pragma Loop_Invariant (Catalog_Count >= Catalog_Count'Loop_Entry);
         pragma Loop_Invariant (not P.Video.Active);
         Flush_XA_Slot (P, S, Catalog, Catalog_Count);
      end loop;
   end Flush_Pipeline;

   procedure Link_Hierarchy
     (Catalog       : in out Disc_Item_Array;
      Catalog_Count : Natural)
   is
   begin
      for I in 0 .. Catalog_Count - 1 loop
         if Catalog (I).Kind /= Kind_ISO_File then
            for J in 0 .. Catalog_Count - 1 loop
               if Catalog (J).Kind = Kind_ISO_File
                 and then Catalog (I).Start_Sector >= Catalog (J).Start_Sector
                 and then Catalog (I).Start_Sector <= Catalog (J).End_Sector
               then
                  Catalog (I).Parent_ID := Item_Link_ID (Catalog (J).ID);
                  exit;
               end if;
            end loop;
         end if;
      end loop;
   end Link_Hierarchy;

end PSX.Index;
