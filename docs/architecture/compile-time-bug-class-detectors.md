# Compile-Time, Proof-System & Automated Gate Meta-Detectors

> **Status:** Architecture Blueprint (Round-6 Red-Team & Remediation Pass)  
> **Scope:** `/Users/gc/Developer/al` (`compiler/`, `std/`, `scripts/gate.sh`) and downstream consumers (`AemiWire` / `AlWire`)  
> **Principle:** Never stop at point-patching a single bug. Every confirmed finding class must yield a **general compile-time, static-analysis, proof-system, or automated differential/sanitizer detector** that makes the entire bug class structurally unshippable.

---

## Executive Summary: From Point Patches to Structural Elimination

Across Rounds 1–6 (crypto red-teaming, compiler self-hosting, C11 backend auditing, stdlib parser/codec auditing, and `AemiWire` live network sniffing), defects clustered into **six recurring root-cause classes**:

| # | Bug Class | Concrete Examples Observed | Structural Meta-Detector | Enforcement Point |
|---|---|---|---|---|
| **C1** | **Silent AST-Walker Blind Spots** | `c11_stmt` silently dropping `defer`; `switch_exhaust` skipping `if`/`binary`; `ownership` skipping nested receivers / `tupleLiteral` / `doCatch` | **Exhaustive `AstKind` Coverage Matrix & Total Dispatch Gate** | Compile-time (`al verify`) + `scripts/gate.sh` (`lint` / `selfhost`) |
| **C2** | **Token-Heuristic Trust-Boundary Bypasses** | `UnsafeEffectAudit` (`trust_boundary.al`) missing `UnsafeRawBuffer.*`, `rawPtr`, pointer fields, typealiases, and transitive `effects unsafe` calls; `BoundaryAudit` raw byte scanning | **AST + Interprocedural Call-Graph Effect Lattice (`EffectLattice`)** | Compile-time (`al verify`, `al build`, `al audit --boundaries`) |
| **C3** | **C11 Backend Semantic Drift & UB** | Missing `defer` on `break`/`continue`/`return`/`throw`, `Span(heap:)` leak/lifetime bugs, C11 identifier shadowing, signed overflow / aliasing UB, unsupported `compiler/` seed constructs | **C11 Differential + Dual-Pass ASan/UBSan & TSan Gate (`step_c11_diff`) + Compiler Seed-Safety Lint** | `scripts/gate.sh` (`c11-diff` + `lint`) |
| **C4** | **Memory-Safety, Data-Race & Undefined-Behavior Escapes** | Heap/stack OOB in `unsafe` FFI/runtime shims, use-after-scope/use-after-free in `Span(heap:)`, data races in `TaskGroup`/actor/channel/`Mutex` runtimes, shift/alignment/signed-overflow UB | **First-Class `--sanitize={asan,ubsan,tsan,all}` Mode (Native LLVM 23 Passes + C11 Clang) & Dual-Pass `step_sanitizers` Gate** | `al build` / `al test --sanitize=...` + `scripts/gate.sh` (`sanitizers`) |
| **C5** | **Crypto Side-Channel, DIT-Flush & Adversarial Edge-Case Regressions** | Inner `effects constant_time` on `@inline(always)` leaves causing 1,000+ `msr DIT` pipeline flushes; Ed25519 small-order torsion forgery (`A = O`); secret-dependent carry loop bounds; un-wiped error-path stack frames | **Lint `W0206` (`redundant_inline_dit`) + Mandatory `al cert-ct` Sweep + Wycheproof Adversarial Crypto Gate + Stack-Wipe Return-Path Audit** | `al lint` + `scripts/gate.sh` (`crypto-ct` / `soundness`) |
| **C6** | **Untrusted Parser / Codec Differential & Boundary Bugs** | Malformed JSON/RFC 8259, HPACK/HTTP, Proto3, TOML/YAML, DNS compression loops, `ScalarCodec` float/int edge values, fail-open fallback paths | **Automated Differential Fuzz & Conformance Oracle Gate (`step_conformance`)** | `scripts/gate.sh` (`conformance`) |
| **C7** | **Performance, Energy & Resource-Budget Regressions** | Regressing `std/crypto` below Apple CryptoKit latency/µJ, accidental heap allocations in `no_alloc` hot paths, DIT instruction bloat | **`al-bench --fail-regression` (Latency + Mach µJ/op + `kInst` + `DIT` Count) + `@budget` Static/Dynamic Gate** | `scripts/gate.sh` (`bench-gate`) / CI |

---

## Pillar 1: Compiler Self-Verification & `al lint` Meta-Rules

### 1.1 Exhaustive `AstKind` Coverage Gate (Eliminates Class C1)

**Root Cause:** `compiler/ast/arena.al` defines 56 dense `AstKind` constants (`0..55`). Whenever a new AST node is added (e.g., `deferStatement = 23`, `doCatchStatement = 25`, `tupleLiteral = 53`, `closureExpression = 54`), hand-written `if/else` chains in `compiler/emit/c11_stmt.al`, `compiler/verify/switch_exhaust.al`, `compiler/verify/ownership*.al`, `compiler/verify/const_check.al`, and `compiler/verify/spec_verify*.al` silently fall through to a no-op default.

**Meta-Detector Design:**
1. **Single-Source AST Enumeration (`compiler/verify/ast_walk.al`):**
   - Add `AstKind.maxKind() -> u32` (`55`) and `AstKind.category(k) -> u32` (`DECL = 1`, `STMT = 2`, `EXPR = 3`, `AUX = 4`).
   - Require every compiler analysis pass that inspects expressions to consume `AstExprWalk.directChildren(...)` and `AstExprWalk.directSubNodes(...)` instead of duplicating `AstKind` switches.
2. **Total-Dispatch Rule for Statement/Codegen Walkers:**
   - Every statement emitter (`C11StmtEmit`, LLVM emitter, `OwnershipStmts`, `SwitchExhaust`, `ConstCheck`) MUST dispatch with a `switch k` whose `default` branch either:
     - **Fails closed with a structured compiler ICE (`E0900: unhandled AstKind`)** in code generators (`c11_stmt.al`, `c11_expr.al`, LLVM lowering) — **never silently drops a node**; or
     - Explicitly lists every ignored `AstKind` in a documented `case` arm (e.g., `case AstKind.intLiteral(), AstKind.boolLiteral() { ... }`) so adding a new `AstKind` immediately triggers a completeness failure.
