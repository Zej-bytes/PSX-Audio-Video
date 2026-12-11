with PSX.Endian;

package body PSX.Video.STR
  with SPARK_Mode => On
is
   procedure Parse_Sector_Header
     (Sector_Data : Byte_Array;
      Header      : out STR_Sector_Header;
      Status      : out Status_Code)
   is
      Magic      : U32;
      Chunk_Idx  : U16;
      Chunk_Cnt  : U16;
      W_Raw      : U16;
      H_Raw      : U16;
      BS_St      : Status_Code;
   begin
      Header := (others => <>);
      if Sector_Data'Length < STR_Header_Size then
         Status := Truncated_Input;
         return;
      end if;

      Magic := PSX.Endian.Read_U32_LE (Sector_Data, 0);
      if Magic /= STR_Magic_LE then
         Status := Invalid_Header;
         return;
      end if;

      Chunk_Idx := PSX.Endian.Read_U16_LE (Sector_Data, 4);
      Chunk_Cnt := PSX.Endian.Read_U16_LE (Sector_Data, 6);
      if Chunk_Cnt = 0
        or else Natural (Chunk_Cnt) > Max_Chunks_Per_Frame
        or else Chunk_Idx >= Chunk_Cnt
      then
         Status := Invalid_Header;
         return;
      end if;

      W_Raw := PSX.Endian.Read_U16_LE (Sector_Data, 16);
      H_Raw := PSX.Endian.Read_U16_LE (Sector_Data, 18);
      if Natural (W_Raw) < 16 or else Natural (W_Raw) > Max_Video_Width
        or else Natural (H_Raw) < 16 or else Natural (H_Raw) > Max_Video_Height
      then
         Status := Invalid_Header;
         return;
      end if;

      --  Bytes 20..27 are the embedded 8-byte BS header (MDEC codes, 0x3800, Q, Ver)
      PSX.Video.BS.Parse_Header (Sector_Data, 20, Header.BS_Hdr, BS_St);
      if BS_St /= Ok then
         Status := BS_St;
         return;
      end if;

      Header.Chunk_Index  := Natural (Chunk_Idx);
      Header.Chunk_Count  := Positive (Chunk_Cnt);
      Header.Frame_Number := PSX.Endian.Read_U32_LE (Sector_Data, 8);
      Header.Demuxed_Size := PSX.Endian.Read_U32_LE (Sector_Data, 12);
      Header.Width        := Video_Width (W_Raw);
      Header.Height       := Video_Height (H_Raw);
      Status              := Ok;
   end Parse_Sector_Header;

   procedure Reset_Assembler (A : out Frame_Assembler) is
   begin
      A := (others => <>);
   end Reset_Assembler;

   procedure Feed_Sector
     (A              : in out Frame_Assembler;
      Sector_Num     : Sector_Index;
      Sector_Data    : Byte_Array;
      Frame_Buf      : in out Byte_Array;
      Frame_Complete : out Boolean;
      Frame_Len      : out Natural;
      Status         : out Status_Code)
   is
      Hdr         : STR_Sector_Header;
      Payload_Len : Natural;
      Copy_Len    : Natural;
      Dst_Off     : Natural;
   begin
      Frame_Complete := False;
      Frame_Len      := 0;

      if Sector_Data'Length < STR_Header_Size then
         Status := Truncated_Input;
         return;
      end if;

      Parse_Sector_Header (Sector_Data, Hdr, Status);
      if Status /= Ok then
         return;
      end if;

      Payload_Len := Natural'Min (Sector_Data'Length - STR_Header_Size, STR_Chunk_Payload);

      if Hdr.Chunk_Index = 0 then
         A.Active          := True;
         A.Frame_Number    := Hdr.Frame_Number;
         A.Next_Chunk      := 0;
         A.Expected_Chunks := Hdr.Chunk_Count;
         A.Width           := Hdr.Width;
         A.Height          := Hdr.Height;
         A.BS_Hdr          := Hdr.BS_Hdr;
         A.Bytes_Filled    := 0;
         A.First_Sector    := Sector_Num;
      elsif not A.Active
        or else Hdr.Frame_Number /= A.Frame_Number
        or else Hdr.Chunk_Count /= A.Expected_Chunks
        or else Hdr.Chunk_Index /= A.Next_Chunk
        or else A.Next_Chunk >= A.Expected_Chunks
      then
         Reset_Assembler (A);
         Status := Invalid_Format;
         return;
      end if;

      Dst_Off := A.Bytes_Filled;
      if Dst_Off > Frame_Buf'Length or else Frame_Buf'Length - Dst_Off < Payload_Len then
         Reset_Assembler (A);
         Status := Buffer_Too_Small;
         return;
      end if;

      Copy_Len := Payload_Len;
      for I in 0 .. Copy_Len - 1 loop
         Frame_Buf (Dst_Off + I) := Sector_Data (STR_Header_Size + I);
      end loop;

      A.Bytes_Filled := Dst_Off + Copy_Len;
      A.Next_Chunk   := A.Next_Chunk + 1;
      A.Last_Sector  := Sector_Num;

      if A.Next_Chunk = A.Expected_Chunks then
         Frame_Complete := True;
         Frame_Len      := A.Bytes_Filled;
         A.Active       := False;
      end if;

      Status := Ok;
   end Feed_Sector;

end PSX.Video.STR;
