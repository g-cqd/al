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
| `f32`, `f64` | `float`, `double` | `float noundef`, `double noundef` | Strict IEEE-754 (`-O0` == `-O3` bit-exact). Use explicit `Math.fma32(a, b, c)` / `Math.fma64(a, b, c)` (`@llvm.fma.*` -> ARM64 `fmadd`) for single-rounding hardware FMA. |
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
| `nocapture` | `self`, `mut` params, and `Span<T>` `.ptr` params | Whole-module inter-procedural fixpoint (`computeMayCapturePointerFunctions`) proves pointer cannot escape | **Withheld** if the function (or transitively any callee) returns a `Span`, calls a `native` fn/method or external fn, uses `async let`, `TaskGroup`, `.closure`, or `RawBuf.pointerToU64`/`makeSpan*`/`.ptr` |
| `readonly` | Non-`mut` `self` (non-actor) and non-`mut` `Span<T>` `.ptr` | Immutable borrows cannot write through the pointer | `mut` params, **actor `self`** (mutates embedded `__al_actor_lock`) |
| `willreturn` / `memory(none)` / `memory(argmem: read)` | Leaf non-diverging pure functions (`LLVMEmitter+Concurrency.swift`) | Requires `!mayDiverge && !hasSideEffect && !hasNativeExterns && !blockHasLoop` | Functions with loops, calls, `div`/`unsafe`/`async`/`io`/`constant_time`, or closure params |
| `range(iN 0, K+1)` | Unsigned return values in `safe`/`proven`/`sealed` when `spec { ensures result <= K }` is proven | **Never emitted** when `ir.emitRuntimeChecks == true` or in `draft mod` (K1 soundness!) | `draft` modules, unverified/deferred functions, signed types |
| `nuw` / `nsw` | Checked `+`/`-`/`*` **ONLY** when `ir.emitRuntimeChecks == false` (Formally Proven!) and `forRange` step `add nuw i64 %i, 1` | Proven overflow-free by FormalSAT; `forRange` guards `i < end` (or `i == end` exit before step for `..=`) | **NEVER** on wrapping `+%`/`-%`/`*%` or unchecked/draft arithmetic (`with.overflow` + `@llvm.trap()` used instead!) |
| `align N` on `load`/`store` | Typed `Span<T>` scalar loads/stores (`LLVMEmitter+Expr`, `LLVMEmitter+SpanHelpers`) | `N = AlEmitLLVMContracts.scalarByteStride(bitWidth)` (`1`/`2`/`4`/`8`); `RawBuf.makeSpanU32` / `makeSpanU64` enforce `(addr & (align - 1)) == 0 || len == 0` via `@llvm.trap()` at construction so alignment holds across calls & `local struct` fields! | `Simd*.load`/`store` uses source `Span` element alignment (`align 1` for `Span<u8>`), `RawBuf.load_simd16` stays `align 1` |
| `cold` + `!prof !9` (`2000:1`) | `emitTrapGuard` (`@llvm.trap()`) | Purely an optimization hint (block placement + register allocation); semantics identical whether hint is honored or ignored | Never changes control-flow semantics |
| Strict IEEE-754 + explicit `Math.fma32`/`fma64` | Scalar `fadd`/`fsub`/`fmul` have **no** `contract`/`fast` flags; `Math.fma32`/`fma64` emit `@llvm.fma.f32`/`f64` | Guarantees bit-exact `-O0` == `-O3` floating-point equivalence while giving explicit single-rounding hardware `fmadd` where desired | Never silently alters rounding across optimization levels |

---

## 5. Constant-Time & Side-Channel Codegen Invariants

Any function declaring `spec { effects constant_time }` (transitively enforced by `Checker+Effects.swift` and verified post-emission by `ConstantTimeIRAuditor.swift`) preserves these hardware invariants regardless of optimization level:

1. **Function attribute:** `speculative_load_hardening` attached on the LLVM `define` line.
2. **Hardware DIT (Apple Silicon) + Nested Inner-CT Specialization (`__al_ct_inner`):**
   - Every public/external entry point to a `constant_time` function calls `@timingsafe_enable_if_supported()` on entry and `csdb` + `@timingsafe_restore_if_supported(i64 %dit_tok)` on exit (so external/non-CT callers ALWAYS execute with hardware DIT active!).
   - Simultaneously, `AlEmitLLVM` emits an `internal` `__al_ct_inner` clone of each same-module `constant_time` function with full `speculative_load_hardening`, VellSSLH, and Blade CT intact — omitting ONLY the redundant nested `timingsafe_enable_if_supported()`/`restore()` calls.
   - Intra-CT calls (`ir.isConstantTime == true`) dispatch to `@callee__al_ct_inner`, allowing LLVM to inline small crypto helpers (`rotl32`, `quarterRound`, `rotr`, `ch`, `maj`, `addModuloQ`, `barrettReduce`) directly into outer CT loops with zero redundant syscalls/MSR flips!
