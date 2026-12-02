with Interfaces;
with Win32_Bindings;

package PSX.GUI.GIF is

   --  Initialize GDI+ and load the extracting GIF animation:
   --    1. Checks for an optional override at <exe_dir>\assets\extracting.gif
   --       (or .\assets\extracting.gif).
   --    2. Falls back to the embedded Win32 RCDATA resource (ID 1000).
   --  Samples pixel (0, 0) from frame 0 for seamless dark letterbox bars.
   procedure Initialize;

   function Is_Loaded return Boolean;

   procedure Reset_To_First_Frame;

   function Current_Delay_Ms return Interfaces.Unsigned_32;

   --  Advance to the next animation frame and return its delay in milliseconds.
   procedure Advance_Frame (Next_Delay_Ms : out Interfaces.Unsigned_32);

   --  Flicker-free double-buffered paint of the active GIF frame centered with
   --  aspect-ratio fit inside Target.
   procedure Paint_Centered
     (DC     : Win32_Bindings.HDC;
      Target : Win32_Bindings.RECT);

   procedure Shutdown;

end PSX.GUI.GIF;
