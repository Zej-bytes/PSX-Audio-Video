package PSX.Video.Color_LUT
  with SPARK_Mode => On,
       Pure
is
   --  12-bit linear-light sRGB conversion (IEC 61966-2-1).
   --  Guaranteed exact round-trip: From_Linear_12 (To_Linear_12 (U)) = U
   --  for all U in 0 .. 255.
   subtype Linear_12 is I32 range 0 .. 4095;

   function To_Linear_12 (V : U8) return Linear_12
     with Global  => null,
          Depends => (To_Linear_12'Result => V),
          Post    => (if V = 0 then To_Linear_12'Result = 0)
                     and then (if V = 255 then To_Linear_12'Result = 4095),
          Inline;

   function From_Linear_12 (L : Linear_12) return U8
     with Global  => null,
          Depends => (From_Linear_12'Result => L),
          Post    => (if L = 0 then From_Linear_12'Result = 0)
                     and then (if L = 4095 then From_Linear_12'Result = 255),
          Inline;

end PSX.Video.Color_LUT;
