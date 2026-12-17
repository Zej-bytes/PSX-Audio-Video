with Interfaces; use Interfaces;

package PSX
  with SPARK_Mode => On,
       Pure
is
   subtype U8  is Interfaces.Unsigned_8;
   subtype U16 is Interfaces.Unsigned_16;
   subtype U32 is Interfaces.Unsigned_32;
   subtype U64 is Interfaces.Unsigned_64;

   subtype I8  is Interfaces.Integer_8;
   subtype I16 is Interfaces.Integer_16;
   subtype I32 is Interfaces.Integer_32;
   subtype I64 is Interfaces.Integer_64;

   subtype Buffer_Index is Natural range 0 .. Natural'Last - 1;

   type Byte_Array is array (Buffer_Index range <>) of U8;
   type U16_Array  is array (Buffer_Index range <>) of U16;
   type I16_Array  is array (Buffer_Index range <>) of I16;
   type I32_Array  is array (Buffer_Index range <>) of I32;

   --  Max CD-ROM capacity is ~450,000 sectors (~1 GB); allow up to 2^31 - 1.
   subtype Sector_Index is Natural;
   subtype Sector_Count is Natural;

   type Status_Code is
     (Ok,
      Need_More_Data,
      Truncated_Input,
      Invalid_Header,
      Invalid_Format,
      Unsupported_Variant,
      Buffer_Too_Small,
      Corrupt_Bitstream,
      Out_Of_Range,
      IO_Error,
      Cancelled,
      Internal_Error);

   --  Clamp an I32 value into the signed 16-bit PCM range (-32768 .. 32767).
   function Clamp_I16 (Value : I32) return I16
     with Global         => null,
          Depends        => (Clamp_I16'Result => Value),
          Contract_Cases =>
            (Value < -32768             => Clamp_I16'Result = -32768,
             Value > 32767              => Clamp_I16'Result = 32767,
             (Value in -32768 .. 32767) => I32 (Clamp_I16'Result) = Value),
          Inline;

   --  Clamp an I32 value into the unsigned 8-bit pixel range (0 .. 255).
   function Clamp_U8 (Value : I32) return U8
     with Global         => null,
          Depends        => (Clamp_U8'Result => Value),
          Contract_Cases =>
            (Value < 0          => Clamp_U8'Result = 0,
             Value > 255        => Clamp_U8'Result = 255,
             (Value in 0 .. 255) => I32 (Clamp_U8'Result) = Value),
          Inline;

   function Clamp_I16 (Value : I32) return I16 is
     (if Value < -32768 then -32768
      elsif Value > 32767 then 32767
      else I16 (Value));

   function Clamp_U8 (Value : I32) return U8 is
     (if Value < 0 then 0
      elsif Value > 255 then 255
      else U8 (Value));

end PSX;
