# `al` Soundness Record

A living ledger of every confirmed soundness defect (accepted invalid program, false `proven` verdict, cache leak, or safety bypass) discovered across Stage-0 (`Sources/`), `bootstrap/` (`al_pure`), and `std/`, together with its root cause and fix commit.

> **Policy:** Every soundness finding gets a permanent row here and a red-first regression test. Never delete historical entries; mark resolved rows `Closed` with their commit SHA and keep unresolved items `Open`.

## 1. Closed Soundness Findings (Verified Fixes on `main`)

### 1.1 Verifier, Proof Cache & Contract Soundness

| ID | Component | Failure Class | Fix Commit | Root Cause & Fix |
|---|---|---|---|---|
| **SR-01** | `AlVerify` (`Verifier+Havoc`) | False `proven` on unmodeled ops | `Verifier+Havoc.swift` | Unmodeled expressions/floats previously lowered to a fixed constant `0`, allowing false `ensures` to prove; replaced with fresh symbolic havoc variables. |
| **SR-02** | `AlVerify` (`FnReceiptCache`, RT-43) | 5 cache soundness leaks | `34b2629` | Contextual constants, chained constants, invariant methods, `--no-proof-cache`, and overloads/defaults could hit stale function receipts; folded full dependency Merkle digest and honored `--no-proof-cache`. |
| **SR-03** | `AlVerify` (`Verifier+Control`, RT-10-12) | `pathGuard` leak out of `defer` & closure return inside `defer` | `c5b13a7` | Guard conditions from `defer` leaked into outer obligations and closures returning inside `defer` bypassed checks; isolated `defer` path guards and rejected escaping returns. |
| **SR-04** | `AlVerify` / `AlCheck` (RT-AX-2P2) | 8 Stage-0 `invariant { ... }` soundness & encapsulation holes | `4f2b0ed` | Closed invariant bypasses across constructors, mutating methods, and field visibility boundaries. |
| **SR-05** | `AlVerify` / `AlCheck` (RT-AX-3-S0 / v2) | Protocol axiom soundness & vacuity gaps | `cc55c3e`, `9db0084` | Enforced fail-closed axiom purity, enum tag domains, enum-width switch defaults, IEEE-754 edge seeds, and vacuous-guard oracle rejection. |
| **SR-06** | `std/` (RT-19 & contracts) | Contradictory `requires` vs documented guards | `c7c4914` | Removed `requires` clauses that contradicted documented throwing/guard paths in `vec`, `CheckedMath`, `file`, `tcp`, `csprng`, and `reactor`. |

### 1.2 Constant-Time, Memory Safety, Ownership & Concurrency

| ID | Component | Failure Class | Fix Commit | Root Cause & Fix |
|---|---|---|---|---|
| **SR-07** | `AlEmitLLVM` (`ConstantTimeIRAuditor`, RT-7 H-3) | Apple Silicon DMP (GoFetch) taint gap | `ConstantTimeIRAuditor.swift` | Previous DMP check matched register names (`secret`/`key`); upgraded to forward SSA taint from all `secret`-typed parameters, flagging unmasked 64-bit stores into escaped pointers. |
| **SR-08** | `AlCheck` (`Checker+Effects`) | Unaudited raw primitives in `std/` & `bootstrap/` | `abcc356` | Removed `al.std.*`/`bootstrap.*` blanket exemption; wrapped ~1,100 raw calls across 79 files in explicit `unsafe { }` or `effects unsafe` and added `StdUnsafeGateTests`. |
| **SR-09** | `AlCheck` / `AlEmitLLVM` (RT-34) | Un-awaited `async let` actor deadlock at block exit | `2188e3c` | Normal block exit with un-awaited `async let` deadlocked enclosing actor; enforced structured join + added `--sanitize=thread` TSan support. |
| **SR-10** | `AlCheck` (linear & concurrency) | Linear consumption & `Sendable` crossing gaps | `c034c84`, `72e65b5`, `e39e6e5`, `013ca1d`, `a7a9699` | Enforced exact-once linear consumption on all paths, forbade closures from consuming outer linear values or borrowing temporaries, and gated cross-isolation transfers on `Sendable` / linear ownership. |
| **SR-11** | `AlCheck` / `AlParse` / `AlEmitLLVM` (RT-62..RT-69) | Family 1 actor setter isolation, nested `inout` places, protocol receiver modes | `955db40`, `9f2ec9e`, `8038e3e`, `d2ba7df`, `769898f`, `7fc4a1d` | Closed actor computed-setter isolation, linear temporary property reads, protocol receiver-mode mismatches, nested computed-setter & `inout` field write-back, property/method clashes, and assignment to undeclared names. |
| **SR-12** | `AlCheck` / `AlEmitLLVM` (RT-53..RT-55) | `defer`/linear/heap safety on `require()` & detached closures | `1b63bdb`, `3228752`, `694b900` | Fixed linear/defer cleanup on `require()` aborts and rejected `require()` inside detached closures, `TaskGroup`, `async let`, and `expectTrap`. |
| **SR-13** | `AlTest` / `AlProcess` (RT-41) | ORC worker FD leak & SIGPIPE crash | `ccc153e` | Serialized worker spawn with `FD_CLOEXEC` / `POSIX_SPAWN_CLOEXEC_DEFAULT` and `F_SETNOSIGPIPE`. |

