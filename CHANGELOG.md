# Changelog

All notable milestones of **`al`** — the 100% pure-`al`, zero-Swift, formally verified systems language — traced to its engineering journal (`docs/journal/entries/`, `J-001` through `J-048`).

---

## [0.37.0] — Frontier Consolidation & Release Readiness (`J-045`–`J-048`)

### Language & Type System
- **Cross-module `effects io.*` capability checking** (`compiler/verify/cross_caps.al`) and transitive per-module `effects io.*` enforcement (`compiler/verify/effect_caps.al`) covering `io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap`.
- **Compile-time `@budget(maxTraps, maxHeapAllocs)` enforcement** catching heap `Span(heap:)`/`Span(capacity:)` allocations and explicit trap sites at check/verify/build time (`fixtures/verify/reject/146..150`).
- **Expanded zero-cost `reflect.*` intrinsics:** `reflect.sizeOf`, `reflect.alignOf`, `reflect.hasField`, `reflect.caseCount`, `reflect.isLinear`, `reflect.isActor`, `reflect.isValueType`, `reflect.policy`, `reflect.effects`, `reflect.layout`, `reflect.typeName`, plus `reflect.fields` / `reflect.cases` iteration.
- **First-class shared closures & `any Protocol` existential dispatch** (`J-048`).
- **Non-class deterministic heap objects:** linear `Box<T>` (`std/core/box.al`) and ABA-safe generational `ObjectPool<T>` / `ObjectHandle` (`std/core/object_pool.al`), verified with `0 unfreed arenas` under `--check-leaks`.
- **Unified surface grammar (`J-044`):** `@derive(Equatable, Hashable, Codable, Observable, CaseIterable, OptionSet)` + `@ignored`, `@propertyWrapper` (`wrappedValue` + `$projectedValue`), unified `macro` with `#name(...)` sigil + `al expand`, `#assert(...)`, raw strings `#"..."#` preserved across `al format -i`, and `Console` → `IO` (static + capability-injected instance API).

### Standard Library, Showcase Apps & Tooling
- **100% `std/` executable `///` doctest coverage** (`441+` verified doctests across `std/`, `al doc --verify`), canonical `release()`/`count()`/`isEmpty()`/`create()` API alignment, and zero concrete `UnsafeRawBuffer` calls remaining in `std/`.
- **Runnable `examples/verigate/` edge-gateway showcase app** (`proven mod`, `18/18` native examples passing) and 5-stop VeriGate interactive book tour (`J-047`).
- **Compiler `proven mod` expansion:** promoted `std/intrinsics/simd.al` and zero-native `compiler/driver/` modules (`al_pure_capi_simd`, `al_pure_capi_simd2`, `al_pure_lint_dir`) to `proven mod` (`0` verify errors across `199` self-hosted files).
- **Release packaging (`scripts/package_release.sh`):** produces self-contained `dist/al-<version>-<os>-<arch>.tar.gz` + `.sha256` archives with clean-room extraction and `al verify` smoke testing.

---

## [0.31.0] — Beyond-bSOTA 7-Field & Blood-Parity Upgrades (`J-041`–`J-043`)

- **Relational Abstract Interpretation (`std/formal/diff_graph.al`, `std/formal/octagon.al`, `compiler/verify/octagon_pass.al`):** Sparse `2V`-node Octagon (`±x ± y <= c`, `73.1 ns/query`, `119×` faster than dense DBM) + `2.74 ns` zero-alloc Farkas witness replay, differentially verified against Z3 `5.3.1` (`41/41` DiffGraph + `16/16` Octagon `QF_LIA` + `2/2` `QF_BV64`), eliminating binary-search and Shar half-step bounds traps (`0` `brk #0x1`).
- **Pre-`dlopen` 2-Stage Merkle Build Seal (`compiler/driver/al_pure_seal.al`):** `~2 ms` warm no-edit builds (`2.5×` faster than Blood v0.0.19) with `al.toml` + output SHA-256 tamper protection and permanent `-export_dynamic` parallel worker export (`7.6×` faster self-host `-O3`).
- **Hardware SIMD & FP16 Intrinsics:** `Bits.clmul64` / `Simd.clmul64` (`pmull`), `Simd16<u8>.tbl` (`vqtbl1q`), `Simd16<u8>.movemask64`, `Math.f16BitsToF32` (`fcvt`), `Simd4<f32>.loadF16` (`fcvtl`), and NEON `Simd4<u32>.sdot`/`.udot` (`J-040`).
  - `std/text/json_simd.al`: `4.28 ms` / 16 MiB escaped JSON (`4.56×` scalar, `3.66×` Blood, `500/500` fuzz parity).
  - `std/ml/` quantized transformer kernels: `24/24` faster than Swift 6.4 (`-O -wmo`), `23/24` faster than bespoke C (`-O3 -mcpu=native`), `iq4_xs_tbl_sdot_matvec` at `13.17 μs` (`6.52×` C).
