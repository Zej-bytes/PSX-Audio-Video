package PSX.Audio.Enhance
  with SPARK_Mode => On
is
   type Audio_Target_Rate is (Rate_Native, Rate_44100, Rate_48000);

   type Audio_Enhance_Options is record
      DC_Remove   : Boolean           := False;
      Target_Rate : Audio_Target_Rate := Rate_Native;
   end record;

   Default_Audio_Enhance : constant Audio_Enhance_Options := (others => <>);

   Fade_Frame_Count : constant Positive := 64;

   function Is_Enabled (Opts : Audio_Enhance_Options) return Boolean is
     (Opts.DC_Remove or else Opts.Target_Rate /= Rate_Native)
     with Global => null;

   function Effective_Sample_Rate
     (Src_Rate : Sample_Rate_Hz;
      Target   : Audio_Target_Rate) return Sample_Rate_Hz is
     (case Target is
        when Rate_Native => Src_Rate,
        when Rate_44100  => 44100,
        when Rate_48000  => 48000)
     with Global => null;

   --  Safe upper bound on output samples emitted by Process_Chunk for In_Samples
   --  interleaved PCM samples (mono or stereo).
   function Max_Output_Samples
     (In_Samples : Natural;
      Src_Rate   : Sample_Rate_Hz;
      Dst_Rate   : Sample_Rate_Hz;
      Channels   : Channel_Count) return Natural
     with Global => null;

   --  Safe upper bound on output samples emitted by Flush_Processor.
   function Max_Flush_Samples
     (Src_Rate : Sample_Rate_Hz;
      Dst_Rate : Sample_Rate_Hz;
      Channels : Channel_Count) return Natural
     with Global => null;

   type Hist_Window is array (0 .. 7) of I16;

   Max_DC_Scaled : constant I64 := 32768 * 65536;
   subtype DC_In_Sample    is I64 range -32768 .. 32767;
   subtype DC_Out_Scaled   is I64 range -Max_DC_Scaled .. Max_DC_Scaled;
   subtype Resampler_Phase is U64 range 0 .. U64 (Sample_Rate_Hz'Last) * 2;

   --  Caller-owned streaming state (100% re-entrant, Global => null, SPARK pure).
   type Audio_Processor_State is record
      Opts           : Audio_Enhance_Options := Default_Audio_Enhance;
      Src_Rate       : Sample_Rate_Hz        := 37800;
      Dst_Rate       : Sample_Rate_Hz        := 37800;
      Channels       : Channel_Count         := 2;
      --  Stage 1: 1-pole DC blocker (scaled by 32768) + start micro-fade counter
      DC_Prev_In_L   : DC_In_Sample          := 0;
      DC_Prev_In_R   : DC_In_Sample          := 0;
      DC_Prev_Out_L  : DC_Out_Scaled         := 0;
      DC_Prev_Out_R  : DC_Out_Scaled         := 0;
      Fade_In_Pos    : Natural               := 0;
      --  Stage 2: Lanczos-4 8-tap windowed-sinc streaming resampler
      Hist_L         : Hist_Window           := (others => 0);
      Hist_R         : Hist_Window           := (others => 0);
      Last_L         : I16                   := 0;
      Last_R         : I16                   := 0;
      In_Frames_Seen : Natural               := 0;
      Phase_Num      : Resampler_Phase       := 0;
   end record;

   procedure Init_Processor
     (State    : out Audio_Processor_State;
      Src_Rate : Sample_Rate_Hz;
      Channels : Channel_Count;
      Opts     : Audio_Enhance_Options)
     with Global => null;

   --  Stream a chunk of interleaved PCM16 samples through enabled stages
   --  (DC-offset removal + start micro-fade -> Lanczos-4 windowed-sinc resampler).
   --  Produces bit-exact identical output regardless of chunk boundaries.
   procedure Process_Chunk
     (State       : in out Audio_Processor_State;
      In_PCM      : I16_Array;
      In_Count    : Natural;
      Out_PCM     : out I16_Array;
      Out_Count   : out Natural;
      Status      : out Status_Code)
     with Global => null,
          Pre    => In_PCM'First = 0
                    and then Out_PCM'First = 0
                    and then In_Count <= In_PCM'Length,
          Post   => Out_Count <= Out_PCM'Length;

   --  Drain the 4-frame resampler lookahead window at end-of-stream.
   procedure Flush_Processor
     (State     : in out Audio_Processor_State;
      Out_PCM   : out I16_Array;
      Out_Count : out Natural;
      Status    : out Status_Code)
     with Global => null,
          Pre    => Out_PCM'First = 0,
          Post   => Out_Count <= Out_PCM'Length;

   --  Apply a smooth tail micro-fade-out over the last min(Fade_Frame_Count, frames)
   --  sample frames in PCM (0 .. Sample_Count - 1) to prevent end-of-stream clicks.
   procedure Apply_Fade_Out
     (PCM          : in out I16_Array;
      Sample_Count : Natural;
      Channels     : Channel_Count)
     with Global => null,
          Pre    => PCM'First = 0
                    and then Sample_Count <= PCM'Length;

end PSX.Audio.Enhance;