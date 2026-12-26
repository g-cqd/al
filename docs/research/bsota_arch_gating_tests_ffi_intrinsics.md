# BSOTA-17: 4-Pass Study — Automatic Architecture Discovery & Gating for `test`, `extern`, `native`, and `intrinsic` Functions

**Task:** `t741`
**Date:** 2026-04-20
**Status:** Design & Wave 34+ Implementation Plan (Research Deliverable — Zero Compiler Edits)
**Scope:** Unified target-availability lattice (`TargetMask`), automatic transitive target inference, explicit `target(...)` gating, honest `PASS / SKIP (target) / FAIL` test reporting, and 32-bit vs 64-bit FFI ABI safety across `arm64`, `x86_64`, `x86_64-avx512`, `x86` (`i686`), `riscv64`, `riscv64-rvv`, `wasm32`, and `metal-air` × OS (`macOS`, `iOS`, `Linux`, `WASI`, `freestanding`).

---

## Pass 1 — External Primary Literature & SOTA Compiler Designs

We surveyed six primary compiler specifications and language RFCs governing target-gated tests, FFI declarations, intrinsics, and multi-versioned functions:

1. **Rust RFC 2045 (`#[target_feature]`), RFC 2396 (`target_feature` 1.1), and Conditional Compilation (`#[cfg]`)** [1, 2, 3]
   - **RFC 2045** [1] established that calling a `#[target_feature(enable = "...")]` function is `unsafe` unless the caller statically enables a superset of those features, separating *compile-time ISA availability* (`cfg!(target_arch = ...)`, `cfg!(target_feature = ...)`) from *runtime dispatch* (`is_x86_feature_detected!`). Crucially, RFC 2045 documented the **inlining soundness trap**: LLVM must never inline a callee compiled with `+avx2` into a caller without `+avx2`, or illegal instructions hoist across branches (`SIGILL`).
   - **RFC 2396** [2] refined this with **safe transitive target-feature propagation**: a safe `#[target_feature(enable = "avx2")]` function may safely call another `#[target_feature(enable = "avx2")]` callee without `unsafe`, and may be called without `unsafe` when the crate's target already enables `avx2`. This directly informs `al`'s monotonic feature-subset rule (`required(callee) ⊆ active(caller)`).
   - **Rust `#[cfg(...)]` Reference** [3] strips non-matching items completely at AST expansion time (`all(...)`, `any(...)`, `not(...)` over `target_arch`, `target_os`, `target_env`, `target_pointer_width`, `target_feature`). **Known failure mode:** Stripped code is *never parsed/typechecked* on other hosts, causing chronic cross-platform bitrot (a Darwin-only `#[cfg(target_os = "macos")]` change breaks Linux CI, or a `#[cfg]`-stripped test silently vanishes from test counts).

2. **Zig `comptime` `std.Target` / `builtin.target` & `error.SkipZigTest`** [4, 5]
   - **`std.Target.zig`** [4] models every target as a structured product `(Cpu.Arch, Cpu.Model + Feature.Set, Os.Tag + VersionRange, Abi)` with first-class `ptrBitWidth()` (32 vs 64) and `cpu.has(.x86, .avx512f)` predicates.
   - Because Zig evaluates `if (builtin.os.tag != .macos) return error.SkipZigTest;` at `comptime` inside a `test` block, dead branches are pruned *after* parsing (preventing syntax rot) and **explicitly report `SKIP` rather than silently counting as `PASS`** [5].
   - **Limitation:** Zig requires developers to manually write `if (builtin.cpu.arch != ...)` in every single test or helper; there is no automatic transitive discovery that a `test` calls a Darwin-only `extern "C"` or an ARM64-only intrinsic.

3. **Swift `#if arch(...)` / `os(...)` & `@available` Semantic Checking** [6]
   - Swift's *Statements* grammar [6] parses compilation conditions (`#if os(macOS) && arch(arm64)`) directly in the AST, enforcing balanced syntax in inactive branches while skipping type-checking of inactive bodies.
   - By contrast, Swift's `@available(macOS 14, *)` performs **full semantic availability propagation** across the call graph: calling a narrower-availability API from a broader function is a *compile-time diagnostic* unless guarded by `if #available(...)` or narrowed via `@available` on the caller. This semantic propagation model (rather than preprocessor erasure) is the exact right inspiration for `al`'s `extern`, `native`, `intrinsic`, and `test` gating!

