package PSX.Video.Scaler_LUT
  with SPARK_Mode => On,
       Pure
is
   --  Precomputed unity-DC (sum = 1024) polyphase filter kernels for
   --  Lanczos-3 (6-tap) and Catmull-Rom (4-tap), isolated from caller
   --  SMT proof contexts in PSX.Video.Enhance.
   subtype Tap_Coeff is I32 range -256 .. 1024;
   type Tap6_Array is array (0 .. 5) of Tap_Coeff;
   type Tap4_Array is array (0 .. 3) of Tap_Coeff;
   subtype Phase_33 is Natural range 0 .. 32;

   function Tap6_Sum (T : Tap6_Array) return I32 is
     (T (0) + T (1) + T (2) + T (3) + T (4) + T (5))
     with Ghost,
          Global => null;

   function Tap4_Sum (T : Tap4_Array) return I32 is
     (T (0) + T (1) + T (2) + T (3))
     with Ghost,
          Global => null;

   function Get_Lanczos_2x (Phase : Natural) return Tap6_Array
     with Global => null,
          Pre    => Phase <= 1,
          Post   => Tap6_Sum (Get_Lanczos_2x'Result) = 1024,
          Inline;

   function Get_Lanczos_3x (Phase : Natural) return Tap6_Array
     with Global => null,
          Pre    => Phase <= 2,
          Post   => Tap6_Sum (Get_Lanczos_3x'Result) = 1024,
          Inline;

   function Get_Lanczos_4x (Phase : Natural) return Tap6_Array
     with Global => null,
          Pre    => Phase <= 3,
          Post   => Tap6_Sum (Get_Lanczos_4x'Result) = 1024,
          Inline;

   function Get_Lanczos_33 (Phase : Phase_33) return Tap6_Array
     with Global => null,
          Post   => Tap6_Sum (Get_Lanczos_33'Result) = 1024,
          Inline;

   function Get_Catmull_2x (Phase : Natural) return Tap4_Array
     with Global => null,
          Pre    => Phase <= 1,
          Post   => Tap4_Sum (Get_Catmull_2x'Result) = 1024,
          Inline;

   function Get_Catmull_3x (Phase : Natural) return Tap4_Array
     with Global => null,
          Pre    => Phase <= 2,
          Post   => Tap4_Sum (Get_Catmull_3x'Result) = 1024,
          Inline;

   function Get_Catmull_4x (Phase : Natural) return Tap4_Array
     with Global => null,
          Pre    => Phase <= 3,
          Post   => Tap4_Sum (Get_Catmull_4x'Result) = 1024,
          Inline;

   function Get_Catmull_33 (Phase : Phase_33) return Tap4_Array
     with Global => null,
          Post   => Tap4_Sum (Get_Catmull_33'Result) = 1024,
          Inline;

end PSX.Video.Scaler_LUT;