3. **Automated `AstKind` Completeness Meta-Test (`compiler/tests/ast_completeness_test.al`):**
   - Synthesizes a minimal `AstArena` node for every `k in 1..=AstKind.maxKind()` grouped by `category(k)` and drives:
     - `AstExprWalk.directChildren` / `directSubNodes` (proves every `EXPR`/`STMT` node either visits its children or is an explicit leaf),
     - `C11StmtEmit` / `C11ExprEmit` (proves no `STMT`/`EXPR` silently emits 0 bytes — it must either emit valid C11 or return an explicit unsupported error),
     - `OwnershipStack`, `SwitchExhaust`, `ConstCheck`, and `EffectLattice` (proves zero silent-skip regressions).
   - Wire into `scripts/gate.sh` (`step_selfhost` / `step_soundness`).

### 1.2 New `al lint` Rules (`compiler/lint/diag_codes.al`, `lint_checks.al`)

Add targeted, zero-false-positive lint diagnostics (extending `W0001..W0128` in `compiler/lint/diag_codes.al` into `W02xx` security/performance rules):

| Code | Rule Name | Trigger Condition | Why It Matters |
|---|---|---|---|
| **`W0206`** | `redundant_inline_dit` | A `private` or `@inline(always)` function (or curve/table loader like `ECDSAP256.loadCurve`) carries `effects constant_time` while called inside an outer `constant_time` scope — or an outer entrypoint emits `> 1` DIT prologue/epilogue pair (`@budget(maxDitPairs: 1)`) | Eliminates inner `mrs/msr DIT` pipeline flushes (~1,000+ stalls per op; confirmed by `R6-SEC-P1-2`: `ECDSAP256`/`ECDSAP384` `loadCurve` emitted `9` DIT insns in `signDigest`). |
| **`W0207`** | `compiler_seed_unsafe_construct` | Inside `compiler/**/*.al`: `Span<T> = [...]` stack array literal initialized via non-seed helper, `static let` mutable/composite globals, or any construct outside the verified C11 seed subset | Catches C11 bootstrap / Wheeler DDC regressions at `al lint` time (~200 ms) instead of 3 minutes into `step_bootstrap` / `step_ddc`. |
| **`W0208`** *(SemIR `check_ifc.al`)* | `secret_return_unwiped` | **SSA secret-taint + post-dominator CFG exit check in `compiler/semir/check_ifc.al`** (not syntactic `al lint`): any local `Span` tainted by secret inputs (including aliased copies via `copyBytes`) that exits via early `return` or `throw` without `defer { ConstantTime.wipe(...) }` or dominating wipe | Structurally catches CWE-226 residual secret stack frames (`ecdsa_p256.al`, `ecdsa_p384.al`, `ml_dsa_core.al`) with zero false positives on public buffers. |
| **`W0209`** *(SemIR `check_ifc.al`)* | `secret_dependent_loop_bound` | **SSA secret-taint check in `compiler/semir/check_ifc.al`**: inside `inCtScope`, a loop condition whose SSA operand is tainted by secret inputs (distinguishing public `msgLen` from secret carry/scalar values) | Structurally catches CWE-208 timing leaks (`for carry > 0 && pos < 8` in `ed25519_scalar.al`) without false-positiving on public `for i in 0..msgLen` loops in `ChaCha20`/`SHA256`. |
| **`W0210`** | `inline_budget_explosion` | `@inline(always)` transitive call tree exceeds compile-time instruction or transitive call-graph stack-frame budget (`@budget(maxInsns: N, maxStackBytes: M, maxTraps: 0, maxDitPairs: 1)`) | Prevents `R6-PERF-P0-1/2` disasters (`NistJac__jacAdd` 14,622-insn / 466 KiB `.text` / 16.4 s build blowup, and `MLDSA.sign` 134 KiB `___chkstk_darwin` stack frame). |
| **`W0211` / `E0212`** | `unchecked_float_to_int_cast` | Inside `proven mod`, a `f64`/`f32 as int` cast without an SMT-discharged **exact IEEE-754 strict power-of-two range guard** (`f64->u64`: `0.0 <= x && x < 2^64`; `f64->i64`: `-2^63 <= x && x < 2^63`; `f32->u32`: `0.0 <= x && x < 2^32`; `f32->i32`: `-2^31 <= x && x < 2^31` — avoids IEEE-754 `2^63 - 1` rounding UP to `2^63` and automatically implies finiteness!) | Prevents `R6-CONF-P0-1` (`ScalarCodec.putF64` silently saturating `|v| >= 1.8446744e13` across JSON/TOML/YAML) and eliminates `fptosi`/`fptoui` LLVM poison / C11 UB. |
| **`E0213`** | `unprovable_loop_limit` | Inside `proven mod`, distinguishes **bounded fuel loops** (`for cond limit K` sound iff post-loop `if cond` explicitly handles/returns truncation, e.g. `SimplexLra`/`WeakMemoryChecker`) from **unhandled / `prove_limit` loops** (`for cond prove_limit K` or missing post-loop truncation handling, which MUST discharge `initial_ranking_measure <= K` in `FormalSAT`) | Prevents `R6-CONF-P0-2` (`ScalarCodec.pow10Scale` silent truncation at `limit 320`) without breaking sound fuel-capped formal solvers (`DiffSpfa`, `SimplexLra`, `WeakMemoryChecker`). |
| **`W0212`** | `unread_out_status_slot` | Dataflow read-after-write check requiring callers to read populated out-span status/truncation slots (e.g., `decompose`'s `out[3]` trunc flag) and `@must_use` return values (scoped cleanly without banning integer return codes on `compare`/POSIX/CDCL) | Prevents `R6-CONF-P0-3` (`JSONNumber.compare` ignoring `out[3]` -> `JSONSchema` bypass; `JSONQuery.member` ignoring `2 = scratchTooSmall`; `JSONDecoder.slotStringSlice` missing `TapeSlot.flags == 0`). |
| **`W0213`** | `write_only_private_field` | A `private` struct field is written in one or more methods/initializers but never read anywhere in the struct/module | Catches unimplemented protocol spec rules masked by dead state (`HTTP2PseudoState.isHttpScheme` in `std/http/h2/h2_headers.al`). |
| **`E0214`** | `frontend_abi_or_label_mismatch` | Call-site labeled argument order mismatch or lowered generic monomorphization parameter-type mismatch caught in `al check` BEFORE LLVM IR emission | Eliminates `R6-CONF-P0-4` (`Dictionary<MyStruct, u64>`, `Set<MyStruct>`, and misordered labeled args in `JSONSchema.checkNumberRange` crashing `LLVMVerifyModule` exit 21). |

---

## Pillar 2: Sound AST + Interprocedural Trust-Boundary & Effect Lattice (Eliminates Class C2)

### 2.1 Why Token Heuristics Cannot Be Patched Incrementally

In `compiler/verify/trust_boundary.al`, `UnsafeEffectAudit` currently scans flat lexer tokens (`tokenKind(toks[k]) == 54` for `*`, plus a 7-name `isRawMemOp` string list). Similarly, `compiler/verify/boundary_audit.al` scans raw source bytes. This creates **six structural bypass vectors**:

1. **Unlisted raw intrinsics:** `UnsafeRawBuffer.makeSpan`, `UnsafeRawBuffer.loadU32`/`storeU32`, `rawPtr`, `copyBytes`, `memset`, `ptrAdd` bypass the 7-name `isRawMemOp` list.
2. **Non-parameter pointers:** A `*T` stored in a `struct` field, returned from a helper, or aliased via `typealias Ptr = *u8` has no `*` token inside the function's parameter list (`hasPointerParam == false`).
3. **Transitive `effects unsafe` calls:** Function `A` (declaring `spec { effects no_alloc }` without `unsafe`) calls helper `B` (declaring `spec { effects unsafe }`) — token scanning never inspects callees!
4. **Cross-module `proven mod` smuggling:** Re-exporting or calling a `native fun` / `unsafe` function through an intermediate module or `@export("C")` wrapper.
5. **String/comment false positives & misses in `BoundaryAudit`:** Raw byte matching cannot distinguish `unsafe` inside a doc comment/string literal from a real `unsafe { ... }` AST block.
6. **`unsafe` blocks without raw pointer params:** `unsafe { UnsafeRawBuffer.makeSpan(...) }` with `u64` integer-as-pointer FFI parameters bypasses `hasPtrParam`.

### 2.2 Unified Cross-Module Dual-Lattice Effect Engine (Consolidating `SemEffectCheck` + `EffectCaps` + `CrossCaps`)

Rather than creating a 4th parallel effect pass alongside `compiler/semir/check_effects.al` (`328L`), `compiler/verify/effect_caps.al` (`319L`), and `compiler/verify/cross_caps.al` (`421L`), **consolidate** `UnsafeEffectAudit`, `BoundaryAudit`, `EffectCaps`, `CrossCaps`, and `SemEffectCheck` into **ONE unified post-`@derive`/post-monomorphization cross-module CSR engine** (capacity `>= 8,192` functions, **fail-closed `.capacityOverflow`** — retiring the silent `if fnCount > 64 { return 0 }` bypass in `compiler/semir/pipeline.al`!):

```
  ┌─────────────────────────────────────────────────────────────────────┐
  │ 1. Bottom-Up Covariant Effect Lattice (u32 bitset, join = |)        │
  │    EFF_ALLOC | EFF_REC | EFF_IO_* | EFF_UNSAFE | EFF_NONDET |       │
  │    EFF_CT_FORBIDDEN (secret branch/div/mem-idx/async/alloc/IO)      │
  ├─────────────────────────────────────────────────────────────────────┤
  │ 2. Top-Down Contravariant Security Context (inCtScope: bool)        │
  │    Flows from `effects constant_time` roots -> transitive callees:  │
  │    asserts (effective(g) & (EFF_ALLOC|EFF_IO|EFF_CT_FORBIDDEN))==0  │
  │    WITHOUT forcing leaf callees to emit `MSR DIT` (`W0206` clean!)  │
  └─────────────────────────────────────────────────────────────────────┘
```

**Phase A — Intraprocedural AST/SemIR Effect Synthesis (zero heuristics):**
Walk every function body using `AstExprWalk` / SemIR and set `inferred |= EFF_UNSAFE` whenever **any** of the following AST facts occur:
1. Any `AstKind.unsafeBlock()` first-class AST node.
2. Any call to a `native fun` declaration.
3. Any member/call targeting `UnsafeRawBuffer` or `UnsafePointer`, or any expression whose resolved semantic type is `*T` (dereference, pointer arithmetic, pointer/int `as` cast, or `.rawPtr`).
4. Any `proven mod` containing `inferred & EFF_UNSAFE != 0` or calling a non-`proven` callee without an audited `@trusted_boundary` is **rejected at compile time (`E0210`)**.
5. **Hardened `@trusted_boundary` Contract:** Every `@trusted_boundary` function MUST carry `spec { requires ...; ensures ... }` + mandatory justification string, MUST match an explicit allowlist hash in `al.toml` under `al audit --boundaries --strict` (preventing silent proliferation), and is **unconditionally instrumented by ASan+UBSan+RTSan** (never elided).

**Phase B — Interprocedural Dual-Direction Fixed-Point Propagation (`O(|V| + |E|)` over unified CSR):**
1. Build one cross-module CSR call graph (`>= 8,192` functions, iterative Tarjan SCC for `EFF_REC`, fail-closed `.capacityOverflow`).
2. **Conservative Indirect-Call Soundness:** Until `SemaTable` supports effect-annotated function/protocol signatures, any unconstrained closure, function pointer, or existential protocol witness call MUST conservatively join **`EFF_ALLOC | EFF_REC | EFF_IO | EFF_NONDET`** (rejecting indirect calls inside `no_recursion`, `no_alloc`, or `constant_time` unless statically devirtualized!).
3. **Bottom-Up Fixed-Point (`E0211`):** $\text{effective}(f) = \text{inferred}(f) \cup \bigcup_{g \in \text{callees}(f)} \text{effective}(g)$. Reject if `effective(f)` violates `f`'s declared `spec { effects ... }` (`no_alloc`, `no_recursion`, omission of `unsafe`, etc.).
4. **Top-Down `inCtScope` Propagation:** Every callee `g` reachable from an `effects constant_time` root inherits `inCtScope = true`, asserting `(effective(g) & (EFF_ALLOC | EFF_IO | EFF_CT_FORBIDDEN)) == 0` AND flagging `g` as `FLAG_CT_CALLEE` in `.al_ct_syms` for interprocedural `al cert-ct v2` verification!
5. **Unified `al audit --boundaries`:** Reads directly from the unified `SemEffectCheck` summary table (0 false positives from comments/strings, 100% parity with `al verify`).

---

## Pillar 3: C11 Backend Automated Differential & Sanitizer Gate (Eliminates Class C3)

### 3.1 Root Cause of C11 Backend Bugs

`compiler/emit/c11_*.al` is the foundation of `al`'s Wheeler Diverse Double-Compiling (DDC) trust chain (`seed/verify_ddc.sh`). Because `seed/bootstrap.sh` only exercises the subset of `al` features used inside `compiler/`, general language features (`defer`, `throw`/`do-catch`, `break`/`continue` with live `defer`s, `Span(heap:)` cleanup, shadowing, struct/tuple return values, bitwise shifts near bit-width boundaries) can silently miscompile or emit C11 UB.

### 3.2 `scripts/test_c11_diff.sh` & `scripts/gate.sh` Step `c11-diff`

Add a fast, deterministic differential + sanitizer gate running on every PR and release:

1. **Corpus (`compiler/tests/c11_diff/*.al`):** Structured adversarial matrix covering:
   - **Control flow & RAII (`defer` + `Span(heap:)`):** `defer` firing in LIFO order on normal exit, early `return`, `break`, `continue`, nested loops, `switch` arms, and `throw` -> `do-catch`; verifies `0` leaks under ASan/LSan.
   - **Aliasing & shadowing:** `inout Span<T>` aliased to self or overlapping slices; shadowed `let`/`var` names in nested blocks; C11 keyword collisions (`restrict`, `register`, `auto`, `signed`, `inline`, `union`, `goto`, `typedef`).
   - **Arithmetic & UB edge cases:** wrapping operators (`+%`, `-%`, `*%`) on signed `i32`/`i64` (MUST lower to unsigned wrap-and-cast in C11 so `-fsanitize=undefined` never fires signed-overflow UB!), shifts by `0` and `width - 1`, `i64.min / -1` trapping semantics.
   - **Composite values:** nested `struct` literals, `tupleLiteral`, `enum` payloads, `sliceExpression`, `Span(stack: N)` bounds checks.
2. **Dual Compilation & Oracle Comparison (Both ASan+UBSan and TSan):**
   For every file `T.al` in the corpus:
   ```bash
   al run -O2 T.al > /tmp/llvm.out
   al emit-c T.al -o /tmp/T.c
   # Pass 1: Memory + Undefined Behavior (ASan + UBSan)
   clang -std=c11 -Wpedantic -Wall -Wextra -Werror \
         -fsanitize=address,undefined -fno-sanitize-recover=all \
         /tmp/T.c -o /tmp/T_c11_asan
   ASAN_OPTIONS=detect_stack_use_after_return=1:strict_string_checks=1 \
     UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1 \
     /tmp/T_c11_asan > /tmp/c11_asan.out
   diff -u /tmp/llvm.out /tmp/c11_asan.out

   # Pass 2: Data Races (TSan — separate binary due to incompatible shadow memory with ASan)
   clang -std=c11 -Wpedantic -Wall -Wextra -Werror \
         -fsanitize=thread -fno-sanitize-recover=all \
         /tmp/T.c -o /tmp/T_c11_tsan
   TSAN_OPTIONS=halt_on_error=1:second_deadlock_stack=1 \
     /tmp/T_c11_tsan > /tmp/c11_tsan.out
   diff -u /tmp/llvm.out /tmp/c11_tsan.out
   ```
   - **Zero warnings allowed** (`-Werror -Wpedantic`).
   - **Zero sanitizer findings allowed** (ASan memory errors / stack-use-after-return, UBSan signed overflow / shift / alignment / null-deref, TSan data races / lock-order inversions).
   - **Exact stdout + exit-code parity** between LLVM native backend and both sanitized C11 builds.
3. **Seed-Subset Guard:** `step_lint` runs `W0207` across `compiler/**/*.al` so seed-breaking constructs fail before bootstrap.

---

## Pillar 3B: First-Class ASan, TSan & UBSan Pipeline (`--sanitize`, Eliminates Class C4)

### 3B.1 Hardware/LLVM Constraint & CLI Contract

In LLVM/Clang, **AddressSanitizer (ASan) and ThreadSanitizer (TSan) are mutually exclusive within a single binary** because they claim overlapping virtual shadow-memory regions and intercept `malloc`/`free`/thread hooks incompatibly. ASan + UBSan **do** compose cleanly in a single binary.

`compiler/driver/al_cli.al`, `al_pkg.al`, and `al_project.al` already parse `--sanitize <mode>` as a value flag. Wire it end-to-end across `al build`, `al run`, `al test`, and `al emit-c`:

| Flag | Valid On | Behavior |
|---|---|---|
| `--sanitize=asan` | `build`, `run`, `test` | Emits `@llvm.lifetime.start/end` around scoped stack `alloca`s, attaches `"sanitize_address"`, runs LLVM 23 pre-cleanup pipeline `function(sroa,early-cse),asan<use-after-scope>,default<O1>`, and links `libclang_rt.asan_osx_dynamic.dylib` (macOS) / `-fsanitize=address` (Linux). |
| `--sanitize=ubsan` | `build`, `run`, `test` | LLVM 23 has **no `ubsan` NPM pass** (`opt --print-passes` verified): emits explicit frontend IR checks (`sadd.with.overflow`, shift-bound, float-cast, alignment, enum-discriminant, `--check-ffi-preconditions`) invoking `libclang_rt.ubsan_minimal_osx_dynamic.dylib` (`141 KiB`). |
| `--sanitize=rtsan` | `build`, `run`, `test` | Attaches `"sanitize_realtime"` onto every `effects no_alloc` / `@budget(maxHeapAllocs: 0)` function, runs LLVM 23 `rtsan,default<O1>` pass, and links `libclang_rt.rtsan_osx_dynamic.dylib` (`1.2 MiB`) — deterministic dynamic runtime oracle for `no_alloc` & lock-freedom across C/FFI/libc boundaries! |
| `--sanitize=asan,ubsan` | `build`, `run`, `test` | Combines un-elided ASan + UBSan (+ LSan) in one binary (**default Pass 1**; safe against UAF/UAR and prover bugs!). |
| `--sanitize=tsan` | `build`, `run`, `test` | Attaches `"sanitize_thread"`, runs `function(sroa,early-cse),tsan-module,function(tsan),default<O1>`, disables `--whole-program` atomic demotion, and links `libclang_rt.tsan_osx_dynamic.dylib` (macOS) / `-fsanitize=thread` (Linux). |
| `--sanitize=all` | `test` *(orchestrated dual-pass)* | Automatically builds & runs **Pass 1 (`--sanitize=asan,ubsan --check-leaks`)**, **Pass 2 (`--sanitize=tsan --concurrency=pct` + `std/formal/dpor.al` actor reentrancy)**, and **`--sanitize=rtsan`** on `no_alloc` suites in isolated binaries. |
| `--sanitize=asan,tsan` | *(rejected)* | Immediate fail-closed CLI error (`E0012`); `--cert-ct` + `--sanitize=asan|tsan` also rejected (`E0013`). |

### 3B.2 Native LLVM 23 Backend Integration (`al_llvm_opt.al`, `al_llvm_link.al`, `al_llvm.al`)

Zero external `clang` dependency is required for LLVM IR sanitization — `al` already drives LLVM 23 directly via `LLVMRunPasses` and already discovers the LLVM 23 runtime directory in `compiler/driver/al_llvm_link.al`:

1. **Flag Encoding (`al_llvm_opt.al`):**
   - Parse `--sanitize <val>` and `--sanitize=<val>` into a dedicated sanitizer mask (`SAN_ASAN = 1`, `SAN_UBSAN = 2`, `SAN_TSAN = 4`, `SAN_RTSAN = 8`, `SAN_ALL = 16`).
   - Preserve `"frame-pointer"="all"` + DWARF line info (`-g`) so `llvm-symbolizer`/`atos` renders exact `.al:line` stack traces on failure.
2. **IR Attributes, Lifetime Intrinsics & Canonical Pass Ordering (`al_llvm.al` / `al_llvm_opt.al`):**
   - **ASan (`SAN_ASAN`):** Emit `@llvm.lifetime.start.p0` / `@llvm.lifetime.end.p0` around scoped stack `alloca`s (so `asan<use-after-scope>` is genuinely active, not a no-op!), attach `"sanitize_address"`, and run `function(sroa,early-cse),asan<use-after-scope>,default<O1>` (instrumenting **before** destructive `O1` `DSE`/`InstCombine` can erase UB!).
   - **TSan (`SAN_TSAN`):** Attach `"sanitize_thread"`, run `function(sroa,early-cse),tsan-module,function(tsan),default<O1>`, and **forbid `--whole-program` atomic demotion** (`al_capi_rt_buf.al:237`) whenever `@export("C")` or `native fun` exists.
   - **UBSan (`SAN_UBSAN`):** Emit explicit frontend IR checks calling `libclang_rt.ubsan_minimal_osx_dynamic.dylib` handlers (zero NPM pass needed).
   - **RTSan (`SAN_RTSAN`):** Attach `"sanitize_realtime"` to every `effects no_alloc` / `@budget(maxHeapAllocs: 0)` function and run LLVM 23 `rtsan,default<O1>` pass + `libclang_rt.rtsan_osx_dynamic.dylib`.
   - **Mandatory Negative Self-Test Suite:** Every sanitizer (`ASan` heap/stack/use-after-scope, `UBSan` 5-bug suite, `TSan` data-race suite, `RTSan` hidden-`malloc` in `no_alloc` suite) MUST pass a planted-bug negative test proving the sanitizer actually fires!
   - **JIT Guard:** `al test --sanitize=...` automatically compiles to an AOT temporary executable via `ld_prime` rather than ORC LLJIT so Darwin dyld initializes `libclang_rt` interposers before `main`.
3. **Runtime Linking (`al_llvm_link.al`):**
   - Reuse the existing Clang runtime probe (`/opt/homebrew/opt/llvm/lib/clang/23/lib/darwin/` on macOS ARM64; fallback to Xcode/CLT darwin rt dir; `-fsanitize=...` on Linux):
     - `SAN_ASAN`: link `libclang_rt.asan_osx_dynamic.dylib` + `-rpath <rt_dir>`
     - `SAN_UBSAN` (alone): link `libclang_rt.ubsan_minimal_osx_dynamic.dylib` + `-rpath <rt_dir>`
     - `SAN_TSAN`: link `libclang_rt.tsan_osx_dynamic.dylib` + `-rpath <rt_dir>`
     - `SAN_RTSAN`: link `libclang_rt.rtsan_osx_dynamic.dylib` + `-rpath <rt_dir>`
   - Set fail-fast runtime defaults in `al test`:
     - `ASAN_OPTIONS=detect_stack_use_after_return=1:abort_on_error=1:symbolize=1`
     - `UBSAN_OPTIONS=print_stacktrace=1:halt_on_error=1`
     - `TSAN_OPTIONS=halt_on_error=1:second_deadlock_stack=1:history_size=7`

### 3B.3 Automated Gate Coverage (`scripts/gate.sh` `step_sanitizers`)

Run **all passes automatically** in `scripts/gate.sh` across the highest-risk surfaces:
1. **Pass 1 (`--sanitize=asan,ubsan --check-leaks`, un-elided pedantic):**
   - All `std/crypto/*.al`, `std/collections/`, `std/mem/`, `std/encoding/`, `std/http/`, `std/net/`, `std/ffi/`, plus `compiler/tests/c11_diff/*.al`.
   - **Prover-Soundness Differential Assertion:** Any ASan/UBSan fire on a `proven mod` function that passed `al verify` fails CI with a dedicated `PROVER_SOUNDNESS_BUG` diagnostic!
2. **Pass 2 (`--sanitize=tsan --concurrency=pct` + `std/formal/{dpor,weak_memory}.al`):**
   - All concurrent `std/concurrency/{atomic,sync,task,thread,worksteal,parallel,raft,session}.al` and `al_par` compiler driver tests (with `--whole-program` tested too!), paired with `std/formal/dpor.al` (`detectActorReentrancy`) and `std/formal/weak_memory.al` (RC11/ARMv8 atomic-ordering checks).
   - Multi-threaded C11 `al emit-c` suites (`pthread` + `AL_TLS` `_Thread_local` verification).
3. **Pass 3 (`--sanitize=rtsan`):**
   - All `effects no_alloc` / `@budget(maxHeapAllocs: 0)` `std/crypto/` & `std/net/lpm.al` suites, proving zero hidden allocations or blocking locks even across C/FFI/libc boundaries.
4. **Downstream `AemiWire` Integration:**
   - Run `swift test --sanitize=address` and `swift test --sanitize=thread` over `AlWireTests` (linked against matching sanitized `libal_wg.a` archives) to catch Swift↔`al` C-ABI buffer/concurrency bugs before Xcode archiving.

---

## Pillar 4: Automated Crypto, RFC Conformance, Proof & Perf/Energy Regression Gates (Eliminates Classes C5–C7)

### 4.1 Automated Post-RA Constant-Time & Adversarial Crypto Gate (`step_crypto_ct`)

Leverage `compiler/verify/post_ra_ct.al` (`PostRaCtCert`) directly in `scripts/gate.sh`:

1. **Per-Symbol `.al_ct_syms` Scoped `al cert-ct` Binary Sweep over `std/crypto/` (Fixes `R6-SEC-P1-1` & `R6-SEC-P1-2`):**
   - Emit a dedicated read-only metadata section (`__DATA_CONST,__al_ct_syms` on Mach-O / `.rodata.al_ct_syms` on ELF) listing the exact symbol name, code range `[start, end)`, and secret parameter register masks (`secretGprMask`, `secretVecMask`) for every `effects constant_time` function — solving `R6-SEC-P1-1` where whole-`.text` scanning generated `2,783` false violations from non-CT wrappers and public `Span.count` bounds traps.
   - Compile a harness referencing every `pub` `effects constant_time` entrypoint in `std/crypto/` (`X25519.scalarMult/publicKey`, `Ed25519.publicKey/sign`, `ECDSAP256.publicKey/signDigest`, `ECDSAP384.publicKey/signDigest`, `MLDSA.keyGen/sign`, `MLKEM.keyGen/encaps/decaps`, `AESGCM.seal/open`, `ChaCha20Poly1305.seal/open`, `XChaCha20Poly1305.seal/open`, `Blake2s.keyedHash/hmac256/kdf3`, `Argon2.hash`, `ConstantTime.*`) with `-O3 --lto=thin --target arm64`.
   - Run `PostRaCtCert.certifyScopedSymbols` and assert per symbol:
     - `branchVios == 0` (`SECRET_BRANCH`, including indirect `BR`/`BLR X_tainted`)
     - `divVios == 0` (`SECRET_VAR_LATENCY`)
     - `memIndexVios == 0` (`SECRET_MEM_INDEX`, including atomic `LDAR`/`STLR`/`LDADD`/`CAS [X_tainted]`)
     - `spillVios == 0` (`SECRET_DMP_SPILL`)
     - `ditCount >= 1` AND `ditCount <= maxDitPairs` (`1` prologue+epilogue pair — catches `R6-SEC-P1-2` `ECDSAP256`/`ECDSAP384` `loadCurve` emitting `9` DIT insns).
2. **ARM64 Adversarial Gadget Corpus for `PostRaCtInsn` (Fixes `R6-SEC-P0-2`):**
   - Maintain a permanent raw-opcode negative test suite (`compiler/tests/post_ra_ct_gadgets_test.al`) encoding every AArch64 side-channel gadget class — `CBZ`/`CBNZ`/`TBZ`/`TBNZ`/`B.cond`, **indirect branches `BR Xn` / `BLR Xn` / `BRAA` / `BLRAA`**, `UDIV`/`SDIV`, register-offset `[Xn, Xm]`, **acquire/release & LSE atomics `LDAR`/`STLR`/`LDAXR`/`STLXR`/`LDADD`/`SWP`/`CAS [X_tainted]`**, and unsplit 64-bit/128-bit secret spills — asserting `PostRaCtCert` rejects **100%** of them.
3. **Stateful Protocol & Sliding-Window Reference-Oracle Gate (Fixes `R6-SEC-P0-1` & `R6-SEC-P1-3`):**
   - **RFC 6479 `ReplayWindow` Differential Oracle:** Drive `ReplayWindow.accept` / `wouldAccept` against an unbounded mathematical `Set<u64>` reference oracle across boundary jumps (`64k ± {0, 1}`, `2047`, `2048`, `2049`, `u64.max - 20`), immediately catching ring-wrap aliasing bugs like `R6-SEC-P0-1` (32-word ring overwriting word 0 at `highest = 2048` while `delta < 2048` still re-accepts `[1..63]`).
   - **Packet / Wire Header Malformed-Version Fuzzing:** Fuzz `CryptoKeyRouter.extractIPv4Address` (`std/net/lpm.al`), `PacketHardening`, and `DNSSECCrypto` across all IP versions `0..15` (catches `R6-SEC-P1-3` accepting `version == 6`), truncated headers, and invalid IHL/length fields.
4. **Wycheproof Adversarial Crypto Regression Suite (`al_tests/crypto_adversarial.al`):**
   - Permanently codify all adversarial vectors tested in Round 5/6:
     - **Ed25519:** all 8 small-order torsion keys (orders 1, 2, 4, 8), negative zero (`x=0, sign=1`), `y = p`, `y = p+1`, non-canonical `S = L`, `S = L+1`, `S = 0xFF..FF`.
     - **X25519:** all RFC 7748 low-order points (must return `false` and wipe output).
     - **ECDSA P-256 & P-384:** `priv = 0`, `priv = n`, degenerate `Q = G` with `k ∈ {1..31}` (stresses `jacAdd`/`jacAddMixed` `h == 0` edge cases), off-curve `(0,0)`/`(1,1)`/`(p,0)`, out-of-range `r/s ∈ {0, n}`.
     - **ML-DSA-44/65/87:** non-zero trailing hint padding, `hintCount > ω`, non-monotonic hint limit array, `||z||_∞ >= γ_1 - β`, 1-bit tamper across `cTilde`/`z`/`h`.
     - **Zero-leak enforcement:** Run entire suite under `al test --check-leaks` (`0 allocs, 0 frees`).
5. **Optional Nightly `dudect` Timing CI:** Runs 3,000-trial trimmed Welch's $t$-test (`|t| < 4.5`) on Apple Silicon runners for `X25519`, `Ed25519.sign`, `ECDSAP256.signDigest`, `ECDSAP384.signDigest`, and `MLDSA.sign`.

### 4.2 Automated RFC / Parser / Codec Differential Fuzz, Law & Monotonicity Gate (`step_conformance`)

Every parser, wire-format codec, and generic container in `std/` (`std/json`, `std/http`/`hpack`/`chunked`, `std/proto`, `std/toml`, `std/yaml`, `std/time/iso8601`, `std/encoding/scalar_codec`, `std/crypto/dnssec`, `std/collections/`) must satisfy **five automated invariants**:
1. **Standard Official CTS & Differential Oracles:**
   - **JSON & JSONPath:** Full RFC 8259 / JSONTestSuite (`y_*` MUST accept, `n_*` MUST reject, `i_*` MUST NOT trap/crash/leak) + RFC 9535 JSONPath CTS.
   - **HTTP / HPACK:** RFC 7541 `hpack-test-case` + Huffman padding rejection + `HPACKStore.insertDynamicEntry` `requires dynBytes.count >= dynTable.maximumBytes` + `HTTP1ResponseParser` postcondition `!(framing == .untilEOF && keepAlive)` & `headersTooLarge` when `n > maximumHeaderBytes`.
   - **Proto3 / TOML / YAML / Unicode:** `ProtoStream` vs `ProtoIndex` differential parity fuzzer, official `toml-test` suite, YAML deep-nesting/duplicate-key rejection, and `UnicodeCaseFold` vs official Unicode `CaseFolding.txt`.
   - **`ScalarCodec` IEEE-754 Bit-Exact Round-Trip:** David Gay / `fast_float` differential oracle vs C `strtod`/`strtoll` across subnormals, `DBL_MAX`, `0`, `-0.0`, `NaN`, `±Inf`, `< 5e-7`, `>= 1.8446744e13`, and extreme-exponent strings (`0...1e5000`).
2. **Streaming Parser Prefix-Monotonicity Fuzzer (Catches `R6-CONF-P1-3`):**
   - For every valid encoded message `M` across `ChunkedCodec`, `HTTP1ResponseParser`, `HTTP2FrameParser`, `WebSocket`, and `ProtoStream`, assert that **every strict prefix `M[0..k)` (`0 <= k < M.count`) returns `.incomplete`** — never `.invalidChunk`/`.malformed` (catches `ChunkedCodec.decode` returning `invalidChunk` inside `chunk-ext`).
3. **`parse <-> format` Contract Symmetry & Algebraic Law Property Tests (Catches `R6-CONF-P0-3`, `R6-CONF-P1-5`):**
   - Pair every `parse` postcondition (`ensures`) with its matching `format` precondition (`requires`) — e.g., `RFC3339.parse` guarantees `[minimumSeconds(), maximumSeconds()]` after timezone shift.
   - Enforce algebraic laws on comparators/codecs: `compare(a, b) == 0 <==> equals(a, b)` (catches `JSONNumber.compare` ignoring truncation slots).
4. **Generic Container Monomorphization Smoke Matrix (Catches `R6-CONF-P0-4`):**
   - Compile & run every generic container (`Dictionary<K, V>`, `Set<T>`, `List<T>`, `RingBuffer<T>`) across key/element types `{u64, 1-field struct, multi-field struct, Str, Span<u8>}` to guarantee `LLVMVerifyModule` is structurally unreachable from valid `al` code.
5. **Seeded Mutation Fuzzing (`SeededRNG`, deterministic in CI):**
   - 1,000+ mutated inputs per parser run under `al test --check-leaks --sanitize=asan,ubsan` asserting **0 traps (`SIGTRAP`), 0 crashes, 0 sanitizer findings, 0 leaks, and bounded runtime**.
6. **Downstream Protocol Invariant Pattern (e.g., `AemiWire`):**
   - Security boundaries exposed by live sniffing (like XNU NECP `NEPacketTunnelProvider` socket exemption causing `en0` DNS leaks) are promoted directly into **TLA+ safety invariants with mandatory buggy-config refutation** (`NoDNSLeakOutsideTunnel` in `TunnelDataplane.tla`) AND **Swift Testing / `al test` adversarial suites** so no refactor can silently re-open the leak.

### 4.3 Performance, Energy & Memory-Efficiency Regression Gate (`step_bench_gate`)

Using `std/bench` / `al-bench --fail-regression` against pinned baselines (e.g. `benchmarks/baselines/arm64-apple-silicon.json`):
- **Metrics tracked per primitive:**
  1. **Median latency (`µs/op`)** — fail if > +8% regression vs baseline (or if any `std/crypto` asymmetric primitive falls behind Apple CryptoKit).
  2. **CPU energy (`µJ/op`)** via Mach `TASK_POWER_INFO_V2` (`task_energy`) on macOS ARM64 — fail if > +10% energy regression.
  3. **Retired instructions (`kInst/op`) & IPC** via `proc_pid_rusage` (`RUSAGE_INFO_V6`) — hardware-deterministic even under thermal throttling!
  4. **Heap allocations (`0` for `no_alloc` / `@budget(maxHeapAllocs: 0)`)** and **static `msr DIT` count** in `__TEXT,__text`.
- **Compile-Time Code-Size & Transitive Stack-Frame `@budget` Gate (Fixes `R6-PERF-P0-1/2`):**
  - Extend `@budget(...)` with `maxInsns: N`, `maxStackBytes: M`, and `maxDitPairs: K` verified on **release unsanitized (`-O2`/`-O3`, `sanMask == 0`)** Mach-O/ELF codegen:
    - Decodes **all 3 ARM64 prologue frame patterns** (`SUB SP, SP, #imm12[, LSL #12]`, pre-indexed `STP/STR`, AND **`MOVZ/MOVK X9 + BL ___chkstk_darwin + SUB SP, SP, X9`** used by macOS ARM64 for frames `>= 4096 B`!) and sums **transitive call-graph max stack depth** across non-recursive callees (`stackDepth(f) = local(f) + max stackDepth(g)`).
    - Verified by a mandatory negative test (`64 KiB` stack `Span` rejected by `@budget(maxStackBytes: 32768)`).
    - Catches `R6-PERF-P0-1` (`NistJac__jacAdd` 14,622-insn / 466 KiB `.text` / 16.4 s ThinLTO blowup from recursive `@inline(always)` expansion of `montMul`/`montSqr`).
    - Catches `R6-PERF-P0-2` (`MLDSA.sign` 134 KiB `___chkstk_darwin` stack frame — dangerous on iOS `NEPacketTunnelProvider` / secondary threads with 512 KiB stack limit and strict 50 MiB memory cap).
- **Why `kInst/op` + `DIT` count + stack frame bytes as primary CI gate:** Wall-clock time can jitter on shared CI runners, whereas **retired instruction count (`ri_instructions`), post-RA stack frame size, code size, allocation count, and static `msr DIT` count are deterministic** (~0.1% variance) and immediately catch accidental de-optimizations, inlining blowups, or re-introduced DIT barriers.

---

## Integration Plan into `scripts/gate.sh`

| Gate Step | New / Extended Check | Target Runtime | Blocks Merge? |
|---|---|---:|---|
| `step_lint` | Add `W0206` (`redundant_inline_dit`), `W0207` (`compiler_seed_unsafe_construct`), `W0208` (`secret_return_unwiped`), `W0209` (`secret_dependent_loop_bound`), `W0210` (`inline_budget_explosion`), `W0211`/`E0212` (`unchecked_float_to_int_cast`), `E0213` (`unprovable_loop_limit`), `W0212` (`ignored_sentinel_or_out_slot`), `W0213` (`write_only_private_field`), `E0214` (`frontend_abi_or_label_mismatch`) | < 0.4 s | Yes |
| `step_soundness` | Add `EffectLattice` interprocedural `unsafe`/`proven mod` tests + `ast_completeness_test.al` | < 3 s | Yes |
| `step_c11_diff` *(new)* | `al emit-c` -> `clang -std=c11 -Werror -Wpedantic` under **both** `-fsanitize=address,undefined` and `-fsanitize=thread` vs LLVM differential oracle | < 15 s | Yes |
| `step_sanitizers` *(new)* | Native `al test --sanitize=all` (Pass 1: un-elided `--sanitize=asan,ubsan --check-leaks` + `PROVER_SOUNDNESS_BUG` differential check; Pass 2: `--sanitize=tsan --concurrency=pct` over `std/concurrency/` + `std/formal/{dpor,weak_memory}.al` + `al_par`; Pass 3: `--sanitize=rtsan` on `effects no_alloc` suites) | < 30 s | Yes |
| `step_crypto_ct` *(new)* | `al cert-ct` binary sweep on `std/crypto/` (`0` violations + DIT budget) + Wycheproof adversarial crypto suite (`--check-leaks`) | < 8 s | Yes |
| `step_conformance` | Expand with RFC 8259 JSONTestSuite, HPACK/HTTP, Proto3, TOML/YAML, `ScalarCodec` differential & seeded fuzz tests (`--check-leaks`) | < 15 s | Yes |
| `step_bench_gate` *(opt-in / release)* | `al-bench --fail-regression` checking `kInst/op`, `µJ/op`, `µs/op`, `0` allocs, and static `DIT` count | ~20 s | Release / Nightly |

---

## Appendix A: Integrated Round-6 Red-Team Findings Mapping

### A.1 `thread-18` Round-6 Systemic Findings (Integrated)

| ID | Finding Summary | Root-Cause Class | Permanent Meta-Detector Mapped |
|---|---|---|---|
| **`R6-SEC-P0-1`** | `ReplayWindow` (`std/crypto/replay.al`) 32-word ring overwrites word 0 when `highest == 2048` while `delta < 2048` still re-accepts `[1..63]` | Stateful ring-buffer wrap aliasing | Pillar 4.1 #3: Stateful `ReplayWindow` differential oracle vs unbounded `Set<u64>` across `64k ± {0,1}`, `2047`, `2048`, `2049` (plus Z3/TLA+ ring-slot cardinality proof) |
| **`R6-SEC-P0-2`** | `PostRaCtInsn` misses indirect branches (`BR`/`BLR X_tainted`) and atomic memory ops (`LDAR`/`STLR`/`LDADD`/`CAS [X_tainted]`) | Incomplete ISA decoder coverage | Pillar 4.1 #2: Raw ARM64 adversarial gadget corpus (`post_ra_ct_gadgets_test.al`) asserting 100% rejection of every branch/div/atomic/mem-index/spill class |
| **`R6-SEC-P1-1`** | `al build-obj --cert-ct` rejects `al`'s own `std/crypto/` (`2,783` violations from non-CT wrappers + public `Span.count` traps) | Whole-section vs symbol-scoped CT certification | Pillar 4.1 #1: `.al_ct_syms` per-function symbol/taint metadata section + CI sweep across every `std/crypto/` CT entrypoint |
| **`R6-SEC-P1-2`** | `ECDSAP256`/`ECDSAP384` `loadCurve` emits redundant nested `MSR DIT` (`9` DIT insns inside `signDigest`) | Redundant inner DIT scope | Pillar 1.2 `W0206` (`redundant_inline_dit`) + `@budget(maxDitPairs: 1)` post-RA verification |
| **`R6-SEC-P1-3`** | `CryptoKeyRouter.extractIPv4Address` (`std/net/lpm.al`) accepts IPv6 packets (`version == 6`) without checking IPv4 nibble | Unvalidated wire-header version/length | Pillar 4.1 #3 + Pillar 4.2: All-versions (`0..15`) & truncated-header wire fuzzing gate |
| **`R6-PERF-P0-1`** | `NistJac__jacAdd` 14,622-insn `@inline(always)` blowup (`466 KiB` `.text`, `16.4s` build) | Unbounded transitive `@inline(always)` code explosion | Pillar 1.2 `W0210` + Pillar 4.3 `@budget(maxInsns: N)` post-RA code-size gate |
| **`R6-PERF-P0-2`** | `MLDSA.sign` `134 KiB` stack frame | Unbounded stack `Span` aggregation across signing helpers | Pillar 1.2 `W0210` + Pillar 4.3 `@budget(maxStackBytes: M)` post-RA stack-frame gate |

### A.2 `thread-17` Round-6 Conformance & Accuracy Findings (Integrated)

| ID | Finding Summary | Root-Cause Class | Permanent Meta-Detector Mapped |
|---|---|---|---|
| **`R6-CONF-P0-1`** | `ScalarCodec.putF64` (`(mag * 1e6 + 0.5) as u64`) saturates at `|v| >= 1.8446744e13` & zeroes `< 5e-7` across JSON/TOML/YAML | Unchecked float-to-integer narrowing cast | Pillar 1.2 `W0211`/`E0212` (SMT finiteness + range guard on `f64`/`f32 as int` in `proven mod`) + Pillar 4.2 #1 IEEE-754 bit-exact round-trip oracle |
| **`R6-CONF-P0-2`** | `ScalarCodec.parseF64` exponent truncation (`0...1e5000 -> 1.0`), 6-ULP drift on `DBL_MAX`, unsound `for ... limit 320` on `exp` | Unsound constant loop `limit K` + decimal FP drift | Pillar 1.2 `E0213` (`FormalSAT` discharging `init_measure <= K` for every `for ... limit K` in `proven mod`) + Pillar 4.2 #1 `strtod` differential oracle |
| **`R6-CONF-P0-3`** | `JSONNumber.compare` ignores `decompose` trunc flag `out[3]` -> bypasses `JSONSchema.checkNumberRange`; `JSONQuery.member` drops `2 = scratchTooSmall`; `JSONDecoder.slotStringSlice` omits `TapeSlot.flags == 0` | Multi-state integer sentinel / unread out-span status slot | Pillar 1.2 `W0212` (ban integer sentinels in `proven mod` in favor of exhaustive `enum`s + read-after-write check on status out-slots) + Pillar 4.2 #3 algebraic law `compare(a,b)==0 <==> equals(a,b)` |
| **`R6-CONF-P0-4`** | `Dictionary<MyStruct, u64>`, `Set<MyStruct>`, and misordered labeled args in `JSONSchema.checkNumberRange` pass `al check` and crash `LLVMVerifyModule` (exit 21) | Frontend-missed ABI / generic monomorphization / label-order check | Pillar 1.2 `E0214` (frontend label-order + lowered parameter ABI equality check before codegen) + Pillar 4.2 #4 generic instantiation smoke matrix (`u64`, 1-field struct, multi-field struct, `Str`, `Span<u8>`) |
| **`R6-CONF-P1-2/3/5/6/9`** | `HTTP1ResponseParser` `untilEOF && keepAlive` + `headersTooLarge`; `ChunkedCodec` split `chunk-ext` -> `invalidChunk`; `RFC3339.parse` timezone out-of-range; `HPACKStore` missing `dynBytes.count >= maximumBytes`; `ProtoStream` vs `ProtoIndex` drift; `HTTP2PseudoState.isHttpScheme` write-only field | Contract asymmetry, streaming prefix non-monotonicity, dead state masking spec rules | Pillar 1.2 `W0213` (write-only private struct field lint) + Pillar 4.2 #1–3 (prefix-monotonicity fuzzer, `parse <-> format` `requires`/`ensures` symmetry, `ProtoStream`/`ProtoIndex` parity, official CTS runners) |
