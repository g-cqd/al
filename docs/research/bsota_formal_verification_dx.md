# Beyond-SOTA (BSOTA) 4-Pass Research Study: Self-Certified Formal Verification, Zero-Alloc Compiler Architecture & High-Signal Verification DX for `al`

**Date:** 2026-04-17 (Revised post-Cross-Thread Adversarial Challenge Round 1 — closing `FV-C1..FV-C11`)  
**Domain:** Self-certified formal verification & proof-carrying SMT/SAT/relational-domain kernels, zero-allocation compiler verification architecture & factorization, formal differential testing, and counterexample-driven compiler/verification DX.  
**Baseline Codebase Telemetry (`al` HEAD, Apple M2 Pro):**
- **Verified Modules (`proven mod`):** `767` across `std/` + `compiler/` (`20/20` `std/*/mod.al` umbrellas verify with `0` errors).
- **Compile-Time Assertions & Budgets:** `192` `#assert(reflect.*)` layout/linearity/trait gates; `139` `@budget(maxTraps, maxHeapAllocs)` static resource contracts.
- **Formal Stdlib (`std/formal/`):** `55` `proven mod` files (`15,480` LOC, `100%` inline test coverage); pure zero-search TCB proof/model checkers (`verdict`, `checked_math`, `checked_buf`, `farkas`, `model_eval`, `rup`, `lrat`, `lrat_stream`, `lrat_stream_rat`, `octagon_witness`) total **`2,826` LOC**.
- **Compiler Verifier (`compiler/verify/` + `compiler/semir/`):** `80` files (`24,901` LOC), checking `230` compiler files (`4,821` functions, `27,150` calls, `221` range-checks, `395` RUP-certified proofs) in **`~201 ms`** (`0.87 ms/file`).
- **Measured Kernel Throughput (`-O2`):** `SmtSolver.checkScriptWithSlabs` (`12 MiB` reusable `SmtWorkspace`) = **`6.6 µs/query`** (`14.8×` speedup over fresh allocation); `DiffSpfa` CSR+SPFA = **`1.4 µs/query`** on 128-node sparse SSA chains.
- **Compiler DX (Waves DX-1..DX-3 + Wave 11A):** Typed `E0301..E0316` emit diagnostics (`file:line:col` + carets + `--message-format=json`), `[expect failed at line N]`, caller+line on `al capi: unresolved callee`, pinpointed `E0204`/`E0205`, evaluated `#assert` LHS vs RHS, measured CC on `W0016`, disjoint non-Span struct-field `inout` borrows, and Wave 11A closures of `OwnershipCheck` (`1A`/`1C`/`1G`/`1I`) + `SwitchExhaust` cross-module throws/guards (fixtures `219..226`).

---

## Pass 1 — State-of-the-Art (SOTA) Scientific & Technological Survey

### 1.1 Proof Assistants, Auto-Active Verifiers & Systems Verification Languages

| System / Language | Verification Core & Proof Paradigm | External Solver / TCB Size | Interactive Latency / Proof Check Speed | Key Strength | Structural Weakness |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Lean 4 + `grind` (2024–2026)** | Dependent type theory (CIC/MLTT), small C++ kernel, `meta` tactics, `grind` (e-graph congruence closure + cutsat/lia + case-splitting) | Kernel ~`12k` LOC C++ (independent checkers: `lean4lean`, `nanoda_lib` ~`3k` LOC Rust) | `grind` closes linear/congruence goals in `1–50 ms`; kernel checks ~`100k–500k` reduction steps/s | Proof terms independently checkable by a tiny kernel; `grind` eliminates Z3 dependency for EUF+LIA | Garbage-collected runtime; not a zero-alloc systems/kernel/crypto compiler |
| **Verus (SOSP/OOPSLA 2023–2025)** | Linear/ghost Rust + Z3 SMT (`bitvector`, `nonlinear`, `broadcast` axioms), zero-cost erased `Ghost`/`Tracked` modes | Z3 (~`450k` LOC C++) + `rustc` (~`1M+` LOC) + `vir`/`air` (~`60k` LOC) = **huge TCB** | `0.5–15 s` per module; `Z3` timeouts / instability under small edits | Real-world verified OS/storage systems (Atmosphere, IronKV, Anvil) with Rust perf | **No proof certificates** from Z3; solver butterfly effect; heavy manual `assert by` / trigger annotations |
| **Creusot + Why3 (ICFP/OOPSLA 2022–2025)** | Prophecy-based Rust (`^x` final value of `&mut`) -> WhyML -> Alt-Ergo / Z3 / cvc5 | Why3 (~`120k` LOC OCaml) + external SMT (`450k–600k` LOC) | `1–30 s` per module | Eliminates separation-logic framing boilerplate for mutable borrows via Rust's exclusivity + prophecies | Multi-tool toolchain; uncertified SMT backends; steep learning curve for prophecies |
| **F\* / Pulse / Low\* (POPL/ICFP 2016–2025)** | Dependent effects + concurrent separation logic (`Pulse`) + C extraction (`KaRaMeL` / HACL\*) | F\* (~`150k` LOC) + Z3 (`450k` LOC) + `KaRaMeL` | `2–60 s` per module | Production verified crypto (HACL\*, EverCrypt, EverParse) | Slow Z3 queries; uncertified Z3; extraction gap between F\* and C |
| **Dafny / Boogie (2010–2025)** | Auto-active Hoare/refinement verifier -> Boogie IVL -> Z3 | Boogie + Z3 (`~500k` LOC) | `1–20 s` per file; `dafny audit` | Mature IDE feedback + verification-condition splitting | Classic SMT quantifier trigger brittleness; GC/managed runtime targets |
| **Kani / CBMC (2022–2025)** | Bounded model checking (bit-precise Rust MIR -> GotoC -> CaDiCaL/Kissat) | CBMC + SAT (~`200k` LOC) | `0.5–120 s` per harness | Bit-exact `unsafe` / FFI / UB checking with concrete counterexample traces | Bounded loops (unsound unless unwind proven); not modular/compositional |
| **Prusti / Viper / Stainless** | Separation logic (`Viper` Silicon/Carbon) or functional Scala (`Stainless` -> Z3/cvc5) | Viper + Z3 (`~550k` LOC) | `1–30 s` per file | Automated framing (Viper) or recursive functional induction (Stainless) | Heavy JVM/Z3 runtime; poor interactive `<100 ms` DX |
| **Blood & `rustc` Diagnostic UX** | **Blood:** generational pointers (`128`-bit fat ptrs), algebraic effects + handlers, content-addressed ASTs. **`rustc` / `ariadne` / `miette`:** multi-span labeled diagnostics, machine-applicable fix-its | `rustc` borrowck + Miri; Blood generational runtime checks (`~5–15%` overhead) | `rustc check`: `0.2–5 s` | Blood's algebraic effects unify I/O/state/errors; `rustc` diagnostics set the UX gold standard for multi-span borrow errors | Blood pays runtime generational-pointer overhead & lacks formal proof certificates; `rustc` has no built-in SMT/contract prover |

