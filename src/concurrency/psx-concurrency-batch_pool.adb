package body PSX.Concurrency.Batch_Pool is

   procedure Run_Parallel_Batch
     (Job_Count    : Natural;
      Worker_Count : Positive;
      Work         : Batch_Job_Callback;
      Cancel       : Cancel_Token_Access := null;
      Progress     : Progress_Monitor_Access := null;
      Succeeded    : out Natural;
      Failed       : out Natural;
      Status       : out Status_Code)
   is
      Workers_Num : constant Positive :=
        Positive'Min (Worker_Count, Positive'Max (1, Job_Count));

      protected Dispatcher is
         procedure Claim (Idx : out Natural; Has_Work : out Boolean);
         procedure Report (St : Status_Code);
         procedure Totals (Ok_Cnt : out Natural; Fail_Cnt : out Natural; First_Err : out Status_Code);
      private
         Next_Idx  : Natural     := 0;
         Ok_Total  : Natural     := 0;
         Err_Total : Natural     := 0;
         Err_Code  : Status_Code := Ok;
      end Dispatcher;

      protected body Dispatcher is
         procedure Claim (Idx : out Natural; Has_Work : out Boolean) is
         begin
            if Next_Idx < Job_Count then
               Idx      := Next_Idx;
               Next_Idx := Next_Idx + 1;
               Has_Work := True;
            else
               Idx      := 0;
               Has_Work := False;
            end if;
         end Claim;

         procedure Report (St : Status_Code) is
         begin
            if St = Ok then
               Ok_Total := Ok_Total + 1;
            else
               Err_Total := Err_Total + 1;
               if Err_Code = Ok then
                  Err_Code := St;
               end if;
            end if;
         end Report;

         procedure Totals (Ok_Cnt : out Natural; Fail_Cnt : out Natural; First_Err : out Status_Code) is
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

      if Job_Count = 0 or else Work = null then
         return;
      end if;

      if Progress /= null then
         Progress.Reset (U64 (Job_Count));
      end if;

      declare
         task type Batch_Worker (ID : Positive);
         task body Batch_Worker is
            Idx : Natural;
            Has : Boolean;
            St  : Status_Code;
         begin
            loop
               if Is_Cancelled then
                  Dispatcher.Report (Cancelled);
                  exit;
               end if;

               Dispatcher.Claim (Idx, Has);
               exit when not Has;

               Work (Idx, ID, St);
               Dispatcher.Report (St);
               if Progress /= null then
                  Progress.Advance (1);
               end if;
            end loop;
         end Batch_Worker;

         type Worker_Ptr is access Batch_Worker;
         Workers : array (1 .. Workers_Num) of Worker_Ptr;
      begin
         for W in Workers'Range loop
            Workers (W) := new Batch_Worker (ID => W);
         end loop;
         --  All tasks in Workers wait to terminate before leaving this declarative scope
         --  Wait: tasks allocated via access type depend on the access type's scope (here)!
         --  So leaving this `declare` block automatically joins all Batch_Worker tasks!
      end;

      Dispatcher.Totals (Succeeded, Failed, Status);
      if Progress /= null then
         Progress.Mark_Done;
      end if;
   end Run_Parallel_Batch;

end PSX.Concurrency.Batch_Pool;