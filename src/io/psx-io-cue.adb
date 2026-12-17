with Ada.Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Characters.Handling;
with Ada.Directories;
with Ada.IO_Exceptions;
with PSX.IO.Diag;

package body PSX.IO.CUE is

   package SF renames Ada.Strings.Fixed;

   function Normalize_Whitespace (S : String) return String is
      Out_Str  : String (1 .. S'Length);
      Len      : Natural := 0;
      In_Quote : Boolean := False;
      Prev_Sp  : Boolean := True;
   begin
      for I in S'Range loop
         declare
            Ch : constant Character := S (I);
         begin
            if Ch = '"' then
               In_Quote := not In_Quote;
               Len := Len + 1;
               Out_Str (Len) := Ch;
               Prev_Sp := False;
            elsif not In_Quote and then (Ch = ' ' or else Ch = ASCII.HT or else Ch = ASCII.CR) then
               if not Prev_Sp then
                  Len := Len + 1;
                  Out_Str (Len) := ' ';
                  Prev_Sp := True;
               end if;
            else
               Len := Len + 1;
               Out_Str (Len) := Ch;
               Prev_Sp := False;
            end if;
         end;
      end loop;
      while Len > 0 and then Out_Str (Len) = ' ' loop
         Len := Len - 1;
      end loop;
      return Out_Str (1 .. Len);
   end Normalize_Whitespace;

   function Resolve_Track_Path (Base_Dir, Rel : String) return String is
   begin
      if Rel'Length = 0 then
         return "";
      end if;
      if Base_Dir'Length > 0 then
         declare
            Candidate : constant String := Ada.Directories.Compose (Base_Dir, Rel);
         begin
            if Ada.Directories.Exists (Candidate) or else not Ada.Directories.Exists (Rel) then
               return Candidate;
            end if;
         exception
            when Ada.IO_Exceptions.Name_Error
               | Ada.IO_Exceptions.Use_Error =>
               --  rationale: Rel may already be an absolute path; fall back to Rel directly
               return Rel;
         end;
      end if;
      return Rel;
   end Resolve_Track_Path;

   function Parse_MSF_Token (Token : String; Addr : out PSX.CD.MSF_Address) return Boolean is
      C1, C2 : Natural;
      M, S, F : Natural;
   begin
      Addr := (0, 0, 0);
      C1 := SF.Index (Token, ":");
      if C1 = 0 or else C1 >= Token'Last then
         return False;
      end if;
      C2 := SF.Index (Token (C1 + 1 .. Token'Last), ":");
      if C2 = 0 or else C2 >= Token'Last then
         return False;
      end if;
      M := Natural'Value (Token (Token'First .. C1 - 1));
      S := Natural'Value (Token (C1 + 1 .. C2 - 1));
      F := Natural'Value (Token (C2 + 1 .. Token'Last));
      if M > 99 or else S > 59 or else F > 74 then
         return False;
      end if;
      Addr := (Minute => U8 (M), Second => U8 (S), Frame => U8 (F));
      return True;
   exception
      when others =>
         return False;
   end Parse_MSF_Token;

   function Track_Sector_Format (Kind : Track_Kind) return PSX.CD.Sector_Format is
   begin
      case Kind is
         when Track_Mode1_2048 => return PSX.CD.Fmt_ISO_2048;
         when Track_Mode2_2336 => return PSX.CD.Fmt_Mode2_2336;
         when Track_Mode2_2352 | Track_Mode1_2352 | Track_Audio | Track_Unknown =>
            return PSX.CD.Fmt_Raw_2352;
      end case;
   end Track_Sector_Format;

   procedure Parse_File
     (CUE_Path : String;
      Sheet    : out CUE_Sheet;
      Status   : out Status_Code)
   is
      F            : Ada.Text_IO.File_Type;
      Current_File : Unbounded_String := Null_Unbounded_String;
      Base_Dir     : Unbounded_String := Null_Unbounded_String;
   begin
      Sheet.Track_Count := 0;
      if CUE_Path'Length = 0 or else not Ada.Directories.Exists (CUE_Path) then
         Status := IO_Error;
         return;
      end if;
      begin
         Base_Dir := To_Unbounded_String (Ada.Directories.Containing_Directory (CUE_Path));
      exception
         when others =>
            Base_Dir := Null_Unbounded_String;
      end;

      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, CUE_Path);
      while not Ada.Text_IO.End_Of_File (F) loop
         declare
            Raw_Line : constant String := Normalize_Whitespace (Ada.Text_IO.Get_Line (F));
            Upper    : constant String := Ada.Characters.Handling.To_Upper (Raw_Line);
         begin
            if Upper'Length >= 5 and then Upper (Upper'First .. Upper'First + 4) = "FILE " then
               declare
                  Q1 : constant Natural := SF.Index (Raw_Line, """");
                  Q2 : Natural := 0;
               begin
                  if Q1 > 0 and then Q1 < Raw_Line'Last then
                     Q2 := SF.Index (Raw_Line (Q1 + 1 .. Raw_Line'Last), """");
                  end if;
                  if Q1 > 0 and then Q2 > Q1 + 1 then
                     Current_File := To_Unbounded_String
                       (Resolve_Track_Path (To_String (Base_Dir), Raw_Line (Q1 + 1 .. Q2 - 1)));
                  else
                     declare
                        Rest : constant String :=
                          SF.Trim (Raw_Line (Raw_Line'First + 5 .. Raw_Line'Last), Ada.Strings.Both);
                        Sp   : constant Natural := SF.Index (Rest, " ", Going => Ada.Strings.Backward);
                        Rel  : constant String :=
                          (if Sp > Rest'First then Rest (Rest'First .. Sp - 1) else Rest);
                     begin
                        if Rel'Length > 0 then
                           Current_File := To_Unbounded_String
                             (Resolve_Track_Path (To_String (Base_Dir), Rel));
                        end if;
                     end;
                  end if;
               end;
            elsif Upper'Length >= 6
              and then Upper (Upper'First .. Upper'First + 5) = "TRACK "
              and then Sheet.Track_Count < Max_Tracks
            then
               declare
                  Rest : constant String := SF.Trim (Upper (Upper'First + 6 .. Upper'Last), Ada.Strings.Both);
                  Sp   : constant Natural := SF.Index (Rest, " ");
                  Num  : Positive := 1;
                  Kind : Track_Kind := Track_Unknown;
               begin
                  if Sp > Rest'First then
                     begin
                        Num := Positive'Value (Rest (Rest'First .. Sp - 1));
                     exception
                        when others =>
                           Num := Sheet.Track_Count + 1;
                     end;
                     declare
                        Mode_Str : constant String :=
                          SF.Trim (Rest (Sp + 1 .. Rest'Last), Ada.Strings.Both);
                     begin
                        if Mode_Str = "MODE2/2352" then
                           Kind := Track_Mode2_2352;
                        elsif Mode_Str = "MODE2/2336" then
                           Kind := Track_Mode2_2336;
                        elsif Mode_Str = "MODE1/2352" then
                           Kind := Track_Mode1_2352;
                        elsif Mode_Str = "MODE1/2048" then
                           Kind := Track_Mode1_2048;
                        elsif Mode_Str = "AUDIO" then
                           Kind := Track_Audio;
                        end if;
                     end;
                  end if;
                  Sheet.Track_Count := Sheet.Track_Count + 1;
                  Sheet.Tracks (Sheet.Track_Count) :=
                    (Number           => Num,
                     Kind             => Kind,
                     Data_File        => Current_File,
                     Start_MSF        => (0, 0, 0),
                     Start_LBA        => 0,
                     Has_Pre_Emphasis => False);
               end;
            elsif Upper'Length >= 6
              and then Upper (Upper'First .. Upper'First + 5) = "FLAGS "
              and then Sheet.Track_Count > 0
            then
               declare
                  Padded : constant String := " " & Upper (Upper'First + 6 .. Upper'Last) & " ";
               begin
                  if SF.Index (Padded, " PRE ") > 0 then
                     Sheet.Tracks (Sheet.Track_Count).Has_Pre_Emphasis := True;
                  end if;
               end;
            elsif Upper'Length >= 6
              and then Upper (Upper'First .. Upper'First + 5) = "INDEX "
              and then Sheet.Track_Count > 0
            then
               declare
                  Rest : constant String := SF.Trim (Raw_Line (Raw_Line'First + 6 .. Raw_Line'Last), Ada.Strings.Both);
                  Sp   : constant Natural := SF.Index (Rest, " ");
               begin
                  if Sp > Rest'First and then Sp < Rest'Last then
                     declare
                        Idx_Tok : constant String := Rest (Rest'First .. Sp - 1);
                        MSF_Tok : constant String := SF.Trim (Rest (Sp + 1 .. Rest'Last), Ada.Strings.Both);
                        Idx_Num : Natural := 99;
                        Addr    : PSX.CD.MSF_Address;
                     begin
                        begin
                           Idx_Num := Natural'Value (Idx_Tok);
                        exception
                           when others =>
                              Idx_Num := 99;
                        end;
                        if Idx_Num = 1 and then Parse_MSF_Token (MSF_Tok, Addr) then
                           Sheet.Tracks (Sheet.Track_Count).Start_MSF := Addr;
                           Sheet.Tracks (Sheet.Track_Count).Start_LBA :=
                             ((Natural (Addr.Minute) * 60) + Natural (Addr.Second)) * 75
                             + Natural (Addr.Frame);
                        end if;
                     end;
                  end if;
               end;
            end if;
         end;
      end loop;
      Ada.Text_IO.Close (F);

      if Sheet.Track_Count = 0 then
         Status := Invalid_Format;
      else
         Status := Ok;
      end if;
   exception
      when E : others =>
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "CUE.Parse_File");
   end Parse_File;

end PSX.IO.CUE;