### 1.2 SAT/SMT Proof Checking, Abstract Domains, CHC/IC3 & Equality Saturation SOTA

| Component | SOTA Reference Systems | Quantitative Performance & TCB Benchmarks |
| :--- | :--- | :--- |
| **SAT + Proof Certificates** | **CaDiCaL 2.x / Kissat 4.x** producing **LRAT** (Cruz-Filipe et al. CADE 2017) checked by **`cake_lpr`** (CakeML formally verified, TACAS 2021) or **`lrat-check`** (C) | `lrat-check`: `~50–150 MB/s` proof replay (~`1–5 µs` per clause); `cake_lpr` TCB: ~`1,500` LOC verified in HOL4; LRAT checking is **linear** (`O(|hints|)`) vs DRAT's `O(|clauses| · |steps|)` unit propagation search |
| **SMT Proof Certificates** | **cvc5** emitting **Alethe** checked by **Carcara** (Andreotti et al., TACAS 2023, Rust) and **Lean-auto / smt-lean** | Carcara checks `~92–97%` of cvc5 SMT-COMP proofs with `<2×` overhead over solving, ~`25k` LOC Rust; supports EUF (`cong`, `trans`), LRA (`la_generic` Farkas), SAT (`resolution`/`rup`), bit-blasting (`bitblast`) |
| **Relational Abstract Domains** | **Miné's Octagons** (HOSC 2006), **ELINA** (Singh et al., POPL 2017 — online block decomposition + SIMD), **Pentagons** (Logozzo & Fähndrich, SCP 2010 — intervals + strict `<`), **Tnum** (Linux eBPF verifier — known-0/known-1 bitmasks, Vishwanathan et al. CAV 2022) | ELINA achieves `10–100×` speedup over APRON (`O(n³)` dense closure -> `O(k · m³)` online block decomposition + sparse incremental closure); Tnum + Intervals prove >`90%` of kernel bitwise/bounds VCs in **`<100 µs`** |
| **CHC / Loop Invariant Synthesis** | **IC3 / PDR** (Bradley, VMCAI 2011), **Spacer** (Komuravelli et al., CAV 2014), **Eldarica** (predicate abstraction + CEGAR), **FreqHorn** | Spacer solves linear CHC loop invariants automatically in `10–500 ms` on 70%+ of SV-COMP integer programs; requires Craig/Farkas interpolation |
| **Equality Saturation** | **egg** (Willsey et al., POPL 2021) & **egglog** (Zhang et al., PLDI 2023) + **Proof-producing e-graphs** (Flatt et al., FMCAD 2022 — `O(n log n)` minimal congruence explanations) | `egg` saturates `10k` e-nodes in `1–10 ms` and extracts minimal congruence-closure proof certificates (`explain`) in **`<100 µs`** |
| **Translation Validation** | **Alive2** (Lopes et al., PLDI 2021 — LLVM IR refinement incl. `poison`/`undef`/`nuw`/`nsw` via Z3) | Alive2 validates single LLVM functions in `50 ms – 5 s` via Z3, uncovering >`50` real LLVM miscompilations |

### 1.3 Exact Mapping of `al`'s Current Position vs. SOTA (Honest Code-Verified Baseline)

| Dimension | `al` Today (Code-Verified Reality) | SOTA Reference | Gap / Advantage |
| :--- | :--- | :--- | :--- |
| **TCB Proof Checkers** | `2,826` LOC in `std/formal/` (`verdict`, `checked_math`, `checked_buf`, `farkas`, `model_eval`, `rup`, `lrat`, `lrat_stream`, `lrat_stream_rat`, `octagon_witness`), all `proven mod`, `no_alloc`, `@budget(0, 0)` | `cake_lpr` (`1.5k` LOC SAT-only), `Carcara` (`25k` LOC Rust SMT), Lean 4 kernel (`12k` LOC C++) | **`al` Advantage:** Tiny zero-alloc TCB spanning SAT + Farkas LRA + Octagon + DiffGraph + ModelEval inside the language itself! **Gap:** Not yet unified into ONE composable certificate format (`AlCert`), and **VCG boundary is not yet audited/minimized inside TCB accounting (`FV-C2`)** |
| **Verification Speed** | `al verify --auto` on `230` compiler files (`4,821` funs): **`201 ms`** (`0.87 ms/file`); `SmtSolver.checkScriptWithSlabs`: **`6.6 µs/query`**; `DiffSpfa`: **`1.4 µs/query`** | Verus/F\*/Dafny: `0.5–30 s/file` (`100×–10,000×` slower!) | **Massive `al` Advantage:** `100×–1,000×` faster interactive verification latency! |
| **Middle-End `SemIR` & Lowering** | **`compiler/semir/` is currently a prototype (`FV-C3`):** `SemAstLower` (`lower_ast.al:95-134`) drops `if`/`switch`/`for`/`while`/`break`/`continue`/`guard`/`do-catch` to `0xFFFF_FFFF`; `SemOp` has only `24` opcodes (no `opPhi`, no wrapping/bitwise/icmp/select ops); `pipeline.al:76` hard-bails on `nInst > 128`; `SemLlvmEmit`/`SemC11Emit` discard into throwaway buffers — real LLVM/C11 backends still lower directly from `AstArena`! | Rust MIR / Swift SIL (single canonical CFG+SSA IR shared by borrowck, verifier, and codegen) | **Critical Prerequisite (`FV-C3`):** Must build real CFG+SSA `SemIR`/`AL-MIR` wired into real codegen BEFORE building `verify_octagon.al` on top of it! |
| **Translation Validation (`Arm64Lift` / `LlvmIrLift`)** | **`arm64_lift.al` (`373` LOC) & `llvm_ir_lift.al` (`500` LOC) are straight-line 2-arg ALU prototypes (`FV-C1`):** `Arm64Lift` decodes 11 opcodes on `x0`/`x1` (no `LDR`/`STR`/spills/branches/calls/NEON/`ADCS`/`UMULH`/AAPCS64 `%al_obj1..4`/`sret`); `LlvmIrLift` strips `nsw`/`exact` and models zero LLVM `poison`/`undef`/memory; both doctests use `bits: 8` because 64-bit `bvmul` bit-blasting blows past the `2 MiB` proof slab | Alive2 (LLVM `poison`/`undef`/`nsw`/`nuw`/memory), CompCert / per-pass validators, `PostRaCtCert` (binary CT/DIT) | **Critical Scoping (`FV-C1`):** Never use 8-bit sampling on `i64`; split cleanly into (a) `QF_BV64` + Alive2-style `poison`/`nsw` TV (fail-closed `UNKNOWN`), (b) block-level `AL-MIR ⊑ ARM64` for single-pass pure-`al` TPDE, and (c) symbol-scoped `PostRaCtCert` for LLVM `-O3` binary CT/DIT/budgets! |
| **Compiler DX** | Waves DX-1..DX-3: `E0301..E0316`, `[expect failed at line N]`, caller+line on unresolved callee, pinpointed `E0204`/`E0205`, evaluated `#assert` LHS vs RHS, measured `W0016` CC | `rustc` multi-span labeled diagnostics, `expect(a == b)` typed value diffing, test-mode trap `file:line`, IDE quick-fix diffs | **Gap:** Multi-span `"related"` JSON notes (`>= 8 KiB` heap buffer), type-dispatched `expect(a == b)` (`i64`/`u64`/`f64`/`bool`/`Span`, excluded from `constant_time` scopes), concrete minimized `WitnessReport` models, compile-time `test`-block method validation |

