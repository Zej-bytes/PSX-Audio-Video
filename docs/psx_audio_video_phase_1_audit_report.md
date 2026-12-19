# Phase 1 Audit Report: `PSX-Audio-Video` (Ada 2012 / SPARK 2014)

> **Verification Case Study Context:** This report captures **Phase 1 (Baseline Audit)** of a gated two-phase *Audit → Scope Selection → Verified Remediation* workflow driven by a custom neuro-symbolic Ada/SPARK AI Auditor skill combining formal SMT proof (`gnatprove`), third-party Ada static and bounded-verification analysis (`AdaLang Analyzer`), and compiler/runtime hardening gates across a 25,517-LOC binary media parser and decoder.

## Executive Verification Snapshot

| Metric | Baseline Result |
| :--- | :--- |
| **GNATprove Formal Checks (`psx_core`, 27 units / 10,437 LOC)** | **4,867 / 4,867 proved** (`0` unproved, `0` justified; includes `770` functional contracts & `2,924` AoRTE checks) |
| **SPARK Assurance Level** | **Silver (AoRTE) verified** on `src/core/`; partial Gold |
| **AdaLang Analyzer (`--recommended` across 4 `.gpr` targets)** | `psx_core`: `0` High / `97` Med; `psx_app`: **`18` High** / `50` Med; `psx_gui`: `134` High (131 Win32 FFI thunks + **3 `Exception_Swallowed`**) |
| **AdaLang Analyzer (`--spark --verify` on `psx_core`)** | **`0` `Definite_Error`**, `12,234` `Proved_Safe`, `2,076` `Unproved` (all discharged by GNATprove), `10` `Unreachable` |
| **GPRbuild & AUnit Test Suite (`-gnatwa -gnatwe -gnata`)** | `0` warnings / `0` errors across all 5 `.gpr` projects; **43 / 43 AUnit tests passed** |
| **Primary Untrusted-Input Security Finding** | **HIGH (`F-01`)** — Exponential ISO-9660 shared-LBA diamond-DAG directory traversal (`~1024^8` reads, uninterruptible DoS) |
| **Internal 7-Dimension Regression Index** | **81 / 100 (`CONDITIONAL PASS`)** — No Hard-Fail caps triggered |

---

## 0. Context & Assurance Target

| Item | Value |
| :--- | :--- |
| **Repository** | `PSX-Audio-Video` (pre-remediation baseline snapshot) |
| **Language** | Ada 2012 (`-gnat12` across all 5 `.gpr` projects) |
| **Compiler & Prover Toolchain** | GNAT FSF 16.1.0, GPRbuild 26.0.1 (`x86_64-w64-mingw32`), GNATprove FSF 16.1.0 (Why3 1.8.2, CVC5 1.3.2, Z3 4.15.4, Alt-Ergo 2.6.1) via Alire |
| **Static & Bounded Analyzer** | `adalang_analyzer` v1.17.9 (third-party Libadalang-based static & bounded scalar verification analyzer) |
| **SPARK Boundary Split** | `src/core` (27 units, 10,437 LOC): `SPARK_Mode => On` on every spec and body. `src/io`, `src/concurrency`, `src/app`, `src/cli`, `src/gui` (15,080 LOC): non-SPARK desktop I/O, tasking, and Win32 GUI boundary |
| **Concurrency Profile** | Desktop dynamic task pools and protected objects in non-SPARK boundary layers; `gnat.adc` enforces `pragma Detect_Blocking`. Ravenscar/Jorvik: N/A |
| **Target Assurance Level** | **Silver (AoRTE)** baseline on `psx_core`, assessing **Gold** contract completeness and untrusted-media boundary resilience |

**Scope Limitations & Confidence Caps:**

- No external formal functional specification exists for PlayStation MDEC/XA bit-exactness; Gold assessments measure structural contract invariants alongside differential oracle tests in AUnit.
- The non-SPARK boundary layers (59% of LOC) rely on compiler checks, AdaLang static/bounded analysis, and 43 AUnit tests rather than formal SMT proof.
- Static stack-usage bounds (`-fstack-usage`) and Win32/GDI+/COM ABI contracts lie outside formal prover coverage.

---

## 1. Audit Summary & Top Blockers

