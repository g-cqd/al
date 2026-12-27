# BSOTA-47: Compiler AST Abstraction, Typed IR/Graphs Consolidation & Proof/Test Coverage Roadmap

**Status:** Research & Architecture Proposal (`t919`, `HEAD = f1e599e5`)  
**Scope:** `compiler/` (`484` `.al` files, `135,238` LOC), differential/fuzz test harness (`scripts/test_*.sh`), and all 4 codegen backends (LLVM C-API/text, ISO C11, TPDE Native ARM64/x86_64/RISC-V64, TPDE Wasm32).  
**Guiding Principles:** Consolidate & rationalize compiler representations; **zero legacy & zero aliases** (one canonical IR, one canonical CFG/CallGraph/DomTree engine, one canonical lowering pipeline); maximal readability, legibility, formal verifiability, and compile-time speed.

---

## Executive Summary

A live empirical audit of `/Users/gc/Developer/al/compiler/` at `HEAD = f1e599e5` shows that `al` has already built extraordinary verified building blocks — notably a flat stride-4 SoA `AstArena` (`compiler/ast/arena.al`), a formally proven 16-byte cache-aligned SSA `SemIR` (`compiler/semir/`, 25 files, 100% `proven mod`, `126.2%` `spec{}` density, 4-tier `AbstractBV`/`Pentagon`/`Octagon`/LRAT verifier), a shared CSR `CfgAnalysis` (`compiler/analyze/cfg.al`), and a single-pass zero-LLVM TPDE backend (`compiler/tpde/`).

However, rapid feature growth across Waves 1–60 has produced **three structural debt cliffs** that now threaten velocity, soundness, and maintainability:

1. **Pre-Parse Text-Rewriting Sprawl (`24` files, `9,206` LOC; `21` core text synthesizers = `8,239` LOC, `879` `SynthCore.push*` calls) + Raw `AstKind` Coupling (`109` files):** Syntactic sugar, operators, implicit closures, `@derive`, `@packed`, `@propertyWrapper`, result builders, `OptionSet`, existentials, and FFI exports splice raw UTF-8 source text *before* parsing. Meanwhile, **`109` compiler files** switch directly on untyped `AstKind.*` integer tags across `emit/` (41), `verify/` (38), `ast/` (11), `driver/` (6), `sema/` (5), `semir/` (1), and `checker/` (1).
2. **Five Fragmented IRs & Duplicated Graph/Lowering Pipelines:**
   - **Untyped `AstArena`** (`4,738` LOC) walked directly by `verify/`, `emit/llvm_*`, `emit/c11_*`, and `tpde/wasm32*`.
   - **`SemIR` / `AL-MIR`** (`7,599` LOC, 100% `proven`) — formally verified, **but capped at `nInst <= 128` in `SemPipeline.runOnWords`** (`compiler/semir/pipeline.al:79`), uses 2-arg `opPhi` + opcode aliases (`opCondBr`/`opCondBranch`, `opOr`/`opBitOr`), and **is not consumed by LLVM, production C11, or TPDE**.
   - **`LlvmBuilder` flat SSA IR** (`17,081` LOC in `llvm_*.al` + `7,002` LOC in `al_capi_*.al`) — a completely separate SSA opcode table (`15=EQ`, `50=SLT`, …) feeding both `libLLVM` and `DriverTpde` (`compiler/tpde/driver.al`).
   - **Direct AST→C11 emitter** (`compiler/emit/c11_*.al`, `3,122` LOC) duplicating `SemC11Emit` (`324` LOC).
   - **Direct AST→Wasm32 emitter** (`compiler/tpde/wasm32*.al`, `1,684` LOC) duplicating AST lowering a fifth time.
   - **Duplicated graphs/checkers:** CSR Tarjan/Kahn in `compiler/graph/scc.al` vs `compiler/semir/check_effects.al`; AST ownership checker in `compiler/verify/ownership.al` (497 LOC, 0 direct tests) vs SSA `compiler/semir/check_ownership.al` (294 LOC).
3. **Bimodal Proof & Test Coverage:** Whole-graph `al verify --auto compiler/driver/al_cli.al` proves `294` files (`7,765` funs, `37,260` calls, `742` range-checks, `496` RUP-certified proofs, `0` errors in `187.96 ms`). Yet contract density is **bimodal**: `semir/` (`126.2%`), `tcb/` (`129.2%`), `analyze/` (`100%`) vs **`emit/` (`6.1%`, only 4 `ensures` across 2,139 funs)**, **`driver/` (`7.4%`)**, **`ast/` (`12.6%`)**, and **`verify/` (`29.2%`)**. Worse, **`48 / 322` (`14.9%`)** non-test compiler files have **zero inline `test` blocks AND zero direct imports from `compiler/tests/`**, and there is **no UB-free random program differential fuzzer (`al-smith`) across all 4 backends**.

**Core Recommendation (Zero-Alias Target Pipeline):**  
Adopt a **3-tier, strictly typed, flat-arena compiler architecture** backed by **explicit shared graphs** and **block-parameter SSA**:
```
Source -> Lexer -> SoA AST (syntax-only, lossless spans)
       -> Typed HIR (post-parse AST->HIR desugaring + name/type/overload resolution; deletes 21 text synths)
       -> Canonical SemIR v2 (block-param SSA + explicit CFG/DomTree/CallGraph/EffectGraph/OwnershipDataflow)
             |--> Verified Optimizers (Aegraph pure-op rewrites + PCO proof-guided flags + TV checker)
             |--> Thin Backend Adapters:
                    1. LLVM C-API Adapter (replaces llvm_expr_* / ast_* AST walkers)
                    2. TPDE Single-Pass Adapter (unifies ARM64, x86_64, RISC-V64, AND Wasm32!)
                    3. Strict C11 Adapter (replaces c11_*.al AST walker)
```
Ship this incrementally over **4 bounded waves (Waves 61–64)** with zero big-bang rewrites and differential equivalence gates at every seam.

---

## Live Empirical Measurements (`HEAD = f1e599e5`)

### 1. Compiler Footprint, `proven` Status, Direct Test Blind Spots & `AstKind` / `SynthCore` Coupling

Measured across all `484` `.al` files under `compiler/`:

| Subsystem | Files | LOC | `proven mod` | Inline `test` | 0-Direct-Test Files | Files using `AstKind.` | `SynthCore.push*` |
|---|---:|---:|---:|---:|---:|---:|---:|
| `emit` | 83 | 31,655 | 83 | 63 | **14** | **41** | **857** |
| `driver` | 66 | 28,921 | 7 | 39 | **21** | 6 | 16 |
| `verify` | 64 | 22,455 | 64 | 69 | 4 | **38** | 6 |
| `tests` | 162 | 15,437 | 96 | 387 | 0 | 6 | 0 |
| `semir` | 25 | 7,599 | 25 | 44 | 1 | 1 | 0 |
| `lint` | 17 | 6,541 | 15 | 16 | 1 | 0 | 0 |
| `sema` | 14 | 4,923 | 14 | 12 | 4 | 5 | 0 |
| `ast` | 12 | 4,738 | 12 | 10 | 3 | 11 | 0 |
| `tpde` | 11 | 3,856 | 8 | 7 | 0 | 0 | 0 |
| `pkg` | 7 | 2,540 | 7 | 8 | 0 | 0 | 0 |
| `tcb` | 8 | 1,471 | 8 | 8 | 0 | 0 | 0 |
| `crypto` | 4 | 1,468 | 4 | 4 | 0 | 0 | 0 |
| `lexer` | 3 | 1,178 | 3 | 3 | 0 | 0 | 0 |
| `analyze` | 3 | 1,020 | 3 | 3 | 0 | 0 | 0 |
| `graph` | 2 | 622 | 2 | 2 | 0 | 0 | 0 |
| `checker` | 1 | 495 | 1 | 1 | 0 | 1 | 0 |
| `parser` | 1 | 216 | 1 | 1 | 0 | 0 | 0 |
| `abi` | 1 | 103 | 1 | 1 | 0 | 0 | 0 |
| **TOTAL** | **484** | **135,238** | **354** | **678** | **48 / 322 (14.9%)** | **109** | **879** |

### 2. Formal Contract (`spec{}`) & RUP Proof Density (Non-Test Compiler Modules)

Live measurement via `al verify --auto compiler/driver/al_cli.al` (deduplicated whole-graph):  
**`294` files | `7,765` funs | `37,260` calls | `742` range-checks | `496` RUP-certified proofs | `0` errors (`187.96 ms`)**.

Per-subsystem contract density across all `322` non-test compiler files (`7,777` functions):

| Subsystem | Files | Funs | `spec {}` | `spec` % | `requires` | `ensures` | Diagnosis |
|---|---:|---:|---:|---:|---:|---:|---|
| `tcb` | 8 | 72 | 93 | 129.2% | 31 | 12 | Gold-standard TCB (multiple specs/invariants) |
| `semir` | 25 | 321 | 405 | 126.2% | 227 | 247 | Strongest formal core (`247` postconditions!) |
| `pkg` | 7 | 170 | 207 | 121.8% | 89 | 49 | Well-specified supply-chain/manifest layer |
| `analyze` | 3 | 38 | 38 | 100.0% | 45 | 12 | Verified CFG/dominators/liveness |
| `crypto` | 4 | 62 | 62 | 100.0% | 66 | 0 | Needs functional postconditions (`ensures`) |
| `parser` | 1 | 16 | 16 | 100.0% | 9 | 6 | Verified cursor |
| `tpde` | 11 | 289 | 287 | 99.3% | 174 | **0** | **Effect/bounds-only (`0` encoding `ensures`!)** |
| `lexer` | 3 | 55 | 54 | 98.2% | 45 | 53 | Strong invariants |
| `checker` | 1 | 41 | 39 | 95.1% | 0 | 0 | Effect-only specs (`0` pre/post) |
| `lint` | 17 | 425 | 352 | 82.8% | 243 | 68 | Solid |
| `sema` | 14 | 432 | 214 | 49.5% | 12 | 4 | Light contracts |
| `graph` | 2 | 27 | 13 | 48.1% | 12 | 5 | SCC/Topo partially specified |
| `verify` | 64 | 1,465 | 428 | **29.2%** | 149 | **22** | **Low contract density in verifier itself** |
| `ast` | 12 | 285 | 36 | **12.6%** | 4 | **5** | **Parser bounds/progress largely unchecked** |
| `driver` | 66 | 1,938 | 144 | **7.4%** | 57 | 28 | CLI/C-API glue mostly unverified |
| `emit` | 83 | 2,139 | 131 | **6.1%** | 22 | **4** | **Largest blind spot (`31.6k` LOC, 4 `ensures`)** |
| `abi` | 1 | 2 | 0 | 0.0% | 0 | 0 | Tiny wire constants file |
| **TOTAL** | **322** | **7,777** | **2,519** | **32.4%** | **1,185** | **515** | **Only `6.6%` of funs carry `ensures`** |

### 3. Pre-Parse Text Synthesis Layer Inventory (`24` Files, `9,206` LOC)

| File | LOC | `SynthCore.push*` | What It Rewrites (Raw UTF-8 Source) |
|---|---:|---:|---|
| `compiler/emit/existential_synth.al` | 499 | 14 | `any Proto` vtable + 2-word `AlRefAnyP` thunks |
| `compiler/emit/expr_sugar_synth.al` | 499 | 76 | Bare ops, trailing closures, `for (i,x) in xs.enumerated()` |
| `compiler/emit/ffi_export_synth.al` | 498 | 9 | `@export(c)` / FFI ABI wrapper thunks |
| `compiler/driver/al_derive.al` | 498 | 16 | Top-level `@derive`/sugar pass orchestration |
| `compiler/emit/expr_capture_synth.al` | 497 | 55 | Implicit non-escaping closure capture lifting |
| `compiler/emit/macro_expand.al` | 497 | 0 | `#macro` textual expansion |
| `compiler/emit/codable_synth.al` (+ `_json`/`_wire`) | 485 (+839) | 4 | `@derive(Codable)` JSON/binary codecs |
| `compiler/emit/synth_core.al` | 440 | 2 | Byte-buffer text splicing primitives |
| `compiler/driver/al_capi_synth.al` | 440 | 0 | C-API declaration glue |
| `compiler/emit/expr_op_synth.al` | 438 | 36 | Custom `infix`/`prefix` operator rewriting |
| `compiler/emit/proc_macro_synth.al` | 418 | 3 | Procedural macro source synthesis |
| `compiler/emit/attr_synth.al` | 416 | 57 | Attribute expansion rewrites |
| `compiler/emit/result_builder_synth.al` | 380 | 50 | `@resultBuilder` statement block wrapping |
| `compiler/emit/property_wrapper_synth.al` | 349 | 38 | `@propertyWrapper` backing storage + getters |
| `compiler/emit/dynamic_synth.al` | 341 | 3 | `@dynamicMemberLookup` rewriting |
| `compiler/emit/packed_codec_synth.al` | 339 | 4 | `@packed(be\|le)` `decode`/`encode` synthesis |
| `compiler/emit/keypath_tls_synth.al` | 338 | 3 | KeyPath & TLS helpers |
| `compiler/emit/value_derive_synth.al` | 332 | 2 | `@derive(Equatable, Hashable, …)` |
| `compiler/verify/layout_synth.al` | 304 | 0 | Layout metadata synthesis |
| `compiler/emit/macro_reflect.al` | 278 | 8 | `#assert(reflect.*)` reflection queries |
| `compiler/emit/tls_synth.al` | 249 | 4 | Thread-local storage lowering |
| `compiler/emit/optionset_synth.al` | 240 | 98 | `OptionSet` bitmask conformances |
| `compiler/verify/simd_dfa_synth.al` | 223 | 0 | SIMD DFA lowering |
| `compiler/emit/observable_synth.al` | 208 | 3 | `@Observable` property tracking |

