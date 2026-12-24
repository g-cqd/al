---
id: J-063
date: 2026-12-23
title: "Phase 51 — Inline ARMv8.4+ Hardware DIT, Adjacent DIT Coalescing, @unroll & Swift-6.2 OutputRawSpan / OutputSpan<T>"
kind: milestone
phase: P15
status: shipped
commits: b7260d6f
studies: S-01, S-06, S-08, S-10, S-11, S-17, S-21
summary: "Eliminated PLT timingsafe overhead via inline ARMv8.4+ mrs/msr DIT + adjacent-pair coalescing, added @unroll fixed-loop unrolling, and shipped Swift-6.2 OutputRawSpan & OutputSpan<T> safe zero-_bzero write-only buffers!"
---

## Summary of Phase 51

Following `al-bench v0.3.0` (`b7260d6f`) hardware energy & disassembly profiling on short packets (`64B` AEAD) and variable-length scratch buffers, shipped three high-leverage compiler + stdlib upgrades:

1. **Inline ARMv8.4+ Hardware `PSTATE.DIT` + Adjacent DIT Coalescing (`compiler/driver/al_pure_capi_rt.al`, `compiler/driver/al_pure_llvm_dit.al`):**
   - Replaced external PLT calls to `_timingsafe_enable_if_supported` / `_timingsafe_restore_if_supported` on Darwin ARM64 with direct 2-instruction inline ARMv8.4+ `mrs %0, DIT` + `msr DIT, #1` (`0xd503415f`) and `csdb` + `msr DIT, %0` (`0` PLT calls, `0` spill overhead, full `cert-ct` `PostRaCtInsn` verification).
   - Added `PureLlvmDit.coalesceAdjacentDitInFn` to merge sequential `endTimingSafe(t1)` ... `beginTimingSafe()` boundaries within a basic block into one continuous DIT envelope.
2. **Compile-Time `@unroll` Loop Unrolling (`compiler/emit/llvm_stmt_cf.al`, `compiler/emit/llvm_ast_stmt.al`, `compiler/emit/synth_core.al`):**
   - Registered `@unroll` as a canonical attribute (`12` total) and added `LlvmStmtCf.checkUnrollForRange` to unroll constant-bound `for i in lo..hi` loops (`<= 32` iterations, no early exit) straight into SSA IR (`@unroll for r in 0..8` folds to 4 ARM64 instructions!).
3. **Swift-6.2-Idiomatic `OutputRawSpan` & `OutputSpan<T>` (`std/collections/output_span.al`, `compiler/emit/llvm_obj_render.al`, `compiler/driver/al_pure_capi_ops.al`, `compiler/verify/spec_safety.al`):**
   - Kept `Span<T>(stack: N)` 100% zero-initialized by default (no unsafe `uninitializedStack:` footgun; LLVM DSE already eliminates `memset` on fixed-size overwrites).
   - Introduced safe, cursor-tracked write-only initialization buffers **`OutputRawSpan`** (packed `[N x u8]` bytes: `append`, `appendBytes`, `appendRepeating`, `appendLE32`, `appendLE64`, `filled() -> Span<u8>`, `read(at:)`, `subscript`, `wipeAndReset()`) and **`OutputSpan<T>`** (typed elements): `OutputRawSpan(stack: 2048)` emits **0 `_bzero`/`memset`** while making reads of uninitialized tail bytes structurally impossible and wiping only the `0..<count` live prefix on `wipeAndReset()`.
   - Locked in `sh60_phase51_inline_dit_unroll_output_span.al` + DevTools E2E **`#49`**.
