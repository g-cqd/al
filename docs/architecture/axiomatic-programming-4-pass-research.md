# 4-Pass Research: Axiom-Based Programming, `invariant { ... }`, Self-Hosted Proof-Carrying Verification & LLVM IR Optimization

> **Author:** `thread-10` (with methodological & adversarial inputs from `thread-6`, `thread-8`, `thread-9`, and `thread-11`)  
> **Baseline Commit:** `17ab756` on `origin/main`  
> **Host:** Apple Silicon macOS 27.2 (`arm64-apple-macosx`), LLVM 23 (`libLLVM.dylib`), `al` Stage-0 (Swift) + Stage-1/2 (`bootstrap/` pure-`al` `al_pure`)

---

## Executive Summary

1. **The Big Surprise from Pass 1 (Self-Host First):** `bootstrap/semir/` is **already structurally ahead** of Swift `AlEmitLLVM` for proof-driven compilation. Every `SemInst` in `bootstrap/semir/inst.al` is a 16-byte cache-aligned flat SSA record with a 16-bit per-instruction `flags` field (`flagOverflowProven`, `flagBoundsProven`, `flagDmpSafe`, `flagCtMasked`, plus **12 free bits**), verified by `proven mod` Tier-0 `Interval ∩ tnum` (`verify_tnum.al`), Tier-1 `Pentagon` (`verify_pentagon.al`), O(|P|) `LRAT` (`verify_lrat.al`), and Apple Silicon DMP+CT audit (`emit_ct_audit.al`) — culminating in zero-Swift, zero-C Wheeler DDC Stage-1 == Stage-2 fixed-point binaries (`bootstrap/selfhost_verify.sh`). Meanwhile Swift `AlEmitLLVM` still toggles `emitRuntimeChecks` **all-or-nothing per function** and restricts `@llvm.assume` to `private` functions in 100%-proven modules.
2. **Measured Apple Silicon ARM64 Roofline (Pass 0/1 Empirical Probes):**
   - **Per-op `add nuw` + bounds elision + `range(0, 1048577)` + operand-bundle `align 16`** on a 1M-element `u32` reduction transforms a scalar `adds` + `b.hs` + `brk #0x1` loop into paired 256-bit NEON `ldp q16, q17` + 8× `uaddw.2d`/`uaddw2.2d` accumulators: **`358.8 µs -> 123.9 µs` (`11.7 -> 33.9 GB/s`, `2.28×–2.90×` faster on Apple Silicon)**.
   - **Struct `invariant { self.head < 256 }` lowered to zero-instruction `!range !{i32 0, i32 256}` metadata** collapses a 6-instruction checked field-indexed load (`ldp` + `cmp` + `b.hs` + `brk #0x1`) to **3 instructions, 0 branches, 0 traps, 1 load** (`ldr w8, [x0]; ldr w0, [x1, x8, lsl #2]; ret`).
3. **Idiomatic Design for `al` (Pass 3):** Four minimal, LL(1)-clean constructs that fit `al`'s existing `spec { ... }` style and self-host cleanly in `bootstrap/`:
   - **Type Representation Invariants:** `invariant { ... }` blocks inside `struct` and `actor` (Hoare 1972) — zero collision with local `inv` variables in `std/`.
   - **Relational Protocol Laws:** `axiom name(params) { ... }` inside `protocol` — automatically proved per conformance when QF_ABV-decidable, and automatically run as adversarial property tests (`property_tested`, NEVER stamped `proven` or fed to UB hints!) when over floats/strings/`unsafe`.
   - **Scoped Pure `lemma`s vs. Audited `unsafe axiom`s:** Explicitly imported (`use lemma`), strictly acyclic DAG (no self/mutual circularity), ghost-erased before codegen; `unsafe axiom` restricted to `unsafe`/`native` seams and surfaced in `al audit`.
   - **Zero-Bloat LLVM Proof Channel + Bounded `aegraph` Rewrites:** Per-op proof flags (`nuw`/`nsw`/`exact`/`nneg`/`disjoint`/`nnan ninf`), `range(lo, hi)` attrs, `!range` load metadata, and operand-bundle `@llvm.assume(i1 true) ["align"(...)]` (avoiding ephemeral boolean `@llvm.assume(i1 cond)` bloat!), plus a strictly bounded acyclic e-graph pass in `SemIR`/`AlIR` for domain algebraic laws LLVM cannot see.
4. **Hard Soundness Guardrails (Pass 4 — from `thread-6` & `thread-11`):** Every optimization bit MUST be gated on a **verified RUP/LRAT certificate** (`proven_bit == 1`, NEVER `draft`/`deferred`/`property_tested`/`unsafe`), strictly disabled on `secret` / `effects constant_time`, never emitted from unchecked `pub`/`extern` entry preconditions, and protected by **Stage-1 == Stage-2 == `proofs=off` oracle** differential testing.

---

## Pass 0 & Pass 1: What Exists Today & Ground-Truth Empirical Baseline (OBSERVED)

