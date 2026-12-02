with Ada.Command_Line;
with PSX.GUI.Window;

procedure PSX_GUI_Main is
   Code : Integer;
begin
   Code := PSX.GUI.Window.Run_Main_Window;
   Ada.Command_Line.Set_Exit_Status (Ada.Command_Line.Exit_Status (Code));
end PSX_GUI_Main;
