with AUnit.Assertions; use AUnit.Assertions;
with AUnit.Test_Caller;
with Ada.Containers; use type Ada.Containers.Count_Type;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Interfaces; use Interfaces;
with PSX; use PSX;
with PSX.Endian;
with PSX.Audio;
with PSX.Image;
with PSX.Image.TIM;
with PSX.Video;
with PSX.Video.BS;
with PSX.Video.STR;
with PSX.Video.Variants;
with PSX.Index;
with PSX.IO.Files;
with PSX.IO.Index_File;
with PSX.App.Catalog_Filter;
with PSX.App.Controller;

package body Test_Phase5 is

   use type PSX.Index.Item_Kind;
   use type PSX.Video.Variants.Video_Variant;
   use type PSX.Video.Variants.Variant_Sector_Kind;
   use type PSX.IO.Files.Byte_Array_Access;

   package Caller is new AUnit.Test_Caller (Fixture);

   procedure Write_Raw_Mode2_Sector
     (F        : in out Ada.Streams.Stream_IO.File_Type;
      LBA      : Natural;
      Form2    : Boolean;
      Submode  : U8;
      Coding   : U8;
      File_Num : U8;
      Channel  : U8;
      Payload  : Byte_Array)
   is
      Sec : Ada.Streams.Stream_Element_Array (1 .. 2352) := (others => 0);
      L   : constant Natural := LBA + 150;
      Min : constant Natural := L / (60 * 75);
      Sec_Part : constant Natural := (L / 75) mod 60;
      Frm : constant Natural := L mod 75;
      function To_BCD (V : Natural) return U8 is
        (U8 ((V / 10) * 16 + (V mod 10)));
      Copy_Len : constant Natural :=
        Natural'Min (Payload'Length, (if Form2 then 2324 else 2048));
   begin
      Sec (1) := 16#00#;
      for I in 2 .. 11 loop
         Sec (Ada.Streams.Stream_Element_Offset (I)) := 16#FF#;
      end loop;
      Sec (12) := 16#00#;
      Sec (13) := Ada.Streams.Stream_Element (To_BCD (Min));
      Sec (14) := Ada.Streams.Stream_Element (To_BCD (Sec_Part));
      Sec (15) := Ada.Streams.Stream_Element (To_BCD (Frm));
      Sec (16) := 2; -- Mode 2

      --  Duplicated XA subheader at offsets 16..23 (1-based 17..24)
      Sec (17) := Ada.Streams.Stream_Element (File_Num);
      Sec (18) := Ada.Streams.Stream_Element (Channel);
      Sec (19) := Ada.Streams.Stream_Element (Submode);
      Sec (20) := Ada.Streams.Stream_Element (Coding);
      Sec (21) := Sec (17);
      Sec (22) := Sec (18);
      Sec (23) := Sec (19);
      Sec (24) := Sec (20);

      for I in 0 .. Copy_Len - 1 loop
         Sec (Ada.Streams.Stream_Element_Offset (25 + I)) :=
           Ada.Streams.Stream_Element (Payload (Payload'First + I));
      end loop;
      Ada.Streams.Stream_IO.Write (F, Sec);
   end Write_Raw_Mode2_Sector;

   procedure Test_Game_Variants (T : in out Fixture) is
      pragma Unreferenced (T);
      Sec  : Byte_Array (0 .. 2047) := (others => 0);
      Info : PSX.Video.Variants.Variant_Sector_Info;
   begin
      --  Common valid STR-style geometry + BS header
      PSX.Endian.Write_U16_LE (Sec, 4, 0);
      PSX.Endian.Write_U16_LE (Sec, 6, 1);
      PSX.Endian.Write_U32_LE (Sec, 8, 1);
      PSX.Endian.Write_U16_LE (Sec, 16, 320);
      PSX.Endian.Write_U16_LE (Sec, 18, 224);
      PSX.Endian.Write_U16_LE (Sec, 20, 100);
      PSX.Endian.Write_U16_LE (Sec, 22, PSX.Video.BS.BS_Magic);
      PSX.Endian.Write_U16_LE (Sec, 24, 1);
      PSX.Endian.Write_U16_LE (Sec, 26, 2);

      --  FF7 camera-enabled STR
      PSX.Endian.Write_U32_LE (Sec, 0, PSX.Video.STR.STR_Magic_LE);
      PSX.Endian.Write_U32_LE (Sec, 28, 16#0000_0028#);
      PSX.Video.Variants.Identify_Sector (Sec, Info);
      Assert (Info.Kind = PSX.Video.Variants.Sec_Video_Chunk
              and then Info.Variant = PSX.Video.Variants.Variant_FF7,
              "FF7 variant identification failed");

      --  FF8 "SMJP"
      PSX.Endian.Write_U32_BE (Sec, 0, 16#534D_4A50#);
      PSX.Endian.Write_U32_LE (Sec, 28, 0);
      PSX.Video.Variants.Identify_Sector (Sec, Info);
      Assert (Info.Kind = PSX.Video.Variants.Sec_Video_Chunk
              and then Info.Variant = PSX.Video.Variants.Variant_FF8,
              "FF8 variant identification failed");

      --  FF9 Video & Embedded Audio
      PSX.Endian.Write_U32_LE (Sec, 0, 16#0001_0160#);
      PSX.Video.Variants.Identify_Sector (Sec, Info);
      Assert (Info.Kind = PSX.Video.Variants.Sec_Video_Chunk
              and then Info.Variant = PSX.Video.Variants.Variant_FF9,
              "FF9 video variant identification failed");

      PSX.Endian.Write_U32_LE (Sec, 0, 16#0002_0160#);
      PSX.Video.Variants.Identify_Sector (Sec, Info);
      Assert (Info.Kind = PSX.Video.Variants.Sec_Embedded_Audio
              and then Info.Variant = PSX.Video.Variants.Variant_FF9,
              "FF9 embedded audio identification failed");

      --  Chrono Cross
      PSX.Endian.Write_U32_LE (Sec, 0, 16#8001_0161#);
      PSX.Video.Variants.Identify_Sector (Sec, Info);
      Assert (Info.Variant = PSX.Video.Variants.Variant_Chrono_Cross,
              "Chrono Cross variant identification failed");

      --  Serial Experiments Lain (also verify custom quant matrix differs from default)
      PSX.Endian.Write_U32_LE (Sec, 0, 16#8001_0162#);
      PSX.Video.Variants.Identify_Sector (Sec, Info);
      Assert (Info.Variant = PSX.Video.Variants.Variant_Lain,
              "Lain variant identification failed");
      Assert (PSX.Video.Variants.Variant_Quant_Matrix (PSX.Video.Variants.Variant_Lain) (1) = 12,
              "Lain custom quantization matrix mismatch");
   end Test_Game_Variants;

   procedure Test_ISO9660_And_Full_Disc_Scan_Extract (T : in out Fixture) is
      pragma Unreferenced (T);
      Disc_Path : constant String := "obj/test_phase5_disc.bin";
      Idx_Path  : constant String := "obj/test_phase5_disc.idx";
      Out_Dir   : constant String := "obj/test_phase5_out";
      F         : Ada.Streams.Stream_IO.File_Type;
      Empty_P   : constant Byte_Array (0 .. 2047) := (others => 0);
      Cat, Cat2 : PSX.IO.Index_File.Disc_Catalog;
      St        : Status_Code;
      Opts      : PSX.App.Controller.Export_Options;
      Ok_C, Fail_C : Natural;

      Found_ISO : Boolean := False;
      Found_TIM : Boolean := False;
      Found_XA  : Boolean := False;
      Found_STR : Boolean := False;
      TIM_Item  : PSX.Index.Disc_Item;
      XA_Item   : PSX.Index.Disc_Item;
      STR_Item  : PSX.Index.Disc_Item;
   begin
      Ada.Streams.Stream_IO.Create (F, Ada.Streams.Stream_IO.Out_File, Disc_Path);

      --  Sectors 0 .. 15: blank system area
      for S in 0 .. 15 loop
         Write_Raw_Mode2_Sector (F, S, False, 16#08#, 0, 0, 0, Empty_P);
      end loop;

      --  Sector 16: ISO-9660 Primary Volume Descriptor (Root dir at LBA 18)
      declare
         PVD : Byte_Array (0 .. 2047) := (others => 0);
         Vol : constant String := "PSX_TEST_DISC";
      begin
         PVD (0) := 1;
         PVD (1) := Character'Pos ('C'); PVD (2) := Character'Pos ('D');
         PVD (3) := Character'Pos ('0'); PVD (4) := Character'Pos ('0');
         PVD (5) := Character'Pos ('1'); PVD (6) := 1;
         for I in Vol'Range loop
            PVD (40 + I - Vol'First) := Character'Pos (Vol (I));
         end loop;
         PSX.Endian.Write_U32_LE (PVD, 80, 30);   -- 30 sectors
         PSX.Endian.Write_U32_LE (PVD, 158, 18);  -- Root dir LBA = 18
         PSX.Endian.Write_U32_LE (PVD, 166, 2048);
         Write_Raw_Mode2_Sector (F, 16, False, 16#08#, 0, 0, 0, PVD);
      end;

      --  Sector 17: Volume Descriptor Set Terminator
      declare
         Term : Byte_Array (0 .. 2047) := (others => 0);
      begin
         Term (0) := 255;
         Write_Raw_Mode2_Sector (F, 17, False, 16#08#, 0, 0, 0, Term);
      end;

      --  Sector 18: Root Directory containing TITLE.TIM (LBA 20, 1 sector) & MOVIE.STR (LBA 22, 6 sectors)
      declare
         Dir : Byte_Array (0 .. 2047) := (others => 0);
         procedure Put_Dir_Entry
           (Off  : Natural;
            Name : String;
            LBA  : U32;
            Size : U32)
         is
            Rec_Len : constant Natural := 33 + Name'Length + (if (Name'Length mod 2) = 0 then 1 else 0);
         begin
            Dir (Off) := U8 (Rec_Len);
            PSX.Endian.Write_U32_LE (Dir, Off + 2, LBA);
            PSX.Endian.Write_U32_LE (Dir, Off + 10, Size);
            Dir (Off + 25) := 0; -- file
            Dir (Off + 32) := U8 (Name'Length);
            for I in Name'Range loop
               Dir (Off + 33 + I - Name'First) := Character'Pos (Name (I));
            end loop;
         end Put_Dir_Entry;
      begin
         Put_Dir_Entry (0, "TITLE.TIM;1", 20, 2048);
         Put_Dir_Entry (44, "MOVIE.STR;1", 22, 6 * 2048);
         Write_Raw_Mode2_Sector (F, 18, False, 16#08#, 0, 0, 0, Dir);
      end;

      --  Sector 19: padding
      Write_Raw_Mode2_Sector (F, 19, False, 16#08#, 0, 0, 0, Empty_P);

      --  Sector 20: Embedded 15bpp 2x2 TIM image (8 + 12 + 8 = 28 bytes)
      declare
         Sec20 : Byte_Array (0 .. 2047) := (others => 0);
      begin
         PSX.Endian.Write_U32_LE (Sec20, 0, PSX.Image.TIM.TIM_Magic);
         PSX.Endian.Write_U32_LE (Sec20, 4, 2);  -- 15bpp direct
         PSX.Endian.Write_U32_LE (Sec20, 8, 20); -- 12 + 2*2*2
         PSX.Endian.Write_U16_LE (Sec20, 16, 2); -- width 2
         PSX.Endian.Write_U16_LE (Sec20, 18, 2); -- height 2
         PSX.Endian.Write_U16_LE (Sec20, 20, 16#001F#); -- red
         PSX.Endian.Write_U16_LE (Sec20, 22, 16#03E0#); -- green
         PSX.Endian.Write_U16_LE (Sec20, 24, 16#7C00#); -- blue
         PSX.Endian.Write_U16_LE (Sec20, 26, 16#7FFF#); -- white
         Write_Raw_Mode2_Sector (F, 20, False, 16#08#, 0, 0, 0, Sec20);
      end;

      --  Sector 21: padding
      Write_Raw_Mode2_Sector (F, 21, False, 16#08#, 0, 0, 0, Empty_P);

      --  Sectors 22..27: Interleaved STR video (3 frames, 16x16 BS v2 zero-DC) + XA audio (3 sectors)
      for K in 0 .. 2 loop
         declare
            STR_P : Byte_Array (0 .. 2047) := (others => 0);
            XA_P  : Byte_Array (0 .. 2323) := (others => 0);
         begin
            --  STR video sector (1 chunk per 16x16 frame; 6 blocks * 12 bits = 72 bits = 10 bytes)
            --  10-bit DC=0 + 2-bit EOB "10" repeated 6 times = 0000000000_10 * 6
            --  16-bit LE word packing:
            --   Word 0: 00000000_0010_0000 = 0x0020
            --   Word 1: 00000010_00000000 = 0x0200
            --   Word 2: 0010_0000000000_10 = 0x2002
            --   Word 3: 0000000000_10_0000 = 0x0020
            --   Word 4: 00000010_00000000 = 0x0200
            PSX.Endian.Write_U32_LE (STR_P, 0, PSX.Video.STR.STR_Magic_LE);
            PSX.Endian.Write_U16_LE (STR_P, 4, 0);
            PSX.Endian.Write_U16_LE (STR_P, 6, 1);
            PSX.Endian.Write_U32_LE (STR_P, 8, U32 (K + 1));
            PSX.Endian.Write_U32_LE (STR_P, 12, 10);
            PSX.Endian.Write_U16_LE (STR_P, 16, 16);
            PSX.Endian.Write_U16_LE (STR_P, 18, 16);
            PSX.Endian.Write_U16_LE (STR_P, 20, 5);
            PSX.Endian.Write_U16_LE (STR_P, 22, PSX.Video.BS.BS_Magic);
            PSX.Endian.Write_U16_LE (STR_P, 24, 1);
            PSX.Endian.Write_U16_LE (STR_P, 26, 2);
            PSX.Endian.Write_U16_LE (STR_P, 32, 16#0020#);
            PSX.Endian.Write_U16_LE (STR_P, 34, 16#0200#);
            PSX.Endian.Write_U16_LE (STR_P, 36, 16#2002#);
            PSX.Endian.Write_U16_LE (STR_P, 38, 16#0020#);
            PSX.Endian.Write_U16_LE (STR_P, 40, 16#0200#);
            Write_Raw_Mode2_Sector (F, 22 + K * 2, False, 16#4A#, 0, 1, 0, STR_P);

            --  Interleaved XA audio sector (Form2 + Audio + RealTime = 0x64, Stereo 37.8k 4bit = 0x01)
            XA_P (4) := 16#0C#;
            XA_P (5) := 16#0C#;
            XA_P (16) := 16#11#;
            Write_Raw_Mode2_Sector
              (F, 22 + K * 2 + 1, True,
               (if K = 2 then 16#E4# else 16#64#), -- EOF on last XA sector
               16#01#, 1, 1, XA_P);
         end;
      end loop;

      Ada.Streams.Stream_IO.Close (F);

      --  1. Concurrent double-buffered disc scan
      PSX.App.Controller.Scan_Disc (Disc_Path, Cat, null, null, St);
      Assert (St = Ok, "Scan_Disc failed");
      Assert (To_String (Cat.Volume_ID) = "PSX_TEST_DISC", "Volume ID mismatch");

      --  2. Save & reload .idx round-trip
      PSX.IO.Index_File.Save_Index (Idx_Path, Cat, St);
      Assert (St = Ok, "Save_Index failed");
      PSX.IO.Index_File.Load_Index (Idx_Path, Cat2, St);
      Assert (St = Ok and then Cat2.Items.Length = Cat.Items.Length, "Load_Index round-trip mismatch");

      for I in 0 .. Natural (Cat2.Items.Length) - 1 loop
         declare
            It : constant PSX.Index.Disc_Item := Cat2.Items.Element (I);
         begin
            case It.Kind is
               when PSX.Index.Kind_ISO_File => Found_ISO := True;
               when PSX.Index.Kind_Image_TIM =>
                  Found_TIM := True; TIM_Item := It;
                  Assert (It.Parent_ID >= 0, "TIM should link to parent ISO file TITLE.TIM");
               when PSX.Index.Kind_Audio_XA =>
                  Found_XA := True; XA_Item := It;
               when PSX.Index.Kind_Video_STR =>
                  Found_STR := True; STR_Item := It;
                  Assert (It.Frame_Count = 3, "Expected 3 STR frames");
                  Assert (It.Parent_ID >= 0, "STR should link to parent ISO file MOVIE.STR");
               when others => null;
            end case;
         end;
      end loop;
      Assert (Found_ISO and then Found_TIM and then Found_XA and then Found_STR,
              "Expected ISO, TIM, XA, and STR items in scanned catalog");

      --  3. Test live preview decoders (used by Phase 6 GUI)
      declare
         W, H : Natural;
         Pals : Positive;
         RGBA : PSX.IO.Files.Byte_Array_Access;
         RGB  : PSX.IO.Files.Byte_Array_Access;
         SR   : PSX.Audio.Sample_Rate_Hz;
         Ch   : PSX.Audio.Channel_Count;
         PCM  : PSX.App.Controller.PCM_Array_Access;
         SCnt : Natural;
      begin
         PSX.App.Controller.Preview_TIM_From_Disc
           (Disc_Path, TIM_Item, 0, PSX.Image.Alpha_Opaque, W, H, Pals, RGBA, St);
         Assert (St = Ok and then W = 2 and then H = 2 and then RGBA /= null and then RGBA (0) = 255,
                 "Preview_TIM_From_Disc failed");
         PSX.IO.Files.Free_Bytes (RGBA);

         PSX.App.Controller.Preview_Video_Frame_From_Disc
           (Disc_Path, STR_Item, 1, PSX.Video.Chroma_Nearest, W, H, RGB, St);
         Assert (St = Ok and then W = 16 and then H = 16 and then RGB /= null and then RGB (0) = 128,
                 "Preview_Video_Frame_From_Disc failed");
         PSX.IO.Files.Free_Bytes (RGB);

         PSX.App.Controller.Preview_Audio_From_Disc
           (Disc_Path, XA_Item, SR, Ch, PCM, SCnt, St);
         Assert (St = Ok and then SR = 37800 and then Ch = 2 and then SCnt = 3 * 4032,
                 "Preview_Audio_From_Disc failed");
         PSX.App.Controller.Free_PCM (PCM);
      end;

      --  4. Parallel Batch Extraction of all media items
      Opts.Jobs := 4;
      PSX.App.Controller.Extract_All_Media
        (Disc_Path, Cat2, Out_Dir, Opts, null, null, Ok_C, Fail_C, St);
      Assert (St = Ok and then Ok_C >= 3 and then Fail_C = 0,
              "Extract_All_Media failed");

      --  Cleanup
      if Ada.Directories.Exists (Disc_Path) then
         Ada.Directories.Delete_File (Disc_Path);
      end if;
      if Ada.Directories.Exists (Idx_Path) then
         Ada.Directories.Delete_File (Idx_Path);
      end if;
      if Ada.Directories.Exists (Out_Dir) then
         Ada.Directories.Delete_Tree (Out_Dir);
      end if;
   end Test_ISO9660_And_Full_Disc_Scan_Extract;

   procedure Test_Catalog_Filter_And_Search (T : in out Fixture) is
      pragma Unreferenced (T);
      use PSX.App.Catalog_Filter;

      Cat : PSX.IO.Index_File.Disc_Catalog;
      Vis : Index_Vectors.Vector;

      procedure Set_Name (It : in out PSX.Index.Disc_Item; S : String) is
      begin
         It.Name := (others => ' ');
         It.Name (1 .. S'Length) := S;
         It.Name_Len := S'Length;
      end Set_Name;

      It_ISO  : PSX.Index.Disc_Item;
      It_Vid  : PSX.Index.Disc_Item;
      It_XA   : PSX.Index.Disc_Item;
      It_CDDA : PSX.Index.Disc_Item;
      It_SPU  : PSX.Index.Disc_Item;
      It_TIM  : PSX.Index.Disc_Item;
   begin
      It_ISO.ID           := 1;
      It_ISO.Parent_ID    := -1;
      It_ISO.Kind         := PSX.Index.Kind_ISO_File;
      It_ISO.Start_Sector := 100;
      Set_Name (It_ISO, "DISC1_OPENING.PAK");

      It_Vid.ID           := 2;
      It_Vid.Parent_ID    := 1;
      It_Vid.Kind         := PSX.Index.Kind_Video_STR;
      It_Vid.Variant      := PSX.Video.Variants.Variant_FF8;
      It_Vid.Width        := 320;
      It_Vid.Height       := 224;
      It_Vid.Frame_Count  := 180;

      It_XA.ID            := 3;
      It_XA.Parent_ID     := 1;
      It_XA.Kind          := PSX.Index.Kind_Audio_XA;
      It_XA.Sample_Rate   := 37800;
      It_XA.Channels      := 2;
      It_XA.XA_File_Number := 1;
      It_XA.XA_Channel    := 0;

      It_CDDA.ID          := 4;
      It_CDDA.Parent_ID   := -1;
      It_CDDA.Kind        := PSX.Index.Kind_Audio_CDDA;
      Set_Name (It_CDDA, "TRACK_02_THEME");

      It_SPU.ID           := 5;
      It_SPU.Parent_ID    := -1;
      It_SPU.Kind         := PSX.Index.Kind_Audio_SPU;
      Set_Name (It_SPU, "VOICE_SE.VAG");

      It_TIM.ID           := 6;
      It_TIM.Parent_ID    := -1;
      It_TIM.Kind         := PSX.Index.Kind_Image_TIM;
      It_TIM.Width        := 256;
      It_TIM.Height       := 128;
      It_TIM.TIM_Palettes := 4;
      Set_Name (It_TIM, "TITLE_LOGO.TIM");

      Cat.Items.Append (It_ISO);  -- index 0
      Cat.Items.Append (It_Vid);  -- index 1
      Cat.Items.Append (It_XA);   -- index 2
      Cat.Items.Append (It_CDDA); -- index 3
      Cat.Items.Append (It_SPU);  -- index 4
      Cat.Items.Append (It_TIM);  -- index 5

      --  1. File type filters
      Filter_Catalog (Cat, Filter_All, "", Vis);
      Assert (Vis.Length = 6, "Filter_All should return all 6 items");

      Filter_Catalog (Cat, Filter_Video_STR, "", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 1, "Filter_Video_STR mismatch");

      Filter_Catalog (Cat, Filter_Audio_All, "", Vis);
      Assert (Vis.Length = 3 and then Vis.Element (0) = 2
              and then Vis.Element (1) = 3 and then Vis.Element (2) = 4,
              "Filter_Audio_All should return XA, CD-DA, and SPU");

      Filter_Catalog (Cat, Filter_Audio_XA, "", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 2, "Filter_Audio_XA mismatch");

      Filter_Catalog (Cat, Filter_Audio_CDDA, "", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 3, "Filter_Audio_CDDA mismatch");

      Filter_Catalog (Cat, Filter_Audio_SPU, "", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 4, "Filter_Audio_SPU mismatch");

      Filter_Catalog (Cat, Filter_Image_TIM, "", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 5, "Filter_Image_TIM mismatch");

      Filter_Catalog (Cat, Filter_ISO_File, "", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 0, "Filter_ISO_File mismatch");

      --  2. Case-insensitive as-you-type incremental search & multi-term search
      Filter_Catalog (Cat, Filter_All, "ff8", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 1, "Incremental search 'ff8' mismatch");

      Filter_Catalog (Cat, Filter_All, "ff8 320x224", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 1, "Multi-term search 'ff8 320x224' mismatch");

      Filter_Catalog (Cat, Filter_All, "ff8 640", Vis);
      Assert (Vis.Length = 0, "Non-matching multi-term search should return 0");

      --  3. Parent ISO filename matching + combined type filter
      Filter_Catalog (Cat, Filter_All, "opening", Vis);
      Assert (Vis.Length = 3 and then Vis.Element (0) = 0
              and then Vis.Element (1) = 1 and then Vis.Element (2) = 2,
              "Search 'opening' should match ISO container and its child video/audio");

      Filter_Catalog (Cat, Filter_Video_STR, "opening", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 1,
              "Combined Video filter + 'opening' search should return only child video");

      --  4. Search by item ID
      Filter_Catalog (Cat, Filter_All, "#6", Vis);
      Assert (Vis.Length = 1 and then Vis.Element (0) = 5, "Search '#6' should match TIM item");

      --  5. Exclude bar (single term, multi-term OR, parent name, and combined with Search/Type)
      Filter_Catalog (Cat, Filter_All, "", Vis, Exclude_Query => "tim");
      Assert (Vis.Length = 5, "Exclude 'tim' should return 5 of 6 items");

      Filter_Catalog (Cat, Filter_All, "", Vis, Exclude_Query => "tim vag");
      Assert (Vis.Length = 4, "Multi-term exclude 'tim vag' should hide TIM and SPU/VAG");

      Filter_Catalog (Cat, Filter_All, "", Vis, Exclude_Query => "opening");
      Assert (Vis.Length = 3 and then Vis.Element (0) = 3
              and then Vis.Element (1) = 4 and then Vis.Element (2) = 5,
              "Exclude 'opening' should hide ISO container and its child video/audio");

      Filter_Catalog (Cat, Filter_All, "opening", Vis, Exclude_Query => "xa");
      Assert (Vis.Length = 2 and then Vis.Element (0) = 0 and then Vis.Element (1) = 1,
              "Search 'opening' + Exclude 'xa' should return ISO and video only");

      Filter_Catalog (Cat, Filter_Audio_All, "", Vis, Exclude_Query => "cdda spu");
      Assert (Vis.Length = 1 and then Vis.Element (0) = 2,
              "Audio filter + Exclude 'cdda spu' should return XA only");
   end Test_Catalog_Filter_And_Search;

   procedure Test_FF8_Embedded_Audio_Extract (T : in out Fixture) is
      pragma Unreferenced (T);
      Disc_Path : constant String := "obj/test_ff8_av.bin";
      Out_Dir   : constant String := "obj/test_ff8_av_out";
      F         : Ada.Streams.Stream_IO.File_Type;
      Empty_P   : constant Byte_Array (0 .. 2047) := (others => 0);
      Cat       : PSX.IO.Index_File.Disc_Catalog;
      St        : Status_Code;
      Opts      : PSX.App.Controller.Export_Options;
      Found_FF8 : Boolean := False;
      FF8_Item  : PSX.Index.Disc_Item;

      procedure Write_FF8_Audio_Sector
        (LBA       : Natural;
         Is_Right  : Boolean;
         Frm_Num   : U16;
         Nibble    : U8)
      is
         Pay : Byte_Array (0 .. 2047) := (others => 0);
      begin
         if Is_Right then
            PSX.Endian.Write_U32_BE (Pay, 0, 16#534D_5201#); -- "SMR\x01"
            Pay (4) := 1;
         else
            PSX.Endian.Write_U32_BE (Pay, 0, 16#534D_4E01#); -- "SMN\x01"
            Pay (4) := 0;
         end if;
         Pay (5) := 9; -- 10 sectors per frame - 1
         PSX.Endian.Write_U16_LE (Pay, 6, Frm_Num);
         --  "MORIYA" at offset 240
         Pay (240) := Character'Pos ('M');
         Pay (241) := Character'Pos ('O');
         Pay (242) := Character'Pos ('R');
         Pay (243) := Character'Pos ('I');
         Pay (244) := Character'Pos ('Y');
         Pay (245) := Character'Pos ('A');
         --  "AKAO" at offset 256, frame at 260, pitch 0x1000 at 284, length 1680 at 288
         PSX.Endian.Write_U32_BE (Pay, 256, 16#414B_414F#);
         PSX.Endian.Write_U32_LE (Pay, 260, U32 (Frm_Num));
         PSX.Endian.Write_U32_LE (Pay, 284, 16#0000_1000#);
         PSX.Endian.Write_U32_LE (Pay, 288, 1680);
         --  105 SPU-ADPCM blocks at 368..2047 (shift=4, filter=0 => Delta = signed_nibble << 8)
         for Blk in 0 .. 104 loop
            declare
               Off : constant Natural := 368 + Blk * 16;
               Pair_Byte : constant U8 := (Nibble and 16#0F#) or Shift_Left (Nibble and 16#0F#, 4);
            begin
               Pay (Off)     := 16#04#; -- filter 0, shift 4
               Pay (Off + 1) := (if Blk = 104 then 16#01# else 16#00#); -- test Loop_End non-truncation
               for K in 2 .. 15 loop
                  Pay (Off + K) := Pair_Byte;
               end loop;
            end;
         end loop;
         Write_Raw_Mode2_Sector (F, LBA, False, 16#08#, 0, 1, 0, Pay);
      end Write_FF8_Audio_Sector;

      procedure Write_FF8_Video_Frame (Base_LBA : Natural; Frm_Num : U16) is
      begin
         --  Chunk 2 (first video chunk) has 8-byte BS v2 header + all-zero EOB blocks
         --  320x224 = 20x14 = 280 MBs * 6 blocks = 1680 blocks * 12 bits = 20160 bits = 2520 bytes
         declare
            BS_Bytes : Byte_Array (0 .. 8 + 2520 - 1) := (others => 0);
            Bit_Buf  : U16 := 0;
            Bit_Cnt  : Natural := 0;
            Word_Idx : Natural := 0;

            procedure Emit (Val : U32; Bits : Positive) is
            begin
               for I in reverse 0 .. Bits - 1 loop
                  Bit_Buf := Shift_Left (Bit_Buf, 1) or U16 (Shift_Right (Val, I) and 1);
                  Bit_Cnt := Bit_Cnt + 1;
                  if Bit_Cnt = 16 then
                     PSX.Endian.Write_U16_LE (BS_Bytes, 8 + Word_Idx * 2, Bit_Buf);
                     Word_Idx := Word_Idx + 1;
                     Bit_Buf  := 0;
                     Bit_Cnt  := 0;
                  end if;
               end loop;
            end Emit;
         begin
            for Blk in 1 .. 1680 loop
               Emit (0, 10);       -- DC = 0
               Emit (2#10#, 2);    -- EOB
            end loop;
            PSX.Endian.Write_U16_LE (BS_Bytes, 0, U16 (Word_Idx));
            PSX.Endian.Write_U16_LE (BS_Bytes, 2, PSX.Video.BS.BS_Magic);
            PSX.Endian.Write_U16_LE (BS_Bytes, 4, 1); -- Q_Scale = 1
            PSX.Endian.Write_U16_LE (BS_Bytes, 6, 2); -- BS v2

            for Chunk in 2 .. 9 loop
               declare
                  Pay  : Byte_Array (0 .. 2047) := (others => 0);
                  Src0 : constant Natural := (Chunk - 2) * 2040;
               begin
                  PSX.Endian.Write_U32_BE (Pay, 0, 16#534D_4A01#); -- "SMJ\x01"
                  Pay (4) := U8 (Chunk);
                  Pay (5) := 9;
                  PSX.Endian.Write_U16_LE (Pay, 6, Frm_Num);
                  if Src0 < BS_Bytes'Length then
                     declare
                        Take : constant Natural := Natural'Min (2040, BS_Bytes'Length - Src0);
                     begin
                        for I in 0 .. Take - 1 loop
                           Pay (8 + I) := BS_Bytes (Src0 + I);
                        end loop;
                     end;
                  end if;
                  Write_Raw_Mode2_Sector (F, Base_LBA + Chunk, False, 16#08#, 0, 1, 0, Pay);
               end;
            end loop;
         end;
      end Write_FF8_Video_Frame;
   begin
      Ada.Streams.Stream_IO.Create (F, Ada.Streams.Stream_IO.Out_File, Disc_Path);
      --  Lead-in blank sectors (0..19)
      for S in 0 .. 19 loop
         Write_Raw_Mode2_Sector (F, S, False, 16#08#, 0, 0, 0, Empty_P);
      end loop;

      --  2 frames of FF8 movie at sectors 20..39:
      --  Left channel nibble = +3 (positive PCM), Right channel nibble = -3 (0xD, negative PCM)
      for Frm in 0 .. 1 loop
         declare
            Base : constant Natural := 20 + Frm * 10;
         begin
            Write_FF8_Audio_Sector (Base + 0, False, U16 (Frm), 16#03#);
            Write_FF8_Audio_Sector (Base + 1, True,  U16 (Frm), 16#0D#);
            Write_FF8_Video_Frame  (Base, U16 (Frm));
         end;
      end loop;
      Ada.Streams.Stream_IO.Close (F);

      PSX.App.Controller.Scan_Disc (Disc_Path, Cat, null, null, St);
      Assert (St = Ok, "FF8 synthetic disc scan failed");
      for I in 0 .. Natural (Cat.Items.Length) - 1 loop
         if Cat.Items.Element (I).Kind = PSX.Index.Kind_Video_STR
           and then Cat.Items.Element (I).Variant = PSX.Video.Variants.Variant_FF8
         then
            Found_FF8 := True;
            FF8_Item  := Cat.Items.Element (I);
            exit;
         end if;
      end loop;
      Assert (Found_FF8 and then FF8_Item.Frame_Count = 2,
              "FF8 video item not detected with 2 frames");

      Opts.Video_Fmt := PSX.App.Controller.Video_AVI_RGB24;
      Opts.Jobs      := 2;
      PSX.App.Controller.Extract_Item (Disc_Path, FF8_Item, Out_Dir, Opts, null, null, St);
      Assert (St = Ok, "FF8 video+audio AVI extraction failed");

      --  Locate the extracted AVI and verify 2 streams, 44100Hz stereo PCM16, 5880 samples, L>0 & R<0
      declare
         Search : Ada.Directories.Search_Type;
         Ent    : Ada.Directories.Directory_Entry_Type;
         AVI_Buf : PSX.IO.Files.Byte_Array_Access := null;
         AVI_Len : Natural := 0;
         Found_AVI : Boolean := False;
      begin
         Ada.Directories.Start_Search (Search, Out_Dir, "*.avi");
         if Ada.Directories.More_Entries (Search) then
            Ada.Directories.Get_Next_Entry (Search, Ent);
            Found_AVI := True;
            PSX.IO.Files.Read_Entire_File (Ada.Directories.Full_Name (Ent), AVI_Buf, St);
            if St = Ok and then AVI_Buf /= null then
               AVI_Len := AVI_Buf'Length;
            end if;
         end if;
         Ada.Directories.End_Search (Search);

         Assert (Found_AVI and then St = Ok and then AVI_Buf /= null and then AVI_Len > 400,
                 "Extracted FF8 AVI missing or unreadable");

         --  avih.dwStreams at offset 56 must be 2 (video + audio)
         Assert (PSX.Endian.Read_U32_LE (AVI_Buf.all, 56) = 2,
                 "FF8 AVI should have 2 streams (video + audio)");
         --  Audio strh.dwLength at offset 212 + 52 = 264 must be 2 * 2940 = 5880 stereo samples
         Assert (PSX.Endian.Read_U32_LE (AVI_Buf.all, 264) = 5880,
                 "FF8 AVI audio sample count mismatch (expected 5880)");
         --  Audio strf WAVEFORMATEX: PCM(1), 2ch, 44100 Hz, 16-bit
         Assert (PSX.Endian.Read_U16_LE (AVI_Buf.all, 296) = 1
                 and then PSX.Endian.Read_U16_LE (AVI_Buf.all, 298) = 2
                 and then PSX.Endian.Read_U32_LE (AVI_Buf.all, 300) = 44100
                 and then PSX.Endian.Read_U16_LE (AVI_Buf.all, 310) = 16,
                 "FF8 AVI audio WAVEFORMATEX mismatch");

         --  Verify first '01wb' chunk has distinct L > 0 and R < 0 samples
         declare
            Found_01wb : Boolean := False;
            Pos        : Natural := 340;
         begin
            while Pos + 12 <= AVI_Len loop
               declare
                  C0 : constant Character := Character'Val (AVI_Buf (Pos));
                  C1 : constant Character := Character'Val (AVI_Buf (Pos + 1));
                  C2 : constant Character := Character'Val (AVI_Buf (Pos + 2));
                  C3 : constant Character := Character'Val (AVI_Buf (Pos + 3));
                  Sz : constant U32 := PSX.Endian.Read_U32_LE (AVI_Buf.all, Pos + 4);
               begin
                  if C0 = '0' and then C1 = '1' and then C2 = 'w' and then C3 = 'b' then
                     Found_01wb := True;
                     declare
                        L_Raw : constant U16 := PSX.Endian.Read_U16_LE (AVI_Buf.all, Pos + 8);
                        R_Raw : constant U16 := PSX.Endian.Read_U16_LE (AVI_Buf.all, Pos + 10);
                        L_S   : constant I32 := (if L_Raw >= 32768 then I32 (L_Raw) - 65536 else I32 (L_Raw));
                        R_S   : constant I32 := (if R_Raw >= 32768 then I32 (R_Raw) - 65536 else I32 (R_Raw));
                     begin
                        Assert (Sz = 2940 * 4, "Expected 11760 bytes per FF8 audio frame chunk");
                        Assert (L_S > 0 and then R_S < 0,
                                "FF8 stereo L/R channel polarity/separation mismatch");
                     end;
                     exit;
                  end if;
                  exit when Sz > U32 (AVI_Len - Pos - 8);
                  Pos := Pos + 8 + Natural (Sz) + (Natural (Sz) mod 2);
               end;
            end loop;
            Assert (Found_01wb, "No 01wb audio chunk found in FF8 AVI");
         end;

         PSX.IO.Files.Free_Bytes (AVI_Buf);
      end;

      if Ada.Directories.Exists (Disc_Path) then
         Ada.Directories.Delete_File (Disc_Path);
      end if;
      if Ada.Directories.Exists (Out_Dir) then
         Ada.Directories.Delete_Tree (Out_Dir);
      end if;
   end Test_FF8_Embedded_Audio_Extract;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Ret : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      Ret.Add_Test (Caller.Create ("Game-Specific STR Variants (FF7/8/9/CC/Lain)",
                                   Test_Game_Variants'Access));
      Ret.Add_Test (Caller.Create ("ISO-9660, Concurrent Scan, .idx, Preview & Batch Extract",
                                   Test_ISO9660_And_Full_Disc_Scan_Extract'Access));
      Ret.Add_Test (Caller.Create ("Catalog File-Type Filter & Live Search",
                                   Test_Catalog_Filter_And_Search'Access));
      Ret.Add_Test (Caller.Create ("FF8 Embedded Stereo SPU-ADPCM Video+Audio AVI",
                                   Test_FF8_Embedded_Audio_Extract'Access));
      return Ret;
   end Suite;

end Test_Phase5;
