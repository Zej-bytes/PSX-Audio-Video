with Interfaces;
with Win32_Bindings;

package PSX.GUI.GIF is

   --  Initialize GDI+ and load:
   --    1. Extracting animation: <exe_dir>\assets\extracting.gif -> .\assets\extracting.gif
   --       -> embedded Win32 RCDATA resource (ID 1000).
   --    2. Idle preview artwork: <exe_dir>\assets\Ada_PSX.jpg -> .\assets\Ada_PSX.jpg
   --       -> embedded Win32 RCDATA resource (ID 1001).
   --  Samples pixel (0, 0) from each image for seamless dark letterbox bars.
   procedure Initialize;

   function Is_Loaded return Boolean;

   function Is_Idle_Loaded return Boolean;

   procedure Reset_To_First_Frame;

   function Current_Delay_Ms return Interfaces.Unsigned_32;

   --  Advance to the next animation frame and return its delay in milliseconds.
   procedure Advance_Frame (Next_Delay_Ms : out Interfaces.Unsigned_32);

   --  Flicker-free double-buffered paint of the active GIF frame centered with
   --  aspect-ratio fit inside Target.
   procedure Paint_Centered
     (DC     : Win32_Bindings.HDC;
      Target : Win32_Bindings.RECT);

   --  Flicker-free double-buffered paint of the idle artwork (Ada_PSX.jpg) centered
   --  with aspect-ratio fit inside Target when no media item is being previewed.
   procedure Paint_Idle_Centered
     (DC     : Win32_Bindings.HDC;
      Target : Win32_Bindings.RECT);

   procedure Shutdown;

end PSX.GUI.GIF;
