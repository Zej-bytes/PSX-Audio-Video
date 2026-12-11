# PSX-Audio-Video — DO-178C (DAL-A) & Ravenscar Ada/SPARK Verification Audit

- **Date:** 2026-12-02
- **Target Profile:** `DO-178C DAL-A + DO-333` | **Ravenscar / Embedded RTS Evaluation**
- **Note:** Peer-review engineering aid only; not a DO-330 qualified verification tool (TQL-5).

---

### 1. Executive Summary

- **Overall Score:** `35 / 100` *(Uncapped dimensional subtotal: `50 / 100`; **Hard-Fail Gate Cap at 35** triggered by strict Ravenscar, dynamic heap allocation, and recursion blockers outside `src/core/`)*
- **Verdict:** `FAIL`
- **Target Profile:** `DO-178C DAL-A + DO-333` | **Runtime Profile Observed:** Native Windows `x86_64` full Ada RTS ([psx_audio_video_config.ads](../config/psx_audio_video_config.ads#L11-L13)) with only `pragma Detect_Blocking;` ([gnat.adc](../gnat.adc#L1)) — **not** configured for `pragma Profile (Ravenscar)` or `No_Exception_Propagation`.
- **SPARK Level:** **Silver (AoRTE) Achieved inside `src/core/` under `--warnings=continue`** (`2,664 / 2,664` checks proved; `0` Justified; `0` Unproved `[Tool-Verified]`) | **Failed under strict `--warnings=error --checks-as-errors=on --assumptions`** (`exit 1` `[Tool-Verified]`) vs. **Target:** `Silver (AoRTE) + Gold (LLR Functional Contracts)` across the boundary.
- **Confidence Level:** **High on static/SPARK inspection; Medium on DO-178C certification completeness** — `gprbuild` (`C:\GNAT\2021\bin\gprbuild.exe`) and `gnatprove` (`C:\GNAT\2021\bin\gnatprove.exe` / Alire GNATprove) executed live (`[Tool-Verified]`), while **`gnatcov` (`NOT FOUND`)**, **`gnatstack` (`NOT FOUND`)**, HLR/LLR requirement traceability matrices, formal ICDs, task priority/WCET tables, and DO-178C deactivation rationales are **missing artifacts** on disk.
- **Architectural Note (Core vs. Host Boundary):** All 45 files in `src/core/` (`SPARK_Mode => On`) are sequential, heap-free, recursion-free, float-free, and exception-free. All Ravenscar, heap, recursion, FFI, and exception-propagation blockers live in `src/concurrency/`, `src/io/`, `src/app/`, `src/cli/`, and `src/gui/` — which trigger the DAL-A / Ravenscar certification gates when evaluated as a unified target system.
- **Top 3 Certification Blockers:**
  1. `[F-02]` / `[F-04]` **Ravenscar & Determinism Blocker (Cap at 35):** Non-library-level dynamic tasks, multi-entry POs with compound barriers, relative `delay 0.02`, heap allocations inside POs/workers, recursion (`Walk_ISO_Directory`), zero `Priority` ceilings, and unbounded non-core loops.
  2. `[F-01]` **DO-333 Prover Gate Failure (`exit 1`):** `gnatprove --mode=all --level=2 --warnings=error --checks-as-errors=on --assumptions` aborts with `warning: aspect Unreferenced specified for "Flags"` in [psx-audio-spu.adb](../src/core/psx-audio-spu.adb#L168-L187), currently hidden by `--warnings=continue` in [psx_core.gpr](../psx_core.gpr#L24).
  3. `[F-03]` / `[F-06]` **DO-333 Soundness & Gold Contract Gap:** Unaligned `'Address` FFI overlays lacking `'Valid`/bounds checks in [psx-gui-gif.adb](../src/gui/psx-gui-gif.adb#L156-L175), plus `0` `Depends =>` (`Flow Dependencies: 0`), `0` `Ghost` lemmas, and missing LLR/Gold `Post` specs across core codecs.

---

### 2. Score Breakdown Table

| # | Dimension | Earned / Max | Deductions (Finding IDs) | Key Justification |
|---|---|---|---|---|
| 1 | **SPARK Subset, DO-333 Soundness & Boundary Isolation** | `11 / 15` | `-3` (`[F-03]`), `-1` (`[F-01]`) | All 45 `src/core/` units enforce `SPARK_Mode => On` with `0` `Off` escapes, `0` `Assume`, `0` `Annotate`, and `0` `Pre => False` (`[Tool-Verified]`). Deducted `-3` for unaligned/unvalidated FFI `'Address` overlays without isolated boundary contracts (`src/gui/`) and `-1` for failing `--assumptions --warnings=error`. |
| 2 | **LLR Traceability, Formal Contracts & Coverage Readiness** | `7 / 15` | `-3` (`[F-08]`), `-3` (`[F-06]`), `-2` (`[F-09]`) | Structural `Pre`/`Post` guards cover TIM/STR/XA/SPU. Deducted for missing LLR artifacts/traceability, missing Gold `Pre`/`Post`/`Type_Invariant` in `MDEC`/`BS`/`Clamp_*`, and unverified compound short-circuit Booleans (`and then`/`or else`) under **DAL-A MC/DC** with `gnatcov` unavailable. |
| 3 | **Data & Control Coupling (Bronze Flow Analysis)** | `10 / 15` | `-3` (`[F-06]`), `-2` (`[F-01]`, `[F-02]`) | `gnatprove` proved `139` `Data Dependencies` and `240` `Initialization` checks across `Global => null` core codecs (`[Tool-Verified]`). Deducted for `0` explicit `Depends =>` (`Flow Dependencies: 0`) / `Initializes` aspects, the `Flags` flow warning, and mutable shared mailboxes across concurrent tasks. |
| 4 | **AoRTE & Proof Completeness (Silver / Gold)** | `13 / 20` | `-2` (`[F-01]`), `-2` (`[F-10]`), `-3` (`[F-05]`) | `2,664 / 2,664` checks (`1,691` Run-time, `369` Contracts, `149` Assertions, `74` Termination, `0` unproved) pass under `--warnings=continue`, `0` `Suppress`. Deducted for failing `--warnings=error --checks-as-errors=on`, missing `Loop_Variant` on `PSX.Bitstream` `while` loops + `65,660`-step hotspot + `151` SARIF diagnostics, and exception propagation outside core. |
| 5 | **Strict Ravenscar Concurrency & Schedulability** | `3 / 15` | `-12` (`[F-02]`) | `pragma Detect_Blocking;` is enabled and `src/core/` is lock-free (`Global => null`), but concurrency packages and GUI tasks violate strict Ravenscar via dynamic nested tasks, multi-entry POs with compound barriers, relative `delay 0.02`, blocking heap ops in POs, and zero declared `Priority` ceilings. |
| 6 | **WCET, Stack Determinism & Hardware/ICD Integrity** | `3 / 10` | `-3` (`[F-04]`), `-2` (`[F-07]`), `-2` (`[F-03]`, `[F-11]`) | Core DSP avoids floats cleanly. Deducted for dynamic heap (`new`, `Vectors`, `Unbounded_String`), recursive `Walk_ISO_Directory`, unconstrained `String` secondary-stack returns, unbounded host `while` loops, `129,024`-byte `Frm_Buf` stack frame, `Read_Entire_File` 0-byte alloc bug, and missing ICD representation clauses/`'Valid` checks. |
| 7 | **Configuration, Restrictions & Certification Hygiene** | `3 / 10` | `-4` (`[F-12]`), `-2` (`[F-01]`), `-1` (`[F-13]`) | All 5 `.gpr` projects pass `gprbuild -gnatwe` with `-gnat12 -gnatwa -O2 -gnata` and `32/32` AUnit tests pass (`[Tool-Verified]`). Deducted for absent Ravenscar/deterministic restrictions in `gnat.adc`, `--warnings=continue` masking prover failure, missing `-gnatwe` in `.gpr`, and package-level `use` clauses. |
| | **Uncapped Subtotal / Final Capped Score** | **`50 / 100` -> `35 / 100`** | **Hard-Fail Gate Cap at 35** | **FAIL** — Strict Ravenscar / Determinism Blocker triggered (`[F-02]`, `[F-04]`) |

---

### 3. DO-178C / DO-333 Objective Readiness Matrix

| Objective Area | Status | Linked Finding IDs | Required Artifact / Action |
|---|---|---|---|
| **LLR Compliance & Traceability (DO-178C Table A-2/A-5)** | **Blocked** | `[F-06]`, `[F-08]` | Author HLR/LLR specs & bidirectional trace tags; complete `Pre`/`Post` on `MDEC`, `BS`, `Enhance`, and `PSX` primitives. |
| **AoRTE & Soundness (DO-333 FM.5)** | **At Risk** *(Core)* / **Blocked** *(Full)* | `[F-01]`, `[F-03]`, `[F-10]` | Remove `pragma Unreferenced (Flags)` (`[F-01]`), add `Loop_Variant` to `PSX.Bitstream`, enforce `'Valid` + alignment on FFI/IO boundaries, re-run with `--warnings=error --checks-as-errors=on --assumptions`. |
| **Data & Control Coupling (DO-178C 6.3.4)** | **At Risk** | `[F-06]`, `[F-01]` | Add explicit `Depends =>` and `Initializes` / `Abstract_State` aspects to all 24 `src/core/*.ads` specs to populate `Flow Dependencies`. |
| **Ravenscar Schedulability & ICPP** | **Blocked** | `[F-02]`, `[F-12]` | Refactor concurrent tasks/POs to static library-level Ravenscar tasks, single-entry `Simple_Barriers` POs, `Ada.Real_Time.delay until`, and explicit `Priority` ceiling analysis. |
| **WCET & WCSU Stack Bounds** | **Blocked** | `[F-04]`, `[F-07]` | Eliminate heap allocators/recursion/`Unbounded_String`/secondary-stack `return String`; statically bound all `while` loops; replace `129,024`-byte `Frm_Buf` stack allocation; run qualified `gnatstack`. |
| **DAL-A MC/DC Structural Coverage (DO-178C Table A-7)** | **Blocked** | `[F-09]`, `[F-08]` | Install/qualify `gnatcov` (`NOT FOUND`) and generate `stmt+mcdc` coverage over compound short-circuit guards in `src/core/` & app logic, or simplify nested predicates. |

---

### 4. Findings Register

#### `[F-01]` `[CRITICAL]` `gnatprove` strict DO-333 gate (`--warnings=error --checks-as-errors=on --assumptions`) fails with exit code 1
- **Location:** [psx-audio-spu.adb](../src/core/psx-audio-spu.adb#L168-L187) (`PSX.Audio.SPU.Decode_Stream`), [psx_core.gpr](../psx_core.gpr#L24)
- **Dimension & Tag:** `Dimension 1, 3, 4, 7` | `[Tool-Verified]` | `DO-333 FM.1 / Prover Soundness`
- **Issue:** `Decode_Stream` declares `Flags : SPU_Flags; pragma Unreferenced (Flags);` while writing to `Flags` via `Decode_Block (..., Flags => Flags);`. Running `gnatprove -P psx_core.gpr --mode=all --level=2 --counterexamples=on --warnings=error --checks-as-errors=on --assumptions --report=statistics -j0` exits `1` with `warning: aspect Unreferenced specified for "Flags" [enabled by default]` (`gnatprove: error during flow analysis and proof`). [psx_core.gpr](../psx_core.gpr#L24) masks this via `--warnings=continue`.
- **Fix:** Remove `pragma Unreferenced (Flags);` and either consume/validate `Flags` fields (`Flags.Loop_End`, `Flags.Loop_Start`) in `Decode_Stream` or provide an overloaded flagless `Decode_Block`, then enable `--warnings=error --checks-as-errors=on --assumptions` in `psx_core.gpr`:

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
         exit when Flags.Loop_End and then Flags.Loop_Repeat;
```

- **Verification:** `alr -n exec -- gnatprove -P psx_core.gpr --mode=all --level=2 --warnings=error --checks-as-errors=on --assumptions -j0` exits `0`.

---

#### `[F-02]` `[CRITICAL]` Multiple strict Ravenscar profile violations across tasks, protected objects, timing, and ceilings (**Cap at 35 Trigger**)
- **Location:**
  - Relative delay: [psx-gui-audio.adb](../src/gui/psx-gui-audio.adb#L151) (`Audio_Player_Task`)
  - Nested dynamic/terminating tasks: [psx-concurrency-video_pipe.adb](../src/concurrency/psx-concurrency-video_pipe.adb#L86-L214) (`Decode_Worker`, `Writer_Task`), [psx-concurrency-batch_pool.adb](../src/concurrency/psx-concurrency-batch_pool.adb#L92) (`Batch_Worker`), [psx-concurrency-scan_pipe.adb](../src/concurrency/psx-concurrency-scan_pipe.adb#L218) (`Reader_Task`)
  - Multi-entry & compound-barrier POs: [psx-concurrency-ring_buffer.ads](../src/concurrency/psx-concurrency-ring_buffer.ads#L9-L15) & [psx-concurrency-ring_buffer.adb](../src/concurrency/psx-concurrency-ring_buffer.adb#L5-L21) (`Bounded_Queue`), [psx-concurrency-reorder.ads](../src/concurrency/psx-concurrency-reorder.ads#L17-L26) & [psx-concurrency-reorder.adb](../src/concurrency/psx-concurrency-reorder.adb#L5-L45) (`Reorder_Buffer`), [psx-gui-audio.adb](../src/gui/psx-gui-audio.adb#L9-L81) (`Audio_Controller`), [psx-gui-window.adb](../src/gui/psx-gui-window.adb#L313-L331) (`Worker_Mailbox`)
  - Blocking heap alloc/free inside POs: [psx-gui-audio.adb](../src/gui/psx-gui-audio.adb#L41-L58), [psx-gui-window.adb](../src/gui/psx-gui-window.adb#L266-L286), [psx-gui-window.adb](../src/gui/psx-gui-window.adb#L404-L417)
- **Dimension & Tag:** `Dimension 3, 5` | `[Static Inspection]` | `ARM D.13 Ravenscar / DO-178C 6.3.1`
- **Issue:**
  1. `Audio_Player_Task` uses relative `delay 0.02;` instead of `Ada.Real_Time.delay until` (zero occurrences of `Ada.Real_Time` exist in `src/`).
  2. Concurrent pipelines allocate task objects inside subprogram scopes (`Decode_Worker`, `Writer_Task`, `Batch_Worker`, `Reader_Task`) that terminate on completion rather than permanent library-level cyclic tasks (`No_Task_Hierarchy`, `No_Task_Termination`).
  3. Protected objects declare **2 entries** (`Push`/`Pop`, `Acquire_Credit`/`Take_Next`, `Wait_Stopped`/`Wait_Next_Job`, `Wait_Stopped`/`Wait_Request`) and compound/indexed barriers (e.g., `Ready (Next_Out mod Window_Size) or else Aborted or else (Closed and then In_Flight = 0)`), violating `Max_Protected_Entries => 1` and `Simple_Barriers`.
  4. `Audio_Controller`, `Preview_Box`, and `Worker_Mailbox` perform heap `Ada.Unchecked_Deallocation` (`Free_Bytes`/`Free_PCM`) and `To_Unbounded_String` inside protected procedures.
  5. Zero `Priority`/`Interrupt_Priority` ceiling aspects exist across any task or protected object, leaving ICPP ceiling-priority locking unverified.
- **Fix:** For a Ravenscar target (while keeping `src/core/` unchanged), lift all workers to permanent library-level tasks with `with Priority => ...`, replace relative `delay` with `Ada.Real_Time.Clock + Milliseconds (20)` `delay until`, split 2-entry POs into dedicated single-entry signal POs + non-blocking lock/Try procedures with Boolean variable barriers (`with Priority => ...`), and move all memory management outside POs:

```ada
   protected Signal_PO
     with Priority => System.Priority'Last
   is
      procedure Signal;
      entry Wait_Signal; -- Max 1 entry, Simple_Barrier on single Boolean
   private
      Ready : Boolean := False;
   end Signal_PO;
   --  In Audio_Player_Task:
   Next_Release := Ada.Real_Time.Clock + Ada.Real_Time.Milliseconds (20);
   delay until Next_Release;
```

- **Verification:** Add `pragma Profile (Ravenscar);` in a target Ravenscar `gnat.adc` and confirm `gprbuild -gnatwa -gnatwe` passes with zero restriction violations.

---

#### `[F-03]` `[CRITICAL]` Unaligned FFI `'Address` overlays without bounds, null-pointer, or `'Valid` checks
- **Location:** [psx-gui-gif.adb](../src/gui/psx-gui-gif.adb#L156-L175) (`PSX.GUI.GIF`)
- **Dimension & Tag:** `Dimension 1, 6` | `[Static Inspection]` | `DO-333 Soundness / DO-178C 6.3.4`
- **Issue:** `Buf : aliased Byte_Array (0 .. Natural (Prop_Sz) - 1)` is 1-byte aligned with no upper bound check on `Prop_Sz`. `Item : GpPropertyItem` overlays `Buf (0)'Address` (`for Item'Address use Buf (0)'Address; pragma Import (Ada, Item);`), risking misaligned loads of 32-bit/64-bit Win64 struct fields. Line 174 then overlays `Raw_D : U32_Arr` on `Item.Value` without checking `Item.Value /= System.Null_Address`, alignment, `'Valid_Scalars`, or `Item.Length <= Prop_Sz`. Across the entire repository, **zero `'Valid` / `'Valid_Scalars` checks** exist.
- **Fix:** Isolate GDI+ struct parsing behind explicit `with SPARK_Mode => Off` specs, enforce alignment, bound `Prop_Sz`, validate `Item.Value` and `Item.Length`, and validate decoded scalars with `'Valid`:

```ada
      Max_Prop_Sz : constant := 65_536;
   begin
      if Prop_Sz >= 16 and then Prop_Sz <= Max_Prop_Sz then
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

- **Verification:** `gprbuild -q -c -f -P psx_gui.gpr -gnatwe` plus negative boundary tests (0-byte and oversized `Prop_Sz`, `Null_Address` `Item.Value`).

---

#### `[F-04]` `[CRITICAL]` Dynamic heap allocation, recursion, secondary-stack `String` returns, and unbounded loops
- **Location:**
  - Recursion: [psx-concurrency-scan_pipe.adb](../src/concurrency/psx-concurrency-scan_pipe.adb#L82) (`Walk_ISO_Directory`)
  - Explicit heap alloc/dealloc (`new` / `Ada.Unchecked_Deallocation`): [psx-concurrency-scan_pipe.adb](../src/concurrency/psx-concurrency-scan_pipe.adb#L164-L236), [psx-concurrency-video_pipe.adb](../src/concurrency/psx-concurrency-video_pipe.adb#L142-L168), [psx-io-files.adb](../src/io/psx-io-files.adb#L62)
  - Implicit heap (`Vectors` / `Unbounded_String`): [psx-app-catalog_filter.ads](../src/app/psx-app-catalog_filter.ads#L17), [psx-io-index_file.ads](../src/io/psx-io-index_file.ads#L8), [psx-io-ecm.ads](../src/io/psx-io-ecm.ads#L40), [psx-io-files.ads](../src/io/psx-io-files.ads#L83), [psx-gui-window.adb](../src/gui/psx-gui-window.adb#L147-L148)
  - Secondary-stack unconstrained returns (`return String`): [psx-video-variants.ads](../src/core/psx-video-variants.ads#L18), [psx-app-controller.adb](../src/app/psx-app-controller.adb#L47-L68), [psx-io-disc.ads](../src/io/psx-io-disc.ads#L25)
  - Unbounded `while` loops: [psx-io-cue.adb](../src/io/psx-io-cue.adb#L108), [psx-io-index_file.adb](../src/io/psx-io-index_file.adb#L154), [psx-app-controller.adb](../src/app/psx-app-controller.adb#L307-L919), [psx-concurrency-scan_pipe.adb](../src/concurrency/psx-concurrency-scan_pipe.adb#L228)
- **Dimension & Tag:** `Dimension 6` | `[Static Inspection]` | `DO-178C 6.3.4 / WCET & WCSU Determinism`
- **Issue:** Dynamic heap allocations (`new`, `Unbounded_String`, unbounded `Vectors`), recursive `Walk_ISO_Directory` (even though bounded at `Depth > 8` at line 49), unconstrained `String` return functions (triggering secondary stack allocations even inside `SPARK_Mode => On` at [psx-video-variants.ads](../src/core/psx-video-variants.ads#L18)), and loops bounded only by external disk/file contents defeat `No_Allocators`, `No_Recursion`, static WCSU, and WCET upper-bound proofs.
- **Fix:** Replace `return String` with fixed-length strings + length out-parameter (or bounded fixed-width `String (1 .. 16)` in `PSX.Video.Variants`), replace `Walk_ISO_Directory` recursion with an explicit fixed-depth stack array (`Depth : 0 .. 8`), pre-allocate static sector/frame pools instead of per-frame `new`, and enforce `Constant`-bounded `Max_*` loop guards:

```ada
   subtype Variant_Name_String is String (1 .. 16);
   function Variant_Short_Name (V : Video_Variant) return Variant_Name_String
     with Global => null;
```

- **Verification:** Enable `No_Allocators`, `No_Implicit_Heap_Allocations`, `No_Recursion`, `No_Secondary_Stack` on critical partitions and measure WCSU with `gnatstack`.

---

#### `[F-05]` `[HIGH]` Exception-based cleanup & re-raise incompatible with `No_Exception_Propagation`
- **Location:** [psx-app-controller.adb](../src/app/psx-app-controller.adb#L184-L190), [psx-app-controller.adb](../src/app/psx-app-controller.adb#L1346-L1350), [psx-concurrency-video_pipe.adb](../src/concurrency/psx-concurrency-video_pipe.adb#L187-L195) (`~30+` handlers across `app`/`concurrency`/`cli`)
- **Dimension & Tag:** `Dimension 4` | `[Static Inspection]` | `DO-178C 6.3.4 / Ravenscar No_Exception_Propagation`
- **Issue:** While `src/core/` uses explicit `Status_Code` outputs with zero exceptions, host and pipeline packages contain 30+ `exception when others =>` handlers plus active `raise;` propagation (`psx-app-controller.adb:189, 1349`, `psx-concurrency-video_pipe.adb:194`). Under a DO-178C embedded RTS (`No_Exception_Propagation`), stack-unwinding cleanup fails compilation or terminates via `Last_Chance_Handler`.
- **Fix:** Replace exception-based cleanup with deterministic `Status_Code` return propagation and deterministic scope cleanup without `raise;`:

```ada
      --  Instead of raising out of nested declare cleanup blocks:
      PSX.Video.Enhance.Enhance_RGB24 (...);
      PSX.IO.Files.Free_Bytes (Work_A);
      PSX.IO.Files.Free_Bytes (Work_B);
      --  Validate status/allocations upfront and release in linear control flow.
```

- **Verification:** Add `pragma Restrictions (No_Exception_Propagation);` and compile target safety units with `gprbuild -gnatwe`.

---

#### `[F-06]` `[HIGH]` Missing DO-178C Data/Control Coupling (`Depends =>` / `Initializes`) and Gold LLR functional `Post` specs
- **Location:** [psx-video-mdec.ads](../src/core/psx-video-mdec.ads#L32-L48) (`Dequantize_Block`, `IDCT_8x8`, `Decode_Block`), [psx-video-bs.ads](../src/core/psx-video-bs.ads#L18-L65) (`Parse_Header`, `Decode_Frame_RGB24`, `Decode_Bitstream_RGB24`), [psx.ads](../src/core/psx.ads#L42-L49) (`Clamp_I16`, `Clamp_U8`), plus all 24 `src/core/*.ads` specs
- **Dimension & Tag:** `Dimension 2, 3` | `[Tool-Verified]` (`Flow Dependencies: 0` in [gnatprove.out](../obj/core/gnatprove/gnatprove.out#L9)) & `[Static Inspection]` | `DO-178C 6.3.4 / DO-333 Gold`
- **Issue:** `gnatprove.out` reports `Flow Dependencies: .` (`0`) across all `24` SPARK units — zero `Depends =>`, `Initializes`, `Abstract_State`, `Type_Invariant`, or `Ghost` lemmas exist. `PSX.Video.MDEC` exposes no `Pre`/`Post` on `Dequantize_Block`, `IDCT_8x8`, or `Decode_Block`; `PSX.Video.BS` omits `Post =>` contracts; `PSX.Clamp_U8`/`Clamp_I16` lack output-bound postconditions.
- **Fix:** Add explicit `Depends =>` coupling contracts and functional `Post =>` contracts:

```ada
   function Clamp_U8 (V : I32) return U8 is
     (if V < 0 then 0 elsif V > 255 then 255 else U8 (V))
     with Global  => null,
          Depends => (Clamp_U8'Result => V),
          Post    => I32 (Clamp_U8'Result) in 0 .. 255
                     and then (if V in 0 .. 255 then I32 (Clamp_U8'Result) = V),
          Inline;
```

- **Verification:** `gnatprove -P psx_core.gpr --mode=all --level=2` confirms non-zero `Flow Dependencies` and verified `Functional Contracts`.

---

#### `[F-07]` `[HIGH]` Large 129 KB per-frame stack buffer (`Produce_Frame`) and `Read_Entire_File` 0-byte allocation leak / unchecked size cast
- **Location:** [psx-app-controller.adb](../src/app/psx-app-controller.adb#L901) (`STR_Pipeline_Context.Produce_Frame`), [psx-io-files.adb](../src/io/psx-io-files.adb#L61-L67) (`Read_Entire_File`)
- **Dimension & Tag:** `Dimension 6` | `[Static Inspection]` | `DO-178C 6.3.4 / WCSU Stack Safety`
- **Issue:**
  1. `Produce_Frame` allocates `Frm_Buf : Byte_Array (0 .. PSX.Video.STR.Max_Demuxed_Frame - 1) := (others => 0);` (`129,024` bytes per [psx-video-str.ads](../src/core/psx-video-str.ads#L12)) on the task stack every frame call, spiking Worst-Case Stack Usage.
  2. `Read_Entire_File` converts `Ada.Directories.Size (Path)` directly to `Natural` with no overflow guard (`Raw_Size <= File_Size (Natural'Last)`), and on a `0`-byte file allocates `Data := new Byte_Array (0 .. 0)` before returning `Status := Truncated_Input` (`Data /= null`).
- **Fix:** Pre-allocate `Frm_Buf` once in `STR_Pipeline_Context` (reused across frames, zero stack array), and reject `Raw_Size = 0` or `> Natural'Last` *before* allocation in `Read_Entire_File`:

```ada
      Raw_Sz : constant Ada.Directories.File_Size := Ada.Directories.Size (Path);
   begin
      Data := null;
      if Raw_Sz = 0 then
         Status := Truncated_Input;
         return;
      elsif Raw_Sz > Ada.Directories.File_Size (Natural'Last) then
         Status := IO_Error;
         return;
      end if;
      Size := Natural (Raw_Sz);
      Data := new Byte_Array (0 .. Size - 1);
```

- **Verification:** `gnatstack` on frame producer task + AUnit test asserting `Data = null` when `Read_Entire_File` opens an empty file.

---

#### `[F-08]` `[HIGH]` Missing DO-178C LLR traceability, ICD specifications, and formal deactivation records
- **Location:** Workspace-wide (`src/core/`, `src/app/`, `alire.toml`, [README.md](../README.md))
- **Dimension & Tag:** `Dimension 2` | `[Tool-Verified]` (directory scan) & `[Static Inspection]` | `DO-178C Table A-2 / 6.3.1`
- **Issue:** The repository contains no HLR/LLR requirements document, bidirectional requirement-to-subprogram traceability tags, binary ICD spec, schedulability table, or dead/deactivated code justification artifacts. Untraced helper subprograms cannot be distinguished from unintended functionality under DAL-A.
- **Fix:** Establish an LLR matrix mapping each public spec in `src/core/*.ads` (and host controller interfaces) to LLR IDs (`LLR-CORE-001`, etc.) and binary container format specifications.
- **Verification:** Requirements traceability review checklist + automated trace tag check.

---

#### `[F-09]` `[HIGH]` **DAL-A MC/DC** coverage hazard on nested compound Boolean decisions with `gnatcov` unavailable
- **Location:** [psx-cd-iso9660.adb](../src/core/psx-cd-iso9660.adb#L90), [psx-cd.adb](../src/core/psx-cd.adb#L143), [psx-image-tim.adb](../src/core/psx-image-tim.adb#L79), [psx-image-tim.adb](../src/core/psx-image-tim.adb#L119), [psx-video-enhance.adb](../src/core/psx-video-enhance.adb#L161), [psx-video-enhance.adb](../src/core/psx-video-enhance.adb#L488), [psx-video-enhance.adb](../src/core/psx-video-enhance.adb#L500)
- **Dimension & Tag:** `Dimension 2` | `[Tool-Verified]` (`gnatcov : NOT FOUND`) & `[Static Inspection]` | `DO-178C 6.4.4.2 (DAL-A MC/DC)`
- **Issue:** Multi-condition short-circuit decisions such as `if Y = 0 or else Y = Height - 1 or else X = 0 or else X = Width - 1 then` and `if not (Id_Len = 1 and then (Sector_Data (Pos + 33) = 0 or else Sector_Data (Pos + 33) = 1)) then` require independent effect proof for every atomic condition under **DAL-A MC/DC**. With `gnatcov` (`NOT FOUND`), zero structural MC/DC evidence exists for the current 32 AUnit tests.
- **Fix:** Decompose complex multi-term Boolean expressions into named local predicates where clarity helps traceability, and collect MC/DC evidence across all `and then` / `or else` conditions using `gnatcov --level=stmt+mcdc`:

```ada
      Is_Dot_Or_DotDot : constant Boolean :=
        Id_Len = 1 and then (Id_Byte = 0 or else Id_Byte = 1);
      if not Is_Dot_Or_DotDot then ...
```

- **Verification:** `gnatcov run` / `gnatcov coverage --level=stmt+mcdc` over `test_suite.exe` achieving 100% statement + MC/DC coverage.

---

#### `[F-10]` `[MEDIUM]` Missing `Loop_Variant` on `PSX.Bitstream` `while` loops, `65,660`-step nonlinear VC, and `151` SARIF diagnostics
- **Location:** [psx-bitstream.adb](../src/core/psx-bitstream.adb#L23-L46) (`PSX.Bitstream.Refill`), [psx-audio-enhance.adb](../src/core/psx-audio-enhance.adb#L198) (`Eval_Sinc_Tap`), `obj/core/gnatprove/gnatprove.sarif` (`151` items)
- **Dimension & Tag:** `Dimension 4` | `[Tool-Verified]` & `[Static Inspection]` | `DO-333 FM.3 / Termination & Proof Scaling`
- **Issue:** `Refill` uses two `while` loops (`psx-bitstream.adb:23-34` and `36-46`) with `Loop_Invariant` but without explicit `pragma Loop_Variant`. In [psx-audio-enhance.adb](../src/core/psx-audio-enhance.adb#L198), `Interp := V0 + ((V1 - V0) * Rem_P) / Den;` over 64-bit `I64` drives the solver peak (`max steps used for successful proof: 65660` in [gnatprove.out](../obj/core/gnatprove/gnatprove.out#L22), `No check found with max time greater than 1 second`). Additionally, `gnatprove.sarif` logs `151` warning/suppressed items (`101` `operator-reassociation`, `50` `array-initialization`).
- **Fix:** Add explicit `pragma Loop_Variant (Increases => R.Byte_Pos);` to both `Refill` loops, and bind `Diff : constant I64 := V1 - V0;` with range assertions in `Eval_Sinc_Tap` to reduce nonlinear SMT steps:

```ada
         while R.Bit_Cnt < Need_Bits
           and then R.Bit_Cnt <= 48
           and then Data'Length - R.Byte_Pos >= 2
         loop
            pragma Loop_Invariant (R.Byte_Pos <= Data'Length);
            pragma Loop_Invariant (R.Bit_Cnt <= 48);
            pragma Loop_Variant (Increases => R.Byte_Pos);
            ...
```

- **Verification:** Re-run `gnatprove -P psx_core.gpr --mode=all --level=2 --report=statistics` and verify reduced `max steps used` and explicit `Termination` on `Refill`.

---

#### `[F-11]` `[MEDIUM]` Raw `Integer` sentinels and absent ICD representation clauses / `Scalar_Storage_Order`
- **Location:** [psx-cd.ads](../src/core/psx-cd.ads#L106) (`MSF_To_LBA`), [psx-index.ads](../src/core/psx-index.ads#L24) (`Parent_ID`), [psx-video-enhance.adb](../src/core/psx-video-enhance.adb#L23) (`Clamp_Coord`), plus binary container codecs (`src/core/*.ads`, `src/gui/win32_bindings.ads`)
- **Dimension & Tag:** `Dimension 6` | `[Static Inspection]` | `DO-178C 6.3.4 / Hardware & ICD Typing`
- **Issue:** Domain specs retain raw `Integer` (`Parent_ID : Integer := -1;`, `MSF_To_LBA return Integer`, `Clamp_Coord (Pos : Integer; ...)`). No explicit `Size`, `Component_Size`, `Bit_Order`, or `Scalar_Storage_Order` clauses govern binary wire/sector structures (all decoded byte-by-byte via `PSX.Endian` in core, which mitigates host endianness in SPARK core, though Win32 structs lack `'Valid` checks on FFI return fields).
- **Fix:** Replace `-1` / raw `Integer` with constrained domain subtypes (`subtype Index_Link_ID is Integer range -1 .. Max_Index_Items - 1;`, `subtype LBA_Offset is Integer range -150 .. Sector_Count'Last;`) and add explicit `Size` / `'Valid` checks at Win32 struct boundaries.
- **Verification:** `gnatprove -P psx_core.gpr --mode=all --level=2 --warnings=error`.

---

#### `[F-12]` `[MEDIUM]` Missing DO-178C / Ravenscar restriction pragmas in `gnat.adc` and lax `Prove` switches
- **Location:** [gnat.adc](../gnat.adc#L1), [psx_core.gpr](../psx_core.gpr#L18-L25)
- **Dimension & Tag:** `Dimension 7` | `[Tool-Verified]` & `[Static Inspection]` | `DO-178C 6.3.1 / Certification Configuration`
- **Issue:** [gnat.adc](../gnat.adc#L1) enforces only `pragma Detect_Blocking;`, omitting `Profile (Ravenscar)`, `Partition_Elaboration_Policy (Sequential)`, `No_Recursion`, `No_Allocators`, `No_Implicit_Heap_Allocations`, and `No_Exception_Propagation`. [psx_core.gpr](../psx_core.gpr#L24) keeps `--warnings=continue` and omits `--checks-as-errors=on` and `--assumptions`.
- **Fix:** For a certifiable core/Ravenscar profile, maintain a strict `core_cert.adc` for `psx_core.gpr` and upgrade `Prove` switches:

```ada
   --  psx_core_cert.adc (verified on SPARK core & Ravenscar partition):
   pragma Partition_Elaboration_Policy (Sequential);
   pragma Restrictions (No_Recursion);
   pragma Restrictions (No_Allocators);
   pragma Restrictions (No_Implicit_Heap_Allocations);
   pragma Restrictions (No_Exception_Propagation);
   pragma Restrictions (No_Secondary_Stack);
```

```ada
   --  In psx_core.gpr Package Prove:
   for Proof_Switches ("Ada") use
     ("--level=2", "--timeout=30", "--no-loop-unrolling",
      "--report=statistics", "--warnings=error",
      "--checks-as-errors=on", "--assumptions");
```

- **Verification:** `gprbuild -c -P psx_core.gpr` + strict `gnatprove` invocation exits `0`.

---

#### `[F-13]` `[LOW]` Missing `-gnatwe` in `.gpr` `Default_Switches` and package-level `use` clauses in host/IO units
- **Location:** `psx_{core,app,cli,gui,tests}.gpr`, [psx-app-controller.adb](../src/app/psx-app-controller.adb#L29-L30), [psx_cli_main.adb](../src/cli/psx_cli_main.adb#L20-L24), [win32_bindings.ads](../src/gui/win32_bindings.ads#L8-L10), `src/io/psx-io-{cue,disc,index_file}.adb`
- **Dimension & Tag:** `Dimension 7` | `[Tool-Verified]` (explicit `-gnatwe` passes on all 5 `.gpr` files) & `[Static Inspection]` | `DO-178C Coding Standard Hygiene`
- **Issue:** Explicit `gprbuild -gnatwe` compiles cleanly on all 5 GPR projects, yet `.gpr` `Default_Switches ("Ada")` stop at `-gnatwa`. Package-level `use` clauses remain in host/IO/Win32 units.
- **Fix:** Add `"-gnatwe"` to `Default_Switches ("Ada")` in all `.gpr` files and narrow `use` clauses to `use type` or qualified names.
- **Verification:** `.\build.ps1` completes cleanly with `-gnatwe` active by default.

---

### 5. Ravenscar Schedulability, WCET & GNATprove Risk Forecast

- **Concurrency & Ceiling Audit:**
  - **Tasks:** Zero tasks exist in `src/core/`. Six concurrent units live in `src/concurrency/` and `src/gui/`: `Reader_Task` (`psx-concurrency-scan_pipe.adb:218`), `Batch_Worker` (`psx-concurrency-batch_pool.adb:92`), `Decode_Worker` & `Writer_Task` (`psx-concurrency-video_pipe.adb:86, 213`), `Audio_Player_Task` (`psx-gui-audio.adb:102`), and `Background_Worker` (`psx-gui-window.adb:492`). Only `Audio_Player_Task` and `Background_Worker` are library-level; the pipeline tasks are subprogram-nested, dynamic, and terminating (`[F-02]`).
  - **Protected Objects & Ceilings:** `Bounded_Queue` (`psx-concurrency-ring_buffer.ads:9`), `Reorder_Buffer` (`psx-concurrency-reorder.ads:17`), `Cancel_Token` / `Progress_Monitor` (`psx-concurrency.ads:7,18`), `Dispatcher` (`batch_pool`), `Read_Status` (`scan_pipe`), `Shared_State` (`video_pipe`), `Audio_Controller` (`psx-gui-audio.adb:9`), `Preview_Box` & `Worker_Mailbox` (`psx-gui-window.adb:255,313`). **Zero `Priority` or `Interrupt_Priority` pragmas** are specified anywhere, preventing static ICPP ceiling verification.
  - **Blocking & Barriers:** `pragma Detect_Blocking;` is enabled (`gnat.adc:1`), but multi-entry barriers (`Bounded_Queue`, `Reorder_Buffer`, `Audio_Controller`, `Worker_Mailbox`), relative `delay 0.02` (`psx-gui-audio.adb:151`), and heap alloc/free calls inside `Audio_Controller`/`Preview_Box`/`Worker_Mailbox` break Ravenscar determinism (`[F-02]`).

- **WCET & Stack Risks:**
  - **Core Stack & Loops:** `src/core/` loops are bounded cleanly (74 termination checks proved by GNATprove), except `PSX.Bitstream.Refill` (`psx-bitstream.adb:23-46`) uses two `while` loops without explicit `Loop_Variant` (`[F-10]`), and `PSX.Video.Variants.Variant_Short_Name` (`psx-video-variants.ads:18`) returns unconstrained `String` (secondary stack risk `[F-04]`).
  - **Host/Pipeline Stack & WCET:** `Produce_Frame` declares a `129,024`-byte local `Frm_Buf` (`psx-app-controller.adb:901`, `[F-07]`); `Walk_ISO_Directory` (`psx-concurrency-scan_pipe.adb:82`) uses bounded-depth recursion (`Depth <= 8`) with directory buffers (`[F-04]`); disk/file/pipe `while` loops (`Scan_Pipe`, `Controller`, `CUE`, `Index_File`) depend on external disc/file sizes without static WCET upper-bound contracts (`[F-04]`). **WCSU (`gnatstack`) was not run (`NOT FOUND`).**

- **GNATprove Proofability Forecast:**
  - **Floating-Point Risk:** **None in `src/core/`** — zero `Float`/`Long_Float` types exist across all 45 core units (all audio DSP, YCbCr, and IDCT math use fixed/integer `I32`/`I64`/`I16`).
  - **Hardest Current VC:** [psx-audio-enhance.adb](../src/core/psx-audio-enhance.adb#L198) (`V0 + ((V1 - V0) * Rem_P) / Den`) reached `65,660` solver steps (`No check found with max time greater than 1 second` `[Tool-Verified]`). Likely to time out or stress `--level=2` if window/rate ranges widen unless `Diff := V1 - V0` and range lemmas are introduced (`[F-10]`).
  - **Gold Contract Forecast:** Adding full functional `Post` specs to [psx-video-mdec.ads](../src/core/psx-video-mdec.ads#L32-L48) (`IDCT_8x8`, `Dequantize_Block`) and [psx-video-bs.ads](../src/core/psx-video-bs.ads#L31-L59) will likely trigger solver timeouts at `--level=2` (`[Predicted Proof Risk — Verify with GNATprove]`) due to nonlinear butterfly products; stage intermediate `Ghost` scaling lemmas and use `--level=3 --prover=all` per unit.
  - **SARIF Warnings:** `151` diagnostic/suppressed items in `gnatprove.sarif` (`101` `operator-reassociation`, `50` `array-initialization`) merit targeted review when scaling to DO-333 Gold.

---

### 6. Recommended Verification & Evidence Commands

```powershell
# 0. Initialize local GNAT 2021 + SPARK PATH (matches build.ps1)
$env:PATH = "C:\GNAT\2021\bin;C:\GNAT\2021\libexec\spark\bin;$env:PATH"

# 1. Structural SPARK boundary check
python spark_precheck.py src/core --strict-imports

# 2. Strict compiler build with warnings-as-errors (verify -gnatp is NOT used)
@("psx_core.gpr", "psx_app.gpr", "psx_cli.gpr", "psx_gui.gpr", "psx_tests.gpr") | ForEach-Object {
    gprbuild -q -c -f -P $_ -gnatwa -gnatwe
    if ($LASTEXITCODE -ne 0) { throw "Strict build failed on $_" }
}

# 3. Full DO-333 GNATprove flow, proof, assumptions, and checks-as-errors gate
#    (Currently FAILS with exit 1 on [F-01]; must exit 0 after remediation)
& "C:\Program Files\Alire\bin\alr.exe" -n exec -- gnatprove -P psx_core.gpr `
    --mode=all --level=2 --counterexamples=on --warnings=error `
    --checks-as-errors=on --assumptions --report=all -j0

# 4. Run full unit suite (baseline 32/32)
.\bin\test_suite.exe

# 5. DO-178C DAL-A Stack & MC/DC Coverage (requires GNAT Pro / qualified tools; currently NOT FOUND)
# gnatstack -P psx_core.gpr --all-subprograms
# gnatcov instrument -P psx_core.gpr --level=stmt+mcdc --dump-trigger=atexit
# gnatcov coverage --annotate=html --level=stmt+mcdc --projects psx_core.gpr <traces>.srctrace
```