4. **Arm C Language Extensions (ACLE) Function Multi-Versioning (FMV) & GCC/Clang `target_clones` / `target_version`** [7, 8, 9]
   - **Arm ACLE** [7] specifies `__attribute__((target_version("aes+pmull")))` + `"default"` fallback with a deterministic priority ordering and runtime IFUNC resolver (gated via `__aarch64_cpu_features`), while forbidding taking the address of an unversioned incompatible variant without a dispatcher.
   - **GCC/Clang `target` & `target_clones`** [8, 9] enforce strict ABI compatibility across multi-versioned clones and integrate with **System V AMD64 psABI microarchitecture levels** (`x86-64-v1`..`v4`) [10] so compilers can reason over a small discrete feature lattice instead of hundreds of ad-hoc CPU strings.

5. **LLVM `Intrinsics.td` Target Predicates** [11]
   - LLVM's `Intrinsics.td` [11] separates target-independent `Intrinsic<...>` definitions (`llvm.ctpop`, `llvm.bswap`, `llvm.fshl`, `llvm.fma`) from target-prefixed `TargetPrefix = "aarch64" | "x86" | "riscv" | "wasm"` intrinsics (`IntrinsicsAArch64.td`, `IntrinsicsX86.td`, `IntrinsicsRISCV.td`, `IntrinsicsWebAssembly.td`).
   - Attempting to lower a target-specific intrinsic on another backend causes an unrecoverable LLVM SelectionDAG crash (`LLVM ERROR: Cannot select: intrinsic %llvm.wasm.swizzle` — a bug we observed live in Wave 26 when `riscv64` accidentally received `modTgt = 2`!). Therefore, **every intrinsic MUST carry a Single Source of Truth (SSoT) availability mask in the frontend** so invalid cross-arch calls are rejected *before* codegen (or auto-gated when inside a `test`).

---

## Pass 2 — Empirical Audit of Current `al` Codebase (`HEAD = f337f1ec`)

Auditing the live repository reveals **4 structural gaps** across **825 `test` blocks**, **221 `native fun` declarations**, **25 `extern "C"` blocks**, and **23 `target(...)` functions**:

### 2.1 `test "..."` Blocks — Zero Target Metadata & Silent-Pass Hazard
- **AST (`compiler/ast/parse_mod.al:136-188`):** `parseTestBlock` parses only optional `throws` + `test "name" { ... }`. Its AST node (`AstKind.testBlock`) stores `aux = isThrows ? 1 : 0` — **zero target/OS/arch predicate bits**.
- **Harness (`compiler/driver/al_capi_rt.al:456-494` & `al_capi_rt_buf.al:405-445`):** `emitTestMain` unconditionally compiles and executes *every* `__al_test_0 .. __al_test_(N-1)` in the module and prints only `[PASS]`, `[FAIL]`, and `al test: <pass>/<total>`. There is **no `SKIP` status**, **no exit-code distinction for 0-executed tests**, and **no automatic skipping** when a test touches an unavailable target API.
- **Current workaround in `std/`:** Tests manually embed `if Target.os != .macOS { return }` (e.g., `std/crypto/cipher.al`, `std/platform/`), which **masquerades as `[PASS]` on Linux/WASM** even though zero assertions executed!

