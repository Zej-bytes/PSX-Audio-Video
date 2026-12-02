with AUnit.Test_Fixtures;
with AUnit.Test_Suites;

package Test_Phase5 is

   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_Game_Variants (T : in out Fixture);
   procedure Test_ISO9660_And_Full_Disc_Scan_Extract (T : in out Fixture);
   procedure Test_Catalog_Filter_And_Search (T : in out Fixture);
   procedure Test_FF8_Embedded_Audio_Extract (T : in out Fixture);

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Phase5;
