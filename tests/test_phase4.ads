with AUnit.Test_Fixtures;
with AUnit.Test_Suites;

package Test_Phase4 is

   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_MDEC_IDCT_And_YCbCr (T : in out Fixture);
   procedure Test_BS_V2_And_V3_Decode (T : in out Fixture);
   procedure Test_BS_AC_VLC_Table (T : in out Fixture);
   procedure Test_STR_Assembly_And_AVI (T : in out Fixture);
   procedure Test_Parallel_Video_Determinism (T : in out Fixture);

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Phase4;
