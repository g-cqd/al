# Architecture Decision Record: Correctness-by-Design Factorization Across `al` (`std/formal/`, `compiler/`, and `std/`)

- **Status:** Proposed
- **Scope:** Full `al` repository (`481` `std/` modules across `26` domains + `242` production `compiler/` modules = `723` `.al` modules at `HEAD = e3383fbe`).
- **Context:** Rounds 3–5 adversarial audits of `compiler/` and `std/formal/` uncovered 25+ soundness, proof-forgery, memory-safety, and performance defects. Almost every defect traced back to **eight recurring structural patterns** rather than isolated bugs. This ADR defines the codebase-wide factorization needed to make those bug classes *unrepresentable by construction* and eliminate duplicated infrastructure across `compiler/` and `std/`.

---

## 1. Evidence Summary (Why Refactor Now?)

Static and dynamic analysis across all `723` production `.al` modules shows eight structural fault lines:

| Structural Fault Line | Measured Footprint (`std/` + `compiler/`) | Confirmed Failure Modes Already Observed |
| :--- | :--- | :--- |
| **1. Unsealed `bool`/`u32` proof verdicts** | `33` files (`50` fns) returning `bool` + `39` files (`62` fns) returning `u32` from `check`/`verify`/`prove`/`solve` | `Tactics.omega` proves false inequalities (`!checkLia` turns budget/overflow into `PROVEN`); `CdclEngine.loadCnf` returns `0` (UNSAT) on full buffer; `SpecVerifier` returns `0 errors` on bailed-out loops; `WeakMemoryChecker` silently drops executions |
| **2. Disconnected / split-brain proof kernels** | `compiler/verify/` duplicates `std/formal/` (`diff_graph.al`, `rup_checker.al` vs `rup.al`, `cert_tv.al` vs `llvm_ir_lift.al`, `cert_arm64.al` vs `arm64_lift.al`) | `MlttKernel.reflectLrat` proves `0 == 1` & `⊥` via unrelated CNF; `CertTv` samples `512` points + calls unrelated `XorInvolution` to print `RUP = 1` on `x/513 == x/514`; `Octagon.proveSum` returns unreplayable `0`-length witness |
| **3. Silent fixed-buffer truncation & stale scratch** | `87` files (`149` `if pos < buf.count` silent skips) + `38` files (`56` hand-rolled `putSlice`/`pushByte`/`writeU64` emitters) | `QfBvBlaster.pushLit` drops clauses (UNSAT → SAT); `SmtSolver` drops `depth > 64` `and`s; `SmtBlastDag` drops Ackermann entries; `LratChecker` reads stale `offsets` tail; `FingerprintSet` overwrites slot `0`; `parse_mod.al` silently drops the 1025th `test` |
| **4. Wrapping arithmetic (`+%`, `-%`, `*%`) in math/proof code** | `543` files (`13,867` wrapping ops across `std/` + `compiler/`, zero boundary between modular BV ops and exact `ℤ`/`ℚ` math) | `SimplexLra.initTableau` & `Rational.cmp` wrap `i64` (SAT on infeasible `10^12 x <= 0`, `0.333 > 0.666`); `SpecVerifier.checkRelationalEnsures` wraps `i64`; `IeeeFp.soundRoundErrorFloor` wraps `u64.max` → `0` |
| **5. Untyped `Span<u32>` state bags & 512B `%al_obj` ABI** | `311` files (`1,495` `Span<u32/usize/u64>(stack: N)` state bags) + `151` `%al_obj` params in `h2_connection.ll` alone | Fragile untyped `meta[0..7]` / `st[0..5]` indexing; `32×` RAM/cache bloat on `Span<Pair>` (`512B` stride vs `16B`); `Pair` args passed via 512B stack copies instead of ARM64 registers |
| **6. Divergent dual pipelines & ad-hoc lifters/parsers** | `LlvmRender` (`emit-llvm`) vs `DriverCapiDecl` (`build`); `CertTv` vs `LlvmIrLift`; `CertArm64` vs `Arm64Lift`; `49` files hand-rolling ASCII/hex parsing; `27` files (`49` helpers) duplicating `std/core/endian.al` | `al emit-llvm` emits **0** `Span` bounds checks (`case 24` ignores `aux`); `LlvmIrLift` strips `nuw`/`nsw` & drops `-` (`-1 == +1`); `Arm64Lift` certifies `+4096` as `+1`, `BRK #0` as `NOP`, `SP` as `0`; `SmtParser` allows OOB `extract` reading adjacent variables; `SmtDag` truncates `>128`-bit hex |
| **7. Ad-hoc per-construct ownership/verifier walkers** | Separate case-lists in `OwnershipStack`, `OwnershipLinear`, `SpecVerifier`, `InvariantVerifier`, `ProtocolAxiomVerifier` | Missing one AST node kind (`switch`, `do/catch`, `member`, `while`, `extend`, computed `var`) repeatedly reopened UAR, immutable-`Span`, `Releasable` double-free, and false-`ensures` holes across Rounds 3–5 |
| **8. Fragmented raw memory & slab allocation** | `41` `std/` files (`152` sites) calling `UnsafeRawBuffer.alloc/free` directly; `31` files (`147` sites) allocating raw `Span<T>(heap:)` scratch per call | `SmtSolver.checkScript` allocates `13+ MiB` (`16` `calloc`/`free`s) per trivial query; `LlvmAstLower.emitModule` zeroes `42 MiB` per compiler build; duplicated manual free-lists across `std/ui`, `std/http/server`, `std/graphics` |

