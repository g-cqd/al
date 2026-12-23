---
id: J-040
date: 2026-12-23
title: "Phase 29 — Full Span<T> & *T/Str Struct Fields, Hardware ARM64 NEON Simd4.sdot/udot & BoundaryAudit Precision Fix"
kind: milestone
phase: P15
status: shipped
commits: d623de88
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped full 2-word Span<T> and ptr/Str struct field support (construction, reads, mutating methods & &s.buf inout reassignment), hardware ARM64 NEON sdot.4s / udot.4s, and BoundaryAudit line-leading @export accuracy."
---

## Summary of Phase 29

1. **Full `Span<T>` & `*T`/`Str` Struct Field Support (`t433` — closed final Book audit edge case):**
   - **`compiler/sema/symbols_index.al`:** `fieldWordWidth` now assigns 2 64-bit words (`ptr` + `count`) to every `Span<T>` struct field (`SemaMeta.isSpanSemaTy(fty)`).
   - **`compiler/emit/llvm_obj.al`, `compiler/driver/al_pure_capi_decl.al`, `al_pure_capi_ops.al`, `compiler/emit/llvm_render.al`, `llvm_render_names.al`, `llvm_expr_p5.al`:**
     - Added `ptrtoint` (`sub == 6`) and `inttoptr` (`sub == 7`) to `LlvmOp.fpCast()` (`op == 67`) in both zero-text C-API and textual IR backends so `packFieldWord` / `unpackFieldWord` pack/unpack `*T` and `Str` struct fields natively.
     - Extended `LlvmObjOps.objectSetRange` and `objectGetRange` to pack/unpack `%al_span` (`{ ptr, i64 }`) across 2 consecutive `%al_obj` words via `LlvmOp.structNew2(aux: 1)`.
     - Verified live with `ByteCursor` (`let data: Span<u8>`, `var offset: usize`, `peek()`, `mutating fun advance()`), `SpanHolder` (`var buf: Span<u32>`, `let label: Str`), and `&h.buf` `inout Span<u32>` heap growth (`0 unfreed arenas` under `al test --check-leaks`).
   - **`compiler/verify/boundary_audit.al`:** `BoundaryAudit.matchLineToken` now requires `@export(` to be line-leading (matching `FfiExportSynth` & `BindgenEmit`, reporting exact `5 @export` on `std/ml/c_api.al`).

2. **Hardware ARM64 NEON `Simd4.sdot` / `udot` (`sdot.4s` / `udot.4s`) & `Simd4<u32>.zero()` (`t434`):**
   - **`compiler/emit/llvm_synth_tok.al`, `llvm_expr_p3.al`, `llvm_rt_hdr.al`, `compiler/driver/al_pure_capi_synth.al`, `al_pure_capi_simd.al`, `al_pure_capi_simd2.al`:**
     - Added `Simd4<u32>.zero()` (`0xFFFF_FF10` companion) and `Simd4<u32>.sdot(a, b)` (`0xFFFF_FF16`) / `.udot(a, b)` (`0xFFFF_FF17`) taking `<16 x i8>` vectors and accumulating 16 int8/uint8 multiply-adds into 4 `i32` lanes.
     - On ARM64, emits `@llvm.aarch64.neon.sdot.v4i32.v16i8` / `udot` with `target-features="+dotprod"`, verified via `llvm-objdump -d` to compile to a single `sdot.4s v2, v0, v1` / `udot.4s v2, v0, v1` + `addv.4s` sequence; on x86-64/WASM32, emits a portable vector `SExt`/`ZExt`+`Mul`+4-lane reduction fallback.

3. **E2E Suite, Seed Regen & Full 14-Step Gate (`t435`):**
   - Added & registered `compiler/tests/sh41_phase29_span_fields_sdot.al` (`0` lint, `2/2` PASS, `0 unfreed arenas` under `--check-leaks`) in `al_tests/run_all.sh`.
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified 3-Compiler Wheeler DDC bit-identical across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`, and passed all 14 steps of `scripts/gate.sh`.
