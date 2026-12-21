# Pass 3 Vertical Compiler Groundwork: LLVM Emission, ABI/Layout, Direct SSA, Algorithmic Compiler Efficiency & Soundness Contracts

- **Date:** 2026-12-21
- **Mission:** Establish newfound **vertical compiler, LLVM emission, algorithmic, memory-representation, and pass-pipeline groundwork** that automatically lifts **every domain** implemented in `al` (crypto, HTTP/3, JSON/Protobuf, GPU/graphics/UI, formal verification, WASM, self-hosted compiler) and generalizes to any LLVM-backed language.
- **Research Topology:** 3-Lane Pass 3 Program — `thread-14` (Pillar V1: ABI/Niche/`throws`, Real Raw IR Audit, LLVM 23 Pass-Pipeline/ThinLTO), `thread-15` (Pillar V2: Live LLVM 23 Soundness PoCs for `!tbaa`/Niche/`mustprogress`/Bounds-Hoisting + Compiler Algorithmic Cliffs), `thread-13` (Pillar V3: Direct Braun SSA + `Flat16 SemIR` Unification + LLVM 23 `LoopVersioning` Discovery + Meta-Synthesis).
- **Host & Toolchain:** Apple M2 Pro (6P/4E, 128 B line, 64 KB L1D, 16 KB page), macOS 27.2 (`26B123`), Homebrew **LLVM/Clang `23.1.4`** (`aarch64`, `x86_64`, `riscv64`, `wasm32`), Stage-0 `al` (`9638607`). Zero repo source files modified; all `/tmp/*_lane` scratch dirs deleted.
- **Companion Docs:** [`04-frontier-beyond-sota-architecture.md`](04-frontier-beyond-sota-architecture.md) · [`05-generalizable-beyond-sota-synthesis.md`](05-generalizable-beyond-sota-synthesis.md) · [`06-beyond-sota-systems-pass2.md`](06-beyond-sota-systems-pass2.md).

---

## 0. Vertical Impact Matrix — Six Groundwork Pillars That Lift Every Domain at Once

