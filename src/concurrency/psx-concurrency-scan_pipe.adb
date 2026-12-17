with Ada.Containers.Ordered_Sets;
with Ada.Directories;
with Ada.IO_Exceptions;
with PSX.IO.Diag;
with Ada.Characters.Handling;
with Ada.Strings.Fixed;
with Ada.Strings;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Unchecked_Deallocation;
with PSX.CD;
with PSX.CD.ISO9660;
with PSX.Index;
with PSX.IO.CUE;
with PSX.IO.Disc;
with PSX.IO.Files;
with PSX.Concurrency.Ring_Buffer;

package body PSX.Concurrency.Scan_Pipe is

   use type PSX.Index.Item_Kind;
   use type PSX.IO.CUE.Track_Kind;

   Chunk_Sectors : constant Positive := 256;

   type Sector_Chunk is record
      Start_Sector : Sector_Index := 0;
      Count        : Natural      := 0;
      Sec_Size     : Positive     := PSX.CD.Sector_Size_Raw_2352;
      Data         : PSX.IO.Files.Byte_Array_Access := null;
   end record;

   Null_Sector_Chunk : constant Sector_Chunk := (others => <>);

   package Chunk_Queue_Pkg is new PSX.Concurrency.Ring_Buffer
     (Element_Type => Sector_Chunk,
      Null_Element => Null_Sector_Chunk,
      Capacity     => 4);

   Max_ISO_Depth      : constant := 8;
   Max_ISO_Dir_Visits : constant := 4_096;
   type Visited_LBA_Stack is array (0 .. Max_ISO_Depth) of Sector_Index;

   package Visited_LBA_Sets is new Ada.Containers.Ordered_Sets
     (Element_Type => Sector_Index);

   procedure Walk_ISO_Directory
     (D          : in out PSX.IO.Disc.Disc_Reader;
      Dir_LBA    : Sector_Index;
      Dir_Size   : U32;
      Prefix     : String;
      Depth      : Natural;
      Ancestors  : in out Visited_LBA_Stack;
      Visited    : in out Visited_LBA_Sets.Set;
      Visits     : in out Natural;
      Cancel     : Cancel_Token_Access;
      Pipeline   : in out PSX.Index.Claim_Pipeline;
      Items      : in out PSX.Index.Disc_Item_Array;
      Item_Count : in out Natural)
   is
      Sec_Buf    : PSX.CD.Sector_Buffer;
      Parsed     : PSX.CD.Parsed_Sector;
      St         : Status_Code;
      Total_Secs : constant Sector_Count := PSX.IO.Disc.Total_Sectors (D);
      Num_Secs   : constant Positive :=
        Positive (U64'Min (16, U64'Max (1, (U64 (Dir_Size) + 2047) / 2048)));
      Entries    : PSX.CD.ISO9660.Dir_Entry_Array (0 .. PSX.CD.ISO9660.Max_Entries_Per_Sec - 1);
      Ent_Cnt    : Natural;
   begin
      if Depth > Max_ISO_Depth
        or else Dir_LBA >= Total_Secs
        or else Visits >= Max_ISO_Dir_Visits
        or else (Cancel /= null and then Cancel.Is_Cancelled)
        or else Visited.Contains (Dir_LBA)
      then
         return;
      end if;
      for A in 0 .. Depth - 1 loop
         if Ancestors (A) = Dir_LBA then
            return;
         end if;
      end loop;
      Ancestors (Depth) := Dir_LBA;
      Visited.Insert (Dir_LBA);
      Visits := Visits + 1;

      for S in 0 .. Num_Secs - 1 loop
         if S >= Total_Secs - Dir_LBA
           or else (Cancel /= null and then Cancel.Is_Cancelled)
         then
            exit;
         end if;
         PSX.IO.Disc.Read_Sector (D, Dir_LBA + S, Sec_Buf, St);
         exit when St /= Ok;

         PSX.CD.Parse_Sector (Sec_Buf, PSX.IO.Disc.Format (D), Parsed);
         if Parsed.Data_Length >= 2048 then
            declare
               User_Data : Byte_Array (0 .. 2047);
            begin
               for I in 0 .. 2047 loop
                  User_Data (I) := Sec_Buf (Parsed.Data_Offset + I);
               end loop;
               PSX.CD.ISO9660.Parse_Directory_Sector (User_Data, Entries, Ent_Cnt, St);
            end;

            if St = Ok then
               for E in 0 .. Ent_Cnt - 1 loop
                  declare
                     Ent       : PSX.CD.ISO9660.Dir_Entry renames Entries (E);
                     Raw_Name  : constant String := Ent.Name (1 .. Ent.Name_Len);
                     Full_Name : constant String :=
                       (if Prefix'Length = 0 then "/" & Raw_Name
                        else Prefix & "/" & Raw_Name);
                  begin
                     if U64 (Ent.Start_LBA) < U64 (Total_Secs) then
                        if Ent.Is_Directory then
                           declare
                              Child_LBA : constant Sector_Index := Sector_Index (Ent.Start_LBA);
                           begin
                              if Child_LBA /= Dir_LBA then
                                 Walk_ISO_Directory
                                   (D, Child_LBA, Ent.Data_Size,
                                    Full_Name, Depth + 1, Ancestors, Visited, Visits, Cancel,
                                    Pipeline, Items, Item_Count);
                              end if;
                           end;
                        elsif Item_Count < Items'Length then
                           declare
                              It       : PSX.Index.Disc_Item := (others => <>);
                              Start_S  : constant Sector_Index := Sector_Index (Ent.Start_LBA);
                              Span_64  : constant U64 :=
                                (if Ent.Data_Size = 0 then 1
                                 else (U64 (Ent.Data_Size) + 2047) / 2048);
                              End_64   : constant U64 :=
                                U64'Min (U64 (Total_Secs - 1), U64 (Start_S) + Span_64 - 1);
                              Copy_Len : constant Natural :=
                                Natural'Min (Full_Name'Length, PSX.Index.Max_Item_Name);
                           begin
                              It.ID             := Pipeline.Next_ID;
                              Pipeline.Next_ID  := Pipeline.Next_ID + 1;
                              It.Parent_ID      := -1;
                              It.Kind           := PSX.Index.Kind_ISO_File;
                              It.Name_Len       := Copy_Len;
                              for K in 0 .. Copy_Len - 1 loop
                                 It.Name (K + 1) := Full_Name (Full_Name'First + K);
                              end loop;
                              It.Start_Sector   := Start_S;
                              It.End_Sector     := Sector_Index (End_64);
                              It.Byte_Size      := U64 (Ent.Data_Size);
                              It.XA_File_Number := Ent.XA_File_Number;
                              Items (Item_Count) := It;
                              Item_Count         := Item_Count + 1;
                           end;
                        end if;
                     end if;
                  end;
               end loop;
            end if;
         end if;
      end loop;
   end Walk_ISO_Directory;

   procedure Scan_Disc_Concurrent
     (Disc_Path : String;
      Catalog   : out PSX.IO.Index_File.Disc_Catalog;
      Cancel    : Cancel_Token_Access := null;
      Progress  : Progress_Monitor_Access := null;
      Status    : out Status_Code)
   is
      D          : PSX.IO.Disc.Disc_Reader;
      Open_St    : Status_Code;
      Total_Secs : Sector_Count;
      Fmt        : PSX.CD.Sector_Format;
      Sec_Size   : Positive;
      Pipeline   : PSX.Index.Claim_Pipeline;
      type Item_Array_Ptr is access PSX.Index.Disc_Item_Array;
      procedure Free_Items is new Ada.Unchecked_Deallocation
        (PSX.Index.Disc_Item_Array, Item_Array_Ptr);
      Item_Buf   : Item_Array_Ptr := null;
      Item_Count : Natural := 0;
      Chunk_Q    : Chunk_Queue_Pkg.Bounded_Queue;
      Final_St   : Status_Code := Ok;

      function Is_Cancelled return Boolean is
        (Cancel /= null and then Cancel.Is_Cancelled);
   begin
      Catalog.Disc_Path       := To_Unbounded_String (Disc_Path);
      Catalog.Volume_ID       := Null_Unbounded_String;
      Catalog.Total_Sectors   := 0;
      Catalog.Truncated_Items := 0;
      Catalog.Items.Clear;

      PSX.IO.Disc.Open (D, Disc_Path, Open_St);
      if Open_St /= Ok then
         Status := Open_St;
         return;
      end if;

      Total_Secs            := PSX.IO.Disc.Total_Sectors (D);
      Fmt                   := PSX.IO.Disc.Format (D);
      Sec_Size              := PSX.IO.Disc.Sector_Size (D);
      Catalog.Sector_Fmt    := Fmt;
      Catalog.Total_Sectors := Total_Secs;

      if Progress /= null then
         Progress.Reset (U64 (Total_Secs));
      end if;

      PSX.Index.Init_Pipeline (Pipeline);
      Item_Buf := new PSX.Index.Disc_Item_Array (0 .. PSX.Index.Max_Index_Items - 1);

      --  Step 1: Parse ISO-9660 Primary Volume Descriptor at sector 16 (if disc >= 17 sectors)
      if Total_Secs > PSX.CD.ISO9660.PVD_Sector_LBA then
         declare
            Sec_Buf   : PSX.CD.Sector_Buffer;
            Parsed    : PSX.CD.Parsed_Sector;
            PVD       : PSX.CD.ISO9660.PVD_Info;
            PVD_St    : Status_Code;
            Ancestors : Visited_LBA_Stack := (others => 0);
            Visited   : Visited_LBA_Sets.Set;
            Visits    : Natural := 0;
         begin
            PSX.IO.Disc.Read_Sector (D, PSX.CD.ISO9660.PVD_Sector_LBA, Sec_Buf, PVD_St);
            if PVD_St = Ok then
               PSX.CD.Parse_Sector (Sec_Buf, Fmt, Parsed);
               if Parsed.Data_Length >= 2048 then
                  declare
                     User_2048 : Byte_Array (0 .. 2047);
                  begin
                     for I in 0 .. 2047 loop
                        User_2048 (I) := Sec_Buf (Parsed.Data_Offset + I);
                     end loop;
                     PSX.CD.ISO9660.Parse_PVD (User_2048, PVD, PVD_St);
                     if PVD_St = Ok and then PVD.Valid
                       and then U64 (PVD.Root_Dir_LBA) < U64 (Total_Secs)
                     then
                        Catalog.Volume_ID := To_Unbounded_String
                          (Ada.Strings.Fixed.Trim (PVD.Volume_ID, Ada.Strings.Both));
                        Walk_ISO_Directory
                          (D, Sector_Index (PVD.Root_Dir_LBA), PVD.Root_Dir_Size,
                           "", 0, Ancestors, Visited, Visits, Cancel,
                           Pipeline, Item_Buf.all, Item_Count);
                     end if;
                  end;
               end if;
            end if;
         exception
            when Ada.IO_Exceptions.Name_Error
               | Ada.IO_Exceptions.Use_Error
               | Ada.IO_Exceptions.Device_Error
               | Ada.IO_Exceptions.End_Error
               | Ada.IO_Exceptions.Data_Error
               | Ada.IO_Exceptions.Status_Error =>
               --  rationale: corrupt ISO-9660 metadata must not abort raw sector media scanning
               Visited.Clear;
         end;
      end if;

      --  Step 2: Double-buffered asynchronous read-ahead scan of all disc sectors
      declare
         protected Read_Status is
            procedure Set_Error (St : Status_Code);
            function Get_Error return Status_Code;
         private
            Err : Status_Code := Ok;
         end Read_Status;

         protected body Read_Status is
            procedure Set_Error (St : Status_Code) is
            begin
               if Err = Ok and then St /= Ok then
                  Err := St;
               end if;
            end Set_Error;

            function Get_Error return Status_Code is (Err);
         end Read_Status;

         task Reader_Task;
         task body Reader_Task is
            Cur_Sec : Sector_Index := 0;
            Got     : Natural;
            R_St    : Status_Code;
            Want    : Positive;
            Acc     : Boolean;
            Buf     : PSX.IO.Files.Byte_Array_Access := null;
            Ch      : Sector_Chunk;
         begin
            while Cur_Sec < Total_Secs loop
               if Is_Cancelled then
                  Chunk_Q.Abort_All;
                  exit;
               end if;
               exit when Chunk_Q.Is_Aborted;

               Want := Positive'Min (Chunk_Sectors, Total_Secs - Cur_Sec);
               Buf  := new Byte_Array (0 .. Want * Sec_Size - 1);
               PSX.IO.Disc.Read_Sectors_Bulk (D, Cur_Sec, Want, Buf.all, Got, R_St);
               if R_St /= Ok then
                  PSX.IO.Files.Free_Bytes (Buf);
                  Read_Status.Set_Error (R_St);
                  Chunk_Q.Abort_All;
                  exit;
               end if;
               if Got = 0 then
                  PSX.IO.Files.Free_Bytes (Buf);
                  exit;
               end if;

               Ch :=
                 (Start_Sector => Cur_Sec,
                  Count        => Got,
                  Sec_Size     => Sec_Size,
                  Data         => Buf);
               Buf := null;
               Chunk_Q.Push (Ch, Acc);
               if not Acc then
                  PSX.IO.Files.Free_Bytes (Ch.Data);
                  exit;
               end if;

               Cur_Sec := Cur_Sec + Got;
            end loop;
            Chunk_Q.Close;
         exception
            when E : others =>
               PSX.IO.Files.Free_Bytes (Buf);
               Read_Status.Set_Error
                 (PSX.IO.Diag.Classify_Boundary_Exception (E, "Scan_Pipe.Reader_Task"));
               Chunk_Q.Abort_All;
         end Reader_Task;

         Ch      : Sector_Chunk;
         Got_Ch  : Boolean;
         Sec_Raw : Byte_Array (0 .. PSX.CD.Max_Sector_Size - 1) := (others => 0);
         Parsed  : PSX.CD.Parsed_Sector;
      begin
         begin
            loop
               Chunk_Q.Pop (Ch, Got_Ch);
               exit when not Got_Ch;

               if Is_Cancelled then
                  PSX.IO.Files.Free_Bytes (Ch.Data);
                  Chunk_Q.Abort_All;
                  Final_St := Cancelled;
                  exit;
               end if;

               for I in 0 .. Ch.Count - 1 loop
                  if Is_Cancelled then
                     Final_St := Cancelled;
                     exit;
                  end if;

                  declare
                     Base : constant Natural := I * Ch.Sec_Size;
                  begin
                     for B in 0 .. Ch.Sec_Size - 1 loop
                        Sec_Raw (B) := Ch.Data (Base + B);
                     end loop;
                     PSX.CD.Parse_Sector (Sec_Raw, Fmt, Parsed);
                     PSX.Index.Feed_Sector
                       (P             => Pipeline,
                        Sector_Num    => Ch.Start_Sector + I,
                        Parsed        => Parsed,
                        Raw_Sector    => Sec_Raw,
                        Catalog       => Item_Buf.all,
                        Catalog_Count => Item_Count);
                  end;
               end loop;

               PSX.IO.Files.Free_Bytes (Ch.Data);
               if Progress /= null then
                  Progress.Advance (U64 (Ch.Count));
               end if;

               if Final_St = Cancelled then
                  Chunk_Q.Abort_All;
                  exit;
               end if;
            end loop;
         exception
            when E : others =>
               PSX.IO.Files.Free_Bytes (Ch.Data);
               Chunk_Q.Abort_All;
               Final_St := PSX.IO.Diag.Classify_Boundary_Exception (E, "Scan_Pipe.Consumer");
         end;

         if Final_St = Ok and then Read_Status.Get_Error /= Ok then
            Final_St := Read_Status.Get_Error;
         end if;
      end;

      --  Drain any unconsumed chunks after Reader_Task has joined
      declare
         Left_Ch : Sector_Chunk;
         Has_L   : Boolean;
      begin
         loop
            Chunk_Q.Drain_Unconsumed (Left_Ch, Has_L);
            exit when not Has_L;
            PSX.IO.Files.Free_Bytes (Left_Ch.Data);
         end loop;
      end;

      --  Step 3: Index Red Book CD-DA Audio tracks declared in .CUE sheets
      if Final_St = Ok and then PSX.IO.Disc.Track_Count (D) >= 1 then
         for T in 1 .. PSX.IO.Disc.Track_Count (D) loop
            declare
               Trk      : constant PSX.IO.CUE.CUE_Track := PSX.IO.Disc.Get_Track (D, T);
               Trk_Path : constant String := To_String (Trk.Data_File);
               Up_Trk   : constant String := Ada.Characters.Handling.To_Upper (Trk_Path);
            begin
               if Trk.Kind = PSX.IO.CUE.Track_Audio
                 and then Trk_Path'Length > 0
                 and then Ada.Directories.Exists (Trk_Path)
                 and then Item_Count < Item_Buf'Length
               then
                  declare
                     Raw_Bytes : constant U64 := U64 (Ada.Directories.Size (Trk_Path));
                     Skip_B    : constant U64 := U64 (Trk.Start_LBA) * 2352;
                     End_B     : U64 := Raw_Bytes;
                     Aud_Bytes : U64;
                     Aud_Secs  : Natural;
                     It        : PSX.Index.Disc_Item := (others => <>);
                     Label     : constant String :=
                       "CDDA_TRACK_" & Ada.Strings.Fixed.Trim (Positive'Image (Trk.Number), Ada.Strings.Both);
                     Copy_Len  : constant Natural := Natural'Min (Label'Length, PSX.Index.Max_Item_Name);
                  begin
                     for N in 1 .. PSX.IO.Disc.Track_Count (D) loop
                        if N /= T then
                           declare
                              Next_Trk : constant PSX.IO.CUE.CUE_Track := PSX.IO.Disc.Get_Track (D, N);
                              Next_End : U64;
                           begin
                              if Ada.Characters.Handling.To_Upper (To_String (Next_Trk.Data_File)) = Up_Trk
                                and then Next_Trk.Start_LBA > Trk.Start_LBA
                              then
                                 Next_End := U64 (Next_Trk.Start_LBA) * 2352;
                                 if Next_End < End_B then
                                    End_B := Next_End;
                                 end if;
                              end if;
                           end;
                        end if;
                     end loop;

                     Aud_Bytes := (if End_B > Skip_B then End_B - Skip_B else 0);
                     Aud_Secs  :=
                       Natural (U64'Min (U64 (Sector_Index'Last), Aud_Bytes / 2352));
                     if Aud_Secs > 0 then
                        It.ID              := Pipeline.Next_ID;
                        Pipeline.Next_ID   := Pipeline.Next_ID + 1;
                        It.Parent_ID       := -1;
                        It.Kind            := PSX.Index.Kind_Audio_CDDA;
                        It.Name_Len        := Copy_Len;
                        for K in 0 .. Copy_Len - 1 loop
                           It.Name (K + 1) := Label (Label'First + K);
                        end loop;
                        It.Start_Sector    := Trk.Start_LBA;
                        It.End_Sector      :=
                          Sector_Index
                            (U64'Min (U64 (Sector_Index'Last),
                                      U64 (Trk.Start_LBA) + U64 (Aud_Secs) - 1));
                        It.Byte_Size       := Aud_Bytes;
                        It.Sample_Rate     := 44100;
                        It.Channels        := 2;
                        It.Bits_Per_Sample := 16;
                        It.CDDA_Track      := Trk.Number;
                        Item_Buf (Item_Count) := It;
                        Item_Count            := Item_Count + 1;
                     end if;
                  end;
               end if;
            end;
         end loop;
      end if;

      PSX.IO.Disc.Close (D);

      if Final_St = Ok then
         PSX.Index.Flush_Pipeline (Pipeline, Item_Buf.all, Item_Count);
         Catalog.Truncated_Items := Pipeline.Truncated_Count;
         PSX.Index.Link_Hierarchy (Item_Buf.all, Item_Count);

         --  Emit items in hierarchical tree order:
         --  1. Top-level CD-DA audio tracks first (easy access to game music!)
         for I in 0 .. Item_Count - 1 loop
            if Item_Buf (I).Kind = PSX.Index.Kind_Audio_CDDA then
               Catalog.Items.Append (Item_Buf (I));
            end if;
         end loop;

         --  2. ISO files, each immediately followed by its child STR/XA/TIM items
         for I in 0 .. Item_Count - 1 loop
            if Item_Buf (I).Kind = PSX.Index.Kind_ISO_File then
               Catalog.Items.Append (Item_Buf (I));
               for J in 0 .. Item_Count - 1 loop
                  if Item_Buf (J).Kind /= PSX.Index.Kind_ISO_File
                    and then Item_Buf (J).Parent_ID = Integer (Item_Buf (I).ID)
                  then
                     Catalog.Items.Append (Item_Buf (J));
                  end if;
               end loop;
            end if;
         end loop;

         --  3. Any unreferenced media items (not enclosed by an ISO-9660 file)
         for I in 0 .. Item_Count - 1 loop
            if Item_Buf (I).Kind /= PSX.Index.Kind_ISO_File
              and then Item_Buf (I).Kind /= PSX.Index.Kind_Audio_CDDA
              and then Item_Buf (I).Parent_ID < 0
            then
               Catalog.Items.Append (Item_Buf (I));
            end if;
         end loop;

         if Progress /= null then
            Progress.Mark_Done;
         end if;
      end if;

      Free_Items (Item_Buf);
      Status := Final_St;
   exception
      when E : others =>
         Chunk_Q.Abort_All;
         if PSX.IO.Disc.Is_Open (D) then
            PSX.IO.Disc.Close (D);
         end if;
         Free_Items (Item_Buf);
         Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "Scan_Pipe.Scan_Disc_Concurrent");
   end Scan_Disc_Concurrent;

end PSX.Concurrency.Scan_Pipe;
