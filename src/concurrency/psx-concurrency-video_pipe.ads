with PSX.IO.Files;
with PSX.Image;
with PSX.Video;
with PSX.Video.BS;
with PSX.Video.MDEC;
with PSX.Video.Enhance;

package PSX.Concurrency.Video_Pipe is

   --  Input descriptor for one independent intra-frame PS1 MDEC bitstream.
   type Raw_Frame_Job is record
      Seq         : Natural := 0;
      Header      : PSX.Video.BS.BS_Header;
      Width       : PSX.Video.Video_Width  := 320;
      Height      : PSX.Video.Video_Height := 240;
      Q_Matrix    : PSX.Video.Quant_Matrix := PSX.Video.MDEC.Default_Quant_Matrix;
      Chroma_Mode : PSX.Video.Chroma_Upsample_Mode := PSX.Video.Chroma_Nearest;
      Enhance     : PSX.Video.Enhance.Video_Enhance_Options :=
        PSX.Video.Enhance.Default_Video_Enhance;
      Payload     : PSX.IO.Files.Byte_Array_Access := null;
      Payload_Len : Natural := 0;
   end record;

   --  Decoded RGB24 frame emitted strictly in sequence order 0, 1, 2, ...
   type Decoded_Frame is record
      Seq     : Natural := 0;
      Width   : PSX.Image.Image_Dim := 320;
      Height  : PSX.Image.Image_Dim := 240;
      RGB     : PSX.IO.Files.Byte_Array_Access := null;
      Status  : Status_Code := Ok;
   end record;

   --  Producer callback: populate Job (with newly allocated Payload) and set
   --  Has_More := True, or set Has_More := False at EOF.
   type Frame_Producer_Access is access procedure
     (Job      : out Raw_Frame_Job;
      Has_More : out Boolean);

   --  Ordered consumer callback: receives decoded frames strictly in Seq order.
   --  Pipeline frees Frame.RGB immediately after this callback returns.
   type Frame_Consumer_Access is access procedure
     (Frame  : Decoded_Frame;
      Status : out Status_Code);

   --  Execute multi-threaded intra-frame MDEC decoding with N worker tasks
   --  and an ordered writer task. Produces bit-exact identical output for
   --  any Worker_Count >= 1.
   procedure Run_Parallel_Decode
     (Produce      : Frame_Producer_Access;
      Consume      : Frame_Consumer_Access;
      Worker_Count : Positive := 4;
      Cancel       : Cancel_Token_Access := null;
      Progress     : Progress_Monitor_Access := null;
      Frames_Done  : out Natural;
      Status       : out Status_Code);

end PSX.Concurrency.Video_Pipe;
