with AUnit.Test_Fixtures;
with AUnit.Test_Suites;

package Test_Phase7 is

   type Fixture is new AUnit.Test_Fixtures.Test_Fixture with null record;

   procedure Test_Compressed_PNG_Ratio_And_Fallback (T : in out Fixture);
   procedure Test_On_Disc_SPU_VAG_Scan_Preview_And_WAV (T : in out Fixture);
   procedure Test_Catalog_Truncation_And_Portable_Idx (T : in out Fixture);
   procedure Test_Video_O1_Frame_Index_And_Audio_Preview (T : in out Fixture);
   procedure Test_Export_Options_And_Standalone_Preview (T : in out Fixture);
   procedure Test_ISO_DAG_Bomb_And_Boundary_Diag (T : in out Fixture);

   function Suite return AUnit.Test_Suites.Access_Test_Suite;

end Test_Phase7;
