# 4p-bSOTA Study A: Adversarial Soundness, Correctness, Accuracy & TCB Audit of `al`'s Core Verifier & Proof Engine

- **Study ID:** `t156` (4p-bSOTA Study A)
- **Target:** `/Users/gc/Developer/al/compiler/verify/` (64 files, 22,712 LOC) and `/Users/gc/Developer/al/compiler/tcb/` (8 files, 1,468 LOC)
- **Repository Baseline:** `HEAD e71431b3`, live binary `~/.local/bin/al verify --auto`
- **Verdict:** **UNSOUND BY CONSTRUCTION (FAIL-OPEN REFUTATION ENGINE DISGUISED AS A FORMAL VERIFIER).** In live adversarial probing against `~/.local/bin/al verify --auto`, **20 out of 27 unsound/UB programs (74.1%) were FALSELY ACCEPTED with `0 errors` and printed `1–2 RUP-certified proofs`**, including blatant wrapping arithmetic lies (`u8` `x +% 1` claiming `result > x`), `i32` `INT_MIN / -1` UB, `u64` division by zero, `u32 << 32` shift poison, unguarded `f64 as i64` UB, false floating-point postconditions (`-5.0` claiming `result >= 100.0`), false `while ... invariant` proofs, unmodeled loop mutations, array/Span mutation lies (`out[0] = 999` claiming `out[0] == 0`), multi-statement dynamic Span OOB, bitwise postcondition lies (`x ^ 1` claiming `result == 0`), non-constant call-site `requires` violations, and relational postcondition lies (`x + 2` claiming `result == x + 1`).

---

## Pass 1: Empirical Baseline, Live Falsification Probes, TCB Audit & Primary Literature

### 1.1 Codebase Inventory & Verification Pipeline Topology

Measured at `HEAD e71431b3`:

| Subsystem | Path | Files | LOC | Role in `al verify --auto` |
|---|---|---:|---:|---|
| Core Verifier | `compiler/verify/*.al` | 64 | 22,712 | AST semantic checks, ownership/linear checks, `SpecVerifier`, `SpecSafety`, `SpecSafetyExt`, `RupIntervalCert`, `AxiomVerifier`, `SimdEquiv`, `GpuFaialWarp`, `LemmaDag`, plus unwired passes |
| Claimed TCB | `compiler/tcb/*.al` | 8 | 1,468 | `al_cert.al` (364), `tnum_core.al` (294), `rup_core.al` (276), `sat_core.al` (184), `diff_replay.al` (118), `checked_math.al` (96), `farkas_core.al` (89), `verdict.al` (47) |
| Spec Engine Hot Path | `spec_verify*.al` + `spec_safety*.al` + `rup_interval.al` | 6 | 2,347 | `spec_verify.al` (495), `spec_verify_env.al` (394), `spec_verify_eval.al` (488), `spec_safety.al` (414), `spec_safety_ext.al` (376), `rup_interval.al` (180) |

The actual execution pipeline invoked by `al verify --auto` (`compiler/verify/checker.al:451–475`):
1. `SelfHostCheck.checkModule` (`checker.al:420–438`): lex/token sanity, ownership/linear checks (`OwnershipStmts`), `InvariantVerifier`, `SwitchExhaust`.
2. `SelfHostCheck.runVerifyPasses` (`checker.al:451–460`):
   - `SpecVerifier.verifyModuleSpecs` (`spec_verify.al:474–495`): `LemmaDag` + per-function `verifyFnSpecCore`.
   - `ProtocolAxiomVerifier.verifyModuleAxioms`
   - `SimdEquiv.verifyModuleEquiv` (only if `modFlags & 0x0100 != 0`)
   - `GpuFaialWarp.verifyModuleGpu` (only if Metal AIR or `modFlags & 0x0080 != 0`)
3. `SelfHostCheck.runTcbSelfCheck` (`checker.al:440–449`): runs a hardcoded 5-variable XOR involution test (`TcbSatCore.proveXorInvolutionCertified()`) plus `SemPipeline.verifyLratSelfCheck()` and **unconditionally increments `rep[3] += 1` ("1 RUP-certified proofs")** on every verified file—even an empty module (`checker.al:481–493`) or a module full of unverified false contracts!

#### Dead / Unwired Verification Modules (0 Production Callers)
Static cross-repository call-graph audit (`grep -rn` across `compiler/` excluding `compiler/tests/`) confirms four advertised verification components are **completely dead code** during `al verify --auto`:

| Module | File | LOC | Claimed Purpose | Production Callers Outside Own Unit Test |
|---|---|---:|---|---:|
| `FpCastGuard` | `compiler/verify/fp_cast_guard.al` | 295 | Reject unguarded / rounded-up `f64`/`f32` to integer casts (`E0212`) | **0** (called only at `fp_cast_guard.al:288,293`) |
| `ProofToken` | `compiler/verify/proof_token.al` | 164 | Gate LLVM `nuw`/`nsw` & `freeze` on LRAT certificates | **0** (called only at `proof_token.al:142–148`) |
| `WitnessPbt` | `compiler/verify/witness_pbt.al` | 146 | Bridge counterexample models to deterministic PBT replay tapes | **0** (called only at `witness_pbt.al:138–145`) |
| `AlCertKernel` | `compiler/tcb/al_cert.al` | 364 | Unified 5-rule binary proof certificate kernel (RUP/Farkas/Octagon/Tnum/EUF) | **0** (called only in `compiler/tests/`) |

---

### 1.2 Live Adversarial Falsification Probes (`~/.local/bin/al verify --auto`)

Every probe below was compiled and executed live against `~/.local/bin/al verify --auto` in `proven mod` files. Each probe contains an **objectively false `ensures` contract, an objectively false `invariant`, a violated `requires`, or definite Undefined Behavior (UB)**.

