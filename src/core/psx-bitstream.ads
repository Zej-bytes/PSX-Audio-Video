package PSX.Bitstream
  with SPARK_Mode => On
is
   --  PlayStation 1 BS bitstreams pack bits MSB-first inside 16-bit
   --  little-endian halfwords (word0_bit15 .. word0_bit0, word1_bit15 ..).
   --  We also support standard byte-MSB-first reading for other containers.
   type Bit_Order is (Word16_LE_MSB_First, Byte_MSB_First);

   subtype Bit_Width is Positive range 1 .. 32;

   type Reader is record
      Byte_Pos : Natural := 0;
      Bit_Buf  : U64     := 0;
      Bit_Cnt  : Natural := 0;
      Order    : Bit_Order := Word16_LE_MSB_First;
   end record;

   procedure Init
     (R     : out Reader;
      Order : Bit_Order := Word16_LE_MSB_First)
     with Global  => null,
          Depends => (R => Order),
          Post    => R.Byte_Pos = 0 and then R.Bit_Cnt = 0;

   --  Ensure at least Need_Bits (up to 32) are buffered in R.Bit_Buf, if
   --  sufficient input bytes remain in Data.
   procedure Refill
     (R         : in out Reader;
      Data      : Byte_Array;
      Need_Bits : Bit_Width := 32)
     with Global  => null,
          Depends => (R =>+ (Data, Need_Bits)),
          Pre     => Data'First = 0
                     and then R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64,
          Post    => R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64;

   --  Peek top Count bits without advancing cursor. Returns Ok if Count bits
   --  are available, or Truncated_Input otherwise.
   procedure Peek_Bits
     (R      : in out Reader;
      Data   : Byte_Array;
      Count  : Bit_Width;
      Value  : out U32;
      Status : out Status_Code)
     with Global  => null,
          Depends => (R      =>+ (Data, Count),
                      Value  => (R, Data, Count),
                      Status => (R, Data, Count)),
          Pre     => Data'First = 0
                     and then R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64,
          Post    => R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64;

   --  Consume Count bits already buffered (or refill first).
   procedure Skip_Bits
     (R      : in out Reader;
      Data   : Byte_Array;
      Count  : Bit_Width;
      Status : out Status_Code)
     with Global  => null,
          Depends => (R      =>+ (Data, Count),
                      Status => (R, Data, Count)),
          Pre     => Data'First = 0
                     and then R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64,
          Post    => R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64;

   --  Read unsigned Count bits (1 .. 32).
   procedure Read_Bits
     (R      : in out Reader;
      Data   : Byte_Array;
      Count  : Bit_Width;
      Value  : out U32;
      Status : out Status_Code)
     with Global  => null,
          Depends => (R      =>+ (Data, Count),
                      Value  => (R, Data, Count),
                      Status => (R, Data, Count)),
          Pre     => Data'First = 0
                     and then R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64,
          Post    => R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64
                     and then (if Status = Ok then
                                  (if Count <= 16 then Value <= 2 ** Count - 1)
                               else Value = 0);

   --  Read signed two's-complement Count bits (1 .. 16) sign-extended to I32.
   procedure Read_Signed_Bits
     (R      : in out Reader;
      Data   : Byte_Array;
      Count  : Positive;
      Value  : out I32;
      Status : out Status_Code)
     with Global  => null,
          Depends => (R      =>+ (Data, Count),
                      Value  => (R, Data, Count),
                      Status => (R, Data, Count)),
          Pre     => Data'First = 0
                     and then Count <= 16
                     and then R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64,
          Post    => R.Byte_Pos <= Data'Length
                     and then R.Bit_Cnt <= 64;

   function Bits_Remaining (R : Reader; Data_Len : Natural) return Natural
     with Global  => null,
          Depends => (Bits_Remaining'Result => (R, Data_Len)),
          Pre     => R.Byte_Pos <= Data_Len
                     and then R.Bit_Cnt <= 64;

end PSX.Bitstream;
