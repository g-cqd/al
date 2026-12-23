# `al` Threat Model & Trust Boundaries

This document states what the **100% pure-`al` self-hosted compiler (`compiler/`)** guarantees at each safety policy level, what sits inside the Trusted Computing Base (TCB), what is explicitly out of scope or tracked as open work today, and how every claim is checked.

## 1. Safety Policy Guarantees

Every module declares one of four ordered policies (`draft`, `safe`, `proven`, `sealed`), parsed and enforced in `compiler/verify/`:

| Policy | Memory & Type Safety | Formal Obligations (`compiler/verify/`) | `unsafe` / Raw Primitives | `effects constant_time` |
|---|---|---|---|---|
| `draft` | Type-checked, ownership, linearity, `Sendable` isolation | Best-effort; counterexamples still fail when checked | Allowed inside `unsafe { }` or `effects unsafe` | Checked when annotated |
| `safe` *(default)* | Static ownership, linearity, exclusivity, `Sendable` | Explicit `spec` obligations checked | Confined to `unsafe { }` or `effects unsafe` | Audited via `al cert-ct` / `--cert-ct` |
| `proven` | Same as `safe` | Explicit `requires`/`ensures`, bounded invariants, and protocol axioms verified with RUP proof checking (`sat_rup.al`, `rup_checker.al`) — see Section 4 for the 12 tracked open soundness gaps | Confined to explicit `unsafe` boundaries | Post-RA machine-code CT certification (`post_ra_ct.al`) |
| `sealed` | Same as `proven` | Same as `proven` + mandatory `--certify-rup` UNSAT proof checking | Strict FFI & audit boundary | Same as `proven` |

**`draft` and `safe` enforce static ownership, linearity, exclusivity, and type checks without requiring full formal proof discharge.**

## 2. Trusted Computing Base (TCB)

To accept a `proven` or `sealed` verdict today, you trust:

1. **Pure-`al` Self-Hosted Compiler (`compiler/`):** `219` pure-`al` modules (`lexer/`, `ast/`, `parser/`, `sema/`, `semir/`, `verify/`, `emit/`, `lint/`, `driver/`, all `<= 500` lines, ZERO Swift and ZERO C compiler source) verified via **3-Compiler Wheeler Diverse Double-Compiling** (`seed/verify_ddc.sh`: `Apple Clang 21` == `Homebrew LLVM Clang 23` == `GNU GCC 16` == `Stage-2 pure-al` bit-identical ARM64 object SHA-256).
2. **Formal Proof Checkers & Kernels (`compiler/verify/` & `std/formal/`):**
   - Built-in SAT/RUP prover & checker (`compiler/verify/sat_rup.al`, `rup_checker.al`, `rup_interval.al`) independently check UNSAT proof certificates under `--certify-rup`.
   - `std/formal/` provides standalone pure-`al` proof engines and checkers: linear `O(|proof|)` LRAT checker (`std/formal/lrat.al`), RUP checker (`std/formal/rup.al`), predicative MLTT kernel (`std/formal/kernel.al`, `kernel_term.al`, `kernel_conv.al`), `QF_ABV` SMT solver (`std/formal/smt_solver.al`), weak-memory RC11/ARMv8 checker (`std/formal/weak_memory.al`), and IEEE-754 `QF_FP` (`std/formal/ieee_fp.al`).
3. **Minimal Reproducible Bootstrap Seed (`seed/`):**
   - `seed/al_seed.c.gz` (`336 KB`, timestamp-free) pinned by `seed/al_seed.sha256` and independently cross-compiled by 3 distinct C11 compilers in `seed/verify_ddc.sh`.
4. **Backends & Toolchain (`compiler/emit/`, `compiler/driver/al_pure_llvm*.al`, `libLLVM` 23, `ld_prime`, OS kernel):**
   - Direct in-memory `LLVMBuild*` C-API + in-process ORC LLJIT + cross-target `x86_64` ELF & `wasm32` emitters + portable C11 emitter (`compiler/emit/c11_*.al`), plus standalone `std/compiler/` modules (`egraph`, `wasm_emit`, `metal_emit` with `AL-SEC-05` GPU race checker, `tpde_arm64` + `SeamTable`).
   - Post-RA machine-code constant-time certification (`compiler/verify/post_ra_ct.al`, `post_ra_ct_insn.al`, `al cert-ct` / `--cert-ct`) inspects emitted ARM64/x86-64 machine instructions after LLVM register allocation.
   - Native LLVM backend passes, system linker, libc, and OS kernel are trusted unless separately translation-validated.

## 3. Assets, Adversaries & Trust Boundaries

