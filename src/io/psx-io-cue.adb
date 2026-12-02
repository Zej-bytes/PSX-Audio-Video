with Ada.Text_IO;
with Ada.Strings;
with Ada.Strings.Fixed;
with Ada.Characters.Handling;
with Ada.Directories;

package body PSX.IO.CUE is

   use Ada.Strings;
   use Ada.Strings.Fixed;
   use Ada.Characters.Handling;

   function Parse_MSF_Token (Token : String; Addr : out PSX.CD.MSF_Address) return Boolean is
      C1, C2 : Natural;
      M, S, F : Natural;
   begin
      Addr := (0, 0, 0);
      C1 := Index (Token, ":");
      if C1 = 0 or else C1 >= Token'Last then
         return False;
      end if;
      C2 := Index (Token (C1 + 1 .. Token'Last), ":");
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
      Base_Dir     : constant String := Ada.Directories.Containing_Directory (CUE_Path);
   begin
      Sheet.Track_Count := 0;
      if not Ada.Directories.Exists (CUE_Path) then
         Status := IO_Error;
         return;
      end if;

      Ada.Text_IO.Open (F, Ada.Text_IO.In_File, CUE_Path);
      while not Ada.Text_IO.End_Of_File (F) loop
         declare
            Raw_Line : constant String := Trim (Ada.Text_IO.Get_Line (F), Both);
            Upper    : constant String := To_Upper (Raw_Line);
         begin
            if Upper'Length >= 5 and then Upper (Upper'First .. Upper'First + 4) = "FILE " then
               declare
                  Q1 : constant Natural := Index (Raw_Line, """");
                  Q2 : Natural := 0;
               begin
                  if Q1 > 0 and then Q1 < Raw_Line'Last then
                     Q2 := Index (Raw_Line (Q1 + 1 .. Raw_Line'Last), """");
                  end if;
                  if Q1 > 0 and then Q2 > Q1 + 1 then
                     declare
                        Rel : constant String := Raw_Line (Q1 + 1 .. Q2 - 1);
                     begin
                        if Ada.Directories.Exists (Rel) then
                           Current_File := To_Unbounded_String (Rel);
                        else
                           Current_File := To_Unbounded_String
                             (Ada.Directories.Compose (Base_Dir, Rel));
                        end if;
                     end;
                  end if;
               end;
            elsif Upper'Length >= 6
              and then Upper (Upper'First .. Upper'First + 5) = "TRACK "
              and then Sheet.Track_Count < Max_Tracks
            then
               declare
                  Rest : constant String := Trim (Upper (Upper'First + 6 .. Upper'Last), Both);
                  Sp   : constant Natural := Index (Rest, " ");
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
                          Trim (Rest (Sp + 1 .. Rest'Last), Both);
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
                    (Number    => Num,
                     Kind      => Kind,
                     Data_File => Current_File,
                     Start_MSF => (0, 0, 0),
                     Start_LBA => 0);
               end;
            elsif Upper'Length >= 9
              and then Upper (Upper'First .. Upper'First + 8) = "INDEX 01 "
              and then Sheet.Track_Count > 0
            then
               declare
                  Tok  : constant String := Trim (Raw_Line (Raw_Line'First + 9 .. Raw_Line'Last), Both);
                  Addr : PSX.CD.MSF_Address;
               begin
                  if Parse_MSF_Token (Tok, Addr) then
                     Sheet.Tracks (Sheet.Track_Count).Start_MSF := Addr;
                     Sheet.Tracks (Sheet.Track_Count).Start_LBA :=
                       ((Natural (Addr.Minute) * 60) + Natural (Addr.Second)) * 75
                       + Natural (Addr.Frame);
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
      when others =>
         if Ada.Text_IO.Is_Open (F) then
            Ada.Text_IO.Close (F);
         end if;
         Status := IO_Error;
   end Parse_File;

end PSX.IO.CUE;
