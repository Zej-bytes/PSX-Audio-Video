with Interfaces;
with Interfaces.C;
with Interfaces.C.Strings;
with System;

package Win32_Bindings is

   use Interfaces;
   use Interfaces.C;
   use Interfaces.C.Strings;

   subtype HANDLE    is System.Address;
   subtype HWND      is System.Address;
   subtype HINSTANCE is System.Address;
   subtype HMENU     is System.Address;
   subtype HDC       is System.Address;
   subtype HICON     is System.Address;
   subtype HCURSOR   is System.Address;
   subtype HBRUSH    is System.Address;
   subtype HFONT     is System.Address;
   subtype HGDIOBJ   is System.Address;
   subtype HBITMAP   is System.Address;
   subtype HRSRC     is System.Address;
   subtype HGLOBAL   is System.Address;
   subtype HWAVEOUT  is System.Address;
   subtype GpImage   is System.Address;
   subtype GpGraphics is System.Address;
   subtype IStream   is System.Address;

   subtype UINT      is Unsigned_32;
   subtype DWORD     is Unsigned_32;
   subtype WORD      is Unsigned_16;
   subtype WIN_LONG  is Integer_32;
   subtype BOOL      is Integer_32;
   subtype COLORREF  is Unsigned_32;
   subtype HRESULT   is Integer_32;
   subtype GpStatus  is Integer_32;
   subtype WPARAM    is Unsigned_64;
   subtype LPARAM    is Integer_64;
   subtype LRESULT   is Integer_64;
   subtype MMRESULT  is Unsigned_32;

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
   LBS_NOTIFY          : constant DWORD := 16#0001#;
   LBS_NOINTEGRALHEIGHT : constant DWORD := 16#0100#;
   LBS_EXTENDEDSEL     : constant DWORD := 16#0800#; -- Shift/Ctrl multi-select
   LB_ADDSTRING        : constant UINT  := 16#0180#;
   LB_RESETCONTENT     : constant UINT  := 16#0184#;
   LB_GETSEL           : constant UINT  := 16#0187#;
   LB_GETCURSEL        : constant UINT  := 16#0188#;
   LB_SETCURSEL        : constant UINT  := 16#0186#;
   LB_GETSELCOUNT      : constant UINT  := 16#0190#;
   LB_GETSELITEMS      : constant UINT  := 16#0191#;
   LB_GETCARETINDEX    : constant UINT  := 16#019F#;
   LBN_SELCHANGE       : constant WORD  := 1;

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

   --  Progress Bar messages
   PBM_SETRANGE32      : constant UINT  := 16#0406#;
   PBM_SETPOS          : constant UINT  := 16#0402#;

   --  Window Messages
   WM_CREATE           : constant UINT := 16#0001#;
   WM_DESTROY          : constant UINT := 16#0002#;
   WM_SIZE             : constant UINT := 16#0005#;
   WM_SETREDRAW        : constant UINT := 16#000B#;
   WM_PAINT            : constant UINT := 16#000F#;
   WM_CLOSE            : constant UINT := 16#0010#;
   WM_SETFONT          : constant UINT := 16#0030#;
   WM_COMMAND          : constant UINT := 16#0111#;
   WM_TIMER            : constant UINT := 16#0113#;
   WM_APP              : constant UINT := 16#8000#;

   --  Misc constants
   CW_USEDEFAULT       : constant int  := -2147483648;
   SW_SHOW             : constant int  := 5;
   CS_HREDRAW          : constant UINT := 16#0002#;
   CS_VREDRAW          : constant UINT := 16#0001#;
   COLOR_BTNFACE       : constant int  := 15;
   DEFAULT_GUI_FONT    : constant int  := 17;
   BI_RGB              : constant DWORD := 0;
   DIB_RGB_COLORS      : constant UINT := 0;
   SRCCOPY             : constant DWORD := 16#00CC_0020#;
   HALFTONE            : constant int  := 4;
   TRANSPARENT         : constant int  := 1;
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
   RT_RCDATA                        : constant Unsigned_64 := 10;
   GMEM_MOVEABLE                    : constant UINT := 16#0002#;
   PropertyTagFrameDelay            : constant UINT := 16#5100#;
   InterpolationModeHighQualityBicubic : constant int := 7;

   type Byte_8 is array (0 .. 7) of Unsigned_8
     with Convention => C;

   type GUID is record
      Data1 : Unsigned_32 := 0;
      Data2 : Unsigned_16 := 0;
      Data3 : Unsigned_16 := 0;
      Data4 : Byte_8      := (others => 0);
   end record
     with Convention => C;

   type GdiplusStartupInput is record
      GdiplusVersion           : Unsigned_32    := 1;
      DebugEventCallback       : System.Address := System.Null_Address;
      SuppressBackgroundThread : BOOL           := 0;
      SuppressExternalCodecs   : BOOL           := 0;
   end record
     with Convention => C;

   type GpPropertyItem is record
      Id     : Unsigned_32    := 0;
      Length : Unsigned_32    := 0;
      Kind   : Unsigned_16    := 0;
      Value  : System.Address := System.Null_Address;
   end record
     with Convention => C;

   type WNDPROC is access function
     (Wnd    : HWND;
      Msg    : UINT;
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

   type WNDCLASSEXA is record
      cbSize        : UINT := 80;
      style         : UINT := 0;
      lpfnWndProc   : WNDPROC := null;
      cbClsExtra    : int := 0;
      cbWndExtra    : int := 0;
      hInstance     : Win32_Bindings.HINSTANCE := Null_Handle;
      hIcon         : Win32_Bindings.HICON := Null_Handle;
      hCursor       : Win32_Bindings.HCURSOR := Null_Handle;
      hbrBackground : HBRUSH := Null_Handle;
      lpszMenuName  : chars_ptr := Null_Ptr;
      lpszClassName : chars_ptr := Null_Ptr;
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

   type Paint_Reserved is array (0 .. 31) of Unsigned_8;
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

   type OPENFILENAMEA is record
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

   type WAVEFORMATEX is record
      wFormatTag      : WORD  := WAVE_FORMAT_PCM;
      nChannels       : WORD  := 2;
      nSamplesPerSec  : DWORD := 37800;
      nAvgBytesPerSec : DWORD := 37800 * 4;
      nBlockAlign     : WORD  := 4;
      wBitsPerSample  : WORD  := 16;
      cbSize          : WORD  := 0;
   end record
     with Convention => C;

   type WAVEHDR is record
      lpData          : System.Address := System.Null_Address;
      dwBufferLength  : DWORD := 0;
      dwBytesRecorded : DWORD := 0;
      dwUser          : Unsigned_64 := 0;
      dwFlags         : DWORD := 0;
      dwLoops         : DWORD := 0;
      lpNext          : System.Address := System.Null_Address;
      reserved        : Unsigned_64 := 0;
   end record
     with Convention => C;

   --  Kernel32 / User32 / GDI32 / ComCtl32 / ComDlg32 / WinMM imports
   function GetModuleHandleA (Name : chars_ptr) return HINSTANCE
     with Import, Convention => Stdcall, External_Name => "GetModuleHandleA";

   function LoadCursorA (Inst : HINSTANCE; Name : Unsigned_64) return HCURSOR
     with Import, Convention => Stdcall, External_Name => "LoadCursorA";

   function GetSysColorBrush (Index : int) return HBRUSH
     with Import, Convention => Stdcall, External_Name => "GetSysColorBrush";

   function RegisterClassExA (WC : access WNDCLASSEXA) return WORD
     with Import, Convention => Stdcall, External_Name => "RegisterClassExA";

   function CreateWindowExA
     (ExStyle    : DWORD;
      ClassName  : chars_ptr;
      WindowName : chars_ptr;
      Style      : DWORD;
      X, Y, W, H : int;
      Parent     : HWND;
      Menu       : HMENU;
      Inst       : HINSTANCE;
      Param      : System.Address) return HWND
     with Import, Convention => Stdcall, External_Name => "CreateWindowExA";

   function ShowWindow (Wnd : HWND; CmdShow : int) return BOOL
     with Import, Convention => Stdcall, External_Name => "ShowWindow";

   function UpdateWindow (Wnd : HWND) return BOOL
     with Import, Convention => Stdcall, External_Name => "UpdateWindow";

   function GetMessageA
     (M : access MSG; Wnd : HWND; FilterMin, FilterMax : UINT) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetMessageA";

   function TranslateMessage (M : access MSG) return BOOL
     with Import, Convention => Stdcall, External_Name => "TranslateMessage";

   function DispatchMessageA (M : access MSG) return LRESULT
     with Import, Convention => Stdcall, External_Name => "DispatchMessageA";

   function DefWindowProcA
     (Wnd : HWND; Msg : UINT; W : WPARAM; L : LPARAM) return LRESULT
     with Import, Convention => Stdcall, External_Name => "DefWindowProcA";

   procedure PostQuitMessage (ExitCode : int)
     with Import, Convention => Stdcall, External_Name => "PostQuitMessage";

   function PostMessageA
     (Wnd : HWND; Msg : UINT; W : WPARAM; L : LPARAM) return BOOL
     with Import, Convention => Stdcall, External_Name => "PostMessageA";

   function SendMessageA
     (Wnd : HWND; Msg : UINT; W : WPARAM; L : LPARAM) return LRESULT
     with Import, Convention => Stdcall, External_Name => "SendMessageA";

   function InvalidateRect (Wnd : HWND; R : System.Address; Erase : BOOL) return BOOL
     with Import, Convention => Stdcall, External_Name => "InvalidateRect";

   function BeginPaint (Wnd : HWND; PS : access PAINTSTRUCT) return HDC
     with Import, Convention => Stdcall, External_Name => "BeginPaint";

   function EndPaint (Wnd : HWND; PS : access PAINTSTRUCT) return BOOL
     with Import, Convention => Stdcall, External_Name => "EndPaint";

   function FillRect (DC : HDC; R : access RECT; Br : HBRUSH) return int
     with Import, Convention => Stdcall, External_Name => "FillRect";

   function GetClientRect (Wnd : HWND; R : access RECT) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetClientRect";

   function MoveWindow
     (Wnd : HWND; X, Y, W, H : int; Repaint : BOOL) return BOOL
     with Import, Convention => Stdcall, External_Name => "MoveWindow";

   function SetWindowTextA (Wnd : HWND; Text : chars_ptr) return BOOL
     with Import, Convention => Stdcall, External_Name => "SetWindowTextA";

   function GetWindowTextLengthA (Wnd : HWND) return int
     with Import, Convention => Stdcall, External_Name => "GetWindowTextLengthA";

   function GetWindowTextA
     (Wnd : HWND; Buf : System.Address; Max_Count : int) return int
     with Import, Convention => Stdcall, External_Name => "GetWindowTextA";

   function EnableWindow (Wnd : HWND; Enable : BOOL) return BOOL
     with Import, Convention => Stdcall, External_Name => "EnableWindow";

   function MessageBoxA
     (Wnd : HWND; Text : chars_ptr; Caption : chars_ptr; Flags : UINT) return int
     with Import, Convention => Stdcall, External_Name => "MessageBoxA";

   function SetTimer
     (Wnd : HWND; ID : Unsigned_64; Elapse : UINT; Proc : System.Address) return Unsigned_64
     with Import, Convention => Stdcall, External_Name => "SetTimer";

   function KillTimer (Wnd : HWND; ID : Unsigned_64) return BOOL
     with Import, Convention => Stdcall, External_Name => "KillTimer";

   function GetStockObject (Index : int) return HGDIOBJ
     with Import, Convention => Stdcall, External_Name => "GetStockObject";

   function SetStretchBltMode (DC : HDC; Mode : int) return int
     with Import, Convention => Stdcall, External_Name => "SetStretchBltMode";

   function StretchDIBits
     (DC       : HDC;
      XDest, YDest, DestW, DestH : int;
      XSrc, YSrc, SrcW, SrcH     : int;
      Bits     : System.Address;
      BI       : access BITMAPINFOHEADER;
      Usage    : UINT;
      ROP      : DWORD) return int
     with Import, Convention => Stdcall, External_Name => "StretchDIBits";

   function SetBkMode (DC : HDC; Mode : int) return int
     with Import, Convention => Stdcall, External_Name => "SetBkMode";

   function TextOutA
     (DC : HDC; X, Y : int; S : chars_ptr; Len : int) return BOOL
     with Import, Convention => Stdcall, External_Name => "TextOutA";

   function InitCommonControlsEx (ICC : access INITCOMMONCONTROLSEX_Rec) return BOOL
     with Import, Convention => Stdcall, External_Name => "InitCommonControlsEx";

   function GetOpenFileNameA (OFN : access OPENFILENAMEA) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetOpenFileNameA";

   function GetSaveFileNameA (OFN : access OPENFILENAMEA) return BOOL
     with Import, Convention => Stdcall, External_Name => "GetSaveFileNameA";

   function waveOutOpen
     (Out_Handle : access HWAVEOUT;
      Device_ID  : UINT;
      Format     : access WAVEFORMATEX;
      Callback   : Unsigned_64;
      Instance   : Unsigned_64;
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

   function CreateCompatibleBitmap (DC : HDC; W, H : int) return HBITMAP
     with Import, Convention => Stdcall, External_Name => "CreateCompatibleBitmap";

   function SelectObject (DC : HDC; Obj : HGDIOBJ) return HGDIOBJ
     with Import, Convention => Stdcall, External_Name => "SelectObject";

   function DeleteObject (Obj : HGDIOBJ) return BOOL
     with Import, Convention => Stdcall, External_Name => "DeleteObject";

   function CreateSolidBrush (Color : COLORREF) return HBRUSH
     with Import, Convention => Stdcall, External_Name => "CreateSolidBrush";

   function BitBlt
     (DestDC : HDC;
      X, Y, W, H : int;
      SrcDC : HDC;
      XSrc, YSrc : int;
      ROP : DWORD) return BOOL
     with Import, Convention => Stdcall, External_Name => "BitBlt";

   --  Kernel32 resource, executable path, and global memory imports
   function GetModuleFileNameA
     (Inst : HINSTANCE; Buf : System.Address; Size : DWORD) return DWORD
     with Import, Convention => Stdcall, External_Name => "GetModuleFileNameA";

   function FindResourceA
     (Inst : HINSTANCE; Name : Unsigned_64; Res_Type : Unsigned_64) return HRSRC
     with Import, Convention => Stdcall, External_Name => "FindResourceA";

   function LoadResource (Inst : HINSTANCE; Res : HRSRC) return HGLOBAL
     with Import, Convention => Stdcall, External_Name => "LoadResource";

   function LockResource (Res_Data : HGLOBAL) return System.Address
     with Import, Convention => Stdcall, External_Name => "LockResource";

   function SizeofResource (Inst : HINSTANCE; Res : HRSRC) return DWORD
     with Import, Convention => Stdcall, External_Name => "SizeofResource";

   function GlobalAlloc (Flags : UINT; Bytes : size_t) return HGLOBAL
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
     (Token  : access Unsigned_64;
      Input  : access GdiplusStartupInput;
      Output : System.Address) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdiplusStartup";

   procedure GdiplusShutdown (Token : Unsigned_64)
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
      X, Y   : int;
      Color  : access Unsigned_32) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipBitmapGetPixel";

   function GdipCreateFromHDC
     (DC       : HDC;
      Graphics : access GpGraphics) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipCreateFromHDC";

   function GdipSetInterpolationMode
     (Graphics : GpGraphics;
      Mode     : int) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipSetInterpolationMode";

   function GdipDrawImageRectI
     (Graphics   : GpGraphics;
      Image      : GpImage;
      X, Y, W, H : int) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipDrawImageRectI";

   function GdipDeleteGraphics (Graphics : GpGraphics) return GpStatus
     with Import, Convention => Stdcall, External_Name => "GdipDeleteGraphics";

end Win32_Bindings;
