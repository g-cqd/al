---
id: J-047
date: 2026-12-23
title: "Phase 35 — 5-Stop VeriGate Guided Tour, 100% std/ Doctests, Zero Legacy u64ToPointer in compiler/, 50 reflect.* & 19 @budget(0,0) Dogfooding"
kind: milestone
phase: P15
status: shipped
commits: 839659ed
studies: S-01, S-06, S-08, S-10, S-21
summary: "Decomposed VeriGate Tour into 5 verified stops, hit 441/441 (100%) std/ doctests & 99.1% proven mod, removed last u64ToPointer in compiler/, dogfooded 50 reflect.* & 19 @budget(0,0) kernels, and locked 175/175 soundness & 33/33 DevTools."
---

## Summary of Phase 35

1. **5-Stop Decomposed VeriGate Guided Tour & Phase 34 Docs Sync (`2a05e093`, `079d7cb0`):**
   - Split the Learning Tour into 5 progressive, feature-complete chapters (`02-a-tour-of-al.md`, `02b-tour-control-and-loops.md`, `02c-tour-data-and-objects.md`, `02d-tour-contracts-and-reflection.md`, `02e-tour-meta-concurrency-systems.md`) backed by 5 compiled, verified, and tested snippets (`docs/snippets/verigate_tour_01..05_*.al`), registered in `al_tests/run_all.sh`.
   - Synced Phase 34A shipped features (`al format #"..."#`, `Box<T>`/`ObjectPool<T>`, `@budget(Span(capacity:))`, and 7 new `reflect.*` predicates) into `docs/IMPLEMENTATION_GAPS.md` and `docs-site/content/reference/{03-feature-atlas,04-syntax-rules}.md` with zero accessibility warnings.

2. **Language Dogfooding & Legacy Elimination Across `compiler/` & `std/` (`dff2dde7`, `42606d4c`):**
   - **`100.0%` `std/` doctests (`441/441`):** Promoted `std/intrinsics/runtime.al` to `proven mod` with a cross-platform verified `///` doctest.
   - **Zero `UnsafeRawBuffer.u64ToPointer` left in `compiler/`:** Migrated `compiler/emit/tls_synth.al` to typed `*u64` pointer indexing.
   - **Real Production Dogfooding:** Added **19 `@budget(maxTraps: 0, maxHeapAllocs: 0)`** hot kernels (`chacha20`, `ml_kem_ntt16`, `h1/parser`, `h2`, `dequant`, `lrat`), **50 `#assert(reflect.*)`** layout/ABI/object-model gates across `std/core/`, `std/http/`, `std/net/`, `std/encoding/protobuf/`, and `std/compiler/proof_abi.al`, `@derive(Equatable, Hashable)` on `BoundedModQ`, and promoted 4 more `std/` modules to **`459/463` (`99.1%`) `proven mod`**.

3. **Soundness & DevTools Lock (`2276c023`) + Reproducible Seed:**
   - Locked `fixtures/verify/reject/149_budget_span_capacity.al` & `150_reflect_bad_is_linear.al` (`175/175` soundness PASS, `0` XFAIL) and DevTools E2E `#33` (`33/33` PASS).
   - Archived the postponed browser WASM REPL & Playground prototype in git history (`deb1ef56`) and reverted it cleanly (`2da5b2d2`) so `main` stays lean while preserving instant revival later.
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256` (capturing `tls_synth.al` typed `*u64` lowering), verified 3-Compiler Wheeler DDC and all 14 steps of `scripts/gate.sh`.
