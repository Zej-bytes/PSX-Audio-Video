with Interfaces;

package PSX.Endian
  with SPARK_Mode => On
is
   function Read_U16_LE (Data : Byte_Array; Offset : Natural) return U16
     with Global  => null,
          Depends => (Read_U16_LE'Result => (Data, Offset)),
          Pre     => Data'Length >= 2
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 1,
          Inline;

   function Read_U16_BE (Data : Byte_Array; Offset : Natural) return U16
     with Global  => null,
          Depends => (Read_U16_BE'Result => (Data, Offset)),
          Pre     => Data'Length >= 2
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 1,
          Inline;

   function Read_I16_LE (Data : Byte_Array; Offset : Natural) return I16
     with Global  => null,
          Depends => (Read_I16_LE'Result => (Data, Offset)),
          Pre     => Data'Length >= 2
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 1,
          Inline;

   function Read_U32_LE (Data : Byte_Array; Offset : Natural) return U32
     with Global  => null,
          Depends => (Read_U32_LE'Result => (Data, Offset)),
          Pre     => Data'Length >= 4
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 3,
          Inline;

   function Read_U32_BE (Data : Byte_Array; Offset : Natural) return U32
     with Global  => null,
          Depends => (Read_U32_BE'Result => (Data, Offset)),
          Pre     => Data'Length >= 4
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 3,
          Inline;

   procedure Write_U16_LE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U16)
     with Global  => null,
          Depends => (Data =>+ (Offset, Value)),
          Pre     => Data'Length >= 2
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 1,
          Post    => Data (Offset) = U8 (Value and 16#FF#)
                     and then Data (Offset + 1) = U8 (Interfaces.Shift_Right (Value, 8) and 16#FF#)
                     and then (for all K in Data'Range =>
                                 (if K not in Offset .. Offset + 1 then Data (K) = Data'Old (K)));

   procedure Write_U16_BE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U16)
     with Global  => null,
          Depends => (Data =>+ (Offset, Value)),
          Pre     => Data'Length >= 2
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 1,
          Post    => Data (Offset) = U8 (Interfaces.Shift_Right (Value, 8) and 16#FF#)
                     and then Data (Offset + 1) = U8 (Value and 16#FF#)
                     and then (for all K in Data'Range =>
                                 (if K not in Offset .. Offset + 1 then Data (K) = Data'Old (K)));

   procedure Write_U32_LE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U32)
     with Global  => null,
          Depends => (Data =>+ (Offset, Value)),
          Pre     => Data'Length >= 4
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 3,
          Post    => Data (Offset) = U8 (Value and 16#FF#)
                     and then Data (Offset + 1) = U8 (Interfaces.Shift_Right (Value, 8) and 16#FF#)
                     and then Data (Offset + 2) = U8 (Interfaces.Shift_Right (Value, 16) and 16#FF#)
                     and then Data (Offset + 3) = U8 (Interfaces.Shift_Right (Value, 24) and 16#FF#)
                     and then (for all K in Data'Range =>
                                 (if K not in Offset .. Offset + 3 then Data (K) = Data'Old (K)));

   procedure Write_U32_BE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U32)
     with Global  => null,
          Depends => (Data =>+ (Offset, Value)),
          Pre     => Data'Length >= 4
                     and then Offset >= Data'First
                     and then Offset <= Data'Last - 3,
          Post    => Data (Offset) = U8 (Interfaces.Shift_Right (Value, 24) and 16#FF#)
                     and then Data (Offset + 1) = U8 (Interfaces.Shift_Right (Value, 16) and 16#FF#)
                     and then Data (Offset + 2) = U8 (Interfaces.Shift_Right (Value, 8) and 16#FF#)
                     and then Data (Offset + 3) = U8 (Value and 16#FF#)
                     and then (for all K in Data'Range =>
                                 (if K not in Offset .. Offset + 3 then Data (K) = Data'Old (K)));

end PSX.Endian;
