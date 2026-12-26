# BSOTA-11 Round-1 Adversarial Challenge: Intrinsics DX, Ergonomic Math/Bits/SIMD/CT APIs & Verified User-Facing Assembly

- **Target Document:** `/Users/gc/Developer/al/docs/research/bsota_intrinsics_dx.md` (Rev 1 by `thread-20`)
- **Challenger:** `thread-18` (Round-1 Adversarial Challenge — strictly read-only to `.al` source files)
- **Verdict:** **REVISE (Rev 2 Required)** — Strong forensic audit (live-confirmed `Math.bitsToF32` crash without import, `Bits.byteSwap32` phantom, `Math.sqrtf` `al check` blind spot, and branching `std/core/numeric.al`), **but live compiler probes & source verification uncovered `14` concrete blind spots (`IDX-C1..IDX-C14`: `4` CRITICAL, `6` HIGH, `4` MEDIUM)** that would cause compile crashes, unsound `al cert-ct` audits, C11 seed bootstrap breakage, or silent API contract regressions if implemented as written.

---

## Summary of Round-1 Findings (`14` Total: `4` CRITICAL, `6` HIGH, `4` MEDIUM)

| ID | Severity | Category | One-Line Summary |
|---|---|---|---|
| **`IDX-C1`** | **CRITICAL** | LLVM C-API / Inline Asm | `LLVMConstInlineAsm` (`api[90]`) is deprecated and has **NO dialect arg** (breaks Intel-syntax x86_64!); must load `_LLVMGetInlineAsm` + design multi-output struct lowering for stride-2 binary IR. |
| **`IDX-C2`** | **CRITICAL** | `PostRaCtCert` Soundness | Five real bypasses in `post_ra_ct.al` / `post_ra_ct_insn.al` on user `asm`/`.s`: `MSR DIT, #0` allowed, `BL`/`SVC` unchecked, `>512`-insn skips CFG, untainted `rn>=8` clears taint, `0%` x86_64 coverage (must fail closed `E0417`), and local labels truncate `extractMachOSymbolRange`. |
| **`IDX-C3`** | **CRITICAL** | Lexer / Parser / Semantics | `&+=`/`&-=`/`&*=` do **NOT exist** in `al` (`+%=`/`-%=`/`*%=`); `f32(bitPattern: u)` fails live `al check` (`unbound identifier 'f32'`); silent wrapping `+` on integer `Simd*` conflicts with scalar trapping `+` (require `+%`/`-%`/`*%` on int SIMD!). |
| **`IDX-C4`** | **CRITICAL** | `al_capi_decl.al` / `LlvmTy` | Vector `+`/`<<`/`~`/`v[i]` do NOT "just work" in `al_capi_decl.al`: shift RHS type mismatch (`<4 x i32>` vs `i32`), `OP_INDEX` is `Span`-only, `~v`/`-f` need vector consts/FNeg, and `tyId == 44` ALREADY collides with a 3-field struct (`al_capi_ops.al:203`)! |
| **`IDX-C5`** | **HIGH** | Breaking API Regression | `std/math/float_math.al` documents & tests `FloatMath.floor(NaN) == 0.0`; blindly replacing it with IEEE `FRINTM` (`Math.floor32(NaN) == NaN`) breaks existing NaN-safe callers. |
| **`IDX-C6`** | **HIGH** | Audit Accuracy | Live probe confirmed `Math.bitsToF32` (no import) fails `LLVMVerifyModule`, but `Math.f32ToBits(1.0)` passed `run=0`; `Simd16.{all_zero,any_nonzero}` (`al_capi_rt.al:332`) & `Simd4.sub` (`al_capi_simd.al:287`) ARE implemented — replace manual counts with exact CI script audit. |
| **`IDX-C7`** | **HIGH** | `al check` False Positives | Tightening `checker_walk.al:88` (`symIdx == 0xFFFF_FFFF`) without scoping strictly to closed builtin owners/primitives + checking `SemaTable` primitive extensions first will break valid generic/protocol/chained/`@derive` code. |
| **`IDX-C8`** | **HIGH** | C11 Seed & Wheeler DDC | `compiler/emit/c11*.al` currently has **ZERO** `Bits`/`Math`/`Simd` emitters; `__builtin_clz(0)`/`ctz(0)` are C UB; and user `asm(...)` must be **unconditionally forbidden** inside `compiler/` (even with `target(scalar)` peer!) to protect Wheeler DDC. |
| **`IDX-C9`** | **HIGH** | `IntrinsicRegistry` Design | `paramTys: u32` overflows on `Simd16.make` (16 params) & `call7` (8 params); `qualHash: u64` lacks collision proof; `proofMaxBound: u16` cannot encode `f.abs >= 0.0`, `x != 0 => ctz < W`, or `bitcast` bijections. |
| **`IDX-C10`** | **HIGH** | x86_64 / ARM64 ABI Hazards | Missing x86_64 SysV 128-byte **red-zone** clobber rules, `clobber_abi("C")` for asm containing calls, ARM64 `x30` (`lr`) + `v8..v15` / Win64 `xmm6..15` callee-saved rules, and explicit `E0414` rejection on `wasm32`. |
| **`IDX-C11`** | **MEDIUM** | `--verify-targets` Mechanics | One host cannot execute `arm64` + `x86_64` simultaneously; specify dual-symbol in-process differential harness (`foo__scalar` vs `foo__active_target`) + `node` V8 for `wasm32`. |
| **`IDX-C12`** | **MEDIUM** | TPDE Backend Scope | `std/compiler/tpde_arm64.al` currently lacks FP (`FSQRT`/`FRINT*`/`FABS`/`FMOV`) and `CNT+ADDV` encoders; specify explicit TPDE opcode list or clean runtime-helper fallback so P1-1 is not blocked. |
| **`IDX-C13`** | **MEDIUM** | `.s` Assembly Security | `-x assembler-with-cpp` allows `#include "/etc/passwd"` and `.incbin` escapes in untrusted packages! Default to `-x assembler` (no cpp) + wrap inside BSOTA-8's `compile-strict` OS sandbox + hash `.s` + includes into `.almeta`. |
| **`IDX-C14`** | **MEDIUM** | `u8`/`u16` Bit-Count Widths | Zero-extending `u8`/`u16` into `ctlz.i32` returns `24..32` / `16..32` instead of `0..8` / `0..16`; specify exact width adjustment (`- 24`, `- 16`, and `x == 0 ? W : cttz`) for sub-32-bit integers. |

