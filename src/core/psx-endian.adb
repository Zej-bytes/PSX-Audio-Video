package body PSX.Endian
  with SPARK_Mode => On
is
   function Read_U16_LE (Data : Byte_Array; Offset : Natural) return U16 is
      B0 : constant U16 := U16 (Data (Offset));
      B1 : constant U16 := U16 (Data (Offset + 1));
   begin
      return B0 or Shift_Left (B1, 8);
   end Read_U16_LE;

   function Read_U16_BE (Data : Byte_Array; Offset : Natural) return U16 is
      B0 : constant U16 := U16 (Data (Offset));
      B1 : constant U16 := U16 (Data (Offset + 1));
   begin
      return Shift_Left (B0, 8) or B1;
   end Read_U16_BE;

   function Read_I16_LE (Data : Byte_Array; Offset : Natural) return I16 is
      U : constant U16 := Read_U16_LE (Data, Offset);
   begin
      if U >= 32768 then
         return I16 (I32 (U) - 65536);
      else
         return I16 (U);
      end if;
   end Read_I16_LE;

   function Read_U32_LE (Data : Byte_Array; Offset : Natural) return U32 is
      B0 : constant U32 := U32 (Data (Offset));
      B1 : constant U32 := U32 (Data (Offset + 1));
      B2 : constant U32 := U32 (Data (Offset + 2));
      B3 : constant U32 := U32 (Data (Offset + 3));
   begin
      return B0
        or Shift_Left (B1, 8)
        or Shift_Left (B2, 16)
        or Shift_Left (B3, 24);
   end Read_U32_LE;

   function Read_U32_BE (Data : Byte_Array; Offset : Natural) return U32 is
      B0 : constant U32 := U32 (Data (Offset));
      B1 : constant U32 := U32 (Data (Offset + 1));
      B2 : constant U32 := U32 (Data (Offset + 2));
      B3 : constant U32 := U32 (Data (Offset + 3));
   begin
      return Shift_Left (B0, 24)
        or Shift_Left (B1, 16)
        or Shift_Left (B2, 8)
        or B3;
   end Read_U32_BE;

   procedure Write_U16_LE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U16)
   is
   begin
      Data (Offset)     := U8 (Value and 16#FF#);
      Data (Offset + 1) := U8 (Shift_Right (Value, 8) and 16#FF#);
   end Write_U16_LE;

   procedure Write_U16_BE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U16)
   is
   begin
      Data (Offset)     := U8 (Shift_Right (Value, 8) and 16#FF#);
      Data (Offset + 1) := U8 (Value and 16#FF#);
   end Write_U16_BE;

   procedure Write_U32_LE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U32)
   is
   begin
      Data (Offset)     := U8 (Value and 16#FF#);
      Data (Offset + 1) := U8 (Shift_Right (Value, 8) and 16#FF#);
      Data (Offset + 2) := U8 (Shift_Right (Value, 16) and 16#FF#);
      Data (Offset + 3) := U8 (Shift_Right (Value, 24) and 16#FF#);
   end Write_U32_LE;

   procedure Write_U32_BE
     (Data   : in out Byte_Array;
      Offset : Natural;
      Value  : U32)
   is
   begin
      Data (Offset)     := U8 (Shift_Right (Value, 24) and 16#FF#);
      Data (Offset + 1) := U8 (Shift_Right (Value, 16) and 16#FF#);
      Data (Offset + 2) := U8 (Shift_Right (Value, 8) and 16#FF#);
      Data (Offset + 3) := U8 (Value and 16#FF#);
   end Write_U32_BE;

end PSX.Endian;
