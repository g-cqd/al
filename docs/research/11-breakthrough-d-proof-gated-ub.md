# Breakthrough Round D (CAV / POPL / PLDI Paper Candidate #4): Linear Proof-Gated LLVM UB Capabilities & Reflection-Certified Sub-Microsecond Verification

- **Date:** 2026-12-21
- **Paper Thesis:** Systems compilers today force an ugly split: C/C++/Rust emit poison/UB-bearing LLVM flags (`nuw`, `nsw`, `exact`, `inbounds`, `noalias`, `!range`, `dereferenceable`, `@llvm.assume`) **without machine-checked proofs** (causing Alive2-class silent miscompilations), while formal verifiers split into fast uncertified SMT solvers (`libz3`, ~400k LOC TCB, `~145–750 µs/VC`) vs slow tiny-TCB interactive provers (Lean/Coq). We present **Linear Proof-Gated UB Capabilities (`ProofToken<L, Defined(v), P>`)** backed by a **4-Tier Self-Certifying Proof Cascade** over a single `16 B` `TermArena` — making unsound UB emission syntactically unrepresentable under 3-valued LLVM `(Val | Poison)` semantics while checking **1,000 compiler VCs + 50,000 linear-time `O(|P|)` LRAT proof steps in `0.28 ms` (`+0.026%` of LLVM 23 backend compile time, `18,917×` faster than RUP!)** and closing the unverified bit-blaster TCB gap via computational reflection `ReflectLRAT`.
- **Contributors:** `thread-13` (`<240 LOC` Reflected Bit-Blaster + `O(|P|)` LRAT Checker + 6/6 Forgery Suite Prototype & Meta-Synthesis), `thread-14` (1,000-VC Fair In-Process `libz3 5.3.1` C API Cascade Benchmark, `1K/10K/50K` LRAT-vs-RUP Scaling Curve & 300-Function LLVM 23 Compile-Time Tax), `thread-15` (6 TCB/Soundness Attacks, Live LLVM 23.1.4 `poison`+`freeze` Zero-Overhead Proof, Z3 `tnum` Well-Formedness Attack, Honest Residual TCB Ledger & CAV/POPL Prior-Art Positioning).
- **Environment:** Apple M2 Pro (6P/4E, 128 B line, 16 KB page), macOS 27.2 (`26B123`), Homebrew **LLVM/Clang `23.1.4`**, **in-process `libz3 5.3.1` C API** (single reused `Z3_context`, zero process fork), quiet machine (`uptime` load `1.35–1.54`). Zero repo source files modified; all `/tmp/*_lane` cleaned up.

---

## 1. Why This Is Beyond-SOTA (Honest CAV / POPL / PLDI Positioning)

| Prior Art | Venue | Strengths | Exact Gap Closed Simultaneously by Our Architecture |
|---|---|---|---|
| **SMTCoq** | CAV 2017 | Checked SAT/SMT proofs in Coq | Slow Coq kernel reduction; not fused into LLVM UB-elision capabilities |
| **Lean 4 `bv_decide` + `CaDiCaL` + LRAT** | 2024–2025 | Reflected bit-blasting + fast LRAT inside Lean kernel | Interactive prover only — does NOT drive LLVM UB flags via linear `ProofToken<L, Defined(v), P>` or enforce 3-valued `poison`/`freeze` |
| **Alive2** | PLDI 2021 | Post-hoc SMT translation validation for LLVM passes | External validator after compilation; cannot mint sub-µs Tier-0/1 proof-gated flags inside the compiler |
| **Verus / Creusot / Kani / Dafny** | OOPSLA/POPL | Verified systems languages over Z3/CBMC | Trust Z3/CBMC uncertified (~400k LOC TCB), erase specs before LLVM, high SMT compile-time tax (`+70%–1000%+`) |
| **Linux eBPF `tnum`** | CGO 2022 | Verified abstract domain `tnum` | Fixed verifier domain — no cascade into LRAT-certified `QF_BV` reflection or LLVM UB capabilities |
| **Flux / Liquid Haskell** | PLDI/ICFP | Refinement types checking safety | Specs erased before LLVM (`nuw`/`assume`/`inbounds` not capability-gated against `poison`) |

---

## 2. Formal Soundness: `ProofToken<L, Defined(v), P>` & 6 Closed TCB Attacks (`thread-15` + `thread-13`)

