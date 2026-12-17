with Ada.Command_Line;
with Ada.Containers.Vectors;
with Ada.Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Characters.Handling;
with PSX;
with PSX.CD;
with PSX.Audio.Enhance;
with PSX.Image;
with PSX.Video;
with PSX.Video.Enhance;
with PSX.Video.Variants;
with PSX.Index;
with PSX.IO.Index_File;
with PSX.Concurrency;
with PSX.App.Catalog_Filter;
with PSX.App.Controller;

procedure PSX_CLI_Main is

   package CLI renames Ada.Command_Line;
   package TIO renames Ada.Text_IO;
   package SF  renames Ada.Strings.Fixed;
   package SU  renames Ada.Strings.Unbounded;
   package CH  renames Ada.Characters.Handling;
   use type PSX.Status_Code;
   use type PSX.Index.Item_Kind;
   use type PSX.App.Catalog_Filter.File_Type_Filter;
   use type PSX.App.Controller.Video_Output_Format;

   type ID_Range is record
      First_ID : Natural := 0;
      Last_ID  : Natural := 0;
   end record;

   package ID_Range_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Natural,
      Element_Type => ID_Range);

   procedure Print_Usage is
   begin
      TIO.Put_Line ("PSX-Audio-Video (Ada/SPARK PlayStation 1 Media Converter)");
      TIO.Put_Line ("Usage:");
      TIO.Put_Line ("  psxdec_cli scan <disc.bin|.cue|.iso|.mdf|.ecm> [-o <index.idx>] [--json]");
      TIO.Put_Line ("  psxdec_cli info <index.idx> [filter options] [--json]");
      TIO.Put_Line ("  psxdec_cli extract <disc> [-x <index.idx>] [-i <id|a-b,...> | --all | filters] -o <outdir|-> [options]");
      TIO.Put_Line ("  psxdec_cli convert <input.tim|.vag|.bs|.str|.xa> -o <output> [options]");
      TIO.Put_Line ("Selection & Filtering:");
      TIO.Put_Line ("  -i <spec>                  Item ID, comma list, or range (e.g. 5 or 10-25,42)");
      TIO.Put_Line ("  --type <kind>              all|video|audio|xa|cdda|spu|tim|iso");
      TIO.Put_Line ("  --search <terms>           Keep items matching all space-separated terms");
      TIO.Put_Line ("  --exclude <terms>          Exclude items matching any space-separated term");
      TIO.Put_Line ("  --json                     Emit machine-readable JSON catalog (info/scan)");
      TIO.Put_Line ("General Options:");
      TIO.Put_Line ("  --jobs N                   Worker thread count (default: auto CPU cores)");
      TIO.Put_Line ("  --vfmt avi|png|bmp|y4m     Video output format (default: avi; -o - pipes y4m)");
      TIO.Put_Line ("  --ifmt png|bmp             Image output format (default: png)");
      TIO.Put_Line ("  --palette N                TIM CLUT palette index (default: 0)");
      TIO.Put_Line ("  --all-palettes             Export every CLUT palette for multi-palette TIMs");
      TIO.Put_Line ("  --alpha psx|opaque|stp     TIM transparency handling (default: psx)");
      TIO.Put_Line ("  --chroma nearest|bilinear  MDEC 4:2:0 chroma upsampling");
      TIO.Put_Line ("  --preserve-tree            Mirror ISO-9660 directory tree under output dir");
      TIO.Put_Line ("  --skip-existing            Skip items whose output file already exists");
      TIO.Put_Line ("Video Enhancements (all OFF by default):");
      TIO.Put_Line ("  --deblock                  Adaptive 8x8 MDEC deblocking filter");
      TIO.Put_Line ("  --dering                   3x3 edge-preserving deringing filter");
      TIO.Put_Line ("  --sharpen                  Contrast-adaptive luma sharpening (CAS)");
      TIO.Put_Line ("  --sharpen-amt 0..100       CAS sharpening strength (default: 50; enables --sharpen)");
      TIO.Put_Line ("  --scale 1x|2x|3x|4x        Separable spatial upscaling (default: 1x)");
      TIO.Put_Line ("  --scaler lanczos|bicubic   Upscaling kernel: Lanczos-3 or Catmull-Rom (default: lanczos)");
      TIO.Put_Line ("  --linear-light             12-bit linear-light sRGB upscaling (IEC 61966-2-1)");
      TIO.Put_Line ("  --aspect-4-3               4:3 CRT aspect-ratio correction via rational scaling");
      TIO.Put_Line ("  --clahe                    Hue-safe luminance-only 4x4 tile CLAHE contrast");
      TIO.Put_Line ("  --deband                   Out-of-loop gradient de-banding with TPDF dither");
      TIO.Put_Line ("  --temporal                 3-frame SAD-gated temporal flicker reduction (MCTF)");
      TIO.Put_Line ("Audio Enhancements (all OFF by default):");
      TIO.Put_Line ("  --dc-remove                DC-offset removal + boundary micro-fade de-clicking");
      TIO.Put_Line ("  --dither                   High-pass TPDF dither during audio processing");
      TIO.Put_Line ("  --noise-shape              3rd-order Wannamaker psychoacoustic noise-shaped dither");
      TIO.Put_Line ("  --de-emphasis              Red Book CD-DA 50/15 us shelving de-emphasis filter");
      TIO.Put_Line ("  --ps1-gaussian             PS1 hardware 3-tap Gaussian reconstruction LPF");
      TIO.Put_Line ("  --limit                    Stereo-linked -1.0 dBTP lookahead true-peak limiter");
      TIO.Put_Line ("  --normalize                2-pass ITU-R BS.1770 K-weighted -16 LUFS normalization");
      TIO.Put_Line ("  --wav24                    Export 24-bit PCM WAV archival audio");
      TIO.Put_Line ("  --resample native|44100|48000  Windowed-sinc band-limited audio resampler");
   end Print_Usage;

   function Try_Parse_Natural (S : String; Val : out Natural) return Boolean is
   begin
      Val := Natural'Value (S);
      return True;
   exception
      when others =>
         Val := 0;
         return False;
   end Try_Parse_Natural;

   function Try_Parse_ID_Spec (Spec : String; Ranges : in out ID_Range_Vectors.Vector) return Boolean is
      Pos : Natural := Spec'First;
   begin
      if Spec'Length = 0 then
         return False;
      end if;
      while Pos <= Spec'Last loop
         declare
            Comma : constant Natural := SF.Index (Spec (Pos .. Spec'Last), ",");
            Seg_Last : constant Natural := (if Comma = 0 then Spec'Last else Comma - 1);
            Seg : constant String := SF.Trim (Spec (Pos .. Seg_Last), Ada.Strings.Both);
            Dash : Natural;
            Lo, Hi : Natural;
         begin
            if Seg'Length = 0 then
               return False;
            end if;
            Dash := SF.Index (Seg, "-");
            if Dash = 0 then
               if not Try_Parse_Natural (Seg, Lo) then
                  return False;
               end if;
               Ranges.Append ((First_ID => Lo, Last_ID => Lo));
            else
               if not Try_Parse_Natural (Seg (Seg'First .. Dash - 1), Lo)
                 or else not Try_Parse_Natural (Seg (Dash + 1 .. Seg'Last), Hi)
                 or else Hi < Lo
               then
                  return False;
               end if;
               Ranges.Append ((First_ID => Lo, Last_ID => Hi));
            end if;
            exit when Comma = 0;
            Pos := Comma + 1;
         end;
      end loop;
      return True;
   end Try_Parse_ID_Spec;

   function Matches_ID_Ranges (ID : Natural; Ranges : ID_Range_Vectors.Vector) return Boolean is
   begin
      if Ranges.Is_Empty then
         return True;
      end if;
      for R of Ranges loop
         if ID >= R.First_ID and then ID <= R.Last_ID then
            return True;
         end if;
      end loop;
      return False;
   end Matches_ID_Ranges;

   function JSON_Escape (S : String) return String is
      Res : SU.Unbounded_String := SU.Null_Unbounded_String;
   begin
      for C of S loop
         if C = '"' then
            SU.Append (Res, "\""");
         elsif C = '\' then
            SU.Append (Res, "\\");
         elsif C = ASCII.LF then
            SU.Append (Res, "\n");
         elsif C = ASCII.CR then
            SU.Append (Res, "\r");
         elsif C = ASCII.HT then
            SU.Append (Res, "\t");
         elsif Character'Pos (C) >= 32 then
            SU.Append (Res, C);
         end if;
      end loop;
      return SU.To_String (Res);
   end JSON_Escape;

   function Trim_Nat (V : Natural) return String is
     (SF.Trim (Natural'Image (V), Ada.Strings.Both));

   function Trim_Int (V : Integer) return String is
     (SF.Trim (Integer'Image (V), Ada.Strings.Both));

   function Trim_U64 (V : PSX.U64) return String is
     (SF.Trim (PSX.U64'Image (V), Ada.Strings.Both));

   procedure Print_Catalog_JSON
     (Cat     : PSX.IO.Index_File.Disc_Catalog;
      Visible : PSX.App.Catalog_Filter.Index_Vectors.Vector)
   is
   begin
      TIO.Put_Line ("{");
      TIO.Put_Line ("  ""disc"": """ & JSON_Escape (SU.To_String (Cat.Disc_Path)) & """,");
      TIO.Put_Line ("  ""volume"": """ & JSON_Escape (SU.To_String (Cat.Volume_ID)) & """,");
      TIO.Put_Line ("  ""format"": """ & PSX.CD.Sector_Format'Image (Cat.Sector_Fmt) & """,");
      TIO.Put_Line ("  ""total_sectors"": " & Trim_Nat (Cat.Total_Sectors) & ",");
      TIO.Put_Line ("  ""total_items"": " & Trim_Nat (Natural (Cat.Items.Length)) & ",");
      TIO.Put_Line ("  ""truncated_items"": " & Trim_Nat (Cat.Truncated_Items) & ",");
      TIO.Put_Line ("  ""items"": [");
      for K in 0 .. Natural (Visible.Length) - 1 loop
         declare
            It  : constant PSX.Index.Disc_Item := Cat.Items.Element (Visible.Element (K));
            Sep : constant String := (if K + 1 < Natural (Visible.Length) then "," else "");
         begin
            TIO.Put ("    {""id"": " & Trim_Nat (It.ID)
                     & ", ""parent_id"": " & Trim_Int (It.Parent_ID)
                     & ", ""kind"": """ & PSX.Index.Item_Kind'Image (It.Kind) & """"
                     & ", ""name"": """ & JSON_Escape (PSX.IO.Index_File.Item_Display_Name (It)) & """"
                     & ", ""start_sector"": " & Trim_Nat (It.Start_Sector)
                     & ", ""end_sector"": " & Trim_Nat (It.End_Sector)
                     & ", ""byte_size"": " & Trim_U64 (It.Byte_Size));
            case It.Kind is
               when PSX.Index.Kind_Video_STR =>
                  TIO.Put (", ""variant"": """ & PSX.Video.Variants.Variant_Short_Name (It.Variant) & """"
                           & ", ""width"": " & Trim_Nat (It.Width)
                           & ", ""height"": " & Trim_Nat (It.Height)
                           & ", ""frames"": " & Trim_Nat (It.Frame_Count)
                           & ", ""fps"": " & Trim_Nat (It.FPS_Num));
               when PSX.Index.Kind_Audio_XA =>
                  TIO.Put (", ""sample_rate"": " & Trim_Nat (It.Sample_Rate)
                           & ", ""channels"": " & Trim_Nat (It.Channels)
                           & ", ""bits"": " & Trim_Nat (It.Bits_Per_Sample)
                           & ", ""xa_file"": " & Trim_Nat (Natural (It.XA_File_Number))
                           & ", ""xa_channel"": " & Trim_Nat (Natural (It.XA_Channel)));
               when PSX.Index.Kind_Audio_SPU =>
                  TIO.Put (", ""sample_rate"": " & Trim_Nat (It.Sample_Rate)
                           & ", ""channels"": " & Trim_Nat (It.Channels)
                           & ", ""bits"": " & Trim_Nat (It.Bits_Per_Sample));
               when PSX.Index.Kind_Audio_CDDA =>
                  TIO.Put (", ""track"": " & Trim_Nat (It.CDDA_Track)
                           & ", ""sample_rate"": 44100, ""channels"": 2, ""bits"": 16");
               when PSX.Index.Kind_Image_TIM =>
                  TIO.Put (", ""width"": " & Trim_Nat (It.Width)
                           & ", ""height"": " & Trim_Nat (It.Height)
                           & ", ""palettes"": " & Trim_Nat (It.TIM_Palettes));
               when PSX.Index.Kind_ISO_File =>
                  null;
            end case;
            TIO.Put_Line ("}" & Sep);
         end;
      end loop;
      TIO.Put_Line ("  ]");
      TIO.Put_Line ("}");
   end Print_Catalog_JSON;

   procedure Print_Catalog_Summary
     (Cat     : PSX.IO.Index_File.Disc_Catalog;
      Visible : PSX.App.Catalog_Filter.Index_Vectors.Vector)
   is
   begin
      TIO.Put_Line ("Disc:    " & SU.To_String (Cat.Disc_Path));
      TIO.Put_Line ("Volume:  " & SU.To_String (Cat.Volume_ID));
      TIO.Put_Line ("Format:  " & PSX.CD.Sector_Format'Image (Cat.Sector_Fmt)
                    & " (" & Trim_Nat (Cat.Total_Sectors) & " sectors)");
      TIO.Put_Line ("Items:   " & Trim_Nat (Natural (Visible.Length))
                    & (if Natural (Visible.Length) /= Natural (Cat.Items.Length)
                       then " shown of " & Trim_Nat (Natural (Cat.Items.Length))
                       else ""));
      if Cat.Truncated_Items > 0 then
         TIO.Put_Line
           (TIO.Standard_Error,
            "Warning: catalog reached limit (" & Trim_Nat (PSX.Index.Max_Index_Items)
            & " items); " & Trim_Nat (Cat.Truncated_Items) & " additional item(s) omitted.");
      end if;
      TIO.Put_Line ("------------------------------------------------------------------------");
      for K in 0 .. Natural (Visible.Length) - 1 loop
         declare
            It : constant PSX.Index.Disc_Item := Cat.Items.Element (Visible.Element (K));
         begin
            TIO.Put ("[" & Trim_Nat (It.ID) & "] "
                     & PSX.Index.Item_Kind'Image (It.Kind) & " "
                     & PSX.IO.Index_File.Item_Display_Name (It)
                     & " sectors=" & Trim_Nat (It.Start_Sector)
                     & ".." & Trim_Nat (It.End_Sector));
            case It.Kind is
               when PSX.Index.Kind_Video_STR =>
                  TIO.Put (" variant=" & PSX.Video.Variants.Variant_Short_Name (It.Variant)
                           & " " & Trim_Nat (It.Width) & "x" & Trim_Nat (It.Height)
                           & " frames=" & Trim_Nat (It.Frame_Count)
                           & " fps=" & Trim_Nat (It.FPS_Num));
               when PSX.Index.Kind_Audio_XA =>
                  TIO.Put (" " & Trim_Nat (It.Sample_Rate) & "Hz "
                           & Trim_Nat (It.Channels) & "ch "
                           & Trim_Nat (It.Bits_Per_Sample) & "bit"
                           & " ch=" & Trim_Nat (Natural (It.XA_Channel)));
               when PSX.Index.Kind_Audio_SPU =>
                  TIO.Put (" " & Trim_Nat (It.Sample_Rate) & "Hz "
                           & Trim_Nat (It.Channels) & "ch 4bit SPU");
               when PSX.Index.Kind_Audio_CDDA =>
                  TIO.Put (" track=" & Trim_Nat (It.CDDA_Track)
                           & " 44100Hz 2ch 16bit PCM");
               when PSX.Index.Kind_Image_TIM =>
                  TIO.Put (" " & Trim_Nat (It.Width) & "x" & Trim_Nat (It.Height)
                           & " pals=" & Trim_Nat (It.TIM_Palettes));
               when others =>
                  null;
            end case;
            TIO.New_Line;
         end;
      end loop;
   end Print_Catalog_Summary;

   function Parent_ISO_Path (Cat : PSX.IO.Index_File.Disc_Catalog; Parent_ID : Integer) return String is
   begin
      if Parent_ID < 0 then
         return "";
      end if;
      for K in 0 .. Natural (Cat.Items.Length) - 1 loop
         if Cat.Items.Element (K).ID = Parent_ID then
            return PSX.IO.Index_File.Item_Display_Name (Cat.Items.Element (K));
         end if;
      end loop;
      return "";
   end Parent_ISO_Path;

   Opts          : PSX.App.Controller.Export_Options;
   Out_Path      : SU.Unbounded_String := SU.Null_Unbounded_String;
   Idx_Path      : SU.Unbounded_String := SU.Null_Unbounded_String;
   ID_Ranges     : ID_Range_Vectors.Vector;
   Type_Filter   : PSX.App.Catalog_Filter.File_Type_Filter := PSX.App.Catalog_Filter.Filter_All;
   Search_Query  : SU.Unbounded_String := SU.Null_Unbounded_String;
   Exclude_Query : SU.Unbounded_String := SU.Null_Unbounded_String;
   Emit_JSON     : Boolean := False;
   Extract_All   : Boolean := False;
   St            : PSX.Status_Code := PSX.Ok;
begin
   if CLI.Argument_Count < 2 then
      Print_Usage;
      return;
   end if;

   declare
      Cmd  : constant String := CH.To_Lower (CLI.Argument (1));
      Arg2 : constant String := CLI.Argument (2);
      I    : Positive := 3;
   begin
      while I <= CLI.Argument_Count loop
         declare
            A : constant String := CLI.Argument (I);
         begin
            if A = "-o" and then I < CLI.Argument_Count then
               Out_Path := SU.To_Unbounded_String (CLI.Argument (I + 1));
               I := I + 2;
            elsif A = "-x" and then I < CLI.Argument_Count then
               Idx_Path := SU.To_Unbounded_String (CLI.Argument (I + 1));
               I := I + 2;
            elsif A = "-i" and then I < CLI.Argument_Count then
               if not Try_Parse_ID_Spec (CLI.Argument (I + 1), ID_Ranges) then
                  TIO.Put_Line (TIO.Standard_Error, "Invalid item ID spec: " & CLI.Argument (I + 1));
                  CLI.Set_Exit_Status (CLI.Failure);
                  return;
               end if;
               I := I + 2;
            elsif A = "--type" and then I < CLI.Argument_Count then
               declare
                  T : constant String := CH.To_Lower (CLI.Argument (I + 1));
               begin
                  if T = "all" then
                     Type_Filter := PSX.App.Catalog_Filter.Filter_All;
                  elsif T = "video" or else T = "str" then
                     Type_Filter := PSX.App.Catalog_Filter.Filter_Video_STR;
                  elsif T = "audio" then
                     Type_Filter := PSX.App.Catalog_Filter.Filter_Audio_All;
                  elsif T = "xa" then
                     Type_Filter := PSX.App.Catalog_Filter.Filter_Audio_XA;
                  elsif T = "cdda" then
                     Type_Filter := PSX.App.Catalog_Filter.Filter_Audio_CDDA;
                  elsif T = "spu" or else T = "vag" then
                     Type_Filter := PSX.App.Catalog_Filter.Filter_Audio_SPU;
                  elsif T = "tim" or else T = "image" then
                     Type_Filter := PSX.App.Catalog_Filter.Filter_Image_TIM;
                  elsif T = "iso" then
                     Type_Filter := PSX.App.Catalog_Filter.Filter_ISO_File;
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --type value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
               end;
               I := I + 2;
            elsif A = "--search" and then I < CLI.Argument_Count then
               Search_Query := SU.To_Unbounded_String (CLI.Argument (I + 1));
               I := I + 2;
            elsif A = "--exclude" and then I < CLI.Argument_Count then
               Exclude_Query := SU.To_Unbounded_String (CLI.Argument (I + 1));
               I := I + 2;
            elsif A = "--json" then
               Emit_JSON := True;
               I := I + 1;
            elsif A = "--all" then
               Extract_All := True;
               I := I + 1;
            elsif A = "--all-palettes" then
               Opts.All_Palettes := True;
               I := I + 1;
            elsif A = "--preserve-tree" then
               Opts.Preserve_Tree := True;
               I := I + 1;
            elsif A = "--skip-existing" then
               Opts.Skip_Existing := True;
               I := I + 1;
            elsif A = "--alpha" and then I < CLI.Argument_Count then
               declare
                  V : constant String := CH.To_Lower (CLI.Argument (I + 1));
               begin
                  if V = "opaque" then
                     Opts.Alpha := PSX.Image.Alpha_Opaque;
                  elsif V = "psx" or else V = "transparent" then
                     Opts.Alpha := PSX.Image.Alpha_PSX_Transparency;
                  elsif V = "stp" then
                     Opts.Alpha := PSX.Image.Alpha_STP_Only;
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --alpha value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
               end;
               I := I + 2;
            elsif A = "--jobs" and then I < CLI.Argument_Count then
               if not Try_Parse_Natural (CLI.Argument (I + 1), Opts.Jobs) then
                  TIO.Put_Line (TIO.Standard_Error, "Invalid --jobs value: " & CLI.Argument (I + 1));
                  CLI.Set_Exit_Status (CLI.Failure);
                  return;
               end if;
               I := I + 2;
            elsif A = "--palette" and then I < CLI.Argument_Count then
               if not Try_Parse_Natural (CLI.Argument (I + 1), Opts.Palette_Idx) then
                  TIO.Put_Line (TIO.Standard_Error, "Invalid --palette value: " & CLI.Argument (I + 1));
                  CLI.Set_Exit_Status (CLI.Failure);
                  return;
               end if;
               I := I + 2;
            elsif A = "--vfmt" and then I < CLI.Argument_Count then
               declare
                  V : constant String := CH.To_Lower (CLI.Argument (I + 1));
               begin
                  if V = "png" then
                     Opts.Video_Fmt := PSX.App.Controller.Video_PNG_Seq;
                  elsif V = "bmp" then
                     Opts.Video_Fmt := PSX.App.Controller.Video_BMP_Seq;
                  elsif V = "avi" then
                     Opts.Video_Fmt := PSX.App.Controller.Video_AVI_RGB24;
                  elsif V = "y4m" then
                     Opts.Video_Fmt := PSX.App.Controller.Video_Y4M;
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --vfmt value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
               end;
               I := I + 2;
            elsif A = "--ifmt" and then I < CLI.Argument_Count then
               declare
                  V : constant String := CH.To_Lower (CLI.Argument (I + 1));
               begin
                  if V = "bmp" then
                     Opts.Image_Fmt := PSX.App.Controller.Image_BMP;
                  elsif V = "png" then
                     Opts.Image_Fmt := PSX.App.Controller.Image_PNG;
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --ifmt value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
               end;
               I := I + 2;
            elsif A = "--chroma" and then I < CLI.Argument_Count then
               declare
                  V : constant String := CH.To_Lower (CLI.Argument (I + 1));
               begin
                  if V = "bilinear" then
                     Opts.Chroma := PSX.Video.Chroma_Bilinear;
                  elsif V = "nearest" then
                     Opts.Chroma := PSX.Video.Chroma_Nearest;
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --chroma value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
               end;
               I := I + 2;
            elsif A = "--deblock" then
               Opts.Video_Enh.Deblock := True;
               I := I + 1;
            elsif A = "--dering" then
               Opts.Video_Enh.Dering := True;
               I := I + 1;
            elsif A = "--sharpen" then
               Opts.Video_Enh.Sharpen := True;
               I := I + 1;
            elsif A = "--sharpen-amt" and then I < CLI.Argument_Count then
               declare
                  Parsed_Amt : Natural;
               begin
                  if not Try_Parse_Natural (CLI.Argument (I + 1), Parsed_Amt) then
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --sharpen-amt value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
                  declare
                     Amt : constant Natural := Natural'Min (100, Parsed_Amt);
                  begin
                     Opts.Video_Enh.Sharpen_Amt := PSX.Video.Enhance.Sharpen_Amount (Amt);
                     Opts.Video_Enh.Sharpen     := (Amt > 0);
                  end;
               end;
               I := I + 2;
            elsif A = "--scale" and then I < CLI.Argument_Count then
               declare
                  S : constant String := CH.To_Lower (CLI.Argument (I + 1));
               begin
                  if S = "1x" or else S = "1" then
                     Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_1x;
                  elsif S = "2x" or else S = "2" then
                     Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_2x;
                  elsif S = "3x" or else S = "3" then
                     Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_3x;
                  elsif S = "4x" or else S = "4" then
                     Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_4x;
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --scale value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
               end;
               I := I + 2;
            elsif A = "--scaler" and then I < CLI.Argument_Count then
               declare
                  K : constant String := CH.To_Lower (CLI.Argument (I + 1));
               begin
                  if K = "bicubic" or else K = "catmull" or else K = "catmull-rom" then
                     Opts.Video_Enh.Scaler := PSX.Video.Enhance.Kernel_Catmull_Rom;
                  elsif K = "lanczos" or else K = "lanczos3" or else K = "lanczos-3" then
                     Opts.Video_Enh.Scaler := PSX.Video.Enhance.Kernel_Lanczos3;
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --scaler value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
               end;
               I := I + 2;
            elsif A = "--linear-light" then
               Opts.Video_Enh.Linear_Light := True;
               I := I + 1;
            elsif A = "--aspect-4-3" or else A = "--aspect-43" then
               Opts.Video_Enh.Aspect_4_3 := True;
               I := I + 1;
            elsif A = "--clahe" then
               Opts.Video_Enh.Contrast_CLAHE := True;
               I := I + 1;
            elsif A = "--deband" then
               Opts.Video_Enh.Deband := True;
               I := I + 1;
            elsif A = "--temporal" then
               Opts.Video_Enh.Temporal_Denoise := True;
               I := I + 1;
            elsif A = "--dc-remove" then
               Opts.Audio_Enh.DC_Remove := True;
               I := I + 1;
            elsif A = "--dither" then
               Opts.Audio_Enh.Dither := True;
               I := I + 1;
            elsif A = "--noise-shape" then
               Opts.Audio_Enh.Noise_Shape := True;
               I := I + 1;
            elsif A = "--de-emphasis" then
               Opts.Audio_Enh.De_Emphasis := True;
               I := I + 1;
            elsif A = "--ps1-gaussian" then
               Opts.Audio_Enh.PS1_Gaussian := True;
               I := I + 1;
            elsif A = "--limit" then
               Opts.Audio_Enh.True_Peak := True;
               I := I + 1;
            elsif A = "--normalize" then
               Opts.Audio_Enh.Normalize := True;
               I := I + 1;
            elsif A = "--wav24" then
               Opts.Audio_Enh.Bits_24 := True;
               I := I + 1;
            elsif A = "--resample" and then I < CLI.Argument_Count then
               declare
                  R : constant String := CH.To_Lower (CLI.Argument (I + 1));
               begin
                  if R = "44100" or else R = "44.1k" or else R = "44.1khz" then
                     Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_44100;
                  elsif R = "48000" or else R = "48k" or else R = "48khz" then
                     Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_48000;
                  elsif R = "native" then
                     Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_Native;
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Invalid --resample value: " & CLI.Argument (I + 1));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
               end;
               I := I + 2;
            elsif A = "-o" or else A = "-x" or else A = "-i"
              or else A = "--type" or else A = "--search" or else A = "--exclude"
              or else A = "--alpha" or else A = "--jobs" or else A = "--palette"
              or else A = "--vfmt" or else A = "--ifmt"
              or else A = "--chroma" or else A = "--sharpen-amt"
              or else A = "--scale" or else A = "--scaler"
              or else A = "--resample"
            then
               TIO.Put_Line (TIO.Standard_Error, "Missing value for option: " & A);
               CLI.Set_Exit_Status (CLI.Failure);
               return;
            else
               TIO.Put_Line (TIO.Standard_Error, "Unknown option: " & A);
               CLI.Set_Exit_Status (CLI.Failure);
               return;
            end if;
         end;
      end loop;

      if Cmd = "scan" then
         declare
            Cat     : PSX.IO.Index_File.Disc_Catalog;
            Visible : PSX.App.Catalog_Filter.Index_Vectors.Vector;
         begin
            if not Emit_JSON then
               TIO.Put_Line ("Scanning disc (concurrent read-ahead): " & Arg2);
            end if;
            PSX.App.Controller.Scan_Disc (Arg2, Cat, null, null, St);
            if St /= PSX.Ok then
               TIO.Put_Line (TIO.Standard_Error, "Scan failed: " & PSX.Status_Code'Image (St));
               CLI.Set_Exit_Status (CLI.Failure);
               return;
            end if;
            PSX.App.Catalog_Filter.Filter_Catalog
              (Cat, Type_Filter, SU.To_String (Search_Query), Visible, SU.To_String (Exclude_Query));
            if Emit_JSON then
               Print_Catalog_JSON (Cat, Visible);
            else
               Print_Catalog_Summary (Cat, Visible);
            end if;
            if SU.Length (Out_Path) > 0 then
               PSX.IO.Index_File.Save_Index (SU.To_String (Out_Path), Cat, St);
               if St = PSX.Ok then
                  if not Emit_JSON then
                     TIO.Put_Line ("Saved index to " & SU.To_String (Out_Path));
                  end if;
               else
                  TIO.Put_Line (TIO.Standard_Error, "Failed to save index: " & PSX.Status_Code'Image (St));
                  CLI.Set_Exit_Status (CLI.Failure);
               end if;
            end if;
         end;

      elsif Cmd = "info" then
         declare
            Cat     : PSX.IO.Index_File.Disc_Catalog;
            Raw_Vis : PSX.App.Catalog_Filter.Index_Vectors.Vector;
            Visible : PSX.App.Catalog_Filter.Index_Vectors.Vector;
         begin
            PSX.IO.Index_File.Load_Index (Arg2, Cat, St);
            if St /= PSX.Ok then
               TIO.Put_Line (TIO.Standard_Error, "Failed to load index: " & PSX.Status_Code'Image (St));
               CLI.Set_Exit_Status (CLI.Failure);
               return;
            end if;
            PSX.App.Catalog_Filter.Filter_Catalog
              (Cat, Type_Filter, SU.To_String (Search_Query), Raw_Vis, SU.To_String (Exclude_Query));
            for Idx of Raw_Vis loop
               if Matches_ID_Ranges (Cat.Items.Element (Idx).ID, ID_Ranges) then
                  Visible.Append (Idx);
               end if;
            end loop;
            if Emit_JSON then
               Print_Catalog_JSON (Cat, Visible);
            else
               Print_Catalog_Summary (Cat, Visible);
            end if;
         end;

      elsif Cmd = "extract" then
         declare
            Cat        : PSX.IO.Index_File.Disc_Catalog;
            Pipe_Mode  : constant Boolean :=
              SU.To_String (Out_Path) = "-";
            Out_Dir    : constant String :=
              (if Pipe_Mode then ""
               elsif SU.Length (Out_Path) > 0 then SU.To_String (Out_Path)
               else "psx_extracted");
            Log_Out    : constant TIO.File_Access :=
              (if Pipe_Mode then TIO.Standard_Error else TIO.Standard_Output);
            Has_Filter : constant Boolean :=
              Type_Filter /= PSX.App.Catalog_Filter.Filter_All
              or else SU.Length (Search_Query) > 0
              or else SU.Length (Exclude_Query) > 0
              or else not ID_Ranges.Is_Empty;
            Ok_Cnt     : Natural := 0;
            Fail_Cnt   : Natural := 0;
         begin
            if Pipe_Mode then
               if Opts.Video_Fmt /= PSX.App.Controller.Video_Y4M then
                  TIO.Put_Line (TIO.Standard_Error, "-o - stdout piping requires --vfmt y4m.");
                  CLI.Set_Exit_Status (CLI.Failure);
                  return;
               end if;
               Opts.Y4M_To_Stdout := True;
            end if;

            if SU.Length (Idx_Path) > 0 then
               PSX.IO.Index_File.Load_Index (SU.To_String (Idx_Path), Cat, St);
            else
               PSX.App.Controller.Scan_Disc (Arg2, Cat, null, null, St);
            end if;
            if St /= PSX.Ok then
               TIO.Put_Line (TIO.Standard_Error, "Index/scan failed: " & PSX.Status_Code'Image (St));
               CLI.Set_Exit_Status (CLI.Failure);
               return;
            end if;

            if Cat.Truncated_Items > 0 then
               TIO.Put_Line
                 (TIO.Standard_Error,
                  "Warning: catalog truncated (" & Trim_Nat (Cat.Truncated_Items) & " item(s) omitted).");
            end if;

            TIO.Put_Line
              (Log_Out.all,
               "Using" & Positive'Image (PSX.Concurrency.Default_Worker_Count (Opts.Jobs))
               & " worker task(s).");

            if (Extract_All or else not Has_Filter) and then not Pipe_Mode then
               PSX.App.Controller.Extract_All_Media
                 (Arg2, Cat, Out_Dir, Opts, null, null, Ok_Cnt, Fail_Cnt, St);
               TIO.Put_Line
                 (Log_Out.all,
                  "Extracted:" & Natural'Image (Ok_Cnt) & " ok,"
                  & Natural'Image (Fail_Cnt) & " failed.");
               if St /= PSX.Ok or else Fail_Cnt > 0 then
                  TIO.Put_Line (TIO.Standard_Error, "Batch extraction status: " & PSX.Status_Code'Image (St));
                  CLI.Set_Exit_Status (CLI.Failure);
               end if;
            else
               declare
                  Raw_Vis  : PSX.App.Catalog_Filter.Index_Vectors.Vector;
                  Selected : PSX.IO.Index_File.Item_Vectors.Vector;
               begin
                  PSX.App.Catalog_Filter.Filter_Catalog
                    (Cat, Type_Filter, SU.To_String (Search_Query), Raw_Vis, SU.To_String (Exclude_Query));
                  for Idx of Raw_Vis loop
                     declare
                        It : constant PSX.Index.Disc_Item := Cat.Items.Element (Idx);
                     begin
                        if Matches_ID_Ranges (It.ID, ID_Ranges) then
                           Selected.Append (It);
                        end if;
                     end;
                  end loop;

                  if Selected.Is_Empty then
                     TIO.Put_Line (TIO.Standard_Error, "No matching items found.");
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;

                  if Pipe_Mode then
                     if Natural (Selected.Length) /= 1
                       or else Selected.First_Element.Kind /= PSX.Index.Kind_Video_STR
                     then
                        TIO.Put_Line
                          (TIO.Standard_Error,
                           "-o - requires exactly 1 matching video (STR) item.");
                        CLI.Set_Exit_Status (CLI.Failure);
                        return;
                     end if;
                     PSX.App.Controller.Extract_Item
                       (Arg2, Selected.First_Element, "", Opts, null, null, St);
                     if St /= PSX.Ok then
                        TIO.Put_Line (TIO.Standard_Error, "Y4M pipe error: " & PSX.Status_Code'Image (St));
                        CLI.Set_Exit_Status (CLI.Failure);
                     end if;
                  elsif Natural (Selected.Length) = 1 then
                     declare
                        It : constant PSX.Index.Disc_Item := Selected.First_Element;
                     begin
                        PSX.App.Controller.Extract_Item
                          (Arg2, It, Out_Dir, Opts, null, null, St,
                           Parent_Path => Parent_ISO_Path (Cat, It.Parent_ID));
                        if St = PSX.Ok then
                           TIO.Put_Line
                             (Log_Out.all,
                              "Extracted item " & Trim_Nat (It.ID) & " to " & Out_Dir);
                        else
                           TIO.Put_Line (TIO.Standard_Error, "Extraction error: " & PSX.Status_Code'Image (St));
                           CLI.Set_Exit_Status (CLI.Failure);
                        end if;
                     end;
                  else
                     declare
                        Sub_Cat : PSX.IO.Index_File.Disc_Catalog;
                        M_Ok    : Natural := 0;
                        M_Fail  : Natural := 0;
                        Sub_St  : PSX.Status_Code := PSX.Ok;
                     begin
                        Sub_Cat.Disc_Path := Cat.Disc_Path;
                        --  Include ISO parents when Preserve_Tree is active so Extract_All_Media resolves them
                        if Opts.Preserve_Tree then
                           for It of Cat.Items loop
                              if It.Kind = PSX.Index.Kind_ISO_File then
                                 Sub_Cat.Items.Append (It);
                              end if;
                           end loop;
                        end if;
                        for It of Selected loop
                           if It.Kind /= PSX.Index.Kind_ISO_File then
                              Sub_Cat.Items.Append (It);
                           end if;
                        end loop;

                        PSX.App.Controller.Extract_All_Media
                          (Arg2, Sub_Cat, Out_Dir, Opts, null, null, M_Ok, M_Fail, Sub_St);
                        Ok_Cnt   := M_Ok;
                        Fail_Cnt := M_Fail;
                        St       := Sub_St;

                        for It of Selected loop
                           if It.Kind = PSX.Index.Kind_ISO_File then
                              PSX.App.Controller.Extract_Item
                                (Arg2, It, Out_Dir, Opts, null, null, Sub_St);
                              if Sub_St = PSX.Ok then
                                 Ok_Cnt := Ok_Cnt + 1;
                              else
                                 Fail_Cnt := Fail_Cnt + 1;
                                 if St = PSX.Ok then
                                    St := Sub_St;
                                 end if;
                              end if;
                           end if;
                        end loop;

                        TIO.Put_Line
                          (Log_Out.all,
                           "Extracted:" & Natural'Image (Ok_Cnt) & " ok,"
                           & Natural'Image (Fail_Cnt) & " failed.");
                        if St /= PSX.Ok or else Fail_Cnt > 0 then
                           TIO.Put_Line
                             (TIO.Standard_Error,
                              "Batch extraction status: " & PSX.Status_Code'Image (St));
                           CLI.Set_Exit_Status (CLI.Failure);
                        end if;
                     end;
                  end if;
               end;
            end if;
         end;

      elsif Cmd = "convert" then
         declare
            Dest : constant String :=
              (if SU.Length (Out_Path) > 0 then SU.To_String (Out_Path) else Arg2 & ".out");
         begin
            PSX.App.Controller.Convert_Standalone (Arg2, Dest, Opts, null, null, St);
            if St = PSX.Ok then
               TIO.Put_Line ("Converted " & Arg2 & " -> " & Dest);
            else
               TIO.Put_Line (TIO.Standard_Error, "Conversion failed: " & PSX.Status_Code'Image (St));
               CLI.Set_Exit_Status (CLI.Failure);
            end if;
         end;
      else
         TIO.Put_Line (TIO.Standard_Error, "Unknown command: " & Cmd);
         Print_Usage;
         CLI.Set_Exit_Status (CLI.Failure);
      end if;
   end;
exception
   when others =>
      TIO.Put_Line (TIO.Standard_Error, "Unexpected fatal error.");
      CLI.Set_Exit_Status (CLI.Failure);
end PSX_CLI_Main;
