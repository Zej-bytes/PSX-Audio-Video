with System.Storage_Elements;
with PSX.Output.WAV;
with Win32_Bindings; use Win32_Bindings;

package body PSX.GUI.Audio is

   use type PSX.IO.Files.Byte_Array_Access;
   use type System.Address;

   function Serialize_PCM16_Buffer
     (Samples      : I16_Array;
      Count        : Natural;
      Should_Abort : Abort_Check_Fn := null) return PSX.IO.Files.Byte_Array_Access
   is
      Raw       : PSX.IO.Files.Byte_Array_Access := null;
      Chunk_Max : constant := 4096;
      Chunk     : I16_Array (0 .. Chunk_Max - 1);
      Out_Blk   : Byte_Array (0 .. Chunk_Max * 2 - 1);
      Done_Smp  : Natural := 0;
      Used      : Natural := 0;
      St        : Status_Code := Ok;
   begin
      if Count = 0 or else Count > Samples'Length then
         return null;
      end if;
      if Should_Abort /= null and then Should_Abort.all then
         return null;
      end if;
      Raw := new Byte_Array (0 .. Count * 2 - 1);
      while Done_Smp < Count loop
         if Should_Abort /= null and then Should_Abort.all then
            PSX.IO.Files.Free_Bytes (Raw);
            return null;
         end if;
         declare
            Take : constant Natural := Natural'Min (Chunk_Max, Count - Done_Smp);
         begin
            for I in 0 .. Take - 1 loop
               Chunk (I) := Samples (Samples'First + Done_Smp + I);
            end loop;
            PSX.Output.WAV.Serialize_PCM16 (Chunk, Take, Out_Blk, Used, St);
            if St /= Ok or else Used /= Take * 2 then
               PSX.IO.Files.Free_Bytes (Raw);
               return null;
            end if;
            for I in 0 .. Used - 1 loop
               Raw (Done_Smp * 2 + I) := Out_Blk (I);
            end loop;
            Done_Smp := Done_Smp + Take;
         end;
      end loop;
      return Raw;
   exception
      when others =>
         PSX.IO.Files.Free_Bytes (Raw);
         return null;
   end Serialize_PCM16_Buffer;

   --  Non-blocking scalar/pointer handoff; Audio_Player_Task is the sole owner/freer
   --  of Active_Buf once adopted, so zero-copy seek/play never races with waveOut.
   protected Audio_Controller is
      procedure Request_Load
        (Rate       : PSX.Audio.Sample_Rate_Hz;
         Ch         : PSX.Audio.Channel_Count;
         PCM_Data   : in out PSX.IO.Files.Byte_Array_Access;
         Auto_Play  : Boolean;
         Start_Frm  : Natural;
         Old_Data   : out PSX.IO.Files.Byte_Array_Access);
      procedure Request_Play_Loaded (Start_Frm : Natural);
      procedure Request_Clear (Old_Data : out PSX.IO.Files.Byte_Array_Access);
      procedure Request_Stop;
      procedure Request_Shutdown (Old_Data : out PSX.IO.Files.Byte_Array_Access);
      procedure Update_Position
        (Playing    : Boolean;
         Cur_Frame  : Natural;
         Total_Frms : Natural;
         Rate       : PSX.Audio.Sample_Rate_Hz);
      procedure Get_State
        (Playing    : out Boolean;
         Cur_Frame  : out Natural;
         Total_Frms : out Natural;
         Rate       : out PSX.Audio.Sample_Rate_Hz);
      procedure Mark_Task_Stopped;
      entry Wait_Stopped;
      function Stop_Requested return Boolean;
      entry Wait_Next_Action
        (Has_New_Buf : out Boolean;
         Clear_Buf   : out Boolean;
         New_Rate    : out PSX.Audio.Sample_Rate_Hz;
         New_Ch      : out PSX.Audio.Channel_Count;
         New_Data    : out PSX.IO.Files.Byte_Array_Access;
         Start_Play  : out Boolean;
         Start_Frm   : out Natural;
         Quit        : out Boolean);
   private
      Pending_Load  : Boolean := False;
      Pending_Clear : Boolean := False;
      Pending_Play  : Boolean := False;
      Stop_Flag     : Boolean := False;
      Quit_Flag     : Boolean := False;
      Task_Done     : Boolean := False;

      Active_Play   : Boolean := False;
      Active_Frame  : Natural := 0;
      Active_Total  : Natural := 0;
      Active_Rate   : PSX.Audio.Sample_Rate_Hz := 37800;

      Job_Rate      : PSX.Audio.Sample_Rate_Hz := 37800;
      Job_Ch        : PSX.Audio.Channel_Count  := 2;
      Job_Start     : Natural := 0;
      Job_Data      : PSX.IO.Files.Byte_Array_Access := null;
   end Audio_Controller;

   protected body Audio_Controller is
      procedure Request_Load
        (Rate       : PSX.Audio.Sample_Rate_Hz;
         Ch         : PSX.Audio.Channel_Count;
         PCM_Data   : in out PSX.IO.Files.Byte_Array_Access;
         Auto_Play  : Boolean;
         Start_Frm  : Natural;
         Old_Data   : out PSX.IO.Files.Byte_Array_Access)
      is
         Frame_B : constant Positive := Positive (Ch) * 2;
         Tot_F   : constant Natural  :=
           (if PCM_Data /= null then PCM_Data'Length / Frame_B else 0);
      begin
         Old_Data      := Job_Data;
         Job_Rate      := Rate;
         Job_Ch        := Ch;
         Job_Data      := PCM_Data;
         PCM_Data      := null;
         Job_Start     := Natural'Min (Start_Frm, Tot_F);
         Pending_Load  := True;
         Pending_Clear := False;
         Pending_Play  := Auto_Play;
         Stop_Flag     := True;
         Active_Play   := Auto_Play and then Tot_F > 0;
         Active_Frame  := Job_Start;
         Active_Total  := Tot_F;
         Active_Rate   := Rate;
      end Request_Load;

      procedure Request_Play_Loaded (Start_Frm : Natural) is
      begin
         if Quit_Flag or else Pending_Clear then
            return;
         end if;
         Job_Start    := Natural'Min (Start_Frm, Active_Total);
         Pending_Play := True;
         Stop_Flag    := True;
         if Active_Total > 0 then
            Active_Play  := True;
            Active_Frame := Job_Start;
         end if;
      end Request_Play_Loaded;

      procedure Request_Clear (Old_Data : out PSX.IO.Files.Byte_Array_Access) is
      begin
         Old_Data      := Job_Data;
         Job_Data      := null;
         Pending_Load  := False;
         Pending_Clear := True;
         Pending_Play  := False;
         Stop_Flag     := True;
         Active_Play   := False;
         Active_Frame  := 0;
         Active_Total  := 0;
      end Request_Clear;

      procedure Request_Stop is
      begin
         Pending_Play := False;
         Stop_Flag    := True;
         Active_Play  := False;
      end Request_Stop;

      procedure Request_Shutdown (Old_Data : out PSX.IO.Files.Byte_Array_Access) is
      begin
         Old_Data      := Job_Data;
         Job_Data      := null;
         Pending_Load  := False;
         Pending_Clear := True;
         Pending_Play  := False;
         Stop_Flag     := True;
         Quit_Flag     := True;
         Active_Play   := False;
      end Request_Shutdown;

      procedure Update_Position
        (Playing    : Boolean;
         Cur_Frame  : Natural;
         Total_Frms : Natural;
         Rate       : PSX.Audio.Sample_Rate_Hz)
      is
      begin
         Active_Play  := Playing;
         Active_Frame := Cur_Frame;
         Active_Total := Total_Frms;
         Active_Rate  := Rate;
      end Update_Position;

      procedure Get_State
        (Playing    : out Boolean;
         Cur_Frame  : out Natural;
         Total_Frms : out Natural;
         Rate       : out PSX.Audio.Sample_Rate_Hz)
      is
      begin
         Playing    := Active_Play;
         Cur_Frame  := Active_Frame;
         Total_Frms := Active_Total;
         Rate       := Active_Rate;
      end Get_State;

      procedure Mark_Task_Stopped is
      begin
         Task_Done   := True;
         Active_Play := False;
      end Mark_Task_Stopped;

      entry Wait_Stopped when Task_Done is
      begin
         null;
      end Wait_Stopped;

      function Stop_Requested return Boolean is (Stop_Flag or else Quit_Flag);

      entry Wait_Next_Action
        (Has_New_Buf : out Boolean;
         Clear_Buf   : out Boolean;
         New_Rate    : out PSX.Audio.Sample_Rate_Hz;
         New_Ch      : out PSX.Audio.Channel_Count;
         New_Data    : out PSX.IO.Files.Byte_Array_Access;
         Start_Play  : out Boolean;
         Start_Frm   : out Natural;
         Quit        : out Boolean)
        when Pending_Load or else Pending_Clear or else Pending_Play or else Quit_Flag
      is
      begin
         if Quit_Flag then
            Has_New_Buf := False;
            Clear_Buf   := True;
            New_Rate    := 37800;
            New_Ch      := 2;
            New_Data    := null;
            Start_Play  := False;
            Start_Frm   := 0;
            Quit        := True;
            return;
         end if;

         Has_New_Buf   := Pending_Load;
         Clear_Buf     := Pending_Clear;
         New_Rate      := Job_Rate;
         New_Ch        := Job_Ch;
         New_Data      := Job_Data;
         Start_Play    := Pending_Play;
         Start_Frm     := Job_Start;
         Quit          := False;

         Job_Data      := null;
         Pending_Load  := False;
         Pending_Clear := False;
         Pending_Play  := False;
         Stop_Flag     := False;
      end Wait_Next_Action;
   end Audio_Controller;

   task Audio_Player_Task;
   task body Audio_Player_Task is
      Active_Rate : PSX.Audio.Sample_Rate_Hz := 37800;
      Active_Ch   : PSX.Audio.Channel_Count  := 2;
      Active_Buf  : PSX.IO.Files.Byte_Array_Access := null;

      Has_New     : Boolean;
      Do_Clear    : Boolean;
      New_Rate    : PSX.Audio.Sample_Rate_Hz;
      New_Ch      : PSX.Audio.Channel_Count;
      New_Buf     : PSX.IO.Files.Byte_Array_Access := null;
      Do_Play     : Boolean;
      Start_Frm   : Natural;
      Quit        : Boolean;
   begin
      loop
         Audio_Controller.Wait_Next_Action
           (Has_New, Do_Clear, New_Rate, New_Ch, New_Buf, Do_Play, Start_Frm, Quit);
         exit when Quit;

         if Do_Clear then
            PSX.IO.Files.Free_Bytes (Active_Buf);
         end if;
         if Has_New then
            PSX.IO.Files.Free_Bytes (Active_Buf);
            Active_Buf  := New_Buf;
            Active_Rate := New_Rate;
            Active_Ch   := New_Ch;
            New_Buf     := null;
         end if;

         if Do_Play and then Active_Buf /= null and then Active_Buf'Length > 0 then
            declare
               Num_Slots   : constant := 3;
               Frame_Bytes : constant Positive := Positive (Active_Ch) * 2;
               Total_Frms  : constant Natural  := Active_Buf'Length / Frame_Bytes;
               Clamped_F   : constant Natural  := Natural'Min (Start_Frm, Total_Frms);
               Start_Byte  : constant Natural  := Clamped_F * Frame_Bytes;
               Raw_Chunk   : constant Natural  := ((Natural (Active_Rate) * 32) / 1000) * Frame_Bytes;
               Chunk_Bytes : constant Positive := Positive'Max (Frame_Bytes * 64, Raw_Chunk);
               H_Wave      : aliased HWAVEOUT := Null_Handle;
               Evt         : HANDLE := Null_Handle;
               Opened      : Boolean := False;
               Fmt         : aliased WAVEFORMATEX :=
                 (wFormatTag      => WAVE_FORMAT_PCM,
                  nChannels       => WORD (Active_Ch),
                  nSamplesPerSec  => DWORD (Active_Rate),
                  nAvgBytesPerSec => DWORD (Active_Rate) * DWORD (Active_Ch) * 2,
                  nBlockAlign     => WORD (Active_Ch) * 2,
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
               Slot_Bytes  : array (0 .. Num_Slots - 1) of Natural := (others => 0);
               Prepared    : array (0 .. Num_Slots - 1) of Boolean := (others => False);
               In_Flight   : array (0 .. Num_Slots - 1) of Boolean := (others => False);
               Offset      : Natural := Start_Byte;
               Played_B    : Natural := 0;
               Any_Active  : Boolean;
               Res         : MMRESULT;
               Wait_Res    : DWORD;
               Close_Res   : BOOL;
               pragma Unreferenced (Wait_Res, Close_Res);
               Hdr_Sz      : constant UINT := WAVEHDR'Size / 8;
               Cb_Val      : Interfaces.Unsigned_64 := 0;
               Open_Flags  : DWORD := 0;
            begin
               if Start_Byte < Active_Buf'Length then
                  Evt := CreateEventW
                    (System.Null_Address, 0, 0, System.Null_Address);
                  if Evt /= Null_Handle then
                     Cb_Val     := Interfaces.Unsigned_64 (System.Storage_Elements.To_Integer (Evt));
                     Open_Flags := CALLBACK_EVENT;
                  end if;

                  Res := waveOutOpen (H_Wave'Access, WAVE_MAPPER, Fmt'Access, Cb_Val, 0, Open_Flags);
                  if Res = 0 then
                     Opened := True;
                     Audio_Controller.Update_Position (True, Clamped_F, Total_Frms, Active_Rate);
                     loop
                        if Audio_Controller.Stop_Requested then
                           Res := waveOutReset (H_Wave);
                           exit;
                        end if;

                        for S in Hdrs'Range loop
                           if In_Flight (S) and then (Hdrs (S).dwFlags and WHDR_DONE) /= 0 then
                              Res := waveOutUnprepareHeader (H_Wave, Hdrs (S)'Access, Hdr_Sz);
                              Played_B       := Played_B + Slot_Bytes (S);
                              Slot_Bytes (S) := 0;
                              Prepared (S)   := False;
                              In_Flight (S)  := False;
                              declare
                                 Cur_F : constant Natural :=
                                   Natural'Min (Total_Frms, Clamped_F + Played_B / Frame_Bytes);
                              begin
                                 Audio_Controller.Update_Position (True, Cur_F, Total_Frms, Active_Rate);
                              end;
                           end if;

                           if not In_Flight (S) and then Offset < Active_Buf'Length then
                              declare
                                 Take : constant Natural :=
                                   Natural'Min (Chunk_Bytes, Active_Buf'Length - Offset);
                              begin
                                 Hdrs (S) :=
                                   (lpData          => Active_Buf (Active_Buf'First + Offset)'Address,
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
                                       Slot_Bytes (S) := Take;
                                       In_Flight (S)  := True;
                                    else
                                       Res := waveOutUnprepareHeader (H_Wave, Hdrs (S)'Access, Hdr_Sz);
                                       Prepared (S) := False;
                                       Offset := Active_Buf'Length;
                                    end if;
                                 else
                                    Offset := Active_Buf'Length;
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
                        exit when not Any_Active and then Offset >= Active_Buf'Length;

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
               end if;
               if not Audio_Controller.Stop_Requested then
                  Audio_Controller.Update_Position (False, Total_Frms, Total_Frms, Active_Rate);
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
                  Audio_Controller.Update_Position (False, 0, Total_Frms, Active_Rate);
            end;
         end if;
      end loop;
      PSX.IO.Files.Free_Bytes (Active_Buf);
      PSX.IO.Files.Free_Bytes (New_Buf);
      Audio_Controller.Mark_Task_Stopped;
   exception
      when others =>
         PSX.IO.Files.Free_Bytes (Active_Buf);
         PSX.IO.Files.Free_Bytes (New_Buf);
         Audio_Controller.Mark_Task_Stopped;
   end Audio_Player_Task;

   procedure Load_PCM_Bytes
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Raw_Bytes   : in out PSX.IO.Files.Byte_Array_Access)
   is
      Old : PSX.IO.Files.Byte_Array_Access := null;
   begin
      Audio_Controller.Request_Load (Sample_Rate, Channels, Raw_Bytes, False, 0, Old);
      PSX.IO.Files.Free_Bytes (Old);
   end Load_PCM_Bytes;

   procedure Play_Loaded (Start_Frame : Natural := 0) is
   begin
      Audio_Controller.Request_Play_Loaded (Start_Frame);
   end Play_Loaded;

   procedure Clear_Loaded is
      Old : PSX.IO.Files.Byte_Array_Access := null;
   begin
      Audio_Controller.Request_Clear (Old);
      PSX.IO.Files.Free_Bytes (Old);
   end Clear_Loaded;

   procedure Play_PCM_Async
     (Sample_Rate : PSX.Audio.Sample_Rate_Hz;
      Channels    : PSX.Audio.Channel_Count;
      Samples     : I16_Array;
      Count       : Natural;
      Start_Frame : Natural := 0)
   is
      Raw : PSX.IO.Files.Byte_Array_Access := Serialize_PCM16_Buffer (Samples, Count);
      Old : PSX.IO.Files.Byte_Array_Access := null;
   begin
      if Raw = null then
         return;
      end if;
      Audio_Controller.Request_Load (Sample_Rate, Channels, Raw, True, Start_Frame, Old);
      PSX.IO.Files.Free_Bytes (Old);
      PSX.IO.Files.Free_Bytes (Raw);
   exception
      when others =>
         PSX.IO.Files.Free_Bytes (Raw);
   end Play_PCM_Async;

   procedure Get_Playback_State
     (Is_Playing   : out Boolean;
      Cur_Frame    : out Natural;
      Total_Frames : out Natural;
      Sample_Rate  : out PSX.Audio.Sample_Rate_Hz)
   is
   begin
      Audio_Controller.Get_State (Is_Playing, Cur_Frame, Total_Frames, Sample_Rate);
   end Get_Playback_State;

   procedure Stop_Playback is
   begin
      Audio_Controller.Request_Stop;
   end Stop_Playback;

   procedure Shutdown is
      Old : PSX.IO.Files.Byte_Array_Access := null;
   begin
      Audio_Controller.Request_Shutdown (Old);
      PSX.IO.Files.Free_Bytes (Old);
      Audio_Controller.Wait_Stopped;
   end Shutdown;

end PSX.GUI.Audio;