*(Note: `codable_synth_json.al` [446L] and `codable_synth_wire.al` [393L] bring the full text-synthesis cluster to `26` files / `10,045` LOC!)*

---

## 4-Perspective SOTA Analysis (`4p-bSOTA`)

### Perspective 1 — Compiler AST Abstraction & Typed HIR (Eliminating Pre-Parse Text Rewriting)

#### Literature & Production SOTA
- **Rust (`rustc` AST → HIR → THIR → MIR):** `rustc` parses source into a lossless syntax AST, expands macros *on token/AST trees* with hygienic spans, then lowers once into a desugared, arena-allocated **HIR** (High-Level IR) where all syntactic sugar (`for` loops, `?`, `if let`, `async`, operators, closures, method calls) is gone. Every downstream pass (typeck, borrowck, mir-build, lints) consumes HIR/THIR/MIR — **zero downstream passes ever switch on raw parser sugar**, and diagnostics preserve exact original spans via `Span`/`HirId` side tables.
- **Zig (`Ast` → `ZIR` → `AIR` + `InternPool`):** Zig stores its AST in a flat Structure-of-Arrays (`MultiArrayList`) with 32-bit `Node.Index` handles, lowers syntax+macros+comptime into untyped bytecode **ZIR** (cached per file for red-green incrementality), and resolves all types/values into a single deduplicated **`InternPool`** feeding typed **AIR**.
- **Swift (`SwiftSyntax` → AST → Raw SIL → Canonical SIL):** Swift cleanly separates syntactic parsing from semantic lowering; `@propertyWrapper`, result builders, `Codable`, and `@Observable` operate on typed AST/declaration graphs (or SwiftSyntax macro ASTs), never fragile byte-slicing regexes.

#### Adversarial Red-Team of `al`'s Current Front-End
1. **Fragility of 21 Pre-Parse Text Synthesizers:** Splicing UTF-8 bytes before parsing means every synthesizer re-implements ad-hoc lexing (skipping string literals, comments, nested generics `<A, B>`, nested closures `{ ... }`). Worse, **line/column diagnostics drift** whenever synthesized text changes byte offsets, and synthesizers cannot reliably inspect resolved types (e.g., `expr_capture_synth.al` and `expr_op_synth.al` must use syntactic heuristics instead of type-checked symbol tables!).
2. **`AstKind` Leakage Across `109` Files:** `compiler/ast/arena.al` already uses an excellent Zig-style stride-4 SoA `Span<u32>` arena (`[kind | (aux << 16), tok_idx, a, b]`). The defect is not the arena representation — it is that `AstKind` leaks raw syntactic forms (`forIn`, `forRange`, `ternary`, `decompStatement`, `closureExpression`, `tryExpression`, `sliceExpression`) straight into `verify/` (38 files), `emit/` (41 files), and `tpde/wasm32*.al`.
3. **Standalone Parser Drift Found Live:** During our empirical `al verify` sweep, `compiler/emit/llvm_proto.al:411` failed standalone parsing under installed `al 0.59.0` while whole-graph `al verify --auto compiler/driver/al_cli.al` succeeded — demonstrating how un-unified AST/file paths hide parser drift until a module is tested standalone.

#### Target Design: `AstArena` (Syntax-Only) → `HirArena` (Typed, Desugared, SoA)
- **Keep `AstArena` strictly syntactic & lossless:** No semantic mutation, no text splicing. Preserve exact `(tok_start, tok_end)` spans for `al format`, LSP, and diagnostics.
- **Introduce `compiler/hir/` (`HirArena`, flat SoA):**
  - Parallel `Span` arrays indexed by `HirId: u32`:
    - `nodes: Span<u32>` (stride-4 `[op | (flags << 16), origin_tok, a, b]`, ~22 canonical expression/stmt forms instead of 55+ syntactic forms).
    - `types: Span<u32>` (`TypeID` from unified `compiler/semir/types.al` `InternPool` — **one single type table across `sema`, `hir`, `verify`, `semir`, and all backends!**).
    - `defs: Span<u32>` (`DefId` resolved symbol/overload/field/method target — eliminates repeated name lookups in `verify/`, `llvm_*`, `c11_*`, `wasm32*`).
    - `const_vals: Span<u64>` (compile-time folded constants & `@target` predicates).
  - **Migrate the 21 text synthesizers into typed AST→HIR desugarings** in 3 batches:
    - *Batch A (Expression sugar — highest fragility):* `expr_sugar_synth`, `expr_op_synth`, `expr_capture_synth`, `result_builder_synth`, `dynamic_synth`.
    - *Batch B (Type/member derives — need resolved fields/layouts!):* `packed_codec_synth`, `value_derive_synth`, `codable_synth*`, `optionset_synth`, `property_wrapper_synth`, `observable_synth`.
    - *Batch C (ABI/existentials/macros):* `existential_synth`, `ffi_export_synth`, `tls_synth`, `keypath_tls_synth`, `attr_synth`, `macro_expand`/`proc_macro_synth` (token-tree hygiene).
  - **Zero-Alias Rule:** Once a synthesizer moves to AST→HIR, **delete the `*_synth.al` file immediately** — never keep both paths alive!