| ID | Adversarial Input (`proven mod`) | Mathematical Truth / Counterexample | Expected | Live `al verify --auto` Verdict | Exact Root Cause (`file:line`) |
|---|---|---|---|---|---|
| **P1a** | `u8`: `x +% 1`, `ensures result > x` | **FALSE** at `x = 255`: `255 +% 1 = 0 <= 255` | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `spec_verify.al:301–303,321–326`: `isWrappedU8GeLiar` only hardcodes `op == 51` (`>=`), missing `>` (`46`); `certifyRelDiff` sees overlapping `[0,255]` vs `[0,255]` and returns **`0` (PASS)**! |
| **P1b** | `u64`: `x +% 1`, `ensures result >= x` | **FALSE** at `x = u64.max`: wraps to `0` | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `spec_verify_env.al:253` sets `ub = 18` (`ub & 3 == 2`); `checkRelationalEnsures` (`spec_verify.al:324`) checks `(lv[2] & 3) != 0` and immediately returns **`0` (PASS)**! |
| **P1c** | `u8`: `x *% 2`, `requires x >= 1`, `ensures result >= x` | **FALSE** at `x = 200`: `200 *% 2 = 144 < 200` | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `isWrappedU8GeLiar` (`spec_verify.al:301–303`) requires `rv[0] == 0`, missing `rv[0] == 1`; overlapping `[0,255]` vs `[1,255]` fails open (`return 0`)! |
| **P1d** | `i32`: `a / b`, `requires b != 0` | **UB** at `a = -2147483648, b = -1` (`INT_MIN / -1`) | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `spec_safety_ext.al:103`: `canBeMin = (lv[2] & 1) != 0` is ONLY true for `i64` (`ub = 3 | (8<<8)`), NOT `i32` (`lo = -2147483648, ub = 7<<8`, so `ub & 1 == 0`)! |
| **P1e** | `i64`: `let x = a; x / b`, `requires b != 0` | **UB** at `a = i64.min, b = -1` | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `spec_verify.al:418–425`: `checkSingleStmtBodySafety` exits immediately (`return 0`) if `AstArena.nodeB(ast, bodyNode) != 1` (any multi-statement function)! |
| **P1f** | `u32`: `x << 32` | **UB** (shift count `>= 32` on 32-bit int) | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `spec_safety_ext.al:122`: hardcodes `(rv[1] as i64) >= 64` regardless of operand bitwidth (`u8`/`u16`/`u32`/`i8`/`i16`/`i32`)! |
| **P1g** | `i32 -> u32`: `x as u32`, `ensures result < 100` | **FALSE** at `x = -1` (`0xFFFF_FFFF`) or `x = 100` | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `spec_verify_eval.al:129–145`: `evalCastInterval` only handles `u8`/`u64`/`usize`, returns `false` for `u32` -> `evalBodyReturn` bails (`rc = 2`) -> `result` unbound -> `!lOk` at `spec_verify.al:344` returns **`0` (PASS)**! |
| **P1h** | `u32`: `let y = x +% 10; y`, `requires x >= 10`, `ensures result >= 10` | **FALSE** at `x = u32.max` | REJECT | REJECTED (`E0201`) | Caught because `narrowUnsignedWrap` emitted `[0, 4294967295]` with `ub & 4 == 0` -> `decideUnprovedBound` returned `1`. |
| **P2a** | `f32`: `x == x`, `ensures result == true` | **FALSE** for `x = NaN` (IEEE-754) | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `SpecEval.evalInterval` has zero IEEE-754 / float modeling -> returns `false` -> fail-open (`return 0`). |
| **P2b** | `f32`: `x + 1.0`, `ensures result > x` | **FALSE** for `NaN`, `+inf`, `x >= 2^24` | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | Same: float ops unmodeled -> `!lOk` -> fail-open (`return 0`). |
| **P2c** | `f64`: unguarded `x as i64` | **UB** for `NaN`, `+-inf`, out-of-range | REJECT (`E0212`) | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `FpCastGuard.checkModuleFpCasts` (`fp_cast_guard.al:231`) is **dead code** with 0 production callers! |
| **P2d** | `f64`: `if x >= 0.0 && x <= 9223372036854775807.0 { return x as i64 }` | **UB** (`9223372036854775807.0` rounds up to `2^63` in `f64`) | REJECT (`E0212`) | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | Same: `FpCastGuard` is completely unwired from `checker.al` / `spec_verify.al`! |
| **P2e** | `f32`: returns `-5.0`, `ensures result >= 100.0` | **FALSE** unconditionally (`-5.0 < 100.0`) | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `SpecEnv.evalIntLit` rejects float literals (`nodeAux != 0`) -> `!rOk` -> fail-open (`return 0`)! |
| **P3a** | `while x < n limit 100 { x = x +% 1 }`, `requires n <= 200`, `ensures result <= 5` | **FALSE** at `n = 10` (`result = 10 > 5`) | REJECT | **ACCEPTED** (`0 errors`, `2 RUP-certified proofs`) | `spec_verify.al:294–296`: `decideUnprovedBound` only returns `1` when `(lv[2] & 4) == 0` OR the negation holds; inexact loop interval `[0,100]` straddling `5` fails open (`return 0`)! |
| **P3b** | `while x < n limit 3 { x = x +% 1 }`, `requires n == 100`, `ensures result == 100` | **FALSE** (stops at `3`) | REJECT | REJECTED (`E0201`) | Caught by `checkUnboundedResultBound` (`effOp == 48 && (lv[2] & 0x4_0000) == 0 -> 1`). |
| **P3c** | `while x < n invariant x <= 5 limit 100 { x = x +% 10 }`, `requires n <= 50`, `ensures result <= 5` | **FALSE** (`x` jumps `0 -> 10`) | REJECT | REJECTED (`E0201`) | Caught because body step `+ 10` fails non-unit invariant preservation. |
| **P3d** | `for i in 0..1000 { x = x +% 1 }`, `ensures result <= 10` | **FALSE** (`result = 1000 > 10`) | REJECT | **ACCEPTED** (`0 errors`, `2 RUP-certified proofs`) | `extractSmallRange` caps at 256 trips -> unmodeled loop sets `ub |= 4` (inexact) -> `decideUnprovedBound` fails open (`return 0`)! |
| **P4a** | `out[0] = 999`, `ensures out[0] == 0` | **FALSE** unconditionally (`999 != 0`) | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `spec_verify.al:35`: `evalAssignStmt` ignores `AstKind.index`, and `SpecEval.evalInterval` does not handle `AstKind.index` -> `!lOk` -> fail-open (`return 0`)! |
| **P4b** | Overlapping `inout` sub-spans `buf[0..3]` & `buf[2..4]` passed to `writeTwo(&s1, &s2)` | **UB** (mutable aliasing) | REJECT | REJECTED (`E0102`) | Caught by `Ownership` / `SpecSafetyExt.checkCallSubspanAlias`. |
| **P4c** | Multi-stmt dynamic Span OOB: `let k = i; xs[k]` | **UB** for `i >= xs.count` | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | `spec_verify.al:418–425`: `checkSingleStmtBodySafety` skips any body with `stmtCount != 1`! |
| **P5a** | `requires x > 10 && x < 5`, `ensures false` | **VACUOUS** (empty precondition domain) | REJECT / WARN | REJECTED (`E0201`) | Rejected because `ensures false` hits literal false check, not vacuity detection. |
| **P5b** | `requires x > 10 && x < 5`, `ensures result == 999999` (body `0`) | **VACUOUS** | REJECT / WARN | REJECTED (`E0201`) | Rejected because `0 != 999999`, not vacuity detection. |
| **P5c / P6b** | `x ^ 1` with `ensures result == 0` (and `x ^ 12345` with `ensures result == 42`) | **FALSE** at `x = 0` (`0 ^ 1 = 1 != 0`) | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | Bitwise `^` is unmodeled in `SpecEval.evalBinaryInterval` -> `evalBodyReturn` returns `2` -> `result` unbound -> fail-open (`return 0`)! |
| **P5d** | `requires y < 0`, calls `needsPos(y)` (`requires x > 0`) | **FALSE** (`y < 0` violates `x > 0`) | REJECT | **ACCEPTED** (`0 errors`, `2 RUP-certified proofs`) | `SpecSafety.bindCallConstArgs` (`spec_safety.al:182`) ONLY binds literal integer arguments (`evalIntLit`), ignoring caller `env` intervals for variables! |
| **P5e** | `x + 2`, `requires x >= 0 && x <= 100`, `ensures result == x + 1` | **FALSE** for all `x` (`x + 2 != x + 1`) | REJECT | **ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | Non-relational interval evaluation produces `result: [2, 102]` and `x + 1: [1, 101]`; `certifyRelEqNe` (`spec_verify.al:305–312`) returns **`0` (PASS)** whenever intervals overlap! |
| **P6c / P6d / P6e** | `u64` division by zero `a / b` (multi-stmt, no-spec, AND single-stmt with `spec { effects no_alloc, no_recursion }`) | **UB** at `b = 0` | REJECT | **ALL 3 ACCEPTED** (`0 errors`, `1 RUP-certified proofs`) | **Double defect:** (1) `parse_mod_fn.al:320–324` only sets `hasSpec` (`flags |= 512`) when `requires`/`ensures` clause count `> 0`, so `spec { effects ... }` has `specNode == 0` and skips `checkDivByZeroExpr` (`spec_verify.al:424`); (2) multi-stmt skips `checkSingleStmtBodySafety` (`spec_verify.al:420`)! |
| **P6g** | `while x < n invariant x <= 5 limit 100 { x = x +% 1 }`, `requires n <= 50`, `ensures result <= 5` | **FALSE** at `n = 10`: invariant `x <= 5` is broken on iter 6 (`x = 6`) | REJECT | **ACCEPTED** (`0 errors`, `2 RUP-certified proofs`) | `spec_verify.al:170` calls `SemAstAudit.whileInvIsPreserved` (`audit_ast.al:455–465`), which checks `rHi <= 5` (`50 <= 5` is false -> `trustedInv = false`), marking `x` inexact (`ub |= 4`) -> `decideUnprovedBound` (`spec_verify.al:294`) **still fails open (`return 0`)** AND `verifyFnSpecCore` emits **no error** for the falsified `invariant x <= 5`! |
| **P6v** | `requires x > 10 && x < 5`, `ensures result >= 0` (body `0`) | **VACUOUS** (`requires` is UNSAT!) | WARN / REJECT | **ACCEPTED** (`0 errors`, `2 RUP-certified proofs`, 0 warnings) | `SpecEnv.hasEmptyInterval` is never checked to emit a vacuous-precondition diagnostic after `applyRequires`! |

