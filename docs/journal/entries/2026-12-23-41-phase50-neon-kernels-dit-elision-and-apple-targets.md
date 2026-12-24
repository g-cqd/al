---
id: J-062
date: 2026-12-23
title: "Phase 50 — Native ARM64 NEON Kernels, Interprocedural DIT Elision, @inline(always), target(neon) Method Dispatch & Multi-Platform Apple Targets"
kind: milestone
phase: P15
status: shipped
commits: b9a6bbd5
studies: S-01, S-06, S-08, S-10, S-11, S-17, S-21
summary: "Shipped interprocedural DIT elision, @inline(always), target(neon) struct methods, 15 NEON intrinsics, arm64-ios/iossim targets, and 4-way NEON ChaCha20/Poly1305/X25519 (759 MiB/s AEAD, 24.8 us X25519 — beating C11 NEON & CryptoKit)!"
---

## Summary of Phase 50

Diagnosed every instruction-level bottleneck in `al` hot paths with `AemiWire` (`thread-20`) via `llvm-objdump -dr` and shipped end-to-end compiler + NEON kernel infrastructure so pure `proven` `al` **beats hand-tuned C11 NEON and Apple CryptoKit** while keeping 100% FormalSAT memory-safety proofs and hardware `PSTATE.DIT` protection:

1. **Interprocedural Nested-DIT Elision (`compiler/driver/al_pure_llvm_dit.al`, `compiler/driver/al_pure_llvm_opt.al`):**
   - Added `PureLlvmDit.stripProtectedCalleeDits`: any `internal` `constant_time` helper whose EVERY call site comes from another `constant_time` function has its redundant inner `PSTATE.DIT` (`timingsafe_enable/restore`) transition stripped, leaving ONLY the outermost CT boundary guarded (zero security regression, eliminating ~6,140 serialized `msr DIT` transitions per X25519 DH and 6+ per AEAD packet).
2. **`@inline(always)` Codegen & `target(neon|scalar)` Auto-Dispatch on Struct Methods (`compiler/emit/{llvm_bin_pack,llvm_bin,llvm_ast}.al`, `compiler/ast/parse_mod_members.al`, `compiler/sema/symbols_overload.al`):**
   - Wired `@inline(always)` / `@inline(__always)` directly to LLVM `alwaysinline` (flags bit `64`).
   - Fixed the `Wire.funAccessorMask()` bit collision and enabled `target(neon)` / `target(scalar)` / `target(avx2)` automatic dispatch on struct methods as well as free functions.
3. **15 Native NEON Kernel Intrinsics (`compiler/driver/al_pure_capi_neon.al`, `std/intrinsics/simd.al`):**
   - `Simd4<u32>.{zip_lo,zip_hi}` (`ZIP1.4S`/`ZIP2.4S`), `Simd4<u32>.{umull_lo,umull_hi}` (`UMULL.2D`/`UMULL2.2D`), `Simd2<u64>.{umlal_lo,umlal_hi}` (`UMLAL.2D`/`UMLAL2.2D`), zero-cost register bitcasts `as_simd2`/`as_simd4`/`as_simd16` (unlocking 1-cycle `Simd16<u8>.tbl` byte-permutes), and masked lane shifts/masks `shl`/`shr`/`and`/`or`.
4. **Native Multi-Platform Apple Targets (`compiler/driver/{al_pure_pkg,al_pure_llvm}.al`):**
   - Added `--target arm64-ios` (`arm64-apple-ios17.0.0`, `LC_BUILD_VERSION platform=2`) and `--target arm64-iossim` (`arm64-apple-ios17.0.0-simulator`, `platform=7`) for zero-glue Apple XCFrameworks.
5. **Beyond-SOTA Pure `al` NEON Crypto Kernels (`std/crypto/{chacha20,poly1305_neon,poly1305,curve25519_field,x25519}.al`):**
   - **4-block SOA `target(neon)` ChaCha20** (zero intra-round shuffles, 1-cycle `TBL.16B` `rotl(8)`, `ZIP1`/`ZIP2` 4×4 transpose): **~955 ns / 1280B**.
   - **4-way parallel `target(neon)` Poly1305** (`Poly1305Neon.feedQuads` using `UMULL.2D`/`UMLAL.2D`, 64 bytes/carry chain): **~440 ns / 1280B**.
   - **Combined ChaCha20-Poly1305 AEAD (1280B MTU):** **1,608 ns / 759 MiB/s** (up from 4,792 ns / 254.7 MiB/s — **2.98× faster**, beating C11 NEON's 1,917 ns / 636.8 MiB/s by **+19%** and Apple CryptoKit's 2,833 ns / 430.9 MiB/s by **+76%**!).
   - **X25519 DH:** **24,847 ns (24.8 µs)** (up from 101,625 ns — **4.09× faster**, beating C11's 30,333 ns by **+18%**!).
   - Locked in `sh59_phase50_neon_kernels_and_dit.al` + DevTools E2E **`#48`**.
