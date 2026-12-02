with PSX.Concurrency.Ring_Buffer;
with PSX.Concurrency.Reorder;

package body PSX.Concurrency.Video_Pipe is

   use type PSX.IO.Files.Byte_Array_Access;

   package Job_Queue_Pkg is new PSX.Concurrency.Ring_Buffer
     (Element_Type => Raw_Frame_Job, Capacity => 32);

   package Out_Reorder_Pkg is new PSX.Concurrency.Reorder
     (Element_Type => Decoded_Frame, Window_Size => 64);

   procedure Run_Parallel_Decode
     (Produce      : Frame_Producer_Access;
      Consume      : Frame_Consumer_Access;
      Worker_Count : Positive := 4;
      Cancel       : Cancel_Token_Access := null;
      Progress     : Progress_Monitor_Access := null;
      Frames_Done  : out Natural;
      Status       : out Status_Code)
   is
      Workers_Num : constant Positive := Positive'Min (Worker_Count, 32);
      In_Q        : Job_Queue_Pkg.Bounded_Queue;
      Reord       : Out_Reorder_Pkg.Reorder_Buffer;

      protected Shared_State is
         procedure Record_Error (St : Status_Code);
         procedure Inc_Done;
         function Final_Status return Status_Code;
         function Total_Done return Natural;
      private
         Err_Status : Status_Code := Ok;
         Done_Cnt   : Natural     := 0;
      end Shared_State;

      protected body Shared_State is
         procedure Record_Error (St : Status_Code) is
         begin
            if Err_Status = Ok and then St /= Ok then
               Err_Status := St;
            end if;
         end Record_Error;

         procedure Inc_Done is
         begin
            Done_Cnt := Done_Cnt + 1;
         end Inc_Done;

         function Final_Status return Status_Code is (Err_Status);
         function Total_Done return Natural is (Done_Cnt);
      end Shared_State;

      function Is_Cancelled return Boolean is
        (Cancel /= null and then Cancel.Is_Cancelled);

   begin
      Frames_Done := 0;
      Status      := Ok;

      declare
         task type Decode_Worker;
         task body Decode_Worker is
            Job : Raw_Frame_Job;
            Got : Boolean;
            Res : Decoded_Frame;
         begin
            loop
               In_Q.Pop (Job, Got);
               exit when not Got;

               Res := (Seq    => Job.Seq,
                       Width  => Job.Width,
                       Height => Job.Height,
                       RGB    => null,
                       Status => Ok);

               if Is_Cancelled then
                  PSX.IO.Files.Free_Bytes (Job.Payload);
                  Res.Status := Cancelled;
                  Reord.Put (Job.Seq, Res);
               elsif Job.Payload = null or else Job.Payload_Len = 0 then
                  PSX.IO.Files.Free_Bytes (Job.Payload);
                  Res.Status := Truncated_Input;
                  Reord.Put (Job.Seq, Res);
               else
                  declare
                     Nat_RGB : PSX.IO.Files.Byte_Array_Access :=
                       new Byte_Array (0 .. Job.Width * Job.Height * 3 - 1);
                  begin
                     PSX.Video.BS.Decode_Bitstream_RGB24
                       (Bitstream_Data => Job.Payload.all,
                        Start_Offset   => 0,
                        Byte_Len       => Job.Payload_Len,
                        Header         => Job.Header,
                        Width          => Job.Width,
                        Height         => Job.Height,
                        Q_Matrix       => Job.Q_Matrix,
                        Chroma_Mode    => Job.Chroma_Mode,
                        RGB_Out        => Nat_RGB.all,
                        Status         => Res.Status);
                     PSX.IO.Files.Free_Bytes (Job.Payload);

                     if Res.Status = Ok and then PSX.Video.Enhance.Is_Enabled (Job.Enhance) then
                        declare
                           Out_W   : constant PSX.Image.Image_Dim :=
                             PSX.Video.Enhance.Output_Width (Job.Width, Job.Enhance.Scale);
                           Out_H   : constant PSX.Image.Image_Dim :=
                             PSX.Video.Enhance.Output_Height (Job.Height, Job.Enhance.Scale);
                           Out_Len : constant Natural := Out_W * Out_H * 3;
                           Work_A  : PSX.IO.Files.Byte_Array_Access :=
                             new Byte_Array (0 .. Out_Len - 1);
                           Work_B  : PSX.IO.Files.Byte_Array_Access :=
                             new Byte_Array (0 .. Out_Len - 1);
                        begin
                           Res.Width  := Out_W;
                           Res.Height := Out_H;
                           Res.RGB    := new Byte_Array (0 .. Out_Len - 1);
                           PSX.Video.Enhance.Enhance_RGB24
                             (Src_W   => Job.Width,
                              Src_H   => Job.Height,
                              Opts    => Job.Enhance,
                              Src_RGB => Nat_RGB.all,
                              Work_A  => Work_A.all,
                              Work_B  => Work_B.all,
                              Dst_RGB => Res.RGB.all);
                           PSX.IO.Files.Free_Bytes (Work_A);
                           PSX.IO.Files.Free_Bytes (Work_B);
                           PSX.IO.Files.Free_Bytes (Nat_RGB);
                        end;
                     else
                        Res.Width  := Job.Width;
                        Res.Height := Job.Height;
                        Res.RGB    := Nat_RGB;
                     end if;
                  end;
                  Reord.Put (Job.Seq, Res);
               end if;
            end loop;
         exception
            when others =>
               PSX.IO.Files.Free_Bytes (Job.Payload);
               Shared_State.Record_Error (IO_Error);
               In_Q.Abort_All;
               Reord.Abort_All;
         end Decode_Worker;

         task Writer_Task;
         task body Writer_Task is
            Seq   : Natural;
            Frame : Decoded_Frame;
            Got   : Boolean;
            C_St  : Status_Code;
         begin
            loop
               Reord.Take_Next (Seq, Frame, Got);
               exit when not Got;

               if Is_Cancelled then
                  PSX.IO.Files.Free_Bytes (Frame.RGB);
                  Shared_State.Record_Error (Cancelled);
                  In_Q.Abort_All;
                  Reord.Abort_All;
                  exit;
               end if;

               if Frame.Status /= Ok then
                  Shared_State.Record_Error (Frame.Status);
               elsif Consume /= null then
                  Consume (Frame, C_St);
                  if C_St /= Ok then
                     Shared_State.Record_Error (C_St);
                     In_Q.Abort_All;
                     Reord.Abort_All;
                  end if;
               end if;

               PSX.IO.Files.Free_Bytes (Frame.RGB);
               Shared_State.Inc_Done;
               if Progress /= null then
                  Progress.Advance (1);
               end if;
            end loop;
         exception
            when others =>
               PSX.IO.Files.Free_Bytes (Frame.RGB);
               Shared_State.Record_Error (IO_Error);
               In_Q.Abort_All;
               Reord.Abort_All;
         end Writer_Task;

         Workers  : array (1 .. Workers_Num) of Decode_Worker;
         pragma Unreferenced (Workers);
         Seq_Num  : Natural := 0;
         Job      : Raw_Frame_Job;
         Has_More : Boolean;
         Acc      : Boolean;
      begin
         loop
            if Is_Cancelled then
               Shared_State.Record_Error (Cancelled);
               In_Q.Abort_All;
               Reord.Abort_All;
               exit;
            end if;

            Job := (others => <>);
            Produce (Job, Has_More);
            if not Has_More then
               PSX.IO.Files.Free_Bytes (Job.Payload);
               exit;
            end if;

            Reord.Acquire_Credit (Acc);
            if not Acc then
               PSX.IO.Files.Free_Bytes (Job.Payload);
               exit;
            end if;

            Job.Seq := Seq_Num;
            Seq_Num := Seq_Num + 1;

            In_Q.Push (Job, Acc);
            if not Acc then
               PSX.IO.Files.Free_Bytes (Job.Payload);
               exit;
            end if;
         end loop;

         In_Q.Close;
         Reord.Close;
      end;

      --  All Workers and Writer_Task have joined cleanly here!
      Frames_Done := Shared_State.Total_Done;
      Status      := Shared_State.Final_Status;
   end Run_Parallel_Decode;

end PSX.Concurrency.Video_Pipe;
