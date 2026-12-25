# `al` Session Telemetry & Compiler/Language DX Churn-Reduction Audit

**Date:** 2026-04-17  
**Evidence Source:** Full retrospective mining of `24,900+` tool calls, compiler outputs, build logs, test runs, and debugging loops across this `ask` session (`Waves 1–9`, `t512–t514`, self-hosting, stdlib factorization, crypto hardening, and formal verification).

---

## 1. Executive Summary: Where Time Actually Went

Across hundreds of real edits in `al`, **>75% of retry/debug churn was NOT caused by algorithmic complexity** — it was caused by **7 specific diagnostic blind spots and language ergonomics friction points** where the compiler knew *exact* file/line/symbol/reason facts internally, threw them away into a 1-bit or single-counter slot, and printed a generic or misleading message.

| Rank | Churn Source (Empirically Observed in Session Logs) | Observed Frequency | Avg. Debug Loops Wasted per Hit | Fix Complexity | Impact |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **#1** | **Catch-all `al emit: unsupported construct rejected (non-constant stack Span or >64 struct words)` (`bst[31]`)** — **52 distinct rejection sites** collapse into ONE misleading message with NO file, NO line, NO function, NO reason! | Very High (dozens of hits: `ownership.al`, `jsonpath_steps.al`, `dictionary.al`, `array.al`, `session.al`, `runner.al`, etc.) | **4–10 loops** (forced manual binary search of AST/source!) | Low (record first `(reasonCode, tokIdx, fnTok)` in `bst[82..84]`) | **Massive** |
| **#2** | **`al test` prints ONLY `[FAIL] test #0` / `Trace/BPT trap: 5`** — NO test name, NO failing `expect(...)` line number, NO LHS/RHS values, NO trap site for OOB/overflow! | Very High (hits on `byte_writer.al`, `smt_buf.al`, `poly1305_neon.al`, `formal_soundness_test.al`, `wide_int.al`, `sh30`/`sh32`/`sh34`) | **2–4 loops** (forced creating `/tmp/repro_*.al` split scripts to isolate which `expect(...)` failed!) | Medium (emit test title + `expect` line # + optional trap file:line in test mode) | **Massive** |
| **#3** | **Module-line-1 `E0204` / `E0205` fallback (`--> file.al:1:1`)** — when a `proven mod`, `effects no_alloc`, `effects unsafe`, or cross-module check fails, `al verify` points at line 1 of the module instead of the offending function/callee/import! | High (`octagon_witness.al:22:12`, `std/collections/dictionary.al:1:1`, `std/collections/mod.al:1:1`, `p1c_ct_ptr_leak.al:1:12`) | **3–6 loops** (forced reading every transitive callee to guess which one lacked `effects no_alloc` or `unsafe`!) | Low (record `(offendingFnTok, offendingCalleeTok, subReason)` in `rep[..]` / `TrustBoundary`) | **Very High** |
| **#4** | **`al capi: unresolved callee: Foo__bar` with NO caller file/line/function & late failure at codegen** — typos/missing imports like `Field25519__toBytes`, `Clock__monotonicNanoseconds`, `AsciiNum__isDigit`, `Poly1305Neon__processQuads` pass `al verify` and fail only at C-API lowering without showing the call site or suggesting nearby methods! | High (`ownership.al`, `ed25519_curve.al`, `ed25519_scalar.al`, `poly1305_neon.al`, `bench_wave4a.al`, `jsonpath_steps.al`) | **1–3 loops** (extra `grep` round-trips + confusing interaction when `al verify` says `0 errors`!) | Low–Medium (pass call-site token/file into CAPI or catch unresolved `Type.method` earlier in `al check` with "did you mean ...?") | **High** |
| **#5** | **No disjoint-field `inout` splitting (`&ws.bitPool, &ws.cnf`)** — forced redesigning `SmtWorkspace` from a clean `linear struct` into 3 raw `inout Span<u32>` parameters, which then tripped `W0016` / parameter-count lint! | Medium–High (`smt_workspace.al`, `smt_solver.al`, formal/codec scratch structs) | **2–3 redesign loops** | Medium (allow `OwnershipCheck` to track `(varHash, fieldHash)` disjoint borrows on `inout` args) | **High** |
| **#6** | **No `al check` / `al verify` warning when `effects constant_time` sits on `@inline(always)` / `std/core/` leaf called from non-CT code** — silently emitted 4× serializing `mrs/msr DIT + csdb` per byte load/store, causing a **4.76×** Protobuf regression and **24.7×** Ed25519 regression! | 2 critical incidents (`std/core/endian.al`, `std/crypto/constant_time.al`) | **Hours** (required full benchmark matrix + asm disassembly!) | Low (`al lint` / `al_llvm_dit` warning when an `@inline(always)` CT leaf has non-CT callers and cannot shed DIT) | **Very High** |
| **#7** | **Overly blunt `W0016` (`cyclomatic_complexity > 12`) on guard-heavy validation & compile-time `#assert(reflect.sizeOf(...))` mismatch with no actual-size printout** — e.g., `#assert(reflect.sizeOf(FarkasCheck) == 32)` failed without saying `actual: 24`, and 6-clause guard checks triggered `W0016` without printing the measured CC! | High (`farkas.al`, `model_eval.al`, `diff_spfa.al`, `ast_walk.al`, `octagon_witness.al`, `weak_memory.al`, `checker_walk.al`) | **1–2 loops** per new module | Trivial (print `actual CC = 14 > 12` on `W0016`; print `left = 24, right = 32` on failed `#assert`) | **Medium–High** |