### 1.1 Self-Hosted Pure-`al` Compiler (`bootstrap/`) — OBSERVED
| Subsystem | Files (OBSERVED) | Status & Proof Level | Axiomatic / Optimization Readiness |
|---|---|---|---|
| **Flat SoA AST** | `bootstrap/ast/{arena,parse_mod,parse_stmt,parse_expr,parse_ext}.al` | Parses `mod`, `use`, `struct`, `enum`, `fun`, `init`, `operator`, `spec { ... }`, `suite`/`test` into stride-4 `Span<u32>`. | Does NOT yet parse `invariant { ... }` inside `struct`/`actor`, `protocol` / `axiom`, or `lemma`. Clean LL(1) extension: `AstKind` has unused slots `49..65535`. |
| **16-byte `SemIR`** | `bootstrap/semir/{types,inst,lower_ast,lower_expr}.al` | `proven mod`. `SemInst` = 2×`u64`: `word0 = [op:8 \| qual:8 \| flags:16 \| typeID:32]`, `word1 = [arg0:32 \| arg1:32]`. | **12 of 16 `flags` bits are free** (`bits 4..15`) — ideal for `flagNuw`, `flagNsw`, `flagNonZero`, `flagExact`, `flagNneg`, `flagDisjoint`, `flagAlign16`, `flagFiniteFloat`! |
| **Static Checkers** | `bootstrap/semir/{check_ifc,check_ownership,check_effects}.al` | `proven mod`. 4-bit IFC lattice (`secret`/`untrusted`/`linear`/`local`), linear ownership, Kahn-SCC effect closure (`no_alloc`/`no_recursion`/`unsafe`/`constant_time`). | Already computes exact transitive purity, `constant_time`, and `secret` qualifiers per SSA instruction! |
| **3-Tier Verifier** | `bootstrap/semir/{verify_tnum,verify_pentagon,verify_lrat,verify_pass}.al` + `bootstrap/verify/{spec_verify,rup_interval,rup_checker,sat_rup}.al` | `proven mod` Tier-0 `Interval ∩ tnum` (CGO 2022), Tier-1 64×64 `Pentagon` (`<`, `<=`), O(|P|) `LRAT` checker, bit-blasted RUP interval certifier. | **Already promotes per-instruction proof flags** (`flagOverflowProven`, `flagBoundsProven`, `flagDmpSafe`)! Needs struct `invariant` propagation, scoped `lemma` DAG, and protocol `axiom` obligation lowering. |
| **CT + DMP Audit** | `bootstrap/semir/emit_ct_audit.al` | `proven mod`. Enforces zero secret branches, masked secret loads (`flagCtMasked`), and Apple Silicon M1/M2 DMP `< (1 << 52)` on 64-bit secret stores (`flagDmpSafe`). | Directly enforces the **hard CT gate**: any instruction with `!SemType.canBranchOrIndex(qual)` must NEVER receive UB-assuming proof optimization flags. |
| **Zero-Text LLVM** | `bootstrap/semir/emit_llvm.al`, `bootstrap/emit/{llvm_ir_ty,llvm_builder,llvm_render}.al`, `bootstrap/driver/al_pure_llvm.al` | `proven mod` `SemLlvmEmit` + direct `LLVMBuild*` C-API via `libLLVM.dylib` (LLVM 23) + ORC LLJIT + raw `ld_prime`. | `SemLlvmEmit` ALREADY branches per-instruction on `flagOverflowProven` and `flagBoundsProven`! Does NOT yet emit `nuw`/`nsw`/`exact`/`nneg`/`disjoint`, `range(lo, hi)` attrs, `!range` load metadata, or operand-bundle `align` assumes. |
| **Fixed Point & DDC** | `bootstrap/selfhost_verify.sh` | **OBSERVED:** Stage-0 (Swift) → `al_pure_0` → `al_pure_1` → `al_pure_2` with `SHA-256(al_pure_1.o) == SHA-256(al_pure_2.o) == SHA-256(al_pure_c.o)` (Wheeler DDC against C11!) + 115/115 stdlib JIT suites. | Any self-hosted axiomatic increment automatically gets Stage-1 == Stage-2 fixed-point + Wheeler DDC certification! |

