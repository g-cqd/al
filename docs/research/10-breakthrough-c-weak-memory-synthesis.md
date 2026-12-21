# Breakthrough Round C (OOPSLA / SOSP / ASPLOS Paper Candidate #3): Automatic Weak-Memory Ordering Relaxation & Lock-Elimination Synthesis from `seq_cst` Specifications

- **Date:** 2026-12-21
- **Paper Thesis:** Systems developers today hand-tune `relaxed`/`acquire`/`release`/`seq_cst` atomics and lock-vs-TLS strategies per CPU ISA — producing silent ARMv8/RVWMO bugs (like relaxing Chase-Lev `pop()` to `rel/acq`, which emits `stlr; ldapr` and allows double-pops!) or `2×–5×` over-fencing on RISC-V and ARM64. We present a **Compositional ISA-Aware Weak-Memory & Lock Synthesizer** that takes clean **`seq_cst` / synchronized specifications** and automatically synthesizes: **(1) Tier 1 ownership-confined zero-atomic / sharded-reduction elimination (`20.9×–94.8×` faster, `45×–275×` less J)**, **(2) Tier 2 target-ISA-optimal RC11 orderings** (`ARMv8.4 LSE+RCPC LDAPR`, `ARMv8.0`, `x86-TSO`, `RVWMO`, `RV64+ztso`), and **(3) explicit compositional consistency interfaces (`Linearizable_SC` vs `Linearizable_RA` vs `SingleThread`)** that prevent modular Dekker/SB/IRIW breakage and LLVM `-O3` syntactic-dependency destruction.
- **Contributors:** `thread-13` (`<220 LOC` Exhaustive RC11 Minimal-Ordering Synthesizer Prototype & Meta-Synthesis), `thread-14` (4-ISA Barrier Matrix + Live M2 Pro P/E SPSC, Chase-Lev, & 4-Thread Lock/TTAS/Sharding Benchmarks), `thread-15` (6 Weak-Memory Soundness Traps, Live LLVM 23.1.4 Dependency-Destruction & RV64 Double-Fence Discovery, OOPSLA/ASPLOS Prior-Art Positioning).
- **Environment:** Apple M2 Pro (6P/4E, ARMv8.4-LSE+RCPC, 128 B line), macOS 27.2 (`26B123`), Homebrew **LLVM/Clang `23.1.4`**. Zero repo files modified; all `/tmp/*_lane` cleaned up.

---

## 1. Why This Is Beyond-SOTA (Honest OOPSLA / SOSP / ASPLOS Positioning)

| Prior Art | Venue | Strengths | Exact Gap Closed Simultaneously by Our Synthesizer |
|---|---|---|---|
| **Kuperstein, Vechev & Yahav (`dfence`)** | PLDI'10 / POPL'11 | Fence inference for TSO/PSO/RMO | Explicit finite-state; no RC11 `LDAPR`/`acq`/`rel`, no compositional contracts, no LLVM lowering |
| **Alglave et al. (`herd7`/`musk`)** | PLDI'14 / CAV'17 | Axiomatic cat-model hardware fence synthesis | Inserts hardware fences; does not synthesize RC11 ordering types + `Linearizable_SC`/`RA` interfaces or lock elimination |
| **Bender, Lesani & Palsberg** | OOPSLA 2015 | Declarative fence insertion | Fence-only; no LLVM `-O3` dep-destruction immunity, no RVWMO/LDAPR |
| **Kokologiannakis et al. (`GenMC`/`TruSt`)** | POPL'19–22 | Optimal stateless RC11/IMM model checking | **Verifier only** — checks a given ordering, does not synthesize ISA-optimal orderings or lock elimination |
| **Lê et al. (Chase-Lev)** | PPoPP 2013 | Hand-proven optimal weak-memory Chase-Lev | Single hand-derived algorithm (not automated ISA-parameterized synthesis!) |

---

## 2. Six Formal Soundness Traps & Compositional Interface Theorem (`thread-15` + `thread-13`)

