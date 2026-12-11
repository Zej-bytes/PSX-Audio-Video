package PSX.Concurrency.Batch_Pool is

   --  Caller-owned job context dispatched across worker tasks without globals.
   --  Implementations must be thread-safe for concurrent Execute calls on disjoint Job_Index values.
   type Batch_Job_Context is limited interface;

   procedure Execute
     (Ctx       : in out Batch_Job_Context;
      Job_Index : Natural;
      Worker_ID : Positive;
      Status    : out Status_Code) is abstract;

   --  Execute Job_Count jobs (0 .. Job_Count - 1) across Worker_Count tasks.
   --  Each worker claims jobs dynamically via protected Dispatcher until done or cancelled.
   procedure Run_Parallel_Batch
     (Job_Count    : Natural;
      Worker_Count : Positive;
      Ctx          : in out Batch_Job_Context'Class;
      Cancel       : Cancel_Token_Access := null;
      Progress     : Progress_Monitor_Access := null;
      Succeeded    : out Natural;
      Failed       : out Natural;
      Status       : out Status_Code);

end PSX.Concurrency.Batch_Pool;