---

## 2. Pillar 1 — Proof Checking & Verification TCB (`std/formal/` + `compiler/verify/`)

### 2.1 LCF-Style Sealed TCB vs. Untrusted Engines
Separate **proof search** from **proof acceptance** with a strict module boundary:

```text
std/formal/
├── core/
│   ├── verdict.al          # ProofVerdict, UnknownReason, InsertStatus (bans bool verdicts)
│   ├── checked_math.al     # CheckedI64, CheckedU64, CheckedRational (i128), BigBits
│   ├── checked_buf.al      # CheckedWriter<T> (poison latch), MonotonicClauseArena, FixedHashSet
│   └── smt_ir.al           # Construction-time sort/width-checked TypedSmtDag
├── tcb/                    # < 1,000 LOC total — ONLY modules allowed to mint ProofVerdict.proven
│   ├── rup_lrat_kernel.al  # Pure RUP / LRAT / RAT checker (replaces BOTH std/formal/rup+lrat & compiler/verify/rup_checker+sat_rup!)
│   ├── farkas_kernel.al    # Exact i128 rational dual vector checker (y >= 0, y^T A = 0, y^T b < 0)
│   ├── diff_path_kernel.al # Exact negative-cycle + Miné tightening witness replayer
│   ├── model_eval.al       # Concrete zero-trust SAT model evaluator (CNF, QF_BV, QF_LIA, QF_LRA)
│   └── mltt_kernel.al      # Dependent type kernel with IN-KERNEL propTy -> CNF reification
├── lifters/                # Single source of truth (retires compiler/verify/cert_tv.al & cert_arm64.al!)
│   ├── llvm_ir_lift.al     # Alive2 (value, poison) pair semantics, signed literals, width checks
│   └── arm64_lift.al       # Exhaustive table-driven (mask, match, sf, sh, spRule) fail-closed decoder
└── engines/                # Untrusted search — MUST pass through tcb/ before returning proven/refuted
    ├── cdcl.al, simplex_lra.al, octagon.al, diff_graph.al (sharing CSR+SPFA!), euf.al, smt_solver.al, ic3.al, tactics.al, weak_memory.al
```