3. **VellSSLH speculative load hardening:** Every dynamically-indexed `Span` load masks the index via `select i1 (icmp ult i64 %idx, %len), i64 %idx, i64 0` (`%slh_idx`) followed by `call void asm sideeffect "csdb", ""()` (ARM64) or `"lfence"` (x86-64), **without** `"~{memory}"` clobber so LLVM still keeps scalar locals in registers. Constant offsets (`r[0]`) omit redundant masking.
4. **Blade CT selects & barriers:** `ConstantTime.select_u64` / `select_u32` emit inline `cmp + csel` (ARM64) / `test + cmovne` (x86-64) asm so LLVM's SimplifyCFG can never convert them into secret-dependent `cbz`/`b.eq` branches. `ConstantTime.barrier` emits `asm sideeffect "", "=r,0"`.
5. **Volatile stack wiping:** `ConstantTime.wipe(mut buf)` emits `@llvm.memset.p0.i64(..., i1 true)` (volatile) + empty asm memory barrier so Dead Store Elimination (DSE) can never remove secret zeroization.
6. **Audit gate:** `ConstantTimeIRAuditor.audit` verifies every `constant_time` function has `speculative_load_hardening`, zero variable-latency `udiv`/`sdiv`/`urem`/`srem`, per-load VellSSLH `%slh_idx`, and Apple Silicon M1/M2 DMP `< (1 << 52)` 64-bit secret store safety.

---

## 6. Hardware Bit-Manipulation & FMA Intrinsics (`Bits.*` & `Math.*`)

Implemented in `Sources/AlEmitLLVM/LLVMEmitter+BitMath.swift` and type-checked in `Checker+Borrows.swift` / `Verifier+TypeInfer.swift`:

| `al` Call | LLVM Intrinsic | ARM64 Instruction | x86-64 Instruction | Zero-Input Semantics |
|---|---|---|---|---|
| `Bits.trailingZeros32(x)` / `trailingZeros64(x)` | `@llvm.cttz.i32/i64(x, i1 false)` | `rbit + clz` | `tzcnt` / `bsf` | Defined (`32` / `64` — `is_zero_poison = false`) |
| `Bits.leadingZeros32(x)` / `leadingZeros64(x)` | `@llvm.ctlz.i32/i64(x, i1 false)` | `clz` | `lzcnt` / `bsr` | Defined (`32` / `64` — `is_zero_poison = false`) |
| `Bits.popcount32(x)` / `popcount64(x)` | `@llvm.ctpop.i32/i64(x)` | `fmov + cnt + addv` | `popcnt` | Total |
| `Bits.byteSwap32(x)` / `byteSwap64(x)` | `@llvm.bswap.i32/i64(x)` | `rev` | `bswap` | Total |
| `Bits.rotateLeft32/64(x, n)` / `rotateRight32/64(x, n)` | `@llvm.fshl`/`@llvm.fshr.i32/i64(x, x, n)` | `ror` / `extr` | `rol` / `ror` | Total (shift count modulo bit-width; never UB!) |
| `Simd4<u32>.rotl(n)` / `rotr(n)` | `@llvm.fshl.v4i32` / `@llvm.fshr.v4i32` | `rev32.8h` (`n=16`), `shl.4s + usra.4s` | `vprold` / `vpslld+vpsrld+vpor` | Total (modulo 32) |
| `Simd4<u32>.rotate_lanes(k)` | `shufflevector <4 x i32>` (const) / branchless 3-shuffle + 2-level `select` (dynamic) | `ext.16b` (const) / CT `csel`+`ext` | `pshufd` | Total (`k & 3`, CT-safe) |
| `Simd16<u8>.tbl(idx)` | `@llvm.aarch64.neon.tbl1.v16i8` (ARM64) / portable clamped LUT | `tbl.16b` (single-cycle 16-byte LUT) | Portable clamped LUT (or `pshufb`) | Returns `0` for any `idx >= 16` |
| `Simd4<u32>.bswap()` / `Simd2<u64>.bswap()` | `@llvm.bswap.v4i32` / `@llvm.bswap.v2i64` | `rev32.16b` / `rev64.16b` | `pshufb` | Total |
| `Simd4<u32>.sha256h/h2/su0/su1` | `@llvm.aarch64.crypto.sha256*` (ARM64) / `@__al_sha256*` CT LLVM IR helpers (non-ARM64) | `sha256h.4s` / `sha256h2.4s` / `sha256su0.4s` / `sha256su1.4s` | Portable branchless CT `@__al_sha256*` (`288 MB/s`, `34.6×` vs scalar) | Bit-exact FIPS 180-4 / ARMv8.2-A semantics across all targets |
| `Simd16<u8>.aese/aesd/aesmc/aesimc` | `@llvm.aarch64.crypto.aes*` (ARM64) / zero-table-lookup GF(2⁸) `@__al_aes*` CT helpers (non-ARM64) | `aese.16b` / `aesd.16b` / `aesmc.16b` / `aesimc.16b` | Vectorized `<16 x i8>` GF(2⁸) algebraic S-box/MixColumns (zero lookup tables -> zero cache timing leaks!) | Bit-exact FIPS 197 Appendix C.1 AES-128/256 semantics across all targets |
| `Math.fma32(a, b, c)` / `Math.fma64(a, b, c)` | `@llvm.fma.f32`/`f64(a, b, c)` | `fmadd` | `vfmadd213ss/sd` | IEEE-754 single-rounding FMA (`-O0` == `-O3`) |