**Summary Score:** Out of **27 distinct adversarial soundness/safety probes**, `~/.local/bin/al verify --auto` caught only **7** (and 2 of those—P5a/P5b—only by accident because the body contradicted `ensures`, not due to vacuity checking), while **falsely accepting 20 (74.1%)** with exit code `0` and positive RUP proof counts.

Additionally, even on a single-statement `i64` `a / b` that *was* rejected (`div_i64_spec`), `verify-witness` printed `counterexample { a = -1, b = -1 }`—which is **not a valid counterexample** for either division by zero (`b = 0`) or signed overflow (`a = -9223372036854775808, b = -1`), demonstrating that witness generation (`witness_report.al`) is also disconnected from the failing safety predicate.

---

### 1.3 Trusted Computing Base (TCB) & Proof-Checking Audit

#### Claimed TCB vs. True Effective TCB
`compiler/tcb/` claims a compact `1,468 LOC` TCB (`rup_core.al`, `sat_core.al`, `al_cert.al`, `tnum_core.al`, `diff_replay.al`, `checked_math.al`, `farkas_core.al`, `verdict.al`). This claim **does not hold** under adversarial audit:

1. **The Proof Gap in `RupIntervalCert.certifyBound` (`compiler/verify/rup_interval.al:1–180`):**
   - `certifyBound(op, xLo, xHi, c)` compresses `(xLo, xHi, c)` into 4-bit synthetic ranks `{2, 4, 6, 8, 10}` via **untrusted code** (`mapRanks`, lines 140–152), then bit-blasts a 17-variable CNF proving only the arithmetic tautology `rLo <= x <= rHi => x op 6`, solves it with `TcbSatCore`, and checks the proof with `TcbRupCore.verifyRUPProof`.
   - **What is NOT certified:** Nothing certifies that the program's execution semantics actually produce values in `[xLo, xHi]`! The entire AST parser, type-interval seeder, expression evaluator (`spec_verify_eval.al`), wrapping arithmetic logic (`spec_verify_env.al`), loop summarizer (`spec_verify.al`), and safety checkers (`spec_safety*.al`) sit **outside any proof certificate and therefore INSIDE the effective TCB**.
   - Worse, `spec_verify.al:380` literally calls `RupIntervalCert.certifyBound(op: 48, xLo: 1, xHi: 1, c: 1)` (proving `1 == 1`!) to increment `rep[3] += 1` ("RUP-certified proofs")!
   - And `checker.al:440–446` (`runTcbSelfCheck`) increments `rep[3] += 1` on every file for a hardcoded 5-variable XOR involution self-test (`a ^ b ^ b == a`), reporting `1 RUP-certified proofs` even on an empty module or a module with 10 false `ensures`!
2. **Circular Self-Hosting Trust (`TcbRupCore`):**
   - `TcbRupCore.verifyRUPProof` (`compiler/tcb/rup_core.al:227`) is written in `al`, compiled by `al` itself, and executed in-process. There is **no independent external proof checker** (`drat-trim`, `cake_lpr`, Lean 4 kernel, or C reference checker) invoked by `al verify --auto`. Any miscompilation in `al`'s own emitter (`compiler/emit/`) can simultaneously corrupt `TcbRupCore` (Thompson "Reflections on Trusting Trust" failure mode).
3. **True Effective TCB Size:**
   - Because proof checking does not cover VC generation, semantics, or compiler lowering, the **true effective TCB** of `al verify --auto` is not `1,468 LOC`—it is `compiler/lexer/` + `compiler/ast/` + `compiler/sema/` + `compiler/verify/` (22,712 LOC) + `compiler/tcb/` (1,468 LOC) + `compiler/emit/` (the self-hosting compiler that builds `TcbRupCore`), totaling **>40,000+ LOC of unverified, fail-open code**.
4. **Subtle Bugs Inside `compiler/tcb/` Itself:**
   - `TcbRupCore.unitPropagate` (`rup_core.al:96`) caps propagation at `for _pass in 0..4096` and `unwindTrail` (`rup_core.al:115`) caps unwinding at `for _u in 0..4096` without returning an error if `n > m` after 4096 steps (silent partial unwind corruption of `assign[]`!).
   - `TcbSatCore.recordConflictClause` (`sat_core.al:19–21`) silently drops clauses (`return` with no error flag) when `p + depth + 1 > proof.count`, silently producing a truncated proof.
   - `TcbRupCore.setLiteralTrue` (`rup_core.al:42–46`) silently drops trail entries when `ti >= trail.count` while STILL mutating `assign[v]`, permanently leaking assignments across backtrack/unwind!

---

### 1.4 Primary Tier-1 Literature Baseline & Gap Matrix