### 2.2 Concrete Guarantees Enforced by This Split
1. **No `bool` proof results:** Every solver/tactic/verifier returns `ProofVerdict` (`proven(CertId)` | `refuted(ModelId)` | `unknown(UnknownReason)`). `Tactics.omega` becomes a 5-line wrapper: run `SimplexLra` → if dual vector returned, verify in `FarkasKernel` → return `.proven` *only* if `FarkasKernel` accepts; any timeout, pivot cap, B&B cap, or overflow returns `.unknown(...)`.
2. **Self-checking SAT/UNSAT postcondition:**
   - Every `.refuted` / `SAT` verdict from `CdclEngine`, `SimplexLra`, `DiffGraph`, or `SmtSolver` is validated by `ModelEvalKernel(originalInput, model)` before returning. A dropped clause (`QfBvBlaster`, `SmtSolver` `depth > 64`), wrapped product (`10^12 * x <= 0`), or contradictory box (`10 <= x <= 5`) is **caught immediately inside the engine** and downgraded to `.unknown(.internalCheckFailed)` instead of leaking a bogus `SAT`.
   - Every `.proven` / `UNSAT` verdict is replayed by `RupLratKernel` / `FarkasKernel` / `DiffPathKernel`.
3. **One TCB shared by `compiler/verify/` and `std/formal/`:**
   - Retire `compiler/verify/diff_graph.al` (`489L`), `compiler/verify/rup_checker.al` (`346L`), `compiler/verify/sat_rup.al` (`251L`), `compiler/verify/cert_tv.al` (`485L`), and `compiler/verify/cert_arm64.al` (`225L`) — **`~1,800` lines of duplicated, drift-prone verification code eliminated** by importing `std/formal/{tcb,lifters}` directly.
   - `al cert-llvm` and `al cert-arm64` run through the exact same Alive2 `(value, poison)` `LlvmIrLift` and table-driven `Arm64Lift` backed by `SmtSolver` + `RupLratKernel`.
4. **Weak-memory & IC3 soundness:**
   - `WeakMemoryAxioms`: wire `hb` strictly to fence events (`hb[relFence -> r]`, `hb[w -> acqFence]`, `hb[relFence -> acqFence]`), add RMW release-sequence traversal, and return `ExploreVerdict.truncated` whenever any exploration cap (`CO`, `RF`, writes/loc, reads) is hit.
   - `Ic3Solver`: partition auxiliary Tseitin variables cleanly from `1..numLatches` before `appendPrimedCnf` so `badCnf` aux variables never collide with `transCnf`.
5. **E-Graph (`std/compiler/egraph.al`):** Add canonical worklist congruence-closure rebuild after `merge` (`x == y ⇒ f(x, c) == f(y, c)`) and symmetric LHS/RHS algebraic rewrite rules (`0 + x`, `1 * x`, `2 * x`).

---

## 3. Pillar 2 — Compiler Architecture & Codegen Factorization (`compiler/`)

