with AUnit.Test_Fixtures;
with AUnit.Test_Suites;

package Test_Phase3 is

   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_XA_4Bit_Stereo (T : in out Fixture);
   procedure Test_XA_8Bit_Mono (T : in out Fixture);
   procedure Test_SPU_And_VAG (T : in out Fixture);
   procedure Test_WAV_Header_And_PCM (T : in out Fixture);

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Phase3;