| Boundary / Channel | Adversary Model | Enforced Control |
|---|---|---|
| **Untrusted input bytes** (JSON, HTTP/1–3, TLS 1.3, Protobuf, TOML/YAML/KDL/CSV) | Crafted lengths, overflow triggers, deep nesting, malformed UTF-8 | Iterative bounded loops (`limit`), explicit `Span` bounds, RFC differential regressions (`conformance/run-all.sh`) |
| **Cryptographic secrets** (`secret T`, `effects constant_time`) | Timing, cache-line, Spectre v1, Apple Silicon M1–M4 DMP (GoFetch) | `speculative_load_hardening`, DIT/CSDB/LFENCE, `--split-secrets-dmp`, and post-RA machine-code audit (`al cert-ct` / `--cert-ct`) |
| **Foreign / raw boundaries** (`native fun`, `unsafe { }`, `effects unsafe`) | Memory corruption, data races, ABI mismatch | Explicit `unsafe { }` / `effects unsafe` annotations; audited by `al audit` and `al sarif` |
| **Concurrency & actors** (`actor`, `TaskGroup`, `async let`, `Sendable`) | Data races, actor reentrancy, deadlocks, un-awaited child tasks | Static actor isolation, `Sendable` / linear crossing checks (`compiler/verify/ownership*.al`), lock release across `await` |
| **Build & proof reproducibility** | Supply-chain compiler backdoors ("Trusting Trust") | 3-compiler Wheeler DDC (`seed/verify_ddc.sh`) + pinned `seed/al_seed.sha256` |

## 4. Explicit Non-Claims & Known Open Soundness Limits (Current State)

To keep every claim honest and auditable, `al` does **not** currently claim:

1. **Wave-1 soundness gaps (37/37) CLOSED; Wave-2 deep adversarial red-team uncovered 20 new gaps (`ae9f25d4`):** `scripts/test_verify_soundness.sh` now passes **`150 / 150`** (`11` new Wave-2 attacks caught & promoted to `fixtures/verify/reject/115..125`, `0` completeness XFAILs), while **20 newly discovered Wave-2 adversarial gaps (`fixtures/verify/xfail_gaps/38..57`)** are openly tracked and handed to `compiler/` — including **2 P0 silent runtime miscompilations** (`#38` `T4c` `10 % 6 → 0 ≠ 4` and `#39` `T2a` `25 % 10 → 15 ≠ 5` when a caller violates bit-level/relational `requires`), Phase 22 bypasses (`#40` secret in `switch` `if`-guard, `#41` macro hiding `unsafe`), narrow-width wrap (`i8`/`u16`/`u32`), `i64.min / -1`, shift `>= 64`, unchecked `+`/`*`, dynamic OOB `xs[i]`, inverted slice `xs[5..2]`, overlapping `inout` sub-spans, linear `defer` double-consume & `throw` leak, `local struct` in `enum`, `no_alloc` heap in `defer`, and `const` div-by-zero. Tracked live in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md) and [`IMPLEMENTATION_GAPS.md`](IMPLEMENTATION_GAPS.md).
2. **Scoped `local struct` non-escape is enforced (`35e82758`):** returning a `local struct` or embedding it inside a non-`local` struct is rejected (`rc=4`).
3. **No mechanical proof of compiler front-end or LLVM backend preservation:** Miscompilations in `compiler/` or LLVM itself are mitigated by differential testing, self-host fixed-point checks, and 3-compiler Wheeler DDC, not a mechanized theorem.
4. **IEEE-754 floating-point numerical accuracy bounds:** General float arithmetic is not bit-exact SMT-proved in `compiler/verify/` yet (`std/formal/ieee_fp.al` exists as a standalone library module).
5. **Unbounded stack / OOM outside `effects no_alloc, no_recursion`:** Functions without `effects no_alloc, no_recursion` may still trap on OS stack/heap exhaustion.
6. **External `native fun` contracts are axiomatized:** Calling C/OS/ObjC FFI trusts the foreign implementation to uphold its declared contract and memory safety.
7. **Hardware errata & physical attacks:** CPU microarchitectural bugs outside Spectre v1 / DIT / DMP, Rowhammer, EM/power DPA, and compromised OS kernels are outside scope.

## 5. Verification & Reproducibility

- Local CI mirror (ZERO Swift): `bash scripts/gate.sh` (`workflows`, `journal`, zero-Swift `seed/bootstrap.sh`, 3-compiler Wheeler DDC `seed/verify_ddc.sh`, pure-`al` lint + 500-line ceiling, `compiler/selfhost_verify.sh`, and `al_tests/run_all.sh`).
- Soundness history and closed/open items are tracked live in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md) and [`IMPLEMENTATION_GAPS.md`](IMPLEMENTATION_GAPS.md).
