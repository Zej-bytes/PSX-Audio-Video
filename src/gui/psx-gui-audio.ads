with PSX.Audio;
with PSX.IO.Files;

package PSX.GUI.Audio is

   type Abort_Check_Fn is access function return Boolean;

   --  Serialize signed 16-bit PCM into little-endian bytes suitable for Load_PCM_Bytes
   --  (call on a background worker task so the Win32 UI thread never blocks on large tracks).
   --  Checks Should_Abort every 4096 samples and returns null cleanly if aborted.
   function Serialize_PCM16_Buffer
     (Samples      : I16_Array;
      Count        : Natural;
      Should_Abort : Abort_Check_Fn := null) return PSX.IO.Files.Byte_Array_Access;

   --  Transfer ownership of a pre-serialized PCM buffer to the audio player task
   --  without starting playback (O(1) pointer handoff; Raw_Bytes is nulled on return).
   procedure Load_PCM_Bytes
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Raw_Bytes   : in out PSX.IO.Files.Byte_Array_Access);

   --  Start or seek playback of the already-loaded PCM buffer from Start_Frame
   --  with zero heap allocations and zero copying on the caller thread.
   procedure Play_Loaded (Start_Frame : Natural := 0);

   --  Release any loaded PCM buffer and stop active playback.
   procedure Clear_Loaded;

   --  Convenience one-shot async playback (serializes Samples and starts at Start_Frame).
   procedure Play_PCM_Async
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Samples     : I16_Array;
      Count       : Natural;
      Start_Frame : Natural := 0);

   --  Query live playback status and approximate played PCM frame index (lock-safe).
   procedure Get_Playback_State
     (Is_Playing   : out Boolean;
      Cur_Frame    : out Natural;
      Total_Frames : out Natural;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz);

   --  Immediately stop active playback and release WinMM device (keeps loaded buffer for instant resume/seek).
   procedure Stop_Playback;

   --  Cleanly shut down the background audio task on application exit.
   procedure Shutdown;

end PSX.GUI.Audio;
