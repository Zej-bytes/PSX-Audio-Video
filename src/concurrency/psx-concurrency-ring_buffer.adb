package body PSX.Concurrency.Ring_Buffer is

   protected body Bounded_Queue is

      entry Push (Item : Element_Type; Accepted : out Boolean)
        when Len < Capacity or else Closed or else Aborted
      is
      begin
         if Closed or else Aborted then
            Accepted := False;
            return;
         end if;
         Data (Tail) := Item;
         Tail        := (Tail + 1) mod Capacity;
         Len         := Len + 1;
         Accepted    := True;
      end Push;

      entry Pop (Item : out Element_Type; Got_Item : out Boolean)
        when Len > 0 or else Closed or else Aborted
      is
      begin
         if Aborted or else Len = 0 then
            Item     := Null_Element;
            Got_Item := False;
            return;
         end if;
         Item     := Data (Head);
         Head     := (Head + 1) mod Capacity;
         Len      := Len - 1;
         Got_Item := True;
      end Pop;

      procedure Close is
      begin
         Closed := True;
      end Close;

      procedure Abort_All is
      begin
         Aborted := True;
         Closed  := True;
      end Abort_All;

      procedure Drain_Unconsumed (Item : out Element_Type; Got_Item : out Boolean) is
      begin
         if Len = 0 then
            Item     := Null_Element;
            Got_Item := False;
            return;
         end if;
         Item     := Data (Head);
         Head     := (Head + 1) mod Capacity;
         Len      := Len - 1;
         Got_Item := True;
      end Drain_Unconsumed;

      procedure Reset is
      begin
         Head    := 0;
         Tail    := 0;
         Len     := 0;
         Closed  := False;
         Aborted := False;
      end Reset;

      function Count return Natural is (Len);
      function Is_Closed return Boolean is (Closed);
      function Is_Aborted return Boolean is (Aborted);

   end Bounded_Queue;

end PSX.Concurrency.Ring_Buffer;