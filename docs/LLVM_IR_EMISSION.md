# LLVM IR Emission, Target Machine & ARM64 / Multi-Arch Optimization Guide

This document is the engineering reference for **`al`'s 100% pure-`al` LLVM 23 backend** (`compiler/emit/llvm_*.al` and `compiler/driver/al_pure_{llvm*,capi_*}.al`).

Primary performance target: **Apple Silicon ARM64 (`apple-m1` / `apple-m2` / `apple-m3` / `apple-m4`)**, with cross-target support for **`x86_64` ELF** (`--target x86_64`) and **`wasm32`** (`--target wasm32`), plus portable ANSI C11 (`al emit-c`, `compiler/emit/c11_*.al`) for Wheeler Diverse Double-Compiling.

> **Non-Negotiable Invariant:** **Safety, security, correctness, and constant-time guarantees outrank speed.** No LLVM optimization flag or metadata may introduce undefined behavior (UB), poison leakage, aliasing unsoundness, or secret-dependent branches/loads.

---

## 1. End-to-End Pure-`al` Compilation Architecture

`al` drives LLVM 23 directly from pure `al` via `dlopen(libLLVM.dylib)` (zero Swift, zero intermediate textual `.ll` parsing on the hot path):

| Path | Implementation | Input -> Output | Target CPU / Pass Pipeline |
|---|---|---|---|
| **Direct Zero-Text `LLVMBuild*` Backend (`build`, `build-obj`)** | `compiler/emit/llvm_bin*.al`, `compiler/driver/al_pure_capi_*.al`, `compiler/driver/al_pure_llvm*.al` | Binary `LlvmBin` -> in-memory `LLVMModuleRef` via `LLVMBuild*` -> `.o` + `/usr/bin/ld` (`ld_prime`) | Host CPU via `LLVMGetHostCPUName()` + `LLVMGetHostCPUFeatures()` (fallback `apple-m1`), `x86-64-v3` (x86-64 ELF), `generic +simd128` (WASM32); New Pass Manager `default<O0..O3>` + explicit `LLVMPassBuilderOptionsSet*` |
| **In-Process ORC LLJIT (`run`, `test`, `jit`, `repl`, `-e`)** | `compiler/driver/al_pure_llvm.al`, `al_pure_capi_rt*.al` | In-memory `LLVMModuleRef` -> native JIT execution inside `build/al` | Native host CPU with zero subprocess fork |
| **Textual LLVM IR (`emit-llvm`)** | `compiler/emit/llvm_render*.al`, `llvm_builder*.al`, `llvm_expr_*.al` | Checked AST -> `.ll` (opaque `ptr`, LLVM 21/23 syntax) | Inspectable IR for debugging, differential tests, and external toolchains |
| **Portable C11 (`emit-c`)** | `compiler/emit/c11_{ast,buf,expr,expr_ops,rt,stmt}.al` | Checked AST -> portable ANSI C11 (`.c`) | Reproducible bootstrap seed (`seed/al_seed.c.gz`) verified across Apple Clang, Homebrew LLVM Clang, and GNU GCC |

### Target Data Layouts & Triples

- **macOS ARM64 (default host):**
  ```llvm
  target datalayout = "e-m:o-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-n32:64-S128-Fn32"
  ```
- **Linux x86-64 (`--target x86_64`):**
  ```llvm
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  ```
- **WebAssembly (`--target wasm32`):**
  ```llvm
  target triple = "wasm32-unknown-unknown"
  ```

---

## 2. ABI & Value Representation

