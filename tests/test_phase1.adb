with AUnit.Assertions; use AUnit.Assertions;
with AUnit.Test_Caller;
with Ada.Directories;
with Ada.Streams.Stream_IO;
with Ada.Text_IO;
with Interfaces; use Interfaces;
with PSX; use PSX;
with PSX.Endian;
with PSX.Bitstream;
with PSX.CD;
with PSX.IO.Disc;
with PSX.IO.Files;
with PSX.Concurrency.Ring_Buffer;
with PSX.Concurrency.Reorder;

package body Test_Phase1 is

   package Caller is new AUnit.Test_Caller (Fixture);
   use type PSX.IO.Files.Byte_Array_Access;

   procedure Test_Endian (T : in out Fixture) is
      pragma Unreferenced (T);
      Buf : Byte_Array (0 .. 7) := (others => 0);
   begin
      PSX.Endian.Write_U16_LE (Buf, 0, 16#ABCD#);
      Assert (Buf (0) = 16#CD# and then Buf (1) = 16#AB#, "Write_U16_LE failed");
      Assert (PSX.Endian.Read_U16_LE (Buf, 0) = 16#ABCD#, "Read_U16_LE failed");
      Assert (PSX.Endian.Read_U16_BE (Buf, 0) = 16#CDAB#, "Read_U16_BE failed");

      PSX.Endian.Write_U16_LE (Buf, 0, 16#FFFF#);
      Assert (PSX.Endian.Read_I16_LE (Buf, 0) = -1, "Read_I16_LE -1 failed");
      PSX.Endian.Write_U16_LE (Buf, 0, 16#8000#);
      Assert (PSX.Endian.Read_I16_LE (Buf, 0) = -32768, "Read_I16_LE min failed");

      PSX.Endian.Write_U32_LE (Buf, 2, 16#1234_5678#);
      Assert (PSX.Endian.Read_U32_LE (Buf, 2) = 16#1234_5678#, "U32_LE roundtrip failed");
      PSX.Endian.Write_U32_BE (Buf, 2, 16#89AB_CDEF#);
      Assert (PSX.Endian.Read_U32_BE (Buf, 2) = 16#89AB_CDEF#, "U32_BE roundtrip failed");
   end Test_Endian;

   procedure Test_Bitstream (T : in out Fixture) is
      pragma Unreferenced (T);
      --  Word0 (LE) = 0xA5C3 -> bytes C3, A5 -> bits 1010_0101_1100_0011
      --  Word1 (LE) = 0xFF01 -> bytes 01, FF -> bits 1111_1111_0000_0001
      Data : constant Byte_Array (0 .. 3) := (16#C3#, 16#A5#, 16#01#, 16#FF#);
      R    : PSX.Bitstream.Reader;
      V    : U32;
      SV   : I32;
      St   : Status_Code;
   begin
      PSX.Bitstream.Init (R, PSX.Bitstream.Word16_LE_MSB_First);
      PSX.Bitstream.Peek_Bits (R, Data, 4, V, St);
      Assert (St = Ok and then V = 2#1010#, "Peek top 4 bits failed");

      PSX.Bitstream.Read_Bits (R, Data, 8, V, St);
      Assert (St = Ok and then V = 16#A5#, "Read 8 bits failed");

      PSX.Bitstream.Skip_Bits (R, Data, 4, St);
      Assert (St = Ok, "Skip 4 bits failed");

      PSX.Bitstream.Read_Bits (R, Data, 4, V, St);
      Assert (St = Ok and then V = 2#0011#, "Read low nibble failed");

      --  Next 8 bits are 1111_1111 = -1 as 8-bit signed
      PSX.Bitstream.Read_Signed_Bits (R, Data, 8, SV, St);
      Assert (St = Ok and then SV = -1, "Read_Signed_Bits -1 failed");

      PSX.Bitstream.Read_Bits (R, Data, 8, V, St);
      Assert (St = Ok and then V = 1, "Read final byte failed");

      --  Past end must return Truncated_Input cleanly
      PSX.Bitstream.Read_Bits (R, Data, 1, V, St);
      Assert (St = Truncated_Input, "Expected Truncated_Input at EOF");
   end Test_Bitstream;

   procedure Test_CD_Sector (T : in out Fixture) is
      pragma Unreferenced (T);
      Raw : PSX.CD.Sector_Buffer := (others => 0);
      Res : PSX.CD.Parsed_Sector;
   begin
      --  Build valid Mode 2 Form 2 XA Audio sector (2352 bytes)
      Raw (0) := 16#00#;
      for I in 1 .. 10 loop
         Raw (I) := 16#FF#;
      end loop;
      Raw (11) := 16#00#;
      Raw (12) := 16#00#; -- Min 00
      Raw (13) := 16#02#; -- Sec 02
      Raw (14) := 16#10#; -- Frame 10 (BCD 10 -> 10)
      Raw (15) := 16#02#; -- Mode 2

      --  XA Subheader duplicated at 16..19 and 20..23
      --  File=1, Channel=3, Submode=0x64 (RT+Form2+Audio), Coding=0x01 (Stereo, 37800, 4bit)
      Raw (16) := 1; Raw (17) := 3; Raw (18) := 16#64#; Raw (19) := 16#01#;
      Raw (20) := 1; Raw (21) := 3; Raw (22) := 16#64#; Raw (23) := 16#01#;

      PSX.CD.Parse_Sector (Raw, PSX.CD.Fmt_Raw_2352, Res);
      Assert (Res.Has_Sync, "Expected CD sync");
      Assert (Res.MSF.Minute = 0 and then Res.MSF.Second = 2 and then Res.MSF.Frame = 10,
              "MSF BCD mismatch");
      Assert (PSX.CD.MSF_To_LBA (Res.MSF) = 10, "MSF_To_LBA mismatch");
      Assert (PSX.CD.Is_XA_Audio (Res), "Expected XA audio sector");
      Assert (Res.Subheader.File_Number = 1 and then Res.Subheader.Channel = 3,
              "XA file/channel mismatch");
      Assert (Res.Subheader.Coding.Stereo and then not Res.Subheader.Coding.Half_Sample_Rate,
              "XA coding flags mismatch");
      Assert (Res.Data_Offset = 24 and then Res.Data_Length = 2324,
              "Form 2 data slice mismatch");
   end Test_CD_Sector;

   procedure Test_Disc_And_CUE (T : in out Fixture) is
      pragma Unreferenced (T);
      Bin_Path : constant String := "obj/test_phase1.bin";
      Cue_Path : constant String := "obj/test_phase1.cue";
      F        : Ada.Streams.Stream_IO.File_Type;
      CF       : Ada.Text_IO.File_Type;
      D        : PSX.IO.Disc.Disc_Reader;
      Buf      : PSX.CD.Sector_Buffer;
      Bulk     : Byte_Array (0 .. 2352 * 4 - 1);
      Got      : Natural;
      St       : Status_Code;
   begin
      --  Write 4 raw 2352-byte sectors
      Ada.Streams.Stream_IO.Create (F, Ada.Streams.Stream_IO.Out_File, Bin_Path);
      for S in 0 .. 3 loop
         declare
            Sec : Ada.Streams.Stream_Element_Array (1 .. 2352) := (others => 0);
         begin
            Sec (1) := 16#00#;
            for I in 2 .. 11 loop
               Sec (Ada.Streams.Stream_Element_Offset (I)) := 16#FF#;
            end loop;
            Sec (12) := 16#00#;
            Sec (16) := 2; -- Mode 2
            Sec (25) := Ada.Streams.Stream_Element (16#A0# + S);
            Ada.Streams.Stream_IO.Write (F, Sec);
         end;
      end loop;
      Ada.Streams.Stream_IO.Close (F);

      Ada.Text_IO.Create (CF, Ada.Text_IO.Out_File, Cue_Path);
      Ada.Text_IO.Put_Line (CF, "FILE ""test_phase1.bin"" BINARY");
      Ada.Text_IO.Put_Line (CF, "  TRACK 01 MODE2/2352");
      Ada.Text_IO.Put_Line (CF, "    INDEX 01 00:00:00");
      Ada.Text_IO.Close (CF);

      --  Open via CUE
      PSX.IO.Disc.Open (D, Cue_Path, St);
      Assert (St = Ok, "Open CUE failed");
      Assert (PSX.IO.Disc.Total_Sectors (D) = 4, "Total sectors mismatch");
      Assert (PSX.IO.Disc.Sector_Size (D) = 2352, "Sector size mismatch");

      PSX.IO.Disc.Read_Sector (D, 2, Buf, St);
      Assert (St = Ok and then Buf (24) = 16#A2#, "Read_Sector 2 mismatch");

      PSX.IO.Disc.Read_Sectors_Bulk (D, 0, 4, Bulk, Got, St);
      Assert (St = Ok and then Got = 4 and then Bulk (2352 * 3 + 24) = 16#A3#,
              "Read_Sectors_Bulk mismatch");

      PSX.IO.Disc.Close (D);

      --  Also test auto-detection directly on .bin
      PSX.IO.Disc.Open (D, Bin_Path, St);
      Assert (St = Ok and then PSX.IO.Disc.Sector_Size (D) = 2352,
              "Auto-detect raw 2352 failed");
      PSX.IO.Disc.Close (D);

      if Ada.Directories.Exists (Bin_Path) then
         Ada.Directories.Delete_File (Bin_Path);
      end if;
      if Ada.Directories.Exists (Cue_Path) then
         Ada.Directories.Delete_File (Cue_Path);
      end if;
   end Test_Disc_And_CUE;

   procedure Test_IO_Files_Zero_Byte (T : in out Fixture) is
      pragma Unreferenced (T);
      Empty_Path : constant String := "obj/test_empty_file.bin";
      EF         : Ada.Streams.Stream_IO.File_Type;
      Data       : PSX.IO.Files.Byte_Array_Access := null;
      St         : Status_Code := Ok;
   begin
      Ada.Streams.Stream_IO.Create (EF, Ada.Streams.Stream_IO.Out_File, Empty_Path);
      Ada.Streams.Stream_IO.Close (EF);

      PSX.IO.Files.Read_Entire_File (Empty_Path, Data, St);
      Assert (St = Truncated_Input, "Zero-byte Read_Entire_File must return Truncated_Input");
      Assert (Data = null, "Zero-byte Read_Entire_File must leave Data = null");

      if Ada.Directories.Exists (Empty_Path) then
         Ada.Directories.Delete_File (Empty_Path);
      end if;
   end Test_IO_Files_Zero_Byte;

   procedure Test_Concurrency_Pipelines (T : in out Fixture) is
      pragma Unreferenced (T);
      type Work_Item is record
         Seq   : Natural := 0;
         Value : Natural := 0;
      end record;

      Null_Work_Item : constant Work_Item := (0, 0);

      package Work_Queue is new PSX.Concurrency.Ring_Buffer
        (Element_Type => Work_Item,
         Null_Element => Null_Work_Item,
         Capacity     => 16);
      package Out_Reorder is new PSX.Concurrency.Reorder
        (Element_Type => Natural,
         Null_Element => 0,
         Window_Size  => 32);

      Total_Items : constant Natural := 200;
      In_Q        : Work_Queue.Bounded_Queue;
      Reord       : Out_Reorder.Reorder_Buffer;
      Checked_Cnt : Natural := 0;
      Order_Ok    : Boolean := True;

      task type Worker;
      task body Worker is
         Item : Work_Item;
         Got  : Boolean;
      begin
         loop
            In_Q.Pop (Item, Got);
            exit when not Got;
            --  Simulate variable work across tasks and emit out-of-order
            Reord.Put (Item.Seq, Item.Value * 3 + 7);
         end loop;
      end Worker;

      task Consumer;
      task body Consumer is
         Seq  : Natural;
         Val  : Natural;
         Got  : Boolean;
         Exp  : Natural := 0;
      begin
         loop
            Reord.Take_Next (Seq, Val, Got);
            exit when not Got;
            if Seq /= Exp or else Val /= Exp * 3 + 7 then
               Order_Ok := False;
            end if;
            Exp         := Exp + 1;
            Checked_Cnt := Checked_Cnt + 1;
         end loop;
      end Consumer;

      Workers : array (1 .. 4) of Worker;
      pragma Unreferenced (Workers);
      Acc : Boolean;
   begin
      --  Producer feeds 200 items with credit control
      for I in 0 .. Total_Items - 1 loop
         Reord.Acquire_Credit (Acc);
         Assert (Acc, "Acquire_Credit unexpectedly rejected");
         In_Q.Push ((Seq => I, Value => I), Acc);
         Assert (Acc, "In_Q.Push unexpectedly rejected");
      end loop;
      In_Q.Close;
      Reord.Close;

      --  Wait until Consumer finishes draining via inner block scoping
      --  (Actually check after explicit cancellation test in a nested block.)
      while Checked_Cnt < Total_Items loop
         delay 0.001;
      end loop;
      Assert (Order_Ok and then Checked_Cnt = Total_Items,
              "Reorder pipeline out-of-order or incomplete");

      --  Verify immediate Abort_All wakes blocked consumer cleanly
      declare
         Q2 : Work_Queue.Bounded_Queue;
         Got_After_Abort : Boolean := True;
         task Blocked_Pop;
         task body Blocked_Pop is
            Dummy : Work_Item;
         begin
            Q2.Pop (Dummy, Got_After_Abort);
         end Blocked_Pop;
      begin
         delay 0.01;
         Q2.Abort_All;
      end;
   end Test_Concurrency_Pipelines;

   function Suite return AUnit.Test_Suites.Access_Test_Suite is
      Ret : constant AUnit.Test_Suites.Access_Test_Suite :=
        AUnit.Test_Suites.New_Suite;
   begin
      Ret.Add_Test (Caller.Create ("PSX.Endian", Test_Endian'Access));
      Ret.Add_Test (Caller.Create ("PSX.Bitstream", Test_Bitstream'Access));
      Ret.Add_Test (Caller.Create ("PSX.CD Sector Parser", Test_CD_Sector'Access));
      Ret.Add_Test (Caller.Create ("PSX.IO.Disc & CUE", Test_Disc_And_CUE'Access));
      Ret.Add_Test (Caller.Create ("PSX.IO.Files Zero-Byte Guard", Test_IO_Files_Zero_Byte'Access));
      Ret.Add_Test (Caller.Create ("PSX.Concurrency Ring/Reorder", Test_Concurrency_Pipelines'Access));
      return Ret;
   end Suite;

end Test_Phase1;