### 1.3 Self-Hosted `bootstrap/` (`al_pure`) Soundness

| ID | Component | Failure Class | Fix Commit | Root Cause & Fix |
|---|---|---|---|---|
| **SR-14** | `bootstrap/semir/` (RT-AX-1A) | Proof-opt bitwidth/signedness, CT operand & narrow AbstractBV masking | `7e23335`, `2181ab7` | Fixed exact-width/signedness arithmetic, `zext` source bitwidth, `lshr` bitwidth, removed unsafe index-only `align 16`, hardened transitive secret taint and CT operand audit. |
| **SR-15** | `bootstrap/verify/` (RT-AX-2P1 / v2) | Invariant check bypasses in `al_pure` | `0e24499`, `1048fbb` | Fixed LIFO `defer`, field-vs-field fail-closed predicates, `extend`, memberwise constructors, ternary/switch/doCatch ctor scan, 17th-defer fail-closed bound, and 2-field cycles. |
| **SR-16** | `bootstrap/verify/` (RT-69..RT-70) | Linear-value & skipped-expression fail-open gaps in `al_pure` | `f409592`, `7fc4a1d`, `d373cf5` | Added fail-closed handling for skipped expressions, lexical block scoping, ownership exclusivity, and linear-value tracking before codegen. |

## 2. Known Open Soundness & Assurance Hardening Items

| ID | Component | Description | Tracking |
|---|---|---|---|
| **OPEN-01** | `AlVerify` (`ProofCache.swift`) | **Closed** (`t248`): `ProofCache` now embeds `currentBuildStamp` (SHA-256 of running binary) in envelope v3, writes via POSIX `O_CREAT \| O_EXCL \| O_NOFOLLOW` `0600` + `fsync` + `rename` (`ProofCache+AtomicIO.swift`), and `scripts/gate.sh` passes `--no-proof-cache` for clean coverage/pkg verdicts. | `t248` (Closed) |
| **OPEN-02** | `al-audit` (new target) | **Closed** (`t247`): standalone `AlAuditKernel` + `al-audit` executable (`verify-smt`, `diff --baseline`, `show`) links only `FormalSAT`/`FormalSupport`, `AemiDigest`, and `AemiJSON` (enforced by `AlAuditKernelTests`). | `t247` (Closed) |
| **OPEN-03** | `AlVerify` (`MutationAuditor.swift`) | **Closed** (`t250`): added MutDafny-style specification-clause mutation (`MutationAuditor.auditSpecifications`: `drop-requires`, `negate-ensures`, `tighten-ensures`) detecting redundant preconditions, vacuous postconditions, and slack bounds. | `t250` (Closed) |
| **OPEN-04** | `AlCheck` (`Checker+Concurrency.swift:43`) | **Closed** (`t264`): narrowed `outerUnsafeMutableBindings` from `ctx.isUnsafe` to `ctx.inUnsafeBlock` (requiring explicit `unsafe { }` for racy concurrent captures) and surfaced `unsafeSendableTypes` in `TrustBoundaryAuditor` text + JSON manifests. | `t264` (Closed) |
| **OPEN-05** | `AlEmitLLVM` (`LLVMEmitter+TimingSafe.swift`) | **Closed** (`t252`): added `LLVMEmitter+SplittingSecrets.swift` (`splitSecretsForDMP: true`) lowering 64-bit `secret` `Span` stores/loads on `darwinArm64` into split 32+32-bit volatile half-stores and register reassembly (defeating Apple Silicon M1–M4 DMP/GoFetch and passing `ConstantTimeIRAuditor`). | `t252` (Closed) |
| **OPEN-06** | `bootstrap/` (`al_pure`) | **Closed (`t265` + `t270`):** closed ternary linear branch agreement (`ownership.al`), discarded linear temporaries (`ownership_linear.al` + `ownership_stmts.al`), `break`/`continue` loop-scope linear leaks (`state[4]` loop floor), non-linear struct containing linear field (`checkStructLinearFields`), and linear field partial moves (`consume s.field` invalidating parent root), all locked in `bootstrap/selfhost_verify.sh` with Wheeler DDC green! | `t265`, `t270` (Closed) |
