package PSX.Concurrency
  with SPARK_Mode => Off
is

   --  Returns recommended worker task count based on System.Multiprocessors.
   function Default_Worker_Count (Requested : Natural := 0) return Positive;

   --  Thread-safe cooperative cancellation token.
   protected type Cancel_Token is
      procedure Request_Cancel;
      procedure Reset;
      function Is_Cancelled return Boolean;
   private
      Cancelled_Flag : Boolean := False;
   end Cancel_Token;

   type Cancel_Token_Access is access all Cancel_Token;

   --  Thread-safe progress tracker for CLI / GUI progress bars.
   protected type Progress_Monitor is
      procedure Reset (Total_Units : U64);
      procedure Advance (Delta_Units : U64 := 1);
      procedure Set_Current (Value : U64);
      procedure Mark_Done;
      procedure Snapshot
        (Current : out U64;
         Total   : out U64;
         Done    : out Boolean);
   private
      Curr_Val  : U64     := 0;
      Total_Val : U64     := 0;
      Is_Done   : Boolean := False;
   end Progress_Monitor;

   type Progress_Monitor_Access is access all Progress_Monitor;

end PSX.Concurrency;