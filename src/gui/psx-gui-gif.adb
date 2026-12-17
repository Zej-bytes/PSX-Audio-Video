with Interfaces.C;
with System;
with System.Storage_Elements;
with Ada.Directories;
with Ada.IO_Exceptions;
with Ada.Unchecked_Conversion;
with PSX.IO.Files;
with Win32_Bindings; use Win32_Bindings;

package body PSX.GUI.GIF is

   package C renames Interfaces.C;
   use type C.int;
   use type System.Address;
   use type System.Storage_Elements.Integer_Address;
   use type PSX.IO.Files.Byte_Array_Access;

   Max_Prop_Bytes             : constant := 65_536;

   Resource_ID_Extracting_GIF : constant Interfaces.Unsigned_64 := 1000;
   Resource_ID_Idle_Artwork   : constant Interfaces.Unsigned_64 := 1001;
   Default_Delay_Ms           : constant Interfaces.Unsigned_32 := 100;
   Max_Tracked_Frames         : constant := 512;

   --  GDI+ FrameDimensionTime GUID: {6AEDBD6D-3FB5-418A-83A6-7F45229DC872}
   Frame_Dim_Time : aliased constant GUID :=
     (Data1 => 16#6AED_BD6D#,
      Data2 => 16#3FB5#,
      Data3 => 16#418A#,
      Data4 => (16#83#, 16#A6#, 16#7F#, 16#45#, 16#22#, 16#9D#, 16#C8#, 16#72#));

   type Delay_Array is array (0 .. Max_Tracked_Frames - 1) of Interfaces.Unsigned_32;

   Gdiplus_Started : Boolean     := False;
   Gdiplus_Token   : aliased Interfaces.Unsigned_64 := 0;

   --  Extracting GIF state
   Backing_Stream  : aliased IStream := Null_Handle;
   Gif_Image       : aliased GpImage := Null_Handle;
   Gif_Width       : Natural     := 0;
   Gif_Height      : Natural     := 0;
   Frame_Count     : Natural     := 0;
   Current_Frame   : Natural     := 0;
   Frame_Delays_Ms : Delay_Array := (others => Default_Delay_Ms);
   Bg_Brush        : HBRUSH      := Null_Handle;

   --  Idle preview artwork state (Ada_PSX.jpg)
   Idle_Stream     : aliased IStream := Null_Handle;
   Idle_Image      : aliased GpImage := Null_Handle;
   Idle_Width      : Natural     := 0;
   Idle_Height     : Natural     := 0;
   Idle_Bg_Brush   : HBRUSH      := Null_Handle;

   procedure Discard (X : C.int) is
      pragma Unreferenced (X);
   begin
      null;
   end Discard;

   procedure Discard (X : Interfaces.Integer_32) is
      pragma Unreferenced (X);
   begin
      null;
   end Discard;

   procedure Discard (X : System.Address) is
      pragma Unreferenced (X);
   begin
      null;
   end Discard;

   --  Release COM IStream via vtable slot 2 (IUnknown::Release)
   procedure Release_COM_Stream (S : in out IStream) is
      type Release_Fn is access function (Self : IStream) return Interfaces.Unsigned_32
        with Convention => Stdcall;
      type VTable_Array is array (0 .. 2) of System.Address
        with Convention => C;
      type VTable_Ptr is access all VTable_Array;
      type Object_Ptr is access all VTable_Ptr;
      function To_Obj is new Ada.Unchecked_Conversion (System.Address, Object_Ptr);
      function To_Rel is new Ada.Unchecked_Conversion (System.Address, Release_Fn);
      Ref_Cnt : Interfaces.Unsigned_32;
      pragma Unreferenced (Ref_Cnt);
   begin
      if S /= Null_Handle then
         declare
            Obj : constant Object_Ptr := To_Obj (S);
            VT  : constant VTable_Ptr := Obj.all;
            Fn  : constant Release_Fn := To_Rel (VT (2));
         begin
            if Fn /= null then
               Ref_Cnt := Fn (S);
            end if;
         end;
         S := Null_Handle;
      end if;
   end Release_COM_Stream;

   procedure Load_Stream_Image
     (Src_Addr : System.Address;
      Byte_Len : Natural;
      Stream   : in out IStream;
      Img      : in out GpImage;
      Img_W    : out Natural;
      Img_H    : out Natural;
      Brush    : in out HBRUSH)
   is
      H_Mem    : HGLOBAL;
      Dst_Addr : System.Address;
      HR       : HRESULT;
      G_St     : GpStatus;
      W_Raw    : aliased UINT := 0;
      H_Raw    : aliased UINT := 0;
      ARGB     : aliased Interfaces.Unsigned_32 := 16#FF07_0B14#;
      R, G, B  : Interfaces.Unsigned_32;
      Bg_Color : COLORREF;
      Loc_Strm : aliased IStream := Null_Handle;
      Loc_Img  : aliased GpImage := Null_Handle;
   begin
      Img_W := 0;
      Img_H := 0;
      if Src_Addr = System.Null_Address or else Byte_Len = 0 then
         return;
      end if;

      H_Mem := GlobalAlloc (GMEM_MOVEABLE, C.size_t (Byte_Len));
      if H_Mem = Null_Handle then
         return;
      end if;

      Dst_Addr := GlobalLock (H_Mem);
      if Dst_Addr = System.Null_Address then
         Discard (GlobalFree (H_Mem));
         return;
      end if;

      declare
         Src_Bytes : Byte_Array (0 .. Byte_Len - 1);
         for Src_Bytes'Address use Src_Addr;
         pragma Import (Ada, Src_Bytes);

         Dst_Bytes : Byte_Array (0 .. Byte_Len - 1);
         for Dst_Bytes'Address use Dst_Addr;
         pragma Import (Ada, Dst_Bytes);
      begin
         Dst_Bytes := Src_Bytes;
      end;
      Discard (GlobalUnlock (H_Mem));

      --  Delete_On_Close => 1 lets IStream::Release free H_Mem automatically
      HR := CreateStreamOnHGlobal (H_Mem, 1, Loc_Strm'Access);
      if HR /= 0 or else Loc_Strm = Null_Handle then
         Discard (GlobalFree (H_Mem));
         return;
      end if;

      G_St := GdipLoadImageFromStream (Loc_Strm, Loc_Img'Access);
      if G_St /= 0 or else Loc_Img = Null_Handle then
         Release_COM_Stream (Loc_Strm);
         return;
      end if;

      Discard (GdipGetImageWidth (Loc_Img, W_Raw'Access));
      Discard (GdipGetImageHeight (Loc_Img, H_Raw'Access));
      if W_Raw = 0 or else H_Raw = 0 then
         Discard (GdipDisposeImage (Loc_Img));
         Release_COM_Stream (Loc_Strm);
         return;
      end if;

      Stream := Loc_Strm;
      Img    := Loc_Img;
      Img_W  := Natural (W_Raw);
      Img_H  := Natural (H_Raw);

      if GdipBitmapGetPixel (Img, 0, 0, ARGB'Access) = 0 then
         R := Interfaces.Shift_Right (ARGB, 16) and 16#FF#;
         G := Interfaces.Shift_Right (ARGB, 8) and 16#FF#;
         B := ARGB and 16#FF#;
         Bg_Color := R or Interfaces.Shift_Left (G, 8) or Interfaces.Shift_Left (B, 16);
      else
         Bg_Color := 16#0014_0B07#; -- fallback midnight navy matching art
      end if;

      if Brush /= Null_Handle then
         Discard (DeleteObject (Brush));
      end if;
      Brush := CreateSolidBrush (Bg_Color);
   end Load_Stream_Image;

   procedure Load_Gif_From_Memory (Src_Addr : System.Address; Byte_Len : Natural) is
      G_St    : GpStatus;
      F_Cnt   : aliased UINT := 0;
      Prop_Sz : aliased UINT := 0;
   begin
      Load_Stream_Image
        (Src_Addr, Byte_Len, Backing_Stream, Gif_Image, Gif_Width, Gif_Height, Bg_Brush);
      if Gif_Image = Null_Handle then
         return;
      end if;

      G_St := GdipImageGetFrameCount (Gif_Image, Frame_Dim_Time'Access, F_Cnt'Access);
      if G_St = 0 and then F_Cnt >= 1 then
         Frame_Count := Natural (F_Cnt);
      else
         Frame_Count := 1;
      end if;

      --  Read per-frame delays (PropertyTagFrameDelay, units of 10 ms)
      Frame_Delays_Ms := (others => Default_Delay_Ms);
      G_St := GdipGetPropertyItemSize (Gif_Image, PropertyTagFrameDelay, Prop_Sz'Access);
      if G_St = 0
        and then Prop_Sz >= GpPropertyItem'Size / 8
        and then Prop_Sz <= Max_Prop_Bytes
      then
         declare
            Buf : aliased Byte_Array (0 .. Natural (Prop_Sz) - 1) := (others => 0);
            for Buf'Alignment use 8;
         begin
            G_St := GdipGetPropertyItem
              (Gif_Image, PropertyTagFrameDelay, Prop_Sz, Buf (0)'Address);
            if G_St = 0 then
               declare
                  Item : GpPropertyItem;
                  for Item'Address use Buf (0)'Address;
                  pragma Import (Ada, Item);
                  Buf_Start : constant System.Storage_Elements.Integer_Address :=
                    System.Storage_Elements.To_Integer (Buf (0)'Address);
                  Buf_End   : constant System.Storage_Elements.Integer_Address :=
                    Buf_Start + System.Storage_Elements.Integer_Address (Buf'Length);
                  Val_Addr  : constant System.Storage_Elements.Integer_Address :=
                    System.Storage_Elements.To_Integer (Item.Value);
                  Val_Len   : constant Natural :=
                    (if Item.Length <= Prop_Sz then Natural (Item.Length) else 0);
                  Num_Delays : constant Natural :=
                    Natural'Min (Val_Len / 4,
                                 Natural'Min (Frame_Count, Max_Tracked_Frames));
               begin
                  if Item.Value /= System.Null_Address
                    and then Num_Delays > 0
                    and then Val_Len >= 4
                    and then Val_Addr >= Buf_Start
                    and then Val_Addr <= Buf_End - System.Storage_Elements.Integer_Address (Val_Len)
                    and then Val_Addr mod 4 = 0
                  then
                     declare
                        type U32_Arr is array (0 .. Num_Delays - 1) of Interfaces.Unsigned_32
                          with Convention => C;
                        Raw_D : U32_Arr;
                        for Raw_D'Address use Item.Value;
                        pragma Import (Ada, Raw_D);
                        Ms : Interfaces.Unsigned_32;
                     begin
                        for I in 0 .. Num_Delays - 1 loop
                           if Raw_D (I) < 2 then
                              Ms := Default_Delay_Ms;
                           elsif Raw_D (I) >= 200 then
                              Ms := 2000;
                           else
                              Ms := Raw_D (I) * 10;
                           end if;
                           Frame_Delays_Ms (I) := Ms;
                        end loop;
                     end;
                  end if;
               end;
            end if;
         end;
      end if;

      Current_Frame := 0;
      Discard (GdipImageSelectActiveFrame (Gif_Image, Frame_Dim_Time'Access, 0));
   end Load_Gif_From_Memory;

   procedure Load_Idle_From_Memory (Src_Addr : System.Address; Byte_Len : Natural) is
   begin
      Load_Stream_Image
        (Src_Addr, Byte_Len, Idle_Stream, Idle_Image, Idle_Width, Idle_Height, Idle_Bg_Brush);
   end Load_Idle_From_Memory;

   function Exe_Directory return String is
      Buf : aliased Win_WCHAR_Array (0 .. 4095) := (others => WCHAR_Nul);
      Len : DWORD;
   begin
      Len := GetModuleFileNameW (Null_Handle, Buf (0)'Address, DWORD (Buf'Length));
      if Len = 0 or else Len >= DWORD (Buf'Length) then
         return "";
      end if;
      declare
         Full : constant String := Wide_To_UTF8 (Buf, Natural (Len));
      begin
         if Full'Length = 0 then
            return "";
         end if;
         return Ada.Directories.Containing_Directory (Full);
      exception
         when others =>
            return "";
      end;
   end Exe_Directory;

   function Try_Load_File (Path : String; Is_Idle : Boolean) return Boolean is
      Data : PSX.IO.Files.Byte_Array_Access := null;
      St   : Status_Code;
   begin
      if Path'Length = 0 or else not Ada.Directories.Exists (Path) then
         return False;
      end if;
      PSX.IO.Files.Read_Entire_File (Path, Data, St);
      if St = Ok and then Data /= null and then Data'Length > 0 then
         if Is_Idle then
            Load_Idle_From_Memory (Data (Data'First)'Address, Data'Length);
         else
            Load_Gif_From_Memory (Data (Data'First)'Address, Data'Length);
         end if;
         PSX.IO.Files.Free_Bytes (Data);
         return (if Is_Idle then Idle_Image /= Null_Handle else Gif_Image /= Null_Handle);
      end if;
      PSX.IO.Files.Free_Bytes (Data);
      return False;
   end Try_Load_File;

   procedure Load_Asset_Or_Resource
     (Inst        : HINSTANCE;
      File_Name   : String;
      Resource_ID : Interfaces.Unsigned_64;
      Is_Idle     : Boolean)
   is
      Dir : constant String := Exe_Directory;
   begin
      --  1. Check optional external overrides relative to psxdec_gui.exe:
      --     <exe_dir>\assets\<File_Name> and <exe_dir>\..\assets\<File_Name>
      if Dir'Length > 0 then
         if Try_Load_File
           (Ada.Directories.Compose (Ada.Directories.Compose (Dir, "assets"), File_Name),
            Is_Idle)
         then
            return;
         end if;
         declare
            Loaded_Par : Boolean := False;
         begin
            begin
               declare
                  P_Dir : constant String := Ada.Directories.Containing_Directory (Dir);
               begin
                  if P_Dir'Length > 0 then
                     Loaded_Par := Try_Load_File
                       (Ada.Directories.Compose
                          (Ada.Directories.Compose (P_Dir, "assets"), File_Name),
                        Is_Idle);
                  end if;
               end;
            exception
               when Ada.IO_Exceptions.Name_Error
                  | Ada.IO_Exceptions.Use_Error =>
                  --  rationale: exe at filesystem root has no parent directory; fall through to CWD/RCDATA
                  Loaded_Par := False;
            end;
            if Loaded_Par then
               return;
            end if;
         end;
      end if;

      --  2. Check optional override in current working directory: assets\<File_Name>
      if Try_Load_File ("assets\" & File_Name, Is_Idle) then
         return;
      end if;

      --  3. Fall back to embedded Win32 RCDATA resource compiled into psxdec_gui.exe
      declare
         Res_H : constant HRSRC := FindResourceW (Inst, Resource_ID, RT_RCDATA);
         Mem_H : HGLOBAL;
         Ptr   : System.Address;
         Sz    : DWORD;
      begin
         if Res_H /= Null_Handle then
            Sz    := SizeofResource (Inst, Res_H);
            Mem_H := LoadResource (Inst, Res_H);
            if Mem_H /= Null_Handle and then Sz > 0 then
               Ptr := LockResource (Mem_H);
               if Ptr /= System.Null_Address then
                  if Is_Idle then
                     Load_Idle_From_Memory (Ptr, Natural (Sz));
                  else
                     Load_Gif_From_Memory (Ptr, Natural (Sz));
                  end if;
               end if;
            end if;
         end if;
      end;
   end Load_Asset_Or_Resource;

   procedure Initialize is
      Input : aliased GdiplusStartupInput;
      Inst  : constant HINSTANCE := GetModuleHandleW (System.Null_Address);
   begin
      if Gdiplus_Started then
         return;
      end if;

      if GdiplusStartup (Gdiplus_Token'Access, Input'Access, System.Null_Address) /= 0 then
         return;
      end if;
      Gdiplus_Started := True;

      Load_Asset_Or_Resource (Inst, "extracting.gif", Resource_ID_Extracting_GIF, Is_Idle => False);
      Load_Asset_Or_Resource (Inst, "Ada_PSX.jpg", Resource_ID_Idle_Artwork, Is_Idle => True);
   end Initialize;

   function Is_Loaded return Boolean is
     (Gif_Image /= Null_Handle and then Gif_Width > 0 and then Gif_Height > 0);

   function Is_Idle_Loaded return Boolean is
     (Idle_Image /= Null_Handle and then Idle_Width > 0 and then Idle_Height > 0);

   procedure Reset_To_First_Frame is
   begin
      if Is_Loaded then
         Current_Frame := 0;
         Discard (GdipImageSelectActiveFrame (Gif_Image, Frame_Dim_Time'Access, 0));
      end if;
   end Reset_To_First_Frame;

   function Current_Delay_Ms return Interfaces.Unsigned_32 is
   begin
      if Current_Frame < Max_Tracked_Frames then
         return Frame_Delays_Ms (Current_Frame);
      else
         return Default_Delay_Ms;
      end if;
   end Current_Delay_Ms;

   procedure Advance_Frame (Next_Delay_Ms : out Interfaces.Unsigned_32) is
   begin
      if not Is_Loaded or else Frame_Count <= 1 then
         Next_Delay_Ms := Default_Delay_Ms;
         return;
      end if;

      Current_Frame := (Current_Frame + 1) mod Frame_Count;
      Discard (GdipImageSelectActiveFrame (Gif_Image, Frame_Dim_Time'Access, UINT (Current_Frame)));
      Next_Delay_Ms := Current_Delay_Ms;
   end Advance_Frame;

   procedure Paint_Image_Centered
     (DC     : HDC;
      Target : RECT;
      Img    : GpImage;
      Img_W  : Natural;
      Img_H  : Natural;
      Brush  : HBRUSH)
   is
      Pane_W  : constant C.int := C.int'Max (1, C.int (Target.Right - Target.Left));
      Pane_H  : constant C.int := C.int'Max (1, C.int (Target.Bottom - Target.Top));
      Mem_DC  : HDC;
      Mem_Bmp : HBITMAP;
      Old_Obj : HGDIOBJ;
      Gfx     : aliased GpGraphics := Null_Handle;
      Fill_R  : aliased RECT := (Left => 0, Top => 0, Right => WIN_LONG (Pane_W), Bottom => WIN_LONG (Pane_H));
      Draw_W  : C.int;
      Draw_H  : C.int;
      Draw_X  : C.int;
      Draw_Y  : C.int;
   begin
      if Img = Null_Handle or else Img_W = 0 or else Img_H = 0 then
         return;
      end if;

      --  Aspect-ratio fit inside Pane_W x Pane_H
      Draw_W := Pane_W;
      Draw_H := (Pane_W * C.int (Img_H)) / C.int (Img_W);
      if Draw_H > Pane_H then
         Draw_H := Pane_H;
         Draw_W := (Pane_H * C.int (Img_W)) / C.int (Img_H);
      end if;
      Draw_X := (Pane_W - Draw_W) / 2;
      Draw_Y := (Pane_H - Draw_H) / 2;

      --  Double-buffered off-screen paint for zero flicker
      Mem_DC  := CreateCompatibleDC (DC);
      Mem_Bmp := CreateCompatibleBitmap (DC, Pane_W, Pane_H);
      if Mem_DC = Null_Handle or else Mem_Bmp = Null_Handle then
         if Mem_Bmp /= Null_Handle then
            Discard (DeleteObject (Mem_Bmp));
         end if;
         if Mem_DC /= Null_Handle then
            Discard (DeleteDC (Mem_DC));
         end if;
         return;
      end if;

      Old_Obj := SelectObject (Mem_DC, Mem_Bmp);
      if Brush /= Null_Handle then
         Discard (FillRect (Mem_DC, Fill_R'Access, Brush));
      else
         Discard (FillRect (Mem_DC, Fill_R'Access, GetSysColorBrush (COLOR_BTNFACE)));
      end if;

      if GdipCreateFromHDC (Mem_DC, Gfx'Access) = 0 and then Gfx /= Null_Handle then
         Discard (GdipSetInterpolationMode (Gfx, InterpolationModeHighQualityBicubic));
         Discard (GdipDrawImageRectI (Gfx, Img, Draw_X, Draw_Y, Draw_W, Draw_H));
         Discard (GdipDeleteGraphics (Gfx));
      end if;

      Discard (BitBlt (DC, C.int (Target.Left), C.int (Target.Top), Pane_W, Pane_H, Mem_DC, 0, 0, SRCCOPY));

      Discard (SelectObject (Mem_DC, Old_Obj));
      Discard (DeleteObject (Mem_Bmp));
      Discard (DeleteDC (Mem_DC));
   end Paint_Image_Centered;

   procedure Paint_Centered (DC : HDC; Target : RECT) is
   begin
      if Is_Loaded then
         Paint_Image_Centered (DC, Target, Gif_Image, Gif_Width, Gif_Height, Bg_Brush);
      end if;
   end Paint_Centered;

   procedure Paint_Idle_Centered (DC : HDC; Target : RECT) is
   begin
      if Is_Idle_Loaded then
         Paint_Image_Centered (DC, Target, Idle_Image, Idle_Width, Idle_Height, Idle_Bg_Brush);
      end if;
   end Paint_Idle_Centered;

   procedure Shutdown is
   begin
      if Gif_Image /= Null_Handle then
         Discard (GdipDisposeImage (Gif_Image));
         Gif_Image := Null_Handle;
      end if;
      Release_COM_Stream (Backing_Stream);
      if Bg_Brush /= Null_Handle then
         Discard (DeleteObject (Bg_Brush));
         Bg_Brush := Null_Handle;
      end if;
      Gif_Width     := 0;
      Gif_Height    := 0;
      Frame_Count   := 0;
      Current_Frame := 0;

      if Idle_Image /= Null_Handle then
         Discard (GdipDisposeImage (Idle_Image));
         Idle_Image := Null_Handle;
      end if;
      Release_COM_Stream (Idle_Stream);
      if Idle_Bg_Brush /= Null_Handle then
         Discard (DeleteObject (Idle_Bg_Brush));
         Idle_Bg_Brush := Null_Handle;
      end if;
      Idle_Width  := 0;
      Idle_Height := 0;

      if Gdiplus_Started then
         GdiplusShutdown (Gdiplus_Token);
         Gdiplus_Started := False;
      end if;
   end Shutdown;

end PSX.GUI.GIF;