---

## 2. Deep Dive: Exact Evidence & Root Causes in `compiler/`

### 2.1 The #1 Churn Generator: 52 Silent `bst[31]` Reject Sites Masquerading as One Lie

In `compiler/driver/al_cli.al:315` (and `al_cli_aux.al:231`):
```al
DriverFS.printStr("al emit: unsupported construct rejected (non-constant stack Span or >64 struct words)\n")
```
Static analysis of `compiler/emit/` reveals **52 distinct `bst[31] +%= 1` sites** across 21 files that ALL emit this exact same string, even when the real error has **nothing** to do with stack Spans or struct words! Real examples hit during this session:
1. **Unbound identifier / misspelled symbol** (`compiler/emit/llvm_expr_p2.al:330` `lowerIdent`): calling `OwnershipCheck.hasFirstOperand` after deleting it, or calling nonexistent `AsciiNum.isDigit` in `jsonpath_steps.al`, printed `"non-constant stack Span or >64 struct words"`! We had to write a Python bisection script (`test_own_A_empty.al`, `T1_only_import`, `T2_del_unused`) just to discover a missing helper!
2. **Wrong call arity / missing default arg** (`llvm_expr_p4.al:129,136`, `llvm_lower_expr.al:299`).
3. **Ambiguous `.member` enum shorthand** (`llvm_expr_p1.al:143`).
4. **Non-place / non-pointer `inout` argument or `>4` pending field write-backs** (`llvm_expr_p4.al:228,300,334`).
5. **Runtime `Target.os`/`Target.arch` misuse** (`llvm_expr_p1.al:393`, `llvm_lower_expr.al:358`).
6. **`>16` `defer`/`RAII`/`async let` entries** (`llvm_ast_helpers.al:168`, `llvm_raii.al:122`, `llvm_async.al:242`).
7. **Invalid `const` decl** (`llvm_bin.al:31`), **deref of non-pointer** (`llvm_expr_emit.al:407`), **tuple > 8 elements** (`llvm_lower_expr.al:462`), **computed setter on non-place** (`llvm_ast_assign.al:83`), **atomic width unsupported** (`llvm_lvar.al:262`).

