package body Win32_Bindings is

   package C renames Interfaces.C;
   use type Interfaces.Unsigned_16;

   function UTF8_To_Wide_Nul (S : String) return Win_WCHAR_Array is
      Empty : constant Win_WCHAR_Array (0 .. 0) := (0 => WCHAR_Nul);
   begin
      if S'Length = 0 then
         return Empty;
      end if;

      declare
         Src : aliased String (1 .. S'Length) := S;
         Need : constant C.int := MultiByteToWideChar
           (Code_Page      => CP_UTF8,
            Flags          => 0,
            Multi_Byte_Str => Src (1)'Address,
            Multi_Byte_Len => C.int (Src'Length),
            Wide_Char_Str  => System.Null_Address,
            Wide_Char_Len  => 0);
      begin
         if Need <= 0 then
            return Empty;
         end if;

         declare
            Out_Buf : aliased Win_WCHAR_Array (0 .. Natural (Need)) := (others => WCHAR_Nul);
            Written : constant C.int := MultiByteToWideChar
              (Code_Page      => CP_UTF8,
               Flags          => 0,
               Multi_Byte_Str => Src (1)'Address,
               Multi_Byte_Len => C.int (Src'Length),
               Wide_Char_Str  => Out_Buf (0)'Address,
               Wide_Char_Len  => Need);
         begin
            if Written <= 0 then
               return Empty;
            end if;
            Out_Buf (Natural (Written)) := WCHAR_Nul;
            return Out_Buf (0 .. Natural (Written));
         end;
      end;
   end UTF8_To_Wide_Nul;

   function UTF8_Filter_To_Wide (Filter : String) return Win_WCHAR_Array is
      W       : constant Win_WCHAR_Array := UTF8_To_Wide_Nul (Filter);
      Pipe_W  : constant Win_WCHAR := Win_WCHAR (Character'Pos ('|'));
      Out_Buf : Win_WCHAR_Array (0 .. W'Length) := (others => WCHAR_Nul);
   begin
      for I in 0 .. W'Length - 1 loop
         if W (W'First + I) = Pipe_W then
            Out_Buf (I) := WCHAR_Nul;
         else
            Out_Buf (I) := W (W'First + I);
         end if;
      end loop;
      Out_Buf (Out_Buf'Last) := WCHAR_Nul;
      return Out_Buf;
   end UTF8_Filter_To_Wide;

   function Wide_To_UTF8 (Buf : Win_WCHAR_Array; Max_Len : Natural) return String is
      Limit : constant Natural := Natural'Min (Max_Len, Buf'Length);
      Actual : Natural := 0;
   begin
      while Actual < Limit and then Buf (Buf'First + Actual) /= WCHAR_Nul loop
         Actual := Actual + 1;
      end loop;

      if Actual = 0 then
         return "";
      end if;

      declare
         Need : constant C.int := WideCharToMultiByte
           (Code_Page      => CP_UTF8,
            Flags          => 0,
            Wide_Char_Str  => Buf (Buf'First)'Address,
            Wide_Char_Len  => C.int (Actual),
            Multi_Byte_Str => System.Null_Address,
            Multi_Byte_Len => 0,
            Default_Char   => System.Null_Address,
            Used_Default   => System.Null_Address);
      begin
         if Need <= 0 then
            return "";
         end if;

         declare
            Out_Str : aliased String (1 .. Natural (Need)) := (others => ' ');
            Written : constant C.int := WideCharToMultiByte
              (Code_Page      => CP_UTF8,
               Flags          => 0,
               Wide_Char_Str  => Buf (Buf'First)'Address,
               Wide_Char_Len  => C.int (Actual),
               Multi_Byte_Str => Out_Str (1)'Address,
               Multi_Byte_Len => Need,
               Default_Char   => System.Null_Address,
               Used_Default   => System.Null_Address);
         begin
            if Written <= 0 then
               return "";
            end if;
            return Out_Str (1 .. Natural (Written));
         end;
      end;
   end Wide_To_UTF8;

end Win32_Bindings;
