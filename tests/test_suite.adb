with AUnit.Reporter.Text;
with AUnit.Run;
with AUnit.Test_Suites;
with Ada.Command_Line;
with Test_Phase1;
with Test_Phase2;
with Test_Phase3;
with Test_Phase4;
with Test_Phase5;
with Test_Phase6;
with Test_Phase7;

procedure Test_Suite is
   use type AUnit.Status;

   function All_Suites return AUnit.Test_Suites.Access_Test_Suite is
      Result : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      Result.Add_Test (Test_Phase1.Suite);
      Result.Add_Test (Test_Phase2.Suite);
      Result.Add_Test (Test_Phase3.Suite);
      Result.Add_Test (Test_Phase4.Suite);
      Result.Add_Test (Test_Phase5.Suite);
      Result.Add_Test (Test_Phase6.Suite);
      Result.Add_Test (Test_Phase7.Suite);
      return Result;
   end All_Suites;

   function Runner is new AUnit.Run.Test_Runner_With_Status (All_Suites);
   Reporter : AUnit.Reporter.Text.Text_Reporter;
   Outcome  : AUnit.Status;
begin
   Outcome := Runner (Reporter);
   if Outcome /= AUnit.Success then
      Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Failure);
   end if;
end Test_Suite;
