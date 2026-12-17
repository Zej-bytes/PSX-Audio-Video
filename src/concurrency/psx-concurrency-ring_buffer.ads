generic
   type Element_Type is private;
   Null_Element : Element_Type;
   Capacity     : Positive := 16;
package PSX.Concurrency.Ring_Buffer is

   subtype Slot_Index is Natural range 0 .. Capacity - 1;
   type Element_Array is array (Slot_Index) of Element_Type;

   protected type Bounded_Queue is
      --  Push an item; blocks if full. Sets Accepted := False if closed/aborted.
      entry Push (Item : Element_Type; Accepted : out Boolean);

      --  Pop next FIFO item; blocks if empty. Sets Got_Item := False if
      --  closed & drained, or if aborted.
      entry Pop (Item : out Element_Type; Got_Item : out Boolean);

      --  Graceful EOF: no further pushes accepted, queued items still drained.
      procedure Close;

      --  Immediate cancellation: drops queued items and unblocks all tasks.
      procedure Abort_All;

      --  Reset to empty, open state (call only when quiescent).
      procedure Reset;

      --  Non-blocking drain for post-join cleanup of abandoned queued items.
      procedure Drain_Unconsumed (Item : out Element_Type; Got_Item : out Boolean);

      function Count return Natural;
      function Is_Closed return Boolean;
      function Is_Aborted return Boolean;
   private
      Data    : Element_Array;
      Head    : Slot_Index := 0;
      Tail    : Slot_Index := 0;
      Len     : Natural    := 0;
      Closed  : Boolean    := False;
      Aborted : Boolean    := False;
   end Bounded_Queue;

end PSX.Concurrency.Ring_Buffer;