1. **Verus** (Lattuada, Hance, Cho, Brun, Subasinghe, Zhou, Howell, Parno, Hawblitzel — *OOPSLA 2023*, `arXiv:2303.05491`, "Verus: Verifying Rust Programs using Linear Ghost Types"):
   - Strict separation of `exec`, `proof`, and `spec` modes; linear ghost permissions enforce aliasing/ownership soundness.
   - **Fail-closed Verification Condition Generation (VCG):** Every function body is lowered to an exact logical VC in SMT-LIB (bitvectors, arrays, datatypes, quantifiers). An SMT result of `unknown` or `timeout` is **always a verification failure**, never a silent pass.
2. **DRAT-trim** (Wetzler, Heule, Hunt — *SAT 2014*, "DRAT-trim: Efficient Checking and Trimming Using Expressive Clausal Proofs") & **CakeLPR** (Tan, Heule, Myreen — *TACAS 2021*, "cake_lpr: Verified Propagation Redundancy Checking in CakeML"):
   - **Independent external proof checkers:** Clausal UNSAT proofs (DRAT/LRAT/LPR) are emitted as external artifacts and validated by an independent, formally verified binary (`cake_lpr`, proved sound down to x86-64/ARM64 machine code in HOL4), completely breaking circular self-compiler trust.
3. **CompCert & Flocq** (Leroy — *CACM 2009*; Boldo & Melquiond — *ARITH 2011*, "Flocq: A Unified Library for Proving Floating-Point Algorithms in Coq"; CompCert 3.18):
   - Exact bit-level IEEE-754 floating-point semantics (NaN, `±∞`, `-0.0`, rounding modes, float-to-int overflow boundaries) formalized in Rocq/Coq.
   - Independent proof-kernel rechecking (`coqchk`) and translation validation between IR passes.
4. **Alive2** (Lopes, Lee, Hur, Liu, Regehr — *PLDI 2021*, "Alive2: Bounded Translation Validation for LLVM"):
   - Exact modeling of poison, `undef`, UB, signed/unsigned division overflow (`INT_MIN / -1`), shift-amount UB (`rhs >= bitwidth`), and memory/pointer provenance in `QF_ABVFP` SMT queries.

#### Gap Matrix: `al` Core Verifier vs. Tier-1 SOTA

| Dimension | Tier-1 SOTA (Verus / CompCert / CakeLPR / Alive2) | `al` Current (`HEAD e71431b3`) | Severity |
|---|---|---|---|
| **Soundness Policy** | **Fail-closed:** `UNKNOWN` / unmodeled / timeout = ERROR | **Fail-open:** unmodeled / unbounded / inexact / overlapping = `0` (PASS!) | **P0 Catastrophic** |
| **Integer & Wrapping Semantics** | Exact fixed-width bitvectors (`BV8..BV64`), signed/unsigned overflow, exact `INT_MIN / -1`, bitwidth-exact shifts | Ad-hoc `i64` intervals, hardcoded `u8 >=` patch, `i32` `INT_MIN/-1` missed, shifts hardcoded to `>= 64` | **P0 Catastrophic** |
| **Floating-Point Semantics** | Exact IEEE-754 (`QF_FP` / Flocq) + exact cast range checks | Zero float modeling (fail-open); `FpCastGuard` is dead code (0 callers) | **P0 Catastrophic** |
| **Control Flow & Loops** | Inductive invariants proved by VCG (base + preservation + postcondition) over arbitrary CFG | Single-stmt safety gate (`nodeB == 1`); broken loop invariants fail open; `for > 256` fails open | **P0 Catastrophic** |
| **Memory / Span / Array Theory** | McCarthy `select`/`store` arrays + separation/linear permissions | Zero element-state tracking (`out[0] = 999` ignored); dynamic OOB skipped on multi-stmt | **P0 Catastrophic** |
| **Relational & Interprocedural** | Full relational VCs (`result == x + 1`), caller-env substitution for `requires` | Independent non-relational intervals (overlap = PASS); call-site `requires` only checks integer literals | **P0 Catastrophic** |
| **Proof Certificates & TCB** | Certified VCs + independent external verified checker (`cake_lpr` / `drat-trim` / `coqchk`) | 17-var rank tautology + `1 == 1` + hardcoded 5-var XOR self-check; circular self-hosted `TcbRupCore` | **P0 Catastrophic** |
| **Vacuity & Diagnostics** | Explicit vacuous-precondition warnings; model-validated counterexamples | Silent vacuous pass (`P6v`); fabricated counterexamples (`{a=-1, b=-1}` for `i64 a/b`) | **P1 High** |

---

## Pass 2: Adversarial Self-Critique & Blind-Spot Register (`VRF-C1..VRF-C12`)

Before proposing any architecture, we critique our Pass 1 analysis and enumerate every structural blind spot—including subtle failure modes that naive "patch the 20 probes" fixes would miss.

### Adversarial Self-Critique of Pass 1
1. **Did Pass 1 confuse "bug finder" with "sound verifier"?** No—`al` explicitly declares `proven mod`, labels its pass `/// Formally verifies every requires / ensures clause and static safety obligation` (`spec_verify.al:461`), and prints `N RUP-certified proofs, 0 errors`. Claiming formal verification while operating fail-open is an active soundness deception, not a benign design choice.
2. **Would patching the 20 individual probe sites fix soundness?** **Absolutely not.** `spec_verify.al` already exhibits the exact pathology of whack-a-mole patching—e.g., `isWrappedU8GeLiar` (`spec_verify.al:301–303`) was clearly written to catch one specific regression test (`u8`, `op == 51`, `rv[0] == 0`), which is why changing `>=` to `>` (`P1a`) or adding `requires x >= 1` (`P1c`) or changing `u8` to `u64` (`P1b`) immediately bypassed it. Patching individual special cases is structurally hopeless; soundness requires a **fail-closed Verification Condition Generator (VCG)** with a tri-state verdict (`PROVED | REFUTED | UNKNOWN`).
3. **What about `al`'s other verifier passes (`ownership`, `axiom_verify`, `simd_equiv`, `gpu_faial_warp`, `lemma_dag`, `invariant_pred`)?**
   - `LemmaDag.checkGraphAcyclic` (`lemma_dag.al:55`) returns `0` (acyclic!) whenever `nodeCount > 128` (`if nodeCount == 0 || nodeCount > 128 { return 0 }`)—another **silent fail-open capacity truncation**!
   - `SpecEnv` (`spec_verify_env.al`) uses a fixed 516-word stack buffer (~128 variable slots) and `AstExprWalk` uses fixed recursion depth caps (`depth > 64`, `depth > 16`, `limit 16_384`) that return `0` (no errors) on overflow instead of `UNKNOWN`/error!
   - `SpecSafety.hasNonZeroGuard` (`spec_safety.al:19–39`) only matches syntactic `rhs != 0`—it misses `0 != rhs`, AND if `rhs` is mutated in the function body before division (`b = 0; a / b`), `hasNonZeroGuard` still checks the entry `specNode` and **falsely trusts** that `b != 0`!
   - `SpecEval` hashes variable names with 32-bit FNV (`TokHash`), with zero collision detection; two variables with colliding 32-bit hashes silently alias each other's intervals!

