# PSX-Audio-Video — Ada 2012/2022 & SPARK 2014 Verification Audit

- **Date:** 2026-12-02
- **Calibration Scope:** Partitioned mixed-criticality audit (`src/core/` under full SPARK rules; `src/{io,concurrency,app,cli,gui}/` evaluated as the Win32 desktop / concurrent host shell)
- **Toolchain Policy:** Dual-toolchain pragmatic (`-gnat12` compatibility across GNAT Community 2021 + Alire GNATprove)

---

### 1. Executive Summary

- **Overall Score:** `80 / 100` *(No Hard-Fail Gate triggered under partitioned mixed-criticality calibration)*
- **Verdict:** `CONDITIONAL PASS`
- **SPARK Level:** **Silver (AoRTE) Achieved** in `src/core/` under `--warnings=continue` (`2,664 / 2,664` checks proved) vs. **Target:** Silver (pass) + **Gold readiness evaluation** (partial)
- **Confidence Level:** **High** — verified directly against live tool runs (`gprbuild -gnatwe`, `gnatprove --mode=all --level=2`, `test_suite.exe`, `spark_precheck.py`, GUI smoke check) and source inspection. Confidence caps only on Gold functional specs absent from `.ads` interfaces (`[Static Inspection]`).
- **Context & Calibration Applied:**
  - **Language / Profile:** Ada 2012/2022 (`-gnat12 -gnatwa -O2 -gnata`) + SPARK 2014 (`SPARK_Mode => On` on all 45 units in `src/core/`), global `pragma Detect_Blocking;` ([gnat.adc](../gnat.adc#L1)), concurrent desktop/CLI host shell (`src/io/`, `src/concurrency/`, `src/app/`, `src/cli/`, `src/gui/`).
  - **Tool-Verified Baseline:** `spark_precheck.py` reports `[PRECHECK PASS] 83 Ada/SPARK files verified clean`; all 5 GPR projects (`psx_core.gpr`, `psx_app.gpr`, `psx_cli.gpr`, `psx_gui.gpr`, `psx_tests.gpr`) pass `gprbuild -gnatwe` (`exit 0`); `bin\test_suite.exe` passes `32 / 32` tests; `gnatprove -P psx_core.gpr --mode=all --level=2 --warnings=continue` proves `2,664 / 2,664` checks (`0` Justified, `0` Unproved).
- **Top 3 Blockers:**
  1. `[F-01]` `gnatprove --warnings=error` fails (`exit 1`) on `pragma Unreferenced (Flags)` written as an `out` argument in [psx-audio-spu.adb](../src/core/psx-audio-spu.adb#L168-L187), currently masked by `--warnings=continue` in [psx_core.gpr](../psx_core.gpr#L24).
  2. `[F-02]` Unaligned `'Address` FFI overlays and missing upper-bound / `Item.Length <= Prop_Sz` / `Item.Value` checks in [psx-gui-gif.adb](../src/gui/psx-gui-gif.adb#L156-L175).
  3. `[F-05]` Gold-level verification gaps across `src/core/*.ads`: `0` `Depends =>` contracts, `0` `Ghost` models/lemmas, and missing `Post` specs on core video/utility packages (`PSX.Video.BS`, `PSX.Video.MDEC`, `PSX`).

---

### 2. Score Breakdown Table

| # | Dimension | Earned / Max | Deductions (Finding IDs) | Key Justification |
|---|---|---|---|---|
| 1 | **SPARK Subset & Boundary Integrity** | `13 / 15` | `-2` (`[F-02]`) | All 45 units in `src/core/` enforce `SPARK_Mode => On` with zero `Off` escapes, `Unchecked_Conversion`, `'Address`, `Suppress`, or `Annotate` (`[Tool-Verified]`). Deducted `-2` for unaligned/unbounded FFI `'Address` overlays in `src/gui/`. |
| 2 | **Strong Typing & Domain Modeling** | `11 / 15` | `-4` (`[F-04]`, `[F-03]`, `[F-02]`) | Zero `Float`/`Long_Float` in `src/core/`; strong scalar domain subtypes and `Dynamic_Predicate` on CD/STR. Deducted for raw `Integer` `-1` sentinels, `0` `'Valid`/`Type_Invariant` checks, and unchecked external sizes at I/O & FFI boundaries. |
| 3 | **Data & Information Flow (Bronze)** | `12 / 15` | `-3` (`[F-01]`, `[F-05]`) | `139` Data Dependencies, `240` Initialization checks, and `2` Non-Aliasing checks proved (`0` unproved). Deducted for the `Flags` `Unreferenced` flow warning (`--warnings=error` failure) and `0` explicit `Depends =>` / `Initializes` contracts (`Flow Dependencies: 0`). |
| 4 | **AoRTE & Proof Readiness (Silver)** | `18 / 20` | `-2` (`[F-01]`, `[F-06]`) | `2,664 / 2,664` checks proved (`1,691` Run-time, `149` Assertions, `369` Contracts, `74` Termination, `0` Justified/Unproved). Deducted for `--warnings=continue` masking `[F-01]`, the `65,660`-step nonlinear VC hotspot (`[F-06]`), and `151` SARIF suppressed/warning items. |
| 5 | **Contracts & Ghost Verification (Gold/Platinum)** | `10 / 15` | `-5` (`[F-05]`) | Structural `Pre`/`Post` safety guards cover CD, TIM, STR, SPU, and XA. Gold readiness deductions for missing `Post`/`Pre` specs on `MDEC`/`BS`/`Clamp_*`, `0` `Depends`, `0` `Contract_Cases`, `0` `Subprogram_Variant`, and `0` `Ghost` lemmas. |
| 6 | **Concurrency, Real-Time & Resource Safety** | `8 / 10` | `-2` (`[F-07]`) | Global `Detect_Blocking`, lock-free `SPARK_Mode => On` worker decoders, clean task joining/drain/cancellation (`[Tool-Verified]`). Deducted for a `129,024`-byte stack buffer per frame in `Produce_Frame`, heap dealloc/`Unbounded_String` inside protected bodies, and no explicit `Priority` ceilings. |
| 7 | **Idiomatic Ada & Build/Prover Hygiene** | `8 / 10` | `-2` (`[F-01]`, `[F-08]`) | Clean `.ads`/`.adb` split, all 5 `.gpr` files pass `-gnatwe`, automated `build.ps1 -Prove`. Deducted for `--warnings=continue` in `psx_core.gpr`, `-gnatwe` omitted from `.gpr` switches, and package-level `use` clauses in host/IO units. |
| | **Total** | **`80 / 100`** | | **No Hard-Fail Gate triggered** |

---

### 3. Findings Register

#### `[F-01]` `[HIGH]` `pragma Unreferenced (Flags)` on written `out` parameter breaks `gnatprove --warnings=error`
- **Location:** [psx-audio-spu.adb](../src/core/psx-audio-spu.adb#L168-L187) (`PSX.Audio.SPU.Decode_Stream`), [psx_core.gpr](../psx_core.gpr#L24)
- **Dimension & Status:** Dimension 3, 4, 7 | `[Tool-Verified]`
- **Issue:** `Decode_Stream` declares `Flags : SPU_Flags; pragma Unreferenced (Flags);` and passes `Flags` as an `out` parameter to `Decode_Block`. `gnatprove --mode=all --level=2 --warnings=error` fails with `exit 1` (`warning: aspect Unreferenced specified for "Flags" [enabled by default]`), which is masked by `--warnings=continue` at `psx_core.gpr:24`.
- **Fix:** Remove `pragma Unreferenced (Flags)` and inspect `Flags` explicitly (or handle loop-end/mute semantics via `Flags.Loop_End` / `Flags.Loop_Start`):

```ada
      Flags : SPU_Flags;
   begin
      for B in 0 .. Num_Blocks - 1 loop
         ...
         Decode_Block
           (Data       => Data,
            Offset     => Block_Off,
            State      => State,
            Out_PCM    => Block_PCM,
            Flags      => Flags);
         if Flags.Loop_Start then
            null; -- or record/propagate loop marker if required
         end if;
```

  Then switch [psx_core.gpr](../psx_core.gpr#L24) from `--warnings=continue` to `--warnings=error`.
- **Verification:** `alr -n exec -- gnatprove -P psx_core.gpr --mode=all --level=2 --warnings=error -j0` exits `0`.

---

#### `[F-02]` `[HIGH]` Unaligned `'Address` overlay and unvalidated GDI+ property length/pointer in GIF loader
- **Location:** [psx-gui-gif.adb](../src/gui/psx-gui-gif.adb#L156-L175) (`PSX.GUI.GIF`)
- **Dimension & Status:** Dimension 1, 2 | `[Static Inspection]`
- **Issue:** Line 156 allocates `Buf : aliased Byte_Array (0 .. Natural (Prop_Sz) - 1)` (1-byte aligned) with no ceiling check on `Prop_Sz` before `Natural (Prop_Sz)`. Line 163 overlays `Item : GpPropertyItem` via `for Item'Address use Buf (0)'Address;`, risking misaligned access to C struct fields/pointers on Win64. Line 174 overlays `Raw_D : U32_Arr` on `Item.Value` without verifying `Item.Value /= System.Null_Address` or that `Item.Length <= Prop_Sz`.
- **Fix:** Enforce explicit alignment, maximum buffer size, and pointer/length validation inside the GDI+ metadata range:

```ada
      Max_Prop_Bytes : constant := 65_536;
   begin
      if Prop_Sz >= 16 and then Prop_Sz <= Max_Prop_Bytes then
         declare
            Buf : aliased Byte_Array (0 .. Natural (Prop_Sz) - 1) := (others => 0);
            for Buf'Alignment use 8;
            Item : GpPropertyItem;
            for Item'Address use Buf (0)'Address;
            pragma Import (Ada, Item);
         begin
            ...
            if Item.Value /= System.Null_Address
              and then Item.Length >= 4
              and then Natural (Item.Length) <= Natural (Prop_Sz)
            then
               ...
            end if;
         end;
      end if;
```

- **Verification:** `gprbuild -q -c -f -P psx_gui.gpr -gnatwe` plus testing with valid and zero-length/malformed GIF property tags.

---

#### `[F-03]` `[HIGH]` Zero-byte allocation leak hazard and unguarded `File_Size -> Natural` cast in `Read_Entire_File`
- **Location:** [psx-io-files.adb](../src/io/psx-io-files.adb#L61-L67) (`PSX.IO.Files.Read_Entire_File`)
- **Dimension & Status:** Dimension 2 | `[Static Inspection]`
- **Issue:** Line 61 converts `Ada.Directories.Size (Path)` directly to `Natural` without a guard against `File_Size > File_Size (Natural'Last)`. On a 0-byte file (lines 62–67), line 62 allocates `Data := new Byte_Array (0 .. 0)` *before* checking `Size = 0`, then returns `Status := Truncated_Input` while leaving `Data /= null`. Callers that only call `Free_Bytes (Data)` when `Status = Ok` will leak that heap byte.
- **Fix:** Validate `File_Size` bounds before allocating, and leave `Data := null` whenever returning non-`Ok`:

```ada
      Raw_Size : constant Ada.Directories.File_Size := Ada.Directories.Size (Path);
   begin
      Data := null;
      if Raw_Size = 0 then
         Status := Truncated_Input;
         return;
      elsif Raw_Size > Ada.Directories.File_Size (Natural'Last) then
         Status := IO_Error;
         return;
      end if;
      Size := Natural (Raw_Size);
      Data := new Byte_Array (0 .. Size - 1);
```

- **Verification:** `gprbuild -q -c -f -P psx_tests.gpr -gnatwe` and verify with a 0-byte file test case that `Data = null` when `Status = Truncated_Input`.

---

#### `[F-04]` `[MEDIUM]` Raw `Integer` sentinel usage and absent `'Valid` / `Type_Invariant` domain guards
- **Location:** [psx-cd.ads](../src/core/psx-cd.ads#L106) (`MSF_To_LBA`), [psx-index.ads](../src/core/psx-index.ads#L24) (`Parent_ID`), [psx-video-enhance.adb](../src/core/psx-video-enhance.adb#L23) (`Clamp_Coord`)
- **Dimension & Status:** Dimension 2 | `[Static Inspection]`
- **Issue:** Three `SPARK_Mode => On` units fall back to raw `Integer` (`Parent_ID : Integer := -1;` at `psx-index.ads:24`, `MSF_To_LBA return Integer` at `psx-cd.ads:106`, `Clamp_Coord (Pos : Integer; ...)` at `psx-video-enhance.adb:23`). Additionally, there are `0` `'Valid` checks and `0` `Type_Invariant` / `Default_Initial_Condition` aspects across `src/core/*.ads`.
- **Fix:** Replace `-1` sentinels and raw `Integer` signatures with constrained subtypes (or discriminated `Has_Parent` option records):

```ada
   No_Parent_ID : constant Integer := -1;
   subtype Index_Link_ID is Integer range No_Parent_ID .. Max_Index_Items - 1;
   --  In Disc_Item:
   Parent_ID : Index_Link_ID := No_Parent_ID;
```

  And add `subtype LBA_Offset is Integer range -150 .. Sector_Count'Last;` for `MSF_To_LBA`.
- **Verification:** `alr -n exec -- gnatprove -P psx_core.gpr --mode=all --level=2 --warnings=error`.

---

#### `[F-05]` `[MEDIUM]` Gold-readiness gap: missing `Depends =>`, missing `Post`/`Pre` on MDEC/BS/Clamp, and zero `Ghost` models
- **Location:** [psx-video-bs.ads](../src/core/psx-video-bs.ads#L18-L65), [psx-video-mdec.ads](../src/core/psx-video-mdec.ads#L32-L48), [psx.ads](../src/core/psx.ads#L42-L49), plus all 24 `src/core/*.ads` specs
- **Dimension & Status:** Dimension 3, 5 | `[Tool-Verified]` (`Flow Dependencies: 0`) & `[Static Inspection]`
- **Issue:** Across all 24 specs in `src/core/`, there are `0` `Depends =>` contracts, `0` `Initializes`, `0` `Contract_Cases`, and `0` `Ghost` models/lemmas. `PSX.Video.BS` (`Parse_Header`, `Decode_Frame_RGB24`, `Decode_Bitstream_RGB24`) has `Pre =>` but no `Post =>`; `PSX.Video.MDEC` (`Dequantize_Block`, `IDCT_8x8`, `Decode_Block`) has `0` `Pre`/`Post`; `PSX.Clamp_I16`/`Clamp_U8` have no `Post` postconditions characterizing output bounds.
- **Fix:** Add explicit `Depends =>` and functional `Post =>` contracts (starting with leaf helpers and decoders):

```ada
   function Clamp_U8 (V : I32) return U8 is
     (if V < 0 then 0 elsif V > 255 then 255 else U8 (V))
     with Global  => null,
          Depends => (Clamp_U8'Result => V),
          Post    => I32 (Clamp_U8'Result) in 0 .. 255
                     and then (if V in 0 .. 255 then I32 (Clamp_U8'Result) = V),
          Inline;

   procedure Parse_Header
     (Data         : Byte_Array;
      Start_Offset : Natural;
      Header       : out BS_Header;
      Status       : out Status_Code)
     with Global  => null,
          Depends => (Header => (Data, Start_Offset),
                      Status => (Data, Start_Offset)),
          Post    => (if Status = Ok then Start_Offset <= Data'Length - BS_Header_Size);
```

- **Verification:** `alr -n exec -- gnatprove -P psx_core.gpr --mode=all --level=2` verifies non-zero `Flow Dependencies` and new `Functional Contracts`.

---

#### `[F-06]` `[MEDIUM]` Nonlinear 64-bit interpolation drives 65,660-step SMT hotspot in `Audio.Enhance`
- **Location:** [psx-audio-enhance.adb](../src/core/psx-audio-enhance.adb#L190-L198)
- **Dimension & Status:** Dimension 4 | `[Tool-Verified]`
- **Issue:** Line 198 evaluates `Interp := V0 + ((V1 - V0) * Rem_P) / Den;` over 64-bit `I64` after accumulating 8-tap polyphase products `V0`, `V1`. This accounts for GNATprove's highest solver effort (`max steps used for successful proof: 65660`, though `No check found with max time greater than 1 second`). Meanwhile, `gnatprove.sarif` records `151` warning/suppressed items (`101` `operator-reassociation`, `50` `array-initialization`).
- **Fix:** Bind `Diff : constant I64 := V1 - V0;` and assert bounded intermediate magnitudes so Alt-Ergo/Z3/CVC5 discharge the product and quotient with far fewer steps:

```ada
      Diff : constant I64 := V1 - V0;
      pragma Assert (V0 in -2_147_483_648 .. 2_147_483_647);
      pragma Assert (V1 in -2_147_483_648 .. 2_147_483_647);
      Interp := V0 + (Diff * Rem_P) / Den;
```

- **Verification:** Re-run `gnatprove -P psx_core.gpr --mode=all --level=2 --report=statistics` and confirm `max steps used` drops well below `65,660`.

---

#### `[F-07]` `[MEDIUM]` Large 129 KB per-frame stack buffer and heap alloc/dealloc inside GUI protected bodies
- **Location:** [psx-app-controller.adb](../src/app/psx-app-controller.adb#L901), [psx-gui-audio.adb](../src/gui/psx-gui-audio.adb#L41-L58), [psx-gui-window.adb](../src/gui/psx-gui-window.adb#L266-L286), [psx-gui-window.adb](../src/gui/psx-gui-window.adb#L404-L417)
- **Dimension & Status:** Dimension 6 | `[Static Inspection]`
- **Issue:**
  1. `Produce_Frame` declares `Frm_Buf : Byte_Array (0 .. PSX.Video.STR.Max_Demuxed_Frame - 1) := (others => 0);` (`129,024` bytes per [psx-video-str.ads](../src/core/psx-video-str.ads#L12)) directly on the caller's stack on every invocation.
  2. Protected bodies `Audio_Controller` (`psx-gui-audio.adb:41, 51, 58`) and `Preview_Box` (`psx-gui-window.adb:266-267, 285-286`) execute heap `Free_Bytes`/`Free_PCM`, and `Worker_Mailbox` (`psx-gui-window.adb:404, 417`) performs `To_Unbounded_String` allocations inside protected procedures, holding protected locks across allocator calls. No `Priority` ceilings are declared.
- **Fix:** Store `Frm_Buf` in `STR_Pipeline_Context` as a reusable heap buffer (freed on finalize), and pass replaced buffers back via `out` parameters so `Free_Bytes` / `Free_PCM` execute outside the protected object:

```ada
      procedure Take_And_Replace
        (New_Item : Preview_Payload;
         Old_Img  : out PSX.IO.Files.Byte_Array_Access;
         Old_PCM  : out PSX.App.Controller.Sample_Array_Access) is
      begin
         Old_Img := Pending.Img_BGRA;
         Old_PCM := Pending.Aud_PCM;
         Pending := New_Item;
      end Take_And_Replace;
   --  Caller calls Free_Bytes (Old_Img); Free_PCM (Old_PCM); outside Preview_Box.
```

- **Verification:** `.\build.ps1` + GUI preview/audio rapid-switch smoke test + CLI STR extraction test.

---

#### `[F-08]` `[LOW]` Build/prover warning policy (`--warnings=continue`, missing `-gnatwe` in `.gpr`) and package-level `use` clauses
- **Location:** [psx_core.gpr](../psx_core.gpr#L24), [psx_cli_main.adb](../src/cli/psx_cli_main.adb#L20-L24), [psx-app-controller.adb](../src/app/psx-app-controller.adb#L29-L30), [win32_bindings.ads](../src/gui/win32_bindings.ads#L8-L10), `src/io/psx-io-{cue,disc,index_file}.adb`
- **Dimension & Status:** Dimension 7 | `[Tool-Verified]` (all 5 `.gpr` files already pass `-gnatwe`) & `[Static Inspection]`
- **Issue:** Every `.gpr` compiles cleanly when `-gnatwe` is passed manually, yet none enable `-gnatwe` by default, and [psx_core.gpr](../psx_core.gpr#L24) sets `--warnings=continue`. Several host/IO packages also import full namespaces with `use` (`use Ada.Text_IO;`, `use Interfaces.C;`, etc.) instead of `use type` or qualified names.
- **Fix:** Add `-gnatwe` to `Compiler.Default_Switches ("Ada")` across the `.gpr` files, set `--warnings=error` in `psx_core.gpr` (once `[F-01]` is fixed), and narrow `use` clauses to `use type`.
- **Verification:** `gprbuild -q -c -f -P psx_cli.gpr` and `.\build.ps1 -Prove`.

---

### 4. GNATprove Risk & Proofability Forecast

| Construct / Location | Current State `[Tool-Verified]` | Proof / Scaling Risk | Recommended Action / Flags |
|---|---|---|---|
| `psx-audio-enhance.adb:198` (`((V1 - V0) * Rem_P) / Den`) | Proved at `65,660` steps (`<= 1s`) | Highest SMT nonlinearity hotspot; sensitive to `--level=2` timeouts under future changes | Factor `Diff := V1 - V0;` and assert range bounds (`[F-06]`); add a `Ghost` scaling lemma if step count stays high |
| `psx-audio-spu.adb:169,187` (`pragma Unreferenced (Flags)`) | Fails `--warnings=error` (`exit 1`) | Masks future genuine flow/aliasing warnings under `--warnings=continue` | Remove `Unreferenced` / inspect `Flags` (`[F-01]`) and switch to `--warnings=error` |
| `gnatprove.sarif` (`101` `operator-reassociation`, `50` `array-initialization`) | Warning/suppressed diagnostics (`151` total) | Potential missed associativity issues or redundant zeroing in hot loops | Keep explicit parentheses (`A + (B + C)`); review SARIF warnings selectively at `--level=2` |
| `psx-video-mdec.ads`, `psx-video-bs.ads` | Silver proved (`0` Gold `Post`/`Depends`) | Adding Gold `Post` specs on IDCT/quantization without intermediate lemmas risks nonlinear solver timeouts | Prove structural bounds first (`Post`), then introduce `Ghost` block-range invariants and step up to `--level=3 --prover=all` on `psx-video-mdec.adb` alone |

---

### 5. Recommended Verification Commands

```powershell
# 0. Initialize local GNAT 2021 + SPARK PATH (matches build.ps1)
$env:PATH = "C:\GNAT\2021\bin;C:\GNAT\2021\libexec\spark\bin;$env:PATH"

# 1. Strict SPARK structural boundary & import precheck
python spark_precheck.py src --strict-imports

# 2. Strict compiler build with warnings-as-errors across all 5 GPR projects
@("psx_core.gpr", "psx_app.gpr", "psx_cli.gpr", "psx_gui.gpr", "psx_tests.gpr") | ForEach-Object {
    gprbuild -q -c -f -P $_ -gnatwe
    if ($LASTEXITCODE -ne 0) { throw "Build failed on $_" }
}

# 3. Full SPARK flow & AoRTE proof (strict mode once [F-01] is fixed)
& "C:\Program Files\Alire\bin\alr.exe" -n exec -- gnatprove -P psx_core.gpr --mode=flow --warnings=error -j0
& "C:\Program Files\Alire\bin\alr.exe" -n exec -- gnatprove -P psx_core.gpr --mode=prove --level=2 --counterexamples=on --warnings=error --report=statistics -j0

# 4. Full build + unit suite (32/32 AUnit assertions)
.\build.ps1 -Prove
.\bin\test_suite.exe
```
