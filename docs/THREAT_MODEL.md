# `al` Threat Model & Trust Boundaries

This document states what the **100% pure-`al` self-hosted compiler (`compiler/`)** guarantees at each safety policy level, what sits inside the Trusted Computing Base (TCB), what is explicitly out of scope or tracked as open work today, and how every claim is checked.

## 1. Safety Policy Guarantees

Every module declares one of four ordered policies (`draft`, `safe`, `proven`, `sealed`), parsed and enforced in `compiler/verify/`:

| Policy | Memory & Type Safety | Formal Obligations (`compiler/verify/`) | `unsafe` / Raw Primitives | `effects constant_time` |
|---|---|---|---|---|
| `draft` | Type-checked, ownership, linearity, `Sendable` isolation | Best-effort; counterexamples still fail when checked | Allowed inside `unsafe { }` or `effects unsafe` | Checked when annotated |
| `safe` *(default)* | Static ownership, linearity, exclusivity, `Sendable` | Explicit `spec` obligations checked | Confined to `unsafe { }` or `effects unsafe` | Audited via `al cert-ct` / `--cert-ct` |
| `proven` | Same as `safe` | Explicit `requires`/`ensures`, bounded invariants, and protocol axioms verified with RUP proof checking (`sat_rup.al`, `rup_checker.al`) — all `92/92` tracked soundness gaps closed (`208/208` PASS, `0` XFAILs) | Confined to explicit `unsafe` boundaries | Post-RA machine-code CT certification (`post_ra_ct.al`) |
| `sealed` | Same as `proven` | Same as `proven` + mandatory `--certify-rup` UNSAT proof checking | Strict FFI & audit boundary | Same as `proven` |

**`draft` and `safe` enforce static ownership, linearity, exclusivity, and type checks without requiring full formal proof discharge.**

## 2. Trusted Computing Base (TCB)

To accept a `proven` or `sealed` verdict today, you trust:

1. **Pure-`al` Self-Hosted Compiler (`compiler/`):** `243` pure-`al` modules (`lexer/`, `ast/`, `parser/`, `sema/`, `semir/`, `verify/`, `emit/`, `lint/`, `driver/`, all `<= 500` lines, ZERO Swift and ZERO C compiler source) verified via **3-Compiler Wheeler Diverse Double-Compiling** (`seed/verify_ddc.sh`: `Apple Clang 21` == `Homebrew LLVM Clang 23` == `GNU GCC 16` == `Stage-2 pure-al` bit-identical ARM64 object SHA-256).
2. **Formal Proof Checkers & Kernels (`compiler/verify/` & `std/formal/`):**
   - Built-in SAT/RUP prover & checker (`compiler/verify/sat_rup.al`, `rup_checker.al`, `rup_interval.al`) independently check UNSAT proof certificates under `--certify-rup`.
   - `std/formal/` provides standalone `proven mod` pure-`al` proof engines and checkers: linear `O(|proof|)` LRAT checker (`std/formal/lrat.al`, `lrat_ops.al`), **10 GiB streaming General LRAT + Extended-Resolution RAT verifier** (`std/formal/lrat_stream.al`, `lrat_stream_io.al`, `lrat_stream_rat.al`, up to `10 GiB` / `16,777,215` vars with in-place arena compaction), RUP checker (`std/formal/rup.al`), Lean-style predicative MLTT kernel (`std/formal/kernel.al`, `kernel_term.al`, `kernel_conv.al`), TLA+ WF/SF/Emerson-Lei liveness checker (`std/formal/liveness.al`, up to `1,048,576` states), `QF_ABV` SMT solver (`std/formal/smt_solver.al`), weak-memory RC11/ARMv8 checker (`std/formal/weak_memory.al`), and IEEE-754 `QF_FP` (`std/formal/ieee_fp.al`).
   - **5-Oracle External Official Differential Verification (`scripts/test_proof_differential.sh`, `25/25` PASS, `126+` cross-oracle & adversarial checks, `0` soundness bugs, `2e82f066` & `fee1b106` + `DiffGraph` `41/41` & `Octagon` `18/18` Z3 5.3.1 checks in `scripts/test_blood_parity_phase30.sh` & `scripts/test_bsota_phase31.sh`, `68356804` / `a6938744`):** `al`'s `LratChecker`, `LratStreamChecker`, `RupChecker`, `CdclEngine`, `SmtSolver` (`certifyRup: true`), `DiffGraph`, `Octagon`, `LivenessChecker`, and `MlttKernel` are verified against **5 independent external official oracles** — `Kissat 4.0.5`, `marijnheule/drat-trim`, `marijnheule/lrat-check`, `Z3 5.3.1`, and `TLA+ TLC 2.19` (`10/10` forward Kissat→drat-trim→lrat-check, `6/6` reverse `al CdclEngine` RUP → official `drat-trim` & `lrat-check`, `24/24` adversarial LRAT mutations + `5/5` adversarial RAT forgeries + SAT forged RUP, `27/27` LRAT/RUP edge/scale tests up to `100k` vars & `5,000`-deep chains, `4/4` default Kissat full-inprocessing + extended-resolution RAT proofs, `22/22` `QF_BV` + `41/41` `DiffGraph` + `18/18` `Octagon` `QF_LIA`/`QF_BV64`/overflow/forged-Farkas checks matching `Z3 5.3.1`, `12/12` TLA+ WF/SF/Emerson-Lei models matching `TLC 2.19` + `10,000`-state/`20,000`-edge ring check, and `16/16` adversarial `MlttKernel` checks closing 3 kernel soundness bugs). Pre-`dlopen` Merkle build seals (`al_pure_seal.al`, `0942546a`) hash `al.toml` alongside all sources and outputs so capability tightening invalidates cached builds immediately.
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
| **Foreign / raw boundaries** (`native fun`, `unsafe { }`, `effects unsafe`) | Memory corruption, data races, ABI mismatch | Explicit `unsafe { }` / `effects unsafe` annotations; audited by `al audit --boundaries [--binary <exe>]` (post-link Mach-O/ELF `nm -u` symbol & raw ARM64 `SVC` syscall instruction audit, `P31-3`, `ff134c44`), `al audit --caps al.toml` (`[capabilities]` & `ffi_symbols` allowlist, also enforced by `al pkg check`), and `al sarif` |
| **Concurrency & actors** (`actor`, `TaskGroup`, `async let`, `Sendable`) | Data races, actor reentrancy, deadlocks, un-awaited child tasks | Static actor isolation, `Sendable` / linear crossing checks (`compiler/verify/ownership*.al`), lock release across `await` |
| **Build & proof reproducibility** | Supply-chain compiler backdoors ("Trusting Trust") | 3-compiler Wheeler DDC (`seed/verify_ddc.sh`) + pinned `seed/al_seed.sha256` |

## 4. Explicit Non-Claims & Known Open Soundness Limits (Current State)

To keep every claim honest and auditable, `al` does **not** currently claim:

1. **All 92 tracked adversarial soundness gaps (Wave 1, Wave 2 & Phase 34–47 Round-2 Deep Adversarial Fortress) are CLOSED (`1cc1b69a` / `4685a84e` / `fff9033a` / `3eaf1c41`):** `scripts/test_verify_soundness.sh` passes **`208 / 208`** (`183` active reject fixtures incl. `reject/146..183` covering intra- & multi-hop cross-module `effects io.*`, `@budget(maxTraps, maxHeapAllocs)`, local/cross-module `reflect.*`, flat & recursive CT-6 `Wire.symHasSecretBit()` firewall on `secret` `: Equatable`/`: Hashable`, manual-`==`/auto-`Hashable` contract enforcement, sticky `~Sendable` dominance, and transitive `SendableCheck` across aliases/ternaries/subscripts/`async let` return-edges/mutable outer `var` write races/nested concurrency/`test` blocks/`actor`/`extend Actor`/`actor init`/fields, `11` positive contrasts, `14` toolchain/Post-RA CT/RUP/MutDafny/@derive/SR-23/SR-30/trust-boundary claims) with **`0` soundness XFAILs** and **`0` completeness XFAILs** — covering `div/0`, narrow & wide wraparound, `i64.min / -1`, shifts, `T4c`/`T2a` call-site verification + runtime guards, secret `switch` `if`-guards, macro `unsafe` audit, linear `defer`/`throw` safety, `local struct` enum escape, sub-span aliasing, and cross-module `proven mod` `TrustBoundary`. Ongoing verification history is recorded in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md) and [`IMPLEMENTATION_GAPS.md`](IMPLEMENTATION_GAPS.md).
2. **Scoped `local struct` non-escape is enforced (`35e82758`):** returning a `local struct` or embedding it inside a non-`local` struct is rejected (`rc=4`).
3. **Compiler back-end translation validation (Tiers C1–C5 ALL LIVE under `--strict`; incremental IR/ISA coverage):** Miscompilations in `compiler/` or LLVM are mitigated by differential testing, self-host fixed-point checks, 3-compiler Wheeler DDC, and the pure-`al` `QF_BV` + `RupChecker` Beat-CompCert certification stack (`scripts/test_cert_compcert.sh --strict`, **`5/5` mandatory PASS + `4/4` CLI gates `GREEN-DONE`**):
   - **`C1` `std/formal/llvm_tv.al`** (`93cf6ddb`): Alive2-style `QF_BV` + `RupChecker` validator for `W8`, `W15`, `W16`, `W17`, `Z3`, and `add nuw` with concrete counterexample refutation.
   - **`C2` `std/formal/llvm_ir_lift.al`** (`cb8cabe9`) + **`C3a/C3b` `al cert-llvm` / `al build --cert-llvm`** (`e916804c`): real pre-opt vs. post-opt LLVM IR parser and symbolic lifter proving `pre.ll <= post.ll` with RUP certificates directly from the CLI.
   - **`C4` `std/formal/arm64_lift.al`** (`cb8cabe9`) + **`C4b` `al cert-asm`** (`e916804c`): real 32-bit ARM64 machine-word symbolic lifter proving emitted `-O3` ARM64 binary code (`mov #57; mul; lsr #9`, `sub #1; and`) refines its spec with RUP certificates and refutes corrupted instructions.
   - **`C5` `al build --cert-tpde`** (`e916804c`): zero-LLVM TCB single-pass TPDE certified build mode.
   - *Scope note:* Translation validation currently covers straight-line scalar/bitvector arithmetic and PCO-transformed kernels lifted by `LlvmIrLift`/`Arm64Lift`; arbitrary general-purpose LLVM IR loops and heap-aliasing memory graphs remain outside full mechanized equivalence coverage ([`docs/architecture/beating-compcert-certified-compilation.md`](architecture/beating-compcert-certified-compilation.md)).
4. **IEEE-754 floating-point numerical accuracy bounds:** General float arithmetic is not bit-exact SMT-proved in `compiler/verify/` yet (`std/formal/ieee_fp.al` exists as a standalone library module).
5. **Unbounded stack / OOM outside `effects no_alloc, no_recursion`:** Functions without `effects no_alloc, no_recursion` may still trap on OS stack/heap exhaustion.
6. **External `native fun` contracts are axiomatized:** Calling C/OS/ObjC FFI trusts the foreign implementation to uphold its declared contract and memory safety.
7. **Hardware errata & physical attacks:** CPU microarchitectural bugs outside Spectre v1 / DIT / DMP, Rowhammer, EM/power DPA, and compromised OS kernels are outside scope.

## 5. Verification & Reproducibility

- Local CI mirror (ZERO Swift): `bash scripts/gate.sh` (`workflows`, `journal`, zero-Swift `seed/bootstrap.sh`, 3-compiler Wheeler DDC `seed/verify_ddc.sh`, pure-`al` lint + 500-line ceiling, `compiler/selfhost_verify.sh`, and `al_tests/run_all.sh`).
- Soundness history and closed/open items are tracked live in [`SOUNDNESS_RECORD.md`](SOUNDNESS_RECORD.md) and [`IMPLEMENTATION_GAPS.md`](IMPLEMENTATION_GAPS.md).
