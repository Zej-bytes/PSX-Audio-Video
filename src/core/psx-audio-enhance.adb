package body PSX.Audio.Enhance
  with SPARK_Mode => On
is
   --  Precomputed 65-phase x 8-tap Lanczos-4 windowed-sinc kernel (scale = 16384).
   --  Every phase sums strictly to 16384 (exact unity DC gain).
   --  Phase 64 is exact unit impulse at tap k = +1 (index 4) for linear
   --  inter-phase interpolation across phases 0 .. 63.
   subtype Sinc_Tap is I32 range -3000 .. 16384;
   type Tap8_Array is array (0 .. 7) of Sinc_Tap;
   type Sinc_Table_Type is array (0 .. 64) of Tap8_Array;

   Lanczos4_Table : constant Sinc_Table_Type :=
     ( 0 => (     0,     0,     0, 16384,     0,     0,     0,     0),
       1 => (   -25,    80,  -226, 16377,   235,   -83,    26,     0),
       2 => (   -49,   158,  -443, 16356,   478,  -168,    53,    -1),
       3 => (   -71,   232,  -651, 16319,   730,  -255,    82,    -2),
       4 => (   -93,   304,  -850, 16271,   990,  -345,   111,    -4),
       5 => (  -113,   373, -1040, 16207,  1257,  -436,   142,    -6),
       6 => (  -132,   438, -1220, 16130,  1533,  -529,   173,    -9),
       7 => (  -149,   501, -1390, 16038,  1815,  -623,   205,   -13),
       8 => (  -165,   560, -1551, 15933,  2105,  -719,   238,   -17),
       9 => (  -180,   615, -1703, 15817,  2401,  -816,   271,   -21),
      10 => (  -193,   668, -1845, 15685,  2703,  -913,   305,   -26),
      11 => (  -205,   717, -1977, 15540,  3012, -1011,   339,   -31),
      12 => (  -216,   762, -2100, 15385,  3326, -1110,   374,   -37),
      13 => (  -226,   804, -2213, 15216,  3646, -1208,   409,   -44),
      14 => (  -234,   842, -2316, 15034,  3970, -1307,   445,   -50),
      15 => (  -241,   877, -2410, 14841,  4299, -1405,   480,   -57),
      16 => (  -247,   908, -2495, 14638,  4631, -1502,   516,   -65),
      17 => (  -251,   936, -2571, 14422,  4968, -1598,   551,   -73),
      18 => (  -255,   961, -2638, 14196,  5308, -1693,   586,   -81),
      19 => (  -257,   982, -2695, 13960,  5650, -1786,   620,   -90),
      20 => (  -258,  1000, -2744, 13711,  5995, -1877,   655,   -98),
      21 => (  -258,  1014, -2785, 13458,  6341, -1967,   688,  -107),
      22 => (  -258,  1025, -2816, 13193,  6689, -2053,   721,  -117),
      23 => (  -256,  1034, -2840, 12919,  7038, -2138,   753,  -126),
      24 => (  -253,  1039, -2856, 12635,  7388, -2218,   784,  -135),
      25 => (  -250,  1041, -2863, 12347,  7737, -2296,   813,  -145),
      26 => (  -246,  1040, -2864, 12050,  8086, -2370,   842,  -154),
      27 => (  -241,  1036, -2857, 11746,  8434, -2440,   869,  -163),
      28 => (  -235,  1030, -2842, 11435,  8780, -2506,   894,  -172),
      29 => (  -229,  1021, -2821, 11119,  9124, -2567,   918,  -181),
      30 => (  -222,  1009, -2794, 10797,  9466, -2623,   941,  -190),
      31 => (  -215,   995, -2760, 10472,  9804, -2674,   961,  -199),
      32 => (  -207,   979, -2720, 10140, 10140, -2720,   979,  -207),
      33 => (  -199,   961, -2674,  9804, 10472, -2760,   995,  -215),
      34 => (  -190,   941, -2623,  9466, 10797, -2794,  1009,  -222),
      35 => (  -181,   918, -2567,  9124, 11119, -2821,  1021,  -229),
      36 => (  -172,   894, -2506,  8780, 11435, -2842,  1030,  -235),
      37 => (  -163,   869, -2440,  8434, 11746, -2857,  1036,  -241),
      38 => (  -154,   842, -2370,  8086, 12050, -2864,  1040,  -246),
      39 => (  -145,   813, -2296,  7737, 12347, -2863,  1041,  -250),
      40 => (  -135,   784, -2218,  7388, 12635, -2856,  1039,  -253),
      41 => (  -126,   753, -2138,  7038, 12919, -2840,  1034,  -256),
      42 => (  -117,   721, -2053,  6689, 13193, -2816,  1025,  -258),
      43 => (  -107,   688, -1967,  6341, 13458, -2785,  1014,  -258),
      44 => (   -98,   655, -1877,  5995, 13711, -2744,  1000,  -258),
      45 => (   -90,   620, -1786,  5650, 13960, -2695,   982,  -257),
      46 => (   -81,   586, -1693,  5308, 14196, -2638,   961,  -255),
      47 => (   -73,   551, -1598,  4968, 14422, -2571,   936,  -251),
      48 => (   -65,   516, -1502,  4631, 14638, -2495,   908,  -247),
      49 => (   -57,   480, -1405,  4299, 14841, -2410,   877,  -241),
      50 => (   -50,   445, -1307,  3970, 15034, -2316,   842,  -234),
      51 => (   -44,   409, -1208,  3646, 15216, -2213,   804,  -226),
      52 => (   -37,   374, -1110,  3326, 15385, -2100,   762,  -216),
      53 => (   -31,   339, -1011,  3012, 15540, -1977,   717,  -205),
      54 => (   -26,   305,  -913,  2703, 15685, -1845,   668,  -193),
      55 => (   -21,   271,  -816,  2401, 15817, -1703,   615,  -180),
      56 => (   -17,   238,  -719,  2105, 15933, -1551,   560,  -165),
      57 => (   -13,   205,  -623,  1815, 16038, -1390,   501,  -149),
      58 => (    -9,   173,  -529,  1533, 16130, -1220,   438,  -132),
      59 => (    -6,   142,  -436,  1257, 16207, -1040,   373,  -113),
      60 => (    -4,   111,  -345,   990, 16271,  -850,   304,   -93),
      61 => (    -2,    82,  -255,   730, 16319,  -651,   232,   -71),
      62 => (    -1,    53,  -168,   478, 16356,  -443,   158,   -49),
      63 => (     0,    26,   -83,   235, 16377,  -226,    80,   -25),
      64 => (     0,     0,     0,     0, 16384,     0,     0,     0));

   --  Precomputed 33-tap Blackman-windowed sinc anti-aliasing FIR filters (scale = 16384).
   --  Used strictly when downsampling (Dst_Rate < Src_Rate) to suppress alias energy
   --  above Dst_Rate / 2. Every table is symmetric (linear phase) and sums strictly to 16384.
   subtype AA_Tap is I32 range -2500 .. 14000;
   type AA_Tap33_Array is array (0 .. 32) of AA_Tap;
   type AA_Tier is (AA_Hi, AA_Mid, AA_Half);
   type AA_Table_Set is array (AA_Tier) of AA_Tap33_Array;

   AA_Tables : constant AA_Table_Set :=
     (AA_Hi =>
        (    0,    -1,     1,     6,   -26,    51,   -53,    -9,
           152,  -328,   407,  -215,  -371,  1320, -2404,  3272,
         12780,
          3272, -2404,  1320,  -371,  -215,   407,  -328,   152,
            -9,   -53,    51,   -26,     6,     1,    -1,     0),
      AA_Mid =>
        (    0,     0,    -5,    -1,    29,   -10,   -85,    61,
           187,  -211,  -330,   563,   486, -1400,  -609,  5093,
          8848,
          5093,  -609, -1400,   486,   563,  -330,  -211,   187,
            61,   -85,   -10,    29,    -1,    -5,     0,     0),
      AA_Half =>
        (    0,    -1,    -5,     3,    28,    28,   -53,  -139,
           -28,   290,   371,  -215, -1006,  -641,  1675,  4772,
          6226,
          4772,  1675,  -641, -1006,  -215,   371,   290,   -28,
          -139,   -53,    28,    28,     3,    -5,    -1,     0));

   Max_Batch_Frames : constant := 128;
   subtype Batch_Index is Natural range 0 .. Max_Batch_Frames - 1;
   subtype Batch_Count is Natural range 0 .. Max_Batch_Frames;
   type Q14_Batch is array (Batch_Index) of Q14_Sample;

   --  -1.0 dBTP ceiling in Q14: 29204 * 16384 = 478_478_336
   Ceiling_Q14 : constant I64 := 29_204 * 16_384;

   function Select_AA_Tier
     (Src_Rate : Sample_Rate_Hz;
      Dst_Rate : Sample_Rate_Hz) return AA_Tier
     with Global => null,
          Pre    => Dst_Rate < Src_Rate,
          Inline
   is
      Ratio_Pct : constant U64 := (U64 (Dst_Rate) * 100) / U64 (Src_Rate);
   begin
      if Ratio_Pct > 80 then
         return AA_Hi;
      elsif Ratio_Pct > 55 then
         return AA_Mid;
      else
         return AA_Half;
      end if;
   end Select_AA_Tier;

   function Clamp_I16_From_I64 (V : I64) return I16 is
     (if V < -32768 then -32768
      elsif V > 32767 then 32767
      else I16 (V))
     with Global => null,
          Inline;

   function Clamp_PCM24_From_I64 (V : I64) return I32 is
     (if V < -8_388_608 then -8_388_608
      elsif V > 8_388_607 then 8_388_607
      else I32 (V))
     with Global => null,
          Inline;

   function Clamp_Q14 (V : I64) return Q14_Sample is
     (if V < -2_147_483_647 then -2_147_483_647
      elsif V > 2_147_483_647 then 2_147_483_647
      else Q14_Sample (V))
     with Global => null,
          Inline;

   function Clamp_Lim_Env (V : I64) return Lim_Env is
     (if V <= 0 then 0
      elsif V > 2_147_483_647 then 2_147_483_647
      else Lim_Env (V))
     with Global => null,
          Inline;

   function Clamp_Err (V : I64) return Err_Hist_Val is
     (if V < -65_536 then -65_536
      elsif V > 65_536 then 65_536
      else Err_Hist_Val (V))
     with Global => null,
          Inline;

   function Clamp_K_Val (V : I64) return K_Filter_Val is
     (if V < -2_147_483_647 then -2_147_483_647
      elsif V > 2_147_483_647 then 2_147_483_647
      else K_Filter_Val (V))
     with Global => null,
          Inline;

   function Round_Div_I64 (Num : I64; Den : I64) return I64 is
     (if Num >= 0 then (Num + Den / 2) / Den
      else -(((-Num) + Den / 2) / Den))
     with Global => null,
          Pre    => Den > 0 and then Num > I64'First + Den and then Num < I64'Last - Den,
          Inline;

   function Round_Div_I32 (Num : I32; Den : I32) return I32 is
     (if Num >= 0 then (Num + Den / 2) / Den
      else -(((-Num) + Den / 2) / Den))
     with Global => null,
          Pre    => Den > 0 and then Num > I32'First + Den and then Num < I32'Last - Den,
          Inline;

   function Is_Signal_Altered (State : Audio_Processor_State) return Boolean is
     (State.Opts.DC_Remove
      or else State.Dst_Rate /= State.Src_Rate
      or else State.Opts.De_Emphasis
      or else State.Opts.PS1_Gaussian
      or else State.Opts.True_Peak
      or else State.Opts.Normalize
      or else State.Gain_Q14 /= Unity_Gain_Q14)
     with Global => null,
          Inline;

   function Use_Limiter (State : Audio_Processor_State) return Boolean is
     (State.Opts.True_Peak or else State.Opts.Normalize)
     with Global => null,
          Inline;

   --  Deterministic shifted 32-bit LCG producing high-pass TPDF dither in [-16383, +16383]
   --  (Q14: 1 LSB = 16384). Discards weak low 18 bits of LCG state.
   procedure Next_HP_TPDF_Q14
     (Rng_State : in out U32;
      Prev_U    : in out Dither_Uniform;
      Dither    : out I64)
     with Global => null,
          Post   => Dither in -16383 .. 16383
   is
      Next_Rng : constant U32 := Rng_State * 1664525 + 1013904223;
      Raw_14   : constant I32 := I32 (Shift_Right (Next_Rng, 18));
      Cur_U    : constant Dither_Uniform := Raw_14 - 8192;
   begin
      Rng_State := Next_Rng;
      Dither    := I64 (Cur_U) - I64 (Prev_U);
      Prev_U    := Cur_U;
   end Next_HP_TPDF_Q14;

   function Max_Output_Samples
     (In_Samples : Natural;
      Src_Rate   : Sample_Rate_Hz;
      Dst_Rate   : Sample_Rate_Hz;
      Channels   : Channel_Count) return Natural
   is
      In_Frames : constant U64 := U64 (In_Samples / Channels);
      Est_F     : constant U64 := (In_Frames * U64 (Dst_Rate)) / U64 (Src_Rate) + 16;
      Total     : constant U64 := Est_F * U64 (Channels);
   begin
      if Total > U64 (Natural'Last) then
         return Natural'Last;
      else
         return Natural (Total);
      end if;
   end Max_Output_Samples;

   function Max_Flush_Samples
     (Src_Rate : Sample_Rate_Hz;
      Dst_Rate : Sample_Rate_Hz;
      Channels : Channel_Count) return Natural
   is
      Tail_F : constant U64 := (if Dst_Rate < Src_Rate then 21 else 5);
      Est_F  : constant U64 := (Tail_F * U64 (Dst_Rate)) / U64 (Src_Rate) + 32;
      Total  : constant U64 := Est_F * U64 (Channels);
   begin
      if Total > U64 (Natural'Last) then
         return Natural'Last;
      else
         return Natural (Total);
      end if;
   end Max_Flush_Samples;

   procedure Init_Processor
     (State    : out Audio_Processor_State;
      Src_Rate : Sample_Rate_Hz;
      Channels : Channel_Count;
      Opts     : Audio_Enhance_Options)
   is
   begin
      State :=
        (Opts           => Opts,
         Src_Rate       => Src_Rate,
         Dst_Rate       => Effective_Sample_Rate (Src_Rate, Opts.Target_Rate),
         Channels       => Channels,
         Gain_Q14       => Unity_Gain_Q14,
         Deemph_X_L     => 0,
         Deemph_X_R     => 0,
         Deemph_Y_L     => 0,
         Deemph_Y_R     => 0,
         DC_Prev_In_L   => 0,
         DC_Prev_In_R   => 0,
         DC_Prev_Out_L  => 0,
         DC_Prev_Out_R  => 0,
         Fade_In_Pos    => 0,
         Gauss_Hist_L   => (others => 0),
         Gauss_Hist_R   => (others => 0),
         Gauss_Last_L   => 0,
         Gauss_Last_R   => 0,
         Gauss_Seen     => 0,
         AA_Hist_L      => (others => 0),
         AA_Hist_R      => (others => 0),
         AA_Last_L      => 0,
         AA_Last_R      => 0,
         AA_Frames_Seen => 0,
         Hist_L         => (others => 0),
         Hist_R         => (others => 0),
         Last_L         => 0,
         Last_R         => 0,
         In_Frames_Seen => 0,
         Phase_Num      => 0,
         LA_L           => (others => 0),
         LA_R           => (others => 0),
         LA_Pos         => 0,
         LA_Count       => 0,
         TP_Hist_L      => (others => 0),
         TP_Hist_R      => (others => 0),
         Lim_X1         => 0,
         Lim_Peak       => 0,
         Dither_RNG_L   => 16#243F_6A88#,
         Dither_RNG_R   => 16#85A3_08D3#,
         Dither_Prev_L  => 0,
         Dither_Prev_R  => 0,
         NS_Err_L       => (others => 0),
         NS_Err_R       => (others => 0));
   end Init_Processor;

   procedure Set_Gain_Q14
     (State : in out Audio_Processor_State;
      Gain  : Gain_Scale_Q14)
   is
   begin
      State.Gain_Q14 := Gain;
   end Set_Gain_Q14;

   --  Stage 1a: Red Book CD-DA 50/15 us 1st-order Q15 shelving de-emphasis filter.
   --  Exact unity DC gain (b0 + b1 - a1 = 32768) for 37800 / 44100 / 48000 Hz.
   procedure Step_De_Emphasis_Q14
     (In_Sample : I16;
      Src_Rate  : Sample_Rate_Hz;
      Prev_X    : in out DC_In_Sample;
      Prev_Y    : in out DC_Out_Scaled;
      Out_Q14   : out Q14_Sample)
     with Global => null
   is
      B0 : constant I64 :=
        (if Src_Rate <= 40000 then 14_949
         elsif Src_Rate <= 46000 then 14_280
         else 13_951);
      B1 : constant I64 :=
        (if Src_Rate <= 40000 then -325
         elsif Src_Rate <= 46000 then -1_567
         else -2_177);
      A1 : constant I64 :=
        (if Src_Rate <= 40000 then -18_144
         elsif Src_Rate <= 46000 then -20_055
         else -20_994);
      X_Val    : constant DC_In_Sample := I64 (In_Sample);
      Feedback : constant I64 := (A1 * Prev_Y) / 32768;
      Y_Scaled : I64 := B0 * X_Val + B1 * Prev_X - Feedback;
   begin
      if Y_Scaled > Max_DC_Scaled then
         Y_Scaled := Max_DC_Scaled;
      elsif Y_Scaled < -Max_DC_Scaled then
         Y_Scaled := -Max_DC_Scaled;
      end if;
      Prev_X  := X_Val;
      Prev_Y  := Y_Scaled;
      Out_Q14 := Clamp_Q14 (Y_Scaled / 2);
   end Step_De_Emphasis_Q14;

   --  Stage 1b: 1-pole DC blocker: y[n] = x[n] - x[n-1] + (32600 / 32768) * y[n-1]
   procedure Step_DC_Blocker_Q14
     (In_Sample : I16;
      Prev_In   : in out DC_In_Sample;
      Prev_Out  : in out DC_Out_Scaled;
      Out_Q14   : out Q14_Sample)
     with Global => null
   is
      X_Val    : constant DC_In_Sample := I64 (In_Sample);
      Diff     : constant I64 := (X_Val - Prev_In) * 32768;
      Feedback : constant I64 := (Prev_Out * 32600) / 32768;
      Y_Scaled : I64 := Diff + Feedback;
   begin
      if Y_Scaled > Max_DC_Scaled then
         Y_Scaled := Max_DC_Scaled;
      elsif Y_Scaled < -Max_DC_Scaled then
         Y_Scaled := -Max_DC_Scaled;
      end if;
      Prev_In  := X_Val;
      Prev_Out := Y_Scaled;
      Out_Q14  := Clamp_Q14 (Y_Scaled / 2);
   end Step_DC_Blocker_Q14;

   --  Stage 1c: PS1 SPU 3-tap symmetric Gaussian reconstruction LPF (1442, 13500, 1442) / 16384.
   function Eval_Gaussian_Q14 (Hist : Gauss_Window) return Q14_Sample is
     (Clamp_Q14 (I64 (Hist (0)) * 1_442
                 + I64 (Hist (1)) * 13_500
                 + I64 (Hist (2)) * 1_442))
     with Global => null,
          Inline;

   function Eval_AA_Filter
     (Hist : AA_Window;
      Tier : AA_Tier) return I16
     with Global => null
   is
      Taps : constant AA_Tap33_Array := AA_Tables (Tier);
      Acc  : I64 := 0;
   begin
      for K in 0 .. 32 loop
         Acc := Acc + I64 (Hist (K)) * I64 (Taps (K));
         pragma Loop_Invariant
           (Acc in -(I64 (K + 1) * 536_870_912) .. (I64 (K + 1) * 536_870_912));
      end loop;
      return Clamp_I16_From_I64 (Round_Div_I64 (Acc, 16384));
   end Eval_AA_Filter;

   --  Lanczos-4 8-tap windowed-sinc interpolation returning full-precision Q14 sample.
   function Eval_Sinc_Tap_Q14
     (Hist      : Hist_Window;
      Phase_Num : U64;
      Dst_Rate  : Sample_Rate_Hz) return Q14_Sample
     with Global => null,
          Pre    => Phase_Num < U64 (Dst_Rate)
   is
      Scaled : constant U64     := Phase_Num * 64;
      P0     : constant Natural := Natural (Scaled / U64 (Dst_Rate));
      Rem_P  : constant I64     := I64 (Scaled mod U64 (Dst_Rate));
      Den    : constant I64     := I64 (Dst_Rate);
      T0     : constant Tap8_Array := Lanczos4_Table (P0);
      T1     : constant Tap8_Array := Lanczos4_Table (P0 + 1);
      V0          : I64 := 0;
      V1          : I64 := 0;
      Diff        : I64;
      Scaled_Diff : I64;
   begin
      for K in 0 .. 7 loop
         V0 := V0 + I64 (Hist (K)) * I64 (T0 (K));
         V1 := V1 + I64 (Hist (K)) * I64 (T1 (K));
         pragma Loop_Invariant
           (V0 in -(I64 (K + 1) * 536_870_912) .. (I64 (K + 1) * 536_870_912));
         pragma Loop_Invariant
           (V1 in -(I64 (K + 1) * 536_870_912) .. (I64 (K + 1) * 536_870_912));
      end loop;
      pragma Assert (V0 in -4_294_967_296 .. 4_294_967_296);
      pragma Assert (V1 in -4_294_967_296 .. 4_294_967_296);
      Diff := V1 - V0;
      pragma Assert (Diff in -8_589_934_592 .. 8_589_934_592);
      Scaled_Diff := (Diff * Rem_P) / Den;
      return Clamp_Q14 (V0 + Scaled_Diff);
   end Eval_Sinc_Tap_Q14;

   --  4-tap Catmull-Rom 4x inter-sample peak detector (subphases 0.0, 0.25, 0.50, 0.75, 1.0).
   function Eval_True_Peak_Q14 (H : TP_Window) return Lim_Env
     with Global => null
   is
      P0   : constant I64 := I64 (H (0));
      P1   : constant I64 := I64 (H (1));
      P2   : constant I64 := I64 (H (2));
      P3   : constant I64 := I64 (H (3));
      S25  : constant I64 := (-9 * P0 + 111 * P1 + 29 * P2 - 3 * P3) / 128;
      S50  : constant I64 := (-P0 + 9 * P1 + 9 * P2 - P3) / 16;
      S75  : constant I64 := (-3 * P0 + 29 * P1 + 111 * P2 - 9 * P3) / 128;
      Peak : I64 := abs P1;
   begin
      if abs P2 > Peak then
         Peak := abs P2;
      end if;
      if abs S25 > Peak then
         Peak := abs S25;
      end if;
      if abs S50 > Peak then
         Peak := abs S50;
      end if;
      if abs S75 > Peak then
         Peak := abs S75;
      end if;
      return Clamp_Lim_Env (Peak);
   end Eval_True_Peak_Q14;

   procedure Update_Limiter_Envelope
     (State   : in out Audio_Processor_State;
      Peak_In : Lim_Env)
     with Global => null,
          Post   => State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
                    and then State.Phase_Num = State'Old.Phase_Num
                    and then State.LA_Count = State'Old.LA_Count
                    and then State.LA_Pos = State'Old.LA_Pos
   is
      Decay_X1 : constant Lim_Env :=
        Clamp_Lim_Env ((State.Lim_X1 * 32600 + Peak_In * 168) / 32768);
   begin
      if Peak_In > Decay_X1 then
         State.Lim_X1 := Peak_In;
      else
         State.Lim_X1 := Decay_X1;
      end if;

      if State.Lim_X1 > State.Lim_Peak then
         --  Fast lookahead attack ramp (tau = 4 frames -> 99% within 16-frame lookahead)
         State.Lim_Peak :=
           Clamp_Lim_Env ((State.Lim_Peak * 24576 + State.Lim_X1 * 8192) / 32768);
      else
         --  Smooth release (~8.5 ms at 44.1 kHz)
         State.Lim_Peak :=
           Clamp_Lim_Env ((State.Lim_Peak * 32680 + State.Lim_X1 * 88) / 32768);
      end if;
   end Update_Limiter_Envelope;

   procedure Apply_Limiter_Gain
     (Peak_Env : Lim_Env;
      In_L     : Q14_Sample;
      In_R     : Q14_Sample;
      Channels : Channel_Count;
      Out_L    : out Q14_Sample;
      Out_R    : out Q14_Sample)
     with Global => null
   is
      Abs_L    : constant I64 := abs I64 (In_L);
      Abs_R    : constant I64 := (if Channels = 2 then abs I64 (In_R) else 0);
      Eff_Peak : I64 := Peak_Env;
   begin
      if Abs_L > Eff_Peak then
         Eff_Peak := Abs_L;
      end if;
      if Abs_R > Eff_Peak then
         Eff_Peak := Abs_R;
      end if;

      if Eff_Peak > Ceiling_Q14 then
         declare
            --  Ceiling_Q14 * 16384 = 7_839_389_057_024 < I64'Last
            G_Q14 : constant I64 := (Ceiling_Q14 * 16_384) / Eff_Peak;
         begin
            Out_L := Clamp_Q14 ((I64 (In_L) * G_Q14) / 16_384);
            Out_R := (if Channels = 2
                      then Clamp_Q14 ((I64 (In_R) * G_Q14) / 16_384)
                      else 0);
         end;
      else
         Out_L := In_L;
         Out_R := (if Channels = 2 then In_R else 0);
      end if;
   end Apply_Limiter_Gain;

   --  Stage 3: Apply linear Gain_Q14 + optional 16-frame lookahead stereo-linked
   --  True-Peak Limiter (-1.0 dBTP), appending 0 or 1 frame to Batch.
   procedure Push_Stage3_Frame
     (State   : in out Audio_Processor_State;
      In_L    : Q14_Sample;
      In_R    : Q14_Sample;
      Batch_L : in out Q14_Batch;
      Batch_R : in out Q14_Batch;
      Count   : in out Batch_Count)
     with Global => null,
          Pre    => Count <= Max_Batch_Frames,
          Post   => Count <= Max_Batch_Frames
                    and then State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
                    and then State.Phase_Num = State'Old.Phase_Num
   is
      G_L : constant Q14_Sample :=
        (if State.Gain_Q14 = Unity_Gain_Q14 then In_L
         else Clamp_Q14 ((I64 (In_L) * I64 (State.Gain_Q14)) / 16_384));
      G_R : constant Q14_Sample :=
        (if State.Channels = 1 then 0
         elsif State.Gain_Q14 = Unity_Gain_Q14 then In_R
         else Clamp_Q14 ((I64 (In_R) * I64 (State.Gain_Q14)) / 16_384));
   begin
      if Count = Max_Batch_Frames then
         return;
      end if;

      if not Use_Limiter (State) then
         Batch_L (Count) := G_L;
         Batch_R (Count) := G_R;
         Count := Count + 1;
         return;
      end if;

      --  Shift 4-tap true-peak window
      State.TP_Hist_L (0) := State.TP_Hist_L (1);
      State.TP_Hist_L (1) := State.TP_Hist_L (2);
      State.TP_Hist_L (2) := State.TP_Hist_L (3);
      State.TP_Hist_L (3) := G_L;
      if State.Channels = 2 then
         State.TP_Hist_R (0) := State.TP_Hist_R (1);
         State.TP_Hist_R (1) := State.TP_Hist_R (2);
         State.TP_Hist_R (2) := State.TP_Hist_R (3);
         State.TP_Hist_R (3) := G_R;
      end if;

      declare
         TP_L    : constant Lim_Env := Eval_True_Peak_Q14 (State.TP_Hist_L);
         TP_R    : constant Lim_Env :=
           (if State.Channels = 2 then Eval_True_Peak_Q14 (State.TP_Hist_R) else 0);
         Peak_In : constant Lim_Env := (if TP_R > TP_L then TP_R else TP_L);
      begin
         Update_Limiter_Envelope (State, Peak_In);
      end;

      if State.LA_Count < 16 then
         State.LA_L (State.LA_Count) := G_L;
         State.LA_R (State.LA_Count) := G_R;
         State.LA_Count := State.LA_Count + 1;
         return;
      end if;

      declare
         D_L   : constant Q14_Sample := State.LA_L (State.LA_Pos);
         D_R   : constant Q14_Sample := State.LA_R (State.LA_Pos);
         Out_L : Q14_Sample;
         Out_R : Q14_Sample;
      begin
         State.LA_L (State.LA_Pos) := G_L;
         State.LA_R (State.LA_Pos) := G_R;
         State.LA_Pos := (State.LA_Pos + 1) mod 16;

         Apply_Limiter_Gain (State.Lim_Peak, D_L, D_R, State.Channels, Out_L, Out_R);
         Batch_L (Count) := Out_L;
         Batch_R (Count) := Out_R;
         Count := Count + 1;
      end;
   end Push_Stage3_Frame;

   procedure Feed_Resampler_Q14
     (State   : in out Audio_Processor_State;
      S_L     : I16;
      S_R     : I16;
      Batch_L : in out Q14_Batch;
      Batch_R : in out Q14_Batch;
      Count   : in out Batch_Count)
     with Global => null,
          Pre    => Count <= Max_Batch_Frames,
          Post   => Count <= Max_Batch_Frames
                    and then State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
   is
      Dst_U64 : constant U64 := U64 (State.Dst_Rate);
      Src_U64 : constant U64 := U64 (State.Src_Rate);
      Q_L     : Q14_Sample;
      Q_R     : Q14_Sample := 0;
   begin
      State.Last_L := S_L;
      State.Last_R := S_R;

      if State.In_Frames_Seen = 0 then
         for K in 0 .. 3 loop
            State.Hist_L (K) := S_L;
            State.Hist_R (K) := S_R;
         end loop;
         State.In_Frames_Seen := 1;
         return;
      elsif State.In_Frames_Seen < 4 then
         State.Hist_L (3 + State.In_Frames_Seen) := S_L;
         State.Hist_R (3 + State.In_Frames_Seen) := S_R;
         State.In_Frames_Seen := State.In_Frames_Seen + 1;
         return;
      elsif State.In_Frames_Seen = 4 then
         State.Hist_L (7)     := S_L;
         State.Hist_R (7)     := S_R;
         State.In_Frames_Seen := 5;
      else
         for K in 0 .. 6 loop
            State.Hist_L (K) := State.Hist_L (K + 1);
            State.Hist_R (K) := State.Hist_R (K + 1);
         end loop;
         State.Hist_L (7) := S_L;
         State.Hist_R (7) := S_R;
      end if;

      while State.Phase_Num < Dst_U64 loop
         pragma Loop_Invariant (Count <= Max_Batch_Frames);
         pragma Loop_Invariant (State.Opts = State'Loop_Entry.Opts);
         pragma Loop_Invariant (State.Channels = State'Loop_Entry.Channels);
         pragma Loop_Invariant (State.Src_Rate = State'Loop_Entry.Src_Rate);
         pragma Loop_Invariant (State.Dst_Rate = State'Loop_Entry.Dst_Rate);
         pragma Loop_Invariant (State.Gain_Q14 = State'Loop_Entry.Gain_Q14);
         pragma Loop_Variant (Increases => State.Phase_Num);

         Q_L := Eval_Sinc_Tap_Q14 (State.Hist_L, State.Phase_Num, State.Dst_Rate);
         if State.Channels = 2 then
            Q_R := Eval_Sinc_Tap_Q14 (State.Hist_R, State.Phase_Num, State.Dst_Rate);
         end if;
         Push_Stage3_Frame (State, Q_L, Q_R, Batch_L, Batch_R, Count);
         State.Phase_Num := State.Phase_Num + Src_U64;
      end loop;

      State.Phase_Num := State.Phase_Num - Dst_U64;
   end Feed_Resampler_Q14;

   procedure Feed_Downsample_Q14
     (State   : in out Audio_Processor_State;
      S_L     : I16;
      S_R     : I16;
      Batch_L : in out Q14_Batch;
      Batch_R : in out Q14_Batch;
      Count   : in out Batch_Count)
     with Global => null,
          Pre    => Count <= Max_Batch_Frames
                    and then State.Dst_Rate < State.Src_Rate,
          Post   => Count <= Max_Batch_Frames
                    and then State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
   is
      Tier : constant AA_Tier := Select_AA_Tier (State.Src_Rate, State.Dst_Rate);
      F_L  : I16;
      F_R  : I16 := 0;
   begin
      State.AA_Last_L := S_L;
      State.AA_Last_R := S_R;

      if State.AA_Frames_Seen = 0 then
         for K in 0 .. 16 loop
            State.AA_Hist_L (K) := S_L;
            State.AA_Hist_R (K) := S_R;
         end loop;
         State.AA_Frames_Seen := 1;
         return;
      elsif State.AA_Frames_Seen < 16 then
         State.AA_Hist_L (16 + State.AA_Frames_Seen) := S_L;
         State.AA_Hist_R (16 + State.AA_Frames_Seen) := S_R;
         State.AA_Frames_Seen := State.AA_Frames_Seen + 1;
         return;
      elsif State.AA_Frames_Seen = 16 then
         State.AA_Hist_L (32) := S_L;
         State.AA_Hist_R (32) := S_R;
         State.AA_Frames_Seen := 17;
      else
         for K in 0 .. 31 loop
            State.AA_Hist_L (K) := State.AA_Hist_L (K + 1);
            State.AA_Hist_R (K) := State.AA_Hist_R (K + 1);
         end loop;
         State.AA_Hist_L (32) := S_L;
         State.AA_Hist_R (32) := S_R;
      end if;

      F_L := Eval_AA_Filter (State.AA_Hist_L, Tier);
      if State.Channels = 2 then
         F_R := Eval_AA_Filter (State.AA_Hist_R, Tier);
      end if;
      Feed_Resampler_Q14 (State, F_L, F_R, Batch_L, Batch_R, Count);
   end Feed_Downsample_Q14;

   procedure Feed_Stage2_And_3_Q14
     (State   : in out Audio_Processor_State;
      Q_L     : Q14_Sample;
      Q_R     : Q14_Sample;
      Batch_L : in out Q14_Batch;
      Batch_R : in out Q14_Batch;
      Count   : in out Batch_Count)
     with Global => null,
          Pre    => Count <= Max_Batch_Frames,
          Post   => Count <= Max_Batch_Frames
                    and then State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
   is
      S_L : I16;
      S_R : I16;
   begin
      if State.Dst_Rate = State.Src_Rate then
         Push_Stage3_Frame (State, Q_L, Q_R, Batch_L, Batch_R, Count);
      else
         S_L := Clamp_I16_From_I64 (Round_Div_I64 (I64 (Q_L), 16_384));
         S_R := (if State.Channels = 2
                 then Clamp_I16_From_I64 (Round_Div_I64 (I64 (Q_R), 16_384))
                 else 0);
         if State.Dst_Rate < State.Src_Rate then
            Feed_Downsample_Q14 (State, S_L, S_R, Batch_L, Batch_R, Count);
         else
            Feed_Resampler_Q14 (State, S_L, S_R, Batch_L, Batch_R, Count);
         end if;
      end if;
   end Feed_Stage2_And_3_Q14;

   procedure Feed_Gaussian_Q14
     (State   : in out Audio_Processor_State;
      S_L     : I16;
      S_R     : I16;
      Batch_L : in out Q14_Batch;
      Batch_R : in out Q14_Batch;
      Count   : in out Batch_Count)
     with Global => null,
          Pre    => Count <= Max_Batch_Frames,
          Post   => Count <= Max_Batch_Frames
                    and then State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
   is
      G_L : Q14_Sample;
      G_R : Q14_Sample := 0;
   begin
      State.Gauss_Last_L := S_L;
      State.Gauss_Last_R := S_R;

      if State.Gauss_Seen = 0 then
         State.Gauss_Hist_L := (S_L, S_L, S_L);
         State.Gauss_Hist_R := (S_R, S_R, S_R);
         State.Gauss_Seen   := 1;
         return;
      elsif State.Gauss_Seen = 1 then
         State.Gauss_Hist_L (2) := S_L;
         State.Gauss_Hist_R (2) := S_R;
         State.Gauss_Seen       := 2;
      else
         State.Gauss_Hist_L (0) := State.Gauss_Hist_L (1);
         State.Gauss_Hist_L (1) := State.Gauss_Hist_L (2);
         State.Gauss_Hist_L (2) := S_L;
         State.Gauss_Hist_R (0) := State.Gauss_Hist_R (1);
         State.Gauss_Hist_R (1) := State.Gauss_Hist_R (2);
         State.Gauss_Hist_R (2) := S_R;
      end if;

      G_L := Eval_Gaussian_Q14 (State.Gauss_Hist_L);
      if State.Channels = 2 then
         G_R := Eval_Gaussian_Q14 (State.Gauss_Hist_R);
      end if;
      Feed_Stage2_And_3_Q14 (State, G_L, G_R, Batch_L, Batch_R, Count);
   end Feed_Gaussian_Q14;

   --  Run one input frame through Stages 1 -> 2 -> 3, returning 0 .. Max_Batch_Frames
   --  Q14 output frames in (Batch_L, Batch_R).
   procedure Step_Input_Frame_Q14
     (State   : in out Audio_Processor_State;
      In_L    : I16;
      In_R    : I16;
      Batch_L : out Q14_Batch;
      Batch_R : out Q14_Batch;
      Count   : out Batch_Count)
     with Global => null,
          Post   => Count <= Max_Batch_Frames
                    and then State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
   is
      S_L : I16 := In_L;
      S_R : I16 := (if State.Channels = 2 then In_R else 0);
      Q_L : Q14_Sample := Clamp_Q14 (I64 (S_L) * 16_384);
      Q_R : Q14_Sample := Clamp_Q14 (I64 (S_R) * 16_384);
   begin
      Batch_L := (others => 0);
      Batch_R := (others => 0);
      Count   := 0;

      if State.Opts.De_Emphasis then
         Step_De_Emphasis_Q14 (S_L, State.Src_Rate, State.Deemph_X_L, State.Deemph_Y_L, Q_L);
         S_L := Clamp_I16_From_I64 (Round_Div_I64 (I64 (Q_L), 16_384));
         if State.Channels = 2 then
            Step_De_Emphasis_Q14 (S_R, State.Src_Rate, State.Deemph_X_R, State.Deemph_Y_R, Q_R);
            S_R := Clamp_I16_From_I64 (Round_Div_I64 (I64 (Q_R), 16_384));
         end if;
      end if;

      if State.Opts.DC_Remove then
         Step_DC_Blocker_Q14 (S_L, State.DC_Prev_In_L, State.DC_Prev_Out_L, Q_L);
         if State.Channels = 2 then
            Step_DC_Blocker_Q14 (S_R, State.DC_Prev_In_R, State.DC_Prev_Out_R, Q_R);
         end if;

         if State.Fade_In_Pos < Fade_Frame_Count then
            declare
               Gain : constant I64 := I64 (State.Fade_In_Pos);
               Den  : constant I64 := I64 (Fade_Frame_Count);
            begin
               Q_L := Clamp_Q14 ((I64 (Q_L) * Gain) / Den);
               if State.Channels = 2 then
                  Q_R := Clamp_Q14 ((I64 (Q_R) * Gain) / Den);
               end if;
            end;
            State.Fade_In_Pos := State.Fade_In_Pos + 1;
         end if;

         S_L := Clamp_I16_From_I64 (Round_Div_I64 (I64 (Q_L), 16_384));
         if State.Channels = 2 then
            S_R := Clamp_I16_From_I64 (Round_Div_I64 (I64 (Q_R), 16_384));
         end if;
      end if;

      if State.Opts.PS1_Gaussian then
         Feed_Gaussian_Q14 (State, S_L, S_R, Batch_L, Batch_R, Count);
      else
         Feed_Stage2_And_3_Q14 (State, Q_L, Q_R, Batch_L, Batch_R, Count);
      end if;
   end Step_Input_Frame_Q14;

   --  Stage 4 (16-bit): Quantize Q14 sample to I16 with optional HP-TPDF dither
   --  and 3rd-order Wannamaker psychoacoustic noise shaping (h3 = [1662, -1006, 112] / 1024).
   procedure Quantize_16_Channel
     (V_Q14     : Q14_Sample;
      Do_Dither : Boolean;
      Do_Shape  : Boolean;
      Rng_State : in out U32;
      Prev_U    : in out Dither_Uniform;
      Err_Hist  : in out Err_Hist_3;
      Out_Val   : out I16)
     with Global => null
   is
      D_Q14 : I64 := 0;
   begin
      if Do_Dither or else Do_Shape then
         Next_HP_TPDF_Q14 (Rng_State, Prev_U, D_Q14);
      end if;

      if Do_Shape then
         declare
            FB : constant I64 :=
              (1_662 * I64 (Err_Hist (0))
               - 1_006 * I64 (Err_Hist (1))
               + 112 * I64 (Err_Hist (2))) / 1_024;
            Pre     : constant I64 := I64 (V_Q14) - FB;
            Y       : constant I16 := Clamp_I16_From_I64 (Round_Div_I64 (Pre + D_Q14, 16_384));
            Err_New : constant I64 := I64 (Y) * 16_384 - Pre;
         begin
            Err_Hist (2) := Err_Hist (1);
            Err_Hist (1) := Err_Hist (0);
            Err_Hist (0) := Clamp_Err (Err_New);
            Out_Val      := Y;
         end;
      else
         Out_Val := Clamp_I16_From_I64 (Round_Div_I64 (I64 (V_Q14) + D_Q14, 16_384));
      end if;
   end Quantize_16_Channel;

   procedure Emit_Batch_16
     (State     : in out Audio_Processor_State;
      Batch_L   : Q14_Batch;
      Batch_R   : Q14_Batch;
      Count     : Batch_Count;
      Out_PCM   : in out I16_Array;
      Out_Count : in out Natural;
      Status    : in out Status_Code)
     with Global => null,
          Pre    => Out_PCM'First = 0
                    and then Out_Count <= Out_PCM'Length,
          Post   => Out_Count <= Out_PCM'Length
                    and then State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
   is
      Altered   : constant Boolean := Is_Signal_Altered (State);
      Do_Dither : constant Boolean := Altered and then State.Opts.Dither;
      Do_Shape  : constant Boolean := Altered and then State.Opts.Noise_Shape;
      Ch        : constant Channel_Count := State.Channels;
      Y_L, Y_R  : I16;
   begin
      if Status /= Ok or else Count = 0 then
         return;
      end if;

      for I in 0 .. Count - 1 loop
         pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
         pragma Loop_Invariant (State.Opts = State'Loop_Entry.Opts);
         pragma Loop_Invariant (State.Channels = Ch);
         pragma Loop_Invariant (State.Src_Rate = State'Loop_Entry.Src_Rate);
         pragma Loop_Invariant (State.Dst_Rate = State'Loop_Entry.Dst_Rate);
         pragma Loop_Invariant (State.Gain_Q14 = State'Loop_Entry.Gain_Q14);

         if Out_PCM'Length - Out_Count < Ch then
            Status := Buffer_Too_Small;
            return;
         end if;

         Quantize_16_Channel
           (Batch_L (I), Do_Dither, Do_Shape,
            State.Dither_RNG_L, State.Dither_Prev_L, State.NS_Err_L, Y_L);
         Out_PCM (Out_Count) := Y_L;
         if Ch = 2 then
            Quantize_16_Channel
              (Batch_R (I), Do_Dither, Do_Shape,
               State.Dither_RNG_R, State.Dither_Prev_R, State.NS_Err_R, Y_R);
            Out_PCM (Out_Count + 1) := Y_R;
         end if;
         Out_Count := Out_Count + Ch;
      end loop;
   end Emit_Batch_16;

   procedure Emit_Batch_24
     (Channels  : Channel_Count;
      Batch_L   : Q14_Batch;
      Batch_R   : Q14_Batch;
      Count     : Batch_Count;
      Out_PCM   : in out I32_Array;
      Out_Count : in out Natural;
      Status    : in out Status_Code)
     with Global => null,
          Pre    => Out_PCM'First = 0
                    and then Out_Count <= Out_PCM'Length,
          Post   => Out_Count <= Out_PCM'Length
   is
   begin
      if Status /= Ok or else Count = 0 then
         return;
      end if;

      for I in 0 .. Count - 1 loop
         pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
         if Out_PCM'Length - Out_Count < Channels then
            Status := Buffer_Too_Small;
            return;
         end if;
         Out_PCM (Out_Count) := Clamp_PCM24_From_I64 (Round_Div_I64 (I64 (Batch_L (I)), 64));
         if Channels = 2 then
            Out_PCM (Out_Count + 1) := Clamp_PCM24_From_I64 (Round_Div_I64 (I64 (Batch_R (I)), 64));
         end if;
         Out_Count := Out_Count + Channels;
      end loop;
   end Emit_Batch_24;

   procedure Drain_Limiter_Q14
     (State   : in out Audio_Processor_State;
      Batch_L : out Q14_Batch;
      Batch_R : out Q14_Batch;
      Count   : out Batch_Count)
     with Global => null,
          Post   => Count <= Max_Batch_Frames
                    and then State.Opts = State'Old.Opts
                    and then State.Channels = State'Old.Channels
                    and then State.Src_Rate = State'Old.Src_Rate
                    and then State.Dst_Rate = State'Old.Dst_Rate
                    and then State.Gain_Q14 = State'Old.Gain_Q14
   is
      N : constant LA_Fill := State.LA_Count;
   begin
      Batch_L := (others => 0);
      Batch_R := (others => 0);
      Count   := 0;

      if not Use_Limiter (State) or else N = 0 then
         return;
      end if;

      for K in 0 .. N - 1 loop
         pragma Loop_Invariant (Count = K);
         pragma Loop_Invariant (State.Opts = State'Loop_Entry.Opts);
         pragma Loop_Invariant (State.Channels = State'Loop_Entry.Channels);
         pragma Loop_Invariant (State.Src_Rate = State'Loop_Entry.Src_Rate);
         pragma Loop_Invariant (State.Dst_Rate = State'Loop_Entry.Dst_Rate);
         pragma Loop_Invariant (State.Gain_Q14 = State'Loop_Entry.Gain_Q14);
         pragma Loop_Invariant (State.LA_Pos = State'Loop_Entry.LA_Pos);

         declare
            Idx : constant LA_Index :=
              (if N < 16 then K else (State.LA_Pos + K) mod 16);
            D_L   : constant Q14_Sample := State.LA_L (Idx);
            D_R   : constant Q14_Sample := State.LA_R (Idx);
            Out_L : Q14_Sample;
            Out_R : Q14_Sample;
         begin
            Update_Limiter_Envelope (State, 0);
            Apply_Limiter_Gain (State.Lim_Peak, D_L, D_R, State.Channels, Out_L, Out_R);
            Batch_L (Count) := Out_L;
            Batch_R (Count) := Out_R;
            Count := Count + 1;
         end;
      end loop;

      State.LA_Count := 0;
      State.LA_Pos   := 0;
   end Drain_Limiter_Q14;

   procedure Process_Chunk
     (State       : in out Audio_Processor_State;
      In_PCM      : I16_Array;
      In_Count    : Natural;
      Out_PCM     : out I16_Array;
      Out_Count   : out Natural;
      Status      : out Status_Code)
   is
      Ch      : constant Channel_Count := State.Channels;
      Frames  : constant Natural       := In_Count / Ch;
      Batch_L : Q14_Batch;
      Batch_R : Q14_Batch;
      B_Count : Batch_Count;
      S_L     : I16;
      S_R     : I16;
   begin
      Out_PCM   := (others => 0);
      Out_Count := 0;
      Status    := Ok;

      for F in 0 .. Frames - 1 loop
         pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
         pragma Loop_Invariant (State.Channels = Ch);
         declare
            Idx : constant Natural := F * Ch;
         begin
            S_L := In_PCM (Idx);
            S_R := (if Ch = 2 then In_PCM (Idx + 1) else 0);
         end;

         Step_Input_Frame_Q14 (State, S_L, S_R, Batch_L, Batch_R, B_Count);
         Emit_Batch_16 (State, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
         if Status /= Ok then
            return;
         end if;
      end loop;
   end Process_Chunk;

   procedure Process_Chunk_24
     (State       : in out Audio_Processor_State;
      In_PCM      : I16_Array;
      In_Count    : Natural;
      Out_PCM     : out I32_Array;
      Out_Count   : out Natural;
      Status      : out Status_Code)
   is
      Ch      : constant Channel_Count := State.Channels;
      Frames  : constant Natural       := In_Count / Ch;
      Batch_L : Q14_Batch;
      Batch_R : Q14_Batch;
      B_Count : Batch_Count;
      S_L     : I16;
      S_R     : I16;
   begin
      Out_PCM   := (others => 0);
      Out_Count := 0;
      Status    := Ok;

      for F in 0 .. Frames - 1 loop
         pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
         pragma Loop_Invariant (State.Channels = Ch);
         declare
            Idx : constant Natural := F * Ch;
         begin
            S_L := In_PCM (Idx);
            S_R := (if Ch = 2 then In_PCM (Idx + 1) else 0);
         end;

         Step_Input_Frame_Q14 (State, S_L, S_R, Batch_L, Batch_R, B_Count);
         Emit_Batch_24 (Ch, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
         if Status /= Ok then
            return;
         end if;
      end loop;
   end Process_Chunk_24;

   procedure Flush_Processor
     (State     : in out Audio_Processor_State;
      Out_PCM   : out I16_Array;
      Out_Count : out Natural;
      Status    : out Status_Code)
   is
      Batch_L : Q14_Batch := (others => 0);
      Batch_R : Q14_Batch := (others => 0);
      B_Count : Batch_Count := 0;
   begin
      Out_PCM   := (others => 0);
      Out_Count := 0;
      Status    := Ok;

      --  Phase A: Drain 1-frame PS1 Gaussian lookahead
      if State.Opts.PS1_Gaussian and then State.Gauss_Seen > 0 then
         Feed_Gaussian_Q14
           (State, State.Gauss_Last_L, State.Gauss_Last_R, Batch_L, Batch_R, B_Count);
         Emit_Batch_16 (State, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
         if Status /= Ok then
            return;
         end if;
      end if;

      --  Phase B: Drain 16-frame AA pre-filter lookahead when downsampling
      if State.Dst_Rate < State.Src_Rate and then State.AA_Frames_Seen > 0 then
         declare
            AA_Tail_L : constant I16 := State.AA_Last_L;
            AA_Tail_R : constant I16 := State.AA_Last_R;
         begin
            for K in 1 .. 16 loop
               pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
               pragma Loop_Invariant (State.Dst_Rate < State.Src_Rate);
               pragma Loop_Invariant (State.Opts = State'Loop_Entry.Opts);
               B_Count := 0;
               Feed_Downsample_Q14 (State, AA_Tail_L, AA_Tail_R, Batch_L, Batch_R, B_Count);
               Emit_Batch_16 (State, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
               if Status /= Ok then
                  return;
               end if;
            end loop;
         end;
      end if;

      --  Phase C: Drain 4-frame Lanczos-4 resampler lookahead
      if State.Dst_Rate /= State.Src_Rate and then State.In_Frames_Seen > 0 then
         declare
            Tail_L : constant I16 := State.Last_L;
            Tail_R : constant I16 := State.Last_R;
         begin
            for K in 1 .. 4 loop
               pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
               pragma Loop_Invariant (State.Opts = State'Loop_Entry.Opts);
               B_Count := 0;
               Feed_Resampler_Q14 (State, Tail_L, Tail_R, Batch_L, Batch_R, B_Count);
               Emit_Batch_16 (State, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
               if Status /= Ok then
                  return;
               end if;
            end loop;
         end;
      end if;

      --  Phase D: Drain 16-frame True-Peak Limiter lookahead
      if Use_Limiter (State) and then State.LA_Count > 0 then
         Drain_Limiter_Q14 (State, Batch_L, Batch_R, B_Count);
         Emit_Batch_16 (State, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
      end if;
   end Flush_Processor;

   procedure Flush_Processor_24
     (State     : in out Audio_Processor_State;
      Out_PCM   : out I32_Array;
      Out_Count : out Natural;
      Status    : out Status_Code)
   is
      Ch      : constant Channel_Count := State.Channels;
      Batch_L : Q14_Batch := (others => 0);
      Batch_R : Q14_Batch := (others => 0);
      B_Count : Batch_Count := 0;
   begin
      Out_PCM   := (others => 0);
      Out_Count := 0;
      Status    := Ok;

      if State.Opts.PS1_Gaussian and then State.Gauss_Seen > 0 then
         Feed_Gaussian_Q14
           (State, State.Gauss_Last_L, State.Gauss_Last_R, Batch_L, Batch_R, B_Count);
         Emit_Batch_24 (Ch, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
         if Status /= Ok then
            return;
         end if;
      end if;

      if State.Dst_Rate < State.Src_Rate and then State.AA_Frames_Seen > 0 then
         declare
            AA_Tail_L : constant I16 := State.AA_Last_L;
            AA_Tail_R : constant I16 := State.AA_Last_R;
         begin
            for K in 1 .. 16 loop
               pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
               pragma Loop_Invariant (State.Dst_Rate < State.Src_Rate);
               pragma Loop_Invariant (State.Opts = State'Loop_Entry.Opts);
               B_Count := 0;
               Feed_Downsample_Q14 (State, AA_Tail_L, AA_Tail_R, Batch_L, Batch_R, B_Count);
               Emit_Batch_24 (Ch, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
               if Status /= Ok then
                  return;
               end if;
            end loop;
         end;
      end if;

      if State.Dst_Rate /= State.Src_Rate and then State.In_Frames_Seen > 0 then
         declare
            Tail_L : constant I16 := State.Last_L;
            Tail_R : constant I16 := State.Last_R;
         begin
            for K in 1 .. 4 loop
               pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
               pragma Loop_Invariant (State.Opts = State'Loop_Entry.Opts);
               B_Count := 0;
               Feed_Resampler_Q14 (State, Tail_L, Tail_R, Batch_L, Batch_R, B_Count);
               Emit_Batch_24 (Ch, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
               if Status /= Ok then
                  return;
               end if;
            end loop;
         end;
      end if;

      if Use_Limiter (State) and then State.LA_Count > 0 then
         Drain_Limiter_Q14 (State, Batch_L, Batch_R, B_Count);
         Emit_Batch_24 (Ch, Batch_L, Batch_R, B_Count, Out_PCM, Out_Count, Status);
      end if;
   end Flush_Processor_24;

   procedure Apply_Fade_Out
     (PCM          : in out I16_Array;
      Sample_Count : Natural;
      Channels     : Channel_Count)
   is
      Total_Frames : constant Natural := Sample_Count / Channels;
      Fade_N       : constant Natural := Natural'Min (Total_Frames, Fade_Frame_Count);
      Start_F      : constant Natural := Total_Frames - Fade_N;
   begin
      if Fade_N = 0 then
         return;
      end if;

      for I in 0 .. Fade_N - 1 loop
         declare
            Frame_Idx : constant Natural := Start_F + I;
            Rem_Gain  : constant I32     := I32 (Fade_N - 1 - I);
            Den       : constant I32     := I32 (Fade_N);
            Base      : constant Natural := Frame_Idx * Channels;
         begin
            PCM (Base) := Clamp_I16 (Round_Div_I32 (I32 (PCM (Base)) * Rem_Gain, Den));
            if Channels = 2 then
               PCM (Base + 1) := Clamp_I16 (Round_Div_I32 (I32 (PCM (Base + 1)) * Rem_Gain, Den));
            end if;
         end;
      end loop;
   end Apply_Fade_Out;

   procedure Apply_Fade_Out_24
     (PCM          : in out I32_Array;
      Sample_Count : Natural;
      Channels     : Channel_Count)
   is
      Total_Frames : constant Natural := Sample_Count / Channels;
      Fade_N       : constant Natural := Natural'Min (Total_Frames, Fade_Frame_Count);
      Start_F      : constant Natural := Total_Frames - Fade_N;
   begin
      if Fade_N = 0 then
         return;
      end if;

      for I in 0 .. Fade_N - 1 loop
         declare
            Frame_Idx : constant Natural := Start_F + I;
            Rem_Gain  : constant I64     := I64 (Fade_N - 1 - I);
            Den       : constant I64     := I64 (Fade_N);
            Base      : constant Natural := Frame_Idx * Channels;
            V_L       : constant I64     := I64 (PCM (Base));
         begin
            PCM (Base) := Clamp_PCM24_From_I64 (Round_Div_I64 (V_L * Rem_Gain, Den));
            if Channels = 2 then
               PCM (Base + 1) :=
                 Clamp_PCM24_From_I64 (Round_Div_I64 (I64 (PCM (Base + 1)) * Rem_Gain, Den));
            end if;
         end;
      end loop;
   end Apply_Fade_Out_24;

   --  =========================================================================
   --  Pure-Integer ITU-R BS.1770-4 K-Weighted Integrated Loudness Meter (Q24)
   --  =========================================================================

   type K_Rate_Tier is (KR_18900, KR_37800, KR_44100, KR_48000);
   subtype K_Coeff is I64 range -50_000_000 .. 50_000_000;

   type K_Biquad_Coeffs is record
      B0 : K_Coeff;
      B1 : K_Coeff;
      B2 : K_Coeff;
      A1 : K_Coeff;
      A2 : K_Coeff;
   end record;

   type K_Coeff_Table is array (K_Rate_Tier) of K_Biquad_Coeffs;

   K_Stage1 : constant K_Coeff_Table :=
     (KR_18900 => (24_553_717, -33_870_698, 13_033_409, -20_685_610,  7_624_823),
      KR_37800 => (25_536_912, -43_088_406, 18_641_670, -26_986_281, 11_299_240),
      KR_44100 => (25_683_254, -44_476_064, 19_613_892, -27_911_501, 11_955_367),
      KR_48000 => (25_755_121, -45_159_168, 20_105_695, -28_364_556, 12_288_988));

   K_Stage2 : constant K_Coeff_Table :=
     (KR_18900 => (16_566_654, -33_133_309, 16_566_654, -33_131_977, 16_357_424),
      KR_37800 => (16_671_438, -33_342_876, 16_671_438, -33_342_541, 16_565_995),
      KR_44100 => (16_686_488, -33_372_976, 16_686_488, -33_372_729, 16_596_006),
      KR_48000 => (16_693_832, -33_387_664, 16_693_832, -33_387_456, 16_610_656));

   function Select_K_Tier (Rate : Sample_Rate_Hz) return K_Rate_Tier is
     (if Rate <= 28000 then KR_18900
      elsif Rate <= 40000 then KR_37800
      elsif Rate <= 46000 then KR_44100
      else KR_48000)
     with Global => null,
          Inline;

   procedure Step_K_Biquad
     (X_In : K_Filter_Val;
      C    : K_Biquad_Coeffs;
      St   : in out K_Biquad_State;
      Y    : out K_Filter_Val)
     with Global => null
   is
      Num : constant I64 :=
        C.B0 * X_In + C.B1 * St.X1 + C.B2 * St.X2 - C.A1 * St.Y1 - C.A2 * St.Y2;
      Acc : constant K_Filter_Val := Clamp_K_Val (Round_Div_I64 (Num, 16_777_216));
   begin
      St.X2 := St.X1;
      St.X1 := X_In;
      St.Y2 := St.Y1;
      St.Y1 := Acc;
      Y     := Acc;
   end Step_K_Biquad;

   function ISqrt_I64 (N : I64) return I64
     with Global => null,
          Pre    => N >= 0,
          Post   => ISqrt_I64'Result in 0 .. 3_037_000_499
   is
      Lo  : I64 := 0;
      Hi  : I64 := 3_037_000_499;
      Ans : I64 := 0;
   begin
      if N = 0 then
         return 0;
      end if;

      for Iter in 1 .. 33 loop
         pragma Loop_Invariant (Lo in 0 .. 3_037_000_500);
         pragma Loop_Invariant (Hi in 0 .. 3_037_000_499);
         pragma Loop_Invariant (Ans in 0 .. 3_037_000_499);
         exit when Lo > Hi;
         declare
            Mid : constant I64 := Lo + (Hi - Lo) / 2;
            Sq  : constant I64 := Mid * Mid;
         begin
            if Sq <= N then
               Ans := Mid;
               Lo  := Mid + 1;
            else
               exit when Mid = 0;
               Hi := Mid - 1;
            end if;
         end;
      end loop;
      return Ans;
   end ISqrt_I64;

   procedure Init_LUFS_Meter
     (Meter       : out LUFS_Meter_State;
      Sample_Rate : Sample_Rate_Hz;
      Channels    : Channel_Count)
   is
   begin
      Meter :=
        (Sample_Rate => Sample_Rate,
         Channels    => Channels,
         S1_L        => (others => 0),
         S1_R        => (others => 0),
         S2_L        => (others => 0),
         S2_R        => (others => 0),
         Frames      => 0,
         Sum_E_Q4    => 0);
   end Init_LUFS_Meter;

   procedure Feed_LUFS_Chunk
     (Meter    : in out LUFS_Meter_State;
      In_PCM   : I16_Array;
      In_Count : Natural)
   is
      Ch     : constant Channel_Count := Meter.Channels;
      Frames : constant Natural       := In_Count / Ch;
      Tier   : constant K_Rate_Tier   := Select_K_Tier (Meter.Sample_Rate);
      C1     : constant K_Biquad_Coeffs := K_Stage1 (Tier);
      C2     : constant K_Biquad_Coeffs := K_Stage2 (Tier);
      Y1_L, Y2_L : K_Filter_Val;
      Y1_R, Y2_R : K_Filter_Val;
   begin
      for F in 0 .. Frames - 1 loop
         pragma Loop_Invariant (Meter.Channels = Ch);
         exit when Meter.Frames = LUFS_Frames_T'Last;
         declare
            Idx   : constant Natural      := F * Ch;
            X_L   : constant K_Filter_Val := I64 (In_PCM (Idx)) * 16_384;
            E_L   : I64;
            E_R   : I64 := 0;
            Frame_E : I64;
         begin
            Step_K_Biquad (X_L, C1, Meter.S1_L, Y1_L);
            Step_K_Biquad (Y1_L, C2, Meter.S2_L, Y2_L);
            --  Y2_L is Q14; Y_Q2 = Y2_L / 4096 (range +/-524287) -> Y_Q2^2 / 256 = Y_I16^2 / 16
            declare
               Q2_L : constant I64 := Y2_L / 4_096;
            begin
               E_L := (Q2_L * Q2_L) / 256;
            end;

            if Ch = 2 then
               declare
                  X_R : constant K_Filter_Val := I64 (In_PCM (Idx + 1)) * 16_384;
               begin
                  Step_K_Biquad (X_R, C1, Meter.S1_R, Y1_R);
                  Step_K_Biquad (Y1_R, C2, Meter.S2_R, Y2_R);
                  declare
                     Q2_R : constant I64 := Y2_R / 4_096;
                  begin
                     E_R := (Q2_R * Q2_R) / 256;
                  end;
               end;
            end if;

            Frame_E := E_L + E_R;
            if Meter.Sum_E_Q4 <= LUFS_Energy_T'Last - Frame_E then
               Meter.Sum_E_Q4 := Meter.Sum_E_Q4 + Frame_E;
            else
               Meter.Sum_E_Q4 := LUFS_Energy_T'Last;
            end if;
            Meter.Frames := Meter.Frames + 1;
         end;
      end loop;
   end Feed_LUFS_Chunk;

   function Compute_Normalize_Gain_Q14
     (Meter : LUFS_Meter_State) return Gain_Scale_Q14
   is
      --  Target -16.0 LUFS: 10^((-16.0 + 0.691)/10) * 32768^2 / 16 = 1_976_424
      Target_Mean_E_Q4 : constant I64 := 1_976_424;
      Silence_Thresh   : constant I64 := 50; -- ~ -62 LUFS
      Mean_E           : I64;
      Ratio_Q28        : I64;
      Raw_Gain         : I64;
   begin
      if Meter.Frames = 0 then
         return Unity_Gain_Q14;
      end if;

      Mean_E := Meter.Sum_E_Q4 / Meter.Frames;
      if Mean_E < Silence_Thresh then
         return Unity_Gain_Q14;
      end if;

      Ratio_Q28 := (Target_Mean_E_Q4 * 268_435_456) / Mean_E;
      Raw_Gain  := ISqrt_I64 (Ratio_Q28);

      if Raw_Gain < I64 (Gain_Scale_Q14'First) then
         return Gain_Scale_Q14'First;
      elsif Raw_Gain > I64 (Gain_Scale_Q14'Last) then
         return Gain_Scale_Q14'Last;
      else
         return Gain_Scale_Q14 (Raw_Gain);
      end if;
   end Compute_Normalize_Gain_Q14;

end PSX.Audio.Enhance;