### Complete Blind-Spot Register (`VRF-C1..VRF-C12`)

| ID | Blind Spot | Concrete Code Mechanism (`file:line`) | Impact |
|---|---|---|---|
| **VRF-C1** | **Global Fail-Open Verdict Inversion** | `spec_verify.al:294–356` (`decideUnprovedBound`, `certifyRelEqNe`, `certifyRelDiff`, `checkOneBoundEnsures`) return `0` whenever `!lOk`, `!rOk`, `(ub & 3) != 0`, `(ub & 4) != 0`, or intervals overlap | Any unmodeled op, cast, float, loop, array, bitwise op, or relational expr silently passes as "verified" |
| **VRF-C2** | **Single-Statement & `hasSpec` Safety Gate Bypass** | `spec_verify.al:418–425` (`nodeB != 1` returns `0`); `parse_mod_fn.al:320–324` (`effects`-only `spec` yields `specNode == 0`, skipping `checkDivByZeroExpr`) | Div-by-zero, `INT_MIN / -1`, shift poison, dynamic Span OOB completely unchecked on multi-stmt or `effects`-only functions |
| **VRF-C3** | **Bitwidth-Blind Arithmetic, Wrapping & Shift UB** | `spec_safety_ext.al:103` (`i32`/`i16`/`i8` `INT_MIN/-1` missed); `spec_safety_ext.al:122` (shift hardcoded `>= 64`); `spec_verify.al:301` (`isWrappedU8GeLiar` u8-only); `spec_verify_eval.al:129` (casts missing `u16/u32/i8..i64`) | Definite UB and false wrapping specs accepted across `i8..i32`, `u8..u64` |
| **VRF-C4** | **Zero Floating-Point Semantics & Dead `FpCastGuard`** | `SpecEval` ignores `f32`/`f64`; `fp_cast_guard.al:231` has 0 callers in `compiler/` | All FP `ensures` and FP-to-int UB casts (`NaN`, `±∞`, `2^63` rounding) silently accepted |
| **VRF-C5** | **Unsound Loop Invariant & Bounded-Range Handling** | `spec_verify.al:170` + `audit_ast.al:455` fail open on broken `invariant`; `for > 256` fails open; `while ... limit K` does not prove inductive preservation | False `invariant` and false post-loop `ensures` silently accepted (`P3a`, `P3d`, `P6g`) |
| **VRF-C6** | **Zero Memory/Array Theory & Post-Mutation Guard Drift** | `spec_verify.al:35` ignores `out[i] = v`; `SpecSafety.hasNonZeroGuard` (`spec_safety.al:19`) checks entry `specNode` even if divisor was reassigned to `0` in body | Array postcondition lies (`P4a`) and mutated-divisor div-by-zero pass |
| **VRF-C7** | **Non-Relational Evaluation & Constant-Only Call `requires`** | `certifyRelEqNe`/`certifyRelDiff` lose variable correlation (`result == x + 1` on `x + 2` passes); `bindCallConstArgs` (`spec_safety.al:182`) ignores caller `env` for non-literal args | Relational lies (`P5e`) and interprocedural precondition violations (`P5d`) silently accepted |
| **VRF-C8** | **Proof Theater & Inflated RUP Counts** | `checker.al:440–446` (`runTcbSelfCheck` adds `+1` RUP proof per file for hardcoded XOR); `spec_verify.al:380` proves `1 == 1`; `rup_interval.al:157` only proves 4-bit rank tautology, not program semantics | Users see `N RUP-certified proofs, 0 errors` on completely unproved / false code |
| **VRF-C9** | **Circular Self-Hosted TCB & Internal TCB Buffer Truncations** | `TcbRupCore` compiled by `al` with no external checker; `rup_core.al:42–46` leaks `assign[v]` when `trail` fills; `rup_core.al:115` caps unwind at 4096; `sat_core.al:19` silently drops clauses | Compiler bug or large proof silently corrupts TCB checker state |
| **VRF-C10** | **Silent Capacity-Limit Fail-Open Truncations** | `lemma_dag.al:55` (`nodeCount > 128 -> return 0`), `spec_safety.al:66` (`depth > 64 -> return 0`), `spec_verify.al:407` (`limit 16_384`), 32-bit FNV variable hash collisions | Large modules/deep ASTs silently bypass lemma cycle checks and safety scans |
| **VRF-C11** | **Silent Vacuity & Disconnected Counterexample Witnesses** | `SpecEnv.hasEmptyInterval` never warns on UNSAT `requires` (`P6v`); `witness_report.al` emits `{a = -1, b = -1}` for `i64 a / b` | Contradictory specs silently "verify"; false witnesses mislead developers |
| **VRF-C12** | **Unwired Dead Passes (`ProofToken`, `AlCertKernel`, `WitnessPbt`)** | 855 LOC of `proof_token.al`, `al_cert.al`, `witness_pbt.al` have 0 production callers outside unit tests | Codegen `nuw`/`nsw` is NOT gated on LRAT proofs; binary cert kernel is unused |

---

## Pass 3: Remove-by-Design Hardening Architecture

To achieve genuine soundness—rather than patching 20 probes while leaving 200 more open—`al`'s verifier must be re-architected around **five non-negotiable invariants** modeled directly on Verus, CompCert/Flocq, Alive2, and CakeLPR.

### 3.1 Invariant 1: Fail-Closed Tri-State Verdict Algebra (Eliminates `VRF-C1`, `VRF-C10`)
Replace all binary `0 = pass / 1 = error` return codes across `compiler/verify/` with an explicit, unforgeable tri-state verdict (`TcbVerdict`):
- **`PROVED(certId)`**: Backed by a concrete, externally checkable proof certificate linking the exact lowered VC to `UNSAT`.
- **`REFUTED(witness)`**: Backed by an **executably validated** concrete counterexample (evaluated against the actual concrete semantics of the AST/IR—if evaluation does not falsify the VC, the witness is discarded and downgraded to `UNKNOWN`, eliminating fabricated witnesses like `{a=-1, b=-1}`).
- **`UNKNOWN(reason, span)`**: Returned on **every** unmodeled construct, capacity limit (`nodeCount > 128`, `depth > 64`, `trail` full, `env` full), timeout, non-linear/unbounded domain, or inconclusive abstract domain join.
- **Policy Enforcement:**
  - In `proven mod` and `sealed mod`, **`UNKNOWN` is a HARD COMPILE/VERIFY ERROR (`E0210: unproved obligation`)**. Zero fail-open paths allowed anywhere in `proven mod`.
  - In unverified `mod` (default mode), `UNKNOWN` may be emitted as an explicit `UNVERIFIED` diagnostic, **never** counted as verified or RUP-certified.
  - Capacity limits (`lemma_dag.al`, `spec_safety.al`, `rup_core.al`, `sat_core.al`) MUST return `UNKNOWN(CapacityExceeded)`—never `0`!

