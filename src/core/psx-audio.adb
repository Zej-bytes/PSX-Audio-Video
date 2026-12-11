package body PSX.Audio
  with SPARK_Mode => On
is
   type Filter_Coeff_Array is array (Filter_Index) of I32;

   --  Hardware PlayStation 1 ADPCM filter coefficients (scaled by 64)
   K0_Table : constant Filter_Coeff_Array := (0, 60, 115, 98, 122);
   K1_Table : constant Filter_Coeff_Array := (0, 0,  -52, -55, -60);

   --  Exact two's-complement arithmetic right shift by 6 (floor division by 64),
   --  matching PlayStation 1 SPU/CD-XA hardware ADPCM feedback rounding on negative predictors.
   function Shift_Right_Arith_6 (V : I32) return I32 is
     (if V >= 0 then V / 64 else -((-V + 63) / 64))
     with Global => null,
          Pre    => V > I32'First + 64,
          Inline;

   procedure Reset_State (S : out Stereo_ADPCM_State) is
   begin
      S := (Left => (0, 0), Right => (0, 0));
   end Reset_State;

   procedure Step_ADPCM_Filter
     (Delta_Val : I32;
      Filter    : Filter_Index;
      State     : in out ADPCM_Channel_State;
      Sample    : out I16)
   is
      K0    : constant I32 := K0_Table (Filter);
      K1    : constant I32 := K1_Table (Filter);
      Pred  : constant I32 :=
        Shift_Right_Arith_6 (I32 (State.Old) * K0 + I32 (State.Older) * K1 + 32);
      Total : constant I32 := Delta_Val + Pred;
      Out_S : constant I16 := Clamp_I16 (Total);
   begin
      State.Older := State.Old;
      State.Old   := Out_S;
      Sample      := Out_S;
   end Step_ADPCM_Filter;

end PSX.Audio;