### Cross-Arch Purity Fixpoint, Linux Zero-PLT `dso_local`, & Verified `@llvm.assume` (Increment #5)

- **Whole-module per-function purity fixpoint (`computeImpureOrDivergingFunctions` in `LLVMEmitter+ParamAnalysis.swift`):** Computes transitively per function whether it (or any callee) touches I/O, alloc, native/external calls, closures, `RawBuf`/`HeapBuf`/`ObjC`/`Atomic`/`Mutex`/`Semaphore`/`TaskGroup`/`ConstantTime`, actors, `throw`, unbounded `forCond`, or lacks `no_recursion`. Pure helpers in modules that declare `native fun` still receive `willreturn` + `memory(none)` / `memory(argmem: read)` / `memory(argmem: readwrite)`.
- **Draft/trap soundness:** Unverified functions with runtime `@llvm.trap()` checks (`emitRuntimeChecks == true`) NEVER emit `willreturn` or `memory(...)` (preventing LLVM UB from calling `noreturn @llvm.trap()` inside `willreturn`).
- **Linux x86-64 ELF zero-PLT `dso_local` (`LLVMEmitter.swift`):** Non-`internal` definitions on `linuxX86_64` emit `dso_local`, turning PIC `callq fn@PLT` into direct PC-relative `callq` across intra-module calls.
- **Proof-guided `@llvm.assume` (`emitVerifiedRequiresAssumes`):** Strictly gated on `policy >= .proven && !emitRuntimeChecks && !isConstantTime && fn.visibility == .private` (immune to external C/FFI/draft callers!) for pure non-secret integer/count comparisons and alignment masks (`(n & C) == 0`).

### SIMD Memory Safety & Constant-Time Invariants (RT-3 / RT-4 Hardened)

- **Exact vector byte width (`Verifier+TypeInfer.swift` & `LLVMEmitter+Simd.swift`):** `Simd*.load`/`store` computes `vecBytes = lanes * elemBytes` and `neededElems = ceil(vecBytes / spanElemBytes)` (never hardcoding 16 bytes — e.g., `Simd4<u64>` checks 32 bytes). FormalSAT resolves `.ident`, `.mutExpr`/`.moveExpr`, `.member`, and `.slice` (also verifying `lo <= effHi <= parent.len` and no inclusive `u64.max` wraparound!) and **fails closed (`condition: "false"`)** if span length or vector byte width cannot be determined statically.
- **Draft/unverified runtime trap guards:** Unverified functions emit overflow-free `len >= neededElems && idx <= len - neededElems` -> cold `@llvm.trap()`.
- **Constant-time side-channel defenses:** `Checker` rejects `secret`-tainted indices on `Simd*.load`/`store` and forbids storing `secret` SIMD values into public spans. Inside `effects constant_time`, dynamic-index `Simd*.load` AND dynamic-start slices (`msg[off..hi]`) emit VellSSLH index masking (`%slh_idx` + `csdb`/`lfence`) and are audited by `ConstantTimeIRAuditor` (including `__al_ct_inner` clones).

---

## 7. Verified Optimization Benchmarks (Apple M2, Release `-O3`)

Measured on Apple M2 (`arm64-apple-macosx27.2.0`, Homebrew LLVM 23 `libLLVM.dylib`), interleaved ABAB (5–7 rounds):

