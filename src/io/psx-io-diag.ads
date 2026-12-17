with Ada.Exceptions;

package PSX.IO.Diag is

   --  Classify an exception at a non-SPARK boundary:
   --    * Ada.IO_Exceptions.* -> IO_Error (no fault logged)
   --    * Any other exception (Constraint_Error, Program_Error, Storage_Error,
   --      Assertion_Error, etc.) -> Internal_Error, recording the latest fault
   --      diagnostic in a thread-safe protected register.
   function Classify_Boundary_Exception
     (E       : Ada.Exceptions.Exception_Occurrence;
      Context : String := "") return Status_Code;

   function Last_Internal_Fault return String;
   function Internal_Fault_Count return Natural;
   procedure Clear_Internal_Faults;

end PSX.IO.Diag;
