with PSX.IO.Files;
with PSX.Image;
with PSX.Video;
with PSX.Video.BS;
with PSX.Video.MDEC;
with PSX.Video.Enhance;

package PSX.Concurrency.Video_Pipe is

   type Sample_Array_Access is access I16_Array;
   procedure Free_Samples (Ptr : in out Sample_Array_Access);

   --  Input descriptor for one independent intra-frame PS1 MDEC bitstream
   --  plus optional pre-frame interleaved audio PCM samples.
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
      Audio       : Sample_Array_Access := null;
      Audio_Count : Natural := 0;
      Audio_Only  : Boolean := False;
   end record;

   --  Decoded RGB24 frame emitted strictly in sequence order 0, 1, 2, ...
   type Decoded_Frame is record
      Seq              : Natural := 0;
      Width            : PSX.Image.Image_Dim := 320;
      Height           : PSX.Image.Image_Dim := 240;
      RGB              : PSX.IO.Files.Byte_Array_Access := null;
      Audio            : Sample_Array_Access := null;
      Audio_Count      : Natural := 0;
      Audio_Only       : Boolean := False;
      Temporal_Denoise : Boolean := False;
      Status           : Status_Code := Ok;
   end record;

   procedure Free_Job_Buffers (Job : in out Raw_Frame_Job);
   procedure Free_Frame_Buffers (Frame : in out Decoded_Frame);

   --  Caller-owned pipeline context eliminating package globals and output mutexes.
   --  Produce_Frame runs sequentially on caller; Consume_Frame runs sequentially on Writer_Task.
   type Frame_Pipeline_Context is limited interface;

   procedure Produce_Frame
     (Ctx      : in out Frame_Pipeline_Context;
      Job      : out Raw_Frame_Job;
      Has_More : out Boolean;
      Status   : out Status_Code) is abstract;

   procedure Consume_Frame
     (Ctx    : in out Frame_Pipeline_Context;
      Frame  : Decoded_Frame;
      Status : out Status_Code) is abstract;

   --  Run concurrent MDEC video decoding pipeline:
   --    Caller thread (Produce_Frame) -> Input Queue -> N Decode_Workers
   --      -> Reorder_Buffer -> Writer_Task (Consume_Frame strictly in Seq order).
   procedure Run_Parallel_Decode
     (Ctx          : in out Frame_Pipeline_Context'Class;
      Worker_Count : Positive := 4;
      Cancel       : Cancel_Token_Access := null;
      Progress     : Progress_Monitor_Access := null;
      Frames_Done  : out Natural;
      Status       : out Status_Code);

end PSX.Concurrency.Video_Pipe;