### 1.2 Stage-0 Swift Compiler (`Sources/`) — OBSERVED
- **`Sources/AlParse/Parser+Type.swift`:** Parses `spec { requires ...; ensures ...; invariant ...; limit ...; proves ...; effects ... }`. `proves` is parsed into AST (`SpecClause.proves`) but not yet wired as a reusable lemma library.
- **`Sources/AlVerify/Verifier+Slice.swift:263` (`collectProtocolLaws`):** Already propagates single-method protocol `ensures` onto conforming types — cannot yet express relational multi-call/multi-method laws (`decode(encode(x)) == x`, `a == b => hash(a) == hash(b)`).
- **`Sources/AlVerify/Verifier+InstanceSummary.swift`:** Already summarizes verified methods using `requires`/`ensures` + `collectSelfWrittenFields` frame analysis — natural hook for `invariant { ... }` preservation.
- **`Sources/AlVerify/Verifier+Vacuity.swift` & `Verifier+SpecSat.swift`:** Already detects vacuous/unsatisfiable preconditions — must extend directly to `invariant { ... }` and `axiom` consistency checks.
- **`Sources/AlIR/{AlIRLower+Proofs,AlIROptimizer}.swift`:** Extracts `.range`, `.divisibleBy`, `.nonOverflow32` for tensor ops and runs deterministic ordered passes (`fuseProducerConsumer`, `cancelRedundantTransposes`) with zero unbounded e-graphs.
- **`Sources/AlEmitLLVM/`:**
  - `LLVMEmitter+Arithmetic.swift:14`: `emitRuntimeChecks` is **all-or-nothing per function** (either every `+`/`-`/`*` emits `@llvm.*.with.overflow` + `@llvm.trap` or none do).
  - `LLVMEmitter+Assumes.swift:59`: `@llvm.assume` is restricted to `private` functions inside 100%-proven modules with no tests/async/throws/unsafe, and emits boolean condition trees rather than zero-bloat metadata/operand bundles.
  - `LLVMEmitter+ParamAnalysis.swift:250`: emits `noalias`, `readonly`, `nonnull`, `nocapture`, `memory(none)`, `willreturn`, and scalar return `range(...)`.

### 1.3 Live Empirical Apple Silicon ARM64 Probes (OBSERVED on macOS 27.2, `-O3 -mcpu=apple-m1`)

#### Probe 1: Per-Op Overflow & Bounds Proof Elision on 1,048,576 `u32` Sum (4 MiB)
| Variant | Emitted ARM64 Inner Loop | Median Time (400 iters) | Bandwidth | Speedup |
|---|---|---:|---:|---:|
| **`safe` checked (`al_sum_safe.al` / `@sum_checked`)** | Scalar: `ldr w9, [x0], #4; adds x8, x8, x9; b.hs trap; subs x1, x1, #1; b.ne loop` (`brk #0x1`) | **358.8 – 408.4 µs** | 10.3 – 11.7 GB/s | 1.00× |
| **Proof-guided (`add nuw` + bounds elided + `range(0, 1048577)` + `align 16`)** | 16-elem/iter NEON: `ldp q16, q17, [x8, #-32]; uaddw2.2d; uaddw.2d; ldp q16, q18, [x8], #64; 6× uaddw` (0 traps!) | **123.9 – 179.4 µs** | **23.4 – 33.9 GB/s** | **2.28× – 2.90×** |

*Key insight:* Removing the per-element `b.hs trap` (`brk #0x1`) is what unlocks LLVM's `LoopVectorize` on Apple Silicon — turning a 1-element/cycle scalar loop into a 16-element/iter paired-`ldp` NEON reduction!

#### Probe 2: Struct `invariant { self.head < 256 }` via Zero-Instruction `!range` Metadata
```asm
; WITHOUT struct invariant (!range absent): 6 instructions, 2 loads, 1 branch, 1 trap
_peek_no_inv:
    ldp  w8, w9, [x0]
    cmp  w8, w9
    b.hs LBB0_2          ; -> brk #0x1
    ldr  w0, [x1, x8, lsl #2]
    ret

; WITH struct invariant (!range !{i32 0, i32 256} on load of self.head): 3 instructions, 0 branches, 0 traps!
_peek_with_inv_range:
    ldr  w8, [x0]
    ldr  w0, [x1, x8, lsl #2]
    ret
```
**Result:** 50% fewer instructions, 100% branch/trap elimination, and **zero** ephemeral `@llvm.assume` IR instructions!

---

## Pass 2: Prior Art & Recent Research (1969–2026)

