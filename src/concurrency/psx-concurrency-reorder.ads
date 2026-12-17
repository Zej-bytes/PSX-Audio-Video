generic
   type Element_Type is private;
   Null_Element : Element_Type;
   Window_Size  : Positive := 32;
package PSX.Concurrency.Reorder is

   subtype Slot_Index is Natural range 0 .. Window_Size - 1;
   type Element_Array is array (Slot_Index) of Element_Type;
   type Flag_Array    is array (Slot_Index) of Boolean;

   --  Bounded sliding-window reorder buffer for parallel worker pipelines.
   --  Protocol:
   --    1. Producer calls Acquire_Credit before issuing sequence number Seq.
   --       This guarantees Seq is in Next_Out .. Next_Out + Window_Size - 1.
   --    2. Any worker calls Put (Seq, Result) upon completing work for Seq.
   --    3. Single writer calls Take_Next to receive results strictly in order
   --       0, 1, 2, ... and free credits for the producer.
   protected type Reorder_Buffer is
      entry Acquire_Credit (Accepted : out Boolean);

      procedure Put (Seq : Natural; Item : Element_Type);
      procedure Put (Seq : Natural; Item : Element_Type; Accepted : out Boolean);

      entry Take_Next
        (Seq      : out Natural;
         Item     : out Element_Type;
         Got_Item : out Boolean);

      procedure Close;
      procedure Abort_All;
      procedure Reset;

      --  Non-blocking drain for post-join cleanup of abandoned ready slots.
      procedure Drain_Unconsumed (Item : out Element_Type; Got_Item : out Boolean);

      function Pending_Count return Natural;
   private
      Data      : Element_Array;
      Ready     : Flag_Array := (others => False);
      Next_Out  : Natural    := 0;
      In_Flight : Natural    := 0;
      Closed    : Boolean    := False;
      Aborted   : Boolean    := False;
   end Reorder_Buffer;

end PSX.Concurrency.Reorder;
