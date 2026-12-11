with Interfaces;
with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings; use Interfaces.C.Strings;
with System;
with Ada.Unchecked_Conversion;
with Ada.Unchecked_Deallocation;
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

   function Int_To_HMENU   is new Ada.Unchecked_Conversion (Interfaces.Unsigned_64, HMENU);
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

   procedure Discard (X : Interfaces.Unsigned_64) is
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
   ID_CHK_ASPECT_43   : constant := 319;
   ID_CHK_CLAHE       : constant := 320;
   ID_CHK_DEBAND      : constant := 321;
   ID_CHK_TEMPORAL    : constant := 322;
   ID_CHK_BILINEAR_CH : constant := 323;
   ID_LBL_VID_FMT     : constant := 324;
   ID_CMB_VID_FMT     : constant := 325;
   ID_CHK_TRUE_PEAK   : constant := 326;
   ID_CHK_NORMALIZE   : constant := 327;
   ID_CHK_NOISE_SHAPE : constant := 328;
   ID_CHK_PS1_GAUSS   : constant := 329;
   ID_CHK_WAV24       : constant := 330;
   ID_INFO_LABEL      : constant := 401;
   ID_STATUS_LABEL    : constant := 402;
   ID_PROGRESS_BAR    : constant := 403;

   --  Custom WM_APP notifications posted from background Ada worker task -> UI thread
   WM_APP_SCAN_DONE     : constant UINT := WM_APP + 1;
   WM_APP_PREVIEW_READY : constant UINT := WM_APP + 2;
   WM_APP_EXTRACT_DONE  : constant UINT := WM_APP + 3;
   TIMER_PROGRESS_ID    : constant Interfaces.Unsigned_64 := 1;
   TIMER_GIF_ID         : constant Interfaces.Unsigned_64 := 2;

   Extracting_Active    : Boolean := False;
   Last_Gif_Delay_Ms    : Interfaces.Unsigned_32 := 100;
   Current_DPI          : int := 96;
   UI_Font              : HFONT := Null_Handle;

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
   Chk_Aspect_43  : HWND := Null_Handle;
   Chk_CLAHE      : HWND := Null_Handle;
   Chk_Deband     : HWND := Null_Handle;
   Chk_Temporal   : HWND := Null_Handle;
   Chk_Bilinear_C : HWND := Null_Handle;
   Lbl_Vid_Fmt    : HWND := Null_Handle;
   Cmb_Vid_Fmt    : HWND := Null_Handle;
   Chk_True_Peak  : HWND := Null_Handle;
   Chk_Normalize  : HWND := Null_Handle;
   Chk_Noise_Shp  : HWND := Null_Handle;
   Chk_PS1_Gauss  : HWND := Null_Handle;
   Chk_WAV24      : HWND := Null_Handle;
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

   --  UI-thread-only decoded preview buffers (GDI / WinMM playback stay off protected locks)
   UI_Img_W    : Natural := 0;
   UI_Img_H    : Natural := 0;
   UI_Pal_Cnt  : Positive := 1;
   UI_Img_BGRA : PSX.IO.Files.Byte_Array_Access := null;

   UI_Aud_Rate : PSX.Audio.Sample_Rate_Hz := 37800;
   UI_Aud_Ch   : PSX.Audio.Channel_Count  := 2;
   UI_Aud_PCM  : PSX.App.Controller.PCM_Array_Access := null;
   UI_Aud_Cnt  : Natural := 0;

   procedure Clear_UI_Preview is
   begin
      PSX.IO.Files.Free_Bytes (UI_Img_BGRA);
      UI_Img_W   := 0;
      UI_Img_H   := 0;
      UI_Pal_Cnt := 1;
      PSX.App.Controller.Free_PCM (UI_Aud_PCM);
      UI_Aud_Cnt := 0;
   end Clear_UI_Preview;

   procedure Paint_UI_Preview (DC : HDC; R : RECT) is
      Bg_Br : constant HBRUSH := GetSysColorBrush (COLOR_BTNFACE);
      Area  : aliased RECT := R;
   begin
      Discard (FillRect (DC, Area'Access, Bg_Br));

      if UI_Img_BGRA /= null and then UI_Img_W > 0 and then UI_Img_H > 0 then
         declare
            Avail_W : constant int := int'Max (1, int (R.Right - R.Left) - 8);
            Avail_H : constant int := int'Max (1, int (R.Bottom - R.Top) - 8);
            Scale_W : int := Avail_W;
            Scale_H : int := (Avail_W * int (UI_Img_H)) / int (UI_Img_W);
            Dst_X, Dst_Y : int;
            BI : aliased BITMAPINFOHEADER :=
              (biSize          => 40,
               biWidth         => WIN_LONG (UI_Img_W),
               biHeight        => -WIN_LONG (UI_Img_H), -- negative = top-down DIB
               biPlanes        => 1,
               biBitCount      => 32,
               biCompression   => BI_RGB,
               biSizeImage     => DWORD (UI_Img_W * UI_Img_H * 4),
               biXPelsPerMeter => 0,
               biYPelsPerMeter => 0,
               biClrUsed       => 0,
               biClrImportant  => 0);
         begin
            if Scale_H > Avail_H then
               Scale_H := Avail_H;
               Scale_W := (Avail_H * int (UI_Img_W)) / int (UI_Img_H);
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
               SrcW  => int (UI_Img_W),
               SrcH  => int (UI_Img_H),
               Bits  => UI_Img_BGRA (0)'Address,
               BI    => BI'Access,
               Usage => DIB_RGB_COLORS,
               ROP   => SRCCOPY));
         end;
      else
         declare
            Msg : constant String :=
              (if UI_Aud_Cnt > 0 then "Audio loaded (" & Trim (Natural'Image (UI_Aud_Rate), Both)
                 & " Hz, " & Trim (Natural'Image (UI_Aud_Ch), Both)
                 & " ch) - Click 'Play Audio'"
               else "Open a PlayStation 1 disc image (.BIN/.CUE/.ISO/.MDF) and select an item.");
            W_Msg : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (Msg);
         begin
            Discard (SetBkMode (DC, TRANSPARENT));
            Discard (TextOutW (DC, int (R.Left) + 16, int (R.Top) + 24, W_Msg (0)'Address, int (W_Msg'Length - 1)));
         end;
      end if;
   end Paint_UI_Preview;

   --  Lightweight protected handoff mailbox from Background_Worker -> UI thread.
   type Preview_Payload_Kind is (Prev_None, Prev_Clear, Prev_Image, Prev_Audio);

   type Preview_Payload is record
      Kind     : Preview_Payload_Kind := Prev_None;
      Img_W    : Natural := 0;
      Img_H    : Natural := 0;
      Pal_Cnt  : Positive := 1;
      Img_BGRA : PSX.IO.Files.Byte_Array_Access := null;
      Aud_Rate : PSX.Audio.Sample_Rate_Hz := 37800;
      Aud_Ch   : PSX.Audio.Channel_Count  := 2;
      Aud_PCM  : PSX.App.Controller.PCM_Array_Access := null;
      Aud_Cnt  : Natural := 0;
   end record;

   protected Preview_Box is
      procedure Swap_Pending
        (Item          : Preview_Payload;
         Old_Img       : out PSX.IO.Files.Byte_Array_Access;
         Old_PCM       : out PSX.App.Controller.PCM_Array_Access;
         Should_Notify : out Boolean);
      procedure Take (Item : out Preview_Payload; Has_Item : out Boolean);
      procedure Detach_All
        (Old_Img : out PSX.IO.Files.Byte_Array_Access;
         Old_PCM : out PSX.App.Controller.PCM_Array_Access);
   private
      Pending        : Preview_Payload;
      Notify_Pending : Boolean := False;
   end Preview_Box;

   protected body Preview_Box is
      procedure Swap_Pending
        (Item          : Preview_Payload;
         Old_Img       : out PSX.IO.Files.Byte_Array_Access;
         Old_PCM       : out PSX.App.Controller.PCM_Array_Access;
         Should_Notify : out Boolean)
      is
      begin
         Old_Img        := Pending.Img_BGRA;
         Old_PCM        := Pending.Aud_PCM;
         Pending        := Item;
         Should_Notify  := not Notify_Pending;
         Notify_Pending := True;
      end Swap_Pending;

      procedure Take (Item : out Preview_Payload; Has_Item : out Boolean) is
      begin
         Notify_Pending := False;
         if Pending.Kind = Prev_None then
            Item     := (others => <>);
            Has_Item := False;
         else
            Item     := Pending;
            Pending  := (others => <>);
            Has_Item := True;
         end if;
      end Take;

      procedure Detach_All
        (Old_Img : out PSX.IO.Files.Byte_Array_Access;
         Old_PCM : out PSX.App.Controller.PCM_Array_Access)
      is
      begin
         Old_Img        := Pending.Img_BGRA;
         Old_PCM        := Pending.Aud_PCM;
         Pending        := (others => <>);
         Notify_Pending := False;
      end Detach_All;
   end Preview_Box;

   procedure Publish_Preview (Item : Preview_Payload; Should_Notify : out Boolean) is
      Old_Img : PSX.IO.Files.Byte_Array_Access := null;
      Old_PCM : PSX.App.Controller.PCM_Array_Access := null;
   begin
      Preview_Box.Swap_Pending (Item, Old_Img, Old_PCM, Should_Notify);
      PSX.IO.Files.Free_Bytes (Old_Img);
      PSX.App.Controller.Free_PCM (Old_PCM);
   end Publish_Preview;

   procedure Clear_Preview_Box is
      Old_Img : PSX.IO.Files.Byte_Array_Access := null;
      Old_PCM : PSX.App.Controller.PCM_Array_Access := null;
   begin
      Preview_Box.Detach_All (Old_Img, Old_PCM);
      PSX.IO.Files.Free_Bytes (Old_Img);
      PSX.App.Controller.Free_PCM (Old_PCM);
   end Clear_Preview_Box;

   --  Background worker task queue (keeps Win32 message loop 100% responsive!)
   type Worker_Command_Kind is
     (Cmd_None,
      Cmd_Scan_Disc,
      Cmd_Load_Index,
      Cmd_Save_Index,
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
      Items       : PSX.IO.Index_File.Item_Vectors.Vector;
      Catalog     : PSX.IO.Index_File.Disc_Catalog;
      Frame_Idx   : Natural := 0;
      Palette_Idx : Natural := 0;
      Preview_Gen : Natural := 0;
      Opts        : PSX.App.Controller.Export_Options;
   end record;

   type Worker_Request_Access is access Worker_Request;
   procedure Free_Request is new Ada.Unchecked_Deallocation
     (Worker_Request, Worker_Request_Access);

   type Disc_Catalog_Access is access PSX.IO.Index_File.Disc_Catalog;
   procedure Free_Catalog is new Ada.Unchecked_Deallocation
     (PSX.IO.Index_File.Disc_Catalog, Disc_Catalog_Access);

   Max_Status_Msg : constant := 512;
   subtype Status_Message_Buf is String (1 .. Max_Status_Msg);

   --  Strictly pointer/scalar protected handoff: zero Controlled copies or heap
   --  allocations/deallocations occur while holding the protected lock.
   protected Worker_Mailbox is
      procedure Set_Notify_Wnd (W : HWND);
      function Get_Notify_Wnd return HWND;
      procedure Submit_Raw
        (Req      : in out Worker_Request_Access;
         Old_Prev : out Worker_Request_Access;
         Accepted : out Boolean);
      procedure Submit_Preview_Raw
        (Req      : in out Worker_Request_Access;
         Old_Prev : out Worker_Request_Access;
         Accepted : out Boolean);
      function Latest_Preview_Gen return Natural;
      procedure Request_Quit_Raw
        (Old_Req  : out Worker_Request_Access;
         Old_Prev : out Worker_Request_Access;
         Old_Cat  : out Disc_Catalog_Access);
      procedure Mark_Task_Stopped;
      entry Wait_Stopped;
      function Is_Busy return Boolean;
      procedure Set_Result (St : Status_Code; Msg : String);
      procedure Get_Result (St : out Status_Code; Msg : out Status_Message_Buf; Len : out Natural);
      procedure Set_Scan_Result_Raw
        (Cat     : in out Disc_Catalog_Access;
         Old_Cat : out Disc_Catalog_Access;
         St      : Status_Code;
         Msg     : String);
      procedure Take_Scan_Result_Raw
        (Cat : out Disc_Catalog_Access;
         St  : out Status_Code;
         Msg : out Status_Message_Buf;
         Len : out Natural);
      entry Wait_Request (Req : out Worker_Request_Access);
      procedure Mark_Idle;
   private
      Notify_Wnd   : HWND := Null_Handle;
      Has_Req      : Boolean := False;
      Has_Prev     : Boolean := False;
      Busy_Flag    : Boolean := False;
      Quit_Flag    : Boolean := False;
      Task_Stopped : Boolean := False;
      Prev_Gen_Seq : Natural := 0;
      Pending      : Worker_Request_Access := null;
      Pending_Prev : Worker_Request_Access := null;
      Scan_Cat     : Disc_Catalog_Access := null;
      Last_St      : Status_Code := Ok;
      Last_Msg     : Status_Message_Buf := (others => ' ');
      Last_Msg_Len : Natural := 0;
   end Worker_Mailbox;

   protected body Worker_Mailbox is
      procedure Set_Notify_Wnd (W : HWND) is
      begin
         Notify_Wnd := W;
      end Set_Notify_Wnd;

      function Get_Notify_Wnd return HWND is (Notify_Wnd);

      procedure Submit_Raw
        (Req      : in out Worker_Request_Access;
         Old_Prev : out Worker_Request_Access;
         Accepted : out Boolean)
      is
      begin
         Old_Prev := null;
         if Busy_Flag or else Has_Req or else Quit_Flag or else Req = null then
            Accepted := False;
            return;
         end if;
         Old_Prev     := Pending_Prev;
         Pending_Prev := null;
         Has_Prev     := False;
         Pending      := Req;
         Req          := null;
         Has_Req      := True;
         Accepted     := True;
      end Submit_Raw;

      procedure Submit_Preview_Raw
        (Req      : in out Worker_Request_Access;
         Old_Prev : out Worker_Request_Access;
         Accepted : out Boolean)
      is
      begin
         Old_Prev := null;
         if Quit_Flag or else Has_Req or else Req = null then
            Accepted := False;
            return;
         end if;
         Prev_Gen_Seq             := Prev_Gen_Seq + 1;
         Old_Prev                 := Pending_Prev;
         Pending_Prev             := Req;
         Req                      := null;
         Pending_Prev.Preview_Gen := Prev_Gen_Seq;
         Has_Prev                 := True;
         Accepted                 := True;
      end Submit_Preview_Raw;

      function Latest_Preview_Gen return Natural is (Prev_Gen_Seq);

      procedure Request_Quit_Raw
        (Old_Req  : out Worker_Request_Access;
         Old_Prev : out Worker_Request_Access;
         Old_Cat  : out Disc_Catalog_Access)
      is
      begin
         Quit_Flag    := True;
         Has_Req      := False;
         Has_Prev     := False;
         Old_Req      := Pending;
         Pending      := null;
         Old_Prev     := Pending_Prev;
         Pending_Prev := null;
         Old_Cat      := Scan_Cat;
         Scan_Cat     := null;
      end Request_Quit_Raw;

      procedure Mark_Task_Stopped is
      begin
         Task_Stopped := True;
      end Mark_Task_Stopped;

      entry Wait_Stopped when Task_Stopped is
      begin
         null;
      end Wait_Stopped;

      function Is_Busy return Boolean is (Busy_Flag or else Has_Req);

      procedure Store_Msg (Src : String) is
         N : constant Natural := Natural'Min (Src'Length, Max_Status_Msg);
      begin
         Last_Msg_Len := N;
         if N > 0 then
            Last_Msg (1 .. N) := Src (Src'First .. Src'First + N - 1);
         end if;
      end Store_Msg;

      procedure Set_Result (St : Status_Code; Msg : String) is
      begin
         Last_St := St;
         Store_Msg (Msg);
      end Set_Result;

      procedure Get_Result (St : out Status_Code; Msg : out Status_Message_Buf; Len : out Natural) is
      begin
         St  := Last_St;
         Msg := Last_Msg;
         Len := Last_Msg_Len;
      end Get_Result;

      procedure Set_Scan_Result_Raw
        (Cat     : in out Disc_Catalog_Access;
         Old_Cat : out Disc_Catalog_Access;
         St      : Status_Code;
         Msg     : String)
      is
      begin
         Old_Cat  := Scan_Cat;
         Scan_Cat := Cat;
         Cat      := null;
         Last_St  := St;
         Store_Msg (Msg);
      end Set_Scan_Result_Raw;

      procedure Take_Scan_Result_Raw
        (Cat : out Disc_Catalog_Access;
         St  : out Status_Code;
         Msg : out Status_Message_Buf;
         Len : out Natural)
      is
      begin
         Cat      := Scan_Cat;
         Scan_Cat := null;
         St       := Last_St;
         Msg      := Last_Msg;
         Len      := Last_Msg_Len;
      end Take_Scan_Result_Raw;

      entry Wait_Request (Req : out Worker_Request_Access)
        when Has_Req or else Has_Prev or else Quit_Flag
      is
      begin
         if Quit_Flag then
            Req := null;
            return;
         end if;
         if Has_Req then
            Req     := Pending;
            Pending := null;
            Has_Req := False;
         else
            Req          := Pending_Prev;
            Pending_Prev := null;
            Has_Prev     := False;
         end if;
         Busy_Flag := True;
      end Wait_Request;

      procedure Mark_Idle is
      begin
         Busy_Flag := False;
      end Mark_Idle;
   end Worker_Mailbox;

   procedure Submit_Worker (Req : in out Worker_Request_Access; Accepted : out Boolean) is
      Old_Prev : Worker_Request_Access := null;
   begin
      Worker_Mailbox.Submit_Raw (Req, Old_Prev, Accepted);
      Free_Request (Old_Prev);
      Free_Request (Req);
   end Submit_Worker;

   procedure Submit_Preview_Worker (Req : in out Worker_Request_Access; Accepted : out Boolean) is
      Old_Prev : Worker_Request_Access := null;
   begin
      Worker_Mailbox.Submit_Preview_Raw (Req, Old_Prev, Accepted);
      Free_Request (Old_Prev);
      Free_Request (Req);
   end Submit_Preview_Worker;

   procedure Publish_Scan_Result
     (Cat : in out Disc_Catalog_Access;
      St  : Status_Code;
      Msg : String)
   is
      Old_Cat : Disc_Catalog_Access := null;
   begin
      Worker_Mailbox.Set_Scan_Result_Raw (Cat, Old_Cat, St, Msg);
      Free_Catalog (Old_Cat);
      Free_Catalog (Cat);
   end Publish_Scan_Result;

   procedure Shutdown_Worker_Mailbox is
      Old_Req  : Worker_Request_Access := null;
      Old_Prev : Worker_Request_Access := null;
      Old_Cat  : Disc_Catalog_Access   := null;
   begin
      Worker_Mailbox.Request_Quit_Raw (Old_Req, Old_Prev, Old_Cat);
      Free_Request (Old_Req);
      Free_Request (Old_Prev);
      Free_Catalog (Old_Cat);
      Worker_Mailbox.Wait_Stopped;
   end Shutdown_Worker_Mailbox;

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

   --  Dedicated background Ada task executing disc scans, .idx I/O, parallel extractions & previews
   task Background_Worker;
   task body Background_Worker is
      Req        : Worker_Request_Access := null;
      St         : Status_Code;
      Opts       : PSX.App.Controller.Export_Options;
      Notify_Wnd : HWND;
   begin
      loop
         Worker_Mailbox.Wait_Request (Req);
         exit when Req = null or else Req.Kind = Cmd_Quit;

         Cancel_Flag.Reset;
         begin
            case Req.Kind is
            when Cmd_Scan_Disc =>
               declare
                  Scan_Cat : Disc_Catalog_Access := new PSX.IO.Index_File.Disc_Catalog;
               begin
                  PSX.App.Controller.Scan_Disc
                    (Disc_Path => To_String (Req.Disc_Path),
                     Catalog   => Scan_Cat.all,
                     Cancel    => Cancel_Flag'Access,
                     Progress  => Progress_Mon'Access,
                     Status    => St);
                  if St = Ok then
                     declare
                        Count_Img : constant String :=
                          Trim (Natural'Image (Natural (Scan_Cat.Items.Length)), Both);
                     begin
                        Publish_Scan_Result
                          (Scan_Cat, Ok, "Scan complete (" & Count_Img
                           & " items found, "
                           & Trim (Positive'Image (PSX.Concurrency.Default_Worker_Count), Both)
                           & " CPU workers ready).");
                     end;
                  else
                     Free_Catalog (Scan_Cat);
                     Worker_Mailbox.Set_Result (St, "Scan ended: " & Status_Code'Image (St));
                  end if;
               exception
                  when others =>
                     Free_Catalog (Scan_Cat);
                     raise;
               end;
               Worker_Mailbox.Mark_Idle;
               Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
               if Notify_Wnd /= Null_Handle then
                  Discard (PostMessageW (Notify_Wnd, WM_APP_SCAN_DONE, 0, 0));
               end if;

            when Cmd_Load_Index =>
               declare
                  Load_Cat : Disc_Catalog_Access := new PSX.IO.Index_File.Disc_Catalog;
                  Idx_Path : constant String := To_String (Req.Disc_Path);
               begin
                  PSX.IO.Index_File.Load_Index (Idx_Path, Load_Cat.all, St);
                  if St = Ok then
                     Publish_Scan_Result (Load_Cat, Ok, "Loaded index: " & Idx_Path);
                  else
                     Free_Catalog (Load_Cat);
                     Worker_Mailbox.Set_Result (St, "Failed to load index: " & Status_Code'Image (St));
                  end if;
               exception
                  when others =>
                     Free_Catalog (Load_Cat);
                     raise;
               end;
               Worker_Mailbox.Mark_Idle;
               Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
               if Notify_Wnd /= Null_Handle then
                  Discard (PostMessageW (Notify_Wnd, WM_APP_SCAN_DONE, 0, 0));
               end if;

            when Cmd_Save_Index =>
               declare
                  Idx_Path : constant String := To_String (Req.Out_Dir);
               begin
                  PSX.IO.Index_File.Save_Index (Idx_Path, Req.Catalog, St);
                  Worker_Mailbox.Set_Result
                    (St, (if St = Ok then "Saved index to " & Idx_Path
                          else "Save failed: " & Status_Code'Image (St)));
               end;
               Worker_Mailbox.Mark_Idle;
               Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
               if Notify_Wnd /= Null_Handle then
                  Discard (PostMessageW (Notify_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_Preview_Item =>
               declare
                  Should_Notify : Boolean := False;
               begin
                  case Req.Item.Kind is
                     when PSX.Index.Kind_Image_TIM =>
                        declare
                           W, H : Natural;
                           Pals : Positive;
                           RGBA : PSX.IO.Files.Byte_Array_Access := null;
                           BGRA : PSX.IO.Files.Byte_Array_Access := null;
                        begin
                           PSX.App.Controller.Preview_TIM_From_Disc
                             (To_String (Req.Disc_Path), Req.Item, Req.Palette_Idx,
                              PSX.Image.Alpha_Opaque, W, H, Pals, RGBA, St);
                           if Req.Preview_Gen = Worker_Mailbox.Latest_Preview_Gen then
                              if St = Ok and then RGBA /= null and then W > 0 and then H > 0 then
                                 BGRA := RGBA_To_BGRA (RGBA.all, W, H);
                                 Publish_Preview
                                   ((Kind => Prev_Image, Img_W => W, Img_H => H,
                                     Pal_Cnt => Pals, Img_BGRA => BGRA, others => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result
                                   (Ok, "TIM Preview " & Trim (Natural'Image (W), Both) & "x"
                                    & Trim (Natural'Image (H), Both)
                                    & " (Palette " & Trim (Natural'Image (Req.Palette_Idx + 1), Both)
                                    & "/" & Trim (Positive'Image (Pals), Both) & ")");
                              else
                                 Publish_Preview ((Kind => Prev_Clear, others => <>), Should_Notify);
                                 Worker_Mailbox.Set_Result (St, "TIM decode error: " & Status_Code'Image (St));
                              end if;
                           end if;
                           PSX.IO.Files.Free_Bytes (RGBA);
                        end;

                     when PSX.Index.Kind_Video_STR =>
                        declare
                           W, H : Natural;
                           RGB  : PSX.IO.Files.Byte_Array_Access := null;
                           BGRA : PSX.IO.Files.Byte_Array_Access := null;
                        begin
                           PSX.App.Controller.Preview_Video_Frame_From_Disc
                             (To_String (Req.Disc_Path), Req.Item, Req.Frame_Idx,
                              Req.Opts.Chroma, W, H, RGB, St, Req.Opts.Video_Enh);
                           if Req.Preview_Gen = Worker_Mailbox.Latest_Preview_Gen then
                              if St = Ok and then RGB /= null and then W > 0 and then H > 0 then
                                 BGRA := RGB_To_BGRA (RGB.all, W, H);
                                 Publish_Preview
                                   ((Kind => Prev_Image, Img_W => W, Img_H => H,
                                     Pal_Cnt => 1, Img_BGRA => BGRA, others => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result
                                   (Ok, "Video " & PSX.Video.Variants.Variant_Short_Name (Req.Item.Variant)
                                    & " Frame " & Trim (Natural'Image (Req.Frame_Idx + 1), Both)
                                    & "/" & Trim (Natural'Image (Natural'Max (1, Req.Item.Frame_Count)), Both)
                                    & " (" & Trim (Natural'Image (W), Both) & "x"
                                    & Trim (Natural'Image (H), Both) & ")");
                              else
                                 Publish_Preview ((Kind => Prev_Clear, others => <>), Should_Notify);
                                 Worker_Mailbox.Set_Result (St, "Video frame decode: " & Status_Code'Image (St));
                              end if;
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
                           if Req.Preview_Gen = Worker_Mailbox.Latest_Preview_Gen then
                              if St = Ok and then PCM /= null and then Cnt > 0 then
                                 Publish_Preview
                                   ((Kind => Prev_Audio, Aud_Rate => Rate, Aud_Ch => Ch,
                                     Aud_PCM => PCM, Aud_Cnt => Cnt, others => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result
                                   (Ok, (if Req.Item.Kind = PSX.Index.Kind_Audio_CDDA
                                         then "CD-DA Audio ready (" else "XA Audio ready (")
                                    & Trim (Natural'Image (Rate), Both) & " Hz, "
                                    & Trim (Natural'Image (Ch), Both) & "ch) - Click 'Play Audio'");
                              else
                                 PSX.App.Controller.Free_PCM (PCM);
                                 Publish_Preview ((Kind => Prev_Clear, others => <>), Should_Notify);
                                 Worker_Mailbox.Set_Result (St, "Audio preview error: " & Status_Code'Image (St));
                              end if;
                           else
                              PSX.App.Controller.Free_PCM (PCM);
                           end if;
                        end;

                     when others =>
                        if Req.Preview_Gen = Worker_Mailbox.Latest_Preview_Gen then
                           Publish_Preview ((Kind => Prev_Clear, others => <>), Should_Notify);
                           Worker_Mailbox.Set_Result (Ok, "ISO-9660 file container selected.");
                        end if;
                  end case;
                  Worker_Mailbox.Mark_Idle;
                  if Should_Notify then
                     Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
                     if Notify_Wnd /= Null_Handle then
                        Discard (PostMessageW (Notify_Wnd, WM_APP_PREVIEW_READY, 0, 0));
                     end if;
                  end if;
               end;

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
               Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
               if Notify_Wnd /= Null_Handle then
                  Discard (PostMessageW (Notify_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_Extract_Selected =>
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
               Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
               if Notify_Wnd /= Null_Handle then
                  Discard (PostMessageW (Notify_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_Extract_All =>
               declare
                  Snapshot_Cat : PSX.IO.Index_File.Disc_Catalog;
                  Ok_C, Fail_C : Natural := 0;
               begin
                  Snapshot_Cat.Disc_Path := Req.Disc_Path;
                  Snapshot_Cat.Items     := Req.Items;
                  Opts := Req.Opts;
                  PSX.App.Controller.Extract_All_Media
                    (Disc_Path => To_String (Req.Disc_Path),
                     Catalog   => Snapshot_Cat,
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
               Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
               if Notify_Wnd /= Null_Handle then
                  Discard (PostMessageW (Notify_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_None | Cmd_Quit =>
               Worker_Mailbox.Mark_Idle;
            end case;
            Free_Request (Req);
         exception
            when others =>
               declare
                  Failed_Kind : constant Worker_Command_Kind :=
                    (if Req /= null then Req.Kind else Cmd_None);
               begin
                  Free_Request (Req);
                  Worker_Mailbox.Set_Result (IO_Error, "Operation failed unexpectedly.");
                  Worker_Mailbox.Mark_Idle;
                  Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
                  if Notify_Wnd /= Null_Handle then
                     if Failed_Kind in Cmd_Scan_Disc | Cmd_Load_Index then
                        Discard (PostMessageW (Notify_Wnd, WM_APP_SCAN_DONE, 0, 0));
                     elsif Failed_Kind = Cmd_Preview_Item then
                        Discard (PostMessageW (Notify_Wnd, WM_APP_PREVIEW_READY, 0, 0));
                     else
                        Discard (PostMessageW (Notify_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
                     end if;
                  end if;
               end;
         end;
      end loop;
      Free_Request (Req);
      Worker_Mailbox.Mark_Task_Stopped;
   exception
      when others =>
         Free_Request (Req);
         Worker_Mailbox.Mark_Idle;
         Worker_Mailbox.Mark_Task_Stopped;
   end Background_Worker;

   procedure Set_Text (W : HWND; S : String) is
      W_Buf : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (S);
   begin
      Discard (SetWindowTextW (W, W_Buf (0)'Address));
   end Set_Text;

   function Get_Window_Text (W : HWND) return String is
      Len : constant int := GetWindowTextLengthW (W);
   begin
      if Len <= 0 then
         return "";
      end if;
      declare
         Buf : aliased Win_WCHAR_Array (0 .. Natural (Len)) := (others => WCHAR_Nul);
         Got : constant int := GetWindowTextW (W, Buf (0)'Address, Len + 1);
      begin
         if Got <= 0 then
            return "";
         end if;
         return Wide_To_UTF8 (Buf, Natural (Got));
      end;
   end Get_Window_Text;

   function Is_Checked (W : HWND) return Boolean is
     (W /= Null_Handle and then SendMessageW (W, BM_GETCHECK, 0, 0) = BST_CHECKED);

   function Current_Export_Options return PSX.App.Controller.Export_Options is
      Opts : PSX.App.Controller.Export_Options;
   begin
      Opts.Video_Enh.Deblock          := Is_Checked (Chk_Deblock);
      Opts.Video_Enh.Dering           := Is_Checked (Chk_Dering);
      Opts.Video_Enh.Sharpen          := Is_Checked (Chk_Sharpen);
      Opts.Video_Enh.Aspect_4_3       := Is_Checked (Chk_Aspect_43);
      Opts.Video_Enh.Contrast_CLAHE   := Is_Checked (Chk_CLAHE);
      Opts.Video_Enh.Deband           := Is_Checked (Chk_Deband);
      Opts.Video_Enh.Temporal_Denoise := Is_Checked (Chk_Temporal);
      Opts.Chroma :=
        (if Is_Checked (Chk_Bilinear_C) then PSX.Video.Chroma_Bilinear
         else PSX.Video.Chroma_Nearest);

      if Cmb_Scale /= Null_Handle then
         case Integer (SendMessageW (Cmb_Scale, CB_GETCURSEL, 0, 0)) is
            when 1      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_2x;
            when 2      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_3x;
            when 3      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_4x;
            when others => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_1x;
         end case;
      end if;

      if Cmb_Vid_Fmt /= Null_Handle then
         case Integer (SendMessageW (Cmb_Vid_Fmt, CB_GETCURSEL, 0, 0)) is
            when 1      => Opts.Video_Fmt := PSX.App.Controller.Video_Y4M;
            when 2      => Opts.Video_Fmt := PSX.App.Controller.Video_PNG_Seq;
            when others => Opts.Video_Fmt := PSX.App.Controller.Video_AVI_RGB24;
         end case;
      end if;

      Opts.Audio_Enh.DC_Remove    := Is_Checked (Chk_DC_Remove);
      Opts.Audio_Enh.True_Peak    := Is_Checked (Chk_True_Peak);
      Opts.Audio_Enh.Normalize    := Is_Checked (Chk_Normalize);
      Opts.Audio_Enh.Noise_Shape  := Is_Checked (Chk_Noise_Shp);
      Opts.Audio_Enh.Dither       := Opts.Audio_Enh.Noise_Shape;
      Opts.Audio_Enh.PS1_Gaussian := Is_Checked (Chk_PS1_Gauss);
      Opts.Audio_Enh.Bits_24      := Is_Checked (Chk_WAV24);
      if Cmb_Aud_Rate /= Null_Handle then
         case Integer (SendMessageW (Cmb_Aud_Rate, CB_GETCURSEL, 0, 0)) is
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
      Discard (EnableWindow (Chk_Aspect_43, En_Work));
      Discard (EnableWindow (Chk_CLAHE, En_Work));
      Discard (EnableWindow (Chk_Deband, En_Work));
      Discard (EnableWindow (Chk_Temporal, En_Work));
      Discard (EnableWindow (Chk_Bilinear_C, En_Work));
      Discard (EnableWindow (Cmb_Vid_Fmt, En_Work));
      Discard (EnableWindow (Chk_True_Peak, En_Work));
      Discard (EnableWindow (Chk_Normalize, En_Work));
      Discard (EnableWindow (Chk_Noise_Shp, En_Work));
      Discard (EnableWindow (Chk_PS1_Gauss, En_Work));
      Discard (EnableWindow (Chk_WAV24, En_Work));
   end Set_UI_Busy;

   --  Multi-selection support (LBS_EXTENDEDSEL: Shift+Click range, Ctrl+Click toggle)
   type Index_Array is array (Natural range <>) of int;

   function Selected_Indices return Index_Array is
      Count : constant LRESULT := SendMessageW (List_Items, LB_GETSELCOUNT, 0, 0);
   begin
      if Count <= 0 then
         return (1 .. 0 => 0);
      end if;
      declare
         Buf : Index_Array (0 .. Natural (Count) - 1) := (others => 0);
         Got : constant LRESULT :=
           SendMessageW (List_Items, LB_GETSELITEMS, WPARAM (Count),
                         Addr_To_LPARAM (Buf (0)'Address));
      begin
         if Got <= 0 then
            return (1 .. 0 => 0);
         end if;
         return Buf (0 .. Natural'Min (Buf'Last, Natural (Got) - 1));
      end;
   end Selected_Indices;

   function Selected_Count return Natural is
      Count : constant LRESULT := SendMessageW (List_Items, LB_GETSELCOUNT, 0, 0);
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

      Discard (SendMessageW (List_Items, WM_SETREDRAW, 0, 0));
      Discard (SendMessageW (List_Items, LB_RESETCONTENT, 0, 0));
      for Cat_Idx of Visible_Items loop
         declare
            Label : constant String :=
              PSX.App.Catalog_Filter.Format_List_Entry (Current_Catalog.Items.Element (Cat_Idx));
            W_Lbl : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (Label);
         begin
            Discard (SendMessageW
              (List_Items, LB_ADDSTRING, 0, Addr_To_LPARAM (W_Lbl (0)'Address)));
         end;
      end loop;
      Discard (SendMessageW (List_Items, WM_SETREDRAW, 1, 0));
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
         Discard (SendMessageW (Cmb_Filter, CB_SETCURSEL, 0, 0));
      end if;
      if Edt_Search /= Null_Handle then
         Set_Text (Edt_Search, "");
      end if;
      if Edt_Exclude /= Null_Handle then
         Set_Text (Edt_Exclude, "");
      end if;
      Suppress_Filter_Change := False;
   end Reset_Filters;

   function Default_Out_Dir (Disc_Path : String) return String is
   begin
      if Disc_Path'Length = 0 then
         return "psx_extracted";
      end if;
      declare
         Dir : constant String := Ada.Directories.Containing_Directory (Disc_Path);
      begin
         if Dir'Length = 0 then
            return "psx_extracted";
         else
            return Ada.Directories.Compose (Dir, "psx_extracted");
         end if;
      end;
   exception
      when others =>
         return "psx_extracted";
   end Default_Out_Dir;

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
         Req : Worker_Request_Access := new Worker_Request'
           (Kind        => Cmd_Preview_Item,
            Disc_Path   => Current_Catalog.Disc_Path,
            Out_Dir     => Null_Unbounded_String,
            Item        => It,
            Items       => <>,
            Catalog     => <>,
            Frame_Idx   => Preview_Frame,
            Palette_Idx => Preview_Palette,
            Preview_Gen => 0,
            Opts        => Current_Export_Options);
      begin
         Update_Info_Label (It, Selected_Count);
         Submit_Preview_Worker (Req, Acc);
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
      File_Buf : aliased Win_WCHAR_Array (0 .. 4095) := (others => WCHAR_Nul);
      Flt_Arr  : aliased Win_WCHAR_Array := UTF8_Filter_To_Wide (Filter);
      Tit_W    : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (Title);
      OFN      : aliased OPENFILENAMEW;
      Ok_Res   : BOOL;
   begin
      OFN.lStructSize := OPENFILENAMEW'Size / 8;
      OFN.hwndOwner   := Owner;
      OFN.lpstrFilter := Flt_Arr (0)'Address;
      OFN.lpstrFile   := File_Buf (0)'Address;
      OFN.nMaxFile    := DWORD (File_Buf'Length);
      OFN.lpstrTitle  := Tit_W (0)'Address;
      OFN.Flags       :=
        (if Is_Save then OFN_PATHMUSTEXIST or OFN_OVERWRITEPROMPT or OFN_NOCHANGEDIR
         else OFN_FILEMUSTEXIST or OFN_PATHMUSTEXIST or OFN_NOCHANGEDIR);

      if Is_Save then
         Ok_Res := GetSaveFileNameW (OFN'Access);
      else
         Ok_Res := GetOpenFileNameW (OFN'Access);
      end if;

      if Ok_Res = 0 then
         return "";
      else
         return Wide_To_UTF8 (File_Buf, File_Buf'Length);
      end if;
   end Show_File_Dialog;

   function Scale_Px (Logical_Px : int) return int is
     ((Logical_Px * Current_DPI + 48) / 96);

   function Scale_L (Logical_Px : int) return WIN_LONG is
     (WIN_LONG (Scale_Px (Logical_Px)));

   function Query_Window_DPI (Wnd : HWND) return int is
      type Get_DPI_Fn is access function (W : HWND) return UINT
        with Convention => Stdcall;
      function To_DPI_Fn is new Ada.Unchecked_Conversion (System.Address, Get_DPI_Fn);
      User32_W  : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul ("user32.dll");
      Proc_Name : chars_ptr := New_String ("GetDpiForWindow");
      H_User32  : constant HINSTANCE := GetModuleHandleW (User32_W (0)'Address);
      DPI       : int := 96;
   begin
      if Wnd /= Null_Handle and then H_User32 /= Null_Handle then
         declare
            Addr : constant System.Address := GetProcAddress (H_User32, Proc_Name);
         begin
            if Addr /= System.Null_Address then
               declare
                  Fn : constant Get_DPI_Fn := To_DPI_Fn (Addr);
                  V  : UINT;
               begin
                  if Fn /= null then
                     V := Fn (Wnd);
                     if V >= 72 and then V <= 480 then
                        DPI := int (V);
                     end if;
                  end if;
               end;
            end if;
         end;
      end if;
      Free (Proc_Name);
      if DPI = 96 then
         declare
            DC : constant HDC := GetDC (Wnd);
         begin
            if DC /= Null_Handle then
               declare
                  Cap : constant int := GetDeviceCaps (DC, LOGPIXELSX);
               begin
                  if Cap >= 72 and then Cap <= 480 then
                     DPI := Cap;
                  end if;
               end;
               Discard (ReleaseDC (Wnd, DC));
            end if;
         end;
      end if;
      return int'Max (96, int'Min (384, DPI));
   exception
      when others =>
         Free (Proc_Name);
         return 96;
   end Query_Window_DPI;

   procedure Apply_Font_To_Controls (Font : HGDIOBJ) is
      Controls : constant array (1 .. 39) of HWND :=
        (Btn_Open, Btn_Load_Idx, Btn_Save_Idx, Btn_Ext_One, Btn_Ext_All, Btn_Cancel,
         Lbl_Filter, Cmb_Filter, Lbl_Search, Edt_Search, Btn_Clr_Search,
         Lbl_Exclude, Edt_Exclude, Btn_Clr_Exclude, Lbl_Count, List_Items,
         Btn_Prev, Btn_Next, Btn_Play_Aud, Btn_Stop_Aud,
         Chk_Deblock, Chk_Dering, Chk_Sharpen, Lbl_Scale, Cmb_Scale,
         Chk_DC_Remove, Lbl_Aud_Rate,
         Chk_Aspect_43, Chk_CLAHE, Chk_Deband, Chk_Temporal,
         Chk_Bilinear_C, Lbl_Vid_Fmt, Cmb_Vid_Fmt,
         Chk_True_Peak, Chk_Normalize, Chk_Noise_Shp, Chk_PS1_Gauss, Chk_WAV24);
   begin
      if Font = Null_Handle then
         return;
      end if;
      for H of Controls loop
         if H /= Null_Handle then
            Discard (SendMessageW (H, WM_SETFONT, Addr_To_WPARAM (Font), 1));
         end if;
      end loop;
      if Cmb_Aud_Rate /= Null_Handle then
         Discard (SendMessageW (Cmb_Aud_Rate, WM_SETFONT, Addr_To_WPARAM (Font), 1));
      end if;
      if Lbl_Info /= Null_Handle then
         Discard (SendMessageW (Lbl_Info, WM_SETFONT, Addr_To_WPARAM (Font), 1));
      end if;
      if Lbl_Status /= Null_Handle then
         Discard (SendMessageW (Lbl_Status, WM_SETFONT, Addr_To_WPARAM (Font), 1));
      end if;
   end Apply_Font_To_Controls;

   procedure Rebuild_UI_Font is
      Face     : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul ("Segoe UI");
      Font_H   : constant int := -((9 * Current_DPI + 36) / 72);
      New_Font : constant HFONT := CreateFontW
        (Height         => Font_H,
         Width          => 0,
         Escapement     => 0,
         Orientation    => 0,
         Weight         => FW_NORMAL,
         Italic         => 0,
         Underline      => 0,
         Strike_Out     => 0,
         Char_Set       => DEFAULT_CHARSET,
         Out_Precision  => 0,
         Clip_Precision => 0,
         Quality        => CLEARTYPE_QUALITY,
         Pitch_And_Fam  => 0,
         Face_Name      => Face (0)'Address);
   begin
      if New_Font /= Null_Handle then
         Apply_Font_To_Controls (New_Font);
         if UI_Font /= Null_Handle then
            Discard (DeleteObject (UI_Font));
         end if;
         UI_Font := New_Font;
      else
         Apply_Font_To_Controls (GetStockObject (DEFAULT_GUI_FONT));
      end if;
   end Rebuild_UI_Font;

   function Preview_Rect (Client : RECT) return RECT is
      Left_W : constant WIN_LONG := Scale_L (330);
   begin
      return
        (Left   => Left_W + Scale_L (16),
         Top    => Scale_L (48),
         Right  => WIN_LONG'Max (Left_W + Scale_L (120), Client.Right - Scale_L (12)),
         Bottom => WIN_LONG'Max (Scale_L (160), Client.Bottom - Scale_L (190)));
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
      Left_W : constant int := Scale_Px (330);
      Pad    : constant int := Scale_Px (10);
      Row_H  : constant int := Scale_Px (28);
      Lbl_W  : constant int := Scale_Px (48);
      Edt_X  : constant int := Scale_Px (60);
      Clr_W  : constant int := Scale_Px (26);
      Edt_W  : constant int := Left_W - Scale_Px (80);
   begin
      Discard (GetClientRect (Wnd, R'Access));
      W := int (R.Right - R.Left);
      H := int (R.Bottom - R.Top);

      --  Toolbar row
      Discard (MoveWindow (Btn_Open,     Pad,            Scale_Px (8), Scale_Px (100), Row_H, 1));
      Discard (MoveWindow (Btn_Load_Idx, Scale_Px (116), Scale_Px (8), Scale_Px (78),  Row_H, 1));
      Discard (MoveWindow (Btn_Save_Idx, Scale_Px (200), Scale_Px (8), Scale_Px (78),  Row_H, 1));
      Discard (MoveWindow (Btn_Ext_One,  Scale_Px (284), Scale_Px (8), Scale_Px (152), Row_H, 1));
      Discard (MoveWindow (Btn_Ext_All,  Scale_Px (442), Scale_Px (8), Scale_Px (148), Row_H, 1));
      Discard (MoveWindow (Btn_Cancel,   Scale_Px (596), Scale_Px (8), Scale_Px (76),  Row_H, 1));

      --  Left catalog filter, live search/exclude bars, count, and multi-select listbox
      Discard (MoveWindow (Lbl_Filter,      Pad,   Scale_Px (47),  Lbl_W,                Scale_Px (18),  1));
      Discard (MoveWindow (Cmb_Filter,      Edt_X, Scale_Px (44),  Left_W - Scale_Px (50), Scale_Px (220), 1));
      Discard (MoveWindow (Lbl_Search,      Pad,   Scale_Px (75),  Lbl_W,                Scale_Px (18),  1));
      Discard (MoveWindow (Edt_Search,      Edt_X, Scale_Px (72),  Edt_W,                Scale_Px (22),  1));
      Discard (MoveWindow (Btn_Clr_Search,  Edt_X + Edt_W + Scale_Px (4), Scale_Px (72),  Clr_W, Scale_Px (22), 1));
      Discard (MoveWindow (Lbl_Exclude,     Pad,   Scale_Px (103), Lbl_W,                Scale_Px (18),  1));
      Discard (MoveWindow (Edt_Exclude,     Edt_X, Scale_Px (100), Edt_W,                Scale_Px (22),  1));
      Discard (MoveWindow (Btn_Clr_Exclude, Edt_X + Edt_W + Scale_Px (4), Scale_Px (100), Clr_W, Scale_Px (22), 1));
      Discard (MoveWindow (Lbl_Count,       Pad,   Scale_Px (126), Left_W,               Scale_Px (16),  1));
      Discard (MoveWindow (List_Items,      Pad,   Scale_Px (144), Left_W, int'Max (Scale_Px (100), H - Scale_Px (188)), 1));

      --  Right preview control strip + 3 enhancement toggle rows below canvas
      declare
         Ctrl_Y : constant int := int'Max (Scale_Px (170), H - Scale_Px (182));
         Enh_Y  : constant int := Ctrl_Y + Scale_Px (30);
         Enh2_Y : constant int := Enh_Y + Scale_Px (25);
         Enh3_Y : constant int := Enh2_Y + Scale_Px (25);
         RX     : constant int := Left_W + Scale_Px (16);
         RW     : constant int := int'Max (Scale_Px (200), W - RX - Scale_Px (12));
      begin
         Discard (MoveWindow (Btn_Prev,      RX,                   Ctrl_Y, Scale_Px (92), Scale_Px (26), 1));
         Discard (MoveWindow (Btn_Next,      RX + Scale_Px (98),   Ctrl_Y, Scale_Px (92), Scale_Px (26), 1));
         Discard (MoveWindow (Btn_Play_Aud,  RX + Scale_Px (200),  Ctrl_Y, Scale_Px (92), Scale_Px (26), 1));
         Discard (MoveWindow (Btn_Stop_Aud,  RX + Scale_Px (298),  Ctrl_Y, Scale_Px (92), Scale_Px (26), 1));

         --  Row 1: Core Video Spatial & Format
         Discard (MoveWindow (Chk_Deblock,   RX,                   Enh_Y + Scale_Px (2), Scale_Px (68), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Dering,    RX + Scale_Px (70),   Enh_Y + Scale_Px (2), Scale_Px (62), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Sharpen,   RX + Scale_Px (134),  Enh_Y + Scale_Px (2), Scale_Px (70), Scale_Px (20),  1));
         Discard (MoveWindow (Lbl_Scale,     RX + Scale_Px (208),  Enh_Y + Scale_Px (4), Scale_Px (36), Scale_Px (18),  1));
         Discard (MoveWindow (Cmb_Scale,     RX + Scale_Px (246),  Enh_Y,                Scale_Px (54), Scale_Px (140), 1));
         Discard (MoveWindow (Lbl_Vid_Fmt,   RX + Scale_Px (310),  Enh_Y + Scale_Px (4), Scale_Px (32), Scale_Px (18),  1));
         Discard (MoveWindow (Cmb_Vid_Fmt,   RX + Scale_Px (344),  Enh_Y,                Scale_Px (68), Scale_Px (120), 1));

         --  Row 2: Advanced Video Restoration
         Discard (MoveWindow (Chk_Aspect_43,  RX,                   Enh2_Y + Scale_Px (2), Scale_Px (64), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_CLAHE,      RX + Scale_Px (66),   Enh2_Y + Scale_Px (2), Scale_Px (62), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Deband,     RX + Scale_Px (130),  Enh2_Y + Scale_Px (2), Scale_Px (66), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Temporal,   RX + Scale_Px (198),  Enh2_Y + Scale_Px (2), Scale_Px (74), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Bilinear_C, RX + Scale_Px (274),  Enh2_Y + Scale_Px (2), Scale_Px (102), Scale_Px (20), 1));

         --  Row 3: Audio Mastering & Archival Export
         Discard (MoveWindow (Chk_DC_Remove, RX,                   Enh3_Y + Scale_Px (2), Scale_Px (84), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_True_Peak, RX + Scale_Px (86),   Enh3_Y + Scale_Px (2), Scale_Px (76), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Normalize, RX + Scale_Px (164),  Enh3_Y + Scale_Px (2), Scale_Px (74), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Noise_Shp, RX + Scale_Px (240),  Enh3_Y + Scale_Px (2), Scale_Px (86), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_PS1_Gauss, RX + Scale_Px (328),  Enh3_Y + Scale_Px (2), Scale_Px (72), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_WAV24,     RX + Scale_Px (402),  Enh3_Y + Scale_Px (2), Scale_Px (56), Scale_Px (20),  1));
         Discard (MoveWindow (Lbl_Aud_Rate,  RX + Scale_Px (460),  Enh3_Y + Scale_Px (4), Scale_Px (32), Scale_Px (18),  1));
         Discard (MoveWindow (Cmb_Aud_Rate,  RX + Scale_Px (494),  Enh3_Y,                Scale_Px (76), Scale_Px (120), 1));

         Discard (MoveWindow (Lbl_Info,      RX,                   Enh3_Y + Scale_Px (28), RW, Scale_Px (22), 1));
      end;

      --  Bottom progress bar & status text
      Discard (MoveWindow (Prog_Bar,   Pad,            H - Scale_Px (36), Scale_Px (260), Scale_Px (22), 1));
      Discard (MoveWindow (Lbl_Status, Scale_Px (280), H - Scale_Px (34), int'Max (Scale_Px (200), W - Scale_Px (292)), Scale_Px (20), 1));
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
      W_Cls   : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (Cls);
      W_Txt   : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (Text);
      H       : HWND;
      Menu_ID : constant HMENU := Int_To_HMENU (Interfaces.Unsigned_64 (ID));
   begin
      H := CreateWindowExW
        (Ex_Style, W_Cls (0)'Address, W_Txt (0)'Address, WS_CHILD or WS_VISIBLE or Style,
         0, 0, 100, 24, Parent, Menu_ID, Inst, System.Null_Address);
      if H /= Null_Handle and then Font /= Null_Handle then
         Discard (SendMessageW (H, WM_SETFONT, Addr_To_WPARAM (Font), 1));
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
      Inst : constant HINSTANCE := GetModuleHandleW (System.Null_Address);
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
                  W_Lbl : aliased Win_WCHAR_Array :=
                    UTF8_To_Wide_Nul (PSX.App.Catalog_Filter.Filter_Label (F));
               begin
                  Discard (SendMessageW
                    (Cmb_Filter, CB_ADDSTRING, 0, Addr_To_LPARAM (W_Lbl (0)'Address)));
               end;
            end loop;
            Discard (SendMessageW (Cmb_Filter, CB_SETCURSEL, 0, 0));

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
                  W_S : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (S);
               begin
                  Discard (SendMessageW
                    (H, CB_ADDSTRING, 0, Addr_To_LPARAM (W_S (0)'Address)));
               end Add_Cmb;
            begin
               Add_Cmb (Cmb_Scale, "1x");
               Add_Cmb (Cmb_Scale, "2x");
               Add_Cmb (Cmb_Scale, "3x");
               Add_Cmb (Cmb_Scale, "4x");
               Discard (SendMessageW (Cmb_Scale, CB_SETCURSEL, 0, 0));

               Chk_DC_Remove := Make_Child (Wnd, "BUTTON", "DC/De-click", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DC_REMOVE, Inst, Font);
               Lbl_Aud_Rate  := Make_Child (Wnd, "STATIC", "Rate:", SS_LEFT, 0, ID_LBL_AUD_RATE, Inst, Font);
               Cmb_Aud_Rate  := Make_Child
                 (Wnd, "COMBOBOX", "",
                  CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_VSCROLL or WS_TABSTOP,
                  0, ID_CMB_AUD_RATE, Inst, Font);
               Add_Cmb (Cmb_Aud_Rate, "Native");
               Add_Cmb (Cmb_Aud_Rate, "44.1kHz");
               Add_Cmb (Cmb_Aud_Rate, "48kHz");
               Discard (SendMessageW (Cmb_Aud_Rate, CB_SETCURSEL, 0, 0));

               Chk_Aspect_43  := Make_Child (Wnd, "BUTTON", "4:3 CRT", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_ASPECT_43, Inst, Font);
               Chk_CLAHE      := Make_Child (Wnd, "BUTTON", "CLAHE", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_CLAHE, Inst, Font);
               Chk_Deband     := Make_Child (Wnd, "BUTTON", "Deband", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DEBAND, Inst, Font);
               Chk_Temporal   := Make_Child (Wnd, "BUTTON", "Temporal", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_TEMPORAL, Inst, Font);
               Chk_Bilinear_C := Make_Child (Wnd, "BUTTON", "Smooth Chroma", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_BILINEAR_CH, Inst, Font);
               Lbl_Vid_Fmt    := Make_Child (Wnd, "STATIC", "Fmt:", SS_LEFT, 0, ID_LBL_VID_FMT, Inst, Font);
               Cmb_Vid_Fmt    := Make_Child
                 (Wnd, "COMBOBOX", "",
                  CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_VSCROLL or WS_TABSTOP,
                  0, ID_CMB_VID_FMT, Inst, Font);
               Add_Cmb (Cmb_Vid_Fmt, "AVI");
               Add_Cmb (Cmb_Vid_Fmt, "Y4M");
               Add_Cmb (Cmb_Vid_Fmt, "PNG");
               Discard (SendMessageW (Cmb_Vid_Fmt, CB_SETCURSEL, 0, 0));

               Chk_True_Peak := Make_Child (Wnd, "BUTTON", "Limit -1dB", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_TRUE_PEAK, Inst, Font);
               Chk_Normalize := Make_Child (Wnd, "BUTTON", "Normalize", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_NORMALIZE, Inst, Font);
               Chk_Noise_Shp := Make_Child (Wnd, "BUTTON", "Noise Shape", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_NOISE_SHAPE, Inst, Font);
               Chk_PS1_Gauss := Make_Child (Wnd, "BUTTON", "PS1 Warm", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_PS1_GAUSS, Inst, Font);
               Chk_WAV24     := Make_Child (Wnd, "BUTTON", "24-bit", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_WAV24, Inst, Font);
            end;

            Lbl_Info     := Make_Child (Wnd, "STATIC", "No item selected.", SS_LEFT, 0, ID_INFO_LABEL, Inst, Font);
            Prog_Bar     := Make_Child (Wnd, "msctls_progress32", "", 0, 0, ID_PROGRESS_BAR, Inst, Font);
            Lbl_Status   := Make_Child
              (Wnd, "STATIC",
               "Ready (" & Trim (Positive'Image (PSX.Concurrency.Default_Worker_Count), Both)
               & " worker threads available).",
               SS_LEFT, 0, ID_STATUS_LABEL, Inst, Font);

            Current_DPI := Query_Window_DPI (Wnd);
            Worker_Mailbox.Set_Notify_Wnd (Wnd);
            Rebuild_UI_Font;
            Set_UI_Busy (False);
            Layout_Controls (Wnd);
            PSX.GUI.GIF.Initialize;
            Discard (SetTimer (Wnd, TIMER_PROGRESS_ID, 100, System.Null_Address));
            return 0;

         when WM_DPICHANGED =>
            declare
               New_DPI : constant int := int (W_Param and 16#FFFF#);
               type RECT_Access is access all RECT;
               function To_Rect is new Ada.Unchecked_Conversion (LPARAM, RECT_Access);
               Sugg : constant RECT_Access := To_Rect (L_Param);
            begin
               if New_DPI >= 72 and then New_DPI <= 480 then
                  Current_DPI := New_DPI;
                  Rebuild_UI_Font;
               end if;
               if Sugg /= null then
                  Discard (SetWindowPos
                    (Wnd, Null_Handle,
                     int (Sugg.Left), int (Sugg.Top),
                     int (Sugg.Right - Sugg.Left), int (Sugg.Bottom - Sugg.Top),
                     SWP_NOZORDER or SWP_NOACTIVATE));
               end if;
               Layout_Controls (Wnd);
               Discard (InvalidateRect (Wnd, System.Null_Address, 1));
            end;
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
               begin
                  Discard (GetClientRect (Wnd, Client'Access));
                  if Extracting_Active and then PSX.GUI.GIF.Is_Loaded then
                     PSX.GUI.GIF.Paint_Centered (DC, Preview_Rect (Client));
                  else
                     Paint_UI_Preview (DC, Preview_Rect (Client));
                  end if;
               exception
                  when others =>
                     --  rationale: best-effort paint guard so EndPaint is always called on WM_PAINT
                     null;
               end;
               Discard (EndPaint (Wnd, PS'Access));
            end;
            return 0;

         when WM_TIMER =>
            if W_Param = TIMER_GIF_ID then
               if Extracting_Active and then PSX.GUI.GIF.Is_Loaded then
                  declare
                     Next_Ms : Interfaces.Unsigned_32;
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
                  Discard (SendMessageW (Prog_Bar, PBM_SETRANGE32, 0, 100));
                  Discard (SendMessageW (Prog_Bar, PBM_SETPOS, WPARAM (Pct), 0));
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
                        Clear_UI_Preview;
                        Clear_Preview_Box;
                        Invalidate_Preview (Wnd);
                        declare
                           Req : Worker_Request_Access := new Worker_Request'
                             (Kind      => Cmd_Scan_Disc,
                              Disc_Path => To_Unbounded_String (Path),
                              others    => <>);
                        begin
                           Submit_Worker (Req, Acc);
                           if Acc then
                              Set_UI_Busy (True);
                              Set_Text (Lbl_Status, "Scanning disc (concurrent read-ahead)...");
                           end if;
                        end;
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_LOAD_IDX and then Notify = BN_CLICKED then
                  declare
                     Path : constant String := Show_File_Dialog
                       (Wnd, "PSX Index Files (*.idx)|*.idx|All Files (*.*)|*.*|",
                        "Load Disc Index", False);
                  begin
                     if Path'Length > 0 then
                        PSX.GUI.Audio.Stop_Playback;
                        Clear_UI_Preview;
                        Clear_Preview_Box;
                        Invalidate_Preview (Wnd);
                        declare
                           Req : Worker_Request_Access := new Worker_Request'
                             (Kind      => Cmd_Load_Index,
                              Disc_Path => To_Unbounded_String (Path),
                              others    => <>);
                        begin
                           Submit_Worker (Req, Acc);
                           if Acc then
                              Set_UI_Busy (True);
                              Set_Text (Lbl_Status, "Loading index...");
                           end if;
                        end;
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_SAVE_IDX and then Notify = BN_CLICKED then
                  declare
                     Path : constant String := Show_File_Dialog
                       (Wnd, "PSX Index Files (*.idx)|*.idx|", "Save Disc Index", True);
                  begin
                     if Path'Length > 0 then
                        declare
                           Req : Worker_Request_Access := new Worker_Request'
                             (Kind    => Cmd_Save_Index,
                              Out_Dir => To_Unbounded_String (Path),
                              Catalog => Current_Catalog,
                              others  => <>);
                        begin
                           Submit_Worker (Req, Acc);
                           if Acc then
                              Set_UI_Busy (True);
                              Set_Text (Lbl_Status, "Saving index...");
                           end if;
                        end;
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
                             Default_Out_Dir (To_String (Current_Catalog.Disc_Path));
                        begin
                           if Natural (Chosen.Length) = 1 then
                              declare
                                 Req : Worker_Request_Access := new Worker_Request'
                                   (Kind        => Cmd_Extract_One,
                                    Disc_Path   => Current_Catalog.Disc_Path,
                                    Out_Dir     => To_Unbounded_String (Out_Dir),
                                    Item        => Chosen.First_Element,
                                    Items       => <>,
                                    Catalog     => <>,
                                    Frame_Idx   => Preview_Frame,
                                    Palette_Idx => Preview_Palette,
                                    Preview_Gen => 0,
                                    Opts        => Current_Export_Options);
                              begin
                                 Submit_Worker (Req, Acc);
                                 if Acc then
                                    Set_UI_Busy (True);
                                    Start_Extracting_Animation (Wnd);
                                    Set_Text (Lbl_Status, "Extracting item...");
                                 end if;
                              end;
                           else
                              declare
                                 Req : Worker_Request_Access := new Worker_Request'
                                   (Kind        => Cmd_Extract_Selected,
                                    Disc_Path   => Current_Catalog.Disc_Path,
                                    Out_Dir     => To_Unbounded_String (Out_Dir),
                                    Item        => <>,
                                    Items       => Chosen,
                                    Catalog     => <>,
                                    Frame_Idx   => 0,
                                    Palette_Idx => 0,
                                    Preview_Gen => 0,
                                    Opts        => Current_Export_Options);
                              begin
                                 Submit_Worker (Req, Acc);
                                 if Acc then
                                    Set_UI_Busy (True);
                                    Start_Extracting_Animation (Wnd);
                                    Set_Text
                                      (Lbl_Status,
                                       "Extracting "
                                       & Trim (Natural'Image (Natural (Chosen.Length)), Both)
                                       & " selected items...");
                                 end if;
                              end;
                           end if;
                        end;
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_EXTRACT_ALL and then Notify = BN_CLICKED then
                  if not Current_Catalog.Items.Is_Empty then
                     declare
                        Out_Dir : constant String :=
                          Default_Out_Dir (To_String (Current_Catalog.Disc_Path));
                        Req : Worker_Request_Access := new Worker_Request'
                          (Kind      => Cmd_Extract_All,
                           Disc_Path => Current_Catalog.Disc_Path,
                           Out_Dir   => To_Unbounded_String (Out_Dir),
                           Items     => Current_Catalog.Items,
                           Opts      => Current_Export_Options,
                           others    => <>);
                     begin
                        Submit_Worker (Req, Acc);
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
                        Sel : constant LRESULT := SendMessageW (Cmb_Filter, CB_GETCURSEL, 0, 0);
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
                       Integer (SendMessageW (List_Items, LB_GETCARETINDEX, 0, 0));
                     Active_Row : Integer := -1;
                     New_Cat    : Integer := -1;
                  begin
                     Update_Selection_UI;
                     if Caret >= 0
                       and then Caret < Integer (Visible_Items.Length)
                       and then SendMessageW (List_Items, LB_GETSEL, WPARAM (Caret), 0) > 0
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
                          and then Preview_Palette + 1 < UI_Pal_Cnt
                        then
                           Preview_Palette := Preview_Palette + 1;
                           Request_Selected_Preview;
                        end if;
                     end;
                  end if;

               elsif Ctrl_ID = ID_BTN_PLAY_AUD and then Notify = BN_CLICKED then
                  if UI_Aud_PCM /= null and then UI_Aud_Cnt > 0 then
                     PSX.GUI.Audio.Play_PCM_Async (UI_Aud_Rate, UI_Aud_Ch, UI_Aud_PCM.all, UI_Aud_Cnt);
                  end if;

               elsif Ctrl_ID = ID_BTN_STOP_AUD and then Notify = BN_CLICKED then
                  PSX.GUI.Audio.Stop_Playback;

               elsif (Ctrl_ID in ID_CHK_DEBLOCK | ID_CHK_DERING | ID_CHK_SHARPEN
                               | ID_CHK_ASPECT_43 | ID_CHK_CLAHE | ID_CHK_DEBAND
                               | ID_CHK_BILINEAR_CH | ID_CHK_DC_REMOVE
                               | ID_CHK_TRUE_PEAK | ID_CHK_NORMALIZE
                               | ID_CHK_NOISE_SHAPE | ID_CHK_PS1_GAUSS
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
                                            | ID_CHK_SHARPEN | ID_CHK_ASPECT_43
                                            | ID_CHK_CLAHE | ID_CHK_DEBAND
                                            | ID_CHK_BILINEAR_CH | ID_CMB_SCALE
                        then
                           Request_Selected_Preview;
                        elsif It.Kind in PSX.Index.Kind_Audio_XA | PSX.Index.Kind_Audio_CDDA
                          and then Ctrl_ID in ID_CHK_DC_REMOVE | ID_CHK_TRUE_PEAK
                                            | ID_CHK_NORMALIZE | ID_CHK_NOISE_SHAPE
                                            | ID_CHK_PS1_GAUSS | ID_CMB_AUD_RATE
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
               New_Cat : Disc_Catalog_Access := null;
               St      : Status_Code;
               Txt     : Status_Message_Buf;
               Len     : Natural;
            begin
               Worker_Mailbox.Take_Scan_Result_Raw (New_Cat, St, Txt, Len);
               if St = Ok and then New_Cat /= null then
                  Current_Catalog := New_Cat.all;
                  Free_Catalog (New_Cat);
                  Reset_Filters;
                  Populate_List;
                  Clear_UI_Preview;
                  Invalidate_Preview (Wnd);
                  Set_Text (Lbl_Info, "No item selected.");
               else
                  Free_Catalog (New_Cat);
                  if St /= Ok then
                     Current_Catalog.Items.Clear;
                  end if;
               end if;
               Discard (SendMessageW (Prog_Bar, PBM_SETPOS, 100, 0));
               Set_UI_Busy (False);
               Set_Text (Lbl_Status, Txt (1 .. Len));
            end;
            return 0;

         when WM_APP_PREVIEW_READY =>
            declare
               St   : Status_Code;
               Txt  : Status_Message_Buf;
               Len  : Natural;
               Item : Preview_Payload;
               Got  : Boolean;
            begin
               Worker_Mailbox.Get_Result (St, Txt, Len);
               Preview_Box.Take (Item, Got);
               if Got then
                  Clear_UI_Preview;
                  case Item.Kind is
                     when Prev_Image =>
                        UI_Img_W    := Item.Img_W;
                        UI_Img_H    := Item.Img_H;
                        UI_Pal_Cnt  := Item.Pal_Cnt;
                        UI_Img_BGRA := Item.Img_BGRA;
                     when Prev_Audio =>
                        UI_Aud_Rate := Item.Aud_Rate;
                        UI_Aud_Ch   := Item.Aud_Ch;
                        UI_Aud_PCM  := Item.Aud_PCM;
                        UI_Aud_Cnt  := Item.Aud_Cnt;
                     when Prev_None | Prev_Clear =>
                        null;
                  end case;
               end if;
               Set_Text (Lbl_Status, Txt (1 .. Len));
               Discard (InvalidateRect (Wnd, System.Null_Address, 1));
            end;
            return 0;

         when WM_APP_EXTRACT_DONE =>
            declare
               St  : Status_Code;
               Txt : Status_Message_Buf;
               Len : Natural;
            begin
               Worker_Mailbox.Get_Result (St, Txt, Len);
               Discard (SendMessageW (Prog_Bar, PBM_SETPOS, 100, 0));
               Set_UI_Busy (False);
               Stop_Extracting_Animation (Wnd);
               Set_Text (Lbl_Status, Txt (1 .. Len));
            end;
            return 0;

         when WM_CLOSE =>
            Discard (KillTimer (Wnd, TIMER_GIF_ID));
            Discard (KillTimer (Wnd, TIMER_PROGRESS_ID));
            Cancel_Flag.Request_Cancel;
            Worker_Mailbox.Set_Notify_Wnd (Null_Handle);
            PSX.GUI.Audio.Shutdown;
            Shutdown_Worker_Mailbox;
            return DefWindowProcW (Wnd, Msg, W_Param, L_Param);

         when WM_DESTROY =>
            PSX.GUI.GIF.Shutdown;
            Clear_Preview_Box;
            Clear_UI_Preview;
            if UI_Font /= Null_Handle then
               Discard (DeleteObject (UI_Font));
               UI_Font := Null_Handle;
            end if;
            PostQuitMessage (0);
            return 0;

         when others =>
            return DefWindowProcW (Wnd, Msg, W_Param, L_Param);
      end case;
   exception
      when others =>
         --  Never let Ada exceptions unwind across the Win32 Stdcall C-ABI callback boundary.
         return 0;
   end Main_Wnd_Proc;

   --  Register Per-Monitor V2 DPI awareness before CreateWindowExW so Windows DWM
   --  never bitmap-blurs UI controls or pixel-exact TIM/STR previews on 1440p/4K displays.
   procedure Enable_High_DPI is
      type Set_DPI_Ctx_Fn is access function (Ctx : Interfaces.Integer_64) return BOOL
        with Convention => Stdcall;
      function To_Fn is new Ada.Unchecked_Conversion (System.Address, Set_DPI_Ctx_Fn);
      User32_W  : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul ("user32.dll");
      Proc_Name : chars_ptr := New_String ("SetProcessDpiAwarenessContext");
      H_User32  : constant HINSTANCE := GetModuleHandleW (User32_W (0)'Address);
      Fn_Addr   : System.Address := System.Null_Address;
      Done      : Boolean := False;
   begin
      if H_User32 /= Null_Handle then
         Fn_Addr := GetProcAddress (H_User32, Proc_Name);
         if Fn_Addr /= System.Null_Address then
            declare
               Fn : constant Set_DPI_Ctx_Fn := To_Fn (Fn_Addr);
            begin
               if Fn /= null then
                  --  DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 = (HANDLE)(-4)
                  Done := Fn (-4) /= 0;
               end if;
            end;
         end if;
      end if;
      Free (Proc_Name);
      if not Done then
         Discard (SetProcessDPIAware);
      end if;
   exception
      when others =>
         Free (Proc_Name);
   end Enable_High_DPI;

   function Run_Main_Window return Integer is
      Inst     : constant HINSTANCE := GetModuleHandleW (System.Null_Address);
      Cls_W    : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul ("PSXAudioVideoMainWnd");
      Title_W  : aliased Win_WCHAR_Array :=
        UTF8_To_Wide_Nul ("PSX-Audio-Video (Ada/SPARK PlayStation 1 Converter)");
      ICC      : aliased INITCOMMONCONTROLSEX_Rec := (dwSize => 8, dwICC => 16#0000_00FF#);
      WC       : aliased WNDCLASSEXW;
      M        : aliased MSG;
      Atom     : WORD;
   begin
      Enable_High_DPI;
      Discard (InitCommonControlsEx (ICC'Access));

      WC :=
        (cbSize        => WNDCLASSEXW'Size / 8,
         style         => CS_HREDRAW or CS_VREDRAW,
         lpfnWndProc   => Main_Wnd_Proc'Access,
         cbClsExtra    => 0,
         cbWndExtra    => 0,
         hInstance     => Inst,
         hIcon         => Null_Handle,
         hCursor       => LoadCursorW (Null_Handle, 32512), -- IDC_ARROW
         hbrBackground => GetSysColorBrush (COLOR_BTNFACE),
         lpszMenuName  => System.Null_Address,
         lpszClassName => Cls_W (0)'Address,
         hIconSm       => Null_Handle);

      Atom := RegisterClassExW (WC'Access);
      if Atom = 0 then
         PSX.GUI.Audio.Shutdown;
         Shutdown_Worker_Mailbox;
         return 1;
      end if;

      Current_DPI := Query_Window_DPI (Null_Handle);
      Main_Wnd := CreateWindowExW
        (0, Cls_W (0)'Address, Title_W (0)'Address, WS_OVERLAPPEDWINDOW,
         CW_USEDEFAULT, CW_USEDEFAULT, Scale_Px (980), Scale_Px (640),
         Null_Handle, Null_Handle, Inst, System.Null_Address);

      if Main_Wnd = Null_Handle then
         PSX.GUI.Audio.Shutdown;
         Shutdown_Worker_Mailbox;
         return 1;
      end if;

      Discard (ShowWindow (Main_Wnd, SW_SHOW));
      Discard (UpdateWindow (Main_Wnd));

      while GetMessageW (M'Access, Null_Handle, 0, 0) > 0 loop
         Discard (TranslateMessage (M'Access));
         Discard (DispatchMessageW (M'Access));
      end loop;

      return Integer (M.w_Param and 16#7FFF_FFFF#);
   exception
      when others =>
         Cancel_Flag.Request_Cancel;
         Worker_Mailbox.Set_Notify_Wnd (Null_Handle);
         PSX.GUI.Audio.Shutdown;
         Shutdown_Worker_Mailbox;
         return 1;
   end Run_Main_Window;

end PSX.GUI.Window;