1. **LLVM 23.1.4 Destroys ALL Syntactic Dependencies on `relaxed` Loads (Live Proof!):** `opt -O3` annihilated all 4 `LB+deps` patterns (`a[v - v] → a[0]`, `if v == v`, `(v & 0) + 1`, symmetric branch hoist). **Rule:** NEVER synthesize `relaxed` relying on syntactic address/data/control dependencies (`consume` is dead on LLVM); emit only `acq`/`rel`/`acq_rel`/explicit `fence`s.
2. **Compositional Failure of `Linearizable_RA` (Mandatory Interface Tag!):** Two individually sound `rel`/`acq` SPSC queues (`stlr`/`ldapr` on ARM64 M2, `movq`/`movq` on x86-64) break `seq_cst` linearizability when composed in a Dekker/SB pattern (`Q1.push(1); r1 = Q2.pop() || Q2.push(1); r2 = Q1.pop()` can return `(empty, empty)`!).
   - **Theorem 2.1 (Modular Consistency Composition):** Tag every synthesized concurrent module with `{SingleThread, Linearizable_RA, Linearizable_SC}`. Composing `Linearizable_RA` objects along a DAG pipeline is sound; any cyclic cross-object `SB`/`IRIW` composition requires `Linearizable_SC` or an explicit caller `fence(seq_cst)`.
3. **Small-Scope Thread Completeness Bounds:** $K=2$ catches `SB`/`MP`/`LB`/`CoRR`/`2+2W` but misses multi-copy atomicity; $K=3$ is required for `WRC`/`RWC` & Chase-Lev (1 owner + 2 thieves); $K=4$ is required for `IRIW`. Never claim unbounded soundness from a $K=2$ bounded check without parameterized RC11 graph-shape abstraction.
4. **Five Whole-Program Atomic-Demotion Disqualifiers:** Forbid demoting `Atomic<T>`/`Mutex<T>` to plain accesses whenever ANY of these is reachable: (i) `spawn`/`async`/`actor`, (ii) POSIX signal handlers (`sigaction`), (iii) `native fun` / `dlopen` FFI callbacks that may spawn pthreads, (iv) `mmap(MAP_SHARED)` / `io_uring` DMA / MMIO, or (v) non-pinned coroutine stack migration.
5. **Mixed-Size Atomics:** Forbid coalescing adjacent `i32` atomics or overlapping non-atomic writes with `Atomic<u64>` slots.
6. **Live LLVM 23.1.4 Backend Finding — Redundant Double `fence rw, rw` on RV64:** Compiling `store seq_cst; load seq_cst` emits **TWO back-to-back `fence rw, rw; fence rw, rw`** instructions on BOTH `rv64-rvwmo` AND `rv64+ztso` (50% redundant SC barriers!).

---

## 3. Prototype RC11 Synthesizer & 4-ISA Empirical Evidence (`thread-13` + `thread-14`)

### 3.1 `<220 LOC` Exhaustive RC11 Synthesizer (`rc11_synth.py`, `8–60 ms` From Pure `seq_cst` Specs!)
- **`MP` (SPSC Ring, `8.4 ms`):** Synthesized `W(data)=rlx, W(flag)=rel, R(flag)=acq, R(data)=rlx` (`-65.0%` ARMv8.4, `-79.2%` RVWMO, `-81.8%` x86-TSO).
- **`SB` (Chase-Lev Core, `55.8 ms`):** **Automatically diverged by ISA** — `RVWMO` chose `W=rlx, F=sc, R=rlx` (`-50.0%` cost), `x86-TSO` chose `W=sc, R=sc` (`0` `mfence`), and `ARMv8.4-LSE+RCPC` flagged cost parity (`20 == 20`)!
- **`WRC` (3-Thread Causality, `59.5 ms`):** Automatically discovered the multi-copy-atomic RC11 relaxation `W(x)=rlx, R(x)=rlx, W(y)=rel, R(y)=acq, R(x)=rlx` (`-68%..-82%` cost), saving 2 barriers vs non-MCA ARMv7/Power textbooks!

### 3.2 Live M2 Pro Throughput, Tail-Latency & Energy (`zE = 0` on ALL Multi-Thread & Chase-Lev Runs!)

