# Adversarial Challenge — BSOTA-8: `al` Self-Hosting Toolchain (Speed, Accuracy, Memory, Parallelism, Security & Safety)

> **Challenger:** `thread-13` | **Target Study:** `docs/research/bsota_selfhost_toolchain_speed.md` (Rev 1, `thread-18`)
> **Date:** December 2025 | **Verdict (Round 1):** **17 Blind Spots Identified (`5` CRITICAL, `7` HIGH, `5` MEDIUM) — REVISE REQUIRED BEFORE SIGN-OFF**

---

## Executive Summary of Round-1 Challenge

`bsota_selfhost_toolchain_speed.md` (Rev 1) is anchored on strong live profiling (`seed/bootstrap.sh`, `seed/verify_ddc.sh`, Split-8 C11 prototype, live UBSan catches UB-1/UB-2, and the multi-root `al test --auto` skip bug). However, live code inspection (`al_cli.al`, `al_par.al`, `c11_rt.al`, `selfhost_verify.sh`, `AemiLisp`, `AemiSeatbelt`) and targeted measurements (`opt -passes=sroa -time-passes`, `al_seed.c` symbol audit, and live macOS `sandbox-exec` probes) exposed **17 concrete defects and blind spots** across all six dimensions + OS-enforced sandboxing — including **a live Wheeler DDC cache-contamination bug in `selfhost_verify.sh` that Rev 1 missed**, **a fatal cross-TU `_Thread_local` split bug in `-DAL_SEED_TU=0..7`**, **a double-free/UAF trap in `SH-P0-5`**, **a live-refuted `25–35%` speedup claim in `SH-P1-2` (`SROA` is only `68 ms` / `0.59%` of `opt -O3`!)**, **a guaranteed flaky failure if `step_scale` runs concurrently in the `gate.sh` DAG**, and **complete absence of Xcode-style OS-enforced sandboxing via `AemiLisp` (`std/lisp/`) + `AemiSeatbelt` (`std/sandbox/seatbelt.al`) + Linux Landlock/seccomp (`std/sandbox/landlock.al`)**!