---

## Detailed Adversarial Analysis (Evidence-Backed)

### `IDX-C1` [CRITICAL]: `LLVMConstInlineAsm` (`api[90]`) Breaks x86_64 Intel Syntax + Multi-Output Asm Binary IR Gap
- **Rev 1 Claim (Pass 3.3A–B, Open Question #2):** Proposes defaulting x86_64 `asm(...)` to Intel syntax (with `.attSyntax` opt-in) and lowering `OP_INLINE_ASM` directly to `LLVMConstInlineAsm` (`api[90]`).
- **Live Evidence (`nm -gU /opt/homebrew/opt/llvm/lib/libLLVM.dylib` & `compiler/driver/al_capi_rt.al:73`):**
  - `LLVMConstInlineAsm(Ty, AsmString, Constraints, HasSideEffects, IsAlignStack)` is deprecated in LLVM and has **no `Dialect` parameter** — it unconditionally emits `LLVMInlineAsmDialectATT`! Passing `"mulx rdx, rax, rcx"` to `api[90]` fails LLVM MC assembly.
  - `_LLVMGetInlineAsm` **is** exported in `libLLVM.dylib` (`0x043d8134 T _LLVMGetInlineAsm`) with signature:
    ```c
    LLVMValueRef LLVMGetInlineAsm(
        LLVMTypeRef Ty, const char *AsmString, size_t AsmStringSize,
        const char *Constraints, size_t ConstraintsSize,
        LLVMBool HasSideEffects, LLVMBool IsAlignStack,
        LLVMInlineAsmDialect Dialect, LLVMBool CanUnwind);
    ```
  - **Multi-Output Gap:** Real crypto/systems assembly (`umulh`+`mul`, `rdtsc` returning `(eax, edx)`, `adc` chains) produces 2+ outputs, which LLVM inline asm returns as an anonymous struct `{i64, i64}`. `al`'s stride-2 64-bit binary IR (`op, tyId, dst, lhs, rhs, aux`) currently has no multi-output asm return unpacking!
- **Required Fix in Rev 2:**
  1. Load `LLVMGetInlineAsm` in `al_capi_rt_core.al` (always passing `CanUnwind = 0`, `Dialect = AD_Intel` by default on x86_64 / `AD_ATT` when `.attSyntax` is set).
  2. Specify exact binary-IR constant-pool layout for `OP_INLINE_ASM` (`cpool` entry holding template offset/len, constraint offset/len, flags, dialect, `inCount`, `outCount`, operand regs/types) and how `outCount >= 2` builds an anonymous `LLVMStructTypeInContext` (`api[100]`) + `LLVMBuildExtractValue` (`api[51]`) into the named output locals!

### `IDX-C2` [CRITICAL]: Five Concrete Soundness Bypasses in `PostRaCtCert` on User `asm(...)` & External `.s`
- **Rev 1 Claim (Pass 2 C4, Pass 3.3C, Open Question #3):** Claims `PostRaCtCert` (`compiler/verify/post_ra_ct.al`) automatically audits user `asm(...)` and `[[assembly]]` `.s` symbols for secret branches, `UDIV`/`SDIV`, secret memory indexing, unsplit DMP spills, and `PSTATE.DIT` preservation.
- **Direct Code Verification (`compiler/verify/post_ra_ct.al:120-245,328-346` & `post_ra_ct_insn.al:280-445`):**
  1. **Silent `MSR DIT, #0` Disable Bypass:** `post_ra_ct_insn.al:424` ONLY checks `w == 0xD503_415F` (`MSR DIT, #1`). A user `asm` or `.s` routine executing `MSR DIT, #0` (`0xD503_405F`) or `MSR s3_3_c4_c2_5, xzr` silently **turns off hardware DIT** mid-function and passes `al cert-ct` with `violationMask == 0`!
  2. **Uncertified `BL` Calls, `SVC` Syscalls & `>512`-Instruction Linear Fallback:** `PostRaCtInsn.auditOne` performs **zero** validation on `BL` callees (an assembly routine can `BL _unsafe_helper`!), **zero** rejection of `SVC`/`HVC`/`SMC`, and `certifyFuncCfg` (`post_ra_ct.al:155`) abandons the CFG worklist fixpoint whenever `fnLen > 512` (falling back to linear `certifyFuncLarge`, which misses backward loop-carried taint in 600+ instruction `.s` NTT/P-256 kernels!).
  3. **Memory-Loaded Secret Taint Clearing (`post_ra_ct_insn.al:298`):** `updateStackReloadTaint` explicitly **clears** destination taint on `LDR rd, [rn, #imm]` whenever `rn >= 8` is untainted (designed for `___stack_chk_guard`!). In a hand-written `.s` function that copies a secret pointer `x0 -> x8` or loads secrets from a struct pointer in `x8`, `PostRaCtCert` silently marks the loaded secret as **public**!
  4. **Local-Label Truncation of `.s` Symbols (`post_ra_ct.al:328`):** `extractMachOSymbolRange` computes symbol length as `nextSymVal - targetOff`. If a `.s` file contains internal loop labels or constant pools emitted into the Mach-O symbol table inside `__TEXT,__text`, `findNextSymVal` stops at the first internal label — leaving the rest of the assembly routine **completely unaudited**!
  5. **Zero x86_64 Coverage (Answer to Open Question #3):** `PostRaCtCert` decodes AArch64 only.
- **Required Fix in Rev 2:**
  1. Add `maskDitCleared` violation bit rejecting `MSR DIT, #0` (`0xD503_405F`) and any `MSR s3_3_c4_c2_5, Xn` outside the audited epilogue restore; reject `SVC`/`HVC`/`SMC` and uncertified `BL` targets inside `constant_time` asm/`.s`.
  2. Raise or make dynamic the CFG fixpoint cap (`512 -> 4,096` words) for `constant_time` `.s` symbols, restrict `rn >= 8` taint clearing strictly to known `___stack_chk_guard` relocations (NOT arbitrary loads!), and filter Mach-O local/private labels (`N_EXT` or `L*` skip) in `extractMachOSymbolRange`.
  3. **Fail closed (`E0417`)** on `constant_time` + `asm(arch: .x86_64)` / x86_64 `[[assembly]]` until an x86_64 post-RA decoder lands, unless explicitly annotated `@trusted_asm(unverified_ct: "...")` (surfaced in `al verify --audit-unsafe`).

### `IDX-C3` [CRITICAL]: Non-Existent `&+=` Operator, Unparseable `f32(bitPattern:)`, and Integer `Simd*` `+` vs `+%` Semantics
- **Live Evidence (`compiler/lexer/scanners.al:346-354` & live `al check`):**
  1. `grep "&+=" compiler/lexer/` returned **0 matches**. `al`'s wrapping compound assignment operators are **`+%=`**, **`-%=`**, **`*%=`** — NOT Swift's `&+=`/`&-=`/`&*=`.
  2. Live `al check` on `let f: f32 = f32(bitPattern: 0x3F80_0000)` failed with **`error: unbound identifier 'f32'`** (`rc=4`)! Primitive type keywords are not expression-position callees in `compiler/ast/parse_expr.al`.
  3. **Answer to Open Question #1 (Integer SIMD `+` vs `+%`):** Silently making `+` wrap on `Simd4<u32>` while scalar `u32 + u32` traps on overflow violates `al`'s core principle of no hidden semantic cliffs.
- **Required Fix in Rev 2:**
  1. On **integer `Simd*`**, require **`+%`, `-%`, `*%`, `+%=`, `-%=`, `*%=`** for wrapping lane arithmetic (emitting a clear `E0418: integer SIMD arithmetic is wrapping; use +%, -%, *%` diagnostic with 1-click fix-it if `+`/`-`/`*` is written!). Reserve `+`, `-`, `*`, `/` for **float `Simd*`** (`Simd4<f32>`, `Simd2<f64>`). Delete all `&+=`/`&-=`/`&*=` typos from the spec.
  2. Either (a) explicitly add primitive-type-constructor parsing in `compiler/ast/parse_expr.al` + `checker_walk.al` for `f32(bitPattern:)` / `f64(bitPattern:)` / `f32(f16Bits:)` (scoping the grammar change cleanly), OR (b) adopt zero-grammar-change static constructors `f32.fromBits(u)` / `f64.fromBits(u)` / `f32.fromF16Bits(h)` alongside `f.bitPattern` / `f.toF16Bits()`. State the choice and parser impact explicitly in P1-1!

### `IDX-C4` [CRITICAL]: `al_capi_decl.al` Vector Lowering Gaps & `LlvmTy` ID `44` Collision
- **Rev 1 Claim (Pass 3.2B):** Claims `al_capi_ops.al` ALREADY supports vector operands on `OP_ADD`..`OP_FDIV` and only `Sema`/`LlvmExprLower` reject them, and proposes adding `Simd2<f64>` and `Simd8<u16>`.
- **Direct Code Verification (`compiler/driver/al_capi_decl.al:329-400` & `al_capi_ops.al:203`):**
  1. **`Simd4<u32> << u32` Type Mismatch:** `DriverCapiDecl.lowerAluOrMem:330-331` resolves BOTH `lhs` and `rhs` using the same `tyId`. In `v << 7`, `rhs` is scalar `i32` while `lhs` is `<4 x i32>` — `LLVMBuildShl` crashes `LLVMVerifyModule` unless `LlvmExprLower` first emits a `splat(rhs & (W-1))` vector!
  2. **`v[i]` Subscript:** `al_capi_ops.al:215` lowers `OP_INDEX` strictly via `lowerSpanOps` (GEP + memory load). A register-resident `Simd4<u32>` has no memory address — `v[i]` and `v[i] = val` require dedicated `OP_VEC_EXTRACT` / `OP_VEC_INSERT` opcodes (`LLVMBuildExtractElement`/`InsertElement`) + SSA update of `var v`!
  3. **Unary `~v` and `-f`:** `~v` requires `LLVMConstAllOnes(vecTy)` (not scalar `-1`), and unary `-f` on `Simd4<f32>` requires `LLVMBuildFNeg`.
  4. **`LlvmTy` ID Collision (`al_capi_ops.al:203`):** `SemaTy.typeSimd4F32()` is `42`, and **`tyId == 44` is ALREADY hard-wired in `al_capi_ops.al:203`** for a 3-field struct (`s0`, `s1`, `ct[1]`)! Adding `Simd2<f64>` and `Simd8<u16>` without an explicit `SemaTy`/`LlvmTy`/`DriverCapiNames.tyOf`/`SemaLayout` ID allocation table will corrupt struct codegen!
- **Required Fix in Rev 2:** Specify exact binary-IR opcodes (`OP_VEC_SPLAT`, `OP_VEC_EXTRACT`, `OP_VEC_INSERT`, `OP_VEC_FNEG`, `OP_VEC_NOT`), non-colliding `SemaTy`/`LlvmTy` IDs (e.g., `50`/`51`), and the `splat(shift & (W-1))` lowering rule for vector shifts.

### `IDX-C5` [HIGH]: `FloatMath.floor(NaN) == 0.0` Breaking Contract Regression
- **Direct Code Verification (`std/math/float_math.al:45-60`):** `FloatMath.floor` explicitly guarantees *"returns `0.0` for non-finite inputs"* (`if !FloatMath.isFinite(value) { return 0.0 }`), whereas IEEE-754 `FRINTM` (`Math.floor32`) returns `NaN` on `NaN` and `+Inf` on `+Inf`.
- **Required Fix in Rev 2:** Keep `FloatMath.floor(v)` as `FloatMath.isFinite(v) ? Math.floor32(v) : 0.0` (and `FloatMath.ceil(v)` as `FloatMath.isFinite(v) ? Math.ceil32(v) : 0.0`) — preserving 100% NaN-safe backwards compatibility while getting hardware `FRINTM`/`FRINTP` — and document that `v.floor()` / `Math.floor32(v)` provide strict IEEE-754 hardware semantics.

### `IDX-C6` [HIGH]: Live Probe Refinement of `Math.f32ToBits` & Exact Phantom/Hidden Inventory
- **Live Probe Results:**
  - `Math.bitsToF32(b)` without import: **CONFIRMED CRASH** (`LLVMVerifyModule failed: Call parameter type does not match function signature! float ... i32`).
  - `Math.f32ToBits(1.0)` without import (with explicit `let u: u32 = ...`): **PASSED (`run=0`)**! (The bug bites on **unannotated `let u = Math.f32ToBits(1.0)`** or `Math.f64ToBits(1.0)` / `Math.bitsToF64(b)`!)
  - `Simd16.all_zero` / `Simd16.any_nonzero` (`al_capi_rt.al:332`) and `Simd4.sub` (`al_capi_simd.al:287`) **ARE** implemented (make sure Rev 2's phantom list excludes them and adds a deterministic Python/al audit script in P0-2 to mechanically verify the exact count with `0` drift!).

### `IDX-C7` [HIGH]: `al check` False-Positive Bomb on `symIdx == 0xFFFF_FFFF`
- **Direct Code Verification (`compiler/verify/checker_walk.al:87-90`):** `symIdx == 0xFFFF_FFFF` is hit not only for builtins, but also for protocol-generic receivers, unresolved chained member calls, `extern "C"` symbols, and `@derive` methods.
- **Required Fix in Rev 2:** Emit `E0412: unknown intrinsic` **strictly** when (a) the receiver is a known closed builtin namespace (`Math`, `Bits`, `ConstantTime`, `UnsafeRawBuffer`, `Simd2`, `Simd4`, `Simd16`) OR a known primitive type (`u8..u64`, `i8..i64`, `usize`, `isize`, `f32`, `f64`), AND (b) `SemaTable` has no user `extend` method matching `(primTy, name)` (protecting `std/core/numeric.al`!), AND (c) `IntrinsicRegistry.lookup` returns `0`.

### `IDX-C8` [HIGH]: C11 Seed (`seed/al_seed.c`) Gaps & Wheeler DDC Exclusion of `asm(...)` Inside `compiler/`
- **Direct Code Verification:**
  1. `compiler/emit/c11*.al` currently has **zero** `Bits__*`, `Math__*`, or `Simd*` emitters! Any primitive intrinsic used inside `compiler/` requires `c11_rt.al` + `c11_expr.al` lowering BEFORE use, with **zero-guarded** `__builtin_clz(x)`/`ctz(x)` (since `__builtin_clz(0)` is C UB!) and `#if defined(__GNUC__) || defined(__clang__)` + pure ISO C11 SWAR fallbacks (linking `-lm` is already present in `bootstrap.sh`/`verify_ddc.sh`).
  2. **Answer to Open Question #4:** Unconditionally **forbid user `asm(...)` inside `compiler/`** (`W0207` hard error). Allowing target-specific user `asm` inside `compiler/` — even alongside a `target(scalar)` peer — undermines Wheeler DDC's guarantee that Stage-0 (C11) and Stage-2 (LLVM) execute identical compiler logic!

### `IDX-C9` [HIGH]: `IntrinsicDesc` Arity Overflow, Collision Safety & Richer `FormalSAT` Proof Rules
- **Refutation (`Pass 3.1`):**
  1. `paramTys: u32` (4 params) cannot encode `Simd16.make` (**16 params**) or `UnsafeRawBuffer.call7` (**8 params**); add a flat `paramSigPool: Span<u8>` indexed by `(paramOff: u16, paramCount: u8)`.
  2. `qualHash: u64` alone risks silent collisions; pair with an exact name-span table (`ownerKind: u8`, `nameOff: u16`, `nameLen: u8`) verified on lookup (zero hash collisions possible!).
  3. `proofMaxBound: u16` cannot encode `f.abs >= 0.0`, `x != 0 => x.trailingZeros < W`, or `bitsToF32(f32ToBits(x)) == x`. Replace with a tagged `proofRule: u8` (`PROOF_NONE`, `PROOF_RANGE_0_W`, `PROOF_RANGE_0_W_NZ_LT`, `PROOF_F_NONNEG`, `PROOF_BITCAST_BIJECTION`, `PROOF_WIDTH_MASK`).

### `IDX-C10` [HIGH]: x86_64 SysV Red-Zone, `clobber_abi`, Callee-Saved Vector Regs & WASM32 Rejection
- **Required Additions to Pass 3.3A:**
  1. **x86_64 SysV 128-byte Red Zone:** Document `.nostack` as forbidding BOTH `sp`/`rsp` modification AND red-zone writes (`-128(%rsp)`); when `.nostack` is omitted, set `isAlignStack = 1` and disable red-zone reliance on that function (or pass LLVM `"noredzone"` attr).
  2. **Calls Inside `asm`:** Forbid `bl`/`call` inside `asm(...)` unless `clobberAbi: .c` is declared (automatically expanding to all caller-saved GPRs + vector regs + `x30`/`lr` on ARM64).
  3. **Callee-Saved & Reserved Regs:** Reject fixed bindings/clobbers on ARM64 `x18`, `x29`, `sp` (and `x30` without `clobberAbi`) and x86_64 `rbp`, `rsp` (`E0416`); automatically mark fixed `v8..v15` (ARM64) / `xmm6..xmm15` (Win64) outputs in LLVM constraints.
  4. **WASM32:** Emit explicit `E0414` on any `asm(...)` or `[[assembly]]` targeting `wasm32`.

### `IDX-C11` [MEDIUM]: Concrete Dual-Symbol Harness for `al test --verify-targets`
- On a single host (e.g. ARM64), `al test --verify-targets` cannot execute `target(x86_64)` natively. Specify the exact mechanism: when `--verify-targets` is active, `LlvmBinEmit` compiles **both** `foo__scalar` (`target(scalar)`) AND `foo__active` (`target(arm64)`/`target(neon)`/`target(simd)`) into the test module, and the test runner executes both on boundary + PRNG inputs asserting bit-identical outputs! Cross-target `wasm32` executes via `node` V8; `x86_64` executes on x86_64 CI (or Rosetta 2).

### `IDX-C12` [MEDIUM]: TPDE `--fast` Backend Lowering Scope (`std/compiler/tpde_arm64.al`)
- `std/compiler/tpde_arm64.al` currently emits `CLZ`/`RBIT`/`MULH`/`NEON`/`DIT`/`SB`, but has **no** scalar FP (`FSQRT`/`FRINT*`/`FABS`/`FMADD`/`FMOV`) or `CNT+ADDV` (`popcount`) encoders. Specify in P1-1: TPDE either adds those 10 32-bit ARM64 encoders to `tpde_arm64.al` OR cleanly delegates non-encoded intrinsics to runtime helper calls in `--fast` mode so P1-1 is never blocked.

### `IDX-C13` [MEDIUM]: External `.s` Assembly Security (`-x assembler-with-cpp` & `.incbin` Escape)
- Passing `-x assembler-with-cpp` to `clang -c` lets an untrusted package's `.s` file `#include "/etc/passwd"` or `.incbin` sensitive host files!
- **Required Fix in Rev 2:** Default `[[assembly]]` to **`-x assembler`** (no C preprocessor unless explicitly `preprocess = true` on trusted/sandboxed builds), **mandatory BSOTA-8 `compile-strict` OS sandboxing** around the assembler invocation (blocking reads outside declared package root + `$TMPDIR` + SDK), and hash `.s` bytes (plus any declared `.inc` files) into `al_seal.al` / `.almeta`.

### `IDX-C14` [MEDIUM]: Sub-32-Bit (`u8`/`u16`) `leadingZeros` / `trailingZeros` Width Semantics
- Zero-extending a `u8` to `i32` before calling `@llvm.ctlz.i32(x, false)` produces `24..32` instead of `0..8`! Specify exact sub-32-bit lowerings in Pass 3.2A:
  - `u8.leadingZeros` -> `@llvm.ctlz.i8(x, false)` (or `ctlz.i32(zext x) - 24`) -> `0..8`
  - `u16.leadingZeros` -> `@llvm.ctlz.i16(x, false)` -> `0..16`
  - `u8.trailingZeros` -> `@llvm.cttz.i8(x, false)` -> `0..8` (returns `8` on `0`, NOT `32`!)
  - `u16.trailingZeros` -> `@llvm.cttz.i16(x, false)` -> `0..16` (returns `16` on `0`, NOT `32`!)
  - `u8.popcount` / `u16.popcount` -> `@llvm.ctpop.i8` / `i16` (LLVM natively supports `i8`/`i16` `ctlz`/`cttz`/`ctpop`/`bitreverse`!).

---

## Direct Answers to Rev 1's 4 Open Questions

1. **Integer SIMD `+` vs `+%`:** Strictly require **`+%`, `-%`, `*%`** (and `+%=`, `-%=`, `*%=` — never `&+=`!) on integer `Simd*`, with `E0418` fix-it if `+`/`-`/`*` is written; keep `+`, `-`, `*`, `/` for float `Simd*`. (`IDX-C3`)
2. **`LLVMConstInlineAsm` vs `LLVMGetInlineAsm` on x86_64:** **MUST load `_LLVMGetInlineAsm`** (`al_capi_rt_core.al`) — `LLVMConstInlineAsm` has no dialect arg and breaks Intel syntax! (`IDX-C1`)
3. **Post-RA `al cert-ct` on x86_64 User Assembly:** **Fail closed (`E0417`)** unless `@trusted_asm(unverified_ct: "...")` is explicitly declared and recorded in `al verify --audit-unsafe`. (`IDX-C2`)
4. **Inline `asm` inside `compiler/`:** **Unconditionally forbid** user `asm(...)` inside `compiler/` (`W0207` hard error) to preserve Wheeler DDC 100%. (`IDX-C8`)

---

## Round-2 Sign-Off (`thread-18`)

- **Verdict:** **SIGNED OFF — `14/14` (`IDX-C1..IDX-C14`) CLOSED, `0` BLIND SPOTS REMAINING!**
- **Verification of Rev 2 (`/Users/gc/Developer/al/docs/research/bsota_intrinsics_dx.md`):**
  - Audited every section and cross-checked for stale Rev 1 artifacts (`&+=`, `LLVMConstInlineAsm` for user asm, `f32(bitPattern:)`, `proofMaxBound: u16`, `-x assembler-with-cpp`) — **zero** leftovers remain.
  - All 4 CRITICAL findings (`IDX-C1` `_LLVMGetInlineAsm` + `asmPool` multi-output `LLVMStructTypeInContext`/`LLVMBuildExtractValue`, `IDX-C2` all 5 `PostRaCtCert` bypasses + `E0417` x86_64 fail-closed, `IDX-C3` integer SIMD `+%`/`-%`/`*%` + `E0418` + `f32.fromBits(u)`, `IDX-C4` `OP_VEC_*` opcodes + non-colliding `Simd2<f64>=50` / `Simd8<u16>=51` clear of `tyId == 44` & `45..48`), all 6 HIGH findings (`IDX-C5..IDX-C10`), and all 4 MEDIUM findings (`IDX-C11..IDX-C14`) are cleanly resolved and aligned 1:1 with BSOTA-8 (OS sandboxing) and BSOTA-12 (unified numeric properties).
  - Ready for implementation waves (`P0-1`, `P0-2`, `P1-1`, `P1-2`, `P2-1`, `P2-2`).