### 2.2 `extern "C" { ... }` & `native fun` — Zero OS/Arch/ABI Gating
- **221 `native fun` + 25 `extern "C"` declarations** across `std/` and `compiler/` have **zero OS or architecture availability annotations** in `compiler/ast/parse_mod.al`, `compiler/sema/symbols.al`, or `compiler/abi/wire.al`.
- Real platform-specific symbols exist unannotated in `std/`:
  - **Darwin-only (`macOS` / `iOS`):** `kqueue`, `kevent`, `mach_absolute_time`, `mach_timebase_info`, `proc_pidinfo`, `objc_msgSend`, `objc_getClass`, `CGDisplayCreateImage`, `pthread_set_qos_class_self_np`, `OSAtomicCompareAndSwap64Barrier` (`compiler/tpde/seam.al`), `pthread_jit_write_protect_np` (`compiler/tpde/jit.al`).
  - **Linux-only:** `epoll_create1`, `epoll_ctl`, `epoll_wait`, `inotify_init1`, `getrandom`, `clock_gettime` vs Darwin fallbacks.
  - **POSIX-only (unavailable on `wasm32` / `freestanding`):** `open`, `read`, `write`, `close`, `mmap`, `fork`, `posix_spawn`, `dlopen`, `dlsym`.
  - **32-bit vs 64-bit ABI hazards:** Several C bindings declare pointer-sized C `long` / `size_t` / `off_t` / `struct stat` layouts assuming `64`-bit `usize` (`Target.pointerBits == 64`), which silently corrupt stack/register arguments on `--target x86` (`i686`) or `--target wasm32`!
- Today, referencing a Darwin-only `native fun` on Linux only fails late at the **system linker (`ld: undefined symbol _kqueue`)** rather than at semantic check time with a clear `al` diagnostic.

### 2.3 `std/intrinsics/*` & `compiler/sema/intrinsic_registry.al` — Partial Feature Mask, Missing Full ISA Lattice
- `IntrinsicRegistry` (`compiler/sema/intrinsic_registry.al`, 125 entries, 1:1 bijection gated by `scripts/test_intrinsics_bijection.sh`) already has a 64-bit `requiredFeatureMask` column (`word 2`), **but currently only defines 4 narrow feature bits**:
  - `featArm64Aes = 1` (`aese`, `aesd`, `aesmc`, `aesimc`)
  - `featArm64Sha2 = 2` (`sha256h`, `sha256h2`, `sha256su0`, `sha256su1`)
  - `featArm64Sha3 = 4` (`eor3`, `xar`, `rax1`, `bcax`)
  - `featClmul = 8` (`pmull`, `pmull2`, `clmul64`)
- **Critical gaps in `IntrinsicRegistry`:**
  1. `Simd16.aese` has `reqFeat = featArm64Aes`, yet `DriverCapiSimd2` actually supports `x86_64` (`vaesenc`) AND portable fallback (`modTgt = 3`)! Meanwhile `targetCode` in `SelfHostCheckWalk.activeTargetFeatures` (`compiler/verify/checker_walk.al:355-395`) only checks `targetCode & 3`, ignoring `subTgt` (`x86_64-avx512`, `x86`, `riscv64`, `riscv64-rvv`)!
  2. `ObjC.*` (`std/platform/objc/`), `TpdeJit` (`MAP_JIT` ARM64 macOS), and `ConstantTime.beginTimingSafe` (`PSTATE.DIT` ARM64) have **no OS/Arch availability bits** in `IntrinsicRegistry` or `SemaTable`.
  3. There is **no `ArchMask` / `OsMask`** distinguishing *portable everywhere* (`0xFFFF`) from *hardware-accelerated with portable fallback* vs *hard-requiring a specific ISA/OS* (e.g., `arm64`, `darwin`, `posix`, `ptr64`).

### 2.4 `target(...)` Multi-Version Dispatch — Narrow 3-Bit Enum, Not Composable
- `compiler/ast/parse_mod_members.al:253-273` and `compiler/emit/llvm_bin_pack.al:242-254` currently parse `target(...)` into a **3-bit scalar enum** (`0=none, 1=scalar, 2=neon, 3=avx2, 4=avx512, 5=other`) packed at `Wire.funTargetShift = 12` (bits 12..14) on `AstKind.funDeclaration` only:
  - Does **not** support `rvv`, `riscv64`, `wasm32`, `x86`, `arm64`, `x86_64`, `macos`, `linux`, `ios`, `posix`, `ptr64`, or comma-separated conjunctions/disjunctions like `target(macos, arm64)` or `target(neon | avx2)`!
  - Only works on `fun` declarations — rejected on `test`, `extern "C"`, and `native fun`!
  - `LlvmBinPack.matchTargetArch` only checks `targetCode == 0` (arm64), `1` (x86_64), `2` (wasm32), ignoring `subTgt` (`x86_64-avx512`, `riscv64-rvv`, `x86`)!

