with System.Multiprocessors;

package body PSX.Concurrency
  with SPARK_Mode => Off
is

   function Default_Worker_Count (Requested : Natural := 0) return Positive is
      CPUs      : constant Natural := Natural (System.Multiprocessors.Number_Of_CPUs);
      Phys_Est  : constant Positive :=
        (if CPUs >= 4 then CPUs / 2 elsif CPUs <= 1 then 1 else CPUs);
   begin
      if Requested > 0 then
         return Natural'Min (Requested, 64);
      elsif Phys_Est > 16 then
         return 16;
      else
         return Phys_Est;
      end if;
   end Default_Worker_Count;

   protected body Cancel_Token is
      procedure Request_Cancel is
      begin
         Cancelled_Flag := True;
      end Request_Cancel;

      procedure Reset is
      begin
         Cancelled_Flag := False;
      end Reset;

      function Is_Cancelled return Boolean is
      begin
         return Cancelled_Flag;
      end Is_Cancelled;
   end Cancel_Token;

   protected body Progress_Monitor is
      procedure Reset (Total_Units : U64) is
      begin
         Curr_Val  := 0;
         Total_Val := Total_Units;
         Is_Done   := False;
      end Reset;

      procedure Advance (Delta_Units : U64 := 1) is
      begin
         if U64'Last - Curr_Val >= Delta_Units then
            Curr_Val := Curr_Val + Delta_Units;
         else
            Curr_Val := U64'Last;
         end if;
      end Advance;

      procedure Set_Current (Value : U64) is
      begin
         Curr_Val := Value;
      end Set_Current;

      procedure Mark_Done is
      begin
         Is_Done := True;
      end Mark_Done;

      procedure Snapshot
        (Current : out U64;
         Total   : out U64;
         Done    : out Boolean)
      is
      begin
         Current := Curr_Val;
         Total   := Total_Val;
         Done    := Is_Done;
      end Snapshot;
   end Progress_Monitor;

end PSX.Concurrency;