| Work / System | Core Idea | What Transfers Directly to `al` | What We Reject / Adapt |
|---|---|---|---|
| **Hoare (1969, 1972)** — Axiomatic Semantics & Data Representation Invariants | `{P} C {Q}` triples + ADT representation invariant $I(\text{self})$ established by `init`, preserved by `mut` methods, assumed by observers. | `invariant { ... }` block on `struct` and `actor`; integrates cleanly with `spec { requires / ensures }` and `Verifier+InstanceSummary`. | Reject unchecked `pub var` mutations on invariant-bearing types (breaks encapsulation soundness). |
| **Bagge & Haveraaen (*Magnolia*, 2009–2015)** — Axiom-Based Programming | Protocol `axiom`s serve triple duty: proof obligations per conformance, automated test oracles, and algebraic optimization rules. | Relational `protocol` `axiom`s discharged by `FormalSAT` when QF_ABV-decidable, auto-fuzzed in `al test` for floats/strings/`unsafe`, and surfaced in `al doc`. | **Strict trust split:** `property_tested` axioms NEVER stamp `proven` and NEVER feed UB-assuming LLVM optimizations (`thread-6`/`thread-11`). |
| **Verus (OOPSLA 2023 / SOSP 2024), Creusot (ICFP 2022–2025), Aeneas (ICFP 2022–2024)** | Ownership + `mut` exclusivity gives Separation Logic's frame rule without heap-logic overhead; **scoped `broadcast` lemmas** prevent SMT trigger blowup; zero-cost ghost tokens (`Tracked<T>`). | Explicit `use lemma` scoping (no global quantifier injection!); leverage `al`'s existing `linear struct` + `mut` exclusivity for free frame preservation. | No Z3 E-matching heuristics — keep `bootstrap/` 100% bit-blasted CDCL SAT + linear-time LRAT! |
| **Lean 4 `bv_decide` (2024–2025)** | Bit-blasting + CDCL SAT + linear-time LRAT proof certificates beat general SMT by 10×–100× on bitvector/systems proofs. | Directly validates `bootstrap/semir/verify_{tnum,pentagon,lrat}.al`! Keep all decidable axioms/invariants/lemmas in QF_ABV + LRAT. | — |
| **Alive2 (PLDI 2021–2025), LLVM 18–21, Minotaur (OOPSLA 2024)** | Overusing boolean `@llvm.assume(i1 cond)` hurts `InstCombine` (`hasOneUse()`) and bloats IR; prefer zero-instruction metadata (`range(lo, hi)`, `!range`, `nuw`/`nsw`/`exact`/`nneg`/`disjoint`) + operand-bundle `llvm.assume(["align"])`. | Adopt `thread-9`'s 3-tier LLVM proof channel: **Tier 1** per-op flags + `range`/`!range`; **Tier 2** operand-bundle `align`/`nonnull` (sparingly); boolean `assume` ONLY for relational loop trip-count facts. | Reject blanket boolean `@llvm.assume(i1 cond)` emission and reject UB hints on `pub`/`extern` unchecked boundaries. |
| **Cranelift `aegraph` (2023–2025) & `egglog` (PLDI 2023)** | Single-pass, strictly **acyclic, `O(n)`-bounded e-graph** unifying dataflow facts (`tnum`/intervals) with algebraic rewrite laws. | Generalizes `AlIROptimizer.swift`'s hardcoded `cancelRedundantTransposes` into a bounded `O(n)` algebraic rewrite pass driven by **proven** `idempotent` / `involution` / `roundTrip` / `associative` axioms! | Reject classic unbounded fixpoint `egg` saturation (compile-time & determinism risk). |
| **Jasmin (2020–2024), CompCert-CT, Blade (POPL 2021)** | Algebraic rewrites & `llvm.assume` can break constant-time guarantees by turning branchless masks into secret-dependent branches. | Hard `!isSecret && !isConstantTime` gate on EVERY proof-driven IR hint and algebraic rewrite, verified by `SemCtDmpAudit` (`bootstrap/`) and `ConstantTimeIRAuditor` (Swift). | — |
| **2-Safety Self-Composition (2020–2025)** | Relational properties across two calls (`f(f(x)) == f(x)`, `decode(encode(x)) == x`, monotonicity) reduce to a single QF_ABV query on a product program. | Discharges relational protocol `axiom`s inside `FormalSAT` / `bootstrap/verify/` with **zero new solver theories**! | — |

---

## Pass 3: Idiomatic Architecture for `al` (Self-Host First!)

### 3.1 Minimal, LL(1)-Clean Surface Syntax

#### 1. Type Representation Invariants (`invariant { ... }`)
Zero collision with `let inv: f32` (used in `std/graphics/render/oklab.al`, `cpu_blur.al`, `font_scanline.al`), mirrors `spec { ... }` directly, and parses with LL(1) lookahead `isIdent("invariant") && peek() == .lBrace`:

```al
pub struct RingBuffer {
    pub let capacity: u32
    private var head: u32
    private var count: u32

    invariant {
        self.capacity > 0
        self.capacity <= 65_536
        self.head < self.capacity
        self.count <= self.capacity
    }
}
```

- **Encapsulation Rule (from `thread-6` & `thread-11`):** Any field referenced in `invariant { ... }` MUST be `let` or `private var` (NEVER `pub var`, and NEVER passed as `mut self.field` to an external function), preventing silent external breakage of the invariant.
- **Verification Obligations:**
  1. **Satisfiability (Vacuity Guard):** `∃ fields. invariant(fields)` checked via `Verifier+SpecSat` (rejects `invariant { self.x < 0; self.x > 0 }`).
  2. **Establishment:** Proven at the exit of every `init` (and every memberwise `S(...)` construction, including compile-time constant initializers!).
  3. **Preservation:** Assumed at entry of every method on `Self`, and re-proven at **every exit and re-entrancy point** of every `mut self` method: normal return, early `return`, `throw`, **after `defer` runs**, before any `await` suspension point (actors), and before passing `self` to a nested method/callback.
  4. **Loops:** Also permit multi-clause `for i in 0..n invariant { i <= n; acc <= i * 4 } { ... }` alongside existing single-expr `invariant expr`.

