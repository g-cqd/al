# bSOTA Field 4: Static Proof, Resource-Budget (`@budget`) & Microarchitecture Profiling

**Domain:** Automatic Amortized Resource Analysis (AARA) · Proof-Coverage Telemetry · Static Cost & WCET Profiling  
**Hardware Baseline:** Apple M2 Pro (`arm64`, macOS 27.2), `build/al`, `Benchmarks/cross_lang/bench.al`, `fixtures/verify/pco/19_bsearch_diff_graph.al`.  
**Parent Index:** [`docs/architecture/bsota-blood-parity-phase30-5pass.md`](bsota-blood-parity-phase30-5pass.md).

---

## 1. Problem Formulation

Runtime profilers (`Instruments`, `perf`, `flamegraph`) suffer from 3 structural weaknesses for verified systems code:
1. **Input-dependent blindness:** A rare branch or worst-case allocation path may never execute during a benchmark run.
2. **No proof-to-codegen visibility:** A developer writing a `proven mod` hot loop has no fast way to see *which* array index was proved safe, *which* solver proved it (interval vs. difference graph vs. octagon), and *why* a single surviving `brk #0x1` or `udiv` blocked vectorization or cost `14%` throughput.
3. **No enforceable compile-time resource budgets:** Performance regressions (an accidental heap allocation or O(N²) loop inside a real-time audio/ML/kernel path) sneak in silently until production latency spikes.

---

## 2. SOTA Literature & Systems Landscape

| System / Paper | Technique | What It Proves / Reports | Limitations |
| --- | --- | --- | --- |
| **RAML (Hoffmann, Aehlig, Hofmann — POPL 2012 / 2017)** | Automatic Amortized Resource Analysis (AARA) via LP potential functions | Exact polynomial worst-case heap/step bounds | Functional ML subset; no hardware uArch / bounds-trap telemetry |
| **AbsInt aiT / SWEET** | Abstract interpretation + ILP over CFG + microarchitectural cache/pipeline model | Certified hard real-time WCET cycles | Proprietary, binary-only, no proof-obligation feedback |
| **Dafny / Verus `--profile-solver`** | Per-assertion SMT solver time & fuel breakdown | Identifies slow Z3 lemmas | Solver timing only; zero codegen/allocation/trap profiling |
| **LLVM MCA (`llvm-mca`)** | Static out-of-order CPU pipeline simulation on assembly | IPC, port pressure, latency bottlenecks | Assembly-only; unaware of `spec` proofs or `@budget` |
| **Blood v0.0.19** | `profile --prove` (bounds-check proof rate) & `profile --static` (static cost) + `@budget(max_heap_allocs: N)` | Proof rate + static allocation/call cost | No machine-code trap/div verification or actionable missing-edge repair |
| **`al` bSOTA (Phase 30–32)** | **End-to-End Proof + Cost + Machine-Code Telemetry (`al profile --prove --static --asm --json`) + `@budget` + Actionable Missing-Constraint Diagnostics** | **AST proofs + AARA alloc/step upper bounds + actual emitted `brk #0x1`/`udiv`/NEON census + exact missing `requires` hint** | — |

---

## 3. Empirical Live Telemetry Probe (Apple M2 Pro)

Inspecting compiled object code (`build/al build-obj -O2` + `otool -tv`) on real `al` files immediately reveals why pairing proof profiling with post-compile ASM telemetry catches silent performance leaks:

| Module | Exported Fns | Emitted `brk #0x1` Traps | Emitted `udiv`/`sdiv` | Diagnostic Insight |
| --- | ---: | ---: | ---: | --- |
| `Benchmarks/cross_lang/bench.al` (pre-Phase 30) | `16` | **`6`** | `1` | Immediately pinpoints the exact 2 traps in `_queryTimestamps` and 1 trap in `_scanLogs` without manual disassembly! |
| `fixtures/verify/pco/19_bsearch_diff_graph.al` (pre-Phase 30) | `2` | **`2`** | `0` | Drops to **`0` loop/clamp traps** under `thread-19`'s Phase 30 `DiffGraph` pass (`al profile --prove`: `100% loop-proved`)! |

---

## 4. bSOTA Architecture for `al profile` & `@budget`

### 4.1 Four-Column Proof-to-Silicon Attribution (`al profile --prove --static --asm --json`)
For every function `f`, compute and emit a deterministic structured record:
1. **Proof Provenance Breakdown:**
   - `checks_total`, `proved_interval`, `proved_diff_graph`, `proved_octagon`, `proved_highwater`, `remaining_dynamic`.
   - **Actionable Missing-Edge Synthesis (bSOTA):** When `DiffGraph.proveUpperBound(from: n, to: idx, bound: -1)` fails, compute the shortest path from `n` to the nearest ancestor of `idx` and report the *exact single missing inequality* (e.g., `line 42 arr[idx]: have idx <= lo, missing lo < arr.count`). This turns a cryptic "unproved" percentage into a 1-line fix for both humans and coding agents!
2. **Composable Static Resource Algebra (`@budget`):**
   - `@budget(max_heap_allocs: H, max_stack_bytes: S, max_steps: T, max_traps: B)`:
     - **Allocation algebra:** `alloc(f) = local_allocs(f) + sum_{c ∈ calls(f)} count(c) * alloc(c)` where `effects no_alloc` certifies `alloc(f) == 0` and `for ... limit K` bounds `count(c) <= K`.
     - **Stack frame algebra:** Static sum of `Span(stack: N)` + local slots across the call graph (`effects no_recursion` guarantees a finite DAG ⇒ exact static worst-case stack bytes!).
     - **Traps budget (`max_traps: 0`):** Fails compilation if *any* dynamic bounds/overflow trap survives into LLVM IR or machine code in a hot kernel!
3. **Post-Compile Silicon Verification (`--asm`):**
   - Cross-checks static proof claims against actual emitted ARM64/x86-64 machine instructions (`brk #0x1` / `ud2` count, `udiv`/`sdiv` count, SIMD instruction ratio `sdot`/`fmla`/`pmull`, code size bytes).
   - Catches optimizer regressions where LLVM failed to fold a proven guard or unexpectedly spilled a vector register.
4. **Verification Flamegraph (`--prove-timing --json`):**
   - Reports per-function verification time (`ns`) split by tier (`Interval` vs. `DiffGraph` vs. `SmtSolver` vs. `RupChecker`), keeping `al verify` sub-millisecond across large workspaces.

---

## 5. Soundness & Regression Gates
- **`@budget(max_heap_allocs: 0)` Soundness:** Must reject any transitive allocation (including inside `defer`, `catch`, or helper calls), leveraging the exact same call-graph traversal hardened in Wave-2 soundness gap `#56` (`no_alloc` heap in `defer`).
- **Locked Gates:** `B4` (`al profile --prove` & `--static`) and `B6` (`@budget`) in `scripts/test_blood_parity_phase30.sh`.
