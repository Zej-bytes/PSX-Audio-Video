package PSX.Endian
  with SPARK_Mode => On
is
   function Read_U16_LE (Data : Byte_Array; Offset : Natural) return U16
     with Global => null,
          Pre    => Data'Length >= 2
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 1;

   function Read_U16_BE (Data : Byte_Array; Offset : Natural) return U16
     with Global => null,
          Pre    => Data'Length >= 2
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 1;

   function Read_I16_LE (Data : Byte_Array; Offset : Natural) return I16
     with Global => null,
          Pre    => Data'Length >= 2
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 1;

   function Read_U32_LE (Data : Byte_Array; Offset : Natural) return U32
     with Global => null,
          Pre    => Data'Length >= 4
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 3;

   function Read_U32_BE (Data : Byte_Array; Offset : Natural) return U32
     with Global => null,
          Pre    => Data'Length >= 4
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 3;

   procedure Write_U16_LE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U16)
     with Global => null,
          Pre    => Data'Length >= 2
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 1;

   procedure Write_U16_BE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U16)
     with Global => null,
          Pre    => Data'Length >= 2
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 1;

   procedure Write_U32_LE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U32)
     with Global => null,
          Pre    => Data'Length >= 4
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 3;

   procedure Write_U32_BE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U32)
     with Global => null,
          Pre    => Data'Length >= 4
                    and then Offset >= Data'First
                    and then Offset <= Data'Last - 3;

end PSX.Endian;