| `al` Type | LLVM IR Type | Passing Convention (Value / `inout`) | Notes |
|---|---|---|---|
| `bool` | `i1` | `i1 noundef` / return `noundef zeroext i1` | Zero-extended at ABI boundary |
| `u8` / `i8`, `u16` / `i16`, `u32` / `i32`, `u64` / `i64`, `usize` / `isize` | `i8`, `i16`, `i32`, `i64` | `iN noundef` (by value), `ptr` (`inout`) | Natural stack alignment (`1`/`2`/`4`/`8` via `LLVMSetAlignment` in `al_pure_capi_ops.al`) |
| `u128` / `i128` | `i128` | `i128` (`compiler/emit/llvm_wide128.al`) | Native 128-bit arithmetic and conversions |
| `f32`, `f64` | `float`, `double` | `float noundef`, `double noundef` | Strict IEEE-754 (`-O0` == `-O3` bit-exact). Use explicit `Math.fma32` / `Math.fma64` (`@llvm.fma.*` -> ARM64 `fmadd`) for single-rounding hardware FMA |
| `Span<T>` | `{ ptr, i64 }` | Borrowed `(ptr, count)` pair | **Never** `nonnull` (empty slices may have null/dangling `ptr` with `count == 0`); stack-allocated via `Span<T>(stack: N)` |
| `struct S` / `actor A` | `%struct.S = type { ... }` | Value aggregate; `self` read-only borrow; `mutating` / actor `self` mutable pointer | Actor `self` is **never** `readonly` because it mutates embedded actor lock state |
| `enum E` | `%enum.E = type { i8, [N x i64] }` | Value aggregate | 1-byte discriminant tag + payload words |
| `Simd2<u64>`, `Simd4<u32\|f32>`, `Simd16<u8>` | `<2 x i64>`, `<4 x i32\|float>`, `<16 x i8>` | Direct 128-bit NEON (`v0..v31`) / XMM / WASM `v128` register | Zero-overhead register arguments & returns (`al_pure_capi_simd*.al`) |
| Closure `(A) -> B` | `{ ptr, ptr }` | `(fn_ptr, env_ptr)` fat pointer | Stack environment; non-escaping |
| `throws(E) -> T` | `{ i1, T, E }` (or `{ i1, E }` for `void`) | Value-returned tagged struct | Zero C++ exception tables (`nounwind` everywhere) |

---

## 3. Target Machine & Pass-Pipeline Configuration

Configured in `compiler/driver/al_pure_llvm.al` and `compiler/driver/al_pure_llvm_opt.al`:

- **Host ARM64 (Apple Silicon):** Auto-detects host CPU & features via `LLVMGetHostCPUName()` / `LLVMGetHostCPUFeatures()` (falling back to `apple-m1`, which enables `+v8.5a,+lse,+sha3,+dotprod,+fp16,+rcpc` so LSE `ldaddal` atomics and ARMv8 crypto intrinsics select cleanly).
- **Cross-targets:** Deterministic `x86-64-v3` (`--target x86_64`) and `generic +simd128` (`--target wasm32`).
- **PassBuilder options (`-O2` / `-O3`):** Explicitly enables `LoopInterleaving`, `LoopVectorization`, `SLPVectorization`, `LoopUnrolling`, `CallGraphProfile`, and (at `-O3`) `MergeFunctions` via `LLVMPassBuilderOptionsSet*`.
- **Whole-program & optimization diagnostics:** `--whole-program` enables cross-module internalization/inlining; `--opt-notes` prints pass optimization notes.

---

## 4. Safety, Aliasing & Soundness Rules for LLVM Attributes

| Attribute / Metadata | Where Emitted | Soundness Invariant | When Explicitly Withheld |
|---|---|---|---|
| `nounwind` | All `al` functions | `al` uses value-returned `{ i1, T, E }` typed throws and `@llvm.trap()` (no C++ unwinding) | Never withheld |
| `noundef` | Scalar integer/bool parameters & returns (`al_pure_capi_decl.al`) | `al` has no uninitialized locals (`Span(stack:)` zero-inits, every `let`/`var` requires an initializer) | Aggregate structs/enums with potential padding bytes |
| `align N` on `alloca` / `load` / `store` | Typed scalar slots (`al_pure_capi_ops.al`) | Exact natural alignment (`1`/`2`/`4`/`8`) | Byte-addressed `Span<u8>` SIMD loads stay `align 1` |
| Strict IEEE-754 + explicit `Math.fma32`/`fma64` | Scalar `fadd`/`fsub`/`fmul` omit `fast`/`contract` | Bit-exact `-O0` == `-O3` floating-point semantics; explicit `@llvm.fma.*` where hardware FMA is desired | Never silently reorders or contracts float ops |

---

## 5. Constant-Time & Post-RA Side-Channel Certification

Functions declaring `spec { effects constant_time }` preserve side-channel invariants through LLVM and are verified **after register allocation** on emitted machine code:

1. **LLVM IR hardening:** `speculative_load_hardening`, DIT/CSDB/LFENCE barriers, branchless selects (`ConstantTime.select`), and volatile stack wiping (`ConstantTime.wipe`) so Dead Store Elimination cannot remove secret zeroization.
2. **Apple Silicon DMP protection (`--split-secrets-dmp`):** Splits secret stores to satisfy Apple Silicon M1–M4 Data Memory-Dependent Prefetcher (GoFetch) constraints.
3. **Post-RA Machine-Code Certification (`compiler/verify/post_ra_ct.al`, `post_ra_ct_insn.al`):** `al cert-ct <obj.o>` and `al build --cert-ct` disassemble and audit final ARM64/x86-64 machine instructions to verify zero secret-dependent branches, variable-latency divides, or disallowed loads survive LLVM's backend passes.

