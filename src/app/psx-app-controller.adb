with Ada.Directories;
with Ada.Streams;
with Ada.Streams.Stream_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Characters.Handling;
with Ada.Unchecked_Deallocation;
with PSX.Endian;
with PSX.CD;
with PSX.Audio.XA;
with PSX.Audio.SPU;
with PSX.Image.TIM;
with PSX.Video.BS;
with PSX.Video.STR;
with PSX.Video.Variants;
with PSX.Output.BMP;
with PSX.Output.PNG;
with PSX.Output.AVI;
with PSX.IO.CUE;
with PSX.IO.Disc;
with PSX.Concurrency.Scan_Pipe;
with PSX.Concurrency.Video_Pipe;
with PSX.Concurrency.Batch_Pool;

package body PSX.App.Controller is

   use Ada.Strings;
   use Ada.Strings.Fixed;
   use type PSX.Index.Item_Kind;
   use type PSX.IO.Files.Byte_Array_Access;
   use type PSX.Video.Variants.Variant_Sector_Kind;
   use type PSX.Concurrency.Cancel_Token_Access;
   use type PSX.Concurrency.Progress_Monitor_Access;

   procedure Dealloc_PCM is new Ada.Unchecked_Deallocation (I16_Array, PCM_Array_Access);

   procedure Free_PCM (Ptr : in out PCM_Array_Access) is
   begin
      if Ptr /= null then
         Dealloc_PCM (Ptr);
      end if;
   end Free_PCM;

   function Zero_Pad (N : Natural; Width : Positive) return String is
      S : constant String := Trim (Natural'Image (N), Both);
   begin
      if S'Length >= Width then
         return S;
      else
         return (1 .. Width - S'Length => '0') & S;
      end if;
   end Zero_Pad;

   function Sanitize_Name (S : String) return String is
      R : String := S;
   begin
      for I in R'Range loop
         if R (I) in '/' | '\' | ':' | '*' | '?' | '"' | '<' | '>' | '|' | ' ' then
            R (I) := '_';
         end if;
      end loop;
      return R;
   end Sanitize_Name;

   function Make_Item_Base_Path (Out_Dir : String; Item : PSX.Index.Disc_Item) return String is
      Base : constant String :=
        "item_" & Zero_Pad (Item.ID, 4) & "_"
        & Sanitize_Name (PSX.IO.Index_File.Item_Display_Name (Item));
   begin
      return Ada.Directories.Compose (Out_Dir, Base);
   end Make_Item_Base_Path;

   procedure Write_RGBA_Image
     (Path   : String;
      Width  : PSX.Image.Image_Dim;
      Height : PSX.Image.Image_Dim;
      RGBA   : Byte_Array;
      Fmt    : Image_Output_Format;
      Status : out Status_Code)
   is
      Buf  : PSX.IO.Files.Byte_Array_Access := null;
      Used : Natural := 0;
   begin
      case Fmt is
         when Image_PNG =>
            Buf := new Byte_Array
              (0 .. PSX.Output.PNG.Max_Encoded_Size (Width, Height, PSX.Output.PNG.Color_RGBA32) - 1);
            PSX.Output.PNG.Encode
              (Width, Height, PSX.Output.PNG.Color_RGBA32, RGBA, Buf.all, Used, Status);
         when Image_BMP =>
            Buf := new Byte_Array (0 .. PSX.Output.BMP.Encoded_Size_32 (Width, Height) - 1);
            PSX.Output.BMP.Encode_RGBA (Width, Height, RGBA, Buf.all, Used, Status);
      end case;

      if Status = Ok and then Used > 0 then
         PSX.IO.Files.Write_Entire_File (Path, Buf (0 .. Used - 1), Status);
      end if;
      PSX.IO.Files.Free_Bytes (Buf);
   end Write_RGBA_Image;

   procedure Write_RGB_Image
     (Path   : String;
      Width  : PSX.Image.Image_Dim;
      Height : PSX.Image.Image_Dim;
      RGB    : Byte_Array;
      Fmt    : Image_Output_Format;
      Status : out Status_Code)
   is
      Buf  : PSX.IO.Files.Byte_Array_Access := null;
      Used : Natural := 0;
   begin
      case Fmt is
         when Image_PNG =>
            Buf := new Byte_Array
              (0 .. PSX.Output.PNG.Max_Encoded_Size (Width, Height, PSX.Output.PNG.Color_RGB24) - 1);
            PSX.Output.PNG.Encode
              (Width, Height, PSX.Output.PNG.Color_RGB24, RGB, Buf.all, Used, Status);
         when Image_BMP =>
            Buf := new Byte_Array (0 .. PSX.Output.BMP.Encoded_Size_24 (Width, Height) - 1);
            PSX.Output.BMP.Encode_RGB (Width, Height, RGB, Buf.all, Used, Status);
      end case;

      if Status = Ok and then Used > 0 then
         PSX.IO.Files.Write_Entire_File (Path, Buf (0 .. Used - 1), Status);
      end if;
      PSX.IO.Files.Free_Bytes (Buf);
   end Write_RGB_Image;

   procedure Apply_Video_Enhance_Buffer
     (RGB_Ptr : in out PSX.IO.Files.Byte_Array_Access;
      Width   : in out Natural;
      Height  : in out Natural;
      Opts    : PSX.Video.Enhance.Video_Enhance_Options)
   is
   begin
      if RGB_Ptr = null
        or else not PSX.Video.Enhance.Is_Enabled (Opts)
        or else Width < 16 or else Width > PSX.Video.Max_Video_Width
        or else Height < 16 or else Height > PSX.Video.Max_Video_Height
      then
         return;
      end if;

      declare
         Src_W   : constant PSX.Video.Video_Width  := Width;
         Src_H   : constant PSX.Video.Video_Height := Height;
         Out_W   : constant PSX.Image.Image_Dim    :=
           PSX.Video.Enhance.Output_Width (Src_W, Opts.Scale);
         Out_H   : constant PSX.Image.Image_Dim    :=
           PSX.Video.Enhance.Output_Height (Src_H, Opts.Scale);
         Out_Len : constant Natural := Out_W * Out_H * 3;
         Work_A  : PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. Out_Len - 1);
         Work_B  : PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. Out_Len - 1);
         Out_Buf : constant PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. Out_Len - 1);
      begin
         PSX.Video.Enhance.Enhance_RGB24
           (Src_W   => Src_W,
            Src_H   => Src_H,
            Opts    => Opts,
            Src_RGB => RGB_Ptr.all,
            Work_A  => Work_A.all,
            Work_B  => Work_B.all,
            Dst_RGB => Out_Buf.all);
         PSX.IO.Files.Free_Bytes (Work_A);
         PSX.IO.Files.Free_Bytes (Work_B);
         PSX.IO.Files.Free_Bytes (RGB_Ptr);
         RGB_Ptr := Out_Buf;
         Width   := Out_W;
         Height  := Out_H;
      end;
   end Apply_Video_Enhance_Buffer;

   procedure Apply_Audio_Enhance_Buffer
     (PCM_Ptr      : in out PCM_Array_Access;
      Sample_Count : in out Natural;
      Sample_Rate  : in out PSX.Audio.Sample_Rate_Hz;
      Channels     : PSX.Audio.Channel_Count;
      Opts         : PSX.Audio.Enhance.Audio_Enhance_Options;
      Status       : out Status_Code)
   is
      Proc     : PSX.Audio.Enhance.Audio_Processor_State;
      Dst_Rate : constant PSX.Audio.Sample_Rate_Hz :=
        PSX.Audio.Enhance.Effective_Sample_Rate (Sample_Rate, Opts.Target_Rate);
      Max_Main : Natural;
      Max_Flsh : Natural;
      Main_Buf : PCM_Array_Access := null;
      Flsh_Buf : PCM_Array_Access := null;
      Out_Buf  : PCM_Array_Access := null;
      Main_Cnt : Natural := 0;
      Flsh_Cnt : Natural := 0;
      Total_C  : Natural := 0;
   begin
      Status := Ok;
      if PCM_Ptr = null or else Sample_Count = 0 or else not PSX.Audio.Enhance.Is_Enabled (Opts) then
         return;
      end if;

      PSX.Audio.Enhance.Init_Processor (Proc, Sample_Rate, Channels, Opts);
      Max_Main := PSX.Audio.Enhance.Max_Output_Samples (Sample_Count, Sample_Rate, Dst_Rate, Channels);
      Max_Flsh := PSX.Audio.Enhance.Max_Flush_Samples (Sample_Rate, Dst_Rate, Channels);

      Main_Buf := new I16_Array (0 .. Natural'Max (1, Max_Main) - 1);
      PSX.Audio.Enhance.Process_Chunk (Proc, PCM_Ptr.all, Sample_Count, Main_Buf.all, Main_Cnt, Status);
      if Status /= Ok then
         Free_PCM (Main_Buf);
         return;
      end if;

      Flsh_Buf := new I16_Array (0 .. Natural'Max (1, Max_Flsh) - 1);
      PSX.Audio.Enhance.Flush_Processor (Proc, Flsh_Buf.all, Flsh_Cnt, Status);
      if Status /= Ok then
         Free_PCM (Main_Buf);
         Free_PCM (Flsh_Buf);
         return;
      end if;

      Total_C := Main_Cnt + Flsh_Cnt;
      Out_Buf := new I16_Array (0 .. Natural'Max (1, Total_C) - 1);
      for I in 0 .. Main_Cnt - 1 loop
         Out_Buf (I) := Main_Buf (I);
      end loop;
      for I in 0 .. Flsh_Cnt - 1 loop
         Out_Buf (Main_Cnt + I) := Flsh_Buf (I);
      end loop;

      if Opts.DC_Remove and then Total_C > 0 then
         PSX.Audio.Enhance.Apply_Fade_Out (Out_Buf.all, Total_C, Channels);
      end if;

      Free_PCM (Main_Buf);
      Free_PCM (Flsh_Buf);
      Free_PCM (PCM_Ptr);
      PCM_Ptr      := Out_Buf;
      Sample_Count := Total_C;
      Sample_Rate  := Dst_Rate;
   end Apply_Audio_Enhance_Buffer;

   procedure Scan_Disc
     (Disc_Path : String;
      Catalog   : out PSX.IO.Index_File.Disc_Catalog;
      Cancel    : PSX.Concurrency.Cancel_Token_Access := null;
      Progress  : PSX.Concurrency.Progress_Monitor_Access := null;
      Status    : out Status_Code)
   is
   begin
      PSX.Concurrency.Scan_Pipe.Scan_Disc_Concurrent
        (Disc_Path => Disc_Path,
         Catalog   => Catalog,
         Cancel    => Cancel,
         Progress  => Progress,
         Status    => Status);
   end Scan_Disc;

   --  Read raw TIM bytes starting at Item.Start_Sector + Item.TIM_Offset across
   --  contiguous Mode 2 Form 1 / Mode 1 sectors.
   procedure Read_TIM_Blob_From_Disc
     (D      : in out PSX.IO.Disc.Disc_Reader;
      Item   : PSX.Index.Disc_Item;
      Blob   : out PSX.IO.Files.Byte_Array_Access;
      Status : out Status_Code)
   is
      Want_Bytes : constant Natural := Natural'Max (2048, Natural (Item.Byte_Size));
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      Filled     : Natural := 0;
      Cur_Sec    : Sector_Index := Item.Start_Sector;
      Skip       : Natural := Item.TIM_Offset;
   begin
      Blob := new Byte_Array (0 .. Want_Bytes - 1);
      Blob.all := (others => 0);

      while Filled < Want_Bytes and then Cur_Sec < PSX.IO.Disc.Total_Sectors (D) loop
         PSX.IO.Disc.Read_Sector (D, Cur_Sec, Sec_Buf, Status);
         if Status /= Ok then
            PSX.IO.Files.Free_Bytes (Blob);
            return;
         end if;
         PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
         if Parsed.Data_Length > Skip then
            declare
               Avail : constant Natural := Parsed.Data_Length - Skip;
               Take  : constant Natural := Natural'Min (Avail, Want_Bytes - Filled);
            begin
               for I in 0 .. Take - 1 loop
                  Blob (Filled + I) := Sec_Buf (Parsed.Data_Offset + Skip + I);
               end loop;
               Filled := Filled + Take;
            end;
            Skip := 0;
         else
            Skip := Skip - Parsed.Data_Length;
         end if;
         Cur_Sec := Cur_Sec + 1;
      end loop;

      Status := Ok;
   end Read_TIM_Blob_From_Disc;

   procedure Preview_TIM_From_Disc
     (Disc_Path   : String;
      Item        : PSX.Index.Disc_Item;
      Palette_Idx : Natural;
      Alpha       : PSX.Image.Alpha_Mode;
      Width       : out Natural;
      Height      : out Natural;
      Palettes    : out Positive;
      RGBA_Out    : out PSX.IO.Files.Byte_Array_Access;
      Status      : out Status_Code)
   is
      D    : PSX.IO.Disc.Disc_Reader;
      Blob : PSX.IO.Files.Byte_Array_Access := null;
      Info : PSX.Image.TIM.TIM_Info;
   begin
      Width    := 0;
      Height   := 0;
      Palettes := 1;
      RGBA_Out := null;

      PSX.IO.Disc.Open (D, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;

      Read_TIM_Blob_From_Disc (D, Item, Blob, Status);
      PSX.IO.Disc.Close (D);
      if Status /= Ok or else Blob = null then
         return;
      end if;

      PSX.Image.TIM.Parse_Header (Blob.all, 0, Info, Status);
      if Status /= Ok then
         PSX.IO.Files.Free_Bytes (Blob);
         return;
      end if;

      Width    := Info.Width;
      Height   := Info.Height;
      Palettes := PSX.Image.TIM.Palette_Count (Info);
      RGBA_Out := new Byte_Array (0 .. Info.Width * Info.Height * 4 - 1);
      PSX.Image.TIM.Decode_RGBA (Blob.all, Info, Palette_Idx, Alpha, RGBA_Out.all, Status);
      PSX.IO.Files.Free_Bytes (Blob);

      if Status /= Ok then
         PSX.IO.Files.Free_Bytes (RGBA_Out);
      end if;
   end Preview_TIM_From_Disc;

   procedure Preview_Video_Frame_From_Disc
     (Disc_Path  : String;
      Item       : PSX.Index.Disc_Item;
      Frame_Idx  : Natural;
      Chroma     : PSX.Video.Chroma_Upsample_Mode;
      Width      : out Natural;
      Height     : out Natural;
      RGB_Out    : out PSX.IO.Files.Byte_Array_Access;
      Status     : out Status_Code;
      Enhance    : PSX.Video.Enhance.Video_Enhance_Options :=
        PSX.Video.Enhance.Default_Video_Enhance)
   is
      D          : PSX.IO.Disc.Disc_Reader;
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      V_Info     : PSX.Video.Variants.Variant_Sector_Info;
      Frm_Buf    : PSX.IO.Files.Byte_Array_Access := null;
      Cur_Frame  : Natural := 0;
      Assembling : Boolean := False;
      Exp_Chunks : Positive := 1;
      Next_Chunk : Natural := 0;
      Filled     : Natural := 0;
      Active_Num : U32 := 0;
      Active_Hdr : PSX.Video.BS.BS_Header;
      Active_W   : PSX.Video.Video_Width := 320;
      Active_H   : PSX.Video.Video_Height := 240;
   begin
      Width   := 0;
      Height  := 0;
      RGB_Out := null;

      PSX.IO.Disc.Open (D, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;

      Frm_Buf := new Byte_Array (0 .. PSX.Video.STR.Max_Demuxed_Frame - 1);
      Status  := Out_Of_Range;

      for S in Item.Start_Sector .. Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1) loop
         declare
            R_St : Status_Code;
         begin
            PSX.IO.Disc.Read_Sector (D, S, Sec_Buf, R_St);
            exit when R_St /= Ok;
         end;

         PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
         if Parsed.Data_Length >= 48 and then not PSX.CD.Is_XA_Audio (Parsed) then
            declare
               User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
            begin
               for I in 0 .. Parsed.Data_Length - 1 loop
                  User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
               end loop;
               PSX.Video.Variants.Identify_Sector (User_Data, V_Info);

               if V_Info.Kind = PSX.Video.Variants.Sec_Video_Chunk then
                  if V_Info.Chunk_Index = 0 then
                     Assembling := True;
                     Exp_Chunks := V_Info.Chunk_Count;
                     Next_Chunk := 0;
                     Filled     := 0;
                     Active_Num := V_Info.Frame_Number;
                     Active_Hdr := V_Info.BS_Hdr;
                     Active_W   := V_Info.Width;
                     Active_H   := V_Info.Height;
                  end if;

                  if Assembling
                    and then V_Info.Frame_Number = Active_Num
                    and then V_Info.Chunk_Index = Next_Chunk
                  then
                     declare
                        Take : constant Natural :=
                          Natural'Min (V_Info.Payload_Len, Frm_Buf'Length - Filled);
                     begin
                        for I in 0 .. Take - 1 loop
                           Frm_Buf (Filled + I) := User_Data (V_Info.Payload_Offset + I);
                        end loop;
                        Filled     := Filled + Take;
                        Next_Chunk := Next_Chunk + 1;
                     end;

                     if Next_Chunk = Exp_Chunks then
                        Assembling := False;
                        if Cur_Frame = Frame_Idx then
                           declare
                              BS_Off   : Natural := 0;
                              Frm_Hdr  : PSX.Video.BS.BS_Header;
                              Hdr_St   : Status_Code;
                           begin
                              --  Real PS1 STR frames repeat the 8-byte BS header at byte 0 of
                              --  the demuxed payload (byte 32 of chunk 0). Skip it if present.
                              if Filled >= PSX.Video.BS.BS_Header_Size then
                                 PSX.Video.BS.Parse_Header (Frm_Buf.all, 0, Frm_Hdr, Hdr_St);
                                 if Hdr_St = Ok then
                                    BS_Off     := PSX.Video.BS.BS_Header_Size;
                                    Active_Hdr := Frm_Hdr;
                                 end if;
                              end if;
                              Width   := Active_W;
                              Height  := Active_H;
                              RGB_Out := new Byte_Array (0 .. Active_W * Active_H * 3 - 1);
                              PSX.Video.BS.Decode_Bitstream_RGB24
                                (Bitstream_Data => Frm_Buf.all,
                                 Start_Offset   => BS_Off,
                                 Byte_Len       => Filled - BS_Off,
                                 Header         => Active_Hdr,
                                 Width          => Active_W,
                                 Height         => Active_H,
                                 Q_Matrix       => PSX.Video.Variants.Variant_Quant_Matrix (V_Info.Variant),
                                 Chroma_Mode    => Chroma,
                                 RGB_Out        => RGB_Out.all,
                                 Status         => Status);
                           end;
                           exit;
                        end if;
                        Cur_Frame := Cur_Frame + 1;
                     end if;
                  end if;
               end if;
            end;
         end if;
      end loop;

      PSX.IO.Files.Free_Bytes (Frm_Buf);
      PSX.IO.Disc.Close (D);
      if Status /= Ok then
         PSX.IO.Files.Free_Bytes (RGB_Out);
      elsif PSX.Video.Enhance.Is_Enabled (Enhance) then
         Apply_Video_Enhance_Buffer (RGB_Out, Width, Height, Enhance);
      end if;
   end Preview_Video_Frame_From_Disc;

   procedure Resolve_CDDA_Track
     (Disc_Path  : String;
      Track_Num  : Natural;
      Track_File : out Unbounded_String;
      Start_Byte : out U64;
      Status     : out Status_Code)
   is
      D : PSX.IO.Disc.Disc_Reader;
   begin
      Track_File := Null_Unbounded_String;
      Start_Byte := 0;
      PSX.IO.Disc.Open (D, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;
      for T in 1 .. PSX.IO.Disc.Track_Count (D) loop
         declare
            Trk : constant PSX.IO.CUE.CUE_Track := PSX.IO.Disc.Get_Track (D, T);
         begin
            if Trk.Number = Track_Num then
               Track_File := Trk.Data_File;
               Start_Byte := U64 (Trk.Start_LBA) * 2352;
               PSX.IO.Disc.Close (D);
               Status := Ok;
               return;
            end if;
         end;
      end loop;
      PSX.IO.Disc.Close (D);
      Status := Out_Of_Range;
   end Resolve_CDDA_Track;

   procedure Preview_Audio_From_Disc
     (Disc_Path    : String;
      Item         : PSX.Index.Disc_Item;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz;
      Channels     : out PSX.Audio.Channel_Count;
      PCM_Out      : out PCM_Array_Access;
      Sample_Count : out Natural;
      Status       : out Status_Code;
      Enhance      : PSX.Audio.Enhance.Audio_Enhance_Options :=
        PSX.Audio.Enhance.Default_Audio_Enhance)
   is
      D         : PSX.IO.Disc.Disc_Reader;
      Sec_Buf   : PSX.CD.Sector_Buffer;
      Parsed    : PSX.CD.Parsed_Sector;
      State     : PSX.Audio.Stereo_ADPCM_State;
      Sec_PCM   : I16_Array (0 .. PSX.Audio.XA.Max_Samples_Per_Sector - 1);
      Got_Samp  : Natural;
      Hit_Secs  : Natural := 0;
      Out_Pos   : Natural := 0;
      Max_Secs  : constant Natural := 450; -- cap live preview at ~6 seconds (or full if smaller)
   begin
      Sample_Rate  := Item.Sample_Rate;
      Channels     := Item.Channels;
      PCM_Out      := null;
      Sample_Count := 0;

      --  Red Book CD-DA Audio Track (44.1 kHz 16-bit stereo PCM in .CUE Track 02+)
      if Item.Kind = PSX.Index.Kind_Audio_CDDA then
         declare
            package SIO renames Ada.Streams.Stream_IO;
            use Ada.Streams;
            Trk_Path  : Unbounded_String;
            Start_Off : U64;
            F         : SIO.File_Type;
            File_Sz   : U64;
            Avail_B   : U64;
            --  Preview up to 30 seconds of stereo 44.1kHz 16-bit PCM (~5.29 MB)
            Max_Prev  : constant U64 := 30 * 44100 * 4;
            Read_B    : Natural;
            Chunk_Max : constant := 65536;
            SEA       : Stream_Element_Array (1 .. Chunk_Max);
            Last      : Stream_Element_Offset;
            Pos_B     : Natural := 0;
            Raw_Pair  : Byte_Array (0 .. 1);
         begin
            Resolve_CDDA_Track (Disc_Path, Item.CDDA_Track, Trk_Path, Start_Off, Status);
            if Status /= Ok or else not Ada.Directories.Exists (To_String (Trk_Path)) then
               Status := IO_Error;
               return;
            end if;
            File_Sz := U64 (Ada.Directories.Size (To_String (Trk_Path)));
            if Start_Off >= File_Sz then
               Start_Off := 0;
            end if;
            Avail_B := File_Sz - Start_Off;
            Read_B  := Natural (U64'Min (Avail_B, Max_Prev));
            Read_B  := (Read_B / 4) * 4;
            if Read_B = 0 then
               Status := Truncated_Input;
               return;
            end if;

            PCM_Out := new I16_Array (0 .. Read_B / 2 - 1);
            SIO.Open (F, SIO.In_File, To_String (Trk_Path), Form => "shared=yes");
            SIO.Set_Index (F, SIO.Positive_Count (Start_Off + 1));
            while Pos_B < Read_B loop
               declare
                  Want : constant Natural := Natural'Min (Chunk_Max, Read_B - Pos_B);
               begin
                  SIO.Read (F, SEA (1 .. Stream_Element_Offset (Want)), Last);
                  exit when Last < 2;
                  declare
                     Pairs : constant Natural := Natural (Last) / 2;
                  begin
                     for K in 0 .. Pairs - 1 loop
                        Raw_Pair (0) := U8 (SEA (Stream_Element_Offset (K * 2 + 1)));
                        Raw_Pair (1) := U8 (SEA (Stream_Element_Offset (K * 2 + 2)));
                        PCM_Out (Pos_B / 2 + K) := PSX.Endian.Read_I16_LE (Raw_Pair, 0);
                     end loop;
                     Pos_B := Pos_B + Pairs * 2;
                  end;
               end;
            end loop;
            SIO.Close (F);
            Sample_Rate  := 44100;
            Channels     := 2;
            Sample_Count := Pos_B / 2;
            Status       := Ok;
            if PSX.Audio.Enhance.Is_Enabled (Enhance) then
               Apply_Audio_Enhance_Buffer (PCM_Out, Sample_Count, Sample_Rate, Channels, Enhance, Status);
            end if;
            return;
         exception
            when others =>
               if SIO.Is_Open (F) then
                  SIO.Close (F);
               end if;
               Free_PCM (PCM_Out);
               Status := IO_Error;
               return;
         end;
      end if;

      PSX.IO.Disc.Open (D, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;

      --  Count matching XA sectors first (bounded by Max_Secs)
      for S in Item.Start_Sector .. Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1) loop
         PSX.IO.Disc.Read_Sector (D, S, Sec_Buf, Status);
         exit when Status /= Ok;
         PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
         if PSX.CD.Is_XA_Audio (Parsed)
           and then Parsed.Subheader.File_Number = Item.XA_File_Number
           and then Parsed.Subheader.Channel = Item.XA_Channel
         then
            Hit_Secs := Hit_Secs + 1;
            exit when Hit_Secs >= Max_Secs;
         end if;
      end loop;

      if Hit_Secs = 0 then
         PSX.IO.Disc.Close (D);
         Status := Invalid_Format;
         return;
      end if;

      PCM_Out := new I16_Array (0 .. Hit_Secs * PSX.Audio.XA.Max_Samples_Per_Sector - 1);
      PSX.Audio.Reset_State (State);
      Hit_Secs := 0;

      for S in Item.Start_Sector .. Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1) loop
         PSX.IO.Disc.Read_Sector (D, S, Sec_Buf, Status);
         exit when Status /= Ok;
         PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
         if PSX.CD.Is_XA_Audio (Parsed)
           and then Parsed.Subheader.File_Number = Item.XA_File_Number
           and then Parsed.Subheader.Channel = Item.XA_Channel
         then
            declare
               Pay : Byte_Array (0 .. Parsed.Data_Length - 1);
               D_St : Status_Code;
            begin
               for I in 0 .. Parsed.Data_Length - 1 loop
                  Pay (I) := Sec_Buf (Parsed.Data_Offset + I);
               end loop;
               PSX.Audio.XA.Decode_Sector (Pay, Parsed.Subheader.Coding, State, Sec_PCM, Got_Samp, D_St);
               if D_St = Ok then
                  Sample_Rate := PSX.Audio.XA.Sample_Rate (Parsed.Subheader.Coding);
                  Channels    := PSX.Audio.XA.Channels (Parsed.Subheader.Coding);
                  for I in 0 .. Got_Samp - 1 loop
                     PCM_Out (Out_Pos + I) := Sec_PCM (I);
                  end loop;
                  Out_Pos := Out_Pos + Got_Samp;
               end if;
            end;
            Hit_Secs := Hit_Secs + 1;
            exit when Hit_Secs >= Max_Secs;
         end if;
      end loop;

      PSX.IO.Disc.Close (D);
      Sample_Count := Out_Pos;
      Status       := Ok;
      if PSX.Audio.Enhance.Is_Enabled (Enhance) then
         Apply_Audio_Enhance_Buffer (PCM_Out, Sample_Count, Sample_Rate, Channels, Enhance, Status);
      end if;
   end Preview_Audio_From_Disc;

   --  Protected mutex + context for Video_Pipe parallel STR extraction
   protected Video_Extract_Lock is
      entry Acquire;
      procedure Release;
   private
      Busy : Boolean := False;
   end Video_Extract_Lock;

   protected body Video_Extract_Lock is
      entry Acquire when not Busy is
      begin
         Busy := True;
      end Acquire;

      procedure Release is
      begin
         Busy := False;
      end Release;
   end Video_Extract_Lock;

   --  Active state for current multi-worker video extraction (protected by Video_Extract_Lock)
   type Video_Audio_Kind is (Aud_None, Aud_XA, Aud_Embedded_SPU);
   Max_Emb_Ch_Samples : constant := 4096;

   V_Disc        : PSX.IO.Disc.Disc_Reader;
   V_Cur_Sec     : Sector_Index := 0;
   V_End_Sec     : Sector_Index := 0;
   V_Opts        : Export_Options;
   V_Out_Base    : String (1 .. 512) := (others => ' ');
   V_Out_Len     : Natural := 0;
   V_AVI         : PSX.IO.Files.AVI_Writer;
   V_WAV         : PSX.IO.Files.WAV_Writer;
   V_Has_Audio   : Boolean := False;
   V_Audio_Kind  : Video_Audio_Kind := Aud_None;
   V_XA_File_Num : U8 := 0;
   V_XA_Channel  : U8 := 0;
   V_XA_State    : PSX.Audio.Stereo_ADPCM_State;
   V_SPU_State   : PSX.Audio.Stereo_ADPCM_State;
   V_Audio_Proc  : PSX.Audio.Enhance.Audio_Processor_State;
   V_Left_PCM    : I16_Array (0 .. Max_Emb_Ch_Samples - 1) := (others => 0);
   V_Left_Count  : Natural := 0;
   V_Have_Left   : Boolean := False;
   V_Cancel      : PSX.Concurrency.Cancel_Token_Access := null;

   --  Synchronize AVI/WAV file writes between STR_Frame_Producer (XA audio)
   --  and STR_Frame_Consumer (Writer_Task video frames).
   protected Video_Output_Lock is
      entry Acquire;
      procedure Release;
   private
      Locked : Boolean := False;
   end Video_Output_Lock;

   protected body Video_Output_Lock is
      entry Acquire when not Locked is
      begin
         Locked := True;
      end Acquire;

      procedure Release is
      begin
         Locked := False;
      end Release;
   end Video_Output_Lock;

   procedure Write_Video_Audio_Samples
     (Samples : I16_Array;
      Count   : Natural;
      Status  : out Status_Code)
   is
   begin
      Status := Ok;
      if Count = 0 then
         return;
      end if;

      if PSX.Audio.Enhance.Is_Enabled (V_Opts.Audio_Enh) then
         declare
            Max_Out : constant Natural :=
              PSX.Audio.Enhance.Max_Output_Samples
                (Count, V_Audio_Proc.Src_Rate, V_Audio_Proc.Dst_Rate, V_Audio_Proc.Channels);
            Out_Buf : PCM_Array_Access := new I16_Array (0 .. Natural'Max (1, Max_Out) - 1);
            Got_Out : Natural := 0;
         begin
            PSX.Audio.Enhance.Process_Chunk
              (V_Audio_Proc, Samples, Count, Out_Buf.all, Got_Out, Status);
            if Status = Ok and then Got_Out > 0 then
               Video_Output_Lock.Acquire;
               begin
                  if V_Opts.Video_Fmt = Video_AVI_RGB24 then
                     PSX.IO.Files.Write_AVI_Audio_PCM16 (V_AVI, Out_Buf.all, Got_Out, Status);
                  else
                     PSX.IO.Files.Write_WAV_Samples (V_WAV, Out_Buf.all, Got_Out, Status);
                  end if;
                  Video_Output_Lock.Release;
               exception
                  when others =>
                     Video_Output_Lock.Release;
                     Status := IO_Error;
               end;
            end if;
            Free_PCM (Out_Buf);
         end;
      else
         Video_Output_Lock.Acquire;
         begin
            if V_Opts.Video_Fmt = Video_AVI_RGB24 then
               PSX.IO.Files.Write_AVI_Audio_PCM16 (V_AVI, Samples, Count, Status);
            else
               PSX.IO.Files.Write_WAV_Samples (V_WAV, Samples, Count, Status);
            end if;
            Video_Output_Lock.Release;
         exception
            when others =>
               Video_Output_Lock.Release;
               Status := IO_Error;
         end;
      end if;
   end Write_Video_Audio_Samples;

   procedure STR_Frame_Producer
     (Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean)
   is
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      V_Info     : PSX.Video.Variants.Variant_Sector_Info;
      Frm_Buf    : Byte_Array (0 .. PSX.Video.STR.Max_Demuxed_Frame - 1) := (others => 0);
      Assembling : Boolean := False;
      Exp_Chunks : Positive := 1;
      Next_Chunk : Natural := 0;
      Filled     : Natural := 0;
      Active_Num : U32 := 0;
      Active_Hdr : PSX.Video.BS.BS_Header;
      Active_W   : PSX.Video.Video_Width := 320;
      Active_H   : PSX.Video.Video_Height := 240;
      Active_Var : PSX.Video.Variants.Video_Variant := PSX.Video.Variants.Variant_Standard_STR;
      St         : Status_Code;
   begin
      Job      := (others => <>);
      Has_More := False;

      while V_Cur_Sec <= V_End_Sec loop
         if V_Cancel /= null and then V_Cancel.Is_Cancelled then
            return;
         end if;

         PSX.IO.Disc.Read_Sector (V_Disc, V_Cur_Sec, Sec_Buf, St);
         V_Cur_Sec := V_Cur_Sec + 1;
         exit when St /= Ok;

         PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (V_Disc), Parsed);

         --  Interleaved XA audio inside the video span -> write to AVI or companion WAV
         if V_Audio_Kind = Aud_XA
           and then PSX.CD.Is_XA_Audio (Parsed)
           and then Parsed.Subheader.File_Number = V_XA_File_Num
           and then Parsed.Subheader.Channel = V_XA_Channel
         then
            declare
               Pay     : Byte_Array (0 .. Parsed.Data_Length - 1);
               Sec_PCM : I16_Array (0 .. PSX.Audio.XA.Max_Samples_Per_Sector - 1);
               Got_S   : Natural;
               A_St    : Status_Code;
            begin
               for I in 0 .. Parsed.Data_Length - 1 loop
                  Pay (I) := Sec_Buf (Parsed.Data_Offset + I);
               end loop;
               PSX.Audio.XA.Decode_Sector (Pay, Parsed.Subheader.Coding, V_XA_State, Sec_PCM, Got_S, A_St);
               if A_St = Ok and then Got_S > 0 then
                  Write_Video_Audio_Samples (Sec_PCM, Got_S, A_St);
               end if;
            end;
         elsif Parsed.Data_Length >= 48 then
            declare
               User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
            begin
               for I in 0 .. Parsed.Data_Length - 1 loop
                  User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
               end loop;
               PSX.Video.Variants.Identify_Sector (User_Data, V_Info);

               if V_Info.Kind = PSX.Video.Variants.Sec_Embedded_Audio
                 and then V_Audio_Kind = Aud_Embedded_SPU
                 and then V_Info.Payload_Len >= PSX.Audio.SPU.SPU_Block_Bytes
               then
                  declare
                     Ch_PCM : I16_Array (0 .. Max_Emb_Ch_Samples - 1);
                     Got_S  : Natural := 0;
                     A_St   : Status_Code;
                  begin
                     if V_Info.Audio_Channel = 0 then
                        PSX.Audio.SPU.Decode_Raw_Blocks
                          (Data            => User_Data,
                           Start_Offset    => V_Info.Payload_Offset,
                           Byte_Len        => V_Info.Payload_Len,
                           State           => V_SPU_State.Left,
                           Out_PCM         => V_Left_PCM,
                           Samples_Written => Got_S,
                           Status          => A_St);
                        if A_St = Ok and then Got_S > 0 then
                           V_Left_Count := Got_S;
                           V_Have_Left  := True;
                        end if;
                     else
                        PSX.Audio.SPU.Decode_Raw_Blocks
                          (Data            => User_Data,
                           Start_Offset    => V_Info.Payload_Offset,
                           Byte_Len        => V_Info.Payload_Len,
                           State           => V_SPU_State.Right,
                           Out_PCM         => Ch_PCM,
                           Samples_Written => Got_S,
                           Status          => A_St);
                        if A_St = Ok and then Got_S > 0 and then V_Have_Left then
                           declare
                              Pairs      : constant Natural := Natural'Min (V_Left_Count, Got_S);
                              Stereo_PCM : I16_Array (0 .. Natural'Max (1, Pairs * 2) - 1);
                           begin
                              for K in 0 .. Pairs - 1 loop
                                 Stereo_PCM (K * 2)     := V_Left_PCM (K);
                                 Stereo_PCM (K * 2 + 1) := Ch_PCM (K);
                              end loop;
                              if Pairs > 0 then
                                 Write_Video_Audio_Samples (Stereo_PCM, Pairs * 2, A_St);
                              end if;
                              V_Have_Left := False;
                           end;
                        end if;
                     end if;
                  end;
               elsif V_Info.Kind = PSX.Video.Variants.Sec_Video_Chunk then
                  if V_Info.Chunk_Index = 0 then
                     Assembling := True;
                     Exp_Chunks := V_Info.Chunk_Count;
                     Next_Chunk := 0;
                     Filled     := 0;
                     Active_Num := V_Info.Frame_Number;
                     Active_Hdr := V_Info.BS_Hdr;
                     Active_W   := V_Info.Width;
                     Active_H   := V_Info.Height;
                     Active_Var := V_Info.Variant;
                  end if;

                  if Assembling
                    and then V_Info.Frame_Number = Active_Num
                    and then V_Info.Chunk_Index = Next_Chunk
                  then
                     declare
                        Take : constant Natural :=
                          Natural'Min (V_Info.Payload_Len, Frm_Buf'Length - Filled);
                     begin
                        for I in 0 .. Take - 1 loop
                           Frm_Buf (Filled + I) := User_Data (V_Info.Payload_Offset + I);
                        end loop;
                        Filled     := Filled + Take;
                        Next_Chunk := Next_Chunk + 1;
                     end;

                     if Next_Chunk = Exp_Chunks then
                        declare
                           BS_Off   : Natural := 0;
                           Frm_Hdr  : PSX.Video.BS.BS_Header;
                           Hdr_St   : Status_Code;
                           Pay_Len  : Natural;
                        begin
                           --  Real PS1 STR demuxed frames begin with a copy of the 8-byte BS header
                           if Filled >= PSX.Video.BS.BS_Header_Size then
                              PSX.Video.BS.Parse_Header (Frm_Buf, 0, Frm_Hdr, Hdr_St);
                              if Hdr_St = Ok then
                                 BS_Off     := PSX.Video.BS.BS_Header_Size;
                                 Active_Hdr := Frm_Hdr;
                              end if;
                           end if;
                           Pay_Len := Filled - BS_Off;
                           Job :=
                             (Seq         => 0,
                              Header      => Active_Hdr,
                              Width       => Active_W,
                              Height      => Active_H,
                              Q_Matrix    => PSX.Video.Variants.Variant_Quant_Matrix (Active_Var),
                              Chroma_Mode => V_Opts.Chroma,
                              Enhance     => V_Opts.Video_Enh,
                              Payload     => new Byte_Array (0 .. Natural'Max (1, Pay_Len) - 1),
                              Payload_Len => Pay_Len);
                           for I in 0 .. Pay_Len - 1 loop
                              Job.Payload (I) := Frm_Buf (BS_Off + I);
                           end loop;
                        end;
                        Has_More := True;
                        return;
                     end if;
                  end if;
               end if;
            end;
         end if;
      end loop;
   end STR_Frame_Producer;

   procedure STR_Frame_Consumer
     (Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code)
   is
      Base : constant String := V_Out_Base (1 .. V_Out_Len);
   begin
      case V_Opts.Video_Fmt is
         when Video_AVI_RGB24 =>
            Video_Output_Lock.Acquire;
            begin
               PSX.IO.Files.Write_AVI_Video_RGB24 (V_AVI, Frame.RGB.all, Status);
               Video_Output_Lock.Release;
            exception
               when others =>
                  Video_Output_Lock.Release;
                  Status := IO_Error;
            end;
         when Video_PNG_Seq =>
            Write_RGB_Image
              (Base & "_f" & Zero_Pad (Frame.Seq, 5) & ".png",
               Frame.Width, Frame.Height, Frame.RGB.all, Image_PNG, Status);
         when Video_BMP_Seq =>
            Write_RGB_Image
              (Base & "_f" & Zero_Pad (Frame.Seq, 5) & ".bmp",
               Frame.Width, Frame.Height, Frame.RGB.all, Image_BMP, Status);
      end case;
   end STR_Frame_Consumer;

   procedure Extract_Video_Item
     (Disc_Path : String;
      Item      : PSX.Index.Disc_Item;
      Out_Dir   : String;
      Opts      : Export_Options;
      Cancel    : PSX.Concurrency.Cancel_Token_Access;
      Progress  : PSX.Concurrency.Progress_Monitor_Access;
      Status    : out Status_Code)
   is
      Base       : constant String := Make_Item_Base_Path (Out_Dir, Item);
      Frames_Out : Natural := 0;
      Aud_Rate   : PSX.Audio.Sample_Rate_Hz := 37800;
      Aud_Ch     : PSX.Audio.Channel_Count  := 2;
      Probe_Sec  : PSX.CD.Sector_Buffer;
      Probe_P    : PSX.CD.Parsed_Sector;
      Close_St   : Status_Code;
   begin
      Video_Extract_Lock.Acquire;
      begin
         PSX.IO.Disc.Open (V_Disc, Disc_Path, Status);
         if Status /= Ok then
            Video_Extract_Lock.Release;
            return;
         end if;

         V_Cur_Sec := Item.Start_Sector;
         V_End_Sec := Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (V_Disc) - 1);
         V_Opts    := Opts;
         V_Cancel  := Cancel;
         V_Out_Base := (others => ' ');
         V_Out_Len := Natural'Min (Base'Length, V_Out_Base'Length);
         V_Out_Base (1 .. V_Out_Len) := Base (Base'First .. Base'First + V_Out_Len - 1);

         --  In FF8/FF9/Chrono Cross movies, frame 0's Left & Right audio sectors
         --  precede the first video chunk by 2 sectors. Look back up to 2 sectors
         --  so frame 0's audio is never clipped (works even with existing .idx files).
         if V_Cur_Sec >= 1 then
            for Back in 1 .. Natural'Min (2, V_Cur_Sec) loop
               declare
                  Check_Sec : constant Sector_Index := Item.Start_Sector - Back;
                  Probe_V   : PSX.Video.Variants.Variant_Sector_Info;
               begin
                  PSX.IO.Disc.Read_Sector (V_Disc, Check_Sec, Probe_Sec, Close_St);
                  exit when Close_St /= Ok;
                  PSX.CD.Parse_Sector (Probe_Sec, PSX.IO.Disc.Format (V_Disc), Probe_P);
                  exit when Probe_P.Data_Length < 48;
                  declare
                     User_Data : Byte_Array (0 .. Probe_P.Data_Length - 1);
                  begin
                     for I in 0 .. Probe_P.Data_Length - 1 loop
                        User_Data (I) := Probe_Sec (Probe_P.Data_Offset + I);
                     end loop;
                     PSX.Video.Variants.Identify_Sector (User_Data, Probe_V);
                     if Probe_V.Kind = PSX.Video.Variants.Sec_Embedded_Audio then
                        V_Cur_Sec := Check_Sec;
                     else
                        exit;
                     end if;
                  end;
               end;
            end loop;
         end if;

         --  Probe for interleaved CD-XA audio or Square embedded SPU-ADPCM audio
         --  (FF8/FF9/Chrono Cross) within the first 256 sectors of the video span.
         --  For CD-XA, prefer the first channel carrying non-zero audio payload
         --  (some games such as Monopoly put silent dummy sync sectors on C=0
         --  and actual audio on C=1).
         V_Has_Audio   := False;
         V_Audio_Kind  := Aud_None;
         V_XA_File_Num := 0;
         V_XA_Channel  := 0;
         declare
            Found_NonZero_XA : Boolean := False;
         begin
            for S in V_Cur_Sec .. Sector_Index'Min (V_End_Sec, V_Cur_Sec + 256) loop
               PSX.IO.Disc.Read_Sector (V_Disc, S, Probe_Sec, Close_St);
               exit when Close_St /= Ok;
               PSX.CD.Parse_Sector (Probe_Sec, PSX.IO.Disc.Format (V_Disc), Probe_P);
               if PSX.CD.Is_XA_Audio (Probe_P) then
                  declare
                     Has_Signal : Boolean := False;
                  begin
                     for I in 0 .. Probe_P.Data_Length - 1 loop
                        if Probe_Sec (Probe_P.Data_Offset + I) /= 0 then
                           Has_Signal := True;
                           exit;
                        end if;
                     end loop;

                     if Has_Signal then
                        V_Has_Audio      := True;
                        V_Audio_Kind     := Aud_XA;
                        V_XA_File_Num    := Probe_P.Subheader.File_Number;
                        V_XA_Channel     := Probe_P.Subheader.Channel;
                        Aud_Rate         := PSX.Audio.XA.Sample_Rate (Probe_P.Subheader.Coding);
                        Aud_Ch           := PSX.Audio.XA.Channels (Probe_P.Subheader.Coding);
                        Found_NonZero_XA := True;
                        exit;
                     elsif not V_Has_Audio then
                        --  Keep first silent XA channel only as fallback if no active channel exists
                        V_Has_Audio   := True;
                        V_Audio_Kind  := Aud_XA;
                        V_XA_File_Num := Probe_P.Subheader.File_Number;
                        V_XA_Channel  := Probe_P.Subheader.Channel;
                        Aud_Rate      := PSX.Audio.XA.Sample_Rate (Probe_P.Subheader.Coding);
                        Aud_Ch        := PSX.Audio.XA.Channels (Probe_P.Subheader.Coding);
                     end if;
                  end;
               elsif not V_Has_Audio and then Probe_P.Data_Length >= 48 then
                  declare
                     User_Data : Byte_Array (0 .. Probe_P.Data_Length - 1);
                     Probe_V   : PSX.Video.Variants.Variant_Sector_Info;
                  begin
                     for I in 0 .. Probe_P.Data_Length - 1 loop
                        User_Data (I) := Probe_Sec (Probe_P.Data_Offset + I);
                     end loop;
                     PSX.Video.Variants.Identify_Sector (User_Data, Probe_V);
                     if Probe_V.Kind = PSX.Video.Variants.Sec_Embedded_Audio
                       and then Probe_V.Payload_Len >= PSX.Audio.SPU.SPU_Block_Bytes
                     then
                        V_Has_Audio  := True;
                        V_Audio_Kind := Aud_Embedded_SPU;
                        Aud_Rate     := Probe_V.Audio_Sample_Rate;
                        Aud_Ch       := 2;
                        exit;
                     end if;
                  end;
               end if;
            end loop;
            pragma Unreferenced (Found_NonZero_XA);
         end;

         PSX.Audio.Reset_State (V_XA_State);
         PSX.Audio.Reset_State (V_SPU_State);
         PSX.Audio.Enhance.Init_Processor (V_Audio_Proc, Aud_Rate, Aud_Ch, Opts.Audio_Enh);
         V_Have_Left  := False;
         V_Left_Count := 0;
         if Progress /= null then
            Progress.Reset (U64 (Natural'Max (1, Item.Frame_Count)));
         end if;

         declare
            Nat_W    : constant PSX.Video.Video_Width :=
              PSX.Video.Video_Width (Natural'Min (PSX.Video.Max_Video_Width, Natural'Max (16, Item.Width)));
            Nat_H    : constant PSX.Video.Video_Height :=
              PSX.Video.Video_Height (Natural'Min (PSX.Video.Max_Video_Height, Natural'Max (16, Item.Height)));
            Out_W    : constant PSX.Image.Image_Dim :=
              PSX.Video.Enhance.Output_Width (Nat_W, Opts.Video_Enh.Scale);
            Out_H    : constant PSX.Image.Image_Dim :=
              PSX.Video.Enhance.Output_Height (Nat_H, Opts.Video_Enh.Scale);
            Eff_Rate : constant PSX.Audio.Sample_Rate_Hz :=
              PSX.Audio.Enhance.Effective_Sample_Rate (Aud_Rate, Opts.Audio_Enh.Target_Rate);
         begin
            if Opts.Video_Fmt = Video_AVI_RGB24 then
               PSX.IO.Files.Open_AVI
                 (V_AVI, Base & ".avi",
                  (Width       => Out_W,
                   Height      => Out_H,
                   FPS_Num     => Item.FPS_Num,
                   FPS_Den     => Item.FPS_Den,
                   Codec       => PSX.Output.AVI.Codec_RGB24,
                   Has_Audio   => V_Has_Audio,
                   Sample_Rate => Eff_Rate,
                   Channels    => Aud_Ch),
                  Status);
               if Status /= Ok then
                  PSX.IO.Disc.Close (V_Disc);
                  Video_Extract_Lock.Release;
                  return;
               end if;
            elsif V_Has_Audio then
               PSX.IO.Files.Open_WAV (V_WAV, Base & ".wav", Eff_Rate, Aud_Ch, Status);
            end if;
         end;

         --  Run parallel multi-worker intra-frame MDEC decoding pipeline!
         PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
           (Produce      => STR_Frame_Producer'Access,
            Consume      => STR_Frame_Consumer'Access,
            Worker_Count => PSX.Concurrency.Default_Worker_Count (Opts.Jobs),
            Cancel       => Cancel,
            Progress     => Progress,
            Frames_Done  => Frames_Out,
            Status       => Status);

         --  Flush any buffered resampler lookahead frames before closing audio/AVI
         if V_Has_Audio and then PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
            declare
               Max_F : constant Natural :=
                 PSX.Audio.Enhance.Max_Flush_Samples
                   (V_Audio_Proc.Src_Rate, V_Audio_Proc.Dst_Rate, V_Audio_Proc.Channels);
               F_Buf : PCM_Array_Access := new I16_Array (0 .. Natural'Max (1, Max_F) - 1);
               F_Cnt : Natural := 0;
               F_St  : Status_Code;
            begin
               PSX.Audio.Enhance.Flush_Processor (V_Audio_Proc, F_Buf.all, F_Cnt, F_St);
               if F_St = Ok and then F_Cnt > 0 then
                  if Opts.Video_Fmt = Video_AVI_RGB24 then
                     PSX.IO.Files.Write_AVI_Audio_PCM16 (V_AVI, F_Buf.all, F_Cnt, F_St);
                  else
                     PSX.IO.Files.Write_WAV_Samples (V_WAV, F_Buf.all, F_Cnt, F_St);
                  end if;
               end if;
               Free_PCM (F_Buf);
            end;
         end if;

         if Opts.Video_Fmt = Video_AVI_RGB24 then
            PSX.IO.Files.Close_AVI (V_AVI, Close_St);
         elsif V_Has_Audio then
            PSX.IO.Files.Close_WAV (V_WAV, Close_St);
         end if;

         PSX.IO.Disc.Close (V_Disc);
         if Progress /= null then
            Progress.Mark_Done;
         end if;
         Video_Extract_Lock.Release;
      exception
         when others =>
            PSX.IO.Disc.Close (V_Disc);
            Video_Extract_Lock.Release;
            Status := IO_Error;
      end;
   end Extract_Video_Item;

   procedure Extract_Item
     (Disc_Path : String;
      Item      : PSX.Index.Disc_Item;
      Out_Dir   : String;
      Opts      : Export_Options;
      Cancel    : PSX.Concurrency.Cancel_Token_Access := null;
      Progress  : PSX.Concurrency.Progress_Monitor_Access := null;
      Status    : out Status_Code)
   is
      Base : constant String := Make_Item_Base_Path (Out_Dir, Item);
   begin
      if not Ada.Directories.Exists (Out_Dir) then
         Ada.Directories.Create_Path (Out_Dir);
      end if;

      case Item.Kind is
         when PSX.Index.Kind_Image_TIM =>
            declare
               W, H : Natural;
               Pals : Positive;
               RGBA : PSX.IO.Files.Byte_Array_Access := null;
               Ext  : constant String := (if Opts.Image_Fmt = Image_PNG then ".png" else ".bmp");
            begin
               Preview_TIM_From_Disc
                 (Disc_Path, Item, Opts.Palette_Idx, Opts.Alpha, W, H, Pals, RGBA, Status);
               if Status = Ok and then RGBA /= null and then W > 0 and then H > 0 then
                  Write_RGBA_Image (Base & Ext, W, H, RGBA.all, Opts.Image_Fmt, Status);
               end if;
               PSX.IO.Files.Free_Bytes (RGBA);
            end;

         when PSX.Index.Kind_Audio_XA =>
            declare
               D        : PSX.IO.Disc.Disc_Reader;
               WAV_W    : PSX.IO.Files.WAV_Writer;
               Sec_Buf  : PSX.CD.Sector_Buffer;
               Parsed   : PSX.CD.Parsed_Sector;
               State    : PSX.Audio.Stereo_ADPCM_State;
               Aud_Proc : PSX.Audio.Enhance.Audio_Processor_State;
               PCM      : I16_Array (0 .. PSX.Audio.XA.Max_Samples_Per_Sector - 1);
               Got_S    : Natural;
               Opened   : Boolean := False;
               C_St     : Status_Code;
            begin
               PSX.IO.Disc.Open (D, Disc_Path, Status);
               if Status /= Ok then
                  return;
               end if;
               PSX.Audio.Reset_State (State);
               for S in Item.Start_Sector .. Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1) loop
                  if Cancel /= null and then Cancel.Is_Cancelled then
                     Status := Cancelled;
                     exit;
                  end if;
                  PSX.IO.Disc.Read_Sector (D, S, Sec_Buf, Status);
                  exit when Status /= Ok;
                  PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
                  if PSX.CD.Is_XA_Audio (Parsed)
                    and then Parsed.Subheader.File_Number = Item.XA_File_Number
                    and then Parsed.Subheader.Channel = Item.XA_Channel
                  then
                     if not Opened then
                        declare
                           Src_Rate : constant PSX.Audio.Sample_Rate_Hz :=
                             PSX.Audio.XA.Sample_Rate (Parsed.Subheader.Coding);
                           Ch_Cnt   : constant PSX.Audio.Channel_Count :=
                             PSX.Audio.XA.Channels (Parsed.Subheader.Coding);
                           Eff_Rate : constant PSX.Audio.Sample_Rate_Hz :=
                             PSX.Audio.Enhance.Effective_Sample_Rate
                               (Src_Rate, Opts.Audio_Enh.Target_Rate);
                        begin
                           PSX.Audio.Enhance.Init_Processor (Aud_Proc, Src_Rate, Ch_Cnt, Opts.Audio_Enh);
                           PSX.IO.Files.Open_WAV (WAV_W, Base & ".wav", Eff_Rate, Ch_Cnt, Status);
                        end;
                        exit when Status /= Ok;
                        Opened := True;
                     end if;
                     declare
                        Pay : Byte_Array (0 .. Parsed.Data_Length - 1);
                     begin
                        for I in 0 .. Parsed.Data_Length - 1 loop
                           Pay (I) := Sec_Buf (Parsed.Data_Offset + I);
                        end loop;
                        PSX.Audio.XA.Decode_Sector (Pay, Parsed.Subheader.Coding, State, PCM, Got_S, Status);
                        exit when Status /= Ok;
                        if PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                           declare
                              Max_Out : constant Natural :=
                                PSX.Audio.Enhance.Max_Output_Samples
                                  (Got_S, Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, Aud_Proc.Channels);
                              Out_Buf : PCM_Array_Access :=
                                new I16_Array (0 .. Natural'Max (1, Max_Out) - 1);
                              Got_Out : Natural := 0;
                           begin
                              PSX.Audio.Enhance.Process_Chunk
                                (Aud_Proc, PCM, Got_S, Out_Buf.all, Got_Out, Status);
                              if Status = Ok and then Got_Out > 0 then
                                 PSX.IO.Files.Write_WAV_Samples (WAV_W, Out_Buf.all, Got_Out, Status);
                              end if;
                              Free_PCM (Out_Buf);
                           end;
                        else
                           PSX.IO.Files.Write_WAV_Samples (WAV_W, PCM, Got_S, Status);
                        end if;
                        exit when Status /= Ok;
                     end;
                  end if;
               end loop;
               if Opened then
                  if Status = Ok and then PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                     declare
                        Max_F : constant Natural :=
                          PSX.Audio.Enhance.Max_Flush_Samples
                            (Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, Aud_Proc.Channels);
                        F_Buf : PCM_Array_Access := new I16_Array (0 .. Natural'Max (1, Max_F) - 1);
                        F_Cnt : Natural := 0;
                     begin
                        PSX.Audio.Enhance.Flush_Processor (Aud_Proc, F_Buf.all, F_Cnt, Status);
                        if Status = Ok and then F_Cnt > 0 then
                           PSX.IO.Files.Write_WAV_Samples (WAV_W, F_Buf.all, F_Cnt, Status);
                        end if;
                        Free_PCM (F_Buf);
                     end;
                  end if;
                  PSX.IO.Files.Close_WAV (WAV_W, C_St);
               end if;
               PSX.IO.Disc.Close (D);
            end;

         when PSX.Index.Kind_Video_STR =>
            Extract_Video_Item (Disc_Path, Item, Out_Dir, Opts, Cancel, Progress, Status);

         when PSX.Index.Kind_Audio_CDDA =>
            --  Extract Red Book CD-DA audio track directly to 16-bit stereo WAV
            declare
               package SIO renames Ada.Streams.Stream_IO;
               use Ada.Streams;
               Trk_Path  : Unbounded_String;
               Start_Off : U64;
               F         : SIO.File_Type;
               WAV_W     : PSX.IO.Files.WAV_Writer;
               Aud_Proc  : PSX.Audio.Enhance.Audio_Processor_State;
               Eff_Rate  : constant PSX.Audio.Sample_Rate_Hz :=
                 PSX.Audio.Enhance.Effective_Sample_Rate (44100, Opts.Audio_Enh.Target_Rate);
               File_Sz   : U64;
               Rem_B     : U64;
               Chunk_Max : constant := 65536;
               SEA       : Stream_Element_Array (1 .. Chunk_Max);
               PCM_Chunk : I16_Array (0 .. Chunk_Max / 2 - 1);
               Raw_Pair  : Byte_Array (0 .. 1);
               Last      : Stream_Element_Offset;
               C_St      : Status_Code;
            begin
               Resolve_CDDA_Track (Disc_Path, Item.CDDA_Track, Trk_Path, Start_Off, Status);
               if Status /= Ok or else not Ada.Directories.Exists (To_String (Trk_Path)) then
                  Status := IO_Error;
                  return;
               end if;
               File_Sz := U64 (Ada.Directories.Size (To_String (Trk_Path)));
               if Start_Off >= File_Sz then
                  Start_Off := 0;
               end if;
               Rem_B := ((File_Sz - Start_Off) / 4) * 4;

               PSX.Audio.Enhance.Init_Processor (Aud_Proc, 44100, 2, Opts.Audio_Enh);
               PSX.IO.Files.Open_WAV (WAV_W, Base & ".wav", Eff_Rate, 2, Status);
               if Status /= Ok then
                  return;
               end if;

               SIO.Open (F, SIO.In_File, To_String (Trk_Path), Form => "shared=yes");
               SIO.Set_Index (F, SIO.Positive_Count (Start_Off + 1));
               if Progress /= null then
                  Progress.Reset (Rem_B);
               end if;

               while Rem_B > 0 loop
                  if Cancel /= null and then Cancel.Is_Cancelled then
                     Status := Cancelled;
                     exit;
                  end if;
                  declare
                     Want : constant Natural := Natural (U64'Min (U64 (Chunk_Max), Rem_B));
                  begin
                     SIO.Read (F, SEA (1 .. Stream_Element_Offset (Want)), Last);
                     exit when Last < 2;
                     declare
                        Pairs : constant Natural := Natural (Last) / 2;
                     begin
                        for K in 0 .. Pairs - 1 loop
                           Raw_Pair (0) := U8 (SEA (Stream_Element_Offset (K * 2 + 1)));
                           Raw_Pair (1) := U8 (SEA (Stream_Element_Offset (K * 2 + 2)));
                           PCM_Chunk (K) := PSX.Endian.Read_I16_LE (Raw_Pair, 0);
                        end loop;
                        if PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                           declare
                              Max_Out : constant Natural :=
                                PSX.Audio.Enhance.Max_Output_Samples
                                  (Pairs, Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, 2);
                              Out_Buf : PCM_Array_Access :=
                                new I16_Array (0 .. Natural'Max (1, Max_Out) - 1);
                              Got_Out : Natural := 0;
                           begin
                              PSX.Audio.Enhance.Process_Chunk
                                (Aud_Proc, PCM_Chunk, Pairs, Out_Buf.all, Got_Out, Status);
                              if Status = Ok and then Got_Out > 0 then
                                 PSX.IO.Files.Write_WAV_Samples (WAV_W, Out_Buf.all, Got_Out, Status);
                              end if;
                              Free_PCM (Out_Buf);
                           end;
                        else
                           PSX.IO.Files.Write_WAV_Samples (WAV_W, PCM_Chunk, Pairs, Status);
                        end if;
                        exit when Status /= Ok;
                        Rem_B := Rem_B - U64 (Pairs * 2);
                        if Progress /= null then
                           Progress.Advance (U64 (Pairs * 2));
                        end if;
                     end;
                  end;
               end loop;

               if Status = Ok and then PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                  declare
                     Max_F : constant Natural :=
                       PSX.Audio.Enhance.Max_Flush_Samples (Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, 2);
                     F_Buf : PCM_Array_Access := new I16_Array (0 .. Natural'Max (1, Max_F) - 1);
                     F_Cnt : Natural := 0;
                  begin
                     PSX.Audio.Enhance.Flush_Processor (Aud_Proc, F_Buf.all, F_Cnt, Status);
                     if Status = Ok and then F_Cnt > 0 then
                        PSX.IO.Files.Write_WAV_Samples (WAV_W, F_Buf.all, F_Cnt, Status);
                     end if;
                     Free_PCM (F_Buf);
                  end;
               end if;

               SIO.Close (F);
               PSX.IO.Files.Close_WAV (WAV_W, C_St);
               if Progress /= null then
                  Progress.Mark_Done;
               end if;
            exception
               when others =>
                  if SIO.Is_Open (F) then
                     SIO.Close (F);
                  end if;
                  PSX.IO.Files.Close_WAV (WAV_W, C_St);
                  Status := IO_Error;
            end;

         when PSX.Index.Kind_ISO_File | PSX.Index.Kind_Audio_SPU =>
            --  Stream Form 1 user data directly to disk (zero large-buffer memory spike)
            declare
               package SIO renames Ada.Streams.Stream_IO;
               use Ada.Streams;
               D       : PSX.IO.Disc.Disc_Reader;
               Out_F   : SIO.File_Type;
               Sec_Buf : PSX.CD.Sector_Buffer;
               Parsed  : PSX.CD.Parsed_Sector;
               Span    : constant U64 :=
                 (if Item.End_Sector >= Item.Start_Sector
                  then U64 (Item.End_Sector - Item.Start_Sector + 1) else 1);
               Max_B   : constant U64 :=
                 (if Item.Byte_Size > 0 then Item.Byte_Size else Span * U64 (PSX.CD.Form1_Data_Size));
               Written : U64 := 0;
               SEA     : Stream_Element_Array (1 .. PSX.CD.Max_Sector_Size);
            begin
               PSX.IO.Disc.Open (D, Disc_Path, Status);
               if Status /= Ok then
                  return;
               end if;
               SIO.Create (Out_F, SIO.Out_File, Base & ".bin");
               if Progress /= null then
                  Progress.Reset (Max_B);
               end if;
               for S in Item.Start_Sector .. Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1) loop
                  exit when Written >= Max_B;
                  if Cancel /= null and then Cancel.Is_Cancelled then
                     Status := Cancelled;
                     exit;
                  end if;
                  PSX.IO.Disc.Read_Sector (D, S, Sec_Buf, Status);
                  exit when Status /= Ok;
                  PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
                  declare
                     Take : constant Natural :=
                       Natural (U64'Min (U64 (Parsed.Data_Length), Max_B - Written));
                  begin
                     if Take > 0 then
                        for I in 0 .. Take - 1 loop
                           SEA (Stream_Element_Offset (I + 1)) :=
                             Stream_Element (Sec_Buf (Parsed.Data_Offset + I));
                        end loop;
                        SIO.Write (Out_F, SEA (1 .. Stream_Element_Offset (Take)));
                        Written := Written + U64 (Take);
                        if Progress /= null then
                           Progress.Advance (U64 (Take));
                        end if;
                     end if;
                  end;
               end loop;
               SIO.Close (Out_F);
               PSX.IO.Disc.Close (D);
               if Progress /= null then
                  Progress.Mark_Done;
               end if;
            exception
               when others =>
                  if SIO.Is_Open (Out_F) then
                     SIO.Close (Out_F);
                  end if;
                  PSX.IO.Disc.Close (D);
                  Status := IO_Error;
            end;
      end case;
   end Extract_Item;

   --  Batch extraction context (protected by Batch_Lock)
   protected Batch_Lock is
      entry Acquire;
      procedure Release;
   private
      Busy : Boolean := False;
   end Batch_Lock;

   protected body Batch_Lock is
      entry Acquire when not Busy is
      begin
         Busy := True;
      end Acquire;
      procedure Release is
      begin
         Busy := False;
      end Release;
   end Batch_Lock;

   B_Disc_Path : String (1 .. 512) := (others => ' ');
   B_Disc_Len  : Natural := 0;
   B_Out_Dir   : String (1 .. 512) := (others => ' ');
   B_Out_Len   : Natural := 0;
   B_Opts      : Export_Options;
   B_Items     : PSX.IO.Index_File.Item_Vectors.Vector;
   B_Cancel    : PSX.Concurrency.Cancel_Token_Access := null;

   procedure Batch_Extract_Callback
     (Job_Index : Natural;
      Worker_ID : Positive;
      Status    : out Status_Code)
   is
      pragma Unreferenced (Worker_ID);
      It : constant PSX.Index.Disc_Item := B_Items.Element (Job_Index);
   begin
      Extract_Item
        (Disc_Path => B_Disc_Path (1 .. B_Disc_Len),
         Item      => It,
         Out_Dir   => B_Out_Dir (1 .. B_Out_Len),
         Opts      => B_Opts,
         Cancel    => B_Cancel,
         Progress  => null,
         Status    => Status);
   end Batch_Extract_Callback;

   procedure Extract_All_Media
     (Disc_Path : String;
      Catalog   : PSX.IO.Index_File.Disc_Catalog;
      Out_Dir   : String;
      Opts      : Export_Options;
      Cancel    : PSX.Concurrency.Cancel_Token_Access := null;
      Progress  : PSX.Concurrency.Progress_Monitor_Access := null;
      Succeeded : out Natural;
      Failed    : out Natural;
      Status    : out Status_Code)
   is
      Video_Items : PSX.IO.Index_File.Item_Vectors.Vector;
      Ok_B, Err_B : Natural := 0;
      St_B        : Status_Code := Ok;
   begin
      Succeeded := 0;
      Failed    := 0;
      Status    := Ok;

      if not Ada.Directories.Exists (Out_Dir) then
         Ada.Directories.Create_Path (Out_Dir);
      end if;

      Batch_Lock.Acquire;
      begin
         B_Items.Clear;
         for I in 0 .. Natural (Catalog.Items.Length) - 1 loop
            declare
               It : constant PSX.Index.Disc_Item := Catalog.Items.Element (I);
            begin
               if It.Kind = PSX.Index.Kind_Image_TIM
                 or else It.Kind = PSX.Index.Kind_Audio_XA
                 or else It.Kind = PSX.Index.Kind_Audio_CDDA
               then
                  B_Items.Append (It);
               elsif It.Kind = PSX.Index.Kind_Video_STR then
                  Video_Items.Append (It);
               end if;
            end;
         end loop;

         B_Disc_Len := Natural'Min (Disc_Path'Length, B_Disc_Path'Length);
         B_Disc_Path (1 .. B_Disc_Len) := Disc_Path (Disc_Path'First .. Disc_Path'First + B_Disc_Len - 1);
         B_Out_Len := Natural'Min (Out_Dir'Length, B_Out_Dir'Length);
         B_Out_Dir (1 .. B_Out_Len) := Out_Dir (Out_Dir'First .. Out_Dir'First + B_Out_Len - 1);
         B_Opts   := Opts;
         B_Cancel := Cancel;

         --  1. Fan out all TIM images & XA audio streams across Batch_Pool workers
         if not B_Items.Is_Empty then
            PSX.Concurrency.Batch_Pool.Run_Parallel_Batch
              (Job_Count    => Natural (B_Items.Length),
               Worker_Count => PSX.Concurrency.Default_Worker_Count (Opts.Jobs),
               Work         => Batch_Extract_Callback'Access,
               Cancel       => Cancel,
               Progress     => Progress,
               Succeeded    => Ok_B,
               Failed       => Err_B,
               Status       => St_B);
            Succeeded := Succeeded + Ok_B;
            Failed    := Failed + Err_B;
            if Status = Ok then
               Status := St_B;
            end if;
         end if;

         --  2. Extract each STR/variant video using all cores via parallel Video_Pipe
         for I in 0 .. Natural (Video_Items.Length) - 1 loop
            if Cancel /= null and then Cancel.Is_Cancelled then
               Status := Cancelled;
               exit;
            end if;
            declare
               V_St : Status_Code;
            begin
               Extract_Video_Item
                 (Disc_Path, Video_Items.Element (I), Out_Dir, Opts, Cancel, Progress, V_St);
               if V_St = Ok then
                  Succeeded := Succeeded + 1;
               else
                  Failed := Failed + 1;
                  if Status = Ok then
                     Status := V_St;
                  end if;
               end if;
            end;
         end loop;

         Batch_Lock.Release;
      exception
         when others =>
            Batch_Lock.Release;
            Status := IO_Error;
      end;
   end Extract_All_Media;

   procedure Convert_Standalone
     (Input_Path  : String;
      Output_Path : String;
      Opts        : Export_Options;
      Cancel      : PSX.Concurrency.Cancel_Token_Access := null;
      Progress    : PSX.Concurrency.Progress_Monitor_Access := null;
      Status      : out Status_Code)
   is
      Data   : PSX.IO.Files.Byte_Array_Access := null;
      Up_Ext : constant String :=
        Ada.Characters.Handling.To_Upper (Ada.Directories.Extension (Input_Path));
   begin
      --  If .STR or .XA container with CD sectors, scan it as a mini disc and extract!
      if Up_Ext = "STR" or else Up_Ext = "XA" then
         declare
            Cat : PSX.IO.Index_File.Disc_Catalog;
            Out_Dir : constant String := Ada.Directories.Containing_Directory (Output_Path);
            Ok_C, Fail_C : Natural;
         begin
            Scan_Disc (Input_Path, Cat, Cancel, Progress, Status);
            if Status = Ok and then not Cat.Items.Is_Empty then
               Extract_All_Media
                 (Input_Path, Cat,
                  (if Out_Dir'Length = 0 then "." else Out_Dir),
                  Opts, Cancel, Progress, Ok_C, Fail_C, Status);
               return;
            end if;
         end;
      end if;

      PSX.IO.Files.Read_Entire_File (Input_Path, Data, Status);
      if Status /= Ok or else Data = null then
         return;
      end if;

      --  1. Try TIM image
      declare
         T_Info : PSX.Image.TIM.TIM_Info;
         T_St   : Status_Code;
      begin
         PSX.Image.TIM.Parse_Header (Data.all, 0, T_Info, T_St);
         if T_St = Ok then
            declare
               RGBA : PSX.IO.Files.Byte_Array_Access :=
                 new Byte_Array (0 .. T_Info.Width * T_Info.Height * 4 - 1);
            begin
               PSX.Image.TIM.Decode_RGBA
                 (Data.all, T_Info, Opts.Palette_Idx, Opts.Alpha, RGBA.all, Status);
               if Status = Ok then
                  Write_RGBA_Image
                    (Output_Path, T_Info.Width, T_Info.Height, RGBA.all, Opts.Image_Fmt, Status);
               end if;
               PSX.IO.Files.Free_Bytes (RGBA);
            end;
            PSX.IO.Files.Free_Bytes (Data);
            return;
         end if;
      end;

      --  2. Try VAG (SPU ADPCM)
      declare
         V_Info : PSX.Audio.SPU.VAG_Info;
         V_St   : Status_Code;
      begin
         PSX.Audio.SPU.Parse_VAG_Header (Data.all, V_Info, V_St);
         if V_St = Ok then
            declare
               Pay_Len  : constant Natural :=
                 Natural'Min (Natural (V_Info.Data_Size), Data'Length - V_Info.Data_Offset);
               Max_Samp : constant Natural :=
                 (Pay_Len / PSX.Audio.SPU.SPU_Block_Bytes + 1) * PSX.Audio.SPU.Samples_Per_Block;
               PCM      : PCM_Array_Access := new I16_Array (0 .. Max_Samp - 1);
               State    : PSX.Audio.ADPCM_Channel_State := (0, 0);
               Got_S    : Natural;
               Out_Rate : PSX.Audio.Sample_Rate_Hz := V_Info.Sample_Rate;
               WAV_W    : PSX.IO.Files.WAV_Writer;
               C_St     : Status_Code;
            begin
               PSX.Audio.SPU.Decode_Mono_Stream
                 (Data.all, V_Info.Data_Offset, Pay_Len, State, PCM.all, Got_S, Status);
               if Status = Ok and then PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                  Apply_Audio_Enhance_Buffer (PCM, Got_S, Out_Rate, 1, Opts.Audio_Enh, Status);
               end if;
               if Status = Ok then
                  PSX.IO.Files.Open_WAV (WAV_W, Output_Path, Out_Rate, 1, Status);
                  if Status = Ok then
                     PSX.IO.Files.Write_WAV_Samples (WAV_W, PCM.all, Got_S, Status);
                     PSX.IO.Files.Close_WAV (WAV_W, C_St);
                  end if;
               end if;
               Free_PCM (PCM);
            end;
            PSX.IO.Files.Free_Bytes (Data);
            return;
         end if;
      end;

      --  3. Try standalone BS frame (default 320x240)
      declare
         BS_H : PSX.Video.BS.BS_Header;
         B_St : Status_Code;
      begin
         PSX.Video.BS.Parse_Header (Data.all, 0, BS_H, B_St);
         if B_St = Ok then
            declare
               RGB : PSX.IO.Files.Byte_Array_Access := new Byte_Array (0 .. 320 * 240 * 3 - 1);
               Out_W : Natural := 320;
               Out_H : Natural := 240;
            begin
               PSX.Video.BS.Decode_Frame_RGB24
                 (Data.all, 0, Data'Length, 320, 240,
                  PSX.Video.Variants.Variant_Quant_Matrix (PSX.Video.Variants.Variant_Standard_STR),
                  Opts.Chroma, RGB.all, Status);
               if Status = Ok and then PSX.Video.Enhance.Is_Enabled (Opts.Video_Enh) then
                  Apply_Video_Enhance_Buffer (RGB, Out_W, Out_H, Opts.Video_Enh);
               end if;
               if Status = Ok then
                  Write_RGB_Image (Output_Path, Out_W, Out_H, RGB.all, Opts.Image_Fmt, Status);
               end if;
               PSX.IO.Files.Free_Bytes (RGB);
            end;
            PSX.IO.Files.Free_Bytes (Data);
            return;
         end if;
      end;

      PSX.IO.Files.Free_Bytes (Data);
      Status := Unsupported_Variant;
   end Convert_Standalone;

end PSX.App.Controller;