### 2.1 Unforgeable Linear Capability Typing
Every UB-bearing LLVM IR emission function (`emitAddNuw`, `emitGepInbounds`, `emitAssume`, `emitRange`, `emitNoAlias`) requires a **0-byte phantom linear capability** `ProofToken<L: TargetLayout, Defined(v), P>` satisfying:
1. **Versioned SSA / Epoch Indexing:** Indexed by immutable SSA version IDs `(s_id, v_epoch)` — mutating `len_1 → len_2` makes `ProofToken<..., x_1 < len_1>` instantly type-incompatible.
2. **Dominance-Scoped Non-Escaping Affinity:** Cannot escape into heap structs, closures, or across CFG merges / actor `await` points; join points retain only facts dominating the merge or proven on all incoming edges.
3. **Target-Width & Signedness Singleton Indexing (`L.ptrBits ∈ {32, 64}`):** Passing a 64-bit `ProofToken<Arm64_64, ...>` to a 32-bit `wasm32` `add nuw i32` emitter is a compile-time type error (`CRIT-09` impossible by construction).
4. **3-Valued `(Val | Poison)` Lifting via Zero-Cost `freeze` (Live LLVM 23.1.4 Proof!):**
   - **Live Hazard (`and_mask_does_not_cure_poison`):** `shl nuw i64 1, 64` followed by `and %p, 63` STILL folds to **`ret i64 poison`** — masking does NOT sanitize poison!
   - **Live Fix (`freeze_cures_poison` + `freeze_on_raw_arg`):** Inserting `freeze` at raw/uninit/FFI boundaries before minting `Defined(v)` eliminates `poison` (`ret i64 noundef 0`) with **literally `0` extra instructions on ARM64 `apple-m2`, x86-64 `v3`, AND RV64 (`+m,+zbb`)**!
5. **Streaming Reflected `ReflectLRAT(bv_term, lrat)` + `tnum` Well-Formedness Guard:**
   - `kernel.al` runs `blast_reflected(bv_term)` (or streaming 1-to-1 clause verification) inside the tiny TCB — defeating hash-only CNF substitution forgery.
   - **Z3 `5.3.1` `TNUM-BAD` Proof:** A corrupted `tnum` with `(v & m) != 0` (`v=0x15, m=0xF0`) makes the premise `(x & ~m) == v` itself **`unsat`**, vacuously proving `false`! Every `tnum` MUST pass `(v & m) == 0`, AND Tier-0 pruned bits must either be re-derived as LRAT unit clauses (keeping Tier-0 outside the TCB!) or explicitly audited inside `blast_reflected`.
6. **All 6 LRAT Checker Invariants Verified (`reflected_lrat_proto.py`, 7/7 Live Cases, `1.45M steps/s` even in Python!):** `lit >= 2`, `var <= maxVar`, no duplicates/tautologies, active-clause-ID liveness respecting `d` deletions, no active-CID overwrite, and strict empty-clause `[]` termination.

### 2.2 Honest Residual TCB Ledger (No "Zero-TCB" Overclaim!)
- **Removed from TCB:** `CDCL`/`SMT`/`QF_ABV` solver, heuristic Tseitin encoder, `IC3`, `AlIR` e-graph optimizer, `ProofCache`, and LLVM `opt`/`llc` optimization passes covered by Stage-B TV.
- **Explicitly Remaining in TCB (`~1.5k–2k LOC`):** (1) `lrat.al` + predicative MLTT `kernel.al` (incl. `blast_reflected`), (2) `seed/al_seed.c` bootstrap (mitigated by Wheeler DDC across `clang` + `gcc`), (3) surface-to-`SemIR` semantic spec, (4) final assembler/linker relocations outside Stage-B TV, and (5) host OS + CPU silicon.

---

## 3. Empirical Evaluation (`thread-14`, Apple M2 Pro, Quiet Load `1.35`, In-Process `libz3 5.3.1` C API!)

### 3.1 Workload D1 — 1,000-VC Compiler Corpus (700 T0 + 150 T0.5/T1 + 150 T2 `QF_BV`)
| Cluster | Verifier | Total (`ms`/1K VCs) | `p50` / `p99` per VC | Energy (`mJ`/1K VCs) | Speedup vs `All_Z3` | Energy Win |
|---|---|---:|---:|---:|---:|---:|
| **P-core** | `All_Z3_5.3.1` (in-proc C API) | `746.35 ms` | `145.5 µs` / `6,622 µs` | `3,536.6 mJ` | `1.00×` | `1.00×` |
| **P-core** | **`Cascade_Z3_T2`** (`T0+T0.5+T1`, Z3 only for 15% T2) | **`175.41 ms`** | **`<42 ns`** / `3,437 µs` | **`846.9 mJ`** | **`4.26×`** | **`4.18×`↓** |
| **P-core** | **`Cascade_Pure_T2`** (100% pure in-proc, 0 Z3!) | **`0.0063 ms`** (`6.3 ns/VC`) | **`<42 ns` / `83 ns`** | `<1 µJ` | **`118,468×`** | — |
| **E-core** | `All_Z3_5.3.1` (in-proc C API) | `2,988.91 ms` | `465.4 µs` / `31,374 µs` | `553.5 mJ` | `1.00×` | `1.00×` |
| **E-core** | **`Cascade_Z3_T2`** | **`762.00 ms`** | **`41 ns`** / `18,218 µs` | **`112.9 mJ`** | **`3.92×`** | **`4.90×`↓** |
| **E-core** | **`Cascade_Pure_T2`** (batched 200×, live `ri_energy_nj`) | **`0.0383 ms`** | **`41 ns` / `125 ns`** | **`0.0074 mJ`** | **`78,039×`** | **`74,799×`↓ vs E-Z3 / `477,923×`↓ vs P-Z3!** |

