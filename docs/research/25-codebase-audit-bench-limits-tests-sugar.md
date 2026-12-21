# Comprehensive Codebase Audit & Staged Improvement Proposition

- **Date:** 2026-12-21
- **Scope:** Full read-only audit of `/Users/gc/Developer/al` (`487` `.al` files / `117,996` LOC, `602` `.swift` files / `140,213` LOC, `12` `.c` files / `9,636` LOC) plus cross-reference with local `ordo-one/package-benchmark`, `oha`, and `jemalloc` installations.
- **Coordination Rule:** `main` is actively refactoring `bootstrap/emit/` (`git status` shows active splits on `llvm_ast_assign.al`, `llvm_lower_expr.al`, `llvm_expr_*.al`) and progressing through Phases 13A–14B. Every staged slice below is explicitly scheduled to **avoid build/git contention with `main`**.

---

## Executive Scorecard (Current State vs Target)

| Topic | Audited Reality Today | Key Gap / Risk | Target End State |
|---|---|---|---|
| **1. Scientific Benchmark API + CLI (`al bench` / `al-bench`)** | Ad-hoc shell/C scripts in `Benchmarks/` (`bench_al_and_c.c`, `run_benchmarks.sh`, `AlTargetBenchTests.swift`); **no `al bench` subcommand**, no `std/bench`, no allocation/instruction/energy/CI stats | Cannot measure allocs, retired instructions, RSS, CPU, or energy with margins of error for `al` or external projects | Native pure-`al` library (`std/bench`) + standalone CLI (`al bench` & `al-bench`) matching `ordo-benchmark` + `oha` + `jemalloc` + Apple Silicon energy rigor |
| **2. Strict `<= 500` Line Limit (Zero Ignores)** | **0 `.al` files > 500 L**, BUT **108 `.al` files are 351–500 L** using `style:disable:file lint file_length` (against `.al-style.toml`'s `350` limit) + **4 stale** `<= 350` L; **24 Swift `Sources/` files are 505–543 physical L** (`ignore_comment_only_lines` hides them); **11 Swift `Tests/` files are 512–760 L**; **`Sources/CAlBootstrap/al_bootstrap_lexer.c` is 8,471 L** | Policy mismatch (`350` vs `500`), 112 `file_length` suppressions in `.al`, 35 Swift files > 500 physical lines, monolithic C seed | Unified **hard `500`-line physical limit across ALL hand-authored files** (zero `file_length` ignore directives), modularized generated C seed (`<= 500` L/unit or explicit generated-artifact boundary) |
| **3. Test Coverage & Modern `expect` Idioms** | `std/`: **278 `test` blocks — only 10 (3.6%) use `expect`**, **268 (96.4%) return trailing `bool` (`258` coalesced `&&`)**; **98/300 `std/` files (32.7%)** & **121/150 `bootstrap/` files (80.7%)** have **zero** in-file tests; `Sources/al` CLI (`3,167` LOC) has `0` Swift unit-test imports | Coalesced `&&` tests give opaque pass/fail with no `[left=..., right=...]`; large swaths of `std/graphics`, `std/text`, `std/formal`, `std/ui`, `bootstrap/` untested | `100%` `expect`/`require`/`expectTrap` migration (0 coalesced `bool` tests), `>90%` per-file test presence across `std/` & `bootstrap/`, dedicated CLI/target test suites, new `expectThrows`/`expectNear`/`expectBytesEqual` builtins |
| **4. Syntactic Sugar & Computed Properties** | **Computed properties: 3 uses total** (all in 1 test file, **0 in `std/`/`bootstrap/`/`examples/`**); **`.(...)`: 5 uses** vs `492` explicit `T(...)` candidates; **`Type.member`: 2,438 explicit sites**; **88** `is*/has*/count/len` getter methods + **590** zero-arg `static fun`s | 3 real compiler gaps block full sugar adoption (`static var` missing in `resolveContextualMember`, binary ops don't propagate `expectedType`, Stage-1 dot-init/member parity); `std/` doesn't showcase `al`'s ergonomics | Fix 3 compiler contextual-resolution gaps, migrate `std/` & `examples/` idiomatically to `.(...)`, `.<member>`, and computed properties (and keep `bootstrap/` self-host safe) |

---

## Topic 1 — Scientific, Statistically Rigorous Benchmark Suite (`std/bench` + `al bench` / `al-bench`)

### 1.1 Lessons Extracted from Trusted Benchmarks (Audited Locally)
1. **Ordo One `package-benchmark` (audited in local SwiftPM cache):**
   - **Deterministic CI-gateable metrics:** retired `instructions` (`proc_pid_rusage` → `ri_instructions` on Darwin; `perf_event_open` `PERF_COUNT_HW_INSTRUCTIONS` on Linux) and exact `mallocCountTotal` / `freeCountTotal` / `mallocBytesCount` / `mallocFreeDelta` / `memoryLeakedBytes`.
   - **Memory & OS counters:** `peakMemoryResident` (`ri_phys_footprint` / `ru_maxrss`), `allocatedResidentMemory`, `cpuUser`, `cpuSystem`, `cpuTotal`, `wallClock`, `throughput`, `syscalls`, `contextSwitches`.
   - **Histogram percentiles (`p0/p25/p50/p75/p90/p99/p100`)** + baseline comparison with relative/absolute regression thresholds + `blackHole` anti-DCE barrier.
   - **Known limitation to beat:** Ordo does NOT measure hardware energy, does NOT distinguish P-core vs E-core scheduling, lacks paired-bootstrap confidence intervals (margins of error), and requires external `jemalloc` linking for malloc stats.
2. **`jemalloc` (`/opt/homebrew/opt/jemalloc/`):**
   - Exact allocation telemetry via `mallctlnametomib` + `thread.tcache.flush` + `epoch` refresh reading `stats.allocated`, `stats.active`, `stats.resident`, `stats.mapped`, and per-size-class small/large allocation counts (`<= 16 KB` vs `> 16 KB`).
   - **Our advantage for `al` + external C/Rust/Swift binaries:**
     - **In-process `al` mode:** `al` ALREADY has `@__al_test_alloc`/`@__al_test_free` IR hooks (`LLVMEmitter+TestRuntime.swift:269`). Extending this to a zero-lock thread-local `@__al_bench_alloc_stats` struct gives **exact per-iteration alloc count, free count, bytes allocated, peak live bytes, and size-class histograms with ~2 ns overhead and ZERO external jemalloc dependency**!
     - **External binary/FFI mode (`al-bench run -- <cmd>` or C ABI `libalbench`):** Optional `DYLD_INSERT_LIBRARIES` / `LD_PRELOAD` lightweight allocator interposer OR `jemalloc` `mallctl` backend when linked, so `al-bench` works on **any** project (Swift, Rust, C, Zig, Go, Python).
3. **`oha` (`/opt/homebrew/bin/oha`):**
   - **Coordinated-omission latency correction** (`--latency-correction` under fixed-QPS rate limiting) — critical for HTTP/RPC/service benchmarks.
   - **Phase breakdown** (DNS, TCP connect, TLS handshake, TTFB, body transfer), ASCII terminal histograms + latency distribution bar charts, live TUI (`--no-tui` for CI), and machine-readable JSON/CSV/Markdown export.
4. **Criterion / Divan / Hyperfine / Our Own Scientific Audit (`docs/research/23–24`):**
   - **Auto-batching to beat timer & energy quantization (`zE = 0`):** Automatically scale iterations-per-round `K` until each measurement round exceeds both `>= 20 ms` (so `ri_energy_nj` never returns `0`) and `>= 1000 × clock_resolution`.
   - **Interleaved A/B execution (`A_1, B_1, A_2, B_2, ...` with randomized or alternating parity):** Eliminates thermal throttling & DVFS drift bias; enables **paired** statistics.
   - **Distribution-free margins of error:** Median + MAD/IQR, **paired bootstrap 95% / 99% confidence intervals (`B = 2,000–10,000` resamples)** for both absolute values (`median ± MoE`) and ratios (`B/A [lo, hi]`), Mann-Whitney U / Wilcoxon signed-rank p-value, and Tukey-fence outlier classification (`mild` / `severe`).
   - **Honest hardware telemetry:** Report `P-core` (`QOS_CLASS_USER_INTERACTIVE`) vs `E-core` (`QOS_CLASS_BACKGROUND`) cluster pinning, `ri_energy_nj` core energy (`mJ/op`, `pJ/FLOP`) with explicit zero-quantization counter (`zE`), optional `--powermetrics` (macOS) / RAPL (Linux) whole-SoC rail calibration, and **noise-floor self-test** (measure empty harness loop first and subtract/flag if signal `< 5×` harness overhead).

### 1.2 Proposed Architecture: Dual-Layer `std/bench` + `al bench` / Standalone `al-bench`
1. **Pure-`al` Library API (`std/bench/` — all files `<= 350` lines):**
   - `std/bench/clock.al` — `CLOCK_UPTIME_RAW` / `mach_continuous_time` / `CLOCK_MONOTONIC_RAW`, clock-resolution probe, `blackHole<T>(_ value: T)` (lowering to `@llvm.sideeffect` / `asm volatile "" : "+r"`).
   - `std/bench/counters.al` — Cross-platform OS/HW telemetry:
     - **macOS (Apple Silicon):** `proc_pid_rusage(RUSAGE_INFO_V6)` → `ri_instructions`, `ri_cycles` (IPC!), `ri_user_time`, `ri_system_time`, `ri_phys_footprint`, `ri_lifetime_max_phys_footprint`, `ri_energy_nj`, `ri_wired_size`, `ri_diskio_bytesread/written`; `getrusage` (`ru_nivcsw`, `ru_nvcsw`, `ru_minflt`, `ru_majflt`); optional `pthread_set_qos_class_self_np` cluster control.
     - **Linux:** `perf_event_open` (instructions, cycles, branch-misses, L1D/LLC misses), `getrusage`, `/proc/self/status` (`VmHWM`/`VmRSS`), Intel/AMD RAPL `/sys/class/powercap/intel-rapl`.
   - `std/bench/alloc_tracker.al` — Exact thread-local allocation counter (`allocs`, `frees`, `bytesAllocated`, `peakLiveBytes`, `smallAllocs <= 16KB`, `largeAllocs > 16KB`) wired into `al`'s allocator intrinsic + optional `jemalloc` `mallctl` bridge.
   - `std/bench/stats.al` — `proven` pure-`al` statistics engine (zero heap alloc in inner loop):
     - Exact sorted quantiles (`p0, p25, p50, p75, p90, p95, p99, p99.9, p100`), mean, stddev, CV%, MAD, IQR, Tukey outlier counts.
     - Deterministic `SplitMix64` bootstrap resampler (`B = 2000` default) → **95% & 99% CI & explicit `± MoE` (margin of error)** on every metric (time, allocs, instructions, cycles/IPC, memory, CPU%, energy).
     - Paired A/B ratio CI (`speedup [lo, hi]`) & regression verdict (`FASTER` / `SLOWER` / `NO_CHANGE` / `NOISY`).
   - `std/bench/hdr_histogram.al` — Compact fixed-precision log-linear HDR histogram (for `oha`-style tail-latency & load benchmarks without unbounded sample storage).
   - `std/bench/runner.al` — Warmup phase (auto-converging on CV stabilization), auto-batching (`zE == 0` guard), interleaved A/B mode, `bench "name" { ... }` / `BenchSuite` API.
   - `std/bench/http_load.al` — Optional `oha`-inspired HTTP/TCP load benchmark driver using `std/http` + `std/net` with `--qps`, `--latency-correction` (coordinated omission), phase timing, and live TUI/histogram output.
   - `std/bench/report.al` — Rich ANSI table with `± MoE` and sparkline histograms, Markdown tables, JSON/CSV export, and baseline diffing (`--save-baseline`, `--compare`, `--fail-on-regression`).
2. **Compiler & Language Integration (`bench` declaration + `al bench` CLI):**
   - First-class `bench "name" { ... }` / `bench "name" for n in [64, 1024, 65536] { ... }` syntax (reusing `test` / `suite` infrastructure!) with compiler-emitted `--bench-alloc-hooks` and `blackHole` intrinsic.
   - CLI subcommand **`al bench`** AND standalone exportable binary **`al-bench`** (compiled with `al` itself so **any** project—Swift, Rust, C, Go, HTTP servers—can use it):
     - `al-bench run <file.al>` — compile & run in-process `al` benchmarks (full alloc/instr/energy/IPC/memory/time + MoE).
     - `al-bench cmd --warmup 3 --rounds 21 --cluster pcore|ecore -- 'cmdA' 'cmdB'` — hyperfine-style subprocess benchmarking with `rusage` + `kpc`/instructions + energy + paired 95% CI + optional `DYLD_INSERT_LIBRARIES`/`LD_PRELOAD` alloc interposer.
     - `al-bench http -z 10s -c 50 -q 1000 --latency-correction https://...` — `oha`-grade load testing with coordinated-omission correction + client/server resource telemetry.
     - `al-bench compare baseline.json current.json --threshold instructions:2%,allocs:0,time:5%` — CI regression gate.
   - **C ABI (`libalbench.a` / `al_bench.h`):** Export `al_bench_begin`, `al_bench_end`, `al_bench_blackhole`, `al_bench_report_json` so Swift/C/Rust projects can embed the exact same scientific engine directly.

---

## Topic 2 — Strict `<= 500` Line Limit Across ALL Files (Zero Ignore Directives, Zero Contention with `main`)

### 2.1 Exact Audited Inventory (Every Single Violator & Ignore Directive)
1. **Policy Conflict Discovered:**
   - `.al-style.toml` sets `file_length = 350`, whereas `.swiftlint.yml` sets `file_length: warning: 500` (with `ignore_comment_only_lines: true` AND `Tests/` excluded!).
   - Meanwhile, `main` just completed splitting `std/` and `bootstrap/` down to `<= 500` lines (`0` `.al` files exceed 500 lines today!), leaving **112 `// style:disable:file lint file_length` directives** (`108` on files of `351–500` lines + **`4` stale** directives on files already `<= 350` lines: `bootstrap/sema/symbols.al` 73L, `std/formal/smt.al` 294L, `bootstrap/emit/llvm_expr_emit.al` 300L, `bootstrap/crypto/sha256.al` 302L).
   - **Resolution:** Align `.al-style.toml` `file_length = 500` (matching the user's stated 500-line limit!) and **remove all 112 `style:disable:file lint file_length` directives** across `.al` files — instantaneously achieving **0 `.al` files > 500 lines AND 0 `file_length` ignore directives**! (Optionally keep a separate advisory/warning or ratchet toward 400 later, while making 500 a **hard, non-ignorable CI cap**.)
2. **24 Swift `Sources/` Files Exceeding 500 Physical Lines (`505–543` L — only 5 to 43 lines over!):**
   - `AlEmitLLVM` (5 files): `ConstantTimeIRAuditor.swift` (543), `LLVMEmitter+Control.swift` (537), `LLVMEmitter+Expr.swift` (534), `LLVMEmitter+Concurrency.swift` (529), `LLVMEmitter+Simd.swift` (523), `LLVMEmitter+Loops.swift` (515) → actually **6 files**.
   - `AlCheck` (10 files): `Checker+TypeSafety.swift` (535), `Checker.swift` (532), `Checker+OperatorsAndSlicesExpr.swift` (522), `Checker+Types.swift` (520), `Checker+Body.swift` (516), `Checker+OptionalExpr.swift` (514), `Checker+OverloadsRewrite.swift` (514), `Checker+Effects.swift` (513), `Checker+CallsAndControl.swift` (511), `Checker+Borrows.swift` (506).
   - `AlParse` (3 files): `Decl.swift` (529), `Parser+Decl.swift` (526), `Parser+Expr.swift` (507).
   - `AlVerify` (3 files): `Verifier+Calls.swift` (532), `Verifier+SMT.swift` (521), `Verifier+Invariants.swift` (505).
   - `AlDoc` (1 file): `AlDocGraph+Symbols.swift` (516).
   - `AlMutate` (1 file): `AlMutationEngine+Eval.swift` (508).
   - *(Plus 4 `swiftlint:disable:next` directives on complexity/params in `AlSourceOrder.swift`, `AlLintDirectives.swift`, `Verifier+Calls.swift`, `Verifier+FnCache.swift`.)*
   - **Important:** Turn `ignore_comment_only_lines: false` in `.swiftlint.yml` (or enforce via `scripts/gate.sh`) and remove `Tests` from `excluded` so **physical lines `<= 500` are truly enforced everywhere**.
3. **11 Swift `Tests/AlCompilerTests/` Files Exceeding 500 Physical Lines (`512–760` L):**
   - `SendableTests.swift` (760), `AlTargetBenchTests.swift` (751), `LinearOwnershipSoundnessTests.swift` (692), `StructFieldSoundnessTests.swift` (663), `LLVMCodegenOptimizationTests.swift` (624), `InstitutionalAssuranceTests.swift` (592), `ConcurrencyIsolationSoundnessTests.swift` (566), `LLVMArchAndCryptoOptTests.swift` (557), `MacrosAndDynamicAPIsWave4Tests.swift` (542), `StaticConstantTests.swift` (518), `PerfRuntimeAndCollectionsTests.swift` (512).
4. **1 Monolithic Generated C Seed (`Sources/CAlBootstrap/al_bootstrap_lexer.c`, `8,471` L):**
   - Auto-generated by `al selfhost regen-seed` (`Sources/al/Main+SelfHost.swift`).
   - **Fix at the generator:** Update `Main+SelfHost.swift` / `AlEmitC` seed emitter to emit **per-module C translation units** (`al_seed_lexer.c`, `al_seed_style.c`, `al_seed_smt.c`, `al_seed_common.h`, etc., each `<= 500` lines — or shard large C output by function group), so even `Sources/CAlBootstrap/` obeys `<= 500` lines AND gets faster parallel Clang compilation!

### 2.2 Zero-Contention Execution Protocol (Never Hindering `main`)
Because `main` is actively editing `bootstrap/emit/` and running `swift build`/`swift test` against the shared `.build` cache:
- **Rule 1 — Disjoint File Locks & Branching:** Perform refactoring in a **separate `git worktree`** (e.g., `/Users/gc/Developer/al-refactor-wt`) with its own `SWIFT_BUILD_PATH` (or wait until `main` signals a quiet window between phases `t316`–`t320`). **Never** edit files in `/Users/gc/Developer/al` concurrently while `main` has dirty working-tree files (`bootstrap/emit/*`).
- **Rule 2 — Quiet-Window Micro-PRs (2–4 files per commit, < 10 s incremental build):**
  - **Window A (Zero overlap with `main`'s `bootstrap/` work):** Split the 11 `Tests/AlCompilerTests/` files first (zero impact on compiler library targets).
  - **Window B (After `main` commits current `bootstrap/emit/` split):** Set `.al-style.toml` `file_length = 500` and strip all 112 `style:disable:file lint file_length` lines in one atomic mechanical commit.
  - **Window C (Between `main`'s phase commits):** Split the 24 `Sources/` Swift files in 4 module-scoped batches (`AlParse`+`AlDoc`+`AlMutate` → `AlVerify` → `AlCheck` → `AlEmitLLVM`), running `swift test --filter <Module>` per batch.
  - **Window D (Final ratchet):** Split `al_bootstrap_lexer.c` generator (`Main+SelfHost.swift`) + enable hard `<= 500` physical-line gate in `scripts/gate.sh` (disallowing `file_length` overrides).

---

## Topic 3 — Test Coverage & Migration from Coalesced `bool` to First-Class `expect` / `require` / `expectTrap`

### 3.1 Audited Reality
`al` ALREADY ships an impressive native test assertion framework (`Sources/AlCheck/Checker+Tests.swift`, `Sources/AlEmitLLVM/LLVMEmitter+TestRuntime.swift`, `std/testing/expect.al`, `bootstrap/tests/sh22_test_assertions.al`) supporting:
- `expect(cond[, "msg"])` — accumulates **multiple** failures per test and **decomposes binary comparisons** to print exact `[left=7, right=42]` (evaluating operands strictly once!), safe across `TaskGroup` & `async let` workers and `--sanitize=thread`!
- `require(cond[, "msg"])` — aborts immediately while running outer `defer`s and checking linear/heap ownership!
- `expectTrap(["msg"]) { ... }` — fork-isolated trap verification (distinguishing clean traps from `SIGSEGV`/`SIGBUS`)!
- Per-test heap leak checking (`checkLeaks: true`) and parameterized tests (`test "name" for x in [...]`)!
- `suite "..." { ... }` grouping + `std/testing` (`Expect`, `Confirmation`, `TestClock`, `EventProbe`, `AsyncLatch`, `TaskSpy`, `SplitMix64`, `SimulationWorld`).

**Yet the codebase barely uses any of it!**
- **`std/` (`300` `.al` files):**
  - **268 / 278 `test` blocks (`96.4%`)** still return a trailing `bool`, and **258 (`92.8%`)** coalesce assertions with `&&` (e.g. `epochMatches && sampleMatches && secondTimestamp >= firstTimestamp` in `std/time/clock.al:128`). Only **10 / 278 (`3.6%`)** use `expect(...)`!
  - **98 / 300 files (`32.7%`)** have **ZERO** in-file tests! Worst coverage gaps:
    - `std/intrinsics`: `0/3` (0%) *(intrinsic specs — should have behavioral conformance tests)*
    - `std/io`: `1/3` (33%)
    - `std/observation`: `1/3` (33%)
    - `std/graphics`: `15/41` (**36.6%** — `svg_math.al` 421L, `font_raster.al` 404L, `font_discovery.al` 365L, `svg_path.al` 334L, `metal_renderer.al` 316L, `cpu_backdrop.al` 313L untested)
    - `std/platform`: `2/5` (40% — `objc_object.al` 387L, `objc_runtime.al` 316L)
    - `std/text`: `8/16` (50% — `markup/lexer.al` 420L, `markup/tape.al` 360L, `markup/escape.al` 340L)
    - `std/formal`: `20/37` (54% — recently split helpers `smt_dag.al`, `cdcl_analyze.al`, `weak_memory_axioms.al`, `smt_blast_gates.al`, `smt_lexer.al`, `ic3_frames.al` need direct unit tests!)
    - `std/ui`: `30/42` (71% — `arena.al` 397L, `engine.al` 374L, `window.al` 349L)
- **`bootstrap/` (`150` `.al` files):**
  - **121 / 150 files (`80.7%`)** have **ZERO** in-file tests!
  - Of `69` `test` blocks, **51 (`73.9%`)** return `bool` (`37` coalesced `&&`), only **18 (`26.1%`)** use `expect`.
- **Swift Compiler Targets (`Sources/`):**
  - `al` CLI (`16` files, `3,167` LOC), `al-audit` (`149` LOC), `al-harness` (`193` LOC): **0 direct Swift test imports** (CLI flags/exit codes/SARIF/error paths under-tested).
  - Thin coverage on `AlEmitWasm` (`1` test file), `AlAuditKernel` (`1`), `AlHarness` (`2`), `AlBindgenSwift` (`4`), `AlDiagnostics` (`6`), `AlDoc` (`6`), `AlIR` (`6`), `AlLex` (`6`).

### 3.2 Assertion Ergonomics Upgrades + Staged Coverage Plan
1. **Upgrade Built-in Test Niceties (Small Compiler + `std/testing` Slice):**
   - Add **`expectThrows(ErrorType.case) { ... }`** / **`expectNoThrow { ... }`** (currently tests write 7-line `do { try ...; false } catch ... { true }` boilerplate — see `SugarSoundnessTests.swift:71`!).
   - Add **`expectNear(a, b, tolerance: eps)`** and **`expectBytesEqual(actual, expected)`** as direct `expect` helpers with rich diff diagnostics (replacing manual `for index in 0..29` byte loops in `std/time/clock.al`!).
   - Add an **`al-style` lint rule (`legacy_bool_test`)** warning when a `test` block uses a coalesced `&&` trailing `bool` instead of `expect(...)` (ratcheted per directory once migrated).
   - Ensure Stage-1 `bootstrap/` test runner supports `expectTrap` and `checkLeaks` at 100% parity with Stage-0.
2. **Staged Migration & Coverage Expansion:**
   - **Wave T1 (Mechanical `bool` → `expect` Migration across `std/`):** Convert all `268` legacy `test` blocks in `std/` (package by package: `core`, `math`, `time`, `collections`, `crypto`, `encoding`, `http`, `net`, `concurrency`, `formal`, `text`, `graphics`, `ui`, `testing`) into readable `suite` + `expect`/`require` blocks with `checkLeaks: true`.
   - **Wave T2 (High-Risk Zero-Test `std/` Modules):** Add focused unit + `expectTrap` + property tests (`SplitMix64`) for the top untested areas: `std/formal/*` (solver submodules), `std/text/markup/*`, `std/graphics/{vector,font,render}/*`, `std/ui/core/{arena,engine}`, `std/io/*`, `std/encoding/json/json.al`, `std/crypto/curve25519_field.al`.
   - **Wave T3 (`bootstrap/` + `Sources/al` CLI):** Migrate the `51` `bootstrap/` `bool` tests to `expect`, add unit tests for pure-`al` parser/sema/verifier/emitter modules, and add `AlCLIIntegrationTests` + expanded `AlEmitWasm`/`AlHarness`/`AlDiagnostics` Swift tests.

---

## Topic 4 — Syntactic Sugar Adoption (`.(...)`, `.<member>`, Computed Properties) & Compiler Gaps Found

### 4.1 Audited Reality Across All 471 `.al` Files (`std/`, `bootstrap/`, `examples/`)
- **Computed properties (`var prop: T { get ... }`):**
  - **Only 3 occurrences in the entire repository** — ALL 3 in `bootstrap/tests/sh25_family1_syntax.al`!
  - **0 uses in `std/`**, **0 in `bootstrap/` compiler**, **0 in `examples/`** — despite **`233` non-mutating zero-arg instance methods** (`88` classic property getters like `UIEvent.isPreciseScroll()`, `TextBuffer.length()`, `ConcentricField.count()`, `NativeWindow.isOpen()`, `View.isFocused()`, `Confirmation.isSatisfied()`, `Confirmation.remaining()`) and **`590` zero-arg `static fun`s** (many pure constants/presets like `UITheme.dark()`, `ScrollConfig.standard()`, `TransitionID.none()`, `SymbolReplaceStyle.downUp()`).
- **Shortened initializer `.(...)`:**
  - **Only 5 uses in the entire repository**, vs **`279` `let x: T = T(...)`** and **`213` `return T(...)`** (`492` redundant type-name repetitions, e.g., `let outer: Rect = Rect(...)` in `std/ui/core/concentric.al`).
- **Implicit member `.<method>(...)` & `.<property>`:**
  - `585` `.member` and `309` `.method(...)` uses exist, but **`1,143` explicit `Type.case` in comparisons/`case`**, **`173` `let x: T = T.method(...)`** (e.g., `let params: SpringParameters = SpringParameters.response(...)`), and **`1,122` `return T.member`** remain verbose.
- **Other underused sugar:** `??` (1 use), `?.` (0), `guard let` (0), `if let` (0).

### 4.2 Three Real Compiler Gaps Discovered During Audit (MUST Fix Before Broad Migration!)
Auditing `Sources/AlCheck/Checker+OverloadsRewrite.swift:290–425` and `Checker+LiteralsAndRanges.swift:39–75` uncovered **3 exact gaps** explaining *why* developers couldn't always use `.prop`/`.method()` cleanly:
1. **Gap S1 — Static computed properties (`static var`) are NOT resolved by `.prop`!**
   - `resolveContextualMember` (`Checker+OverloadsRewrite.swift:415`) checks `enumCases` and `constantPrefix + name` (`static let`), **missing `"__get_\(name)"` (`static var`)**! Same in `Checker+LiteralsAndRanges.swift:42`.
   - *Fix (~10 LOC):* Check `ctx.table.staticMethods[expName]?.contains("__get_\(name)") == true` (and `ctx.hasMethod(typeName, "__get_\(name)")`) so `let t: UITheme = .dark` works for both `static let` and `static var`!
2. **Gap S2 — Binary comparisons (`x == .foo`, `x != .foo`, `x <= .foo`) & ternary (`cond ? .a : .b`) do not propagate `expectedType` in `rewriteOverloadExpr`!**
   - Line 321 passes `expectedType: nil` to both sides of `.binary`! So `if kind == .spacer` works only for plain enums via a narrower pass, while `if event == .none` or `cond ? .dark : .light` or `let a: T = cond ? .(x: 1) : .(x: 2)` fails or drops context!
   - *Fix (~35 LOC):* Infer peer type on equality/ordering binary ops (`lhs` type → `rhs` `expectedType` and vice versa) and thread `expectedType` through ternary / `ifExpr` / `return` / call-argument positions cleanly.
3. **Gap S3 — Stage-1 Self-Host Parity (`bootstrap/`):**
   - `bootstrap/ast/parse_expr.al:185` already parses `.(` and `.ident`, and `bootstrap/ast/parse_computed.al` + `bootstrap/emit/llvm_computed.al` already implement computed properties (`sh25_family1_syntax.al` proves Stage-1 self-host works!).
   - *Verify & complete:* Ensure Stage-1 `bootstrap/sema` + `bootstrap/emit` resolves `.method(...)` and `static var` contextual members identically to Stage-0 before migrating `bootstrap/` files themselves (note: `std/` files compiled by Stage-0 can adopt immediately after Gaps S1–S2).
   - *(Note on instance `.property` / `.method(...)`: clarify in `STYLE_GUIDE.md` & language spec whether leading-dot on instance means Swift-style contextual static/enum/init `.foo` + keypath/closure shorthand `$0.foo` / `\.foo`, or implicit `self` inside methods — keep semantics unambiguous and free of shadowing bugs!)*

### 4.3 Staged Sugar Adoption Roadmap
- **Wave S1 (Compiler Polish — 1 small PR):** Fix Gaps S1 + S2 in `AlCheck` + verify Stage-1 parity in `bootstrap/tests/sh26_contextual_sugar.al`.
- **Wave S2 (`std/` Computed Properties & `static let`/`static var` Constants):**
  - Convert pure zero-arg constant `static fun`s (like `ScrollMetrics.basDecelerationRate()`, `SymbolReplaceStyle.downUp()`) to `pub static let` (already recommended by `docs/STYLE_GUIDE.md`!) or `pub static var` where computed.
  - Convert pure zero-arg query methods (`isValid()`, `isEmpty()`, `isOpen()`, `isFocused()`, `isSatisfied()`, `remaining()`, `length()` → `.count`) into computed properties `pub var ...: T { ... }` across `std/ui`, `std/testing`, `std/graphics`, `std/core`, `std/time` (updating call sites + docs in lockstep).
- **Wave S3 (`std/` & `examples/` Contextual `.()`, `.<method>(...)`, `.<case>`):**
  - Refactor verbose `let x: Rect = Rect(...)` → `let x: Rect = .(...)`, `let p: SpringParameters = SpringParameters.response(...)` → `let p: SpringParameters = .response(...)`, `kind == UINodeKind.spacer` → `kind == .spacer`, starting with showcase modules (`examples/ui_*.al`, `std/ui/`, `std/graphics/`, `std/testing/`).
- **Wave S4 (Optional Style Guidance):** Document canonical sugar patterns in `docs/STYLE_GUIDE.md` and add an opt-in `al-style` hint (`redundant_type_prefix`) for `let x: T = T(...)` / `let x: T = T.case`.

---

## Master Sequencing Plan (Zero Contention with `main`)

| Phase | Track | Touches `main`'s Active `bootstrap/`? | Deliverable |
|---|---|---|---|
| **Phase 1 (Immediate, Parallel-Safe)** | **Topic 1 (Bench MVP) + Topic 2A (Tests Split)** | **No** (`std/bench/`, `Tests/AlCompilerTests/`) | Pure-`al` `std/bench` core (`clock`, `counters`, `stats` with paired bootstrap 95% CI & MoE, `alloc_tracker`, `report`) + split 11 `Tests/` files `<= 500` L |
| **Phase 2 (Quiet Window After `main`'s `bootstrap/emit` Commit)** | **Topic 2B (500L Policy & Zero Ignores) + Topic 4A (Compiler Sugar Gaps S1–S2)** | Minimal (`AlCheck`, `.al-style.toml`, `.swiftlint.yml`) | Align `.al-style.toml` to `500`, strip all `112` `file_length` directives, split 24 Swift `Sources/` files `<= 500` L, fix Gaps S1–S2 in `AlCheck` |
| **Phase 3** | **Topic 1B (`al bench` / `al-bench` CLI + `oha` Load + `libalbench` C ABI) + Topic 3A (`expect` Framework Polish)** | Low (`Sources/al`, `AlEmitLLVM`) | `al-bench` standalone binary (`run`, `cmd`, `http`, `compare`), `@__al_bench_alloc_stats` IR hooks, `expectThrows`/`expectNear`/`expectBytesEqual` |
| **Phase 4** | **Topic 3B (`std/` Test Migration & Coverage) + Topic 4B (`std/` & `examples/` Sugar + Computed Properties)** | **No** (`std/`, `examples/`) | Migrate 268 `std/` tests to `expect`/`require`, cover top untested `std/` packages, modernize `std/` & `examples/` to computed properties + `.()` + `.member` |
| **Phase 5 (Final Ratchet)** | **Topic 2C (C Seed Split) + Topic 3C (`bootstrap/` & CLI Tests)** | Coordinates with `main` | Split generated `CAlBootstrap` seed into `<= 500` L `.c` shards, add `AlCLIIntegrationTests` + `bootstrap/` tests, enforce hard 500L CI gate |
