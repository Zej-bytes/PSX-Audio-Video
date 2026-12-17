with Ada.IO_Exceptions;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;

package body PSX.IO.Diag is

   protected Fault_Register is
      procedure Record_Fault (Msg : String);
      function Latest return String;
      function Count return Natural;
      procedure Clear;
   private
      Last_Msg  : Unbounded_String := Null_Unbounded_String;
      Total_Cnt : Natural          := 0;
   end Fault_Register;

   protected body Fault_Register is
      procedure Record_Fault (Msg : String) is
      begin
         Last_Msg := To_Unbounded_String (Msg);
         if Total_Cnt < Natural'Last then
            Total_Cnt := Total_Cnt + 1;
         end if;
      end Record_Fault;

      function Latest return String is (To_String (Last_Msg));
      function Count return Natural is (Total_Cnt);

      procedure Clear is
      begin
         Last_Msg  := Null_Unbounded_String;
         Total_Cnt := 0;
      end Clear;
   end Fault_Register;

   function Is_IO_Exception (Id : Ada.Exceptions.Exception_Id) return Boolean is
      use type Ada.Exceptions.Exception_Id;
   begin
      return Id = Ada.IO_Exceptions.Status_Error'Identity
        or else Id = Ada.IO_Exceptions.Mode_Error'Identity
        or else Id = Ada.IO_Exceptions.Name_Error'Identity
        or else Id = Ada.IO_Exceptions.Use_Error'Identity
        or else Id = Ada.IO_Exceptions.Device_Error'Identity
        or else Id = Ada.IO_Exceptions.End_Error'Identity
        or else Id = Ada.IO_Exceptions.Data_Error'Identity
        or else Id = Ada.IO_Exceptions.Layout_Error'Identity;
   end Is_IO_Exception;

   function Classify_Boundary_Exception
     (E       : Ada.Exceptions.Exception_Occurrence;
      Context : String := "") return Status_Code
   is
      Id : constant Ada.Exceptions.Exception_Id :=
        Ada.Exceptions.Exception_Identity (E);
   begin
      if Is_IO_Exception (Id) then
         return IO_Error;
      end if;

      if Context'Length > 0 then
         Fault_Register.Record_Fault
           (Context & ": " & Ada.Exceptions.Exception_Information (E));
      else
         Fault_Register.Record_Fault
           (Ada.Exceptions.Exception_Information (E));
      end if;
      return Internal_Error;
   end Classify_Boundary_Exception;

   function Last_Internal_Fault return String is
     (Fault_Register.Latest);

   function Internal_Fault_Count return Natural is
     (Fault_Register.Count);

   procedure Clear_Internal_Faults is
   begin
      Fault_Register.Clear;
   end Clear_Internal_Faults;

end PSX.IO.Diag;
