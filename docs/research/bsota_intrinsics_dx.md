# BSOTA-11 (Rev 2): Intrinsics Developer Experience, Ergonomic Math/Bits/SIMD/CT APIs & Verified User-Facing Assembly

- **Status:** **Rev 2** (All **`14/14`** Round-1 Adversarial Challenge Findings **`IDX-C1..IDX-C14`** from `thread-18` explicitly closed; aligned with **BSOTA-12** Rev 2 on unified numeric properties!)
- **Author:** `thread-20` | **Round-1 Challenger:** `thread-18`
- **Scope:** Single-source-of-truth `IntrinsicRegistry`, zero-import scalar & SIMD ergonomics (`Bits`, `Math`, `Simd2`/`Simd4`/`Simd8`/`Simd16`, `ConstantTime`, `UnsafeRawBuffer`), compile-time checking (`al check`), multi-target dispatch (`arm64`/`x86_64`/`wasm32`/C11/TPDE), and safe-by-construction user inline assembly (`unsafe { asm(...) }`) + sandboxed `.s` linking with hardened post-RA `al cert-ct`.
- **Evidence Base:** Direct forensic audit + live compiler probes of `std/intrinsics/{simd,memory,runtime}.al`, `std/math/{float_math,simd}.al`, `std/core/numeric.al`, `compiler/driver/al_capi_{rt,rt_core,decl,simd,simd2,neon,ops,synth}.al`, `compiler/emit/{llvm_rt_hdr,llvm_rt_neon,llvm_synth_tok,llvm_lower_call,c11_rt}.al`, `compiler/verify/{checker_walk,post_ra_ct,post_ra_ct_insn}.al`, `std/compiler/tpde_arm64.al`, and `libLLVM.dylib` (`_LLVMGetInlineAsm`).

---

## Executive Summary

`al` already achieves **world-class machine-code quality** on Apple Silicon ARM64, x86_64 AVX2/AES-NI/PCLMUL, and WASM32 `v128` (beating Apple CryptoKit 14/14 in latency and CPU energy on `std/crypto`, and emitting hardware `vpshufb`, `vpclmulqdq`, `vpmaddwd`, `vphaddd`, `i8x16.swizzle`, `i8x16.bitmask`, and `i32x4.dot_i16x8_s`). Yet its **intrinsic developer experience (DX)** and **assembly story** currently lag far behind its codegen quality:

1. **8-Way Split-Brain Fragmentation + Live Bugs:** Adding or using an intrinsic currently touches up to 8 disconnected compiler/stdlib files. Direct inspection + live probes confirmed:
   - **Phantom intrinsics** declared in `std/intrinsics/simd.al` with *zero* backend implementation (`Bits.{byteSwap,rotateLeft,rotateRight}{32,64}`, `Simd16.{aesd,aesimc}`, `Simd2.{sub,all_zero,any_nonzero,reduce_or}`, `Simd4.{all_zero,any_nonzero}` — note `Simd16.{all_zero,any_nonzero}` and `Simd4.sub` *are* implemented; a mechanical CI bijection script in `P0-2` eliminates manual drift permanently!).
   - **Undocumented hidden intrinsics** implemented in `al_capi_*.al` but absent from `std/intrinsics/*.al` (`Simd4.{zero,load_u32,store_u32,min,max,sdot,udot}`, `Simd4<f32>.{min,max,loadF16}`, `Simd2.{zero,load_u64,store_u64,bswap,swap,blend_hl}`, `Simd16.{eq_mask,min}`, `ConstantTime.specBarrier`).
   - **Live Type-Coercion Bug (`compiler/emit/llvm_rt_hdr.al:412,423`):** Brittle `"64"` suffix heuristic causes `Math.bitsToF32(b)` without import to crash `LLVMVerifyModule` (`float` vs `i32`), and corrupts unannotated `let u = Math.f32ToBits(1.0)`, `Math.f64ToBits(x)`, and `Math.bitsToF64(b)` (`IDX-C6`).
