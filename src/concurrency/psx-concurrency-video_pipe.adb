with Ada.Unchecked_Deallocation;
with PSX.IO.Diag;
with PSX.Concurrency.Ring_Buffer;
with PSX.Concurrency.Reorder;

package body PSX.Concurrency.Video_Pipe is

   use type PSX.IO.Files.Byte_Array_Access;

   procedure Dealloc_Samples is new Ada.Unchecked_Deallocation (I16_Array, Sample_Array_Access);

   procedure Free_Samples (Ptr : in out Sample_Array_Access) is
   begin
      if Ptr /= null then
         Dealloc_Samples (Ptr);
      end if;
   end Free_Samples;

   procedure Free_Job_Buffers (Job : in out Raw_Frame_Job) is
   begin
      PSX.IO.Files.Free_Bytes (Job.Payload);
      Free_Samples (Job.Audio);
      Job.Payload_Len := 0;
      Job.Audio_Count := 0;
   end Free_Job_Buffers;

   procedure Free_Frame_Buffers (Frame : in out Decoded_Frame) is
   begin
      PSX.IO.Files.Free_Bytes (Frame.RGB);
      Free_Samples (Frame.Audio);
      Frame.Audio_Count := 0;
   end Free_Frame_Buffers;

   Null_Raw_Frame_Job : constant Raw_Frame_Job :=
     (Header => (others => <>), others => <>);
   Null_Decoded_Frame : constant Decoded_Frame := (others => <>);

   package Job_Queue_Pkg is new PSX.Concurrency.Ring_Buffer
     (Element_Type => Raw_Frame_Job,
      Null_Element => Null_Raw_Frame_Job,
      Capacity     => 32);

   package Out_Reorder_Pkg is new PSX.Concurrency.Reorder
     (Element_Type => Decoded_Frame,
      Null_Element => Null_Decoded_Frame,
      Window_Size  => 64);

   procedure Run_Parallel_Decode
     (Ctx          : in out Frame_Pipeline_Context'Class;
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
            Job         : Raw_Frame_Job;
            Got         : Boolean;
            Put_Ok      : Boolean;
            Res         : Decoded_Frame;
            --  Persistent worker-local scratch buffers reused across frames to eliminate
            --  multi-MB per-frame heap alloc/free contention on the hot decode path.
            Scratch_Nat : PSX.IO.Files.Byte_Array_Access := null;
            Scratch_A   : PSX.IO.Files.Byte_Array_Access := null;
            Scratch_B   : PSX.IO.Files.Byte_Array_Access := null;

            procedure Ensure_Scratch
              (Buf      : in out PSX.IO.Files.Byte_Array_Access;
               Need_Len : Positive)
            is
            begin
               if Buf = null or else Buf'Length < Need_Len then
                  PSX.IO.Files.Free_Bytes (Buf);
                  Buf := new Byte_Array (0 .. Need_Len - 1);
               end if;
            end Ensure_Scratch;
         begin
            loop
               In_Q.Pop (Job, Got);
               exit when not Got;

               Res := (Seq              => Job.Seq,
                       Width            => Job.Width,
                       Height           => Job.Height,
                       RGB              => null,
                       Audio            => null,
                       Audio_Count      => 0,
                       Audio_Only       => Job.Audio_Only,
                       Temporal_Denoise => Job.Enhance.Temporal_Denoise,
                       Status           => Ok);

               if Is_Cancelled then
                  Free_Job_Buffers (Job);
                  Res.Status := Cancelled;
                  Reord.Put (Job.Seq, Res, Put_Ok);
                  if Put_Ok then
                     Res.RGB   := null;
                     Res.Audio := null;
                  else
                     Free_Frame_Buffers (Res);
                  end if;
               elsif Job.Audio_Only then
                  PSX.IO.Files.Free_Bytes (Job.Payload);
                  Res.Audio       := Job.Audio;
                  Res.Audio_Count := Job.Audio_Count;
                  Job.Audio       := null;
                  Job.Audio_Count := 0;
                  Reord.Put (Job.Seq, Res, Put_Ok);
                  if Put_Ok then
                     Res.RGB   := null;
                     Res.Audio := null;
                  else
                     Free_Frame_Buffers (Res);
                     exit;
                  end if;
               elsif Job.Payload = null
                 or else Job.Payload_Len = 0
                 or else Job.Payload'First /= 0
                 or else Job.Payload_Len > Job.Payload'Length
               then
                  Free_Job_Buffers (Job);
                  Res.Status := Truncated_Input;
                  Reord.Put (Job.Seq, Res, Put_Ok);
                  if Put_Ok then
                     Res.RGB   := null;
                     Res.Audio := null;
                  else
                     Free_Frame_Buffers (Res);
                     exit;
                  end if;
               else
                  Res.Audio       := Job.Audio;
                  Res.Audio_Count := Job.Audio_Count;
                  Job.Audio       := null;
                  Job.Audio_Count := 0;
                  declare
                     Nat_Len    : constant Positive := Job.Width * Job.Height * 3;
                     Do_Enhance : constant Boolean  := PSX.Video.Enhance.Is_Spatial_Enabled (Job.Enhance);
                  begin
                     if Do_Enhance then
                        Ensure_Scratch (Scratch_Nat, Nat_Len);
                        PSX.Video.BS.Decode_Bitstream_RGB24
                          (Bitstream_Data => Job.Payload.all,
                           Start_Offset   => 0,
                           Byte_Len       => Job.Payload_Len,
                           Header         => Job.Header,
                           Width          => Job.Width,
                           Height         => Job.Height,
                           Q_Matrix       => Job.Q_Matrix,
                           Chroma_Mode    => Job.Chroma_Mode,
                           RGB_Out        => Scratch_Nat (0 .. Nat_Len - 1),
                           Status         => Res.Status);
                        PSX.IO.Files.Free_Bytes (Job.Payload);

                        if Res.Status = Ok then
                           declare
                              Out_W   : constant PSX.Image.Image_Dim :=
                                PSX.Video.Enhance.Output_Width (Job.Width, Job.Height, Job.Enhance);
                              Out_H   : constant PSX.Image.Image_Dim :=
                                PSX.Video.Enhance.Output_Height (Job.Width, Job.Height, Job.Enhance);
                              Out_Len : constant Positive := Out_W * Out_H * 3;
                              Scr_Len : constant Positive :=
                                PSX.Video.Enhance.Scratch_Bytes (Job.Width, Job.Height, Job.Enhance);
                           begin
                              Ensure_Scratch (Scratch_A, Out_Len);
                              Ensure_Scratch (Scratch_B, Scr_Len);
                              Res.Width  := Out_W;
                              Res.Height := Out_H;
                              Res.RGB    := new Byte_Array (0 .. Out_Len - 1);
                              PSX.Video.Enhance.Enhance_RGB24
                                (Src_W      => Job.Width,
                                 Src_H      => Job.Height,
                                 Opts       => Job.Enhance,
                                 Src_RGB    => Scratch_Nat (0 .. Nat_Len - 1),
                                 Work_A     => Scratch_A (0 .. Out_Len - 1),
                                 Work_B     => Scratch_B (0 .. Scr_Len - 1),
                                 Dst_RGB    => Res.RGB.all,
                                 Q_Scale    => PSX.Video.Enhance.Quant_Hint (Job.Header.Q_Scale),
                                 Frame_Seed => U32 (Job.Seq));
                           end;
                        end if;
                     else
                        Res.Width  := Job.Width;
                        Res.Height := Job.Height;
                        Res.RGB    := new Byte_Array (0 .. Nat_Len - 1);
                        PSX.Video.BS.Decode_Bitstream_RGB24
                          (Bitstream_Data => Job.Payload.all,
                           Start_Offset   => 0,
                           Byte_Len       => Job.Payload_Len,
                           Header         => Job.Header,
                           Width          => Job.Width,
                           Height         => Job.Height,
                           Q_Matrix       => Job.Q_Matrix,
                           Chroma_Mode    => Job.Chroma_Mode,
                           RGB_Out        => Res.RGB.all,
                           Status         => Res.Status);
                        PSX.IO.Files.Free_Bytes (Job.Payload);
                     end if;
                  exception
                     when others =>
                        Free_Job_Buffers (Job);
                        Free_Frame_Buffers (Res);
                        raise;
                  end;

                  Reord.Put (Job.Seq, Res, Put_Ok);
                  if Put_Ok then
                     Res.RGB   := null;
                     Res.Audio := null;
                  else
                     Free_Frame_Buffers (Res);
                     exit;
                  end if;
               end if;
            end loop;

            PSX.IO.Files.Free_Bytes (Scratch_Nat);
            PSX.IO.Files.Free_Bytes (Scratch_A);
            PSX.IO.Files.Free_Bytes (Scratch_B);
         exception
            when E : others =>
               PSX.IO.Files.Free_Bytes (Scratch_Nat);
               PSX.IO.Files.Free_Bytes (Scratch_A);
               PSX.IO.Files.Free_Bytes (Scratch_B);
               Free_Job_Buffers (Job);
               Free_Frame_Buffers (Res);
               Shared_State.Record_Error
                 (PSX.IO.Diag.Classify_Boundary_Exception (E, "Video_Pipe.Decode_Worker"));
               In_Q.Abort_All;
               Reord.Abort_All;
         end Decode_Worker;

         task Writer_Task;
         task body Writer_Task is
            Seq         : Natural;
            Frame       : Decoded_Frame;
            Got         : Boolean;
            C_St        : Status_Code;
            --  1-frame lookahead temporal window for optional 3-frame MCTF flicker reduction
            Has_Prev    : Boolean := False;
            Prev_W      : PSX.Image.Image_Dim := 320;
            Prev_H      : PSX.Image.Image_Dim := 240;
            Prev_RGB    : PSX.IO.Files.Byte_Array_Access := null;
            Has_Pending : Boolean := False;
            Pending     : Decoded_Frame;

            procedure Emit_And_Free (F : in out Decoded_Frame; Keep_Running : out Boolean) is
            begin
               Keep_Running := True;
               Consume_Frame (Ctx, F, C_St);
               Free_Frame_Buffers (F);
               if C_St /= Ok then
                  Shared_State.Record_Error (C_St);
                  In_Q.Abort_All;
                  Reord.Abort_All;
                  Keep_Running := False;
                  return;
               end if;
               if not F.Audio_Only then
                  Shared_State.Inc_Done;
                  if Progress /= null then
                     Progress.Advance (1);
                  end if;
               end if;
            end Emit_And_Free;

            procedure Flush_Pending_With_Next
              (Next_RGB     : PSX.IO.Files.Byte_Array_Access;
               Next_W       : PSX.Image.Image_Dim;
               Next_H       : PSX.Image.Image_Dim;
               Keep_Running : out Boolean)
            is
               Len     : constant Positive := Pending.Width * Pending.Height * 3;
               Out_RGB : PSX.IO.Files.Byte_Array_Access := null;
               Use_P   : constant Boolean :=
                 Has_Prev and then Prev_RGB /= null
                 and then Prev_W = Pending.Width and then Prev_H = Pending.Height;
               Use_N   : constant Boolean :=
                 Next_RGB /= null
                 and then Next_W = Pending.Width and then Next_H = Pending.Height;
            begin
               Keep_Running := True;
               if not Has_Pending then
                  return;
               end if;

               if Pending.RGB /= null and then (Use_P or else Use_N) then
                  Out_RGB := new Byte_Array (0 .. Len - 1);
                  PSX.Video.Enhance.Temporal_Filter_3_RGB24
                    (Width    => Pending.Width,
                     Height   => Pending.Height,
                     Prev_RGB => (if Use_P then Prev_RGB.all else Pending.RGB.all),
                     Curr_RGB => Pending.RGB.all,
                     Next_RGB => (if Use_N then Next_RGB.all else Pending.RGB.all),
                     Dst_RGB  => Out_RGB.all);
                  PSX.IO.Files.Free_Bytes (Prev_RGB);
                  Prev_RGB    := Pending.RGB;
                  Prev_W      := Pending.Width;
                  Prev_H      := Pending.Height;
                  Has_Prev    := True;
                  Pending.RGB := Out_RGB;
                  Out_RGB     := null;
               elsif Pending.RGB /= null then
                  PSX.IO.Files.Free_Bytes (Prev_RGB);
                  Prev_RGB := new Byte_Array (0 .. Len - 1);
                  Prev_RGB.all := Pending.RGB.all;
                  Prev_W   := Pending.Width;
                  Prev_H   := Pending.Height;
                  Has_Prev := True;
               end if;

               Has_Pending := False;
               Emit_And_Free (Pending, Keep_Running);
            exception
               when others =>
                  PSX.IO.Files.Free_Bytes (Out_RGB);
                  raise;
            end Flush_Pending_With_Next;

            Run_Ok : Boolean := True;
         begin
            loop
               Reord.Take_Next (Seq, Frame, Got);
               exit when not Got;

               if Is_Cancelled then
                  Free_Frame_Buffers (Frame);
                  Shared_State.Record_Error (Cancelled);
                  In_Q.Abort_All;
                  Reord.Abort_All;
                  exit;
               end if;

               if Frame.Status /= Ok then
                  Shared_State.Record_Error (Frame.Status);
                  Free_Frame_Buffers (Frame);
               elsif Frame.Temporal_Denoise
                 and then not Frame.Audio_Only
                 and then Frame.RGB /= null
               then
                  if Has_Pending then
                     Flush_Pending_With_Next (Frame.RGB, Frame.Width, Frame.Height, Run_Ok);
                     if not Run_Ok then
                        Free_Frame_Buffers (Frame);
                        exit;
                     end if;
                  end if;
                  Pending     := Frame;
                  Has_Pending := True;
                  Frame.RGB   := null;
                  Frame.Audio := null;
               elsif Has_Pending then
                  Flush_Pending_With_Next (null, Pending.Width, Pending.Height, Run_Ok);
                  if not Run_Ok then
                     Free_Frame_Buffers (Frame);
                     exit;
                  end if;
                  Emit_And_Free (Frame, Run_Ok);
                  exit when not Run_Ok;
               else
                  Emit_And_Free (Frame, Run_Ok);
                  exit when not Run_Ok;
               end if;
            end loop;

            if Run_Ok and then Has_Pending and then not Is_Cancelled then
               Flush_Pending_With_Next (null, Pending.Width, Pending.Height, Run_Ok);
            end if;
            if Has_Pending then
               Free_Frame_Buffers (Pending);
               Has_Pending := False;
            end if;
            PSX.IO.Files.Free_Bytes (Prev_RGB);
         exception
            when E : others =>
               Free_Frame_Buffers (Frame);
               if Has_Pending then
                  Free_Frame_Buffers (Pending);
               end if;
               PSX.IO.Files.Free_Bytes (Prev_RGB);
               Shared_State.Record_Error
                 (PSX.IO.Diag.Classify_Boundary_Exception (E, "Video_Pipe.Writer_Task"));
               In_Q.Abort_All;
               Reord.Abort_All;
         end Writer_Task;

         Workers  : array (1 .. Workers_Num) of Decode_Worker;
         pragma Unreferenced (Workers);
         Seq_Num  : Natural := 0;
         Job      : Raw_Frame_Job;
         Has_More : Boolean;
         Prod_St  : Status_Code;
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
            Produce_Frame (Ctx, Job, Has_More, Prod_St);
            if Prod_St /= Ok then
               Free_Job_Buffers (Job);
               Shared_State.Record_Error (Prod_St);
               In_Q.Abort_All;
               Reord.Abort_All;
               exit;
            end if;
            if not Has_More then
               Free_Job_Buffers (Job);
               exit;
            end if;

            Reord.Acquire_Credit (Acc);
            if not Acc then
               Free_Job_Buffers (Job);
               exit;
            end if;

            Job.Seq := Seq_Num;
            Seq_Num := Seq_Num + 1;

            In_Q.Push (Job, Acc);
            if Acc then
               Job.Payload := null;
               Job.Audio   := null;
            else
               Free_Job_Buffers (Job);
               exit;
            end if;
         end loop;

         In_Q.Close;
         Reord.Close;
      exception
         when E : others =>
            Free_Job_Buffers (Job);
            Shared_State.Record_Error
              (PSX.IO.Diag.Classify_Boundary_Exception (E, "Video_Pipe.Producer"));
            In_Q.Abort_All;
            Reord.Abort_All;
      end;

      --  All Workers and Writer_Task have joined; drain any unconsumed buffers.
      declare
         Drain_Job : Raw_Frame_Job;
         Drain_Frm : Decoded_Frame;
         Got_Left  : Boolean;
      begin
         loop
            In_Q.Drain_Unconsumed (Drain_Job, Got_Left);
            exit when not Got_Left;
            Free_Job_Buffers (Drain_Job);
         end loop;
         loop
            Reord.Drain_Unconsumed (Drain_Frm, Got_Left);
            exit when not Got_Left;
            Free_Frame_Buffers (Drain_Frm);
         end loop;
      end;

      Frames_Done := Shared_State.Total_Done;
      Status      := Shared_State.Final_Status;
   end Run_Parallel_Decode;

end PSX.Concurrency.Video_Pipe;
