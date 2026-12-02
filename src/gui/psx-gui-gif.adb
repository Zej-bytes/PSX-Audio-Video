with Interfaces.C; use Interfaces.C;
with Interfaces.C.Strings; use Interfaces.C.Strings;
with System;
with Ada.Directories;
with Ada.Unchecked_Conversion;
with PSX.IO.Files;
with Win32_Bindings; use Win32_Bindings;

package body PSX.GUI.GIF is

   use type System.Address;
   use type PSX.IO.Files.Byte_Array_Access;

   Resource_ID_Extracting_GIF : constant Unsigned_64 := 1000;
   Default_Delay_Ms           : constant Unsigned_32 := 100;
   Max_Tracked_Frames         : constant := 512;

   --  GDI+ FrameDimensionTime GUID: {6AEDBD6D-3FB5-418A-83A6-7F45229DC872}
   Frame_Dim_Time : aliased constant GUID :=
     (Data1 => 16#6AED_BD6D#,
      Data2 => 16#3FB5#,
      Data3 => 16#418A#,
      Data4 => (16#83#, 16#A6#, 16#7F#, 16#45#, 16#22#, 16#9D#, 16#C8#, 16#72#));

   type Delay_Array is array (0 .. Max_Tracked_Frames - 1) of Unsigned_32;

   Gdiplus_Started : Boolean     := False;
   Gdiplus_Token   : aliased Unsigned_64 := 0;
   Backing_Stream  : aliased IStream := Null_Handle;
   Gif_Image       : aliased GpImage := Null_Handle;
   Gif_Width       : Natural     := 0;
   Gif_Height      : Natural     := 0;
   Frame_Count     : Natural     := 0;
   Current_Frame   : Natural     := 0;
   Frame_Delays_Ms : Delay_Array := (others => Default_Delay_Ms);
   Bg_Brush        : HBRUSH      := Null_Handle;

   procedure Discard (X : int) is
      pragma Unreferenced (X);
   begin
      null;
   end Discard;

   procedure Discard (X : Integer_32) is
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
      type Release_Fn is access function (Self : IStream) return Unsigned_32
        with Convention => Stdcall;
      type VTable_Array is array (0 .. 2) of System.Address
        with Convention => C;
      type VTable_Ptr is access all VTable_Array;
      type Object_Ptr is access all VTable_Ptr;
      function To_Obj is new Ada.Unchecked_Conversion (System.Address, Object_Ptr);
      function To_Rel is new Ada.Unchecked_Conversion (System.Address, Release_Fn);
      Ref_Cnt : Unsigned_32;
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

   procedure Load_From_Memory (Src_Addr : System.Address; Byte_Len : Natural) is
      H_Mem    : HGLOBAL;
      Dst_Addr : System.Address;
      HR       : HRESULT;
      G_St     : GpStatus;
      W_Raw    : aliased UINT := 0;
      H_Raw    : aliased UINT := 0;
      F_Cnt    : aliased UINT := 0;
      Prop_Sz  : aliased UINT := 0;
      ARGB     : aliased Unsigned_32 := 16#FF07_0B14#;
      R, G, B  : Unsigned_32;
      Bg_Color : COLORREF;
   begin
      if Src_Addr = System.Null_Address or else Byte_Len = 0 then
         return;
      end if;

      H_Mem := GlobalAlloc (GMEM_MOVEABLE, size_t (Byte_Len));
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
      HR := CreateStreamOnHGlobal (H_Mem, 1, Backing_Stream'Access);
      if HR /= 0 or else Backing_Stream = Null_Handle then
         Discard (GlobalFree (H_Mem));
         Backing_Stream := Null_Handle;
         return;
      end if;

      G_St := GdipLoadImageFromStream (Backing_Stream, Gif_Image'Access);
      if G_St /= 0 or else Gif_Image = Null_Handle then
         Release_COM_Stream (Backing_Stream);
         Gif_Image := Null_Handle;
         return;
      end if;

      Discard (GdipGetImageWidth (Gif_Image, W_Raw'Access));
      Discard (GdipGetImageHeight (Gif_Image, H_Raw'Access));
      Gif_Width  := Natural (W_Raw);
      Gif_Height := Natural (H_Raw);

      G_St := GdipImageGetFrameCount (Gif_Image, Frame_Dim_Time'Access, F_Cnt'Access);
      if G_St = 0 and then F_Cnt >= 1 then
         Frame_Count := Natural (F_Cnt);
      else
         Frame_Count := 1;
      end if;

      --  Read per-frame delays (PropertyTagFrameDelay, units of 10 ms)
      Frame_Delays_Ms := (others => Default_Delay_Ms);
      G_St := GdipGetPropertyItemSize (Gif_Image, PropertyTagFrameDelay, Prop_Sz'Access);
      if G_St = 0 and then Prop_Sz >= GpPropertyItem'Size / 8 then
         declare
            Buf : aliased Byte_Array (0 .. Natural (Prop_Sz) - 1) := (others => 0);
         begin
            G_St := GdipGetPropertyItem
              (Gif_Image, PropertyTagFrameDelay, Prop_Sz, Buf (0)'Address);
            if G_St = 0 then
               declare
                  Item : GpPropertyItem;
                  for Item'Address use Buf (0)'Address;
                  pragma Import (Ada, Item);
                  Num_Delays : constant Natural :=
                    Natural'Min (Natural (Item.Length) / 4,
                                 Natural'Min (Frame_Count, Max_Tracked_Frames));
               begin
                  if Item.Value /= System.Null_Address and then Num_Delays > 0 then
                     declare
                        type U32_Arr is array (0 .. Num_Delays - 1) of Unsigned_32
                          with Convention => C;
                        Raw_D : U32_Arr;
                        for Raw_D'Address use Item.Value;
                        pragma Import (Ada, Raw_D);
                        Ms : Unsigned_32;
                     begin
                        for I in 0 .. Num_Delays - 1 loop
                           Ms := Raw_D (I) * 10;
                           if Ms < 20 then
                              Ms := Default_Delay_Ms;
                           elsif Ms > 2000 then
                              Ms := 2000;
                           end if;
                           Frame_Delays_Ms (I) := Ms;
                        end loop;
                     end;
                  end if;
               end;
            end if;
         end;
      end if;

      --  Select frame 0 and sample top-left pixel (0, 0) for matching dark letterbox brush
      Current_Frame := 0;
      Discard (GdipImageSelectActiveFrame (Gif_Image, Frame_Dim_Time'Access, 0));
      if GdipBitmapGetPixel (Gif_Image, 0, 0, ARGB'Access) = 0 then
         R := Shift_Right (ARGB, 16) and 16#FF#;
         G := Shift_Right (ARGB, 8) and 16#FF#;
         B := ARGB and 16#FF#;
         Bg_Color := R or Shift_Left (G, 8) or Shift_Left (B, 16);
      else
         Bg_Color := 16#0014_0B07#; -- fallback midnight navy matching art
      end if;

      if Bg_Brush /= Null_Handle then
         Discard (DeleteObject (Bg_Brush));
      end if;
      Bg_Brush := CreateSolidBrush (Bg_Color);
   end Load_From_Memory;

   function Exe_Directory return String is
      Buf : aliased char_array (0 .. 519) := (others => nul);
      Len : DWORD;
   begin
      Len := GetModuleFileNameA (Null_Handle, Buf (0)'Address, 512);
      if Len = 0 then
         return "";
      end if;
      declare
         Full : constant String := To_Ada (Buf);
      begin
         return Ada.Directories.Containing_Directory (Full);
      exception
         when others =>
            return "";
      end;
   end Exe_Directory;

   function Try_Load_File (Path : String) return Boolean is
      Data : PSX.IO.Files.Byte_Array_Access := null;
      St   : Status_Code;
   begin
      if Path'Length = 0 or else not Ada.Directories.Exists (Path) then
         return False;
      end if;
      PSX.IO.Files.Read_Entire_File (Path, Data, St);
      if St = Ok and then Data /= null and then Data'Length > 0 then
         Load_From_Memory (Data (0)'Address, Data'Length);
         PSX.IO.Files.Free_Bytes (Data);
         return Gif_Image /= Null_Handle;
      end if;
      PSX.IO.Files.Free_Bytes (Data);
      return False;
   end Try_Load_File;

   procedure Initialize is
      Input : aliased GdiplusStartupInput;
      Inst  : constant HINSTANCE := GetModuleHandleA (Null_Ptr);
   begin
      if Gdiplus_Started then
         return;
      end if;

      if GdiplusStartup (Gdiplus_Token'Access, Input'Access, System.Null_Address) /= 0 then
         return;
      end if;
      Gdiplus_Started := True;

      --  1. Check optional external override next to psxdec_gui.exe: <exe_dir>\assets\extracting.gif
      declare
         Dir : constant String := Exe_Directory;
      begin
         if Dir'Length > 0
           and then Try_Load_File
             (Ada.Directories.Compose (Ada.Directories.Compose (Dir, "assets"), "extracting.gif"))
         then
            return;
         end if;
      end;

      --  2. Check optional override in current working directory: assets\extracting.gif
      if Try_Load_File ("assets\extracting.gif") then
         return;
      end if;

      --  3. Fall back to embedded Win32 RCDATA resource (ID 1000) compiled into psxdec_gui.exe
      declare
         Res_H : constant HRSRC := FindResourceA (Inst, Resource_ID_Extracting_GIF, RT_RCDATA);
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
                  Load_From_Memory (Ptr, Natural (Sz));
               end if;
            end if;
         end if;
      end;
   end Initialize;

   function Is_Loaded return Boolean is
     (Gif_Image /= Null_Handle and then Gif_Width > 0 and then Gif_Height > 0);

   procedure Reset_To_First_Frame is
   begin
      if Is_Loaded then
         Current_Frame := 0;
         Discard (GdipImageSelectActiveFrame (Gif_Image, Frame_Dim_Time'Access, 0));
      end if;
   end Reset_To_First_Frame;

   function Current_Delay_Ms return Unsigned_32 is
   begin
      if Current_Frame < Max_Tracked_Frames then
         return Frame_Delays_Ms (Current_Frame);
      else
         return Default_Delay_Ms;
      end if;
   end Current_Delay_Ms;

   procedure Advance_Frame (Next_Delay_Ms : out Unsigned_32) is
   begin
      if not Is_Loaded or else Frame_Count <= 1 then
         Next_Delay_Ms := Default_Delay_Ms;
         return;
      end if;

      Current_Frame := (Current_Frame + 1) mod Frame_Count;
      Discard (GdipImageSelectActiveFrame (Gif_Image, Frame_Dim_Time'Access, UINT (Current_Frame)));
      Next_Delay_Ms := Current_Delay_Ms;
   end Advance_Frame;

   procedure Paint_Centered (DC : HDC; Target : RECT) is
      Pane_W  : constant int := int'Max (1, int (Target.Right - Target.Left));
      Pane_H  : constant int := int'Max (1, int (Target.Bottom - Target.Top));
      Mem_DC  : HDC;
      Mem_Bmp : HBITMAP;
      Old_Obj : HGDIOBJ;
      Gfx     : aliased GpGraphics := Null_Handle;
      Fill_R  : aliased RECT := (Left => 0, Top => 0, Right => WIN_LONG (Pane_W), Bottom => WIN_LONG (Pane_H));
      Draw_W  : int;
      Draw_H  : int;
      Draw_X  : int;
      Draw_Y  : int;
   begin
      if not Is_Loaded then
         return;
      end if;

      --  Aspect-ratio fit inside Pane_W x Pane_H
      Draw_W := Pane_W;
      Draw_H := (Pane_W * int (Gif_Height)) / int (Gif_Width);
      if Draw_H > Pane_H then
         Draw_H := Pane_H;
         Draw_W := (Pane_H * int (Gif_Width)) / int (Gif_Height);
      end if;
      Draw_X := (Pane_W - Draw_W) / 2;
      Draw_Y := (Pane_H - Draw_H) / 2;

      --  Double-buffered off-screen paint for zero flicker at 10+ FPS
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
      if Bg_Brush /= Null_Handle then
         Discard (FillRect (Mem_DC, Fill_R'Access, Bg_Brush));
      else
         Discard (FillRect (Mem_DC, Fill_R'Access, GetSysColorBrush (COLOR_BTNFACE)));
      end if;

      if GdipCreateFromHDC (Mem_DC, Gfx'Access) = 0 and then Gfx /= Null_Handle then
         Discard (GdipSetInterpolationMode (Gfx, InterpolationModeHighQualityBicubic));
         Discard (GdipDrawImageRectI (Gfx, Gif_Image, Draw_X, Draw_Y, Draw_W, Draw_H));
         Discard (GdipDeleteGraphics (Gfx));
      end if;

      Discard (BitBlt (DC, int (Target.Left), int (Target.Top), Pane_W, Pane_H, Mem_DC, 0, 0, SRCCOPY));

      Discard (SelectObject (Mem_DC, Old_Obj));
      Discard (DeleteObject (Mem_Bmp));
      Discard (DeleteDC (Mem_DC));
   end Paint_Centered;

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
      if Gdiplus_Started then
         GdiplusShutdown (Gdiplus_Token);
         Gdiplus_Started := False;
      end if;
   end Shutdown;

end PSX.GUI.GIF;
