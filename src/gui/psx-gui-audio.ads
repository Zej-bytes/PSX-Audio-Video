with PSX.Audio;

package PSX.GUI.Audio is

   --  Start non-blocking background playback of 16-bit signed PCM audio via
   --  Win32 winmm waveOut. Stops any previous playback automatically.
   procedure Play_PCM_Async
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Samples     : I16_Array;
      Count       : Natural);

   --  Immediately stop active playback and release WinMM device.
   procedure Stop_Playback;

   --  Cleanly shut down the background audio task on application exit.
   procedure Shutdown;

end PSX.GUI.Audio;