---

## Pass 2 — Challenge of Pass 1 + Widening

### 2.1 Challenging Five Dogmas in Pass 1's SOTA Survey

1. **Challenge 1 — "Uncertified Black-Box SMT Solvers (Z3/cvc5) Are the Gold Standard for Systems Verification": FALSE.**
   - Verus, F\*, Dafny, and Creusot suffer from the **SMT butterfly effect** (Zhou et al., OOPSLA 2023 *Mariposa*) AND embed `450k+` LOC of uncertified C++ inside their TCB.
   - **Implication for `al`:** Every `proven` verdict must be independently replayable by a tiny, deterministic, zero-search checker (`AlCertKernel`), paired with an **explicitly audited, minimal VCG boundary** (`TCB = AlCertKernel + MinimalVCG`, honest about both halves — `FV-C2`!). Fast deterministic relational/algebraic domains (`Tnum` + `Pentagons` + `Octagon`/`DiffSpfa` + bounded proof-producing `EGraph`) must discharge **95%+ of VCs deterministically in `<1 ms`**, reserving SAT/bit-blasting strictly for the hard `<5%` tail — and ALWAYS certifying UNSAT via LRAT/RUP!

2. **Challenge 2 — "Split Compiler (`compiler/verify/`) vs Stdlib (`std/formal/`) Proof Engines Are Acceptable for Bootstrap Simplicity": FALSE — AND Naive Merging Breaks the C11 Seed (`FV-C5`).**
   - `compiler/verify/{diff_graph,rup_checker,sat_rup,cert_tv,cert_arm64}.al` (`1,802` LOC) duplicates `std/formal/` and causes split-brain bug fixes.
   - **Seed-Safe Widening (`FV-C5`):** Naively moving `std/formal/` files into `compiler/tcb/` would **break `seed/al_seed.c.gz` and Wheeler DDC** because `std/formal/` currently uses `pub static let`, `use al.std.core.{ops,protocols}`, `Span = [...]` array literals, and wrapping arithmetic! Therefore, `compiler/tcb/` (`<1,500` LOC: `verdict`, `checked_math`, `diff_spfa`, `farkas`, `lrat_tiny`, `model_eval`, `euf_explain`) MUST strictly obey the **C11-Seed-Safe Subset**:
     - `pub static fun` constants ONLY (zero `pub static let`),
     - **ZERO** `use al.std.*` imports (strictly bottom of the compiler DAG, keeping `al_seed.c.gz` lean),
     - **ZERO** `Span<T> = [...]` stack array literals (`Span<T>(stack: N)` only),
     - Unsigned wrap-and-cast arithmetic (zero C11 signed-overflow UB under `cc -std=c11 -Werror -fsanitize=undefined`),
     - Verified on every commit by lint **`W0207`** (`compiler_seed_unsafe_construct`) + **`seed/verify_ddc.sh`** bit-exact Wheeler DDC!
   - **Re-Export Strategy Without Bloating `al_seed.c.gz`:** Until `al` adds transparent `pub use` symbol forwarding, `std/formal/` wraps `compiler/tcb/` via thin `@inline(always)` zero-cost facades (`std/formal/verdict.al` etc. keep `Sendable`/`Equatable` conformances for user code while delegating 100% of verification math to `compiler/tcb/`, guaranteeing ONE verified kernel with zero `std/` leak into `seed/al_seed.c.gz`).

3. **Challenge 3 — "Manual Loop Invariants & `requires` Annotations Are Inevitable — But Octagons Need Real CFG+SSA `SemIR` First (`FV-C3` + `FV-C4`)."**
   - Writing manual `invariant i <= n` hundreds of times across `std/` is unnecessary friction — Miné's Octagons with threshold widening (`∇_T`) + ELINA online block decomposition + `Tnum` reduced product can discharge `>80%` of systems-code loop bounds automatically.
   - **Critical Prerequisite (`FV-C3`):** Because `compiler/semir/` currently drops all control flow, lacks `opPhi`, hard-bails at `128` instructions, and is disconnected from real LLVM/C11 codegen, **automatic Octagon widening MUST be gated on upgrading `SemIR` into a real CFG+SSA `AL-MIR` wired directly into LLVM/TPDE/C11 codegen** so the IR we prove is bit-for-bit the IR we compile (eliminating `SemIR`-vs-codegen semantic skew!).

4. **Challenge 4 — "`AstExprWalk` + a Grep Script Eliminates All Compiler Verifier Bypass Bugs": FALSE (`FV-C6`).**
   - Even though `AstExprWalk` unified 9 verifier passes (closing fixtures `207..226`), inspecting `compiler/verify/ast_walk.al:22-114` reveals three live structural hazards a name-grep script would NEVER catch:
     1. **Silent truncation at `outKids.count`** (`if id == 0 || cnt >= outKids.count { return cnt }` silently drops trailing args/fields/arms!),
     2. **`stmtExprChildren` calls `tailExprOfBlock`**, skipping non-tail statements and `case .a if <guard>` guard expressions,
     3. **Statement walkers** (`c11_stmt.al`, `ownership_stmts.al`, `switch_exhaust.al`, `sendable_check.al`) still maintain separate `switch k` tables (how `c11_stmt.al` silently dropped `deferStatement`!).
   - **Widening (`FV-C6`):** Upgrade `AstExprWalk` to **fail-closed `overflow: inout bool`** + full non-tail/guard traversal, enforce fail-closed `E0900` defaults on codegen statement walkers, and replace any grep script with a **runtime synthetic-node meta-test (`compiler/tests/ast_completeness_test.al`)** that synthesizes every `AstKind` `1..55` and executes `AstExprWalk`, `C11StmtEmit`, `Ownership`, `SwitchExhaust`, and unified `SemEffectCheck`!