---

### Perspective 2 — Typed IR, Explicit Graphs & Backend Consolidation

#### Literature & Production SOTA
1. **Why Structured CFG + Block-Parameter SSA Beats Sea-of-Nodes:**
   - **V8's 2025 Retreat from Sea-of-Nodes (`Turboshaft`):** Darius Mercadier, *"Land ahoy: leaving the Sea of Nodes"*, V8 Blog (March 2025, `https://v8.dev/blog/leaving-the-sea-of-nodes`), documents a decade of production experience with Cliff Click's Sea-of-Nodes (`doi:10.1145/202529.202534`). Moving back to a flat-array **CFG IR (`Turboshaft`)** **cut compile time by 2×**, eliminated **3–7× L1 dcache misses**, sped up Load Elimination by **up to 190×**, eliminated dual control/effect chain bugs, and made control-flow-dependent typing (crucial for `al`'s bounds/overflow proofs!) trivial.
   - **Cranelift CLIF (Block-Parameter SSA + Explicit Effects):** Bytecode Alliance Cranelift IR Reference (`https://github.com/bytecodealliance/wasmtime/blob/main/cranelift/docs/ir.md`) replaces traditional `phi` instructions with **typed basic-block parameters** (`block3(v4: i64):`), eliminating critical-edge phi-dominance bugs, and annotates signatures with explicit effects (`notrap`, `nothrow`, `reads(regionset)`, `writes(regionset)`).
   - **RVSDG (`arXiv:1912.05036`, ACM TACO 2020, `doi:10.1145/3391902`):** Reissmann et al. show the elegance of structured regions and uniform DNE/CNE — *however*, as Cranelift's e-graph RFC (`https://github.com/bytecodealliance/rfcs/blob/main/accepted/cranelift-egraph.md`) explicitly notes, converting between arbitrary CFGs and RVSDGs (relooping + CFG recovery) introduces semantic-gap complexity and bugs.
   - **Cranelift Acyclic E-Graphs (`aegraphs`) + Scoped Elaboration:** Building on **egg** (Willsey et al., POPL 2021, `arXiv:2004.03082`, `doi:10.1145/3434304`) and **egglog** (Zhang et al., PLDI 2023, `arXiv:2304.04332`), Cranelift's accepted RFC (`cranelift-egraph.md`) keeps a **flat CFG side-effect skeleton** and floats *only pure SSA expressions* into an **acyclic e-graph (`aegraph`)** with dominator-tree **scoped elaboration**. This single pass **subsumes GVN + LICM + algebraic simplification + rematerialization** in `-15%` to `+1%` compile time while yielding `-3%` to `-13%` faster runtime code, with declarative, SMT-verifiable rewrite rules!
   - **TPDE (2025, `arXiv:2505.22610`):** Schwarz, Kamm, and Engelke (*"TPDE: A Fast Adaptable Compiler Back-End Framework"*, TUM, May 2025) prove that a single-pass compiler backend (**1 analysis pass + 1 fused isel/regalloc/encoding pass**) should **adapt directly to the compiler's canonical SSA IR** via a thin IR adapter — avoiding extra IR-to-IR translation and compiling **8–24× faster than LLVM `-O0`** at parity runtime speed.

#### Adversarial Red-Team of `al`'s Current IR & Graph Stack
1. **`SemIR` Is Built Like a Ferrarri — Parked in a Garage (`nInst <= 128`):**
   - `compiler/semir/inst.al` is already a stellar 16-byte SoA instruction pool (`2 × u64`, 8 instructions per 128B Apple Silicon cache line) with `TypeID`, 4-bit IFC/ownership bits, and 16-bit AX-1 proof-guided optimization flags (`flagOverflowProven`, `flagBoundsProven`, `flagDmpSafe`, `flagCtMasked`, `nuw`, …).
   - **Three blockers stop `SemIR` from being the single compiler IR today:**
     1. Hard cap `if nInst == 0 || nInst > 128 { return 0 }` in `compiler/semir/pipeline.al:79` and stack-128 buffers (`Span<u8>(stack: 128)`). Real functions in `compiler/` exceed 128 instructions!
     2. Missing aggregate/FP/indirect-call/stack-slot/block-param primitives: `SemOp` has 2-arg `opPhi` (cannot merge ≥3 predecessors without chained synthetic phis!), lacks `opStackSlot`/`opStackAddr`, `f32`/`f64` IEEE-754 ops, `opCallIndirect`, and `opSwitch` jump tables.
     3. Opcode aliases already creeping in (`opCondBr` / `opCondBranch` = 15, `opOr` / `opBitOr` = 21) — directly violating zero-alias discipline.
2. **Double/Triple-Maintenance Tax Across 4 Backends (`33,400+` LOC):**
   - `compiler/emit/llvm_*.al` (`17,081` LOC) + `compiler/driver/al_capi_*.al` (`7,002` LOC) define a parallel SSA IR (`LlvmBuilder`) and walk `AstArena` directly.
   - `compiler/tpde/driver.al` (`494` LOC) adapts `LlvmBuilder` (NOT `SemIR`!) to ARM64/x86_64/RISC-V64, **throwing away `SemIR`'s proven bounds/overflow/DMP/CT flags**!
   - `compiler/tpde/wasm32*.al` (`1,684` LOC) walks `AstArena` directly instead of adapting `SemIR`!
   - `compiler/emit/c11_*.al` (`3,122` LOC) walks `AstArena` directly instead of using `compiler/semir/emit_c11.al`!
   - **Consequence:** Every new language construct (closures, `@packed`, `Simd2<f64>`, `yield`, `sealed protocol`) must be lowered **4 times** across 4 unrelated codebases — guaranteeing subtle backend divergence bugs!
3. **Graph Fragmentation:**
   - Dominators & bitvector liveness live in `compiler/analyze/cfg.al` (`proven`, Cooper–Harvey–Kennedy, up to 4,096 blocks).
   - Kahn topo + Tarjan SCC live in `compiler/graph/scc.al` (`proven`).
   - Yet `compiler/semir/check_effects.al`, `compiler/verify/ownership.al`, `compiler/verify/checker_soundness.al`, and `compiler/emit/llvm_lower_expr.al` each maintain partial ad-hoc graphs or AST-walking approximations!

#### Target Architecture: `SemIR v2` + Explicit Shared Graph Suite + 4 Thin Backend Adapters

1. **Canonical `SemIR v2` (Zero-Alias, Dynamic Arena, Block-Parameter SSA):**
   - Retain the proven **16-byte hot `SemInst` layout** (`2 × u64` words) + parallel `originToks: Span<u32>` + `extraArgs: Span<u32>` side pool for ≥3-operand calls, block-parameter lists, and `opSwitch` jump tables.
   - **Remove the `128`-instruction ceiling:** parameterize all `SemIR` passes over caller-owned flat arenas (up to `65,535` insts/fn, `4,096` blocks/fn matching `CfgAnalysis`).
   - **Replace 2-arg `opPhi` with Cranelift-style Block Parameters** (`BlockHeader { inst_start, inst_cnt, param_start, param_cnt, term_inst }`) and **delete opcode aliases** (`opCondBranch`, `opBitOr`).
   - **Complete the minimal orthogonal opcode set (~48 opcodes total):** add `opStackSlot`, `opStackLoad`, `opStackStore`, `opStackAddr`, `opFadd`/`opFsub`/`opFmul`/`opFdiv`/`opFcmp`/`opFma`/`opFsqrt`, `opCallIndirect`, `opGep` (typed field/element address), `opBitcast`, `opTrap`, and unified `opSimd` (covering `Simd4<f32>`, `Simd2<f64>`, `Simd16<u8>`).
   - **First-class Proof & Effect Annotations on Every Function & Inst:** Carry `SemIR`'s 16-bit proof flags (`flagOverflowProven`, `flagBoundsProven`, `flagDmpSafe`, `flagCtMasked`, `nuw`, `nsw`, `exact`, `notrap`, `readonly`) directly into every backend adapter so **LLVM, TPDE, Wasm32, and C11 all reap Proof-Carrying Optimization (PCO) automatically**!

2. **Explicit, Reusable Graph Suite (`compiler/graph/` + `compiler/analyze/`):**
   Every compiler pass queries **five canonical CSR graphs** built once from `HirArena` / `SemIR v2`:
   - **`ModuleDepGraph` (`compiler/graph/scc.al`):** File/module CSR DAG + incremental content hashes (`SemHash` 128-bit) for red-green caching.
   - **`CallGraph` (`compiler/graph/callgraph.al`):** Function-level CSR call graph + Tarjan SCC powering `SemEffectCheck` (`no_alloc`, `no_recursion`, `io<Cap>`, `constant_time`), dead-code elimination (`deadwood`), and inlining.
   - **`CfgDomGraph` (`compiler/analyze/cfg.al`):** Basic-block CSR CFG + Cooper–Harvey–Kennedy `idom` dominator tree + loop-nest tree + natural loop headers.
   - **`DataflowGraph` (`compiler/analyze/cfg.al` + `compiler/semir/check_ownership.al`):** Bitvector liveness, linear/RAII ownership & move-state analysis, and `arcleak` handle obligations — **retiring the duplicated AST-walking `compiler/verify/ownership.al`!**
   - **`AegraphOpt` (`compiler/semir/opt_aegraph.al`, optional `-O2`/`-O3`):** Cranelift-style acyclic e-graph over pure `SemIR v2` ops + dominator-tree scoped elaboration (subsuming GVN, LICM, constant folding, algebraic strength reduction, and load-to-store forwarding in one verifiable pass).

3. **Four Thin Backend Adapters Consuming `SemIR v2` Directly (Zero AST Walking in `emit/` or `tpde/`):**
   - **Adapter 1 — `SemToLlvm`:** Emits LLVM C-API (or textual `.ll` for debugging) directly from `SemIR v2` (~3,500 LOC, retiring ~15,000+ LOC of duplicated `llvm_expr_*` / `llvm_ast_*` AST lowering!). Maps `SemIR` proof flags directly to `nuw`/`nsw`/`inbounds`/`!range`/`!invariant.load` and `llvm.assume`.
   - **Adapter 2 — `SemToTpde` (Following TPDE 2025 `arXiv:2505.22610`):** One thin `SemIR v2` adapter feeding **all four single-pass encoders**: `arm64.al`, `x86_64.al`, `riscv64.al`, **AND `wasm32.al`** (retiring `wasm32_agg`/`wasm32_ext` AST walkers and eliminating `LlvmBuilder` as a separate IR!).
   - **Adapter 3 — `SemToC11`:** Promote `compiler/semir/emit_c11.al` to the sole ISO C11 emitter (Wheeler DDC bootstrap & strict-C11 oracle), retiring the duplicated `compiler/emit/c11_*.al` (`3,122` LOC).
   - **Adapter 4 — `SemVerify`:** Runs Tier-0 (`AbstractBV`), Tier-1 (`Pentagon`), Tier-2 (`Octagon`), Tier-3 (SMT + LRAT UNSAT checker), IFC (`SemIfcCheck`), CT/DMP (`SemCtDmpAudit`), and Ownership (`SemOwnCheck`) on the **exact same `SemIR v2` IR** that codegen compiles — closing the "verify AST, compile a different IR" soundness gap forever!

---

### Perspective 3 — Formal Proof, Differential & Fuzz Coverage Audit

#### Literature & Production SOTA
- **Alive2 (Lopes et al., PLDI 2021, `https://github.com/AliveToolkit/alive2`):** SMT-backed translation validation (`alive-tv`) checking UB-precise refinement between pre- and post-optimization IR; caught dozens of silent miscompilations in LLVM `InstCombine` and GVN.
- **Csmith (Yang, Chen, Eide, Regehr, PLDI 2011, `https://github.com/csmith-project/csmith`):** UB-free random program generator + differential execution oracle across compilers/opt-levels; uncovered 325+ previously unknown bugs in GCC and LLVM.
- **Cranelift `fuzzgen` (`valid_for_target`):** Generates random valid SSA functions directly in IR form and differentially tests interpreter vs native x86_64/AArch64/RISC-V64 codegen (`https://github.com/bytecodealliance/wasmtime/blob/main/cranelift/docs/ir.md`).
- **EMI — Equivalence Modulo Inputs (Le, Afshari, Su, PLDI 2014):** Mutates dead/unexecuted branches of existing real test programs under fixed inputs; any output divergence immediately exposes an optimizer or codegen miscompilation without needing a full UB-free generator.

#### Live Audit of `al`'s Existing Verification & Testing Suites

`al` already possesses an unusually strong oracle harness in `scripts/` (9 dedicated suites, `2,897` LOC):

| Existing Oracle Script | LOC | What It Covers Today | Remaining Gap |
|---|---:|---|---|
| `scripts/test_c11_diff.sh` | 198 | Differential LLVM `-O2` vs ISO C11 | Fixed small corpus; does not include TPDE native or Wasm32 |
| `scripts/test_opt_diff.sh` | 455 | Differential `-O0` vs `-O3` (`captures(none)`, traps, alias) | Hand-written cases only; no EMI mutation or random generator |
| `scripts/test_formal_diff.sh` | 218 | `std/formal/` solvers vs Z3 differential oracle | Covers solver libraries, not compiler `SemIR` lowering |
| `scripts/test_proof_differential.sh` | 586 | Proof checker & SMT oracle differential suite | Does not validate `SemIR -> SemIR` optimization rewrites |
| `scripts/test_verifier_soundness_fuzz.sh` | 366 | 3-way verifier soundness & backend equivalence | Bounded template corpus; misses parser/synth/C-API edge cases |
| `scripts/test_cert_corrupt_fuzz.sh` | 439 | Adversarial certificate-corruption fuzzer | Covers `.alcert`/LRAT only |
| `scripts/test_multiarch_exec.sh` | 576 | Live execution across host + QEMU/Rosetta/Wasm32 | Small fixed smoke programs; no randomized cross-backend fuzzing |
| `scripts/test_certified_tv.sh` | 149 | CompCert-style translation validation checks | Does not run on all compiler passes or `AegraphOpt` |
| `scripts/test_inc_cache_soundness.sh` | 210 | Incremental build cache soundness | Needs red-green `HirArena`/`SemHash` invalidation fuzzing |

#### Complete Audit of All `48` Zero-Direct-Test Compiler Files (`14.9%` of Non-Test Codebase)

Every single file below currently has **0 inline `test "..."` blocks AND 0 direct imports from `compiler/tests/`**:

| Subsystem | Count | Exact Zero-Direct-Test Files (Sorted by LOC) | Risk Tier |
|---|---:|---|---|
| `driver` | 21 | `al_capi_rt.al` (499), `al_capi_rt_core.al` (499), `al_capi_simd2.al` (499), `al_capi_decl.al` (498), `al_capi_neon.al` (498), `al_capi_ops.al` (497), `al_llvm_dit.al` (496), `al_capi_rt_buf.al` (493), `al_emit_llvm.al` (492), `al_capi_names.al` (489), `al_cli.al` (485), `al_capi_rt_interp.al` (479), `al_capi_simd.al` (478), `al_diag.al` (473), `al_capi_objc.al` (410), `al_analyze.al` (385), `al_script_meta.al` (205), `al_diag_emit.al` (192), `al_capi_rt_bench.al` (188), `al_doctor.al` (130), `al_capi_core.al` (83) | **CRITICAL** (`al_llvm_dit`, `al_capi_simd*`, `al_capi_ops`) — *largely eliminated when `SemToLlvm` replaces C-API sprawl!* |
| `emit` | 14 | `llvm_expr_emit2.al` (498), `llvm_expr_p2.al` (498), `llvm_str_ops.al` (498), `llvm_lower_expr.al` (497), `llvm_expr_p5.al` (495), `llvm_expr_p1.al` (494), `llvm_ast_stmt.al` (477), `llvm_ast_assign.al` (473), `codable_synth_json.al` (446), `codable_synth_wire.al` (393), `llvm_text_opt.al` (371), `c11_raii.al` (226), `llvm_obj_render.al` (152), `llvm_ast.al` (19) | **CRITICAL** (`llvm_text_opt`, `llvm_lower_expr`, `c11_raii`) — *mostly retired by `SemIR v2`!* |
| `verify` | 4 | `ownership.al` (497), `checker_soundness.al` (496), `ergo_soundness.al` (413), `switch_exhaust.al` (400) | **P0 SOUNDNESS RISK** — core soundness checkers with 0 direct unit tests! |
| `sema` | 4 | `symbols_overload.al` (493), `symbols_index.al` (476), `symbols_defaults.al` (471), `symbols_meta.al` (416) | **P0** — overload resolution & default-arg binding have 0 direct unit tests! |
| `ast` | 3 | `parse_mod_members.al` (498), `parse_expr.al` (484), `parse_stmt.al` (480) | **P0** — core expression/statement/member parsers lack direct unit/malformed-input tests! |
| `semir` | 1 | `lower_cfg.al` (488) | **P0** — CFG+SSA lowerer is the ONLY untested file in `compiler/semir/`! |
| `lint` | 1 | `al_style.al` (345) | P2 — style lint rules |

#### 5-Layer Coverage & Verification Hardening Architecture
1. **Layer 1 — Close P0 Unit & Contract Blind Spots Immediately:**
   - Add direct unit + adversarial negative tests for the **12 P0 structural files** (`verify/{ownership,checker_soundness,ergo_soundness,switch_exhaust}`, `sema/{symbols_overload,symbols_index,symbols_defaults,symbols_meta}`, `ast/{parse_expr,parse_stmt,parse_mod_members}`, `semir/lower_cfg`).
   - Raise `ensures` postcondition coverage on **invariants that matter** (don't write vacuous specs):
     - `ast/`: parser progress (`pos_out >= pos_in`) & arena bounds (`node_id < ast.count / 4`).
     - `semir/`: SSA dominance, type preservation, block-parameter arity equality, CFG well-formedness (`SemIrVerifier` — checked after *every* pass in debug/CI!).
     - `tpde/`: exact bit-width encoding `ensures` for ARM64 (`32-bit` fixed instruction masks), RISC-V64, x86_64, and Wasm32 LEB128 encoders (`tpde/` currently has `287` `spec{}` but **`0` `ensures`!**).
2. **Layer 2 — Mandatory `SemIR` Structural Verifier (Cranelift/LLVM `verifyFunction` Discipline):**
   - Run an O(N) `SemIrVerifier` after HIR→SemIR lowering and after *every* optimization pass: every SSA def dominates all uses, every branch supplies exact block-parameter count & `TypeID`s, every block ends in a terminator, every `no_alloc`/`constant_time` callee satisfies the effect lattice, and no `flagOverflowProven`/`flagBoundsProven` bit exists without a recorded proof provenance tag.
3. **Layer 3 — 4-Way Differential Execution Oracle (`al-smith` + `SemIR fuzzgen`):**
   - **Frontend-to-Backend `al-smith` (~400 LOC pure `al`):** Generates deterministic seeded, guaranteed-terminating, UB-free `al` programs (arithmetic, wrapping ops, `Span` indexing, structs, enums, `switch`, loops, closures, `Simd4<f32>`/`Simd2<f64>`, `throws`/`try`) and executes them across **all 4 backends + opt levels**:
     `LLVM -O0` ≡ `LLVM -O3` ≡ `ISO C11 (clang -O2)` ≡ `TPDE Native` ≡ `TPDE Wasm32 (bun/wasmtime)`.
   - **Mid-End `SemIR fuzzgen` (~300 LOC):** Generates random valid `SemIR v2` functions (Cranelift `fuzzgen` style) and checks a simple reference **`SemIR` interpreter** against `SemToLlvm`, `SemToTpde`, `SemToWasm32`, and `SemToC11`.
4. **Layer 4 — EMI (Equivalence Modulo Inputs) & Parser Mutation Fuzzing:**
   - Profile existing `compiler/tests/*.al` inputs, randomly mutate dead branches (`if (false_runtime_cond) { ... }`), and verify identical outputs across `-O0`/`-O3` and all backends.
   - Grammar/byte-mutation fuzzing of `lexer/` + `ast/` + `hir/` ensuring **zero crashes, zero hangs (bounded fuel), zero out-of-bounds panics** on arbitrary malformed `.al` inputs.
5. **Layer 5 — Alive2-Style SMT Translation Validation for `SemIR` Optimizations:**
   - Every pure algebraic rewrite in `AegraphOpt` and every PCO flag elimination (`flagOverflowProven` → `add nuw`) is verified off-line and in CI via `std/formal/` SMT bitvector refinement checking (extending `scripts/test_certified_tv.sh`), rejecting any rewrite that increases UB or alters observable behavior on any 64-bit input.

---

### Perspective 4 — Incremental Consolidation Roadmap (Waves 61–64)

No big-bang rewrites. Every wave leaves the compiler green, self-hosting (`stage0` + `stage1` + C11 Wheeler DDC), and strictly deletes replaced legacy code at the end of the wave.

| Wave | Theme | Concrete Deliverables & Deletions | Verification Gate |
|---|---|---|---|
| **Wave 61** | **P0 Blind-Spot Closure + `SemIR v2` Foundation** | 1. Add direct unit + adversarial tests for all 12 P0 zero-test files (`verify/` 4, `sema/` 4, `ast/` 3, `semir/lower_cfg.al`).<br>2. Lift `SemPipeline` `nInst <= 128` cap to dynamic arenas (`<= 65,535` insts).<br>3. Upgrade `SemIR` to **block-parameter SSA**, delete `SemOp` aliases (`opCondBranch`, `opBitOr`), add missing FP/stack-slot/indirect-call/SIMD opcodes + O(N) `SemIrVerifier`.<br>4. Add `ensures` encoding contracts to `tpde/{arm64,x86_64,riscv64,wasm32}.al`.<br>5. Ship **`al-smith` 4-way differential oracle** (`LLVM -O0/-O3` vs `C11` vs `TPDE Native` vs `TPDE Wasm32`). | 0 zero-test files in `ast`/`sema`/`verify`/`semir`; `al-smith` 1,000 seeds 100% green across 4 backends; `al verify` 0 errors. |
| **Wave 62** | **Typed `HirArena` + Retiring First 12 Pre-Parse Text Synthesizers** | 1. Introduce `compiler/hir/` (`HirArena` SoA + unified `TypeID` intern pool shared with `SemIR` + `DefId` side-table).<br>2. Migrate **Batch A** (`expr_sugar_synth`, `expr_op_synth`, `expr_capture_synth`, `result_builder_synth`, `dynamic_synth`) and **Batch B** (`packed_codec_synth`, `value_derive_synth`, `optionset_synth`, `property_wrapper_synth`, `observable_synth`, `codable_synth*`) from raw UTF-8 splicing to typed AST→HIR lowering.<br>3. **Delete those 12 `*_synth.al` files** (`~5,200` LOC removed; diagnostic spans now 100% exact).<br>4. Unify `CallGraph` + `CfgDomGraph` + `SemOwnCheck` and **delete duplicated `compiler/verify/ownership.al`**. | Zero span drift in diagnostics; `test_devtools_e2e.sh`, `test_c11_diff.sh`, `test_opt_diff.sh`, and `al-smith` 100% green. |
| **Wave 63** | **All 4 Backends on `SemIR v2` + Delete Legacy AST Walkers** | 1. Build `HirToSemIr` (single canonical lowerer for full `al` language).<br>2. Port **`SemToTpde`** (ARM64 + x86_64 + RISC-V64 + **Wasm32**) to consume `SemIR v2` directly; delete `wasm32_agg`/`wasm32_ext` AST walkers & `LlvmBuilder` dependency.<br>3. Promote **`SemToC11`** (`compiler/semir/emit_c11.al`) to full-language C11 backend; **delete `compiler/emit/c11_*.al` (`-3,122` LOC)**.<br>4. Port **`SemToLlvm`** (C-API + textual `.ll` emitter) to consume `SemIR v2` directly, forwarding all PCO proof flags; **delete `llvm_expr_*`/`llvm_ast_*`/`llvm_lower_expr` (`-12,000+` LOC)**. | 4-way `al-smith` + `test_multiarch_exec.sh` + Stage-0/Stage-1 Wheeler DDC bit-identical bootstrap; **net `~15,000` LOC deleted**; `AstKind.` confined strictly to `ast/` + `hir/`! |
| **Wave 64** | **Retire Remaining Synths + Verified `AegraphOpt` + EMI/TV Gate** | 1. Migrate **Batch C** (`existential_synth`, `ffi_export_synth`, `tls_synth`, `keypath_tls_synth`, `attr_synth`, token-tree macros) into AST→HIR; **delete `synth_core.al` and remaining text synthesizers** (`0` `SynthCore.push*` left in repo!).<br>2. Implement Cranelift-style **`AegraphOpt`** (pure-op acyclic e-graph + domtree scoped elaboration on `SemIR v2`) behind `-O2`/`-O3` with **SMT Translation Validation** (`test_certified_tv.sh`).<br>3. Add CI **EMI fuzzer** + **Parser/HIR mutation fuzzer** + zero-regression gate on `0`-direct-test files (`0%` across `compiler/`). | `0` `SynthCore.push*` calls; `0` zero-direct-test compiler files; TV-certified `AegraphOpt` beats baseline `-O2` compile/runtime; all 9+ oracle scripts green. |

**Projected Net Impact After Wave 64:**
- **Codebase size:** Net reduction of **`~22,000–28,000` LOC** in `compiler/` (deleting 21+ text synthesizers, duplicated AST-to-LLVM/C11/Wasm32 walkers, `LlvmBuilder`, and duplicate ownership/graph engines) while *increasing* language & backend parity.
- **`AstKind.` surface area:** Drops from **`109` files** down to **`~18` files** (strictly `compiler/ast/` + `compiler/hir/`).
- **Direct test coverage:** `48` zero-direct-test files → **`0`**.
- **Soundness:** One single verified `SemIR v2` is proved AND compiled by all 4 backends — eliminating IR-mismatch miscompilations structurally.

---

## Primary References

1. **V8 Turboshaft (2025):** Darius Mercadier, *"Land ahoy: leaving the Sea of Nodes"*, V8 Engineering Blog, March 25, 2025. `https://v8.dev/blog/leaving-the-sea-of-nodes`
2. **Sea of Nodes (1995):** Cliff Click & Michael Paleczny, *"A Simple Graph-Based Intermediate Representation"*, ACM SIGPLAN IR '95, pp. 35–49. `https://doi.org/10.1145/202529.202534`
3. **Cranelift CLIF Reference:** Bytecode Alliance Wasmtime, *"Cranelift IR Reference"* (Block-parameter SSA, explicit stack slots, signature effect sets, `fuzzgen` target validity). `https://github.com/bytecodealliance/wasmtime/blob/main/cranelift/docs/ir.md`
4. **Cranelift Acyclic E-Graphs RFC:** Chris Fallin et al., *"Cranelift: Using E-Graphs for Verified, Cooperating Middle-End Optimizations"*, Bytecode Alliance Accepted RFC. `https://github.com/bytecodealliance/rfcs/blob/main/accepted/cranelift-egraph.md`
5. **egg (POPL 2021):** Max Willsey et al., *"egg: Fast and Extensible Equality Saturation"*, Proc. ACM Program. Lang. (POPL 2021), `arXiv:2004.03082`. `https://arxiv.org/abs/2004.03082` · `https://doi.org/10.1145/3434304`
6. **egglog (PLDI 2023):** Yihong Zhang et al., *"Better Together: Unifying Datalog and Equality Saturation"*, PLDI 2023, `arXiv:2304.04332`. `https://arxiv.org/abs/2304.04332`
7. **RVSDG (ACM TACO 2020):** Nico Reissmann, Jan Christian Meyer, Helge Bahmann, Magnus Själander, *"RVSDG: An Intermediate Representation for Optimizing Compilers"*, ACM TACO 2020, `arXiv:1912.05036`. `https://arxiv.org/abs/1912.05036` · `https://doi.org/10.1145/3391902`
8. **TPDE (2025):** Tobias Schwarz, Tobias Kamm, Alexis Engelke (TUM), *"TPDE: A Fast Adaptable Compiler Back-End Framework"*, May 2025, `arXiv:2505.22610`. `https://arxiv.org/abs/2505.22610`
9. **Alive2 (PLDI 2021):** Nuno P. Lopes, Juneyoung Lee, Chung-Kil Hur, Zhengyang Liu, John Regehr, *"Alive2: Bounded Translation Validation for LLVM"*, PLDI 2021. `https://github.com/AliveToolkit/alive2/blob/master/README.md`
10. **Csmith (PLDI 2011):** Xuejun Yang, Yang Chen, Eric Eide, John Regehr, *"Finding and Understanding Bugs in C Compilers"*, PLDI 2011. `https://github.com/csmith-project/csmith/blob/main/README.md`

---

## Decision-Grade Questions for Lock-In

Before starting Wave 61 implementation, please confirm these **5 architectural decisions**:

1. **Q1 — `SemIR v2` SSA Form (`Block Parameters` vs `Phi`):** Confirm replacing `SemOp.opPhi` (currently 2-arg only) with Cranelift/Swift-SIL-style **typed basic-block parameters** (zero phi-dominance bugs, clean `SemToTpde` / `SemToWasm32` / `SemToLlvm` lowering) and deleting opcode aliases (`opCondBranch`, `opBitOr`)?
2. **Q2 — Pre-Parse Text Synthesizers (`Full Deletion` vs `Macro-Only Text Escape Hatch`):** Confirm retiring *all* 21+ internal `*_synth.al` text rewriters into typed `AST -> HIR` desugaring (Waves 62 & 64), keeping `al expand` as a pretty-printer over `HirArena` rather than a raw UTF-8 splicer? (For user `#macro` / proc-macros, should they operate on structured token/AST trees rather than raw strings?)
3. **Q3 — `SemIR v2` Middle-End Optimizer (`AegraphOpt` vs `Minimal PCO + LLVM`):** Should `SemIR v2` adopt Cranelift-style **acyclic e-graphs (`AegraphOpt`)** with SMT translation validation (so even **zero-LLVM TPDE & Wasm32** builds get GVN/LICM/algebraic opts!), OR keep `SemIR v2` minimal (PCO proof flags + DCE/const-fold only) and delegate heavy optimization exclusively to LLVM `-O3`?
4. **Q4 — `al-smith` Differential Oracle Scope in CI:** Should the Wave 61 4-way differential fuzzer (`LLVM -O0/-O3` vs `C11` vs `TPDE Native` vs `TPDE Wasm32`) run a fast **100-seed deterministic PR gate** (< 15s) plus a **10,000-seed nightly + EMI fuzz job**?
5. **Q5 — `verify/` Contract Floor Policy:** Once `SemIR v2` is the sole lowered IR, should CI enforce a **zero-direct-test ratchet (`0` untested files in `compiler/`)** and require `ensures` postconditions on all `tcb/`, `semir/`, `tpde/` encoders, and `analyze/` graph passes?
