package body PSX.Image
  with SPARK_Mode => On
is
   function Decode_PSX_Color_16 (Raw : U16; Mode : Alpha_Mode) return RGBA_Pixel is
      R5       : constant U8      := U8 (Raw and 16#1F#);
      G5       : constant U8      := U8 (Shift_Right (Raw, 5) and 16#1F#);
      B5       : constant U8      := U8 (Shift_Right (Raw, 10) and 16#1F#);
      STP      : constant Boolean := (Raw and 16#8000#) /= 0;
      Is_Black : constant Boolean := (R5 = 0 and then G5 = 0 and then B5 = 0);
      Alpha    : constant U8      :=
        (case Mode is
           when Alpha_Opaque =>
              255,
           when Alpha_PSX_Transparency =>
              (if Is_Black and then not STP then 0
               elsif STP and then not Is_Black then 128
               else 255),
           when Alpha_STP_Only =>
              (if STP then 128 else 255));
   begin
      return
        (R => Expand_5_To_8 (R5),
         G => Expand_5_To_8 (G5),
         B => Expand_5_To_8 (B5),
         A => Alpha);
   end Decode_PSX_Color_16;

end PSX.Image;