5. **Challenge 5 — "2-Way Differential Fuzzing Catches Soundness & Backend Bugs": INCOMPLETE (`FV-C11`).**
   - Running only `al verify == 0 => no runtime trap` at `-O3` misses **LLVM `-O3` UB trap deletion** (where UB lets LLVM delete the very `SIGTRAP` that would have exposed a prover soundness bug!) and misses heap memory leaks!
   - **Widening (`FV-C11`):** Every verifier soundness fuzzer (`scripts/test_verifier_soundness_fuzz.sh`) MUST run **3-way differential execution** (`al build -O0` [traps preserved] vs `al build -O3` vs `al emit-c` + `clang -std=c11 -Wpedantic -fsanitize=address,undefined` + `--check-leaks`), asserting exact exit-code parity and `0` sanitizer/leak reports!

### 2.2 Widening Across Adjacent Paradigms (Cross-Thread Harmonized)

1. **Proof-Producing E-Graphs (`egg` / `egglog` / Lean 4 `grind`) with Verified Axiom Table (`FV-C2`):**
   - Extend `std/compiler/egraph.al` with Flatt et al. (FMCAD 2022) `explain(a, b)` minimal congruence-proof extraction (`refl`/`symm`/`trans`/`cong`/`rewrite(ruleId)`), where **every `ruleId` belongs to a fixed, finite (`<= 32` rules), separately SMT-verified axiom table with explicit overflow/div0 side-conditions** (e.g., `(a +% b) -% b == a` ONLY for wrapping `+%`/`-%`, NEVER for trapping `+`/`-`; `(x / y) * y + (x % y) == x` ONLY with side-condition `y != 0` and `!(x == i64.min && y == -1)`!).
2. **Prophetic `inout` Postconditions (`old(x)` / `final(x)`) Gated on Place-Tree + Origin-Mask (`FV-C8`):**
   - Wave 11A closed Round-6's immediate `OwnershipCheck` holes (`1A`/`1C`/`1G`/`1I`, fixtures `219..226`), **and** prophetic `old(x)` postconditions MUST formally gate on upgrading `OwnershipCheck` to **Place-Tree + 64-bit Origin-Mask exclusivity** (harmonized with `thread-13`'s `bsota_compiler_safety_codegen.md` Pass 3.1) so nested/aliased `Span` fields can never violate framing!
3. **Content-Addressed Proof-Receipt Caching Bound to Unified `depIfaceHash` (`FV-C8` / `CH-10`):**
   - Cache `(fnBodyHash, depIfaceHash, targetArch, tcbVersion) -> AlCert`, where `depIfaceHash` shares the exact canonical digest used by `.o` incremental shards (`CH-10`): `pub` signatures, `spec { requires/ensures }`, **`pub static let` / `const` values**, **full struct/enum field layouts (including `private` fields of `pub struct`s)** (for `reflect.*`, ABI & `SwitchExhaust`), **generic & `@inline(always)` function bodies**, and **transitive `effects`** (from unified `SemEffectCheck`) — structurally eliminating `SR-02`-class stale `.proven` cache hits!
4. **Top-Down CT-Scope Effect Verification + `W0206` Harmonization (`FV-C10`):**
   - Harmonized with `thread-20` & `thread-13`: split bottom-up covariant effects (`EFF_ALLOC | EFF_REC | EFF_IO | EFF_UNSAFE | EFF_NONDET | EFF_CT_FORBIDDEN`) from top-down `inCtScope` propagation in ONE unified cross-module `SemEffectCheck`. **`W0206`** (`redundant_inline_dit` / `ct_leaf_barrier`) ONLY suppresses/warns on inner `MSR DIT` when every caller is proven inside `inCtScope == true` (or recommends split internal CT-unchecked + public `DIT`-wrapped entrypoints), preventing BOTH `4.76×–24.7×` DIT flushes AND accidental `DIT = 0` secret execution!

---

## Pass 3 — Challenge of Pass 2 + Deepening

### 3.1 Hard Quantitative Trade-Offs & Soundness Resolutions

| Pass 2 Proposal | Hard Challenge / Failure Mode | Quantitative Constraint in `al` | Deepened Engineering Resolution |
| :--- | :--- | :--- | :--- |
| **CFG+SSA `SemIR` / `AL-MIR` as single verification + codegen IR (`FV-C3`)** | Current `SemIR` drops control flow, lacks `opPhi`, hard-bails at `128` insts, lacks `originTok` in 16B `SemInst`, and is discarded before codegen | Interactive `al check`: **`<10 ms`** (10–30 files), **`<250 ms`** (230 compiler files); 16B `SemInst` cache-line efficiency | **Phase 1 Prerequisite (`P1-0`):** Keep 16B `SemInst` compact by storing `originToks: Span<u32>` in a **parallel SoA slab** (zero cache-line bloat on hot analysis loops!); add `opPhi`, `opBr`, `opCondBr`, `opSwitch`, `opAddWrap`/`SubWrap`/`MulWrap`, bitwise ops, `opIcmp`, `opSelect`, `opSlice`; raise dynamic capacity beyond `128` (fail-closed `.capacityOverflow`, never silent `return 0`); wire real LLVM/TPDE/C11 codegen to consume `AL-MIR` before enabling `verify_octagon.al`! |
| **Unified `AlCertKernel` (`FV-C2`)** | Checking UNSAT of $F$ does not catch VCG bugs; unverified `rewrite(ruleId)` axioms or unchained `BV_TNUM_BOUND` steps let forged proofs pass | TCB `AlCertKernel` `<1,200` LOC + audited minimal VCG boundary; `SmtWorkspace` `2 MiB` slab | **Three Hard Invariants:** (1) TCB accounting explicitly names `AlCertKernel + MinimalVCG` (audited & differentially fuzzed); (2) `EUF_EXPLAIN` only accepts `ruleId ∈ 0..31` from a fixed, separately SMT-verified axiom table with checked overflow/div0 side-conditions; (3) `BV_TNUM_BOUND` records the **full SSA DAG chain** back to declared function inputs/constants (no forged intermediate masks!). |
| **Octagon Widening Soundness (`FV-C4`)** | `+%`/`-%` wrapping, `usize >= 2^63` sign-flip into `CheckedI64`, `inout`/aliased call havoc, struct cursors, non-linear `row * stride` / `& mask`, `O(V³)` cost | Realistic per-loop budget: **`<50 µs/loop`** with ELINA online block decomposition (`0` heap allocs) | **Five Exact Transfer Rules:** (1) `+%`/`-%` treated linearly ONLY if current Octagon proves no wrap (`i < u64.max` / `len >= 1`), else `⊤` (or modular split); (2) enforce `0 <= span.count <= 2^62` domain guard before casting `usize` into signed `CheckedI64` Octagon nodes; (3) full havoc on every variable/place reachable from `inout` args or `mutating` receivers (coupled to Place-Tree + Origin-Mask); (4) **Reduced Product with `Tnum`** for `(x & mask) <= mask` and interval multiplication for `row * stride + col`; (5) ELINA-style online disjoint variable partitioning so unrelated locals never inflate `2V`. |
| **Spec/Invariant Synthesis (`--suggest-specs`, `FV-C7`)** | Failed VCs are **SAT** (counterexample model, NOT Farkas dual!); strengthening `requires` on `pub fun` breaks semver & masks off-by-one bugs! | Interactive synthesis `<2 ms`; zero breaking auto-edits on `pub` APIs | **Mathematically Correct Synthesis:** Compute missing precondition via **backward weakest precondition `wp(body, Q)`** guided by the SAT counterexample model (NEVER "Farkas dual of a failed VC"!). For `private` helpers, suggest `requires ...`; for `pub` APIs, suggest a runtime **`guard ... else { return/throw }`** (never silently mutate public contracts or mask bugs without explicit human/agent approval!). |
| **Zero-Overhead Test & Trap DX (`FV-C9`)** | Single `(i64, i64)` print helper misprints `u64 > i64.max`, `f64`, structs, `Span<u8>`; trap prints inside `constant_time` leak secrets (CWE-209); 2048B JSON buffer truncates multi-span notes | `0%` overhead at `-O2/-O3`; `0` secret leakage (CWE-209); lossless JSON diagnostics | **Type-Dispatched + CT-Safe DX:** Lower `expect(a == b)` by semantic type to `__al_expect_fail_{i64,u64,f64,bool,bytes}` (struct fallback prints line + expr text); **strictly forbid** value-printing traps inside `effects constant_time` or `secret`-tainted scopes (bare `brk #1` only!); add `"related": [...]` JSON schema backed by a bounded heap buffer (`>= 8 KiB`) in `DiagFmt`! |

