with Ada.Command_Line;
with Ada.Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Characters.Handling;
with PSX; use PSX;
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

   use Ada.Command_Line;
   use Ada.Text_IO;
   use Ada.Strings;
   use Ada.Strings.Fixed;
   use Ada.Characters.Handling;

   procedure Print_Usage is
   begin
      Put_Line ("PSX-Audio-Video (Ada/SPARK PlayStation 1 Media Converter)");
      Put_Line ("Usage:");
      Put_Line ("  psxdec_cli scan <disc.bin|.cue|.iso|.mdf> [-o <index.idx>]");
      Put_Line ("  psxdec_cli info <index.idx>");
      Put_Line ("  psxdec_cli extract <disc> -x <index.idx> [-i <id> | --all] -o <outdir> [options]");
      Put_Line ("  psxdec_cli convert <input.tim|.vag|.bs|.str|.xa> -o <output> [options]");
      Put_Line ("Options:");
      Put_Line ("  --jobs N                   Worker thread count (default: auto CPU cores)");
      Put_Line ("  --vfmt avi|png|bmp         Video output format (default: avi)");
      Put_Line ("  --ifmt png|bmp             Image output format (default: png)");
      Put_Line ("  --palette N                TIM CLUT palette index (default: 0)");
      Put_Line ("  --chroma nearest|bilinear  MDEC 4:2:0 chroma upsampling");
      Put_Line ("Video Enhancements (all OFF by default):");
      Put_Line ("  --deblock                  Adaptive 8x8 MDEC deblocking filter");
      Put_Line ("  --dering                   3x3 edge-preserving deringing filter");
      Put_Line ("  --sharpen                  Contrast-adaptive luma sharpening (CAS)");
      Put_Line ("  --sharpen-amt 0..100       CAS sharpening strength (default: 50; enables --sharpen)");
      Put_Line ("  --scale 1x|2x|3x|4x        Separable spatial upscaling (default: 1x)");
      Put_Line ("  --scaler lanczos|bicubic   Upscaling kernel: Lanczos-3 or Catmull-Rom (default: lanczos)");
      Put_Line ("Audio Enhancements (all OFF by default):");
      Put_Line ("  --dc-remove                DC-offset removal + boundary micro-fade de-clicking");
      Put_Line ("  --resample native|44100|48000  Windowed-sinc band-limited audio resampler");
   end Print_Usage;

   procedure Print_Catalog_Summary (Cat : PSX.IO.Index_File.Disc_Catalog) is
   begin
      Put_Line ("Disc:    " & To_String (Cat.Disc_Path));
      Put_Line ("Volume:  " & To_String (Cat.Volume_ID));
      Put_Line ("Format:  " & PSX.CD.Sector_Format'Image (Cat.Sector_Fmt)
                & " (" & Trim (Sector_Count'Image (Cat.Total_Sectors), Both) & " sectors)");
      Put_Line ("Items:   " & Trim (Natural'Image (Natural (Cat.Items.Length)), Both));
      Put_Line ("------------------------------------------------------------------------");
      for I in 0 .. Natural (Cat.Items.Length) - 1 loop
         declare
            It : constant PSX.Index.Disc_Item := Cat.Items.Element (I);
         begin
            Put ("[" & Trim (Natural'Image (It.ID), Both) & "] "
                 & PSX.Index.Item_Kind'Image (It.Kind) & " "
                 & PSX.IO.Index_File.Item_Display_Name (It)
                 & " sectors=" & Trim (Sector_Index'Image (It.Start_Sector), Both)
                 & ".." & Trim (Sector_Index'Image (It.End_Sector), Both));
            case It.Kind is
               when PSX.Index.Kind_Video_STR =>
                  Put (" variant=" & PSX.Video.Variants.Variant_Short_Name (It.Variant)
                       & " " & Trim (Natural'Image (It.Width), Both) & "x"
                       & Trim (Natural'Image (It.Height), Both)
                       & " frames=" & Trim (Natural'Image (It.Frame_Count), Both)
                       & " fps=" & Trim (Positive'Image (It.FPS_Num), Both));
               when PSX.Index.Kind_Audio_XA =>
                  Put (" " & Trim (Natural'Image (It.Sample_Rate), Both) & "Hz "
                       & Trim (Natural'Image (It.Channels), Both) & "ch "
                       & Trim (Natural'Image (It.Bits_Per_Sample), Both) & "bit"
                       & " ch=" & Trim (U8'Image (It.XA_Channel), Both));
               when PSX.Index.Kind_Audio_CDDA =>
                  Put (" track=" & Trim (Natural'Image (It.CDDA_Track), Both)
                       & " 44100Hz 2ch 16bit PCM");
               when PSX.Index.Kind_Image_TIM =>
                  Put (" " & Trim (Natural'Image (It.Width), Both) & "x"
                       & Trim (Natural'Image (It.Height), Both)
                       & " pals=" & Trim (Positive'Image (It.TIM_Palettes), Both));
               when others =>
                  null;
            end case;
            New_Line;
         end;
      end loop;
   end Print_Catalog_Summary;

   Opts        : PSX.App.Controller.Export_Options;
   Out_Path    : Unbounded_String := Null_Unbounded_String;
   Idx_Path    : Unbounded_String := Null_Unbounded_String;
   Target_ID   : Integer := -1;
   Extract_All : Boolean := False;
   St          : Status_Code := Ok;
begin
   if Argument_Count < 2 then
      Print_Usage;
      return;
   end if;

   declare
      Cmd : constant String := To_Lower (Argument (1));
      Arg2 : constant String := Argument (2);
      I   : Positive := 3;
   begin
      while I <= Argument_Count loop
         declare
            A : constant String := Argument (I);
         begin
            if A = "-o" and then I < Argument_Count then
               Out_Path := To_Unbounded_String (Argument (I + 1));
               I := I + 2;
            elsif A = "-x" and then I < Argument_Count then
               Idx_Path := To_Unbounded_String (Argument (I + 1));
               I := I + 2;
            elsif A = "-i" and then I < Argument_Count then
               Target_ID := Integer'Value (Argument (I + 1));
               I := I + 2;
            elsif A = "--all" then
               Extract_All := True;
               I := I + 1;
            elsif A = "--jobs" and then I < Argument_Count then
               Opts.Jobs := Natural'Value (Argument (I + 1));
               I := I + 2;
            elsif A = "--palette" and then I < Argument_Count then
               Opts.Palette_Idx := Natural'Value (Argument (I + 1));
               I := I + 2;
            elsif A = "--vfmt" and then I < Argument_Count then
               declare
                  V : constant String := To_Lower (Argument (I + 1));
               begin
                  if V = "png" then
                     Opts.Video_Fmt := PSX.App.Controller.Video_PNG_Seq;
                  elsif V = "bmp" then
                     Opts.Video_Fmt := PSX.App.Controller.Video_BMP_Seq;
                  else
                     Opts.Video_Fmt := PSX.App.Controller.Video_AVI_RGB24;
                  end if;
               end;
               I := I + 2;
            elsif A = "--ifmt" and then I < Argument_Count then
               if To_Lower (Argument (I + 1)) = "bmp" then
                  Opts.Image_Fmt := PSX.App.Controller.Image_BMP;
               else
                  Opts.Image_Fmt := PSX.App.Controller.Image_PNG;
               end if;
               I := I + 2;
            elsif A = "--chroma" and then I < Argument_Count then
               if To_Lower (Argument (I + 1)) = "bilinear" then
                  Opts.Chroma := PSX.Video.Chroma_Bilinear;
               else
                  Opts.Chroma := PSX.Video.Chroma_Nearest;
               end if;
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
            elsif A = "--sharpen-amt" and then I < Argument_Count then
               declare
                  Amt : constant Natural := Natural'Min (100, Natural'Value (Argument (I + 1)));
               begin
                  Opts.Video_Enh.Sharpen_Amt := PSX.Video.Enhance.Sharpen_Amount (Amt);
                  Opts.Video_Enh.Sharpen     := (Amt > 0);
               end;
               I := I + 2;
            elsif A = "--scale" and then I < Argument_Count then
               declare
                  S : constant String := To_Lower (Argument (I + 1));
               begin
                  if S = "2x" or else S = "2" then
                     Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_2x;
                  elsif S = "3x" or else S = "3" then
                     Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_3x;
                  elsif S = "4x" or else S = "4" then
                     Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_4x;
                  else
                     Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_1x;
                  end if;
               end;
               I := I + 2;
            elsif A = "--scaler" and then I < Argument_Count then
               declare
                  K : constant String := To_Lower (Argument (I + 1));
               begin
                  if K = "bicubic" or else K = "catmull" or else K = "catmull-rom" then
                     Opts.Video_Enh.Scaler := PSX.Video.Enhance.Kernel_Catmull_Rom;
                  else
                     Opts.Video_Enh.Scaler := PSX.Video.Enhance.Kernel_Lanczos3;
                  end if;
               end;
               I := I + 2;
            elsif A = "--dc-remove" then
               Opts.Audio_Enh.DC_Remove := True;
               I := I + 1;
            elsif A = "--resample" and then I < Argument_Count then
               declare
                  R : constant String := To_Lower (Argument (I + 1));
               begin
                  if R = "44100" or else R = "44.1k" or else R = "44.1khz" then
                     Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_44100;
                  elsif R = "48000" or else R = "48k" or else R = "48khz" then
                     Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_48000;
                  else
                     Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_Native;
                  end if;
               end;
               I := I + 2;
            else
               I := I + 1;
            end if;
         end;
      end loop;

      if Cmd = "scan" then
         declare
            Cat : PSX.IO.Index_File.Disc_Catalog;
         begin
            Put_Line ("Scanning disc (concurrent read-ahead): " & Arg2);
            PSX.App.Controller.Scan_Disc (Arg2, Cat, null, null, St);
            if St /= Ok then
               Put_Line (Standard_Error, "Scan failed: " & Status_Code'Image (St));
               Set_Exit_Status (Failure);
               return;
            end if;
            Print_Catalog_Summary (Cat);
            if Length (Out_Path) > 0 then
               PSX.IO.Index_File.Save_Index (To_String (Out_Path), Cat, St);
               if St = Ok then
                  Put_Line ("Saved index to " & To_String (Out_Path));
               else
                  Put_Line (Standard_Error, "Failed to save index: " & Status_Code'Image (St));
                  Set_Exit_Status (Failure);
               end if;
            end if;
         end;

      elsif Cmd = "info" then
         declare
            Cat : PSX.IO.Index_File.Disc_Catalog;
         begin
            PSX.IO.Index_File.Load_Index (Arg2, Cat, St);
            if St /= Ok then
               Put_Line (Standard_Error, "Failed to load index: " & Status_Code'Image (St));
               Set_Exit_Status (Failure);
               return;
            end if;
            Print_Catalog_Summary (Cat);
         end;

      elsif Cmd = "extract" then
         declare
            Cat      : PSX.IO.Index_File.Disc_Catalog;
            Out_Dir  : constant String :=
              (if Length (Out_Path) > 0 then To_String (Out_Path) else "psx_extracted");
            Ok_Cnt   : Natural := 0;
            Fail_Cnt : Natural := 0;
         begin
            if Length (Idx_Path) > 0 then
               PSX.IO.Index_File.Load_Index (To_String (Idx_Path), Cat, St);
            else
               PSX.App.Controller.Scan_Disc (Arg2, Cat, null, null, St);
            end if;
            if St /= Ok then
               Put_Line (Standard_Error, "Index/scan failed: " & Status_Code'Image (St));
               Set_Exit_Status (Failure);
               return;
            end if;

            Put_Line ("Using" & Positive'Image (PSX.Concurrency.Default_Worker_Count (Opts.Jobs))
                      & " worker task(s).");

            if Extract_All or else Target_ID < 0 then
               PSX.App.Controller.Extract_All_Media
                 (Arg2, Cat, Out_Dir, Opts, null, null, Ok_Cnt, Fail_Cnt, St);
               Put_Line ("Extracted:" & Natural'Image (Ok_Cnt) & " ok,"
                         & Natural'Image (Fail_Cnt) & " failed.");
            else
               declare
                  Found : Boolean := False;
               begin
                  for K in 0 .. Natural (Cat.Items.Length) - 1 loop
                     if Integer (Cat.Items.Element (K).ID) = Target_ID then
                        PSX.App.Controller.Extract_Item
                          (Arg2, Cat.Items.Element (K), Out_Dir, Opts, null, null, St);
                        Found := True;
                        exit;
                     end if;
                  end loop;
                  if not Found then
                     Put_Line (Standard_Error, "Item ID not found:" & Integer'Image (Target_ID));
                     Set_Exit_Status (Failure);
                     return;
                  end if;
                  if St = Ok then
                     Put_Line ("Extracted item" & Integer'Image (Target_ID) & " to " & Out_Dir);
                  else
                     Put_Line (Standard_Error, "Extraction error: " & Status_Code'Image (St));
                     Set_Exit_Status (Failure);
                  end if;
               end;
            end if;
         end;

      elsif Cmd = "convert" then
         declare
            Dest : constant String :=
              (if Length (Out_Path) > 0 then To_String (Out_Path) else Arg2 & ".out");
         begin
            PSX.App.Controller.Convert_Standalone (Arg2, Dest, Opts, null, null, St);
            if St = Ok then
               Put_Line ("Converted " & Arg2 & " -> " & Dest);
            else
               Put_Line (Standard_Error, "Conversion failed: " & Status_Code'Image (St));
               Set_Exit_Status (Failure);
            end if;
         end;
      else
         Print_Usage;
      end if;
   end;
end PSX_CLI_Main;
