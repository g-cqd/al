---
id: J-042
date: 2026-12-23
title: "Phase 31A — Hardware FP16 (fcvt/fcvtl), Bits/Simd.clmul64 (PMULL), Simd16.movemask64, Pre-dlopen Merkle Build Seal (2.35 ms) & Compiler Octagon Shar Proof"
kind: milestone
phase: P15
status: shipped
commits: 8de5b6c8
studies: S-01, S-06, S-08, S-10, S-21
summary: "Shipped hardware FP16 (fcvt/fcvtl), Bits/Simd.clmul64 (pmull.1q), Simd16.movemask64, 2.35 ms Pre-dlopen Merkle Build Seal (beating Blood 5.0 ms) & OctagonPass Shar bounds proof."
---

## Summary of Phase 31A (Beyond-bSOTA Fields 1, 2 & 7 + ML FP16)

1. **Hardware FP16 & Field 7 SIMD Intrinsics (`t439` — `P31-7` `[GREEN-DONE]`):**
   - **`Math.f16BitsToF32(_ bits: u16) -> f32`** & **`Math.f32ToF16Bits(_ v: f32) -> u16`**: wired `LLVMHalfTypeInContext` (`api[120]`) in `al_pure_capi_rt_core.al` / `al_pure_capi_simd2.al` / `llvm_rt_hdr.al`, lowering directly to ARM64 1-cycle **`fcvt s0, h0`** and **`fcvt h0, s0`** (verified via `llvm-objdump -d`).
   - **`Simd4<f32>.loadF16(_ buf: Span<u8>, at byteOff: usize) -> Simd4<f32>`**: loads 4 packed `f16` lanes and widens to `<4 x float>` in a single ARM64 NEON **`fcvtl v0.4s, v0.4h`** instruction.
   - **`Bits.clmul64` / `Simd.clmul64` (`std/intrinsics/simd.al`)**: lowers to ARM64 **`pmull.1q`** (`@llvm.aarch64.neon.pmull64` + `+aes`) with a 64-bit constant-time portable fallback on x86-64/WASM32 (unblocking 64B branchless SIMD JSON prefix-XOR & GHASH acceleration).
   - **`Simd16<u8>.movemask64(_ b, _ c, _ d) -> u64`**: packs 4 × 16-byte comparison masks into one 64-bit bitmask (`llvm_expr_p3.al`, `llvm_expr_p5.al`, `al_pure_capi_synth.al`, `al_pure_capi_simd2.al`).
   - Fixed preload worker copy width (`115 -> 121` slots across `al_pure_par.al` & `al_pure_cli.al`) so parallel builds preserve `api[115..120]` (`LLVMBuildNUWAdd`, `LLVMCreateStringAttribute`, `LLVMHalfTypeInContext`, etc.).

2. **Field 2 Pre-`dlopen` 2-Stage Merkle Build Seal (`t440` — `P31-2` `[GREEN-DONE]`):**
   - **`compiler/driver/al_pure_seal.al`** (`311`L, `0` lint, `1/1` PASS) hooked in `al_pure_cli.al` BEFORE `PurePar.beginLlvmPreload`:
     - Stage 1 validates compiler binary identity, `optFlags`, `al.toml` (preventing stale capability builds on manifest tightening), output binary stat, and all source file stats (`lstat`).
     - Stage 2 verifies output binary SHA-256 (`O_NOFOLLOW`, `0o600`), failing closed on corruption or tampering.
     - **Live wall-clock warm build hit:** **`2.35 ms`** median (`0.12 ms` internal!) on single-file apps (beating Blood's `5.0 ms` by `2.1×`!), and **`7.26 ms`** on the entire 194-file self-hosted compiler!

3. **Field 1 Compiler Octagon Shar Bounds Proof (`t441` — `P31-1` `[GREEN-DONE]`):**
   - **`proven mod compiler.verify.octagon_pass`** (`205`L, `0` lint, `1/1` PASS) wired into `compiler/verify/diff_graph.al`: proves the Shar branchless binary search sum invariant (`base + len <= n && len > 1 => base + (len >> 1) < n`) on unguarded `arr[base +% (len >> 1)]` with **`0` traps** (`P31-1` `[GREEN-DONE]`).

4. **E2E Suite, Test Registry, Seed Regen & Full 14-Step Gate:**
   - Added `compiler/tests/sh43_phase31_bsota_simd_seal.al` (`2/2` PASS) and registered `octagon_pass.al`, `al_pure_seal.al`, `sh43_phase31_bsota_simd_seal.al`, `std/formal/octagon.al`, `std/testing/pbt_tape.al`, `std/core/search.al`, `std/text/json_simd.al`, and `std/ml/sdot_kernels.al` in `al_tests/run_all.sh`.
   - Regenerated `seed/al_seed.c.gz` + `seed/al_seed.sha256`, verified 3-Compiler Wheeler DDC bit-identical across `/usr/bin/clang`, Homebrew `clang`, `gcc-16`, and Stage-2 `al`, and passed all 14 steps of `scripts/gate.sh` (`4/7` Phase 31 gates `P31-1/2/6/7` `[GREEN-DONE]`).
