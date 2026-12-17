with Ada.Directories;
with PSX.IO.Diag;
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
with PSX.Video.MDEC;
with PSX.Video.STR;
with PSX.Video.Variants;
with PSX.Output.BMP;
with PSX.Output.PNG;
with PSX.Output.AVI;
with PSX.IO.CUE;
with PSX.Concurrency.Scan_Pipe;
with PSX.Concurrency.Video_Pipe;
with PSX.Concurrency.Batch_Pool;

package body PSX.App.Controller is

   use type Ada.Streams.Stream_Element_Offset;
   use type PSX.Index.Item_Kind;
   use type PSX.IO.Files.Byte_Array_Access;
   use type PSX.Concurrency.Video_Pipe.Sample_Array_Access;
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

   type PCM24_Array_Access is access I32_Array;
   procedure Dealloc_PCM24 is new Ada.Unchecked_Deallocation (I32_Array, PCM24_Array_Access);

   procedure Free_PCM24 (Ptr : in out PCM24_Array_Access) is
   begin
      if Ptr /= null then
         Dealloc_PCM24 (Ptr);
      end if;
   end Free_PCM24;

   function Trim_VAG_Name (Raw : String) return String is
      Last : Natural := Raw'First - 1;
   begin
      for I in Raw'Range loop
         exit when Raw (I) = ASCII.NUL;
         if Raw (I) /= ' ' then
            Last := I;
         end if;
      end loop;
      if Last < Raw'First then
         return "";
      end if;
      return Raw (Raw'First .. Last);
   end Trim_VAG_Name;

   function Zero_Pad (N : Natural; Width : Positive) return String is
      S : constant String := Ada.Strings.Fixed.Trim (Natural'Image (N), Ada.Strings.Both);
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

   function Compose_Safe_Subdir (Base_Dir : String; Parent_Path : String) return String is
      Res    : Unbounded_String := To_Unbounded_String (Base_Dir);
      Start  : Natural := Parent_Path'First;
      Last_S : Natural := 0;
   begin
      if Parent_Path'Length = 0 then
         return Base_Dir;
      end if;

      --  Use the directory portion of Parent_Path (strip trailing filename)
      for K in Parent_Path'Range loop
         if Parent_Path (K) = '/' or else Parent_Path (K) = '\' then
            Last_S := K;
         end if;
      end loop;
      if Last_S <= Parent_Path'First then
         return Base_Dir;
      end if;

      declare
         Dir_Only : constant String := Parent_Path (Parent_Path'First .. Last_S - 1);
         Pos      : Natural := Dir_Only'First;
      begin
         while Pos <= Dir_Only'Last loop
            while Pos <= Dir_Only'Last and then (Dir_Only (Pos) = '/' or else Dir_Only (Pos) = '\') loop
               Pos := Pos + 1;
            end loop;
            exit when Pos > Dir_Only'Last;

            Start := Pos;
            while Pos <= Dir_Only'Last and then Dir_Only (Pos) /= '/' and then Dir_Only (Pos) /= '\' loop
               Pos := Pos + 1;
            end loop;

            declare
               Seg       : String := Dir_Only (Start .. Pos - 1);
               Has_Colon : Boolean := False;
            begin
               for C of Seg loop
                  if C = ':' then
                     Has_Colon := True;
                  elsif C in '*' | '?' | '"' | '<' | '>' | '|' then
                     C := '_';
                  end if;
               end loop;
               if Seg'Length > 0 and then Seg /= "." and then Seg /= ".." and then not Has_Colon then
                  if Length (Res) > 0 then
                     Res := To_Unbounded_String (Ada.Directories.Compose (To_String (Res), Seg));
                  else
                     Res := To_Unbounded_String (Seg);
                  end if;
               end if;
            end;
         end loop;
      end;
      return To_String (Res);
   exception
      when others =>
         return Base_Dir;
   end Compose_Safe_Subdir;

   function Base_Leaf_Name (Raw : String) return String is
      Last_S : Natural := 0;
   begin
      for K in Raw'Range loop
         if Raw (K) = '/' or else Raw (K) = '\' then
            Last_S := K;
         end if;
      end loop;
      if Last_S >= Raw'First and then Last_S < Raw'Last then
         return Sanitize_Name (Raw (Last_S + 1 .. Raw'Last));
      end if;
      return Sanitize_Name (Raw);
   end Base_Leaf_Name;

   function Make_Item_Base_Path
     (Out_Dir       : String;
      Item          : PSX.Index.Disc_Item;
      Preserve_Tree : Boolean := False;
      Parent_Path   : String  := "") return String
   is
      Raw_Name : constant String := PSX.IO.Index_File.Item_Display_Name (Item);
      Leaf     : constant String :=
        (if Preserve_Tree and then Item.Kind = PSX.Index.Kind_ISO_File
         then Base_Leaf_Name (Raw_Name)
         else "item_" & Zero_Pad (Item.ID, 4) & "_" & Sanitize_Name (Raw_Name));
      Rel_Src  : constant String :=
        (if Preserve_Tree then
           (if Parent_Path'Length > 0 then Parent_Path
            elsif Item.Kind = PSX.Index.Kind_ISO_File then Raw_Name
            else "")
         else "");
      Eff_Dir  : constant String := Compose_Safe_Subdir (Out_Dir, Rel_Src);
   begin
      if Eff_Dir'Length > 0 and then not Ada.Directories.Exists (Eff_Dir) then
         Ada.Directories.Create_Path (Eff_Dir);
      end if;
      if Eff_Dir'Length = 0 then
         return Leaf;
      end if;
      return Ada.Directories.Compose (Eff_Dir, Leaf);
   exception
      when others =>
         return Leaf;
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
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Buf);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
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
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Buf);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Write_RGB_Image;

   procedure Apply_Video_Enhance_Buffer
     (RGB_Ptr : in out PSX.IO.Files.Byte_Array_Access;
      Width   : in out Natural;
      Height  : in out Natural;
      Opts    : PSX.Video.Enhance.Video_Enhance_Options;
      Q_Scale : PSX.Video.Enhance.Quant_Hint := 8)
   is
   begin
      if RGB_Ptr = null
        or else not PSX.Video.Enhance.Is_Spatial_Enabled (Opts)
        or else Width < 16 or else Width > PSX.Video.Max_Video_Width
        or else Height < 16 or else Height > PSX.Video.Max_Video_Height
        or else RGB_Ptr'First /= 0
        or else RGB_Ptr'Length < Width * Height * 3
      then
         return;
      end if;

      declare
         Src_W   : constant PSX.Video.Video_Width  := Width;
         Src_H   : constant PSX.Video.Video_Height := Height;
         Out_W   : constant PSX.Image.Image_Dim    :=
           PSX.Video.Enhance.Output_Width (Src_W, Src_H, Opts);
         Out_H   : constant PSX.Image.Image_Dim    :=
           PSX.Video.Enhance.Output_Height (Src_W, Src_H, Opts);
         Out_Len : constant Positive := Out_W * Out_H * 3;
         Scr_Len : constant Positive := PSX.Video.Enhance.Scratch_Bytes (Src_W, Src_H, Opts);
         Work_A  : PSX.IO.Files.Byte_Array_Access := null;
         Work_B  : PSX.IO.Files.Byte_Array_Access := null;
         Out_Buf : PSX.IO.Files.Byte_Array_Access := null;
      begin
         Work_A  := new Byte_Array (0 .. Out_Len - 1);
         Work_B  := new Byte_Array (0 .. Scr_Len - 1);
         Out_Buf := new Byte_Array (0 .. Out_Len - 1);
         PSX.Video.Enhance.Enhance_RGB24
           (Src_W   => Src_W,
            Src_H   => Src_H,
            Opts    => Opts,
            Src_RGB => RGB_Ptr.all,
            Work_A  => Work_A.all,
            Work_B  => Work_B.all,
            Dst_RGB => Out_Buf.all,
            Q_Scale => Q_Scale);
         PSX.IO.Files.Free_Bytes (Work_A);
         PSX.IO.Files.Free_Bytes (Work_B);
         PSX.IO.Files.Free_Bytes (RGB_Ptr);
         RGB_Ptr := Out_Buf;
         Width   := Out_W;
         Height  := Out_H;
      exception
         when others =>
            PSX.IO.Files.Free_Bytes (Work_A);
            PSX.IO.Files.Free_Bytes (Work_B);
            PSX.IO.Files.Free_Bytes (Out_Buf);
            raise;
      end;
   end Apply_Video_Enhance_Buffer;

   procedure Apply_Audio_Enhance_Buffer
     (PCM_Ptr      : in out PCM_Array_Access;
      Sample_Count : in out Natural;
      Sample_Rate  : in out PSX.Audio.Sample_Rate_Hz;
      Channels     : PSX.Audio.Channel_Count;
      Opts         : PSX.Audio.Enhance.Audio_Enhance_Options;
      Status       : out Status_Code;
      Should_Abort : Abort_Check_Fn := null)
   is
      Proc       : PSX.Audio.Enhance.Audio_Processor_State;
      Dst_Rate   : constant PSX.Audio.Sample_Rate_Hz :=
        PSX.Audio.Enhance.Effective_Sample_Rate (Sample_Rate, Opts.Target_Rate);
      Slice_Max  : constant Natural := 16_384; -- Frame-aligned for mono (1) and stereo (2)
      Max_Slice  : Natural;
      Max_Main   : Natural;
      Max_Flsh   : Natural;
      In_Slice   : PCM_Array_Access := null;
      Out_Slice  : PCM_Array_Access := null;
      Flsh_Buf   : PCM_Array_Access := null;
      Out_Buf    : PCM_Array_Access := null;
      Out_Used   : Natural := 0;
      Flsh_Cnt   : Natural := 0;
      Total_Cap  : Natural;

      procedure Cleanup_Slices is
      begin
         Free_PCM (In_Slice);
         Free_PCM (Out_Slice);
         Free_PCM (Flsh_Buf);
      end Cleanup_Slices;
   begin
      Status := Ok;
      if PCM_Ptr = null or else Sample_Count = 0 or else not PSX.Audio.Enhance.Is_Enabled (Opts) then
         return;
      end if;
      if PCM_Ptr'First /= 0 or else Sample_Count > PCM_Ptr'Length then
         Status := Out_Of_Range;
         return;
      end if;
      if Should_Abort /= null and then Should_Abort.all then
         Status := Cancelled;
         return;
      end if;

      PSX.Audio.Enhance.Init_Processor (Proc, Sample_Rate, Channels, Opts);
      In_Slice := new I16_Array (0 .. Slice_Max - 1);

      if Opts.Normalize then
         declare
            Meter : PSX.Audio.Enhance.LUFS_Meter_State;
            Pos   : Natural := 0;
         begin
            PSX.Audio.Enhance.Init_LUFS_Meter (Meter, Sample_Rate, Channels);
            while Pos < Sample_Count loop
               if Should_Abort /= null and then Should_Abort.all then
                  Cleanup_Slices;
                  Status := Cancelled;
                  return;
               end if;
               declare
                  Take : constant Natural := Natural'Min (Slice_Max, Sample_Count - Pos);
               begin
                  for I in 0 .. Take - 1 loop
                     In_Slice (I) := PCM_Ptr (Pos + I);
                  end loop;
                  PSX.Audio.Enhance.Feed_LUFS_Chunk (Meter, In_Slice.all, Take);
                  Pos := Pos + Take;
               end;
            end loop;
            PSX.Audio.Enhance.Set_Gain_Q14
              (Proc, PSX.Audio.Enhance.Compute_Normalize_Gain_Q14 (Meter));
         end;
      end if;

      Max_Slice := PSX.Audio.Enhance.Max_Output_Samples (Slice_Max, Sample_Rate, Dst_Rate, Channels);
      Max_Main  := PSX.Audio.Enhance.Max_Output_Samples (Sample_Count, Sample_Rate, Dst_Rate, Channels);
      Max_Flsh  := PSX.Audio.Enhance.Max_Flush_Samples (Sample_Rate, Dst_Rate, Channels);
      Total_Cap := Natural'Max (1, Max_Main + Max_Flsh + 64);

      Out_Slice := new I16_Array (0 .. Natural'Max (1, Max_Slice) - 1);
      Out_Buf   := new I16_Array (0 .. Total_Cap - 1);

      declare
         Pos      : Natural := 0;
         Got_Cnt  : Natural := 0;
      begin
         while Pos < Sample_Count loop
            if Should_Abort /= null and then Should_Abort.all then
               Cleanup_Slices;
               Free_PCM (Out_Buf);
               Status := Cancelled;
               return;
            end if;
            declare
               Take : constant Natural := Natural'Min (Slice_Max, Sample_Count - Pos);
            begin
               for I in 0 .. Take - 1 loop
                  In_Slice (I) := PCM_Ptr (Pos + I);
               end loop;
               PSX.Audio.Enhance.Process_Chunk
                 (Proc, In_Slice.all, Take, Out_Slice.all, Got_Cnt, Status);
               if Status /= Ok then
                  Cleanup_Slices;
                  Free_PCM (Out_Buf);
                  return;
               end if;
               if Out_Used + Got_Cnt > Out_Buf'Length then
                  declare
                     New_Cap : constant Natural := Natural'Max (Out_Buf'Length * 2, Out_Used + Got_Cnt + Max_Flsh);
                     Grown   : constant PCM_Array_Access := new I16_Array (0 .. New_Cap - 1);
                  begin
                     for I in 0 .. Out_Used - 1 loop
                        Grown (I) := Out_Buf (I);
                     end loop;
                     Free_PCM (Out_Buf);
                     Out_Buf := Grown;
                  end;
               end if;
               for I in 0 .. Got_Cnt - 1 loop
                  Out_Buf (Out_Used + I) := Out_Slice (I);
               end loop;
               Out_Used := Out_Used + Got_Cnt;
               Pos      := Pos + Take;
            end;
         end loop;
      end;

      if Should_Abort /= null and then Should_Abort.all then
         Cleanup_Slices;
         Free_PCM (Out_Buf);
         Status := Cancelled;
         return;
      end if;

      Flsh_Buf := new I16_Array (0 .. Natural'Max (1, Max_Flsh) - 1);
      PSX.Audio.Enhance.Flush_Processor (Proc, Flsh_Buf.all, Flsh_Cnt, Status);
      if Status /= Ok then
         Cleanup_Slices;
         Free_PCM (Out_Buf);
         return;
      end if;

      if Out_Used + Flsh_Cnt > Out_Buf'Length then
         declare
            Grown : constant PCM_Array_Access := new I16_Array (0 .. Out_Used + Flsh_Cnt - 1);
         begin
            for I in 0 .. Out_Used - 1 loop
               Grown (I) := Out_Buf (I);
            end loop;
            Free_PCM (Out_Buf);
            Out_Buf := Grown;
         end;
      end if;
      for I in 0 .. Flsh_Cnt - 1 loop
         Out_Buf (Out_Used + I) := Flsh_Buf (I);
      end loop;
      Out_Used := Out_Used + Flsh_Cnt;

      if Opts.DC_Remove and then Out_Used > 0 then
         PSX.Audio.Enhance.Apply_Fade_Out (Out_Buf.all, Out_Used, Channels);
      end if;

      Cleanup_Slices;
      Free_PCM (PCM_Ptr);
      PCM_Ptr      := Out_Buf;
      Sample_Count := Out_Used;
      Sample_Rate  := Dst_Rate;
   exception
      when E : others =>
         Cleanup_Slices;
         Free_PCM (Out_Buf);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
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
   Max_TIM_Blob_Bytes : constant := 16 * 1024 * 1024;

   procedure Read_TIM_Blob_From_Disc
     (D      : in out PSX.IO.Disc.Disc_Reader;
      Item   : PSX.Index.Disc_Item;
      Blob   : out PSX.IO.Files.Byte_Array_Access;
      Status : out Status_Code)
   is
      Want_Bytes : Natural;
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      Filled     : Natural := 0;
      Cur_Sec    : Sector_Index := Item.Start_Sector;
      Skip       : Natural := Item.TIM_Offset;
   begin
      Blob := null;
      if Item.Byte_Size > U64 (Max_TIM_Blob_Bytes) then
         Status := Invalid_Format;
         return;
      end if;

      Want_Bytes := Natural'Max (2048, Natural (Item.Byte_Size));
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
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Blob);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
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
   exception
      when E : others =>
         PSX.IO.Disc.Close (D);
         PSX.IO.Files.Free_Bytes (Blob);
         PSX.IO.Files.Free_Bytes (RGBA_Out);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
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
      elsif PSX.Video.Enhance.Is_Spatial_Enabled (Enhance) then
         Apply_Video_Enhance_Buffer
           (RGB_Out, Width, Height, Enhance,
            Q_Scale => PSX.Video.Enhance.Quant_Hint (Active_Hdr.Q_Scale));
      end if;
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Frm_Buf);
         PSX.IO.Files.Free_Bytes (RGB_Out);
         PSX.IO.Disc.Close (D);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Preview_Video_Frame_From_Disc;

   procedure Build_Video_Frame_Index
     (Disc_Path : String;
      Item      : PSX.Index.Disc_Item;
      Index     : out Video_Frame_Index;
      Status    : out Status_Code)
   is
      D          : PSX.IO.Disc.Disc_Reader;
      Sec_Sz     : Positive;
      Bulk_Secs  : constant Positive := 256;
      Bulk_Buf   : PSX.IO.Files.Byte_Array_Access := null;
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      V_Info     : PSX.Video.Variants.Variant_Sector_Info;
      Cur_S      : Sector_Index;
      End_S      : Sector_Index;
      Got_Secs   : Natural;
      Last_F_Num : U32 := U32'Last;
   begin
      Index.Item_ID := Item.ID;
      Index.Frame_Sectors.Clear;

      PSX.IO.Disc.Open (D, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;
      if PSX.IO.Disc.Total_Sectors (D) = 0 or else Item.Start_Sector >= PSX.IO.Disc.Total_Sectors (D) then
         PSX.IO.Disc.Close (D);
         Status := Out_Of_Range;
         return;
      end if;

      Sec_Sz   := PSX.IO.Disc.Sector_Size (D);
      Bulk_Buf := new Byte_Array (0 .. Bulk_Secs * Sec_Sz - 1);
      Cur_S    := Item.Start_Sector;
      End_S    := Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1);

      while Cur_S <= End_S loop
         declare
            Want : constant Positive := Positive'Min (Bulk_Secs, End_S - Cur_S + 1);
         begin
            PSX.IO.Disc.Read_Sectors_Bulk (D, Cur_S, Want, Bulk_Buf.all, Got_Secs, Status);
            exit when Status /= Ok or else Got_Secs = 0;

            for K in 0 .. Got_Secs - 1 loop
               declare
                  Base : constant Natural := K * Sec_Sz;
               begin
                  for B in 0 .. Sec_Sz - 1 loop
                     Sec_Buf (B) := Bulk_Buf (Base + B);
                  end loop;
                  PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
                  if Parsed.Data_Length >= 48 and then not PSX.CD.Is_XA_Audio (Parsed) then
                     declare
                        User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
                     begin
                        for I in 0 .. Parsed.Data_Length - 1 loop
                           User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
                        end loop;
                        PSX.Video.Variants.Identify_Sector (User_Data, V_Info);
                        if V_Info.Kind = PSX.Video.Variants.Sec_Video_Chunk
                          and then V_Info.Chunk_Index = 0
                          and then (Index.Frame_Sectors.Is_Empty or else V_Info.Frame_Number /= Last_F_Num)
                        then
                           Index.Frame_Sectors.Append (Cur_S + K);
                           Last_F_Num := V_Info.Frame_Number;
                        end if;
                     end;
                  end if;
               end;
            end loop;

            exit when Cur_S > End_S - Got_Secs;
            Cur_S := Cur_S + Got_Secs;
         end;
      end loop;

      PSX.IO.Files.Free_Bytes (Bulk_Buf);
      PSX.IO.Disc.Close (D);
      Status := Ok;
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Bulk_Buf);
         PSX.IO.Disc.Close (D);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Build_Video_Frame_Index;

   procedure Preview_Video_Frame_At_Sector_With_Disc
     (D          : in out PSX.IO.Disc.Disc_Reader;
      Item       : PSX.Index.Disc_Item;
      Start_Sec  : Sector_Index;
      Chroma     : PSX.Video.Chroma_Upsample_Mode;
      Width      : out Natural;
      Height     : out Natural;
      RGB_Out    : out PSX.IO.Files.Byte_Array_Access;
      Status     : out Status_Code;
      Enhance    : PSX.Video.Enhance.Video_Enhance_Options :=
        PSX.Video.Enhance.Default_Video_Enhance)
   is
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      V_Info     : PSX.Video.Variants.Variant_Sector_Info;
      Frm_Buf    : PSX.IO.Files.Byte_Array_Access := null;
      Assembling : Boolean := False;
      Exp_Chunks : Positive := 1;
      Next_Chunk : Natural := 0;
      Filled     : Natural := 0;
      Active_Num : U32 := 0;
      Active_Hdr : PSX.Video.BS.BS_Header;
      Active_W   : PSX.Video.Video_Width := 320;
      Active_H   : PSX.Video.Video_Height := 240;
      Scan_End   : Sector_Index;
   begin
      Width   := 0;
      Height  := 0;
      RGB_Out := null;

      if not PSX.IO.Disc.Is_Open (D)
        or else PSX.IO.Disc.Total_Sectors (D) = 0
        or else Start_Sec >= PSX.IO.Disc.Total_Sectors (D)
      then
         Status := Out_Of_Range;
         return;
      end if;

      Frm_Buf  := new Byte_Array (0 .. PSX.Video.STR.Max_Demuxed_Frame - 1);
      Status   := Out_Of_Range;
      Scan_End := Sector_Index'Min
        (Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1),
         (if Start_Sec <= Sector_Index'Last - 128 then Start_Sec + 128 else Sector_Index'Last));

      for S in Start_Sec .. Scan_End loop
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
                  if V_Info.Chunk_Index = 0 and then not Assembling then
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
                        declare
                           BS_Off  : Natural := 0;
                           Frm_Hdr : PSX.Video.BS.BS_Header;
                           Hdr_St  : Status_Code;
                        begin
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
                  end if;
               end if;
            end;
         end if;
      end loop;

      PSX.IO.Files.Free_Bytes (Frm_Buf);
      if Status /= Ok then
         PSX.IO.Files.Free_Bytes (RGB_Out);
      elsif PSX.Video.Enhance.Is_Spatial_Enabled (Enhance) then
         Apply_Video_Enhance_Buffer
           (RGB_Out, Width, Height, Enhance,
            Q_Scale => PSX.Video.Enhance.Quant_Hint (Active_Hdr.Q_Scale));
      end if;
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Frm_Buf);
         PSX.IO.Files.Free_Bytes (RGB_Out);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Preview_Video_Frame_At_Sector_With_Disc;

   procedure Preview_Video_Frame_At_Sector
     (Disc_Path  : String;
      Item       : PSX.Index.Disc_Item;
      Start_Sec  : Sector_Index;
      Chroma     : PSX.Video.Chroma_Upsample_Mode;
      Width      : out Natural;
      Height     : out Natural;
      RGB_Out    : out PSX.IO.Files.Byte_Array_Access;
      Status     : out Status_Code;
      Enhance    : PSX.Video.Enhance.Video_Enhance_Options :=
        PSX.Video.Enhance.Default_Video_Enhance)
   is
      D : PSX.IO.Disc.Disc_Reader;
   begin
      Width   := 0;
      Height  := 0;
      RGB_Out := null;

      PSX.IO.Disc.Open (D, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;
      Preview_Video_Frame_At_Sector_With_Disc
        (D, Item, Start_Sec, Chroma, Width, Height, RGB_Out, Status, Enhance);
      PSX.IO.Disc.Close (D);
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (RGB_Out);
         PSX.IO.Disc.Close (D);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Preview_Video_Frame_At_Sector;

   procedure Resolve_CDDA_Track
     (Disc_Path        : String;
      Track_Num        : Natural;
      Track_File       : out Unbounded_String;
      Start_Byte       : out U64;
      End_Byte         : out U64;
      Has_Pre_Emphasis : out Boolean;
      Status           : out Status_Code)
   is
      D : PSX.IO.Disc.Disc_Reader;
   begin
      Track_File       := Null_Unbounded_String;
      Start_Byte       := 0;
      End_Byte         := 0;
      Has_Pre_Emphasis := False;
      PSX.IO.Disc.Open (D, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;
      for T in 1 .. PSX.IO.Disc.Track_Count (D) loop
         declare
            Trk : constant PSX.IO.CUE.CUE_Track := PSX.IO.Disc.Get_Track (D, T);
         begin
            if Trk.Number = Track_Num then
               declare
                  Trk_Path : constant String := To_String (Trk.Data_File);
                  Up_Path  : constant String := Ada.Characters.Handling.To_Upper (Trk_Path);
               begin
                  Track_File       := Trk.Data_File;
                  Start_Byte       := U64 (Trk.Start_LBA) * 2352;
                  Has_Pre_Emphasis := Trk.Has_Pre_Emphasis;
                  if Trk_Path'Length > 0 and then Ada.Directories.Exists (Trk_Path) then
                     End_Byte := U64 (Ada.Directories.Size (Trk_Path));
                     for N in 1 .. PSX.IO.Disc.Track_Count (D) loop
                        if N /= T then
                           declare
                              Next_Trk : constant PSX.IO.CUE.CUE_Track :=
                                PSX.IO.Disc.Get_Track (D, N);
                              Next_End : U64;
                           begin
                              if Ada.Characters.Handling.To_Upper (To_String (Next_Trk.Data_File)) = Up_Path
                                and then Next_Trk.Start_LBA > Trk.Start_LBA
                              then
                                 Next_End := U64 (Next_Trk.Start_LBA) * 2352;
                                 if Next_End < End_Byte then
                                    End_Byte := Next_End;
                                 end if;
                              end if;
                           end;
                        end if;
                     end loop;
                  end if;
                  PSX.IO.Disc.Close (D);
                  Status := Ok;
                  return;
               end;
            end if;
         end;
      end loop;
      PSX.IO.Disc.Close (D);
      Status := Out_Of_Range;
   exception
      when E : others =>
         PSX.IO.Disc.Close (D);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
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
      Max_Secs  : constant Natural := 18_000; -- up to ~4 minutes of XA audio (full track for most PS1 cues)
   begin
      Sample_Rate  := Item.Sample_Rate;
      Channels     := Item.Channels;
      PCM_Out      := null;
      Sample_Count := 0;

      --  On-disc SPU ADPCM (.VAG) audio item
      if Item.Kind = PSX.Index.Kind_Audio_SPU then
         declare
            Blob     : PSX.IO.Files.Byte_Array_Access := null;
            V_Info   : PSX.Audio.SPU.VAG_Info;
            SPU_St   : PSX.Audio.ADPCM_Channel_State := (0, 0);
            Avail_64 : U64;
            Pay_Len  : Natural;
            Max_Samp : Natural;
            Got_S    : Natural := 0;
         begin
            PSX.IO.Disc.Open (D, Disc_Path, Status);
            if Status /= Ok then
               return;
            end if;
            Read_TIM_Blob_From_Disc (D, Item, Blob, Status);
            PSX.IO.Disc.Close (D);
            if Status /= Ok or else Blob = null then
               return;
            end if;
            PSX.Audio.SPU.Parse_VAG_Header (Blob.all, V_Info, Status);
            if Status /= Ok then
               PSX.IO.Files.Free_Bytes (Blob);
               return;
            end if;
            Avail_64 := (if Blob'Length >= V_Info.Data_Offset
                         then U64 (Blob'Length - V_Info.Data_Offset) else 0);
            Pay_Len  := Natural (U64'Min (U64 (V_Info.Data_Size), Avail_64));
            if Pay_Len < PSX.Audio.SPU.SPU_Block_Bytes then
               PSX.IO.Files.Free_Bytes (Blob);
               Status := Truncated_Input;
               return;
            end if;
            Max_Samp := (Pay_Len / PSX.Audio.SPU.SPU_Block_Bytes + 1)
                        * PSX.Audio.SPU.Samples_Per_Block;
            PCM_Out  := new I16_Array (0 .. Max_Samp - 1);
            PSX.Audio.SPU.Decode_Mono_Stream
              (Blob.all, V_Info.Data_Offset, Pay_Len, SPU_St, PCM_Out.all, Got_S, Status);
            PSX.IO.Files.Free_Bytes (Blob);
            if Status /= Ok or else Got_S = 0 then
               Free_PCM (PCM_Out);
               return;
            end if;
            Sample_Rate  := V_Info.Sample_Rate;
            Channels     := 1;
            Sample_Count := Got_S;
            if PSX.Audio.Enhance.Is_Enabled (Enhance) then
               Apply_Audio_Enhance_Buffer (PCM_Out, Sample_Count, Sample_Rate, Channels, Enhance, Status);
            end if;
            return;
         exception
            when E : others =>
               PSX.IO.Disc.Close (D);
               PSX.IO.Files.Free_Bytes (Blob);
               Free_PCM (PCM_Out);
               Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
               return;
         end;
      end if;

      --  Red Book CD-DA Audio Track (44.1 kHz 16-bit stereo PCM in .CUE Track 02+)
      if Item.Kind = PSX.Index.Kind_Audio_CDDA then
         declare
            package SIO renames Ada.Streams.Stream_IO;
            Trk_Path   : Unbounded_String;
            Start_Off  : U64;
            End_Off    : U64;
            Pre_Emph   : Boolean := False;
            Eff_Enh    : PSX.Audio.Enhance.Audio_Enhance_Options := Enhance;
            F          : SIO.File_Type;
            Avail_B    : U64;
            --  Preview up to 30 seconds of stereo 44.1kHz 16-bit PCM (~5.29 MB)
            Max_Prev   : constant U64 := 180 * 44100 * 4;
            Read_B     : Natural;
            Chunk_Max  : constant := 4096;
            SEA        : Ada.Streams.Stream_Element_Array (1 .. Chunk_Max);
            Last       : Ada.Streams.Stream_Element_Offset;
            Pos_B      : Natural := 0;
            Raw_Pair   : Byte_Array (0 .. 1);
         begin
            Resolve_CDDA_Track
              (Disc_Path, Item.CDDA_Track, Trk_Path, Start_Off, End_Off, Pre_Emph, Status);
            if Pre_Emph then
               Eff_Enh.De_Emphasis := True;
            end if;
            if Status /= Ok or else not Ada.Directories.Exists (To_String (Trk_Path)) then
               Status := IO_Error;
               return;
            end if;
            if Start_Off >= End_Off then
               Status := Truncated_Input;
               return;
            end if;
            if Item.Byte_Size > 0 and then Item.Byte_Size < End_Off - Start_Off then
               End_Off := Start_Off + Item.Byte_Size;
            end if;
            Avail_B := End_Off - Start_Off;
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
                  SIO.Read (F, SEA (1 .. Ada.Streams.Stream_Element_Offset (Want)), Last);
                  exit when Last < 2;
                  declare
                     Pairs : constant Natural := Natural (Last) / 2;
                  begin
                     for K in 0 .. Pairs - 1 loop
                        Raw_Pair (0) := U8 (SEA (Ada.Streams.Stream_Element_Offset (K * 2 + 1)));
                        Raw_Pair (1) := U8 (SEA (Ada.Streams.Stream_Element_Offset (K * 2 + 2)));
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
            if PSX.Audio.Enhance.Is_Enabled (Eff_Enh) then
               Apply_Audio_Enhance_Buffer (PCM_Out, Sample_Count, Sample_Rate, Channels, Eff_Enh, Status);
            end if;
            return;
         exception
            when E : others =>
               if SIO.Is_Open (F) then
                  SIO.Close (F);
               end if;
               Free_PCM (PCM_Out);
               Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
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
   exception
      when E : others =>
         PSX.IO.Disc.Close (D);
         Free_PCM (PCM_Out);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Preview_Audio_From_Disc;

   procedure Preview_Video_Audio_From_Disc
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
      D           : PSX.IO.Disc.Disc_Reader;
      Sec_Buf     : PSX.CD.Sector_Buffer;
      Parsed      : PSX.CD.Parsed_Sector;
      V_Info      : PSX.Video.Variants.Variant_Sector_Info;
      Cur_S       : Sector_Index;
      End_S       : Sector_Index;
      Found_XA    : Boolean := False;
      Found_SPU   : Boolean := False;
      XA_File_Num : U8 := 0;
      XA_Channel  : U8 := 0;
      XA_State    : PSX.Audio.Stereo_ADPCM_State;
      SPU_State   : PSX.Audio.Stereo_ADPCM_State;
      Left_PCM    : I16_Array (0 .. 4095) := (others => 0);
      Left_Cnt    : Natural := 0;
      Have_Left   : Boolean := False;
      Cap_Samples : constant Natural := 16 * 1024 * 1024; -- ~32 MB max (~180s stereo 44.1kHz)
      Out_Cap     : Natural := 0;
      Out_Used    : Natural := 0;

      procedure Append_PCM (Src : I16_Array; Cnt : Natural) is
         Take : Natural;
      begin
         if Cnt = 0 or else Out_Used >= Cap_Samples then
            return;
         end if;
         Take := Natural'Min (Cnt, Cap_Samples - Out_Used);
         if Out_Used + Take > Out_Cap then
            declare
               New_Cap : constant Natural :=
                 Natural'Min (Cap_Samples, Natural'Max (65536, Natural'Max (Out_Cap * 2, Out_Used + Take)));
               New_Buf : constant PCM_Array_Access := new I16_Array (0 .. New_Cap - 1);
            begin
               if PCM_Out /= null then
                  for I in 0 .. Out_Used - 1 loop
                     New_Buf (I) := PCM_Out (I);
                  end loop;
                  Free_PCM (PCM_Out);
               end if;
               PCM_Out := New_Buf;
               Out_Cap := New_Cap;
            end;
         end if;
         for I in 0 .. Take - 1 loop
            PCM_Out (Out_Used + I) := Src (Src'First + I);
         end loop;
         Out_Used := Out_Used + Take;
      end Append_PCM;
   begin
      Sample_Rate  := 37800;
      Channels     := 2;
      PCM_Out      := null;
      Sample_Count := 0;

      PSX.IO.Disc.Open (D, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;
      if PSX.IO.Disc.Total_Sectors (D) = 0 or else Item.Start_Sector >= PSX.IO.Disc.Total_Sectors (D) then
         PSX.IO.Disc.Close (D);
         Status := Out_Of_Range;
         return;
      end if;

      Cur_S := Item.Start_Sector;
      End_S := Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1);

      --  Look back up to 2 sectors for Square FF8/FF9/CC embedded audio preceding frame 0
      if Cur_S >= 1 then
         for Back in 1 .. Natural'Min (2, Cur_S) loop
            declare
               Check_S : constant Sector_Index := Item.Start_Sector - Back;
               R_St    : Status_Code;
            begin
               PSX.IO.Disc.Read_Sector (D, Check_S, Sec_Buf, R_St);
               exit when R_St /= Ok;
               PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
               exit when Parsed.Data_Length < 48;
               declare
                  User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
               begin
                  for I in 0 .. Parsed.Data_Length - 1 loop
                     User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
                  end loop;
                  PSX.Video.Variants.Identify_Sector (User_Data, V_Info);
                  if V_Info.Kind = PSX.Video.Variants.Sec_Embedded_Audio then
                     Cur_S := Check_S;
                  else
                     exit;
                  end if;
               end;
            end;
         end loop;
      end if;

      --  Probe first 256 sectors to pick primary interleaved XA channel or embedded SPU audio
      declare
         Probe_End  : constant Sector_Index := Cur_S + Natural'Min (256, End_S - Cur_S);
         Has_Signal : Boolean := False;
         R_St       : Status_Code;
      begin
         for S in Cur_S .. Probe_End loop
            PSX.IO.Disc.Read_Sector (D, S, Sec_Buf, R_St);
            exit when R_St /= Ok;
            PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
            if PSX.CD.Is_XA_Audio (Parsed) then
               declare
                  Non_Zero : Boolean := False;
               begin
                  for I in 0 .. Parsed.Data_Length - 1 loop
                     if Sec_Buf (Parsed.Data_Offset + I) /= 0 then
                        Non_Zero := True;
                        exit;
                     end if;
                  end loop;
                  if Non_Zero or else not Found_XA then
                     Found_XA    := True;
                     XA_File_Num := Parsed.Subheader.File_Number;
                     XA_Channel  := Parsed.Subheader.Channel;
                     Sample_Rate := PSX.Audio.XA.Sample_Rate (Parsed.Subheader.Coding);
                     Channels    := PSX.Audio.XA.Channels (Parsed.Subheader.Coding);
                     if Non_Zero then
                        Has_Signal := True;
                        exit;
                     end if;
                  end if;
               end;
            elsif not Found_XA and then Parsed.Data_Length >= 48 then
               declare
                  User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
               begin
                  for I in 0 .. Parsed.Data_Length - 1 loop
                     User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
                  end loop;
                  PSX.Video.Variants.Identify_Sector (User_Data, V_Info);
                  if V_Info.Kind = PSX.Video.Variants.Sec_Embedded_Audio
                    and then V_Info.Payload_Len >= PSX.Audio.SPU.SPU_Block_Bytes
                  then
                     Found_SPU   := True;
                     Sample_Rate := V_Info.Audio_Sample_Rate;
                     Channels    := 2;
                     Has_Signal  := True;
                     exit;
                  end if;
               end;
            end if;
         end loop;
         pragma Unreferenced (Has_Signal);
      end;

      if not Found_XA and then not Found_SPU then
         PSX.IO.Disc.Close (D);
         Status := Ok;
         return;
      end if;

      PSX.Audio.Reset_State (XA_State);
      PSX.Audio.Reset_State (SPU_State);

      for S in Cur_S .. End_S loop
         exit when Out_Used >= Cap_Samples;
         declare
            R_St : Status_Code;
         begin
            PSX.IO.Disc.Read_Sector (D, S, Sec_Buf, R_St);
            exit when R_St /= Ok;
         end;
         PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);

         if Found_XA
           and then PSX.CD.Is_XA_Audio (Parsed)
           and then Parsed.Subheader.File_Number = XA_File_Num
           and then Parsed.Subheader.Channel = XA_Channel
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
               PSX.Audio.XA.Decode_Sector (Pay, Parsed.Subheader.Coding, XA_State, Sec_PCM, Got_S, A_St);
               if A_St = Ok and then Got_S > 0 then
                  Append_PCM (Sec_PCM, Got_S);
               end if;
            end;
         elsif Found_SPU and then Parsed.Data_Length >= 48 then
            declare
               User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
               Ch_PCM    : I16_Array (0 .. 4095);
               Got_S     : Natural := 0;
               A_St      : Status_Code;
            begin
               for I in 0 .. Parsed.Data_Length - 1 loop
                  User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
               end loop;
               PSX.Video.Variants.Identify_Sector (User_Data, V_Info);
               if V_Info.Kind = PSX.Video.Variants.Sec_Embedded_Audio
                 and then V_Info.Payload_Len >= PSX.Audio.SPU.SPU_Block_Bytes
               then
                  if V_Info.Audio_Channel = 0 then
                     PSX.Audio.SPU.Decode_Raw_Blocks
                       (User_Data, V_Info.Payload_Offset, V_Info.Payload_Len,
                        SPU_State.Left, Left_PCM, Got_S, A_St);
                     if A_St = Ok and then Got_S > 0 then
                        Left_Cnt  := Got_S;
                        Have_Left := True;
                     end if;
                  else
                     PSX.Audio.SPU.Decode_Raw_Blocks
                       (User_Data, V_Info.Payload_Offset, V_Info.Payload_Len,
                        SPU_State.Right, Ch_PCM, Got_S, A_St);
                     if A_St = Ok and then Got_S > 0 and then Have_Left then
                        declare
                           Pairs  : constant Natural := Natural'Min (Left_Cnt, Got_S);
                           Stereo : I16_Array (0 .. Natural'Max (1, Pairs * 2) - 1);
                        begin
                           for K in 0 .. Pairs - 1 loop
                              Stereo (K * 2)     := Left_PCM (K);
                              Stereo (K * 2 + 1) := Ch_PCM (K);
                           end loop;
                           if Pairs > 0 then
                              Append_PCM (Stereo, Pairs * 2);
                           end if;
                           Have_Left := False;
                        end;
                     end if;
                  end if;
               end if;
            end;
         end if;
      end loop;

      PSX.IO.Disc.Close (D);
      Sample_Count := Out_Used;
      Status       := Ok;
      if Sample_Count > 0 and then PSX.Audio.Enhance.Is_Enabled (Enhance) then
         Apply_Audio_Enhance_Buffer (PCM_Out, Sample_Count, Sample_Rate, Channels, Enhance, Status);
      end if;
   exception
      when E : others =>
         PSX.IO.Disc.Close (D);
         Free_PCM (PCM_Out);
         Sample_Count := 0;
         Status       := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Preview_Video_Audio_From_Disc;

   procedure Index_And_Decode_Video_Audio_With_Disc
     (D            : in out PSX.IO.Disc.Disc_Reader;
      Item         : PSX.Index.Disc_Item;
      Index        : out Video_Frame_Index;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz;
      Channels     : out PSX.Audio.Channel_Count;
      PCM_Out      : out PCM_Array_Access;
      Sample_Count : out Natural;
      Status       : out Status_Code;
      Enhance      : PSX.Audio.Enhance.Audio_Enhance_Options :=
        PSX.Audio.Enhance.Default_Audio_Enhance;
      Should_Abort : Abort_Check_Fn := null)
   is
      Sec_Sz      : Positive;
      Bulk_Secs   : constant Positive := 64; -- ~150 KB chunks -> ~1-3 ms abort responsiveness
      Bulk_Buf    : PSX.IO.Files.Byte_Array_Access := null;
      Sec_Buf     : PSX.CD.Sector_Buffer;
      Parsed      : PSX.CD.Parsed_Sector;
      V_Info      : PSX.Video.Variants.Variant_Sector_Info;
      Start_S     : Sector_Index;
      Cur_S       : Sector_Index;
      End_S       : Sector_Index;
      Got_Secs    : Natural;
      Last_F_Num  : U32 := U32'Last;
      Found_XA    : Boolean := False;
      Found_SPU   : Boolean := False;
      XA_File_Num : U8 := 0;
      XA_Channel  : U8 := 0;
      XA_State    : PSX.Audio.Stereo_ADPCM_State;
      SPU_State   : PSX.Audio.Stereo_ADPCM_State;
      Left_PCM    : I16_Array (0 .. 4095) := (others => 0);
      Left_Cnt    : Natural := 0;
      Have_Left   : Boolean := False;
      Cap_Samples : constant Natural := 16 * 1024 * 1024; -- ~32 MB max (~180s stereo 44.1kHz)
      Out_Cap     : Natural := 0;
      Out_Used    : Natural := 0;

      procedure Append_PCM (Src : I16_Array; Cnt : Natural) is
         Take : Natural;
      begin
         if Cnt = 0 or else Out_Used >= Cap_Samples then
            return;
         end if;
         Take := Natural'Min (Cnt, Cap_Samples - Out_Used);
         if Out_Used + Take > Out_Cap then
            declare
               New_Cap : constant Natural :=
                 Natural'Min (Cap_Samples, Natural'Max (65536, Natural'Max (Out_Cap * 2, Out_Used + Take)));
               New_Buf : constant PCM_Array_Access := new I16_Array (0 .. New_Cap - 1);
            begin
               if PCM_Out /= null then
                  for I in 0 .. Out_Used - 1 loop
                     New_Buf (I) := PCM_Out (I);
                  end loop;
                  Free_PCM (PCM_Out);
               end if;
               PCM_Out := New_Buf;
               Out_Cap := New_Cap;
            end;
         end if;
         for I in 0 .. Take - 1 loop
            PCM_Out (Out_Used + I) := Src (Src'First + I);
         end loop;
         Out_Used := Out_Used + Take;
      end Append_PCM;

      procedure Decode_Audio_From_Parsed is
      begin
         if Out_Used >= Cap_Samples then
            return;
         end if;
         if Found_XA
           and then PSX.CD.Is_XA_Audio (Parsed)
           and then Parsed.Subheader.File_Number = XA_File_Num
           and then Parsed.Subheader.Channel = XA_Channel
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
               PSX.Audio.XA.Decode_Sector (Pay, Parsed.Subheader.Coding, XA_State, Sec_PCM, Got_S, A_St);
               if A_St = Ok and then Got_S > 0 then
                  Append_PCM (Sec_PCM, Got_S);
               end if;
            end;
         elsif Found_SPU and then Parsed.Data_Length >= 48 and then not PSX.CD.Is_XA_Audio (Parsed) then
            if V_Info.Kind = PSX.Video.Variants.Sec_Embedded_Audio
              and then V_Info.Payload_Len >= PSX.Audio.SPU.SPU_Block_Bytes
            then
               declare
                  User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
                  Ch_PCM    : I16_Array (0 .. 4095);
                  Got_S     : Natural := 0;
                  A_St      : Status_Code;
               begin
                  for I in 0 .. Parsed.Data_Length - 1 loop
                     User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
                  end loop;
                  if V_Info.Audio_Channel = 0 then
                     PSX.Audio.SPU.Decode_Raw_Blocks
                       (User_Data, V_Info.Payload_Offset, V_Info.Payload_Len,
                        SPU_State.Left, Left_PCM, Got_S, A_St);
                     if A_St = Ok and then Got_S > 0 then
                        Left_Cnt  := Got_S;
                        Have_Left := True;
                     end if;
                  else
                     PSX.Audio.SPU.Decode_Raw_Blocks
                       (User_Data, V_Info.Payload_Offset, V_Info.Payload_Len,
                        SPU_State.Right, Ch_PCM, Got_S, A_St);
                     if A_St = Ok and then Got_S > 0 and then Have_Left then
                        declare
                           Pairs  : constant Natural := Natural'Min (Left_Cnt, Got_S);
                           Stereo : I16_Array (0 .. Natural'Max (1, Pairs * 2) - 1);
                        begin
                           for K in 0 .. Pairs - 1 loop
                              Stereo (K * 2)     := Left_PCM (K);
                              Stereo (K * 2 + 1) := Ch_PCM (K);
                           end loop;
                           if Pairs > 0 then
                              Append_PCM (Stereo, Pairs * 2);
                           end if;
                           Have_Left := False;
                        end;
                     end if;
                  end if;
               end;
            end if;
         end if;
      end Decode_Audio_From_Parsed;
   begin
      Index.Item_ID := Item.ID;
      Index.Frame_Sectors.Clear;
      Sample_Rate  := 37800;
      Channels     := 2;
      PCM_Out      := null;
      Sample_Count := 0;

      if not PSX.IO.Disc.Is_Open (D)
        or else PSX.IO.Disc.Total_Sectors (D) = 0
        or else Item.Start_Sector >= PSX.IO.Disc.Total_Sectors (D)
      then
         Status := Out_Of_Range;
         return;
      end if;

      if Should_Abort /= null and then Should_Abort.all then
         Status := Cancelled;
         return;
      end if;

      Sec_Sz   := PSX.IO.Disc.Sector_Size (D);
      Bulk_Buf := new Byte_Array (0 .. Bulk_Secs * Sec_Sz - 1);
      Start_S  := Item.Start_Sector;
      End_S    := Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1);

      --  Look back up to 2 sectors for Square FF8/FF9/CC embedded audio preceding frame 0
      if Start_S >= 1 then
         for Back in 1 .. Natural'Min (2, Start_S) loop
            declare
               Check_S : constant Sector_Index := Item.Start_Sector - Back;
               R_St    : Status_Code;
            begin
               PSX.IO.Disc.Read_Sector (D, Check_S, Sec_Buf, R_St);
               exit when R_St /= Ok;
               PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
               exit when Parsed.Data_Length < 48;
               declare
                  User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
               begin
                  for I in 0 .. Parsed.Data_Length - 1 loop
                     User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
                  end loop;
                  PSX.Video.Variants.Identify_Sector (User_Data, V_Info);
                  if V_Info.Kind = PSX.Video.Variants.Sec_Embedded_Audio then
                     Start_S := Check_S;
                  else
                     exit;
                  end if;
               end;
            end;
         end loop;
      end if;

      PSX.Audio.Reset_State (XA_State);
      PSX.Audio.Reset_State (SPU_State);

      --  Single-pass bulk scan: chunk 0 also probes primary XA/SPU audio stream before decoding
      Cur_S := Start_S;
      declare
         Audio_Probed : Boolean := False;
      begin
         while Cur_S <= End_S loop
            if Should_Abort /= null and then Should_Abort.all then
               Index.Frame_Sectors.Clear;
               Free_PCM (PCM_Out);
               PSX.IO.Files.Free_Bytes (Bulk_Buf);
               Sample_Count := 0;
               Status       := Cancelled;
               return;
            end if;

            declare
               Want : constant Positive := Positive'Min (Bulk_Secs, End_S - Cur_S + 1);
               R_St : Status_Code;
            begin
               PSX.IO.Disc.Read_Sectors_Bulk (D, Cur_S, Want, Bulk_Buf.all, Got_Secs, R_St);
               exit when R_St /= Ok or else Got_Secs = 0;

               --  Identify primary XA channel or Square embedded SPU audio from the first bulk chunk
               if not Audio_Probed then
                  Audio_Probed := True;
                  for K in 0 .. Got_Secs - 1 loop
                     declare
                        Base : constant Natural := K * Sec_Sz;
                     begin
                        for B in 0 .. Sec_Sz - 1 loop
                           Sec_Buf (B) := Bulk_Buf (Base + B);
                        end loop;
                        PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
                        if PSX.CD.Is_XA_Audio (Parsed) then
                           declare
                              Non_Zero : Boolean := False;
                           begin
                              for I in 0 .. Parsed.Data_Length - 1 loop
                                 if Sec_Buf (Parsed.Data_Offset + I) /= 0 then
                                    Non_Zero := True;
                                    exit;
                                 end if;
                              end loop;
                              if Non_Zero or else not Found_XA then
                                 Found_XA    := True;
                                 XA_File_Num := Parsed.Subheader.File_Number;
                                 XA_Channel  := Parsed.Subheader.Channel;
                                 Sample_Rate := PSX.Audio.XA.Sample_Rate (Parsed.Subheader.Coding);
                                 Channels    := PSX.Audio.XA.Channels (Parsed.Subheader.Coding);
                                 exit when Non_Zero;
                              end if;
                           end;
                        elsif not Found_XA and then Parsed.Data_Length >= 48 then
                           declare
                              User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
                           begin
                              for I in 0 .. Parsed.Data_Length - 1 loop
                                 User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
                              end loop;
                              PSX.Video.Variants.Identify_Sector (User_Data, V_Info);
                              if V_Info.Kind = PSX.Video.Variants.Sec_Embedded_Audio
                                and then V_Info.Payload_Len >= PSX.Audio.SPU.SPU_Block_Bytes
                              then
                                 Found_SPU   := True;
                                 Sample_Rate := V_Info.Audio_Sample_Rate;
                                 Channels    := 2;
                                 exit;
                              end if;
                           end;
                        end if;
                     end;
                  end loop;
               end if;

               for K in 0 .. Got_Secs - 1 loop
                  declare
                     Base   : constant Natural := K * Sec_Sz;
                     Sec_No : constant Sector_Index := Cur_S + K;
                  begin
                     for B in 0 .. Sec_Sz - 1 loop
                        Sec_Buf (B) := Bulk_Buf (Base + B);
                     end loop;
                     PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
                     V_Info := (others => <>);

                     if Parsed.Data_Length >= 48 and then not PSX.CD.Is_XA_Audio (Parsed) then
                        declare
                           User_Data : Byte_Array (0 .. Parsed.Data_Length - 1);
                        begin
                           for I in 0 .. Parsed.Data_Length - 1 loop
                              User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
                           end loop;
                           PSX.Video.Variants.Identify_Sector (User_Data, V_Info);
                           if Sec_No >= Item.Start_Sector
                             and then V_Info.Kind = PSX.Video.Variants.Sec_Video_Chunk
                             and then V_Info.Chunk_Index = 0
                             and then (Index.Frame_Sectors.Is_Empty or else V_Info.Frame_Number /= Last_F_Num)
                           then
                              Index.Frame_Sectors.Append (Sec_No);
                              Last_F_Num := V_Info.Frame_Number;
                           end if;
                        end;
                     end if;

                     if Found_XA or else Found_SPU then
                        Decode_Audio_From_Parsed;
                     end if;
                  end;
               end loop;

               exit when Cur_S > End_S - Got_Secs;
               Cur_S := Cur_S + Got_Secs;
            end;
         end loop;
      end;

      PSX.IO.Files.Free_Bytes (Bulk_Buf);

      if Should_Abort /= null and then Should_Abort.all then
         Index.Frame_Sectors.Clear;
         Free_PCM (PCM_Out);
         Sample_Count := 0;
         Status       := Cancelled;
         return;
      end if;

      Sample_Count := Out_Used;
      Status       := Ok;
      if Sample_Count > 0 and then PSX.Audio.Enhance.Is_Enabled (Enhance) then
         Apply_Audio_Enhance_Buffer
           (PCM_Out, Sample_Count, Sample_Rate, Channels, Enhance, Status, Should_Abort);
         if Status /= Ok then
            Index.Frame_Sectors.Clear;
            Free_PCM (PCM_Out);
            Sample_Count := 0;
         end if;
      end if;
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Bulk_Buf);
         Index.Frame_Sectors.Clear;
         Free_PCM (PCM_Out);
         Sample_Count := 0;
         Status       := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Index_And_Decode_Video_Audio_With_Disc;

   type Video_Audio_Kind is (Aud_None, Aud_XA, Aud_Embedded_SPU);
   Max_Emb_Ch_Samples : constant := 4096;

   --  Caller-owned pipeline state for parallel STR video extraction (zero globals, zero mutexes).
   --  Producer fields are confined to Produce_Frame; Writer fields to Writer_Task / Consume_Frame.
   type STR_Pipeline_Context is limited new PSX.Concurrency.Video_Pipe.Frame_Pipeline_Context with record
      Disc        : PSX.IO.Disc.Disc_Reader;
      Cur_Sec     : Sector_Index := 0;
      End_Sec     : Sector_Index := 0;
      Opts        : Export_Options;
      Out_Base    : Unbounded_String := Null_Unbounded_String;
      AVI         : PSX.IO.Files.AVI_Writer;
      Y4M         : PSX.IO.Files.Y4M_Writer;
      WAV         : PSX.IO.Files.WAV_Writer;
      AVI_Opened  : Boolean := False;
      Y4M_Opened  : Boolean := False;
      WAV_Opened  : Boolean := False;
      Has_Audio   : Boolean := False;
      Audio_Kind  : Video_Audio_Kind := Aud_None;
      XA_File_Num : U8 := 0;
      XA_Channel  : U8 := 0;
      XA_State    : PSX.Audio.Stereo_ADPCM_State;
      SPU_State   : PSX.Audio.Stereo_ADPCM_State;
      Audio_Proc  : PSX.Audio.Enhance.Audio_Processor_State;
      Left_PCM    : I16_Array (0 .. Max_Emb_Ch_Samples - 1) := (others => 0);
      Left_Count  : Natural := 0;
      Have_Left   : Boolean := False;
      Frm_Buf     : PSX.IO.Files.Byte_Array_Access := null;
      Cancel      : PSX.Concurrency.Cancel_Token_Access := null;
      AVI_W       : PSX.Image.Image_Dim := 320;
      AVI_H       : PSX.Image.Image_Dim := 240;
   end record;

   overriding procedure Produce_Frame
     (Ctx      : in out STR_Pipeline_Context;
      Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code);

   overriding procedure Consume_Frame
     (Ctx    : in out STR_Pipeline_Context;
      Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code);

   procedure Append_Pending_Audio
     (Buf     : in out PSX.Concurrency.Video_Pipe.Sample_Array_Access;
      Used    : in out Natural;
      Src     : I16_Array;
      Src_Cnt : Natural)
   is
      Cap : constant Natural := (if Buf = null then 0 else Buf'Length);
   begin
      if Src_Cnt = 0 then
         return;
      end if;
      if Used + Src_Cnt > Cap then
         declare
            New_Cap : constant Natural :=
              Natural'Max (8192, Natural'Max (Cap * 2, Used + Src_Cnt));
            New_Buf : constant PSX.Concurrency.Video_Pipe.Sample_Array_Access :=
              new I16_Array (0 .. New_Cap - 1);
         begin
            for I in 0 .. Used - 1 loop
               New_Buf (I) := Buf (I);
            end loop;
            PSX.Concurrency.Video_Pipe.Free_Samples (Buf);
            Buf := New_Buf;
         end;
      end if;
      for I in 0 .. Src_Cnt - 1 loop
         Buf (Used + I) := Src (Src'First + I);
      end loop;
      Used := Used + Src_Cnt;
   end Append_Pending_Audio;

   procedure Write_STR_Audio_Samples
     (Ctx     : in out STR_Pipeline_Context;
      Samples : I16_Array;
      Count   : Natural;
      Status  : out Status_Code)
   is
      Out_Buf   : PCM_Array_Access := null;
      Out_Buf24 : PCM24_Array_Access := null;
      Use_24    : constant Boolean :=
        Ctx.Opts.Video_Fmt /= Video_AVI_RGB24 and then Ctx.Opts.Audio_Enh.Bits_24;
   begin
      Status := Ok;
      if Count = 0 then
         return;
      end if;

      if Use_24 then
         declare
            Max_Out : constant Natural :=
              PSX.Audio.Enhance.Max_Output_Samples
                (Count, Ctx.Audio_Proc.Src_Rate, Ctx.Audio_Proc.Dst_Rate, Ctx.Audio_Proc.Channels);
            Got_Out : Natural := 0;
         begin
            Out_Buf24 := new I32_Array (0 .. Natural'Max (1, Max_Out) - 1);
            PSX.Audio.Enhance.Process_Chunk_24
              (Ctx.Audio_Proc, Samples, Count, Out_Buf24.all, Got_Out, Status);
            if Status = Ok and then Got_Out > 0 then
               PSX.IO.Files.Write_WAV_Samples_24 (Ctx.WAV, Out_Buf24.all, Got_Out, Status);
            end if;
            Free_PCM24 (Out_Buf24);
         end;
         return;
      end if;

      if PSX.Audio.Enhance.Is_Enabled (Ctx.Opts.Audio_Enh) then
         declare
            Max_Out : constant Natural :=
              PSX.Audio.Enhance.Max_Output_Samples
                (Count, Ctx.Audio_Proc.Src_Rate, Ctx.Audio_Proc.Dst_Rate, Ctx.Audio_Proc.Channels);
            Got_Out : Natural := 0;
         begin
            Out_Buf := new I16_Array (0 .. Natural'Max (1, Max_Out) - 1);
            PSX.Audio.Enhance.Process_Chunk
              (Ctx.Audio_Proc, Samples, Count, Out_Buf.all, Got_Out, Status);
            if Status = Ok and then Got_Out > 0 then
               if Ctx.Opts.Video_Fmt = Video_AVI_RGB24 then
                  PSX.IO.Files.Write_AVI_Audio_PCM16 (Ctx.AVI, Out_Buf.all, Got_Out, Status);
               else
                  PSX.IO.Files.Write_WAV_Samples (Ctx.WAV, Out_Buf.all, Got_Out, Status);
               end if;
            end if;
            Free_PCM (Out_Buf);
         end;
         return;
      end if;

      if Ctx.Opts.Video_Fmt = Video_AVI_RGB24 then
         PSX.IO.Files.Write_AVI_Audio_PCM16 (Ctx.AVI, Samples, Count, Status);
      else
         PSX.IO.Files.Write_WAV_Samples (Ctx.WAV, Samples, Count, Status);
      end if;
   exception
      when E : others =>
         Free_PCM (Out_Buf);
         Free_PCM24 (Out_Buf24);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Write_STR_Audio_Samples;

   overriding procedure Produce_Frame
     (Ctx      : in out STR_Pipeline_Context;
      Job      : out PSX.Concurrency.Video_Pipe.Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code)
   is
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      V_Info     : PSX.Video.Variants.Variant_Sector_Info;
      Assembling : Boolean := False;
      Exp_Chunks : Positive := 1;
      Next_Chunk : Natural := 0;
      Filled     : Natural := 0;
      Active_Num : U32 := 0;
      Active_Hdr : PSX.Video.BS.BS_Header;
      Active_W   : PSX.Video.Video_Width := 320;
      Active_H   : PSX.Video.Video_Height := 240;
      Active_Var : PSX.Video.Variants.Video_Variant := PSX.Video.Variants.Variant_Standard_STR;
      St         : Status_Code := Ok;
      Aud_Buf    : PSX.Concurrency.Video_Pipe.Sample_Array_Access := null;
      Aud_Used   : Natural := 0;
   begin
      Job      := (others => <>);
      Has_More := False;
      Status   := Ok;

      if Ctx.Frm_Buf = null then
         Ctx.Frm_Buf := new Byte_Array (0 .. PSX.Video.STR.Max_Demuxed_Frame - 1);
         Ctx.Frm_Buf.all := (others => 0);
      end if;

      while Ctx.Cur_Sec <= Ctx.End_Sec loop
         if Ctx.Cancel /= null and then Ctx.Cancel.Is_Cancelled then
            PSX.Concurrency.Video_Pipe.Free_Samples (Aud_Buf);
            Status := Cancelled;
            return;
         end if;

         PSX.IO.Disc.Read_Sector (Ctx.Disc, Ctx.Cur_Sec, Sec_Buf, St);
         Ctx.Cur_Sec := Ctx.Cur_Sec + 1;
         if St /= Ok then
            PSX.Concurrency.Video_Pipe.Free_Samples (Aud_Buf);
            Status := St;
            return;
         end if;

         PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (Ctx.Disc), Parsed);

         --  Interleaved XA audio inside the video span -> queue in order for Writer_Task
         if Ctx.Audio_Kind = Aud_XA
           and then PSX.CD.Is_XA_Audio (Parsed)
           and then Parsed.Subheader.File_Number = Ctx.XA_File_Num
           and then Parsed.Subheader.Channel = Ctx.XA_Channel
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
               PSX.Audio.XA.Decode_Sector (Pay, Parsed.Subheader.Coding, Ctx.XA_State, Sec_PCM, Got_S, A_St);
               if A_St = Ok and then Got_S > 0 then
                  Append_Pending_Audio (Aud_Buf, Aud_Used, Sec_PCM, Got_S);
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
                 and then Ctx.Audio_Kind = Aud_Embedded_SPU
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
                           State           => Ctx.SPU_State.Left,
                           Out_PCM         => Ctx.Left_PCM,
                           Samples_Written => Got_S,
                           Status          => A_St);
                        if A_St = Ok and then Got_S > 0 then
                           Ctx.Left_Count := Got_S;
                           Ctx.Have_Left  := True;
                        end if;
                     else
                        PSX.Audio.SPU.Decode_Raw_Blocks
                          (Data            => User_Data,
                           Start_Offset    => V_Info.Payload_Offset,
                           Byte_Len        => V_Info.Payload_Len,
                           State           => Ctx.SPU_State.Right,
                           Out_PCM         => Ch_PCM,
                           Samples_Written => Got_S,
                           Status          => A_St);
                        if A_St = Ok and then Got_S > 0 and then Ctx.Have_Left then
                           declare
                              Pairs      : constant Natural := Natural'Min (Ctx.Left_Count, Got_S);
                              Stereo_PCM : I16_Array (0 .. Natural'Max (1, Pairs * 2) - 1);
                           begin
                              for K in 0 .. Pairs - 1 loop
                                 Stereo_PCM (K * 2)     := Ctx.Left_PCM (K);
                                 Stereo_PCM (K * 2 + 1) := Ch_PCM (K);
                              end loop;
                              if Pairs > 0 then
                                 Append_Pending_Audio (Aud_Buf, Aud_Used, Stereo_PCM, Pairs * 2);
                              end if;
                              Ctx.Have_Left := False;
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
                          Natural'Min (V_Info.Payload_Len, Ctx.Frm_Buf'Length - Filled);
                     begin
                        for I in 0 .. Take - 1 loop
                           Ctx.Frm_Buf (Filled + I) := User_Data (V_Info.Payload_Offset + I);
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
                              PSX.Video.BS.Parse_Header (Ctx.Frm_Buf.all, 0, Frm_Hdr, Hdr_St);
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
                              Chroma_Mode => Ctx.Opts.Chroma,
                              Enhance     => Ctx.Opts.Video_Enh,
                              Payload     => new Byte_Array (0 .. Natural'Max (1, Pay_Len) - 1),
                              Payload_Len => Pay_Len,
                              Audio       => Aud_Buf,
                              Audio_Count => Aud_Used,
                              Audio_Only  => False);
                           Aud_Buf := null;
                           for I in 0 .. Pay_Len - 1 loop
                              Job.Payload (I) := Ctx.Frm_Buf (BS_Off + I);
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

      --  Emit any trailing decoded audio collected after the last video frame
      if Aud_Used > 0 then
         Job :=
           (Seq         => 0,
            Header      => <>,
            Width       => 320,
            Height      => 240,
            Q_Matrix    => PSX.Video.MDEC.Default_Quant_Matrix,
            Chroma_Mode => Ctx.Opts.Chroma,
            Enhance     => Ctx.Opts.Video_Enh,
            Payload     => null,
            Payload_Len => 0,
            Audio       => Aud_Buf,
            Audio_Count => Aud_Used,
            Audio_Only  => True);
         Aud_Buf  := null;
         Has_More := True;
      end if;
   exception
      when E : others =>
         PSX.Concurrency.Video_Pipe.Free_Samples (Aud_Buf);
         PSX.Concurrency.Video_Pipe.Free_Job_Buffers (Job);
         Has_More := False;
         Status   := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Produce_Frame;

   overriding procedure Consume_Frame
     (Ctx    : in out STR_Pipeline_Context;
      Frame  : PSX.Concurrency.Video_Pipe.Decoded_Frame;
      Status : out Status_Code)
   is
      Base : constant String := To_String (Ctx.Out_Base);
   begin
      Status := Ok;
      if Ctx.Has_Audio
        and then Frame.Audio /= null
        and then Frame.Audio_Count > 0
      then
         Write_STR_Audio_Samples (Ctx, Frame.Audio.all, Frame.Audio_Count, Status);
         if Status /= Ok then
            return;
         end if;
      end if;

      if Frame.Audio_Only or else Frame.RGB = null then
         return;
      end if;

      case Ctx.Opts.Video_Fmt is
         when Video_AVI_RGB24 =>
            if Frame.Width /= Ctx.AVI_W or else Frame.Height /= Ctx.AVI_H then
               Status := Invalid_Format;
               return;
            end if;
            PSX.IO.Files.Write_AVI_Video_RGB24 (Ctx.AVI, Frame.RGB.all, Status);
         when Video_PNG_Seq =>
            Write_RGB_Image
              (Base & "_f" & Zero_Pad (Frame.Seq, 5) & ".png",
               Frame.Width, Frame.Height, Frame.RGB.all, Image_PNG, Status);
         when Video_BMP_Seq =>
            Write_RGB_Image
              (Base & "_f" & Zero_Pad (Frame.Seq, 5) & ".bmp",
               Frame.Width, Frame.Height, Frame.RGB.all, Image_BMP, Status);
         when Video_Y4M =>
            if Frame.Width /= Ctx.AVI_W or else Frame.Height /= Ctx.AVI_H then
               Status := Invalid_Format;
               return;
            end if;
            PSX.IO.Files.Write_Y4M_Frame_RGB24 (Ctx.Y4M, Frame.RGB.all, Status);
      end case;
   exception
      when E : others =>
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Consume_Frame;

   procedure Extract_Video_Item
     (Disc_Path   : String;
      Item        : PSX.Index.Disc_Item;
      Out_Dir     : String;
      Opts        : Export_Options;
      Cancel      : PSX.Concurrency.Cancel_Token_Access;
      Progress    : PSX.Concurrency.Progress_Monitor_Access;
      Status      : out Status_Code;
      Parent_Path : String := "")
   is
      Base        : constant String :=
        Make_Item_Base_Path (Out_Dir, Item, Opts.Preserve_Tree, Parent_Path);
      Use_Stdout  : constant Boolean :=
        Opts.Video_Fmt = Video_Y4M and then Opts.Y4M_To_Stdout;
      Ctx         : STR_Pipeline_Context;
      Frames_Out  : Natural := 0;
      Aud_Rate    : PSX.Audio.Sample_Rate_Hz := 37800;
      Aud_Ch      : PSX.Audio.Channel_Count  := 2;
      Probe_Sec   : PSX.CD.Sector_Buffer;
      Probe_P     : PSX.CD.Parsed_Sector;
      Close_St    : Status_Code;
      Probed_Dims : Boolean := False;
      Probed_W    : PSX.Video.Video_Width  := 320;
      Probed_H    : PSX.Video.Video_Height := 240;
   begin
      if Opts.Skip_Existing and then not Use_Stdout then
         if (Opts.Video_Fmt = Video_AVI_RGB24 and then Ada.Directories.Exists (Base & ".avi"))
           or else (Opts.Video_Fmt = Video_Y4M and then Ada.Directories.Exists (Base & ".y4m"))
         then
            Status := Ok;
            return;
         end if;
      end if;

      PSX.IO.Disc.Open (Ctx.Disc, Disc_Path, Status);
      if Status /= Ok then
         return;
      end if;
      if PSX.IO.Disc.Total_Sectors (Ctx.Disc) = 0 then
         PSX.IO.Disc.Close (Ctx.Disc);
         Status := Truncated_Input;
         return;
      end if;

      Ctx.Cur_Sec  := Item.Start_Sector;
      Ctx.End_Sec  := Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (Ctx.Disc) - 1);
      Ctx.Opts     := Opts;
      Ctx.Cancel   := Cancel;
      Ctx.Out_Base := To_Unbounded_String (Base);

      --  In FF8/FF9/Chrono Cross movies, frame 0's Left & Right audio sectors
      --  precede the first video chunk by 2 sectors. Look back up to 2 sectors
      --  so frame 0's audio is never clipped (works even with existing .idx files).
      if Ctx.Cur_Sec >= 1 then
         for Back in 1 .. Natural'Min (2, Ctx.Cur_Sec) loop
            declare
               Check_Sec : constant Sector_Index := Item.Start_Sector - Back;
               Probe_V   : PSX.Video.Variants.Variant_Sector_Info;
            begin
               PSX.IO.Disc.Read_Sector (Ctx.Disc, Check_Sec, Probe_Sec, Close_St);
               exit when Close_St /= Ok;
               PSX.CD.Parse_Sector (Probe_Sec, PSX.IO.Disc.Format (Ctx.Disc), Probe_P);
               exit when Probe_P.Data_Length < 48;
               declare
                  User_Data : Byte_Array (0 .. Probe_P.Data_Length - 1);
               begin
                  for I in 0 .. Probe_P.Data_Length - 1 loop
                     User_Data (I) := Probe_Sec (Probe_P.Data_Offset + I);
                  end loop;
                  PSX.Video.Variants.Identify_Sector (User_Data, Probe_V);
                  if Probe_V.Kind = PSX.Video.Variants.Sec_Embedded_Audio then
                     Ctx.Cur_Sec := Check_Sec;
                  else
                     exit;
                  end if;
               end;
            end;
         end loop;
      end if;

      --  Probe for interleaved CD-XA audio, Square embedded SPU-ADPCM audio,
      --  and actual video frame dimensions within the first 256 sectors of the video span.
      Ctx.Has_Audio   := False;
      Ctx.Audio_Kind  := Aud_None;
      Ctx.XA_File_Num := 0;
      Ctx.XA_Channel  := 0;
      if Ctx.Cur_Sec <= Ctx.End_Sec then
         declare
            Probe_End : constant Sector_Index :=
              Ctx.Cur_Sec + Natural'Min (256, Ctx.End_Sec - Ctx.Cur_Sec);
            Found_Aud_Signal : Boolean := False;
         begin
            for S in Ctx.Cur_Sec .. Probe_End loop
               PSX.IO.Disc.Read_Sector (Ctx.Disc, S, Probe_Sec, Close_St);
               exit when Close_St /= Ok;
               PSX.CD.Parse_Sector (Probe_Sec, PSX.IO.Disc.Format (Ctx.Disc), Probe_P);
               if PSX.CD.Is_XA_Audio (Probe_P) then
                  if not Found_Aud_Signal then
                     declare
                        Has_Signal : Boolean := False;
                     begin
                        for I in 0 .. Probe_P.Data_Length - 1 loop
                           if Probe_Sec (Probe_P.Data_Offset + I) /= 0 then
                              Has_Signal := True;
                              exit;
                           end if;
                        end loop;

                        if Has_Signal or else not Ctx.Has_Audio then
                           Ctx.Has_Audio   := True;
                           Ctx.Audio_Kind  := Aud_XA;
                           Ctx.XA_File_Num := Probe_P.Subheader.File_Number;
                           Ctx.XA_Channel  := Probe_P.Subheader.Channel;
                           Aud_Rate        := PSX.Audio.XA.Sample_Rate (Probe_P.Subheader.Coding);
                           Aud_Ch          := PSX.Audio.XA.Channels (Probe_P.Subheader.Coding);
                           if Has_Signal then
                              Found_Aud_Signal := True;
                           end if;
                        end if;
                     end;
                  end if;
               elsif Probe_P.Data_Length >= 32 then
                  declare
                     User_Data : Byte_Array (0 .. Probe_P.Data_Length - 1);
                     Probe_V   : PSX.Video.Variants.Variant_Sector_Info;
                  begin
                     for I in 0 .. Probe_P.Data_Length - 1 loop
                        User_Data (I) := Probe_Sec (Probe_P.Data_Offset + I);
                     end loop;
                     PSX.Video.Variants.Identify_Sector (User_Data, Probe_V);
                     if not Probed_Dims and then Probe_V.Kind = PSX.Video.Variants.Sec_Video_Chunk then
                        Probed_W    := Probe_V.Width;
                        Probed_H    := Probe_V.Height;
                        Probed_Dims := True;
                     elsif not Ctx.Has_Audio
                       and then Probe_V.Kind = PSX.Video.Variants.Sec_Embedded_Audio
                       and then Probe_V.Payload_Len >= PSX.Audio.SPU.SPU_Block_Bytes
                     then
                        Ctx.Has_Audio    := True;
                        Ctx.Audio_Kind   := Aud_Embedded_SPU;
                        Aud_Rate         := Probe_V.Audio_Sample_Rate;
                        Aud_Ch           := 2;
                        Found_Aud_Signal := True;
                     end if;
                  end;
               end if;
               exit when Found_Aud_Signal and then Probed_Dims;
            end loop;
         end;
      end if;

      PSX.Audio.Reset_State (Ctx.XA_State);
      PSX.Audio.Reset_State (Ctx.SPU_State);
      PSX.Audio.Enhance.Init_Processor (Ctx.Audio_Proc, Aud_Rate, Aud_Ch, Opts.Audio_Enh);
      Ctx.Have_Left  := False;
      Ctx.Left_Count := 0;
      if Progress /= null then
         Progress.Reset (U64 (Natural'Max (1, Item.Frame_Count)));
      end if;

      declare
         Nat_W    : constant PSX.Video.Video_Width :=
           (if Probed_Dims then Probed_W
            else PSX.Video.Video_Width (Natural'Min (PSX.Video.Max_Video_Width, Natural'Max (16, Item.Width))));
         Nat_H    : constant PSX.Video.Video_Height :=
           (if Probed_Dims then Probed_H
            else PSX.Video.Video_Height (Natural'Min (PSX.Video.Max_Video_Height, Natural'Max (16, Item.Height))));
         Out_W    : constant PSX.Image.Image_Dim :=
           PSX.Video.Enhance.Output_Width (Nat_W, Nat_H, Opts.Video_Enh);
         Out_H    : constant PSX.Image.Image_Dim :=
           PSX.Video.Enhance.Output_Height (Nat_W, Nat_H, Opts.Video_Enh);
         Eff_Rate : constant PSX.Audio.Sample_Rate_Hz :=
           PSX.Audio.Enhance.Effective_Sample_Rate (Aud_Rate, Opts.Audio_Enh.Target_Rate);
         Est_Frame_Bytes : constant U64 :=
           U64 (PSX.Output.AVI.RGB24_Frame_Bytes (Out_W, Out_H))
           + U64 (if Ctx.Has_Audio then 16_384 else 0);
         Est_Total_Bytes : constant U64 :=
           U64 (Natural'Max (1, Item.Frame_Count)) * Est_Frame_Bytes;
         Use_OpenDML     : constant Boolean := Est_Total_Bytes >= 700_000_000;
      begin
         Ctx.AVI_W := Out_W;
         Ctx.AVI_H := Out_H;
         if Opts.Video_Fmt = Video_AVI_RGB24 then
            PSX.IO.Files.Open_AVI
              (Ctx.AVI, Base & ".avi",
               (Width       => Out_W,
                Height      => Out_H,
                FPS_Num     => Item.FPS_Num,
                FPS_Den     => Item.FPS_Den,
                Codec       => PSX.Output.AVI.Codec_RGB24,
                Has_Audio   => Ctx.Has_Audio,
                Sample_Rate => Eff_Rate,
                Channels    => Aud_Ch),
               Status,
               OpenDML     => Use_OpenDML);
            if Status /= Ok then
               PSX.IO.Disc.Close (Ctx.Disc);
               return;
            end if;
            Ctx.AVI_Opened := True;
         else
            --  Non-AVI export: optional Y4M video stream (file or stdout) + companion WAV audio
            case Opts.Video_Fmt is
               when Video_Y4M =>
                  PSX.IO.Files.Open_Y4M
                    (Ctx.Y4M,
                     (if Use_Stdout then "-" else Base & ".y4m"),
                     Out_W, Out_H, Item.FPS_Num, Item.FPS_Den, Status);
                  if Status /= Ok then
                     PSX.IO.Disc.Close (Ctx.Disc);
                     return;
                  end if;
                  Ctx.Y4M_Opened := True;
               when others =>
                  null;
            end case;
            if Use_Stdout then
               Ctx.Has_Audio := False;
            end if;
            if Ctx.Has_Audio then
               PSX.IO.Files.Open_WAV
                 (Ctx.WAV, Base & ".wav", Eff_Rate, Aud_Ch, Status,
                  Bits_Per_Sample => (if Opts.Audio_Enh.Bits_24 then 24 else 16));
               if Status /= Ok then
                  if Ctx.Y4M_Opened then
                     PSX.IO.Files.Close_Y4M (Ctx.Y4M, Close_St);
                     Ctx.Y4M_Opened := False;
                  end if;
                  PSX.IO.Disc.Close (Ctx.Disc);
                  return;
               end if;
               if PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                  PSX.IO.Files.Set_WAV_Metadata
                    (Ctx.WAV, PSX.IO.Index_File.Item_Display_Name (Item), "PSX-Audio-Video", "");
               end if;
               Ctx.WAV_Opened := True;
            end if;
         end if;
      end;

      --  Run parallel multi-worker intra-frame MDEC decoding pipeline!
      PSX.Concurrency.Video_Pipe.Run_Parallel_Decode
        (Ctx          => Ctx,
         Worker_Count => PSX.Concurrency.Default_Worker_Count (Opts.Jobs),
         Cancel       => Cancel,
         Progress     => Progress,
         Frames_Done  => Frames_Out,
         Status       => Status);
      pragma Unreferenced (Frames_Out);

      --  Flush any buffered resampler/limiter lookahead frames before closing audio/AVI
      if Status = Ok and then Ctx.Has_Audio and then PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
         declare
            Max_F   : constant Natural :=
              PSX.Audio.Enhance.Max_Flush_Samples
                (Ctx.Audio_Proc.Src_Rate, Ctx.Audio_Proc.Dst_Rate, Ctx.Audio_Proc.Channels);
            Use_24  : constant Boolean := Ctx.WAV_Opened and then Opts.Audio_Enh.Bits_24;
            F_Buf   : PCM_Array_Access := null;
            F_Buf24 : PCM24_Array_Access := null;
            F_Cnt   : Natural := 0;
            F_St    : Status_Code := Ok;
         begin
            begin
               if Use_24 then
                  F_Buf24 := new I32_Array (0 .. Natural'Max (1, Max_F) - 1);
                  PSX.Audio.Enhance.Flush_Processor_24 (Ctx.Audio_Proc, F_Buf24.all, F_Cnt, F_St);
                  if F_St = Ok and then F_Cnt > 0 then
                     PSX.IO.Files.Write_WAV_Samples_24 (Ctx.WAV, F_Buf24.all, F_Cnt, F_St);
                  end if;
               else
                  F_Buf := new I16_Array (0 .. Natural'Max (1, Max_F) - 1);
                  PSX.Audio.Enhance.Flush_Processor (Ctx.Audio_Proc, F_Buf.all, F_Cnt, F_St);
                  if F_St = Ok and then F_Cnt > 0 then
                     if Ctx.AVI_Opened then
                        PSX.IO.Files.Write_AVI_Audio_PCM16 (Ctx.AVI, F_Buf.all, F_Cnt, F_St);
                     elsif Ctx.WAV_Opened then
                        PSX.IO.Files.Write_WAV_Samples (Ctx.WAV, F_Buf.all, F_Cnt, F_St);
                     end if;
                  end if;
               end if;
               if F_St /= Ok then
                  Status := F_St;
               end if;
               Free_PCM (F_Buf);
               Free_PCM24 (F_Buf24);
            exception
               when others =>
                  Free_PCM (F_Buf);
                  Free_PCM24 (F_Buf24);
                  raise;
            end;
         end;
      end if;

      if Ctx.AVI_Opened then
         PSX.IO.Files.Close_AVI (Ctx.AVI, Close_St);
         Ctx.AVI_Opened := False;
         if Status = Ok and then Close_St /= Ok then
            Status := Close_St;
         end if;
      end if;
      if Ctx.Y4M_Opened then
         PSX.IO.Files.Close_Y4M (Ctx.Y4M, Close_St);
         Ctx.Y4M_Opened := False;
         if Status = Ok and then Close_St /= Ok then
            Status := Close_St;
         end if;
      end if;
      if Ctx.WAV_Opened then
         PSX.IO.Files.Close_WAV (Ctx.WAV, Close_St);
         Ctx.WAV_Opened := False;
         if Status = Ok and then Close_St /= Ok then
            Status := Close_St;
         end if;
      end if;

      PSX.IO.Files.Free_Bytes (Ctx.Frm_Buf);
      PSX.IO.Disc.Close (Ctx.Disc);
      if Progress /= null then
         Progress.Mark_Done;
      end if;
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Ctx.Frm_Buf);
         if Ctx.AVI_Opened then
            PSX.IO.Files.Close_AVI (Ctx.AVI, Close_St);
         end if;
         if Ctx.Y4M_Opened then
            PSX.IO.Files.Close_Y4M (Ctx.Y4M, Close_St);
         end if;
         if Ctx.WAV_Opened then
            PSX.IO.Files.Close_WAV (Ctx.WAV, Close_St);
         end if;
         PSX.IO.Disc.Close (Ctx.Disc);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Extract_Video_Item;

   procedure Extract_TIM_With_Disc
     (D      : in out PSX.IO.Disc.Disc_Reader;
      Item   : PSX.Index.Disc_Item;
      Base   : String;
      Opts   : Export_Options;
      Status : out Status_Code)
   is
      Blob     : PSX.IO.Files.Byte_Array_Access := null;
      RGBA     : PSX.IO.Files.Byte_Array_Access := null;
      Info     : PSX.Image.TIM.TIM_Info;
      Pal_Cnt  : Positive;
      Ext      : constant String := (if Opts.Image_Fmt = Image_PNG then ".png" else ".bmp");
   begin
      if Opts.Skip_Existing and then not Opts.All_Palettes
        and then Ada.Directories.Exists (Base & Ext)
      then
         Status := Ok;
         return;
      end if;

      Read_TIM_Blob_From_Disc (D, Item, Blob, Status);
      if Status /= Ok or else Blob = null then
         return;
      end if;

      PSX.Image.TIM.Parse_Header (Blob.all, 0, Info, Status);
      if Status /= Ok then
         PSX.IO.Files.Free_Bytes (Blob);
         return;
      end if;

      Pal_Cnt := PSX.Image.TIM.Palette_Count (Info);
      RGBA    := new Byte_Array (0 .. Info.Width * Info.Height * 4 - 1);

      if Opts.All_Palettes and then Pal_Cnt > 1 then
         Status := Ok;
         for P in 0 .. Pal_Cnt - 1 loop
            declare
               Dest : constant String := Base & "_p" & Zero_Pad (P, 2) & Ext;
            begin
               if not (Opts.Skip_Existing and then Ada.Directories.Exists (Dest)) then
                  PSX.Image.TIM.Decode_RGBA (Blob.all, Info, P, Opts.Alpha, RGBA.all, Status);
                  exit when Status /= Ok;
                  Write_RGBA_Image (Dest, Info.Width, Info.Height, RGBA.all, Opts.Image_Fmt, Status);
                  exit when Status /= Ok;
               end if;
            end;
         end loop;
      else
         PSX.Image.TIM.Decode_RGBA (Blob.all, Info, Opts.Palette_Idx, Opts.Alpha, RGBA.all, Status);
         if Status = Ok then
            Write_RGBA_Image (Base & Ext, Info.Width, Info.Height, RGBA.all, Opts.Image_Fmt, Status);
         end if;
      end if;

      PSX.IO.Files.Free_Bytes (Blob);
      PSX.IO.Files.Free_Bytes (RGBA);
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Blob);
         PSX.IO.Files.Free_Bytes (RGBA);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Extract_TIM_With_Disc;

   procedure Extract_SPU_With_Disc
     (D      : in out PSX.IO.Disc.Disc_Reader;
      Item   : PSX.Index.Disc_Item;
      Base   : String;
      Opts   : Export_Options;
      Status : out Status_Code)
   is
      Blob       : PSX.IO.Files.Byte_Array_Access := null;
      PCM        : PCM_Array_Access := null;
      PCM24      : PCM24_Array_Access := null;
      Flsh24     : PCM24_Array_Access := null;
      V_Info     : PSX.Audio.SPU.VAG_Info;
      Loop_Inf   : PSX.Audio.SPU.Loop_Info;
      SPU_St     : PSX.Audio.ADPCM_Channel_State := (0, 0);
      WAV_W      : PSX.IO.Files.WAV_Writer;
      WAV_Opened : Boolean := False;
      Out_Path   : constant String := Base & ".wav";
      C_St       : Status_Code;
   begin
      if Opts.Skip_Existing and then Ada.Directories.Exists (Out_Path) then
         Status := Ok;
         return;
      end if;

      Read_TIM_Blob_From_Disc (D, Item, Blob, Status);
      if Status /= Ok or else Blob = null then
         return;
      end if;

      PSX.Audio.SPU.Parse_VAG_Header (Blob.all, V_Info, Status);
      if Status /= Ok then
         PSX.IO.Files.Free_Bytes (Blob);
         return;
      end if;

      declare
         Avail_64  : constant U64 :=
           (if Blob'Length >= V_Info.Data_Offset
            then U64 (Blob'Length - V_Info.Data_Offset) else 0);
         Pay_Len   : constant Natural := Natural (U64'Min (U64 (V_Info.Data_Size), Avail_64));
         Max_Samp  : Natural;
         Got_S     : Natural := 0;
         Out_Rate  : PSX.Audio.Sample_Rate_Hz := V_Info.Sample_Rate;
         VAG_Title : constant String := Trim_VAG_Name (V_Info.Name);
      begin
         if Pay_Len < PSX.Audio.SPU.SPU_Block_Bytes then
            PSX.IO.Files.Free_Bytes (Blob);
            Status := Truncated_Input;
            return;
         end if;

         PSX.Audio.SPU.Scan_Stream_Loop (Blob.all, V_Info.Data_Offset, Pay_Len, Loop_Inf);
         Max_Samp := (Pay_Len / PSX.Audio.SPU.SPU_Block_Bytes + 1)
                     * PSX.Audio.SPU.Samples_Per_Block;
         PCM := new I16_Array (0 .. Max_Samp - 1);
         PSX.Audio.SPU.Decode_Mono_Stream
           (Blob.all, V_Info.Data_Offset, Pay_Len, SPU_St, PCM.all, Got_S, Status);
         PSX.IO.Files.Free_Bytes (Blob);

         if Status = Ok and then Opts.Audio_Enh.Bits_24 then
            declare
               Proc     : PSX.Audio.Enhance.Audio_Processor_State;
               Dst_Rate : constant PSX.Audio.Sample_Rate_Hz :=
                 PSX.Audio.Enhance.Effective_Sample_Rate
                   (V_Info.Sample_Rate, Opts.Audio_Enh.Target_Rate);
               Max_Main : constant Natural :=
                 PSX.Audio.Enhance.Max_Output_Samples (Got_S, V_Info.Sample_Rate, Dst_Rate, 1);
               Max_Flsh : constant Natural :=
                 PSX.Audio.Enhance.Max_Flush_Samples (V_Info.Sample_Rate, Dst_Rate, 1);
               Main_C   : Natural := 0;
               Flsh_C   : Natural := 0;
            begin
               Out_Rate := Dst_Rate;
               PSX.Audio.Enhance.Init_Processor (Proc, V_Info.Sample_Rate, 1, Opts.Audio_Enh);
               if Opts.Audio_Enh.Normalize then
                  declare
                     Meter : PSX.Audio.Enhance.LUFS_Meter_State;
                  begin
                     PSX.Audio.Enhance.Init_LUFS_Meter (Meter, V_Info.Sample_Rate, 1);
                     PSX.Audio.Enhance.Feed_LUFS_Chunk (Meter, PCM.all, Got_S);
                     PSX.Audio.Enhance.Set_Gain_Q14
                       (Proc, PSX.Audio.Enhance.Compute_Normalize_Gain_Q14 (Meter));
                  end;
               end if;
               PCM24 := new I32_Array (0 .. Natural'Max (1, Max_Main + Max_Flsh) - 1);
               PSX.Audio.Enhance.Process_Chunk_24 (Proc, PCM.all, Got_S, PCM24.all, Main_C, Status);
               if Status = Ok then
                  Flsh24 := new I32_Array (0 .. Natural'Max (1, Max_Flsh) - 1);
                  PSX.Audio.Enhance.Flush_Processor_24 (Proc, Flsh24.all, Flsh_C, Status);
                  if Status = Ok then
                     for I in 0 .. Flsh_C - 1 loop
                        PCM24 (Main_C + I) := Flsh24 (I);
                     end loop;
                     Got_S := Main_C + Flsh_C;
                     if Opts.Audio_Enh.DC_Remove and then Got_S > 0 then
                        PSX.Audio.Enhance.Apply_Fade_Out_24 (PCM24.all, Got_S, 1);
                     end if;
                  end if;
                  Free_PCM24 (Flsh24);
               end if;
               if Status = Ok then
                  PSX.IO.Files.Open_WAV (WAV_W, Out_Path, Out_Rate, 1, Status, Bits_Per_Sample => 24);
                  if Status = Ok then
                     WAV_Opened := True;
                     if Loop_Inf.Has_Loop then
                        declare
                           LS : constant U32 := U32
                             ((U64 (Loop_Inf.Loop_Start) * U64 (Out_Rate)) / U64 (V_Info.Sample_Rate));
                           LE : constant U32 := U32
                             ((U64 (Loop_Inf.Loop_End) * U64 (Out_Rate)) / U64 (V_Info.Sample_Rate));
                        begin
                           PSX.IO.Files.Set_WAV_Loop (WAV_W, LS, U32'Max (LS, LE));
                        end;
                     end if;
                     if VAG_Title'Length > 0 then
                        PSX.IO.Files.Set_WAV_Metadata (WAV_W, VAG_Title, "PSX-Audio-Video", "");
                     end if;
                     PSX.IO.Files.Write_WAV_Samples_24 (WAV_W, PCM24.all, Got_S, Status);
                     PSX.IO.Files.Close_WAV (WAV_W, C_St);
                     WAV_Opened := False;
                     if Status = Ok and then C_St /= Ok then
                        Status := C_St;
                     end if;
                  end if;
               end if;
               Free_PCM24 (PCM24);
            end;
         elsif Status = Ok then
            if PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
               Apply_Audio_Enhance_Buffer (PCM, Got_S, Out_Rate, 1, Opts.Audio_Enh, Status);
            end if;
            if Status = Ok then
               PSX.IO.Files.Open_WAV (WAV_W, Out_Path, Out_Rate, 1, Status);
               if Status = Ok then
                  WAV_Opened := True;
                  if Loop_Inf.Has_Loop then
                     declare
                        LS : constant U32 := U32
                          ((U64 (Loop_Inf.Loop_Start) * U64 (Out_Rate)) / U64 (V_Info.Sample_Rate));
                        LE : constant U32 := U32
                          ((U64 (Loop_Inf.Loop_End) * U64 (Out_Rate)) / U64 (V_Info.Sample_Rate));
                     begin
                        PSX.IO.Files.Set_WAV_Loop (WAV_W, LS, U32'Max (LS, LE));
                     end;
                  end if;
                  if VAG_Title'Length > 0 then
                     PSX.IO.Files.Set_WAV_Metadata (WAV_W, VAG_Title, "PSX-Audio-Video", "");
                  end if;
                  PSX.IO.Files.Write_WAV_Samples (WAV_W, PCM.all, Got_S, Status);
                  PSX.IO.Files.Close_WAV (WAV_W, C_St);
                  WAV_Opened := False;
                  if Status = Ok and then C_St /= Ok then
                     Status := C_St;
                  end if;
               end if;
            end if;
         end if;
      end;
      Free_PCM (PCM);
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Blob);
         Free_PCM (PCM);
         Free_PCM24 (Flsh24);
         Free_PCM24 (PCM24);
         if WAV_Opened then
            PSX.IO.Files.Close_WAV (WAV_W, C_St);
         end if;
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Extract_SPU_With_Disc;

   procedure Extract_XA_With_Disc
     (D      : in out PSX.IO.Disc.Disc_Reader;
      Item   : PSX.Index.Disc_Item;
      Base   : String;
      Opts   : Export_Options;
      Cancel : PSX.Concurrency.Cancel_Token_Access;
      Status : out Status_Code)
   is
      WAV_W      : PSX.IO.Files.WAV_Writer;
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      State      : PSX.Audio.Stereo_ADPCM_State;
      Aud_Proc   : PSX.Audio.Enhance.Audio_Processor_State;
      PCM        : I16_Array (0 .. PSX.Audio.XA.Max_Samples_Per_Sector - 1);
      Out_Buf    : PCM_Array_Access := null;
      F_Buf      : PCM_Array_Access := null;
      Out_Buf24  : PCM24_Array_Access := null;
      F_Buf24    : PCM24_Array_Access := null;
      Norm_Gain  : PSX.Audio.Enhance.Gain_Scale_Q14 := PSX.Audio.Enhance.Unity_Gain_Q14;
      Got_S      : Natural;
      Opened     : Boolean := False;
      C_St       : Status_Code;
      Last_Sec   : constant Sector_Index :=
        Sector_Index'Min (Item.End_Sector, PSX.IO.Disc.Total_Sectors (D) - 1);
   begin
      Status := Ok;
      if Opts.Skip_Existing and then Ada.Directories.Exists (Base & ".wav") then
         return;
      end if;

      --  Optional Pass 1: Measure integrated ITU-R BS.1770 K-weighted loudness for normalization
      if Opts.Audio_Enh.Normalize then
         declare
            Meter     : PSX.Audio.Enhance.LUFS_Meter_State;
            M_Init    : Boolean := False;
            M_State   : PSX.Audio.Stereo_ADPCM_State;
            M_St      : Status_Code := Ok;
         begin
            PSX.Audio.Reset_State (M_State);
            for S in Item.Start_Sector .. Last_Sec loop
               if Cancel /= null and then Cancel.Is_Cancelled then
                  Status := Cancelled;
                  return;
               end if;
               PSX.IO.Disc.Read_Sector (D, S, Sec_Buf, M_St);
               exit when M_St /= Ok;
               PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
               if PSX.CD.Is_XA_Audio (Parsed)
                 and then Parsed.Subheader.File_Number = Item.XA_File_Number
                 and then Parsed.Subheader.Channel = Item.XA_Channel
               then
                  if not M_Init then
                     PSX.Audio.Enhance.Init_LUFS_Meter
                       (Meter,
                        PSX.Audio.XA.Sample_Rate (Parsed.Subheader.Coding),
                        PSX.Audio.XA.Channels (Parsed.Subheader.Coding));
                     M_Init := True;
                  end if;
                  declare
                     Pay : Byte_Array (0 .. Parsed.Data_Length - 1);
                  begin
                     for I in 0 .. Parsed.Data_Length - 1 loop
                        Pay (I) := Sec_Buf (Parsed.Data_Offset + I);
                     end loop;
                     PSX.Audio.XA.Decode_Sector (Pay, Parsed.Subheader.Coding, M_State, PCM, Got_S, M_St);
                     if M_St = Ok and then Got_S > 0 then
                        PSX.Audio.Enhance.Feed_LUFS_Chunk (Meter, PCM, Got_S);
                     end if;
                  end;
               end if;
            end loop;
            if M_Init then
               Norm_Gain := PSX.Audio.Enhance.Compute_Normalize_Gain_Q14 (Meter);
            end if;
         end;
      end if;

      PSX.Audio.Reset_State (State);
      for S in Item.Start_Sector .. Last_Sec loop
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
                  if Opts.Audio_Enh.Normalize then
                     PSX.Audio.Enhance.Set_Gain_Q14 (Aud_Proc, Norm_Gain);
                  end if;
                  PSX.IO.Files.Open_WAV
                    (WAV_W, Base & ".wav", Eff_Rate, Ch_Cnt, Status,
                     Bits_Per_Sample => (if Opts.Audio_Enh.Bits_24 then 24 else 16));
                  if Status = Ok and then PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                     PSX.IO.Files.Set_WAV_Metadata
                       (WAV_W, PSX.IO.Index_File.Item_Display_Name (Item), "PSX-Audio-Video", "");
                  end if;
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
               if Opts.Audio_Enh.Bits_24 then
                  declare
                     Max_Out : constant Natural :=
                       PSX.Audio.Enhance.Max_Output_Samples
                         (Got_S, Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, Aud_Proc.Channels);
                     Got_Out : Natural := 0;
                  begin
                     Out_Buf24 := new I32_Array (0 .. Natural'Max (1, Max_Out) - 1);
                     PSX.Audio.Enhance.Process_Chunk_24
                       (Aud_Proc, PCM, Got_S, Out_Buf24.all, Got_Out, Status);
                     if Status = Ok and then Got_Out > 0 then
                        PSX.IO.Files.Write_WAV_Samples_24 (WAV_W, Out_Buf24.all, Got_Out, Status);
                     end if;
                     Free_PCM24 (Out_Buf24);
                  end;
               elsif PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                  declare
                     Max_Out : constant Natural :=
                       PSX.Audio.Enhance.Max_Output_Samples
                         (Got_S, Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, Aud_Proc.Channels);
                     Got_Out : Natural := 0;
                  begin
                     Out_Buf := new I16_Array (0 .. Natural'Max (1, Max_Out) - 1);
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
               F_Cnt : Natural := 0;
            begin
               if Opts.Audio_Enh.Bits_24 then
                  F_Buf24 := new I32_Array (0 .. Natural'Max (1, Max_F) - 1);
                  PSX.Audio.Enhance.Flush_Processor_24 (Aud_Proc, F_Buf24.all, F_Cnt, Status);
                  if Status = Ok and then F_Cnt > 0 then
                     PSX.IO.Files.Write_WAV_Samples_24 (WAV_W, F_Buf24.all, F_Cnt, Status);
                  end if;
                  Free_PCM24 (F_Buf24);
               else
                  F_Buf := new I16_Array (0 .. Natural'Max (1, Max_F) - 1);
                  PSX.Audio.Enhance.Flush_Processor (Aud_Proc, F_Buf.all, F_Cnt, Status);
                  if Status = Ok and then F_Cnt > 0 then
                     PSX.IO.Files.Write_WAV_Samples (WAV_W, F_Buf.all, F_Cnt, Status);
                  end if;
                  Free_PCM (F_Buf);
               end if;
            end;
         end if;
         PSX.IO.Files.Close_WAV (WAV_W, C_St);
         if Status = Ok and then C_St /= Ok then
            Status := C_St;
         end if;
      end if;
   exception
      when E : others =>
         Free_PCM (Out_Buf);
         Free_PCM (F_Buf);
         Free_PCM24 (Out_Buf24);
         Free_PCM24 (F_Buf24);
         if Opened then
            PSX.IO.Files.Close_WAV (WAV_W, C_St);
         end if;
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Extract_XA_With_Disc;

   procedure Extract_Item
     (Disc_Path   : String;
      Item        : PSX.Index.Disc_Item;
      Out_Dir     : String;
      Opts        : Export_Options;
      Cancel      : PSX.Concurrency.Cancel_Token_Access := null;
      Progress    : PSX.Concurrency.Progress_Monitor_Access := null;
      Status      : out Status_Code;
      Parent_Path : String := "")
   is
      Base : constant String :=
        Make_Item_Base_Path (Out_Dir, Item, Opts.Preserve_Tree, Parent_Path);
   begin
      if Out_Dir'Length > 0 and then not (Opts.Video_Fmt = Video_Y4M and then Opts.Y4M_To_Stdout)
        and then not Ada.Directories.Exists (Out_Dir)
      then
         Ada.Directories.Create_Path (Out_Dir);
      end if;

      case Item.Kind is
         when PSX.Index.Kind_Image_TIM =>
            declare
               D : PSX.IO.Disc.Disc_Reader;
            begin
               PSX.IO.Disc.Open (D, Disc_Path, Status);
               if Status = Ok then
                  Extract_TIM_With_Disc (D, Item, Base, Opts, Status);
                  PSX.IO.Disc.Close (D);
               end if;
            exception
               when E : others =>
                  PSX.IO.Disc.Close (D);
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
            end;

         when PSX.Index.Kind_Audio_XA =>
            declare
               D : PSX.IO.Disc.Disc_Reader;
            begin
               PSX.IO.Disc.Open (D, Disc_Path, Status);
               if Status = Ok then
                  Extract_XA_With_Disc (D, Item, Base, Opts, Cancel, Status);
                  PSX.IO.Disc.Close (D);
               end if;
            exception
               when E : others =>
                  PSX.IO.Disc.Close (D);
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
            end;

         when PSX.Index.Kind_Audio_SPU =>
            declare
               D : PSX.IO.Disc.Disc_Reader;
            begin
               PSX.IO.Disc.Open (D, Disc_Path, Status);
               if Status = Ok then
                  Extract_SPU_With_Disc (D, Item, Base, Opts, Status);
                  PSX.IO.Disc.Close (D);
               end if;
            exception
               when E : others =>
                  PSX.IO.Disc.Close (D);
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
            end;

         when PSX.Index.Kind_Video_STR =>
            Extract_Video_Item
              (Disc_Path, Item, Out_Dir, Opts, Cancel, Progress, Status, Parent_Path);

         when PSX.Index.Kind_Audio_CDDA =>
            --  Extract Red Book CD-DA audio track to 16-bit or 24-bit stereo WAV
            --  with automatic CUE FLAGS PRE de-emphasis, optional 2-pass LUFS normalization,
            --  and RIFF LIST INFO metadata.
            declare
               package SIO renames Ada.Streams.Stream_IO;
               Trk_Path   : Unbounded_String;
               Start_Off  : U64;
               End_Off    : U64;
               Pre_Emph   : Boolean := False;
               Eff_Enh    : PSX.Audio.Enhance.Audio_Enhance_Options := Opts.Audio_Enh;
               F          : SIO.File_Type;
               WAV_W      : PSX.IO.Files.WAV_Writer;
               WAV_Opened : Boolean := False;
               Out_Buf    : PCM_Array_Access := null;
               F_Buf      : PCM_Array_Access := null;
               Out_Buf24  : PCM24_Array_Access := null;
               F_Buf24    : PCM24_Array_Access := null;
               Aud_Proc   : PSX.Audio.Enhance.Audio_Processor_State;
               Norm_Gain  : PSX.Audio.Enhance.Gain_Scale_Q14 := PSX.Audio.Enhance.Unity_Gain_Q14;
               Eff_Rate   : constant PSX.Audio.Sample_Rate_Hz :=
                 PSX.Audio.Enhance.Effective_Sample_Rate (44100, Opts.Audio_Enh.Target_Rate);
               Total_B    : U64;
               Rem_B      : U64;
               Chunk_Max  : constant := 4096;
               SEA        : Ada.Streams.Stream_Element_Array (1 .. Chunk_Max);
               PCM_Chunk  : I16_Array (0 .. Chunk_Max / 2 - 1);
               Raw_Pair   : Byte_Array (0 .. 1);
               Last       : Ada.Streams.Stream_Element_Offset;
               C_St       : Status_Code;
            begin
               Resolve_CDDA_Track
                 (Disc_Path, Item.CDDA_Track, Trk_Path, Start_Off, End_Off, Pre_Emph, Status);
               if Opts.Skip_Existing and then Ada.Directories.Exists (Base & ".wav") then
                  Status := Ok;
                  return;
               end if;
               if Status /= Ok or else not Ada.Directories.Exists (To_String (Trk_Path)) then
                  Status := IO_Error;
                  return;
               end if;
               if Pre_Emph then
                  Eff_Enh.De_Emphasis := True;
               end if;
               if Start_Off >= End_Off then
                  Status := Truncated_Input;
                  return;
               end if;
               if Item.Byte_Size > 0 and then Item.Byte_Size < End_Off - Start_Off then
                  End_Off := Start_Off + Item.Byte_Size;
               end if;
               Total_B := ((End_Off - Start_Off) / 4) * 4;
               if Total_B = 0 then
                  Status := Truncated_Input;
                  return;
               end if;

               SIO.Open (F, SIO.In_File, To_String (Trk_Path), Form => "shared=yes");

               --  Optional Pass 1: Measure integrated LUFS loudness
               if Eff_Enh.Normalize then
                  declare
                     Meter : PSX.Audio.Enhance.LUFS_Meter_State;
                     P1_B  : U64 := Total_B;
                  begin
                     PSX.Audio.Enhance.Init_LUFS_Meter (Meter, 44100, 2);
                     SIO.Set_Index (F, SIO.Positive_Count (Start_Off + 1));
                     while P1_B > 0 loop
                        if Cancel /= null and then Cancel.Is_Cancelled then
                           SIO.Close (F);
                           Status := Cancelled;
                           return;
                        end if;
                        declare
                           Want : constant Natural := Natural (U64'Min (U64 (Chunk_Max), P1_B));
                        begin
                           SIO.Read (F, SEA (1 .. Ada.Streams.Stream_Element_Offset (Want)), Last);
                           exit when Last < 2;
                           declare
                              Pairs : constant Natural := Natural (Last) / 2;
                           begin
                              for K in 0 .. Pairs - 1 loop
                                 Raw_Pair (0) := U8 (SEA (Ada.Streams.Stream_Element_Offset (K * 2 + 1)));
                                 Raw_Pair (1) := U8 (SEA (Ada.Streams.Stream_Element_Offset (K * 2 + 2)));
                                 PCM_Chunk (K) := PSX.Endian.Read_I16_LE (Raw_Pair, 0);
                              end loop;
                              PSX.Audio.Enhance.Feed_LUFS_Chunk (Meter, PCM_Chunk, Pairs);
                              P1_B := P1_B - U64 (Pairs * 2);
                           end;
                        end;
                     end loop;
                     Norm_Gain := PSX.Audio.Enhance.Compute_Normalize_Gain_Q14 (Meter);
                  end;
               end if;

               PSX.Audio.Enhance.Init_Processor (Aud_Proc, 44100, 2, Eff_Enh);
               if Eff_Enh.Normalize then
                  PSX.Audio.Enhance.Set_Gain_Q14 (Aud_Proc, Norm_Gain);
               end if;
               PSX.IO.Files.Open_WAV
                 (WAV_W, Base & ".wav", Eff_Rate, 2, Status,
                  Bits_Per_Sample => (if Eff_Enh.Bits_24 then 24 else 16));
               if Status /= Ok then
                  SIO.Close (F);
                  return;
               end if;
               if PSX.Audio.Enhance.Is_Enabled (Eff_Enh) then
                  PSX.IO.Files.Set_WAV_Metadata
                    (WAV_W,
                     PSX.IO.Index_File.Item_Display_Name (Item),
                     "PSX-Audio-Video",
                     Zero_Pad (Item.CDDA_Track, 2));
               end if;
               WAV_Opened := True;

               Rem_B := Total_B;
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
                     SIO.Read (F, SEA (1 .. Ada.Streams.Stream_Element_Offset (Want)), Last);
                     exit when Last < 2;
                     declare
                        Pairs : constant Natural := Natural (Last) / 2;
                     begin
                        for K in 0 .. Pairs - 1 loop
                           Raw_Pair (0) := U8 (SEA (Ada.Streams.Stream_Element_Offset (K * 2 + 1)));
                           Raw_Pair (1) := U8 (SEA (Ada.Streams.Stream_Element_Offset (K * 2 + 2)));
                           PCM_Chunk (K) := PSX.Endian.Read_I16_LE (Raw_Pair, 0);
                        end loop;
                        if Eff_Enh.Bits_24 then
                           declare
                              Max_Out : constant Natural :=
                                PSX.Audio.Enhance.Max_Output_Samples
                                  (Pairs, Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, 2);
                              Got_Out : Natural := 0;
                           begin
                              Out_Buf24 := new I32_Array (0 .. Natural'Max (1, Max_Out) - 1);
                              PSX.Audio.Enhance.Process_Chunk_24
                                (Aud_Proc, PCM_Chunk, Pairs, Out_Buf24.all, Got_Out, Status);
                              if Status = Ok and then Got_Out > 0 then
                                 PSX.IO.Files.Write_WAV_Samples_24 (WAV_W, Out_Buf24.all, Got_Out, Status);
                              end if;
                              Free_PCM24 (Out_Buf24);
                           end;
                        elsif PSX.Audio.Enhance.Is_Enabled (Eff_Enh) then
                           declare
                              Max_Out : constant Natural :=
                                PSX.Audio.Enhance.Max_Output_Samples
                                  (Pairs, Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, 2);
                              Got_Out : Natural := 0;
                           begin
                              Out_Buf := new I16_Array (0 .. Natural'Max (1, Max_Out) - 1);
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

               if Status = Ok and then PSX.Audio.Enhance.Is_Enabled (Eff_Enh) then
                  declare
                     Max_F : constant Natural :=
                       PSX.Audio.Enhance.Max_Flush_Samples (Aud_Proc.Src_Rate, Aud_Proc.Dst_Rate, 2);
                     F_Cnt : Natural := 0;
                  begin
                     if Eff_Enh.Bits_24 then
                        F_Buf24 := new I32_Array (0 .. Natural'Max (1, Max_F) - 1);
                        PSX.Audio.Enhance.Flush_Processor_24 (Aud_Proc, F_Buf24.all, F_Cnt, Status);
                        if Status = Ok and then F_Cnt > 0 then
                           PSX.IO.Files.Write_WAV_Samples_24 (WAV_W, F_Buf24.all, F_Cnt, Status);
                        end if;
                        Free_PCM24 (F_Buf24);
                     else
                        F_Buf := new I16_Array (0 .. Natural'Max (1, Max_F) - 1);
                        PSX.Audio.Enhance.Flush_Processor (Aud_Proc, F_Buf.all, F_Cnt, Status);
                        if Status = Ok and then F_Cnt > 0 then
                           PSX.IO.Files.Write_WAV_Samples (WAV_W, F_Buf.all, F_Cnt, Status);
                        end if;
                        Free_PCM (F_Buf);
                     end if;
                  end;
               end if;

               SIO.Close (F);
               PSX.IO.Files.Close_WAV (WAV_W, C_St);
               WAV_Opened := False;
               if Status = Ok and then C_St /= Ok then
                  Status := C_St;
               end if;
               if Progress /= null then
                  Progress.Mark_Done;
               end if;
            exception
               when E : others =>
                  Free_PCM (Out_Buf);
                  Free_PCM (F_Buf);
                  Free_PCM24 (Out_Buf24);
                  Free_PCM24 (F_Buf24);
                  if SIO.Is_Open (F) then
                     SIO.Close (F);
                  end if;
                  if WAV_Opened then
                     PSX.IO.Files.Close_WAV (WAV_W, C_St);
                  end if;
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
            end;

         when PSX.Index.Kind_ISO_File =>
            --  Stream Form 1 user data directly to disk (zero large-buffer memory spike)
            declare
               package SIO renames Ada.Streams.Stream_IO;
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
               SEA     : Ada.Streams.Stream_Element_Array (1 .. PSX.CD.Max_Sector_Size);
            begin
               if Opts.Skip_Existing and then Ada.Directories.Exists (Base & ".bin") then
                  Status := Ok;
                  return;
               end if;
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
                           SEA (Ada.Streams.Stream_Element_Offset (I + 1)) :=
                             Ada.Streams.Stream_Element (Sec_Buf (Parsed.Data_Offset + I));
                        end loop;
                        SIO.Write (Out_F, SEA (1 .. Ada.Streams.Stream_Element_Offset (Take)));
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
               when E : others =>
                  if SIO.Is_Open (Out_F) then
                     SIO.Close (Out_F);
                  end if;
                  PSX.IO.Disc.Close (D);
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
            end;
      end case;
   exception
      when E : others =>
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Extract_Item;

   Max_Cached_Batch_Workers : constant := 64;

   type Worker_Disc_Slot is limited record
      Disc   : PSX.IO.Disc.Disc_Reader;
      Opened : Boolean := False;
   end record
     with Alignment => 64;

   type Worker_Disc_Pool is array (1 .. Max_Cached_Batch_Workers) of Worker_Disc_Slot;
   type Worker_Disc_Pool_Access is access Worker_Disc_Pool;
   procedure Free_Worker_Disc_Pool is new Ada.Unchecked_Deallocation
     (Worker_Disc_Pool, Worker_Disc_Pool_Access);

   package String_Vectors is new Ada.Containers.Vectors
     (Index_Type   => Natural,
      Element_Type => Unbounded_String);

   type Batch_Extract_Context is limited new PSX.Concurrency.Batch_Pool.Batch_Job_Context with record
      Disc_Path    : Unbounded_String := Null_Unbounded_String;
      Out_Dir      : Unbounded_String := Null_Unbounded_String;
      Opts         : Export_Options;
      Items        : PSX.IO.Index_File.Item_Vectors.Vector;
      Parent_Paths : String_Vectors.Vector;
      Cancel       : PSX.Concurrency.Cancel_Token_Access := null;
      Progress     : PSX.Concurrency.Progress_Monitor_Access := null;
      Worker_Discs : Worker_Disc_Pool_Access := null;
   end record;

   overriding procedure Execute
     (Ctx       : in out Batch_Extract_Context;
      Job_Index : Natural;
      Worker_ID : Positive;
      Status    : out Status_Code)
   is
      It      : constant PSX.Index.Disc_Item := Ctx.Items.Element (Job_Index);
      Out_Dir : constant String := To_String (Ctx.Out_Dir);
      P_Path  : constant String :=
        (if Job_Index < Natural (Ctx.Parent_Paths.Length)
         then To_String (Ctx.Parent_Paths.Element (Job_Index)) else "");
      Base    : constant String :=
        Make_Item_Base_Path (Out_Dir, It, Ctx.Opts.Preserve_Tree, P_Path);
   begin
      if (It.Kind = PSX.Index.Kind_Image_TIM
            or else It.Kind = PSX.Index.Kind_Audio_XA
            or else It.Kind = PSX.Index.Kind_Audio_SPU)
        and then Ctx.Worker_Discs /= null
        and then Worker_ID <= Max_Cached_Batch_Workers
      then
         if not Ctx.Worker_Discs (Worker_ID).Opened then
            PSX.IO.Disc.Open (Ctx.Worker_Discs (Worker_ID).Disc, To_String (Ctx.Disc_Path), Status);
            if Status /= Ok then
               if Ctx.Progress /= null then
                  Ctx.Progress.Advance (1);
               end if;
               return;
            end if;
            Ctx.Worker_Discs (Worker_ID).Opened := True;
         end if;

         if It.Kind = PSX.Index.Kind_Image_TIM then
            Extract_TIM_With_Disc
              (Ctx.Worker_Discs (Worker_ID).Disc, It, Base, Ctx.Opts, Status);
         elsif It.Kind = PSX.Index.Kind_Audio_SPU then
            Extract_SPU_With_Disc
              (Ctx.Worker_Discs (Worker_ID).Disc, It, Base, Ctx.Opts, Status);
         else
            Extract_XA_With_Disc
              (Ctx.Worker_Discs (Worker_ID).Disc, It, Base, Ctx.Opts, Ctx.Cancel, Status);
         end if;
         if Ctx.Progress /= null then
            Ctx.Progress.Advance (1);
         end if;
         return;
      end if;

      Extract_Item
        (Disc_Path   => To_String (Ctx.Disc_Path),
         Item        => It,
         Out_Dir     => Out_Dir,
         Opts        => Ctx.Opts,
         Cancel      => Ctx.Cancel,
         Progress    => null,
         Status      => Status,
         Parent_Path => P_Path);
      if Ctx.Progress /= null then
         Ctx.Progress.Advance (1);
      end if;
   end Execute;

   procedure Close_Worker_Discs (Ctx : in out Batch_Extract_Context) is
   begin
      if Ctx.Worker_Discs /= null then
         for W in Ctx.Worker_Discs'Range loop
            if Ctx.Worker_Discs (W).Opened then
               PSX.IO.Disc.Close (Ctx.Worker_Discs (W).Disc);
               Ctx.Worker_Discs (W).Opened := False;
            end if;
         end loop;
         Free_Worker_Disc_Pool (Ctx.Worker_Discs);
      end if;
   end Close_Worker_Discs;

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
      Ctx           : Batch_Extract_Context;
      Video_Items   : PSX.IO.Index_File.Item_Vectors.Vector;
      Video_Parents : String_Vectors.Vector;
      Ok_B, Err_B   : Natural := 0;
      St_B          : Status_Code := Ok;

      function Resolve_Parent (Parent_ID : Integer) return Unbounded_String is
      begin
         if not Opts.Preserve_Tree or else Parent_ID < 0 then
            return Null_Unbounded_String;
         end if;
         for K in 0 .. Natural (Catalog.Items.Length) - 1 loop
            if Catalog.Items.Element (K).ID = Parent_ID then
               return To_Unbounded_String
                 (PSX.IO.Index_File.Item_Display_Name (Catalog.Items.Element (K)));
            end if;
         end loop;
         return Null_Unbounded_String;
      end Resolve_Parent;
   begin
      Succeeded := 0;
      Failed    := 0;
      Status    := Ok;

      if not Ada.Directories.Exists (Out_Dir) then
         Ada.Directories.Create_Path (Out_Dir);
      end if;

      for I in 0 .. Natural (Catalog.Items.Length) - 1 loop
         declare
            It : constant PSX.Index.Disc_Item := Catalog.Items.Element (I);
         begin
            if It.Kind = PSX.Index.Kind_Image_TIM
              or else It.Kind = PSX.Index.Kind_Audio_XA
              or else It.Kind = PSX.Index.Kind_Audio_SPU
              or else It.Kind = PSX.Index.Kind_Audio_CDDA
            then
               Ctx.Items.Append (It);
               Ctx.Parent_Paths.Append (Resolve_Parent (It.Parent_ID));
            elsif It.Kind = PSX.Index.Kind_Video_STR then
               Video_Items.Append (It);
               Video_Parents.Append (Resolve_Parent (It.Parent_ID));
            end if;
         end;
      end loop;

      Ctx.Disc_Path := To_Unbounded_String (Disc_Path);
      Ctx.Out_Dir   := To_Unbounded_String (Out_Dir);
      Ctx.Opts      := Opts;
      Ctx.Cancel    := Cancel;
      Ctx.Progress  := Progress;

      if Progress /= null then
         Progress.Reset (U64 (Natural (Ctx.Items.Length) + Natural (Video_Items.Length)));
      end if;

      --  1. Fan out all TIM images & XA/CD-DA audio streams across Batch_Pool workers
      if not Ctx.Items.Is_Empty then
         begin
            Ctx.Worker_Discs := new Worker_Disc_Pool;
            PSX.Concurrency.Batch_Pool.Run_Parallel_Batch
              (Job_Count    => Natural (Ctx.Items.Length),
               Worker_Count => PSX.Concurrency.Default_Worker_Count (Opts.Jobs),
               Ctx          => Ctx,
               Cancel       => Cancel,
               Progress     => null,
               Succeeded    => Ok_B,
               Failed       => Err_B,
               Status       => St_B);
            Close_Worker_Discs (Ctx);
         exception
            when others =>
               Close_Worker_Discs (Ctx);
               raise;
         end;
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
              (Disc_Path, Video_Items.Element (I), Out_Dir, Opts, Cancel, null, V_St,
               Parent_Path => (if I < Natural (Video_Parents.Length)
                               then To_String (Video_Parents.Element (I)) else ""));
            if Progress /= null then
               Progress.Advance (1);
            end if;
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

      if Progress /= null then
         Progress.Mark_Done;
      end if;
   exception
      when E : others =>
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Extract_All_Media;

   procedure Convert_Standalone
     (Input_Path  : String;
      Output_Path : String;
      Opts        : Export_Options;
      Cancel      : PSX.Concurrency.Cancel_Token_Access := null;
      Progress    : PSX.Concurrency.Progress_Monitor_Access := null;
      Status      : out Status_Code)
   is
      Max_VAG_Bytes : constant U64 := 128 * 1024 * 1024;
      Data          : PSX.IO.Files.Byte_Array_Access := null;

      function Safe_Upper_Ext (Path : String) return String is
      begin
         if Path'Length = 0 then
            return "";
         end if;
         return Ada.Characters.Handling.To_Upper (Ada.Directories.Extension (Path));
      exception
         when others =>
            return "";
      end Safe_Upper_Ext;

      function Safe_Parent_Dir (Path : String) return String is
      begin
         if Path'Length = 0 then
            return ".";
         end if;
         declare
            Dir : constant String := Ada.Directories.Containing_Directory (Path);
         begin
            return (if Dir'Length = 0 then "." else Dir);
         end;
      exception
         when others =>
            return ".";
      end Safe_Parent_Dir;

      Up_Ext : constant String := Safe_Upper_Ext (Input_Path);
   begin
      if Input_Path'Length = 0 or else Output_Path'Length = 0 then
         Status := IO_Error;
         return;
      end if;

      --  If .STR or .XA container with CD sectors, scan it as a mini disc and extract!
      if Up_Ext = "STR" or else Up_Ext = "XA" then
         declare
            Cat          : PSX.IO.Index_File.Disc_Catalog;
            Out_Dir      : constant String := Safe_Parent_Dir (Output_Path);
            Ok_C, Fail_C : Natural;
         begin
            Scan_Disc (Input_Path, Cat, Cancel, Progress, Status);
            if Status = Ok and then not Cat.Items.Is_Empty then
               Extract_All_Media
                 (Input_Path, Cat, Out_Dir,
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
               RGBA : PSX.IO.Files.Byte_Array_Access := null;
            begin
               RGBA := new Byte_Array (0 .. T_Info.Width * T_Info.Height * 4 - 1);
               PSX.Image.TIM.Decode_RGBA
                 (Data.all, T_Info, Opts.Palette_Idx, Opts.Alpha, RGBA.all, Status);
               if Status = Ok then
                  Write_RGBA_Image
                    (Output_Path, T_Info.Width, T_Info.Height, RGBA.all, Opts.Image_Fmt, Status);
               end if;
               PSX.IO.Files.Free_Bytes (RGBA);
               PSX.IO.Files.Free_Bytes (Data);
               return;
            exception
               when E : others =>
                  PSX.IO.Files.Free_Bytes (RGBA);
                  PSX.IO.Files.Free_Bytes (Data);
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
                  return;
            end;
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
               Avail_64   : constant U64 :=
                 (if Data'Length >= V_Info.Data_Offset
                  then U64 (Data'Length - V_Info.Data_Offset) else 0);
               Pay_Len_64 : constant U64 := U64'Min (U64 (V_Info.Data_Size), Avail_64);
               PCM        : PCM_Array_Access := null;
               State      : PSX.Audio.ADPCM_Channel_State := (0, 0);
               Got_S      : Natural;
               Out_Rate   : PSX.Audio.Sample_Rate_Hz := V_Info.Sample_Rate;
               WAV_W      : PSX.IO.Files.WAV_Writer;
               WAV_Opened : Boolean := False;
               C_St       : Status_Code;
            begin
               if Pay_Len_64 = 0 then
                  PSX.IO.Files.Free_Bytes (Data);
                  Status := Truncated_Input;
                  return;
               elsif Pay_Len_64 > Max_VAG_Bytes then
                  PSX.IO.Files.Free_Bytes (Data);
                  Status := Out_Of_Range;
                  return;
               end if;
               declare
                  Pay_Len   : constant Natural := Natural (Pay_Len_64);
                  Max_Samp  : constant Natural :=
                    (Pay_Len / PSX.Audio.SPU.SPU_Block_Bytes + 1) * PSX.Audio.SPU.Samples_Per_Block;
                  Loop_Inf  : PSX.Audio.SPU.Loop_Info;
                  VAG_Title : constant String := Trim_VAG_Name (V_Info.Name);
                  PCM24     : PCM24_Array_Access := null;
                  Flsh24    : PCM24_Array_Access := null;
               begin
                  PSX.Audio.SPU.Scan_Stream_Loop (Data.all, V_Info.Data_Offset, Pay_Len, Loop_Inf);
                  PCM := new I16_Array (0 .. Max_Samp - 1);
                  PSX.Audio.SPU.Decode_Mono_Stream
                    (Data.all, V_Info.Data_Offset, Pay_Len, State, PCM.all, Got_S, Status);

                  if Status = Ok and then Opts.Audio_Enh.Bits_24 then
                     declare
                        Proc     : PSX.Audio.Enhance.Audio_Processor_State;
                        Dst_Rate : constant PSX.Audio.Sample_Rate_Hz :=
                          PSX.Audio.Enhance.Effective_Sample_Rate
                            (V_Info.Sample_Rate, Opts.Audio_Enh.Target_Rate);
                        Max_Main : constant Natural :=
                          PSX.Audio.Enhance.Max_Output_Samples
                            (Got_S, V_Info.Sample_Rate, Dst_Rate, 1);
                        Max_Flsh : constant Natural :=
                          PSX.Audio.Enhance.Max_Flush_Samples (V_Info.Sample_Rate, Dst_Rate, 1);
                        Main_C   : Natural := 0;
                        Flsh_C   : Natural := 0;
                     begin
                        Out_Rate := Dst_Rate;
                        PSX.Audio.Enhance.Init_Processor (Proc, V_Info.Sample_Rate, 1, Opts.Audio_Enh);
                        if Opts.Audio_Enh.Normalize then
                           declare
                              Meter : PSX.Audio.Enhance.LUFS_Meter_State;
                           begin
                              PSX.Audio.Enhance.Init_LUFS_Meter (Meter, V_Info.Sample_Rate, 1);
                              PSX.Audio.Enhance.Feed_LUFS_Chunk (Meter, PCM.all, Got_S);
                              PSX.Audio.Enhance.Set_Gain_Q14
                                (Proc, PSX.Audio.Enhance.Compute_Normalize_Gain_Q14 (Meter));
                           end;
                        end if;

                        PCM24 := new I32_Array (0 .. Natural'Max (1, Max_Main + Max_Flsh) - 1);
                        PSX.Audio.Enhance.Process_Chunk_24 (Proc, PCM.all, Got_S, PCM24.all, Main_C, Status);
                        if Status = Ok then
                           Flsh24 := new I32_Array (0 .. Natural'Max (1, Max_Flsh) - 1);
                           PSX.Audio.Enhance.Flush_Processor_24 (Proc, Flsh24.all, Flsh_C, Status);
                           if Status = Ok then
                              for I in 0 .. Flsh_C - 1 loop
                                 PCM24 (Main_C + I) := Flsh24 (I);
                              end loop;
                              Got_S := Main_C + Flsh_C;
                              if Opts.Audio_Enh.DC_Remove and then Got_S > 0 then
                                 PSX.Audio.Enhance.Apply_Fade_Out_24 (PCM24.all, Got_S, 1);
                              end if;
                           end if;
                           Free_PCM24 (Flsh24);
                        end if;

                        if Status = Ok then
                           PSX.IO.Files.Open_WAV
                             (WAV_W, Output_Path, Out_Rate, 1, Status, Bits_Per_Sample => 24);
                           if Status = Ok then
                              WAV_Opened := True;
                              if Loop_Inf.Has_Loop then
                                 declare
                                    LS : constant U32 := U32
                                      ((U64 (Loop_Inf.Loop_Start) * U64 (Out_Rate))
                                       / U64 (V_Info.Sample_Rate));
                                    LE : constant U32 := U32
                                      ((U64 (Loop_Inf.Loop_End) * U64 (Out_Rate))
                                       / U64 (V_Info.Sample_Rate));
                                 begin
                                    PSX.IO.Files.Set_WAV_Loop (WAV_W, LS, U32'Max (LS, LE));
                                 end;
                              end if;
                              if VAG_Title'Length > 0 then
                                 PSX.IO.Files.Set_WAV_Metadata (WAV_W, VAG_Title, "PSX-Audio-Video", "");
                              end if;
                              PSX.IO.Files.Write_WAV_Samples_24 (WAV_W, PCM24.all, Got_S, Status);
                              PSX.IO.Files.Close_WAV (WAV_W, C_St);
                              WAV_Opened := False;
                              if Status = Ok and then C_St /= Ok then
                                 Status := C_St;
                              end if;
                           end if;
                        end if;
                        Free_PCM24 (PCM24);
                     exception
                        when others =>
                           Free_PCM24 (Flsh24);
                           Free_PCM24 (PCM24);
                           raise;
                     end;
                  elsif Status = Ok then
                     if PSX.Audio.Enhance.Is_Enabled (Opts.Audio_Enh) then
                        Apply_Audio_Enhance_Buffer (PCM, Got_S, Out_Rate, 1, Opts.Audio_Enh, Status);
                     end if;
                     if Status = Ok then
                        PSX.IO.Files.Open_WAV (WAV_W, Output_Path, Out_Rate, 1, Status);
                        if Status = Ok then
                           WAV_Opened := True;
                           if Loop_Inf.Has_Loop then
                              declare
                                 LS : constant U32 := U32
                                   ((U64 (Loop_Inf.Loop_Start) * U64 (Out_Rate))
                                    / U64 (V_Info.Sample_Rate));
                                 LE : constant U32 := U32
                                   ((U64 (Loop_Inf.Loop_End) * U64 (Out_Rate))
                                    / U64 (V_Info.Sample_Rate));
                              begin
                                 PSX.IO.Files.Set_WAV_Loop (WAV_W, LS, U32'Max (LS, LE));
                              end;
                           end if;
                           if VAG_Title'Length > 0 then
                              PSX.IO.Files.Set_WAV_Metadata (WAV_W, VAG_Title, "PSX-Audio-Video", "");
                           end if;
                           PSX.IO.Files.Write_WAV_Samples (WAV_W, PCM.all, Got_S, Status);
                           PSX.IO.Files.Close_WAV (WAV_W, C_St);
                           WAV_Opened := False;
                           if Status = Ok and then C_St /= Ok then
                              Status := C_St;
                           end if;
                        end if;
                     end if;
                  end if;
               end;
               Free_PCM (PCM);
               PSX.IO.Files.Free_Bytes (Data);
               return;
            exception
               when E : others =>
                  if WAV_Opened then
                     PSX.IO.Files.Close_WAV (WAV_W, C_St);
                  end if;
                  Free_PCM (PCM);
                  PSX.IO.Files.Free_Bytes (Data);
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
                  return;
            end;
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
               RGB   : PSX.IO.Files.Byte_Array_Access := null;
               Out_W : Natural := 320;
               Out_H : Natural := 240;
            begin
               RGB := new Byte_Array (0 .. 320 * 240 * 3 - 1);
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
               PSX.IO.Files.Free_Bytes (Data);
               return;
            exception
               when E : others =>
                  PSX.IO.Files.Free_Bytes (RGB);
                  PSX.IO.Files.Free_Bytes (Data);
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
                  return;
            end;
         end if;
      end;

      PSX.IO.Files.Free_Bytes (Data);
      Status := Unsupported_Variant;
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Data);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Convert_Standalone;

   procedure Preview_Standalone_File
     (File_Path    : String;
      Palette_Idx  : Natural;
      Alpha        : PSX.Image.Alpha_Mode;
      Chroma       : PSX.Video.Chroma_Upsample_Mode;
      Video_Enh    : PSX.Video.Enhance.Video_Enhance_Options;
      Audio_Enh    : PSX.Audio.Enhance.Audio_Enhance_Options;
      Media_Kind   : out Standalone_Media_Kind;
      Width        : out Natural;
      Height       : out Natural;
      Palettes     : out Positive;
      RGBA_Out     : out PSX.IO.Files.Byte_Array_Access;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz;
      Channels     : out PSX.Audio.Channel_Count;
      PCM_Out      : out PCM_Array_Access;
      Sample_Count : out Natural;
      Status       : out Status_Code)
   is
      Data : PSX.IO.Files.Byte_Array_Access := null;
   begin
      Media_Kind   := Standalone_Unknown;
      Width        := 0;
      Height       := 0;
      Palettes     := 1;
      RGBA_Out     := null;
      Sample_Rate  := 44100;
      Channels     := 1;
      PCM_Out      := null;
      Sample_Count := 0;

      PSX.IO.Files.Read_Entire_File (File_Path, Data, Status);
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
            Width    := T_Info.Width;
            Height   := T_Info.Height;
            Palettes := PSX.Image.TIM.Palette_Count (T_Info);
            RGBA_Out := new Byte_Array (0 .. T_Info.Width * T_Info.Height * 4 - 1);
            PSX.Image.TIM.Decode_RGBA (Data.all, T_Info, Palette_Idx, Alpha, RGBA_Out.all, Status);
            PSX.IO.Files.Free_Bytes (Data);
            if Status = Ok then
               Media_Kind := Standalone_Image_TIM;
            else
               PSX.IO.Files.Free_Bytes (RGBA_Out);
            end if;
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
               Avail_64 : constant U64 :=
                 (if Data'Length >= V_Info.Data_Offset
                  then U64 (Data'Length - V_Info.Data_Offset) else 0);
               Pay_Len  : constant Natural :=
                 Natural (U64'Min (U64 (16 * 1024 * 1024), U64'Min (U64 (V_Info.Data_Size), Avail_64)));
               SPU_St   : PSX.Audio.ADPCM_Channel_State := (0, 0);
               Max_S    : Natural;
               Got_S    : Natural := 0;
            begin
               if Pay_Len < PSX.Audio.SPU.SPU_Block_Bytes then
                  PSX.IO.Files.Free_Bytes (Data);
                  Status := Truncated_Input;
                  return;
               end if;
               Max_S   := (Pay_Len / PSX.Audio.SPU.SPU_Block_Bytes + 1)
                          * PSX.Audio.SPU.Samples_Per_Block;
               PCM_Out := new I16_Array (0 .. Max_S - 1);
               PSX.Audio.SPU.Decode_Mono_Stream
                 (Data.all, V_Info.Data_Offset, Pay_Len, SPU_St, PCM_Out.all, Got_S, Status);
               PSX.IO.Files.Free_Bytes (Data);
               if Status = Ok and then Got_S > 0 then
                  Sample_Rate  := V_Info.Sample_Rate;
                  Channels     := 1;
                  Sample_Count := Got_S;
                  Media_Kind   := Standalone_Audio_VAG;
                  if PSX.Audio.Enhance.Is_Enabled (Audio_Enh) then
                     Apply_Audio_Enhance_Buffer
                       (PCM_Out, Sample_Count, Sample_Rate, Channels, Audio_Enh, Status);
                  end if;
               else
                  Free_PCM (PCM_Out);
               end if;
               return;
            end;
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
               RGB   : PSX.IO.Files.Byte_Array_Access := null;
               Out_W : Natural := 320;
               Out_H : Natural := 240;
            begin
               RGB := new Byte_Array (0 .. 320 * 240 * 3 - 1);
               PSX.Video.BS.Decode_Frame_RGB24
                 (Data.all, 0, Data'Length, 320, 240,
                  PSX.Video.Variants.Variant_Quant_Matrix (PSX.Video.Variants.Variant_Standard_STR),
                  Chroma, RGB.all, Status);
               PSX.IO.Files.Free_Bytes (Data);
               if Status = Ok and then PSX.Video.Enhance.Is_Spatial_Enabled (Video_Enh) then
                  Apply_Video_Enhance_Buffer (RGB, Out_W, Out_H, Video_Enh);
               end if;
               if Status = Ok and then RGB /= null then
                  Width    := Out_W;
                  Height   := Out_H;
                  RGBA_Out := new Byte_Array (0 .. Out_W * Out_H * 4 - 1);
                  for I in 0 .. Out_W * Out_H - 1 loop
                     RGBA_Out (I * 4)     := RGB (I * 3);
                     RGBA_Out (I * 4 + 1) := RGB (I * 3 + 1);
                     RGBA_Out (I * 4 + 2) := RGB (I * 3 + 2);
                     RGBA_Out (I * 4 + 3) := 255;
                  end loop;
                  Media_Kind := Standalone_Image_BS;
               end if;
               PSX.IO.Files.Free_Bytes (RGB);
               return;
            exception
               when E : others =>
                  PSX.IO.Files.Free_Bytes (RGB);
                  PSX.IO.Files.Free_Bytes (RGBA_Out);
                  Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
                  return;
            end;
         end if;
      end;

      PSX.IO.Files.Free_Bytes (Data);
      Status := Unsupported_Variant;
   exception
      when E : others =>
         PSX.IO.Files.Free_Bytes (Data);
         PSX.IO.Files.Free_Bytes (RGBA_Out);
         Free_PCM (PCM_Out);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "PSX.App.Controller");
   end Preview_Standalone_File;

end PSX.App.Controller;