- **SPARK Core Status:** `psx_core` is **100% Silver-verified** (`4,867 / 4,867` checks proved at `--level=2`, `0` justified, `0` unproved) with `770` proved functional contracts.
- **Toolchain Gates Executed:**
  - `adalang_analyzer --recommended -P {psx_core,psx_app,psx_cli,psx_gui}.gpr`
  - `adalang_analyzer --spark --verify -P {psx_core,psx_app}.gpr` (with CVC5/Z3 solvers on `PATH`)
  - `gprbuild -f -p -P {psx_app,psx_cli,psx_gui,psx_tests}.gpr` (`0` warnings, `0` errors under `-gnatwa -gnatwe`)
  - `gnatprove -P psx_core.gpr -f -j0 --mode=all --level=2 --counterexamples=on --report=all` (`4,867 / 4,867` proved)
  - `./bin/test_suite.exe` (**43 / 43 AUnit tests pass**)
- **Top 3 Blockers:**
  1. **F-01 (HIGH — Parser DoS):** The ISO-9660 directory walker caps path depth (`Max_ISO_Depth = 8`) and single-path ancestor cycles, but enforces no global visited-LBA set, total visit budget, or cancellation poll. A crafted `.bin`/`.iso` image forming a shared-LBA diamond DAG triggers up to `1024^8` sector reads and hangs scanning indefinitely.
  2. **F-04 (MEDIUM — Gold Contract Gap):** Core media decoder and filter specs (MDEC IDCT, YCbCr, polyphase scaler LUTs, XA audio, STR frame assembly) prove memory/bounds safety (Silver) but omit key algebraic and state-transition postconditions.
  3. **F-02 (MEDIUM — Fault Masking):** Roughly 120 catch-all `when others` handlers in non-SPARK boundary layers collapse internal logic/contract bugs (`Constraint_Error`, `Assertion_Error`, `Storage_Error`) into generic `IO_Error` statuses without diagnostic capture, and 6 handlers swallow exceptions silently (`null;`).

---

## 2. Internal Rubric Breakdown (7-Dimension Regression Index)

*Note: The 100-point rubric below is an internal auditor scoring index used to measure structural remediation progress across phases alongside raw tool metrics.*

| # | Dimension | Earned / Max | Deductions | Key Justification |
| :--- | :--- | :---: | :--- | :--- |
| 1 | SPARK Subset & Boundary Integrity | **13 / 15** | F-05, F-12 | Core is 100% `SPARK_Mode => On` on specs and bodies with zero `SPARK_Mode => Off`, `pragma Annotate`, or `pragma Assume`. `Unchecked_Conversion` (11 uses) and `'Address` overlays (40 uses) are confined to `src/gui` and bounds-checked (`src/gui/psx-gui-gif.adb#L238-L244`). Boundary root packages lack explicit `SPARK_Mode => Off` markers. |
| 2 | Strong Typing & Domain Modeling | **12 / 15** | F-03 | Strong internal core subtypes (`Video_Width`, `Raw_Sector_Size` with `Static_Predicate`, `Gain_Scale_Q14`, `LBA_Offset`, `Dynamic_Predicate` on `Frame_Assembler`), whereas shared `Disc_Item` catalog fields use raw `Natural`/`Positive` enforced only in the `.idx` file loader. |
| 3 | Data & Information Flow (Bronze) | **14 / 15** | F-09 | `[GNATprove-Verified]` `247` data dependencies, `136` flow dependencies, `363` initialization, and `10` non-aliasing checks proved. Stateless core (`Global => null` throughout). Minor deduction: 44 body-local helpers rely on inferred `Depends`. |
| 4 | AoRTE & Proof Readiness (Silver) | **19 / 20** | F-07, F-08 | `[GNATprove-Verified]` `2,924` run-time checks proved at `--level=2` (`0` justified); `[AdaLang-Verified]` `0` `Definite_Error`. Zero `pragma Suppress`, zero exception handlers in core, and `15/15` `while` loops carry `Loop_Variant`. Minor deduction: 10 `Unreachable` VCs expose dead/redundant branches. |
| 5 | Contracts & Ghost (Gold/Platinum) | **9 / 15** | F-04 | `770` functional contracts and `285` assertions proved, plus disjoint `Contract_Cases` on clamping/sample-rate helpers, but four kernel specs carry `0` postconditions and only `1` `Ghost` entity exists across the core. |
| 6 | Concurrency, Real-Time & Resource Safety | **7 / 10** | F-01, F-06, F-10 | Small protected objects with no internal blocking calls, `Detect_Blocking` active, and symmetric bounded-queue guards. Deductions: unbounded ISO DAG walk (`F-01`), unassigned `out` parameters on early queue/reader returns (`F-06`), and theoretical worker-chunk overflow (`F-10`). |
| 7 | Idiomatic Ada & Build/Prover Hygiene | **7 / 10** | F-05, F-11, F-12, F-13 | Clean `-gnatwa -gnatwe -gnata` builds and automated `gnatprove` step in `build.ps1`. Missing `-gnatVa`, `--checks-as-errors=on`, core-specific `pragma Restrictions`, plus root `use Interfaces;` and `O(N^2)` parent-path lookups. |
| | **Total** | **81 / 100** | | **Verdict: `CONDITIONAL PASS`** |