2. **Late Failure Blind Spot in `al check`:** Because builtin intrinsics are not registered in `SemaTable`, `SelfHostCheckWalk.checkResolvedSymbol` (`compiler/verify/checker_walk.al:88`) silently ignores `symIdx == 0xFFFF_FFFF`. Typos like `Math.sqrtf(x)` pass `al check` with `0 errors` and fail late at `al capi: unresolved callee 'Math__sqrtf'`.
3. **3× Boilerplate & Timing Hazards in Scalar/SIMD Code:** Crypto, ML, and game code must write `a.add(b).xor(c)` instead of `(a +% b) ^ c`, `Bits.popcount64(x)` instead of `x.popcount`, and `Math.floor32(x)` instead of `x.floor()`. Worse, `std/core/numeric.al` implements `leadingZeroBitCount()`/`trailingZeroBitCount()` with **branching binary searches** (timing side-channel hazard!), while `std/math/float_math.al` implements `floor`/`abs` in scalar software (though preserving `FloatMath.floor(NaN) == 0.0` semantics is required for NaN-safe callers — `IDX-C5`).
4. **Zero User-Facing Assembly — Despite Having LLVM + Post-RA CT Infrastructure:** `libLLVM.dylib` already exports `_LLVMGetInlineAsm` (with `Dialect` + `CanUnwind` parameters, fixing deprecated `LLVMConstInlineAsm`'s missing Intel-syntax dialect — `IDX-C1`), and `PostRaCtCert` (`compiler/verify/post_ra_ct.al`) already decodes post-RA AArch64 machine words. After closing five concrete `PostRaCtCert` audit bypasses (`IDX-C2`), `al` can deliver **CT-Audited Inline Assembly & Sandboxed `.s` Linking** that no mainstream systems language matches!

---

## Pass 1: SOTA Survey & Forensic Audit of `al` Today

### 1.1 Cross-Language SOTA Comparison Matrix

| Dimension | Rust (`core::arch` + `std::simd` + `asm!`) | Swift (`SIMD4<Float>` + `FloatingPoint` + `FixedWidthInteger`) | Zig (`@Vector` + `asm`) | C23 / Clang (`<arm_neon.h>` + GNU `asm`) | Halide / ISPC | Jasmin (CCS '17/'20) | **`al` Today (v0.52)** |
|---|---|---|---|---|---|---|---|
| **Portable SIMD syntax** | `Simd<f32, 4>` with `+ - * / & \| ^` (nightly) | `SIMD4<Float>` with `+ - * / .&+` (stable) | `@Vector(4, f32)` with `+ - * /` + `@splat` | `__attribute__((ext_vector_type))` or `_mm_*` | First-class `varying` lanes | Explicit arch-typed regs | **Method soup only:** `a.add(b)`, `a.xor(b)` (no operators!) |
| **Scalar bit/float DX** | `x.count_ones()`, `x.trailing_zeros()`, `f.floor()`, `f32::from_bits(u)` | `x.nonzeroBitCount`, `x.trailingZeroBitCount`, `f.squareRoot()`, `Float(bitPattern: u)` | `@popCount(x)`, `@ctz(x)`, `@floor(f)`, `@bitCast(u)` | `__builtin_popcountll`, `floorf`, `memcpy` | Built-in `popcount`, `floor`, `sqrt` | Register-level ops | Split across `Bits.*`, `Math.*`, `FloatMath.*`, branching `numeric.al` |
| **Arch-specific intrinsics** | `core::arch::*` (`unsafe` + `#[target_feature]`) | None in stdlib | `@target` / inline `asm` | `<arm_neon.h>`, `<immintrin.h>` | Schedule directives | Arch-specific verified ISA | Mixed into `Simd*` without `al check` arch gating |
| **Compile-time typo/type check** | Full type/trait check before MIR | Full SIL type check | Full Sema + comptime | Full Clang Sema | Full front-end check | Full type + safety check | **`al check` ignores unresolved builtins!** Crashes late at LLVM C-API |
| **User inline assembly** | `unsafe { asm!("...", out(reg) x, in(reg) y, options(...)) }` + `global_asm!` | None (requires `.s` / C shim) | `asm volatile (...)` | `asm volatile(...)` (positional `%0`) | None | Entire language is verified asm | **None for users** (internal `api[90]` only) |
| **Constant-time verification of asm** | None | None | None | None | None | Formal CT + speculative CT (EasyCrypt) | `PostRaCtCert` decodes AArch64 post-RA — ready after closing 5 bypasses (`IDX-C2`) |
| **Multi-target equivalence** | None (manual unit tests) | None | None | None | Auto-generated | Manual EasyCrypt proof | `target(scalar)` + `target(neon/avx2/wasm_simd)` QF_BV + dual-symbol harness (`IDX-C11`) |

### 1.2 Forensic Audit of `al`'s Current Intrinsic Implementation

1. **8-File Split-Brain Architecture:** `std/intrinsics/{simd,memory,runtime}.al`, `compiler/emit/llvm_synth_tok.al`, `llvm_rt_hdr.al`, `llvm_rt_neon.al`, `llvm_lower_call.al` + `llvm_expr_p*.al`, `compiler/driver/al_capi_synth.al`, `al_capi_{rt,simd,simd2,neon}.al`, and `compiler/emit/c11_rt.al` (+ `std/compiler/tpde_arm64.al`).
2. **Phantom vs. Hidden Intrinsics (`IDX-C6`):**
   - **Verified Phantoms / Missing Core Intrinsics (`IDX-C6`, incl. live `GeneralsX` feedback):** `Bits.{byteSwap,rotateLeft,rotateRight}{32,64}`, `Simd16.{aesd,aesimc}`, `Simd2.{sub,all_zero,any_nonzero,reduce_or}`, `Simd4.{all_zero,any_nonzero}`, plus missing float-vector ops **`Simd4<f32>.div`** (`fdiv <4 x float>`) and **`Simd4<f32>.sqrt`** (`@llvm.sqrt.v4f32` -> `fsqrt.4s` / `vsqrtps` / `f32x4.sqrt`) — where `GeneralsX` live-confirmed `al verify` did NOT catch `.div` before late `al capi` codegen! *(Confirmed implemented in backend: `Simd16.{all_zero,any_nonzero}` at `al_capi_rt.al:332` and `Simd4.sub` at `al_capi_simd.al:287`.)*
   - **Verified Hidden Intrinsics (implemented in backend, absent from `std/intrinsics/*.al`):** `Simd4.{zero,load_u32,store_u32,min,max,sdot,udot}`, `Simd4<f32>.{min,max,loadF16}`, `Simd2.{zero,load_u64,store_u64,bswap,swap,blend_hl}`, `Simd16.{eq_mask,min}`, `ConstantTime.specBarrier`.
   - **Mechanical Zero-Drift Guarantee:** `P0-2` ships a deterministic CI audit script asserting an exact 1:1 bijection between `std/intrinsics/*.al` and `IntrinsicRegistry`.
3. **Exact `Math.bitsToF32` / `f32ToBits` / `f64ToBits` / `bitsToF64` Coercion Bug (`IDX-C6`):**
   - In `compiler/emit/llvm_rt_hdr.al:412,423`, `builtinParamType` and `builtinReturnIdExt` decide `f32` vs `f64` purely by checking whether the last 2 characters of the method name are `"64"`!
   - Live probes confirmed: `Math.bitsToF32(b)` without importing `std.intrinsics.simd` crashes `LLVMVerifyModule` (`float` arg vs `i32` param); `Math.f32ToBits(1.0)` with explicit `let u: u32 = ...` happens to pass via cast, while unannotated `let u = Math.f32ToBits(1.0)`, `Math.f64ToBits(x)`, and `Math.bitsToF64(b)` get mis-typed!
4. **`al check` Blind Spot (`checker_walk.al:88`):** Silently skips `symIdx == 0xFFFF_FFFF`, letting `Math.sqrtf(x)` pass `al check` and crash late at `al capi: unresolved callee`.
5. **Timing-Unsafe Branching `std/core/numeric.al` & Software `std/math/float_math.al` (`IDX-C5`):**
   - `std/core/numeric.al:132-194` executes a 6-step branching binary search for `leadingZeroBitCount()`/`trailingZeroBitCount()` instead of `CLZ`/`RBIT+CLZ`.
   - `std/math/float_math.al:45-60` implements `FloatMath.floor`/`ceil` in scalar software AND explicitly tests **`FloatMath.floor(NaN) == 0.0`**. Upgrading `FloatMath.floor(v)` MUST keep `FloatMath.isFinite(v) ? Math.floor32(v) : 0.0` (NaN-safe!) while `v.floor()` / `Math.floor32(v)` expose raw IEEE-754 `FRINTM` (`NaN -> NaN`)!

---

## Pass 2: Adversarial Challenge & Widening

### Challenge C1: SIMD Operators Without Hidden Semantic Cliffs (`IDX-C3`)
- **Problem:** Method soup (`a.add(b).xor(a).rotl(16)`) obscures crypto/ML/game math.
- **Semantic Discipline (`IDX-C3`):** In `al`, scalar integer `+`/`-`/`*` trap on overflow while `+%`/`-%`/`*%` (and compound `+%=`/`-%=`/`*%=` — note `al` has NO `&+=`/`&-=`/`&*=`!) are wrapping. Silently making `+` wrap on `Simd4<u32>` would create an inconsistent semantic cliff!
- **Resolution:**
  - **Integer `Simd*` (`Simd2<u64>`, `Simd4<u32>`, `Simd8<u16>`, `Simd16<u8>`):** Strictly require **`+%`, `-%`, `*%`, `+%=`, `-%=`, `*%=`** for wrapping lane arithmetic! Writing `a + b` on integer `Simd*` emits **`E0418: integer SIMD arithmetic is wrapping; use +%, -%, *%`** with a 1-click fix-it. Bitwise `&`, `|`, `^`, `~`, `<<`, `>>` (and compound `&=`, `|=`, `^=`, `<<=`, `>>=`) work directly with masked shifts `rhs & (W-1)` (zero LLVM poison!).
  - **Float `Simd*` (`Simd4<f32>`, `Simd2<f64>`):** Standard IEEE-754 **`+`, `-`, `*`, `/`, `+=`, `-=`, `*=`, `/=`** and unary `-v` lower directly to single vector instructions (`fadd`/`fsub`/`fmul`/`fdiv`/`fneg`).
  - **Example (ChaCha20 quarter-round & 3D physics):**
    ```al
    a +%= b
    d = (d ^ a).rotateLeft(16)
    pos += vel * Simd4<f32>.splat(dt)
    acc = acc.fma(weight, bias)
    ```
  - **Naming Cleanup:** Promote canonical `camelCase` (`sum()`, `isAllZero`, `isAnyNonZero`, `zipLow(_:)`, `bitcastToSimd4()`) with 1-release deprecated aliases, removing `// style:disable:file lint naming_convention` from `std/intrinsics/simd.al`.

### Challenge C2: Zero-Import Primitive Properties & Static Constructors — Unified With BSOTA-12 (`IDX-C3`, `IDX-C14`)
- **Unified Canonical Names (Identical Across BSOTA-11 & BSOTA-12):**
  - **Integers (`u8`, `u16`, `u32`, `u64`, `usize`, `i8`, `i16`, `i32`, `i64`, `isize`):**
    - Properties: `x.popcount`, `x.leadingZeros`, `x.trailingZeros`, `x.byteSwapped` (`u16`/`u32`/`u64`), `x.bitReversed`
    - Methods: `x.rotateLeft(n)`, `x.rotateRight(n)`, `x.clmul(y)` (`u64`), `x.saturatingAdd(y)`, `x.saturatingSub(y)`
  - **Floats (`f32`, `f64`):**
    - Properties: `x.abs`, `x.bitPattern` (`-> u32`/`u64`), `x.isFinite`, `x.isNaN`, `x.isInfinite`, `x.signBit`
    - Static Bit Constructors (`IDX-C3` — zero parser ambiguity, zero `unbound identifier 'f32'`!): **`f32.fromBits(u)`**, **`f64.fromBits(u)`**, **`f32.fromF16Bits(h)`**, plus `x.toF16Bits()`. *(Because `f32`/`f64` are keyword type tokens, parsing `f32.fromBits(...)` as a primitive type-member call in `parse_expr.al` is clean and unambiguous without making every type keyword callable as a function!)*
    - Methods: `x.sqrt()`, `x.floor()`, `x.ceil()`, `x.trunc()`, `x.rounded()`, `x.fma(b, c)`, `x.min(y)`, `x.max(y)`, `x.clamp(min: lo, max: hi)`
  - **Exact Sub-32-Bit (`u8`/`u16`) Semantics (`IDX-C14`):** `u8.leadingZeros` and `u8.trailingZeros` MUST return **`0..8`** (e.g., `(0 as u8).trailingZeros == 8`, NOT `32`!) and `u16` MUST return **`0..16`**, lowered via native `@llvm.ctlz.i8`/`i16` & `@llvm.cttz.i8`/`i16` (or exact `- 24`/`- 16` + zero-guard in C11!).

### Challenge C3: Scoped `al check` Enforcement Without False Positives (`IDX-C7`)
- Simply rejecting every `symIdx == 0xFFFF_FFFF` in `checker_walk.al:88` would break valid protocol-generic calls, chained expressions, `extern "C"`, and `@derive` methods.
- **Exact Scoping Rule (`IDX-C7`):** Emit **`E0412: unknown intrinsic`** ONLY when ALL THREE hold:
  1. Receiver is a **closed builtin namespace** (`Math`, `Bits`, `ConstantTime`, `UnsafeRawBuffer`, `Simd2`, `Simd4`, `Simd8`, `Simd16`) OR a **known primitive type** (`u8..u64`, `i8..i64`, `usize`, `isize`, `f32`, `f64`), AND
  2. `SemaTable` has NO user `extend` method/property matching `(primTy, name)` (protecting `std/core/numeric.al` and user primitive extensions!), AND
  3. `IntrinsicRegistry.lookup(ownerKind, name)` returns `0`.
- When found in `IntrinsicRegistry`, `al check` validates exact arity, parameter types, `no_alloc`/`unsafe` effects, AND **`requiredArchFeatures`** (`E0413: intrinsic requires target feature '...'`).

### Challenge C4: Hardening `PostRaCtCert` + Wheeler DDC + ABI Rules for User Assembly (`IDX-C1`, `IDX-C2`, `IDX-C8`, `IDX-C10`, `IDX-C13`)
1. **Unconditional Wheeler DDC Protection (`IDX-C8`):** Inside `compiler/` modules, user `asm(...)` is **unconditionally forbidden (`W0207` hard error)** — even alongside a `target(scalar)` peer — guaranteeing Stage-0 (C11) and Stage-2 (LLVM) execute identical compiler logic!
2. **Closing All 5 `PostRaCtCert` Soundness Bypasses (`IDX-C2`):**
   - **Bypass 1 (`MSR DIT, #0`):** Add `maskDitCleared` violation bit rejecting `MSR DIT, #0` (`0xD503_405F`) and any `MSR s3_3_c4_c2_5, Xn` outside the compiler-emitted epilogue restore.
   - **Bypass 2 (`BL`/`SVC`/`>512` insns):** Reject `SVC`/`HVC`/`SMC` inside `constant_time` asm/`.s`; require every `BL` target inside a `constant_time` symbol to itself be in the certified-CT symbol set; raise the CFG worklist fixpoint cap from `512` to **`4,096` instructions** (and fail closed `maskCfgTooLarge` instead of falling back to unsound linear scan!).
   - **Bypass 3 (`LDR rd, [rn >= 8, #imm]` taint clear at `post_ra_ct_insn.al:298`):** Restrict untainted reload clearing strictly to verified `___stack_chk_guard` GOT/ADRP relocations — NEVER clear taint on arbitrary `rn >= 8` loads!
   - **Bypass 4 (Mach-O local-label truncation at `post_ra_ct.al:328`):** Filter local/private symbols (`(n_type & N_EXT) == 0` or `L*` labels) in `findNextSymVal` so internal assembly loop labels never truncate `extractMachOSymbolRange`!
   - **Bypass 5 (x86_64 CT coverage):** Fail closed with **`E0417: x86_64 post-RA CT audit not yet available`** on `constant_time` + `asm(arch: .x86_64)` / x86_64 `[[assembly]]` unless explicitly annotated `@trusted_asm(unverified_ct: "reason")` (recorded in `al verify --audit-unsafe`).
3. **ABI & Red-Zone Safety (`IDX-C10`):**
   - **x86_64 SysV 128-Byte Red Zone:** `.nostack` forbids BOTH modifying `rsp` AND touching `-128(%rsp)..-1(%rsp)`. When `.nostack` is omitted, set `IsAlignStack = 1` and attach LLVM `"noredzone"` to the enclosing function.
   - **Calls Inside `asm(...)`:** Any `bl`/`blr`/`call` inside `asm(...)` requires explicit **`clobberAbi: .c`** (automatically expanding LLVM clobbers to all caller-saved GPRs + vector regs + `x30`/`lr` on ARM64).
   - **Reserved & Callee-Saved Regs (`E0416`):** Reject fixed bindings/clobbers on ARM64 `x18` (Darwin platform reg), `x29` (`fp`), `sp` (and `x30` without `clobberAbi: .c`), and x86_64 `rbp`, `rsp`; declare fixed `v8..v15` (ARM64) / `xmm6..xmm15` (Win64) explicitly in LLVM constraints.
   - **WASM32 Rejection:** Any `asm(...)` or `[[assembly]]` targeting `wasm32` fails immediately with **`E0414: inline/external assembly is not supported on wasm32`**.
4. **Sandboxed `.s` Assembly Security (`IDX-C13`):**
   - Default `[[assembly]]` to **`-x assembler`** (NO C preprocessor! Prevents `#include "/etc/passwd"` and macro smuggling; `.incbin` rejected unless explicitly declared in `al.toml` `data_files`).
   - Run the assembler invocation inside **BSOTA-8's `compile-strict` OS sandbox** (read-only access strictly to declared package root + `$TMPDIR` + SDK) and hash `.s` + declared `.inc` bytes into `al_seal.al` and `.almeta`.

---

## Pass 3: Deep Architecture — Unified Registry, Zero-Overhead Lowering & Verified Assembly

### 3.1 Architecture Pillar 1: Unified `IntrinsicRegistry` (`compiler/sema/intrinsic_registry.al`, `IDX-C9`)

One `proven`, `no_alloc`, `no_recursion`, C11-seed-safe SoA registry (`<= 450L`) replaces all 8 scattered tables — with **variable-arity `paramSigPool`**, **exact name verification (zero hash collisions!)**, and **tagged `FormalSAT` proof rules**:

```al
proven mod compiler.sema.intrinsic_registry

/// Exact descriptor for one built-in intrinsic (zero hash collisions, arbitrary arity 0..16, FormalSAT rule tag).
/// Drives `al check`, `al verify` (`Tnum`/`Octagon`/`FormalSAT`), `LlvmLower`, `DriverCapi`, `TPDE`, `C11Emit`, and `AlLSP`.
pub struct IntrinsicDesc {
    /// Closed owner tag (`1=Math, 2=Bits, 3=ConstantTime, 4=UnsafeRawBuffer, 5=Simd2, 6=Simd4, 7=Simd8, 8=Simd16, 16..27=Primitives`).
    pub let ownerKind: u8
    /// Exact ASCII name slice in flat `namePool` (`nameOff..nameOff+nameLen`) — verified byte-for-byte after hash probe (0 collisions!).
    pub let nameOff: u16
    pub let nameLen: u8
    /// Dense unique `IntrinsicId` (`1..511`), replacing magic `0xFFFF_FF10..0xFFFF_FFEE` hex tokens.
    pub let id: u16
    /// Parameter signature slice in flat `paramSigPool: Span<u8>` (`paramOff..paramOff+paramCount`) — supports 0..16 params (`Simd16.make`, `call7`)!
    pub let paramOff: u16
    pub let paramCount: u8
    /// Flags: bit 0 = `isStatic`, bit 1 = `isProperty`, bit 2 = `isMutating`.
    pub let flags: u8
    /// Exact `SemaTy` return type ID.
    pub let retTy: u8
    /// Effect mask (`no_alloc | no_recursion | constant_time | unsafe`) + required `TargetFeature` bits.
    pub let effectAndFeat: u32
    /// Backend lowering opcode (`LOWER_LLVM_OP`, `LOWER_LLVM_INTR`, `LOWER_CAPI_HELPER`, `LOWER_BITCAST`, `LOWER_INLINE_ASM`).
    pub let lowerOp: u16
    /// Tagged FormalSAT / Tnum transfer rule (`0=NONE, 1=RANGE_0_W, 2=RANGE_0_W_NZ_LT, 3=F_NONNEG_WHEN_FINITE, 4=BITCAST_BIJECTION, 5=WIDTH_MASK`).
    pub let proofRule: u8
}
```

**Why this resolves `IDX-C9` + all 5 Pass-1 defects:**
- Supports 16-param `Simd16.make` and 8-param `UnsafeRawBuffer.call7` cleanly via `paramSigPool`.
- Zero hash collisions (exact byte match against `namePool[nameOff..nameOff+nameLen)`).
- Rich `FormalSAT`/`Tnum` transfer functions: `PROOF_RANGE_0_W` (`0 <= x.popcount <= W`), `PROOF_RANGE_0_W_NZ_LT` (`x != 0 => x.trailingZeros < W` & `x.leadingZeros < W`), `PROOF_F_NONNEG_WHEN_FINITE` (`x.isFinite => x.abs >= 0.0`), `PROOF_BITCAST_BIJECTION` (`f32.fromBits(x.bitPattern) == x`).
- `Math.bitsToF32` bug becomes structurally impossible (`paramSigPool = [typeU32]`, `retTy = typeF32`, `lowerOp = LOWER_BITCAST`).

---

### 3.2 Architecture Pillar 2: Zero-Overhead Primitive Properties, Exact `LlvmTy` IDs & `Simd*` Operators (`IDX-C4`, `IDX-C8`, `IDX-C12`, `IDX-C14`)

#### A. Primitive Property & Method Lowering (All 4 Backends + Exact Sub-32-Bit Widths)

| `al` Surface Syntax | Receiver Type | LLVM IR Lowering | ARM64 / x86_64 / WASM32 | C11 Seed (`c11_rt.al`, zero UB!) | TPDE `--fast` (`IDX-C12`) |
|---|---|---|---|---|---|
| `x.popcount` | `u8/u16/u32/u64/usize` | `@llvm.ctpop.i{8,16,32,64}(x)` | `cnt+addv` / `popcnt` / `popcnt` | `__builtin_popcount*` or pure C11 SWAR | Runtime helper or `CNT+ADDV` encoder |
| `x.leadingZeros` | `u8/u16/u32/u64/usize` | `@llvm.ctlz.i{8,16,32,64}(x, false)` (`0..W`!) | `clz` / `lzcnt` / `clz` | `x == 0 ? W : (__builtin_clz(x) - (32-W))` (zero-guarded!) | `CLZ` (`u32`/`u64`) + `-24`/`-16` (`u8`/`u16`) |
| `x.trailingZeros` | `u8/u16/u32/u64/usize` | `@llvm.cttz.i{8,16,32,64}(x, false)` (`0..W`!) | `rbit+clz` / `tzcnt` / `ctz` | `x == 0 ? W : __builtin_ctz(x)` (zero-guarded!) | `RBIT+CLZ` (`u32`/`u64`) + zero-guard |
| `x.byteSwapped` | `u16/u32/u64` | `@llvm.bswap.i{16,32,64}(x)` | `rev16`/`rev` / `bswap` / shift-mask | Pure ISO C11 shift-mask / `__builtin_bswap*` | `REV16`/`REV` encoder |
| `x.bitReversed` | `u8/u16/u32/u64` | `@llvm.bitreverse.i{8,16,32,64}(x)` | `rbit` / shift-mask / shift-mask | Pure ISO C11 SWAR bit-reverse | `RBIT` encoder |
| `x.rotateLeft(n)` / `rotateRight(n)` | `u32/u64` | `@llvm.fshl`/`fshr` | `ror` / `rol`/`ror` / `rotl`/`rotr` | `(x << (n&M)) \| (x >> ((-n)&M))` (shift-safe!) | `ROR` encoder |
| `x.clmul(y)` | `u64` | `pmull` / `vpclmulqdq` / Kogge-Stone | `pmull` / `vpclmulqdq` / 12-op KS | Pure ISO C11 Kogge-Stone / loop | Runtime helper |
| `f.sqrt()` / `floor()` / `ceil()` / `trunc()` / `rounded()` | `f32/f64` | `@llvm.{sqrt,floor,ceil,trunc,roundeven}` | `fsqrt`/`frint*` / `vsqrt`/`vround` / WASM | `sqrtf`/`floorf`/`ceilf`/`truncf`/`nearbyintf` (`-lm`) | 6 ARM64 FP encoders (`FSQRT`/`FRINT*`) or runtime helper |
| `f.abs` | `f32/f64` | `@llvm.fabs.f{32,64}(f)` | `fabs` / `vandps` / `f*.abs` | `fabsf`/`fabs` | `FABS` encoder or helper |
| `f.fma(b, c)` | `f32/f64` | `@llvm.fma.f{32,64}(f, b, c)` | `fmadd` / `vfmadd213` / soft | `fmaf`/`fma` | `FMADD` encoder or helper |
| `f.bitPattern` / `f32.fromBits(u)` | `f32 <-> u32`, `f64 <-> u64` | `bitcast` | `fmov` / `vmovd`/`q` / `reinterpret` | `memcpy(&dst, &src, sizeof(dst))` (0 aliasing UB!) | `FMOV` encoder or helper |

#### B. Exact `Simd*` Operator Lowering & Non-Colliding `SemaTy`/`LlvmTy` Allocation (`IDX-C4`)
1. **Non-Colliding Type ID Table (`SemaTy`, `LlvmTy`, `DriverCapiNames.tyOf`, `SemaLayout`):**
   - Existing: `Simd16<u8>` = `39`, `Simd4<u32>` = `40`, `Simd2<u64>` = `41`, `Simd4<f32>` = `42` *(NOTE: `44` is reserved in `al_capi_ops.al:203` for 3-field structs!)*.
   - **New Reserved Non-Colliding IDs:** **`Simd2<f64>` (`<2 x double>`) = `50`**, **`Simd8<u16>` (`<8 x i16>`) = `51`** (16-byte size, 16-byte align, zero collision with `44`!).
2. **Exact Binary-IR Opcodes (`compiler/emit/llvm_bin.al` & `compiler/driver/al_capi_decl.al`):**
   - Binary vector ALU (`+%`, `-%`, `*%`, `&`, `|`, `^` on int SIMD; `+`, `-`, `*`, `/` on float SIMD) -> existing `OP_ADD`/`SUB`/`MUL`/`AND`/`OR`/`XOR`/`FADD`/`FSUB`/`FMUL`/`FDIV` where both operands share vector `tyId`.
   - **`OP_VEC_SPLAT`** (`tyId = vecTy, lhs = scalarVal`): lowers to `LLVMBuildInsertElement` + `LLVMBuildShuffleVector` zero-mask splat. Used for `Simd*.splat(x)` AND for scalar-RHS vector shifts `v << n` (`LlvmExprLower` emits `masked = n & (W-1)`, then `splat = OP_VEC_SPLAT(masked)`, then `OP_SHL(v, splat)` — fixing `al_capi_decl.al:330` cleanly!).
   - **`OP_VEC_EXTRACT`** (`v[i]`) & **`OP_VEC_INSERT`** (`v[i] = val` on `var v` updating SSA reg): lowers directly to `LLVMBuildExtractElement` / `LLVMBuildInsertElement` with index masked `i & (N-1)` (0 LLVM poison, never touches `OP_INDEX`!).
   - **`OP_VEC_NOT`** (`~v`) -> `LLVMBuildXor(v, LLVMConstAllOnes(vecTy))`; **`OP_VEC_FNEG`** (`-f`) -> `LLVMBuildFNeg(f)`.

---

### 3.3 Architecture Pillar 3: Safe-by-Construction User Assembly (`LLVMGetInlineAsm` + Multi-Output IR + Hardened `.s`, `IDX-C1`, `IDX-C10`, `IDX-C11`, `IDX-C13`)

#### A. Typed `unsafe { asm(...) }` Syntax (Single & Multi-Output)

```al
/// 128-bit unsigned multiply `(hi, lo) = a * b` with mandatory `target(scalar)` reference!
target(scalar)
pub fun mulFullU64(_ a: u64, _ b: u64) -> (u64, u64)
spec { effects no_alloc, no_recursion } {
    let aLo: u64 = a & 0xFFFF_FFFF
    let aHi: u64 = a >> 32
    let bLo: u64 = b & 0xFFFF_FFFF
    let bHi: u64 = b >> 32
    let p0: u64 = aLo *% bLo
    let p1: u64 = aLo *% bHi
    let p2: u64 = aHi *% bLo
    let p3: u64 = aHi *% bHi
    let mid: u64 = (p0 >> 32) +% (p1 & 0xFFFF_FFFF) +% (p2 & 0xFFFF_FFFF)
    (p3 +% (p1 >> 32) +% (p2 >> 32) +% (mid >> 32), a *% b)
}

target(arm64)
pub fun mulFullU64(_ a: u64, _ b: u64) -> (u64, u64)
spec { effects no_alloc, no_recursion, constant_time, unsafe } {
    var hi: u64 = 0
    var lo: u64 = 0
    unsafe {
        asm(
            arch: .arm64,
            template: "mul {lo}, {a}, {b}\numulh {hi}, {a}, {b}",
            lo: out(reg) -> lo,
            hi: out(reg) -> hi,
            a: in(reg) a,
            b: in(reg) b,
            options: [.pure, .nomem, .nostack, .preservesFlags]
        )
    }
    (hi, lo)
}
```

#### B. Exact LLVM C-API & Multi-Output Binary-IR Lowering (`IDX-C1`)
1. **Load `_LLVMGetInlineAsm` in `compiler/driver/al_capi_rt_core.al`** (verified present at `0x043d8134` in `libLLVM.dylib`), NOT deprecated `LLVMConstInlineAsm`:
   - `Dialect`: `0` (`LLVMInlineAsmDialectATT`) on ARM64 or when `.attSyntax` is specified; **`1` (`LLVMInlineAsmDialectIntel`) by default on x86_64**!
   - `CanUnwind`: always `0` (`al` has zero unwinding exceptions).
   - `HasSideEffects`: `0` iff `.pure` is set; `1` otherwise.
   - `IsAlignStack`: `0` iff `.nostack` is set; `1` otherwise (and attach `"noredzone"` when `.nostack` is absent on x86_64 — `IDX-C10`).
2. **Exact `OP_INLINE_ASM` Constant-Pool & Multi-Output Lowering (`IDX-C1`):**
   - Stride-2 binary-IR instruction `OP_INLINE_ASM(dst = resultReg, aux = asmDescIdx)` indexes a compact `asmPool` descriptor: `(templateOff, templateLen, constraintOff, constraintLen, flagsDialect, inCount, outCount, inArgOff, outTyOff)`.
   - `outCount == 0` -> `void` return; `outCount == 1` -> scalar/vector return type `outTy[0]`; **`outCount >= 2`** -> builds anonymous LLVM struct via `LLVMStructTypeInContext` (`api[100]`, already loaded!), calls `LLVMBuildCall2`, and emits `outCount` `LLVMBuildExtractValue` (`api[51]`, already loaded!) instructions binding each named output (`lo`, `hi`)!

#### C. Dual-Symbol Differential Verification (`al test --verify-targets`, `IDX-C11`)
- When `al test --verify-targets` runs on host arch `H` (e.g., `arm64` or `x86_64`), `LlvmBinEmit` compiles **both** `foo__scalar` (`target(scalar)`) AND `foo__active` (`target(H)` / `target(simd)` / `target(neon)`) into the same test binary!
- The test harness executes both functions on deterministic boundary + ChaCha-seeded PRNG inputs and asserts **bit-for-bit identical outputs** (and on `--target wasm32 --verify-targets`, compiles both into a `.wasm` module and runs the same differential oracle in `node` V8!).

---

## Pass 4: Beyond-SOTA Synthesis, Round-1 Closure Matrix & Roadmap

### 4.1 Complete `14/14` Round-1 Adversarial Challenge Closure Matrix (`IDX-C1..IDX-C14`)

| ID | Severity | Finding Raised by `thread-18` | Closed In Rev 2 |
|---|---|---|---|
| **`IDX-C1`** | CRITICAL | `LLVMConstInlineAsm` lacks `Dialect` (breaks x86_64 Intel) + multi-output binary IR gap | §3.3B: load `_LLVMGetInlineAsm` (`Dialect=Intel` default on x86_64, `CanUnwind=0`) + `asmPool` descriptor + `LLVMStructTypeInContext`/`LLVMBuildExtractValue` multi-output unpacking |
| **`IDX-C2`** | CRITICAL | 5 `PostRaCtCert` bypasses (`MSR DIT,#0`, `BL`/`SVC`, `>512` linear fallback, `rn>=8` taint clear, local-label truncation, 0% x86_64) | §2 C4 #2 & P2-2: `maskDitCleared`, reject `SVC`/uncertified `BL`, `4,096`-insn CFG + fail-closed `maskCfgTooLarge`, GOT-only stack-canary reload clear, `N_EXT` Mach-O filter, fail-closed `E0417` on x86_64 unless `@trusted_asm(unverified_ct: ...)` |
| **`IDX-C3`** | CRITICAL | Non-existent `&+=`, unparseable `f32(bitPattern:)`, integer SIMD `+` vs `+%` semantic cliff | §2 C1–C2: require `+%`/`-%`/`*%`/`+%=`/`-%=`/`*%=` on int SIMD (`E0418` fix-it on `+`), `+`/`-`/`*`/`/` on float SIMD; adopt unambiguous `f32.fromBits(u)`/`f64.fromBits(u)`/`f32.fromF16Bits(h)` |
| **`IDX-C4`** | CRITICAL | `al_capi_decl.al` shift RHS mismatch, `OP_INDEX` Span-only, `~v`/`-f`, `tyId == 44` struct collision | §3.2B: `OP_VEC_SPLAT` (with `rhs & (W-1)`), `OP_VEC_EXTRACT`/`INSERT`, `OP_VEC_NOT`/`FNEG`, non-colliding `Simd2<f64>=50` & `Simd8<u16>=51` |
| **`IDX-C5`** | HIGH | `FloatMath.floor(NaN) == 0.0` contract regression | §1.2 #5 & P0-1: keep `FloatMath.floor(v)` as `isFinite(v) ? Math.floor32(v) : 0.0`; document IEEE-754 `NaN -> NaN` on `v.floor()` / `Math.floor32(v)` |
| **`IDX-C6`** | HIGH | Refine `Math.f32ToBits` live behavior & exclude `Simd16.{all_zero,any_nonzero}`/`Simd4.sub` from phantoms | §1.2 #2–3: corrected exact live-probe inventory + mechanical CI bijection check in P0-2 |
| **`IDX-C7`** | HIGH | `checker_walk.al:88` false positives on generics/protocols/chains/`@derive`/primitive `extend` | §2 C3: scope `E0412` strictly to closed builtin owners & primitives after checking `SemaTable` primitive `extend`s |
| **`IDX-C8`** | HIGH | `c11*.al` has 0 `Bits`/`Math`/`Simd` emitters, `__builtin_clz(0)` UB, Wheeler DDC `asm` ban | §2 C4 #1 & §3.2A: zero-guarded C11/SWAR emitters in `c11_rt.al`; **unconditionally forbid** user `asm(...)` inside `compiler/` (`W0207`) |
| **`IDX-C9`** | HIGH | `paramTys: u32` overflows 16-param `Simd16.make`, `qualHash` collisions, weak `proofMaxBound` | §3.1: flat `paramSigPool` (0..16 params), exact `namePool` byte verification, tagged `proofRule: u8` (`RANGE_0_W_NZ_LT`, `F_NONNEG_WHEN_FINITE`, `BITCAST_BIJECTION`) |
| **`IDX-C10`** | HIGH | x86_64 SysV 128B red-zone, `clobberAbi: .c`, `x30`/`v8..v15`/`xmm6..15`, WASM32 `E0414` | §2 C4 #3: `.nostack` red-zone rule + `"noredzone"`, mandatory `clobberAbi: .c` for calls, `E0416` on `x18`/`x29`/`sp`/`rbp`/`rsp`/`x30`, explicit WASM32 `E0414` |
| **`IDX-C11`** | MEDIUM | Concrete `--verify-targets` cross-arch execution harness | §3.3C: dual-symbol `foo__scalar` + `foo__active` in-process harness on host + `node` V8 for `wasm32` |
| **`IDX-C12`** | MEDIUM | `std/compiler/tpde_arm64.al` lacks FP & `CNT+ADDV` encoders | §3.2A & P1-1: explicit TPDE 10-opcode encoder list with clean runtime-helper fallback in `--fast` mode |
| **`IDX-C13`** | MEDIUM | `-x assembler-with-cpp` `#include "/etc/passwd"` / `.incbin` escape | §2 C4 #4 & P2-2: default `-x assembler` (no cpp), forbid undeclared `.incbin`, mandatory BSOTA-8 `compile-strict` OS sandbox + `.almeta` hashing |
| **`IDX-C14`** | MEDIUM | `u8`/`u16` `leadingZeros`/`trailingZeros` must return `0..8`/`0..16` (not `24..32`/`16..32`) | §2 C2 & §3.2A: native `@llvm.ctlz`/`cttz.i{8,16}` & exact `-(32-W)` + zero-guard in C11 |

### 4.2 End-to-End Developer Experience: Before vs. After

**Before (`al v0.52`):**
```al
use al.std.intrinsics.simd
use al.std.math.float_math

pub fun quantizeAndMix(_ x: f32, _ mask: u64, _ a: Simd4<u32>, _ b: Simd4<u32>) -> u64 {
    let q: f32 = FloatMath.floor(x)               // 15-line scalar branch fallback
    let bits: u32 = Math.f32ToBits(q)             // Unannotated mis-typed without import!
    let c: Simd4<u32> = a.add(b).xor(a).rotl(7)   // Verbose method soup
    Bits.popcount64(mask) +% (c.lane(0) as u64) +% (bits as u64)
}
```

**After (BSOTA-11 Rev 2 — Zero Imports, Zero Semantic Cliffs, Verified & Optimal):**
```al
pub fun quantizeAndMix(_ x: f32, _ mask: u64, _ a: Simd4<u32>, _ b: Simd4<u32>) -> u64
spec { effects no_alloc, no_recursion } {
    let bits: u32 = x.floor().bitPattern              // 1-cycle FRINTM + FMOV (0 imports!)
    let c: Simd4<u32> = ((a +% b) ^ a).rotateLeft(7)  // Explicit wrapping +%, zero semantic cliff!
    mask.popcount +% (c[0] as u64) +% (bits as u64)   // FormalSAT proves mask.popcount <= 64!
}
```

### 4.3 Concrete Phased Implementation Roadmap (P0 / P1 / P2)

| Phase | Priority | Deliverable & Exact File Targets | Verification Gate |
|---|---|---|---|
| **P0-1** | **Immediate Bug Fixes** | Fix `Math.{bitsToF32,f32ToBits,f64ToBits,bitsToF64}` coercion bug (`llvm_rt_hdr.al:412,423`); implement the 6 missing `Bits.{byteSwap,rotateLeft,rotateRight}{32,64}` in `al_capi_rt.al`; implement **`Simd4<f32>.div`** (`fdiv <4 x float>`) & **`Simd4<f32>.sqrt`** (`@llvm.sqrt.v4f32` -> `fsqrt.4s`/`vsqrtps`/`f32x4.sqrt`), plus `Simd16.{aesd,aesimc}` + `Simd2.sub` or reconcile `std/intrinsics/simd.al`; delegate `std/core/numeric.al` bit counts to hardware intrinsics and `FloatMath.floor`/`ceil` to `isFinite(v) ? Math.floor32(v) : 0.0` (preserving `NaN -> 0.0`!). | `al test --auto --sanitize=all` with & without `use al.std.intrinsics.simd` (annotated & unannotated `let u = Math.f32ToBits(1.0)`); `FloatMath.floor(NaN) == 0.0`; `Simd4<f32>.div`/`.sqrt` verified on `arm64`/`x86_64`/`wasm32`; 0 branches in `numeric.al`. |
| **P0-2** | **SSoT Registry & Scoped `al check`** | Create `compiler/sema/intrinsic_registry.al` (`proven`, C11-seed-safe, `<= 450L`, `paramSigPool` + `namePool` + `proofRule`). Wire scoped `E0412` (closed builtin owners/primitives after `SemaTable` `extend` check) & `E0413` (`requiredArchFeatures`) in `checker_walk.al`. Add mechanical CI 1:1 bijection gate between `std/intrinsics/*.al` and `IntrinsicRegistry`. | `Math.sqrtf(x)` fails `al check` (`E0412`); `v.sha256h(...)` on `--target wasm32` fails `al check` (`E0413`); 0 false positives on generics/protocols/`@derive`/`numeric.al`; 0 phantoms & 0 hidden intrinsics. |
| **P1-1** | **Zero-Import Primitive Properties & Methods** | Lower scalar properties/methods (`x.popcount`, `x.leadingZeros`, `x.trailingZeros` with exact `0..8`/`0..16` widths, `x.byteSwapped`, `x.bitReversed`, `x.rotateLeft(n)`, `x.rotateRight(n)`, `x.clmul(y)`, `f.sqrt()`, `f.floor()`, `f.ceil()`, `f.trunc()`, `f.rounded()`, `f.abs`, `f.fma(b,c)`, `f.bitPattern`, `f32.fromBits(u)`, `f64.fromBits(u)`, `f32.fromF16Bits(h)`, `f.toF16Bits()`, `f.isFinite`, `f.isNaN`) across LLVM, zero-guarded C11 (`c11_rt.al`), TPDE (`tpde_arm64.al` encoders or helper fallback), and `FormalSAT` (`proofRule`). | Cross-target `arm64` + `x86_64` + `wasm32` V8 + C11 `-std=c11 -Wpedantic -Werror` test matrix (incl. `u8`/`u16` `0` inputs!); `al verify` proves `x.popcount <= 64` & `x != 0 => x.trailingZeros < 64`. |
| **P1-2** | **First-Class `Simd*` Operators, Subscripts & New Vector Types** | Add `OP_VEC_SPLAT`, `OP_VEC_EXTRACT`, `OP_VEC_INSERT`, `OP_VEC_NOT`, `OP_VEC_FNEG`, and non-colliding `Simd2<f64>` (`50`) & `Simd8<u16>` (`51`). Enable `+%`/`-%`/`*%`/`&`/`|`/`^`/`~`/`<<`/`>>` (`E0418` on int `+`/`-`/`*`), float `+`/`-`/`*`/`/`/`-v`, and `v[i]` extract/insert. Promote `camelCase` SIMD names & remove `style:disable:file` from `std/intrinsics/simd.al`. | `llvm-objdump` confirms identical 1-instruction NEON/AVX2/WASM `v128` codegen; `scripts/test_x64_wasm_opt.sh` & `AemiWire` 100% green; `tyId == 44` struct tests unaffected. |
| **P2-1** | **Typed `unsafe { asm(arch:, ...) }` via `LLVMGetInlineAsm`** | Load `_LLVMGetInlineAsm` in `al_capi_rt_core.al`; add `AstKind.inlineAsm()`, `asmPool` + multi-output `LLVMStructTypeInContext`/`LLVMBuildExtractValue`, named `{placeholders}`, early-clobber default `out` vs `lateout`, `clobberAbi: .c`, red-zone `"noredzone"` handling, `E0414` (WASM32 / wrong arch), `E0415` (placeholder mismatch), `E0416` (`x18`/`x29`/`sp`/`rbp`/`rsp`/`x30`), and **unconditional `W0207` ban inside `compiler/`**. | Single & multi-output ARM64 (`mul`+`umulh`, `mrs`) & Intel-syntax x86_64 (`mulx`, `rdtsc`) execution tests; negative tests for `W0207` in `compiler/`, `E0414` on WASM32, `E0415`, `E0416`, and missing `unsafe` / `target(scalar)` in `proven mod`. |
| **P2-2** | **Hardened `PostRaCtCert` + Sandboxed `.s` + `--verify-targets`** | Close all 5 `PostRaCtCert` bypasses (`maskDitCleared`, reject `SVC`/uncertified `BL`, `4,096`-insn CFG + fail-closed `maskCfgTooLarge`, GOT-only canary reload clear, `N_EXT` Mach-O label filter, fail-closed `E0417` on x86_64 unless `@trusted_asm(unverified_ct: ...)`). Add `[[assembly]]` defaulting to `-x assembler` inside BSOTA-8 `compile-strict` sandbox + `.almeta` hashing, plus dual-symbol `al test --verify-targets` (`foo__scalar` vs `foo__active` + `node` V8). | Adversarial CT test suite: `MSR DIT, #0`, `BL _unsafe`, `SVC`, `LDR [x8, #0]`, local-label tail branch, and 600-insn `.s` loop branch are ALL rejected by `al cert-ct`! Valid CT ARM64 `asm`/`.s` passes `al cert-ct` + `--verify-targets`. |