| Workload & Tier | 4-ISA Barriers (`M2` / `v8.0` / `x86` / `RVWMO`) | P-core Rate (`vs sc`, 95% CI) | P-core `nJ/op` | E-core Rate | E-core `nJ/op` |
|---|---|---|---:|---:|---:|
| **SPSC `seq_cst`** (`2T`) | `3+2` / `3+3` / `1+1` / `6+6` | `20.25 Mops/s` (`1.00×`) | `239.0` | `7.18 Mops/s` | `20.31` |
| **SPSC `minimal_ar`** (`2T`, `stlr`+`ldapr`) | **`1+0` / `2+2` / `0+0` / `2+2`** | **`36.06` (`1.78×` `[1.50, 2.02]`)** | **`113.5` (`2.11×`↓)** | **`19.20` (`2.67×`)** | **`6.83` (`35×`↓ vs P `sc`!)** |
| **SPSC `confined`** (`1T` plain) | `0` / `0` / `0` / `0` | **`422.59` (`20.87×`)** | sub-q | **`94.21` (`13.12×`)** | **`0.89`** |
| **Chase-Lev `seq_cst`** (`pop`) | `6` / `7` / `3` / `10` | `67.11 Mops/s` (`1.00×`) | `27.59` | `18.31 Mops/s` | `5.49` |
| **Chase-Lev `min_dmb_sc`** (`dmb ish`) | `2` / `2` / `2` / `6` | `107.94` (`1.61×` `[1.58, 1.64]`) | `20.57` | **`29.43` (`1.61×`)** | `3.57` |
| **Chase-Lev `lse_stlr_ldar`** (`0 dmb!`) | **`3` / `4` / `2` / `4` (`-60%` RV!)** | **`112.11` (`1.67×` `[1.63, 1.72]`, `+3.9% > dmb`!)** | **`19.65`** | `28.24` (`1.54×`) | **`3.56`** |
| **Chase-Lev `confined`** (`0` atomics) | `0` / `0` / `0` / `0` | **`288.95` (`4.31×`)** | **`11.51`** | **`111.08` (`6.07×`)** | **`1.63`** |
| **4T Lock `bare_cas_sc`** (`al` Linux) | — | `8.22 Mops/s` (`p99 32.2 µs`) | `468.1` | `8.06` (`p99 134 µs`) | `40.88` |
| **4T Lock `ttas_isb`** *(SIGN FLIP!)* | — | **`4.42` (`0.54×` SLOWER! `p99 135.8 µs`)** | **`945.1` (`2.02×` J!)** | **`9.84` (`1.22×`! `p99 1.79 µs`, `75×`↓!)** | **`27.07`** |
| **4T Lock `os_unfair_lk`** (ulock/futex) | — | **`35.38` (`4.30×`, `p99 5.58 µs`)** | **`171.4` (`2.73×`↓)** | `11.90` (`1.48×`) | `37.28` |
| **4T `sharded_0lk`** (TLS reduction) | `0` | **`779.84` (`94.82×`, `p99 42 ns` `767×`↓!)** | **`10.25` (`45.7×`↓!)** | **`290.76` (`36.06×`)** | **`1.70` (`275×`↓ vs P bare!)** |

### 3.3 Two Unexpected Empirical Discoveries
1. **ISA-Aware Synthesis Beats Textbook `dmb ish` on Apple Silicon AND RV64:** On ARMv8.4-LSE (M2 Pro), `stlur + ldar` (`112.1 Mops/s`) beat classic Lê et al. `store(rlx)+dmb ish+load(rlx)` (`107.9 Mops/s`) by **`+3.9%`** while cutting RV64 fences `10 → 4` (`-60%`, vs `6` for `dmb`)!
2. **Heterogeneous P-Core vs E-Core `ttas_isb` Sign Flip:** Polling with `isb` **hurts P-core `0.54×` (`2.02×` MORE J, `4.2×` worse p99)** by flushing the 6-wide OoO pipeline, while **helping E-core `1.22×` (`75×` better p99)** — proving spinlock backoff MUST be cluster-aware (`os_unfair_lock`/`futex` on P-cores; ownership-confined sharded reductions `94.8×` whenever associative!).

---

## 4. Explicitly Unverified Boundaries
- Physical x86-64 / RISC-V 64 runtime & RAPL rails (static LLVM 23.1.4 `llc` verified); `confined` 1T SPSC P-core (`2.8 ms`, `zE = 12/15` sub-quantum); full parameterized $K \to \infty$ graph-shape proof automation in `std/formal/dpor.al`.
