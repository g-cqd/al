---
id: J-018
date: 2026-12-21
title: Pure-al Formal Backbone (CDCL/RUP/SwissTable/SMT/DPOR/IC3), &x Syntax Cutover, Target Dispatch & Zero-AemiDigest CAlBootstrap
kind: milestone
phase: P7
status: shipped
commits: 052f3df, 56623ed, 398c6b4, bb53d1d, ce5a9a1, ba6a640
studies: S-01, S-06, S-07, S-08, S-10, S-21
summary: "Shipped Phases 7-9: &x cutover, pure-al SOTA formal backbone (2WL CDCL, RUP, SwissTable, QF_BV, DPOR, IC3), Stage-1 --whole-program atomic demotion (4.24x), AVX-512->AVX2 CPUID cascade + NEON SIMD (3.01x), and zero-AemiDigest SHA-256."
---

## Summary of Phases 7–9 (Slices 11A–13C)

1. **Slice 11A — Call-Site Exclusive Argument Cutover (`&x`) (`052f3df`):**
   - Cut over call-site exclusive arguments from `inout x` to `&x` across Stage-0 (`AlParse`, `AlCheck`, `AlEmitLLVM`), Stage-1 (`bootstrap/`), `std/`, `examples/`, `Tests/`, and `docs-site/`.
2. **Slices 11B & 12A–12C — Pure-`al` Formal Backbone & Removing `TLC`/`Symbolic`/`TLACore` (`56623ed`, `398c6b4`, `bb53d1d`):**
   - Exported FormalSAT-proven pure-`al` `SelfHostGraph.tarjanScc` (`bootstrap/graph/scc.al`), `SatSolver` (`std/formal/sat.al`), and `SessionSafetyChecker` (`bootstrap/verify/session_ic3.al`) through `Sources/CAlBootstrap/`.
   - Added pure-`al` `QfBvBlaster` (`std/formal/smt.al`), `ConcurrencyChecker` (`std/formal/dpor.al`), and linear `ProofWitness` (`std/formal/witness.al`).
   - Removed `AemiFormal.TLC`, `AemiFormal.Symbolic`, and `AemiFormal.TLACore` from `Package.swift`, and removed `FormalSAT` from `AlPackage`.
3. **Slice 13A — SOTA Pure-`al` 2WL CDCL + RUP + SwissTable `FingerprintSet` & Stage-1 `--whole-program` Atomic Demotion (`ce5a9a1`):**
   - Shipped cache-packed SOTA 2WL CDCL (`std/formal/cdcl.al` — binary fast path, blocker literal, 1-UIP learning + minimization, LBD + level-0 `reduceDB`, VSIDS max-heap, phase saving, Luby-100 restarts, RUP logging), independent RUP verifier (`std/formal/rup.al`), and 16-way 128-bit SIMD SwissTable `FingerprintSet` (`std/formal/fingerprint_set.al`).
   - Head-to-head Apple Silicon `-O3` SAT benchmarks vs Z3: `bv8_commute` `260 us` vs `6,252 us` (**24× faster**), `bv16_commute` `709 us` vs `6,253 us` (**8.8× faster**), `php6` `2,001 us` vs `6,770 us` (**3.4× faster**).
   - Fixed a `Wire.structLinearFlag()` (`16`) vs `isGeneric` bit collision in `bootstrap/ast/parse_mod.al` (`Wire.structGenericFlag() = 2048`), and implemented Stage-1 `--whole-program` atomic demotion + `--opt-notes` + `--split-secrets-dmp` across `bootstrap/driver/al_pure_{capi_rt,llvm,cli}.al` and `bootstrap/emit/llvm_rt_hdr.al`.
   - Measured Stage-1 `-O3` 50M `Atomic<u64>.fetchAdd` benchmark: `191.50 ms` (`atomicrmw seq_cst`) → **`45.14 ms`** (`--whole-program` scalar IR, **4.24× faster**, zero atomic instructions emitted).
4. **Slice 13B — AVX-512→AVX2→Scalar CPUID Cascade, `Span` ABI Dispatch & Dual-Body NEON `std/math/simd.al` (`ba6a640`):**
   - Upgraded Stage-0 `LLVMEmitter+TargetDispatch.swift` with x86-64 CPUID leaf 7 EBX bit 16 (`AVX-512F`) → bit 5 (`AVX2`) → `scalar` cascade, full `Span<T>` / `inout` parameter ABI forwarding, and `Checker.swift` un-mangled portable dispatcher registration.
   - Added `target_dispatch` decline diagnostics to `LLVMEmitter+OptNotes.swift`, Stage-1 `target(scalar|neon|avx2|avx512)` modifier parsing in `bootstrap/ast/parse_mod.al`, and dual-body `mixU64` (QF_BV proven bit-equivalent across `scalar`/`neon`/`avx2`/`avx512`) + `xorFoldBytes` (`scalar` + 16-byte NEON `Simd16<u8>`) in `std/math/simd.al`.
   - Measured dual-body `eqCount` (256 MB buffer, `-O2`): `target(scalar)` `40.23 ms` (`6.4 GB/s`) → `target(neon)` auto-dispatch **`13.35 ms`** (`19.2 GB/s`, **3.01× speedup**).
5. **Slice 13C — Pure-`al` `CAlBootstrap` FIPS 180-4 SHA-256 & Zero `AemiDigest` Dependency:**
   - Added FormalSAT-proven `proven mod bootstrap.crypto.sha256` (`236` obligations proven, `0` lint violations, NIST vectors green) exporting `al_sha256_bytes` and `al_sha256_hex` into `Sources/CAlBootstrap/` (now 15 pure-`al` seed files, 16 C-ABI exports, zero drift).
   - Replaced every `AemiDigest` / `ContentDigest` call in `AlAuditKernel`, `AlVerify`, `AlPackage`, and `AlHarness` with pure-`al` `CAlBootstrap.al_sha256_hex` and removed `AemiDigest` completely from `Package.swift`.
   - Benchmarked pure-`al` hardware-accelerated `SHA256.hashSimd` (`std/crypto/sha256.al`, Stage-1 `-O3`) head-to-head against Apple CryptoKit (`-O`) on 64 MB: **`30.81 ms` (`2.08 GB/s`)** vs CryptoKit `29.67 ms` (`2.16 GB/s`) — within 3.8% of Apple CryptoKit.
   - Verification gates all green: `al format --check std/ bootstrap/ examples/`, `al lint bootstrap/` + `std/` (`0` violations), Stage-1 `al_pure` `check`/`verify`/`emit-llvm` **260/260 (100%)** across `std/`, `SelfHostTests` **5/5**, Wheeler DDC Stage-0→1→2 + C11 fixed-point (`506a1da0d48283d3b9fe2ccd4af3913d26d4f27f774eae409fb74915b14ff524`) + 130/130 ORC LLJIT, and `scripts/gate.sh workflows journal format swiftlint`.