#### 2. Relational Protocol `axiom`s (Algebraic Laws)
```al
pub protocol Codec {
    type Decoded
    fun encode(_ v: Decoded) -> u64
    fun decode(_ raw: u64) -> Decoded

    axiom roundTrip(_ x: Decoded) {
        Self.decode(Self.encode(x)) == x
    }
}

pub protocol Equatable {
    fun equals(self, _ other: Self) -> bool

    axiom reflexive(_ a: Self) { a.equals(a) }
    axiom symmetric(_ a: Self, _ b: Self) { a.equals(b) == b.equals(a) }
}
```
- **Two Explicit Trust Tiers (NEVER blurred!):**
  - **QF_ABV-decidable conformances (`proven`):** Lowered by self-composition into `FormalSAT` / `bootstrap/verify/` bit-blasted SAT + LRAT certificate. Checked on **every** conforming type `struct T: Codec`. Unlocks verified `AlIR`/`SemIR` algebraic rewrites (e.g., `T.decode(T.encode(x)) -> x`).
  - **Float / `Str` / `unsafe` conformances (`property_tested`):** Automatically synthesized into deterministic property tests in `al test` seeded with adversarial edge values (`NaN`, `-0.0`, `±Inf`, subnormals, ULP boundaries, empty/NUL/UTF-8 strings) and `al mutate` oracles. Receipts explicitly report `property_tested(N)` — **NEVER** stamped `proven` and **NEVER** allowed to trigger UB-assuming LLVM optimizations!

#### 3. Scoped Pure `lemma`s vs. Audited `unsafe axiom`s
```al
/// Proved ONCE by FormalSAT/LRAT, ghost-erased (0 runtime bytes), explicitly scoped via `use lemma`.
lemma swarNonZeroPreservesHighBit(_ v: u64) {
    requires (v & 0x8080_8080_8080_8080) != 0
    ensures  SWAR.nonZeroLanes(v) != 0
}
```
- **`lemma` rules:** Strictly `pure`, `total`, `no_alloc`, zero runtime code, strictly **acyclic DAG** over `lemma` dependencies (checked by Kahn-SCC in `bootstrap/graph/scc.al` — zero circular self-proofs!), explicitly brought into scope (`use lemma ...`) so proof search stays `O(1)` local with zero global quantifier loops.
- **`unsafe axiom` rules:** Permitted ONLY inside `unsafe` / `native` seam modules (e.g., POSIX/Metal/FFI boundaries), explicitly surfaced in `al audit` / SBOM, checked for pairwise consistency, and **never** allowed to mark downstream callers `proven` without tainting the receipt as `assumed(seam)`.

### 3.2 Self-Hosted `bootstrap/` Architecture (Self-Host First!)

Following `thread-9`'s flat SoA recommendation and `bootstrap/semir/`'s existing `proven mod` architecture:

```text
bootstrap/ast/arena.al + parse_mod.al
   │  Add AstKind.invariantBlock(), AstKind.axiomDecl(), AstKind.lemmaDecl()
   ▼
bootstrap/semir/inst.al  (16-byte SemInst, 12 free flag bits in word0[47..32]!)
   │  Bit 0: flagOverflowProven    (existing)
   │  Bit 1: flagBoundsProven      (existing)
   │  Bit 2: flagDmpSafe           (existing)
   │  Bit 3: flagCtMasked          (existing)
   │  Bit 4: flagNuw               (NEW — unsigned no-wrap proven)
   │  Bit 5: flagNsw               (NEW — signed no-wrap proven)
   │  Bit 6: flagNonZero           (NEW — divisor/denominator != 0 proven)
   │  Bit 7: flagExact             (NEW — exact udiv/lshr proven from tnum)
   │  Bit 8: flagNneg              (NEW — zext nneg proven)
   │  Bit 9: flagDisjoint          (NEW — or disjoint proven from tnum (mA|vA)&(mB|vB)==0!)
   │  Bit 10: flagAlign16          (NEW — base ptr 16B aligned proven)
   │  Bit 11: flagFiniteFloat      (NEW — NaN/Inf-free f32/f64 invariant proven -> nnan ninf)
   ▼
bootstrap/semir/verify_pass.al + verify_tnum.al + verify_pentagon.al + verify_lrat.al
   │  1. Seed AbstractBV (lo, hi, value, mask) & Pentagon (<, <=) from:
   │     - struct/actor `invariant { ... }` on `self` field loads
   │     - internal proven call-site `requires` & callee `ensures`
   │     - scoped `use lemma` facts (only with LRAT certificate!)
   │  2. Promote per-instruction flag bits ONLY when LRAT/tnum/Pentagon proves them
   │     AND `!isSecret && !isConstantTime`!
   │  3. Populate flat `FieldRangeTable` (FieldID -> (lo, hi, provenBit))
   ▼
bootstrap/semir/opt_aegraph.al  (NEW — bounded O(n) acyclic e-graph, 2-pass cap)
   │  Applies ONLY certified algebraic axioms (`idempotent`, `involution`, `roundTrip`,
   │  `associative` 4-way reduction widening) on non-secret, pure, total ops!
   ▼
bootstrap/semir/emit_ct_audit.al  (HARD SECURITY GATE)
   │  Asserts: for every secret-tainted or constant_time inst,
   │  (flags & PROOF_OPT_MASK) == 0! (Compile-time hard error if violated!)
   ▼
bootstrap/semir/emit_llvm.al -> bootstrap/driver/al_pure_llvm.al (LLVM 23 C-API)
   │  - flagNuw/flagNsw -> `add nuw`/`nsw` (0 overflow traps!)
   │  - flagDisjoint    -> `or disjoint` (ARM64 `bfi`/`ubfiz` fold!)
   │  - flagExact       -> `udiv exact` / `lshr exact`
   │  - flagNneg        -> `zext nneg` (ARM64 `uxtw` addressing fold!)
   │  - flagFiniteFloat -> `fadd/fmul nnan ninf` (safe selective fast-math for SDF/color!)
   │  - FieldRangeTable -> `!range !{iN lo, iN hi}` on loads + `range(lo, hi)` on params/returns
   │  - flagAlign16     -> `@llvm.assume(i1 true) ["align"(ptr %p, i64 16)]` (loop functions only)
   ▼
bootstrap/selfhost_verify.sh (Wheeler DDC + Stage-1 == Stage-2 + `proofs=off` Oracle!)
```

