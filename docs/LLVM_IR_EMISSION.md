# LLVM IR Emission, Target Machine & ARM64 / Multi-Arch Optimization Guide

This document is the authoritative engineering reference for **`al`'s LLVM IR emitter (`AlEmitLLVM`)**, **in-process LLVM 23 compiler & ORC LLJIT (`AlLink`)**, and **pure-`al` zero-text `LLVMBuild*` backend (`bootstrap/driver/al_pure_llvm.al`)**.

Primary performance target: **Apple Silicon ARM64 (`apple-m1` / `apple-m2` / `apple-m3` / `apple-m4`)**, with every IR invariant and pass-pipeline upgrade designed to benefit **all architectures** (`arm64-apple-macosx`, `arm64-apple-ios`, `x86_64-unknown-linux-gnu`, `wasm32-unknown-unknown`).

> **Non-Negotiable Invariant:** **Safety, security, correctness, and constant-time guarantees outrank speed.** No LLVM optimization flag or metadata may introduce undefined behavior (UB), poison leakage, aliasing unsoundness, or secret-dependent branches/loads.

---

## 1. End-to-End LLVM Compilation Architecture

`al` drives LLVM through three aligned paths:

| Path | Implementation | Input -> Output | Target CPU / Pass Pipeline |
|---|---|---|---|
| **Stage-0 Textual LLVM IR** | `Sources/AlEmitLLVM/LLVMEmitter*.swift` | `CheckedModule` -> `.ll` (opaque `ptr`, LLVM 21/23 syntax) | Lowered by `InProcessLLVM` or `LinkerDriver` (`clang`) |
| **Stage-0 In-Process LLVM 23** | `Sources/AlLink/InProcessLLVM.swift`, `InProcessLLVM+OrcJIT.swift` | `.ll` -> `.o` / `.bc` / in-memory ORC LLJIT via lazy `dlopen(libLLVM.dylib)` | Host CPU via `LLVMGetHostCPUName()` + `LLVMGetHostCPUFeatures()` (`AL_TARGET_CPU=portable` -> `apple-m1` / `x86-64-v3`), full New Pass Manager `default<O1..O3>` + `LLVMPassBuilderOptionsSet*` |
| **Pure-`al` Zero-Text Backend** | `bootstrap/driver/al_pure_llvm.al`, `al_pure_capi_{rt,ops}.al`, `bootstrap/semir/emit_llvm.al` | Binary `SemIR` / `LlvmBin` -> in-memory `LLVMModuleRef` via `LLVMBuild*` -> `.o` + `/usr/bin/ld` (`ld_prime`) or ORC LLJIT | `apple-m1` (macOS ARM64), `x86-64-v3` (Linux x86-64), `generic +simd128` (WASM32), New Pass Manager + explicit loop/SLP vectorization options |
| **Unified `AlIR` Tensor/CPU Lane** | `Sources/AlEmitLLVM/AlIRToLLVM.swift`, `LLVMEmitter+AlIR.swift` | `AlIRModule` -> `.ll` with `TargetProfile` attributes | `apple-m4 +sme`, `apple-m1 +neon,+dotprod`, `x86-64-v3 +avx2,+fma,+bmi2`, `wasm32 +simd128` |

### Target Data Layouts & Triples

- **macOS / iOS / iOS-Sim ARM64 (`darwinArm64`, `iosArm64`, `iosArm64Simulator`):**
  ```llvm
  target datalayout = "e-m:o-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-n32:64-S128-Fn32"
  ```
- **Linux x86-64 (`linuxX86_64`):**
  ```llvm
  target triple = "x86_64-unknown-linux-gnu"
  target datalayout = "e-m:e-p270:32:32-p271:32:32-p272:64:64-i64:64-i128:128-f80:128-n8:16:32:64-S128"
  ```

---

## 2. ABI & Value Representation

