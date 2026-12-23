---
id: J-045
date: 2026-12-23
title: "Phase 33 — Real Transitive effects io.* Enforcement, Compile-Time @budget(maxTraps, maxHeapAllocs) Checking & Final Modernization Cleanup"
kind: milestone
phase: P15
status: shipped
commits: 106bdc0e
studies: S-01, S-06, S-08, S-10, S-21
summary: "Wired transitive effects io.* capability checking & @budget(maxTraps, maxHeapAllocs) enforcement into al check/verify, promoted std/intrinsics/simd.al to proven mod & cleaned legacy comments/ptrs."
---

## Summary of Phase 33

1. **Real Transitive `effects io.*` Capability Enforcement in `al check` / `al verify` (`t447`):**
   - **`proven mod compiler.verify.effect_caps`** (`286`L, `0` lint, `1/1` PASS) wired into `SelfHostCheck.checkModule` (`compiler/verify/checker.al`):
     - Maps all 10 canonical scoped I/O capabilities (`io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`, `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap`) to `SemEffectCheck.effIoCap(0..9)` bits on every function's `spec` header.
     - Runs the proven Kahn-SCC `SemEffectCheck.checkModuleEffects` over the module CSR call graph during `al check` and `al verify` — failing closed whenever a caller invokes a callee requiring an `io.*` capability without declaring it itself.

2. **Real Compile-Time `@budget(maxTraps, maxHeapAllocs)` Enforcement (`t448`):**
   - `EffectCaps.auditModuleBudgets` parses `@budget(maxTraps: N, maxHeapAllocs: M)` annotations on functions and statically audits each annotated function body for heap allocation sites (`(heap:`, `.allocate(`, `.alloc(`) and explicit trap sites (`.trap()`, `fatalError(`), failing closed during `al check` / `al verify` / `al build` whenever a function exceeds its declared budget.

3. **Modernization & Cleanup (`t449`–`t450`):**
   - Promoted `std/intrinsics/simd.al` to `proven mod` so `use al.std.intrinsics.simd` inside `proven mod` files passes `al verify --auto` with `0` trust-boundary errors.
   - Migrated `std/io/stdio.al` off `UnsafeRawBuffer.u64ToPointer` + added executable `///` doctest; cleaned all remaining stale `@ObservationIgnored` / `@CaseIterable` / `@OptionSet` / `threadlocal` / `macro fun` / `effects io<Cap>` comments across `compiler/`.
   - Added & registered `compiler/tests/sh45_phase33_caps_budget.al`, `compiler/verify/effect_caps.al`, and `docs/snippets/{phase30_blood_features,phase31_bsota,phase32_unified_surface}.al` in `al_tests/run_all.sh`.
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified 3-Compiler Wheeler DDC bit-identical across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`, and passed all 14 steps of `scripts/gate.sh`.