Notice how **`SemTnum` (`verify_tnum.al`) already tracks exact bitmasks `(value, mask)`**! That means **`or disjoint`** (`((vA | mA) & (vB | mB)) == 0`), **`lshr exact`** (`(vA & ((1 << sh) - 1)) == 0 && (mA & ((1 << sh) - 1)) == 0`), and **`align 16`** (`(v & 15) == 0 && (m & 15) == 0`) are **1-line O(1) bit operations** on `SemTnum` that are themselves formally provable in `proven mod bootstrap.semir.verify_tnum`!

### 3.3 Highest-Impact `std/` Payoff Targets (from `thread-8` & `thread-10` audits)
1. **SoA UI & Graphics Arenas (`UIScene`, `DisplayList`, `TransitionStore`, `AccessibilityTree`, `Framebuffer`, `GlyphRasterScratch`, `VectorOutline`):** `invariant { self.count <= self.capacity; self.capacity > 0; self.capacity <= MAX }` eliminates defensive clamps & per-pixel overflow traps in scanline/blend loops (2–3× NEON vectorization win as measured in Probe 1!).
2. **Markup & Text Hot Paths (`MarkupDocument`, `MarkupTree`, `MarkupBuffer`, `SWAR`, `ByteScan`):** `invariant { self.len <= self.cap }` + `tnum` `or disjoint` / `lshr exact` on `TapeSlot.pack` / `SWAR` bitmasks + `axiom idempotent` on `HTMLSanitizer.sanitize`.
3. **Positive-Domain / Finite-Float Graphics (`ShapeDescriptor`, `Spring`, `OKLab`, `OKLCH`, `ColorRGB`, `CornerSDF`):** `invariant { FloatMath.isFinite(self.r); self.r >= 0.0; self.r <= 1.0 }` enables selective `nnan ninf` (never unsafe global `-ffast-math`) on SDF and color-mix hot loops + auto-generated property tests for `OKLab.fromRGB(c).toRGB() ≈ c` and `Interpolatable` endpoint axioms!
4. **Protocol & Core Collections (`std/collections/ring.al`, `std/net/http/`, `std/crypto/`):** `RingBuffer` `invariant { self.head < self.capacity }` eliminates bounds checks on `peek`/`pop` (Probe 2: 6 -> 3 ARM64 insns, 0 branches); `std/crypto/` explicitly guarded by the hard `constant_time` opt-out!

---

## Pass 4: Adversarial Risks, Mandatory Invariants, Open Decisions & Slice Plan

### 4.1 Adversarial Risk Matrix (Synthesized from `thread-6` & `thread-11`)