### 3.2 Deepened Algorithms & Exact Data Structures

#### A. Unified Zero-Alloc Proof Certificate Kernel (`AlCertKernel`, `<1,200` LOC TCB, `@budget(0, 0)`)
A single binary certificate stream (`Span<u32>`, zero heap allocation, compiled under the **C11-Seed-Safe Subset** in `compiler/tcb/`) with 5 orthogonal, zero-search proof rules:

```text
AlCert Record Header (u32): (ruleTag: u4 << 28) | (payloadWords: u28)
  0x1 = RUP_LRAT_STEP   : [clauseId, lit_0..lit_k, 0, hintId_0..hintId_m, 0]  -> verified by LratStreamChecker (O(|hints|))
  0x2 = FARKAS_DUAL     : [nVars, nRows, (rowIdx, coeff_i64)*, rhs_i64]        -> verified by FarkasKernel (CheckedI64, 0 search)
  0x3 = OCTAGON_PATH    : [u, v, bound_i64, lenU, edgesU..., lenV, edgesV...]  -> verified by OctagonWitness (CheckedI64, O(|path|))
  0x4 = EUF_EXPLAIN     : [lhs, rhs, nSteps, (stepTag, argA, argB, ruleId)*]   -> verified by EufExplainKernel (fixed <=32 SMT-verified axioms + overflow/div0 side-conditions)
  0x5 = BV_TNUM_CHAIN   : [nNodes, (ssaId, opTag, inA, inB, m0, m1)*, outLo, outHi] -> full SSA-chain verification from declared function inputs/constants
```

- **Explicit TCB Accounting (`FV-C2`):** `al`'s verification TCB is explicitly **`AlCertKernel` (`<1,200` LOC) + `MinimalVCG` (the VC emitter from `AL-MIR` to CNF/LRA/Octagon/EUF obligations, audited + 3-way differentially fuzzed)**. We never claim `AlCertKernel` alone eliminates VCG bugs!

#### B. Sound Octagon Threshold Widening (`∇_T`) + `Tnum` Reduced Product on CFG+SSA `AL-MIR`
For every loop header in `AL-MIR` (prerequisite `P1-0`):
1. **ELINA Variable Block Decomposition:** Partition live loop integers into connected constraint components (`|B_k| <= 8` typical, max `16` per block -> `<= 32` Octagon nodes/block).
2. **Unsigned & Wrapping Guardrails (`FV-C4`):**
   - Seed every `Span.count` with domain bound `0 <= count <= 2^62` (prevents `usize -> CheckedI64` sign-flip).
   - For `+%` / `-%`, check whether current Octagon + `Tnum` proves no wrap; if yes, apply exact linear transfer (`x' = x + c`); if no, assign `⊤` (or split at wrap boundary).
   - On any call passing `&place` or `mutating` receiver, **havoc every variable/field in the Place-Tree / Origin-Mask alias set** of that argument.
3. **Threshold Widening + Narrowing + `Tnum` Reduced Product:**
   - Thresholds `T = {0, 1, -1}` ∪ loop-guard & `Span.count` constants (`|T| <= 16`).
   - Run up to `4` iterations of `O_{k+1} = O_k ∇_T Post(body, O_k ∧ guard)` + `1` narrowing pass `Δ`, exchanging tight bounds with `Tnum` after each pass (handling `(x & mask) <= mask` and aligned strides!).
   - Emit an independently replayable **`OctagonWitness`** proving `O_final ∧ guard => bounds_check`.
- **Realistic Measured Target (`FV-C4`):** **`<50 µs/loop`** (`0` heap allocs), fast enough for unconditional `al check`/`al verify`.

#### C. Counterexample-Guided Verification DX (`WitnessReport` v2 + Multi-Span Borrow Diagnostics)
When a VC (`requires`, `ensures`, `buf[i]`, `a / d`, `@budget`) fails to prove (**SAT**):
1. **Extract a concrete counterexample model** verified by `ModelEvalKernel` (`DiffSpfa` shortest-path distances, `SimplexLra` rational solution, or `SmtSolver` `QF_BV` bit-exact model).
2. **Minimize the counterexample** (2-pass greedy shrink toward `0`, `1`, `count`, `i64.min`/`max`).
3. **Backward `wp(body, Q)` Fix-It Synthesis (`FV-C7`):**
   - Compute weakest missing linear guard via backward substitution `wp(body, Q)` filtered against the counterexample model:
     - For `private` helpers: `help: strengthen 'requires off + 2 <= buf.count'`
     - For `pub` APIs: `help: guard with 'if off + 2 > buf.count { return ... }' (or strengthen 'requires' if breaking callers is intended)`
4. **CT-Safe Test & Trap Diagnostics (`FV-C9`):**
   - `al test` lowers `expect(a == b)` via type-dispatched `__al_expect_fail_{i64,u64,f64,bool,bytes}` (zero overhead at `-O2/-O3`).
   - Trap `file:line` printing is enabled ONLY in `al test`/`-O0` AND **strictly suppressed inside `effects constant_time` / `secret`-tainted functions** (preventing CWE-209 secret leakage & `EFF_IO` contamination).
   - Multi-span borrow diagnostics (`E0102`) emit `"related": [...]` entries in `--message-format=json` backed by a bounded heap buffer (`>= 8 KiB`).