---

## Pass 3 — Adversarial Red-Team Challenge

We red-teamed five failure modes that break naive target-gating designs in production compilers:

1. **Red-Team #1: Silent Test Skipping Masquerading as `PASS` (The "Green CI Lie")**
   - *Attack:* If auto-gated tests are silently dropped during compilation or return early with `0`, a broken target flag (e.g., `--target riscv64` misconfigured so 100% of tests skip) prints `al test: 0/0` or `PASS` and turns CI green while testing nothing!
   - *Defense:*
     1. Every `test` emits a structured status: `[PASS]`, `[SKIP (target: <reason>)]`, or `[FAIL]`, with summary `al test: <pass> passed, <skip> skipped, <fail> failed (<total> total)`.
     2. **Fail-closed on 100% skip when explicitly filtered (`--filter`) or `--strict-targets`:** if a user runs `al test --filter foo` and `foo` is skipped due to target mismatch, exit non-zero unless `--allow-skipped` is passed!
     3. **Zero dead-code syntax rot:** Skipped tests are **still parsed AND typechecked** (unless referencing a gated `extern`/`native` whose signature IS still in `SemaTable`!) — only body codegen/execution is replaced by a `[SKIP]` stub!

2. **Red-Team #2: Transitive Target Narrowing (Hidden Platform Dependencies)**
   - *Attack:* `test "kqueue wakeup"` has no `target(...)` annotation itself, calls helper `EventLoop.poll()`, which calls `native fun kevent(...)` (Darwin-only). If only direct calls are checked, `test "kqueue wakeup"` fails to link on Linux!
   - *Defense:* Run a **bounded fixed-point call-graph meet pass** (`reqMask(f) = explicitMask(f) ∩ ⋂_{g ∈ calls(f)} reqMask(g)`) in `compiler/sema/` (bounded `<= 8` iterations over the existing symbol/call graph, zero heap allocations, `O(E)` time!):
     - **Dead-branch pruning (`Target.os` / `Target.arch` guards):** Calls inside a statically-known guard (`if Target.os == .macOS { kevent(...) }` or `switch Target.arch { case .arm64 { ... } }`) **do NOT narrow the enclosing function's `TargetMask`**! This reuses `TargetFactsEval` (`compiler/verify/target_facts.al`) directly!
     - **Non-test `fun` vs `test` asymmetry (CRITICAL!):**
       - On a **`pub fun` / regular `fun`**: calling a narrower-target callee *outside* an active guard is a **compile-time error (`E0419`: target availability mismatch)** — forcing explicit `if Target.os == ...` handling or explicit `target(...)` on the caller (matching Swift `@available` & Rust RFC 2396!).
       - On a **`test` block**: transitive narrowing **automatically computes `effectiveTarget(test)`** and marks the test `[SKIP (inferred: darwin)]` on non-matching targets — zero boilerplate `if Target.os != .macOS { return }` needed in 800+ tests!

3. **Red-Team #3: 32-bit `usize` / Pointer-Width ABI Mismatch (`x86` i686 & `wasm32`)**
   - *Attack:* An `extern "C"` or `native fun` written for 64-bit LP64 declares a C `long` / `size_t` parameter as `u64` instead of `usize`, or packs a pointer into `u64` via `as u64` (`UnsafeRawBuffer.pointerToU64`). On `x86` (`i686`, ILP32) or `wasm32`, `sizeof(void*) == 4` and C `size_t` is 32-bit — silently corrupting the stack frame!
   - *Defense:* Include explicit **`ptr64` / `ptr32`** bits in the unified `TargetMask`!
     - Any `extern "C"` / `native fun` using `usize`/`isize`/`*T` is valid on both `ptr32 | ptr64` (LLVM lowers `usize` via the target DataLayout pointer width).
     - Any FFI binding or JIT/runtime helper that assumes 64-bit pointers (e.g., `TpdeJit`, `TpdeSeam`, `UnsafeRawBuffer.u64ToPointer` pointer-bit-packing) declares `target(ptr64)` (or inherits it automatically from 64-bit-only intrinsics), rejecting silent ABI corruption on `--target x86` / `wasm32` at check time (`E0420`)!