**Hard-Fail Gate Check (None Triggered):**
- *Cap 40:* Zero `pragma Suppress`; the 6 `null` exception handlers sit in non-critical boundary paths with documented rationale comments (`F-02`).
- *Cap 50:* Zero `Unchecked_Conversion` or `'Address` overlays inside `SPARK_Mode => On`.
- *Cap 60:* Zero `Pre => False` and zero `pragma Annotate`.

---

## 3. Findings Register (CRITICAL → LOW)

Zero CRITICAL findings (`Definite_Error = 0` in AdaLang `--verify`; `0` unproved checks in GNATprove).

### [F-01] [HIGH] Unbounded ISO-9660 directory-walk fan-out on untrusted disc images (DAG DoS)

- **Location:** [`src/concurrency/psx-concurrency-scan_pipe.adb#L35-L137`](../../src/concurrency/psx-concurrency-scan_pipe.adb#L35-L137) (`Walk_ISO_Directory`, invoked at `#L213`)
- **Dimension & Evidence:** Dimension 6 | `[Static Inspection]`, corroborated by `[AdaLang-Verified: No_Recursion, High, scan_pipe.adb:98]`
- **Issue:** Recursion depth is bounded (`Max_ISO_Depth = 8`, `#L32`) and single-branch cycles are rejected via `Ancestors` (`#L58-L63`), but there is **no global visited-LBA set, no global directory-visit budget, and no cooperative cancellation check**. Each directory can contain up to `16` sectors × `64` entries = `1,024` subdirectory records (`src/core/psx-cd-iso9660.ads#L7`) pointing at shared child LBAs to form a diamond DAG (`~1024^8` sector reads worst-case). A crafted `.bin`/`.iso` image hangs the scanner with no cancellation path.
- **Fix:** Enforce a monotonic visit budget (`Max_ISO_Dir_Visits = 4_096`), deduplicate visited `Dir_LBA` nodes per scan using `Ada.Containers.Ordered_Sets`, and check `Cancel` at directory entry:
  ```ada
  Max_ISO_Dir_Visits : constant := 4_096;

  if Depth > Max_ISO_Depth
    or else Dir_LBA >= Total_Secs
    or else Visits >= Max_ISO_Dir_Visits
    or else Visited.Contains (Dir_LBA)
    or else Is_Cancelled (Cancel)
  then
     return;
  end if;
  Visits := Visits + 1;
  Visited.Insert (Dir_LBA);
  ```
- **Verification:** Add a synthetic AUnit test constructing an 8-level multi-way diamond ISO DAG and assert completion in `< 1 s` with deduplicated output.

### [F-02] [MEDIUM] Catch-all boundary exception handlers mask logic defects as `IO_Error`; 6 discard exceptions

- **Location:** Broad `when others` handlers across `psx-app-controller.adb` (44), `psx-gui-window.adb` (26), `psx-io-files.adb` (15), `psx-io-cue.adb` (6), `psx-io-ecm.adb` (5), `psx-io-index_file.adb` (5), and `psx-concurrency-video_pipe.adb` (5). Silent `null;` handlers at `psx-io-cue.adb#L58`, `psx-io-index_file.adb#L301`, `psx-concurrency-scan_pipe.adb#L221`, `psx-gui-gif.adb#L351`, and `psx-gui-window.adb#L3090, #L3398`.
- **Dimension & Evidence:** Dimension 4 / 6 | `[AdaLang-Verified: Exception_Swallowed, High x6]` + `[Static Inspection]`
- **Issue:** Mapping `when others` unconditionally to `Status := IO_Error` (e.g., [`src/app/psx-app-controller.adb#L3147-L3150`](../../src/app/psx-app-controller.adb#L3147-L3150)) makes violated core preconditions (`Assertion_Error`), boundary index bugs (`Constraint_Error`), or stack overflows (`Storage_Error`) indistinguishable from missing files while discarding stack/message telemetry.
- **Fix:** Introduce a thread-safe boundary exception classifier (`PSX.IO.Diag`) mapping `Ada.IO_Exceptions.*` to `IO_Error` while mapping unexpected exceptions to `Internal_Error` with recorded `Exception_Information`, and replace silent `null;` handlers with narrowed exception filters and explicit fallback state assignments.
- **Verification:** Confirm `Exception_Swallowed` drops `6 -> 0` across `psx_app` and `psx_gui` without triggering `Empty_Exception_Handler`.

### [F-03] [MEDIUM] Weak primitive typing on shared `Disc_Item` catalog record

- **Location:** [`src/core/psx-index.ads#L25-L52`](../../src/core/psx-index.ads#L25-L52)
- **Dimension & Evidence:** Dimension 2 | `[Static Inspection]`
- **Issue:** `Name_Len`, `Width`, `Height`, `Frame_Count`, `TIM_Offset`, and `CDDA_Track` use plain `Natural`, while `Bits_Per_Sample` and `TIM_Palettes` use `Positive`. True domain invariants (`Name_Len <= 64`, `Bits_Per_Sample in 4 | 8 | 16`, `TIM_Offset < 2448`) live only inside non-SPARK `Valid_Loaded_Item` ([`src/io/psx-io-index_file.adb#L98-L133`](../../src/io/psx-io-index_file.adb#L98-L133)), forcing defensive re-clamping inside the SPARK core.
- **Fix:** Define constrained core subtypes (`Item_Name_Length`, `Item_Dim`, `Sector_Byte_Off`, `TIM_Palette_Cnt`, and `Item_Bits` with `Static_Predicate => Item_Bits in 4 | 8 | 16`) on `Disc_Item` and validate deserialized fields with `'Valid`.
- **Verification:** Re-prove all 27 `psx_core` units at `--level=2` with `0` unproved checks.

### [F-04] [MEDIUM] Gold contract gap across core decoder, LUT, and stream-assembly specs

- **Location:** Sparse functional postconditions in [`src/core/psx-video-mdec.ads`](../../src/core/psx-video-mdec.ads) (1/3), [`src/core/psx-video-ycbcr.ads`](../../src/core/psx-video-ycbcr.ads) (0/4), [`src/core/psx-video-scaler_lut.ads`](../../src/core/psx-video-scaler_lut.ads) (0/8), [`src/core/psx-video-enhance.ads`](../../src/core/psx-video-enhance.ads) (3/17), [`src/core/psx-audio-xa.ads`](../../src/core/psx-audio-xa.ads) (1/7), [`src/core/psx-cd.ads`](../../src/core/psx-cd.ads) (2/15), and [`src/core/psx-image.ads`](../../src/core/psx-image.ads) (0/3).
- **Dimension & Evidence:** Dimension 5 | `[Static Inspection]`
- **Issue:** Existing postconditions primarily bound output lengths (e.g., `Frame_Len <= Frame_Buf'Length` in [`src/core/psx-video-str.ads#L76`](../../src/core/psx-video-str.ads#L76)) without encoding state transitions (`Frame_Complete => Status = Ok and not A.Active`), polyphase filter unity-DC tap sums (`Sum = 1024`), neutral-gray chroma preservation, or BCD/LBA arithmetic formulas.
- **Fix:** Incrementally add Ghost algebraic functions (such as `Tap6_Sum` / `Tap4_Sum` on scaler LUTs) and functional postconditions across all 9 core subsystem specs.
- **Verification:** Confirm increased proved Functional Contracts count in `gnatprove --report=all` with `0` unproved or justified VCs.

### [F-05] [MEDIUM] Build and prover gates omit `--checks-as-errors=on`, `-gnatVa`, and core `Restrictions`

- **Location:** [`psx_core.gpr#L19-L26`](../../psx_core.gpr#L19-L26), [`gnat.adc#L1`](../../gnat.adc#L1), and all 5 `.gpr` `Compiler` packages
- **Dimension & Evidence:** Dimension 7 / 1 | `[Static Inspection]`
- **Issue:** Without `--checks-as-errors=on`, unproved GNATprove checks still return exit code `0` in CI; `-gnatVa` validity checking is omitted; `psx_core` lacks compile-time `No_Exception_Handlers`, `No_Recursion`, and `No_Allocators` restrictions; and non-SPARK root packages lack explicit `SPARK_Mode => Off`.
- **Fix:** Add `--checks-as-errors=on` to `psx_core.gpr` and `build.ps1`, enable `-gnatVa` across `.gpr` files, enforce a core-only `gnat_core.adc` restriction pass, and mark `PSX.IO`, `PSX.Concurrency`, `PSX.App`, and `PSX.GUI` with `SPARK_Mode => Off`.

### [F-06] [MEDIUM] Unassigned `out` parameters on non-success return paths in generic queues & bulk disc reader

- **Location:** [`src/concurrency/psx-concurrency-ring_buffer.adb#L44-L54`](../../src/concurrency/psx-concurrency-ring_buffer.adb#L44-L54), [`src/concurrency/psx-concurrency-reorder.adb#L78-L89`](../../src/concurrency/psx-concurrency-reorder.adb#L78-L89), and [`src/io/psx-io-disc.adb#L202-L278`](../../src/io/psx-io-disc.adb#L202-L278)
- **Dimension & Evidence:** Dimension 6 | `[AdaLang-Verified: Uninitialized_Output, High x3]` + `[Static Inspection]`
- **Issue:** When `Got_Item = False`, generic `Item : out Element_Type` (which can instantiate access-bearing records such as `Sector_Chunk.Data`) remains undefined, creating a latent invalid-free hazard if a caller cleans up unconditionally.
- **Fix:** Add a generic formal `Null_Element : Element_Type` assigned on all early returns, and zero-initialize `Out_Buf` on bulk-read early exits.

### [F-07] [LOW] Dead CLAHE `Work_B` branches in `Enhance_RGB24` (`In_A` is invariantly `True`)

- **Location:** [`src/core/psx-video-enhance.adb#L1465-L1487`](../../src/core/psx-video-enhance.adb#L1465-L1487)
- **Dimension & Evidence:** Dimension 4 | `[AdaLang-Verified: Constant_Condition, Medium x2; --verify Unreachable x9]`
- **Fix:** Prune unreachable `Work_B` branches and assert `pragma Assert (In_A);` (or wire ping-pong buffer routing if intended).

### [F-08] [LOW] Redundant defensive guards proved unreachable in TIM and bitstream parsers

- **Location:** [`src/core/psx-image-tim.adb#L69`](../../src/core/psx-image-tim.adb#L69) (`Avail - Rel < 12` unreachable after `#L32` `Avail >= 20` and `Rel := 8`) and [`src/core/psx-video-bs.adb#L525`](../../src/core/psx-video-bs.adb#L525) (`MB_Col < Max_MB_Cols` always holds).
- **Fix:** Replace redundant conditional branches with proved `pragma Assert` statements.

### [F-09] [LOW] Body-local helpers rely on GNATprove-inferred `Depends` (44 sites)

- **Evidence:** `[AdaLang-Verified: Missing_Depends_Contract, Medium x44]`. GNATprove proves all `136` public flow dependencies; optional explicit `Depends` may be added on complex private helpers. (`Missing_Loop_Variant` x53 on bounded `for` loops is informational noise.)

### [F-10] [LOW] Theoretical integer overflow in `Batch_Pool` chunk sizing for unclamped `Worker_Count`

- **Location:** [`src/concurrency/psx-concurrency-batch_pool.adb#L50`](../../src/concurrency/psx-concurrency-batch_pool.adb#L50)
- **Fix:** Clamp `Workers_Num` using `Positive'Min (64, ...)`.

### [F-11] [LOW] `O(N^2)` linear parent-path resolution across CLI, App, and GUI

- **Location:** [`src/app/psx-app-controller.adb#L3608-L3643`](../../src/app/psx-app-controller.adb#L3608-L3643), `src/cli/psx_cli_main.adb#L298`, `src/gui/psx-gui-window.adb#L2181`
- **Fix:** Reuse the `ID_To_Idx` lookup table pattern already implemented in `catalog_filter.adb#L182`.

### [F-12] [LOW] Root package `use Interfaces;` clause (`src/core/psx.ads#L1`)

- **Fix:** Replace broad `use Interfaces;` with targeted `use type` clauses over `U8`/`U16`/`U32`/`U64`.

### [F-13] [LOW] Parameter-mode (`in out` -> `in`) and `Dead_Store` hygiene

- **Location:** `psx-io-ecm.adb#L276`, `psx-io-files.adb#L28, #L353`, plus 22 `Dead_Store` hits in controller/GUI units.

---

### Refuted Analyzer Diagnostics (Documented False Positives — Not Baselined)

| AdaLang Diagnostic | Disposition | Verification Evidence |
| :--- | :--- | :--- |
| `Uninitialized_Output` x11 (`psx-app-controller.adb`) | **False Positive** | Every `out` parameter is initialized prior to entering `begin`/inner blocks (`#L1034-L1037`, `#L1110-L1113`, `#L1653-L1658`); analyzer loses pre-block assignments across `exception` edges. |
| `Unclosed_File_Handle` (`psx-app-controller.adb#L1221`) | **False Positive** | Exception handler at `#L1250-L1253` explicitly closes `F`. |
| `Depends_Contract_Mismatch` x11 (`psx_core`) | **Refuted by GNATprove** | `[GNATprove-Verified]` proves `136/136` flow contracts; partial array writes require `Dst_RGB =>+` self-dependency in SPARK RM 6.1.5. |
| `Function_Side_Effect` x131 (`psx-gui-*`) | **Accepted FFI Design** | Thin Win32 API import wrappers inside `SPARK_Mode => Off` GUI packages. |

---

## 4. GNATprove Risk & Proofability Forecast

| Tool / Target | Result | Engineering Interpretation |
| :--- | :--- | :--- |
| **GNATprove (`psx_core`, `--level=2`)** | **4,867 proved / `0` unproved / `0` justified** | Authoritative Silver AoRTE + 770 functional contracts; all 132 termination checks proved. |
| **AdaLang `--verify` (`psx_core`)** | `12,234` `Proved_Safe` / `2,076` `Unproved` / `10` `Unreachable` / **`0` `Definite_Error`** | Bounded range domain imprecision on `U64` fixed-point casts and 2-D pixel strides; 100% discharged by GNATprove. |
| **AdaLang `--verify` (`psx_app`)** | `4,065` `Proved_Safe` / `3,372` `Unproved` / `329` `Unsupported` / **`0` `Definite_Error`** | Advisory bounded check across non-SPARK tasking and I/O layers. |

**Phase 2 Gold Proof Hazards:**
- Nonlinear Q14/Q24 fixed-point DSP scaling (`Audio.Enhance`) and 2-D RGB stride arithmetic (`(Y * Width + X) * 3` in `Video.Enhance`) can inflate SMT step counts; prefer compact Ghost expression functions (e.g., `Tap6_Sum`) and frame conditions over global timeout increases.

---

## 5. Reproducible Verification Commands

Assuming `gprbuild`, `gnatprove` (with `libexec/spark/bin` solvers), and `adalang_analyzer` are on `PATH`:

```powershell
# 1. Build all targets & run AUnit test suite
foreach ($p in 'psx_core','psx_app','psx_cli','psx_gui','psx_tests') { gprbuild -f -p -P "$p.gpr" }
./bin/test_suite.exe

# 2. Formal SPARK proof on core library
gnatprove -P psx_core.gpr -f -j0 --mode=all --level=2 --counterexamples=on --report=all

# 3. Third-party static & bounded verification passes
foreach ($p in 'psx_core','psx_app','psx_cli','psx_gui') {
    adalang_analyzer --recommended "-P$p.gpr" --format=json
}
foreach ($p in 'psx_core','psx_app') {
    adalang_analyzer --spark --verify "-P$p.gpr" --format=json
}
```