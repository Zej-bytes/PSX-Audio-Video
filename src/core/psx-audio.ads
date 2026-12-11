package PSX.Audio
  with SPARK_Mode => On,
       Pure
is
   subtype Sample_Rate_Hz is Positive range 1000 .. 96000;
   subtype Channel_Count  is Positive range 1 .. 2;
   subtype Filter_Index   is Natural range 0 .. 4;

   type ADPCM_Channel_State is record
      Old   : I16 := 0;
      Older : I16 := 0;
   end record;

   type Stereo_ADPCM_State is record
      Left  : ADPCM_Channel_State := (0, 0);
      Right : ADPCM_Channel_State := (0, 0);
   end record;

   procedure Reset_State (S : out Stereo_ADPCM_State)
     with Global  => null,
          Depends => (S => null),
          Post    => S.Left = (0, 0) and then S.Right = (0, 0);

   --  Apply exact PSX ADPCM IIR filter (filters 0..3 for XA, 0..4 for SPU)
   --  to a pre-shifted sample delta and update (Old, Older) with clamped I16.
   procedure Step_ADPCM_Filter
     (Delta_Val : I32;
      Filter    : Filter_Index;
      State     : in out ADPCM_Channel_State;
      Sample    : out I16)
     with Global  => null,
          Depends => (State  => (Delta_Val, Filter, State),
                      Sample => (Delta_Val, Filter, State)),
          Pre     => Delta_Val in -1_000_000 .. 1_000_000,
          Post    => Sample = State.Old and then State.Older = State'Old.Old;

end PSX.Audio;