#### D. Structural Compile-Time & CI Meta-Detectors (Closing `FV-C6`, `FV-C10`, `FV-C11`)
1. **Fail-Closed `AstExprWalk` + 56-`AstKind` Runtime Completeness Meta-Test (`FV-C6`):**
   - Add `overflow: inout bool` to `AstExprWalk` (fail-closed when `cnt >= outKids.count` instead of silently truncating!) + walk non-tail statements and `switch` case guards.
   - `compiler/tests/ast_completeness_test.al` synthesizes every `AstKind` `1..55` and drives `AstExprWalk`, `C11StmtEmit` (fail-closed `E0900` on unhandled nodes), `Ownership`, `SwitchExhaust`, and unified `SemEffectCheck` — catching silent drops structurally!
2. **3-Way Soundness & Backend-Equivalence Differential Fuzzer (`FV-C11`):**
   - `scripts/test_verifier_soundness_fuzz.sh` generates `200+` randomized `al` programs and compiles/runs EVERY `al verify`-clean program 3 ways:
     1. `al build -O0` (traps preserved — catches prover unsoundness even when LLVM `-O3` would delete UB traps!),
     2. `al build -O3` (catches LLVM optimization miscompilations),
     3. `al emit-c` + `clang -std=c11 -Wpedantic -Werror -fsanitize=address,undefined` + `--check-leaks` (catches C11 drift, UB, and heap leaks!).
   - Asserts `exit(-O0) == exit(-O3) == exit(C11-ASan/UBSan)` + `0` sanitizer/leak reports.
3. **Certificate-Corruption Mutation Fuzzer (`test_formal_diff.sh` Suite 7):**
   - Mutates 1 bit / 1 edge / 1 dual weight / 1 SSA link in every generated `AlCert` and asserts `AlCertKernel` NEVER returns `.proven`.
4. **Top-Down CT-Scope `W0206` Guard (`FV-C10`):**
   - Driven by unified `SemEffectCheck`'s top-down `inCtScope` analysis: flags redundant inner `MSR DIT` ONLY when all callers are proven inside `inCtScope == true` (or suggests split internal + public wrapper), preventing both `4.76×–24.7×` DIT flushes and accidental `DIT = 0` calls.
5. **Compile-Time `test`-Block Method Audit:**
   - Extend `SelfHostCheckWalk` to validate `Type.method(...)` inside `test`/`suite` blocks against `SemaTable` with edit-distance-<=2 suggestions.

---

## Pass 4 — Challenge of Pass 3 + Beyond-SOTA (`al` Architecture Blueprint)

### 4.1 Honestly Scoped BSOTA Leaps (Closing `FV-C1` Without Over-Claiming)

1. **BSOTA Leap 1 — Layered Proof-Carrying Compilation (`al build --certify`, Scoped Honestly per Backend — `FV-C1`):**
   Instead of falsely claiming that 11-opcode `Arm64Lift` certifies full LLVM `-O3` `std/crypto/` binaries in `<50 KiB`, `al` builds **three honest, composable, fail-closed certification tiers**:
   - **Tier A — Source-Level `.alcert` Bundle (All `proven mod`s, LLVM `-O3` & TPDE):** Emits compact binary `AlCert` proofs (`<256 B/VC`) covering bounds, div-zero, overflow, `Tnum`/Octagon invariants, `EufExplain`, and functional `ensures`, independently re-verifiable in **`<10 ms`** by `<1,200`-LOC `al-cert-check` (explicit TCB: `AlCertKernel + MinimalVCG`).
   - **Tier B — Middle-End `QF_BV64` + Alive2-Style `poison`/`nsw`/`nuw` TV (`LlvmIrLift` v2):** Replaces 8-bit sampling with true **64-bit `QF_BV64`** + explicit `poison`/`nsw`/`nuw`/`exact` refinement semantics on scalar/bitwise LLVM passes; **fails closed with `TvVerdict.unknown` on unmodeled memory/vector/nonlinear-64-bit-mul ops** (never silently drops flags or down-samples to 8 bits!).
   - **Tier C — Backend Binary Certification (Split by Backend Architecture):**
     - **For Single-Pass Pure-`al` TPDE (`--fast`):** Block-level symbolic **`AL-MIR ⊑ ARM64`** certification (tractable because TPDE performs 1-to-1 basic-block lowering without instruction reordering or SLP vectorization — extended to AAPCS64 `Span`/register pairs + `LDR`/`STR` stack slots + `B.cond`/`CSEL`!).
     - **For LLVM `-O3` (`std/crypto/` Production Binaries):** Symbol-scoped **`PostRaCtCert` (`.al_ct_syms`)** directly certifying emitted Mach-O/ELF ARM64 machine code for constant-time freedom (branches, indirect `BR`/`BLR`, divs, register-offset loads, atomics `LDAR`/`STLR`/`LDADD`/`CAS`, DMP spills) + `@budget(maxInsns, maxStackBytes, maxDitPairs)` (including macOS `___chkstk_darwin` prologues!).

2. **BSOTA Leap 2 — Model-Guided `wp(body, Q)` Proof-Repair Fix-Its (`al verify --suggest-specs`, `FV-C7`):**
   - Uses backward weakest precondition `wp(body, Q)` filtered by the `ModelEvalKernel`-verified SAT counterexample to propose **semver-safe** fixes (`guard ... else` on `pub` APIs; `requires`/`invariant` on `private` helpers) in JSON/LSP quick-fix format, requiring explicit developer/agent acceptance.

3. **BSOTA Leap 3 — C11-Seed-Safe, DDC-Verified Shared TCB (`compiler/tcb/`, `FV-C5`):**
   - One `<1,500`-LOC zero-`std`-dep, `W0207`-clean `compiler/tcb/` kernel compiled into `seed/al_seed.c.gz`, proven `@budget(0, 0)` with `0` `unsafe`, verified across Stage-0/1/2 under **Wheeler Diverse Double-Compiling (`seed/verify_ddc.sh`)**, and delegated to by thin `@inline(always)` facades in `std/formal/`.

### 4.2 End-to-End Harmonized BSOTA Architecture

```text
                       al Source (proven mod)
                                │
             ┌──────────────────┴──────────────────┐
             ▼                                     ▼
  [Tier 1: <1 ms Total AST Passes]     [Tier 2: CFG+SSA AL-MIR (P1-0)]
   • AstExprWalk (fail-closed +         • Real CFG + opPhi + parallel originToks[]
     56-AstKind runtime meta-test)      • Wired directly to LLVM / TPDE / C11
   • Ownership (Place-Tree + 64-bit     • ELINA Octagon ∇_T + Tnum Reduced Product
     Origin-Mask exclusivity)           • Verified-Axiom E-Graph (<=32 rules)
   • SwitchExhaust (O(1) FNV-inv)       • Reusable SmtWorkspace (6.6 µs QF_BV)
   • Unified SemEffectCheck (bottom-up  • Prophetic old()/final() (gated on
     effects + top-down inCtScope/W0206)  Place-Tree + Origin-Mask)
             │                                     │
             └──────────────┬──────────────────────┘
                            ▼
            ┌───────────────────────────────┐
            │   C11-Seed-Safe AlCertKernel  │  compiler/tcb/ (<1,200 LOC, DDC)
            │   (@budget(0,0), no_alloc)    │  LRAT + Farkas + Octagon +
            │   Explicit TCB: Kernel + VCG  │  EUF-Explain + BV-Tnum-Chain
            └───────┬───────────────┬───────┘
                    │               │
           [PROVEN] ▼               ▼ [REFUTED / UNKNOWN]
   • Tier A: Source .alcert         • Minimized Concrete Counterexample
   • Tier B: QF_BV64 + poison TV    • Multi-Span JSON ("related", >=8 KiB)
   • Tier C: TPDE block AL-MIR⊑ARM64• Semver-Safe wp(body,Q) Fix-It
             + LLVM -O3 PostRaCtCert  (guard on pub; requires on private)
```

