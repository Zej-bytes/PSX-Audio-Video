with AUnit.Assertions; use AUnit.Assertions;
with AUnit.Test_Caller;
with Interfaces; use Interfaces;
with Ada.Directories;
with Ada.Real_Time;
with Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with PSX; use PSX;
with PSX.Endian;
with PSX.CD;
with PSX.Audio;
with PSX.Audio.SPU;
with PSX.Audio.Enhance;
with PSX.Image;
with PSX.Video;
with PSX.Video.BS;
with PSX.Video.STR;
with PSX.Video.Enhance;
with PSX.Index;
with PSX.Output.PNG;
with PSX.IO.Files;
with PSX.IO.Diag;
with PSX.IO.Disc;
with PSX.IO.Index_File;
with PSX.App.Controller;

package body Test_Phase7 is

   use type PSX.Index.Item_Kind;
   use type PSX.IO.Files.Byte_Array_Access;
   use type PSX.App.Controller.PCM_Array_Access;
   use type PSX.App.Controller.Standalone_Media_Kind;

   package Caller is new AUnit.Test_Caller (Fixture);

   function Always_Abort return Boolean is (True);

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
      Sec      : Ada.Streams.Stream_Element_Array (1 .. 2352) := (others => 0);
      L        : constant Natural := LBA + 150;
      Min      : constant Natural := L / (60 * 75);
      Sec_Part : constant Natural := (L / 75) mod 60;
      Frm      : constant Natural := L mod 75;
      function To_BCD (V : Natural) return U8 is (U8 ((V / 10) * 16 + (V mod 10)));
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
      Sec (16) := 2;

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

   --  Build a minimal 2-palette 4-bit TIM (8x8 pixels)
   procedure Build_Two_Palette_TIM (Buf : out Byte_Array; Len : out Natural) is
      Pos : Natural := 0;
   begin
      Buf := (others => 0);
      --  Header: magic 0x10, flag = 0x08 (4-bit + CLUT)
      PSX.Endian.Write_U32_LE (Buf, 0, 16#0000_0010#);
      PSX.Endian.Write_U32_LE (Buf, 4, 16#0000_0008#);
      Pos := 8;
      --  CLUT block: 12 + 16*2*2 = 76 bytes (16 entries x 2 palettes)
      PSX.Endian.Write_U32_LE (Buf, Pos, 76);
      PSX.Endian.Write_U16_LE (Buf, Pos + 4, 0);
      PSX.Endian.Write_U16_LE (Buf, Pos + 6, 0);
      PSX.Endian.Write_U16_LE (Buf, Pos + 8, 16);
      PSX.Endian.Write_U16_LE (Buf, Pos + 10, 2);
      --  Palette 0: index 0 = transparent black (0), index 1 = red (31)
      PSX.Endian.Write_U16_LE (Buf, Pos + 12, 0);
      PSX.Endian.Write_U16_LE (Buf, Pos + 14, 16#001F#);
      --  Palette 1: index 0 = transparent black (0), index 1 = green (31 << 5)
      PSX.Endian.Write_U16_LE (Buf, Pos + 12 + 32, 0);
      PSX.Endian.Write_U16_LE (Buf, Pos + 14 + 32, 16#03E0#);
      Pos := Pos + 76;
      --  Image block: 12 + (8/2)*8 = 44 bytes (W_words = 2, H = 8)
      PSX.Endian.Write_U32_LE (Buf, Pos, 44);
      PSX.Endian.Write_U16_LE (Buf, Pos + 4, 0);
      PSX.Endian.Write_U16_LE (Buf, Pos + 6, 0);
      PSX.Endian.Write_U16_LE (Buf, Pos + 8, 2);
      PSX.Endian.Write_U16_LE (Buf, Pos + 10, 8);
      for I in 0 .. 31 loop
         Buf (Pos + 12 + I) := 16#10#;
      end loop;
      Len := Pos + 44;
   end Build_Two_Palette_TIM;

   procedure Build_Solid_BS_V2
     (MB_W, MB_H : Positive;
      Q_Scale    : Positive;
      Y_DC       : Integer;
      Out_Buf    : out Byte_Array;
      Out_Len    : out Natural)
   is
      W_Buf   : Byte_Array (0 .. 1023) := (others => 0);
      Bit_Pos : Natural := 0;

      procedure Put_Bit (B : U32) is
         Byte_I : constant Natural := Bit_Pos / 8;
         Bit_I  : constant Natural := 7 - (Bit_Pos mod 8);
      begin
         if (B and 1) /= 0 then
            W_Buf (Byte_I) := W_Buf (Byte_I) or Shift_Left (U8 (1), Bit_I);
         end if;
         Bit_Pos := Bit_Pos + 1;
      end Put_Bit;

      procedure Put_Bits (Val : U32; N : Positive) is
      begin
         for I in reverse 0 .. N - 1 loop
            Put_Bit (Shift_Right (Val, I) and 1);
         end loop;
      end Put_Bits;

      Total_MB : constant Positive := MB_W * MB_H;
      DC_Y_U   : constant U32 := U32 (Y_DC + (if Y_DC < 0 then 1024 else 0)) and 16#3FF#;
      Payload_Bytes : Natural;
      Words_16      : Natural;
   begin
      Out_Buf := (others => 0);
      for M in 1 .. Total_MB loop
         Put_Bits (0, 10); Put_Bits (2#10#, 2); -- Cr
         Put_Bits (0, 10); Put_Bits (2#10#, 2); -- Cb
         for K in 1 .. 4 loop
            Put_Bits (DC_Y_U, 10);
            Put_Bits (2#10#, 2); -- EOB
         end loop;
      end loop;
      Put_Bits (2#10#, 2);

      Payload_Bytes := ((Bit_Pos + 31) / 32) * 4;
      Words_16      := Payload_Bytes / 2;
      PSX.Endian.Write_U16_LE (Out_Buf, 0, U16 (Words_16));
      PSX.Endian.Write_U16_LE (Out_Buf, 2, PSX.Video.BS.BS_Magic);
      PSX.Endian.Write_U16_LE (Out_Buf, 4, U16 (Q_Scale));
      PSX.Endian.Write_U16_LE (Out_Buf, 6, 2);

      for I in 0 .. (Payload_Bytes / 2) - 1 loop
         Out_Buf (8 + I * 2)     := W_Buf (I * 2 + 1);
         Out_Buf (8 + I * 2 + 1) := W_Buf (I * 2);
      end loop;
      Out_Len := 8 + Payload_Bytes;
   end Build_Solid_BS_V2;

   procedure Test_Compressed_PNG_Ratio_And_Fallback (T : in out Fixture) is
      pragma Unreferenced (T);
      W        : constant PSX.Image.Image_Dim := 128;
      H        : constant PSX.Image.Image_Dim := 128;
      Pix      : PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. W * H * 4 - 1);
      Max_Sz   : constant Positive := PSX.Output.PNG.Max_Encoded_Size (W, H, PSX.Output.PNG.Color_RGBA32);
      PNG_Out  : PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. Max_Sz - 1);
      Used     : Natural := 0;
      St       : Status_Code;
      Raw_Pix  : constant Natural := W * H * 4;
   begin
      --  Structured sprite image: transparent border + flat colored interior + gradient band
      for Y in 0 .. H - 1 loop
         for X in 0 .. W - 1 loop
            declare
               P : constant Natural := (Y * W + X) * 4;
            begin
               if X < 16 or else X >= W - 16 or else Y < 16 or else Y >= H - 16 then
                  Pix (P)     := 0;
                  Pix (P + 1) := 0;
                  Pix (P + 2) := 0;
                  Pix (P + 3) := 0;
               elsif Y < H / 2 then
                  Pix (P)     := 40;
                  Pix (P + 1) := 120;
                  Pix (P + 2) := 220;
                  Pix (P + 3) := 255;
               else
                  Pix (P)     := U8 ((X * 2) mod 256);
                  Pix (P + 1) := U8 ((Y * 2) mod 256);
                  Pix (P + 2) := 128;
                  Pix (P + 3) := 255;
               end if;
            end;
         end loop;
      end loop;

      PSX.Output.PNG.Encode (W, H, PSX.Output.PNG.Color_RGBA32, Pix.all, PNG_Out.all, Used, St);
      Assert (St = Ok, "Compressed PNG encode must succeed");
      Assert (Used >= 72 and then Used <= Max_Sz, "PNG size within bounds");
      Assert (PNG_Out (0) = 137 and then PNG_Out (1) = 80 and then PNG_Out (2) = 78 and then PNG_Out (3) = 71,
              "Valid PNG 8-byte signature");
      --  Must achieve strong compression (< 15% of raw 64 KB RGBA payload!)
      Assert (Used < Raw_Pix / 6,
              "Compressed PNG must shrink structured RGBA image by > 6x (got"
              & Natural'Image (Used) & " vs raw" & Natural'Image (Raw_Pix) & ")");
      PSX.IO.Files.Free_Bytes (Pix);
      PSX.IO.Files.Free_Bytes (PNG_Out);

      --  High-entropy pseudo-random RGB24 image must stay <= Max_Encoded_Size (clean fallback)
      declare
         RW     : constant PSX.Image.Image_Dim := 64;
         RH     : constant PSX.Image.Image_Dim := 64;
         R_Pix  : PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. RW * RH * 3 - 1);
         R_Max  : constant Positive := PSX.Output.PNG.Max_Encoded_Size (RW, RH, PSX.Output.PNG.Color_RGB24);
         R_Out  : PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. R_Max - 1);
         Seed   : U32 := 16#1234_5678#;
         R_Used : Natural := 0;
      begin
         for I in R_Pix'Range loop
            Seed := Seed * 1664525 + 1013904223;
            R_Pix (I) := U8 (Shift_Right (Seed, 24) and 16#FF#);
         end loop;
         PSX.Output.PNG.Encode (RW, RH, PSX.Output.PNG.Color_RGB24, R_Pix.all, R_Out.all, R_Used, St);
         Assert (St = Ok and then R_Used <= R_Max and then R_Used > 64,
                 "Incompressible PNG must cleanly fall back within Max_Encoded_Size");
         PSX.IO.Files.Free_Bytes (R_Pix);
         PSX.IO.Files.Free_Bytes (R_Out);
      end;
   end Test_Compressed_PNG_Ratio_And_Fallback;

   procedure Test_On_Disc_SPU_VAG_Scan_Preview_And_WAV (T : in out Fixture) is
      pragma Unreferenced (T);
      Test_Dir  : constant String := "obj/test_phase7_spu";
      Disc_Path : constant String := Test_Dir & "/spu_disc.bin";
      Out_Dir   : constant String := Test_Dir & "/out";
      F         : Ada.Streams.Stream_IO.File_Type;
      Sec_Pay   : Byte_Array (0 .. 2047) := (others => 0);
      Cat       : PSX.IO.Index_File.Disc_Catalog;
      St        : Status_Code;
   begin
      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
      Ada.Directories.Create_Path (Out_Dir);

      --  Embed a valid VAGp sound at offset 64 inside LBA 5 (64 bytes of SPU blocks = 4 blocks)
      PSX.Endian.Write_U32_BE (Sec_Pay, 64, PSX.Audio.SPU.VAG_Magic_BE);
      PSX.Endian.Write_U32_BE (Sec_Pay, 68, 3);        -- Version 3
      PSX.Endian.Write_U32_BE (Sec_Pay, 76, 64);       -- Data_Size = 64 bytes (4 blocks)
      PSX.Endian.Write_U32_BE (Sec_Pay, 80, 22050);    -- 22050 Hz
      Sec_Pay (64 + 30) := 1;                          -- Mono
      declare
         Name : constant String := "LASER_SFX";
      begin
         for K in Name'Range loop
            Sec_Pay (64 + 32 + (K - Name'First)) := Character'Pos (Name (K));
         end loop;
      end;
      --  4 SPU blocks starting at 64 + 48 = 112 with loop start on block 1 and loop repeat+end on block 3
      Sec_Pay (112 + 0) := 16#0C#; Sec_Pay (112 + 1) := 16#00#; Sec_Pay (112 + 2) := 16#21#;
      Sec_Pay (128 + 0) := 16#0C#; Sec_Pay (128 + 1) := 16#04#; Sec_Pay (128 + 2) := 16#32#; -- loop start
      Sec_Pay (144 + 0) := 16#0C#; Sec_Pay (144 + 1) := 16#00#; Sec_Pay (144 + 2) := 16#14#;
      Sec_Pay (160 + 0) := 16#0C#; Sec_Pay (160 + 1) := 16#03#; Sec_Pay (160 + 2) := 16#11#; -- loop end+repeat

      Ada.Streams.Stream_IO.Create (F, Ada.Streams.Stream_IO.Out_File, Disc_Path);
      for LBA in 0 .. 9 loop
         if LBA = 5 then
            Write_Raw_Mode2_Sector (F, LBA, False, 16#08#, 0, 0, 0, Sec_Pay);
         else
            declare
               Zero_P : constant Byte_Array (0 .. 2047) := (others => 0);
            begin
               Write_Raw_Mode2_Sector (F, LBA, False, 16#08#, 0, 0, 0, Zero_P);
            end;
         end if;
      end loop;
      Ada.Streams.Stream_IO.Close (F);

      PSX.App.Controller.Scan_Disc (Disc_Path, Cat, Status => St);
      Assert (St = Ok, "Scan of SPU disc must succeed");

      declare
         Found_SPU : Boolean := False;
         SPU_It    : PSX.Index.Disc_Item;
      begin
         for It of Cat.Items loop
            if It.Kind = PSX.Index.Kind_Audio_SPU then
               SPU_It    := It;
               Found_SPU := True;
               exit;
            end if;
         end loop;
         Assert (Found_SPU, "Scanner must discover on-disc VAGp as Kind_Audio_SPU");
         Assert (PSX.IO.Index_File.Item_Display_Name (SPU_It) = "LASER_SFX",
                 "Discovered SPU item must preserve embedded VAG name");
         Assert (SPU_It.Sample_Rate = 22050 and then SPU_It.Channels = 1,
                 "Discovered SPU item must preserve sample rate & channels");

         --  Preview SPU audio from disc
         declare
            Rate : PSX.Audio.Sample_Rate_Hz;
            Ch   : PSX.Audio.Channel_Count;
            PCM  : PSX.App.Controller.PCM_Array_Access := null;
            Cnt  : Natural := 0;
         begin
            PSX.App.Controller.Preview_Audio_From_Disc (Disc_Path, SPU_It, Rate, Ch, PCM, Cnt, St);
            Assert (St = Ok and then Rate = 22050 and then Ch = 1 and then Cnt = 112 and then PCM /= null,
                    "SPU audio preview must decode 4 blocks (112 samples) at 22050 Hz");
            PSX.App.Controller.Free_PCM (PCM);
         end;

         --  Extract SPU item -> WAV with RIFF smpl loop chunk
         declare
            Opts     : PSX.App.Controller.Export_Options;
            WAV_Path : constant String :=
              Out_Dir & "/item_000" & Character'Val (Character'Pos ('0') + SPU_It.ID)
              & "_LASER_SFX.wav";
            WAV_Data : PSX.IO.Files.Byte_Array_Access := null;
            Has_Smpl : Boolean := False;
         begin
            PSX.App.Controller.Extract_Item (Disc_Path, SPU_It, Out_Dir, Opts, Status => St);
            Assert (St = Ok and then Ada.Directories.Exists (WAV_Path),
                    "SPU extraction must create WAV file");
            PSX.IO.Files.Read_Entire_File (WAV_Path, WAV_Data, St);
            Assert (St = Ok and then WAV_Data /= null and then WAV_Data'Length > 60,
                    "SPU WAV must be readable");
            for I in 0 .. WAV_Data'Length - 4 loop
               if WAV_Data (I) = Character'Pos ('s')
                 and then WAV_Data (I + 1) = Character'Pos ('m')
                 and then WAV_Data (I + 2) = Character'Pos ('p')
                 and then WAV_Data (I + 3) = Character'Pos ('l')
               then
                  Has_Smpl := True;
                  exit;
               end if;
            end loop;
            Assert (Has_Smpl, "SPU WAV must include RIFF smpl loop chunk");
            PSX.IO.Files.Free_Bytes (WAV_Data);
         end;
      end;

      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
   end Test_On_Disc_SPU_VAG_Scan_Preview_And_WAV;

   procedure Test_Catalog_Truncation_And_Portable_Idx (T : in out Fixture) is
      pragma Unreferenced (T);
      Pipe   : PSX.Index.Claim_Pipeline;
      Small  : PSX.Index.Disc_Item_Array (0 .. 1);
      Count  : Natural := 0;
      Raw    : Byte_Array (0 .. 2047) := (others => 0);
      TIM    : Byte_Array (0 .. 255)  := (others => 0);
      TIM_L  : Natural := 0;
      Parsed : PSX.CD.Parsed_Sector;
   begin
      PSX.Index.Init_Pipeline (Pipe);
      Build_Two_Palette_TIM (TIM, TIM_L);
      --  Place 4 TIM images in one 2048-byte sector (offsets 0, 256, 512, 768)
      for K in 0 .. 3 loop
         for I in 0 .. TIM_L - 1 loop
            Raw (K * 256 + I) := TIM (I);
         end loop;
      end loop;
      Parsed.Mode        := PSX.CD.Mode_2_Form_1;
      Parsed.Data_Offset := 0;
      Parsed.Data_Length := 2048;

      PSX.Index.Feed_Sector (Pipe, 10, Parsed, Raw, Small, Count);
      Assert (Count = 2, "Small 2-slot catalog must cap at 2 items");
      Assert (Pipe.Truncated_Count = 2, "Pipeline must count 2 truncated items instead of silently dropping");

      --  Portable .idx relative fallback test
      declare
         Test_Dir : constant String := "obj/test_phase7_idx";
         Idx_Path : constant String := Test_Dir & "/game.idx";
         Sib_Disc : constant String := Test_Dir & "/moved_game.bin";
         Cat_Out  : PSX.IO.Index_File.Disc_Catalog;
         Cat_In   : PSX.IO.Index_File.Disc_Catalog;
         St       : Status_Code;
      begin
         if Ada.Directories.Exists (Test_Dir) then
            Ada.Directories.Delete_Tree (Test_Dir);
         end if;
         Ada.Directories.Create_Path (Test_Dir);

         PSX.IO.Files.Write_Entire_File (Sib_Disc, (0 .. 15 => 0), St);
         Assert (St = Ok, "Create sibling disc placeholder");

         Cat_Out.Disc_Path       := To_Unbounded_String ("Z:\nonexistent_old_drive\folder\moved_game.bin");
         Cat_Out.Volume_ID       := To_Unbounded_String ("TEST_VOL");
         Cat_Out.Total_Sectors   := 100;
         Cat_Out.Truncated_Items := 7;
         PSX.IO.Index_File.Save_Index (Idx_Path, Cat_Out, St);
         Assert (St = Ok, "Save_Index must succeed");

         PSX.IO.Index_File.Load_Index (Idx_Path, Cat_In, St);
         Assert (St = Ok, "Load_Index must succeed");
         Assert (Cat_In.Truncated_Items = 7, "Truncated_Items must round-trip through .idx");
         Assert (Ada.Directories.Exists (To_String (Cat_In.Disc_Path)),
                 "Load_Index must fall back to sibling disc path when stored path moved");

         if Ada.Directories.Exists (Test_Dir) then
            Ada.Directories.Delete_Tree (Test_Dir);
         end if;
      end;
   end Test_Catalog_Truncation_And_Portable_Idx;

   procedure Test_Video_O1_Frame_Index_And_Audio_Preview (T : in out Fixture) is
      pragma Unreferenced (T);
      Test_Dir  : constant String := "obj/test_phase7_vid";
      Disc_Path : constant String := Test_Dir & "/vid3.bin";
      F         : Ada.Streams.Stream_IO.File_Type;
      STR_Sec   : Byte_Array (0 .. 2047) := (others => 0);
      XA_Sec    : Byte_Array (0 .. 2323) := (others => 0);
      BS_Tmp    : Byte_Array (0 .. 2047);
      BS_Len    : Natural;
      Cat       : PSX.IO.Index_File.Disc_Catalog;
      St        : Status_Code;
   begin
      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
      Ada.Directories.Create_Path (Test_Dir);

      for SG in 0 .. 17 loop
         XA_Sec (SG * 128 + 16) := 16#22#;
      end loop;

      Ada.Streams.Stream_IO.Create (F, Ada.Streams.Stream_IO.Out_File, Disc_Path);
      for LBA in 0 .. 9 loop
         declare
            Zero_P : constant Byte_Array (0 .. 2047) := (others => 0);
         begin
            Write_Raw_Mode2_Sector (F, LBA, False, 16#08#, 0, 0, 0, Zero_P);
         end;
      end loop;

      --  3 distinct solid-color 160x112 frames interleaved with XA audio
      for Fr in 0 .. 2 loop
         Build_Solid_BS_V2 (10, 7, 16, -20 + Fr * 20, BS_Tmp, BS_Len);
         STR_Sec := (others => 0);
         PSX.Endian.Write_U32_LE (STR_Sec, 0, PSX.Video.STR.STR_Magic_LE);
         PSX.Endian.Write_U16_LE (STR_Sec, 4, 0);
         PSX.Endian.Write_U16_LE (STR_Sec, 6, 1);
         PSX.Endian.Write_U32_LE (STR_Sec, 8, U32 (Fr + 1));
         PSX.Endian.Write_U32_LE (STR_Sec, 12, U32 (BS_Len));
         PSX.Endian.Write_U16_LE (STR_Sec, 16, 160);
         PSX.Endian.Write_U16_LE (STR_Sec, 18, 112);
         PSX.Endian.Write_U16_LE (STR_Sec, 20, 16);
         PSX.Endian.Write_U16_LE (STR_Sec, 22, PSX.Video.BS.BS_Magic);
         PSX.Endian.Write_U16_LE (STR_Sec, 24, 1);
         PSX.Endian.Write_U16_LE (STR_Sec, 26, 2);
         for I in 0 .. BS_Len - 1 loop
            STR_Sec (32 + I) := BS_Tmp (I);
         end loop;
         Write_Raw_Mode2_Sector (F, 10 + Fr * 2, False, 16#0A#, 0, 1, 0, STR_Sec);
         Write_Raw_Mode2_Sector (F, 11 + Fr * 2, True, 16#64#, 16#01#, 1, 0, XA_Sec);
      end loop;
      Ada.Streams.Stream_IO.Close (F);

      PSX.App.Controller.Scan_Disc (Disc_Path, Cat, Status => St);
      Assert (St = Ok, "Scan 3-frame video disc must succeed (" & Status_Code'Image (St)
              & " / " & PSX.IO.Diag.Last_Internal_Fault & ")");

      declare
         Vid_It : PSX.Index.Disc_Item;
         Found  : Boolean := False;
         F_Idx  : PSX.App.Controller.Video_Frame_Index;
         W1, H1, W2, H2 : Natural;
         RGB1, RGB2     : PSX.IO.Files.Byte_Array_Access := null;
         Rate : PSX.Audio.Sample_Rate_Hz;
         Ch   : PSX.Audio.Channel_Count;
         PCM  : PSX.App.Controller.PCM_Array_Access := null;
         Cnt  : Natural := 0;
      begin
         for It of Cat.Items loop
            if It.Kind = PSX.Index.Kind_Video_STR then
               Vid_It := It;
               Found  := True;
               exit;
            end if;
         end loop;
         Assert (Found, "Must locate STR video item");

         PSX.App.Controller.Build_Video_Frame_Index (Disc_Path, Vid_It, F_Idx, St);
         Assert (St = Ok and then Natural (F_Idx.Frame_Sectors.Length) = 3,
                 "O(1) Video_Frame_Index must find all 3 frame start sectors");

         --  Compare frame 2 decoded via O(1) sector seek vs linear scan
         PSX.App.Controller.Preview_Video_Frame_At_Sector
           (Disc_Path, Vid_It, F_Idx.Frame_Sectors.Element (2),
            PSX.Video.Chroma_Nearest, W1, H1, RGB1, St);
         Assert (St = Ok and then W1 = 160 and then H1 = 112 and then RGB1 /= null,
                 "O(1) frame decode must succeed");

         PSX.App.Controller.Preview_Video_Frame_From_Disc
           (Disc_Path, Vid_It, 2, PSX.Video.Chroma_Nearest, W2, H2, RGB2, St);
         Assert (St = Ok and then W2 = W1 and then H2 = H1 and then RGB2 /= null,
                 "Linear frame decode must succeed");
         Assert (RGB1.all = RGB2.all, "O(1) sector seek must match linear frame decode bit-for-bit");
         PSX.IO.Files.Free_Bytes (RGB1);
         PSX.IO.Files.Free_Bytes (RGB2);

         --  Reuse a single open Disc_Reader across multiple enhanced frames
         declare
            D    : PSX.IO.Disc.Disc_Reader;
            Enh  : PSX.Video.Enhance.Video_Enhance_Options := PSX.Video.Enhance.Default_Video_Enhance;
            WE   : Natural := 0;
            HE   : Natural := 0;
            RGBE : PSX.IO.Files.Byte_Array_Access := null;
         begin
            Enh.Deblock := True;
            Enh.Sharpen := True;
            Enh.Scale   := PSX.Video.Enhance.Scale_2x;
            PSX.IO.Disc.Open (D, Disc_Path, St);
            Assert (St = Ok and then PSX.IO.Disc.Is_Open (D), "Persistent Disc_Reader must open");
            for F_K in 0 .. 2 loop
               PSX.App.Controller.Preview_Video_Frame_At_Sector_With_Disc
                 (D, Vid_It, F_Idx.Frame_Sectors.Element (F_K),
                  PSX.Video.Chroma_Bilinear, WE, HE, RGBE, St, Enh);
               Assert (St = Ok and then WE = 320 and then HE = 224 and then RGBE /= null,
                       "Persistent Disc_Reader enhanced 2x frame decode must succeed");
               PSX.IO.Files.Free_Bytes (RGBE);
            end loop;
            PSX.IO.Disc.Close (D);
         end;

         --  Video interleaved audio preview
         PSX.App.Controller.Preview_Video_Audio_From_Disc (Disc_Path, Vid_It, Rate, Ch, PCM, Cnt, St);
         Assert (St = Ok and then Rate = 37800 and then Ch = 2 and then Cnt > 0 and then PCM /= null,
                 "Video audio preview must decode interleaved XA audio");

         --  Verify single-pass bulk Index_And_Decode_Video_Audio_With_Disc matches both
         --  Build_Video_Frame_Index and Preview_Video_Audio_From_Disc bit-for-bit, and aborts cleanly.
         declare
            D       : PSX.IO.Disc.Disc_Reader;
            Idx_C   : PSX.App.Controller.Video_Frame_Index;
            Rate_C  : PSX.Audio.Sample_Rate_Hz;
            Ch_C    : PSX.Audio.Channel_Count;
            PCM_C   : PSX.App.Controller.PCM_Array_Access := null;
            Cnt_C   : Natural := 0;
            St_C    : Status_Code;
         begin
            PSX.IO.Disc.Open (D, Disc_Path, St_C);
            Assert (St_C = Ok, "Open disc for combined single-pass test");

            PSX.App.Controller.Index_And_Decode_Video_Audio_With_Disc
              (D, Vid_It, Idx_C, Rate_C, Ch_C, PCM_C, Cnt_C, St_C);
            Assert (St_C = Ok and then Natural (Idx_C.Frame_Sectors.Length) = Natural (F_Idx.Frame_Sectors.Length),
                    "Single-pass bulk indexer must match Build_Video_Frame_Index length");
            for K in 0 .. Natural (F_Idx.Frame_Sectors.Length) - 1 loop
               Assert (Idx_C.Frame_Sectors.Element (K) = F_Idx.Frame_Sectors.Element (K),
                       "Single-pass bulk indexer must match frame start sectors");
            end loop;
            Assert (Rate_C = Rate and then Ch_C = Ch and then Cnt_C = Cnt and then PCM_C /= null,
                    "Single-pass bulk audio must match sample rate, channels, and sample count");
            Assert (PCM_C (0 .. Cnt_C - 1) = PCM (0 .. Cnt - 1),
                    "Single-pass bulk audio must match Preview_Video_Audio_From_Disc bit-for-bit");
            PSX.App.Controller.Free_PCM (PCM_C);

            PSX.App.Controller.Index_And_Decode_Video_Audio_With_Disc
              (D, Vid_It, Idx_C, Rate_C, Ch_C, PCM_C, Cnt_C, St_C,
               Should_Abort => Always_Abort'Access);
            Assert (St_C = Cancelled and then Idx_C.Frame_Sectors.Is_Empty
                    and then PCM_C = null and then Cnt_C = 0,
                    "Single-pass bulk loader must honor Should_Abort cleanly");
            PSX.IO.Disc.Close (D);
         end;

         PSX.App.Controller.Free_PCM (PCM);
      end;

      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
   end Test_Video_O1_Frame_Index_And_Audio_Preview;

   procedure Test_Export_Options_And_Standalone_Preview (T : in out Fixture) is
      pragma Unreferenced (T);
      Test_Dir  : constant String := "obj/test_phase7_opts";
      Disc_Path : constant String := Test_Dir & "/tim_disc.bin";
      TIM_File  : constant String := Test_Dir & "/sprite.tim";
      Out_Dir   : constant String := Test_Dir & "/out";
      F         : Ada.Streams.Stream_IO.File_Type;
      TIM_Buf   : Byte_Array (0 .. 255) := (others => 0);
      TIM_Len   : Natural := 0;
      Sec_Pay   : Byte_Array (0 .. 2047) := (others => 0);
      Cat       : PSX.IO.Index_File.Disc_Catalog;
      St        : Status_Code;
   begin
      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
      Ada.Directories.Create_Path (Out_Dir);

      Build_Two_Palette_TIM (TIM_Buf, TIM_Len);
      PSX.IO.Files.Write_Entire_File (TIM_File, TIM_Buf (0 .. TIM_Len - 1), St);
      Assert (St = Ok, "Write standalone TIM");

      for I in 0 .. TIM_Len - 1 loop
         Sec_Pay (I) := TIM_Buf (I);
      end loop;
      Ada.Streams.Stream_IO.Create (F, Ada.Streams.Stream_IO.Out_File, Disc_Path);
      Write_Raw_Mode2_Sector (F, 0, False, 16#08#, 0, 0, 0, Sec_Pay);
      Ada.Streams.Stream_IO.Close (F);

      PSX.App.Controller.Scan_Disc (Disc_Path, Cat, Status => St);
      Assert (St = Ok and then not Cat.Items.Is_Empty, "Scan TIM disc must succeed");

      declare
         TIM_It : constant PSX.Index.Disc_Item := Cat.Items.First_Element;
         Opts   : PSX.App.Controller.Export_Options;
         P0_Path : constant String :=
           Out_Dir & "/DATA/GFX/item_000" & Character'Val (Character'Pos ('0') + TIM_It.ID)
           & "_TIM_IMAGE_p00.png";
         P1_Path : constant String :=
           Out_Dir & "/DATA/GFX/item_000" & Character'Val (Character'Pos ('0') + TIM_It.ID)
           & "_TIM_IMAGE_p01.png";
      begin
         Opts.All_Palettes  := True;
         Opts.Preserve_Tree := True;
         PSX.App.Controller.Extract_Item
           (Disc_Path, TIM_It, Out_Dir, Opts, Status => St,
            Parent_Path => "/../../DATA/GFX/HERO.BIN");
         Assert (St = Ok, "All_Palettes + Preserve_Tree extract must succeed");
         Assert (Ada.Directories.Exists (P0_Path) and then Ada.Directories.Exists (P1_Path),
                 "Must export both _p00 and _p01 safely inside sanitized DATA/GFX subtree");

         --  Skip_Existing test: replace _p00 with 3-byte sentinel and verify it is preserved
         PSX.IO.Files.Write_Entire_File (P0_Path, (0 => 1, 1 => 2, 2 => 3), St);
         Opts.Skip_Existing := True;
         PSX.App.Controller.Extract_Item
           (Disc_Path, TIM_It, Out_Dir, Opts, Status => St,
            Parent_Path => "/../../DATA/GFX/HERO.BIN");
         Assert (St = Ok and then Natural (Ada.Directories.Size (P0_Path)) = 3,
                 "Skip_Existing must leave existing output untouched");
      end;

      --  Standalone preview test
      declare
         M_Kind : PSX.App.Controller.Standalone_Media_Kind;
         W, H   : Natural;
         Pals   : Positive;
         RGBA   : PSX.IO.Files.Byte_Array_Access := null;
         Rate   : PSX.Audio.Sample_Rate_Hz;
         Ch     : PSX.Audio.Channel_Count;
         PCM    : PSX.App.Controller.PCM_Array_Access := null;
         Cnt    : Natural;
      begin
         PSX.App.Controller.Preview_Standalone_File
           (File_Path    => TIM_File,
            Palette_Idx  => 1,
            Alpha        => PSX.Image.Alpha_PSX_Transparency,
            Chroma       => PSX.Video.Chroma_Nearest,
            Video_Enh    => PSX.Video.Enhance.Default_Video_Enhance,
            Audio_Enh    => PSX.Audio.Enhance.Default_Audio_Enhance,
            Media_Kind   => M_Kind,
            Width        => W,
            Height       => H,
            Palettes     => Pals,
            RGBA_Out     => RGBA,
            Sample_Rate  => Rate,
            Channels     => Ch,
            PCM_Out      => PCM,
            Sample_Count => Cnt,
            Status       => St);
         Assert (St = Ok and then M_Kind = PSX.App.Controller.Standalone_Image_TIM
                 and then W = 8 and then H = 8 and then Pals = 2 and then RGBA /= null,
                 "Preview_Standalone_File must decode multi-palette TIM");
         --  Pixel 0 has index 0 (transparent alpha = 0), pixel 1 has palette 1 green (G = 255, A = 255)
         Assert (RGBA (3) = 0 and then RGBA (5) = 255 and then RGBA (7) = 255,
                 "Standalone TIM preview must decode selected palette & alpha accurately");
         PSX.IO.Files.Free_Bytes (RGBA);
         PSX.App.Controller.Free_PCM (PCM);
      end;

      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
   end Test_Export_Options_And_Standalone_Preview;

   procedure Test_ISO_DAG_Bomb_And_Boundary_Diag (T : in out Fixture) is
      pragma Unreferenced (T);
      use type Ada.Real_Time.Time;
      use type Ada.Real_Time.Time_Span;

      Test_Dir : constant String := "obj/test_phase7_dag";
      ISO_Path : constant String := Test_Dir & "/dag_bomb.iso";
      Total_S  : constant Positive := 28;
      Disc_Img : Byte_Array (0 .. Total_S * 2048 - 1) := (others => 0);

      procedure Write_Dir_Entry
        (Sec_LBA : Natural;
         Pos     : in out Natural;
         Target  : U32;
         Size_B  : U32;
         Is_Dir  : Boolean;
         Name    : String)
      is
         Base    : constant Natural := Sec_LBA * 2048 + Pos;
         Rec_Len : constant Natural := 33 + Name'Length + (if Name'Length mod 2 = 0 then 1 else 0);
      begin
         Disc_Img (Base) := U8 (Rec_Len);
         PSX.Endian.Write_U32_LE (Disc_Img, Base + 2, Target);
         PSX.Endian.Write_U32_LE (Disc_Img, Base + 10, Size_B);
         Disc_Img (Base + 25) := (if Is_Dir then 16#02# else 16#00#);
         Disc_Img (Base + 32) := U8 (Name'Length);
         for I in 0 .. Name'Length - 1 loop
            Disc_Img (Base + 33 + I) := U8 (Character'Pos (Name (Name'First + I)));
         end loop;
         Pos := Pos + Rec_Len;
      end Write_Dir_Entry;

      Cat : PSX.IO.Index_File.Disc_Catalog;
      St  : Status_Code;
      T0  : Ada.Real_Time.Time;
      Elapsed_Ms : Duration;
   begin
      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
      Ada.Directories.Create_Path (Test_Dir);

      --  Sector 16: ISO-9660 Primary Volume Descriptor pointing to Root Dir at LBA 18
      Disc_Img (16 * 2048 + 0) := 1;
      Disc_Img (16 * 2048 + 1) := U8 (Character'Pos ('C'));
      Disc_Img (16 * 2048 + 2) := U8 (Character'Pos ('D'));
      Disc_Img (16 * 2048 + 3) := U8 (Character'Pos ('0'));
      Disc_Img (16 * 2048 + 4) := U8 (Character'Pos ('0'));
      Disc_Img (16 * 2048 + 5) := U8 (Character'Pos ('1'));
      Disc_Img (16 * 2048 + 6) := 1;
      PSX.Endian.Write_U32_LE (Disc_Img, 16 * 2048 + 80, U32 (Total_S));
      PSX.Endian.Write_U32_LE (Disc_Img, 16 * 2048 + 158, 18);
      PSX.Endian.Write_U32_LE (Disc_Img, 16 * 2048 + 166, 2048);

      --  Construct an 8-level diamond DAG (LBAs 18 .. 25): each directory has 40
      --  subdirectory entries all pointing to the next level (40^7 = 1.63e11 paths
      --  without visited-LBA deduplication / visit budget), ending in 1 file at LBA 27.
      for Lvl in 18 .. 24 loop
         declare
            P : Natural := 0;
         begin
            for E in 1 .. 40 loop
               declare
                  D_Name : constant String :=
                    "D" & Character'Val (Character'Pos ('A') + (E / 10))
                        & Character'Val (Character'Pos ('0') + (E mod 10));
               begin
                  Write_Dir_Entry (Lvl, P, U32 (Lvl + 1), 2048, True, D_Name);
               end;
            end loop;
         end;
      end loop;

      declare
         P_Leaf : Natural := 0;
      begin
         Write_Dir_Entry (25, P_Leaf, 27, 2048, False, "LEAF.BIN;1");
      end;

      PSX.IO.Files.Write_Entire_File (ISO_Path, Disc_Img, St);
      Assert (St = Ok, "Must write synthetic DAG ISO image");

      T0 := Ada.Real_Time.Clock;
      PSX.App.Controller.Scan_Disc (ISO_Path, Cat, Status => St);
      Elapsed_Ms := Ada.Real_Time.To_Duration (Ada.Real_Time.Clock - T0) * 1000.0;

      Assert (St = Ok, "DAG ISO scan must succeed cleanly");
      Assert (Elapsed_Ms < 1000.0, "DAG ISO scan must terminate in < 1s");
      Assert (Natural (Cat.Items.Length) = 1,
              "DAG ISO deduplication must emit leaf file exactly once");

      --  Verify PSX.IO.Diag boundary exception classification (F-02)
      PSX.IO.Diag.Clear_Internal_Faults;
      begin
         raise Constraint_Error with "synthetic logic fault";
      exception
         when E : others =>
            St := PSX.IO.Diag.Classify_Boundary_Exception (E, "Test_Diag");
      end;
      Assert (St = Internal_Error,
              "Non-IO exception must map to Internal_Error, not IO_Error");
      Assert (PSX.IO.Diag.Internal_Fault_Count = 1
              and then PSX.IO.Diag.Last_Internal_Fault'Length > 0,
              "Fault register must record internal exception details");
      PSX.IO.Diag.Clear_Internal_Faults;

      if Ada.Directories.Exists (Test_Dir) then
         Ada.Directories.Delete_Tree (Test_Dir);
      end if;
   end Test_ISO_DAG_Bomb_And_Boundary_Diag;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Result : constant AUnit.Test_Suites.Access_Test_Suite := AUnit.Test_Suites.New_Suite;
   begin
      Result.Add_Test (Caller.Create ("Phase 7: Pure-SPARK Compressed PNG Ratio & Fallback",
                                      Test_Compressed_PNG_Ratio_And_Fallback'Access));
      Result.Add_Test (Caller.Create ("Phase 7: On-Disc SPU VAG Scan, Preview & WAV Loop",
                                      Test_On_Disc_SPU_VAG_Scan_Preview_And_WAV'Access));
      Result.Add_Test (Caller.Create ("Phase 7: Catalog Truncation Counter & Portable .idx Fallback",
                                      Test_Catalog_Truncation_And_Portable_Idx'Access));
      Result.Add_Test (Caller.Create ("Phase 7: O(1) Video Frame Index & Interleaved Audio Preview",
                                      Test_Video_O1_Frame_Index_And_Audio_Preview'Access));
      Result.Add_Test (Caller.Create ("Phase 7: All-Palettes, Preserve-Tree, Skip-Existing & Standalone Preview",
                                      Test_Export_Options_And_Standalone_Preview'Access));
      Result.Add_Test (Caller.Create ("Phase 7: ISO-9660 DAG Bomb Budget & Boundary Fault Classification",
                                      Test_ISO_DAG_Bomb_And_Boundary_Diag'Access));
      return Result;
   end Suite;

end Test_Phase7;
