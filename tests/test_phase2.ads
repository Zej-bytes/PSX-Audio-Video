with AUnit.Test_Fixtures;
with AUnit.Test_Suites;

package Test_Phase2 is

   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_TIM_4BPP_MultiCLUT (T : in out Fixture);
   procedure Test_TIM_8BPP (T : in out Fixture);
   procedure Test_TIM_15BPP_And_24BPP (T : in out Fixture);
   procedure Test_BMP_And_PNG_Encoding (T : in out Fixture);

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Phase2;