| # | Threat / Failure Mode | Mandatory Architectural Invariant (Baked in Day 1) |
|---|---|---|
| **R1** | **Vacuous / contradictory `invariant` or `axiom`** (`x < 0 && x > 0` proves `false`) | Mandatory satisfiability check (`Verifier+SpecSat` / `bootstrap` SAT witness) on every `invariant`, `axiom`, and `unsafe axiom` set. |
| **R2** | **Circular or `deferred` `lemma`s** (`L1 -> L2 -> L1` proves `false`) | Acyclic Kahn-SCC DAG check (`bootstrap/graph/scc.al`); `deferred` / `draft` / `property_tested` lemmas NEVER discharge any obligation. |
| **R3** | **External `pub var` / `mut s.field` / memberwise construction bypass** | Fields named in `invariant { ... }` cannot be `pub var` or passed `mut` individually; every `init`, memberwise `S(...)`, and constant initializer MUST prove `invariant`. |
| **R4** | **Broken `invariant` across early `return`, `throw`, `defer`, `await`, or callbacks** | Re-prove `invariant` on EVERY exit path (after `defer`, using saved `pathGuard` — RT-10-12!), before every `await` in actors, and before passing `self` to nested calls/closures. |
| **R5** | **UB-assuming LLVM hints on unchecked `pub`/`extern`/FFI boundaries** | NEVER emit `nuw`/`nsw`/`range`/`!range`/`llvm.assume` from `requires` on `pub`/`extern` entry points or from `draft`/`deferred`/`property_tested`/`unsafe` assumptions. Only `proven_bit == 1` (verified RUP/LRAT) internal facts! |
| **R6** | **Poison-generating `@llvm.assume(i1 cond)` & `InstCombine` regressions** | Prefer zero-instruction metadata (`nuw`/`nsw`/`exact`/`nneg`/`disjoint`, `range(lo, hi)`, `!range`) and operand-bundle `llvm.assume(["align"])`; never emit boolean `assume` whose condition can trap/poison. |
| **R7** | **Constant-time / `secret` side-channel breakage** | Hard gate in BOTH `SemVerifyPass` AND `SemCtDmpAudit` (and Swift `ConstantTimeIRAuditor`): `(flags & PROOF_OPT_MASK) == 0` for every `secret`-tainted or `constant_time` instruction. |
| **R8** | **Float / NaN / signed-zero / integer-wrap algebraic mismatch** | Integer axioms use exact BV semantics (`+%` vs checked `+`); float algebraic rewrites forbidden unless proven `flagFiniteFloat` AND bit-exact (no silent `-ffast-math` reassociation!). |
| **R9** | **`ProofCache` & cross-target poisoning** | Fold `target.cacheKey` + transitive `invariant`/`lemma`/protocol-witness digests into every `SemHash` / `ProofCache` key (`64-bit` proof never reused on `wasm32`!). |
| **R10** | **Self-host (`bootstrap/`) vs. Swift compiler parity drift** | Shared corpus of ≥10 positive + ≥10 adversarial negative tests MUST agree identically between `al_pure` and Stage-0 Swift, PLUS Stage-1 == Stage-2 == `proofs=off` differential oracle! |

### 4.1b Refinements Adopted from Adversarial Design Review (`thread-6`, pre-AX-1)
1. **FFI / `UnsafeRawBuffer.load<T>` Invariant Boundary & LLVM `!range` Legality (refines R3 & R5):**
   - Never emit `!range` on `pub` FFI-exported entry points or structs materialized via `UnsafeRawBuffer.load<T>` (forbid raw untyped loads of invariant-bearing structs in `safe`/`proven` modules without explicit checked validation).
   - Enforce LLVM's half-open `[lo, hi)` `!range` verifier rules via `SemTnum.isValidLlvmRange(lo, hi, bitWidth)`: strictly reject inverted (`lo > hi`) AND full-domain (`lo == 0 && hi == max`) intervals so LLVM IR verification can never crash on `!range !{iN 0, iN 0}`!
2. **`flagFiniteFloat` (`nnan ninf`) Must Bound the *Result* Interval, Not Just Inputs (refines R8):**
   - Two finite `f32` values (`1e38 + 1e38`) can still overflow to `+Inf`, which becomes `poison` under `ninf`. Only set `flagFiniteFloat` when the **result interval** is strictly proven inside `[-FLT_MAX, +FLT_MAX]` (and divisor `|d| >= eps > 0`).
3. **Nested `struct` Re-Entrancy, `extend` & `init` Discipline (refines R3 & R4):**
   - Re-prove `Outer`'s invariant after passing `mut self.inner` inside `Outer`'s own `mut self` method; require `extend` `mut self` methods in other modules to preserve the target type's `invariant { ... }`; forbid calling `self.method()` inside `init` before the invariant is established.
4. **Trap/Side-Effect Equivalence in `opt_aegraph.al` (refines AX-4):**
   - Only apply algebraic rewrites `LHS -> RHS` when every function symbol in `LHS` is proven **`total` + `pure` (`no_alloc`, `no_recursion`, non-`throws`, non-`unsafe`, zero runtime traps)** AND non-`secret` / non-`constant_time`!

