package body PSX.Video.Scaler_LUT
  with SPARK_Mode => On
is
   type Lanczos_2x_Table is array (0 .. 1) of Tap6_Array;
   type Lanczos_3x_Table is array (0 .. 2) of Tap6_Array;
   type Lanczos_4x_Table is array (0 .. 3) of Tap6_Array;
   type Lanczos_33_Table is array (Phase_33) of Tap6_Array;

   Lanczos_2x : constant Lanczos_2x_Table :=
     (0 => ( 8,  -70, 278, 913, -136, 31),
      1 => (31, -136, 913, 278,  -70,  8));

   Lanczos_3x : constant Lanczos_3x_Table :=
     (0 => (13,  -96,  392, 833, -150, 32),
      1 => ( 0,    0, 1024,   0,    0,  0),
      2 => (32, -150,  833, 392,  -96, 13));

   Lanczos_4x : constant Lanczos_4x_Table :=
     (0 => (16, -109, 450, 788, -152, 31),
      1 => ( 2,  -31, 124, 995,  -87, 21),
      2 => (21,  -87, 995, 124,  -31,  2),
      3 => (31, -152, 788, 450, -109, 16));

   Lanczos_33 : constant Lanczos_33_Table :=
     ( 0 => (   0,    0, 1024,    0,    0,    0),
       1 => (   6,  -25, 1022,   28,   -7,    0),
       2 => (  12,  -48, 1018,   57,  -15,    0),
       3 => (  17,  -69, 1009,   89,  -23,    1),
       4 => (  21,  -87,  995,  124,  -31,    2),
       5 => (  24, -103,  980,  160,  -40,    3),
       6 => (  27, -116,  962,  197,  -50,    4),
       7 => (  29, -128,  940,  237,  -60,    6),
       8 => (  31, -136,  913,  278,  -70,    8),
       9 => (  32, -143,  886,  320,  -80,    9),
      10 => (  32, -148,  855,  363,  -90,   12),
      11 => (  32, -151,  822,  406,  -99,   14),
      12 => (  31, -152,  788,  450, -109,   16),
      13 => (  30, -151,  749,  495, -117,   18),
      14 => (  29, -148,  708,  539, -125,   21),
      15 => (  27, -144,  668,  583, -133,   23),
      16 => (  25, -139,  626,  626, -139,   25),
      17 => (  23, -133,  583,  668, -144,   27),
      18 => (  21, -125,  539,  708, -148,   29),
      19 => (  18, -117,  495,  749, -151,   30),
      20 => (  16, -109,  450,  788, -152,   31),
      21 => (  14,  -99,  406,  822, -151,   32),
      22 => (  12,  -90,  363,  855, -148,   32),
      23 => (   9,  -80,  320,  886, -143,   32),
      24 => (   8,  -70,  278,  913, -136,   31),
      25 => (   6,  -60,  237,  940, -128,   29),
      26 => (   4,  -50,  197,  962, -116,   27),
      27 => (   3,  -40,  160,  980, -103,   24),
      28 => (   2,  -31,  124,  995,  -87,   21),
      29 => (   1,  -23,   89, 1009,  -69,   17),
      30 => (   0,  -15,   57, 1018,  -48,   12),
      31 => (   0,   -7,   28, 1022,  -25,    6),
      32 => (   0,    0,    0, 1024,    0,    0));

   type Catmull_2x_Table is array (0 .. 1) of Tap4_Array;
   type Catmull_3x_Table is array (0 .. 2) of Tap4_Array;
   type Catmull_4x_Table is array (0 .. 3) of Tap4_Array;
   type Catmull_33_Table is array (Phase_33) of Tap4_Array;

   Catmull_2x : constant Catmull_2x_Table :=
     (0 => (-24, 232, 888, -72),
      1 => (-72, 888, 232, -24));

   Catmull_3x : constant Catmull_3x_Table :=
     (0 => (-38,  341, 797, -76),
      1 => (  0, 1024,   0,   0),
      2 => (-76,  797, 341, -38));

   Catmull_4x : constant Catmull_4x_Table :=
     (0 => (-45, 399, 745, -75),
      1 => ( -7,  93, 987, -49),
      2 => (-49, 987,  93,  -7),
      3 => (-75, 745, 399, -45));

   Catmull_33 : constant Catmull_33_Table :=
     ( 0 => (   0, 1024,    0,    0),
       1 => ( -15, 1021,   18,    0),
       2 => ( -28, 1014,   40,   -2),
       3 => ( -39, 1002,   65,   -4),
       4 => ( -49,  987,   93,   -7),
       5 => ( -57,  968,  124,  -11),
       6 => ( -63,  944,  158,  -15),
       7 => ( -68,  917,  194,  -19),
       8 => ( -72,  888,  232,  -24),
       9 => ( -74,  855,  272,  -29),
      10 => ( -76,  821,  313,  -34),
      11 => ( -76,  784,  356,  -40),
      12 => ( -75,  745,  399,  -45),
      13 => ( -73,  704,  443,  -50),
      14 => ( -71,  663,  487,  -55),
      15 => ( -68,  620,  532,  -60),
      16 => ( -64,  576,  576,  -64),
      17 => ( -60,  532,  620,  -68),
      18 => ( -55,  487,  663,  -71),
      19 => ( -50,  443,  704,  -73),
      20 => ( -45,  399,  745,  -75),
      21 => ( -40,  356,  784,  -76),
      22 => ( -34,  313,  821,  -76),
      23 => ( -29,  272,  855,  -74),
      24 => ( -24,  232,  888,  -72),
      25 => ( -19,  194,  917,  -68),
      26 => ( -15,  158,  944,  -63),
      27 => ( -11,  124,  968,  -57),
      28 => (  -7,   93,  987,  -49),
      29 => (  -4,   65, 1002,  -39),
      30 => (  -2,   40, 1014,  -28),
      31 => (   0,   18, 1021,  -15),
      32 => (   0,    0, 1024,    0));

   function Get_Lanczos_2x (Phase : Natural) return Tap6_Array is
   begin
      return Lanczos_2x (Phase);
   end Get_Lanczos_2x;

   function Get_Lanczos_3x (Phase : Natural) return Tap6_Array is
   begin
      return Lanczos_3x (Phase);
   end Get_Lanczos_3x;

   function Get_Lanczos_4x (Phase : Natural) return Tap6_Array is
   begin
      return Lanczos_4x (Phase);
   end Get_Lanczos_4x;

   function Get_Lanczos_33 (Phase : Phase_33) return Tap6_Array is
   begin
      return Lanczos_33 (Phase);
   end Get_Lanczos_33;

   function Get_Catmull_2x (Phase : Natural) return Tap4_Array is
   begin
      return Catmull_2x (Phase);
   end Get_Catmull_2x;

   function Get_Catmull_3x (Phase : Natural) return Tap4_Array is
   begin
      return Catmull_3x (Phase);
   end Get_Catmull_3x;

   function Get_Catmull_4x (Phase : Natural) return Tap4_Array is
   begin
      return Catmull_4x (Phase);
   end Get_Catmull_4x;

   function Get_Catmull_33 (Phase : Phase_33) return Tap4_Array is
   begin
      return Catmull_33 (Phase);
   end Get_Catmull_33;

end PSX.Video.Scaler_LUT;
