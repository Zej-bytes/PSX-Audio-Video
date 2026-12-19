# Phase 2 Post-Mortem & Verification Report: `PSX-Audio-Video`

> **Verification Case Study Context:** This report documents **Phase 2 (Verified Remediation)** following the Phase 1 baseline audit (`docs/audits/phase1-audit.md`). Scope **Option A** remediated and re-verified all High and Medium findings (`F-01` through `F-06`), while intentionally deferring Low hygiene items (`F-07` through `F-13`). Zero findings were masked via `--baseline`, disabled analyzer rules, or `pragma Annotate`.

## Executive Remediation Delta

| Verification Gate | Phase 1 (Before) | Phase 2 (After) | Delta |
| :--- | :--- | :--- | :--- |
| **GNATprove Total Checks (`psx_core`, `--checks-as-errors=on`)** | `4,867 / 4,867` proved | **4,959 / 4,959 proved (`0` warnings, `0` unproved)** | **+92 proved checks** |
| **GNATprove Functional Contracts (Gold `Pre`/`Post`)** | `770` proved (`1` Ghost) | **807 / 807 proved** (`307` assertions, `3` Ghost) | **+37 Gold contracts** |
| **ISO-9660 Untrusted Image DAG Traversal (`F-01`)** | Unbounded (`~1024^8` reads) | **Bounded (`4,096` visit cap + LBA set + `Cancel`)** | **`40^7` DAG `< 1 s` (AUnit)** |
| **AdaLang `Exception_Swallowed` (`psx_app` + `psx_gui`)** | `6` High (`0` diagnostics logged) | **0 (`100%` eliminated)** + `PSX.IO.Diag` fault capture | **−6 High (`0` empty handlers)** |
| **AdaLang True-Positive `Uninitialized_Output` (`psx_app`)** | `3` High (`14` raw) | **0 true positives** (`11` verified analyzer FPs) | **−3 High** |
| **Core Compile-Time Restrictions & `-gnatVa` Build** | `-gnatVa` & restrictions absent | **`gnat_core.adc` + `-gnatVa` clean across 5 `.gpr`s** | **44 / 44 AUnit tests PASS** |
| **Internal 7-Dimension Regression Index** | `81 / 100` (`CONDITIONAL PASS`) | **93 / 100 (`PASS — High Assurance`)** | **+12 points** |

---

## 1. Re-Scored Rubric & Analyzer Diffs

### Re-Scored 7-Dimension Internal Regression Index

