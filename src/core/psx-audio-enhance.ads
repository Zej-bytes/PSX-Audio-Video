package PSX.Audio.Enhance
  with SPARK_Mode => On
is
   type Audio_Target_Rate is (Rate_Native, Rate_44100, Rate_48000);

   type Audio_Enhance_Options is record
      DC_Remove    : Boolean           := False;
      Dither       : Boolean           := False;
      Target_Rate  : Audio_Target_Rate := Rate_Native;
      De_Emphasis  : Boolean           := False;
      PS1_Gaussian : Boolean           := False;
      Noise_Shape  : Boolean           := False;
      True_Peak    : Boolean           := False;
      Normalize    : Boolean           := False;
      Bits_24      : Boolean           := False;
   end record;

   Default_Audio_Enhance : constant Audio_Enhance_Options := (others => <>);

   Fade_Frame_Count : constant Positive := 64;

   subtype Gain_Scale_Q14 is I32 range 4_096 .. 65_536;
   Unity_Gain_Q14 : constant Gain_Scale_Q14 := 16_384;

   --  Returns True whenever at least one signal-altering DSP stage or 24-bit output
   --  is requested. Dither / Noise_Shape alone keep untouched 16-bit audio bit-exact.
   function Is_Enabled (Opts : Audio_Enhance_Options) return Boolean is
     (Opts.DC_Remove
      or else Opts.Target_Rate /= Rate_Native
      or else Opts.De_Emphasis
      or else Opts.PS1_Gaussian
      or else Opts.True_Peak
      or else Opts.Normalize
      or else Opts.Bits_24)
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

   --  Safe upper bound on output samples emitted by Process_Chunk / Process_Chunk_24
   --  for In_Samples interleaved PCM samples (mono or stereo).
   function Max_Output_Samples
     (In_Samples : Natural;
      Src_Rate   : Sample_Rate_Hz;
      Dst_Rate   : Sample_Rate_Hz;
      Channels   : Channel_Count) return Natural
     with Global  => null,
          Depends => (Max_Output_Samples'Result => (In_Samples, Src_Rate, Dst_Rate, Channels));

   --  Safe upper bound on output samples emitted by Flush_Processor / Flush_Processor_24.
   function Max_Flush_Samples
     (Src_Rate : Sample_Rate_Hz;
      Dst_Rate : Sample_Rate_Hz;
      Channels : Channel_Count) return Natural
     with Global  => null,
          Depends => (Max_Flush_Samples'Result => (Src_Rate, Dst_Rate, Channels));

   type Hist_Window  is array (0 .. 7) of I16;
   type AA_Window    is array (0 .. 32) of I16;
   type Gauss_Window is array (0 .. 2) of I16;

   Max_DC_Scaled : constant I64 := 32768 * 65536;
   subtype DC_In_Sample    is I64 range -32768 .. 32767;
   subtype DC_Out_Scaled   is I64 range -Max_DC_Scaled .. Max_DC_Scaled;
   subtype Dither_Uniform  is I32 range -8192 .. 8191;
   subtype Resampler_Phase is U64 range 0 .. U64 (Sample_Rate_Hz'Last) * 2;

   --  Q14 internal pipeline sample (1 LSB_16 = 16384, 1 LSB_24 = 64).
   --  Range covers +/- 131071.999 in 16-bit units (+12 dB headroom).
   subtype Q14_Sample   is I32 range -2_147_483_647 .. 2_147_483_647;
   subtype LA_Index     is Natural range 0 .. 15;
   subtype LA_Fill      is Natural range 0 .. 16;
   subtype Lim_Env      is I64 range 0 .. 2_147_483_647;
   subtype Err_Hist_Val is I32 range -65_536 .. 65_536;

   type LA_Ring      is array (LA_Index) of Q14_Sample;
   type TP_Window    is array (0 .. 3) of Q14_Sample;
   type Err_Hist_3   is array (0 .. 2) of Err_Hist_Val;

   --  Caller-owned streaming state (100% re-entrant, Global => null, SPARK pure).
   type Audio_Processor_State is record
      Opts           : Audio_Enhance_Options := Default_Audio_Enhance;
      Src_Rate       : Sample_Rate_Hz        := 37800;
      Dst_Rate       : Sample_Rate_Hz        := 37800;
      Channels       : Channel_Count         := 2;
      Gain_Q14       : Gain_Scale_Q14        := Unity_Gain_Q14;
      --  Stage 1a: Red Book CD-DA 50/15 us 1st-order Q15 shelving de-emphasis
      Deemph_X_L     : DC_In_Sample          := 0;
      Deemph_X_R     : DC_In_Sample          := 0;
      Deemph_Y_L     : DC_Out_Scaled         := 0;
      Deemph_Y_R     : DC_Out_Scaled         := 0;
      --  Stage 1b: 1-pole DC blocker (scaled by 32768) + start micro-fade counter
      DC_Prev_In_L   : DC_In_Sample          := 0;
      DC_Prev_In_R   : DC_In_Sample          := 0;
      DC_Prev_Out_L  : DC_Out_Scaled         := 0;
      DC_Prev_Out_R  : DC_Out_Scaled         := 0;
      Fade_In_Pos    : Natural               := 0;
      --  Stage 1c: PS1 hardware 3-tap Gaussian reconstruction LPF (1-frame lookahead)
      Gauss_Hist_L   : Gauss_Window          := (others => 0);
      Gauss_Hist_R   : Gauss_Window          := (others => 0);
      Gauss_Last_L   : I16                   := 0;
      Gauss_Last_R   : I16                   := 0;
      Gauss_Seen     : Natural               := 0;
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
      --  Stage 3: Stereo-linked 16-frame lookahead 4x Catmull-Rom True-Peak limiter (-1.0 dBTP)
      LA_L           : LA_Ring               := (others => 0);
      LA_R           : LA_Ring               := (others => 0);
      LA_Pos         : LA_Index              := 0;
      LA_Count       : LA_Fill               := 0;
      TP_Hist_L      : TP_Window             := (others => 0);
      TP_Hist_R      : TP_Window             := (others => 0);
      Lim_X1         : Lim_Env               := 0;
      Lim_Peak       : Lim_Env               := 0;
      --  Stage 4: HP-TPDF dither + 3rd-order Wannamaker psychoacoustic noise shaper
      Dither_RNG_L   : U32                   := 16#243F_6A88#;
      Dither_RNG_R   : U32                   := 16#85A3_08D3#;
      Dither_Prev_L  : Dither_Uniform        := 0;
      Dither_Prev_R  : Dither_Uniform        := 0;
      NS_Err_L       : Err_Hist_3            := (others => 0);
      NS_Err_R       : Err_Hist_3            := (others => 0);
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
                     and then State.Opts = Opts
                     and then State.Gain_Q14 = Unity_Gain_Q14;

   --  Configure a fixed Q14 linear gain multiplier (e.g. from 2-pass LUFS loudness
   --  normalization) before streaming chunks through Process_Chunk / Process_Chunk_24.
   procedure Set_Gain_Q14
     (State : in out Audio_Processor_State;
      Gain  : Gain_Scale_Q14)
     with Global  => null,
          Depends => (State =>+ Gain),
          Post    => State.Gain_Q14 = Gain
                     and then State.Src_Rate = State'Old.Src_Rate
                     and then State.Dst_Rate = State'Old.Dst_Rate
                     and then State.Channels = State'Old.Channels
                     and then State.Opts = State'Old.Opts;

   --  Stream a chunk of interleaved PCM16 samples through enabled DSP stages
   --  into 16-bit PCM output. Bit-exact invariant across chunk boundaries.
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

   --  Stream a chunk of interleaved PCM16 samples through the same Q14 DSP pipeline
   --  into signed 24-bit PCM samples (-8388608 .. 8388607 stored in I32_Array).
   procedure Process_Chunk_24
     (State       : in out Audio_Processor_State;
      In_PCM      : I16_Array;
      In_Count    : Natural;
      Out_PCM     : out I32_Array;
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

   --  Drain all lookahead windows (Gaussian, AA, Lanczos-4, True-Peak Limiter)
   --  into 16-bit PCM output at end-of-stream.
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

   --  Drain all lookahead windows into 24-bit PCM output at end-of-stream.
   procedure Flush_Processor_24
     (State     : in out Audio_Processor_State;
      Out_PCM   : out I32_Array;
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

   procedure Apply_Fade_Out_24
     (PCM          : in out I32_Array;
      Sample_Count : Natural;
      Channels     : Channel_Count)
     with Global  => null,
          Depends => (PCM =>+ (Sample_Count, Channels)),
          Pre     => PCM'First = 0
                     and then Sample_Count <= PCM'Length;

   --  Pure-integer ITU-R BS.1770-4 K-weighted integrated loudness meter (Q24 biquads)
   --  for 2-pass normalization to -16.0 LUFS.
   subtype K_Filter_Val   is I64 range -2_147_483_647 .. 2_147_483_647;
   subtype LUFS_Frames_T  is I64 range 0 .. 500_000_000;
   subtype LUFS_Energy_T  is I64 range 0 .. 4_000_000_000_000_000_000;

   type K_Biquad_State is record
      X1 : K_Filter_Val := 0;
      X2 : K_Filter_Val := 0;
      Y1 : K_Filter_Val := 0;
      Y2 : K_Filter_Val := 0;
   end record;

   type LUFS_Meter_State is record
      Sample_Rate : Sample_Rate_Hz := 44100;
      Channels    : Channel_Count  := 2;
      S1_L        : K_Biquad_State := (others => 0);
      S1_R        : K_Biquad_State := (others => 0);
      S2_L        : K_Biquad_State := (others => 0);
      S2_R        : K_Biquad_State := (others => 0);
      Frames      : LUFS_Frames_T  := 0;
      Sum_E_Q4    : LUFS_Energy_T  := 0;
   end record;

   procedure Init_LUFS_Meter
     (Meter       : out LUFS_Meter_State;
      Sample_Rate : Sample_Rate_Hz;
      Channels    : Channel_Count)
     with Global  => null,
          Depends => (Meter => (Sample_Rate, Channels)),
          Post    => Meter.Sample_Rate = Sample_Rate
                     and then Meter.Channels = Channels
                     and then Meter.Frames = 0
                     and then Meter.Sum_E_Q4 = 0;

   procedure Feed_LUFS_Chunk
     (Meter    : in out LUFS_Meter_State;
      In_PCM   : I16_Array;
      In_Count : Natural)
     with Global  => null,
          Depends => (Meter =>+ (In_PCM, In_Count)),
          Pre     => In_PCM'First = 0
                     and then In_Count <= In_PCM'Length;

   --  Compute Q14 linear gain multiplier to normalize measured integrated loudness
   --  to -16.0 LUFS. Returns Unity_Gain_Q14 on silence (< -60 LUFS) and clamps
   --  gain to [-12 dB, +12 dB] (4096 .. 65536).
   function Compute_Normalize_Gain_Q14
     (Meter : LUFS_Meter_State) return Gain_Scale_Q14
     with Global  => null,
          Depends => (Compute_Normalize_Gain_Q14'Result => Meter);

end PSX.Audio.Enhance;