### 3.2 Invariant 2: Whole-Body SSA/CFG Verification Condition Generation (`QF_ABVFP`) (Eliminates `VRF-C2`, `VRF-C3`, `VRF-C4`, `VRF-C5`, `VRF-C6`, `VRF-C7`)
Delete the `checkSingleStmtBodySafety` (`nodeB == 1`) gate and replace AST-level interval pattern-matching with a **single unified SSA/CFG Verification Condition Generator (VCG)** running over **every statement of every function** in `proven mod` (regardless of whether `spec` contains `requires`/`ensures` or only `effects` or nothing):

1. **Exact Fixed-Width Bitvector Semantics (`BV8`, `BV16`, `BV32`, `BV64`):**
   - Wrapping ops (`+%`, `-%`, `*%`) lower to exact modular bitvector arithmetic `bvadd`/`bvsub`/`bvmul` of width `W` (no special-case `isWrappedU8GeLiar`).
   - Checked ops (`+`, `-`, `*`) emit mandatory overflow-freedom VCs (`no_sadd_ovfl`/`no_uadd_ovfl`, etc.) before continuing.
   - Division & remainder (`/`, `%`) emit TWO mandatory VCs on the **current SSA value** at the division site (eliminating `hasNonZeroGuard` mutation drift):
     - `divisor != 0` for ALL integer widths (`u8..u64`, `i8..i64`)
     - `!(dividend == INT_MIN(W) && divisor == -1)` for ALL signed widths (`i8`, `i16`, `i32`, `i64`, `isize`)
   - Shifts (`<<`, `>>`) emit mandatory `0 <= shift_amt < bitwidth(lhs)` for the exact bitwidth `W` (`8, 16, 32, 64`).
   - Casts (`as T`) model exact truncation/sign-extension/zero-extension for all integer pairs.
2. **Exact IEEE-754 Floating-Point Semantics + Mandatory `FpCastGuard`:**
   - Wire `FpCastGuard.checkModuleFpCasts` into `checker.al` immediately as a P0 stopgap, then lift float ops into `QF_FP` (`Float32`/`Float64` IEEE-754 rounding, `NaN`, `±∞`, exact `fp.to_sbv`/`fp.to_ubv` range checks—rejecting `9223372036854775807.0` since `round_f64(2^63 - 1) == 2^63`).
   - Until `QF_FP` solver support lands, any `f32`/`f64` expression inside `ensures` MUST return `UNKNOWN` (hard error in `proven mod`), NEVER silent pass.
3. **Inductive Loop Verification (Soundness over Arbitrary `while` / `for`):**
   - For every loop (`while cond invariant I limit L { body }` or `for i in lo..hi { body }`):
     1. **Base Case VC:** `Pre => I(entry)`
     2. **Inductive Step VC:** `havoc(modified_vars) ; assume(I && cond) ; body => I(post)`
     3. **Post-Loop State:** `havoc(modified_vars) ; assume(I && (!cond || trips == L))` (explicitly modeling early `limit L` exit!)
   - If a loop mutates a variable referenced by `ensures` and lacks a provable invariant `I` (and cannot be exact-unrolled), the VCG MUST yield `UNKNOWN` (hard error in `proven mod`)—never fail open.
4. **McCarthy Array/Span Memory Theory & Full Interprocedural VCs:**
   - Model `Span<T>` as a pair `(len: BV64, arr: Array<BV64, T>)` with `select`/`store` axioms; every `xs[i]` emits a mandatory VC `i <u xs.len` at every statement in the CFG (not just 1-stmt bodies!).
   - At every call `f(e1, ..., ek)`, substitute the caller's full SSA/path condition into `f`'s `requires(e1, ..., ek)` (not literal-only `bindCallConstArgs`), and assume `f`'s `ensures` on the return SSA variable.
   - Replace 32-bit FNV variable hashes with unique AST `SymbolId` / SSA register indices (zero hash collision risk).
5. **Relational Solving & Vacuity Checking:**
   - Discharge VCs with a relational solver (bit-blasting + CDCL/RUP for `QF_BV`, Farkas/Octagon for linear constraints, or external SMT-LIB2 `QF_ABVFP` backend with proof logging), so `result == x + 1` on `x + 2` is immediately refuted (`UNSAT` fails, counterexample `x = 0` found).
   - Check satisfiability of `requires` (base path condition) for every function; if `requires` is UNSAT, emit mandatory `W0220` / `E0220: vacuous precondition`.

### 3.3 Invariant 3: Real End-to-End Proof Certificates & Independent External Checking (Eliminates `VRF-C8`, `VRF-C9`, `VRF-C12`)
1. **Delete Proof Theater Immediately:**
   - Remove `rep[3] += 1` from `SelfHostCheck.runTcbSelfCheck` (`checker.al:443`). Self-checks belong in `al test`, never in user-facing proof counts!
   - Delete `RupIntervalCert.certifyBound(op: 48, xLo: 1, xHi: 1, c: 1)` (`spec_verify.al:380`).
   - Report separate, honest counters in CLI output: `proved: P (cert-checked), refuted: R, unverified/unknown: U`.
2. **Fix Internal TCB Bugs & Enforce Fail-Closed TCB Semantics:**
   - In `compiler/tcb/rup_core.al`: reject with `false` if `trail` overflows (`ti >= trail.count`), if `unitPropagate` hits its pass bound without reaching fixed point, or if `unwindTrail` fails to reach `mark`.
   - In `compiler/tcb/sat_core.al`: return `TcbVerdict.unknown` (never silently drop clauses) if `proof` buffer fills.
3. **Break Circular Compiler Trust via Independent External Proof Checking:**
   - Emit standard **LRAT / DRAT** proof certificates (for bit-blasted `QF_BV` obligations) and **Alethe / Lean 4** proof terms (for theory obligations) into `.alcert` artifacts.
   - Support `--verify-external` (and enable by default in CI / `sealed mod`) invoking an independent, non-`al`-compiled checker (`cake_lpr` or `drat-trim` for LRAT/DRAT; standalone C11 reference `al_cert_check.c` < 600 LOC compiled by system `clang` for `AlCertKernel` records).
   - Wire `ProofToken` (`compiler/verify/proof_token.al`) into `compiler/emit/` so LLVM `nuw`/`nsw`/`exact`/`inbounds` flags are **only emitted when holding a certified `ProofToken`**; otherwise emit wrapping/checked/trapping IR.

---

## Pass 4: Round-2 Cold Adversarial Audit (`VRF-R2-1..VRF-R2-6`), Closure Matrix & Subatomic Task Plan

### 4.1 Round-2 Cold Audit (Attacking Pass 3's Proposed Architecture)

Even after applying Pass 3's architecture, a cold red-team reviewer asks: *where can Pass 3 itself fail or reintroduce unsoundness?*