### 3.1 Single-Source Checked-GEP & IR Lowering (`LlvmRender` ≡ `DriverCapiDecl`)
- **Problem:** `LlvmRender` (`al emit-llvm`) and `DriverCapiDecl` (`al build`) independently lower binary IR opcodes, causing `al emit-llvm` to silently drop all `Span` bounds checks (`case 24` ignores `aux`) and materialize `4,674` redundant `add iN 0, K` instructions.
- **Factorization:** Extract a single shared **`IrBoundsPass`** (`compiler/emit/ir_bounds_pass.al`) that runs over binary IR *before* backend emission:
  - Computes `LlvmPco.computeBoundsPlan` (widening the `1024`-insn cap dynamically so large functions don't lose coalescing).
  - Rewrites every un-elided checked GEP (`aux != 0`) into explicit `icmp ult` + cold trap BB in the IR itself.
  - Both `LlvmRender` and `DriverCapiDecl` become thin, mechanical 1:1 emitters — making divergence between `al emit-llvm` and `al build` impossible.
  - Cache `(ptr, len)` SSA values per immutable `Span` in `LlvmBuilder` (eliminating `~25,000` of the `34,064` `extractvalue %al_span` lines in `compiler.ll`).

### 3.2 Compact Register Struct Parameters & Packed `Span<Struct>` Stride
- **Problem:** Return values already use `%al_reg1..4`, yet struct parameters and `Span<Struct>` arrays still use 512-byte `%al_obj = [64 x i64]` (`32×` RAM/cache bloat on `Span<Pair>`, `151` `%al_obj` params in `h2_connection.ll`, and the main reason `311` files use untyped `Span<u32>` state bags instead of real structs!).
- **Factorization:**
  1. Lower `1..4`-word value struct parameters to `%al_reg1..4` (matching the return ABI; native ARM64 `x0..x7` / x86-64 register passing).
  2. Specialize `Span<Struct>` allocation (`HeapBuf__alloc_sized(count, words * 8)`) and GEP stride (`[W x i64]`) instead of `512B` `%al_obj`.
  3. **Follow-on win:** Replace untyped `meta: inout Span<usize>` / `st: inout Span<u32>` state bags across `std/formal/` and `compiler/` with small typed structs passed `inout` — turning index typos into compile-time type errors with zero runtime overhead.

### 3.3 Unified Generic AST Dataflow Walkers (Eliminate Per-Construct Bypass Whack-a-Mole)
- **Problem:** Rounds 3–5 proved that duplicating AST-kind switches across `OwnershipStack`, `OwnershipLinear`, `OwnershipStmts`, `SpecVerifier`, `InvariantVerifier`, `ProtocolAxiomVerifier`, and `ActorProtoCheck` always misses edge constructs (`switch`, `do/catch`, `while`, `member`, `extend`, computed `var`, 0-param protocol methods).
- **Factorization:**
  1. **Unified `AstExprWalk` & `CfgJoin` (`compiler/verify/ast_walk.al`):** One exhaustive expression-taint visitor parameterized by a 2-bit lattice (`stackBacked`, `immutableSpan`, `secretTaint`) covering *every* `AstKind` (`ident`, `member`, `index`, `slice`, `ternary`, `switch`, `doCatch`, `call`, `structLiteral`, `tupleLiteral`), failing closed on any unknown node kind.
  2. **Unified `mustExit` vs `mayExit` + `joinEnvs` in `SpecVerifier`:** Shared across `if`, `guard`, `switch`, `do/catch`, and loops so no control-flow construct can ever drop branch mutations or treat `mayReturn` as `mustReturn`.
  3. **First-class `AstKind.unsafeBlock`:** Preserve `unsafe { ... }` in the AST instead of discarding it in `parse_stmt.al`/`parse_expr.al`, enforcing `*T` deref/index/cast/`.rawPtr` inside `unsafe` and requiring `effects unsafe` in `proven mod`.
  4. **Poison-latched parser decl list (`parse_mod.al`):** Route `use`, `test`, `suite`, and all decls through one `pushDeclChecked` helper so no declaration can ever be silently dropped past any cap.
  5. **RAII unification:** Register both `Releasable` structs and `Span<T>(heap:)` through one `LlvmRaii.registerSlotBinding` hook shared by `let`, `let = switch`, `let = do-catch`, and `C11` lowering, with a unified `var` self-assignment guard (`if &lhs != &rhs`).

### 3.4 Compiler Driver & Verification Performance Factorization
- **Per-worker reusable scratch pools (`al_fe_par.al`, `al_par.al`, `llvm_ast.al`):** Allocate one `(ir, cpool, astScratch)` workspace per worker thread instead of `222 × 192 KiB` (`42 MiB`) of `calloc`/`free` per build; scale worker cap from hardcoded `8` to `min(hw.ncpu, 16)`.
- **Hash-indexed `OwnershipEnv`:** Replace `O(N)` linear scan in `OwnershipEnv.find` with an open-addressed 64-slot table (eliminating the dominant hotspot in `al check` / `al verify`).

---

## 4. Pillar 3 — Standard Library-Wide Factorization (`std/`, All 26 Domains)

### 4.1 One Poison-Latched `ByteWriter` / `OutputRawSpan` (Retire `38` Hand-Rolled Byte Writers)
- **Current state:** `38` files (`10` in `compiler/emit/`, plus `std/formal/smt_buf.al`, `std/encoding/binary/writer.al`, `std/tools/{pkg_lock,pkg_sbom}.al`, `std/bench/report.al`, `compiler/lint/diag_fmt.al`, `compiler/verify/witness_report.al`) each reimplement `putByte`, `putSlice`, `putU64`, and manual `if pos < buf.count` checks.
- **Factorization:** Elevate `OutputRawSpan` (`std/collections/output_span.al`) + a thin `CheckedWriter<T>` adapter with:
  - Sticky `overflowed: bool` poison latch (`checkOk() -> bool`).
  - Hoisted bulk-write helpers (`appendSlice`, `appendDecimalU64`, `appendDecimalI64`, `appendHexU64`, `appendBE32/64`, `appendLE32/64`) that do **one** capacity check per batch instead of per-byte `b.hs` traps (cutting hundreds of surviving bounds branches in `al_cli.o`!).
  - Retire `smt_buf.al` and duplicate helpers across `std/tools/`, `std/bench/`, `compiler/emit/`, `compiler/lint/`, and `compiler/verify/`.

### 4.2 Consolidate Binary Endian Codecs (`std/core/endian.al` + `std/encoding/scalar_codec.al`)
- **Current state:** `27` files (`49` private helpers across `std/crypto/`, `std/ml/`, `std/http/`, `std/net/`, `std/encoding/`, `std/graphics/font/sfnt_tables.al`, `compiler/`) hand-roll `readBe31`, `readU32LE`, `loadLe64`, `putU32BE`, etc.
- **Factorization:** Make `std/core/endian.al` (adding `loadBE24`, `storeBE24`, `loadBE31`, `loadLE16/32/64`, `storeLE16/32/64`, `storeBE16/32/64`, plus `f32`/`f64` bit-cast helpers) + `std/encoding/scalar_codec.al` the single canonical binary wire layer across `std/{crypto,ml,http,net,encoding,graphics}` and `compiler/`.

### 4.3 Canonical Checked ASCII/Number Parsing & Formatting (`std/text/ascii_num.al`)
- **Current state:** `49` files (`25` `std/`, `24` `compiler/`) hand-roll `'0'..'9'` and hex parsing loops, directly causing sign-drop bugs (`LlvmIrLift.parseDec`) and silent truncation (`SmtDag.parseBitLiteral`).
- **Factorization:** Provide one zero-alloc, overflow-checked `std/text/ascii_num.al`:
  - `parseU64Checked(_ s: Span<u8>, from: usize, end: usize) -> ParsedU64` (returns `valid`, `overflowed`, `value`, `nextPos`).
  - `parseI64Checked` (handles `'-'`, `i64.min` without UB, rejects garbage).
  - `parseHexLimbs` (arbitrary-width 64-bit limbs for `SmtDag` & `BigInt` — zero 128-bit truncation).
  - `formatU64` / `formatI64` / `formatHex` into `OutputRawSpan`.

### 4.4 Consolidate Raw Slab / Handle Storage onto `Box<T>`, `ObjectPool<T>`, and `ScratchArena`
- **Current state:** `41` `std/` files (`152` sites) invoke `UnsafeRawBuffer.alloc/free` directly; `SmtSolver` and `CdclEngine` perform `16` heap `calloc`/`free`s (`13+ MiB`) per call.
- **Factorization:**
  - Add a reusable linear `ScratchArena` (`std/core/arena.al` or `std/core/scratch_arena.al`) for `SmtSolver`, `CdclEngine`, and compiler workers (1 allocation reused across queries, `reset()` in `O(1)`).
  - Migrate manual slab/handle pools in `std/http/server/{conn_slab,buffer_pool}.al`, `std/ui/core/{arena,concentric}.al`, and `std/graphics/font/font_scratch.al` onto `ObjectPool<T>` / `Box<T>`.
  - Keep `UnsafeRawBuffer.{alloc,free,realloc}` confined strictly to `std/core/` and `std/collections/` low-level containers.

### 4.5 Constant-Time & Cryptographic Hygiene (`std/crypto/` + `al cert-ct`)
- Replace variable-latency `% lanes` (`udiv`) on secret `pseudo` in `std/crypto/argon2.al:219` with power-of-two mask / Barrett-Lemire multiply-high.
- Support function-scoped or object-split `al cert-ct` (`@ct_kernel` section or symbol list) so CT crypto cores (`X25519`, `ChaCha20`, `Poly1305`, `AES128GCM`, `MLKEM`, `Argon2`) achieve a **`0`-violation** CI `cert-ct` gate without false positives from public wrapper/router functions.

---

## 5. Pillar 4 — Earlier-Stage Correctness Gates (Prevent Regressions Automatically)

| Gate | Stage | What It Catches Automatically |
| :--- | :--- | :--- |
| **`al lint` proof-safety rules** | Edit / pre-commit | Flags raw `+%`/`-%`/`*%` inside `std/formal/` & `compiler/verify/` (outside `@modular_arith` BV modules), flags `bool` returns on `prove*`/`verify*` TCB APIs, flags `if pos < buf.count` silent-drop writers |
| **Mandatory TCB self-checks** | Runtime inside every solver | Every `SAT` model passes `ModelEvalKernel`; every `UNSAT` verdict passes `RupLratKernel` / `FarkasKernel` / `DiffPathKernel` |
| **Soundness negative suite (`al_tests/soundness/`)** | `scripts/gate.sh` | Permanent regression tests for all 15 `std/formal/` exploits + Round 3–5 `SpecVerifier` / `Ownership` / `RAII` / `emit-llvm` / `CertTv` / `parse_mod` repros |
| **Differential formal fuzzer (`scripts/test_formal_diff.sh`)** | CI / nightly | Randomized differential tests for `QF_BV` (incl. `bvsdiv/0`, `extract`, `>128b`), `QF_LIA`/`QF_LRA` (incl. large coefficients & contradictory boxes), `LlvmIrLift` (`nuw`/`nsw`/signed), `Arm64Lift` (real assembled instructions), and `WeakMemoryChecker` |
| **Unified `al check` / `al test` invariants** | Every `al test` run | Run `InvariantVerifier` & `ProtocolAxiomVerifier` (including 0-param methods) under `al check` / `al test`, not only `al verify` |

---

## 6. Phased Execution Roadmap

| Phase | Track | Deliverables & Measurable Outcome |
| :--- | :--- | :--- |
| **Phase A (P0 Soundness & TCB Foundation)** | `std/formal/core/` + `std/formal/tcb/` + `compiler/verify/` | Ship `ProofVerdict`, `CheckedI64`/`CheckedRational`, `CheckedWriter<T>` (poison latch), `ModelEvalKernel`, `FarkasKernel`; close all 15 `std/formal/` findings + `SpecVerifier.evalSwitchStmtReturn`, `LlvmRender` checked GEP, `OwnershipStack` `w.sp`/helper, `parse_mod` `use`/`test` cap, `let s: Span = switch` RAII |
| **Phase B (Single-Source Lifters & Deduplication)** | `std/formal/lifters/` + `compiler/verify/` | Upgrade `LlvmIrLift` (Alive2 `(value, poison)`, signed constants) & `Arm64Lift` (table-driven `sf`/`sh`/`SP`/`rd==31`); retire duplicate `compiler/verify/{cert_tv,cert_arm64,diff_graph,rup_checker,sat_rup}.al` (`-1,800` LOC); share `Octagon` CSR+SPFA in `DiffGraph`; add `EGraph` congruence closure |
| **Phase C (Compiler ABI & Shared Dataflow)** | `compiler/emit/` + `compiler/verify/` | Compact `%al_reg1..4` struct param ABI + packed `Span<Struct>` stride (`32×` less RAM on `Span<Pair>`); single `IrBoundsPass` + cached `Span` `(ptr, len)` SSA; `AstKind.unsafeBlock`; generic `AstExprWalk` taint lattice; per-worker scratch pools + `hw.ncpu` scaling |
| **Phase D (Stdlib Consolidation & CI Gates)** | `std/{core,text,encoding,crypto,formal,tools,ui,http}/` + `scripts/` | Consolidate `38` byte writers → `OutputRawSpan`/`CheckedWriter`, `27` endian helpers → `std/core/endian.al`, `49` digit parsers → `std/text/ascii_num.al`; migrate `std/formal/` & `compiler/` state bags from `Span<u32>` to typed structs; wire `ScratchArena`, `Argon2` CT mod, `al lint` proof-safety rules, and `scripts/test_formal_diff.sh` |