---

## 6. Hardware Bit-Manipulation, Crypto & FMA Intrinsics

Lowered in `compiler/emit/` and `compiler/driver/al_pure_capi_simd*.al`:

| `al` Call | LLVM Intrinsic | ARM64 Instruction | x86-64 Instruction | Zero-Input Semantics |
|---|---|---|---|---|
| `Bits.trailingZeros32/64(x)` | `@llvm.cttz.i32/i64(x, i1 false)` | `rbit + clz` | `tzcnt` / `bsf` | Defined (`32` / `64`) |
| `Bits.leadingZeros32/64(x)` | `@llvm.ctlz.i32/i64(x, i1 false)` | `clz` | `lzcnt` / `bsr` | Defined (`32` / `64`) |
| `Bits.popcount32/64(x)` | `@llvm.ctpop.i32/i64(x)` | `fmov + cnt + addv` | `popcnt` | Total |
| `Bits.byteSwap32/64(x)` | `@llvm.bswap.i32/i64(x)` | `rev` | `bswap` | Total |
| `Bits.rotateLeft32/64` / `rotateRight32/64` | `@llvm.fshl` / `@llvm.fshr` | `ror` / `extr` | `rol` / `ror` | Total (shift count mod width) |
| `Simd4<u32>.rotl(n)` / `rotr(n)` | `@llvm.fshl.v4i32` / `@llvm.fshr.v4i32` | `rev32.8h` / `shl.4s + usra.4s` | `vprold` / shift+or | Total (mod 32) |
| `Simd16<u8>.tbl(idx)` | `@llvm.aarch64.neon.tbl1.v16i8` (ARM64) | `tbl.16b` | Portable clamped LUT | Returns `0` for `idx >= 16` |
| `Simd4<u32>.sha256h/h2/su0/su1` | `@llvm.aarch64.crypto.sha256*` (ARM64) | `sha256h/h2/su0/su1` | Portable branchless CT helpers | FIPS 180-4 bit-exact |
| `Simd16<u8>.aese/aesd/aesmc/aesimc` | `@llvm.aarch64.crypto.aes*` (ARM64) | `aese/aesd/aesmc/aesimc` | Zero-table GF(2^8) CT helpers | FIPS 197 bit-exact |
| `Math.fma32(a, b, c)` / `Math.fma64(a, b, c)` | `@llvm.fma.f32` / `@llvm.fma.f64` | `fmadd` | `vfmadd213ss/sd` | IEEE-754 single-rounding FMA |

---

## 7. Verified Optimization Benchmarks (Apple M2, Release `-O3`)

Measured on Apple M2 (`arm64-apple-macosx`, Homebrew LLVM 23 `libLLVM.dylib`), interleaved ABAB runs:

| Workload | Baseline | Optimized | Notes |
|---|---|---|---|
| **SHA-256 `hashSimd` (64 MB, CT + ARMv8 SHA2)** (`std/crypto/sha256.al`) | `114.2 ms/MB` (scalar CT) | **`0.537 ms/MB`** (**`1,861.7 MB/s`** median) | `211.8x` vs scalar CT; zero-copy slice + ARMv8 `sha256h/h2/su0/su1`; FIPS 180-4 bit-exact |
| **ChaCha20 `xorStreamSimd` (64 MB, CT + 4-block NEON)** (`std/crypto/chacha20.al`) | `420 MB/s` (1-block NEON) | **`1,035.7 MB/s`** median | `2.47x` vs 1-block NEON; 4-block interleaved NEON; RFC 8439 bit-exact |
| **ML-KEM-NTT (500x)** (`std/crypto/ml_kem_ntt.al`) | `182.1 ms` median | **`16.2 ms` median** | `11.2x` faster (-91.1%) |
| **SHA-256 scalar `hash` (1 MB, CT)** (`std/crypto/sha256.al`) | `428.8 ms` median | **`114.2 ms` median** | `3.75x` faster (-73.4%) |
| `atomicOnly(20M)` + `saxpy` | `116.4 ms` median | **`101.7 ms` median** | `1.15x` faster (-12.7%) with LSE `ldaddal` + native host CPU selection |

Re-run benchmarks locally with `al bench` or `al bench-suite`.