- **Static Proof/Silicon Profiling, Capabilities & Agent Tooling:** `al profile --prove --static --asm --json`, `al audit --boundaries --binary`, `al context <sym> --budget-tokens N`, `al map --sig`, `al show --callers`, `al guide`, `--self-profile`, `al test --seed N` / `--shrink-witness`, and zero-alloc Conjecture choice-stream `std/testing/pbt_tape.al`.

---

## [0.28.0] — Certified Compilation, 10 GiB Proof Checkers & FFI (`J-034`–`J-039`)

- **Beat-CompCert Certified Compilation (`J-035`):** `al cert-llvm`, `al build --cert-llvm`, `al cert-asm`, and `al build --cert-tpde` (`std/formal/{llvm_tv,llvm_ir_lift,arm64_lift}.al`), locked `--strict` across macOS ARM64 & Linux x86-64 CI.
- **10 GiB Streaming General LRAT + Extended-Resolution RAT Verifier (`std/formal/lrat_stream*.al`):** `3.8–4.5×` faster than official C `lrat-check` on real `PHP(9,8)` proofs and `37.5×` faster (`322.9 MB/s`) on 101.7 MB compaction stress; differentially verified `25/25` against `Kissat 4.0.5`, `drat-trim`, `lrat-check`, `Z3 5.3.1`, and `TLA+ TLC 2.19` (`0` soundness bugs).
- **Executable Docs (`al doc --verify`, `--sync`, `--sync-check`, `J-038`):** verifies `.md`, `.al` `///`, and rendered HTML doctests, gating CI and GitHub Pages deploys.
- **FFI & ABI Maturity (`J-036`–`J-039`):** by-ref `inout Span<T>` reassignment (`0` leaks), `al build --shared` (`.dylib`/`.so`), `@export("C")` + `--check-ffi-preconditions`, `al bindgen --c-header`/`--python`, `--fp-mode=ieee|ftz`, `al audit --boundaries`, `*T` typed pointers with C11 seed parity, `@resultBuilder`, KeyPaths, `@threadLocal`, procedural `macro fun`, and `--target metal-air` (AIR 2.6).

---

## [0.23.0] — Zero-Soundness-Gaps Formal Verifier & Proof-Carrying Optimizations (`J-022`–`J-033`)

- **175 / 175 Adversarial Soundness Suite (`0` XFAIL):** closed all 57 Wave-1 & Wave-2 formal verification soundness gaps (constant-time `secret` taint in guards, macro-hidden `unsafe`, narrow integer wrap, `i64.min / -1`, shift `>= 64`, linear `defer`/throw consumption, overlapping `inout` sub-spans, `no_alloc` in `defer`), plus concrete `verify-witness` counterexamples.
- **18 Proof-Carrying & Theory Optimizations (`W1–W18` locked `--strict`):** Barrett/Galois/Hensel division, constant-time select, monoid/associative folding, compact niche ABI, high-water bounds elimination, and 128-bit ASCII bitset lowering.
- **Dual-Platform Green CI & Stdlib Parity:** 100% green macOS ARM64 + Ubuntu 24.04 Linux x86-64 CI with 3-stage bit-identical self-hosting.

---

## [0.1.0] — Pure-`al` Self-Hosting Cutover & Wheeler DDC (`J-001`–`J-021`)

- **Zero-Swift Self-Hosted Compiler (`1.5 MiB` native binary):** pure-`al` lexer, parser, checker, FormalSAT/CDCL/RUP/LRAT/IC3/MLTT/TLA+ formal backbone, direct `libLLVM` C-API + TPDE backends, and deterministic C11 bootstrap seed (`seed/al_seed.c.gz`) verified bit-for-bit across **3-Compiler Wheeler Diverse Double-Compiling (DDC)** (`clang`, `gcc`, pure-`al`).
