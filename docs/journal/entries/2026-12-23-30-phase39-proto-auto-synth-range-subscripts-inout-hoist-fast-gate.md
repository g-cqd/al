---
id: J-051
date: 2026-12-23
title: "Phase 39 — Auto-Synthesized Equatable/Hashable Protocols, Range/ClosedRange, Narrow Subscript Coercion, Inline Closures, Span<any Protocol> Heap Fix, inout Span noalias+SSA Hoist & 3x Faster Bootstrap/DDC/Self-Host"
kind: milestone
phase: P15
status: shipped
commits: b36498cc
studies: S-01, S-06, S-08, S-10, S-21
summary: "Auto-synthesized Equatable/Hashable without @derive, shipped Range/ClosedRange & BidirectionalCollection, fixed u8/u16 subscripts & Span<any Protocol> heap stride, hoisted inout Span (Taquin wd_init 1.52ms->1.01ms), and cut gate.sh 3x."
---

## Summary of Phase 39

1. **Protocols vs. Macros ADR, Auto-Synthesized `Equatable`/`Hashable` & Foundational Protocols (`docs/architecture/protocols-macros-and-properties-adr.md`):**
   - Upgraded `compiler/emit/value_derive_synth.al` & `compiler/driver/al_pure_derive.al` so `struct S: Equatable, Hashable` **auto-synthesizes `operator ==` and `fun hash(into:)` directly from the protocol conformance without requiring `@derive(...)`** (while preserving custom overrides and backward-compatible `@derive(...)`).
   - Shipped **`proven mod al.std.core.range`** (`132`L, `0` lint, `1/1` test, `1/1` doctest): Swift-style `Range` (`lower..<upper`) and `ClosedRange` (`lower...upper`) with computed properties (`.isEmpty`, `.count`), `.empty` static constant, and zero-`@derive` auto-synthesized `Equatable` + `Hashable`.
   - Added **`BidirectionalCollection`** (`std/collections/sequence.al`) between `Collection` and `RandomAccessCollection`.
   - Added canonical `static let` dot-shorthand constants (`.addOp`, `.subOp`, `.mulOp`, `.loadOp`, `.storeOp`, `.icmpEqOp`, `.i32Ty`, `.i64Ty`, `.ptrTy`, `.void`) to `compiler/emit/llvm_ir_ty.al` and documented the Computed Property vs. Zero-Arg Method & Dot-Shorthand policy.

2. **Compiler Ergonomics, Correctness & Performance (`compiler/emit/{llvm_collections,expr_sugar_synth,llvm_expr_p3,llvm_lvar,llvm_bin}.al`, `compiler/driver/al_pure_capi_{rt_core,fnmap,rt_buf,synth}.al`):**
   - **Narrow-integer subscript coercion (`llvm_collections.al`):** Coerced subscript index arguments to the declared parameter type (`u8`/`u16`/`u32`/`usize`) in both `emitSubscriptGet` and `emitSubscriptSet` (fixing the `DigitMask[9]` `i64 -> i8` mismatch caught during Sudoku WASM upgrade).
   - **Ergonomic inline capture-list closures in `SpanOps` (`expr_sugar_synth.al` + `al_pure_derive.al`):** Inline `{ [scale, offset] (_ x: i64) -> i64 in ... }` closures passed directly to `SpanOps.mapSum` / `SpanOps.countWhere` automatically conform to `IntTransform` / `IntPredicate` and wrap into `any IntTransform` / `any IntPredicate` before cross-module `ExistentialSynth`.
   - **Heap `Span<any Protocol>` / `Span<Struct>` 512B stride fix (`HeapBuf__alloc_obj`):** Fixed heap-allocated struct spans (`styId == 27`) using `1`-byte stride instead of `512`-byte `%al_obj` stride across C-API, LLVM text-IR, and C11 seed backends.
   - **Sound `inout Span<T>` `noalias` + `nonnull` + Entry SSA Descriptor Hoist (`llvm_lvar.al`, `llvm_bin.al`, `al_pure_capi_rt_core.al`):** Attached `noalias nonnull` to exclusive `inout` pointer params (enforced by `al`'s exclusivity checker) and hoisted non-reassigned `inout Span<T>` descriptors once at function entry — recovering & **beating** baseline WASM speed (**Taquin `wd_init`: `1.520 ms → 1.015 ms`, `1.50×` faster, `-1,070 B` smaller!**).
   - Locked E2E in `compiler/tests/sh49_phase39_subscripts_inline_closures_span_any.al`, expanded `scripts/test_opt_diff.sh` (`6/6` `-O0` vs `-O3` checks including PCO waves, `Box`/`ObjectPool`/`Shared`, and 256-iter SplitMix64 fuzz, `10f2dd60`), and DevTools E2E `#37` (`37/37` PASS).

3. **Sub-2.5-Minute Full 14-Step Gate & Ecosystem Refresh (`ad4b7791`, `Taquin` `d285fb2`, `Sudoku` `8644b01`):**
   - Sped up `seed/bootstrap.sh` `3.54×` (`40.1s → 11.3s`), `seed/verify_ddc.sh` `2.47×` (`39.9s → 16.1s`), and `compiler/selfhost_verify.sh` `3.11×` (`63.9s → 20.6s`, `133` suites parallelized `5.26×`) with 100% bit-identical 3-Compiler Wheeler DDC parity.
   - Rebuilt, live-verified, committed, and pushed both `g-cqd/Taquin` & `g-cqd/Sudoku` WASM apps.
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified all 14 steps of `scripts/gate.sh`, and packaged `v0.39.0`.
