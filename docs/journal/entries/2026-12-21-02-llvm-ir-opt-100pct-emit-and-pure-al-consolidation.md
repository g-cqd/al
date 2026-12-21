---
id: J-017
date: 2026-12-21
title: Stage-0 & Stage-1 LLVM IR Optimization, 252/252 (100%) Stage-1 emit-llvm Parity & Pure-al Compiler Consolidation
kind: milestone
phase: P6
status: shipped
commits: a8843c0, cb1ce65, b68814b
studies: S-01, S-08, S-10, S-21
summary: "Shipped Slices 10A-10C: Stage-0/1 LLVM IR optimizations (cold traps, noalias heap, alwaysinline runtime), 252/252 (100%) Stage-1 emit-llvm across std/, CAlBootstrap style_directives consolidation (-103 Swift LOC) & al selfhost pure CLI."
---

## Summary of Slices 10A–10C

1. **Slice 10A — Stage-0 & Stage-1 LLVM IR Optimizations (`a8843c0`):**
   - Stage-0 (`Sources/AlEmitLLVM/`): added `!prof !9` unlikely branch weights on all remaining trap guards (`LLVMEmitter+CalleeRequires.swift`, `LLVMEmitter+Invariants.swift`, `LLVMEmitter+Loops.swift`) and annotated `calloc` (`noalias`, `noundef`, `nounwind`), `free` (`nocapture`, `nounwind`), `realloc` (`nocapture`, `noundef`, `nounwind`), and `mmap`/`munmap` (`noundef`, `nounwind`) in `LLVMEmitter+RuntimeHeader.swift`.
   - Stage-1 (`bootstrap/driver/al_pure_capi_rt.al`, `bootstrap/emit/llvm_rt_hdr.al`): annotated `@llvm.trap` with `cold noreturn nounwind`, `calloc` with `noalias nounwind`, `free` with `nocapture nounwind`, and all internal Stage-1 runtime helpers (`UnsafeRawBuffer__*`, `Span__*`, `Simd16__*`) with `alwaysinline nounwind` so LLVM eliminates runtime call overhead in hot Stage-1 loops.
   - Measured Stage-1 `-O3` impact on `scanBytes`: hot loop shrank from `171` → `158` ARM64 instructions while `LLVMCodegenOptimizationTests` and `SelfHostTests` stayed 100% green.
2. **Slice 10B — 252/252 (100%) Stage-1 `al_pure` `check` + `verify` + `emit-llvm` Across `std/` (`cb1ce65`):**
   - Enabled auto-import by default for `emit-llvm` and `build` in `bootstrap/driver/al_pure_cli.al`.
   - Added primitive `extend` `self` resolution (`SemaTable.resolvePrimitiveToken`, `LlvmObjOps.resolveSelfTypeForOwner`), generic type-parameter `UnsafeRawBuffer.{load,store,stride}<T>` word-sized lowering, `switch` enum-payload binding (`case .ok(val)`), `throws(ErrType)` error-type propagation (`bst[80]`) with single-local-enum fallback for `catch error` switches, trailing-closure default-parameter skipping (`HStack(spacing: 0.0) { ... }`), non-escaping closure handle lowering, and field+fluent-method overload key separation (`WindowGroup.renderer`).
   - **Result:** Stage-1 `al_pure` now passes **252/252 `check`, 252/252 `verify`, and 252/252 `emit-llvm` (100.0%)** across every file in `std/`, with full Wheeler DDC Stage-0→1→2 fixed-point + OPEN-06 + 130/130 Pure-al ORC LLJIT green (`bootstrap/selfhost_verify.sh`).
3. **Slice 10C — Decreasing Duplicated Swift Compiler Code (`b68814b`):**
   - Exported `al_style_parse_comment` from FormalSAT-proven `bootstrap/lint/style_directives.al` (101 obligations proven) into `Sources/CAlBootstrap/` (now 12 pure-`al` bootstrap modules, 11 exported C-ABI symbols) and upgraded `CEmitter` for `Span<u8>` string-literal call arguments and `al_span_usize` typed stack buffers.
   - Replaced the duplicated Swift directive parser in `Sources/AlLint/AlLintDirectives.swift` (`312` → `209` LOC, `-103` Swift LOC) with a thin bridge over `CAlBootstrap.al_style_parse_comment`.
   - Added `al selfhost pure <check|verify|emit-llvm|build|test|jit> ...` in `Sources/al/Main+SelfHost.swift` backed by a SHA-256 authenticated cached native `al_pure` binary (~10 ms warm execution, zero Swift during compilation).