### 4.3 Prioritized P0 / P1 / P2 Roadmap with Honest Prerequisites & Measurable Targets

| Priority | Initiative | Concrete Scope & Prerequisites | Measurable BSOTA Target |
| :--- | :--- | :--- | :--- |
| **P0-1** | **Fail-Closed `AstExprWalk` + 56-`AstKind` Runtime Completeness Meta-Test + Top-Down `W0206` + `test`-Block Symbol Check (`FV-C6`, `FV-C10`)** | Add `overflow: inout bool` + guard/non-tail walk to `AstExprWalk`; add `compiler/tests/ast_completeness_test.al` testing ALL 56 `AstKind`s across `AstExprWalk`, `C11StmtEmit` (`E0900`), `Ownership`, `SwitchExhaust`, `SemEffectCheck`; wire `W0206` to top-down `inCtScope`; validate `Type.method` in `test` blocks | **56/56** `AstKind`s verified at runtime; **0** silent truncations/drops; **0** DIT-barrier perf regressions or `DIT=0` leaks; **0** late `al capi: unresolved callee` typos |
| **P0-2** | **C11-Seed-Safe Shared TCB (`compiler/tcb/`) Retiring Split-Brain `compiler/verify/` Duplicates (`FV-C5`)** | Factor `<1,500`-LOC `compiler/tcb/` strictly in the C11-Seed-Safe subset (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`, unsigned wrap); delegate `std/formal/` via thin `@inline(always)` facades; retire `compiler/verify/{diff_graph,rup_checker,sat_rup}.al`; verify via `W0207` + `seed/verify_ddc.sh` | **`-1,000+` LOC** removed; **`10×`** faster compiler RUP; **bit-exact Wheeler DDC pass**; `al_seed.c.gz` size unchanged or smaller |
| **P0-3** | **CT-Safe Type-Dispatched Failure DX: `expect(a == b)` + Multi-Span `"related"` JSON + Test-Mode Trap `file:line` (`FV-C9`)** | Type-dispatched `__al_expect_fail_{i64,u64,f64,bool,bytes}`; suppress value-printing traps inside `effects constant_time`/secret scopes (CWE-209); `"related": [...]` JSON schema with `>= 8 KiB` heap buffer in `DiagFmt` | **`0%`** release `-O2/-O3` overhead; **`0`** CWE-209 secret leaks; lossless JSON multi-span diagnostics |
| **P1-0** | **Prerequisite: Real CFG+SSA `SemIR`/`AL-MIR` Wired Into Real Codegen (`FV-C3`)** | Upgrade `compiler/semir/` with `if`/`switch`/`for`/`while`/`break`/`continue`/`guard`/`do-catch` CFG lowering, `opPhi`, wrapping/bitwise/`icmp`/`select`/`slice` ops, parallel `originToks[]` slab, dynamic capacity (`>128`, fail-closed), and wire real LLVM/TPDE/C11 emitters to consume `AL-MIR` | **100%** control-flow lowering (zero silent `0xFFFF_FFFF` drops); single IR verified AND compiled (`0` semantic skew) |
| **P1-1** | **Unified `AlCertKernel` (Verified Axiom Table + Full SSA `BV_TNUM_CHAIN`) + Certificate-Corruption Fuzzer (`FV-C2`)** | New `compiler/tcb/al_cert.al` (`<400L`, `@budget(0, 0)`) with `<=32` separately SMT-verified EUF axioms (checked overflow/div0 side-conditions) + full SSA `BV_TNUM_CHAIN`; document `TCB = AlCertKernel + MinimalVCG`; add Suite 7 fault-injection to `test_formal_diff.sh` | **`<5 µs`** per cert check; **`100%`** rejection of 1-bit/1-word mutated certs (`0` false `.proven`) |
| **P1-2** | **Sound ELINA Octagon `∇_T` + `Tnum` Reduced Product on `AL-MIR` Loops (`FV-C4`, gated on `P1-0`)** | Add `compiler/semir/verify_octagon.al` with no-wrap `+%`/`-%` checks, `0 <= count <= 2^62` guard, Place-Tree/Origin-Mask `inout` havoc, `Tnum` reduced product (`& mask`), and ELINA block decomposition | **`<50 µs/loop`** (`0` allocs); eliminates **`>80%`** of manual `invariant i <= n` annotations across `std/` |
| **P1-3** | **3-Way Soundness & Backend-Equivalence Differential Fuzzer (`FV-C11`)** | New `scripts/test_verifier_soundness_fuzz.sh`: `200+` randomized `al` programs verified by `al verify` and executed 3 ways (`-O0`, `-O3`, C11 `-Wpedantic -fsanitize=address,undefined` + `--check-leaks`) | Runs in **`<20 s`** in CI; catches prover unsoundness, `-O3` UB trap deletion, C11 drift, and heap leaks automatically |
| **P2-1** | **Proof-Producing E-Graph (`EufExplainKernel`) + Unified `depIfaceHash` Proof Cache + Prophetic `old(x)` (`FV-C2`, `FV-C8`)** | Extend `std/compiler/egraph.al` with Flatt et al. `explain` over the `<=32` verified axiom table; bind proof cache to canonical `CH-10` `depIfaceHash` (`pub` sigs + full layouts incl. `private` fields of `pub struct`s + generic/`@inline(always)` bodies + `static let` + `effects` + `Target.arch`); enable prophetic `old(x)` gated on Place-Tree + 64-bit Origin-Mask | Bitwise/modular identities closed in **`<50 µs`**; **`0`** stale `.proven` cache hits; sound zero-separation-logic `inout` postconditions |
| **P2-2** | **Minimized Concrete Counterexamples + Semver-Safe `wp(body, Q)` `--suggest-specs` Fix-Its (`FV-C7`)** | Upgrade `witness_report.al` to shrink `ModelEvalKernel`-checked SAT models and emit `wp(body, Q)` quick-fixes (`guard` for `pub` APIs, `requires` for `private` helpers) | Concrete counterexample on **`>90%`** of failing numeric/bounds VCs in **`<2 ms`**; **`0`** silent `pub` semver breaks |
| **P2-3** | **Layered Proof-Carrying Compilation (`al build --certify` — `FV-C1`)** | Tier A source `.alcert` bundle (`<256 B/VC`) + Tier B `QF_BV64` + Alive2-style `poison`/`nsw`/`nuw` TV (fail-closed `UNKNOWN`) + Tier C block-level `AL-MIR ⊑ ARM64` for single-pass TPDE & symbol-scoped `PostRaCtCert` (`.al_ct_syms` + `___chkstk_darwin` stack budgets) for LLVM `-O3` | Honest, fail-closed end-to-end certification per backend; **`0`** 8-bit down-sampling lies; **`<10 ms`** source `.alcert` re-verification |

---

## 5. Summary Comparison: Where This Places `al`

Executing P0 → P2 (with honest `P1-0` `AL-MIR` and Place-Tree prerequisites) positions `al` in an **unoccupied quadrant** of programming-language and formal-verification engineering:
- **Speed of a C/Zig compiler** (`~0.87 ms/file` verify, `~2.4 s` full self-host, `0%` release overhead — vs. `1–60 s/file` for Verus/F\*/Creusot/Dafny);
- **Explicit, minimal, DDC-verified trust base** (`<1,500`-LOC C11-seed-safe `AlCertKernel` + audited `MinimalVCG` — vs. `450k`-LOC uncertified Z3 TCB in Verus/F\*/Dafny);
- **Deterministic hybrid automation** (ELINA Octagon `∇_T` + `Tnum` reduced product + verified-axiom `EGraph` + `6.6 µs` `SmtWorkspace` — eliminating the SMT butterfly effect);
- **Developer experience surpassing `rustc` & Blood** (multi-span `"related"` JSON borrow errors, minimized `ModelEvalKernel` counterexamples, CT-safe typed `expect(a == b)` diffs, and semver-safe `wp(body, Q)` proof-repair fix-its).

---

## 6. Round-1 Adversarial Challenge Rebuttal & Closure Matrix (`thread-13` `FV-C1..FV-C11`)

All `11` findings in `/Users/gc/Developer/al/docs/research/challenge_formal_verification_dx.md` were independently verified against the live codebase (`compiler/semir/{lower_ast,inst,pipeline}.al`, `compiler/verify/ast_walk.al`, `std/formal/{arm64_lift,llvm_ir_lift}.al`) and are **CLOSED** in this revision:

| ID | Severity | Disposition | Exact Closure Incorporated Above |
| :--- | :---: | :--- | :--- |
| **FV-C1** | **P0** | **Accepted & Closed** | Replaced over-broad LLVM `-O3` `Arm64Lift` claim with honest 3-tier `P2-3` scoping: Tier A source `.alcert` + Tier B `QF_BV64` + Alive2-style `poison`/`nsw`/`nuw` TV (fail-closed `UNKNOWN`, zero 8-bit sampling) + Tier C block-level `AL-MIR ⊑ ARM64` specifically for single-pass TPDE & symbol-scoped `PostRaCtCert` (`.al_ct_syms`) for LLVM `-O3`. |
| **FV-C2** | **P0** | **Accepted & Closed** | Explicit `TCB = AlCertKernel + MinimalVCG` accounting; `EUF_EXPLAIN` restricted to `<=32` separately SMT-verified axioms with overflow/div0 side-conditions; `BV_TNUM_BOUND` upgraded to full SSA-chain `BV_TNUM_CHAIN` back to inputs. |
| **FV-C3** | **P0** | **Accepted & Closed** | Documented current `SemIR` prototype gaps in Pass 1.3 and added explicit prerequisite **`P1-0` (Real CFG+SSA `AL-MIR` + `opPhi` + parallel `originToks[]` + dynamic capacity wired into real LLVM/TPDE/C11 codegen)** gating `P1-2` (`verify_octagon.al`). |
| **FV-C4** | **P0** | **Accepted & Closed** | Added all 5 transfer soundness rules in Pass 3.1/3.2B: no-wrap proof before linear `+%`/`-%`, `0 <= count <= 2^62` domain guard, Place-Tree/Origin-Mask `inout` havoc, `Tnum` reduced product (`& mask`), and ELINA block decomposition with realistic `<50 µs/loop` target. |
| **FV-C5** | **P0** | **Accepted & Closed** | Bound `compiler/tcb/` (`P0-2`) to strict **C11-Seed-Safe Subset** (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`, unsigned wrap, `W0207` + bit-exact `seed/verify_ddc.sh`) with thin `@inline(always)` `std/formal/` delegation facades. |
| **FV-C6** | **P1** | **Accepted & Closed** | Upgraded `AstExprWalk` to fail-closed `overflow: inout bool` + non-tail/guard traversal, and replaced grep script with runtime 56-`AstKind` synthetic-node meta-test (`compiler/tests/ast_completeness_test.al`) driving `AstExprWalk`, `C11StmtEmit` (`E0900`), `Ownership`, `SwitchExhaust`, and `SemEffectCheck`. |
| **FV-C7** | **P1** | **Accepted & Closed** | Corrected mathematical basis of `--suggest-specs` (`P2-2`) from inverted Farkas dual to **backward `wp(body, Q)` + SAT counterexample filtering**, emitting runtime `guard` suggestions for `pub` APIs and `requires` for `private` helpers. |
| **FV-C8** | **P1** | **Accepted & Closed (with Wave 11A note)** | Bound proof-receipt cache keys to unified `depIfaceHash` (`pub` sigs + layouts + `static let` + transitive `effects` + `Target.arch`). Noted that Wave 11A already closed immediate Round-6 `1A`/`1C`/`1G`/`1I` holes (fixtures `219..226`), while formally gating prophetic `old(x)` (`P2-1`) on full Place-Tree + 64-bit Origin-Mask exclusivity. |
| **FV-C9** | **P1** | **Accepted & Closed** | Specified type-dispatched `__al_expect_fail_{i64,u64,f64,bool,bytes}`, strict CWE-209 exclusion from `effects constant_time`/secret scopes, and `"related": [...]` JSON schema with `>= 8 KiB` heap buffer (`P0-3`). |
| **FV-C10** | **P2** | **Accepted & Closed** | Coupled `W0206` to unified `SemEffectCheck`'s top-down `inCtScope` tracking (harmonized with `thread-20`'s `EffectLattice` split) so inner `DIT` is only suppressed when all callers are proven inside `DIT = 1` (or split internal/public entrypoints). |
| **FV-C11** | **P2** | **Accepted & Closed** | Upgraded `test_verifier_soundness_fuzz.sh` (`P1-3`) to mandatory 3-way execution (`al build -O0`, `al build -O3`, `al emit-c` + `clang -std=c11 -Wpedantic -fsanitize=address,undefined` + `--check-leaks`) asserting exact exit-code parity and `0` findings. |
