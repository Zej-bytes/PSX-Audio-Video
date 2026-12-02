with AUnit.Test_Fixtures;
with AUnit.Test_Suites;

package Test_Phase6 is

   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_Video_Deblock_And_Dering (T : in out Fixture);
   procedure Test_Video_CAS_Sharpen (T : in out Fixture);
   procedure Test_Video_Upscale_Lanczos_And_Catmull (T : in out Fixture);
   procedure Test_Video_Pipe_Enhanced_Determinism_And_AVI (T : in out Fixture);
   procedure Test_Audio_DC_Remove_And_Fade (T : in out Fixture);
   procedure Test_Audio_Sinc_Resampler_Quality_And_Streaming (T : in out Fixture);
   procedure Test_Controller_End_To_End_Enhancements (T : in out Fixture);

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Phase6;
