with Interfaces;
with Interfaces.C;
with Interfaces.C.Strings;
with System;

package Win32_Bindings is

   subtype HANDLE     is System.Address;
   subtype HWND       is System.Address;
   subtype HINSTANCE  is System.Address;
   subtype HMENU      is System.Address;
   subtype HDC        is System.Address;
   subtype HICON      is System.Address;
   subtype HCURSOR    is System.Address;
   subtype HBRUSH     is System.Address;
   subtype HFONT      is System.Address;
   subtype HGDIOBJ    is System.Address;
   subtype HBITMAP    is System.Address;
   subtype HRSRC      is System.Address;
   subtype HGLOBAL    is System.Address;
   subtype HWAVEOUT   is System.Address;
   subtype HDROP      is System.Address;
   subtype PIDLIST_ABSOLUTE is System.Address;
   subtype GpImage    is System.Address;
   subtype GpGraphics is System.Address;
   subtype IStream    is System.Address;

   subtype UINT      is Interfaces.Unsigned_32;
   subtype DWORD     is Interfaces.Unsigned_32;
   subtype WORD      is Interfaces.Unsigned_16;
   subtype WIN_LONG  is Interfaces.Integer_32;
   subtype BOOL      is Interfaces.Integer_32;
   subtype COLORREF  is Interfaces.Unsigned_32;
   subtype HRESULT   is Interfaces.Integer_32;
   subtype GpStatus  is Interfaces.Integer_32;
   subtype WPARAM    is Interfaces.Unsigned_64;
   subtype LPARAM    is Interfaces.Integer_64;
   subtype LRESULT   is Interfaces.Integer_64;
   subtype MMRESULT  is Interfaces.Unsigned_32;
   use type Interfaces.Unsigned_32;
   use type Interfaces.C.int;

   --  UTF-16LE wide-character support for Win32 Unicode (*W) APIs
   subtype Win_WCHAR is Interfaces.Unsigned_16;
   type Win_WCHAR_Array is array (Natural range <>) of aliased Win_WCHAR
     with Convention => C;
   WCHAR_Nul : constant Win_WCHAR := 0;
   CP_UTF8   : constant UINT  := 65001;

   Null_Handle : constant System.Address := System.Null_Address;

   --  Window Styles
   WS_OVERLAPPEDWINDOW : constant DWORD := 16#00CF_0000#;
   WS_VISIBLE          : constant DWORD := 16#1000_0000#;
   WS_CHILD            : constant DWORD := 16#4000_0000#;
   WS_BORDER           : constant DWORD := 16#0080_0000#;
   WS_VSCROLL          : constant DWORD := 16#0020_0000#;
   WS_TABSTOP          : constant DWORD := 16#0001_0000#;
   WS_EX_CLIENTEDGE    : constant DWORD := 16#0000_0200#;

   --  ListBox styles & messages
   LBS_NOTIFY           : constant DWORD := 16#0001#;
   LBS_NOINTEGRALHEIGHT : constant DWORD := 16#0100#;
   LBS_EXTENDEDSEL      : constant DWORD := 16#0800#; -- Shift/Ctrl multi-select
   LB_ADDSTRING         : constant UINT  := 16#0180#;
   LB_RESETCONTENT      : constant UINT  := 16#0184#;
   LB_GETSEL            : constant UINT  := 16#0187#;
   LB_GETCURSEL         : constant UINT  := 16#0188#;
   LB_SETCURSEL         : constant UINT  := 16#0186#;
   LB_GETSELCOUNT       : constant UINT  := 16#0190#;
   LB_GETSELITEMS       : constant UINT  := 16#0191#;
   LB_SELITEMRANGE      : constant UINT  := 16#019B#;
   LB_GETCARETINDEX     : constant UINT  := 16#019F#;
   LBN_SELCHANGE        : constant WORD  := 1;

   --  Button styles & checkbox messages
   BS_PUSHBUTTON       : constant DWORD := 16#0000#;
   BS_AUTOCHECKBOX     : constant DWORD := 16#0003#;
   BM_GETCHECK         : constant UINT  := 16#00F0#;
   BM_SETCHECK         : constant UINT  := 16#00F1#;
   BST_UNCHECKED       : constant LRESULT := 0;
   BST_CHECKED         : constant LRESULT := 1;
   BN_CLICKED          : constant WORD  := 0;

   --  Edit styles & notifications
   ES_AUTOHSCROLL      : constant DWORD := 16#0080#;
   EN_CHANGE           : constant WORD  := 16#0300#;

   --  ComboBox styles, messages & notifications
   CBS_DROPDOWNLIST    : constant DWORD := 16#0003#;
   CBS_HASSTRINGS      : constant DWORD := 16#0200#;
   CB_ADDSTRING        : constant UINT  := 16#0143#;
   CB_GETCURSEL        : constant UINT  := 16#0147#;
   CB_SETCURSEL        : constant UINT  := 16#014E#;
   CBN_SELCHANGE       : constant WORD  := 1;

   --  Static styles
   SS_LEFT             : constant DWORD := 16#0000#;
   SS_NOPREFIX         : constant DWORD := 16#0080#;

   --  Progress Bar & Trackbar messages
   PBM_SETRANGE32      : constant UINT  := 16#0406#;
   PBM_SETPOS          : constant UINT  := 16#0402#;
   TBS_HORZ            : constant DWORD := 16#0000#;
   TBS_NOTICKS         : constant DWORD := 16#0010#;
   TBM_GETPOS          : constant UINT  := 16#0400#;
   TBM_SETPOS          : constant UINT  := 16#0405#;
   TBM_SETRANGEMIN     : constant UINT  := 16#0407#;
   TBM_SETRANGEMAX     : constant UINT  := 16#0408#;
   TB_THUMBPOSITION    : constant WORD  := 4;
   TB_THUMBTRACK       : constant WORD  := 5;
   TB_ENDTRACK         : constant WORD  := 8;

   --  Window Messages
   WM_CREATE           : constant UINT := 16#0001#;
   WM_DESTROY          : constant UINT := 16#0002#;
   WM_SIZE             : constant UINT := 16#0005#;
   WM_SETREDRAW        : constant UINT := 16#000B#;
   WM_PAINT            : constant UINT := 16#000F#;
   WM_CLOSE            : constant UINT := 16#0010#;
   WM_SETFONT          : constant UINT := 16#0030#;
   WM_KEYDOWN          : constant UINT := 16#0100#;
   WM_COMMAND          : constant UINT := 16#0111#;
   WM_TIMER            : constant UINT := 16#0113#;
   WM_HSCROLL          : constant UINT := 16#0114#;
   WM_DROPFILES        : constant UINT := 16#0233#;
   WM_DPICHANGED       : constant UINT := 16#02E0#;
   WM_APP              : constant UINT := 16#8000#;

   --  Virtual Key codes & Shell constants
   VK_SPACE            : constant WPARAM := 16#20#;
   VK_PRIOR            : constant WPARAM := 16#21#;
   VK_NEXT             : constant WPARAM := 16#22#;
   VK_LEFT             : constant WPARAM := 16#25#;
   VK_RIGHT            : constant WPARAM := 16#27#;
   VK_CONTROL          : constant Interfaces.C.int := 16#11#;
   VK_A                : constant WPARAM := 16#41#;
   BIF_RETURNONLYFSDIRS : constant UINT := 16#0001#;
   BIF_NEWDIALOGSTYLE   : constant UINT := 16#0040#;
   SW_SHOWNORMAL        : constant Interfaces.C.int := 1;

   --  Misc constants
   CW_USEDEFAULT       : constant Interfaces.C.int  := -2147483648;
   SW_SHOW             : constant Interfaces.C.int  := 5;
   SWP_NOZORDER        : constant UINT := 16#0004#;
   SWP_NOACTIVATE      : constant UINT := 16#0010#;
   LOGPIXELSX          : constant Interfaces.C.int  := 88;
   FW_NORMAL           : constant Interfaces.C.int  := 400;
   DEFAULT_CHARSET     : constant DWORD := 1;
   CLEARTYPE_QUALITY   : constant DWORD := 5;
   CS_HREDRAW          : constant UINT := 16#0002#;
   CS_VREDRAW          : constant UINT := 16#0001#;
   COLOR_BTNFACE       : constant Interfaces.C.int  := 15;
   DEFAULT_GUI_FONT    : constant Interfaces.C.int  := 17;
   BI_RGB              : constant DWORD := 0;
   DIB_RGB_COLORS      : constant UINT := 0;
   SRCCOPY             : constant DWORD := 16#00CC_0020#;
   HALFTONE            : constant Interfaces.C.int  := 4;
   TRANSPARENT         : constant Interfaces.C.int  := 1;
   MB_OK               : constant UINT := 16#0000#;
   MB_ICONERROR        : constant UINT := 16#0010#;
   MB_ICONINFORMATION  : constant UINT := 16#0040#;
   OFN_FILEMUSTEXIST   : constant DWORD := 16#0000_1000#;
   OFN_PATHMUSTEXIST   : constant DWORD := 16#0000_0800#;
   OFN_OVERWRITEPROMPT : constant DWORD := 16#0000_0002#;
   OFN_NOCHANGEDIR     : constant DWORD := 16#0000_0008#;

   --  WinMM WaveOut constants
   WAVE_MAPPER         : constant UINT  := 16#FFFF_FFFF#;
   WAVE_FORMAT_PCM     : constant WORD  := 1;
   WHDR_DONE           : constant DWORD := 16#0000_0001#;

   --  Win32 Resource / Global Memory / GDI+ constants
   RT_RCDATA                           : constant Interfaces.Unsigned_64 := 10;
   GMEM_MOVEABLE                       : constant UINT := 16#0002#;
   PropertyTagFrameDelay               : constant UINT := 16#5100#;
   InterpolationModeHighQualityBicubic : constant Interfaces.C.int := 7;

   type Byte_8 is array (0 .. 7) of Interfaces.Unsigned_8
     with Convention => C;

   type GUID is record
      Data1 : Interfaces.Unsigned_32 := 0;
      Data2 : Interfaces.Unsigned_16 := 0;
      Data3 : Interfaces.Unsigned_16 := 0;
      Data4 : Byte_8      := (others => 0);
   end record
     with Convention => C;

   type GdiplusStartupInput is record
      GdiplusVersion           : Interfaces.Unsigned_32 := 1;
      DebugEventCallback       : System.Address := System.Null_Address;
      SuppressBackgroundThread : BOOL           := 0;
      SuppressExternalCodecs   : BOOL           := 0;
   end record
     with Convention => C;

   type GpPropertyItem is record
      Id     : Interfaces.Unsigned_32 := 0;
      Length : Interfaces.Unsigned_32 := 0;
      Kind   : Interfaces.Unsigned_16 := 0;
      Value  : System.Address := System.Null_Address;
   end record
     with Convention => C;

   type WNDPROC is access function
     (Wnd     : HWND;
      Msg     : UINT;
      W_Param : WPARAM;
      L_Param : LPARAM) return LRESULT
     with Convention => Stdcall;

   type POINT is record
      X : WIN_LONG := 0;
      Y : WIN_LONG := 0;
   end record
     with Convention => C;

   type RECT is record
      Left   : WIN_LONG := 0;
      Top    : WIN_LONG := 0;
      Right  : WIN_LONG := 0;
      Bottom : WIN_LONG := 0;
   end record
     with Convention => C;

   type WNDCLASSEXW is record
      cbSize        : UINT := 80;
      style         : UINT := 0;
      lpfnWndProc   : WNDPROC := null;
      cbClsExtra    : Interfaces.C.int := 0;
      cbWndExtra    : Interfaces.C.int := 0;
      hInstance     : Win32_Bindings.HINSTANCE := Null_Handle;
      hIcon         : Win32_Bindings.HICON := Null_Handle;
      hCursor       : Win32_Bindings.HCURSOR := Null_Handle;
      hbrBackground : HBRUSH := Null_Handle;
      lpszMenuName  : System.Address := System.Null_Address;
      lpszClassName : System.Address := System.Null_Address;
      hIconSm       : Win32_Bindings.HICON := Null_Handle;
   end record
     with Convention => C;

   type MSG is record
      hwnd    : Win32_Bindings.HWND := Null_Handle;
      message : UINT := 0;
      w_Param : WPARAM := 0;
      l_Param : LPARAM := 0;
      time    : DWORD := 0;
      pt      : POINT := (0, 0);
   end record
     with Convention => C;

   type Paint_Reserved is array (0 .. 31) of Interfaces.Unsigned_8;
   type PAINTSTRUCT is record
      hdc         : Win32_Bindings.HDC := Null_Handle;
      fErase      : BOOL := 0;
      rcPaint     : RECT := (0, 0, 0, 0);
      fRestore    : BOOL := 0;
      fIncUpdate  : BOOL := 0;
      rgbReserved : Paint_Reserved := (others => 0);
   end record
     with Convention => C;

   type BITMAPINFOHEADER is record
      biSize          : DWORD    := 40;
      biWidth         : WIN_LONG := 0;
      biHeight        : WIN_LONG := 0;
      biPlanes        : WORD     := 1;
      biBitCount      : WORD     := 32;
      biCompression   : DWORD    := BI_RGB;
      biSizeImage     : DWORD    := 0;
      biXPelsPerMeter : WIN_LONG := 0;
      biYPelsPerMeter : WIN_LONG := 0;
      biClrUsed       : DWORD    := 0;
      biClrImportant  : DWORD    := 0;
   end record
     with Convention => C;

   type OPENFILENAMEW is record
      lStructSize       : DWORD := 152;
      hwndOwner         : HWND := Null_Handle;
      hInstance         : Win32_Bindings.HINSTANCE := Null_Handle;
      lpstrFilter       : System.Address := System.Null_Address;
      lpstrCustomFilter : System.Address := System.Null_Address;
      nMaxCustFilter    : DWORD := 0;
      nFilterIndex      : DWORD := 1;
      lpstrFile         : System.Address := System.Null_Address;
      nMaxFile          : DWORD := 0;
      lpstrFileTitle    : System.Address := System.Null_Address;
      nMaxFileTitle     : DWORD := 0;
      lpstrInitialDir   : System.Address := System.Null_Address;
      lpstrTitle        : System.Address := System.Null_Address;
      Flags             : DWORD := 0;
      nFileOffset       : WORD := 0;
      nFileExtension    : WORD := 0;
      lpstrDefExt       : System.Address := System.Null_Address;
      lCustData         : LPARAM := 0;
      lpfnHook          : System.Address := System.Null_Address;
      lpTemplateName    : System.Address := System.Null_Address;
      pvReserved        : System.Address := System.Null_Address;
      dwReserved        : DWORD := 0;
      FlagsEx           : DWORD := 0;
   end record
     with Convention => C;

   type INITCOMMONCONTROLSEX_Rec is record
      dwSize : DWORD := 8;
      dwICC  : DWORD := 16#0000_00FF#;
   end record
     with Convention => C;

   type BROWSEINFOW is record
      hwndOwner      : HWND             := Null_Handle;
      pidlRoot       : PIDLIST_ABSOLUTE := Null_Handle;
      pszDisplayName : System.Address   := System.Null_Address;
      lpszTitle      : System.Address   := System.Null_Address;
      ulFlags        : UINT             := 0;
      lpfn           : System.Address   := System.Null_Address;
      lParam         : Win32_Bindings.LPARAM := 0;
      iImage         : Interfaces.C.int := 0;
   end record
     with Convention => C;

   --  Exact 18-byte packed WinMM WAVEFORMATEX matching <mmsystem.h> pshpack1 layout.
   type WAVEFORMATEX is record
      wFormatTag      : WORD  := WAVE_FORMAT_PCM;
      nChannels       : WORD  := 2;
      nSamplesPerSec  : DWORD := 37800;
      nAvgBytesPerSec : DWORD := 37800 * 4;
      nBlockAlign     : WORD  := 4;
      wBitsPerSample  : WORD  := 16;
      cbSize          : WORD  := 0;
   end record
     with Pack,
          Size       => 18 * 8,
          Convention => C;

   --  Volatile because the WinMM audio driver asynchronously mutates dwFlags (WHDR_DONE)
   --  from a background OS thread while Ada polls/waits on completion.
   type WAVEHDR is record
      lpData          : System.Address := System.Null_Address;
      dwBufferLength  : DWORD := 0;
      dwBytesRecorded : DWORD := 0;
      dwUser          : Interfaces.Unsigned_64 := 0;
      dwFlags         : DWORD := 0;
      dwLoops         : DWORD := 0;
      lpNext          : System.Address := System.Null_Address;
      reserved        : Interfaces.Unsigned_64 := 0;
   end record
     with Convention       => C,
          Volatile,
          Async_Readers    => True,
          Async_Writers    => True,
          Effective_Reads  => False,
          Effective_Writes => False;

   --  UTF-8 <-> UTF-16LE conversion helpers backed by Kernel32 MultiByteToWideChar / WideCharToMultiByte
   function UTF8_To_Wide_Nul (S : String) return Win_WCHAR_Array;
   function UTF8_Filter_To_Wide (Filter : String) return Win_WCHAR_Array;
   function Wide_To_UTF8 (Buf : Win_WCHAR_Array; Max_Len : Natural) return String;

   --  Kernel32 UTF-8 / UTF-16 conversion imports
   function MultiByteToWideChar
     (Code_Page      : UINT;
      Flags          : DWORD;
      Multi_Byte_Str : System.Address;
      Multi_Byte_Len : Interfaces.C.int;
      Wide_Char_Str  : System.Address;
      Wide_Char_Len  : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "MultiByteToWideChar";

   function WideCharToMultiByte
     (Code_Page      : UINT;
      Flags          : DWORD;
      Wide_Char_Str  : System.Address;
      Wide_Char_Len  : Interfaces.C.int;
      Multi_Byte_Str : System.Address;
      Multi_Byte_Len : Interfaces.C.int;
      Default_Char   : System.Address;
      Used_Default   : System.Address) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "WideCharToMultiByte";

   --  Kernel32 / User32 / GDI32 / ComCtl32 / ComDlg32 / WinMM Unicode (*W) imports
   function GetModuleHandleW (Name : System.Address) return HINSTANCE
     with Import, Convention => Stdcall, External_Name => "GetModuleHandleW";

   function LoadCursorW (Inst : HINSTANCE; Name : Interfaces.Unsigned_64) return HCURSOR
     with Import, Convention => Stdcall, External_Name => "LoadCursorW";

   function GetSysColorBrush (Index : Interfaces.C.int) return HBRUSH
     with Import, Convention => Stdcall, External_Name => "GetSysColorBrush";

   function RegisterClassExW (WC : access WNDCLASSEXW) return WORD
     with Import, Convention => Stdcall, External_Name => "RegisterClassExW";

   function CreateWindowExW
     (ExStyle    : DWORD;
      ClassName  : System.Address;
      WindowName : System.Address;
      Style      : DWORD;
      X, Y, W, H : Interfaces.C.int;
      Parent     : HWND;
      Menu       : HMENU;
      Inst       : HINSTANCE;
      Param      : System.Address) return HWND
     with Import, Convention => Stdcall, External_Name => "CreateWindowExW";

   function ShowWindow (Wnd : HWND; CmdShow : Interfaces.C.int) return BOOL
     with Import, Convention => Stdcall, External_Name => "ShowWindow";

   function UpdateWindow (Wnd : HWND) return BOOL
     with Import, Convention => Stdcall, External_Name => "UpdateWindow";

   function GetMessageW
     (M : access MSG; Wnd : HWND; FilterMin, FilterMax : UINT) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetMessageW";

   function TranslateMessage (M : access MSG) return BOOL
     with Import, Convention => Stdcall, External_Name => "TranslateMessage";

   function DispatchMessageW (M : access MSG) return LRESULT
     with Import, Convention => Stdcall, External_Name => "DispatchMessageW";

   function DefWindowProcW
     (Wnd : HWND; Msg : UINT; W : WPARAM; L : LPARAM) return LRESULT
     with Import, Convention => Stdcall, External_Name => "DefWindowProcW";

   procedure PostQuitMessage (ExitCode : Interfaces.C.int)
     with Import, Convention => Stdcall, External_Name => "PostQuitMessage";

   function PostMessageW
     (Wnd : HWND; Msg : UINT; W : WPARAM; L : LPARAM) return BOOL
     with Import, Convention => Stdcall, External_Name => "PostMessageW";

   function SendMessageW
     (Wnd : HWND; Msg : UINT; W : WPARAM; L : LPARAM) return LRESULT
     with Import, Convention => Stdcall, External_Name => "SendMessageW";

   function InvalidateRect (Wnd : HWND; R : System.Address; Erase : BOOL) return BOOL
     with Import, Convention => Stdcall, External_Name => "InvalidateRect";

   function BeginPaint (Wnd : HWND; PS : access PAINTSTRUCT) return HDC
     with Import, Convention => Stdcall, External_Name => "BeginPaint";

   function EndPaint (Wnd : HWND; PS : access PAINTSTRUCT) return BOOL
     with Import, Convention => Stdcall, External_Name => "EndPaint";

   function FillRect (DC : HDC; R : access RECT; Br : HBRUSH) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "FillRect";

   function GetClientRect (Wnd : HWND; R : access RECT) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetClientRect";

   function MoveWindow
     (Wnd : HWND; X, Y, W, H : Interfaces.C.int; Repaint : BOOL) return BOOL
     with Import, Convention => Stdcall, External_Name => "MoveWindow";

   function SetWindowTextW (Wnd : HWND; Text : System.Address) return BOOL
     with Import, Convention => Stdcall, External_Name => "SetWindowTextW";

   function GetWindowTextLengthW (Wnd : HWND) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "GetWindowTextLengthW";

   function GetWindowTextW
     (Wnd : HWND; Buf : System.Address; Max_Count : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "GetWindowTextW";

   function EnableWindow (Wnd : HWND; Enable : BOOL) return BOOL
     with Import, Convention => Stdcall, External_Name => "EnableWindow";

   function MessageBoxW
     (Wnd : HWND; Text : System.Address; Caption : System.Address; Flags : UINT) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "MessageBoxW";

   function SetTimer
     (Wnd : HWND; ID : Interfaces.Unsigned_64; Elapse : UINT; Proc : System.Address) return Interfaces.Unsigned_64
     with Import, Convention => Stdcall, External_Name => "SetTimer";

   function KillTimer (Wnd : HWND; ID : Interfaces.Unsigned_64) return BOOL
     with Import, Convention => Stdcall, External_Name => "KillTimer";

   function GetStockObject (Index : Interfaces.C.int) return HGDIOBJ
     with Import, Convention => Stdcall, External_Name => "GetStockObject";

   function SetStretchBltMode (DC : HDC; Mode : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "SetStretchBltMode";

   function StretchDIBits
     (DC       : HDC;
      XDest, YDest, DestW, DestH : Interfaces.C.int;
      XSrc, YSrc, SrcW, SrcH     : Interfaces.C.int;
      Bits     : System.Address;
      BI       : access BITMAPINFOHEADER;
      Usage    : UINT;
      ROP      : DWORD) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "StretchDIBits";

   function SetBkMode (DC : HDC; Mode : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "SetBkMode";

   function TextOutW
     (DC : HDC; X, Y : Interfaces.C.int; S : System.Address; Len : Interfaces.C.int) return BOOL
     with Import, Convention => Stdcall, External_Name => "TextOutW";

   function InitCommonControlsEx (ICC : access INITCOMMONCONTROLSEX_Rec) return BOOL
     with Import, Convention => Stdcall, External_Name => "InitCommonControlsEx";

   function GetOpenFileNameW (OFN : access OPENFILENAMEW) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetOpenFileNameW";

   function GetSaveFileNameW (OFN : access OPENFILENAMEW) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetSaveFileNameW";

   function waveOutOpen
     (Out_Handle : access HWAVEOUT;
      Device_ID  : UINT;
      Format     : access WAVEFORMATEX;
      Callback   : Interfaces.Unsigned_64;
      Instance   : Interfaces.Unsigned_64;
      Flags      : DWORD) return MMRESULT
     with Import, Convention => Stdcall, External_Name => "waveOutOpen";

   function waveOutPrepareHeader
     (H : HWAVEOUT; Hdr : access WAVEHDR; Size : UINT) return MMRESULT
     with Import, Convention => Stdcall, External_Name => "waveOutPrepareHeader";

   function waveOutWrite
     (H : HWAVEOUT; Hdr : access WAVEHDR; Size : UINT) return MMRESULT
     with Import, Convention => Stdcall, External_Name => "waveOutWrite";

   function waveOutUnprepareHeader
     (H : HWAVEOUT; Hdr : access WAVEHDR; Size : UINT) return MMRESULT
     with Import, Convention => Stdcall, External_Name => "waveOutUnprepareHeader";

   function waveOutReset (H : HWAVEOUT) return MMRESULT
     with Import, Convention => Stdcall, External_Name => "waveOutReset";

   function waveOutClose (H : HWAVEOUT) return MMRESULT
     with Import, Convention => Stdcall, External_Name => "waveOutClose";

   --  Double-buffered GDI drawing imports
   function CreateCompatibleDC (DC : HDC) return HDC
     with Import, Convention => Stdcall, External_Name => "CreateCompatibleDC";

   function DeleteDC (DC : HDC) return BOOL
     with Import, Convention => Stdcall, External_Name => "DeleteDC";

   function CreateCompatibleBitmap (DC : HDC; W, H : Interfaces.C.int) return HBITMAP
     with Import, Convention => Stdcall, External_Name => "CreateCompatibleBitmap";

   function SelectObject (DC : HDC; Obj : HGDIOBJ) return HGDIOBJ
     with Import, Convention => Stdcall, External_Name => "SelectObject";

   function DeleteObject (Obj : HGDIOBJ) return BOOL
     with Import, Convention => Stdcall, External_Name => "DeleteObject";

   function CreateSolidBrush (Color : COLORREF) return HBRUSH
     with Import, Convention => Stdcall, External_Name => "CreateSolidBrush";

   function BitBlt
     (DestDC : HDC;
      X, Y, W, H : Interfaces.C.int;
      SrcDC : HDC;
      XSrc, YSrc : Interfaces.C.int;
      ROP : DWORD) return BOOL
     with Import, Convention => Stdcall, External_Name => "BitBlt";

   --  High-DPI query, font scaling & window positioning imports
   function GetDC (Wnd : HWND) return HDC
     with Import, Convention => Stdcall, External_Name => "GetDC";

   function ReleaseDC (Wnd : HWND; DC : HDC) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "ReleaseDC";

   function GetDeviceCaps (DC : HDC; Index : Interfaces.C.int) return Interfaces.C.int
     with Import, Convention => Stdcall, External_Name => "GetDeviceCaps";

   function SetWindowPos
     (Wnd        : HWND;
      Insert_Aft : HWND;
      X, Y, W, H : Interfaces.C.int;
      Flags      : UINT) return BOOL
     with Import, Convention => Stdcall, External_Name => "SetWindowPos";

   function CreateFontW
     (Height          : Interfaces.C.int;
      Width           : Interfaces.C.int;
      Escapement      : Interfaces.C.int;
      Orientation     : Interfaces.C.int;
      Weight          : Interfaces.C.int;
      Italic          : DWORD;
      Underline       : DWORD;
      Strike_Out      : DWORD;
      Char_Set        : DWORD;
      Out_Precision   : DWORD;
      Clip_Precision  : DWORD;
      Quality         : DWORD;
      Pitch_And_Fam   : DWORD;
      Face_Name       : System.Address) return HFONT
     with Import, Convention => Stdcall, External_Name => "CreateFontW";

   --  Kernel32 resource, executable path, and global memory imports
   function GetModuleFileNameW
     (Inst : HINSTANCE; Buf : System.Address; Size : DWORD) return DWORD
     with Import, Convention => Stdcall, External_Name => "GetModuleFileNameW";

   function FindResourceW
     (Inst : HINSTANCE; Name : Interfaces.Unsigned_64; Res_Type : Interfaces.Unsigned_64) return HRSRC
     with Import, Convention => Stdcall, External_Name => "FindResourceW";

   function LoadResource (Inst : HINSTANCE; Res : HRSRC) return HGLOBAL
     with Import, Convention => Stdcall, External_Name => "LoadResource";

   function LockResource (Res_Data : HGLOBAL) return System.Address
     with Import, Convention => Stdcall, External_Name => "LockResource";

   function SizeofResource (Inst : HINSTANCE; Res : HRSRC) return DWORD
     with Import, Convention => Stdcall, External_Name => "SizeofResource";

   function GlobalAlloc (Flags : UINT; Bytes : Interfaces.C.size_t) return HGLOBAL
     with Import, Convention => Stdcall, External_Name => "GlobalAlloc";

   function GlobalLock (Mem : HGLOBAL) return System.Address
     with Import, Convention => Stdcall, External_Name => "GlobalLock";

   function GlobalUnlock (Mem : HGLOBAL) return BOOL
     with Import, Convention => Stdcall, External_Name => "GlobalUnlock";

   function GlobalFree (Mem : HGLOBAL) return HGLOBAL
     with Import, Convention => Stdcall, External_Name => "GlobalFree";

   --  OLE32 stream over HGLOBAL
   function CreateStreamOnHGlobal
     (Mem             : HGLOBAL;
      Delete_On_Close : BOOL;
      Out_Stream      : access IStream) return HRESULT
     with Import, Convention => Stdcall, External_Name => "CreateStreamOnHGlobal";

   --  GDI+ Flat API imports (built-in Windows gdiplus.dll)
   function GdiplusStartup
     (Token  : access Interfaces.Unsigned_64;
      Input  : access GdiplusStartupInput;
      Output : System.Address) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdiplusStartup";

   procedure GdiplusShutdown (Token : Interfaces.Unsigned_64)
     with Import, Convention => Stdcall, External_Name => "GdiplusShutdown";

   function GdipLoadImageFromStream
     (Stream : IStream;
      Image  : access GpImage) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipLoadImageFromStream";

   function GdipDisposeImage (Image : GpImage) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipDisposeImage";

   function GdipGetImageWidth
     (Image : GpImage;
      Width : access UINT) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipGetImageWidth";

   function GdipGetImageHeight
     (Image  : GpImage;
      Height : access UINT) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipGetImageHeight";

   function GdipImageGetFrameCount
     (Image        : GpImage;
      Dimension_ID : access constant GUID;
      Count        : access UINT) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipImageGetFrameCount";

   function GdipImageSelectActiveFrame
     (Image        : GpImage;
      Dimension_ID : access constant GUID;
      Frame_Index  : UINT) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipImageSelectActiveFrame";

   function GdipGetPropertyItemSize
     (Image   : GpImage;
      Prop_ID : UINT;
      Size    : access UINT) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipGetPropertyItemSize";

   function GdipGetPropertyItem
     (Image   : GpImage;
      Prop_ID : UINT;
      Size    : UINT;
      Buffer  : System.Address) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipGetPropertyItem";

   function GdipBitmapGetPixel
     (Bitmap : GpImage;
      X, Y   : Interfaces.C.int;
      Color  : access Interfaces.Unsigned_32) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipBitmapGetPixel";

   function GdipCreateFromHDC
     (DC       : HDC;
      Graphics : access GpGraphics) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipCreateFromHDC";

   function GdipSetInterpolationMode
     (Graphics : GpGraphics;
      Mode     : Interfaces.C.int) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipSetInterpolationMode";

   function GdipDrawImageRectI
     (Graphics   : GpGraphics;
      Image      : GpImage;
      X, Y, W, H : Interfaces.C.int) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipDrawImageRectI";

   function GdipDeleteGraphics (Graphics : GpGraphics) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipDeleteGraphics";

   --  Win32 High-DPI & Event Synchronization Imports
   CALLBACK_EVENT : constant DWORD := 16#0005_0000#;

   function SetProcessDPIAware return BOOL
     with Import, Convention => Stdcall, External_Name => "SetProcessDPIAware";

   --  GetProcAddress is strictly ANSI on Windows (no GetProcAddressW exists).
   function GetProcAddress
     (Module : HINSTANCE;
      Name   : Interfaces.C.Strings.chars_ptr) return System.Address
     with Import, Convention => Stdcall, External_Name => "GetProcAddress";

   function CreateEventW
     (Sec_Attr     : System.Address;
      Manual_Reset : BOOL;
      Init_State   : BOOL;
      Name         : System.Address) return HANDLE
     with Import, Convention => Stdcall, External_Name => "CreateEventW";

   function WaitForSingleObject
     (Obj        : HANDLE;
      Timeout_Ms : DWORD) return DWORD
     with Import, Convention => Stdcall, External_Name => "WaitForSingleObject";

   function CloseHandle (Obj : HANDLE) return BOOL
     with Import, Convention => Stdcall, External_Name => "CloseHandle";

   --  User32 focus & key state queries
   function GetFocus return HWND
     with Import, Convention => Stdcall, External_Name => "GetFocus";

   function GetKeyState (VKey : Interfaces.C.int) return Interfaces.Integer_16
     with Import, Convention => Stdcall, External_Name => "GetKeyState";

   --  Shell32 Drag-and-Drop, Folder Picker & ShellExecuteW + OLE32 CoTaskMemFree
   procedure DragAcceptFiles (Wnd : HWND; Enable : BOOL)
     with Import, Convention => Stdcall, External_Name => "DragAcceptFiles";

   function DragQueryFileW
     (Drop  : HDROP;
      Index : UINT;
      Buf   : System.Address;
      Size  : UINT) return UINT
     with Import, Convention => Stdcall, External_Name => "DragQueryFileW";

   procedure DragFinish (Drop : HDROP)
     with Import, Convention => Stdcall, External_Name => "DragFinish";

   function ShellExecuteW
     (Wnd        : HWND;
      Operation  : System.Address;
      File       : System.Address;
      Parameters : System.Address;
      Directory  : System.Address;
      Show_Cmd   : Interfaces.C.int) return HINSTANCE
     with Import, Convention => Stdcall, External_Name => "ShellExecuteW";

   function SHBrowseForFolderW (BI : access BROWSEINFOW) return PIDLIST_ABSOLUTE
     with Import, Convention => Stdcall, External_Name => "SHBrowseForFolderW";

   function SHGetPathFromIDListW
     (PIDL : PIDLIST_ABSOLUTE;
      Path : System.Address) return BOOL
     with Import, Convention => Stdcall, External_Name => "SHGetPathFromIDListW";

   procedure CoTaskMemFree (Ptr : System.Address)
     with Import, Convention => Stdcall, External_Name => "CoTaskMemFree";

end Win32_Bindings;
