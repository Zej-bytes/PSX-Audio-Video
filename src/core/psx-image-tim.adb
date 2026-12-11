with PSX.Endian;

package body PSX.Image.TIM
  with SPARK_Mode => On
is
   procedure Parse_Header
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Info         : out TIM_Info;
      Status       : out Status_Code)
   is
      Avail     : constant Natural := Data'Length - Start_Offset;
      Rel       : Natural;
      Magic     : U32;
      Flags     : U32;
      BPP_Bits  : U32;
      BPP       : TIM_BPP;
      Has_CLUT  : Boolean;
      Clut_Bnum : U32;
      Clut_W    : U16;
      Clut_H    : U16;
      Clut_Exp  : U64;
      Img_Bnum  : U32;
      Img_W_HW  : U16;
      Img_H     : U16;
      Img_Exp   : U64;
      Pix_W     : Natural;
   begin
      Info := (others => <>);

      --  Need at least 8-byte TIM header + 12-byte pixel block header
      if Avail < 20 then
         Status := Truncated_Input;
         return;
      end if;

      Magic := PSX.Endian.Read_U32_LE (Data, Start_Offset);
      if Magic /= TIM_Magic then
         Status := Invalid_Header;
         return;
      end if;

      Flags := PSX.Endian.Read_U32_LE (Data, Start_Offset + 4);
      --  Bits 4..31 must be zero in valid PSX TIM files
      if (Flags and 16#FFFF_FFF0#) /= 0 then
         Status := Invalid_Header;
         return;
      end if;

      BPP_Bits := Flags and 16#07#;
      Has_CLUT := (Flags and 16#08#) /= 0;
      case BPP_Bits is
         when 0 => BPP := BPP_4_CLUT;
         when 1 => BPP := BPP_8_CLUT;
         when 2 => BPP := BPP_15_Direct;
         when 3 => BPP := BPP_24_Direct;
         when others =>
            Status := Unsupported_Variant;
            return;
      end case;

      --  4bpp and 8bpp require a CLUT in standard TIM; direct modes shouldn't require one
      Rel := 8;

      Info.BPP      := BPP;
      Info.Has_CLUT := Has_CLUT;

      if Has_CLUT then
         if Avail - Rel < 12 then
            Status := Truncated_Input;
            return;
         end if;
         Clut_Bnum        := PSX.Endian.Read_U32_LE (Data, Start_Offset + Rel);
         Info.CLUT_VRAM_X := PSX.Endian.Read_U16_LE (Data, Start_Offset + Rel + 4);
         Info.CLUT_VRAM_Y := PSX.Endian.Read_U16_LE (Data, Start_Offset + Rel + 6);
         Clut_W           := PSX.Endian.Read_U16_LE (Data, Start_Offset + Rel + 8);
         Clut_H           := PSX.Endian.Read_U16_LE (Data, Start_Offset + Rel + 10);

         if Clut_Bnum < 12 or else Clut_W = 0 or else Clut_H = 0 then
            Status := Invalid_Format;
            return;
         end if;

         Clut_Exp := U64 (Clut_W) * U64 (Clut_H) * 2;
         if Clut_Exp + 12 /= U64 (Clut_Bnum)
           or else Clut_Exp > U64 (Natural'Last)
         then
            Status := Invalid_Format;
            return;
         end if;

         declare
            Clut_Sz : constant Natural := Natural (Clut_Exp);
         begin
            if Clut_Sz > (Avail - Rel) - 12 then
               Status := Invalid_Format;
               return;
            end if;

            Info.CLUT_Width       := Natural (Clut_W);
            Info.CLUT_Height      := Natural (Clut_H);
            Info.CLUT_Data_Offset := Start_Offset + Rel + 12;
            Info.CLUT_Data_Size   := Clut_Sz;
            Rel                   := Rel + 12 + Clut_Sz;
         end;
      end if;

      if Avail - Rel < 12 then
         Status := Truncated_Input;
         return;
      end if;

      Img_Bnum        := PSX.Endian.Read_U32_LE (Data, Start_Offset + Rel);
      Info.Img_VRAM_X := PSX.Endian.Read_U16_LE (Data, Start_Offset + Rel + 4);
      Info.Img_VRAM_Y := PSX.Endian.Read_U16_LE (Data, Start_Offset + Rel + 6);
      Img_W_HW        := PSX.Endian.Read_U16_LE (Data, Start_Offset + Rel + 8);
      Img_H           := PSX.Endian.Read_U16_LE (Data, Start_Offset + Rel + 10);

      if Img_Bnum < 12 or else Img_W_HW = 0 or else Img_H = 0 then
         Status := Invalid_Format;
         return;
      end if;

      if Natural (Img_H) > Max_Image_Dim then
         Status := Invalid_Format;
         return;
      end if;

      case BPP is
         when BPP_4_CLUT =>
            if Natural (Img_W_HW) > Max_Image_Dim / 4 then
               Status := Invalid_Format;
               return;
            end if;
            Pix_W := Natural (Img_W_HW) * 4;
         when BPP_8_CLUT =>
            if Natural (Img_W_HW) > Max_Image_Dim / 2 then
               Status := Invalid_Format;
               return;
            end if;
            Pix_W := Natural (Img_W_HW) * 2;
         when BPP_15_Direct =>
            if Natural (Img_W_HW) > Max_Image_Dim then
               Status := Invalid_Format;
               return;
            end if;
            Pix_W := Natural (Img_W_HW);
         when BPP_24_Direct =>
            --  24bpp stores 3 bytes per pixel; Img_W_HW is in 16-bit halfwords
            --  so bytes per row = Img_W_HW * 2, pixel width = (Img_W_HW * 2) / 3
            if (Natural (Img_W_HW) * 2) < 3
              or else (Natural (Img_W_HW) * 2) / 3 > Max_Image_Dim
            then
               Status := Invalid_Format;
               return;
            end if;
            Pix_W := (Natural (Img_W_HW) * 2) / 3;
      end case;

      Img_Exp := U64 (Img_W_HW) * U64 (Img_H) * 2;
      if Img_Exp + 12 /= U64 (Img_Bnum)
        or else Img_Exp > U64 (Natural'Last)
      then
         Status := Invalid_Format;
         return;
      end if;

      declare
         Img_Sz : constant Natural := Natural (Img_Exp);
      begin
         if Img_Sz > (Avail - Rel) - 12 then
            Status := Invalid_Format;
            return;
         end if;

         Info.Img_Raw_W       := Natural (Img_W_HW);
         Info.Width           := Pix_W;
         Info.Height          := Natural (Img_H);
         Info.Img_Data_Offset := Start_Offset + Rel + 12;
         Info.Img_Data_Size   := Img_Sz;
         Info.Total_Size      := Rel + 12 + Img_Sz;
         Status               := Ok;
      end;
   end Parse_Header;

   procedure Parse_Header_Prefix
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Info         : out TIM_Info;
      Status       : out Status_Code)
   is
      Avail     : constant Natural := Data'Length - Start_Offset;
      Pos       : Natural := Start_Offset;
      Magic     : U32;
      Flags     : U32;
      BPP_Bits  : U32;
      BPP       : TIM_BPP;
      Has_CLUT  : Boolean;
      Clut_Bnum : U32;
      Clut_W    : U16;
      Clut_H    : U16;
      Clut_Exp  : U64;
      Img_Bnum  : U32;
      Img_W_HW  : U16;
      Img_H     : U16;
      Img_Exp   : U64;
      Pix_W     : Natural;
      Tot_U64   : U64;
   begin
      Info := (others => <>);
      if Avail < 20 then
         Status := Truncated_Input;
         return;
      end if;

      Magic := PSX.Endian.Read_U32_LE (Data, Pos);
      if Magic /= TIM_Magic then
         Status := Invalid_Header;
         return;
      end if;

      Flags := PSX.Endian.Read_U32_LE (Data, Pos + 4);
      if (Flags and 16#FFFF_FFF0#) /= 0 then
         Status := Invalid_Header;
         return;
      end if;

      BPP_Bits := Flags and 16#07#;
      Has_CLUT := (Flags and 16#08#) /= 0;
      case BPP_Bits is
         when 0 => BPP := BPP_4_CLUT;
         when 1 => BPP := BPP_8_CLUT;
         when 2 => BPP := BPP_15_Direct;
         when 3 => BPP := BPP_24_Direct;
         when others =>
            Status := Unsupported_Variant;
            return;
      end case;

      --  Strict anti-false-positive rules for disc scanning:
      --  4bpp/8bpp should have CLUT, 15/24bpp should not have CLUT
      if (BPP in BPP_4_CLUT | BPP_8_CLUT and then not Has_CLUT)
        or else (BPP in BPP_15_Direct | BPP_24_Direct and then Has_CLUT)
      then
         Status := Invalid_Format;
         return;
      end if;

      Pos := Pos + 8;
      Info.BPP      := BPP;
      Info.Has_CLUT := Has_CLUT;

      if Has_CLUT then
         if Data'Length - Pos < 12 then
            Status := Truncated_Input;
            return;
         end if;
         Clut_Bnum        := PSX.Endian.Read_U32_LE (Data, Pos);
         Info.CLUT_VRAM_X := PSX.Endian.Read_U16_LE (Data, Pos + 4);
         Info.CLUT_VRAM_Y := PSX.Endian.Read_U16_LE (Data, Pos + 6);
         Clut_W           := PSX.Endian.Read_U16_LE (Data, Pos + 8);
         Clut_H           := PSX.Endian.Read_U16_LE (Data, Pos + 10);

         --  PSX VRAM is 1024x512 halfwords
         if Info.CLUT_VRAM_X >= 1024 or else Info.CLUT_VRAM_Y >= 512
           or else Clut_Bnum < 12
           or else Clut_W = 0 or else Clut_W > 1024
           or else Clut_H = 0 or else Clut_H > 512
         then
            Status := Invalid_Format;
            return;
         end if;

         Clut_Exp := U64 (Clut_W) * U64 (Clut_H) * 2;
         if Clut_Exp + 12 /= U64 (Clut_Bnum)
           or else Clut_Bnum > U32 (Data'Length - Pos)
         then
            Status := Invalid_Format;
            return;
         end if;

         Info.CLUT_Width       := Natural (Clut_W);
         Info.CLUT_Height      := Natural (Clut_H);
         Info.CLUT_Data_Offset := Pos + 12;
         Info.CLUT_Data_Size   := Natural (Clut_Exp);
         Pos                   := Pos + Natural (Clut_Bnum);
      end if;

      if Data'Length - Pos < 12 then
         Status := Truncated_Input;
         return;
      end if;

      Img_Bnum        := PSX.Endian.Read_U32_LE (Data, Pos);
      Info.Img_VRAM_X := PSX.Endian.Read_U16_LE (Data, Pos + 4);
      Info.Img_VRAM_Y := PSX.Endian.Read_U16_LE (Data, Pos + 6);
      Img_W_HW        := PSX.Endian.Read_U16_LE (Data, Pos + 8);
      Img_H           := PSX.Endian.Read_U16_LE (Data, Pos + 10);

      if Info.Img_VRAM_X >= 1024 or else Info.Img_VRAM_Y >= 512
        or else Img_Bnum < 12
        or else Img_W_HW = 0 or else Img_W_HW > 1024
        or else Img_H = 0 or else Img_H > 512
      then
         Status := Invalid_Format;
         return;
      end if;

      case BPP is
         when BPP_4_CLUT    => Pix_W := Natural (Img_W_HW) * 4;
         when BPP_8_CLUT    => Pix_W := Natural (Img_W_HW) * 2;
         when BPP_15_Direct => Pix_W := Natural (Img_W_HW);
         when BPP_24_Direct =>
            if Natural (Img_W_HW) * 2 < 3 then
               Status := Invalid_Format;
               return;
            end if;
            Pix_W := (Natural (Img_W_HW) * 2) / 3;
      end case;

      if Pix_W = 0 or else Pix_W > 1024 then
         Status := Invalid_Format;
         return;
      end if;

      Img_Exp := U64 (Img_W_HW) * U64 (Img_H) * 2;
      if Img_Exp + 12 /= U64 (Img_Bnum) or else Img_Exp > 2_097_152 then
         Status := Invalid_Format;
         return;
      end if;

      Tot_U64 := U64 (Pos - Start_Offset) + U64 (Img_Bnum);
      if Tot_U64 > 2_097_152 then
         Status := Invalid_Format;
         return;
      end if;

      Info.Img_Raw_W       := Natural (Img_W_HW);
      Info.Width           := Pix_W;
      Info.Height          := Natural (Img_H);
      Info.Img_Data_Offset := Pos + 12;
      Info.Img_Data_Size   := Natural (Img_Exp);
      Info.Total_Size      := Natural (Tot_U64);
      Status               := Ok;
   end Parse_Header_Prefix;

   function Lookup_CLUT
     (Data          : Byte_Array;
      Info          : TIM_Info;
      Palette_Index : Natural;
      Color_Index   : Natural;
      Mode          : Alpha_Mode) return RGBA_Pixel
     with Global => null,
          Pre    => Data'First = 0
                    and then (if Info.Has_CLUT then
                                Info.CLUT_Data_Offset <= Data'Length
                                and then Info.CLUT_Data_Size <= Data'Length - Info.CLUT_Data_Offset)
   is
      Pal_Idx : Natural;
      Entry_Idx : U64;
      Byte_Off  : U64;
      Raw_Col   : U16;
   begin
      if not Info.Has_CLUT
        or else Info.CLUT_Width = 0
        or else Info.CLUT_Height = 0
      then
         --  Fallback grayscale if TIM has no embedded CLUT
         declare
            G : constant U8 := U8 (Color_Index mod 256);
         begin
            return (R => G, G => G, B => G, A => 255);
         end;
      end if;

      Pal_Idx := (if Palette_Index < Info.CLUT_Height then Palette_Index else 0);
      if Color_Index >= Info.CLUT_Width then
         return (R => 0, G => 0, B => 0, A => 0);
      end if;

      Entry_Idx := U64 (Pal_Idx) * U64 (Info.CLUT_Width) + U64 (Color_Index);
      Byte_Off  := Entry_Idx * 2;
      if Byte_Off + 2 > U64 (Info.CLUT_Data_Size) then
         return (R => 0, G => 0, B => 0, A => 0);
      end if;

      Raw_Col := PSX.Endian.Read_U16_LE
        (Data, Info.CLUT_Data_Offset + Natural (Byte_Off));
      return Decode_PSX_Color_16 (Raw_Col, Mode);
   end Lookup_CLUT;

   procedure Write_Pixel
     (Pixels : in out Byte_Array;
      Index  : Natural;
      P      : RGBA_Pixel)
     with Global => null,
          Pre    => Pixels'First = 0
                    and then Index <= Pixels'Length / 4 - 1
                    and then Pixels'Length >= 4
   is
      Base : constant Natural := Index * 4;
   begin
      Pixels (Base)     := P.R;
      Pixels (Base + 1) := P.G;
      Pixels (Base + 2) := P.B;
      Pixels (Base + 3) := P.A;
   end Write_Pixel;

   procedure Decode_RGBA
     (Data          : Byte_Array;
      Info          : TIM_Info;
      Palette_Index : Natural;
      Mode          : Alpha_Mode;
      Pixels        : out Byte_Array;
      Status        : out Status_Code)
   is
      Total_Pixels : constant Natural := Info.Width * Info.Height;
      Req_Bytes    : constant Natural := Total_Pixels * 4;
      Row_Bytes    : Natural;
   begin
      Pixels := (others => 0);
      if Pixels'Length < Req_Bytes then
         Status := Buffer_Too_Small;
         return;
      end if;

      if Info.Img_Raw_W = 0 or else Info.Img_Raw_W > Max_Image_Dim * 2 then
         Status := Invalid_Format;
         return;
      end if;
      Row_Bytes := Info.Img_Raw_W * 2;
      if Row_Bytes * Info.Height > Info.Img_Data_Size then
         Status := Truncated_Input;
         return;
      end if;

      pragma Assert (Total_Pixels <= Pixels'Length / 4);
      pragma Assert (Total_Pixels >= 1);

      case Info.BPP is
         when BPP_4_CLUT =>
            for Y in 0 .. Info.Height - 1 loop
               declare
                  Src_Row : constant Natural := Info.Img_Data_Offset + Y * Row_Bytes;
                  Pix_Row : constant Natural := Y * Info.Width;
               begin
                  pragma Assert (Y * Row_Bytes <= Info.Img_Data_Size - Row_Bytes);
                  pragma Assert (Pix_Row <= Total_Pixels - Info.Width);
                  for X_Byte in 0 .. Row_Bytes - 1 loop
                     declare
                        Src_Off : constant Natural := Src_Row + X_Byte;
                        B       : constant U8 := Data (Src_Off);
                        Lo_Nib  : constant Natural := Natural (B and 16#0F#);
                        Hi_Nib  : constant Natural := Natural (Shift_Right (B, 4));
                        Px_X    : constant Natural := X_Byte * 2;
                     begin
                        if Px_X < Info.Width then
                           Write_Pixel
                             (Pixels, Pix_Row + Px_X,
                              Lookup_CLUT (Data, Info, Palette_Index, Lo_Nib, Mode));
                        end if;
                        if Px_X + 1 < Info.Width then
                           Write_Pixel
                             (Pixels, Pix_Row + Px_X + 1,
                              Lookup_CLUT (Data, Info, Palette_Index, Hi_Nib, Mode));
                        end if;
                     end;
                  end loop;
               end;
            end loop;

         when BPP_8_CLUT =>
            for Y in 0 .. Info.Height - 1 loop
               declare
                  Src_Row : constant Natural := Info.Img_Data_Offset + Y * Row_Bytes;
                  Pix_Row : constant Natural := Y * Info.Width;
               begin
                  pragma Assert (Y * Row_Bytes <= Info.Img_Data_Size - Row_Bytes);
                  pragma Assert (Pix_Row <= Total_Pixels - Info.Width);
                  for X in 0 .. Info.Width - 1 loop
                     if X < Row_Bytes then
                        declare
                           Src_Off : constant Natural := Src_Row + X;
                           Idx     : constant Natural := Natural (Data (Src_Off));
                        begin
                           Write_Pixel
                             (Pixels, Pix_Row + X,
                              Lookup_CLUT (Data, Info, Palette_Index, Idx, Mode));
                        end;
                     end if;
                  end loop;
               end;
            end loop;

         when BPP_15_Direct =>
            for Y in 0 .. Info.Height - 1 loop
               declare
                  Src_Row : constant Natural := Info.Img_Data_Offset + Y * Row_Bytes;
                  Pix_Row : constant Natural := Y * Info.Width;
               begin
                  pragma Assert (Y * Row_Bytes <= Info.Img_Data_Size - Row_Bytes);
                  pragma Assert (Pix_Row <= Total_Pixels - Info.Width);
                  for X in 0 .. Info.Width - 1 loop
                     if X * 2 + 1 < Row_Bytes then
                        declare
                           Src_Off : constant Natural := Src_Row + X * 2;
                           Raw_Col : constant U16 := PSX.Endian.Read_U16_LE (Data, Src_Off);
                        begin
                           Write_Pixel
                             (Pixels, Pix_Row + X,
                              Decode_PSX_Color_16 (Raw_Col, Mode));
                        end;
                     end if;
                  end loop;
               end;
            end loop;

         when BPP_24_Direct =>
            for Y in 0 .. Info.Height - 1 loop
               declare
                  Src_Row : constant Natural := Info.Img_Data_Offset + Y * Row_Bytes;
                  Pix_Row : constant Natural := Y * Info.Width;
               begin
                  pragma Assert (Y * Row_Bytes <= Info.Img_Data_Size - Row_Bytes);
                  pragma Assert (Pix_Row <= Total_Pixels - Info.Width);
                  for X in 0 .. Info.Width - 1 loop
                     if X * 3 + 2 < Row_Bytes then
                        declare
                           Src_Off : constant Natural := Src_Row + X * 3;
                           P : constant RGBA_Pixel :=
                             (R => Data (Src_Off),
                              G => Data (Src_Off + 1),
                              B => Data (Src_Off + 2),
                              A => 255);
                        begin
                           Write_Pixel (Pixels, Pix_Row + X, P);
                        end;
                     end if;
                  end loop;
               end;
            end loop;
      end case;

      Status := Ok;
   end Decode_RGBA;

end PSX.Image.TIM;