| # | Vertical Compiler Groundwork Pillar | Exact Real Compiler Sites Audited | Measured 4-ISA / M2 Pro Impact | Mandatory Soundness Gate |
|---|---|---|---|---|
| **V1** | **Niche-Packed Enums (`1 B`) + 2-Register Overlapping `throws(E)` (`16 B` vs `32 B` `sret`)** | `LLVMEmitter+Enum.swift:12–21,48–68`; `LLVMEmitter+Throws.swift:54–62` | Callee insns **`-37.5%` ARM64 / `-28.6%` x86-64 / `-61.5%` RV64 / `-44.8%` WASM32**; **`6→0` x86 spills (`-100%`)**; **`-27.6%` dynamic insns**; **`1.58×` faster E-core** (`-36.9%`, CI `[-46.8%, -25.6%]`) | Disable for `@repr(C)`/FFI & padding bytes; route `Optional<secret T>` / `secret enum` niche checks through `CT-6` opaque mask; fall back to `{i8,[N x i64]}` when `val/err > 8 B` |
| **V2** | **Direct Braun SSA + Stage-0 Entry-Alloca Fix + Unified `Flat16 SemIR`** | `LLVMEmitter.swift:147–156` (`57` `alloca` sites, `78%–90%` non-entry in `ring.al`/`leb128.al`!); `bootstrap/semir/{inst.al,pipeline.al}` (`nInst<=128` cap); `bootstrap/emit/llvm_lower_expr.al` (`3,182 LOC`) | **`-46.4%` IR text** (`356→191 KB`), **`-34.9%` `.bc`**, **`1.10×–1.12×` faster LLVM 23 `opt -O3`**, removes `mem2reg` need for TPDE/Stage-1, deletes `4,420 LOC` duplicate AST→LLVM | Pin `CT-6` asm barriers as non-eliminable SSA defs; never float trapping ops above dominating guards during `phi` placement |
| **V3** | **Hierarchical Value-Semantic `!tbaa` + Canonical Rotated Loops (`phi` + `nuw` GEPs + Bounded `mustprogress`)** | `LLVMEmitter+Loops.swift:17–50`; `LLVMEmitter+Concurrency.swift:34–68`; raw `ring.al`/`leb128.al` (`0` `!tbaa`, `0/397` `gep nuw`, `34` missed `loop-vectorize` remarks!) | `ring_copy`: **`1.39×` faster P-core** (`-28.2%`, CI `[-28.5%, -27.7%]`), **`-18.2%` dynamic insns**, unlocks **x86-64 AVX2 auto-vectorization**; live LLVM 23 GVN load-forwarding (`%v+%v2 → shl %v, 1`) | Mandatory `al_any_bytes` root fallback on `UnsafeRawBuffer`/`native fun`/`bitcast`/secret wipes; element-type TBAA for `Span<T>`; `mustprogress`/`willreturn` ONLY on `forRange`/`limit`/`decreases` loops! |
| **V4** | **Smart Bounds Elimination: LLVM 23 `LoopVersioning` + `SemIR` Affine Fast/Slow Versioning** | `LLVMEmitter+Expr.swift`, `LLVMEmitter+ParamAnalysis.swift`, `bootstrap/semir/verify_pass.al` | Honest empirical proof: clean SSA + `noalias` + `cold noreturn @llvm.trap()` ALREADY lets LLVM 23 auto-version & vectorize `0..n` store loops (`0.93 µs`, `1.00×` vs manual hoist)! Focus `SemIR` on **affine/multi-dim indices** + non-LLVM backends | Unconditional preheader trap is **UNSOUND** with early `break`/`return`/`throw` or guarded `a[i]` → default to **versioned fast/slow loop** (zero false traps!) |
| **V5** | **Eliminate Compiler-Internal Complexity Cliffs (`CC-3`, `CC-4`) + Parallel ThinLTO** | `ConstantTimeIRAuditor.swift:21`; `Checker+GenericInstantiator.swift:94–107`; `InProcessLLVM+LTO.swift:208` | Single-emit CT audit cuts crypto compile time & RSS **`~2×`**; lazy `(Struct__Args, method)` specialization kills `O(S×M×B)` eager AST cloning; parallel ThinLTO + global internalization scales multi-core builds | Preserve `exportedSymbols`/`llvm.used`/`llvm.global_ctors`, `wasm32` `i32` width, `PSTATE.DIT`/`sb`/`CT-6` across ThinLTO; forbid atomic demotion when `spawn`/`actor`/`native fun` reachable |
| **V6** | **Single Source of Truth (`LayoutTable` + `TargetDataLayout` + `SemIR` AX-1 Flags)** | `Sources/AlEmitLLVM/` (`14.5k LOC`) vs `AlIR` (`1.3k`) vs `bootstrap/emit/` (`4.4k`) vs `bootstrap/semir/` (`Flat16` AX-1 flags unused in real codegen!) | Wires already-proven `flagNuw/Nsw/Exact/Nneg/Disjoint/Align16/FiniteFloat` into ALL Stage-0 & Stage-1 targets while deleting architectural drift | Incremental module-by-module graduation verified by Wheeler DDC bit-identity (never big-bang rewrite) |

---

## 1. Pillar V1 — ABI, Enum Niche Packing, `throws(E)` Register Returns & Raw IR Audit (`thread-14` + `thread-15`)

### 1.1 Real Raw LLVM IR Audit (`al build --target llvm` on `ring.al` & `leb128.al`)
Direct inspection of real Stage-0 raw LLVM IR revealed four systemic emission bottlenecks affecting **every** `al` program:

| Raw IR Metric | `std/collections/ring.al` (`1,189` lines, `48` fns) | `std/encoding/leb128.al` (`2,484` lines, `57` fns) | Exact Root Cause |
|---|---:|---:|---|
| **Non-entry `alloca`s** | **`18 / 23` (`78%`)** | **`47 / 52` (`90%`)** | Stage-0 emits `alloca`s outside `entry:` (despite `LLVMEmitter.swift:148`, allocas still land post-prologue/in-body — lagging Stage-1 `llvm_render.al:226,857`!) |
| **32 B `sret` `throws(E)`** | — | **`6 / 57` fns** (`{ i8, i64, { i8, i64 } }`) | `Throws.swift:54–62` uses non-overlapping `{ i8, val, err }` + `Enum.swift:16` pads fieldless `EncodingError` to `16 B` (`{ i8, i64 }`) → overflows 16 B reg-return limit, forcing hidden `sret` stack pointer (`x8`) on every `try` call! |
| **`gep inbounds nuw` / `!tbaa` / `mustprogress`** | **`0 / 187`**, **`0`**, **`0 / 48`** | **`0 / 210`**, **`0`**, **`0 / 57`** | Missing across all Stage-0 loops & loads |
| **LLVM 23 missed `loop-vectorize` remarks** | **`13` remarks** | **`21` remarks** | Non-rotated `forRange` (`Loops.swift:17–50`) + `alloca %i_slot` + missing `noalias`/`!tbaa` |