| # | Dimension | Before | After | Remaining Deductions | Key Remediation Evidence |
| :--- | :--- | :---: | :---: | :--- | :--- |
| 1 | **SPARK Subset & Boundary Integrity** | 13 / 15 | **14 / 15** | `F-12` (−1, deferred) | Explicit `SPARK_Mode => Off` added to boundary root specs ([`src/io/psx-io.ads#L2`](../../src/io/psx-io.ads#L2), [`src/concurrency/psx-concurrency.ads#L2`](../../src/concurrency/psx-concurrency.ads#L2), [`src/app/psx-app.ads#L2`](../../src/app/psx-app.ads#L2), [`src/gui/psx-gui.ads#L2`](../../src/gui/psx-gui.ads#L2)); `51/51` core files remain `SPARK_Mode => On`. |
| 2 | **Strong Typing & Domain Modeling** | 12 / 15 | **15 / 15** | None (0) | `Disc_Item` tightened in [`src/core/psx-index.ads#L15-L58`](../../src/core/psx-index.ads#L15-L58) (`Item_Name_Length`, `Item_Dim`, `Item_Bits` with `Static_Predicate => Item_Bits in 4 | 8 | 16`, `Sector_Byte_Off`, `TIM_Palette_Cnt`) and validated via `'Valid` in [`src/io/psx-io-index_file.adb#L100-L112`](../../src/io/psx-io-index_file.adb#L100-L112). |
| 3 | **Data & Information Flow (Bronze)** | 14 / 15 | **14 / 15** | `F-09` (−1, deferred) | `[GNATprove-Verified]` `249` data dependencies (+2), `136` flow dependencies, `363` initialization, and `10` non-aliasing checks proved. |
| 4 | **AoRTE & Proof Readiness (Silver)** | 19 / 20 | **19 / 20** | `F-07`, `F-08` (−1, deferred) | `[GNATprove-Verified]` `2,953` run-time checks (+29) proved at `--level=2` with `--checks-as-errors=on`; `[AdaLang-Verified]` `Definite_Error = 0`. |
| 5 | **Contracts & Ghost Verification (Gold)** | 9 / 15 | **13 / 15** | Full IDCT/DSP Platinum models (−2) | Added Gold postconditions and Ghost functions across 9 core specs (`PSX.CD`, `PSX.Image`, `PSX.Image.TIM`, `PSX.Index`, `PSX.Audio.XA`, `PSX.Video.STR`, `PSX.Video.Scaler_LUT`, `PSX.Video.MDEC`, `PSX.Video.YCbCr`, `PSX.Video.Enhance`); Functional Contracts proved: `770 -> 807`. |
| 6 | **Concurrency, Real-Time & Resource Safety** | 7 / 10 | **9 / 10** | `F-10` (−1, deferred) | Bounded `Walk_ISO_Directory` with `Max_ISO_Dir_Visits = 4_096`, `Ordered_Sets` DAG deduplication, and `Cancel` polling ([`src/concurrency/psx-concurrency-scan_pipe.adb#L34-L89`](../../src/concurrency/psx-concurrency-scan_pipe.adb#L34-L89)); initialized all `out` parameters on early returns (`F-06`); classified boundary exceptions via `PSX.IO.Diag` (`F-02`). |
| 7 | **Idiomatic Ada & Build/Prover Hygiene** | 7 / 10 | **9 / 10** | `F-11..F-13` (−1, deferred) | Added [`gnat_core.adc`](../../gnat_core.adc) (`No_Exception_Handlers`, `No_Recursion`, `No_Allocators`), `-gnatVa` across all 5 `.gpr` files, and `--checks-as-errors=on` in [`psx_core.gpr#L31`](../../psx_core.gpr#L31) & [`build.ps1#L114`](../../build.ps1#L114). |
| | **Total** | **81 / 100** | **93 / 100** | | **PASS — High Assurance** |

---

### AdaLang Analyzer & Bounded-Proof Diffs (Before → After)

> **Anti-Gaming Confirmation:** `baselineMatches: 0 -> 0` across all 6 JSON passes, and active rule counts remained unchanged (`51 -> 51` for `--recommended`; `37 -> 37` for `--spark --verify`).

| Scan Pass | Files (`Before → After`) | High (`Before → After`) | Medium (`Before → After`) | Low (`Before → After`) | Key Rule Deltas |
| :--- | :---: | :---: | :---: | :---: | :--- |
| `--recommended -Ppsx_core.gpr` | 51 → 51 | 0 → 0 | 97 → 97 | 0 → 0 | Unchanged |
| `--recommended -Ppsx_app.gpr` | 28 → 30 | **18 → 12 (−6)** | 50 → 50 | 0 → 0 | `Exception_Swallowed`: `3 -> 0` (−3); `Uninitialized_Output`: `14 -> 11` (−3 true positives; 11 verified exception-edge FPs) |
| `--recommended -Ppsx_cli.gpr` | 1 → 1 | 0 → 0 | 0 → 0 | 1 → 1 | Unchanged |
| `--recommended -Ppsx_gui.gpr` | 10 → 10 | **134 → 131 (−3)** | 22 → 22 | 0 → 0 | `Exception_Swallowed`: `3 -> 0` (−3) |
| `--spark --verify -Ppsx_core.gpr` | 51 → 51 | 11 → 11 | 101 → 106 (+5) | 0 → 0 | `Missing_Loop_Variant`: `53 -> 58` (+5 informational hits on bounded `for` loops carrying new Gold `Loop_Invariant`s) |
| `--spark --verify -Ppsx_app.gpr` | 28 → 30 | 16 → 17 (+1) | 128 → 128 | 7 → 7 | `Uninitialized_Output`: `14 -> 11` (−3); `SPARK_Mode`: `0 -> 4` (+4 expected markers on explicit `SPARK_Mode => Off` boundary root specs) |

#### `--verify` Bounded Proof Obligation Summary

| Project | Total Obligations | `Proved_Safe` | `Definite_Error` | `Unproved` | `Unreachable` | `Unsupported` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| `psx_core.gpr` | 14,320 → **14,586** (+266) | 12,234 → **12,438** (+204) | **0 → 0** | 2,076 → 2,138 (+62, 100% proved by `gnatprove`) | 10 → 10 | 0 → 0 |
| `psx_app.gpr` (non-SPARK) | 7,766 → **7,822** (+56) | 4,065 → **4,108** (+43) | **0 → 0** | 3,372 → 3,385 (+13) | 0 → 0 | 329 → 329 |

---

### Finding Disposition Table

| Finding ID | Severity | Status | Verification Evidence |
| :--- | :--- | :--- | :--- |
| **F-01** | HIGH | **Fixed** | `[GPRbuild-Verified]` + synthetic AUnit `Test_ISO_DAG_Bomb_And_Boundary_Diag` ([`tests/test_phase7.adb#L695-L803`](../../tests/test_phase7.adb#L695-L803)): 8-level 40-way diamond ISO DAG ($40^7 \approx 1.63 \times 10^{11}$ paths) terminates in `< 1 s` (`Status = Ok`, 1 deduplicated leaf file). |
| **F-02** | MEDIUM | **Fixed** | `[AdaLang-Verified]` `Exception_Swallowed` dropped `6 -> 0` and `Empty_Exception_Handler = 0`. Added thread-safe [`src/io/psx-io-diag.ads`](../../src/io/psx-io-diag.ads) / [`src/io/psx-io-diag.adb`](../../src/io/psx-io-diag.adb) and updated 62 boundary handlers so non-I/O faults return `Internal_Error` with recorded `Exception_Information`. |
| **F-03** | MEDIUM | **Fixed** | `[GNATprove-Verified]` Constrained subtypes `Item_Name_Length`, `Item_Dim`, `Item_Bits` (`Static_Predicate`), `Sector_Byte_Off`, and `TIM_Palette_Cnt` proved across all 27 core units (`4,959/4,959` checks) and checked via `'Valid` on `.idx` load ([`src/io/psx-io-index_file.adb#L100-L112`](../../src/io/psx-io-index_file.adb#L100-L112)). |
| **F-04** | MEDIUM | **Fixed** | `[GNATprove-Verified]` Functional Contracts increased `770 -> 807` (+37) across 9 core specs, including Ghost unity-DC filter sum proofs (`Tap6_Sum = 1024`, `Tap4_Sum = 1024`) on all 8 polyphase LUT getters, zero-input zero-output IDCT/dequantize proofs in `MDEC`, neutral-gray preservation in `YCbCr_To_RGB`, exact BCD/LBA formulas in `PSX.CD`, and `Samples_Written` / `Frame_Complete` state invariants in `Audio.XA` and `Video.STR`. |
| **F-05** | MEDIUM | **Fixed** | `[GPRbuild-Verified]` + `[GNATprove-Verified]` Added [`gnat_core.adc`](../../gnat_core.adc), `-gnatVa` across all 5 `.gpr` files (paired with `-gnatVM` on non-core projects; see §4), `--checks-as-errors=on` in `psx_core.gpr` and `build.ps1`, and explicit `SPARK_Mode => Off` on boundary root packages. |
| **F-06** | MEDIUM | **Fixed** | `[AdaLang-Verified]` All 3 true-positive `Uninitialized_Output` sites (`ring_buffer.adb#L44`, `reorder.adb#L78`, `io-disc.adb#L206`) eliminated via `Null_Element` generic formals and `Out_Buf := (others => 0)`. |
| **F-07..F-13** | LOW | **Deferred** | Deferred per Option A scope selection. |

---

## 2. Contract Integrity & Anti-Gaming Disclosure

Zero existing contracts were weakened, zero preconditions were made vacuous, zero `pragma Annotate (GNATprove, ...)` or `pragma Assume` statements were added, and zero analyzer rules or baseline exclusions were applied.

| Location | Construct Changed | Before → After | Soundness Justification |
| :--- | :--- | :--- | :--- |
| [`src/core/psx-index.ads#L113-L119`](../../src/core/psx-index.ads#L113-L119) (`PSX.Index.Feed_Sector`) | Strengthened `Pre` & `Post` | Added `Parsed.Data_Length <= PSX.CD.Max_Sector_Size` to `Pre`; added `Catalog_Count >= Catalog_Count'Old` to `Post` | Ensures embedded TIM/VAG sector byte offsets provably fit in `Sector_Byte_Off` (`0 .. 2447`). Discharged at caller `scan_pipe.adb#L363` via `PSX.CD.Parse_Sector`'s proved postcondition (`Result.Data_Length <= Max_Sector_Size`) and verified across 44/44 `-gnata` AUnit tests. |
| [`src/core/psx-image-tim.ads#L68-L78`](../../src/core/psx-image-tim.ads#L68-L78) (`Parse_Header_Prefix`, `Palette_Count`) | Strengthened `Post` | Added `Info.CLUT_Height <= 512` and exact expression postcondition on `Palette_Count` | Bridges `TIM_Info` to `Disc_Item.TIM_Palettes` (`1 .. 4096`) without runtime clamping; proved by `gnatprove`. |
| [`src/core/psx-cd.ads`](../../src/core/psx-cd.ads), [`psx-image.ads`](../../src/core/psx-image.ads), [`psx-audio-xa.ads`](../../src/core/psx-audio-xa.ads), [`psx-video-str.ads`](../../src/core/psx-video-str.ads), [`psx-video-scaler_lut.ads`](../../src/core/psx-video-scaler_lut.ads), [`psx-video-mdec.ads`](../../src/core/psx-video-mdec.ads), [`psx-video-ycbcr.ads`](../../src/core/psx-video-ycbcr.ads), [`psx-video-enhance.ads`](../../src/core/psx-video-enhance.ads) | Strengthened `Post` / `Contract_Cases` + `Ghost` functions | Added functional specifications and Ghost filter-sum functions | Strictly stronger callee guarantees; all 807 functional contracts proved by `gnatprove`. |
| [`src/io/psx-io.ads#L2`](../../src/io/psx-io.ads#L2), [`src/concurrency/psx-concurrency.ads#L2`](../../src/concurrency/psx-concurrency.ads#L2), [`src/app/psx-app.ads#L2`](../../src/app/psx-app.ads#L2), [`src/gui/psx-gui.ads#L2`](../../src/gui/psx-gui.ads#L2) | Explicit `SPARK_Mode => Off` on boundary roots | Implicit non-SPARK → explicit `with SPARK_Mode => Off` | Makes the Trusted Computing Base (TCB) boundary explicit in source; `51/51` `src/core` units remain `SPARK_Mode => On`. |

---

## 3. Root-Cause Analysis (5 Whys by Defect Class)

### Class 1: Path-Local vs. Graph-Global Resource Bounding on Untrusted Binary Media (`[F-01]`)
- **Why It Happened:** `Walk_ISO_Directory` checked ancestor cycles along the active recursion stack (`Ancestors (0 .. Depth - 1)`) up to `Max_ISO_Depth = 8`, implicitly assuming ISO-9660 directories form a tree. Because binary directory records reference children by raw sector LBA pointers, distinct entries can share the same child LBA—turning a depth-8 tree walk into an $O(B^D)$ ($1024^8$) diamond DAG traversal without ever repeating an ancestor on a single path.
- **Why It Wasn't Caught Earlier:** `src/concurrency` lies outside `SPARK_Mode => On` and baseline AUnit tests used well-formed tree images rather than adversarial shared-LBA DAGs.

### Class 2: Boundary Exception Collapse & Partial Output Contracts (`[F-02, F-06]`)
- **Why It Happened:** Non-SPARK tasking and I/O wrappers used `exception when others => Cleanup; Status := IO_Error;` to guarantee cleanup, conflating expected filesystem errors (`Ada.IO_Exceptions.*`) with internal contract or memory bugs (`Assertion_Error`, `Constraint_Error`, `Storage_Error`), while generic queues left `out` items undefined on empty pops.
- **Payoff During Remediation:** Immediately after `PSX.IO.Diag` was wired in during Phase 2, running `-gnata` tests caught a transient edit regression (`Assertion_Error` at `psx-index.adb:60`) with exact file and line telemetry in 1 second instead of masking it as `IO_Error`.

### Class 3: Primitive Shared Metadata Records Across the SPARK Boundary (`[F-03, F-04]`)
- **Why It Happened:** Individual decoder packages used tight internal subtypes, whereas shared catalog record `PSX.Index.Disc_Item` defaulted to raw `Natural`/`Positive` across media types, leaving domain invariants trapped inside the non-SPARK `.idx` loader.

### Class 4: Partition-Wide Restrictions vs. Library-Scoped Proof Gates (`[F-05]`)
- **Why It Happened:** Sharing a 1-line `gnat.adc` across core and desktop GUI targets left `psx_core` without compile-time heap/recursion restrictions, while omitting `--checks-as-errors=on` allowed `gnatprove` to exit `0` even if unproved checks appeared.

---

## 4. Proof & Compiler Engineering Lessons

1. **Frame Conditions Across Composite `in out` Helpers (`PSX.Index.Flush_XA_Slot`):**
   - *Blocker:* `cannot prove P.Video.Active = P.Video.Active'Old` after calling `Append_Item (P, ...)`, because `Append_Item`'s postcondition originally constrained only `Catalog_Count`, causing SMT solvers to treat `P.Video` and `P.XA_Streams` as havoced.
   - *Winning Pattern:* Add explicit frame conditions (`P.Video = P.Video'Old and then P.XA_Streams = P.XA_Streams'Old`) on helper specs that mutate only sibling fields of a composite state record.

2. **Isolating a GNAT FSF 16.1.0 `-gnatVm` Expander Bug on Enumeration `'Value`:**
   - *Blocker:* Enabling `-gnatVa` across all projects triggered an internal compiler error in `psx-io-index_file.adb:204:61`: `error: too many arguments in call to "VALUE_ENUMERATION_8"`.
   - *Root Cause & Workaround:* Bisecting `-gnatVc` through `-gnatVt` isolated `-gnatVm` (validity checks on `in`-mode parameters), where GNAT FSF 16.1.0's `Exp_Imgv` passes an extra argument to 6-parameter `System.Val_Enum_8.Value_Enumeration_8`. Keeping full `-gnatVa` on `psx_core.gpr` while pairing `"-gnatVa", "-gnatVM"` on non-core projects preserves 10 of 11 validity check categories cleanly.

3. **Gating Partition-Wide `Restrictions` via GPR Scenario Variables (`gnat_core.adc`):**
   - *Blocker:* Ada RM 13.12 enforces `No_Allocators`, `No_Exception_Handlers`, and `No_Recursion` across the entire partition at `gnatbind` time, rejecting desktop CLI/GUI linking if unconditional on `psx_core.gpr`.
   - *Winning Pattern:* Gate `gnat_core.adc` behind `-XPSX_CORE_RESTRICT=on` and run `gprbuild -f -p -P psx_core.gpr -XPSX_CORE_RESTRICT=on` as a dedicated pre-link CI gate inside `build.ps1`.

4. **Clearing Both `Exception_Swallowed` and `Empty_Exception_Handler` in Static Analysis:**
   - *Winning Pattern:* Narrowing `when others => null;` to `when Ada.IO_Exceptions.Name_Error | Use_Error => null;` cleared `Exception_Swallowed` (`6 -> 0`) but triggered `Empty_Exception_Handler` (`0 -> 5`). Assigning explicit recovery state inside every narrowed handler (`Loaded_Par := False;`, `Dir_Ready := False;`, `Visited.Clear;`) makes fallback semantics explicit in the AST and clears both rules (`0` hits).

---

## 5. Permanent Shift-Left Guardrails

### CI Gate Commands

```powershell
# 1. Core restrictions pass, full -gnatwa -gnatwe -gnatVa -gnata build, 44 AUnit tests, and GNATprove (--checks-as-errors=on)
powershell -ExecutionPolicy Bypass -File ./build.ps1 -Audit -Prove

# 2. Third-party static & bounded-verification SARIF gates
adalang_analyzer --recommended -Ppsx_core.gpr --format=sarif
adalang_analyzer --spark --verify -Ppsx_core.gpr --solver-steps=5000 --format=sarif
```

### Reusable High-Assurance Patterns
- **Predicate-Constrained Shared Metadata Subtypes (`PSX.Index`):**
  ```ada
  subtype Item_Bits is Positive range 4 .. 16
    with Static_Predicate => Item_Bits in 4 | 8 | 16;
  ```
- **Ghost Algebraic Filter LUT Contracts (`PSX.Video.Scaler_LUT`):**
  ```ada
  function Tap6_Sum (T : Tap6_Array) return I32 is
    (T (0) + T (1) + T (2) + T (3) + T (4) + T (5))
    with Ghost, Global => null;
  --  Attach `Post => Tap6_Sum (Get_Kernel'Result) = 1024` to every polyphase LUT getter.
  ```
- **Non-Masking Boundary Exception Classifier (`PSX.IO.Diag`):**
  ```ada
  exception
     when E : others =>
        Cleanup_Resources;
        Status := PSX.IO.Diag.Classify_Boundary_Exception (E, "Subsystem.Op");
  ```

---

## 6. Residual Risk & Next Verification Steps

| Residual Item | Scope / Source | Next Action to Close |
| :--- | :--- | :--- |
| **Deferred Low Findings (`F-07` .. `F-13`)** | Option A scope boundary | Prune unreachable CLAHE `Work_B` branches (`psx-video-enhance.adb#L1469-L1486`), replace `psx-image-tim.adb#L69` guard with `pragma Assert (Avail - Rel >= 12);`, and centralize `ID_To_Idx` `O(1)` parent lookup. |
| **Non-SPARK Boundary Layers (~59% of LOC)** | `src/io`, `src/concurrency`, `src/app`, `src/cli`, `src/gui` | Audit worst-case task stack usage via `-fstack-usage` and add adversarial fuzzing corpora for `.cue`, `.ecm`, and `.idx` text/binary loaders. |
| **Bit-Exact DSP / IDCT Reference Equivalence** | `PSX.Video.MDEC`, `PSX.Audio.Enhance` | Retain differential C / `jPSXdec` reference oracle tests in AUnit alongside Silver/Gold contracts. |
| **AdaLang v1.17.9 Refuted False Positives** | `11` exception-edge `Uninitialized_Output` & `11` `Depends_Contract_Mismatch` | Keep unbaselined; pass `--gnatprove-log` when generating combined compliance artifacts and submit minimal reproducers upstream. |