with Interfaces;
with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings; use Interfaces.C.Strings;
with System;
with Ada.Command_Line;
with Ada.Real_Time;
with Ada.Characters.Handling;
with Ada.Environment_Variables;
with Ada.Text_IO;
with Ada.Unchecked_Conversion;
with Ada.Unchecked_Deallocation;
with Ada.Strings; use Ada.Strings;
with Ada.Strings.Fixed; use Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Directories;
with Ada.IO_Exceptions;
with PSX.Audio;
with PSX.Audio.Enhance;
with PSX.Image;
with PSX.Video;
with PSX.Video.Enhance;
with PSX.Video.Variants;
with PSX.Index;
with PSX.IO.Disc;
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
   use type PSX.Image.Alpha_Mode;
   use type PSX.App.Catalog_Filter.File_Type_Filter;
   use type PSX.App.Controller.Standalone_Media_Kind;
   use type PSX.App.Controller.Image_Output_Format;
   use type PSX.App.Controller.PCM_Array_Access;
   use type PSX.IO.Files.Byte_Array_Access;

   function Int_To_HMENU   is new Ada.Unchecked_Conversion (Interfaces.Unsigned_64, HMENU);
   function Addr_To_LPARAM is new Ada.Unchecked_Conversion (System.Address, LPARAM);
   function Addr_To_WPARAM is new Ada.Unchecked_Conversion (System.Address, WPARAM);
   function WPARAM_To_HDROP is new Ada.Unchecked_Conversion (WPARAM, HDROP);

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

   procedure Discard (X : HINSTANCE) is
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
   ID_LBL_PRESET      : constant := 107;
   ID_CMB_PRESET      : constant := 108;
   ID_LBL_OUTDIR      : constant := 109;
   ID_EDT_OUTDIR      : constant := 110;
   ID_BTN_BROWSE_OUT  : constant := 111;
   ID_BTN_OPEN_OUT    : constant := 112;
   ID_CHK_TREE        : constant := 113;
   ID_CHK_SKIP_EXIST  : constant := 114;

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
   ID_TRK_TIMELINE    : constant := 305;
   ID_LBL_TIMECODE    : constant := 306;
   ID_LBL_ALPHA       : constant := 307;
   ID_CMB_ALPHA       : constant := 308;
   ID_CHK_ALL_PALS    : constant := 309;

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
   ID_CHK_LINEAR      : constant := 331;
   ID_LBL_SCALER      : constant := 332;
   ID_CMB_SCALER      : constant := 333;
   ID_LBL_IMG_FMT     : constant := 334;
   ID_CMB_IMG_FMT     : constant := 335;
   ID_CHK_DE_EMPH     : constant := 336;

   ID_INFO_LABEL      : constant := 401;
   ID_STATUS_LABEL    : constant := 402;
   ID_PROGRESS_BAR    : constant := 403;

   --  Custom WM_APP notifications posted from background Ada worker task -> UI thread
   WM_APP_SCAN_DONE     : constant UINT := WM_APP + 1;
   WM_APP_PREVIEW_READY : constant UINT := WM_APP + 2;
   WM_APP_EXTRACT_DONE  : constant UINT := WM_APP + 3;
   WM_APP_AUTO_OPEN     : constant UINT := WM_APP + 4;

   TIMER_PROGRESS_ID    : constant Interfaces.Unsigned_64 := 1;
   TIMER_GIF_ID         : constant Interfaces.Unsigned_64 := 2;
   TIMER_VIDEO_ID       : constant Interfaces.Unsigned_64 := 3;
   TIMER_VID_PREP_ID    : constant Interfaces.Unsigned_64 := 4;

   Extracting_Active    : Boolean := False;
   Video_Playing        : Boolean := False;
   Video_Prepared       : Boolean := False;
   User_Dragging_Thumb  : Boolean := False;
   Play_Start_Time      : Ada.Real_Time.Time := Ada.Real_Time.Time_First;
   Play_Base_Frame      : Natural := 0;
   Last_Requested_Frame : Integer := -1;
   Last_Gif_Delay_Ms    : Interfaces.Unsigned_32 := 100;
   Current_DPI          : int := 96;
   UI_Font              : HFONT := Null_Handle;
   Suppress_Option_Evt  : Boolean := False;
   Out_Dir_Customized   : Boolean := False;

   --  UI Handles
   Main_Wnd        : HWND := Null_Handle;
   Btn_Open        : HWND := Null_Handle;
   Btn_Load_Idx    : HWND := Null_Handle;
   Btn_Save_Idx    : HWND := Null_Handle;
   Btn_Ext_One     : HWND := Null_Handle;
   Btn_Ext_All     : HWND := Null_Handle;
   Btn_Cancel      : HWND := Null_Handle;
   Lbl_Preset      : HWND := Null_Handle;
   Cmb_Preset      : HWND := Null_Handle;
   Lbl_Out_Dir     : HWND := Null_Handle;
   Edt_Out_Dir     : HWND := Null_Handle;
   Btn_Browse_Out  : HWND := Null_Handle;
   Btn_Open_Out    : HWND := Null_Handle;
   Chk_Tree        : HWND := Null_Handle;
   Chk_Skip_Exist  : HWND := Null_Handle;

   List_Items      : HWND := Null_Handle;
   Lbl_Filter      : HWND := Null_Handle;
   Cmb_Filter      : HWND := Null_Handle;
   Lbl_Search      : HWND := Null_Handle;
   Edt_Search      : HWND := Null_Handle;
   Btn_Clr_Search  : HWND := Null_Handle;
   Lbl_Exclude     : HWND := Null_Handle;
   Edt_Exclude     : HWND := Null_Handle;
   Btn_Clr_Exclude : HWND := Null_Handle;
   Lbl_Count       : HWND := Null_Handle;

   Trk_Timeline    : HWND := Null_Handle;
   Lbl_Timecode    : HWND := Null_Handle;
   Btn_Prev        : HWND := Null_Handle;
   Btn_Next        : HWND := Null_Handle;
   Btn_Play_Aud    : HWND := Null_Handle;
   Btn_Stop_Aud    : HWND := Null_Handle;
   Lbl_Alpha       : HWND := Null_Handle;
   Cmb_Alpha       : HWND := Null_Handle;
   Chk_All_Pals    : HWND := Null_Handle;

   Chk_Deblock     : HWND := Null_Handle;
   Chk_Dering      : HWND := Null_Handle;
   Chk_Sharpen     : HWND := Null_Handle;
   Lbl_Scale       : HWND := Null_Handle;
   Cmb_Scale       : HWND := Null_Handle;
   Lbl_Scaler      : HWND := Null_Handle;
   Cmb_Scaler      : HWND := Null_Handle;
   Chk_Linear      : HWND := Null_Handle;
   Lbl_Vid_Fmt     : HWND := Null_Handle;
   Cmb_Vid_Fmt     : HWND := Null_Handle;
   Lbl_Img_Fmt     : HWND := Null_Handle;
   Cmb_Img_Fmt     : HWND := Null_Handle;

   Chk_Aspect_43   : HWND := Null_Handle;
   Chk_CLAHE       : HWND := Null_Handle;
   Chk_Deband      : HWND := Null_Handle;
   Chk_Temporal    : HWND := Null_Handle;
   Chk_Bilinear_C  : HWND := Null_Handle;

   Chk_DC_Remove   : HWND := Null_Handle;
   Chk_True_Peak   : HWND := Null_Handle;
   Chk_Normalize   : HWND := Null_Handle;
   Chk_Noise_Shp   : HWND := Null_Handle;
   Chk_PS1_Gauss   : HWND := Null_Handle;
   Chk_De_Emph     : HWND := Null_Handle;
   Chk_WAV24       : HWND := Null_Handle;
   Lbl_Aud_Rate    : HWND := Null_Handle;
   Cmb_Aud_Rate    : HWND := Null_Handle;

   Lbl_Info        : HWND := Null_Handle;
   Lbl_Status      : HWND := Null_Handle;
   Prog_Bar        : HWND := Null_Handle;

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
   Preview_Frame_Total    : Natural := 0;
   Preview_Palette        : Natural := 0;
   Standalone_Mode        : Boolean := False;
   Standalone_Path        : Unbounded_String := Null_Unbounded_String;
   Standalone_Kind        : PSX.App.Controller.Standalone_Media_Kind :=
     PSX.App.Controller.Standalone_Unknown;

   --  UI-thread-only decoded preview buffers (GDI / WinMM playback stay off protected locks)
   UI_Img_W    : Natural := 0;
   UI_Img_H    : Natural := 0;
   UI_Pal_Cnt  : Positive := 1;
   UI_Img_BGRA : PSX.IO.Files.Byte_Array_Access := null;

   UI_Aud_Rate   : PSX.Audio.Sample_Rate_Hz := 37800;
   UI_Aud_Ch     : PSX.Audio.Channel_Count  := 2;
   UI_Aud_Frames : Natural := 0;
   UI_Aud_Pos    : Natural := 0;

   function Format_MMSS (Frames : Natural; Rate : PSX.Audio.Sample_Rate_Hz) return String is
      Total_S : constant Natural := Frames / Natural (Rate);
      Mins    : constant Natural := Total_S / 60;
      Secs    : constant Natural := Total_S mod 60;
      M_Str   : constant String  := Trim (Natural'Image (Mins), Both);
      S_Raw   : constant String  := Trim (Natural'Image (Secs), Both);
      S_Str   : constant String  := (if S_Raw'Length = 1 then "0" & S_Raw else S_Raw);
   begin
      return M_Str & ":" & S_Str;
   end Format_MMSS;

   procedure Clear_UI_Preview (Keep_Audio : Boolean := False) is
   begin
      PSX.IO.Files.Free_Bytes (UI_Img_BGRA);
      UI_Img_W   := 0;
      UI_Img_H   := 0;
      UI_Pal_Cnt := 1;
      if not Keep_Audio then
         PSX.GUI.Audio.Clear_Loaded;
         UI_Aud_Frames := 0;
         UI_Aud_Pos    := 0;
      end if;
   end Clear_UI_Preview;

   procedure Paint_UI_Preview (DC : HDC; R : RECT) is
      Bg_Br : constant HBRUSH := GetSysColorBrush (COLOR_BTNFACE);
      Area  : aliased RECT := R;
   begin
      if UI_Img_BGRA /= null and then UI_Img_W > 0 and then UI_Img_H > 0 then
         Discard (FillRect (DC, Area'Access, Bg_Br));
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
      elsif UI_Aud_Frames = 0 and then PSX.GUI.GIF.Is_Idle_Loaded then
         PSX.GUI.GIF.Paint_Idle_Centered (DC, R);
      else
         Discard (FillRect (DC, Area'Access, Bg_Br));
         declare
            Msg : constant String :=
              (if UI_Aud_Frames > 0 then
                 "Audio loaded (" & Trim (Natural'Image (UI_Aud_Rate), Both)
                 & " Hz, " & Trim (Natural'Image (UI_Aud_Ch), Both) & " ch, "
                 & Format_MMSS (UI_Aud_Frames, UI_Aud_Rate) & ") - Press Play or Space"
               else
                 "Open or drag-and-drop a PS1 disc (.BIN/.CUE/.ISO/.MDF/.ECM) or media file (.TIM/.VAG/.STR/.XA/.BS).");
            W_Msg : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (Msg);
         begin
            Discard (SetBkMode (DC, TRANSPARENT));
            Discard (TextOutW (DC, int (R.Left) + 16, int (R.Top) + 24, W_Msg (0)'Address, int (W_Msg'Length - 1)));
         end;
      end if;
   end Paint_UI_Preview;

   --  Lightweight protected handoff mailbox from Background_Worker -> UI thread.
   type Preview_Payload_Kind is
     (Prev_None, Prev_Clear, Prev_Image, Prev_Audio, Prev_Video_Ready);

   type Preview_Payload is record
      Kind        : Preview_Payload_Kind := Prev_None;
      Item_Gen    : Natural := 0;
      Img_W       : Natural := 0;
      Img_H       : Natural := 0;
      Pal_Cnt     : Positive := 1;
      Frame_Total : Natural := 0;
      Img_BGRA    : PSX.IO.Files.Byte_Array_Access := null;
      Has_Audio   : Boolean := False;
      Keep_Audio  : Boolean := False;
      Aud_Rate    : PSX.Audio.Sample_Rate_Hz := 37800;
      Aud_Ch      : PSX.Audio.Channel_Count  := 2;
      Aud_Frames  : Natural := 0;
      SA_Kind     : PSX.App.Controller.Standalone_Media_Kind :=
        PSX.App.Controller.Standalone_Unknown;
   end record;

   protected Preview_Box is
      procedure Swap_Pending
        (Item          : Preview_Payload;
         Old_Img       : out PSX.IO.Files.Byte_Array_Access;
         Should_Notify : out Boolean);
      procedure Take (Item : out Preview_Payload; Has_Item : out Boolean);
      procedure Detach_All (Old_Img : out PSX.IO.Files.Byte_Array_Access);
   private
      Pending        : Preview_Payload;
      Notify_Pending : Boolean := False;
   end Preview_Box;

   protected body Preview_Box is
      procedure Swap_Pending
        (Item          : Preview_Payload;
         Old_Img       : out PSX.IO.Files.Byte_Array_Access;
         Should_Notify : out Boolean)
      is
      begin
         if Item.Kind = Prev_Video_Ready
           and then Pending.Kind = Prev_Image
           and then Item.Item_Gen = Pending.Item_Gen
         then
            --  Merge Phase 2 index/audio metadata into an unconsumed Phase 1 frame
            --  for the same Item_Gen so Frame 1 is never overwritten.
            Old_Img             := null;
            Pending.Frame_Total := Item.Frame_Total;
            Pending.Has_Audio   := Item.Has_Audio;
            Pending.Aud_Rate    := Item.Aud_Rate;
            Pending.Aud_Ch      := Item.Aud_Ch;
            Pending.Aud_Frames  := Item.Aud_Frames;
         else
            Old_Img := Pending.Img_BGRA;
            Pending := Item;
         end if;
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

      procedure Detach_All (Old_Img : out PSX.IO.Files.Byte_Array_Access) is
      begin
         Old_Img        := Pending.Img_BGRA;
         Pending        := (others => <>);
         Notify_Pending := False;
      end Detach_All;
   end Preview_Box;

   procedure Publish_Preview (Item : Preview_Payload; Should_Notify : out Boolean) is
      Old_Img : PSX.IO.Files.Byte_Array_Access := null;
   begin
      Preview_Box.Swap_Pending (Item, Old_Img, Should_Notify);
      PSX.IO.Files.Free_Bytes (Old_Img);
   end Publish_Preview;

   procedure Clear_Preview_Box is
      Old_Img : PSX.IO.Files.Byte_Array_Access := null;
   begin
      Preview_Box.Detach_All (Old_Img);
      PSX.IO.Files.Free_Bytes (Old_Img);
   end Clear_Preview_Box;

   --  Background worker task queue (keeps Win32 message loop 100% responsive!)
   type Worker_Command_Kind is
     (Cmd_None,
      Cmd_Scan_Disc,
      Cmd_Load_Index,
      Cmd_Save_Index,
      Cmd_Preview_Item,
      Cmd_Prepare_Video,
      Cmd_Preview_Standalone,
      Cmd_Convert_Standalone,
      Cmd_Extract_One,
      Cmd_Extract_Selected,
      Cmd_Extract_All,
      Cmd_Quit);

   type Worker_Request is record
      Kind        : Worker_Command_Kind := Cmd_None;
      Disc_Path   : Unbounded_String := Null_Unbounded_String;
      Out_Dir     : Unbounded_String := Null_Unbounded_String;
      Parent_Path : Unbounded_String := Null_Unbounded_String;
      Item        : PSX.Index.Disc_Item;
      Items       : PSX.IO.Index_File.Item_Vectors.Vector;
      Catalog     : PSX.IO.Index_File.Disc_Catalog;
      Frame_Idx   : Natural := 0;
      Palette_Idx : Natural := 0;
      Item_Gen    : Natural := 0;
      Load_Audio  : Boolean := False;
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
        (Req           : in out Worker_Request_Access;
         Bump_Item_Gen : Boolean;
         Old_Prev      : out Worker_Request_Access;
         Accepted      : out Boolean);
      function Latest_Item_Gen return Natural;
      procedure Request_Quit_Raw
        (Old_Req  : out Worker_Request_Access;
         Old_Prev : out Worker_Request_Access;
         Old_Cat  : out Disc_Catalog_Access);
      procedure Mark_Task_Stopped;
      entry Wait_Stopped;
      function Is_Busy return Boolean;
      function Is_Preview_Busy return Boolean;
      function Is_Quitting return Boolean;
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
      Heavy_Busy   : Boolean := False;
      Prev_Busy    : Boolean := False;
      Quit_Flag    : Boolean := False;
      Task_Stopped : Boolean := False;
      Item_Gen_Seq : Natural := 0;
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
         if Heavy_Busy or else Has_Req or else Quit_Flag or else Req = null then
            Accepted := False;
            return;
         end if;
         Item_Gen_Seq := Item_Gen_Seq + 1;
         Old_Prev     := Pending_Prev;
         Pending_Prev := null;
         Has_Prev     := False;
         Pending      := Req;
         Req          := null;
         Has_Req      := True;
         Accepted     := True;
      end Submit_Raw;

      procedure Submit_Preview_Raw
        (Req           : in out Worker_Request_Access;
         Bump_Item_Gen : Boolean;
         Old_Prev      : out Worker_Request_Access;
         Accepted      : out Boolean)
      is
      begin
         Old_Prev := null;
         if Quit_Flag or else Heavy_Busy or else Has_Req or else Req = null then
            Accepted := False;
            return;
         end if;
         if Bump_Item_Gen then
            Item_Gen_Seq := Item_Gen_Seq + 1;
         end if;
         Old_Prev              := Pending_Prev;
         Pending_Prev          := Req;
         Req                   := null;
         Pending_Prev.Item_Gen := Item_Gen_Seq;
         Has_Prev              := True;
         Accepted              := True;
      end Submit_Preview_Raw;

      function Latest_Item_Gen return Natural is (Item_Gen_Seq);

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

      function Is_Busy return Boolean is (Heavy_Busy or else Has_Req);

      function Is_Preview_Busy return Boolean is (Prev_Busy or else Has_Prev);

      function Is_Quitting return Boolean is (Quit_Flag);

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
            Req        := Pending;
            Pending    := null;
            Has_Req    := False;
            Heavy_Busy := True;
            Prev_Busy  := False;
         else
            Req          := Pending_Prev;
            Pending_Prev := null;
            Has_Prev     := False;
            Prev_Busy    := True;
         end if;
      end Wait_Request;

      procedure Mark_Idle is
      begin
         Heavy_Busy := False;
         Prev_Busy  := False;
      end Mark_Idle;
   end Worker_Mailbox;

   procedure Submit_Worker (Req : in out Worker_Request_Access; Accepted : out Boolean) is
      Old_Prev : Worker_Request_Access := null;
   begin
      Worker_Mailbox.Submit_Raw (Req, Old_Prev, Accepted);
      Free_Request (Old_Prev);
      Free_Request (Req);
   end Submit_Worker;

   procedure Submit_Preview_Worker
     (Req           : in out Worker_Request_Access;
      Bump_Item_Gen : Boolean;
      Accepted      : out Boolean)
   is
      Old_Prev : Worker_Request_Access := null;
   begin
      Worker_Mailbox.Submit_Preview_Raw (Req, Bump_Item_Gen, Old_Prev, Accepted);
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

   --  Convert RGBA to BGRA, compositing transparent pixels over an 8x8 checkerboard
   --  when Composite_Alpha is True so TIM transparency is immediately visible.
   function RGBA_To_BGRA
     (RGBA            : Byte_Array;
      W, H            : Natural;
      Composite_Alpha : Boolean := True) return PSX.IO.Files.Byte_Array_Access
   is
      Out_Buf : constant PSX.IO.Files.Byte_Array_Access :=
        new Byte_Array (0 .. W * H * 4 - 1);
   begin
      for Y in 0 .. H - 1 loop
         for X in 0 .. W - 1 loop
            declare
               P   : constant Natural := (Y * W + X) * 4;
               R_V : constant Natural := Natural (RGBA (P));
               G_V : constant Natural := Natural (RGBA (P + 1));
               B_V : constant Natural := Natural (RGBA (P + 2));
               A_V : constant Natural := Natural (RGBA (P + 3));
            begin
               if Composite_Alpha and then A_V < 255 then
                  declare
                     Tile : constant Natural := ((X / 8) + (Y / 8)) mod 2;
                     Bg   : constant Natural := (if Tile = 0 then 204 else 153);
                     Inv  : constant Natural := 255 - A_V;
                  begin
                     Out_Buf (P)     := U8 ((B_V * A_V + Bg * Inv + 127) / 255);
                     Out_Buf (P + 1) := U8 ((G_V * A_V + Bg * Inv + 127) / 255);
                     Out_Buf (P + 2) := U8 ((R_V * A_V + Bg * Inv + 127) / 255);
                     Out_Buf (P + 3) := 255;
                  end;
               else
                  Out_Buf (P)     := U8 (B_V);
                  Out_Buf (P + 1) := U8 (G_V);
                  Out_Buf (P + 2) := U8 (R_V);
                  Out_Buf (P + 3) := 255;
               end if;
            end;
         end loop;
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

   --  Worker-private active Item_Gen used by library-level abort callback during bulk indexing.
   Active_Preview_Gen : Natural := 0;

   function Is_Active_Preview_Stale return Boolean is
     (Worker_Mailbox.Is_Quitting
      or else Worker_Mailbox.Latest_Item_Gen /= Active_Preview_Gen);

   --  Dedicated background Ada task executing disc scans, .idx I/O, parallel extractions & previews
   task Background_Worker;
   task body Background_Worker is
      Req             : Worker_Request_Access := null;
      St              : Status_Code;
      Opts            : PSX.App.Controller.Export_Options;
      Notify_Wnd      : HWND;
      --  Worker-private O(1) video frame sector cache and persistent disc handle
      --  (never shared across tasks; avoids open/close + ECM re-indexing every frame).
      Cached_Vid_Path  : Unbounded_String := Null_Unbounded_String;
      Cached_Vid_Idx   : PSX.App.Controller.Video_Frame_Index;
      Cached_Disc      : PSX.IO.Disc.Disc_Reader;
      Cached_Disc_Path : Unbounded_String := Null_Unbounded_String;

      procedure Close_Cached_Disc is
      begin
         if PSX.IO.Disc.Is_Open (Cached_Disc) then
            PSX.IO.Disc.Close (Cached_Disc);
         end if;
         Cached_Disc_Path := Null_Unbounded_String;
      end Close_Cached_Disc;
   begin
      loop
         Worker_Mailbox.Wait_Request (Req);
         exit when Req = null or else Req.Kind = Cmd_Quit;

         Cancel_Flag.Reset;
         begin
            case Req.Kind is
            when Cmd_Scan_Disc =>
               Close_Cached_Disc;
               Cached_Vid_Idx.Frame_Sectors.Clear;
               Cached_Vid_Idx.Item_ID := 0;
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
                        Trunc_Note : constant String :=
                          (if Scan_Cat.Truncated_Items > 0 then
                             " [truncated +" & Trim (Natural'Image (Scan_Cat.Truncated_Items), Both) & "]"
                           else "");
                     begin
                        Publish_Scan_Result
                          (Scan_Cat, Ok, "Scan complete (" & Count_Img
                           & " items found" & Trunc_Note & ", "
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
               Close_Cached_Disc;
               Cached_Vid_Idx.Frame_Sectors.Clear;
               Cached_Vid_Idx.Item_ID := 0;
               declare
                  Load_Cat : Disc_Catalog_Access := new PSX.IO.Index_File.Disc_Catalog;
                  Idx_Path : constant String := To_String (Req.Disc_Path);
               begin
                  PSX.IO.Index_File.Load_Index (Idx_Path, Load_Cat.all, St);
                  if St = Ok then
                     declare
                        Disc_P : constant String := To_String (Load_Cat.Disc_Path);
                        Note   : constant String :=
                          (if Disc_P'Length > 0 and then not Ada.Directories.Exists (Disc_P)
                           then " (warning: disc file not found at " & Disc_P & ")"
                           else "");
                     begin
                        Publish_Scan_Result (Load_Cat, Ok, "Loaded index: " & Idx_Path & Note);
                     end;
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
                  Active_Preview_Gen := Req.Item_Gen;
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
                              Req.Opts.Alpha, W, H, Pals, RGBA, St);
                           if Req.Item_Gen = Worker_Mailbox.Latest_Item_Gen then
                              if St = Ok and then RGBA /= null and then W > 0 and then H > 0 then
                                 BGRA := RGBA_To_BGRA
                                   (RGBA.all, W, H,
                                    Composite_Alpha => (Req.Opts.Alpha /= PSX.Image.Alpha_Opaque));
                                 Publish_Preview
                                   ((Kind => Prev_Image, Item_Gen => Req.Item_Gen,
                                     Img_W => W, Img_H => H,
                                     Pal_Cnt => Pals, Img_BGRA => BGRA, others => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result
                                   (Ok, "TIM Preview " & Trim (Natural'Image (W), Both) & "x"
                                    & Trim (Natural'Image (H), Both)
                                    & " (Palette " & Trim (Natural'Image (Req.Palette_Idx + 1), Both)
                                    & "/" & Trim (Positive'Image (Pals), Both) & ")");
                              else
                                 Publish_Preview
                                   ((Kind => Prev_Clear, Item_Gen => Req.Item_Gen, others => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result (St, "TIM decode error: " & Status_Code'Image (St));
                              end if;
                           end if;
                           PSX.IO.Files.Free_Bytes (RGBA);
                        end;

                     when PSX.Index.Kind_Video_STR =>
                        declare
                           W, H        : Natural := 0;
                           RGB         : PSX.IO.Files.Byte_Array_Access := null;
                           BGRA        : PSX.IO.Files.Byte_Array_Access := null;
                           Open_St     : Status_Code := Ok;
                           Tot_Frms    : Natural := Natural'Max (1, Req.Item.Frame_Count);
                           Has_Index   : constant Boolean :=
                             Cached_Vid_Idx.Item_ID = Req.Item.ID
                             and then Cached_Vid_Path = Req.Disc_Path
                             and then not Cached_Vid_Idx.Frame_Sectors.Is_Empty;
                        begin
                           if not PSX.IO.Disc.Is_Open (Cached_Disc)
                             or else Cached_Disc_Path /= Req.Disc_Path
                           then
                              Close_Cached_Disc;
                              PSX.IO.Disc.Open (Cached_Disc, To_String (Req.Disc_Path), Open_St);
                              if Open_St = Ok then
                                 Cached_Disc_Path := Req.Disc_Path;
                              end if;
                           end if;

                           --  Phase 1 only: decode and display the single requested frame immediately
                           --  (~10 ms on Frame 1). Background seek-index + audio loading is deferred
                           --  to Cmd_Prepare_Video after a short settle delay so rapid video switching
                           --  never triggers full-video disc scans or 32 MB audio heap churn.
                           if Open_St /= Ok or else not PSX.IO.Disc.Is_Open (Cached_Disc) then
                              St := Open_St;
                           elsif Has_Index then
                              Tot_Frms := Natural (Cached_Vid_Idx.Frame_Sectors.Length);
                              declare
                                 F_Idx : constant Natural :=
                                   Natural'Min (Req.Frame_Idx, Tot_Frms - 1);
                              begin
                                 PSX.App.Controller.Preview_Video_Frame_At_Sector_With_Disc
                                   (Cached_Disc, Req.Item,
                                    Cached_Vid_Idx.Frame_Sectors.Element (F_Idx),
                                    Req.Opts.Chroma, W, H, RGB, St, Req.Opts.Video_Enh);
                              end;
                           elsif Req.Frame_Idx = 0 then
                              PSX.App.Controller.Preview_Video_Frame_At_Sector_With_Disc
                                (Cached_Disc, Req.Item, Req.Item.Start_Sector,
                                 Req.Opts.Chroma, W, H, RGB, St, Req.Opts.Video_Enh);
                           else
                              PSX.App.Controller.Preview_Video_Frame_From_Disc
                                (To_String (Req.Disc_Path), Req.Item, Req.Frame_Idx,
                                 Req.Opts.Chroma, W, H, RGB, St, Req.Opts.Video_Enh);
                           end if;

                           if not Is_Active_Preview_Stale then
                              if St = Ok and then RGB /= null and then W > 0 and then H > 0 then
                                 BGRA := RGB_To_BGRA (RGB.all, W, H);
                                 Publish_Preview
                                   ((Kind        => Prev_Image,
                                     Item_Gen    => Req.Item_Gen,
                                     Img_W       => W,
                                     Img_H       => H,
                                     Pal_Cnt     => 1,
                                     Frame_Total => Tot_Frms,
                                     Img_BGRA    => BGRA,
                                     Has_Audio   => False,
                                     Keep_Audio  => not Req.Load_Audio,
                                     others      => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result
                                   (Ok, "Video " & PSX.Video.Variants.Variant_Short_Name (Req.Item.Variant)
                                    & " Frame " & Trim (Natural'Image (Req.Frame_Idx + 1), Both)
                                    & "/" & Trim (Natural'Image (Tot_Frms), Both)
                                    & " (" & Trim (Natural'Image (W), Both) & "x"
                                    & Trim (Natural'Image (H), Both) & ")");
                              else
                                 Publish_Preview
                                   ((Kind => Prev_Clear, Item_Gen => Req.Item_Gen, others => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result (St, "Video frame decode: " & Status_Code'Image (St));
                              end if;
                           end if;
                           PSX.IO.Files.Free_Bytes (RGB);
                        end;

                     when PSX.Index.Kind_Audio_XA
                        | PSX.Index.Kind_Audio_CDDA
                        | PSX.Index.Kind_Audio_SPU =>
                        declare
                           Rate   : PSX.Audio.Sample_Rate_Hz;
                           Ch     : PSX.Audio.Channel_Count;
                           PCM    : PSX.App.Controller.PCM_Array_Access := null;
                           Cnt    : Natural;
                           Raw    : PSX.IO.Files.Byte_Array_Access := null;
                           Frames : Natural := 0;
                        begin
                           PSX.App.Controller.Preview_Audio_From_Disc
                             (To_String (Req.Disc_Path), Req.Item, Rate, Ch, PCM, Cnt, St,
                              Req.Opts.Audio_Enh);
                           if St = Ok and then PCM /= null and then Cnt > 0 then
                              Raw := PSX.GUI.Audio.Serialize_PCM16_Buffer
                                (PCM.all, Cnt, Should_Abort => Is_Active_Preview_Stale'Access);
                              Frames := Cnt / Positive (Ch);
                           end if;
                           PSX.App.Controller.Free_PCM (PCM);
                           if Req.Item_Gen = Worker_Mailbox.Latest_Item_Gen then
                              if St = Ok and then Raw /= null and then Frames > 0 then
                                 PSX.GUI.Audio.Load_PCM_Bytes (Rate, Ch, Raw);
                                 Publish_Preview
                                   ((Kind => Prev_Audio, Item_Gen => Req.Item_Gen, Has_Audio => True,
                                     Aud_Rate => Rate, Aud_Ch => Ch,
                                     Aud_Frames => Frames, others => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result
                                   (Ok, (if Req.Item.Kind = PSX.Index.Kind_Audio_CDDA then "CD-DA Audio ready ("
                                         elsif Req.Item.Kind = PSX.Index.Kind_Audio_SPU then "SPU VAG Audio ready ("
                                         else "XA Audio ready (")
                                    & Trim (Natural'Image (Rate), Both) & " Hz, "
                                    & Trim (Natural'Image (Ch), Both) & "ch)");
                              else
                                 PSX.IO.Files.Free_Bytes (Raw);
                                 Publish_Preview
                                   ((Kind => Prev_Clear, Item_Gen => Req.Item_Gen, others => <>),
                                    Should_Notify);
                                 Worker_Mailbox.Set_Result (St, "Audio preview error: " & Status_Code'Image (St));
                              end if;
                           else
                              PSX.IO.Files.Free_Bytes (Raw);
                           end if;
                        end;

                     when others =>
                        if Req.Item_Gen = Worker_Mailbox.Latest_Item_Gen then
                           Publish_Preview
                             ((Kind => Prev_Clear, Item_Gen => Req.Item_Gen, others => <>),
                              Should_Notify);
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

            when Cmd_Prepare_Video =>
               --  Deferred Phase 2: single-pass bulk frame index + interleaved audio load,
               --  cancellable within ~1-3 ms if the user switches items or closes the window.
               declare
                  Should_Notify : Boolean := False;
                  V_Rate        : PSX.Audio.Sample_Rate_Hz := 37800;
                  V_Ch          : PSX.Audio.Channel_Count := 2;
                  V_PCM         : PSX.App.Controller.PCM_Array_Access := null;
                  V_Cnt         : Natural := 0;
                  V_Frames      : Natural := 0;
                  V_Raw         : PSX.IO.Files.Byte_Array_Access := null;
                  Open_St       : Status_Code := Ok;
                  Aux_St        : Status_Code := Ok;
                  Tot_Frms      : Natural := Natural'Max (1, Req.Item.Frame_Count);
               begin
                  Active_Preview_Gen := Req.Item_Gen;
                  if not Is_Active_Preview_Stale then
                     if not PSX.IO.Disc.Is_Open (Cached_Disc)
                       or else Cached_Disc_Path /= Req.Disc_Path
                     then
                        Close_Cached_Disc;
                        PSX.IO.Disc.Open (Cached_Disc, To_String (Req.Disc_Path), Open_St);
                        if Open_St = Ok then
                           Cached_Disc_Path := Req.Disc_Path;
                        end if;
                     end if;

                     if Open_St = Ok and then PSX.IO.Disc.Is_Open (Cached_Disc) then
                        PSX.App.Controller.Index_And_Decode_Video_Audio_With_Disc
                          (D            => Cached_Disc,
                           Item         => Req.Item,
                           Index        => Cached_Vid_Idx,
                           Sample_Rate  => V_Rate,
                           Channels     => V_Ch,
                           PCM_Out      => V_PCM,
                           Sample_Count => V_Cnt,
                           Status       => Aux_St,
                           Enhance      => Req.Opts.Audio_Enh,
                           Should_Abort => Is_Active_Preview_Stale'Access);
                        if Aux_St = Ok and then not Is_Active_Preview_Stale then
                           Cached_Vid_Path := Req.Disc_Path;
                           if not Cached_Vid_Idx.Frame_Sectors.Is_Empty then
                              Tot_Frms := Natural (Cached_Vid_Idx.Frame_Sectors.Length);
                           end if;
                           if V_PCM /= null and then V_Cnt > 0 then
                              V_Raw := PSX.GUI.Audio.Serialize_PCM16_Buffer
                                (V_PCM.all, V_Cnt, Should_Abort => Is_Active_Preview_Stale'Access);
                              V_Frames := V_Cnt / Positive (V_Ch);
                           end if;
                           PSX.App.Controller.Free_PCM (V_PCM);

                           if not Is_Active_Preview_Stale then
                              if V_Raw /= null and then V_Frames > 0 then
                                 PSX.GUI.Audio.Load_PCM_Bytes (V_Rate, V_Ch, V_Raw);
                              else
                                 PSX.IO.Files.Free_Bytes (V_Raw);
                                 V_Frames := 0;
                              end if;
                              Publish_Preview
                                ((Kind        => Prev_Video_Ready,
                                  Item_Gen    => Req.Item_Gen,
                                  Frame_Total => Tot_Frms,
                                  Has_Audio   => (V_Frames > 0),
                                  Keep_Audio  => True,
                                  Aud_Rate    => V_Rate,
                                  Aud_Ch      => V_Ch,
                                  Aud_Frames  => V_Frames,
                                  others      => <>),
                                 Should_Notify);
                              Worker_Mailbox.Set_Result
                                (Ok, "Video " & PSX.Video.Variants.Variant_Short_Name (Req.Item.Variant)
                                 & " ready (" & Trim (Natural'Image (Tot_Frms), Both) & " frames"
                                 & (if V_Frames > 0 then ", audio ready)" else ")"));
                           else
                              PSX.IO.Files.Free_Bytes (V_Raw);
                           end if;
                        else
                           PSX.App.Controller.Free_PCM (V_PCM);
                           if Aux_St /= Ok then
                              Cached_Vid_Idx.Frame_Sectors.Clear;
                              Cached_Vid_Idx.Item_ID := 0;
                              if Aux_St /= Cancelled and then not Is_Active_Preview_Stale then
                                 --  Do not leave Play permanently disabled on non-cancelled prepare error.
                                 Publish_Preview
                                   ((Kind        => Prev_Video_Ready,
                                     Item_Gen    => Req.Item_Gen,
                                     Frame_Total => Tot_Frms,
                                     Has_Audio   => False,
                                     Keep_Audio  => True,
                                     others      => <>),
                                    Should_Notify);
                              end if;
                           end if;
                        end if;
                     end if;
                  end if;
                  Worker_Mailbox.Mark_Idle;
                  if Should_Notify then
                     Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
                     if Notify_Wnd /= Null_Handle then
                        Discard (PostMessageW (Notify_Wnd, WM_APP_PREVIEW_READY, 0, 0));
                     end if;
                  end if;
               end;

            when Cmd_Preview_Standalone =>
               declare
                  Should_Notify : Boolean := False;
                  M_Kind : PSX.App.Controller.Standalone_Media_Kind;
                  W, H   : Natural;
                  Pals   : Positive;
                  RGBA   : PSX.IO.Files.Byte_Array_Access := null;
                  BGRA   : PSX.IO.Files.Byte_Array_Access := null;
                  Rate   : PSX.Audio.Sample_Rate_Hz;
                  Ch     : PSX.Audio.Channel_Count;
                  PCM    : PSX.App.Controller.PCM_Array_Access := null;
                  Cnt    : Natural;
                  Raw    : PSX.IO.Files.Byte_Array_Access := null;
                  Frames : Natural := 0;
               begin
                  PSX.App.Controller.Preview_Standalone_File
                    (File_Path    => To_String (Req.Disc_Path),
                     Palette_Idx  => Req.Palette_Idx,
                     Alpha        => Req.Opts.Alpha,
                     Chroma       => Req.Opts.Chroma,
                     Video_Enh    => Req.Opts.Video_Enh,
                     Audio_Enh    => Req.Opts.Audio_Enh,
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
                  if St = Ok and then PCM /= null and then Cnt > 0 then
                     Raw    := PSX.GUI.Audio.Serialize_PCM16_Buffer (PCM.all, Cnt);
                     Frames := Cnt / Positive (Ch);
                  end if;
                  PSX.App.Controller.Free_PCM (PCM);
                  if Req.Item_Gen = Worker_Mailbox.Latest_Item_Gen then
                     if St = Ok and then RGBA /= null and then W > 0 and then H > 0 then
                        PSX.IO.Files.Free_Bytes (Raw);
                        BGRA := RGBA_To_BGRA
                          (RGBA.all, W, H,
                           Composite_Alpha =>
                             (M_Kind = PSX.App.Controller.Standalone_Image_TIM
                              and then Req.Opts.Alpha /= PSX.Image.Alpha_Opaque));
                        Publish_Preview
                          ((Kind => Prev_Image, Item_Gen => Req.Item_Gen,
                            Img_W => W, Img_H => H,
                            Pal_Cnt => Pals, Img_BGRA => BGRA, SA_Kind => M_Kind, others => <>),
                           Should_Notify);
                        Worker_Mailbox.Set_Result
                          (Ok, "Standalone " & Ada.Directories.Simple_Name (To_String (Req.Disc_Path))
                           & " (" & Trim (Natural'Image (W), Both) & "x" & Trim (Natural'Image (H), Both)
                           & (if M_Kind = PSX.App.Controller.Standalone_Image_TIM then
                                ", Palette " & Trim (Natural'Image (Req.Palette_Idx + 1), Both)
                                & "/" & Trim (Positive'Image (Pals), Both)
                              else "") & ")");
                     elsif St = Ok and then Raw /= null and then Frames > 0 then
                        PSX.GUI.Audio.Load_PCM_Bytes (Rate, Ch, Raw);
                        Publish_Preview
                          ((Kind => Prev_Audio, Item_Gen => Req.Item_Gen, Has_Audio => True,
                            Aud_Rate => Rate, Aud_Ch => Ch,
                            Aud_Frames => Frames, SA_Kind => M_Kind, others => <>),
                           Should_Notify);
                        Worker_Mailbox.Set_Result
                          (Ok, "Standalone VAG " & Ada.Directories.Simple_Name (To_String (Req.Disc_Path))
                           & " (" & Trim (Natural'Image (Rate), Both) & " Hz)");
                     else
                        PSX.IO.Files.Free_Bytes (Raw);
                        Publish_Preview
                          ((Kind => Prev_Clear, Item_Gen => Req.Item_Gen, others => <>),
                           Should_Notify);
                        Worker_Mailbox.Set_Result (St, "Standalone preview failed: " & Status_Code'Image (St));
                     end if;
                  else
                     PSX.IO.Files.Free_Bytes (Raw);
                  end if;
                  PSX.IO.Files.Free_Bytes (RGBA);
                  Worker_Mailbox.Mark_Idle;
                  if Should_Notify then
                     Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
                     if Notify_Wnd /= Null_Handle then
                        Discard (PostMessageW (Notify_Wnd, WM_APP_PREVIEW_READY, 0, 0));
                     end if;
                  end if;
               end;

            when Cmd_Convert_Standalone =>
               Close_Cached_Disc;
               Opts := Req.Opts;
               Opts.Palette_Idx := Req.Palette_Idx;
               declare
                  In_P  : constant String := To_String (Req.Disc_Path);
                  Out_D : constant String := To_String (Req.Out_Dir);
                  Stem  : constant String := Ada.Directories.Base_Name (In_P);
                  Ext   : constant String :=
                    (if Standalone_Kind = PSX.App.Controller.Standalone_Audio_VAG then ".wav"
                     elsif Opts.Image_Fmt = PSX.App.Controller.Image_BMP then ".bmp"
                     else ".png");
                  Dest  : constant String :=
                    (if Out_D'Length > 0 then Ada.Directories.Compose (Out_D, Stem & Ext)
                     else Stem & Ext);
               begin
                  if Out_D'Length > 0 and then not Ada.Directories.Exists (Out_D) then
                     Ada.Directories.Create_Path (Out_D);
                  end if;
                  PSX.App.Controller.Convert_Standalone
                    (In_P, Dest, Opts, Cancel_Flag'Access, Progress_Mon'Access, St);
                  Worker_Mailbox.Set_Result
                    (St, (if St = Ok then "Converted standalone file -> " & Dest
                          else "Convert ended: " & Status_Code'Image (St)));
               end;
               Worker_Mailbox.Mark_Idle;
               Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
               if Notify_Wnd /= Null_Handle then
                  Discard (PostMessageW (Notify_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_Extract_One =>
               Close_Cached_Disc;
               Opts := Req.Opts;
               Opts.Palette_Idx := Req.Palette_Idx;
               PSX.App.Controller.Extract_Item
                 (Disc_Path   => To_String (Req.Disc_Path),
                  Item        => Req.Item,
                  Out_Dir     => To_String (Req.Out_Dir),
                  Opts        => Opts,
                  Cancel      => Cancel_Flag'Access,
                  Progress    => Progress_Mon'Access,
                  Status      => St,
                  Parent_Path => To_String (Req.Parent_Path));
               Worker_Mailbox.Set_Result
                 (St, (if St = Ok then "Extracted item to " & To_String (Req.Out_Dir)
                       else "Extract ended: " & Status_Code'Image (St)));
               Worker_Mailbox.Mark_Idle;
               Notify_Wnd := Worker_Mailbox.Get_Notify_Wnd;
               if Notify_Wnd /= Null_Handle then
                  Discard (PostMessageW (Notify_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
               end if;

            when Cmd_Extract_Selected =>
               Close_Cached_Disc;
               declare
                  Media_Cat    : PSX.IO.Index_File.Disc_Catalog;
                  Ok_C, Fail_C : Natural := 0;
                  M_Ok, M_Fail : Natural := 0;
                  Sub_St       : Status_Code := Ok;
                  Total        : constant Natural := Natural (Req.Items.Length);

                  function Is_Batch_Media (It : PSX.Index.Disc_Item) return Boolean is
                    (It.Kind in PSX.Index.Kind_Image_TIM | PSX.Index.Kind_Audio_XA
                              | PSX.Index.Kind_Audio_SPU | PSX.Index.Kind_Audio_CDDA
                              | PSX.Index.Kind_Video_STR);
               begin
                  St := Ok;
                  Opts := Req.Opts;
                  Opts.Palette_Idx := 0;
                  Media_Cat.Disc_Path := Req.Disc_Path;
                  if Opts.Preserve_Tree then
                     for It of Req.Catalog.Items loop
                        if It.Kind = PSX.Index.Kind_ISO_File then
                           Media_Cat.Items.Append (It);
                        end if;
                     end loop;
                  end if;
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
                     & Trim (Natural'Image (Total), Both) & " items ("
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
               Close_Cached_Disc;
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
                     elsif Failed_Kind in Cmd_Preview_Item | Cmd_Prepare_Video | Cmd_Preview_Standalone then
                        Discard (PostMessageW (Notify_Wnd, WM_APP_PREVIEW_READY, 0, 0));
                     else
                        Discard (PostMessageW (Notify_Wnd, WM_APP_EXTRACT_DONE, 0, 0));
                     end if;
                  end if;
               end;
         end;
      end loop;
      Close_Cached_Disc;
      Free_Request (Req);
      Worker_Mailbox.Mark_Task_Stopped;
   exception
      when others =>
         Close_Cached_Disc;
         Free_Request (Req);
         Worker_Mailbox.Mark_Idle;
         Worker_Mailbox.Mark_Task_Stopped;
   end Background_Worker;

   procedure Set_Text (W : HWND; S : String) is
      W_Buf : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (S);
   begin
      if W /= Null_Handle then
         Discard (SetWindowTextW (W, W_Buf (0)'Address));
      end if;
   end Set_Text;

   function Get_Window_Text (W : HWND) return String is
      Len : constant int := (if W /= Null_Handle then GetWindowTextLengthW (W) else 0);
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

   procedure Set_Checked (W : HWND; Val : Boolean) is
   begin
      if W /= Null_Handle then
         Discard (SendMessageW (W, BM_SETCHECK, (if Val then 1 else 0), 0));
      end if;
   end Set_Checked;

   function Get_Combo_Sel (W : HWND) return Integer is
     (if W /= Null_Handle then Integer (SendMessageW (W, CB_GETCURSEL, 0, 0)) else 0);

   procedure Set_Combo_Sel (W : HWND; Idx : Natural) is
   begin
      if W /= Null_Handle then
         Discard (SendMessageW (W, CB_SETCURSEL, WPARAM (Idx), 0));
      end if;
   end Set_Combo_Sel;

   function Current_Export_Options return PSX.App.Controller.Export_Options is
      Opts : PSX.App.Controller.Export_Options;
   begin
      Opts.Video_Enh.Deblock          := Is_Checked (Chk_Deblock);
      Opts.Video_Enh.Dering           := Is_Checked (Chk_Dering);
      Opts.Video_Enh.Sharpen          := Is_Checked (Chk_Sharpen);
      Opts.Video_Enh.Linear_Light     := Is_Checked (Chk_Linear);
      Opts.Video_Enh.Aspect_4_3       := Is_Checked (Chk_Aspect_43);
      Opts.Video_Enh.Contrast_CLAHE   := Is_Checked (Chk_CLAHE);
      Opts.Video_Enh.Deband           := Is_Checked (Chk_Deband);
      Opts.Video_Enh.Temporal_Denoise := Is_Checked (Chk_Temporal);
      Opts.Chroma :=
        (if Is_Checked (Chk_Bilinear_C) then PSX.Video.Chroma_Bilinear
         else PSX.Video.Chroma_Nearest);

      case Get_Combo_Sel (Cmb_Scale) is
         when 1      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_2x;
         when 2      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_3x;
         when 3      => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_4x;
         when others => Opts.Video_Enh.Scale := PSX.Video.Enhance.Scale_1x;
      end case;

      case Get_Combo_Sel (Cmb_Scaler) is
         when 1      => Opts.Video_Enh.Scaler := PSX.Video.Enhance.Kernel_Catmull_Rom;
         when others => Opts.Video_Enh.Scaler := PSX.Video.Enhance.Kernel_Lanczos3;
      end case;

      case Get_Combo_Sel (Cmb_Vid_Fmt) is
         when 1      => Opts.Video_Fmt := PSX.App.Controller.Video_Y4M;
         when 2      => Opts.Video_Fmt := PSX.App.Controller.Video_PNG_Seq;
         when 3      => Opts.Video_Fmt := PSX.App.Controller.Video_BMP_Seq;
         when others => Opts.Video_Fmt := PSX.App.Controller.Video_AVI_RGB24;
      end case;

      case Get_Combo_Sel (Cmb_Img_Fmt) is
         when 1      => Opts.Image_Fmt := PSX.App.Controller.Image_BMP;
         when others => Opts.Image_Fmt := PSX.App.Controller.Image_PNG;
      end case;

      case Get_Combo_Sel (Cmb_Alpha) is
         when 1      => Opts.Alpha := PSX.Image.Alpha_Opaque;
         when 2      => Opts.Alpha := PSX.Image.Alpha_STP_Only;
         when others => Opts.Alpha := PSX.Image.Alpha_PSX_Transparency;
      end case;

      Opts.All_Palettes  := Is_Checked (Chk_All_Pals);
      Opts.Preserve_Tree := Is_Checked (Chk_Tree);
      Opts.Skip_Existing := Is_Checked (Chk_Skip_Exist);

      Opts.Audio_Enh.DC_Remove    := Is_Checked (Chk_DC_Remove);
      Opts.Audio_Enh.True_Peak    := Is_Checked (Chk_True_Peak);
      Opts.Audio_Enh.Normalize    := Is_Checked (Chk_Normalize);
      Opts.Audio_Enh.Noise_Shape  := Is_Checked (Chk_Noise_Shp);
      Opts.Audio_Enh.Dither       := Opts.Audio_Enh.Noise_Shape;
      Opts.Audio_Enh.PS1_Gaussian := Is_Checked (Chk_PS1_Gauss);
      Opts.Audio_Enh.De_Emphasis  := Is_Checked (Chk_De_Emph);
      Opts.Audio_Enh.Bits_24      := Is_Checked (Chk_WAV24);

      case Get_Combo_Sel (Cmb_Aud_Rate) is
         when 1      => Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_44100;
         when 2      => Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_48000;
         when others => Opts.Audio_Enh.Target_Rate := PSX.Audio.Enhance.Rate_Native;
      end case;

      return Opts;
   end Current_Export_Options;

   procedure Apply_Preset (Preset_Idx : Integer) is
   begin
      Suppress_Option_Evt := True;
      case Preset_Idx is
         when 1 => -- Archival Raw
            Set_Checked (Chk_Deblock, False);    Set_Checked (Chk_Dering, False);
            Set_Checked (Chk_Sharpen, False);    Set_Checked (Chk_Linear, False);
            Set_Checked (Chk_Aspect_43, False);  Set_Checked (Chk_CLAHE, False);
            Set_Checked (Chk_Deband, False);     Set_Checked (Chk_Temporal, False);
            Set_Checked (Chk_Bilinear_C, False); Set_Combo_Sel (Cmb_Scale, 0);
            Set_Combo_Sel (Cmb_Scaler, 0);       Set_Combo_Sel (Cmb_Vid_Fmt, 0);
            Set_Checked (Chk_DC_Remove, False);  Set_Checked (Chk_True_Peak, False);
            Set_Checked (Chk_Normalize, False);  Set_Checked (Chk_Noise_Shp, False);
            Set_Checked (Chk_PS1_Gauss, False);  Set_Checked (Chk_De_Emph, False);
            Set_Checked (Chk_WAV24, False);      Set_Combo_Sel (Cmb_Aud_Rate, 0);
         when 2 => -- 4:3 CRT Authentic
            Set_Checked (Chk_Deblock, True);     Set_Checked (Chk_Dering, False);
            Set_Checked (Chk_Sharpen, False);    Set_Checked (Chk_Linear, True);
            Set_Checked (Chk_Aspect_43, True);   Set_Checked (Chk_CLAHE, False);
            Set_Checked (Chk_Deband, True);      Set_Checked (Chk_Temporal, False);
            Set_Checked (Chk_Bilinear_C, True);  Set_Combo_Sel (Cmb_Scale, 1);
            Set_Combo_Sel (Cmb_Scaler, 0);
            Set_Checked (Chk_DC_Remove, True);   Set_Checked (Chk_True_Peak, True);
            Set_Checked (Chk_Normalize, False);  Set_Checked (Chk_Noise_Shp, True);
            Set_Checked (Chk_PS1_Gauss, True);   Set_Combo_Sel (Cmb_Aud_Rate, 1);
         when 3 => -- Clean 2x Upscale
            Set_Checked (Chk_Deblock, True);     Set_Checked (Chk_Dering, True);
            Set_Checked (Chk_Sharpen, True);     Set_Checked (Chk_Linear, True);
            Set_Checked (Chk_Aspect_43, True);   Set_Checked (Chk_CLAHE, False);
            Set_Checked (Chk_Deband, True);      Set_Checked (Chk_Temporal, True);
            Set_Checked (Chk_Bilinear_C, True);  Set_Combo_Sel (Cmb_Scale, 1);
            Set_Combo_Sel (Cmb_Scaler, 0);
            Set_Checked (Chk_DC_Remove, True);   Set_Checked (Chk_True_Peak, True);
            Set_Checked (Chk_Normalize, True);   Set_Checked (Chk_Noise_Shp, True);
            Set_Checked (Chk_PS1_Gauss, False);  Set_Combo_Sel (Cmb_Aud_Rate, 2);
         when 4 => -- Broadcast Audio (-16 LUFS 24-bit 48kHz)
            Set_Checked (Chk_DC_Remove, True);   Set_Checked (Chk_True_Peak, True);
            Set_Checked (Chk_Normalize, True);   Set_Checked (Chk_Noise_Shp, False);
            Set_Checked (Chk_PS1_Gauss, False);  Set_Checked (Chk_WAV24, True);
            Set_Combo_Sel (Cmb_Aud_Rate, 2);
         when others =>
            null;
      end case;
      Suppress_Option_Evt := False;
   end Apply_Preset;

   function Settings_File_Path return String is
      Base : constant String := Ada.Environment_Variables.Value ("LOCALAPPDATA", "");
   begin
      if Base'Length = 0 then
         return "";
      end if;
      return Ada.Directories.Compose
        (Ada.Directories.Compose (Base, "PSX-Audio-Video"), "settings.ini");
   exception
      when others =>
         return "";
   end Settings_File_Path;

   procedure Save_Settings is
      Path : constant String := Settings_File_Path;
      F    : Ada.Text_IO.File_Type;

      procedure Put_Bool (K : String; V : Boolean) is
      begin
         Ada.Text_IO.Put_Line (F, K & "=" & (if V then "1" else "0"));
      end Put_Bool;

      procedure Put_Int (K : String; V : Integer) is
      begin
         Ada.Text_IO.Put_Line (F, K & "=" & Trim (Integer'Image (V), Both));
      end Put_Int;
   begin
      if Path'Length = 0 then
         return;
      end if;
      declare
         Dir : constant String := Ada.Directories.Containing_Directory (Path);
      begin
         if Dir'Length > 0 and then not Ada.Directories.Exists (Dir) then
            Ada.Directories.Create_Path (Dir);
         end if;
      end;
      Ada.Text_IO.Create (F, Ada.Text_IO.Out_File, Path);
      Put_Bool ("deblock", Is_Checked (Chk_Deblock));
      Put_Bool ("dering", Is_Checked (Chk_Dering));
      Put_Bool ("sharpen", Is_Checked (Chk_Sharpen));
      Put_Bool ("linear", Is_Checked (Chk_Linear));
      Put_Bool ("aspect43", Is_Checked (Chk_Aspect_43));
      Put_Bool ("clahe", Is_Checked (Chk_CLAHE));
      Put_Bool ("deband", Is_Checked (Chk_Deband));
      Put_Bool ("temporal", Is_Checked (Chk_Temporal));
      Put_Bool ("bilinear", Is_Checked (Chk_Bilinear_C));
      Put_Int  ("scale", Get_Combo_Sel (Cmb_Scale));
      Put_Int  ("scaler", Get_Combo_Sel (Cmb_Scaler));
      Put_Int  ("vfmt", Get_Combo_Sel (Cmb_Vid_Fmt));
      Put_Int  ("ifmt", Get_Combo_Sel (Cmb_Img_Fmt));
      Put_Int  ("alpha", Get_Combo_Sel (Cmb_Alpha));
      Put_Bool ("all_pals", Is_Checked (Chk_All_Pals));
      Put_Bool ("tree", Is_Checked (Chk_Tree));
      Put_Bool ("skip_exist", Is_Checked (Chk_Skip_Exist));
      Put_Bool ("dc_remove", Is_Checked (Chk_DC_Remove));
      Put_Bool ("true_peak", Is_Checked (Chk_True_Peak));
      Put_Bool ("normalize", Is_Checked (Chk_Normalize));
      Put_Bool ("noise_shape", Is_Checked (Chk_Noise_Shp));
      Put_Bool ("ps1_gauss", Is_Checked (Chk_PS1_Gauss));
      Put_Bool ("de_emph", Is_Checked (Chk_De_Emph));
      Put_Bool ("wav24", Is_Checked (Chk_WAV24));
      Put_Int  ("aud_rate", Get_Combo_Sel (Cmb_Aud_Rate));
      if Out_Dir_Customized then
         Ada.Text_IO.Put_Line (F, "out_dir=" & Get_Window_Text (Edt_Out_Dir));
      end if;
      Ada.Text_IO.Close (F);
   exception
      when others =>
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
   end Save_Settings;

   procedure Load_Settings is
      Path : constant String := Settings_File_Path;
      F    : Ada.Text_IO.File_Type;

      function Parse_Nat (S : String; Max_V : Natural) return Natural is
         V : Natural;
      begin
         V := Natural'Value (S);
         return Natural'Min (Max_V, V);
      exception
         when others =>
            return 0;
      end Parse_Nat;
   begin
      if Path'Length = 0 or else not Ada.Directories.Exists (Path) then
         return;
      end if;
      Suppress_Option_Evt := True;
      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, Path);
      while not Ada.Text_IO.End_Of_File (F) loop
         declare
            Line : constant String := Ada.Text_IO.Get_Line (F);
            Eq   : constant Natural := Ada.Strings.Fixed.Index (Line, "=");
         begin
            if Eq > Line'First and then Eq <= Line'Last then
               declare
                  K : constant String := Line (Line'First .. Eq - 1);
                  V : constant String := Line (Eq + 1 .. Line'Last);
                  B : constant Boolean := (V = "1");
               begin
                  if K = "deblock" then Set_Checked (Chk_Deblock, B);
                  elsif K = "dering" then Set_Checked (Chk_Dering, B);
                  elsif K = "sharpen" then Set_Checked (Chk_Sharpen, B);
                  elsif K = "linear" then Set_Checked (Chk_Linear, B);
                  elsif K = "aspect43" then Set_Checked (Chk_Aspect_43, B);
                  elsif K = "clahe" then Set_Checked (Chk_CLAHE, B);
                  elsif K = "deband" then Set_Checked (Chk_Deband, B);
                  elsif K = "temporal" then Set_Checked (Chk_Temporal, B);
                  elsif K = "bilinear" then Set_Checked (Chk_Bilinear_C, B);
                  elsif K = "scale" then Set_Combo_Sel (Cmb_Scale, Parse_Nat (V, 3));
                  elsif K = "scaler" then Set_Combo_Sel (Cmb_Scaler, Parse_Nat (V, 1));
                  elsif K = "vfmt" then Set_Combo_Sel (Cmb_Vid_Fmt, Parse_Nat (V, 3));
                  elsif K = "ifmt" then Set_Combo_Sel (Cmb_Img_Fmt, Parse_Nat (V, 1));
                  elsif K = "alpha" then Set_Combo_Sel (Cmb_Alpha, Parse_Nat (V, 2));
                  elsif K = "all_pals" then Set_Checked (Chk_All_Pals, B);
                  elsif K = "tree" then Set_Checked (Chk_Tree, B);
                  elsif K = "skip_exist" then Set_Checked (Chk_Skip_Exist, B);
                  elsif K = "dc_remove" then Set_Checked (Chk_DC_Remove, B);
                  elsif K = "true_peak" then Set_Checked (Chk_True_Peak, B);
                  elsif K = "normalize" then Set_Checked (Chk_Normalize, B);
                  elsif K = "noise_shape" then Set_Checked (Chk_Noise_Shp, B);
                  elsif K = "ps1_gauss" then Set_Checked (Chk_PS1_Gauss, B);
                  elsif K = "de_emph" then Set_Checked (Chk_De_Emph, B);
                  elsif K = "wav24" then Set_Checked (Chk_WAV24, B);
                  elsif K = "aud_rate" then Set_Combo_Sel (Cmb_Aud_Rate, Parse_Nat (V, 2));
                  elsif K = "out_dir" and then V'Length > 0 then
                     Set_Text (Edt_Out_Dir, V);
                     Out_Dir_Customized := True;
                  end if;
               end;
            end if;
         end;
      end loop;
      Ada.Text_IO.Close (F);
      Suppress_Option_Evt := False;
   exception
      when others =>
         Suppress_Option_Evt := False;
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
   end Load_Settings;

   function Can_Play_Current_Media return Boolean is
   begin
      if Worker_Mailbox.Is_Busy then
         return False;
      end if;
      if Standalone_Mode then
         return UI_Aud_Frames > 0;
      end if;
      if Selected_Index < 0 or else Selected_Index >= Integer (Current_Catalog.Items.Length) then
         return False;
      end if;
      declare
         It : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
      begin
         if It.Kind = PSX.Index.Kind_Video_STR then
            return Video_Prepared;
         elsif It.Kind in PSX.Index.Kind_Audio_XA | PSX.Index.Kind_Audio_CDDA | PSX.Index.Kind_Audio_SPU then
            return UI_Aud_Frames > 0;
         else
            return False;
         end if;
      end;
   end Can_Play_Current_Media;

   procedure Update_Play_Button_State is
      Can_Play : constant Boolean := Video_Playing or else Can_Play_Current_Media;
   begin
      if Btn_Play_Aud /= Null_Handle then
         Discard (EnableWindow (Btn_Play_Aud, (if Can_Play then 1 else 0)));
      end if;
   end Update_Play_Button_State;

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
      Discard (EnableWindow (Cmb_Preset, En_Work));
      Discard (EnableWindow (Edt_Out_Dir, En_Work));
      Discard (EnableWindow (Btn_Browse_Out, En_Work));
      Discard (EnableWindow (Chk_Tree, En_Work));
      Discard (EnableWindow (Chk_Skip_Exist, En_Work));
      Discard (EnableWindow (Cmb_Alpha, En_Work));
      Discard (EnableWindow (Chk_All_Pals, En_Work));
      Discard (EnableWindow (Chk_Deblock, En_Work));
      Discard (EnableWindow (Chk_Dering, En_Work));
      Discard (EnableWindow (Chk_Sharpen, En_Work));
      Discard (EnableWindow (Cmb_Scale, En_Work));
      Discard (EnableWindow (Cmb_Scaler, En_Work));
      Discard (EnableWindow (Chk_Linear, En_Work));
      Discard (EnableWindow (Chk_DC_Remove, En_Work));
      Discard (EnableWindow (Cmb_Aud_Rate, En_Work));
      Discard (EnableWindow (Chk_Aspect_43, En_Work));
      Discard (EnableWindow (Chk_CLAHE, En_Work));
      Discard (EnableWindow (Chk_Deband, En_Work));
      Discard (EnableWindow (Chk_Temporal, En_Work));
      Discard (EnableWindow (Chk_Bilinear_C, En_Work));
      Discard (EnableWindow (Cmb_Vid_Fmt, En_Work));
      Discard (EnableWindow (Cmb_Img_Fmt, En_Work));
      Discard (EnableWindow (Chk_True_Peak, En_Work));
      Discard (EnableWindow (Chk_Normalize, En_Work));
      Discard (EnableWindow (Chk_Noise_Shp, En_Work));
      Discard (EnableWindow (Chk_PS1_Gauss, En_Work));
      Discard (EnableWindow (Chk_De_Emph, En_Work));
      Discard (EnableWindow (Chk_WAV24, En_Work));
      if Busy then
         Discard (EnableWindow (Btn_Play_Aud, 0));
      else
         Update_Play_Button_State;
      end if;
   end Set_UI_Busy;

   --  Multi-selection support (LBS_EXTENDEDSEL: Shift+Click range, Ctrl+Click toggle, Ctrl+A all)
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

   function Is_Filter_Active return Boolean is
     (Current_Filter /= PSX.App.Catalog_Filter.Filter_All
      or else Length (Search_Query) > 0
      or else Length (Exclude_Query) > 0);

   procedure Update_Selection_UI is
      N : constant Natural := Selected_Count;
   begin
      if Standalone_Mode then
         Set_Text (Btn_Ext_One, "Convert File");
         Set_Text (Btn_Ext_All, "Extract All");
      else
         Set_Text (Btn_Ext_One,
                   (if N > 1 then "Extract Selected (" & Trim (Natural'Image (N), Both) & ")"
                    else "Extract Selected"));
         if Is_Filter_Active and then not Visible_Items.Is_Empty then
            Set_Text (Btn_Ext_All,
                      "Extract Visible (" & Trim (Natural'Image (Natural (Visible_Items.Length)), Both) & ")");
         else
            Set_Text (Btn_Ext_All, "Extract All (Parallel)");
         end if;
      end if;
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

   procedure Sync_Timeline_UI is
   begin
      if Standalone_Mode then
         if UI_Aud_Frames > 0 then
            declare
               Pos_P : constant Natural :=
                 Natural'Min (1000, Natural ((U64 (UI_Aud_Pos) * 1000) / U64 (UI_Aud_Frames)));
            begin
               if not User_Dragging_Thumb then
                  Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMIN, 0, 0));
                  Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMAX, 0, 1000));
                  Discard (SendMessageW (Trk_Timeline, TBM_SETPOS, 1, LPARAM (Pos_P)));
               end if;
               Set_Text (Lbl_Timecode, Format_MMSS (UI_Aud_Pos, UI_Aud_Rate) & " / "
                         & Format_MMSS (UI_Aud_Frames, UI_Aud_Rate));
            end;
         else
            if not User_Dragging_Thumb then
               Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMIN, 0, 0));
               Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMAX, 0, LPARAM (Natural'Max (1, UI_Pal_Cnt - 1))));
               Discard (SendMessageW (Trk_Timeline, TBM_SETPOS, 1, LPARAM (Preview_Palette)));
            end if;
            Set_Text (Lbl_Timecode, "Pal " & Trim (Natural'Image (Preview_Palette + 1), Both)
                      & "/" & Trim (Positive'Image (UI_Pal_Cnt), Both));
         end if;
         return;
      end if;

      if Selected_Index < 0 or else Selected_Index >= Integer (Current_Catalog.Items.Length) then
         if not User_Dragging_Thumb then
            Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMIN, 0, 0));
            Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMAX, 0, 100));
            Discard (SendMessageW (Trk_Timeline, TBM_SETPOS, 1, 0));
         end if;
         Set_Text (Lbl_Timecode, "-- / --");
         return;
      end if;

      declare
         It : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
      begin
         if It.Kind = PSX.Index.Kind_Video_STR then
            declare
               Tot : constant Natural := Natural'Max (1, Natural'Max (It.Frame_Count, Preview_Frame_Total));
               Max_Idx : constant Natural := (if Tot > 0 then Tot - 1 else 0);
            begin
               if not User_Dragging_Thumb then
                  Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMIN, 0, 0));
                  Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMAX, 0, LPARAM (Max_Idx)));
                  Discard (SendMessageW (Trk_Timeline, TBM_SETPOS, 1, LPARAM (Natural'Min (Preview_Frame, Max_Idx))));
               end if;
               Set_Text (Lbl_Timecode,
                         "F " & Trim (Natural'Image (Preview_Frame + 1), Both)
                         & "/" & Trim (Natural'Image (Tot), Both));
            end;
         elsif It.Kind = PSX.Index.Kind_Image_TIM then
            declare
               Max_P : constant Natural := (if UI_Pal_Cnt > 1 then UI_Pal_Cnt - 1 else 0);
            begin
               if not User_Dragging_Thumb then
                  Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMIN, 0, 0));
                  Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMAX, 0, LPARAM (Max_P)));
                  Discard (SendMessageW (Trk_Timeline, TBM_SETPOS, 1, LPARAM (Natural'Min (Preview_Palette, Max_P))));
               end if;
               Set_Text (Lbl_Timecode,
                         "Pal " & Trim (Natural'Image (Preview_Palette + 1), Both)
                         & "/" & Trim (Positive'Image (UI_Pal_Cnt), Both));
            end;
         elsif UI_Aud_Frames > 0 then
            declare
               Pos_P : constant Natural :=
                 Natural'Min (1000, Natural ((U64 (UI_Aud_Pos) * 1000) / U64 (UI_Aud_Frames)));
            begin
               if not User_Dragging_Thumb then
                  Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMIN, 0, 0));
                  Discard (SendMessageW (Trk_Timeline, TBM_SETRANGEMAX, 0, 1000));
                  Discard (SendMessageW (Trk_Timeline, TBM_SETPOS, 1, LPARAM (Pos_P)));
               end if;
               Set_Text (Lbl_Timecode,
                         Format_MMSS (UI_Aud_Pos, UI_Aud_Rate) & " / "
                         & Format_MMSS (UI_Aud_Frames, UI_Aud_Rate));
            end;
         else
            if not User_Dragging_Thumb then
               Discard (SendMessageW (Trk_Timeline, TBM_SETPOS, 1, 0));
            end if;
            Set_Text (Lbl_Timecode, "-- / --");
         end if;
      end;
   end Sync_Timeline_UI;

   procedure Stop_Media_Playback (Wnd : HWND) is
   begin
      if Video_Playing then
         Video_Playing := False;
         Discard (KillTimer (Wnd, TIMER_VIDEO_ID));
      end if;
      User_Dragging_Thumb  := False;
      Last_Requested_Frame := -1;
      PSX.GUI.Audio.Stop_Playback;
      Set_Text (Btn_Play_Aud, "Play");
      Update_Play_Button_State;
   end Stop_Media_Playback;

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
      Video_Prepared := False;
      Update_Selection_UI;
      Sync_Timeline_UI;
      Update_Play_Button_State;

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

   function Active_Out_Dir return String is
      Txt : constant String := Trim (Get_Window_Text (Edt_Out_Dir), Both);
   begin
      if Txt'Length > 0 then
         return Txt;
      elsif Standalone_Mode then
         return Default_Out_Dir (To_String (Standalone_Path));
      else
         return Default_Out_Dir (To_String (Current_Catalog.Disc_Path));
      end if;
   end Active_Out_Dir;

   function Parent_Path_Of (Parent_ID : Integer) return String is
   begin
      if Parent_ID < 0 then
         return "";
      end if;
      for K in 0 .. Natural (Current_Catalog.Items.Length) - 1 loop
         if Current_Catalog.Items.Element (K).ID = Parent_ID then
            return PSX.IO.Index_File.Item_Display_Name (Current_Catalog.Items.Element (K));
         end if;
      end loop;
      return "";
   end Parent_Path_Of;

   procedure Request_Standalone_Preview (Bump_Gen : Boolean := True) is
      Acc : Boolean;
      Req : Worker_Request_Access := new Worker_Request'
        (Kind        => Cmd_Preview_Standalone,
         Disc_Path   => Standalone_Path,
         Palette_Idx => Preview_Palette,
         Opts        => Current_Export_Options,
         others      => <>);
   begin
      Submit_Preview_Worker (Req, Bump_Item_Gen => Bump_Gen, Accepted => Acc);
      if Acc then
         Set_Text (Lbl_Status, "Decoding standalone preview...");
      end if;
   end Request_Standalone_Preview;

   procedure Request_Selected_Preview
     (Load_Vid_Audio : Boolean := False;
      Bump_Gen       : Boolean := True)
   is
      Acc : Boolean;
   begin
      if Standalone_Mode then
         Request_Standalone_Preview (Bump_Gen => Bump_Gen);
         return;
      end if;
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
            Parent_Path => Null_Unbounded_String,
            Item        => It,
            Items       => <>,
            Catalog     => <>,
            Frame_Idx   => Preview_Frame,
            Palette_Idx => Preview_Palette,
            Item_Gen    => 0,
            Load_Audio  => Load_Vid_Audio,
            Opts        => Current_Export_Options);
      begin
         if It.Kind = PSX.Index.Kind_Video_STR then
            Last_Requested_Frame := Integer (Preview_Frame);
         end if;
         Update_Info_Label (It, Selected_Count);
         Sync_Timeline_UI;
         Submit_Preview_Worker (Req, Bump_Item_Gen => Bump_Gen, Accepted => Acc);
         if Acc and then not Video_Playing then
            Set_Text (Lbl_Status, "Decoding preview...");
         end if;
      end;
   end Request_Selected_Preview;

   procedure Request_Video_Prepare is
      Acc : Boolean;
   begin
      if Standalone_Mode
        or else Selected_Index < 0
        or else Selected_Index >= Integer (Current_Catalog.Items.Length)
      then
         return;
      end if;
      declare
         It : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
      begin
         if It.Kind /= PSX.Index.Kind_Video_STR then
            return;
         end if;
         declare
            Req : Worker_Request_Access := new Worker_Request'
              (Kind        => Cmd_Prepare_Video,
               Disc_Path   => Current_Catalog.Disc_Path,
               Out_Dir     => Null_Unbounded_String,
               Parent_Path => Null_Unbounded_String,
               Item        => It,
               Items       => <>,
               Catalog     => <>,
               Frame_Idx   => Preview_Frame,
               Palette_Idx => 0,
               Item_Gen    => 0,
               Load_Audio  => True,
               Opts        => Current_Export_Options);
         begin
            Submit_Preview_Worker (Req, Bump_Item_Gen => False, Accepted => Acc);
            if Acc and then not Video_Playing then
               Set_Text (Lbl_Status, "Loading video audio & seek index...");
            end if;
         end;
      end;
   end Request_Video_Prepare;

   procedure Start_Or_Toggle_Playback (Wnd : HWND) is
   begin
      if Video_Playing then
         Stop_Media_Playback (Wnd);
         return;
      end if;

      declare
         Aud_Playing : Boolean;
         Cur_F, Tot_F : Natural;
         Cur_R : PSX.Audio.Sample_Rate_Hz;
      begin
         PSX.GUI.Audio.Get_Playback_State (Aud_Playing, Cur_F, Tot_F, Cur_R);
         if Aud_Playing then
            Stop_Media_Playback (Wnd);
            return;
         end if;
      end;

      if not Can_Play_Current_Media then
         return;
      end if;

      if not Standalone_Mode
        and then Selected_Index >= 0
        and then Selected_Index < Integer (Current_Catalog.Items.Length)
        and then Current_Catalog.Items.Element (Selected_Index).Kind = PSX.Index.Kind_Video_STR
      then
         declare
            It    : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
            FPS   : constant Positive := Positive'Max (1, It.FPS_Num);
            Tot_F : constant Natural := Natural'Max (1, Natural'Max (It.Frame_Count, Preview_Frame_Total));
         begin
            if Preview_Frame + 1 >= Tot_F then
               Preview_Frame := 0;
            end if;
            Video_Playing        := True;
            User_Dragging_Thumb  := False;
            Play_Start_Time      := Ada.Real_Time.Clock;
            Play_Base_Frame      := Preview_Frame;
            Last_Requested_Frame := -1;
            Set_Text (Btn_Play_Aud, "Pause");
            if UI_Aud_Frames > 0 then
               declare
                  Start_Smp_F : constant Natural :=
                    Natural'Min
                      (UI_Aud_Frames,
                       Natural ((U64 (Preview_Frame) * U64 (UI_Aud_Rate)) / U64 (FPS)));
               begin
                  PSX.GUI.Audio.Play_Loaded (Start_Frame => Start_Smp_F);
               end;
            end if;
            Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => False);
            --  25 ms A/V clock poll keeps frames locked to live audio/monotonic time
            --  with backpressure so heavy enhancements gracefully drop frames instead of freezing.
            Discard (SetTimer (Wnd, TIMER_VIDEO_ID, 25, System.Null_Address));
         end;
      elsif UI_Aud_Frames > 0 then
         if UI_Aud_Pos + 2048 >= UI_Aud_Frames then
            UI_Aud_Pos := 0;
         end if;
         Set_Text (Btn_Play_Aud, "Pause");
         PSX.GUI.Audio.Play_Loaded (Start_Frame => UI_Aud_Pos);
      end if;
   end Start_Or_Toggle_Playback;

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

   function Show_Folder_Dialog (Owner : HWND; Title : String) return String is
      Disp_Buf : aliased Win_WCHAR_Array (0 .. 511)  := (others => WCHAR_Nul);
      Path_Buf : aliased Win_WCHAR_Array (0 .. 4095) := (others => WCHAR_Nul);
      Tit_W    : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (Title);
      BI       : aliased BROWSEINFOW :=
        (hwndOwner      => Owner,
         pidlRoot       => Null_Handle,
         pszDisplayName => Disp_Buf (0)'Address,
         lpszTitle      => Tit_W (0)'Address,
         ulFlags        => BIF_RETURNONLYFSDIRS or BIF_NEWDIALOGSTYLE,
         lpfn           => System.Null_Address,
         lParam         => 0,
         iImage         => 0);
      PIDL     : PIDLIST_ABSOLUTE;
      Got_Ok   : BOOL;
   begin
      PIDL := SHBrowseForFolderW (BI'Access);
      if PIDL = Null_Handle then
         return "";
      end if;
      Got_Ok := SHGetPathFromIDListW (PIDL, Path_Buf (0)'Address);
      CoTaskMemFree (PIDL);
      if Got_Ok = 0 then
         return "";
      end if;
      return Wide_To_UTF8 (Path_Buf, Path_Buf'Length);
   exception
      when others =>
         return "";
   end Show_Folder_Dialog;

   procedure Open_Path_Action (Wnd : HWND; Path : String) is
      Up_Ext : Unbounded_String := Null_Unbounded_String;
      Acc    : Boolean;
   begin
      if Path'Length = 0 or else not Ada.Directories.Exists (Path) then
         return;
      end if;

      begin
         Up_Ext := To_Unbounded_String
           (Ada.Characters.Handling.To_Upper (Ada.Directories.Extension (Path)));
      exception
         when others =>
            Up_Ext := Null_Unbounded_String;
      end;

      Discard (KillTimer (Wnd, TIMER_VID_PREP_ID));
      Video_Prepared := False;
      Stop_Media_Playback (Wnd);
      Clear_UI_Preview;
      Clear_Preview_Box;
      Update_Play_Button_State;
      if not Out_Dir_Customized then
         Set_Text (Edt_Out_Dir, Default_Out_Dir (Path));
      end if;

      declare
         Ext_S : constant String := To_String (Up_Ext);
      begin
         if Ext_S = "IDX" then
            Standalone_Mode := False;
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
         elsif Ext_S = "TIM" or else Ext_S = "VAG" or else Ext_S = "BS" then
            Standalone_Mode := True;
            Standalone_Path := To_Unbounded_String (Path);
            Preview_Palette := 0;
            Preview_Frame   := 0;
            Current_Catalog.Items.Clear;
            Populate_List;
            Update_Selection_UI;
            Set_Text (Lbl_Info, "Standalone file: " & Ada.Directories.Simple_Name (Path));
            Request_Standalone_Preview;
         else
            Standalone_Mode := False;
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
      Invalidate_Preview_Dummy : declare
         Client : aliased RECT;
      begin
         Discard (GetClientRect (Wnd, Client'Access));
         Discard (InvalidateRect (Wnd, System.Null_Address, 1));
      end Invalidate_Preview_Dummy;
   end Open_Path_Action;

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
      Controls : constant array (1 .. 57) of HWND :=
        (Btn_Open, Btn_Load_Idx, Btn_Save_Idx, Btn_Ext_One, Btn_Ext_All, Btn_Cancel,
         Lbl_Preset, Cmb_Preset, Lbl_Out_Dir, Edt_Out_Dir, Btn_Browse_Out, Btn_Open_Out,
         Chk_Tree, Chk_Skip_Exist,
         Lbl_Filter, Cmb_Filter, Lbl_Search, Edt_Search, Btn_Clr_Search,
         Lbl_Exclude, Edt_Exclude, Btn_Clr_Exclude, Lbl_Count, List_Items,
         Lbl_Timecode, Btn_Prev, Btn_Next, Btn_Play_Aud, Btn_Stop_Aud,
         Lbl_Alpha, Cmb_Alpha, Chk_All_Pals,
         Chk_Deblock, Chk_Dering, Chk_Sharpen, Lbl_Scale, Cmb_Scale,
         Lbl_Scaler, Cmb_Scaler, Chk_Linear, Lbl_Vid_Fmt, Cmb_Vid_Fmt,
         Lbl_Img_Fmt, Cmb_Img_Fmt,
         Chk_Aspect_43, Chk_CLAHE, Chk_Deband, Chk_Temporal, Chk_Bilinear_C,
         Chk_DC_Remove, Chk_True_Peak, Chk_Normalize, Chk_Noise_Shp,
         Chk_PS1_Gauss, Chk_De_Emph, Chk_WAV24, Lbl_Aud_Rate);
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
         Top    => Scale_L (74),
         Right  => WIN_LONG'Max (Left_W + Scale_L (120), Client.Right - Scale_L (12)),
         Bottom => WIN_LONG'Max (Scale_L (180), Client.Bottom - Scale_L (224)));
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
      Row_H  : constant int := Scale_Px (26);
      Lbl_W  : constant int := Scale_Px (48);
      Edt_X  : constant int := Scale_Px (60);
      Clr_W  : constant int := Scale_Px (26);
      Edt_W  : constant int := Left_W - Scale_Px (80);
   begin
      Discard (GetClientRect (Wnd, R'Access));
      W := int (R.Right - R.Left);
      H := int (R.Bottom - R.Top);

      --  Row 0: Toolbar + Preset dropdown
      Discard (MoveWindow (Btn_Open,     Pad,            Scale_Px (8), Scale_Px (116), Row_H, 1));
      Discard (MoveWindow (Btn_Load_Idx, Scale_Px (132), Scale_Px (8), Scale_Px (74),  Row_H, 1));
      Discard (MoveWindow (Btn_Save_Idx, Scale_Px (212), Scale_Px (8), Scale_Px (74),  Row_H, 1));
      Discard (MoveWindow (Btn_Ext_One,  Scale_Px (292), Scale_Px (8), Scale_Px (148), Row_H, 1));
      Discard (MoveWindow (Btn_Ext_All,  Scale_Px (446), Scale_Px (8), Scale_Px (148), Row_H, 1));
      Discard (MoveWindow (Btn_Cancel,   Scale_Px (600), Scale_Px (8), Scale_Px (68),  Row_H, 1));
      Discard (MoveWindow (Lbl_Preset,   Scale_Px (680), Scale_Px (12), Scale_Px (44), Scale_Px (18), 1));
      Discard (MoveWindow (Cmb_Preset,   Scale_Px (726), Scale_Px (9),  Scale_Px (166), Scale_Px (160), 1));

      --  Row 1: Output folder bar + Browse + Open Folder + Tree + Skip Existing
      declare
         Out_Edit_W : constant int := int'Max (Scale_Px (180), W - Scale_Px (434));
         B_X        : constant int := Scale_Px (64) + Out_Edit_W + Scale_Px (6);
      begin
         Discard (MoveWindow (Lbl_Out_Dir,    Pad,                Scale_Px (43), Scale_Px (50), Scale_Px (18), 1));
         Discard (MoveWindow (Edt_Out_Dir,    Scale_Px (64),      Scale_Px (40), Out_Edit_W,    Scale_Px (22), 1));
         Discard (MoveWindow (Btn_Browse_Out, B_X,                Scale_Px (39), Scale_Px (76), Scale_Px (24), 1));
         Discard (MoveWindow (Btn_Open_Out,   B_X + Scale_Px (82),  Scale_Px (39), Scale_Px (88), Scale_Px (24), 1));
         Discard (MoveWindow (Chk_Tree,       B_X + Scale_Px (178), Scale_Px (41), Scale_Px (78), Scale_Px (20), 1));
         Discard (MoveWindow (Chk_Skip_Exist, B_X + Scale_Px (260), Scale_Px (41), Scale_Px (94), Scale_Px (20), 1));
      end;

      --  Left catalog filter, live search/exclude bars, count, and multi-select listbox
      Discard (MoveWindow (Lbl_Filter,      Pad,   Scale_Px (77),  Lbl_W,                Scale_Px (18),  1));
      Discard (MoveWindow (Cmb_Filter,      Edt_X, Scale_Px (74),  Left_W - Scale_Px (50), Scale_Px (220), 1));
      Discard (MoveWindow (Lbl_Search,      Pad,   Scale_Px (105), Lbl_W,                Scale_Px (18),  1));
      Discard (MoveWindow (Edt_Search,      Edt_X, Scale_Px (102), Edt_W,                Scale_Px (22),  1));
      Discard (MoveWindow (Btn_Clr_Search,  Edt_X + Edt_W + Scale_Px (4), Scale_Px (102), Clr_W, Scale_Px (22), 1));
      Discard (MoveWindow (Lbl_Exclude,     Pad,   Scale_Px (133), Lbl_W,                Scale_Px (18),  1));
      Discard (MoveWindow (Edt_Exclude,     Edt_X, Scale_Px (130), Edt_W,                Scale_Px (22),  1));
      Discard (MoveWindow (Btn_Clr_Exclude, Edt_X + Edt_W + Scale_Px (4), Scale_Px (130), Clr_W, Scale_Px (22), 1));
      Discard (MoveWindow (Lbl_Count,       Pad,   Scale_Px (156), Left_W,               Scale_Px (16),  1));
      Discard (MoveWindow (List_Items,      Pad,   Scale_Px (174), Left_W, int'Max (Scale_Px (100), H - Scale_Px (218)), 1));

      --  Right timeline scrubber + transport + 3 enhancement rows below canvas
      declare
         Scrub_Y : constant int := int'Max (Scale_Px (186), H - Scale_Px (216));
         Ctrl_Y  : constant int := Scrub_Y + Scale_Px (28);
         Enh_Y   : constant int := Ctrl_Y + Scale_Px (30);
         Enh2_Y  : constant int := Enh_Y + Scale_Px (26);
         Enh3_Y  : constant int := Enh2_Y + Scale_Px (26);
         RX      : constant int := Left_W + Scale_Px (16);
         RW      : constant int := int'Max (Scale_Px (200), W - RX - Scale_Px (12));
         TC_W    : constant int := Scale_Px (106);
      begin
         Discard (MoveWindow (Trk_Timeline,  RX,                         Scrub_Y, int'Max (Scale_Px (100), RW - TC_W - Scale_Px (6)), Scale_Px (24), 1));
         Discard (MoveWindow (Lbl_Timecode,  RX + RW - TC_W,             Scrub_Y + Scale_Px (3), TC_W, Scale_Px (18), 1));

         Discard (MoveWindow (Btn_Prev,      RX,                   Ctrl_Y, Scale_Px (76),  Scale_Px (25), 1));
         Discard (MoveWindow (Btn_Next,      RX + Scale_Px (82),   Ctrl_Y, Scale_Px (76),  Scale_Px (25), 1));
         Discard (MoveWindow (Btn_Play_Aud,  RX + Scale_Px (166),  Ctrl_Y, Scale_Px (76),  Scale_Px (25), 1));
         Discard (MoveWindow (Btn_Stop_Aud,  RX + Scale_Px (248),  Ctrl_Y, Scale_Px (76),  Scale_Px (25), 1));
         Discard (MoveWindow (Lbl_Alpha,     RX + Scale_Px (334),  Ctrl_Y + Scale_Px (4), Scale_Px (38), Scale_Px (18), 1));
         Discard (MoveWindow (Cmb_Alpha,     RX + Scale_Px (374),  Ctrl_Y + Scale_Px (1), Scale_Px (88), Scale_Px (120), 1));
         Discard (MoveWindow (Chk_All_Pals,  RX + Scale_Px (470),  Ctrl_Y + Scale_Px (3), Scale_Px (82), Scale_Px (20), 1));

         --  Row 1: Core Video Spatial & Output Formats
         Discard (MoveWindow (Chk_Deblock,   RX,                   Enh_Y + Scale_Px (2), Scale_Px (66), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Dering,    RX + Scale_Px (68),   Enh_Y + Scale_Px (2), Scale_Px (58), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Sharpen,   RX + Scale_Px (128),  Enh_Y + Scale_Px (2), Scale_Px (66), Scale_Px (20),  1));
         Discard (MoveWindow (Lbl_Scale,     RX + Scale_Px (196),  Enh_Y + Scale_Px (4), Scale_Px (34), Scale_Px (18),  1));
         Discard (MoveWindow (Cmb_Scale,     RX + Scale_Px (232),  Enh_Y,                Scale_Px (48), Scale_Px (140), 1));
         Discard (MoveWindow (Lbl_Scaler,    RX + Scale_Px (286),  Enh_Y + Scale_Px (4), Scale_Px (40), Scale_Px (18),  1));
         Discard (MoveWindow (Cmb_Scaler,    RX + Scale_Px (328),  Enh_Y,                Scale_Px (74), Scale_Px (100), 1));
         Discard (MoveWindow (Chk_Linear,    RX + Scale_Px (408),  Enh_Y + Scale_Px (2), Scale_Px (58), Scale_Px (20),  1));
         Discard (MoveWindow (Lbl_Vid_Fmt,   RX + Scale_Px (470),  Enh_Y + Scale_Px (4), Scale_Px (26), Scale_Px (18),  1));
         Discard (MoveWindow (Cmb_Vid_Fmt,   RX + Scale_Px (498),  Enh_Y,                Scale_Px (56), Scale_Px (120), 1));
         Discard (MoveWindow (Lbl_Img_Fmt,   RX + Scale_Px (560),  Enh_Y + Scale_Px (4), Scale_Px (28), Scale_Px (18),  1));
         Discard (MoveWindow (Cmb_Img_Fmt,   RX + Scale_Px (590),  Enh_Y,                Scale_Px (56), Scale_Px (100), 1));

         --  Row 2: Advanced Video Restoration
         Discard (MoveWindow (Chk_Aspect_43,  RX,                  Enh2_Y + Scale_Px (2), Scale_Px (68),  Scale_Px (20), 1));
         Discard (MoveWindow (Chk_CLAHE,      RX + Scale_Px (70),  Enh2_Y + Scale_Px (2), Scale_Px (62),  Scale_Px (20), 1));
         Discard (MoveWindow (Chk_Deband,     RX + Scale_Px (134), Enh2_Y + Scale_Px (2), Scale_Px (66),  Scale_Px (20), 1));
         Discard (MoveWindow (Chk_Temporal,   RX + Scale_Px (202), Enh2_Y + Scale_Px (2), Scale_Px (76),  Scale_Px (20), 1));
         Discard (MoveWindow (Chk_Bilinear_C, RX + Scale_Px (280), Enh2_Y + Scale_Px (2), Scale_Px (120), Scale_Px (20), 1));

         --  Row 3: Audio Mastering & Archival Export
         Discard (MoveWindow (Chk_DC_Remove, RX,                   Enh3_Y + Scale_Px (2), Scale_Px (88), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_True_Peak, RX + Scale_Px (90),   Enh3_Y + Scale_Px (2), Scale_Px (80), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Normalize, RX + Scale_Px (172),  Enh3_Y + Scale_Px (2), Scale_Px (76), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_Noise_Shp, RX + Scale_Px (250),  Enh3_Y + Scale_Px (2), Scale_Px (90), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_PS1_Gauss, RX + Scale_Px (342),  Enh3_Y + Scale_Px (2), Scale_Px (76), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_De_Emph,   RX + Scale_Px (420),  Enh3_Y + Scale_Px (2), Scale_Px (72), Scale_Px (20),  1));
         Discard (MoveWindow (Chk_WAV24,     RX + Scale_Px (494),  Enh3_Y + Scale_Px (2), Scale_Px (56), Scale_Px (20),  1));
         Discard (MoveWindow (Lbl_Aud_Rate,  RX + Scale_Px (554),  Enh3_Y + Scale_Px (4), Scale_Px (32), Scale_Px (18),  1));
         Discard (MoveWindow (Cmb_Aud_Rate,  RX + Scale_Px (588),  Enh3_Y,                Scale_Px (72), Scale_Px (120), 1));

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

   procedure Step_Prev_Next (Wnd : HWND; Delta_Step : Integer) is
   begin
      Stop_Media_Playback (Wnd);
      if Standalone_Mode then
         if Standalone_Kind = PSX.App.Controller.Standalone_Image_TIM then
            declare
               Next_P : constant Integer := Integer (Preview_Palette) + Delta_Step;
            begin
               if Next_P >= 0 and then Next_P < UI_Pal_Cnt then
                  Preview_Palette := Natural (Next_P);
                  Request_Standalone_Preview;
               end if;
            end;
         end if;
         return;
      end if;

      if Selected_Index < 0 or else Selected_Index >= Integer (Current_Catalog.Items.Length) then
         return;
      end if;
      declare
         It : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
      begin
         if It.Kind = PSX.Index.Kind_Video_STR then
            declare
               Tot   : constant Natural := Natural'Max (1, Natural'Max (It.Frame_Count, Preview_Frame_Total));
               New_F : constant Integer := Integer'Max (0, Integer'Min (Integer (Tot) - 1, Integer (Preview_Frame) + Delta_Step));
            begin
               if Natural (New_F) /= Preview_Frame then
                  Preview_Frame := Natural (New_F);
                  Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => False);
               end if;
            end;
         elsif It.Kind = PSX.Index.Kind_Image_TIM then
            declare
               New_P : constant Integer := Integer'Max (0, Integer'Min (UI_Pal_Cnt - 1, Integer (Preview_Palette) + Delta_Step));
            begin
               if Natural (New_P) /= Preview_Palette then
                  Preview_Palette := Natural (New_P);
                  Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => False);
               end if;
            end;
         end if;
      end;
   end Step_Prev_Next;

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
            Suppress_Option_Evt    := True;

            Btn_Open     := Make_Child (Wnd, "BUTTON", "Open Disc/File...", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_OPEN_DISC, Inst, Font);
            Btn_Load_Idx := Make_Child (Wnd, "BUTTON", "Load .idx", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_LOAD_IDX, Inst, Font);
            Btn_Save_Idx := Make_Child (Wnd, "BUTTON", "Save .idx", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_SAVE_IDX, Inst, Font);
            Btn_Ext_One  := Make_Child (Wnd, "BUTTON", "Extract Selected", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_EXTRACT_ONE, Inst, Font);
            Btn_Ext_All  := Make_Child (Wnd, "BUTTON", "Extract All (Parallel)", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_EXTRACT_ALL, Inst, Font);
            Btn_Cancel   := Make_Child (Wnd, "BUTTON", "Cancel", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_CANCEL, Inst, Font);
            Lbl_Preset   := Make_Child (Wnd, "STATIC", "Preset:", SS_LEFT, 0, ID_LBL_PRESET, Inst, Font);
            Cmb_Preset   := Make_Child (Wnd, "COMBOBOX", "", CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_VSCROLL or WS_TABSTOP, 0, ID_CMB_PRESET, Inst, Font);

            Lbl_Out_Dir    := Make_Child (Wnd, "STATIC", "Output:", SS_LEFT, 0, ID_LBL_OUTDIR, Inst, Font);
            Edt_Out_Dir    := Make_Child (Wnd, "EDIT", "", ES_AUTOHSCROLL or WS_TABSTOP, WS_EX_CLIENTEDGE, ID_EDT_OUTDIR, Inst, Font);
            Btn_Browse_Out := Make_Child (Wnd, "BUTTON", "Browse...", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_BROWSE_OUT, Inst, Font);
            Btn_Open_Out   := Make_Child (Wnd, "BUTTON", "Open Folder", BS_PUSHBUTTON or WS_TABSTOP, 0, ID_BTN_OPEN_OUT, Inst, Font);
            Chk_Tree       := Make_Child (Wnd, "BUTTON", "ISO Tree", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_TREE, Inst, Font);
            Chk_Skip_Exist := Make_Child (Wnd, "BUTTON", "Skip Existing", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_SKIP_EXIST, Inst, Font);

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

            Trk_Timeline := Make_Child
              (Wnd, "msctls_trackbar32", "", TBS_HORZ or TBS_NOTICKS or WS_TABSTOP,
               0, ID_TRK_TIMELINE, Inst, Font);
            Lbl_Timecode := Make_Child (Wnd, "STATIC", "-- / --", SS_LEFT, 0, ID_LBL_TIMECODE, Inst, Font);

            Btn_Prev     := Make_Child (Wnd, "BUTTON", "< Prev", BS_PUSHBUTTON, 0, ID_BTN_PREV, Inst, Font);
            Btn_Next     := Make_Child (Wnd, "BUTTON", "Next >", BS_PUSHBUTTON, 0, ID_BTN_NEXT, Inst, Font);
            Btn_Play_Aud := Make_Child (Wnd, "BUTTON", "Play", BS_PUSHBUTTON, 0, ID_BTN_PLAY_AUD, Inst, Font);
            Btn_Stop_Aud := Make_Child (Wnd, "BUTTON", "Stop", BS_PUSHBUTTON, 0, ID_BTN_STOP_AUD, Inst, Font);
            Lbl_Alpha    := Make_Child (Wnd, "STATIC", "Alpha:", SS_LEFT, 0, ID_LBL_ALPHA, Inst, Font);
            Cmb_Alpha    := Make_Child (Wnd, "COMBOBOX", "", CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_TABSTOP, 0, ID_CMB_ALPHA, Inst, Font);
            Chk_All_Pals := Make_Child (Wnd, "BUTTON", "All Palettes", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_ALL_PALS, Inst, Font);

            Chk_Deblock   := Make_Child (Wnd, "BUTTON", "Deblock", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DEBLOCK, Inst, Font);
            Chk_Dering    := Make_Child (Wnd, "BUTTON", "Dering", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DERING, Inst, Font);
            Chk_Sharpen   := Make_Child (Wnd, "BUTTON", "Sharpen", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_SHARPEN, Inst, Font);
            Lbl_Scale     := Make_Child (Wnd, "STATIC", "Scale:", SS_LEFT, 0, ID_LBL_SCALE, Inst, Font);
            Cmb_Scale     := Make_Child (Wnd, "COMBOBOX", "", CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_VSCROLL or WS_TABSTOP, 0, ID_CMB_SCALE, Inst, Font);
            Lbl_Scaler    := Make_Child (Wnd, "STATIC", "Kernel:", SS_LEFT, 0, ID_LBL_SCALER, Inst, Font);
            Cmb_Scaler    := Make_Child (Wnd, "COMBOBOX", "", CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_TABSTOP, 0, ID_CMB_SCALER, Inst, Font);
            Chk_Linear    := Make_Child (Wnd, "BUTTON", "Linear", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_LINEAR, Inst, Font);
            Lbl_Vid_Fmt   := Make_Child (Wnd, "STATIC", "Vid:", SS_LEFT, 0, ID_LBL_VID_FMT, Inst, Font);
            Cmb_Vid_Fmt   := Make_Child (Wnd, "COMBOBOX", "", CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_TABSTOP, 0, ID_CMB_VID_FMT, Inst, Font);
            Lbl_Img_Fmt   := Make_Child (Wnd, "STATIC", "Img:", SS_LEFT, 0, ID_LBL_IMG_FMT, Inst, Font);
            Cmb_Img_Fmt   := Make_Child (Wnd, "COMBOBOX", "", CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_TABSTOP, 0, ID_CMB_IMG_FMT, Inst, Font);

            Chk_Aspect_43  := Make_Child (Wnd, "BUTTON", "4:3 CRT", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_ASPECT_43, Inst, Font);
            Chk_CLAHE      := Make_Child (Wnd, "BUTTON", "CLAHE", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_CLAHE, Inst, Font);
            Chk_Deband     := Make_Child (Wnd, "BUTTON", "Deband", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DEBAND, Inst, Font);
            Chk_Temporal   := Make_Child (Wnd, "BUTTON", "Temporal", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_TEMPORAL, Inst, Font);
            Chk_Bilinear_C := Make_Child (Wnd, "BUTTON", "Smooth Chroma", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_BILINEAR_CH, Inst, Font);

            Chk_DC_Remove := Make_Child (Wnd, "BUTTON", "DC/De-click", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DC_REMOVE, Inst, Font);
            Chk_True_Peak := Make_Child (Wnd, "BUTTON", "Limit -1dB", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_TRUE_PEAK, Inst, Font);
            Chk_Normalize := Make_Child (Wnd, "BUTTON", "Normalize", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_NORMALIZE, Inst, Font);
            Chk_Noise_Shp := Make_Child (Wnd, "BUTTON", "Noise Shape", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_NOISE_SHAPE, Inst, Font);
            Chk_PS1_Gauss := Make_Child (Wnd, "BUTTON", "PS1 Warm", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_PS1_GAUSS, Inst, Font);
            Chk_De_Emph   := Make_Child (Wnd, "BUTTON", "De-Emph", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_DE_EMPH, Inst, Font);
            Chk_WAV24     := Make_Child (Wnd, "BUTTON", "24-bit", BS_AUTOCHECKBOX or WS_TABSTOP, 0, ID_CHK_WAV24, Inst, Font);
            Lbl_Aud_Rate  := Make_Child (Wnd, "STATIC", "Rate:", SS_LEFT, 0, ID_LBL_AUD_RATE, Inst, Font);
            Cmb_Aud_Rate  := Make_Child (Wnd, "COMBOBOX", "", CBS_DROPDOWNLIST or CBS_HASSTRINGS or WS_TABSTOP, 0, ID_CMB_AUD_RATE, Inst, Font);

            declare
               procedure Add_Cmb (H : HWND; S : String) is
                  W_S : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (S);
               begin
                  Discard (SendMessageW (H, CB_ADDSTRING, 0, Addr_To_LPARAM (W_S (0)'Address)));
               end Add_Cmb;
            begin
               Add_Cmb (Cmb_Preset, "Custom");
               Add_Cmb (Cmb_Preset, "Archival Raw");
               Add_Cmb (Cmb_Preset, "4:3 CRT Authentic");
               Add_Cmb (Cmb_Preset, "Clean 2x Upscale");
               Add_Cmb (Cmb_Preset, "Broadcast Audio");
               Set_Combo_Sel (Cmb_Preset, 0);

               Add_Cmb (Cmb_Alpha, "PSX Alpha");
               Add_Cmb (Cmb_Alpha, "Opaque");
               Add_Cmb (Cmb_Alpha, "STP Only");
               Set_Combo_Sel (Cmb_Alpha, 0);

               Add_Cmb (Cmb_Scale, "1x");
               Add_Cmb (Cmb_Scale, "2x");
               Add_Cmb (Cmb_Scale, "3x");
               Add_Cmb (Cmb_Scale, "4x");
               Set_Combo_Sel (Cmb_Scale, 0);

               Add_Cmb (Cmb_Scaler, "Lanczos");
               Add_Cmb (Cmb_Scaler, "Bicubic");
               Set_Combo_Sel (Cmb_Scaler, 0);

               Add_Cmb (Cmb_Vid_Fmt, "AVI");
               Add_Cmb (Cmb_Vid_Fmt, "Y4M");
               Add_Cmb (Cmb_Vid_Fmt, "PNG");
               Add_Cmb (Cmb_Vid_Fmt, "BMP");
               Set_Combo_Sel (Cmb_Vid_Fmt, 0);

               Add_Cmb (Cmb_Img_Fmt, "PNG");
               Add_Cmb (Cmb_Img_Fmt, "BMP");
               Set_Combo_Sel (Cmb_Img_Fmt, 0);

               Add_Cmb (Cmb_Aud_Rate, "Native");
               Add_Cmb (Cmb_Aud_Rate, "44.1kHz");
               Add_Cmb (Cmb_Aud_Rate, "48kHz");
               Set_Combo_Sel (Cmb_Aud_Rate, 0);
            end;

            Lbl_Info   := Make_Child (Wnd, "STATIC", "No item selected.", SS_LEFT or SS_NOPREFIX, 0, ID_INFO_LABEL, Inst, Font);
            Prog_Bar   := Make_Child (Wnd, "msctls_progress32", "", 0, 0, ID_PROGRESS_BAR, Inst, Font);
            Lbl_Status := Make_Child
              (Wnd, "STATIC",
               "Ready (" & Trim (Positive'Image (PSX.Concurrency.Default_Worker_Count), Both)
               & " worker threads available). Drag & drop a disc or PS1 file to begin.",
               SS_LEFT or SS_NOPREFIX, 0, ID_STATUS_LABEL, Inst, Font);

            Load_Settings;
            Suppress_Filter_Change := False;
            Suppress_Option_Evt    := False;

            DragAcceptFiles (Wnd, 1);
            Current_DPI := Query_Window_DPI (Wnd);
            Worker_Mailbox.Set_Notify_Wnd (Wnd);
            Rebuild_UI_Font;
            Set_UI_Busy (False);
            Layout_Controls (Wnd);
            PSX.GUI.GIF.Initialize;
            Discard (SetTimer (Wnd, TIMER_PROGRESS_ID, 100, System.Null_Address));
            if Ada.Command_Line.Argument_Count >= 1 then
               Discard (PostMessageW (Wnd, WM_APP_AUTO_OPEN, 0, 0));
            end if;
            return 0;

         when WM_APP_AUTO_OPEN =>
            if Ada.Command_Line.Argument_Count >= 1 then
               Open_Path_Action (Wnd, Ada.Command_Line.Argument (1));
            end if;
            return 0;

         when WM_DROPFILES =>
            declare
               Drop    : constant HDROP := WPARAM_To_HDROP (W_Param);
               Buf     : aliased Win_WCHAR_Array (0 .. 4095) := (others => WCHAR_Nul);
               Got_Len : constant UINT := DragQueryFileW (Drop, 0, Buf (0)'Address, DWORD (Buf'Length));
            begin
               DragFinish (Drop);
               if Got_Len > 0 and then not Worker_Mailbox.Is_Busy then
                  Open_Path_Action (Wnd, Wide_To_UTF8 (Buf, Natural (Got_Len)));
               end if;
            end;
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
               PS       : aliased PAINTSTRUCT;
               DC       : constant HDC := BeginPaint (Wnd, PS'Access);
               Client   : aliased RECT;
               Paint_Ok : Boolean := True;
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
                     Paint_Ok := False;
               end;
               Discard (EndPaint (Wnd, PS'Access));
               if not Paint_Ok and then Lbl_Status /= Null_Handle then
                  Set_Text (Lbl_Status, "Preview render error.");
               end if;
            end;
            return 0;

         when WM_HSCROLL =>
            if not Worker_Mailbox.Is_Busy and then Trk_Timeline /= Null_Handle then
               declare
                  Scroll_Code : constant WORD := WORD (W_Param and 16#FFFF#);
                  Is_Commit   : constant Boolean := (Scroll_Code = TB_ENDTRACK);
                  Pos         : constant Integer := Integer (SendMessageW (Trk_Timeline, TBM_GETPOS, 0, 0));
               begin
                  User_Dragging_Thumb := not Is_Commit;
                  if Pos >= 0 then
                     if not Standalone_Mode
                       and then Selected_Index >= 0
                       and then Selected_Index < Integer (Current_Catalog.Items.Length)
                     then
                        declare
                           It : constant PSX.Index.Disc_Item := Current_Catalog.Items.Element (Selected_Index);
                        begin
                           if It.Kind = PSX.Index.Kind_Video_STR then
                              declare
                                 Tot   : constant Natural := Natural'Max (1, Natural'Max (It.Frame_Count, Preview_Frame_Total));
                                 New_F : constant Natural := Natural'Min (Pos, Tot - 1);
                              begin
                                 if New_F /= Preview_Frame then
                                    Preview_Frame := New_F;
                                    Sync_Timeline_UI;
                                    Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => False);
                                 elsif Is_Commit and then Integer (Preview_Frame) /= Last_Requested_Frame then
                                    Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => False);
                                 end if;
                                 if Is_Commit and then Video_Playing then
                                    Play_Start_Time := Ada.Real_Time.Clock;
                                    Play_Base_Frame := Preview_Frame;
                                    if UI_Aud_Frames > 0 then
                                       declare
                                          FPS     : constant Positive := Positive'Max (1, It.FPS_Num);
                                          Start_F : constant Natural :=
                                            Natural'Min
                                              (UI_Aud_Frames,
                                               Natural ((U64 (Preview_Frame) * U64 (UI_Aud_Rate)) / U64 (FPS)));
                                       begin
                                          PSX.GUI.Audio.Play_Loaded (Start_Frame => Start_F);
                                       end;
                                    end if;
                                 end if;
                              end;
                           elsif It.Kind = PSX.Index.Kind_Image_TIM then
                              declare
                                 New_P : constant Natural := Natural'Min (Pos, UI_Pal_Cnt - 1);
                              begin
                                 if New_P /= Preview_Palette then
                                    Preview_Palette := New_P;
                                    Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => False);
                                 end if;
                              end;
                           elsif UI_Aud_Frames > 0 then
                              declare
                                 Target_F : constant Natural :=
                                   Natural ((U64 (Natural'Min (1000, Pos)) * U64 (UI_Aud_Frames)) / 1000);
                              begin
                                 UI_Aud_Pos := Target_F;
                                 Sync_Timeline_UI;
                                 if Is_Commit then
                                    Set_Text (Btn_Play_Aud, "Pause");
                                    PSX.GUI.Audio.Play_Loaded (Start_Frame => Target_F);
                                 end if;
                              end;
                           end if;
                        end;
                     elsif Standalone_Mode and then UI_Aud_Frames > 0 then
                        declare
                           Target_F : constant Natural :=
                             Natural ((U64 (Natural'Min (1000, Pos)) * U64 (UI_Aud_Frames)) / 1000);
                        begin
                           UI_Aud_Pos := Target_F;
                           Sync_Timeline_UI;
                           if Is_Commit then
                              Set_Text (Btn_Play_Aud, "Pause");
                              PSX.GUI.Audio.Play_Loaded (Start_Frame => Target_F);
                           end if;
                        end;
                     elsif Standalone_Mode
                       and then Standalone_Kind = PSX.App.Controller.Standalone_Image_TIM
                     then
                        declare
                           New_P : constant Natural := Natural'Min (Pos, UI_Pal_Cnt - 1);
                        begin
                           if New_P /= Preview_Palette then
                              Preview_Palette := New_P;
                              Request_Standalone_Preview (Bump_Gen => False);
                           end if;
                        end;
                     end if;
                  end if;
               end;
            end if;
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
            elsif W_Param = TIMER_VIDEO_ID then
               if Video_Playing
                 and then Selected_Index >= 0
                 and then Selected_Index < Integer (Current_Catalog.Items.Length)
                 and then Current_Catalog.Items.Element (Selected_Index).Kind = PSX.Index.Kind_Video_STR
               then
                  if not User_Dragging_Thumb then
                     declare
                        use type Ada.Real_Time.Time;
                        It              : constant PSX.Index.Disc_Item :=
                          Current_Catalog.Items.Element (Selected_Index);
                        FPS             : constant Positive := Positive'Max (1, It.FPS_Num);
                        Tot             : constant Natural :=
                          Natural'Max (1, Natural'Max (It.Frame_Count, Preview_Frame_Total));
                        Target_Frame    : Natural := Preview_Frame;
                        Use_Audio_Clock : Boolean := False;
                     begin
                        if UI_Aud_Frames > 0 then
                           declare
                              Aud_Playing  : Boolean;
                              Cur_F, Tot_F : Natural;
                              Cur_R        : PSX.Audio.Sample_Rate_Hz;
                           begin
                              PSX.GUI.Audio.Get_Playback_State (Aud_Playing, Cur_F, Tot_F, Cur_R);
                              if Aud_Playing then
                                 Target_Frame := Natural ((U64 (Cur_F) * U64 (FPS)) / U64 (Cur_R));
                                 Use_Audio_Clock := True;
                              end if;
                           end;
                        end if;

                        if not Use_Audio_Clock then
                           declare
                              Now     : constant Ada.Real_Time.Time := Ada.Real_Time.Clock;
                              Elapsed : Duration := 0.0;
                           begin
                              if Now > Play_Start_Time then
                                 Elapsed := Ada.Real_Time.To_Duration (Now - Play_Start_Time);
                              end if;
                              if Elapsed >= 0.0 then
                                 Target_Frame :=
                                   Play_Base_Frame
                                   + Natural (Float'Floor (Float (Elapsed) * Float (FPS)));
                              end if;
                           end;
                        end if;

                        if Target_Frame >= Tot then
                           Stop_Media_Playback (Wnd);
                        else
                           if Target_Frame /= Preview_Frame then
                              Preview_Frame := Target_Frame;
                              Sync_Timeline_UI;
                           end if;
                           if not Worker_Mailbox.Is_Preview_Busy
                             and then Integer (Target_Frame) /= Last_Requested_Frame
                           then
                              Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => False);
                           end if;
                        end if;
                     end;
                  end if;
               else
                  Stop_Media_Playback (Wnd);
               end if;
            elsif W_Param = TIMER_VID_PREP_ID then
               if Standalone_Mode
                 or else Video_Prepared
                 or else Selected_Index < 0
                 or else Selected_Index >= Integer (Current_Catalog.Items.Length)
                 or else Current_Catalog.Items.Element (Selected_Index).Kind /= PSX.Index.Kind_Video_STR
               then
                  Discard (KillTimer (Wnd, TIMER_VID_PREP_ID));
               elsif Worker_Mailbox.Is_Busy then
                  Discard (KillTimer (Wnd, TIMER_VID_PREP_ID));
               elsif User_Dragging_Thumb or else Worker_Mailbox.Is_Preview_Busy then
                  --  Wait briefly so background prepare never displaces an active Frame-1 decode or drag.
                  Discard (SetTimer (Wnd, TIMER_VID_PREP_ID, 150, System.Null_Address));
               else
                  Discard (KillTimer (Wnd, TIMER_VID_PREP_ID));
                  Request_Video_Prepare;
               end if;
            elsif W_Param = TIMER_PROGRESS_ID then
               if Worker_Mailbox.Is_Busy then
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

               if not Video_Playing and then not User_Dragging_Thumb and then UI_Aud_Frames > 0 then
                  declare
                     Playing : Boolean;
                     Cur_F, Tot_F : Natural;
                     Cur_R : PSX.Audio.Sample_Rate_Hz;
                  begin
                     PSX.GUI.Audio.Get_Playback_State (Playing, Cur_F, Tot_F, Cur_R);
                     if Playing then
                        UI_Aud_Pos := Cur_F;
                        Sync_Timeline_UI;
                     elsif Cur_F > 0 and then Cur_F >= Tot_F then
                        Set_Text (Btn_Play_Aud, "Play");
                     end if;
                  end;
               end if;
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
                        "PS1 Discs & Media (*.bin;*.cue;*.iso;*.mdf;*.ecm;*.img;*.tim;*.vag;*.str;*.xa;*.bs)|"
                        & "*.bin;*.cue;*.iso;*.mdf;*.ecm;*.img;*.tim;*.vag;*.str;*.xa;*.bs|"
                        & "PS1 Disc Images (*.bin;*.cue;*.iso;*.mdf;*.ecm;*.img)|*.bin;*.cue;*.iso;*.mdf;*.ecm;*.img|"
                        & "Standalone PS1 Files (*.tim;*.vag;*.str;*.xa;*.bs)|*.tim;*.vag;*.str;*.xa;*.bs|"
                        & "All Files (*.*)|*.*|",
                        "Open PlayStation 1 Disc or Media File", False);
                  begin
                     if Path'Length > 0 then
                        Open_Path_Action (Wnd, Path);
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_LOAD_IDX and then Notify = BN_CLICKED then
                  declare
                     Path : constant String := Show_File_Dialog
                       (Wnd, "PSX Index Files (*.idx)|*.idx|All Files (*.*)|*.*|",
                        "Load Disc Index", False);
                  begin
                     if Path'Length > 0 then
                        Open_Path_Action (Wnd, Path);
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

               elsif Ctrl_ID = ID_BTN_BROWSE_OUT and then Notify = BN_CLICKED then
                  declare
                     Picked : constant String := Show_Folder_Dialog (Wnd, "Select Output Directory");
                  begin
                     if Picked'Length > 0 then
                        Out_Dir_Customized := True;
                        Set_Text (Edt_Out_Dir, Picked);
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_OPEN_OUT and then Notify = BN_CLICKED then
                  declare
                     Out_D : constant String := Active_Out_Dir;
                  begin
                     if Out_D'Length > 0 then
                        declare
                           Dir_Ready : Boolean := Ada.Directories.Exists (Out_D);
                        begin
                           if not Dir_Ready then
                              begin
                                 Ada.Directories.Create_Path (Out_D);
                                 Dir_Ready := Ada.Directories.Exists (Out_D);
                              exception
                                 when Ada.IO_Exceptions.Name_Error
                                    | Ada.IO_Exceptions.Use_Error =>
                                    --  rationale: best-effort folder creation before checking Exists for ShellExecuteW
                                    Dir_Ready := False;
                              end;
                           end if;
                           if Dir_Ready then
                              declare
                                 Op_W  : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul ("explore");
                                 Dir_W : aliased Win_WCHAR_Array := UTF8_To_Wide_Nul (Out_D);
                              begin
                                 Discard (ShellExecuteW
                                   (Wnd, Op_W (0)'Address, Dir_W (0)'Address,
                                    System.Null_Address, System.Null_Address, SW_SHOWNORMAL));
                              end;
                           else
                              Set_Text (Lbl_Status, "Output folder does not exist yet: " & Out_D);
                           end if;
                        end;
                     end if;
                  end;

               elsif Ctrl_ID = ID_EDT_OUTDIR and then Notify = EN_CHANGE then
                  if not Suppress_Option_Evt then
                     Out_Dir_Customized := (Trim (Get_Window_Text (Edt_Out_Dir), Both)'Length > 0);
                  end if;

               elsif Ctrl_ID = ID_CMB_PRESET and then Notify = CBN_SELCHANGE then
                  if not Suppress_Option_Evt then
                     Apply_Preset (Get_Combo_Sel (Cmb_Preset));
                     Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => True);
                     if not Standalone_Mode
                       and then Selected_Index >= 0
                       and then Selected_Index < Integer (Current_Catalog.Items.Length)
                       and then Current_Catalog.Items.Element (Selected_Index).Kind = PSX.Index.Kind_Video_STR
                     then
                        Video_Prepared := False;
                        Update_Play_Button_State;
                        Discard (SetTimer (Wnd, TIMER_VID_PREP_ID, 200, System.Null_Address));
                     end if;
                  end if;

               elsif Ctrl_ID = ID_BTN_EXTRACT_ONE and then Notify = BN_CLICKED then
                  Stop_Media_Playback (Wnd);
                  if Standalone_Mode then
                     declare
                        Out_Dir : constant String := Active_Out_Dir;
                        Req     : Worker_Request_Access := new Worker_Request'
                          (Kind        => Cmd_Convert_Standalone,
                           Disc_Path   => Standalone_Path,
                           Out_Dir     => To_Unbounded_String (Out_Dir),
                           Palette_Idx => Preview_Palette,
                           Opts        => Current_Export_Options,
                           others      => <>);
                     begin
                        Submit_Worker (Req, Acc);
                        if Acc then
                           Set_UI_Busy (True);
                           Start_Extracting_Animation (Wnd);
                           Set_Text (Lbl_Status, "Converting standalone file...");
                        end if;
                     end;
                  else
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
                              Out_Dir : constant String := Active_Out_Dir;
                           begin
                              if Natural (Chosen.Length) = 1 then
                                 declare
                                    It  : constant PSX.Index.Disc_Item := Chosen.First_Element;
                                    Req : Worker_Request_Access := new Worker_Request'
                                      (Kind        => Cmd_Extract_One,
                                       Disc_Path   => Current_Catalog.Disc_Path,
                                       Out_Dir     => To_Unbounded_String (Out_Dir),
                                       Parent_Path => To_Unbounded_String (Parent_Path_Of (It.Parent_ID)),
                                       Item        => It,
                                       Items       => <>,
                                       Catalog     => <>,
                                       Frame_Idx   => Preview_Frame,
                                       Palette_Idx => Preview_Palette,
                                       Item_Gen    => 0,
                                       Load_Audio  => False,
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
                                       Parent_Path => Null_Unbounded_String,
                                       Item        => <>,
                                       Items       => Chosen,
                                       Catalog     => Current_Catalog,
                                       Frame_Idx   => 0,
                                       Palette_Idx => 0,
                                       Item_Gen    => 0,
                                       Load_Audio  => False,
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
                  end if;

               elsif Ctrl_ID = ID_BTN_EXTRACT_ALL and then Notify = BN_CLICKED then
                  Stop_Media_Playback (Wnd);
                  if not Current_Catalog.Items.Is_Empty then
                     declare
                        Out_Dir : constant String := Active_Out_Dir;
                     begin
                        if Is_Filter_Active and then not Visible_Items.Is_Empty then
                           declare
                              Vis_Chosen : PSX.IO.Index_File.Item_Vectors.Vector;
                           begin
                              for Cat_Idx of Visible_Items loop
                                 if Cat_Idx < Natural (Current_Catalog.Items.Length) then
                                    Vis_Chosen.Append (Current_Catalog.Items.Element (Cat_Idx));
                                 end if;
                              end loop;
                              declare
                                 Req : Worker_Request_Access := new Worker_Request'
                                   (Kind      => Cmd_Extract_Selected,
                                    Disc_Path => Current_Catalog.Disc_Path,
                                    Out_Dir   => To_Unbounded_String (Out_Dir),
                                    Items     => Vis_Chosen,
                                    Catalog   => Current_Catalog,
                                    Opts      => Current_Export_Options,
                                    others    => <>);
                              begin
                                 Submit_Worker (Req, Acc);
                                 if Acc then
                                    Set_UI_Busy (True);
                                    Start_Extracting_Animation (Wnd);
                                    Set_Text (Lbl_Status, "Extracting filtered visible items...");
                                 end if;
                              end;
                           end;
                        else
                           declare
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
                           Stop_Media_Playback (Wnd);
                           Set_Text (Lbl_Info, "No item selected.");
                           Populate_List;
                        end if;
                     end;
                  end if;

               elsif Ctrl_ID = ID_EDT_SEARCH and then Notify = EN_CHANGE then
                  if not Suppress_Filter_Change and then List_Items /= Null_Handle then
                     Search_Query := To_Unbounded_String (Get_Window_Text (Edt_Search));
                     Stop_Media_Playback (Wnd);
                     Set_Text (Lbl_Info, "No item selected.");
                     Populate_List;
                  end if;

               elsif Ctrl_ID = ID_BTN_CLEAR_SRCH and then Notify = BN_CLICKED then
                  if Length (Search_Query) > 0 then
                     Suppress_Filter_Change := True;
                     Set_Text (Edt_Search, "");
                     Search_Query := Null_Unbounded_String;
                     Suppress_Filter_Change := False;
                     Stop_Media_Playback (Wnd);
                     Set_Text (Lbl_Info, "No item selected.");
                     Populate_List;
                  end if;

               elsif Ctrl_ID = ID_EDT_EXCLUDE and then Notify = EN_CHANGE then
                  if not Suppress_Filter_Change and then List_Items /= Null_Handle then
                     Exclude_Query := To_Unbounded_String (Get_Window_Text (Edt_Exclude));
                     Stop_Media_Playback (Wnd);
                     Set_Text (Lbl_Info, "No item selected.");
                     Populate_List;
                  end if;

               elsif Ctrl_ID = ID_BTN_CLEAR_EXCL and then Notify = BN_CLICKED then
                  if Length (Exclude_Query) > 0 then
                     Suppress_Filter_Change := True;
                     Set_Text (Edt_Exclude, "");
                     Exclude_Query := Null_Unbounded_String;
                     Suppress_Filter_Change := False;
                     Stop_Media_Playback (Wnd);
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
                        Video_Prepared := False;
                        Discard (KillTimer (Wnd, TIMER_VID_PREP_ID));
                        Stop_Media_Playback (Wnd);
                        Set_Text (Lbl_Info, "No item selected.");
                        Sync_Timeline_UI;
                        Update_Play_Button_State;
                     elsif New_Cat /= Selected_Index then
                        Selected_Index      := New_Cat;
                        Preview_Frame       := 0;
                        Preview_Frame_Total := Current_Catalog.Items.Element (New_Cat).Frame_Count;
                        Preview_Palette     := 0;
                        UI_Aud_Frames       := 0;
                        UI_Aud_Pos          := 0;
                        Video_Prepared      := False;
                        Discard (KillTimer (Wnd, TIMER_VID_PREP_ID));
                        Stop_Media_Playback (Wnd);
                        PSX.GUI.Audio.Clear_Loaded;
                        Update_Play_Button_State;
                        Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => True);
                        if Current_Catalog.Items.Element (New_Cat).Kind = PSX.Index.Kind_Video_STR then
                           --  Defer full-video index & audio load until selection settles (200 ms)
                           --  so rapid video switching only decodes Frame 1 (~10 ms); Play stays
                           --  disabled until Prev_Video_Ready confirms the current video is ready.
                           Discard (SetTimer (Wnd, TIMER_VID_PREP_ID, 200, System.Null_Address));
                        end if;
                     else
                        Update_Info_Label (Current_Catalog.Items.Element (Selected_Index), Sel_N);
                     end if;
                  end;

               elsif Ctrl_ID = ID_BTN_PREV and then Notify = BN_CLICKED then
                  Step_Prev_Next (Wnd, -1);

               elsif Ctrl_ID = ID_BTN_NEXT and then Notify = BN_CLICKED then
                  Step_Prev_Next (Wnd, 1);

               elsif Ctrl_ID = ID_BTN_PLAY_AUD and then Notify = BN_CLICKED then
                  Start_Or_Toggle_Playback (Wnd);

               elsif Ctrl_ID = ID_BTN_STOP_AUD and then Notify = BN_CLICKED then
                  Stop_Media_Playback (Wnd);
                  UI_Aud_Pos := 0;
                  Sync_Timeline_UI;

               elsif (Ctrl_ID in ID_CHK_DEBLOCK | ID_CHK_DERING | ID_CHK_SHARPEN | ID_CHK_LINEAR
                               | ID_CHK_ASPECT_43 | ID_CHK_CLAHE | ID_CHK_DEBAND
                               | ID_CHK_BILINEAR_CH | ID_CHK_DC_REMOVE
                               | ID_CHK_TRUE_PEAK | ID_CHK_NORMALIZE
                               | ID_CHK_NOISE_SHAPE | ID_CHK_PS1_GAUSS | ID_CHK_DE_EMPH
                      and then Notify = BN_CLICKED)
                 or else (Ctrl_ID in ID_CMB_SCALE | ID_CMB_SCALER | ID_CMB_AUD_RATE | ID_CMB_ALPHA
                          and then Notify = CBN_SELCHANGE)
               then
                  if not Suppress_Option_Evt then
                     Set_Combo_Sel (Cmb_Preset, 0);
                     if Standalone_Mode then
                        Stop_Media_Playback (Wnd);
                        Request_Standalone_Preview;
                     elsif Selected_Index >= 0
                       and then Selected_Index < Integer (Current_Catalog.Items.Length)
                     then
                        declare
                           It : constant PSX.Index.Disc_Item :=
                             Current_Catalog.Items.Element (Selected_Index);
                        begin
                           if It.Kind = PSX.Index.Kind_Video_STR
                             and then Ctrl_ID in ID_CHK_DEBLOCK | ID_CHK_DERING | ID_CHK_SHARPEN
                                               | ID_CHK_LINEAR | ID_CHK_ASPECT_43 | ID_CHK_CLAHE
                                               | ID_CHK_DEBAND | ID_CHK_BILINEAR_CH
                                               | ID_CMB_SCALE | ID_CMB_SCALER
                           then
                              Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => True);
                              if not Video_Prepared then
                                 Update_Play_Button_State;
                                 Discard (SetTimer (Wnd, TIMER_VID_PREP_ID, 200, System.Null_Address));
                              end if;
                           elsif It.Kind = PSX.Index.Kind_Image_TIM and then Ctrl_ID = ID_CMB_ALPHA then
                              Request_Selected_Preview (Load_Vid_Audio => False);
                           elsif It.Kind in PSX.Index.Kind_Audio_XA | PSX.Index.Kind_Audio_CDDA
                                          | PSX.Index.Kind_Audio_SPU
                             and then Ctrl_ID in ID_CHK_DC_REMOVE | ID_CHK_TRUE_PEAK
                                               | ID_CHK_NORMALIZE | ID_CHK_NOISE_SHAPE
                                               | ID_CHK_PS1_GAUSS | ID_CHK_DE_EMPH | ID_CMB_AUD_RATE
                           then
                              Stop_Media_Playback (Wnd);
                              UI_Aud_Frames := 0;
                              UI_Aud_Pos    := 0;
                              PSX.GUI.Audio.Clear_Loaded;
                              Update_Play_Button_State;
                              Request_Selected_Preview (Load_Vid_Audio => False, Bump_Gen => True);
                           end if;
                        end;
                     end if;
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
                  if not Out_Dir_Customized then
                     Suppress_Option_Evt := True;
                     Set_Text (Edt_Out_Dir, Default_Out_Dir (To_String (Current_Catalog.Disc_Path)));
                     Suppress_Option_Evt := False;
                  end if;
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
               St           : Status_Code;
               Txt          : Status_Message_Buf;
               Len          : Natural;
               Item         : Preview_Payload;
               Got          : Boolean;
               Need_Repaint : Boolean := True;
            begin
               Worker_Mailbox.Get_Result (St, Txt, Len);
               Preview_Box.Take (Item, Got);
               --  Reject late payloads from an earlier selection/option generation so rapid
               --  video switching can never enable Play or paint frames for a previous item.
               if Got and then Item.Item_Gen /= Worker_Mailbox.Latest_Item_Gen then
                  PSX.IO.Files.Free_Bytes (Item.Img_BGRA);
                  Got := False;
               end if;
               if Got then
                  if Standalone_Mode and then Item.SA_Kind /= PSX.App.Controller.Standalone_Unknown then
                     Standalone_Kind := Item.SA_Kind;
                  end if;
                  case Item.Kind is
                     when Prev_Image =>
                        --  Background_Worker already handed off Raw_Bytes via Load_PCM_Bytes
                        --  when Item.Has_Audio is True, so only clear audio if neither kept nor replaced.
                        Clear_UI_Preview (Keep_Audio => Item.Keep_Audio or else Item.Has_Audio);
                        UI_Img_W    := Item.Img_W;
                        UI_Img_H    := Item.Img_H;
                        UI_Pal_Cnt  := Item.Pal_Cnt;
                        UI_Img_BGRA := Item.Img_BGRA;
                        if Item.Frame_Total > 0 then
                           Preview_Frame_Total := Item.Frame_Total;
                        end if;
                        if Item.Has_Audio and then Item.Aud_Frames > 0 then
                           UI_Aud_Rate    := Item.Aud_Rate;
                           UI_Aud_Ch      := Item.Aud_Ch;
                           UI_Aud_Frames  := Item.Aud_Frames;
                           UI_Aud_Pos     := 0;
                           Video_Prepared := True;
                        end if;
                     when Prev_Video_Ready =>
                        --  Phase 2 metadata/audio update: preserve already-painted Frame 1 without flicker.
                        Need_Repaint   := False;
                        Video_Prepared := True;
                        if Item.Frame_Total > 0 then
                           Preview_Frame_Total := Item.Frame_Total;
                        end if;
                        if Item.Has_Audio and then Item.Aud_Frames > 0 then
                           UI_Aud_Rate   := Item.Aud_Rate;
                           UI_Aud_Ch     := Item.Aud_Ch;
                           UI_Aud_Frames := Item.Aud_Frames;
                           UI_Aud_Pos    := 0;
                        end if;
                     when Prev_Audio =>
                        Clear_UI_Preview (Keep_Audio => True);
                        UI_Aud_Rate   := Item.Aud_Rate;
                        UI_Aud_Ch     := Item.Aud_Ch;
                        UI_Aud_Frames := Item.Aud_Frames;
                        UI_Aud_Pos    := 0;
                     when Prev_Clear =>
                        Clear_UI_Preview (Keep_Audio => False);
                     when Prev_None =>
                        Need_Repaint := False;
                  end case;
                  Sync_Timeline_UI;
                  Update_Play_Button_State;
                  Set_Text (Lbl_Status, Txt (1 .. Len));
                  if Need_Repaint then
                     Invalidate_Preview (Wnd);
                  end if;
               end if;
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
            Save_Settings;
            Discard (KillTimer (Wnd, TIMER_GIF_ID));
            Discard (KillTimer (Wnd, TIMER_PROGRESS_ID));
            Discard (KillTimer (Wnd, TIMER_VIDEO_ID));
            Discard (KillTimer (Wnd, TIMER_VID_PREP_ID));
            Video_Playing := False;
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

   function Handle_Global_Shortcut (M : MSG) return Boolean is
      Foc : constant HWND := GetFocus;
   begin
      if M.message /= WM_KEYDOWN or else Worker_Mailbox.Is_Busy then
         return False;
      end if;
      --  Do not hijack keys while user is typing in Search, Exclude, or Output path edits
      if Foc = Edt_Search or else Foc = Edt_Exclude or else Foc = Edt_Out_Dir then
         return False;
      end if;

      if M.w_Param = VK_A and then GetKeyState (VK_CONTROL) < 0 then
         if not Visible_Items.Is_Empty then
            declare
               Last_Idx : constant Natural := Natural (Visible_Items.Length) - 1;
               Range_L  : constant LPARAM := LPARAM (Interfaces.Unsigned_64 (Last_Idx) * 65536);
            begin
               Discard (SendMessageW (List_Items, LB_SELITEMRANGE, 1, Range_L));
               Update_Selection_UI;
            end;
         end if;
         return True;
      elsif M.w_Param = VK_LEFT then
         Step_Prev_Next (Main_Wnd, -1);
         return True;
      elsif M.w_Param = VK_RIGHT then
         Step_Prev_Next (Main_Wnd, 1);
         return True;
      elsif M.w_Param = VK_PRIOR then
         Step_Prev_Next (Main_Wnd, -10);
         return True;
      elsif M.w_Param = VK_NEXT then
         Step_Prev_Next (Main_Wnd, 10);
         return True;
      elsif M.w_Param = VK_SPACE and then Foc /= List_Items then
         Start_Or_Toggle_Playback (Main_Wnd);
         return True;
      end if;
      return False;
   end Handle_Global_Shortcut;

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
         CW_USEDEFAULT, CW_USEDEFAULT, Scale_Px (1120), Scale_Px (720),
         Null_Handle, Null_Handle, Inst, System.Null_Address);

      if Main_Wnd = Null_Handle then
         PSX.GUI.Audio.Shutdown;
         Shutdown_Worker_Mailbox;
         return 1;
      end if;

      Discard (ShowWindow (Main_Wnd, SW_SHOW));
      Discard (UpdateWindow (Main_Wnd));

      while GetMessageW (M'Access, Null_Handle, 0, 0) > 0 loop
         if not Handle_Global_Shortcut (M) then
            Discard (TranslateMessage (M'Access));
            Discard (DispatchMessageW (M'Access));
         end if;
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
