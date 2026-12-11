with PSX.Image;

package PSX.Output.Y4M
  with SPARK_Mode => On
is
   --  YUV4MPEG2 (.y4m) uncompressed planar 4:4:4 archival video formatter.
   --  Feeds directly into x265, SVT-AV1, FFmpeg, mpv, or VMAF pipelines without
   --  generational loss or chroma re-subsampling.
   Max_Header_Size   : constant := 128;
   Frame_Header_Size : constant := 6; -- "FRAME" & ASCII.LF

   subtype Y4M_FPS_Dim is Positive range 1 .. 1_000_000;
   subtype Y4M_SAR_Dim is Positive range 1 .. 10_000;

   function Frame_Payload_Bytes
     (Width  : PSX.Image.Image_Dim;
      Height : PSX.Image.Image_Dim) return Positive is
     (Width * Height * 3)
     with Global  => null,
          Depends => (Frame_Payload_Bytes'Result => (Width, Height));

   --  Format a standard YUV4MPEG2 stream header:
   --    "YUV4MPEG2 W<w> H<h> F<num>:<den> Ip A<an>:<ad> C444 XCOLORRANGE=FULL\n"
   procedure Format_Stream_Header
     (Width      : PSX.Image.Image_Dim;
      Height     : PSX.Image.Image_Dim;
      FPS_Num    : Y4M_FPS_Dim;
      FPS_Den    : Y4M_FPS_Dim;
      Aspect_Num : Y4M_SAR_Dim := 1;
      Aspect_Den : Y4M_SAR_Dim := 1;
      Out_Buf    : out Byte_Array;
      Bytes_Used : out Natural)
     with Global  => null,
          Depends => (Out_Buf    => (Width, Height, FPS_Num, FPS_Den, Aspect_Num, Aspect_Den, Out_Buf),
                      Bytes_Used => (Width, Height, FPS_Num, FPS_Den, Aspect_Num, Aspect_Den)),
          Pre     => Out_Buf'First = 0
                     and then Out_Buf'Length >= Max_Header_Size,
          Post    => Bytes_Used in 1 .. Max_Header_Size
                     and then Bytes_Used <= Out_Buf'Length;

   --  Write the 6-byte "FRAME\n" record delimiter into Out_Buf (0 .. 5).
   procedure Format_Frame_Header (Out_Buf : out Byte_Array)
     with Global  => null,
          Depends => (Out_Buf => Out_Buf),
          Pre     => Out_Buf'First = 0
                     and then Out_Buf'Length >= Frame_Header_Size;

   --  Convert packed RGB24 into planar full-range Rec.601 YCbCr 4:4:4
   --  (Y plane, Cb plane +128, Cr plane +128). Exact zero-chroma on R = G = B.
   procedure Convert_RGB24_To_YCbCr444
     (Width   : PSX.Image.Image_Dim;
      Height  : PSX.Image.Image_Dim;
      RGB_In  : Byte_Array;
      YUV_Out : out Byte_Array)
     with Global  => null,
          Depends => (YUV_Out => (Width, Height, RGB_In, YUV_Out)),
          Pre     => RGB_In'First = 0
                     and then YUV_Out'First = 0
                     and then RGB_In'Length >= Width * Height * 3
                     and then YUV_Out'Length >= Width * Height * 3;

end PSX.Output.Y4M;
