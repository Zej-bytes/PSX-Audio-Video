package PSX.Concurrency.Batch_Pool is

   --  Callback invoked concurrently by worker tasks for each Job_Index in 0 .. Job_Count - 1.
   type Batch_Job_Callback is access procedure
     (Job_Index : Natural;
      Worker_ID : Positive;
      Status    : out Status_Code);

   --  Execute Job_Count independent jobs concurrently across Worker_Count Ada tasks
   --  with lock-free work claiming, cooperative cancellation, and progress reporting.
   procedure Run_Parallel_Batch
     (Job_Count    : Natural;
      Worker_Count : Positive;
      Work         : Batch_Job_Callback;
      Cancel       : Cancel_Token_Access := null;
      Progress     : Progress_Monitor_Access := null;
      Succeeded    : out Natural;
      Failed       : out Natural;
      Status       : out Status_Code);

end PSX.Concurrency.Batch_Pool;