| Workload | Baseline | Optimized | Speedup / ASM Delta |
|---|---|---|---|
| **SHA-256 `hashSimd` (64 MB, full CT + ARMv8 SHA2)** (`stdlib/crypto/sha256.al`) | `428.8 ms/MB` (`2.3 MB/s`, pre-thread-9); `114.2 ms/MB` (`8.8 MB/s`, scalar CT) | **`0.537 ms/MB`** (**`1,861.7 MB/s`** median, peaks `1,903.7 MB/s`, `34.38 ms` / 64 MB) | **`211.8×` vs scalar CT (`~800×` vs original baseline)!** Zero-copy `msg[off..(off+64)]` slice + `ldp q, q` + `rev32.16b` + 16×`sha256h/h2` + 12×`sha256su0/su1` + all 16 `K` vectors live in NEON regs; 100% FormalSAT proven, CT-audited on macOS & Linux (`288 MB/s` portable non-ARM64 fallback!), FIPS 180-4 bit-exact |
| **ChaCha20 `xorStreamSimd` (64 MB, full CT + 4-block interleaved NEON)** (`stdlib/crypto/chacha20.al`) | `2 MB/s` (pre-thread-9); `420 MB/s` (1-block NEON) | **`1,035.7 MB/s`** median (peaks **`1,052.9 MB/s`**, `61.80 ms` / 64 MB) | **`2.47×` vs 1-block NEON (`~518×` vs original baseline)!** 4-block parallel `xorBlocks4Simd` saturates all 4 Apple Silicon NEON pipes + single CT slice barrier per 256B (100% FormalSAT proven, full DIT + SLH, RFC 8439 bit-exact across 17 edge lengths + 1 MB) |
| **ML-KEM-NTT (500×)** (`stdlib/crypto/ml_kem_ntt.al`) | `182.1 ms` median | **`16.2 ms` median** | **`11.2×` faster (-91.1%)** — inner-CT `__al_ct_inner` eliminates nested `timingsafe_enable/restore` per butterfly while keeping outer DIT + SLH! |
| **SHA-256 scalar `hash` (1 MB, full CT)** (`stdlib/crypto/sha256.al`) | `428.8 ms` median | **`114.2 ms` median** | **`3.75×` faster (-73.4%)** — `0` external calls in `Sha256__compressBlock` (down from 24) + full `effects constant_time` + stack secret wipes! |
| `atomicOnly(20M)` + `saxpy` | `116.4 ms` median | **`101.7 ms` median** | **`1.15×` faster (-12.7%)** — `ldaxr`/`stlxr` -> **`ldaddal`**; `InProcessLLVM` compiles `xar.2d`, `rbit+clz`, `fmadd`, `tbl.16b`, `sha256h/h2/su0/su1` natively |

---

## 8. Pure-`al` Codegen Parity & In-Process LTO (Increment #6)

All 4 roadmap items are now implemented and verified:

1. **ARMv8.2-A Hardware AES (`aese`/`aesd`/`aesmc`/`aesimc`) + Zero-Table-Lookup GF(2⁸) CT Fallback & 4-Block Interleaved ChaCha20 (`1.04 GB/s`):** Completed in `409da95`.
2. **Per-Function Purity Fixpoint (`willreturn`, `memory(none)` / `argmem: read` / `argmem: readwrite`), Draft-Trap Soundness, Linux Zero-PLT `dso_local` & Private Proven `@llvm.assume`:** Completed in `409da95`.
3. **Pure-`al` Self-Hosted Compiler (`bootstrap/driver/al_pure_{llvm,capi_rt,capi_ops}.al`) Codegen Parity:**
   - Added host CPU + feature auto-detection (`LLVMGetHostCPUName`/`LLVMGetHostCPUFeatures`, falling back to `apple-m1`) on host ARM64 while keeping deterministic `x86-64-v3` and `wasm32 +simd128` for cross-targets.
   - Enabled `CallGraphProfile` (`-O2`/`-O3`) and `MergeFunctions` (`-O3`) in `PureLlvm.configurePassBuilder`.
   - Attached `noundef` on scalar integer/bool parameters & returns in `PureCapiOps.declareFileFns` and explicit natural `LLVMSetAlignment` (`1/2/4/8`) on stack `alloca` slots in `PureCapiOps.lowerMemOrCvt` — preserving 100% bit-exact Wheeler DDC (`al_pure_1.o == al_pure_2.o == al_pure_c.o`).
4. **In-Process Multi-Module LTO (`Sources/AlLink/InProcessLLVM+LTO.swift`):**
   - Added `InProcessLLVM.linkAndCompileModules` and `InProcessLLVM.linkBitcodeFilesAndCompile` using LLVM 23 C-API (`LLVMParseBitcodeInContext2` + `LLVMLinkModules2` + `LLVMSetLinkage(..., LLVMInternalLinkage)` internalization) with zero subprocess forks, full cross-module inlining, constant folding, and dead-symbol stripping across package boundaries.