| `al` Type | LLVM IR Type | Passing Convention (Value / `mut`) | Notes |
|---|---|---|---|
| `bool` | `i1` | `i1 noundef` / return `noundef zeroext i1` | Zero-extended to `w0`/`al` at ABI boundary |
| `u8` / `i8`, `u16` / `i16`, `u32` / `i32`, `u64` / `i64`, `usize` / `isize` | `i8`, `i16`, `i32`, `i64` | `iN noundef` (by value), `ptr noalias nonnull [nocapture]` (`mut`) | Exact natural alignment (`1`/`2`/`4`/`8` via `AlEmitLLVMContracts.scalarByteStride`) |
| `f32`, `f64` | `float`, `double` | `float noundef`, `double noundef` | IEEE-754 with `contract` FMA enabled on `+`/`-`/`*` (see §5.3) |
| `Span<T>` | Split params `(ptr, i64)`; struct field / return `{ ptr, i64 }` | `(ptr [nocapture] [readonly], i64 noundef)` | **Never** `nonnull` (empty slices may have null/dangling `ptr` with `count == 0`). **Never** `noalias` on `mut Span` until Checker enforces inter-Span exclusivity! |
| `struct S` / `actor A` | `%struct.S = type { ... }` (`<{ ... }>` when `@packed`) | Value arg `%struct.S` (copied to entry `alloca`); `self` -> `ptr readonly nonnull [nocapture]`; `mut self` or actor `self` -> `ptr noalias nonnull [nocapture]` | Actor `self` is **never** `readonly` because it mutates `__al_actor_lock` / `__al_actor_owner` / `__al_actor_depth` |
| `enum E` | `%enum.E = type { i8, [N x i64] }` | Value aggregate | 1-byte discriminant tag (`0..255`, verified by `AlEmitLLVMContracts.isValidEnumTag`) + payload words |
| `Simd2<u64>`, `Simd4<u32\|f32>`, `Simd16<u8>` | `<2 x i64>`, `<4 x i32\|float>`, `<16 x i8>` | Direct 128-bit NEON (`v0..v31`) / XMM / WASM `v128` register | Zero-overhead register arguments & returns |
| Closure `(A) -> B` | `{ ptr, ptr }` | `(fn_ptr, env_ptr)` fat pointer | Stack environment; non-escaping |
| `throws(E) -> T` | `{ i1, T, E }` (or `{ i1, E }` for `void`) | Returned in registers (or via `al_cabi_*` out-pointer thunks for C/Swift FFI) | Zero C++ exception tables (`nounwind` everywhere!) |

### Single-Assignment `var Span<T>` Optimization (`LLVMEmitter+Control.swift`, `LLVMEmitter+SpanHelpers.swift`)

`var buf: Span<u32> = StackBuf.alloc_u32(16)` is ubiquitous in crypto, parsing, and DSP kernels where the **elements** are mutated (`buf[i] = x`) while the **span handle itself** is never rebound (`buf = otherSpan`).
- `collectReassignedBindings(in: fn.body)` runs a single linear `ExprWalker.visitAll` pass per function.
- If `buf` never appears on the LHS of `.assign`, `emitVarBindStmt` keeps `(ptr, len)` directly in SSA registers (`LocalSlot(isPointer: false)`), eliminating the `{ ptr, i64 }` stack alloca and all repeated `load { ptr, i64 }` + `extractvalue` sequences on every index/SIMD/call site (**20.5% fewer IR lines in `stdlib/crypto/chacha20.al`**).
- If `buf` IS reassigned (`view = s.utf8`), `storeVarSpanSlot` materializes a `{ ptr, i64 }` stack slot and all consumers (`emitSpanPair`, `loadSpanSlotPair`, `LLVMEmitter+Simd`, `Closure`, `AsyncLet`, `TimingSafe`) unpack it uniformly.

---

## 3. Target Machine & Pass-Pipeline Configuration

### Why Native CPU + Explicit PassBuilder Options Matter on Apple Silicon

Previously, `InProcessLLVM.swift` and `al_pure_llvm.al` hardcoded `CPU = "generic"` and `features = ""` with default `PassBuilderOptions`:
1. **`generic` ARM64 disables LSE atomics (`+lse`):** `atomicrmw add` lowered to a 5-instruction `ldaxr`/`add`/`stlxr`/`cbnz` LL/SC loop instead of a single Apple Silicon **`ldaddal`** instruction.
2. **`generic` ARM64 disables SHA3 (`+sha3`):** `Simd2<u64>.xar` (`@llvm.aarch64.crypto.xar`) and `eor3` (`@llvm.aarch64.crypto.eor3u.v2i64`) — used in Argon2id and SHA-3/Keccak — **crashed `LLVMTargetMachineEmitToFile`** with `Cannot select: intrinsic %llvm.aarch64.crypto.xar`!
3. **`generic` misses the Apple Silicon microarchitectural scheduler** (`apple-m1` / `apple-m2` / `apple-m3` / `apple-m4`: wide 8-wide decode, 4 NEON/FP pipes, 128-byte cache lines, fast unaligned `ldp q0, q1`).