**Concrete Fix (Zero Hot-Path Overhead):**
- Reserve 3 slots in `bst` (e.g., `bst[82]` = `firstErrCode`, `bst[83]` = `firstErrTok`, `bst[84]` = `firstErrFnTok`) and add a single helper `LlvmEmitErr.record(&bst, code: ..., tok: ...)` that writes `bst[82..84]` ONLY when `bst[31] == 0` and increments `bst[31]`.
- Replace all 52 raw `bst[31] +%= 1` increments with typed codes (`EmitErr.unboundIdent`, `EmitErr.arityMismatch`, `EmitErr.nonConstStackSpan`, `EmitErr.structOver64Words`, `EmitErr.ambiguousDotEnum`, `EmitErr.nonPlaceInout`, `EmitErr.deferLimit16`, `EmitErr.tupleOver8`, etc.).
- When `cur[8] > 0`, route `firstErrTok` through `DriverDiag.emitCoded` to print an exact **`file:line:col` + source caret + specific message + `help:` fix-it**!
- **Estimated churn reduction:** eliminates **~80%** of compiler-emit debugging loops immediately.

---

### 2.2 The #2 Churn Generator: Blind `[FAIL] test #0` & Silent `SIGTRAP` (`Trace/BPT trap: 5`)

In `compiler/driver/al_capi_rt.al:440–459`:
```al
let gp: u64 = DriverCapiRt.makeConstStrGlobal(api, ct, ".al_tp", "[PASS] test #%d\n", length: 16)
let gf: u64 = DriverCapiRt.makeConstStrGlobal(api, ct, ".al_tf", "[FAIL] test #%d\n", length: 16)
```
When a test fails during this session:
- In `al_tests/formal_soundness_test.al` (5 assertions in test #6), `al test` printed only `[FAIL] test #6` — forcing us to extract `/tmp/repro_wm.al` splitting each block into 5 mini-tests to find that `WeakMemoryChecker` failed on assertion #4!
- In `std/core/byte_writer.al` (`hw.len == 19` vs actual `20`) and `std/formal/smt_buf.al` (`st[0] == 108` vs actual `107`), `al test` printed `[FAIL] test #0` without saying which `expect(...)` line failed or what `hw.len` / `st[0]` actually evaluated to!
- In `std/crypto/poly1305_neon.al` (`r44` had 3 elements instead of `requires r.count >= 5`), running `al test` crashed with `Trace/BPT trap: 5` and zero indication of whether the trap was a bounds check, `requires` check, or overflow, or which line trapped!

**Concrete Fixes (Test-Mode Only — Zero Release `-O2/-O3` Overhead):**
1. **Emit test name strings** in `DriverCapiRt.emitTestMain`: print `[FAIL] test #3 "TCB FarkasKernel..."` instead of `[FAIL] test #3`.
2. **Line-tagged `expect(...)` failure reporting in `al test` builds:** when `expect(cond)` evaluates to `false` inside a `test` block, call a tiny runtime helper `__al_expect_fail(file, line, exprStr)` (or print `  FAIL at file.al:line: expect(...)`) before setting the test fail flag!
3. **Add `expectEqual(actual, expected)` (or sugar `expect(a == b)` lowering in test mode)** that prints `actual = 107, expected = 108` on mismatch.
4. **Trap-site reporting in `al test` / `-O0` debug builds:** emit `fprintf(stderr, "al trap: %s:%d (%s)\n", file, line, reason)` immediately before `llvm.trap` ONLY under `al test` / `-O0` (keeping production `-O2/-O3` traps bare single-instruction `brk #1`!).

---

### 2.3 The #3 Churn Generator: Line-1 Fallback for `E0204` / `E0205` (`al verify`)

In `compiler/driver/al_diag.al:420–453`:
- When `TrustBoundary.checkProvenImports` or `UnsafeEffectAudit.checkFileUnsafeEffects` fails, `al_diag.al` only has a file-level error count and falls back to `spanInfo: 1` (byte 0, line 1, col 1 of `std/collections/dictionary.al` or `std/collections/mod.al`!).
- When `al1_verify_module` fails an `effects no_alloc` / `effects no_recursion` / `@budget(0, 0)` check inside `std/formal/octagon_witness.al`, `diagModuleDecls` misses the exact failing callee and falls back to `AstArena.nodeToken(ast, modRoot)` (`--> std/formal/octagon_witness.al:22:12` on `proven mod`), forcing manual inspection of every callee (`Octagon.proveNodeBound`, `DiffGraph.proveUpperBound`, `CheckedI64.add`, `Octagon.floorDiv2`)!

**Concrete Fixes:**
1. Have `TrustBoundary` / `UnsafeEffectAudit` return the exact `(failFileIdx, failTokIdx, subKind)` — e.g.:
   - `error[E0204]: proven module imports non-proven module 'foo.bar'` pointing at the `use foo.bar` token;
   - `error[E0204]: unsafe { ... } or raw pointer op in function 'Dictionary.grow' requires 'effects unsafe'` pointing at the `unsafe` / `*T` token!
2. Have `SelfHostCheckWalk` / `SpecVerifier` record the first failing `(fnTok, callTok, missingEffectMask)` in `rep[..]` so `E0205` prints:
   - `error[E0205]: function 'OctagonWitness.proveSumCertified' declares 'effects no_alloc', but calls 'Octagon.proveNodeBound' which may allocate` pointing directly at the call token!

---

### 2.4 The #4 Churn Generator: Late `al capi: unresolved callee` & Missing "Did You Mean?"

In `compiler/driver/al_capi_ops.al:88–93`:
```al
if callee == 0 {
    DriverFS.printStr("al capi: unresolved callee: ")
    DriverFS.printStr(cname.ptr)
    DriverFS.printStr("\n")
```
Observed 6+ times in this session (`Clock__monotonicNanoseconds`, `Clock__nowNs`, `Field25519__toBytes`, `Ed25519Curve__encodePoint`, `Poly1305Neon__processQuads`, `OwnershipEnv__makeFlags`). Two compounding problems:
1. `al verify --auto` reported **`0 errors`** on `ed25519_curve.al` and `poly1305_neon.al` even though the test called nonexistent `Field25519.toBytes` / `Poly1305Neon.processQuads`! The error only surfaced later during `al test` C-API lowering!
2. When C-API lowering failed, it printed only the mangled C name (`Poly1305Neon__processQuads`) with **no file, no line number, no caller function, and no suggestion** (`did you mean 'Poly1305Neon.feedQuads'?`).

**Concrete Fixes:**
1. Validate static `Type.method` calls against the merged symbol table during `al check` / `al verify` (including inside `test` blocks!) so nonexistent callees fail at `check`/`verify` with exact `file:line:col` + edit-distance-<=2 suggestion from `Type`'s public methods!
2. Keep the C-API fallback diagnostic enriched with caller function name + token line/col.

---

### 2.5 The #5 Churn Generator: Language & Type-System Ergonomics Gaps

1. **Disjoint Struct-Field `inout` Borrows (`&ws.bitPool, &ws.cnf`):**
   - Today `OwnershipCheck` tracks `inout` exclusivity only at the root variable hash (`ws`), rejecting `&ws.bitPool, &ws.cnf` as a self-alias even though `bitPool` and `cnf` are provably disjoint struct fields!
   - **Impact:** Forced abandoning `SmtWorkspace` as a clean `linear struct` passed by single `inout` and flattening callers into 3 raw `inout Span<u32>` args (which then collided with parameter-count ergonomics).
   - **Fix:** Track `(rootVarHash, fieldTokHash)` pairs in `OwnershipCheck` (`fieldTokHash == 0` = whole struct; two borrows with the same `rootVarHash` conflict iff either has `fieldTokHash == 0` OR their `fieldTokHash` values match!).
2. **Opaque `#assert(reflect.*)` Failures:**
   - When `#assert(reflect.sizeOf(FarkasCheck) == 32)` failed during Wave 2, the compiler did not report `evaluated left = 24, right = 32` — forcing guesswork about struct padding.
   - **Fix:** Print the evaluated integer LHS/RHS on failed compile-time `#assert(a == b)` / `#assert(a <= b)`.
3. **Opaque `W0016` (`cyclomatic_complexity`) & `W0001` (`>500 lines`):**
   - `W0016` prints `warning[W0016]: [cyclomatic_complexity]` without printing the measured score (`14/12`) or which branches contributed most, and guard chains (`if a || b || c || d || e || f { return false }`) count every `||`/`&&` identically to nested control flow — incentivizing trivial `hasValidShapes(...)` boilerplate helpers!
   - **Fix:** Print `cyclomatic complexity 14 exceeds limit 12` in the diagnostic message, and consider either slightly raising `W0016` for flat single-statement early-return guards or keeping `12` with exact score display.
4. **Silent `effects constant_time` Performance Footgun (`al_llvm_dit.al`):**
   - Putting `effects constant_time` on an `@inline(always)` shared leaf (`Endian.loadLE32`, `ConstantTime.selectU64`) silently inhibited nested-DIT elision across every non-CT caller, causing a **4.76×** Protobuf regression and **24.7×** Ed25519 slowdown with zero compiler warning!
   - **Fix:** Emit a compiler warning (`W0206: [ct_leaf_barrier]`) or lint check whenever an `@inline(always)` function carries `effects constant_time` AND has non-CT callers (or inside `std/core/`), advising to keep the leaf `no_alloc, no_recursion` and place `effects constant_time` on the outer crypto entrypoint.
5. **`al` CLI Missing Stdlib Quick-Discovery / Symbol Lookup:**
   - Multiple session round-trips were spent running `grep` for exact method names (`Clock.monotonicNanoseconds` vs `nowNs` vs `monotonicNs`, `Field25519.toBytes` vs `encode`, `AsciiNum.isDigit`).
   - **Fix:** An `al doc --symbols <module>` (or including available methods in unresolved-callee errors) eliminates guesswork for both humans and coding agents.

---

## 3. Prioritized DX Implementation Roadmap (Compiler Waves DX-1 → DX-3)

| Wave | Targets (`compiler/`) | What Ships | Expected Churn Reduction |
| :--- | :--- | :--- | :--- |
| **DX-1 (Highest ROI, ~120 LOC)** | `compiler/emit/llvm_builder_core.al` (or new `llvm_emit_err.al`), `compiler/driver/al_cli.al`, `compiler/driver/al_cli_aux.al`, `compiler/lint/diag_codes.al` | Record first `(emitErrCode, errTok, errFnTok)` in `bst[82..84]` across the top `bst[31]` sites (`unboundIdent`, `arityMismatch`, `nonConstStackSpan`, `structOver64Words`, `ambiguousDotEnum`, `nonPlaceInout`, `deferLimit16`, `tupleOver8`, `constDecl`, `derefNonPtr`) and render exact `file:line:col` + reason + `help:`! | **-60% to -80%** of build/emit debug loops |
| **DX-2 (High ROI, ~100 LOC)** | `compiler/driver/al_capi_rt.al`, `compiler/driver/al_capi_ops.al`, `compiler/emit/llvm_ast_stmt.al` | 1) Print test names in `al test` (`[FAIL] test #3 "name"`). 2) Print failing `expect(...)` `file:line` in `al test` builds. 3) Print caller function & source location on `al capi: unresolved callee`. | **-50%** of test/debug repro loops |
| **DX-3 (High ROI, ~140 LOC)** | `compiler/verify/trust_boundary.al`, `compiler/verify/checker_walk.al`, `compiler/verify/ownership.al`, `compiler/driver/al_diag.al`, `compiler/lint/diag_fmt.al` | 1) Pinpoint exact `use`/`unsafe`/callee token on `E0204`/`E0205` (no more line-1 fallback). 2) Print actual CC score (`14/12`) on `W0016` and evaluated LHS/RHS on `#assert`. 3) Disjoint struct-field `inout` tracking `(varHash, fieldHash)`. 4) Warn on `@inline(always)` + `effects constant_time` leaf with non-CT callers (`W0206`). | Eliminates blind `E0204`/`E0205` hunts, `SmtWorkspace`-style workarounds, and future DIT perf traps |

---

## 4. Key Takeaway

The `al` compiler already does the hard formal work (RUP-certified interval proofs, affine/linear ownership, exhaustive `AstExprWalk`, CT-6/DIT enforcement, 2.4 s Stage-2 self-hosting). Surfacing the **already-known failure token, reason code, and actual values** at the 5 choke points above (`bst[31]`, `al test`, `E0204`/`E0205`, `unresolved callee`, `#assert`/`W0016`) is low-risk, zero-overhead on clean `-O2/-O3` builds, and will dramatically reduce iteration churn for both humans and agents.