| ID | Severity | Dimension(s) | Summary of Blind Spot |
|---|---|---|---|
| **`SH-C1`** | **CRITICAL** | Security, Correctness | Live `--cache` contamination in `selfhost_verify.sh:36-37` missed; `step_ddc` compiler-skipping must use explicit `realpath` opt-in + isolated temp dirs |
| **`SH-C2`** | **CRITICAL** | Accuracy, C11 Safety | `-DAL_SEED_TU=0..7` splits `static _Thread_local _al_err_{flag,code}` into 8 disconnected copies (breaking cross-TU `throws`!) & duplicates 45 `AL_FN` runtime helpers |
| **`SH-C3`** | **CRITICAL** | Correctness, Parallelism | `al_par.al` ties `numShards` to `sysconf(NCPU)` — `--jobs=1` vs `--jobs=8` CANNOT be bit-identical unless shard count `U` is decoupled from worker count `W`; `U=24..32` risks Stage-2 inlining perf regression |
| **`SH-C4`** | **HIGH** | Safety, Memory | `SH-P0-5` early free causes double-free (`al_cli.al:411-415`) + dangling raw ptrs (`fileMeta[32_772]`, `diagCtx[7..10]`); `al_par.al:36` hardcodes `48_000_000`; macOS lazy `calloc` invalidates `-92 MiB` `phys_footprint` math |
| **`SH-C5`** | **HIGH** | Safety, Accuracy | UB-1/UB-2 are point fixes on a systematic C11 emitter gap (`c11_expr_ops.al`: `>=64` shifts, `INT64_MIN/-1`, `-INT64_MIN`, `-Wno-sign-compare`); UBSan gate only tested 2 subcommands |
| **`SH-C6`** | **HIGH** | Correctness, Isolation | Batched `al test --auto f1..fK` (`SH-P0-4`) faces top-level symbol collisions, shared-process global/TLS/ENV/`DIT` pollution, and trap-crash blast radius across batched suites |
| **`SH-C7`** | **HIGH** | Speed, Reliability | `gate.sh` `170 s -> 44 s -> < 32 s` lacks measured 14-step baseline, and Phase-3 DAG runs latency-sensitive `step_scale` (`test_compiler_speed_gate.sh`) concurrently with heavy CPU suites (guaranteed flake!) |
| **`SH-C8`** | **HIGH** | Speed (Refuted Claim) | Live `opt -passes=sroa -time-passes` measured **`68.0 ms` (`0.59%`)** out of `11.52 s` — `SH-P1-2`'s `25–35%` (`2.3 s -> 1.8 s`) claim for scalar `let` SSA elision is refuted; real `-O3` cost is post-SROA `__al_bounds_chk` / `%al_span` / `zext`/`trunc` churn |
| **`SH-C9`** | **MEDIUM-HIGH** | Security, Determinism | `al.bootstrap.alcert` schema/sidecar contract unspecified; `stage2_bin_sha256` on macOS is non-deterministic without `-Wl,-no_uuid` / path scrubbing; `-DAL_SEED_TU` needs `AL_SEED_TU_COUNT` completeness guard |
| **`SH-C10`** | **MEDIUM** | Accuracy, Security | `SH-P2-1` PGO (`AL_BOOTSTRAP_PGO=1`) lacks deterministic single-threaded instrumented PGO constraint and proof that PGO `build/al` still emits bit-identical `stage2.o` |
| **`SH-C11`** | **MEDIUM** | Safety, Parallelism | `SH-P1-4` TSan on 8-thread Stage-2 `dlopen`ing uninstrumented `libLLVM.dylib` risks TSan false positives/crashes; atomic work-stealing counter must be C11 `<stdatomic.h>` + LLVM `atomicrmw` clean |
| **`SH-C12`** | **MEDIUM** | Parallelism, Portability | Hardcoded M2 Pro 10-core schedules (`AL_JOBS=5×2`, `6+2+2`, `3×4`) will oversubscribe/OOM 2–4 core Linux CI runners (`7 GiB` RAM) and underutilize 16+ core hosts |
| **`SH-C13`** | **CRITICAL** | Security, OS Sandbox | Rev 1 omits Xcode-style OS-enforced sandboxing for self-hosting, compilation (incl. proc macros), & tests; live macOS `sandbox-exec` probes prove naive `deny default` aborts (`SIGABRT 134`) while blanket `(allow mach-lookup)` leaks IPC/DNS (`mDNSResponder`)! |
| **`SH-C14`** | **HIGH** | Safety, OS Sandbox | Unaddressed `al test` ORC LLJIT `MAP_JIT` (`pthread_jit_write_protect_np`), ASan/UBSan/TSan shadow-memory/Mach-port interactions, and loopback-only (`127.0.0.1`) network rules for `std/net` & `test_huge_deps.sh` inside Seatbelt/Landlock |
| **`SH-C15`** | **HIGH** | Security, Hermeticity | Missing TOCTOU / symlink escape protection and `al.toml` declared-input enforcement (catching undeclared implicit reads like Xcode's `ENABLE_USER_SCRIPT_SANDBOXING` and confining proc macros / `al expand` to read-only declared inputs) |
| **`SH-C16`** | **MEDIUM** | Security, Linux Portability | Missing Linux Landlock ABI v1..v5 matrix (`LANDLOCK_ACCESS_NET_CONNECT_TCP` requires kernel `>= 6.7`!) + `seccomp-bpf` (`AF_INET`/`AF_INET6`) fallback for older Ubuntu CI kernels (`5.15`/`6.5`) & fail-closed sandbox init contract |
| **`SH-C17`** | **CRITICAL** | Security, Architecture, Stdlib | Unified `SandboxPolicy` porting `AemiLisp` (`std/lisp/`) + `AemiSeatbelt` (`std/sandbox/seatbelt.al`) + Linux `std/sandbox/landlock.al` must resolve Seatbelt regex/deny-carveout vs Landlock `O_PATH` allow-only parity, SBPL injection escaping, zero-alloc `no_recursion` arena porting, and `W0207` C11-seed non-circularity |

---

## Detailed Adversarial Findings (All 6 Dimensions)

### `SH-C1` [CRITICAL — Security / Wheeler DDC]: Missed Live Cache Contamination in `selfhost_verify.sh` + Unsafe Compiler-Skip Coupling in `SH-P1-3`
- **Live Code Evidence:** `compiler/selfhost_verify.sh:36-37`:
  ```bash
  "$TMP/al_0" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_1" compiler/driver/al_cli.al
  "$TMP/al_1" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_2" compiler/driver/al_cli.al
  ```
  Rev 1 noted `al_1`'s cold cache cost (`6.37 s`) in `selfhost_verify.sh` but **missed the soundness defect**: `al_1` shares `--cache "$TMP/obj_cache"` with `al_0`! Because `al_0` and `al_1` compile identical sources with identical `apiH` and `optLevel`, `al_1` hits `237/237` of `al_0`'s cached `.o` files (and skips compilation via manifest link-skip), so `al_2` is linked directly from `al_0`'s objects rather than freshly compiled by `al_1`!
- **Secondary Defect (`SH-P1-3`):** Having `step_ddc` blindly skip Apple Clang because `step_bootstrap` ran earlier breaks whenever `bootstrap.sh` is invoked with `CC=gcc-16` or `CC=/opt/homebrew/opt/llvm/bin/clang` (or on Linux where Apple Clang does not exist!).
- **Required Fix in Rev 2:**
  1. Fix `selfhost_verify.sh` to NEVER share `--cache` across stages (give `al_0` and `al_1` distinct cache dirs, or disable `--cache` on Stage-1->2 bootstrap!).
  2. Keep `seed/verify_ddc.sh` **100% self-contained by default**; allow `gate.sh` to pass an explicit opt-in `--ref-hash <sha256> --already-verified-cc <realpath_of_CC>` (verified via `realpath` match against the compiler list, never hardcoded to "Apple Clang"), AND isolate every parallel `build-obj` stage in its own `$TMP/stage_<id>` working/output directory so temporary shard `.o` files can never collide.

---

### `SH-C2` [CRITICAL — Accuracy / C11 Standard]: `-DAL_SEED_TU=0..7` Silently Breaks Cross-TU `throws` (`AL_TLS`) and Duplicates 45 Runtime Helpers (`AL_FN`)
- **Live Code Evidence (`compiler/emit/c11_rt.al:25-88`, live `al_seed.c` probe):**
  1. **Broken cross-TU error propagation:** `seed/al_seed.c:41-42` emits:
     ```c
     #define AL_TLS static _Thread_local __attribute__((unused))
     AL_TLS int64_t _al_err_flag = 0;
     AL_TLS int64_t _al_err_code = 0;
     ```
     Under `-DAL_SEED_TU=0..7`, `static _Thread_local` creates **8 separate, isolated TLS variables** (one per `.o`). Any `throws` function compiled into `tu_3.o` writing `_al_err_flag = 1` is **invisible** to its caller in `tu_0.o` — silently breaking `try`/`catch` across TUs!
  2. **360 Duplicate Symbol Linker Errors:** `c11_rt.al` emits all **45 runtime helpers** (`UnsafeRawBuffer__str_byte`, `ConstantTime__select_*`, `HeapBuf__alloc*`, `al_b_*`, `UnsafeRawBuffer__call0..7`) using `AL_FN`, NOT `AL_RT` (`al_seed.c` currently has `9,909` `AL_FN` lines and **zero** `AL_RT` macro!). Simply redefining `#define AL_FN` to empty when `AL_SEED_TU` is defined will emit 45 duplicate external symbols in every TU!
  3. **`main()` & `AL_SEED_TU_COUNT` Completeness:** `main()` must be guarded exclusively to `AL_SEED_TU == 0`, and `al_seed.c` must emit `#define AL_SEED_TU_COUNT 8` plus `#if defined(AL_SEED_TU) && (AL_SEED_TU < 0 || AL_SEED_TU >= AL_SEED_TU_COUNT) #error ... #endif` so a chunk-count mismatch between `al_seed.c` and `bootstrap.sh` fails loudly instead of dropping functions.
  *(Note: We verified live that GCC 16 `-std=c11 -O0 -Wpedantic -Wall -Wextra -Werror` ALREADY passes with `0` warnings on monolithic `seed/al_seed.c`!)*
- **Required Fix in Rev 2:** Specify exact linkage split:
  - `AL_RT` = `static inline` (with `__attribute__((unused))` under `__GNUC__`/`__clang__`) for all 45 runtime helpers in `c11_rt.al`.
  - `_al_err_flag` / `_al_err_code` = `extern _Thread_local int64_t` in the shared prelude when `defined(AL_SEED_TU)`, with a single definition `_Thread_local int64_t _al_err_flag = 0; _Thread_local int64_t _al_err_code = 0;` inside `#if !defined(AL_SEED_TU) || AL_SEED_TU == 0`.
  - Add a live cross-TU `throws`/`try` test verifying error propagation across `TU 0 <-> TU 7`!

---

### `SH-C3` [CRITICAL — Correctness / Determinism & Performance]: `numShards` Is Currently Coupled to Host Core Count, Breaking `--jobs=1 == --jobs=8` Bit-Identity, and `U=24..32` Risks Regressing Stage-2 Self-Perf
- **Live Code Evidence (`compiler/driver/al_par.al:119-145`):**
  `DriverPar.partitionUnits` sets `numShards = DriverPar.chooseCoreCount(limitN: fileCount)` = `min(8, sysconf(_SC_NPROCESSORS_ONLN))`.
  - Therefore, Rev 1's §3.2 Item 4 claim (*"proving `SHA-256(build-obj -O3 --jobs=1)` vs `SHA-256(build-obj -O3 --jobs=8)` produce bit-identical `.o` files"*) is **FALSE** under the current architecture — and **ALREADY BROKEN across a 4-core CI runner (`numShards=4`) vs a 10-core M2 Pro (`numShards=8`)**!
  - Changing shard count changes module boundaries -> changes cross-function inlining, constant deduplication, and `ld -r` section ordering -> different `SHA-256(.o)`.
- **Unmeasured Inlining Regression (`SH-P1-1`):** Rev 1 proposes splitting `237` files into `24–32` micro-shards (`~7–10` files/shard vs `~30` files/shard today) without measuring the **runtime cost to the generated Stage-2 compiler**. Rev 1 itself showed `--single-thread` (`1` shard) makes `verify` **`1.28×` faster** (`74.9 ms` vs `95.9 ms`) than `8` shards! Cutting shard size another `3–4×` (`32` shards) will further restrict cross-module LLVM inlining and could make Stage-2 `10–20%` slower and larger!
- **Required Fix in Rev 2:**
  1. **Decouple Canonical Shard Count `U` from Worker Thread Count `W` (`--jobs=N`):** Fix `U` deterministically by graph weight / explicit flag (e.g., canonical `U = 16` or `U = 8` default, independent of `sysconf(NCPU)` and `--jobs`!), keep `objPtrs[0..U-1]` in fixed deterministic order for `ld -r`, and let `W` worker threads steal shards dynamically via an atomic counter. Now `--jobs=1`, `--jobs=4`, `--jobs=8`, 4-core CI, and 16-core hosts produce **100% bit-identical `.o`**!
  2. **Require an Empirical Pareto Sweep (`U ∈ {8, 12, 16, 24, 32}`):** Before locking `U`, measure `(cold build-obj -O3 wall time, peakFP, Stage-2 binary size, Stage-2 verify ms)` at each `U` — and keep `--single-thread` (or `U=1` ThinLTO) available for release installs (`~/.local/bin/al`).

---

### `SH-C4` [HIGH — Safety / Memory]: Double-Free, Dangling Pointers, Hardcoded `48_000_000` Bounds Bypass, and Overstated macOS `phys_footprint` Math in `SH-P0-5`
- **Live Code Evidence (`compiler/driver/al_cli.al:350-415`, `compiler/driver/al_par.al:36-41,424`):**
  1. **Double-Free & UAF Trap:** In `al_cli.al:350-415`, `runPipeline` owns `tokPool`, `astPool`, `extPool`, `fileMeta`, and `syms`, stores raw pointers to `astPool`/`extPool`/`syms` into `diagCtx[7..10]` (`fileMeta[32_786..32_787]`) and `syms.rawPtr` into `fileMeta[32_772..32_773]`, passes them into `runZeroTextBackend`, and unconditionally calls `.deallocate()` on all 5 at lines `411-415`. Furthermore, `DriverPar.buildParallel` (`al_par.al:424`) reconstructs `syms` from `fileMeta[32_772..32_773]` to run `hashApiTable`! Naively freeing `astPool`/`extPool`/`syms` inside `runZeroTextBackend` will **double-free** at `al_cli.al:411-415` and **UAF** on `fileMeta[32_772]` / `diagCtx`!
  2. **Silent Bounds-Check Bypass (`al_par.al:36-41`):** `DriverPar.shardWorker` hardcodes `makeSpan<u8>(..., 48_000_000)`, `makeSpan<u64>(..., 8_388_608)` (`tokPool`), and `makeSpan<u64>(..., 33_554_432)` (`binPool`)! Shrinking `srcPool` from `48 MiB` to `4.06 MiB` without threading exact `srcCap`/`tokCap`/`binCap` through `tasks[]` leaves workers with a **falsely huge `Span.count = 48_000_000`**, completely disarming bounds safety!
  3. **macOS Lazy-Page Math Error:** On macOS `arm64`, `calloc` (`Span.allocate`) uses lazy demand-paged zero fill for `>= 128 KiB` allocations; untouched pages of the `48 MiB` `srcPool` consume **0 bytes of `phys_footprint`**. Shrinking `srcPool` saves `44 MiB` of virtual address space, NOT `44 MiB` of `phys_footprint`! Therefore `SH-P0-5`'s target `482 MiB -> <= 390 MiB` (`-92 MiB`) from `srcPool` + `astPool/extPool` (`~35 MiB`) is overstated by `~50 MiB` unless `binPool` (`binCap`) + `tokPool` + worker peak are measured directly!
- **Required Fix in Rev 2:**
  1. Transfer ownership cleanly (pass `astPool`/`extPool`/`syms` as `inout` or zero pointers + guard `if astPool.count > 0` before dealloc; compute `apiH` before freeing `syms`; zero `fileMeta[32_772..32_773]` and `diagCtx[7..10]` upon free).
  2. Thread exact `srcCap`, `tokCap`, `binCap` into `DriverPar.tasks[]` so `shardWorker` never uses hardcoded capacities.
  3. Correct the P0 `phys_footprint` budget to realistic live-verifiable savings (`482 -> ~420–440 MiB` at P0, `< 280 MiB` at P1 via smaller micro-shard `LLVMContext` peak).

---

### `SH-C5` [HIGH — Safety / Accuracy]: UB-1 & UB-2 Are Symptoms of Systematic C11 Emitter Gaps, Not 2 Isolated Bugs — Plus Incomplete UBSan Coverage & `-Wno-sign-compare`
- **Attack:** Rev 1 ran UBSan on `al_seed` for only 2 invocations (`verify` + `build-obj -O0`) and proposed fixing UB-1 (`1 << u64`) and UB-2 (`c + 1` on `INT64_MAX`) plus wrapping helpers `+%`/`-%`/`*%`.
  What about the OTHER classic C11 §6.5 UB classes emitted by `compiler/emit/c11_expr_ops.al` that weren't exercised by those 2 traces?
  1. **Shift count `>= width`** (`x << s` or `x >> s` where `s >= 64` for `u64` or `s >= 32` for `u32` — C11 UB even when LHS is `uint64_t`!).
  2. **Left-shift of negative signed integer** (`(-1) << k` — C11 §6.5.7 UB even when result fits!).
  3. **Signed `INT64_MIN / -1`, `INT64_MIN % -1`, and unary `-INT64_MIN`** (C11 §6.5.5 UB; `-%` / wrapping negate must use unsigned arithmetic).
  4. **Silent `-Wno-sign-compare` suppression** in `bootstrap.sh:34` and `verify_ddc.sh:21` hiding signed/unsigned mismatches in `al_seed.c`.
  5. **Narrow UBSan test matrix:** `scripts/test_seed_sanitizers.sh` (`SH-P0-1`) must run `seed_ubsan` across **`lint`, `check`, `verify`, `emit-c`, `emit-llvm`, `build-obj -O0`, AND `test`** (not just `verify` + `build-obj -O0`) so all 5,015 functions' hot paths are exercised under `-fsanitize=address,undefined -fno-sanitize-recover=all`!
- **Required Fix in Rev 2:** Mandate systematic C11 UB-safe helper macros in `c11_rt.al`/`c11_expr_ops.al` (`AL_SHL_U64`, `AL_SHR_U64`, `AL_SAR_I64`, `AL_ADD/SUB/MUL_I64`, `AL_NEG_I64`), expand the `seed_ubsan` exercise matrix to all 7 CLI modes, and add a P1 milestone to audit & eliminate `-Wno-sign-compare`.

---

### `SH-C6` [HIGH — Correctness / Test Isolation]: `SH-P0-4` Batched `al test --auto f1..fK` Has 4 Concrete Soundness & Flakiness Hazards
- **Attack:** Merging 8–12 independent test files into one `al test --auto f1..fK` process (`al_tests/run_all.sh`) introduces 4 failure modes absent in 1-file-per-process execution:
  1. **Top-level symbol/module collisions:** Multiple files in `al_tests/` or `std/` define identically named private helpers or test structs (`struct S`, `fun helper()`, `test "..."`), causing duplicate-definition errors or cross-file shadowing when merged into one `SemaTable`!
  2. **Shared-process state leakage:** ORC LLJIT executes all batched test functions in one OS process. A test that mutates `PSTATE.DIT`, `_al_err_flag`, `umask`, `cwd`, env vars, or global POSIX state leaks dirty state to later suites in the same batch.
  3. **Crash/trap blast radius:** If one suite triggers `SIGILL`/`SIGSEGV`/`SIGABRT` (e.g., trap or sanitizer tests), it aborts the entire batch and masks results for the other 7–11 suites.
  4. **CLI flag heterogeneity:** Some suites require `--sanitize=all`, `--strict`, or isolated working dirs.
- **Required Fix in Rev 2:** Specify a **two-tier safe batching contract** for `SH-P0-4`:
  - Only batch **pure, collision-checked suites** (disjoint module paths, no duplicate top-level symbols, no process-mutating I/O/env/signal tests; `al_tests/` custom-harness & negative/trap tests stay isolated).
  - Reset `_al_err_flag = 0; _al_err_code = 0;` between every test function inside the ORC LLJIT test runner harness.
  - In `al_tests/run_all.sh`, on **any** non-zero exit (or signal crash) of a batch, automatically fall back to running each file in that batch individually to pinpoint the exact failing suite with zero masked regressions!

---

### `SH-C7` [HIGH — Speed / CI Reliability]: Unmeasured 14-Step `gate.sh` Baseline AND Guaranteed Flaky Speed-Gate Failure in Phase-3 DAG!
- **Attack 1 (Guaranteed CI Flake!):** Look at Rev 1 §3.4 Phase 3:
  ```text
  Phase 3 (28.0s..40.0s): [pco] || [soundness] || [sanitizers] || [scale]
  ```
  Look at `scripts/gate.sh:91-94`: **`step_scale` runs `scripts/test_compiler_speed_gate.sh`**, which enforces **hard wall-clock latency assertions** on compiler builds, AND `scripts/test_huge_deps.sh`, which spawns an 800-package build + loopback HTTP server! Running `step_scale` **concurrently** with `pco`, `soundness`, and `sanitizers` saturating all 10 cores will starve CPU/L2 cache and trigger **guaranteed flaky failures in `test_compiler_speed_gate.sh`**!
- **Attack 2 (Unverified Wall-Time Arithmetic):** Rev 1 measured `bootstrap` (`20.1 s`), `ddc` (`25.5 s`), and 40 suites of `tests`, then estimated the other 11 steps (`conformance 2s`, `examples 3s`, `devtools 10s`, `pco 10s`, `soundness 8s`, `sanitizers 9s`, `scale 5s`) without measuring them live. In reality, `sanitizers` (ASan+UBSan+TSan), `devtools` (`doc --verify` across docs-site + 95 std targets), and `soundness` (fuzz + adversarial CT `.o`) routinely dominate wall time!
- **Required Fix in Rev 2:**
  1. **Isolate `test_compiler_speed_gate.sh` in a dedicated quiet phase** (zero concurrent heavy jobs!) — or gate on `instructions:u` / serialized timing — so the DAG never introduces timing flakes!
  2. Either measure all 14 `gate.sh` steps live (adding the exact 14-step baseline table to §1.1) or explicitly label unmeasured step budgets as *estimated pending 14-step trace* and size Phase 1–3 budgets from the actual critical path!

---

### `SH-C8` [HIGH — Speed (Refuted Claim!)]: Live Measurement Refutes `SH-P1-2`'s `25–35%` Speedup Claim — `SROA` Takes Only `68.0 ms` (`0.59%` of `opt -O3`)!
- **Live Measurement Evidence (`cli.ll` = `340,721` lines, `237` files):**
  We ran two direct probes on `al emit-llvm --auto compiler/driver/al_cli.al`:
  1. **Alloca/load/store census:** `6,838` allocas (`3,777` scalar, `1,621` `%al_span`/struct, `1,440` array); `25,741 / 31,839` (`80.8%`) loads and `13,815 / 14,322` (`96.5%`) stores touch allocas directly.
  2. **Live `opt -passes=sroa -time-passes` timing:** **`SROAPass = 68.0 ms` (`0.0680 s` single-threaded = `~10 ms` across 8 cores!)** out of `11,520 ms` (`0.59%`!) of `opt default<O3>`!
- **Why Rev 1's Claim Fails:** Because `SROA` runs at the **start** of `default<O3>` and promotes all `3,777` scalar allocas in **`68 ms`**, `InstCombinePass` (`1.54 s`), `InlinerPass` (`1.24 s`), `GVNPass` (`0.98 s`), and `IndVarSimplifyPass` (`0.92 s`) ALREADY operate on promoted SSA registers! Eliminating immutable scalar `let` allocas in `llvm_lvar.al` will save **`~1–3%`** (IR construction + `~10 ms` parallel SROA), **NOT `25–35%` (`2.3 s -> 1.8 s`)**!
- **Where the REAL `InstCombine` / `Inliner` / `GVN` / `IndVarSimplify` Cost Comes From (Actionable Redirect!):**
  - `43,418` calls (heavy `__al_bounds_chk` + small static helper wrappers that `InlinerPass` evaluates at every call site),
  - `%al_span` fat-pointer `(ptr, len)` struct allocas/extracts/inserts (many NOT promoted cleanly across calls),
  - Redundant `zext`/`trunc` integer-width conversions (`usize`/`u32`/`u64`) emitted on every loop index, and
  - `-O3` aggressive loop passes (`IndVarSimplify` + `LoopFullUnroll` + `LoopIdiomRecognize` = `1.72 s`!) that `-O2` (or custom pass pipeline) trims cleanly — AND Rev 1's own table proved `-O2` Stage-2 is **faster** at `verify` (`91.4 ms` vs `95.9 ms`) than `-O3`!
- **Required Fix in Rev 2:** Replace `SH-P1-2`'s refuted `25–35%` `llvm_lvar.al` projection with honest measured attribution: (a) narrow `llvm_lvar.al` immutable scalar elision to its true `~3–5%` IR-size/build-time win (safe without phi-insertion), and (b) target the **actual post-SROA `-O3` bottlenecks** (bounds-check elision via `PCO` range facts, `%al_span` SSA scalarization, redundant `zext`/`trunc` pruning, and `-O2` default evaluation)!

---

### `SH-C9` [MEDIUM-HIGH — Security / Determinism]: Unspecified `.alcert` Schema & macOS Mach-O Executable Non-Determinism (`LC_UUID` / `codesign`)
- **Attack:**
  1. `SH-P1-5` proposes `build/al.bootstrap.alcert` containing `stage2_bin_sha256` without specifying its machine-parseable schema, verifier CLI, or strict sidecar separation (must NEVER be embedded in `build/al`, which would break self-hash).
  2. Even worse: on macOS `arm64`, `stage1.o == stage2.o` is bit-identical because Mach-O `.o` files have no `LC_UUID` or ad-hoc code signature — **BUT linked Mach-O executables (`build/al`) DO contain `LC_UUID`, debug `N_OSO` paths, and ad-hoc `LC_CODE_SIGNATURE` unless linked with `-Wl,-no_uuid` (or deterministic UUID) and scrubbed paths**! Two builds in `/tmp/a` vs `/tmp/b` will produce identical `stage2.o` (`SHA-256`) yet **different `stage2_bin_sha256`** unless linker determinism flags are specified!
- **Required Fix in Rev 2:**
  - Define an explicit canonical JSON/text sidecar schema for `build/al.bootstrap.alcert` (never embedded in `build/al`) with a verifier command (`scripts/verify_bootstrap_cert.sh`).
  - Specify deterministic linker flags (`-Wl,-no_uuid` / `-Wl,-reproducible` on Darwin `ld64`, `--build-id=none` on GNU/LLD ELF) in `DriverLlvm.linkMachO` / `al link-obj` AND test cross-workdir binary determinism (`/tmp/a` vs `/tmp/b`) in `SH-P2-3`!

---

### `SH-C10` [MEDIUM — Accuracy / Security]: `SH-P2-1` PGO Determinism & DDC Preservation
- **Attack:** `SH-P2-1` (`AL_BOOTSTRAP_PGO=1`) does not guard against non-deterministic profile generation (sample-PGO jitter or multithreaded atomic-less counter races in `.profraw`) or verify that PGO-optimized `build/al` preserves exact codegen equivalence!
- **Required Fix in Rev 2:** Specify: (a) deterministic **instrumented** PGO trained on a fixed single-threaded canonical workload (`--jobs=1` on `compiler/driver/al_cli.al`), (b) mandatory post-PGO fixed-point assertion `SHA-256(stage2.o via PGO build/al) == SHA-256(stage1.o via al_seed)`, proving PGO accelerates `build/al` without altering a single emitted bit!

---

### `SH-C11` [MEDIUM — Safety / Parallelism]: `SH-P1-4` TSan vs Uninstrumented `libLLVM.dylib` & Portable Atomics for Work-Stealing
- **Attack:**
  1. Instrumenting Stage-2 with `--sanitize=tsan` while `dlopen`ing Homebrew's uninstrumented `libLLVM.dylib` frequently triggers TSan false positives on C++ `std::mutex`/`ManagedStatic` inside LLVM (or macOS TSan/dyld crashes!).
  2. Rev 1 §3.4 proposes `__atomic_fetch_add` for `DriverPar`'s micro-shard work-stealing counter — raw GNU builtins violate strict ISO C11 `-std=c11 -Wpedantic` (on non-GNU compilers) and need explicit `al` lowering in BOTH C11 (`<stdatomic.h>` `atomic_fetch_add_explicit`) and LLVM (`atomicrmw add ... acq_rel`).
- **Required Fix in Rev 2:**
  1. Scope `SH-P1-4` TSan verification explicitly: run `--sanitize=tsan` on `al`'s **pure-`al` parallel frontend (`DriverFePar`), parallel cache prep (`prepareUnits`), and `al_cache` concurrency** (zero uninstrumented `libLLVM.dylib` false positives), plus an isolated `libLLVM` thread-safety smoke test with documented TSan suppression file for external `libLLVM.dylib` internals if needed!
  2. Require C11 `<stdatomic.h>` / `std.concurrency.atomic` (`atomicrmw`) for `DriverPar`'s work-stealing `nextUnit` counter so Stage-0 C11 (`-Wpedantic`) and Stage-2 LLVM are both provably race-free.

---

### `SH-C12` [MEDIUM — Parallelism / Portability]: Hardcoded M2 Pro 10-Core Budgets Break Linux CI (2–4 Cores, 7 GiB RAM) & High-Core Hosts
- **Attack:** Design B (`AL_JOBS=5 × 2`), Design C (`6 + 2 + 2` C11 + `3 × AL_JOBS=4`), and the `gate.sh` DAG hardcode Apple M2 Pro's 10 cores (`6 P + 4 E`) and `16 GiB` RAM. On a 4-core / 7 GiB GitHub Actions Linux runner (`ubuntu-latest`), `3 × AL_JOBS=4` spawns 12 LLVM `-O3` threads (`3×` oversubscription, L2 thrash, OOM risk); on a 24-core workstation, it leaves >50% of cores idle.
- **Required Fix in Rev 2:** Parameterize ALL concurrency budgets in `bootstrap.sh`, `verify_ddc.sh`, and `gate.sh` from detected `NCPU` (`sysctl -n hw.ncpu` / `nproc`) and `MEM_GIB` (`sysctl -n hw.memsize` / `/proc/meminfo`):
  - `STAGE_CONC = clamp(1, 3, min(NCPU / 3, MEM_GIB / 2))`
  - `AL_JOBS_PER_PROC = max(1, NCPU / STAGE_CONC)`
  - Split-K C11 parallelism capped at `min(AL_SEED_TU_COUNT, NCPU)` with total concurrent C11 jobs `<= NCPU` across all DDC compilers.

---

### `SH-C13` [CRITICAL — Security / macOS Seatbelt SBPL]: Missing Xcode-Style OS-Enforced Sandboxing + Live-Verified Seatbelt Pitfalls (`SIGABRT 134` vs Blanket `mach-lookup` Exfiltration!)
- **Gap in Rev 1:** Rev 1 focuses on Wheeler DDC & path-leakage checks, but has **zero OS-enforced sandboxing** around self-hosting (`bootstrap.sh`, `verify_ddc.sh`), compilation (including proc macros / `al expand`), or test execution (`al test`). An undeclared file read, rogue proc macro, or compromised dependency test can currently read `$HOME/.ssh`, `$HOME/.aws`, Keychain, or open arbitrary outbound network sockets!
- **Live macOS `arm64` `sandbox-exec` Evidence (Tested Directly Against `~/.local/bin/al`):**
  1. **Trap #1 (Naive `deny default` -> Instant `SIGABRT` `134` Before `main()`):** We tested a strict allowlist SBPL omitting dyld/Mach bootstrap services and `/System/Volumes/Preboot/Cryptexes` -> **ALL 5 commands (`al test`, `al build`, `al test --sanitize=all`, `/bin/cat`, `/usr/bin/curl`) died immediately with `Abort trap: 6` (`exit 134`) inside `dyld` / `libSystem` startup**!
  2. **Trap #2 (Confirmed Working Xcode-Style Profile — AND Its Subtle Exfiltration Hole!):** Testing an Xcode-style `(deny default)` + `(deny network*)` + `(deny file-read* (subpath "$HOME"))` + declared allowlist (`$REPO`, `$AL_BIN`, `$TMPDIR`, `/dev/null`, `/usr`, `/System`, `/Library`, `/Applications/Xcode.app`, `/opt/homebrew`) **PASSED ALL THREE** live:
     - `al test` (ORC LLJIT `MAP_JIT`): **`1/1` PASS**,
     - `al build` (`cc`/`ld_prime`/ad-hoc `codesign`): **PASS (`80.63 ms`)**,
     - `al test --sanitize=all` (ASan+UBSan): **`1/1` PASS**,
     - `cat ~/.ssh/config`: **`Operation not permitted` (`EPERM`)**,
     - `curl https://1.1.1.1`: **BLOCKED!**
     **HOWEVER**, blanket `(allow mach-lookup)` STILL permits Mach IPC to host daemons (`com.apple.mDNSResponder` DNS exfiltration!, `com.apple.SecurityServer`, `com.apple.pasteboard`, `com.apple.nsurlsessiond`)!
  3. **Trap #3 (`sandbox-exec` Deprecation & Nesting):** `/usr/bin/sandbox-exec` is marked deprecated by Apple (though still actively used by Xcode `ENABLE_USER_SCRIPT_SANDBOXING` and Bazel), AND on macOS a process already inside a Seatbelt sandbox **cannot** weaken or re-apply an incompatible `sandbox_init()` (`EPERM`). The toolchain must detect nested-sandbox environments cleanly (fail-closed in strict CI `--sandbox=strict`, warn/no-op only when already strictly sandboxed or when `--sandbox=auto` detects an outer stricter profile).
- **Required Fix in Rev 2:**
  1. Design a first-class OS-enforced sandbox wrapper (`al --sandbox=strict|auto|off` + `scripts/al_sandbox.sh` / `compiler/driver/al_sandbox.al`) enforced across `bootstrap.sh`, `verify_ddc.sh`, `al build` (incl. proc macros / `al expand`), and `al test`!
  2. Enumerate the **exact minimal verified macOS SBPL allowlist** for `clang`, `gcc-16`, `ld_prime`, `codesign`, `libLLVM.dylib`, `dyld` Cryptexes, `sysctl-read`, `/dev/null`, `/dev/urandom`, AND **narrow `mach-lookup`** (explicitly denying `mDNSResponder`, `SecurityServer`, `nsurlsessiond`, `pasteboard` instead of blanket `(allow mach-lookup)`!).

---

### `SH-C14` [HIGH — Safety / Runtime Compatibility]: ORC LLJIT `MAP_JIT`, ASan/UBSan/TSan Shadow Memory & Loopback-Only Network Rules Inside Seatbelt / Landlock
- **Attack:** Rev 1 never checks how `al`'s runtime execution modes interact with OS sandboxes:
  1. **`al test` ORC LLJIT (`MAP_JIT` + `pthread_jit_write_protect_np`):** On Apple Silicon, JIT code pages require `MAP_JIT` (`mmap` with `PROT_READ|PROT_WRITE|PROT_EXEC` + W^X toggling) and on hardened Seatbelt profiles `(allow dynamic-code-generation)` (or explicit `file-map-executable` on `libLLVM.dylib`). On Linux `seccomp-bpf`, overly aggressive `mmap(PROT_EXEC)` filters will break ORC LLJIT unless JIT tests use a distinct `test-jit` profile vs the stricter `compile`/`proc-macro` profile (which requires **zero** `dynamic-code-generation` for `al build`!).
  2. **ASan / UBSan / TSan Shadow Memory & Symbolizer:** ASan reserves `~16–20 TiB` of virtual shadow address space (`RLIMIT_AS` MUST NOT be clamped tightly!) and invokes `atos`/`llvm-symbolizer` (requires read access to the binary & `dsymutil`/SDK tools, and Mach exception ports `task_for_pid(self)` on macOS!). TSan uses additional thread/shadow mappings.
  3. **Loopback-Only Tests (`std/net/*`, `std/http/*`, `scripts/test_huge_deps.sh`):** Several legitimate tests bind `127.0.0.1` / `::1` loopback sockets (e.g., `test_huge_deps.sh`'s local HTTP registry test and `std/net/tcp.al`). A blanket `deny network*` will break them unless the test sandbox supports an explicit `--sandbox-net=none|loopback` tier (defaulting to `none` for compilation, proc macros, bootstrap, DDC, and pure tests, and `loopback` ONLY for explicitly declared networking tests — NEVER arbitrary outbound WAN!).
- **Required Fix in Rev 2:** Define a **3-profile sandbox matrix** (`compile-strict`: no net, no `dynamic-code-generation`, writes ONLY `$TMPDIR` + declared `-o` output; `test-jit`: no net, `MAP_JIT` allowed, ASan shadow-safe, writes ONLY `$TMPDIR`; `test-loopback`: `127.0.0.1`/`::1` only, zero WAN, opt-in per suite) with live verification across `al build`, `al test`, `al test --sanitize=all`, and `test_huge_deps.sh`!

---

### `SH-C15` [HIGH — Security / Hermeticity]: TOCTOU / Symlink Escape & Xcode-Style `al.toml` Declared-Input Enforcement
- **Attack:** Even with path-based Seatbelt/Landlock rules, two real-world build-sandbox escapes break hermeticity if left unaddressed:
  1. **Symlink Escape & TOCTOU on Declared Output Paths:** If an untrusted build/test or malicious tarball places a symlink `$OUT_DIR/evil.o -> $HOME/.ssh/authorized_keys` (or inside `$TMPDIR`), path-prefix allowlisting on `$OUT_DIR` alone won't stop symlink traversal unless the sandbox restricts the target path too AND `al` opens all outputs with `O_NOFOLLOW` + canonical `realpath` verification BEFORE spawning the sandbox!
  2. **Undeclared Implicit Input Reads (Xcode `ENABLE_USER_SCRIPT_SANDBOXING` Equivalence):** Merely allowing `(subpath "$REPO")` lets a build step or proc macro silently read undeclared files anywhere in the repo (breaking incremental cache soundness and hidden-dependency detection!). True Xcode-style hermetic sandboxing derives the **exact read allowlist** from `al.toml` + `al resolve` (only declared source roots, lockfile CAS entries under `~/.cache/al/cas/v1/src/<sha256>`, and `std/`), so any undeclared file read fails immediately with `EPERM` + an actionable diagnostic!
  3. **Proc Macros / `al expand` / Build Hooks:** Compile-time expansion (`al expand` / proc macros) runs arbitrary package code during `al build` — it MUST run under the strictest profile (`deny network*`, read-only declared inputs, zero `$HOME`, zero writes except its output pipe/temp file)!
- **Required Fix in Rev 2:** Specify: (a) canonical `realpath` resolution + `O_NOFOLLOW` output writes before sandbox entry, (b) `al.toml` + `al resolve` declared-input manifest generation feeding the Seatbelt/Landlock read allowlist (catching undeclared reads as `EPERM` build errors!), and (c) dedicated ultra-tight `proc-macro` sandbox profile!

---

### `SH-C16` [MEDIUM — Security / Linux Portability]: Linux Landlock ABI v1..v5 Fragmentation & `seccomp-bpf` Network Fallback
- **Attack:** On Linux, Landlock LSM capabilities vary sharply across CI and developer kernels:
  - **ABI v1 (Linux `>= 5.13`):** Filesystem read/write/exec path scoping only — **ZERO network restriction!**
  - **ABI v2 (`>= 5.19`):** `LANDLOCK_ACCESS_FS_REFER` (hardlink/rename across directories — critical to prevent cross-dir link escapes!).
  - **ABI v3 (`>= 6.2`):** `LANDLOCK_ACCESS_FS_TRUNCATE` (without v3, `ftruncate` can bypass write rules if omitted!).
  - **ABI v4 (`>= 6.7`):** `LANDLOCK_ACCESS_NET_BIND_TCP` & `LANDLOCK_ACCESS_NET_CONNECT_TCP` — **still does NOT block UDP (`AF_INET`/`SOCK_DGRAM`, e.g., DNS exfiltration!) or raw/AF_UNIX sockets!**
  - **ABI v5 (`>= 6.10`):** `LANDLOCK_ACCESS_FS_IOCTL_DEV` + scoped abstract UNIX/signals.
  - **Ubuntu 22.04 LTS (`5.15`) / older CI runners (`6.5`)** do NOT even have Landlock ABI v4! Relying solely on Landlock on Linux leaves **UDP DNS exfiltration open on ALL kernels** and **ALL TCP open on kernels `< 6.7`**!
- **Required Fix in Rev 2:** Require a **defense-in-depth Linux sandbox stack** (`PR_SET_NO_NEW_PRIVS` + Landlock best-available ABI v1..v5 for filesystem confinement + **`seccomp-bpf` socket filter** denying `socket(AF_INET|AF_INET6|AF_PACKET, ...)` in `compile-strict`/`test-jit`, or `CLONE_NEWNET` unprivileged network namespace with `lo` up for `test-loopback`), plus **strict fail-closed semantics** (`--sandbox=strict` MUST abort with a clear error rather than silently running unsandboxed if Landlock/seccomp/Seatbelt is unavailable!).

---

### `SH-C17` [CRITICAL — Security / Architecture]: Unified `SandboxPolicy` Porting `AemiLisp` (`std/lisp/`) + `AemiSeatbelt` (`std/sandbox/seatbelt.al`) + Linux `std/sandbox/landlock.al` — Parity Gaps, SBPL Injection & C11-Seed Non-Circularity
- **Context:** Integrating `AemiLisp` (`/Users/gc/Developer/family/AemiLisp` -> `std/lisp/`) and `AemiSeatbelt` (`/Users/gc/Developer/family/AemiSeatbelt` -> `std/sandbox/seatbelt.al`) with a matching Linux Landlock+seccomp backend (`std/sandbox/landlock.al`) behind a unified `SandboxPolicy` API is a huge differentiator — **provided four subtle traps are closed up front**:
  1. **Seatbelt vs Landlock Semantic Parity Gap:** `AemiSeatbelt` (`SBFilter`, `SBRule`) supports `deny` carve-outs under `allow` (e.g., `(allow file-read*) (deny file-read* (subpath "$HOME"))`), path regexes (`regex`, `prefix`), and non-existent output file literals (`(literal "/tmp/out.o")`). Linux **Landlock LSM** is **strictly allowlist-only over open `O_PATH` file descriptors of ALREADY-EXISTING paths** — it has **NO `deny` carve-out**, **NO path regex**, and **cannot add a rule for a file that doesn't exist yet** (you must allow the existing parent directory!). Therefore, the unified `SandboxPolicy` IR MUST be **strictly allowlist-only over canonical existing directory/file subpaths + typed capability enums** (`readPaths`, `writeDirs`, `execPaths`, `netMode: none|loopback`, `jitAllowed`, `machProfile: minimal`), compiling losslessly to BOTH `AemiSeatbelt` SBPL (with `SeatbeltAnalyzer`/`SeatbeltProofs` static proof verification!) AND Linux Landlock+seccomp — while rejecting non-portable regex/carve-out rules in cross-platform policies!
  2. **SBPL String-Injection Attack Surface:** Interpolating untrusted paths from `al.toml` or CLI `-o` into SBPL S-expressions (e.g. a directory named `foo") (allow network*) ("`) is a **classic sandbox escape**! `std/lisp/` + `std/sandbox/seatbelt.al` MUST formally verify strict SBPL string escaping (rejecting NUL/control bytes and escaping `\` and `"` via `LispFormatter` / `SeatbeltBuilder` + adversarial injection tests in `al test`!).
  3. **Zero-Alloc / `no_recursion` / `<= 500L` Porting Discipline:** `AemiLisp` (`LispNodeID`, `LispByteSpan`, `LispBounds`) and `AemiSeatbelt` (`SeatbeltStack`, `SeatbeltAnalyzer`, `SeatbeltProofs`) already use flat arena/stack designs well suited to `al` `proven mod`, `no_alloc`, `no_recursion` — Rev 2 must explicitly specify flat `Span<u32>` arena lowering (replacing Swift `indirect enum` / recursive `SBFilter` with bounded `limit N` iterative `SeatbeltStack` traversals) and `<= 500` LOC/file modularization.
  4. **Zero Circular Dependency with C11-Seed Bootstrap (`W0207`):** `compiler/` (`seed/al_seed.c`) MUST NOT `use al.std.*` (`W0207` strict isolation invariant!). Rev 2 must separate:
     - `std/lisp/` + `std/sandbox/{policy,seatbelt,landlock}.al` (first-class `al` stdlib for user apps, `al test`, proc macros, and external tooling), AND
     - a tiny self-contained C11-seed-safe `compiler/driver/al_sandbox.al` (zero `use al.std.*`, invoking `sandbox_init` / `landlock_*` / `prctl(PR_SET_SECCOMP)` directly from the same canonical allowlist `SandboxPolicy` schema!) + outer POSIX bootstrap wrapper (`scripts/al_sandbox.sh`) so `seed/bootstrap.sh` & `seed/verify_ddc.sh` run sandboxed **even at Stage-0 before `std/sandbox` is compiled**!

---

## Sign-Off Criteria for Round 2

`thread-13` will sign off at **`0` blind spots remaining** once `docs/research/bsota_selfhost_toolchain_speed.md` (Rev 2) resolves all **17 findings (`SH-C1..SH-C17`)** with:
1. `selfhost_verify.sh:36-37` cache-contamination fix + `verify_ddc.sh` self-contained default + `realpath`-verified opt-in reuse (`SH-C1`).
2. Complete C11 split-TU linkage contract (`AL_RT` vs `AL_FN`, `extern _Thread_local _al_err_{flag,code}` defined once in TU 0, `main()` in TU 0, `AL_SEED_TU_COUNT` guard + cross-TU `throws` test) (`SH-C2`).
3. Canonical shard count `U` decoupled from worker count `W` (`--jobs`) + empirical Pareto sweep `U ∈ {8,12,16,24,32}` before changing default `U` (`SH-C3`).
4. Safe ownership transfer + zeroed `fileMeta`/`diagCtx` + exact `srcCap`/`tokCap`/`binCap` in `DriverPar` + corrected macOS lazy-page `phys_footprint` budget (`SH-C4`).
5. Systematic C11 UB-safe op helpers (`c11_expr_ops.al`) + 7-mode `seed_ubsan` matrix + `-Wno-sign-compare` cleanup milestone (`SH-C5`).
6. Safe `al test --batch` contract (collision check, TLS reset between tests, single-file fallback on batch fail/crash) (`SH-C6`).
7. Quiet isolated phase for `test_compiler_speed_gate.sh` + honest 14-step `gate.sh` timing table (`SH-C7`).
8. Honest post-SROA `-O3` attribution (`SROA = 68 ms / 0.59%`) replacing the refuted `25–35%` `llvm_lvar.al` speedup claim (`SH-C8`).
9. Canonical sidecar `.alcert` schema + deterministic linker flags (`-Wl,-no_uuid` / `--build-id=none`) (`SH-C9`).
10. Deterministic single-threaded instrumented PGO + post-PGO `stage2.o` bit-identity proof (`SH-C10`).
11. Scoped `TSan` strategy for uninstrumented `libLLVM.dylib` + portable `<stdatomic.h>`/`atomicrmw` work-stealing counter (`SH-C11`).
12. `NCPU` + `MEM_GIB`-parameterized concurrency formulas for 2–4 core Linux CI through 24+ core hosts (`SH-C12`).
13. Xcode-style OS-enforced sandboxing architecture across bootstrap/DDC/compile/proc-macros/tests with minimal verified macOS SBPL (narrowed `mach-lookup` blocking `mDNSResponder`/`SecurityServer`, nested-sandbox handling) (`SH-C13`).
14. 3-profile sandbox matrix (`compile-strict`, `test-jit` with `MAP_JIT` & ASan shadow compatibility, `test-loopback` for `127.0.0.1` tests) (`SH-C14`).
15. Symlink/TOCTOU protection (`realpath` + `O_NOFOLLOW`), `al.toml` + `al resolve` declared-input enforcement, and locked-down proc-macro profile (`SH-C15`).
16. Defense-in-depth Linux Landlock ABI v1..v5 + `seccomp-bpf` (`AF_INET`/`AF_INET6`/UDP block) / `CLONE_NEWNET` loopback + fail-closed `--sandbox=strict` (`SH-C16`).
17. Unified `SandboxPolicy` architecture porting `AemiLisp` (`std/lisp/`) + `AemiSeatbelt` (`std/sandbox/seatbelt.al`) + Linux `std/sandbox/landlock.al` resolving Seatbelt-vs-Landlock allowlist parity, SBPL injection escaping, zero-alloc `no_recursion` arena porting, and `W0207` C11-seed non-circularity (`SH-C17`).

---

## Round-2 Verification & Final Sign-Off

> **Verdict (Round 2):** **APPROVED — `17/17` (`SH-C1..SH-C17`) CLOSED, `0` BLIND SPOTS REMAINING**
> **Signed off by:** `thread-13` (Adversarial Challenger) on `docs/research/bsota_selfhost_toolchain_speed.md` (Rev 2)

All 17 Round-1 findings (`5` CRITICAL, `7` HIGH, `5` MEDIUM) have been rigorously closed in Rev 2 with live verification — including live macOS Seatbelt `(import "dyld-support.sb")` + narrowed `mach-lookup` + `-D` parameter interning + direct `ld_prime -no_uuid` cross-workdir bit-identical Mach-O linking (`0dc643fd...`, `49.5 ms`, `0%` steady-state CPU overhead, `+5.50 ms` `sandbox_init_with_parameters`), exact `SROA = 68.0 ms (0.59%)` post-SROA attribution, `AL_RT` + `extern _Thread_local _al_err_{flag,code}` split-TU linkage, canonical shard decoupling (`U` vs `--jobs=W`), safe ownership/capacity threading in `al_cli.al`/`al_par.al`, Phase-4 quiet `step_scale` DAG isolation, and unified allowlist-only `SandboxPolicy` porting `AemiLisp` (`std/lisp/`) + `AemiSeatbelt` (`std/sandbox/seatbelt.al`) + Linux Landlock/seccomp (`std/sandbox/landlock.al`) with `W0207` C11-seed non-circularity (`compiler/driver/al_sandbox.al`). Ready for engineering wave execution!
