# `al` Threat Model & Trust Boundaries

This document states what `al` guarantees at each safety policy level, what sits inside the Trusted Computing Base (TCB), what is explicitly out of scope today, and how every claim is checked.

## 1. Safety Policy Guarantees

Every module declares one of four ordered policies (`AlParse.SafetyPolicy`):

| Policy | Memory & Type Safety | Formal Obligations (`AlVerify`) | `unsafe` / Raw Primitives | `effects constant_time` |
|---|---|---|---|---|
| `draft` | Type-checked, ownership, linearity, `Sendable` isolation | Best-effort (`deferred` permitted; counterexamples still fail) | Allowed inside `unsafe { }` or `effects unsafe` | Checked when annotated |
| `safe` | Full static memory safety, linearity, exclusivity, `Sendable` | Safety obligations checked; unmodeled constructs may defer | Confined to `unsafe { }` or `effects unsafe` | IR-audited (`ConstantTimeIRAuditor`) |
| `proven` | Same as `safe` | **Zero `deferred` allowed:** every overflow, div-by-zero, shift, bounds, invariant, `requires`, `ensures`, and protocol axiom obligation must be UNSAT | Confined & recorded in `TrustBoundaryAuditor` | Full SLH + DIT/CSDB/LFENCE + DMP audit |
| `sealed` | Same as `proven` | Same as `proven` + RUP UNSAT proof certificates independently checked by `AemiFormal.RUPChecker` (`--rup`) | Zero un-audited raw FFI; release receipts mandatory | Same as `proven` |

Unlike systems where unproved dev builds weaken memory safety, **`draft` and `safe` enforce full static ownership, linearity, exclusivity, and `Sendable` checks without running the SMT verifier**.

## 2. Trusted Computing Base (TCB)

To accept a `proven` or `sealed` verdict today, you trust:

1. **Front End & Type Checker (`AlLex`, `AlParse`, `AlCheck`):** Rust/Swift-style Swift 6.4 Stage-0 compiler (or self-hosted `bootstrap/` verified by Wheeler DDC: `Stage-1 == Stage-2 == C11` in `bootstrap/selfhost_verify.sh`). Surface-to-SMT semantic equivalence is tested via differential and red-team suites, not mechanically proved.
2. **VC Encoder (`AlVerify`):** Translates `CheckedModule` to `QF_BV` / `QF_ABV` SMT-LIB2 obligations with cone-of-influence slicing (`Verifier+Slice.swift`), temporal prefix slicing (`assumptionPrefix`), vacuity/satisfiability checks (`Verifier+Vacuity.swift`, `Verifier+SpecSat.swift`), and sound havoc for unmodeled values (`Verifier+Havoc.swift`).
3. **Solver & Proof Checker (`AemiFormal`):**
   - Under `proven`: `FormalSAT.SMTSolver` (pure Swift, zero Z3 dependency).
   - Under `sealed` / `--rup`: `FormalSAT` is **removed from the TCB for UNSAT** because `AemiFormal.RUPChecker` independently validates the emitted RUP UNSAT proof trace.
4. **Proof Cache (`ProofCache.swift`, `Verifier+FnCache.swift`):**
   - In-process and disk cache (`proofs.json`) uses SHA-256 integrity envelopes, `O_NOFOLLOW`, constant-time digest checks, and refuses to restore `::rup::` keys from disk.
   - **Audit rule:** For a verdict of record, pass `--no-proof-cache` (cache is excluded from the TCB).
5. **Backends & Toolchain (`AlEmitLLVM`, `AlEmitC`, `AlEmitMetal`, `AlLink`, LLVM/Clang, OS kernel):**
   - `ConstantTimeIRAuditor` audits emitted LLVM IR for `speculative_load_hardening`, DIT/CSDB (`darwinArm64`) or `lfence` (`linuxX86_64`), absence of `sdiv`/`udiv`/`srem`/`urem`, VellSSLH `%slh_idx` span masking, and unmasked 64-bit Apple Silicon DMP secret stores.
   - Native LLVM backend passes (`opt`/`llc`), system linker, libc, and OS kernel are trusted unless separately translation-validated.
