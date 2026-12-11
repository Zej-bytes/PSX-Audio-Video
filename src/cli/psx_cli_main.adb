with Ada.Command_Line;
with Ada.Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded;
with Ada.Characters.Handling;
with PSX;
with PSX.CD;
with PSX.Audio.Enhance;
with PSX.Video;
with PSX.Video.Enhance;
with PSX.Video.Variants;
with PSX.Index;
with PSX.IO.Index_File;
with PSX.Concurrency;
with PSX.App.Controller;

procedure PSX_CLI_Main is

   package CLI renames Ada.Command_Line;
   package TIO renames Ada.Text_IO;
   package SF  renames Ada.Strings.Fixed;
   package SU  renames Ada.Strings.Unbounded;
   package CH  renames Ada.Characters.Handling;
   use type PSX.Status_Code;

   procedure Print_Usage is
   begin
      TIO.Put_Line ("PSX-Audio-Video (Ada/SPARK PlayStation 1 Media Converter)");
      TIO.Put_Line ("Usage:");
      TIO.Put_Line ("  psxdec_cli scan <disc.bin|.cue|.iso|.mdf> [-o <index.idx>]");
      TIO.Put_Line ("  psxdec_cli info <index.idx>");
      TIO.Put_Line ("  psxdec_cli extract <disc> -x <index.idx> [-i <id> | --all] -o <outdir> [options]");
      TIO.Put_Line ("  psxdec_cli convert <input.tim|.vag|.bs|.str|.xa> -o <output> [options]");
      TIO.Put_Line ("Options:");
      TIO.Put_Line ("  --jobs N                   Worker thread count (default: auto CPU cores)");
      TIO.Put_Line ("  --vfmt avi|png|bmp|y4m     Video output format (default: avi)");
      TIO.Put_Line ("  --ifmt png|bmp             Image output format (default: png)");
      TIO.Put_Line ("  --palette N                TIM CLUT palette index (default: 0)");
      TIO.Put_Line ("  --chroma nearest|bilinear  MDEC 4:2:0 chroma upsampling");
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

   procedure Print_Catalog_Summary (Cat : PSX.IO.Index_File.Disc_Catalog) is
   begin
      TIO.Put_Line ("Disc:    " & SU.To_String (Cat.Disc_Path));
      TIO.Put_Line ("Volume:  " & SU.To_String (Cat.Volume_ID));
      TIO.Put_Line ("Format:  " & PSX.CD.Sector_Format'Image (Cat.Sector_Fmt)
                    & " (" & SF.Trim (PSX.Sector_Count'Image (Cat.Total_Sectors), Ada.Strings.Both) & " sectors)");
      TIO.Put_Line ("Items:   " & SF.Trim (Natural'Image (Natural (Cat.Items.Length)), Ada.Strings.Both));
      TIO.Put_Line ("------------------------------------------------------------------------");
      for I in 0 .. Natural (Cat.Items.Length) - 1 loop
         declare
            It : constant PSX.Index.Disc_Item := Cat.Items.Element (I);
         begin
            TIO.Put ("[" & SF.Trim (Natural'Image (It.ID), Ada.Strings.Both) & "] "
                     & PSX.Index.Item_Kind'Image (It.Kind) & " "
                     & PSX.IO.Index_File.Item_Display_Name (It)
                     & " sectors=" & SF.Trim (PSX.Sector_Index'Image (It.Start_Sector), Ada.Strings.Both)
                     & ".." & SF.Trim (PSX.Sector_Index'Image (It.End_Sector), Ada.Strings.Both));
            case It.Kind is
               when PSX.Index.Kind_Video_STR =>
                  TIO.Put (" variant=" & PSX.Video.Variants.Variant_Short_Name (It.Variant)
                           & " " & SF.Trim (Natural'Image (It.Width), Ada.Strings.Both) & "x"
                           & SF.Trim (Natural'Image (It.Height), Ada.Strings.Both)
                           & " frames=" & SF.Trim (Natural'Image (It.Frame_Count), Ada.Strings.Both)
                           & " fps=" & SF.Trim (Positive'Image (It.FPS_Num), Ada.Strings.Both));
               when PSX.Index.Kind_Audio_XA =>
                  TIO.Put (" " & SF.Trim (Natural'Image (It.Sample_Rate), Ada.Strings.Both) & "Hz "
                           & SF.Trim (Natural'Image (It.Channels), Ada.Strings.Both) & "ch "
                           & SF.Trim (Natural'Image (It.Bits_Per_Sample), Ada.Strings.Both) & "bit"
                           & " ch=" & SF.Trim (PSX.U8'Image (It.XA_Channel), Ada.Strings.Both));
               when PSX.Index.Kind_Audio_CDDA =>
                  TIO.Put (" track=" & SF.Trim (Natural'Image (It.CDDA_Track), Ada.Strings.Both)
                           & " 44100Hz 2ch 16bit PCM");
               when PSX.Index.Kind_Image_TIM =>
                  TIO.Put (" " & SF.Trim (Natural'Image (It.Width), Ada.Strings.Both) & "x"
                           & SF.Trim (Natural'Image (It.Height), Ada.Strings.Both)
                           & " pals=" & SF.Trim (Positive'Image (It.TIM_Palettes), Ada.Strings.Both));
               when others =>
                  null;
            end case;
            TIO.New_Line;
         end;
      end loop;
   end Print_Catalog_Summary;

   function Try_Parse_Natural (S : String; Val : out Natural) return Boolean is
   begin
      Val := Natural'Value (S);
      return True;
   exception
      when others =>
         Val := 0;
         return False;
   end Try_Parse_Natural;

   Opts          : PSX.App.Controller.Export_Options;
   Out_Path      : SU.Unbounded_String := SU.Null_Unbounded_String;
   Idx_Path      : SU.Unbounded_String := SU.Null_Unbounded_String;
   Target_ID     : Natural := 0;
   Has_Target_ID : Boolean := False;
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
               if not Try_Parse_Natural (CLI.Argument (I + 1), Target_ID) then
                  TIO.Put_Line (TIO.Standard_Error, "Invalid item ID: " & CLI.Argument (I + 1));
                  CLI.Set_Exit_Status (CLI.Failure);
                  return;
               end if;
               Has_Target_ID := True;
               I := I + 2;
            elsif A = "--all" then
               Extract_All := True;
               I := I + 1;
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
              or else A = "--jobs" or else A = "--palette"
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
            Cat : PSX.IO.Index_File.Disc_Catalog;
         begin
            TIO.Put_Line ("Scanning disc (concurrent read-ahead): " & Arg2);
            PSX.App.Controller.Scan_Disc (Arg2, Cat, null, null, St);
            if St /= PSX.Ok then
               TIO.Put_Line (TIO.Standard_Error, "Scan failed: " & PSX.Status_Code'Image (St));
               CLI.Set_Exit_Status (CLI.Failure);
               return;
            end if;
            Print_Catalog_Summary (Cat);
            if SU.Length (Out_Path) > 0 then
               PSX.IO.Index_File.Save_Index (SU.To_String (Out_Path), Cat, St);
               if St = PSX.Ok then
                  TIO.Put_Line ("Saved index to " & SU.To_String (Out_Path));
               else
                  TIO.Put_Line (TIO.Standard_Error, "Failed to save index: " & PSX.Status_Code'Image (St));
                  CLI.Set_Exit_Status (CLI.Failure);
               end if;
            end if;
         end;

      elsif Cmd = "info" then
         declare
            Cat : PSX.IO.Index_File.Disc_Catalog;
         begin
            PSX.IO.Index_File.Load_Index (Arg2, Cat, St);
            if St /= PSX.Ok then
               TIO.Put_Line (TIO.Standard_Error, "Failed to load index: " & PSX.Status_Code'Image (St));
               CLI.Set_Exit_Status (CLI.Failure);
               return;
            end if;
            Print_Catalog_Summary (Cat);
         end;

      elsif Cmd = "extract" then
         declare
            Cat      : PSX.IO.Index_File.Disc_Catalog;
            Out_Dir  : constant String :=
              (if SU.Length (Out_Path) > 0 then SU.To_String (Out_Path) else "psx_extracted");
            Ok_Cnt   : Natural := 0;
            Fail_Cnt : Natural := 0;
         begin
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

            TIO.Put_Line ("Using" & Positive'Image (PSX.Concurrency.Default_Worker_Count (Opts.Jobs))
                          & " worker task(s).");

            if Extract_All or else not Has_Target_ID then
               PSX.App.Controller.Extract_All_Media
                 (Arg2, Cat, Out_Dir, Opts, null, null, Ok_Cnt, Fail_Cnt, St);
               TIO.Put_Line ("Extracted:" & Natural'Image (Ok_Cnt) & " ok,"
                             & Natural'Image (Fail_Cnt) & " failed.");
               if St /= PSX.Ok or else Fail_Cnt > 0 then
                  TIO.Put_Line (TIO.Standard_Error, "Batch extraction status: " & PSX.Status_Code'Image (St));
                  CLI.Set_Exit_Status (CLI.Failure);
               end if;
            else
               declare
                  Found : Boolean := False;
               begin
                  for K in 0 .. Natural (Cat.Items.Length) - 1 loop
                     if Cat.Items.Element (K).ID = Target_ID then
                        PSX.App.Controller.Extract_Item
                          (Arg2, Cat.Items.Element (K), Out_Dir, Opts, null, null, St);
                        Found := True;
                        exit;
                     end if;
                  end loop;
                  if not Found then
                     TIO.Put_Line (TIO.Standard_Error, "Item ID not found:" & Natural'Image (Target_ID));
                     CLI.Set_Exit_Status (CLI.Failure);
                     return;
                  end if;
                  if St = PSX.Ok then
                     TIO.Put_Line ("Extracted item" & Natural'Image (Target_ID) & " to " & Out_Dir);
                  else
                     TIO.Put_Line (TIO.Standard_Error, "Extraction error: " & PSX.Status_Code'Image (St));
                     CLI.Set_Exit_Status (CLI.Failure);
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
