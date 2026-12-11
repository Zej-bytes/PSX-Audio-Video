package body PSX.Bitstream
  with SPARK_Mode => On
is
   procedure Init
     (R     : out Reader;
      Order : Bit_Order := Word16_LE_MSB_First)
   is
   begin
      R := (Byte_Pos => 0,
            Bit_Buf  => 0,
            Bit_Cnt  => 0,
            Order    => Order);
   end Init;

   procedure Refill
     (R         : in out Reader;
      Data      : Byte_Array;
      Need_Bits : Bit_Width := 32)
   is
      W : U64;
   begin
      if R.Order = Word16_LE_MSB_First then
         while R.Bit_Cnt < Need_Bits
           and then R.Bit_Cnt <= 48
           and then Data'Length - R.Byte_Pos >= 2
         loop
            pragma Loop_Invariant (R.Byte_Pos <= Data'Length);
            pragma Loop_Invariant (R.Bit_Cnt <= 48);
            pragma Loop_Variant (Increases => R.Byte_Pos);
            W := U64 (Data (R.Byte_Pos))
                 or Shift_Left (U64 (Data (R.Byte_Pos + 1)), 8);
            R.Bit_Buf := Shift_Left (R.Bit_Buf, 16) or W;
            R.Bit_Cnt := R.Bit_Cnt + 16;
            R.Byte_Pos := R.Byte_Pos + 2;
         end loop;
      else
         while R.Bit_Cnt < Need_Bits
           and then R.Bit_Cnt <= 56
           and then Data'Length - R.Byte_Pos >= 1
         loop
            pragma Loop_Invariant (R.Byte_Pos <= Data'Length);
            pragma Loop_Invariant (R.Bit_Cnt <= 56);
            pragma Loop_Variant (Increases => R.Byte_Pos);
            W := U64 (Data (R.Byte_Pos));
            R.Bit_Buf := Shift_Left (R.Bit_Buf, 8) or W;
            R.Bit_Cnt := R.Bit_Cnt + 8;
            R.Byte_Pos := R.Byte_Pos + 1;
         end loop;
      end if;
   end Refill;

   function Extract_Top (Bit_Buf : U64; Bit_Cnt : Natural; Count : Bit_Width)
     return U32
     with Global => null,
          Pre    => Bit_Cnt <= 64 and then Count <= Bit_Cnt,
          Post   => (if Count <= 16 then Extract_Top'Result <= 2 ** Count - 1)
   is
      Shifted : constant U64 := Shift_Right (Bit_Buf, Bit_Cnt - Count);
      Mask    : constant U64 :=
        (if Count = 32 then 16#FFFF_FFFF#
         else Shift_Left (U64'(1), Count) - 1);
      Masked  : constant U64 := Shifted and Mask;
   begin
      if Count <= 16 then
         declare
            Bound : constant U64 := U64 (U32'(2) ** Count - 1);
            Out_V : constant U32 := U32 (Masked and Bound);
         begin
            return Out_V;
         end;
      end if;
      return U32 (Masked);
   end Extract_Top;

   procedure Peek_Bits
     (R      : in out Reader;
      Data   : Byte_Array;
      Count  : Bit_Width;
      Value  : out U32;
      Status : out Status_Code)
   is
   begin
      Refill (R, Data, Count);
      if R.Bit_Cnt < Count then
         Value  := 0;
         Status := Truncated_Input;
         return;
      end if;
      Value  := Extract_Top (R.Bit_Buf, R.Bit_Cnt, Count);
      Status := Ok;
   end Peek_Bits;

   procedure Skip_Bits
     (R      : in out Reader;
      Data   : Byte_Array;
      Count  : Bit_Width;
      Status : out Status_Code)
   is
   begin
      Refill (R, Data, Count);
      if R.Bit_Cnt < Count then
         Status := Truncated_Input;
         return;
      end if;
      R.Bit_Cnt := R.Bit_Cnt - Count;
      if R.Bit_Cnt = 0 then
         R.Bit_Buf := 0;
      else
         R.Bit_Buf := R.Bit_Buf and (Shift_Left (U64'(1), R.Bit_Cnt) - 1);
      end if;
      Status := Ok;
   end Skip_Bits;

   procedure Read_Bits
     (R      : in out Reader;
      Data   : Byte_Array;
      Count  : Bit_Width;
      Value  : out U32;
      Status : out Status_Code)
   is
   begin
      Refill (R, Data, Count);
      if R.Bit_Cnt < Count then
         Value  := 0;
         Status := Truncated_Input;
         return;
      end if;
      Value     := Extract_Top (R.Bit_Buf, R.Bit_Cnt, Count);
      R.Bit_Cnt := R.Bit_Cnt - Count;
      if R.Bit_Cnt = 0 then
         R.Bit_Buf := 0;
      else
         R.Bit_Buf := R.Bit_Buf and (Shift_Left (U64'(1), R.Bit_Cnt) - 1);
      end if;
      Status := Ok;
   end Read_Bits;

   procedure Read_Signed_Bits
     (R      : in out Reader;
      Data   : Byte_Array;
      Count  : Positive;
      Value  : out I32;
      Status : out Status_Code)
   is
      Raw      : U32;
      Sign_Bit : constant U32 := Shift_Left (U32'(1), Count - 1);
      Full_Mod : constant I32 := I32 (Shift_Left (U32'(1), Count));
   begin
      Read_Bits (R, Data, Count, Raw, Status);
      if Status /= Ok then
         Value := 0;
         return;
      end if;

      if (Raw and Sign_Bit) /= 0 then
         Value := I32 (Raw) - Full_Mod;
      else
         Value := I32 (Raw);
      end if;
   end Read_Signed_Bits;

   function Bits_Remaining (R : Reader; Data_Len : Natural) return Natural is
      Bytes_Left : constant Natural := Data_Len - R.Byte_Pos;
   begin
      if Bytes_Left > (Natural'Last - R.Bit_Cnt) / 8 then
         return Natural'Last;
      else
         return R.Bit_Cnt + Bytes_Left * 8;
      end if;
   end Bits_Remaining;

end PSX.Bitstream;
