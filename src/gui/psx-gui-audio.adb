with System.Storage_Elements;
with PSX.Output.WAV;
with PSX.IO.Files;
with Win32_Bindings; use Win32_Bindings;

package body PSX.GUI.Audio is

   use type PSX.IO.Files.Byte_Array_Access;
   use type System.Address;

   protected Audio_Controller is
      procedure Request_Play
        (Rate     : PSX.Audio.Sample_Rate_Hz;
         Ch       : PSX.Audio.Channel_Count;
         PCM_Data : PSX.IO.Files.Byte_Array_Access;
         Old_Data : out PSX.IO.Files.Byte_Array_Access);
      procedure Request_Stop
        (Old_Data : out PSX.IO.Files.Byte_Array_Access);
      procedure Request_Shutdown
        (Old_Data : out PSX.IO.Files.Byte_Array_Access);
      procedure Mark_Task_Stopped;
      entry Wait_Stopped;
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
      Task_Done : Boolean := False;
      Job_Rate  : PSX.Audio.Sample_Rate_Hz := 37800;
      Job_Ch    : PSX.Audio.Channel_Count  := 2;
      Job_Data  : PSX.IO.Files.Byte_Array_Access := null;
   end Audio_Controller;

   protected body Audio_Controller is
      procedure Request_Play
        (Rate     : PSX.Audio.Sample_Rate_Hz;
         Ch       : PSX.Audio.Channel_Count;
         PCM_Data : PSX.IO.Files.Byte_Array_Access;
         Old_Data : out PSX.IO.Files.Byte_Array_Access)
      is
      begin
         Old_Data  := Job_Data;
         Job_Rate  := Rate;
         Job_Ch    := Ch;
         Job_Data  := PCM_Data;
         Has_Job   := True;
         Stop_Flag := True; -- interrupt any active playback first
      end Request_Play;

      procedure Request_Stop
        (Old_Data : out PSX.IO.Files.Byte_Array_Access)
      is
      begin
         Old_Data  := Job_Data;
         Job_Data  := null;
         Has_Job   := False;
         Stop_Flag := True;
      end Request_Stop;

      procedure Request_Shutdown
        (Old_Data : out PSX.IO.Files.Byte_Array_Access)
      is
      begin
         Old_Data  := Job_Data;
         Job_Data  := null;
         Has_Job   := False;
         Stop_Flag := True;
         Quit_Flag := True;
      end Request_Shutdown;

      procedure Mark_Task_Stopped is
      begin
         Task_Done := True;
      end Mark_Task_Stopped;

      entry Wait_Stopped when Task_Done is
      begin
         null;
      end Wait_Stopped;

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
      Buf  : PSX.IO.Files.Byte_Array_Access := null;
      Quit : Boolean;
   begin
      loop
         Audio_Controller.Wait_Next_Job (Rate, Ch, Buf, Quit);
         exit when Quit;

         if Buf /= null and then Buf'Length > 0 then
            declare
               Num_Slots   : constant := 3;
               Frame_Bytes : constant Positive := Positive (Ch) * 2;
               Raw_Chunk   : constant Natural  := ((Natural (Rate) * 32) / 1000) * Frame_Bytes;
               Chunk_Bytes : constant Positive := Positive'Max (Frame_Bytes * 64, Raw_Chunk);
               H_Wave      : aliased HWAVEOUT := Null_Handle;
               Evt         : HANDLE := Null_Handle;
               Opened      : Boolean := False;
               Fmt         : aliased WAVEFORMATEX :=
                 (wFormatTag      => WAVE_FORMAT_PCM,
                  nChannels       => WORD (Ch),
                  nSamplesPerSec  => DWORD (Rate),
                  nAvgBytesPerSec => DWORD (Rate) * DWORD (Ch) * 2,
                  nBlockAlign     => WORD (Ch) * 2,
                  wBitsPerSample  => 16,
                  cbSize          => 0);
               Hdrs        : array (0 .. Num_Slots - 1) of aliased WAVEHDR :=
                 (others =>
                    (lpData          => System.Null_Address,
                     dwBufferLength  => 0,
                     dwBytesRecorded => 0,
                     dwUser          => 0,
                     dwFlags         => 0,
                     dwLoops         => 0,
                     lpNext          => Null_Handle,
                     reserved        => 0));
               Prepared    : array (0 .. Num_Slots - 1) of Boolean := (others => False);
               In_Flight   : array (0 .. Num_Slots - 1) of Boolean := (others => False);
               Offset      : Natural := 0;
               Any_Active  : Boolean;
               Res         : MMRESULT;
               Wait_Res    : DWORD;
               Close_Res   : BOOL;
               pragma Unreferenced (Wait_Res, Close_Res);
               Hdr_Sz      : constant UINT := WAVEHDR'Size / 8;
               Cb_Val      : Interfaces.Unsigned_64 := 0;
               Open_Flags  : DWORD := 0;
            begin
               Evt := CreateEventW
                 (System.Null_Address, 0, 0, System.Null_Address);
               if Evt /= Null_Handle then
                  Cb_Val     := Interfaces.Unsigned_64 (System.Storage_Elements.To_Integer (Evt));
                  Open_Flags := CALLBACK_EVENT;
               end if;

               Res := waveOutOpen (H_Wave'Access, WAVE_MAPPER, Fmt'Access, Cb_Val, 0, Open_Flags);
               if Res = 0 then
                  Opened := True;
                  loop
                     if Audio_Controller.Stop_Requested then
                        Res := waveOutReset (H_Wave);
                        exit;
                     end if;

                     for S in Hdrs'Range loop
                        if In_Flight (S) and then (Hdrs (S).dwFlags and WHDR_DONE) /= 0 then
                           Res := waveOutUnprepareHeader (H_Wave, Hdrs (S)'Access, Hdr_Sz);
                           Prepared (S)  := False;
                           In_Flight (S) := False;
                        end if;

                        if not In_Flight (S) and then Offset < Buf'Length then
                           declare
                              Take : constant Natural :=
                                Natural'Min (Chunk_Bytes, Buf'Length - Offset);
                           begin
                              Hdrs (S) :=
                                (lpData          => Buf (Buf'First + Offset)'Address,
                                 dwBufferLength  => DWORD (Take),
                                 dwBytesRecorded => 0,
                                 dwUser          => 0,
                                 dwFlags         => 0,
                                 dwLoops         => 0,
                                 lpNext          => Null_Handle,
                                 reserved        => 0);
                              Offset := Offset + Take;
                              Res := waveOutPrepareHeader (H_Wave, Hdrs (S)'Access, Hdr_Sz);
                              if Res = 0 then
                                 Prepared (S) := True;
                                 Res := waveOutWrite (H_Wave, Hdrs (S)'Access, Hdr_Sz);
                                 if Res = 0 then
                                    In_Flight (S) := True;
                                 else
                                    Res := waveOutUnprepareHeader (H_Wave, Hdrs (S)'Access, Hdr_Sz);
                                    Prepared (S) := False;
                                    Offset := Buf'Length;
                                 end if;
                              else
                                 Offset := Buf'Length;
                              end if;
                           end;
                        end if;
                     end loop;

                     Any_Active := False;
                     for S in In_Flight'Range loop
                        if In_Flight (S) then
                           Any_Active := True;
                        end if;
                     end loop;
                     exit when not Any_Active and then Offset >= Buf'Length;

                     if Evt /= Null_Handle then
                        Wait_Res := WaitForSingleObject (Evt, 20);
                     else
                        delay 0.015;
                     end if;
                  end loop;

                  for S in Hdrs'Range loop
                     if Prepared (S) then
                        Res := waveOutUnprepareHeader (H_Wave, Hdrs (S)'Access, Hdr_Sz);
                        Prepared (S) := False;
                     end if;
                  end loop;
                  Res := waveOutClose (H_Wave);
                  Opened := False;
               end if;
               if Evt /= Null_Handle then
                  Close_Res := CloseHandle (Evt);
                  Evt := Null_Handle;
               end if;
            exception
               when others =>
                  if Opened then
                     Res := waveOutReset (H_Wave);
                     for S in Hdrs'Range loop
                        if Prepared (S) then
                           Res := waveOutUnprepareHeader (H_Wave, Hdrs (S)'Access, Hdr_Sz);
                        end if;
                     end loop;
                     Res := waveOutClose (H_Wave);
                  end if;
                  if Evt /= Null_Handle then
                     Close_Res := CloseHandle (Evt);
                  end if;
            end;
            PSX.IO.Files.Free_Bytes (Buf);
         end if;
      end loop;
      Audio_Controller.Mark_Task_Stopped;
   exception
      when others =>
         PSX.IO.Files.Free_Bytes (Buf);
         Audio_Controller.Mark_Task_Stopped;
   end Audio_Player_Task;

   procedure Play_PCM_Async
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Samples     : I16_Array;
      Count       : Natural)
   is
      Raw  : PSX.IO.Files.Byte_Array_Access := null;
      Old  : PSX.IO.Files.Byte_Array_Access := null;
      Used : Natural;
      St   : Status_Code;
   begin
      if Count = 0 then
         return;
      end if;
      Raw := new Byte_Array (0 .. Count * 2 - 1);
      PSX.Output.WAV.Serialize_PCM16 (Samples, Count, Raw.all, Used, St);
      if St = Ok and then Used > 0 then
         Audio_Controller.Request_Play (Sample_Rate, Channels, Raw, Old);
         PSX.IO.Files.Free_Bytes (Old);
      else
         PSX.IO.Files.Free_Bytes (Raw);
      end if;
   exception
      when others =>
         PSX.IO.Files.Free_Bytes (Raw);
   end Play_PCM_Async;

   procedure Stop_Playback is
      Old : PSX.IO.Files.Byte_Array_Access := null;
   begin
      Audio_Controller.Request_Stop (Old);
      PSX.IO.Files.Free_Bytes (Old);
   end Stop_Playback;

   procedure Shutdown is
      Old : PSX.IO.Files.Byte_Array_Access := null;
   begin
      Audio_Controller.Request_Shutdown (Old);
      PSX.IO.Files.Free_Bytes (Old);
      Audio_Controller.Wait_Stopped;
   end Shutdown;

end PSX.GUI.Audio;