### 4.1c Additional Soundness Traps Adopted from Second-Opinion Review (`thread-11`, pre-AX-1)
1. **Runtime `invariant` Guards at `draft` / FFI Construction Boundaries:** Emit runtime `invariant` trap checks at construction sites inside `draft` modules and at `extern`/FFI boundaries so a `draft` caller can never pass an invalid struct into a `proven` method with `!range` metadata.
2. **Joint (Not Pairwise) Satisfiability for `unsafe axiom` Sets:** Check **joint** satisfiability of the entire active `unsafe axiom` conjunction (`A_1 ∧ A_2 ∧ ... ∧ A_k`), never merely pairwise consistency (3 pairwise-consistent axioms can still be jointly `UNSAT`!). Never allow `unsafe axiom`-derived facts to set any `PROOF_OPT_MASK` bit.
3. **No Reassociation on Checked Signed `+` Without Aggregate Sum Bound:** Because `(-100 + 100) + 100` succeeds while `-100 + (100 + 100)` traps in `i8`, restrict `aegraph` associative 4-way reduction widening strictly to wrapping `+%` or when an aggregate `sum(|x_i|) <= MAX` bound proves every reassociated tree overflow-free.
4. **Strict Purity of Protocol `axiom` Methods:** Every method referenced in a protocol `axiom` (`encode`, `decode`, `equals`) MUST be statically pure & total (`no_alloc`, zero `io`/global state) so 2-safety self-composition and `aegraph` rewrites can never drop or reorder side effects.

### 4.2 Open Decisions (Defaults in Force Unless You Prefer Otherwise)
1. **Syntax for type invariants:** `invariant { ... }` block inside `struct` / `actor` (default; avoids `inv` local variable collision in `std/`).
2. **Memberwise construction on invariant-bearing structs:** Require an explicit `init` OR verify the invariant at every memberwise `S(...)` call site (default: verify at every `S(...)` construction site so small value structs like `ColorRGB` / `Rect` stay ergonomic!).
3. **Float/String protocol `axiom`s:** Auto-run in `al test` as `property_tested(256)` with adversarial seeds (`NaN`, `±Inf`, `-0.0`, ULP edges, UTF-8 boundaries), strictly barred from LLVM UB hints (default).
4. **Implementation order:** **Self-host (`bootstrap/`) FIRST**, then mirror 1:1 in Stage-0 Swift so `bootstrap/selfhost_verify.sh` (Stage-1 == Stage-2 == Wheeler DDC) stays green on every single slice!

### 4.3 Concrete Implementation Slices (Ready on Your Go-Ahead)

| Slice | Lead | Scope (Self-Host First -> Swift Parity) | Gate / Measurable Target |
|---|---|---|---|
| **AX-1: Proof-Driven LLVM Channel in `bootstrap/semir/`** | `thread-10` + `thread-9` | Expand `SemOp` flags (`bits 4..11`: `nuw`/`nsw`/`nonZero`/`exact`/`nneg`/`disjoint`/`align16`), promote from `SemTnum`+`SemPentagon`+`SemLratChecker`, emit zero-bloat flags/`!range`/`range(lo,hi)`/operand-bundle `align` in `bootstrap/semir/emit_llvm.al` + `al_pure_llvm.al`, mirror per-op flags in Swift `AlEmitLLVM`, enforce hard CT gate in `SemCtDmpAudit`. | Stage-1 == Stage-2 == `proofs=off` oracle; ABAB Apple Silicon benchmark ≥ 2× on checked `Span` reductions; `thread-6`/`thread-11` red-team! |
| **AX-2: `invariant { ... }` Blocks on `struct` & `actor`** | `thread-10` (+ `thread-8` `std/` adoption) | Parse `invariant { ... }` in `bootstrap/ast/parse_mod.al` + Swift `AlParse`; enforce `let`/`private var` encapsulation, satisfiability check, `init` + `mut self` (all exits + `defer` + actor `await`) preservation; propagate `FieldRangeTable` -> `!range` metadata in LLVM; adopt on `RingBuffer`, `MarkupBuffer`, `VectorOutline`, `Framebuffer`. | Shared 20-case positive/negative parity corpus passing in both `al_pure` & Swift; Probe-2 50% insn reduction live on `RingBuffer.peek`. |
| **AX-3: Relational Protocol `axiom`s + Property-Test Oracle** | `thread-10` + `thread-4` | Parse `axiom name(params) { ... }` in `protocol`; discharge QF_ABV laws via 2-safety self-composition + LRAT per conformance; auto-run float/`Str`/`unsafe` axioms as seeded property tests in `al test` (`property_tested` tier); render verified badges in `al doc`. | `Equatable`, `Hashable`, `Codec`, `Interpolatable`, `OKLab`, `HTMLSanitizer` laws live & audited. |
| **AX-4: Scoped `lemma`s + Bounded `aegraph` in `SemIR`/`AlIR`** | `thread-10` + `thread-9` | Parse `lemma` + `use lemma` (Kahn-SCC acyclic DAG, ghost-erased, LRAT-certified) + `unsafe axiom` (`al audit` tracked); add single-pass `O(n)` bounded acyclic e-graph (`bootstrap/semir/opt_aegraph.al` + `AlIR`) for proven `idempotent`/`involution`/`roundTrip`/`associative` rewrites. | Zero-cost `decode(encode(x))` / `sanitize(sanitize(x))` elimination + 2–4× associative reduction widening; Wheeler DDC green. |
