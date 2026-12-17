package body PSX.Concurrency.Reorder is

   protected body Reorder_Buffer is

      entry Acquire_Credit (Accepted : out Boolean)
        when In_Flight < Window_Size or else Closed or else Aborted
      is
      begin
         if Closed or else Aborted then
            Accepted := False;
            return;
         end if;
         In_Flight := In_Flight + 1;
         Accepted  := True;
      end Acquire_Credit;

      procedure Put (Seq : Natural; Item : Element_Type) is
         Dummy : Boolean;
      begin
         Put (Seq, Item, Dummy);
      end Put;

      procedure Put (Seq : Natural; Item : Element_Type; Accepted : out Boolean) is
         Slot : Slot_Index;
      begin
         Accepted := False;
         if Aborted then
            return;
         end if;
         if Seq >= Next_Out and then Seq - Next_Out < Window_Size then
            Slot := Seq mod Window_Size;
            if not Ready (Slot) then
               Data (Slot)  := Item;
               Ready (Slot) := True;
               Accepted     := True;
            end if;
         end if;
      end Put;

      entry Take_Next
        (Seq      : out Natural;
         Item     : out Element_Type;
         Got_Item : out Boolean)
        when Ready (Next_Out mod Window_Size)
          or else Aborted
          or else (Closed and then In_Flight = 0)
      is
         Slot : constant Slot_Index := Next_Out mod Window_Size;
      begin
         if Aborted or else not Ready (Slot) then
            Seq      := Next_Out;
            Item     := Null_Element;
            Got_Item := False;
            return;
         end if;

         Seq          := Next_Out;
         Item         := Data (Slot);
         Ready (Slot) := False;
         Next_Out     := Next_Out + 1;
         if In_Flight > 0 then
            In_Flight := In_Flight - 1;
         end if;
         Got_Item     := True;
      end Take_Next;

      procedure Close is
      begin
         Closed := True;
      end Close;

      procedure Abort_All is
      begin
         Aborted   := True;
         Closed    := True;
         In_Flight := 0;
      end Abort_All;

      procedure Drain_Unconsumed (Item : out Element_Type; Got_Item : out Boolean) is
      begin
         for Slot in Slot_Index loop
            if Ready (Slot) then
               Item         := Data (Slot);
               Ready (Slot) := False;
               Got_Item     := True;
               return;
            end if;
         end loop;
         Item     := Null_Element;
         Got_Item := False;
      end Drain_Unconsumed;

      procedure Reset is
      begin
         Ready     := (others => False);
         Next_Out  := 0;
         In_Flight := 0;
         Closed    := False;
         Aborted   := False;
      end Reset;

      function Pending_Count return Natural is (In_Flight);

   end Reorder_Buffer;

end PSX.Concurrency.Reorder;
