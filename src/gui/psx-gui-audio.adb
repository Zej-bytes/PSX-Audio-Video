with PSX.Output.WAV;
with PSX.IO.Files;
with Win32_Bindings; use Win32_Bindings;

package body PSX.GUI.Audio is

   use type PSX.IO.Files.Byte_Array_Access;

   protected Audio_Controller is
      procedure Request_Play
        (Rate     : PSX.Audio.Sample_Rate_Hz;
         Ch       : PSX.Audio.Channel_Count;
         PCM_Data : PSX.IO.Files.Byte_Array_Access);
      procedure Request_Stop;
      procedure Request_Shutdown;
      function Stop_Requested return Boolean;
      entry Wait_Next_Job
        (Rate     : out PSX.Audio.Sample_Rate_Hz;
         Ch       : out PSX.Audio.Channel_Count;
         PCM_Data : out PSX.IO.Files.Byte_Array_Access;
         Quit     : out Boolean);
   private
      Has_Job   : Boolean := False;
      Stop_Flag : Boolean := False;
      Quit_Flag : Boolean := False;
      Job_Rate  : PSX.Audio.Sample_Rate_Hz := 37800;
      Job_Ch    : PSX.Audio.Channel_Count  := 2;
      Job_Data  : PSX.IO.Files.Byte_Array_Access := null;
   end Audio_Controller;

   protected body Audio_Controller is
      procedure Request_Play
        (Rate     : PSX.Audio.Sample_Rate_Hz;
         Ch       : PSX.Audio.Channel_Count;
         PCM_Data : PSX.IO.Files.Byte_Array_Access)
      is
      begin
         PSX.IO.Files.Free_Bytes (Job_Data);
         Job_Rate  := Rate;
         Job_Ch    := Ch;
         Job_Data  := PCM_Data;
         Has_Job   := True;
         Stop_Flag := True; -- interrupt any active playback first
      end Request_Play;

      procedure Request_Stop is
      begin
         PSX.IO.Files.Free_Bytes (Job_Data);
         Has_Job   := False;
         Stop_Flag := True;
      end Request_Stop;

      procedure Request_Shutdown is
      begin
         PSX.IO.Files.Free_Bytes (Job_Data);
         Has_Job   := False;
         Stop_Flag := True;
         Quit_Flag := True;
      end Request_Shutdown;

      function Stop_Requested return Boolean is (Stop_Flag or else Quit_Flag);

      entry Wait_Next_Job
        (Rate     : out PSX.Audio.Sample_Rate_Hz;
         Ch       : out PSX.Audio.Channel_Count;
         PCM_Data : out PSX.IO.Files.Byte_Array_Access;
         Quit     : out Boolean)
        when Has_Job or else Quit_Flag
      is
      begin
         if Quit_Flag then
            Rate     := 37800;
            Ch       := 2;
            PCM_Data := null;
            Quit     := True;
            return;
         end if;

         Rate      := Job_Rate;
         Ch        := Job_Ch;
         PCM_Data  := Job_Data;
         Job_Data  := null;
         Has_Job   := False;
         Stop_Flag := False;
         Quit      := False;
      end Wait_Next_Job;
   end Audio_Controller;

   task Audio_Player_Task;
   task body Audio_Player_Task is
      Rate : PSX.Audio.Sample_Rate_Hz;
      Ch   : PSX.Audio.Channel_Count;
      Buf  : PSX.IO.Files.Byte_Array_Access;
      Quit : Boolean;
   begin
      loop
         Audio_Controller.Wait_Next_Job (Rate, Ch, Buf, Quit);
         exit when Quit;

         if Buf /= null and then Buf'Length > 0 then
            declare
               H_Wave : aliased HWAVEOUT := Null_Handle;
               Fmt    : aliased WAVEFORMATEX :=
                 (wFormatTag      => WAVE_FORMAT_PCM,
                  nChannels       => WORD (Ch),
                  nSamplesPerSec  => DWORD (Rate),
                  nAvgBytesPerSec => DWORD (Rate) * DWORD (Ch) * 2,
                  nBlockAlign     => WORD (Ch) * 2,
                  wBitsPerSample  => 16,
                  cbSize          => 0);
               Hdr    : aliased WAVEHDR :=
                 (lpData          => Buf (Buf'First)'Address,
                  dwBufferLength  => DWORD (Buf'Length),
                  dwBytesRecorded => 0,
                  dwUser          => 0,
                  dwFlags         => 0,
                  dwLoops         => 0,
                  lpNext          => Null_Handle,
                  reserved        => 0);
               Res    : MMRESULT;
               Hdr_Sz : constant UINT := WAVEHDR'Size / 8;
            begin
               Res := waveOutOpen (H_Wave'Access, WAVE_MAPPER, Fmt'Access, 0, 0, 0);
               if Res = 0 then
                  Res := waveOutPrepareHeader (H_Wave, Hdr'Access, Hdr_Sz);
                  if Res = 0 then
                     Res := waveOutWrite (H_Wave, Hdr'Access, Hdr_Sz);
                     if Res = 0 then
                        while (Hdr.dwFlags and WHDR_DONE) = 0 loop
                           if Audio_Controller.Stop_Requested then
                              Res := waveOutReset (H_Wave);
                              exit;
                           end if;
                           delay 0.02;
                        end loop;
                     end if;
                     Res := waveOutUnprepareHeader (H_Wave, Hdr'Access, Hdr_Sz);
                  end if;
                  Res := waveOutClose (H_Wave);
               end if;
            end;
            PSX.IO.Files.Free_Bytes (Buf);
         end if;
      end loop;
   end Audio_Player_Task;

   procedure Play_PCM_Async
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Samples     : I16_Array;
      Count       : Natural)
   is
      Raw  : PSX.IO.Files.Byte_Array_Access;
      Used : Natural;
      St   : Status_Code;
   begin
      if Count = 0 then
         return;
      end if;
      Raw := new Byte_Array (0 .. Count * 2 - 1);
      PSX.Output.WAV.Serialize_PCM16 (Samples, Count, Raw.all, Used, St);
      if St = Ok and then Used > 0 then
         Audio_Controller.Request_Play (Sample_Rate, Channels, Raw);
      else
         PSX.IO.Files.Free_Bytes (Raw);
      end if;
   end Play_PCM_Async;

   procedure Stop_Playback is
   begin
      Audio_Controller.Request_Stop;
   end Stop_Playback;

   procedure Shutdown is
   begin
      Audio_Controller.Request_Shutdown;
   end Shutdown;

end PSX.GUI.Audio;
