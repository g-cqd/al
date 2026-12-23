---
id: J-036
date: 2026-12-23
title: "Phase 26 — True By-Reference inout Span<T> ABI & RAII Transfer, al build --shared (.dylib/.so), Math.fma32/fma64 & Ownership Missing-& Fix"
kind: milestone
phase: P15
status: shipped
commits: e916804c
studies: S-01, S-06, S-08, S-10, S-21
summary: "Fixed inout Span<T> callee reassignment via true ptr ABI + RAII transfer, fixed ownership_stmts missing-& bug, and shipped al build --shared (.dylib/.so) + hardware Math.fma32/fma64."
---

## Summary of Phase 26

1. **Fixed `inout Span<T>` Callee Reassignment (`arena = newSpan`) via True By-Reference (`ptr`) ABI (`t421`):**
   - Previously, `inout Span<T>` parameters were passed by `%al_span` value, so reassigning an `inout Span<T>` inside a callee emitted invalid LLVM IR (`store %al_span %v, %al_span %p0`) and could not mutate the caller's span descriptor.
   - Updated `SemaMeta.resolvePackedParamTy` (`compiler/sema/symbols_meta.al`), `LlvmLvar.parameterLLVMTypeWithSyms` / `parameterLLVMType` / `bindMutScalarParam` (`compiler/emit/llvm_lvar.al`), `LlvmExprEmit2.preCheckCallArg` (`compiler/emit/llvm_expr_emit2.al`), and `LlvmExprP4.tryLowerMutCallArg` / `tryLowerMutPtrArg` / `lowerMutFieldArg` + `LlvmExprP5.writeBackMutFieldArgs` (`compiler/emit/llvm_expr_p4.al`, `llvm_expr_p5.al`):
     - Non-native `al` `inout Span<T>` parameters now pass `ptr` (`%al_span*`), preserving the inner struct owner token for `inout Span<Struct>` (`ty.id == 27`) and cutting ARM64 argument register pressure in half (`1` register vs `2` per `inout Span`, speeding up `al-pure-bench` from `20.75 ms/pass` to `20.38 ms/pass`).
     - `native fun` C-ABI `inout Span<T>` parameters (e.g. `read`, `getentropy`, `clock_gettime`) continue to extract and pass the raw buffer pointer (`Span.ptr`).
   - **RAII Heap Transfer & Typed Literal Reassignment (`compiler/emit/llvm_ast_assign.al`):**
     - `lowerAssign` now calls `LlvmRaii.disarmExpr` on RHS on `=` assignment so `arena.deallocate(); arena = next` transfers ownership cleanly to the caller's `var arena` slot (zero use-after-free, zero double-free, `0 unfreed arenas` under `al test --check-leaks`).
     - `lowerAssignRhs` now supports typed array-literal reassignment for all `Span<T>` types (`LlvmTy.isSpan(si.ty)`).
   - **Caught & Fixed Latent Compiler Bug (`compiler/verify/ownership_stmts.al:439`):**
     - `OwnershipStmts.walkOtherStmt` passed `names` without `&` to `runActiveDefersOnExit(..., names: inout Span<u64>)`; fixed to `&names`.

2. **Shipped `al build --shared` (`.dylib` / `.so`) & Hardware `Math.fma32` / `Math.fma64` (`t422`–`t423`):**
   - **`al build --shared` (`compiler/driver/al_pure_llvm_opt.al`, `al_pure_cli.al`, `al_pure_llvm_link.al`):** emits Mach-O ARM64 `.dylib` (`-dylib` via `/usr/bin/ld`) on macOS and ELF `.so` (`-shared -fPIC`) on Linux, preserving all exported `pub fun` C-ABI symbols (verified live via Python `ctypes.CDLL`).
   - **`Math.fma32` / `Math.fma64` (`compiler/driver/al_pure_capi_rt.al`, `compiler/emit/llvm_rt_hdr.al`):** wired `@llvm.fma.f32` and `@llvm.fma.f64` in both the zero-text C-API backend and textual LLVM IR header.
   - Added E2E regression suite `compiler/tests/sh39_phase26_inout_span.al` (`0` lint, `3/3` PASS, `3/3` PASS under `--check-leaks` with `0 unfreed arenas`) covering `growHeapU32`, multi-level forwarding, 5x doubling `pushU64` (4->128), typed `Span<u32>` literal reassignment, `inout Span<Struct>`, `native fun getentropy`, and `Math.fma32`/`Math.fma64`.

3. **Full 14-Step Gate, Seed Regen & 3-Compiler Wheeler DDC (`t424`):**
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified 3-Compiler Wheeler DDC bit-identical across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`, `0` lint across all files, `181` selfhost modules / `348` RUP proofs / `0` errors, `603/603` `al_tests`, `170/170` soundness (`0` XFAIL), `18/18` PCO+Theory `--strict`, `4/4` Beat-CompCert CLI `--strict`, `23/23` DevTools E2E, and `25/25` 5-oracle differential verification.