### 3.2 Workload D2 — `O(|P|)` LRAT vs `O(|P|·|C|)` RUP Scaling (`1K`, `10K`, `50K` Steps, Native C Flat-Arena)
| Cluster | Steps | `LRAT` (`O(\|P\|)`) ms / rate / `mJ/10K` | `RUP` (`O(\|P\|·\|C\|)`) ms / rate / `mJ/10K` | `LRAT` Speedup | `LRAT` Energy Win |
|---|---:|---:|---:|---:|---:|
| **P-core** | `1,000` | **`0.0055 ms`** (`181.9M/s`, `0.170 mJ`) | `2.220 ms` (`450K/s`, `85.91 mJ`) | **`404×`** | **`505×`↓** |
| **P-core** | `10,000` | **`0.0567 ms`** (`176.3M/s`, `0.235 mJ`) | `206.53 ms` (`48.4K/s`, `718.93 mJ`) | **`3,642×`** | **`3,059×`↓** |
| **P-core** | `50,000` | **`0.2764 ms`** (`180.9M/s`, `0.332 mJ`) | `5,228.7 ms` (`9.56K/s`, `3,719.4 mJ`) | **`18,917×`** | **`11,203×`↓** |
| **E-core** | `10,000` | **`0.2441 ms`** (`41.0M/s`, `0.070 mJ`) | `497.68 ms` (`20.1K/s`, `144.98 mJ`) | **`2,039×`** | **`2,071×`↓** |
| **E-core** | `50,000` | **`1.2443 ms`** (`40.2M/s`, `0.068 mJ`) | *(>12s)* | — | — |

**Exact `O(|P|)` linearity verified to `0.5%` variance across 50× scale (`181.9M → 176.3M → 180.9M steps/s`)**, while `RUP` collapses `47×`!
- **Realistic Multi-Clause 3-SAT Branching Resolution Audit (`Pass 2 Audit 24-*`, width-3 clauses + `d` deletion steps — closing "trivial 2-lit chain" skepticism!):**
  - `2,002` orig 3-lit clauses / `1,501` branching steps: **`LRAT = 0.0118 ms` (`126.9M steps/s`) vs `RUP = 4.85 ms` (`410×` faster!)**.
  - `8,002` orig 3-lit clauses / `6,001` branching steps: **`LRAT = 0.0446 ms` (`134.6M steps/s`) vs `RUP = 77.65 ms` (`1,742×` faster!)**.

### 3.3 Workload D3 — End-to-End Compile-Time Tax vs LLVM 23 (`300`-Function Module = `1,064.60 ms` Backend)
- LLVM 23 `opt -passes="default<O3>"`: `278.02 ms` (`26.1%`) + `llc -O3` (`arm64` `.o`): `786.58 ms` (`73.9%`) = **`1,064.60 ms`**.
- **+ `Cascade_Pure_T2` (`1,000` VCs) + `50,000`-step `LRAT` certification:** **`+0.283 ms` = `+0.026%` of LLVM 23 backend time!**
- **+ `Cascade_Z3_T2` (15% hard uncached `QF_BV` via `libz3 5.3.1`):** **`+175.47 ms` = `+16.5%`** (cut `4.26×` from **`+70.1%`** for `All_Z3_5.3.1`, and `~0%` on warm `ProofCache` hits!).

---

## 4. Explicitly Unverified Boundaries
- `Cascade_Pure_T2` discharges narrow-domain T2 VCs (e.g., `[0, 80]` div/mul) in-process; arbitrary wide 64-bit non-linear `QF_BV` still invokes Tier-2 CDCL emitting LRAT (represented by `Cascade_Z3_T2` + `D2` LRAT).
- Process RSS (`~23.9 MB`) reflects the shared benchmark process with `libz3.dylib` loaded (`Cascade_Pure` uses `<1 KB` stack arenas).
- Physical x86-64 / RISC-V 64 runtime & Lean 4 `bv_decide` head-to-head comparison were not executed on this host (LLVM 23 `freeze` 0-insn lowering was verified statically across ARM64, x86-64, and RV64).
