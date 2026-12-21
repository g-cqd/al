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

1. **Pure-`al` Self-Hosted Compiler (`compiler/`):** 116 transitive pure-`al` modules (`lexer/`, `ast/`, `parser/`, `sema/`, `semir/`, `verify/`, `emit/`, `driver/`, all `<= 500` lines, ZERO Swift or C compiler source) verified via **3-Compiler Wheeler Diverse Double-Compiling** (`seed/verify_ddc.sh`: `Apple Clang 21` == `Homebrew LLVM Clang 23` == `GNU GCC 16` == `Stage-2 pure-al` bit-identical ARM64 object SHA-256).
2. **Formal Proof Checkers & Kernels (`std/formal/`):**
   - Under `sealed` / `--rup` / LRAT: the CDCL solver (`std/formal/cdcl.al`) is **removed from the TCB for UNSAT** because `std/formal/lrat.al` (strictly linear `O(|proof|)` checker) and `std/formal/rup.al` independently verify UNSAT proof certificates.
   - Dependent-type proof terms are checked by the small trusted predicative MLTT kernel (`std/formal/kernel.al`, `kernel_term.al`, `kernel_conv.al`) with trustless `ReflectLRAT` bridge.
   - Weak-memory atomics & floating-point bit-exact models are available in `std/formal/weak_memory.al` (GenMC/TruSt RC11/ARMv8) and `std/formal/ieee_fp.al` (`QF_FP`).
3. **Minimal Reproducible Bootstrap Seed (`seed/`):**
   - `seed/al_seed.c.gz` (`232 KB`, timestamp-free) pinned by `seed/al_seed.sha256` and independently cross-compiled by 3 distinct C11 compilers in `seed/verify_ddc.sh`.
4. **Backends & Toolchain (`compiler/emit/`, `libLLVM` 23, `ld_prime`, OS kernel):**
   - Direct `LLVMBuild*` C-API + in-process ORC LLJIT + cross-target `x86_64` ELF & `wasm32` emitters, plus `std/compiler/` (`egraph`, `wasm_emit`, `metal_emit` with `AL-SEC-05` GPU race checker, `tpde_arm64` + `SeamTable`).
   - Native LLVM backend passes, system linker, libc, and OS kernel are trusted unless separately translation-validated.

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

- Local CI mirror (ZERO Swift): `bash scripts/gate.sh` (`workflows`, `journal`, zero-Swift `seed/bootstrap.sh`, 3-compiler Wheeler DDC `seed/verify_ddc.sh`, pure-`al` lint + 500-line ceiling, `compiler/selfhost_verify.sh`, and `al_tests/run_all.sh`).
- Soundness history and closed/open items are tracked live in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md).