4. **Red-Team #4: Over-Complex Macro-Soup Surface (`#ifdef` Hell) or Wrapper Bloat**
   - *Attack:* Adding a preprocessor `#if ... #endif` DSL or inventing wrapper structs (`TargetRequirement`, `PlatformGate<T>`) explodes complexity for humans and AIs, violating the standing consolidation rule (*zero new wrapper types*).
   - *Defense:* **Zero new wrapper types, zero preprocessor!** Reuse the *single existing* `target(...)` modifier keyword already in `al`'s grammar, backed by a plain packed **`u32` bitmask** (`TargetMask`) stored in existing `SemaTable` / AST slots:
     - `target(arm64)`, `target(macos, arm64)`, `target(posix)`, `target(avx512)`, `target(rvv)`, `target(ptr64)` on `fun`, `test`, `extern "C"`, and `native fun`.
     - Comma inside `target(a, b)` = logical AND across dimensions (`os` × `arch` × `abi/feature`), `|` = logical OR within a dimension (`target(macos | linux)`).

5. **Red-Team #5: Feature-Gated `target(...)` Inlining Soundness (`SIGILL` Hoisting)**
   - *Attack:* As proven in Rust RFC 2045 [1], if `target(avx512) fun fast()` is called inside `if Target.hasAvx512 { fast() }` and LLVM inlines `fast()` into a non-AVX-512 caller, LLVM can hoist a `zmm` register zeroing (`vpxord %zmm0`) above the branch -> `SIGILL`!
   - *Defense:* Whenever a function has a stricter ISA feature bit than the active compilation unit's baseline (`reqFeat ⊄ baselineFeat`), emit LLVM `noinline` + `"target-features"` attribute on that function (never `alwaysinline`), guaranteeing zero cross-feature instruction hoisting!

---

## Pass 4 — Unified Architecture (`TargetMask`) & Subatomic Wave 34+ Implementation Plan

### 4.1 Unified 32-Bit `TargetMask` Lattice (Zero Wrapper Types — Plain `u32`!)

A single packed `u32` (stored in `Wire` constants, `IntrinsicRegistry`, `SemaTable`, and `AstKind.testBlock` aux — zero new structs, zero heap allocations!) encodes all four orthogonal target axes:

```text
Bits  0..7  (8 bits) : ArchMask    — bit0=arm64, bit1=x86_64, bit2=x86(i686), bit3=riscv64,
                                     bit4=wasm32, bit5=metal_air, bit6..7=reserved
Bits  8..15 (8 bits) : OsMask      — bit8=macos, bit9=ios, bit10=linux, bit11=wasi,
                                     bit12=freestanding, bit13=windows, bit14..15=reserved
Bits 16..17 (2 bits) : PtrWidth    — bit16=ptr32, bit17=ptr64
Bits 18..29 (12 bits): ReqFeatMask — bit18=neon, bit19=aes, bit20=sha2, bit21=sha3,
                                     bit22=clmul, bit23=avx2, bit24=avx512, bit25=rvv,
                                     bit26=zbb_zkt, bit27=simd128, bit28=dit, bit29=map_jit
Bits 30..31 (2 bits) : Flags       — bit30=hasPortableFallback, bit31=explicitTarget
```

**Canonical Defaults & Meet Algebra (Pure Bitwise O(1)):**
- **Unconstrained / Portable Everywhere:** `arch = 0xFF`, `os = 0xFF`, `ptr = 0x3` (`ptr32|ptr64`), `reqFeat = 0` → **`0x0003_FFFF`**.
- **Convenience Aliases (parsed directly in `target(...)`):**
  - `darwin` = `macos | ios` (`0x0300`), `posix` = `macos | ios | linux` (`0x0700`), `apple` = `darwin`.
  - `neon` implies `arch=arm64, feat=neon`; `avx2` implies `arch=x86_64, feat=avx2`; `avx512` implies `arch=x86_64, feat=avx2|avx512`; `rvv` implies `arch=riscv64, feat=rvv`.
