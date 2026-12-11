package PSX.Audio.Enhance
  with SPARK_Mode => On
is
   type Audio_Target_Rate is (Rate_Native, Rate_44100, Rate_48000);

   type Audio_Enhance_Options is record
      DC_Remove   : Boolean           := False;
      Dither      : Boolean           := False;
      Target_Rate : Audio_Target_Rate := Rate_Native;
   end record;

   Default_Audio_Enhance : constant Audio_Enhance_Options := (others => <>);

   Fade_Frame_Count : constant Positive := 64;

   function Is_Enabled (Opts : Audio_Enhance_Options) return Boolean is
     (Opts.DC_Remove
      or else Opts.Target_Rate /= Rate_Native)
     with Global  => null,
          Depends => (Is_Enabled'Result => Opts);

   function Effective_Sample_Rate
     (Src_Rate : Sample_Rate_Hz;
      Target   : Audio_Target_Rate) return Sample_Rate_Hz is
     (case Target is
        when Rate_Native => Src_Rate,
        when Rate_44100  => 44100,
        when Rate_48000  => 48000)
     with Global  => null,
          Depends => (Effective_Sample_Rate'Result => (Src_Rate, Target)),
          Contract_Cases =>
            (Target = Rate_Native => Effective_Sample_Rate'Result = Src_Rate,
             Target = Rate_44100  => Effective_Sample_Rate'Result = 44100,
             Target = Rate_48000  => Effective_Sample_Rate'Result = 48000);

   --  Safe upper bound on output samples emitted by Process_Chunk for In_Samples
   --  interleaved PCM samples (mono or stereo).
   function Max_Output_Samples
     (In_Samples : Natural;
      Src_Rate   : Sample_Rate_Hz;
      Dst_Rate   : Sample_Rate_Hz;
      Channels   : Channel_Count) return Natural
     with Global  => null,
          Depends => (Max_Output_Samples'Result => (In_Samples, Src_Rate, Dst_Rate, Channels));

   --  Safe upper bound on output samples emitted by Flush_Processor.
   function Max_Flush_Samples
     (Src_Rate : Sample_Rate_Hz;
      Dst_Rate : Sample_Rate_Hz;
      Channels : Channel_Count) return Natural
     with Global  => null,
          Depends => (Max_Flush_Samples'Result => (Src_Rate, Dst_Rate, Channels));

   type Hist_Window is array (0 .. 7) of I16;
   type AA_Window   is array (0 .. 32) of I16;

   Max_DC_Scaled : constant I64 := 32768 * 65536;
   subtype DC_In_Sample    is I64 range -32768 .. 32767;
   subtype DC_Out_Scaled   is I64 range -Max_DC_Scaled .. Max_DC_Scaled;
   subtype Dither_Uniform  is I32 range -8192 .. 8191;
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
      --  Stage 2a: 33-tap symmetric anti-aliasing pre-filter (used when Dst_Rate < Src_Rate)
      AA_Hist_L      : AA_Window             := (others => 0);
      AA_Hist_R      : AA_Window             := (others => 0);
      AA_Last_L      : I16                   := 0;
      AA_Last_R      : I16                   := 0;
      AA_Frames_Seen : Natural               := 0;
      --  Stage 2b: Lanczos-4 8-tap windowed-sinc streaming resampler
      Hist_L         : Hist_Window           := (others => 0);
      Hist_R         : Hist_Window           := (others => 0);
      Last_L         : I16                   := 0;
      Last_R         : I16                   := 0;
      In_Frames_Seen : Natural               := 0;
      Phase_Num      : Resampler_Phase       := 0;
      --  Stage 3: Deterministic shifted-LCG HP-TPDF dither state (Q14, 1 LSB = 16384)
      Dither_RNG_L   : U32                   := 16#243F_6A88#;
      Dither_RNG_R   : U32                   := 16#85A3_08D3#;
      Dither_Prev_L  : Dither_Uniform        := 0;
      Dither_Prev_R  : Dither_Uniform        := 0;
   end record;

   procedure Init_Processor
     (State    : out Audio_Processor_State;
      Src_Rate : Sample_Rate_Hz;
      Channels : Channel_Count;
      Opts     : Audio_Enhance_Options)
     with Global  => null,
          Depends => (State => (Src_Rate, Channels, Opts)),
          Post    => State.Src_Rate = Src_Rate
                     and then State.Channels = Channels
                     and then State.Opts = Opts;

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
     with Global  => null,
          Depends => (State     =>+ (In_PCM, In_Count, Out_PCM),
                      Out_PCM   => (State, In_PCM, In_Count, Out_PCM),
                      Out_Count => (State, In_PCM, In_Count, Out_PCM),
                      Status    => (State, In_PCM, In_Count, Out_PCM)),
          Pre     => In_PCM'First = 0
                     and then Out_PCM'First = 0
                     and then In_Count <= In_PCM'Length,
          Post    => Out_Count <= Out_PCM'Length;

   --  Drain the 4-frame resampler lookahead window at end-of-stream.
   procedure Flush_Processor
     (State     : in out Audio_Processor_State;
      Out_PCM   : out I16_Array;
      Out_Count : out Natural;
      Status    : out Status_Code)
     with Global  => null,
          Depends => (State     =>+ Out_PCM,
                      Out_PCM   => (State, Out_PCM),
                      Out_Count => (State, Out_PCM),
                      Status    => (State, Out_PCM)),
          Pre     => Out_PCM'First = 0,
          Post    => Out_Count <= Out_PCM'Length;

   --  Apply a smooth tail micro-fade-out over the last min(Fade_Frame_Count, frames)
   --  sample frames in PCM (0 .. Sample_Count - 1) to prevent end-of-stream clicks.
   procedure Apply_Fade_Out
     (PCM          : in out I16_Array;
      Sample_Count : Natural;
      Channels     : Channel_Count)
     with Global  => null,
          Depends => (PCM =>+ (Sample_Count, Channels)),
          Pre     => PCM'First = 0
                     and then Sample_Count <= PCM'Length;

end PSX.Audio.Enhance;