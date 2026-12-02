with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings; use Interfaces.C.Strings;
with System;
with Ada.Unchecked_Conversion;
with Ada.Strings; use Ada.Strings;
with Ada.Strings.Fixed; use Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Directories;
with PSX.Audio;
with PSX.Audio.Enhance;
with PSX.Image;
with PSX.Video;
with PSX.Video.Enhance;
with PSX.Video.Variants;
with PSX.Index;
with PSX.IO.Files;
with PSX.IO.Index_File;
with PSX.Concurrency;
with PSX.App.Catalog_Filter;
with PSX.App.Controller;
with PSX.GUI.Audio;
with PSX.GUI.GIF;
with Win32_Bindings; use Win32_Bindings;

package body PSX.GUI.Window is

   use type System.Address;
   use type PSX.Index.Item_Kind;
   use type PSX.App.Catalog_Filter.File_Type_Filter;
   use type PSX.IO.Files.Byte_Array_Access;
   use type PSX.App.Controller.PCM_Array_Access;

   function Chars_To_Addr  is new Ada.Unchecked_Conversion (chars_ptr, System.Address);
   function Int_To_HMENU   is new Ada.Unchecked_Conversion (Unsigned_64, HMENU);
   function Addr_To_LPARAM is new Ada.Unchecked_Conversion (System.Address, LPARAM);
   function Addr_To_WPARAM is new Ada.Unchecked_Conversion (System.Address, WPARAM);

   procedure Discard (X : BOOL) is
      pragma Unreferenced (X);
   begin
      null;
   end Discard;

   procedure Discard (X : LRESULT) is
      pragma Unreferenced (X);
   begin
      null;
   end Discard;

   procedure Discard (X : int) is
      pragma Unreferenced (X);
   begin
      null;
   end Discard;

   procedure Discard (X : Unsigned_64) is
      pragma Unreferenced (X);
   begin
      null;
   end Discard;

   --  Control IDs
   ID_BTN_OPEN_DISC   : constant := 101;
   ID_BTN_LOAD_IDX    : constant := 102;
   ID_BTN_SAVE_IDX    : constant := 103;
   ID_BTN_EXTRACT_ONE : constant := 104;
   ID_BTN_EXTRACT_ALL : constant := 105;
   ID_BTN_CANCEL      : constant := 106;
   ID_LIST_ITEMS      : constant := 201;
   ID_CMB_FILTER      : constant := 202;
   ID_EDT_SEARCH      : constant := 203;
   ID_BTN_CLEAR_SRCH  : constant := 204;
   ID_LBL_FILTER      : constant := 205;
   ID_LBL_SEARCH      : constant := 206;
   ID_LBL_COUNT       : constant := 207;
   ID_EDT_EXCLUDE     : constant := 208;
   ID_BTN_CLEAR_EXCL  : constant := 209;
   ID_LBL_EXCLUDE     : constant := 210;
   ID_BTN_PREV        : constant := 301;
   ID_BTN_NEXT        : constant := 302;
   ID_BTN_PLAY_AUD    : constant := 303;
   ID_BTN_STOP_AUD    : constant := 304;
   ID_CHK_DEBLOCK     : constant := 311;
   ID_CHK_DERING      : constant := 312;
   ID_CHK_SHARPEN     : constant := 313;
   ID_LBL_SCALE       : constant := 314;
   ID_CMB_SCALE       : constant := 315;
   ID_CHK_DC_REMOVE   : constant := 316;
   ID_LBL_AUD_RATE    : constant := 317;
   ID_CMB_AUD_RATE    : constant := 318;
   ID_INFO_LABEL      : constant := 401;
   ID_STATUS_LABEL    : constant := 402;
   ID_PROGRESS_BAR    : constant := 403;

   --  Custom WM_APP notifications posted from background Ada worker task -> UI thread
   WM_APP_SCAN_DONE     : constant UINT := WM_APP + 1;
   WM_APP_PREVIEW_READY : constant UINT := WM_APP + 2;
   WM_APP_EXTRACT_DONE  : constant UINT := WM_APP + 3;
   TIMER_PROGRESS_ID    : constant Unsigned_64 := 1;
   TIMER_GIF_ID         : constant Unsigned_64 := 2;

   Extracting_Active    : Boolean := False;
   Last_Gif_Delay_Ms    : Unsigned_32 := 100;

   --  UI Handles
   Main_Wnd      : HWND := Null_Handle;
   Btn_Open      : HWND := Null_Handle;
   Btn_Load_Idx  : HWND := Null_Handle;
   Btn_Save_Idx  : HWND := Null_Handle;
   Btn_Ext_One   : HWND := Null_Handle;
   Btn_Ext_All   : HWND := Null_Handle;
   Btn_Cancel    : HWND := Null_Handle;
   List_Items     : HWND := Null_Handle;
   Lbl_Filter     : HWND := Null_Handle;
   Cmb_Filter     : HWND := Null_Handle;
   Lbl_Search      : HWND := Null_Handle;
   Edt_Search      : HWND := Null_Handle;
   Btn_Clr_Search  : HWND := Null_Handle;
   Lbl_Exclude     : HWND := Null_Handle;
   Edt_Exclude     : HWND := Null_Handle;
   Btn_Clr_Exclude : HWND := Null_Handle;
   Lbl_Count       : HWND := Null_Handle;
   Btn_Prev       : HWND := Null_Handle;
   Btn_Next       : HWND := Null_Handle;
   Btn_Play_Aud   : HWND := Null_Handle;
   Btn_Stop_Aud   : HWND := Null_Handle;
   Chk_Deblock    : HWND := Null_Handle;
   Chk_Dering     : HWND := Null_Handle;
   Chk_Sharpen    : HWND := Null_Handle;
   Lbl_Scale      : HWND := Null_Handle;
   Cmb_Scale      : HWND := Null_Handle;
   Chk_DC_Remove  : HWND := Null_Handle;
   Lbl_Aud_Rate   : HWND := Null_Handle;
   Cmb_Aud_Rate   : HWND := Null_Handle;
   Lbl_Info       : HWND := Null_Handle;
   Lbl_Status    : HWND := Null_Handle;
   Prog_Bar      : HWND := Null_Handle;

   --  Shared state accessed safely across UI thread & background worker task
   Cancel_Flag   : aliased PSX.Concurrency.Cancel_Token;
   Progress_Mon  : aliased PSX.Concurrency.Progress_Monitor;

   Current_Catalog        : PSX.IO.Index_File.Disc_Catalog;
   Visible_Items          : PSX.App.Catalog_Filter.Index_Vectors.Vector;
   Current_Filter         : PSX.App.Catalog_Filter.File_Type_Filter :=
     PSX.App.Catalog_Filter.Filter_All;
   Search_Query           : Unbounded_String := Null_Unbounded_String;
   Exclude_Query          : Unbounded_String := Null_Unbounded_String;
   Suppress_Filter_Change : Boolean := False;
   Selected_Index         : Integer := -1; -- Catalog index (into Current_Catalog.Items)
   Preview_Frame          : Natural := 0;
   Preview_Palette        : Natural := 0;

   --  Protected preview bitmap & audio buffer shared between worker and UI paint
   protected Preview_Store is
      procedure Set_BGRA_Image
        (W, H     : Natural;
         Palettes : Positive;
         BGRA     : PSX.IO.Files.Byte_Array_Access);
      procedure Clear_Image;
      procedure Set_Audio
        (Rate  : PSX.Audio.Sample_Rate_Hz;
         Ch    : PSX.Audio.Channel_Count;
         PCM   : PSX.App.Controller.PCM_Array_Access;
         Count : Natural);
      procedure Clear_Audio;
      procedure Paint_Preview (DC : HDC; R : RECT);
      procedure Trigger_Audio_Play;
      function Get_Palette_Count return Positive;
      procedure Free_All;
   private
      Img_W    : Natural := 0;
      Img_H    : Natural := 0;
      Pal_Cnt  : Positive := 1;
      Img_BGRA : PSX.IO.Files.Byte_Array_Access := null;

      Aud_Rate : PSX.Audio.Sample_Rate_Hz := 37800;
      Aud_Ch   : PSX.Audio.Channel_Count  := 2;
      Aud_PCM  : PSX.App.Controller.PCM_Array_Access := null;
      Aud_Cnt  : Natural := 0;
   end Preview_Store;

   protected body Preview_Store is
      procedure Set_BGRA_Image
        (W, H     : Natural;
         Palettes : Positive;
         BGRA     : PSX.IO.Files.Byte_Array_Access)
      is
      begin
         PSX.IO.Files.Free_Bytes (Img_BGRA);
         Img_W    := W;
         Img_H    := H;
         Pal_Cnt  := Palettes;
         Img_BGRA := BGRA;
      end Set_BGRA_Image;

      procedure Clear_Image is
      begin
         PSX.IO.Files.Free_Bytes (Img_BGRA);
         Img_W   := 0;
         Img_H   := 0;
         Pal_Cnt := 1;
      end Clear_Image;

      procedure Set_Audio
        (Rate  : PSX.Audio.Sample_Rate_Hz;
         Ch    : PSX.Audio.Channel_Count;
         PCM   : PSX.App.Controller.PCM_Array_Access;
         Count : Natural)
      is
      begin
         PSX.App.Controller.Free_PCM (Aud_PCM);
         Aud_Rate := Rate;
         Aud_Ch   := Ch;
         Aud_PCM  := PCM;
         Aud_Cnt  := Count;
      end Set_Audio;

      procedure Clear_Audio is
      begin
         PSX.App.Controller.Free_PCM (Aud_PCM);
         Aud_Cnt := 0;
      end Clear_Audio;

      procedure Paint_Preview (DC : HDC; R : RECT) is
         Bg_Br : constant HBRUSH := GetSysColorBrush (COLOR_BTNFACE);
         Area  : aliased RECT := R;
      begin
         Discard (FillRect (DC, Area'Access, Bg_Br));

         if Img_BGRA /= null and then Img_W > 0 and then Img_H > 0 then
            declare
               Avail_W : constant int := int'Max (1, int (R.Right - R.Left) - 8);
               Avail_H : constant int := int'Max (1, int (R.Bottom - R.Top) - 8);
               Scale_W : int := Avail_W;
               Scale_H : int := (Avail_W * int (Img_H)) / int (Img_W);
               Dst_X, Dst_Y : int;
               BI : aliased BITMAPINFOHEADER :=
                 (biSize          => 40,
                  biWidth         => WIN_LONG (Img_W),
                  biHeight        => -WIN_LONG (Img_H), -- negative = top-down DIB
                  biPlanes        => 1,
                  biBitCount      => 32,
                  biCompression   => BI_RGB,
                  biSizeImage     => DWORD (Img_W * Img_H * 4),
                  biXPelsPerMeter => 0,
                  biYPelsPerMeter => 0,
                  biClrUsed       => 0,
                  biClrImportant  => 0);
            begin
               if Scale_H > Avail_H then
                  Scale_H := Avail_H;
                  Scale_W := (Avail_H * int (Img_W)) / int (Img_H);
               end if;
               Dst_X := int (R.Left) + (int (R.Right - R.Left) - Scale_W) / 2;
               Dst_Y := int (R.Top) + (int (R.Bottom - R.Top) - Scale_H) / 2;

               Discard (SetStretchBltMode (DC, HALFTONE));
               Discard (StretchDIBits
                 (DC    => DC,
                  XDest => Dst_X,
                  YDest => Dst_Y,
                  DestW => Scale_W,
                  DestH => Scale_H,
                  XSrc  => 0,
                  YSrc  => 0,
                  SrcW  => int (Img_W),
                  SrcH  => int (Img_H),
                  Bits  => Img_BGRA (0)'Address,
                  BI    => BI'Access,
                  Usage => DIB_RGB_COLORS,
                  ROP   => SRCCOPY));
            end;
         else
            declare
               Msg : constant String :=
                 (if Aud_Cnt > 0 then "Audio loaded (" & Trim (Natural'Image (Aud_Rate), Both)
                    & " Hz, " & Trim (Natural'Image (Aud_Ch), Both)
                    & " ch) - Click 'Play Audio'"
                  else "Open a PlayStation 1 disc image (.BIN/.CUE/.ISO/.MDF) and select an item.");
               CS  : chars_ptr := New_String (Msg);
            begin
               Discard (SetBkMode (DC, TRANSPARENT));
               Discard (TextOutA (DC, int (R.Left) + 16, int (R.Top) + 24, CS, int (Msg'Length)));
               Free (CS);
            end;
         end if;
      end Paint_Preview;

      procedure Trigger_Audio_Play is
      begin
         if Aud_PCM /= null and then Aud_Cnt > 0 then
            PSX.GUI.Audio.Play_PCM_Async (Aud_Rate, Aud_Ch, Aud_PCM.all, Aud_Cnt);
         end if;
      end Trigger_Audio_Play;

      function Get_Palette_Count return Positive is (Pal_Cnt);

      procedure Free_All is
      begin
         Clear_Image;
         Clear_Audio;
      end Free_All;
   end Preview_Store;

   --  Background worker task queue (keeps Win32 message loop 100% responsive!)
   type Worker_Command_Kind is
     (Cmd_None,
      Cmd_Scan_Disc,
      Cmd_Preview_Item,
      Cmd_Extract_One,
      Cmd_Extract_Selected,
      Cmd_Extract_All,
      Cmd_Quit);

   type Worker_Request is record
      Kind        : Worker_Command_Kind := Cmd_None;
      Disc_Path   : Unbounded_String := Null_Unbounded_String;
      Out_Dir     : Unbounded_String := Null_Unbounded_String;
      Item        : PSX.Index.Disc_Item;
      Items       : PSX.IO.Index_File.Item_Vectors.Vector; -- Cmd_Extract_Selected
      Frame_Idx   : Natural := 0;
      Palette_Idx : Natural := 0;
      Opts        : PSX.App.Controller.Export_Options;
   end record;

   protected Worker_Mailbox is
      procedure Submit (Req : Worker_Request; Accepted : out Boolean);
      procedure Request_Quit;
      function Is_Busy return Boolean;
      procedure Set_Result (St : Status_Code; Msg : String);
      procedure Get_Result (St : out Status_Code; Msg : out Unbounded_String);
      entry Wait_Request (Req : out Worker_Request);
      procedure Mark_Idle;
   private
      Has_Req   : Boolean := False;
      Busy_Flag : Boolean := False;
      Quit_Flag : Boolean := False;
      Pending   : Worker_Request;
      Last_St   : Status_Code := Ok;
      Last_Msg  : Unbounded_String := Null_Unbounded_String;
   end Worker_Mailbox;

   Worker_Scan_Catalog : PSX.IO.Index_File.Disc_Catalog;

   protected body Worker_Mailbox is
      procedure Submit (Req : Worker_Request; Accepted : out Boolean) is
      begin
         if Busy_Flag or else Has_Req or else Quit_Flag then
            Accepted := False;
            return;
         end if;
         Pending  := Req;
         Has_Req  := True;
         Accepted := True;
      end Submit;

      procedure Request_Quit is
      begin
         Quit_Flag := True;
         Has_Req   := False;
      end Request_Quit;

      function Is_Busy return Boolean is (Busy_Flag or else Has_Req);

      procedure Set_Result (St : Status_Code; Msg : String) is
      begin
         Last_St  := St;
         Last_Msg := To_Unbounded_String (Msg);
      end Set_Result;

      procedure Get_Result (St : out Status_Code; Msg : out Unbounded_String) is
      begin
         St  := Last_St;
         Msg := Last_Msg;
      end Get_Result;

      entry Wait_Request (Req : out Worker_Request)
        when Has_Req or else Quit_Flag
      is
      begin
         if Quit_Flag then
            Req := (Kind => Cmd_Quit, others => <>);
            return;
         end if;
         Req       := Pending;
         Has_Req   := False;
         Busy_Flag := True;
      end Wait_Request;

      procedure Mark_Idle is
      begin
         Busy_Flag := False;
      end Mark_Idle;
   end Worker_Mailbox;

   function RGBA_To_BGRA (RGBA : Byte_Array; W, H : Natural) return PSX.IO.Files.Byte_Array_Access is
      Out_Buf : constant PSX.IO.Files.Byte_Array_Access :=
        new Byte_Array (0 .. W * H * 4 - 1);
   begin
      for I in 0 .. W * H - 1 loop
         declare
            P : constant Natural := I * 4;
         begin
            Out_Buf (P)     := RGBA (P + 2); -- B
            Out_Buf (P + 1) := RGBA (P + 1); -- G
            Out_Buf (P + 2) := RGBA (P);     -- R
            Out_Buf (P + 3) := RGBA (P + 3); -- A
         end;
      end loop;
      return Out_Buf;
   end RGBA_To_BGRA;

   function RGB_To_BGRA (RGB : Byte_Array; W, H : Natural) return PSX.IO.Files.Byte_Array_Access is
      Out_Buf : constant PSX.IO.Files.Byte_Array_Access :=
        new Byte_Array (0 .. W * H * 4 - 1);
   begin
      for I in 0 .. W * H - 1 loop
         declare
            S : constant Natural := I * 3;
            D : constant Natural := I * 4;
         begin
            Out_Buf (D)     := RGB (S + 2);
            Out_Buf (D + 1) := RGB (S + 1);
            Out_Buf (D + 2) := RGB (S);
            Out_Buf (D + 3) := 255;
         end;
      end loop;
      return Out_Buf;
   end RGB_To_BGRA;

   --  Dedicated background Ada task executing disc scans, parallel extractions & previews
   task Background_Worker;
   task body Background_Worker is
      Req  : Worker_Request;
      St   : Status_Code;
      Opts : PSX.App.Controller.Export_Options;
   begin
      loop
         Worker_Mailbox.Wait_Request (Req);
         exit when Req.Kind = Cmd_Quit;

         Cancel_Flag.Reset;
         begin
            case Req.Kind is
            when Cmd_Scan_Disc =>
               PSX.App.Controller.Scan_Disc
                 (Disc_Path => To_String (Req.Disc_Path),
                  Catalog   => Worker_Scan_Catalog,
                  Cancel    => Cancel_Flag'Access,
                  Progress  => Progress_Mon'Access,
                  Status    => St);
               if St = Ok then
                  Worker_Mailbox.Set_Result
                    (Ok, "Scan complete ("
                     & Trim (Natural'Image (Natural (Worker_Scan_Catalog.Items.Length)), Both)
                     & " items found, "
                     & Trim (Positive'Image (PSX.Concurrency.Default_Worker_Count), Both)
                     & " CPU workers ready).");
               else
                  Worker_Mailbox.Set_Result (St, "Scan ended: " & Status_Code'Image (St));
               end if;
               Worker_Mailbox.Mark_Idle;
               if Main_Wnd /= Null_Handle then
                  Discard (PostMessageA (Main_Wnd, WM_APP_SCAN_DONE, 0, 0));
               end if;

            when Cmd_Preview_Item =>
               Preview_Store.Clear_Image;
               Preview_Store.Clear_Audio;
               case Req.Item.Kind is
                  when PSX.Index.Kind_Image_TIM =>
                     declare
                        W, H : Natural;
                        Pals : Positive;
                        RGBA : PSX.IO.Files.Byte_Array_Access := null;
                     begin
                        PSX.App.Controller.Preview_TIM_From_Disc
                          (To_String (Req.Disc_Path), Req.Item, Req.Palette_Idx,
                           PSX.Image.Alpha_Opaque, W, H, Pals, RGBA, St);
                        if St = Ok and then RGBA /= null and then W > 0 and then H > 0 then
                           Preview_Store.Set_BGRA_Image (W, H, Pals, RGBA_To_BGRA (RGBA.all, W, H));
                           Worker_Mailbox.Set_Result
                             (Ok, "TIM Preview " & Trim (Natural'Image (W), Both) & "x"
                              & Trim (Natural'Image (H), Both)
                              & " (Palette " & Trim (Natural'Image (Req.Palette_Idx + 1), Both)
                              & "/" & Trim (Positive'Image (Pals), Both) & ")");
                        else
                           Worker_Mailbox.Set_Result (St, "TIM decode error: " & Status_Code'Image (St));
                        end if;
                        PSX.IO.Files.Free_Bytes (RGBA);
                     end;

                  when PSX.Index.Kind_Video_STR =>
                     declare
                        W, H : Natural;
                        RGB  : PSX.IO.Files.Byte_Array_Access := null;
                     begin
                        PSX.App.Controller.Preview_Video_Frame_From_Disc
                          (To_String (Req.Disc_Path), Req.Item, Req.Frame_Idx,
                           Req.Opts.Chroma, W, H, RGB, St, Req.Opts.Video_Enh);
                        if St = Ok and then RGB /= null and then W > 0 and then H > 0 then
                           Preview_Store.Set_BGRA_Image (W, H, 1, RGB_To_BGRA (RGB.all, W, H));
                           Worker_Mailbox.Set_Result
                             (Ok, "Video " & PSX.Video.Variants.Variant_Short_Name (Req.Item.Variant)
                              & " Frame " & Trim (Natural'Image (Req.Frame_Idx + 1), Both)
                              & "/" & Trim (Natural'Image (Natural'Max (1, Req.Item.Frame_Count)), Both)
                              & " (" & Trim (Natural'Image (W), Both) & "x"
                              & Trim (Natural'Image (H), Both) & ")");
                        else
                           Worker_Mailbox.Set_Result (St, "Video frame decode: " & Status_Code'Image (St));
                        end if;
                        PSX.IO.Files.Free_Bytes (RGB);
                     end;

                  when PSX.Index.Kind_Audio_XA | PSX.Index.Kind_Audio_CDDA =>
                     declare
                        Rate : PSX.Audio.Sample_Rate_Hz;
                        Ch   : PSX.Audio.Channel_Count;
                        PCM  : PSX.App.Controller.PCM_Array_Access := null;
                        Cnt  : Natural;
                     begin
                        PSX.App.Controller.Preview_Audio_From_Disc
                          (To_String (Req.Disc_Path), Req.Item, Rate, Ch, PCM, Cnt, St,
                           Req.Opts.Audio_Enh);
                        if St = Ok and then PCM /= null and then Cnt > 0 then
                           Preview_Store.Set_Audio (Rate, Ch, PCM, Cnt);
                           Worker_Mailbox.Set_Result
                             (Ok, (if Req.Item.Kind = PSX.Index.Kind_Audio_CDDA
                                   then "CD-DA Audio ready (" else "XA Audio ready (")
                              & Trim (Natural'Image (Rate), Both) & " Hz, "
                              & Trim (Natural'Image (Ch), Both) & "ch) - Click 'Play Audio'");
                        else
                           Worker_Mailbox.Set_Result (St, "Audio preview error: " & Status_Code'Image (St));
                        end if;
                     end;

                  when others =>
                     Worker_Mailbox.Set_Result (Ok, "ISO-9660 file container selected.");
               end case;
               Worker_Mailbox.Mark_Idle;
               if Main_Wnd /= Null_Handle then
                  Discard (PostMessageA (Main_Wnd, WM_APP_PREVIEW_READY, 0, 0));
               end if;

            when Cmd_Extract_One =>
               Opts := Req.Opts;
               Opts.Palette_Idx := Req.Palette_Idx;
               PSX.App.Controller.Extract_Item
                 (Disc_Path => To_String (Req.Disc_Path),
                  Item      => Req.Item,
                  Out_Dir   => To_String (Req.Out_Dir),
                  Opts      => Opts,
                  Cancel    => Cancel_Flag'Access,
                  Progress  => Progress_Mon'Access,
                  Status    => St);
               Worker_Mailbox.Set_Result
                 (St, (if St = Ok then "Extracted item to " & To_String (Req.Out_Dir)
                       else "Extract ended: " & Status_Code'Image (St)));
               Worker_Mailbox.Mark_Idle;
               if Main_Wnd /= Null_Handle then
                  Discard (PostMessageA (Main_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_Extract_Selected =>
               --  Multi-selection: media items (TIM/XA/CDDA/STR) go through the
               --  parallel batch extractor; anything else is extracted one by one.
               declare
                  Media_Cat    : PSX.IO.Index_File.Disc_Catalog;
                  Ok_C, Fail_C : Natural := 0;
                  M_Ok, M_Fail : Natural := 0;
                  Sub_St       : Status_Code := Ok;
                  Total        : constant Natural := Natural (Req.Items.Length);

                  function Is_Batch_Media (It : PSX.Index.Disc_Item) return Boolean is
                    (It.Kind in PSX.Index.Kind_Image_TIM | PSX.Index.Kind_Audio_XA
                              | PSX.Index.Kind_Audio_CDDA | PSX.Index.Kind_Video_STR);
               begin
                  St := Ok;
                  Opts := Req.Opts;
                  Opts.Palette_Idx := 0;
                  Media_Cat.Disc_Path := Req.Disc_Path;
                  for It of Req.Items loop
                     if Is_Batch_Media (It) then
                        Media_Cat.Items.Append (It);
                     end if;
                  end loop;

                  if not Media_Cat.Items.Is_Empty then
                     PSX.App.Controller.Extract_All_Media
                       (Disc_Path => To_String (Req.Disc_Path),
                        Catalog   => Media_Cat,
                        Out_Dir   => To_String (Req.Out_Dir),
                        Opts      => Opts,
                        Cancel    => Cancel_Flag'Access,
                        Progress  => Progress_Mon'Access,
                        Succeeded => M_Ok,
                        Failed    => M_Fail,
                        Status    => Sub_St);
                     Ok_C   := M_Ok;
                     Fail_C := M_Fail;
                     St     := Sub_St;
                  end if;

                  for It of Req.Items loop
                     exit when Cancel_Flag.Is_Cancelled;
                     if not Is_Batch_Media (It) then
                        PSX.App.Controller.Extract_Item
                          (Disc_Path => To_String (Req.Disc_Path),
                           Item      => It,
                           Out_Dir   => To_String (Req.Out_Dir),
                           Opts      => Opts,
                           Cancel    => Cancel_Flag'Access,
                           Progress  => Progress_Mon'Access,
                           Status    => Sub_St);
                        if Sub_St = Ok then
                           Ok_C := Ok_C + 1;
                        else
                           Fail_C := Fail_C + 1;
                           if St = Ok then
                              St := Sub_St;
                           end if;
                        end if;
                     end if;
                  end loop;

                  if Cancel_Flag.Is_Cancelled and then St = Ok then
                     St := Cancelled;
                  end if;

                  Worker_Mailbox.Set_Result
                    (St, "Extracted " & Trim (Natural'Image (Ok_C), Both) & " of "
                     & Trim (Natural'Image (Total), Both) & " selected items ("
                     & Trim (Natural'Image (Fail_C), Both) & " failed) to "
                     & To_String (Req.Out_Dir)
                     & (if St = Cancelled then " - cancelled" else ""));
               end;
               Worker_Mailbox.Mark_Idle;
               if Main_Wnd /= Null_Handle then
                  Discard (PostMessageA (Main_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_Extract_All =>
               declare
                  Ok_C, Fail_C : Natural := 0;
               begin
                  Opts := Req.Opts;
                  PSX.App.Controller.Extract_All_Media
                    (Disc_Path => To_String (Req.Disc_Path),
                     Catalog   => Current_Catalog,
                     Out_Dir   => To_String (Req.Out_Dir),
                     Opts      => Opts,
                     Cancel    => Cancel_Flag'Access,
                     Progress  => Progress_Mon'Access,
                     Succeeded => Ok_C,
                     Failed    => Fail_C,
                     Status    => St);
                  Worker_Mailbox.Set_Result
                    (St, "Parallel batch extract complete: "
                     & Trim (Natural'Image (Ok_C), Both) & " succeeded, "
                     & Trim (Natural'Image (Fail_C), Both) & " failed ("
                     & To_String (Req.Out_Dir) & ")");
               end;
               Worker_Mailbox.Mark_Idle;
               if Main_Wnd /= Null_Handle then
                  Discard (PostMessageA (Main_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_None | Cmd_Quit =>
               Worker_Mailbox.Mark_Idle;
            end case;
         exception
            when others =>
               Worker_Mailbox.Set_Result (IO_Error, "Operation failed unexpectedly.");
               Worker_Mailbox.Mark_Idle;
               if Main_Wnd /= Null_Handle then
                  Discard (PostMessageA (Main_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;
         end;
      end loop;
   end Background_Worker;

   procedure Set_Text (W : HWND; S : String) is
      CS : chars_ptr := New_String (S);
   begin
      Discard (SetWindowTextA (W, CS));
      Free (CS);
   end Set_Text;

   function Get_Window_Text (W : HWND) return String is
      Len : constant int := GetWindowTextLengthA (W);
   begin
      if Len <= 0 then
         return "";
      end if;
      declare
         Buf : aliased char_array (0 .. size_t (Len)) := (others => nul);
         Got : constant int := GetWindowTextA (W, Buf (0)'Address, Len + 1);
      begin
         if Got <= 0 then
            return "";
         end if;
         return To_Ada (Buf);
      end;
   end Get_Window_Text;

   function Is_Checked (W : HWND) return Boolean is
     (W /= Null_Handle and then SendMessageA (W, BM_GETCHECK, 0, 0) = BST_CHECKED);

   function Current_Export_Options return PSX.App.Controller.Export_Options is
      Opts : PSX.App.Controller.Export_Options;
   begin
      Opts.Video_Enh.Deblock := Is_Checked (Chk_Deblock);
      Opts.Video_Enh.Dering  := Is_Checked (Chk_Dering);
      Opts.Video_Enh.Sharpen := Is_Checked (Chk_Sharpen);

      if Cmb_Scale /= Null_Handle then
         case Integer (SendMessageA (Cmb_Scale, CB_GETCURSEL, 0, 0)) is
            when 1      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_2x;
            when 2      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_3x;
            when 3      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_4x;
            when others => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_1x;
         end case;
      end if;

      Opts.Audio_Enh.DC_Remove := Is_Checked (Chk_DC_Remove);
      if Cmb_Aud_Rate /= Null_Handle then
         case Integer (SendMessageA (Cmb_Aud_Rate, CB_GETCURSEL, 0, 0)) is
            when 1      => Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_44100;
            when 2      => Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_48000;
            when others => Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_Native;
         end case;
      end if;
      return Opts;
   end Current_Export_Options;

   procedure Set_UI_Busy (Busy : Boolean) is
      En_Work : constant BOOL := (if Busy then 0 else 1);
      En_Canc : constant BOOL := (if Busy then 1 else 0);
   begin
      Discard (EnableWindow (Btn_Open, En_Work));
      Discard (EnableWindow (Btn_Load_Idx, En_Work));
      Discard (EnableWindow (Btn_Save_Idx, En_Work));
      Discard (EnableWindow (Btn_Ext_One, En_Work));
      Discard (EnableWindow (Btn_Ext_All, En_Work));
      Discard (EnableWindow (Btn_Cancel, En_Canc));
      Discard (EnableWindow (Chk_Deblock, En_Work));
      Discard (EnableWindow (Chk_Dering, En_Work));
      Discard (EnableWindow (Chk_Sharpen, En_Work));
      Discard (EnableWindow (Cmb_Scale, En_Work));
      Discard (EnableWindow (Chk_DC_Remove, En_Work));
      Discard (EnableWindow (Cmb_Aud_Rate, En_Work));
   end Set_UI_Busy;

   --  Multi-selection support (LBS_EXTENDEDSEL: Shift+Click range, Ctrl+Click toggle)
   type Index_Array is array (Natural range <>) of int;

   function Selected_Indices return Index_Array is
      Count : constant LRESULT := SendMessageA (List_Items, LB_GETSELCOUNT, 0, 0);
   begin
      if Count <= 0 then
         return (1 .. 0 => 0);
      end if;
      declare
         Buf : Index_Array (0 .. Natural (Count) - 1) := (others => 0);
         Got : constant LRESULT :=
           SendMessageA (List_Items, LB_GETSELITEMS, WPARAM (Count),
                         Addr_To_LPARAM (Buf (0)'Address));
      begin
         if Got <= 0 then
            return (1 .. 0 => 0);
         end if;
         return Buf (0 .. Natural'Min (Buf'Last, Natural (Got) - 1));
      end;
   end Selected_Indices;

   function Selected_Count return Natural is
      Count : constant LRESULT := SendMessageA (List_Items, LB_GETSELCOUNT, 0, 0);
   begin
      return (if Count > 0 then Natural (Count) else 0);
   end Selected_Count;

   procedure Update_Selection_UI is
      N : constant Natural := Selected_Count;
   begin
      Set_Text (Btn_Ext_One,
                (if N > 1 then "Extract Selected (" & Trim (Natural'Image (N), Both) & ")"
                 else "Extract Selected"));
   end Update_Selection_UI;

   procedure Update_Info_Label (It : PSX.Index.Disc_Item; Sel_N : Natural) is
      Sel_Suffix : constant String :=
        (if Sel_N > 1 then " | " & Trim (Natural'Image (Sel_N), Both) & " selected" else "");
   begin
      Set_Text
        (Lbl_Info,
         "ID #" & Trim (Natural'Image (It.ID), Both) & " | "
         & PSX.Index.Item_Kind'Image (It.Kind) & " | Sectors "
         & Trim (Sector_Index'Image (It.Start_Sector), Both) & ".."
         & Trim (Sector_Index'Image (It.End_Sector), Both) & Sel_Suffix);
   end Update_Info_Label;

   procedure Populate_List is
      Total : constant Natural := Natural (Current_Catalog.Items.Length);
      Shown : Natural;
   begin
      PSX.App.Catalog_Filter.Filter_Catalog
        (Catalog       => Current_Catalog,
         Type_Filter   => Current_Filter,
         Search_Query  => To_String (Search_Query),
         Visible       => Visible_Items,
         Exclude_Query => To_String (Exclude_Query));
      Shown := Natural (Visible_Items.Length);

      Discard (SendMessageA (List_Items, WM_SETREDRAW, 0, 0));
      Discard (SendMessageA (List_Items, LB_RESETCONTENT, 0, 0));
      for Cat_Idx of Visible_Items loop
         declare
            Label : constant String :=
              PSX.App.Catalog_Filter.Format_List_Entry (Current_Catalog.Items.Element (Cat_Idx));
            CS    : chars_ptr := New_String (Label);
         begin
            Discard (SendMessageA
              (List_Items, LB_ADDSTRING, 0, Addr_To_LPARAM (Chars_To_Addr (CS))));
            Free (CS);
         end;
      end loop;
      Discard (SendMessageA (List_Items, WM_SETREDRAW, 1, 0));
      Discard (InvalidateRect (List_Items, System.Null_Address, 1));

      Selected_Index := -1;
      Update_Selection_UI;

      if Total = 0 then
         Set_Text (Lbl_Count, "0 items");
      elsif Shown = Total then
         Set_Text (Lbl_Count, Trim (Natural'Image (Total), Both) & " items");
      else
         Set_Text
           (Lbl_Count,
            "Showing " & Trim (Natural'Image (Shown), Both) & " of "
            & Trim (Natural'Image (Total), Both) & " items");
      end if;
   end Populate_List;

   procedure Reset_Filters is
   begin
      Suppress_Filter_Change := True;
      Current_Filter := PSX.App.Catalog_Filter.Filter_All;
      Search_Query   := Null_Unbounded_String;
      Exclude_Query  := Null_Unbounded_String;
      if Cmb_Filter /= Null_Handle then
         Discard (SendMessageA (Cmb_Filter, CB_SETCURSEL, 0, 0));
      end if;
      if Edt_Search /= Null_Handle then
         Set_Text (Edt_Search, "");
      end if;
      if Edt_Exclude /= Null_Handle then
         Set_Text (Edt_Exclude, "");
      end if;
      Suppress_Filter_Change := False;
   end Reset_Filters;

   procedure Request_Selected_Preview is
      Acc : Boolean;
   begin
      if Selected_Index < 0
        or else Selected_Index >= Integer (Current_Catalog.Items.Length)
      then
         return;
      end if;
      declare
         It  : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
         Req : constant Worker_Request :=
           (Kind        => Cmd_Preview_Item,
            Disc_Path   => Current_Catalog.Disc_Path,
            Out_Dir     => Null_Unbounded_String,
            Item        => It,
            Items       => <>,
            Frame_Idx   => Preview_Frame,
            Palette_Idx => Preview_Palette,
            Opts        => Current_Export_Options);
      begin
         Update_Info_Label (It, Selected_Count);
         Worker_Mailbox.Submit (Req, Acc);
         if Acc then
            Set_Text (Lbl_Status, "Decoding preview...");
         end if;
      end;
   end Request_Selected_Preview;

   function Show_File_Dialog
     (Owner   : HWND;
      Filter  : String;
      Title   : String;
      Is_Save : Boolean) return String
   is
      File_Buf : aliased char_array (0 .. 519) := (others => nul);
      Flt_Arr  : aliased char_array (0 .. Filter'Length + 1) := (others => nul);
      Tit_CS   : chars_ptr := New_String (Title);
      OFN      : aliased OPENFILENAMEA;
      Ok_Res   : BOOL;
   begin
      for I in Filter'Range loop
         declare
            C : constant Character := Filter (I);
         begin
            if C = '|' then
               Flt_Arr (size_t (I - Filter'First)) := nul;
            else
               Flt_Arr (size_t (I - Filter'First)) := To_C (C);
            end if;
         end;
      end loop;

      OFN.lStructSize := OPENFILENAMEA'Size / 8;
      OFN.hwndOwner   := Owner;
      OFN.lpstrFilter := Flt_Arr (0)'Address;
      OFN.lpstrFile   := File_Buf (0)'Address;
      OFN.nMaxFile    := 512;
      OFN.lpstrTitle  := Chars_To_Addr (Tit_CS);
      OFN.Flags       :=
        (if Is_Save then OFN_PATHMUSTEXIST or OFN_OVERWRITEPROMPT or OFN_NOCHANGEDIR
         else OFN_FILEMUSTEXIST or OFN_PATHMUSTEXIST or OFN_NOCHANGEDIR);

      if Is_Save then
         Ok_Res := GetSaveFileNameA (OFN'Access);
      else
         Ok_Res := GetOpenFileNameA (OFN'Access);
      end if;
      Free (Tit_CS);

      if Ok_Res = 0 then
         return "";
      else
         return To_Ada (File_Buf);
      end if;
   end Show_File_Dialog;

   function Preview_Rect (Client : RECT) return RECT is
      Left_W : constant WIN_LONG := 330;
   begin
      return
        (Left   => Left_W + 16,
         Top    => 48,
         Right  => WIN_LONG'Max (Left_W + 120, Client.Right - 12),
         Bottom => WIN_LONG'Max (180, Client.Bottom - 142));
   end Preview_Rect;

   procedure Invalidate_Preview (Wnd : HWND) is
      Client : aliased RECT;
      Prev_R : aliased RECT;
   begin
      Discard (GetClientRect (Wnd, Client'Access));
      Prev_R := Preview_Rect (Client);
      Discard (InvalidateRect (Wnd, Prev_R'Address, 0));
   end Invalidate_Preview;

   procedure Start_Extracting_Animation (Wnd : HWND) is
   begin
      Extracting_Active := True;
      if PSX.GUI.GIF.Is_Loaded then
         PSX.GUI.GIF.Reset_To_First_Frame;
         Last_Gif_Delay_Ms := PSX.GUI.GIF.Current_Delay_Ms;
         Discard (SetTimer (Wnd, TIMER_GIF_ID, UINT (Last_Gif_Delay_Ms), System.Null_Address));
         Invalidate_Preview (Wnd);
      end if;
   end Start_Extracting_Animation;

   procedure Stop_Extracting_Animation (Wnd : HWND) is
   begin
      if Extracting_Active then
         Extracting_Active := False;
         Discard (KillTimer (Wnd, TIMER_GIF_ID));
         Invalidate_Preview (Wnd);
      end if;
   end Stop_Extracting_Animation;

   procedure Layout_Controls (Wnd : HWND) is
      R      : aliased RECT;
      W, H   : int;
      Left_W : constant int := 330;
   begin
      Discard (GetClientRect (Wnd, R'Access));
      W := int (R.Right - R.Left);
      H := int (R.Bottom - R.Top);

      --  Toolbar row
      Discard (MoveWindow (Btn_Open,     10,   8, 100, 28, 1));
      Discard (MoveWindow (Btn_Load_Idx, 116,  8,  78, 28, 1));
      Discard (MoveWindow (Btn_Save_Idx, 200,  8,  78, 28, 1));
      Discard (MoveWindow (Btn_Ext_One,  284,  8, 152, 28, 1));
      Discard (MoveWindow (Btn_Ext_All,  442,  8, 148, 28, 1));
      Discard (MoveWindow (Btn_Cancel,   596,  8,  76, 28, 1));

      --  Left catalog filter, live search/exclude bars, count, and multi-select listbox
      Discard (MoveWindow (Lbl_Filter,      10,  47,  48,  18, 1));
      Discard (MoveWindow (Cmb_Filter,      60,  44, Left_W - 50, 220, 1));
      Discard (MoveWindow (Lbl_Search,      10,  75,  48,  18, 1));
      Discard (MoveWindow (Edt_Search,      60,  72, Left_W - 80,  22, 1));
      Discard (MoveWindow (Btn_Clr_Search,  60 + Left_W - 80 + 4, 72, 26, 22, 1));
      Discard (MoveWindow (Lbl_Exclude,     10, 103,  48,  18, 1));
      Discard (MoveWindow (Edt_Exclude,     60, 100, Left_W - 80,  22, 1));
      Discard (MoveWindow (Btn_Clr_Exclude, 60 + Left_W - 80 + 4, 100, 26, 22, 1));
      Discard (MoveWindow (Lbl_Count,       10, 126, Left_W,  16, 1));
      Discard (MoveWindow (List_Items,      10, 144, Left_W, int'Max (100, H - 188), 1));

      --  Right preview control strip + enhancement toggles below canvas
      declare
         Ctrl_Y : constant int := int'Max (190, H - 134);
         Enh_Y  : constant int := Ctrl_Y + 30;
         RX     : constant int := Left_W + 16;
         RW     : constant int := int'Max (200, W - RX - 12);
      begin
         Discard (MoveWindow (Btn_Prev,      RX,       Ctrl_Y, 92, 26, 1));
         Discard (MoveWindow (Btn_Next,      RX + 98,  Ctrl_Y, 92, 26, 1));
         Discard (MoveWindow (Btn_Play_Aud,  RX + 200, Ctrl_Y, 92, 26, 1));
         Discard (MoveWindow (Btn_Stop_Aud,  RX + 298, Ctrl_Y, 92, 26, 1));

         Discard (MoveWindow (Chk_Deblock,   RX,       Enh_Y + 2, 68, 20, 1));
         Discard (MoveWindow (Chk_Dering,    RX + 70,  Enh_Y + 2, 62, 20, 1));
         Discard (MoveWindow (Chk_Sharpen,   RX + 134, Enh_Y + 2, 70, 20, 1));
         Discard (MoveWindow (Lbl_Scale,     RX + 208, Enh_Y + 4, 36, 18, 1));
         Discard (MoveWindow (Cmb_Scale,     RX + 246, Enh_Y,     54, 140, 1));
         Discard (MoveWindow (Chk_DC_Remove, RX + 310, Enh_Y + 2, 86, 20, 1));
         Discard (MoveWindow (Lbl_Aud_Rate,  RX + 400, Enh_Y + 4, 32, 18, 1));
         Discard (MoveWindow (Cmb_Aud_Rate,  RX + 434, Enh_Y,     76, 120, 1));

         Discard (MoveWindow (Lbl_Info,      RX,       Ctrl_Y + 60, RW, 22, 1));
      end;

      --  Bottom progress bar & status text
      Discard (MoveWindow (Prog_Bar,   10,  H - 36, 260, 22, 1));
      Discard (MoveWindow (Lbl_Status, 280, H - 34, int'Max (200, W - 292), 20, 1));
   end Layout_Controls;

   function Make_Child
     (Parent   : HWND;
      Cls      : String;
      Text     : String;
      Style    : DWORD;
      Ex_Style : DWORD;
      ID       : Integer;
      Inst     : HINSTANCE;
      Font     : HGDIOBJ) return HWND
   is
      C_Cls   : chars_ptr := New_String (Cls);
      C_Txt   : chars_ptr := New_String (Text);
      H       : HWND;
      Menu_ID : constant HMENU := Int_To_HMENU (Unsigned_64 (ID));
   begin
      H := CreateWindowExA
        (Ex_Style, C_Cls, C_Txt, WS_CHILD or WS_VISIBLE or Style,
         0, 0, 100, 24, Parent, Menu_ID, Inst, System.Null_Address);
      Free (C_Cls);
      Free (C_Txt);
      if H /= Null_Handle and then Font /= Null_Handle then
         Discard (SendMessageA (H, WM_SETFONT, Addr_To_WPARAM (Font), 1));
      end if;
      return H;
   end Make_Child;

   function Main_Wnd_Proc
     (Wnd     : HWND;
      Msg     : UINT;
      W_Param : WPARAM;
      L_Param : LPARAM) return LRESULT
     with Convention => Stdcall;

   function Main_Wnd_Proc
     (Wnd     : HWND;
      Msg     : UINT;
      W_Param : WPARAM;
      L_Param : LPARAM) return LRESULT
   is
      Inst : constant HINSTANCE := GetModuleHandleA (Null_Ptr);
      Font : constant HGDIOBJ   := GetStockObject (DEFAULT_GUI_FONT);
   begin
      case Msg is
         when WM_CREATE =>
            Suppress_Filter_Change := True;

            Btn_Open     := Make_Child (Wnd, "BUTTON", "Open Disc...", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_OPEN_DISC, Inst, Font);
            Btn_Load_Idx := Make_Child (Wnd, "BUTTON", "Load .idx", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_LOAD_IDX, Inst, Font);
            Btn_Save_Idx := Make_Child (Wnd, "BUTTON", "Save .idx", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_SAVE_IDX, Inst, Font);
            Btn_Ext_One  := Make_Child (Wnd, "BUTTON", "Extract Selected", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_EXTRACT_ONE, Inst, Font);
            Btn_Ext_All  := Make_Child (Wnd, "BUTTON", "Extract All (Parallel)", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_EXTRACT_ALL, Inst, Font);
            Btn_Cancel   := Make_Child (Wnd, "BUTTON", "Cancel", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_CANCEL, Inst, Font);

            Lbl_Filter     := Make_Child (Wnd, "STATIC", "Type:", SS_LEFT, 0, ID_LBL_FILTER, Inst, Font);
            Cmb_Filter     := Make_Child
              (Wnd, "COMBOBOX", "",
               CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_VSCROLL or WS_TABSTOP,
               0, ID_CMB_FILTER, Inst, Font);
            for F in PSX.App.Catalog_Filter.File_Type_Filter loop
               declare
                  CS : chars_ptr := New_String (PSX.App.Catalog_Filter.Filter_Label (F));
               begin
                  Discard (SendMessageA
                    (Cmb_Filter, CB_ADDSTRING, 0, Addr_To_LPARAM (Chars_To_Addr (CS))));
                  Free (CS);
               end;
            end loop;
            Discard (SendMessageA (Cmb_Filter, CB_SETCURSEL, 0, 0));

            Lbl_Search      := Make_Child (Wnd, "STATIC", "Search:", SS_LEFT, 0, ID_LBL_SEARCH, Inst, Font);
            Edt_Search      := Make_Child
              (Wnd, "EDIT", "", ES_AUTOHSCROLL or WS_TABSTOP,
               WS_EX_CLIENTEDGE, ID_EDT_SEARCH, Inst, Font);
            Btn_Clr_Search  := Make_Child
              (Wnd, "BUTTON", "X", BS_PUSHBUTTON, 0, ID_BTN_CLEAR_SRCH, Inst, Font);
            Lbl_Exclude     := Make_Child (Wnd, "STATIC", "Exclude:", SS_LEFT, 0, ID_LBL_EXCLUDE, Inst, Font);
            Edt_Exclude     := Make_Child
              (Wnd, "EDIT", "", ES_AUTOHSCROLL or WS_TABSTOP,
               WS_EX_CLIENTEDGE, ID_EDT_EXCLUDE, Inst, Font);
            Btn_Clr_Exclude := Make_Child
              (Wnd, "BUTTON", "X", BS_PUSHBUTTON, 0, ID_BTN_CLEAR_EXCL, Inst, Font);
            Lbl_Count       := Make_Child
              (Wnd, "STATIC", "0 items", SS_LEFT, 0, ID_LBL_COUNT, Inst, Font);

            List_Items   := Make_Child
              (Wnd, "LISTBOX", "",
               LBS_NOTIFY or LBS_NOINTEGRALHEIGHT or LBS_EXTENDEDSEL
               or WS_VSCROLL or WS_BORDER or WS_TABSTOP,
               WS_EX_CLIENTEDGE, ID_LIST_ITEMS, Inst, Font);

            Suppress_Filter_Change := False;

            Btn_Prev     := Make_Child (Wnd, "BUTTON", "< Prev", BS_PUSHBUTTON, 0, ID_BTN_PREV, Inst, Font);
            Btn_Next     := Make_Child (Wnd, "BUTTON", "Next >", BS_PUSHBUTTON, 0, ID_BTN_NEXT, Inst, Font);
            Btn_Play_Aud := Make_Child (Wnd, "BUTTON", "Play Audio", BS_PUSHBUTTON, 0, ID_BTN_PLAY_AUD, Inst, Font);
            Btn_Stop_Aud := Make_Child (Wnd, "BUTTON", "Stop Audio", BS_PUSHBUTTON, 0, ID_BTN_STOP_AUD, Inst, Font);

            Chk_Deblock   := Make_Child (Wnd, "BUTTON", "Deblock", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DEBLOCK, Inst, Font);
            Chk_Dering    := Make_Child (Wnd, "BUTTON", "Dering", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DERING, Inst, Font);
            Chk_Sharpen   := Make_Child (Wnd, "BUTTON", "Sharpen", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_SHARPEN, Inst, Font);
            Lbl_Scale     := Make_Child (Wnd, "STATIC", "Scale:", SS_LEFT, 0, ID_LBL_SCALE, Inst, Font);
            Cmb_Scale     := Make_Child
              (Wnd, "COMBOBOX", "",
               CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_VSCROLL or WS_TABSTOP,
               0, ID_CMB_SCALE, Inst, Font);
            declare
               procedure Add_Cmb (H : HWND; S : String) is
                  CS : chars_ptr := New_String (S);
               begin
                  Discard (SendMessageA
                    (H, CB_ADDSTRING, 0, Addr_To_LPARAM (Chars_To_Addr (CS))));
                  Free (CS);
               end Add_Cmb;
            begin
               Add_Cmb (Cmb_Scale, "1x");
               Add_Cmb (Cmb_Scale, "2x");
               Add_Cmb (Cmb_Scale, "3x");
               Add_Cmb (Cmb_Scale, "4x");
               Discard (SendMessageA (Cmb_Scale, CB_SETCURSEL, 0, 0));

               Chk_DC_Remove := Make_Child (Wnd, "BUTTON", "DC/De-click", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DC_REMOVE, Inst, Font);
               Lbl_Aud_Rate  := Make_Child (Wnd, "STATIC", "Rate:", SS_LEFT, 0, ID_LBL_AUD_RATE, Inst, Font);
               Cmb_Aud_Rate  := Make_Child
                 (Wnd, "COMBOBOX", "",
                  CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_VSCROLL or WS_TABSTOP,
                  0, ID_CMB_AUD_RATE, Inst, Font);
               Add_Cmb (Cmb_Aud_Rate, "Native");
               Add_Cmb (Cmb_Aud_Rate, "44.1kHz");
               Add_Cmb (Cmb_Aud_Rate, "48kHz");
               Discard (SendMessageA (Cmb_Aud_Rate, CB_SETCURSEL, 0, 0));
            end;

            Lbl_Info     := Make_Child (Wnd, "STATIC", "No item selected.", SS_LEFT, 0, ID_INFO_LABEL, Inst, Font);
            Prog_Bar     := Make_Child (Wnd, "msctls_progress32", "", 0, 0, ID_PROGRESS_BAR, Inst, Font);
            Lbl_Status   := Make_Child
              (Wnd, "STATIC",
               "Ready (" & Trim (Positive'Image (PSX.Concurrency.Default_Worker_Count), Both)
               & " worker threads available).",
               SS_LEFT, 0, ID_STATUS_LABEL, Inst, Font);

            Set_UI_Busy (False);
            Layout_Controls (Wnd);
            PSX.GUI.GIF.Initialize;
            Discard (SetTimer (Wnd, TIMER_PROGRESS_ID, 100, System.Null_Address));
            return 0;

         when WM_SIZE =>
            Layout_Controls (Wnd);
            Discard (InvalidateRect (Wnd, System.Null_Address, 1));
            return 0;

         when WM_PAINT =>
            declare
               PS     : aliased PAINTSTRUCT;
               DC     : constant HDC := BeginPaint (Wnd, PS'Access);
               Client : aliased RECT;
            begin
               Discard (GetClientRect (Wnd, Client'Access));
               if Extracting_Active and then PSX.GUI.GIF.Is_Loaded then
                  PSX.GUI.GIF.Paint_Centered (DC, Preview_Rect (Client));
               else
                  Preview_Store.Paint_Preview (DC, Preview_Rect (Client));
               end if;
               Discard (EndPaint (Wnd, PS'Access));
            end;
            return 0;

         when WM_TIMER =>
            if W_Param = TIMER_GIF_ID then
               if Extracting_Active and then PSX.GUI.GIF.Is_Loaded then
                  declare
                     Next_Ms : Unsigned_32;
                  begin
                     PSX.GUI.GIF.Advance_Frame (Next_Ms);
                     if Next_Ms /= Last_Gif_Delay_Ms then
                        Last_Gif_Delay_Ms := Next_Ms;
                        Discard (SetTimer (Wnd, TIMER_GIF_ID, UINT (Next_Ms), System.Null_Address));
                     end if;
                     Invalidate_Preview (Wnd);
                  end;
               end if;
            elsif W_Param = TIMER_PROGRESS_ID and then Worker_Mailbox.Is_Busy then
               declare
                  Cur, Tot : U64;
                  Done     : Boolean;
                  Pct      : LPARAM := 0;
               begin
                  Progress_Mon.Snapshot (Cur, Tot, Done);
                  if Tot > 0 then
                     Pct := LPARAM (U64'Min (100, (Cur * 100) / Tot));
                  end if;
                  Discard (SendMessageA (Prog_Bar, PBM_SETRANGE32, 0, 100));
                  Discard (SendMessageA (Prog_Bar, PBM_SETPOS, WPARAM (Pct), 0));
               end;
            end if;
            return 0;

         when WM_COMMAND =>
            declare
               Ctrl_ID : constant Integer := Integer (W_Param and 16#FFFF#);
               Notify  : constant WORD    := WORD (Shift_Right (W_Param, 16) and 16#FFFF#);
               Acc     : Boolean;
            begin
               if Ctrl_ID = ID_BTN_OPEN_DISC and then Notify = BN_CLICKED then
                  declare
                     Path : constant String := Show_File_Dialog
                       (Wnd,
                        "PS1 Disc Images (*.bin;*.cue;*.iso;*.mdf)|*.bin;*.cue;*.iso;*.mdf|All Files (*.*)|*.*|",
                        "Open PlayStation 1 Disc Image", False);
                  begin
                     if Path'Length > 0 then
                        PSX.GUI.Audio.Stop_Playback;
                        Worker_Mailbox.Submit
                          ((Kind => Cmd_Scan_Disc, Disc_Path => To_Unbounded_String (Path), others => <>),
                           Acc);
                        if Acc then
                           Set_UI_Busy (True);
                           Set_Text (Lbl_Status, "Scanning disc (concurrent read-ahead)...");
                        end if;
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_LOAD_IDX and then Notify = BN_CLICKED then
                  declare
                     Path : constant String := Show_File_Dialog
                       (Wnd, "PSX Index Files (*.idx)|*.idx|All Files (*.*)|*.*|",
                        "Load Disc Index", False);
                     St : Status_Code;
                  begin
                     if Path'Length > 0 then
                        PSX.IO.Index_File.Load_Index (Path, Current_Catalog, St);
                        if St = Ok then
                           Reset_Filters;
                           Populate_List;
                           Set_Text (Lbl_Info, "No item selected.");
                           Set_Text (Lbl_Status, "Loaded index: " & Path);
                        else
                           Set_Text (Lbl_Status, "Failed to load index: " & Status_Code'Image (St));
                        end if;
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_SAVE_IDX and then Notify = BN_CLICKED then
                  declare
                     Path : constant String := Show_File_Dialog
                       (Wnd, "PSX Index Files (*.idx)|*.idx|", "Save Disc Index", True);
                     St : Status_Code;
                  begin
                     if Path'Length > 0 then
                        PSX.IO.Index_File.Save_Index (Path, Current_Catalog, St);
                        Set_Text (Lbl_Status,
                                  (if St = Ok then "Saved index to " & Path
                                   else "Save failed: " & Status_Code'Image (St)));
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_EXTRACT_ONE and then Notify = BN_CLICKED then
                  declare
                     Sel_Rows : constant Index_Array := Selected_Indices;
                     Chosen   : PSX.IO.Index_File.Item_Vectors.Vector;
                  begin
                     for R of Sel_Rows loop
                        if R >= 0 and then Integer (R) < Integer (Visible_Items.Length) then
                           declare
                              Cat_Idx : constant Natural := Visible_Items.Element (Natural (R));
                           begin
                              if Cat_Idx < Natural (Current_Catalog.Items.Length) then
                                 Chosen.Append (Current_Catalog.Items.Element (Cat_Idx));
                              end if;
                           end;
                        end if;
                     end loop;

                     if Chosen.Is_Empty then
                        Set_Text (Lbl_Status, "Select one or more items to extract.");
                     else
                        declare
                           Out_Dir : constant String :=
                             Ada.Directories.Compose
                               (Ada.Directories.Containing_Directory (To_String (Current_Catalog.Disc_Path)),
                                "psx_extracted");
                        begin
                           if Natural (Chosen.Length) = 1 then
                              Worker_Mailbox.Submit
                                ((Kind        => Cmd_Extract_One,
                                  Disc_Path   => Current_Catalog.Disc_Path,
                                  Out_Dir     => To_Unbounded_String (Out_Dir),
                                  Item        => Chosen.First_Element,
                                  Items       => <>,
                                  Frame_Idx   => Preview_Frame,
                                  Palette_Idx => Preview_Palette,
                                  Opts        => Current_Export_Options),
                                 Acc);
                              if Acc then
                                 Set_UI_Busy (True);
                                 Start_Extracting_Animation (Wnd);
                                 Set_Text (Lbl_Status, "Extracting item...");
                              end if;
                           else
                              Worker_Mailbox.Submit
                                ((Kind        => Cmd_Extract_Selected,
                                  Disc_Path   => Current_Catalog.Disc_Path,
                                  Out_Dir     => To_Unbounded_String (Out_Dir),
                                  Item        => <>,
                                  Items       => Chosen,
                                  Frame_Idx   => 0,
                                  Palette_Idx => 0,
                                  Opts        => Current_Export_Options),
                                 Acc);
                              if Acc then
                                 Set_UI_Busy (True);
                                 Start_Extracting_Animation (Wnd);
                                 Set_Text
                                   (Lbl_Status,
                                    "Extracting "
                                    & Trim (Natural'Image (Natural (Chosen.Length)), Both)
                                    & " selected items...");
                              end if;
                           end if;
                        end;
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_EXTRACT_ALL and then Notify = BN_CLICKED then
                  if not Current_Catalog.Items.Is_Empty then
                     declare
                        Out_Dir : constant String :=
                          Ada.Directories.Compose
                            (Ada.Directories.Containing_Directory (To_String (Current_Catalog.Disc_Path)),
                             "psx_extracted");
                     begin
                        Worker_Mailbox.Submit
                          ((Kind      => Cmd_Extract_All,
                            Disc_Path => Current_Catalog.Disc_Path,
                            Out_Dir   => To_Unbounded_String (Out_Dir),
                            Opts      => Current_Export_Options,
                            others    => <>),
                           Acc);
                        if Acc then
                           Set_UI_Busy (True);
                           Start_Extracting_Animation (Wnd);
                           Set_Text (Lbl_Status, "Extracting all media in parallel...");
                        end if;
                     end;
                  end if;

               elsif Ctrl_ID = ID_BTN_CANCEL and then Notify = BN_CLICKED then
                  Cancel_Flag.Request_Cancel;
                  Set_Text (Lbl_Status, "Cancelling operation...");

               elsif Ctrl_ID = ID_CMB_FILTER and then Notify = CBN_SELCHANGE then
                  if not Suppress_Filter_Change then
                     declare
                        Sel : constant LRESULT := SendMessageA (Cmb_Filter, CB_GETCURSEL, 0, 0);
                        Max_Val : constant Integer :=
                          PSX.App.Catalog_Filter.File_Type_Filter'Pos
                            (PSX.App.Catalog_Filter.File_Type_Filter'Last);
                     begin
                        if Sel >= 0 and then Integer (Sel) <= Max_Val then
                           Current_Filter :=
                             PSX.App.Catalog_Filter.File_Type_Filter'Val (Integer (Sel));
                           PSX.GUI.Audio.Stop_Playback;
                           Set_Text (Lbl_Info, "No item selected.");
                           Populate_List;
                        end if;
                     end;
                  end if;

               elsif Ctrl_ID = ID_EDT_SEARCH and then Notify = EN_CHANGE then
                  if not Suppress_Filter_Change and then List_Items /= Null_Handle then
                     Search_Query := To_Unbounded_String (Get_Window_Text (Edt_Search));
                     PSX.GUI.Audio.Stop_Playback;
                     Set_Text (Lbl_Info, "No item selected.");
                     Populate_List;
                  end if;

               elsif Ctrl_ID = ID_BTN_CLEAR_SRCH and then Notify = BN_CLICKED then
                  if Length (Search_Query) > 0 then
                     Suppress_Filter_Change := True;
                     Set_Text (Edt_Search, "");
                     Search_Query := Null_Unbounded_String;
                     Suppress_Filter_Change := False;
                     PSX.GUI.Audio.Stop_Playback;
                     Set_Text (Lbl_Info, "No item selected.");
                     Populate_List;
                  end if;

               elsif Ctrl_ID = ID_EDT_EXCLUDE and then Notify = EN_CHANGE then
                  if not Suppress_Filter_Change and then List_Items /= Null_Handle then
                     Exclude_Query := To_Unbounded_String (Get_Window_Text (Edt_Exclude));
                     PSX.GUI.Audio.Stop_Playback;
                     Set_Text (Lbl_Info, "No item selected.");
                     Populate_List;
                  end if;

               elsif Ctrl_ID = ID_BTN_CLEAR_EXCL and then Notify = BN_CLICKED then
                  if Length (Exclude_Query) > 0 then
                     Suppress_Filter_Change := True;
                     Set_Text (Edt_Exclude, "");
                     Exclude_Query := Null_Unbounded_String;
                     Suppress_Filter_Change := False;
                     PSX.GUI.Audio.Stop_Playback;
                     Set_Text (Lbl_Info, "No item selected.");
                     Populate_List;
                  end if;

               elsif Ctrl_ID = ID_LIST_ITEMS and then Notify = LBN_SELCHANGE then
                  declare
                     Sel_Rows   : constant Index_Array := Selected_Indices;
                     Sel_N      : constant Natural := Sel_Rows'Length;
                     Caret      : constant Integer :=
                       Integer (SendMessageA (List_Items, LB_GETCARETINDEX, 0, 0));
                     Active_Row : Integer := -1;
                     New_Cat    : Integer := -1;
                  begin
                     Update_Selection_UI;
                     if Caret >= 0
                       and then Caret < Integer (Visible_Items.Length)
                       and then SendMessageA (List_Items, LB_GETSEL, WPARAM (Caret), 0) > 0
                     then
                        Active_Row := Caret;
                     elsif Sel_N > 0 then
                        Active_Row := Integer (Sel_Rows (Sel_Rows'First));
                     end if;

                     if Active_Row >= 0 and then Active_Row < Integer (Visible_Items.Length) then
                        New_Cat := Integer (Visible_Items.Element (Active_Row));
                     end if;

                     if New_Cat < 0 or else New_Cat >= Integer (Current_Catalog.Items.Length) then
                        Selected_Index := -1;
                        PSX.GUI.Audio.Stop_Playback;
                        Set_Text (Lbl_Info, "No item selected.");
                     elsif New_Cat /= Selected_Index then
                        Selected_Index  := New_Cat;
                        Preview_Frame   := 0;
                        Preview_Palette := 0;
                        PSX.GUI.Audio.Stop_Playback;
                        Request_Selected_Preview;
                     else
                        Update_Info_Label (Current_Catalog.Items.Element (Selected_Index), Sel_N);
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_PREV and then Notify = BN_CLICKED then
                  if Selected_Index >= 0
                    and then Selected_Index < Integer (Current_Catalog.Items.Length)
                  then
                     declare
                        It : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
                     begin
                        if It.Kind = PSX.Index.Kind_Video_STR and then Preview_Frame > 0 then
                           Preview_Frame := Preview_Frame - 1;
                           Request_Selected_Preview;
                        elsif It.Kind = PSX.Index.Kind_Image_TIM and then Preview_Palette > 0 then
                           Preview_Palette := Preview_Palette - 1;
                           Request_Selected_Preview;
                        end if;
                     end;
                  end if;

               elsif Ctrl_ID = ID_BTN_NEXT and then Notify = BN_CLICKED then
                  if Selected_Index >= 0
                    and then Selected_Index < Integer (Current_Catalog.Items.Length)
                  then
                     declare
                        It : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
                     begin
                        if It.Kind = PSX.Index.Kind_Video_STR
                          and then Preview_Frame + 1 < It.Frame_Count
                        then
                           Preview_Frame := Preview_Frame + 1;
                           Request_Selected_Preview;
                        elsif It.Kind = PSX.Index.Kind_Image_TIM
                          and then Preview_Palette + 1 < Preview_Store.Get_Palette_Count
                        then
                           Preview_Palette := Preview_Palette + 1;
                           Request_Selected_Preview;
                        end if;
                     end;
                  end if;

               elsif Ctrl_ID = ID_BTN_PLAY_AUD and then Notify = BN_CLICKED then
                  Preview_Store.Trigger_Audio_Play;

               elsif Ctrl_ID = ID_BTN_STOP_AUD and then Notify = BN_CLICKED then
                  PSX.GUI.Audio.Stop_Playback;

               elsif (Ctrl_ID in ID_CHK_DEBLOCK | ID_CHK_DERING | ID_CHK_SHARPEN | ID_CHK_DC_REMOVE
                      and then Notify = BN_CLICKED)
                 or else (Ctrl_ID in ID_CMB_SCALE | ID_CMB_AUD_RATE
                          and then Notify = CBN_SELCHANGE)
               then
                  if Selected_Index >= 0
                    and then Selected_Index < Integer (Current_Catalog.Items.Length)
                  then
                     declare
                        It : constant PSX.Index.Disc_Item :=
                          Current_Catalog.Items.Element (Selected_Index);
                     begin
                        if It.Kind = PSX.Index.Kind_Video_STR
                          and then Ctrl_ID in ID_CHK_DEBLOCK | ID_CHK_DERING
                                            | ID_CHK_SHARPEN | ID_CMB_SCALE
                        then
                           Request_Selected_Preview;
                        elsif It.Kind in PSX.Index.Kind_Audio_XA | PSX.Index.Kind_Audio_CDDA
                          and then Ctrl_ID in ID_CHK_DC_REMOVE | ID_CMB_AUD_RATE
                        then
                           PSX.GUI.Audio.Stop_Playback;
                           Request_Selected_Preview;
                        end if;
                     end;
                  end if;
               end if;
            end;
            return 0;

         when WM_APP_SCAN_DONE =>
            declare
               St  : Status_Code;
               Txt : Unbounded_String;
            begin
               Worker_Mailbox.Get_Result (St, Txt);
               if St = Ok then
                  Current_Catalog := Worker_Scan_Catalog;
                  Reset_Filters;
                  Populate_List;
                  Set_Text (Lbl_Info, "No item selected.");
               end if;
               Discard (SendMessageA (Prog_Bar, PBM_SETPOS, 100, 0));
               Set_UI_Busy (False);
               Set_Text (Lbl_Status, To_String (Txt));
            end;
            return 0;

         when WM_APP_PREVIEW_READY =>
            declare
               St  : Status_Code;
               Txt : Unbounded_String;
            begin
               Worker_Mailbox.Get_Result (St, Txt);
               Set_Text (Lbl_Status, To_String (Txt));
               Discard (InvalidateRect (Wnd, System.Null_Address, 1));
            end;
            return 0;

         when WM_APP_EXTRACT_DONE =>
            declare
               St  : Status_Code;
               Txt : Unbounded_String;
            begin
               Worker_Mailbox.Get_Result (St, Txt);
               Discard (SendMessageA (Prog_Bar, PBM_SETPOS, 100, 0));
               Set_UI_Busy (False);
               Stop_Extracting_Animation (Wnd);
               Set_Text (Lbl_Status, To_String (Txt));
            end;
            return 0;

         when WM_CLOSE =>
            Cancel_Flag.Request_Cancel;
            PSX.GUI.Audio.Shutdown;
            Worker_Mailbox.Request_Quit;
            Discard (KillTimer (Wnd, TIMER_GIF_ID));
            Discard (KillTimer (Wnd, TIMER_PROGRESS_ID));
            return DefWindowProcA (Wnd, Msg, W_Param, L_Param);

         when WM_DESTROY =>
            PSX.GUI.GIF.Shutdown;
            Preview_Store.Free_All;
            PostQuitMessage (0);
            return 0;

         when others =>
            return DefWindowProcA (Wnd, Msg, W_Param, L_Param);
      end case;
   end Main_Wnd_Proc;

   function Run_Main_Window return Integer is
      Inst     : constant HINSTANCE := GetModuleHandleA (Null_Ptr);
      Cls_Name : chars_ptr := New_String ("PSXAudioVideoMainWnd");
      Title    : chars_ptr := New_String ("PSX-Audio-Video (Ada/SPARK PlayStation 1 Converter)");
      ICC      : aliased INITCOMMONCONTROLSEX_Rec := (dwSize => 8, dwICC => 16#0000_00FF#);
      WC       : aliased WNDCLASSEXA;
      M        : aliased MSG;
      Atom     : WORD;
   begin
      Discard (InitCommonControlsEx (ICC'Access));

      WC :=
        (cbSize        => WNDCLASSEXA'Size / 8,
         style         => CS_HREDRAW or CS_VREDRAW,
         lpfnWndProc   => Main_Wnd_Proc'Access,
         cbClsExtra    => 0,
         cbWndExtra    => 0,
         hInstance     => Inst,
         hIcon         => Null_Handle,
         hCursor       => LoadCursorA (Null_Handle, 32512), -- IDC_ARROW
         hbrBackground => GetSysColorBrush (COLOR_BTNFACE),
         lpszMenuName  => Null_Ptr,
         lpszClassName => Cls_Name,
         hIconSm       => Null_Handle);

      Atom := RegisterClassExA (WC'Access);
      if Atom = 0 then
         Free (Cls_Name);
         Free (Title);
         PSX.GUI.Audio.Shutdown;
         Worker_Mailbox.Request_Quit;
         return 1;
      end if;

      Main_Wnd := CreateWindowExA
        (0, Cls_Name, Title, WS_OVERLAPPEDWINDOW,
         CW_USEDEFAULT, CW_USEDEFAULT, 980, 640,
         Null_Handle, Null_Handle, Inst, System.Null_Address);

      Free (Cls_Name);
      Free (Title);

      if Main_Wnd = Null_Handle then
         PSX.GUI.Audio.Shutdown;
         Worker_Mailbox.Request_Quit;
         return 1;
      end if;

      Discard (ShowWindow (Main_Wnd, SW_SHOW));
      Discard (UpdateWindow (Main_Wnd));

      while GetMessageA (M'Access, Null_Handle, 0, 0) > 0 loop
         Discard (TranslateMessage (M'Access));
         Discard (DispatchMessageA (M'Access));
      end loop;

      return Integer (M.w_Param and 16#7FFF_FFFF#);
   exception
      when others =>
         Cancel_Flag.Request_Cancel;
         PSX.GUI.Audio.Shutdown;
         Worker_Mailbox.Request_Quit;
         return 1;
   end Run_Main_Window;

end PSX.GUI.Window;
