with PSX.IO.Diag;

package body PSX.Concurrency.Batch_Pool is

   procedure Run_Parallel_Batch
     (Job_Count    : Natural;
      Worker_Count : Positive;
      Ctx          : in out Batch_Job_Context'Class;
      Cancel       : Cancel_Token_Access := null;
      Progress     : Progress_Monitor_Access := null;
      Succeeded    : out Natural;
      Failed       : out Natural;
      Status       : out Status_Code)
   is
      Workers_Num : constant Positive :=
        Positive'Min (Worker_Count, Positive'Max (1, Job_Count));

      protected Dispatcher is
         procedure Claim_Worker_ID (ID : out Positive);
         procedure Claim_Chunk (First_Idx : out Natural; Chunk_Count : out Natural);
         procedure Report_Batch
           (Ok_Delta  : Natural;
            Err_Delta : Natural;
            First_Err : Status_Code);
         procedure Totals
           (Ok_Cnt    : out Natural;
            Fail_Cnt  : out Natural;
            First_Err : out Status_Code);
      private
         Worker_Seq : Natural     := 0;
         Next_Idx   : Natural     := 0;
         Ok_Total   : Natural     := 0;
         Err_Total  : Natural     := 0;
         Err_Code   : Status_Code := Ok;
      end Dispatcher;

      protected body Dispatcher is
         procedure Claim_Worker_ID (ID : out Positive) is
         begin
            Worker_Seq := Worker_Seq + 1;
            ID         := Worker_Seq;
         end Claim_Worker_ID;

         --  Guided self-scheduling: coarsen chunk claims to amortize protected lock traffic
         --  while tapering to size 1 near the end so no worker stalls in a tail wave.
         procedure Claim_Chunk (First_Idx : out Natural; Chunk_Count : out Natural) is
            Remaining : Natural;
            Take      : Positive;
         begin
            if Next_Idx < Job_Count then
               Remaining   := Job_Count - Next_Idx;
               Take        := Natural'Max (1, Natural'Min (16, Remaining / (Workers_Num * 2)));
               Take        := Positive'Min (Take, Remaining);
               First_Idx   := Next_Idx;
               Chunk_Count := Take;
               Next_Idx    := Next_Idx + Take;
            else
               First_Idx   := 0;
               Chunk_Count := 0;
            end if;
         end Claim_Chunk;

         procedure Report_Batch
           (Ok_Delta  : Natural;
            Err_Delta : Natural;
            First_Err : Status_Code)
         is
         begin
            Ok_Total  := Ok_Total + Ok_Delta;
            Err_Total := Err_Total + Err_Delta;
            if Err_Code = Ok and then First_Err /= Ok then
               Err_Code := First_Err;
            end if;
         end Report_Batch;

         procedure Totals
           (Ok_Cnt    : out Natural;
            Fail_Cnt  : out Natural;
            First_Err : out Status_Code)
         is
         begin
            Ok_Cnt    := Ok_Total;
            Fail_Cnt  := Err_Total;
            First_Err := Err_Code;
         end Totals;
      end Dispatcher;

      function Is_Cancelled return Boolean is
        (Cancel /= null and then Cancel.Is_Cancelled);

   begin
      Succeeded := 0;
      Failed    := 0;
      Status    := Ok;

      if Job_Count = 0 then
         return;
      end if;

      if Progress /= null then
         Progress.Reset (U64 (Job_Count));
      end if;

      declare
         task type Batch_Worker;
         task body Batch_Worker is
            My_ID     : Positive := 1;
            First_Idx : Natural;
            Cnt       : Natural;
            St        : Status_Code;
            Loc_Ok    : Natural;
            Loc_Err   : Natural;
            Loc_First : Status_Code;
         begin
            Dispatcher.Claim_Worker_ID (My_ID);
            loop
               Dispatcher.Claim_Chunk (First_Idx, Cnt);
               exit when Cnt = 0;

               Loc_Ok    := 0;
               Loc_Err   := 0;
               Loc_First := Ok;

               for Off in 0 .. Cnt - 1 loop
                  if Is_Cancelled then
                     Loc_Err := Loc_Err + 1;
                     if Loc_First = Ok then
                        Loc_First := Cancelled;
                     end if;
                  else
                     begin
                        Execute (Ctx, First_Idx + Off, My_ID, St);
                     exception
                        when E : others =>
                           St := PSX.IO.Diag.Classify_Boundary_Exception (E, "Batch_Pool.Execute");
                     end;
                     if St = Ok then
                        Loc_Ok := Loc_Ok + 1;
                     else
                        Loc_Err := Loc_Err + 1;
                        if Loc_First = Ok then
                           Loc_First := St;
                        end if;
                     end if;
                  end if;
               end loop;

               Dispatcher.Report_Batch (Loc_Ok, Loc_Err, Loc_First);
               if Progress /= null then
                  Progress.Advance (U64 (Cnt));
               end if;
            end loop;
         exception
            when E : others =>
               Dispatcher.Report_Batch
                 (0, 1, PSX.IO.Diag.Classify_Boundary_Exception (E, "Batch_Pool.Worker"));
         end Batch_Worker;

         Workers : array (1 .. Workers_Num) of Batch_Worker;
         pragma Unreferenced (Workers);
      begin
         null;
      end;

      if Progress /= null then
         Progress.Mark_Done;
      end if;

      Dispatcher.Totals (Succeeded, Failed, Status);
      if Is_Cancelled and then Status = Ok then
         Status := Cancelled;
      end if;
   end Run_Parallel_Batch;

end PSX.Concurrency.Batch_Pool;