- **Target Satisfaction Predicate (`TargetMask.satisfies(active: u32, required: u32) -> bool`):**
  1. `(active & required & 0x0000_00FF) != 0` (active arch ∈ allowed arches)
  2. `(active & required & 0x0000_FF00) != 0` (active OS ∈ allowed OSes)
  3. `(active & required & 0x0003_0000) != 0` (active pointer width ∈ allowed widths)
  4. `((required & 0x3FFC_0000) & ~(active & 0x3FFC_0000)) == 0` (every required ISA feature is present on active target — skipped if `hasPortableFallback` bit 30 is set!)
- **Transitive Call-Graph Meet (`TargetMask.meet(a: u32, b: u32) -> u32`):**
  - Allowed sets **intersect (`&`)**: `(a & b) & 0x0003_FFFF`
  - Required features **union (`|`)**: `(a | b) & 0x3FFC_0000`
  - If an allowed axis becomes `0` (`(m & 0xFF) == 0 || (m & 0xFF00) == 0 || (m & 0x30000) == 0`), the function has an **unsatisfiable target requirement** (`E0419`: e.g., calling both a `macos`-only and a `linux`-only API unconditionally!).

### 4.2 Unified Surface Syntax (Zero Preprocessor, Zero New Keywords!)

```al
// 1. Platform-gated extern "C" block & native fun (auto-propagates to callers & tests!)
@trustedBoundary("darwin")
target(darwin) extern "C" {
    fun kqueue() -> i32
    fun mach_absolute_time() -> u64
}

target(linux) native fun epoll_create1(_ flags: i32) -> i32
target(ptr64) native fun pthread_jit_write_protect_np(_ enabled: i32)

// 2. Multi-versioned dispatch extended to ALL architectures (arm64/avx2/avx512/rvv/wasm32/scalar)
target(neon)    private static fun dot4(_ a: Span<f32>, _ b: Span<f32>) -> f32 { ... }
target(avx512)  private static fun dot4(_ a: Span<f32>, _ b: Span<f32>) -> f32 { ... }
target(rvv)     private static fun dot4(_ a: Span<f32>, _ b: Span<f32>) -> f32 { ... }
target(scalar)  private static fun dot4(_ a: Span<f32>, _ b: Span<f32>) -> f32 { ... }

// 3. Explicit OR automatic test gating!
target(arm64, macos) test "ARM64 MAP_JIT W^X sealing" { ... }

// Automatic! No annotation needed — compiler discovers transitive dependency on `kqueue` (darwin),
// runs on macOS/iOS, and prints `[SKIP (target: darwin)] test #3` on Linux/WASM!
test "kqueue timer fires cleanly" {
    let kq: i32 = unsafe { kqueue() }
    expect(kq >= 0)
}
```

### 4.3 Subatomic Wave 34+ Implementation Plan (All Files `<= 500`L, C11-Seed-Safe, Disjoint Slices)

| Wave / Slice | Exclusive Files | Deliverable & Verification Gate |
|---|---|---|
| **W34-A: `TargetMask` SSoT Lattice** | `compiler/verify/target_facts.al` (+ `compiler/abi/wire.al` bit constants) | Add pure `TargetMask` helpers (`activeMask(targetCode:)`, `parseTag(src, tok)`, `satisfies(active:, required:)`, `meet(a:, b:)`, `formatReason(mask:)`). `100%` `no_alloc, no_recursion`, unit-tested for all 9 targets + unsatisfiable meet! |
| **W34-B: `IntrinsicRegistry` Arch/OS Mask** | `compiler/sema/intrinsic_registry.al`, `compiler/verify/checker_walk.al` | Upgrade word 2 of `IntrinsicRegistry` entries to full `TargetMask` (distinguishing `hasPortableFallback` vs hard-required ISA/OS like `arm64+dit`, `darwin+objc`, `ptr64`). Wire `activeMask` (including `subTgt` `avx512`/`rvv`/`x86`) into `E0413` checking! |
| **W34-C: `target(...)` on `extern`, `native`, `test`, & Multi-Arch `fun`** | `compiler/ast/parse_mod.al`, `compiler/ast/parse_mod_members.al`, `compiler/ast/parse_mod_fn.al`, `compiler/emit/llvm_bin_pack.al` | Allow `target(...)` on `test`, `extern "C"`, `native fun`, and extended `fun` variants (`rvv`, `avx512`, `wasm32`, `x86`, `macos`, `linux`, `darwin`, `posix`, `ptr64`). Pack `TargetMask` into `extra` metadata without growing AST node size! |
| **W34-D: Transitive Target Inference & `E0419`/`E0420` Checker** | `compiler/sema/symbols_target.al` (NEW, `<= 300`L), `compiler/checker/check_calls.al` | Fixed-point transitive `TargetMask` inference over module call graph respecting `TargetFactsEval` dead-branch guards (`if Target.os == .macOS`). Emit `E0419` (unprotected cross-target call in regular `fun`) & `E0420` (32-bit/64-bit FFI pointer-width mismatch). |
| **W34-E: Honest `PASS / SKIP (target) / FAIL` Test Runner & `std/` Annotations** | `compiler/driver/al_capi_rt.al`, `compiler/driver/al_capi_rt_buf.al`, `compiler/driver/al_cli.al`, `std/platform/**`, `compiler/tpde/{jit,seam}.al` | Emit `[SKIP (target: <reason>)]` stubs for incompatible tests (still parsed & typechecked!), print `al test: P passed, S skipped, F failed`, fail-closed on `--strict-targets` / 100%-skipped `--filter`, and annotate Darwin/Linux/POSIX `extern "C"`/`native fun` in `std/` & `compiler/tpde/`. Add `fixtures/verify/reject/269_target_mismatch_call.al` + `compiler/tests/t_target_gating.al`! |

---

## Primary References

1. A. Crichton, P. Walton, *"Rust RFC 2045: `#[target_feature]`"*, Rust RFCs: <https://rust-lang.github.io/rfcs/2045-target-feature.html>
2. R. Jung, *"Rust RFC 2396: `target_feature` 1.1 (Safe Transitive Target Feature Calls)"*, Rust RFCs: <https://rust-lang.github.io/rfcs/2396-target-feature-1.1.html>
3. The Rust Reference, *"Conditional Compilation (`#[cfg]`)"*: <https://doc.rust-lang.org/reference/conditional-compilation.html>
4. Zig Standard Library, *"`std.Target` — Structured Architecture, CPU Features, OS, and Pointer Width Model"*: <https://raw.githubusercontent.com/ziglang/zig/master/lib/std/Target.zig>
5. Zig Standard Library, *"`std.testing` — Comptime-Pruned Test Runner & Explicit Skip Semantics"*: <https://raw.githubusercontent.com/ziglang/zig/master/lib/std/testing.zig>
6. Swift Language Reference, *"Statements — Compiler Control Statements (`#if arch/os`) and Availability Conditions (`#available`)"*: <https://raw.githubusercontent.com/swiftlang/swift-book/main/TSPL.docc/ReferenceManual/Statements.md>
7. Arm Limited, *"Arm C Language Extensions (ACLE) — Function Multi-Versioning (`target_version` / `target_clones`)"*: <https://raw.githubusercontent.com/ARM-software/acle/main/main/acle.md>
8. Clang Project, *"Attributes in Clang (`target`, `target_clones`, `target_version`, `availability`)"*: <https://clang.llvm.org/docs/AttributeReference.html>
9. GCC Manual, *"Common Function Attributes (`ifunc`, `target`, `target_clones`)"*: <https://gcc.gnu.org/onlinedocs/gcc/Common-Attributes.html>
10. H.J. Lu et al., *"System V AMD64 psABI — Micro-Architecture Levels (`x86-64-v1`..`v4`)"*: <https://gitlab.com/x86-psABIs/x86-64-ABI/-/raw/master/x86-64-ABI/low-level-sys-info.tex>
11. LLVM Project, *"`llvm/include/llvm/IR/Intrinsics.td` — Target-Independent vs Target-Prefixed Intrinsic Definitions"*: <https://raw.githubusercontent.com/llvm/llvm-project/main/llvm/include/llvm/IR/Intrinsics.td>
