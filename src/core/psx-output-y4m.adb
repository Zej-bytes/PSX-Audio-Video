package body PSX.Output.Y4M
  with SPARK_Mode => On
is
   function Round_Div_I32 (Num : I32; Den : I32) return I32 is
     (if Num >= 0 then (Num + Den / 2) / Den
      else -((-Num + Den / 2) / Den))
     with Global => null,
          Pre    => Den > 0 and then Num > I32'First + Den and then Num < I32'Last - Den,
          Inline;

   procedure Append_Text
     (Out_Buf : in out Byte_Array;
      Pos     : in out Natural;
      Text    : String)
     with Global  => null,
          Depends => (Out_Buf =>+ (Pos, Text),
                      Pos     =>+ Text),
          Pre     => Out_Buf'First = 0
                     and then Text'Length <= Max_Header_Size
                     and then Pos <= Max_Header_Size
                     and then Max_Header_Size - Pos >= Text'Length
                     and then Out_Buf'Length >= Max_Header_Size,
          Post    => Pos = Pos'Old + Text'Length
                     and then Pos <= Max_Header_Size
   is
   begin
      for I in 0 .. Text'Length - 1 loop
         pragma Loop_Invariant (Pos = Pos'Loop_Entry + I);
         Out_Buf (Pos) := U8 (Character'Pos (Text (Text'First + I)));
         Pos := Pos + 1;
      end loop;
   end Append_Text;

   procedure Append_Positive
     (Out_Buf : in out Byte_Array;
      Pos     : in out Natural;
      Value   : Positive)
     with Global  => null,
          Depends => (Out_Buf =>+ (Pos, Value),
                      Pos     =>+ Value),
          Pre     => Out_Buf'First = 0
                     and then Value <= 1_000_000
                     and then Pos <= Max_Header_Size - 7
                     and then Out_Buf'Length >= Max_Header_Size,
          Post    => Pos in Pos'Old + 1 .. Pos'Old + 7
                     and then Pos <= Max_Header_Size
   is
      Digits_Buf : array (0 .. 6) of U8 := (others => 0);
      Count      : Natural := 0;
      Rem_Val    : Natural := Value;
   begin
      while Rem_Val > 0 and then Count < 7 loop
         pragma Loop_Variant (Decreases => Rem_Val);
         Digits_Buf (Count) := U8 (Character'Pos ('0') + (Rem_Val mod 10));
         Rem_Val := Rem_Val / 10;
         Count   := Count + 1;
      end loop;

      pragma Assert (Count in 1 .. 7);
      for I in reverse 0 .. Count - 1 loop
         pragma Loop_Invariant (Pos = Pos'Loop_Entry + (Count - 1 - I));
         Out_Buf (Pos) := Digits_Buf (I);
         Pos := Pos + 1;
      end loop;
   end Append_Positive;

   procedure Format_Stream_Header
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      FPS_Num    : Y4M_FPS_Dim;
      FPS_Den    : Y4M_FPS_Dim;
      Aspect_Num : Y4M_SAR_Dim := 1;
      Aspect_Den : Y4M_SAR_Dim := 1;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural)
   is
      Pos : Natural := 0;
   begin
      Out_Buf := (others => 0);
      --  "YUV4MPEG2 W" (11) + digits(<=7) + " H" (2) + digits(<=7) +
      --  " F" (2) + digits(<=7) + ":" (1) + digits(<=7) +
      --  " Ip A" (5) + digits(<=7) + ":" (1) + digits(<=7) +
      --  " C444 XCOLORRANGE=FULL" (22) + LF (1) <= 87 <= 128
      Append_Text (Out_Buf, Pos, "YUV4MPEG2 W");
      Append_Positive (Out_Buf, Pos, Width);
      Append_Text (Out_Buf, Pos, " H");
      Append_Positive (Out_Buf, Pos, Height);
      Append_Text (Out_Buf, Pos, " F");
      Append_Positive (Out_Buf, Pos, FPS_Num);
      Append_Text (Out_Buf, Pos, ":");
      Append_Positive (Out_Buf, Pos, FPS_Den);
      Append_Text (Out_Buf, Pos, " Ip A");
      Append_Positive (Out_Buf, Pos, Aspect_Num);
      Append_Text (Out_Buf, Pos, ":");
      Append_Positive (Out_Buf, Pos, Aspect_Den);
      Append_Text (Out_Buf, Pos, " C444 XCOLORRANGE=FULL");
      Out_Buf (Pos) := Character'Pos (ASCII.LF);
      Pos := Pos + 1;
      Bytes_Used := Pos;
   end Format_Stream_Header;

   procedure Format_Frame_Header (Out_Buf : out Byte_Array) is
   begin
      Out_Buf := (others => 0);
      Out_Buf (0) := Character'Pos ('F');
      Out_Buf (1) := Character'Pos ('R');
      Out_Buf (2) := Character'Pos ('A');
      Out_Buf (3) := Character'Pos ('M');
      Out_Buf (4) := Character'Pos ('E');
      Out_Buf (5) := Character'Pos (ASCII.LF);
   end Format_Frame_Header;

   procedure Convert_RGB24_To_YCbCr444
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      RGB_In  : Byte_Array;
      YUV_Out : out Byte_Array)
   is
      Pixels : constant Positive := Width * Height;
      Cb_Off : constant Positive := Pixels;
      Cr_Off : constant Positive := Pixels * 2;
   begin
      YUV_Out := (others => 0);
      for P in 0 .. Pixels - 1 loop
         declare
            Src   : constant Natural := P * 3;
            R     : constant I32 := I32 (RGB_In (Src));
            G     : constant I32 := I32 (RGB_In (Src + 1));
            B     : constant I32 := I32 (RGB_In (Src + 2));
            --  Full-range Rec.601 matrix (scale = 1024):
            --    Y  =  0.299*R + 0.587*G + 0.114*B  (306 + 601 + 117 = 1024)
            --    Cb = -0.169*R - 0.331*G + 0.500*B  (-173 - 339 + 512 = 0)
            --    Cr =  0.500*R - 0.419*G - 0.081*B  (512 - 429 - 83 = 0)
            Y_Val  : constant I32 := Round_Div_I32 (306 * R + 601 * G + 117 * B, 1024);
            Cb_Val : constant I32 := 128 + Round_Div_I32 (-173 * R - 339 * G + 512 * B, 1024);
            Cr_Val : constant I32 := 128 + Round_Div_I32 (512 * R - 429 * G - 83 * B, 1024);
         begin
            YUV_Out (P)          := Clamp_U8 (Y_Val);
            YUV_Out (Cb_Off + P) := Clamp_U8 (Cb_Val);
            YUV_Out (Cr_Off + P) := Clamp_U8 (Cr_Val);
         end;
      end loop;
   end Convert_RGB24_To_YCbCr444;

end PSX.Output.Y4M;