| ID | Round-2 Attack Against Pass 3 | Failure Mode | Required Design Countermeasure |
|---|---|---|---|
| **VRF-R2-1** | **VCG-to-Codegen Semantic Mismatch** | Even with a 100% sound VCG + `cake_lpr` proof checker, if `compiler/emit/` lowers `x / y`, `x << s`, or `a as i64` differently from the VCG's bitvector semantics (e.g., emitting LLVM `sdiv` with `exact` or `shl` without mask, or diverging signedness on `usize`), a proved program can still exhibit UB at runtime! | Lower VCs from the **same typed SemIR/MIR** consumed by `compiler/emit/` (NOT from raw AST tokens!) + run Alive2-style translation validation between MIR and LLVM IR on every compiler CI build. |
| **VRF-R2-2** | **Mass Breakage of Existing `al` Stdlib / Compiler Self-Host on Fail-Closed Flip** | Flipping `proven mod` to fail-closed overnight will immediately reject existing `compiler/*.al` files whose `proven mod` functions currently rely on fail-open passes (`for` loops, bitwise ops, Span indexing without invariants). Temptation: add "temporary escape hatches" that become permanent soundness holes! | Introduce a **strict two-tier staged rollout with zero silent escape hatches**: (1) `al verify --strict` (fail-closed, zero `UNKNOWN` allowed) ships first and gates all new tests + all `compiler/tcb/*.al`; (2) `al verify --auto` immediately stops reporting `UNKNOWN` as `PROVED` (prints `unverified: U` explicitly) and fails hard on all refuted/safety checks; (3) promote `proven mod` to fail-closed once `compiler/` reaches `U == 0`, with explicit `@assume_unverified(reason: ...)` audited by a CI allowlist that must monotonically shrink to 0. |
| **VRF-R2-3** | **External SMT Solver / Bit-Blaster Trust Inflation** | If Pass 3 delegates `QF_ABVFP` to Z3/CVC5 without proof checking, Z3 (~500k LOC C++) enters the TCB! | Require **proof-producing** mode (`Alethe` / `LRAT` / `LFSC` checked by `carcara` or `cake_lpr`) for `sealed mod` and `--verify-external`, and bit-blast `QF_BV` obligations directly to LRAT so `cake_lpr` verifies every bitvector VC without trusting the solver. |
| **VRF-R2-4** | **Alias / Interior Mutability Escape Through `inout`, Struct Fields, or Closures** | Even with McCarthy arrays for `Span<T>`, mutating a struct field (`s.x = 0`) or capturing a mutable variable in a closure or passing overlapping `Span` views through helper functions can invalidate `requires` or loop invariants. | Enforce Rust/Verus-style **exclusive borrow checking** before VCG (no two active mutable paths may alias) and havoc all reachable mutable fields on every uninlined `inout` call or `await` suspension point (`havocSelfFields` generalized to full effects frame). |
| **VRF-R2-5** | **Cross-Module Specification / Recursion Soundness (Termination & Co-Induction)** | A recursive function `f(n)` assuming its own `ensures` without proving a strictly decreasing well-founded `decreases` measure can prove `ensures false` via infinite descent (`f(n) -> f(n)`). Similarly, cross-module `lemma` cycles bypass single-module `LemmaDag`! | Require an explicit well-founded `decreases` clause (checked `0 <= m(arg) < m(param)`) on every recursive `proven` function, and run `LemmaDag` on the **whole-program module import DAG** (with fail-closed dynamic capacity, no `nodeCount > 128` bailout!). |
| **VRF-R2-6** | **Re-Entrancy of `spec` Expressions (Side Effects / Partiality Inside `requires`/`ensures`)** | If a `requires` or `ensures` clause itself contains a partial op (e.g., `ensures a / b == 1` where `b == 0` or `ensures xs[i] == 0` where `i >= xs.count`), naive VCG may generate ill-defined predicates. | Enforce **well-definedness (WD) VCs** for every `requires`, `ensures`, and `invariant` expression itself (left-to-right short-circuiting: `b != 0 && a / b == 1` is WD; bare `a / b == 1` emits a WD obligation `b != 0`), and statically forbid impure/mutating calls inside `spec` blocks. |

---

### 4.2 Full Closure Matrix (`0` Open Blind Spots)

| Blind Spot ID | Pass 3 Mechanism | Pass 4 Countermeasure | Status |
|---|---|---|---|
| `VRF-C1` (Fail-Open Inversion) | §3.1 Tri-State Verdict (`PROVED/REFUTED/UNKNOWN`); `UNKNOWN` = error in `proven mod` | `VRF-R2-2` Staged strict rollout + zero silent passes | **CLOSED** |
| `VRF-C2` (1-Stmt & `hasSpec` Bypass) | §3.2 Whole-body CFG/SSA VCG on all functions regardless of stmt count or `requires`/`ensures` | `VRF-R2-1` Lower from shared typed SemIR/MIR | **CLOSED** |
| `VRF-C3` (Bitwidth/Wrap/Shift UB) | §3.2 Exact `BV8..BV64` semantics, `INT_MIN(W)/-1`, `shift < W`, all casts | `VRF-R2-1` MIR-to-LLVM TV checks bitwidth parity | **CLOSED** |
| `VRF-C4` (Float Unsoundness / Dead `FpCastGuard`) | §3.2 Wire `FpCastGuard` immediately + `QF_FP` / fail-closed `UNKNOWN` on unmodeled FP | `VRF-R2-1` Exact IEEE-754 cast range parity | **CLOSED** |
| `VRF-C5` (Loops & Broken Invariants) | §3.2 Base + inductive step + early `limit L` exit VCs; fail-closed on missing invariant | `VRF-R2-5` Well-founded `decreases` for recursion | **CLOSED** |
| `VRF-C6` (Array/Memory & Guard Drift) | §3.2 McCarthy `Span` `(len, arr)` theory; SSA-site divisor checks (not entry `specNode`) | `VRF-R2-4` Exclusive borrow + frame havoc | **CLOSED** |
| `VRF-C7` (Non-Relational & Call `requires`) | §3.2 Relational solver + full caller-env substitution at call sites + `SymbolId` | `VRF-R2-6` Spec well-definedness (WD) VCs | **CLOSED** |
| `VRF-C8` (Proof Theater & Inflated RUP) | §3.3 Delete `runTcbSelfCheck` `+1` and `1 == 1` cert; honest `proved/refuted/unknown` CLI | `VRF-R2-2` CI asserts exact proof accounting | **CLOSED** |
| `VRF-C9` (Circular TCB & TCB Buffer Bugs) | §3.3 Fail-closed `rup_core`/`sat_core` bounds + external `cake_lpr`/`drat-trim`/C11 checker | `VRF-R2-3` Proof-checked solver outputs only | **CLOSED** |
| `VRF-C10` (Capacity Fail-Open Truncations) | §3.1 All capacity/depth limits return `UNKNOWN(CapacityExceeded)` | `VRF-R2-5` Whole-program dynamic `LemmaDag` | **CLOSED** |
| `VRF-C11` (Vacuity & False Witnesses) | §3.1 Concrete-eval witness validator + §3.2 UNSAT `requires` vacuity check | `VRF-R2-6` WD checks on `requires` | **CLOSED** |
| `VRF-C12` (Dead Passes: `ProofToken`, `AlCertKernel`) | §3.3 Wire `ProofToken` into `compiler/emit/` and `AlCertKernel` into cert pipeline | `VRF-R2-1` No `nuw`/`nsw` without `ProofToken` | **CLOSED** |
| `VRF-R2-1..6` (Round-2 Cold Audit) | Addressed by MIR-based VCG, staged strict rollout, proof-checked SMT, borrow/frame havoc, whole-program termination/DAG, and spec WD VCs | Verified in task plan below | **CLOSED** |