6. **Self-Hosted Bootstrap Seed (`Sources/CAlBootstrap/`):** Verified against Stage-0 and `al_pure` via `scripts/gate.sh seed selfhost` (Wheeler Diverse Double-Compiling).

## 3. Assets, Adversaries & Trust Boundaries

| Boundary / Channel | Adversary Model | Enforced Control |
|---|---|---|
| **Untrusted input bytes** (JSON, HTTP, TLS, Protobuf, HTML, Markdown, CSV) | Crafted lengths, overflow triggers, deep nesting, malformed UTF-8 | Bounds/overflow obligations in `AlVerify`; iterative bounded loops (`limit`); explicit `untrusted` / `Span` bounds |
| **Cryptographic secrets** (`secret T`, `effects constant_time`) | Timing, cache-line, Spectre v1, Apple Silicon M1–M4 DMP (GoFetch) | Static taint forbids secret branches/indices; `ConstantTimeIRAuditor` checks SLH + DIT/CSDB/LFENCE + DMP 52-bit bound; `no_div` |
| **Foreign / raw boundaries** (`native fun`, `unsafe { }`, `unsafe Sendable`) | Memory corruption, data races, ABI mismatch | Confined to explicit `unsafe { }` / `effects unsafe` (enforced across `std/` and `bootstrap/`, commit `abcc356`); enumerated by `TrustBoundaryAuditor` and `al audit --sendable` |
| **Concurrency & actors** (`actor`, `TaskGroup`, `async let`, `Sendable`) | Data races, actor reentrancy, deadlocks, un-awaited child tasks | `Sendable` / linear crossing checks (`02b91bb`, `013ca1d`, `a7a9699`); `selfChangesWithinExpression` havoc across `await`; bounded join checks (`2188e3c`) |
| **Disk proof cache & test workers** | Symlink/TOCTOU tampering, stale cache verdicts, FD leaks | `O_NOFOLLOW`, `0600`/`0700`, `flock`, SHA-256 envelope; `FD_CLOEXEC`/`POSIX_SPAWN_CLOEXEC_DEFAULT` (`ccc153e`) |
| **Weak or vacuous contracts** (human or AI-authored) | False `requires` proving any `ensures`; weak `ensures` hiding bugs | `Verifier+Vacuity.swift`, `Verifier+SpecSat.swift`, `MutationAuditor` (`al audit --mutate`), `.buggy.al` negative tests |

## 4. Explicit Non-Claims & Known Limits (Current State)

To keep every claim honest and auditable, `al` does **not** currently claim:

1. **No mechanical proof of Stage-0 Swift front-end or LLVM backend preservation:** Miscompilations in `AlParse`/`AlCheck`/`AlEmitLLVM` or LLVM itself are mitigated by differential testing, ABI snapshots (`ABISnapshotTests`), and Wheeler DDC, not a mechanized theorem.
2. **IEEE-754 floating-point arithmetic is havoced in `QF_BV` (`Verifier+Havoc.swift`):** Float operations do not prove numerical accuracy bounds yet (protocol axioms on floats use seeded edge-case oracles, `cc55c3e`).
3. **Unbounded stack / OOM is not ruled out outside `effects no_alloc, no_recursion`:** Functions with `effects no_alloc, no_recursion` forbid dynamic allocation and recursion; other functions may still trap on OS stack/heap exhaustion.
4. **External `native fun` contracts are axiomatized:** Calling C/OS/ObjC FFI trusts the foreign implementation to uphold its declared contract and memory safety.
5. **ARMv8 weak-memory reordering on lock-free atomics:** `std/concurrency/atomic.al` is not yet model-checked under ARMv8 relaxed memory (planned in Wave 3.2).
6. **Hardware errata & physical attacks:** CPU microarchitectural bugs outside Spectre v1 / DIT / DMP, Rowhammer, EM/power DPA, and compromised OS kernels are outside scope.

## 5. Verification & Reproducibility

- Local CI mirror: `scripts/gate.sh` (workflows, build, swift-format, swiftlint, `swift test`, `al lint`, `al test std/`, `al doc --check`, `al coverage`, seed drift, Wheeler DDC `selfhost_verify.sh`, `al pkg check`).
- Soundness history and open items are tracked live in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).
