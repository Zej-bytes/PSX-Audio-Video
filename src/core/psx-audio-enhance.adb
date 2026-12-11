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
      Tail_F : constant U64 := (if Dst_Rate < Src_Rate then 20 else 4);
      Est_F  : constant U64 := (Tail_F * U64 (Dst_Rate)) / U64 (Src_Rate) + 16;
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
         DC_Prev_In_L   => 0,
         DC_Prev_In_R   => 0,
         DC_Prev_Out_L  => 0,
         DC_Prev_Out_R  => 0,
         Fade_In_Pos    => 0,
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
         Dither_RNG_L   => 16#243F_6A88#,
         Dither_RNG_R   => 16#85A3_08D3#,
         Dither_Prev_L  => 0,
         Dither_Prev_R  => 0);
   end Init_Processor;

   --  1-pole DC blocker: y[n] = x[n] - x[n-1] + (32600 / 32768) * y[n-1]
   procedure Step_DC_Blocker
     (In_Sample  : I16;
      Prev_In    : in out DC_In_Sample;
      Prev_Out   : in out DC_Out_Scaled;
      Dither_Q14 : I64;
      Out_Val    : out I16)
     with Global => null,
          Pre    => Dither_Q14 in -16383 .. 16383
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
      Out_Val  := Clamp_I16_From_I64 (Round_Div_I64 (Y_Scaled + Dither_Q14 * 2, 32768));
   end Step_DC_Blocker;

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

   function Eval_Sinc_Tap
     (Hist       : Hist_Window;
      Phase_Num  : U64;
      Dst_Rate   : Sample_Rate_Hz;
      Dither_Q14 : I64) return I16
     with Global => null,
          Pre    => Phase_Num < U64 (Dst_Rate)
                    and then Dither_Q14 in -16383 .. 16383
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
      Interp      : I64;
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
      Interp := V0 + Scaled_Diff + Dither_Q14;
      return Clamp_I16_From_I64 (Round_Div_I64 (Interp, 16384));
   end Eval_Sinc_Tap;

   procedure Feed_Resampler_Frame
     (State     : in out Audio_Processor_State;
      S_L       : I16;
      S_R       : I16;
      Out_PCM   : in out I16_Array;
      Out_Count : in out Natural;
      Status    : in out Status_Code)
     with Global => null,
          Pre    => Out_PCM'First = 0
                    and then Out_Count <= Out_PCM'Length,
          Post   => Out_Count <= Out_PCM'Length
                    and then State.Opts = State.Opts'Old
                    and then State.Channels = State.Channels'Old
                    and then State.Src_Rate = State.Src_Rate'Old
                    and then State.Dst_Rate = State.Dst_Rate'Old
   is
      Dst_U64 : constant U64 := U64 (State.Dst_Rate);
      Src_U64 : constant U64 := U64 (State.Src_Rate);
      D_L     : I64;
      D_R     : I64 := 0;
   begin
      if Status /= Ok then
         return;
      end if;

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
         pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
         pragma Loop_Variant (Increases => State.Phase_Num);
         if Out_PCM'Length - Out_Count < State.Channels then
            Status := Buffer_Too_Small;
            return;
         end if;

         if State.Opts.Dither then
            Next_HP_TPDF_Q14 (State.Dither_RNG_L, State.Dither_Prev_L, D_L);
            if State.Channels = 2 then
               Next_HP_TPDF_Q14 (State.Dither_RNG_R, State.Dither_Prev_R, D_R);
            end if;
         else
            D_L := 0;
            D_R := 0;
         end if;

         Out_PCM (Out_Count) := Eval_Sinc_Tap (State.Hist_L, State.Phase_Num, State.Dst_Rate, D_L);
         if State.Channels = 2 then
            Out_PCM (Out_Count + 1) := Eval_Sinc_Tap (State.Hist_R, State.Phase_Num, State.Dst_Rate, D_R);
         end if;
         Out_Count       := Out_Count + State.Channels;
         State.Phase_Num := State.Phase_Num + Src_U64;
      end loop;

      State.Phase_Num := State.Phase_Num - Dst_U64;
   end Feed_Resampler_Frame;

   --  Feed one frame through the 33-tap anti-aliasing pre-filter (only when downsampling)
   --  before forwarding the band-limited sample into Feed_Resampler_Frame.
   procedure Feed_Downsample_Frame
     (State     : in out Audio_Processor_State;
      S_L       : I16;
      S_R       : I16;
      Out_PCM   : in out I16_Array;
      Out_Count : in out Natural;
      Status    : in out Status_Code)
     with Global => null,
          Pre    => Out_PCM'First = 0
                    and then Out_Count <= Out_PCM'Length
                    and then State.Dst_Rate < State.Src_Rate,
          Post   => Out_Count <= Out_PCM'Length
                    and then State.Opts = State.Opts'Old
                    and then State.Channels = State.Channels'Old
                    and then State.Src_Rate = State.Src_Rate'Old
                    and then State.Dst_Rate = State.Dst_Rate'Old
   is
      Tier : constant AA_Tier := Select_AA_Tier (State.Src_Rate, State.Dst_Rate);
      F_L  : I16;
      F_R  : I16 := 0;
   begin
      if Status /= Ok then
         return;
      end if;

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
      Feed_Resampler_Frame (State, F_L, F_R, Out_PCM, Out_Count, Status);
   end Feed_Downsample_Frame;

   procedure Process_Chunk
     (State       : in out Audio_Processor_State;
      In_PCM      : I16_Array;
      In_Count    : Natural;
      Out_PCM     : out I16_Array;
      Out_Count   : out Natural;
      Status      : out Status_Code)
   is
      Ch        : constant Channel_Count := State.Channels;
      Frames    : constant Natural       := In_Count / Ch;
      Need_Res  : constant Boolean       := State.Dst_Rate /= State.Src_Rate;
      Down_Res  : constant Boolean       := State.Dst_Rate < State.Src_Rate;
      S_L, S_R  : I16;
      D_L       : I64;
      D_R       : I64 := 0;
   begin
      Out_PCM   := (others => 0);
      Out_Count := 0;
      Status    := Ok;

      for F in 0 .. Frames - 1 loop
         pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
         pragma Loop_Invariant (State.Channels = Ch);
         pragma Loop_Invariant ((State.Dst_Rate /= State.Src_Rate) = Need_Res);
         pragma Loop_Invariant ((State.Dst_Rate < State.Src_Rate) = Down_Res);
         declare
            Idx : constant Natural := F * Ch;
         begin
            S_L := In_PCM (Idx);
            S_R := (if Ch = 2 then In_PCM (Idx + 1) else 0);
         end;

         if State.Opts.DC_Remove then
            if State.Opts.Dither and then not Need_Res then
               Next_HP_TPDF_Q14 (State.Dither_RNG_L, State.Dither_Prev_L, D_L);
               if Ch = 2 then
                  Next_HP_TPDF_Q14 (State.Dither_RNG_R, State.Dither_Prev_R, D_R);
               end if;
            else
               D_L := 0;
               D_R := 0;
            end if;

            Step_DC_Blocker (S_L, State.DC_Prev_In_L, State.DC_Prev_Out_L, D_L, S_L);
            if Ch = 2 then
               Step_DC_Blocker (S_R, State.DC_Prev_In_R, State.DC_Prev_Out_R, D_R, S_R);
            end if;

            if State.Fade_In_Pos < Fade_Frame_Count then
               declare
                  Gain : constant I32 := I32 (State.Fade_In_Pos);
                  Den  : constant I32 := I32 (Fade_Frame_Count);
               begin
                  S_L := Clamp_I16 (Round_Div_I32 (I32 (S_L) * Gain, Den));
                  if Ch = 2 then
                     S_R := Clamp_I16 (Round_Div_I32 (I32 (S_R) * Gain, Den));
                  end if;
               end;
               State.Fade_In_Pos := State.Fade_In_Pos + 1;
            end if;
         end if;

         if not Need_Res then
            if Out_PCM'Length - Out_Count < Ch then
               Status := Buffer_Too_Small;
               return;
            end if;
            Out_PCM (Out_Count) := S_L;
            if Ch = 2 then
               Out_PCM (Out_Count + 1) := S_R;
            end if;
            Out_Count := Out_Count + Ch;
         elsif Down_Res then
            Feed_Downsample_Frame (State, S_L, S_R, Out_PCM, Out_Count, Status);
            if Status /= Ok then
               return;
            end if;
         else
            Feed_Resampler_Frame (State, S_L, S_R, Out_PCM, Out_Count, Status);
            if Status /= Ok then
               return;
            end if;
         end if;
      end loop;
   end Process_Chunk;

   procedure Flush_Processor
     (State     : in out Audio_Processor_State;
      Out_PCM   : out I16_Array;
      Out_Count : out Natural;
      Status    : out Status_Code)
   is
      AA_Tail_L : constant I16 := State.AA_Last_L;
      AA_Tail_R : constant I16 := State.AA_Last_R;
   begin
      Out_PCM   := (others => 0);
      Out_Count := 0;
      Status    := Ok;

      if State.Dst_Rate = State.Src_Rate then
         return;
      end if;

      if State.Dst_Rate < State.Src_Rate then
         if State.AA_Frames_Seen = 0 then
            return;
         end if;
         --  Drain the 16-frame symmetric AA pre-filter lookahead into the resampler
         for K in 1 .. 16 loop
            pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
            pragma Loop_Invariant (State.Dst_Rate < State.Src_Rate);
            Feed_Downsample_Frame (State, AA_Tail_L, AA_Tail_R, Out_PCM, Out_Count, Status);
            if Status /= Ok then
               return;
            end if;
         end loop;
      end if;

      if State.In_Frames_Seen = 0 then
         return;
      end if;

      declare
         Tail_L : constant I16 := State.Last_L;
         Tail_R : constant I16 := State.Last_R;
      begin
         --  Feed 4 tail frames to drain the 4-frame Lanczos lookahead latency cleanly.
         for K in 1 .. 4 loop
            pragma Loop_Invariant (Out_Count <= Out_PCM'Length);
            Feed_Resampler_Frame (State, Tail_L, Tail_R, Out_PCM, Out_Count, Status);
            if Status /= Ok then
               return;
            end if;
         end loop;
      end;
   end Flush_Processor;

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

end PSX.Audio.Enhance;