### Current Target Configuration (`InProcessLLVM.swift`, `LinkerDriver.swift`, `al_pure_llvm.al`)

- **Default (native):**
  - `InProcessLLVM` calls `LLVMGetHostCPUName()` + `LLVMGetHostCPUFeatures()` (e.g. `apple-m2` on M2 Macs; fallback `apple-m1` on macOS ARM64 if host probe returns `"generic"`).
  - `LinkerDriver` passes `-mcpu=native` (macOS ARM64) or `-march=native` (x86-64) on release (`-O2`/`-O3`/ThinLTO) links.
  - `al_pure_llvm.al` targets `apple-m1` on macOS ARM64 (baseline for all Apple Silicon Macs — includes `+v8.5a,+lse,+sha3,+dotprod,+fp16,+rcpc`), `x86-64-v3` on Linux x86-64, and `generic +simd128` on WASM32.
- **Portable distribution override:**
  - Set `AL_TARGET_CPU=portable` to target `apple-m1` (macOS ARM64) or `x86-64-v3` (x86-64) for distributable binaries.
  - Set `AL_TARGET_CPU=<cpu>` (and optionally `AL_TARGET_FEATURES=<feats>`) for explicit cross-targeting.
- **PassBuilder options (`-O2` / `-O3`):**
  - Explicitly enables `LoopInterleaving`, `LoopVectorization`, `SLPVectorization`, `LoopUnrolling`, `CallGraphProfile`, and (at `-O3`) `MergeFunctions` via `LLVMPassBuilderOptionsSet*` in both `InProcessLLVM` and `al_pure_llvm.al`.

---

## 4. Safety, Aliasing & Soundness Rules for LLVM Attributes

Every attribute emitted by `AlEmitLLVM` obeys a strict soundness proof obligation:

| Attribute / Metadata | Where Emitted | Soundness Invariant (Why UB Is Impossible) | When Explicitly Withheld |
|---|---|---|---|
| `nounwind` | All `al` functions | `al` uses value-returned `{ i1, T, E }` typed throws and `@llvm.trap()` (never C++ unwinding) | Never withheld |
| `local_unnamed_addr` | All `al` definitions | Functions are never compared by raw address identity across DSOs | Never withheld |
| `noundef` | Scalar integer/bool/float params & non-throwing scalar returns | `al` has no uninitialized locals (`StackBuf` zero-inits, all `let`/`var` require initializers) | Aggregate structs/enums with potential padding bytes; throwing return structs |
| `nonnull` | `self` and `mut` non-Span params | Always backed by a valid caller stack/heap object address | **`Span<T>` `.ptr`** (empty span `count == 0` may be null!), raw `Str` pointers |
| `noalias` | `mut` scalar/struct params, `mut self`, actor `self` | Checker exclusivity prevents passing the same binding twice as `mut` | **`mut Span<T>`** (until full inter-Span slice exclusivity is proven across all call paths!) |
| `nocapture` | `self`, `mut` params, and `Span<T>` `.ptr` params | `al` spans and borrows cannot escape into globals or heap structs | **Withheld** if the function returns a `Span<T>` (single-input Span return tying!) OR if the body mentions `RawBuf.pointerToU64` / `RawBuf.makeSpan*` / `.ptr` |
| `readonly` | Non-`mut` `self` (non-actor) and non-`mut` `Span<T>` `.ptr` | Immutable borrows cannot write through the pointer | `mut` params, **actor `self`** (mutates embedded `__al_actor_lock`) |
| `willreturn` / `memory(none)` / `memory(argmem: read)` | Leaf non-diverging pure functions (`LLVMEmitter+Concurrency.swift`) | Requires `!mayDiverge && !hasSideEffect && !hasNativeExterns && !blockHasLoop` | Functions with loops, calls, `div`/`unsafe`/`async`/`io`/`constant_time`, or closure params |
| `range(iN 0, K+1)` | Unsigned return values in `safe`/`proven`/`sealed` when `spec { ensures result <= K }` is proven | **Never emitted** when `ir.emitRuntimeChecks == true` or in `draft mod` (K1 soundness!) | `draft` modules, unverified/deferred functions, signed types |
| `nuw` / `nsw` | Checked `+`/`-`/`*` **ONLY** when `ir.emitRuntimeChecks == false` (Formally Proven!) and `forRange` step `add nuw i64 %i, 1` | Proven overflow-free by FormalSAT; `forRange` guards `i < end` (or `i == end` exit before step for `..=`) | **NEVER** on wrapping `+%`/`-%`/`*%` or unchecked/draft arithmetic (`with.overflow` + `@llvm.trap()` used instead!) |
| `align N` on `load`/`store` | Typed `Span<T>` scalar loads/stores (`LLVMEmitter+Expr`, `LLVMEmitter+SpanHelpers`) | `N = AlEmitLLVMContracts.scalarByteStride(bitWidth)` (`1`/`2`/`4`/`8`); `StackBuf` is `align 16`, `HeapBuf`/`calloc`/`mmap` are `>= 16`-byte aligned | Unaligned `RawBuf.load_simd16` stays `align 1`; aggregate structs use LLVM default ABI alignment |
| `cold` + `!prof !9` (`2000:1`) | `emitTrapGuard` (`@llvm.trap()`) | Purely an optimization hint (block placement + register allocation); semantics identical whether hint is honored or ignored | Never changes control-flow semantics |
| `contract` (FP) | Scalar `fadd`/`fsub`/`fmul` (`LLVMEmitter+Expr.swift`) | IEEE-754-2008 / C11 `FP_CONTRACT ON` (matches `clang` default): fuses `a * b + c` into hardware `fmadd`/`fmla.4s` (single rounding, higher accuracy & 2× throughput). Does **not** enable `reassoc`/`nnan`/`ninf`/`nsz` (`fast`), so NaN/Inf/signed-zero/order remain strict IEEE-754! | `fdiv`, `frem`, `fcmp` (strict IEEE-754) |

---

## 5. Constant-Time & Side-Channel Codegen Invariants

Any function declaring `spec { effects constant_time }` (transitively enforced by `Checker+Effects.swift` and verified post-emission by `ConstantTimeIRAuditor.swift`) preserves these hardware invariants regardless of optimization level:

1. **Function attribute:** `speculative_load_hardening` attached on the LLVM `define` line.
2. **Hardware DIT (Apple Silicon):** Entry calls `@timingsafe_enable_if_supported()`; exit emits `csdb` + `@timingsafe_restore_if_supported(i64 %dit_tok)`.
3. **VellSSLH speculative load hardening:** Every dynamically-indexed `Span` load masks the index via `select i1 (icmp ult i64 %idx, %len), i64 %idx, i64 0` (`%slh_idx`) followed by `call void asm sideeffect "csdb", ""()` (ARM64) or `"lfence"` (x86-64), **without** `"~{memory}"` clobber so LLVM still keeps scalar locals in registers. Constant offsets (`r[0]`) omit redundant masking.
4. **Blade CT selects & barriers:** `ConstantTime.select_u64` / `select_u32` emit inline `cmp + csel` (ARM64) / `test + cmovne` (x86-64) asm so LLVM's SimplifyCFG can never convert them into secret-dependent `cbz`/`b.eq` branches. `ConstantTime.barrier` emits `asm sideeffect "", "=r,0"`.
5. **Volatile stack wiping:** `ConstantTime.wipe(mut buf)` emits `@llvm.memset.p0.i64(..., i1 true)` (volatile) + empty asm memory barrier so Dead Store Elimination (DSE) can never remove secret zeroization.
6. **Audit gate:** `ConstantTimeIRAuditor.audit` verifies every `constant_time` function has `speculative_load_hardening`, zero variable-latency `udiv`/`sdiv`/`urem`/`srem`, per-load VellSSLH `%slh_idx`, and Apple Silicon M1/M2 DMP `< (1 << 52)` 64-bit secret store safety.