### 1.2 Universal Niche & Register-`throws(E)` Layout Rules
- **Fieldless enums (`<= 256` cases):** `i8` (`1 B`, `16×` smaller than `{ i8, i64 }`!).
- **Niche-packed `Optional<T>` (zero tag byte!):** `bool?` → `i8` (`2..255` niches, `1 B`); `Span<T>?` / owned non-null `ptr?` → null-pointer niche (`0` extra bytes); refined `u8 where v < K` → `K..255` niches (`1 B`, requires width-matched proof receipt + `freeze` guard).
- **Overlapping 2-register `throws(E)`:** When `sizeof(val) <= 8 && sizeof(err) <= 8`, return **`{ i64 val_or_err, i64 err_tag }`** (`16 B`, strictly in `x0,x1` / `rax,rdx` / `a0,a1`, zero `sret` stack spill!); fall back to `{ i8, [N x i64] }` or `swifterror` only for payloads `> 8 B`.
- **Soundness disqualifiers (`thread-15` V2A.2):** Never pack niches into `@repr(C)` / `native fun` FFI types or struct padding bytes (`undef`), and route `Optional<secret T>` / `secret enum` niche checks strictly through `CT-6` opaque masks.

### 1.3 Measured 4-ISA Static & M2 Pro Runtime Evidence (LLVM 23.1.4 `default<O3>`, 21 Interleaved Rounds, `zE = 0/0`)
- **4-Target Static Codegen (`base` = current `al` IR → `opt` = 16 B `throws` + canonical SSA + `!tbaa` + `mustprogress`):**
  - `parse_step` callee insns: **`aarch64` `8→5` (`-37.5%`)**, **`x86_64` `14→10` (`-28.6%`)**, **`riscv64` `13→5` (`-61.5%`)**, **`wasm32` `29→16` (`-44.8%`)**.
  - `chain` stack spills: **`x86_64` `6→0` (`-100%`)**, **`aarch64` `9→6` (`-33%`)**, **`riscv64` `14→10` (`-29%`)**.
  - `ring_copy`: **`x86_64-avx2` unlocked full AVX2 auto-vectorization (`14 → 192` insns)**!
- **Live M2 Pro Runtime & Energy (QoS-pinned, `zE = 0/0`):**
  - `chain` (`throws` 32 B → 16 B): dynamic insns **`-27.6%`** (`487M→353M`); **E-core `1.58×` faster (`22.68 → 14.32 ms`, `-36.9%`, 95% CI `[-46.8%, -25.6%]`)**; P-core `1.02×` (`-2.2%`, CI `[-3.0%, -1.8%]`). *(Energy CI `[-35.8%, +9.6%]` P / `[-23.4%, +9.8%]` E crossed `0%` under loadavg `2.8` — reported honestly as noise-bounded!)*
  - `ring_copy` (SSA + `!tbaa` + rotated loop): **P-core `1.39×` faster (`33.39 → 23.96 ms`, `-28.2%`, 95% CI `[-28.5%, -27.7%]`)**, **`-18.2%` dynamic insns**; E-core `1.18×` (`-15.4%`, CI `[-29.9%, +3.5%]`).

---

## 2. Pillar V2 — Live LLVM 23.1.4 Soundness Contracts & Compiler Complexity Cliffs (`thread-15`)

