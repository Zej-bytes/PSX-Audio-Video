with AUnit.Test_Fixtures;
with AUnit.Test_Suites;

package Test_Phase1 is

   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_Endian (T : in out Fixture);
   procedure Test_Bitstream (T : in out Fixture);
   procedure Test_CD_Sector (T : in out Fixture);
   procedure Test_Disc_And_CUE (T : in out Fixture);
   procedure Test_Concurrency_Pipelines (T : in out Fixture);

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Phase1;