---

## 6. Verified Optimization Benchmarks (Apple M2, Release `-O3`)

Measured on Apple M2 (`arm64-apple-macosx27.2.0`, Homebrew LLVM 23 `libLLVM.dylib`), interleaved ABAB (7 rounds):

| Workload | Baseline (`generic`, pre-pass) | Optimized (Native CPU + IR pass) | Key ASM / IR Delta |
|---|---|---|---|
| `saxpy(16K × 20K)` + `atomicOnly(20M)` ABAB | `116.4 ms` median | **`101.7 ms` median (`1.15×`, -12.7%)** | `fmul.4s`+`fadd.4s` -> **`fmla.4s`** (`fmadd` scalar); `ldaxr`/`stlxr` loop -> single **`ldaddal`** |
| `stdlib/crypto/chacha20.al` emitted LLVM IR | `1,033` IR lines | **`821` IR lines (-20.5%)** | Eliminated `{ ptr, i64 }` stack slots & reload chatter on non-reassigned `var StackBuf` |
| `InProcessLLVM` on `Simd2<u64>.xar` + `Atomic.fetch_add` | **Crash** (`Cannot select llvm.aarch64.crypto.xar`) + LL/SC | **Compiles cleanly to `xar.2d` + `ldaddal` + `fmla.4s`** | Native `LLVMGetHostCPUName()` (`apple-m2`) + `PassBuilderOptions` |

---

## 7. Roadmap of Next LLVM IR & ARM64 Micro-Optimizations

Planned increments (each gated by ABAB release measurements + `thread-6` red-teaming):

1. **Dedicated Bit-Manipulation & Rotate Intrinsics (`cttz`, `ctlz`, `ctpop`, `rotr`/`rotl`, `bswap`):**
   - Expose hardware `llvm.cttz` (`rbit` + `clz` on ARM64 / `tzcnt` on x86-64), `llvm.ctlz` (`clz` / `lzcnt`), `llvm.ctpop` (`cnt` / `popcnt`), and scalar `llvm.fshl`/`llvm.fshr` (`extr` / `ror` on ARM64).
   - Immediate impact: replaces the 12-instruction software bit-scan loop inside `Dictionary<K, V>.findSlot` (`stdlib/collections/dictionary.al` lines `b24..b40` in ARM64 ASM!) with a single 2-instruction `rbit + clz` (`~2×` faster SwissTable probe loop on hash collisions/lookups).
2. **Proof-Guided `@llvm.assume` & Loop-Invariant Facts in Stage-0 `LLVMEmitter`:**
   - Emit `@llvm.assume(i1 ...)` from FormalSAT-proven `requires` clauses (e.g., `buf.count >= 64`, alignment/power-of-two masks) in verified (`proven`/`sealed`) functions so LLVM's LoopVectorize / SCEV can eliminate scalar epilogues and prove trip counts.
3. **Fast-Path `String.utf8` & `Dictionary` `align` / `inbounds` / Branch Weights:**
   - Emit `!prof` branch weights on SSO vs heap `String` paths and empty-table guards; hoist `Span` bounds checks out of `for i in 0..n` loops when `n <= buf.count` is statically dominated.
4. **ARM64 Hardware Crypto & SIMD Extensions (`AES`, `SHA256`, `NEON TBL`, `Simd4<u32>` ChaCha20):**
   - Add portable `Simd4<u32>` vector rotation (`llvm.fshl.v4i32` -> NEON `shl`+`sri` or `rev32`/`rev16` for 16-bit/8-bit rotates in ChaCha20) and `Simd16<u8>.tbl` (`@llvm.aarch64.neon.tbl1`) for single-cycle 16-byte SIMD lookup tables (Base64, HTTP token/whitespace scanning, JSON structural indexing).
5. **ThinLTO & Cross-Module `internal` Visibility Tuning:**
   - Mark non-exported module helpers `internal` + enable in-process ThinLTO bitcode emission in `InProcessLLVM` so cross-module `stdlib` helpers (`String`, `Dictionary`, `ChaCha20`) inline across package boundaries at zero runtime overhead.