### 2.1 Live LLVM 23.1.4 `opt -O3` Soundness Proofs
1. **Hierarchical Value-Semantic `!tbaa`:**
   - Tree: `al_tbaa_root → al_any_bytes → {al_u8..al_u128, al_f32/f64, al_ptr, al_span_<T>} → (StructID, fieldTy, offset)`.
   - Live proof (`tbaa_disjoint_fields`): LLVM 23 forwarded `%v` across `store 99, %sb` and folded `%v + %v2 → shl i64 %v, 1`.
   - Live miscompile (`tbaa_rawbuf_bug`): aliasing `%p/%q` with sibling tags returned stale `ret i64 1`; adding `al_any_bytes` root tag (`tbaa_rawbuf_root_safe`) preserved the reload **100% soundly**.
   - **Rule:** Mandatory `al_any_bytes` on `UnsafeRawBuffer.*`, `native fun`, `bitcast`, `memcpy`/`memset`, and volatile secret wipes; element-type `al_span_<T>` (never disjoint field tags) for potentially-aliasing `Span<T>`.
2. **`mustprogress` / `willreturn` Infinite-Loop Deletion Proof:**
   - Live proof (`wrong_mustprogress_inf_loop`): stamping `willreturn mustprogress` on an unbounded `for cond` **deleted the entire loop → `ret void`**!
   - `LLVMEmitter+Concurrency.swift:57–67` already safely downgrades `argmem` when `hasIndirectPtr` is true and suppresses `willreturn` when `@llvm.trap()` is present; **add explicit `!blockHasUnboundedLoop(fn.body)` guard at line 59** so unbounded `forCond` without `limit` NEVER gets `willreturn`/`mustprogress`.
3. **Bounds-Check Hoisting vs Loop Versioning:**
   - Unconditional preheader `if hi > a.count { trap() }` is **UNSOUND** whenever any early `break`/`return`/`throw`, side effect, or conditional `if p(i) { a[i] }` precedes the first OOB `i`.
   - **Universal Sound Fix:** Emit **loop-versioned fast/slow loops** (`if lo < hi && hi <= a.count → check-free SIMD loop else per-iter checked slow loop`); emit unconditional preheader trap ONLY when `a[i]` strictly post-dominates the loop header and `lo < hi` is checked first.

### 2.2 Five Real Compiler-Internal Algorithmic Cliffs Audited
- **`CC-1` (`Sources/AlEmitLLVM/*.swift`):** `57` `alloca` emission sites in Stage-0 vs only `2` in Stage-1 (`bootstrap/emit` + `bootstrap/semir`).
- **`CC-2` (`bootstrap/emit/llvm_ast.al` + `llvm_lower_expr.al` = `4,420 LOC`):** Duplicate Stage-1 AST→LLVM lowering bypassing `bootstrap/semir/`'s `Flat16` AX-1 proof-flag IR (`663 LOC`).
- **`CC-3` (`Sources/AlEmitLLVM/ConstantTimeIRAuditor.swift:21`):** `audit(checked:)` **re-runs the entire `LLVMEmitter.emit(checked)` pass from scratch**, doubling crypto compile time & peak RSS → pass already-emitted `ir: String`!
- **`CC-4` (`Sources/AlCheck/Checker+GenericInstantiator.swift:94–107`):** Eagerly clones & comptime-folds **every method & spec** on every monomorphized struct (`O(S × M × B)`) → switch to **lazy demand-driven `(Struct__Args, method)` worklist instantiation**!
- **`CC-5` (`InProcessLLVM+LTO.swift:208`):** Single-threaded `LLVMLinkModules2` (one `LLVMContext`) + function-only internalization → move to **parallel ThinLTO (`thinlto-pre-link<O3>`) + safe global internalization + `dso_local`**! *(Honest measurement: `setMergeFunctions` `<1%` compile-time impact on small modules `ring.al`/`leb128.al` — gate to `>= 100`-module builds.)*

---

## 3. Pillar V3 — Direct Braun SSA, `Flat16 SemIR` Unification & LLVM 23 `LoopVersioning` Discovery (`thread-13`)

### 3.1 Live Direct SSA vs `alloca`-Heavy IR Measurement (300 Functions, LLVM 23.1.4 `opt -passes="default<O3>"`, 11 Interleaved Rounds)
| Input Representation | File Size | `opt -O3` Median | Speedup |
|---|---:|---:|---:|
| `alloca`-heavy `.ll` (current `al` style) | `356,825 B` (`11,101` lines) | `90.90 ms` | `1.00×` |
| **Direct Braun SSA `.ll`** | **`191,417 B` (`5,701` lines, `-46.4%`)** | **`82.54 ms`** | **`1.10×`** |
| `alloca`-heavy `.bc` | `100,832 B` | `89.26 ms` | `1.02×` |
| **Direct Braun SSA `.bc`** | **`65,680 B` (`-34.9%`)** | **`81.23 ms`** | **`1.12×`** |