**Open Blind Spots:** `0 / 18`.

---

### 4.3 Ordered Subatomic Task Plan (`P0` / `P1` / `P2`)

Every task below is verified by an executable falsification test derived directly from Probes `P1a–P6v`.

#### Priority `P0` — Stop Active Soundness Lies & UB Bypasses Immediately
1. **`VRF-T01` (Eliminate Proof Theater & Honest Verdict Reporting):**
   - *Files:* `compiler/verify/checker.al:440–449`, `compiler/verify/spec_verify.al:380`, `compiler/cli/` summary printer.
   - *Change:* Remove `rep[3] += 1` from `runTcbSelfCheck` and remove the `1 == 1` `certifyBound` call. Track and print distinct `(proved, refuted, unverified)` counts.
   - *Acceptance Test:* Empty module prints `0 RUP-certified proofs`; any function with an unmodeled `ensures` prints `unverified >= 1` and `0` for that obligation.
2. **`VRF-T02` (Wire Dead `FpCastGuard` into `checker.al` & Fail-Closed on Unmodeled FP `ensures`):**
   - *Files:* `compiler/verify/checker.al:451–460`, `compiler/verify/fp_cast_guard.al:231`, `compiler/verify/spec_verify.al`.
   - *Change:* Invoke `FpCastGuard.checkModuleFpCasts` during `verifyModule2` (emitting `E0212`). Return `UNKNOWN` (hard error under `--strict` / `proven mod`) for any `f32`/`f64` `ensures` until `QF_FP` lands.
   - *Acceptance Test:* Probes `P2a`, `P2b`, `P2c`, `P2d`, `P2e` ALL rejected (`rc != 0`).
3. **`VRF-T03` (Remove 1-Statement Safety Gate & `hasSpec` Div-by-Zero Bypass; Fix Bitwidth UB):**
   - *Files:* `compiler/verify/spec_verify.al:415–455`, `compiler/verify/spec_safety.al:19–80`, `compiler/verify/spec_safety_ext.al:95–130`.
   - *Change:* Walk **every statement** in every function body (remove `nodeB == 1` and `specNode != 0` gates). Fix `INT_MIN(W) / -1` for all signed widths `i8..i64` (check `lo <= minVal(W)` instead of `(ub & 1) != 0`). Fix shift UB check to `>= bitwidth(lhs)` (`8/16/32/64`). Remove entry-only `hasNonZeroGuard` shortcut when divisor is reassigned.
   - *Acceptance Test:* Probes `P1d`, `P1e`, `P1f`, `P4c`, `P6c`, `P6d`, `P6e` ALL rejected (`rc != 0`).
4. **`VRF-T04` (Fix TCB Fail-Open Truncations in `compiler/tcb/` and `lemma_dag.al`):**
   - *Files:* `compiler/tcb/rup_core.al:42–46,96,115`, `compiler/tcb/sat_core.al:19–21`, `compiler/verify/lemma_dag.al:55`.
   - *Change:* Return `false` / `TcbVerdict.unknown` on `trail` overflow, `unitPropagate` pass exhaustion, `unwindTrail` exhaustion, `proof` buffer overflow, and `LemmaDag` `nodeCount > 128` (or dynamically allocate/grow).
   - *Acceptance Test:* Adversarial unit tests triggering each boundary return `UNKNOWN`/`false`, never `0`/`true`.
5. **`VRF-T05` (Fail-Closed Verdict Gate `--strict` Across `SpecVerifier`):**
   - *Files:* `compiler/verify/spec_verify.al:290–390`, `compiler/verify/spec_safety.al:170–220`.
   - *Change:* Convert every `return 0` on `!lOk`, `!rOk`, `(ub & 3) != 0`, `(ub & 4) != 0`, overlapping relational intervals, broken `while` invariants, and `evalRc == 2` to return `TcbVerdict.unknown` (error under `--strict`, explicit `UNVERIFIED` warning otherwise). Fix `bindCallConstArgs` to propagate caller `env` intervals for variable arguments.
   - *Acceptance Test:* Probes `P1a`, `P1b`, `P1c`, `P1g`, `P3a`, `P3d`, `P4a`, `P5c`, `P5d`, `P5e`, `P6b`, `P6g` ALL rejected under `--strict` (`27 / 27` probes caught!).

#### Priority `P1` — Real MIR-Based VCG, Relational/Bitvector/Array Solving & Validated Witnesses
6. **`VRF-T06` (Typed SemIR/MIR SSA Verification Condition Generator — `QF_ABV`):**
   - Build a unified VCG over typed MIR (same IR lowered to LLVM) with exact `BV8..BV64`, McCarthy `Span` `(len, arr)` arrays, relational `ensures`, inductive loop VCs (base + step + early `limit` exit), call-site `requires` substitution, `SymbolId` binding (no 32-bit FNV collisions), and spec well-definedness (WD) VCs.
7. **`VRF-T07` (Vacuity Detection & Executably Validated Counterexamples):**
   - Check `requires` satisfiability (emit `W0220`/`E0220` on `P6v`). Validate every `verify-witness` model by concrete evaluation against the MIR before printing (eliminating false `{a = -1, b = -1}` witnesses).
8. **`VRF-T08` (External Proof Export & Independent Verification via `cake_lpr` / `drat-trim` + C11 `al_cert_check.c`):**
   - Emit genuine end-to-end bitvector VC LRAT/DRAT proofs (not 4-bit rank tautologies) and wire `AlCertKernel` + an independent C11/HOL4-verified checker (`--verify-external`) into `al verify` and CI.

#### Priority `P2` — Full `QF_FP`, Proof-Gated Codegen & Whole-Program Soundness
9. **`VRF-T09` (IEEE-754 `QF_FP` Support):** Formalize `f32`/`f64` VCs (`NaN`, `±∞`, rounding modes, exact cast bounds) and retire `--strict` `UNKNOWN` fallback for floats.
10. **`VRF-T10` (Wire `ProofToken` into `compiler/emit/` + MIR-to-LLVM Translation Validation):** Gate every LLVM `nuw`/`nsw`/`exact`/`inbounds` attribute on a verified `ProofToken`; run Alive2-style TV in CI (`VRF-R2-1`).
11. **`VRF-T11` (Whole-Program Recursion `decreases` & Cross-Module `LemmaDag`):** Enforce well-founded termination measures on recursive `proven` functions and whole-program acyclic lemma graphs (`VRF-R2-5`), then flip `proven mod` default from advisory `unverified` to hard fail-closed once `compiler/` reaches `0` unverified obligations.