**Architectural takeaway:** Direct Braun SSA (Braun et al., CC 2013) cuts frontend IR text memory & formatting nearly **in half (`-46.4%`)**, accelerates LLVM `-O3` by **`1.10×–1.12×`**, and makes `Flat16 SemIR` immediately register-ready for **non-LLVM backends** (TPDE, Stage-1 direct ARM64, direct WASM, C11) that lack `mem2reg`!

### 3.2 Honest Empirical Discovery on LLVM 23 `LoopVersioning` (`map_store_inloop` vs `map_store_hoisted`)
Testing `for i in 0..n { out[i] = a[i] * 3 + b[i] }` with 3 in-loop `cold noreturn @llvm.trap()` bounds checks across 4 ISAs + live M2 Pro revealed:
- **When given Direct SSA + `noalias` + canonical `icmp ult i, len` + `cold noreturn @llvm.trap()`**, LLVM 23.1.4's own `LoopVersioning` + `LoopVectorize` **ALREADY auto-versions and vectorizes even store loops (`0.93 µs` vs `0.93 µs`, `12,325` vs `12,325` insns = `0.75 insns/elem`, `1.00×` P-core / `1.07×` E-core; `44` vs `43` ARM64 insns, `40` vs `39` x86-64 AVX2 insns)!**
- **Strategic vertical consequence:** Don't build redundant compiler passes duplicating simple `0..n` bounds hoisting for LLVM! Instead:
  1. Emit clean Direct SSA + provenance-checked `noalias` + `cold noreturn @llvm.trap()` (unlocks LLVM 23 auto-versioning across ALL `safe`/`draft` `0..n` loops for free!).
  2. Focus `SemIR` (`Interval ∩ tnum` + `Pentagon`) on **non-trivial affine / 2D indices** (`a[i * stride + k]`, `grid[r * 9 + c]`) and **non-LLVM backends** (TPDE / direct WASM) where LLVM's `SCEV` cannot discharge safety.
  3. Unify Stage-1 onto `bootstrap/semir/` (`Flat16` `2×u64` SSA with already-proven AX-1 `flagNuw/Nsw/Exact/Nneg/Disjoint/Align16/FiniteFloat`) incrementally: add `opPhi`, lift `pipeline.al:72`'s `nInst <= 128` cap, graduate modules under Wheeler DDC bit-identity, then retire `bootstrap/emit/llvm_lower_expr.al` (`-3,182 LOC`).

---

## 4. Pass 3 Self-Challenge & Honest Boundaries
1. **Energy CIs on `chain` & `ring_copy` crossed `0%`:** Wall-time (`1.58×` E-core `chain`, `1.39×` P-core `ring_copy`) and dynamic instruction cuts (`-27.6%`, `-18.2%`) are statistically tight, whereas `ri_energy_nj` deltas (`-10.8%` `[-35.8%, +9.6%]`, `-7.8%` `[-22.7%, +2.4%]`) were noise-bounded — do not overclaim energy wins on those two micro-loops.
2. **Stage-0 non-entry `alloca` root-cause verification needed:** `LLVMEmitter.swift:148` attempts `entryAllocas` hoisting, yet `ring.al` (`78%`) and `leb128.al` (`90%`) still emit non-entry `alloca`s — Main Lane should audit direct `lines.append` / prologue label emission in `LLVMEmitter.swift` & `Enum.swift`/`ParamAnalysis.swift`.
3. **Incremental SemIR convergence (no big-bang rewrite):** Land V1 (`throws`/niche), V2 (`entry:` alloca fix), V3 (`!tbaa`/rotated loops/`mustprogress` guard), and V5 (`CC-3`/`CC-4`/ThinLTO) immediately while migrating Stage-1 to unified `Flat16 SemIR` incrementally under Wheeler DDC parity.
4. **Explicitly unverified on this host:** Physical x86-64 / RISC-V runtime execution, `sudo powermetrics` DRAM rails, and full multi-100-module ThinLTO wall-time scaling.
