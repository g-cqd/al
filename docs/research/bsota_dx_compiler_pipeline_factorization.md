# Beyond-SOTA (`4p-bSOTA-25`) Research Study: Whole-Compiler Architecture Consolidation, Pipeline Factorization & Duplication Elimination (`compiler/` + `std/compiler/` + `std/formal/`)

**Date:** 2026-04-18  
**Author:** `thread-18` (Compiler Architecture, IR Factorization & Language Semantics)  
**Baseline Audited:** `al` `main` (`HEAD = 20370290`) — `compiler/` (`408` files, `118,781` LOC), `std/compiler/` (`21` files, `6,468` LOC), `std/formal/` (`55` files, `15,588` LOC) = **`140,837` LOC total**  
**Scope:** Designing the exact consolidation & factorization waves needed **before** landing the `BSOTA-19..23` language/verification features (`seam mod`, `yield`/`yield mut`, `effects(f)`/`&any P`/fusion, `packed(be|le)`/`@export("wit")`, `proves equiv`/`Faial`), while preserving C11-seed DDC trust (`seed/al_seed.c.gz`, `verify_ddc.sh`), `<= 500` LOC/file, `CC <= 12`, `proven mod`, and `< 90 ms` interactive `al check`/`al verify`.  
**Mode:** Strictly read-only research & architecture blueprint (zero `.al`/`.sh`/`.yml` code modified).

---

## Executive Summary

An exhaustive empirical audit of `al` at `HEAD = 20370290` reveals that `al`'s rapid, successful push to self-hosting, formal verification, and multi-target codegen has accumulated **six major structural duplications** totaling **`~14,000–18,500` LOC of parallel, shadowed, or dead-on-production compiler code** across `compiler/` and `std/compiler/`:

1. **Two parallel TPDE machine-code backends (`4,693` LOC):** `std/compiler/tpde_*.al` (`7` files, `2,538` LOC) duplicates `compiler/tpde/*.al` (`7` files, `2,155` LOC) instruction-for-instruction — yet **ZERO files in `compiler/` import `al.std.compiler.*`**, and **ZERO external callers use `std/compiler/tpde_*`**.
2. **THREE independent AST-to-Backend lowering pipelines + TWO LLVM emitters (`29,810` LOC combined):**
   - `compiler/emit/llvm_*` (`47` files, `18,120` LOC) lowers **AST directly** into `LlvmBuilder` binary opcodes, consumed by **both** direct `libLLVM` C-API (`al_capi_*.al`, `15` files, `6,329` LOC) **and** a parallel textual `.ll` renderer (`llvm_render*`/`llvm_obj_render`/`llvm_rt_*`, `5` files, `1,983` LOC).
   - `compiler/emit/c11_*` (`8` files, `3,121` LOC) lowers **AST directly** to C11 text (`seed/al_seed.c.gz` bootstrap + `test_c11_diff.sh`).
   - `compiler/semir/` (`28` files, `8,569` LOC) lowers **AST a third time** (`lower_{ast,cfg,expr}.al`, `1,217` LOC) for verification (`verify_octagon`, `verify_tnum`, `verify_lrat`, `check_effects`, `check_ifc`, `emit_ct_audit`), and also contains a **third copy** of LLVM + C11 emitters (`emit_{llvm,llvm_op,llvm_text,c11}.al`, `1,293` LOC) that never emit production binaries!
   - Across `compiler/`, **`98` distinct files** directly match on `AstKind.*` (`40` in `emit/`, `34` in `verify/`, `10` in `ast/`, `5` in `sema/`, `5` in `driver/`, `2` in `tests/`, `1` in `semir/`, `1` in `checker/`).
3. **16 pre-parse text-synthesis rewriters (`6,817` LOC):** `compiler/emit/*_synth.al` (`5,148` LOC) + `macro_expand`/`macro_reflect`/`synth_core` + `al_derive.al` emit raw `.al` text via `SynthCore.pushBytes` before parsing — creating fragile source-offset drift for LSP/diagnostics and blocking clean `BSOTA-21` `&any P` / `BSOTA-22` `packed struct` / `@export("wit")` lowering.
4. **Dual Checkers & Split Verification (`compiler/checker/` vs. `compiler/verify/` vs. `compiler/semir/`):** Legacy Stage-1 token-stream scanner `compiler/checker/check.al` (`328` LOC, still hardcoding obsolete linear names `"Arena"` and `"Socket"`) coexists alongside `compiler/verify/checker*.al` (`1,079` LOC) and `compiler/semir/` (`check_ownership`, `check_ifc`, `check_effects`), duplicating ownership, IFC, and effect checks across AST walkers and `SemIR`.
5. **Dual Formal TCB Kernels (`compiler/tcb/` `1,471` LOC vs. `std/formal/` `15,588` LOC):** Six formal proof kernels (`verdict`, `checked_math`, `farkas`, `diff_graph`/`diff_replay`, `rup`, `sat`/`cdcl`) plus `LRAT` (`semir/verify_lrat.al` `372`L vs `std/formal/lrat.al` `409`L) exist as diverging parallel implementations.
6. **Severe `<= 500`-LOC Horizontal Splitting & Micro-Duplication:** **`87` of `302` non-test compiler files (`28.8%`)** sit at `480–500` LOC (`71` files at `490–500` LOC!), forcing artificial horizontal splits (`llvm_expr_p1..p5`, `al_capi_simd`/`simd2`, `al_capi_rt*`) and **21 separate private copies** of FNV-1a token hashing (`hashIdentTok`/`hashTok`/`fnvHashRange`).

**Core Architectural Conclusion:**  
If `al` implements `BSOTA-19..23` (`seam`, `yield`/`yield mut`, `effects(f)`, `&any P`, `packed(be|le)`, `@export("wit")`, `proves equiv`/`Faial`) on top of today's 3-way AST-lowering architecture, **every single feature will be coded 3–4×** across `emit/llvm_*`, `emit/c11_*`, `semir/lower_*`, `verify/*`, and `*_synth.al` — pushing `compiler/` past `150 KLOC` and causing guaranteed semantic drift between LLVM, C11-seed, TPDE, and `FormalSAT`.

Executing a **5-Wave Factorization & Consolidation Plan** *first* — deleting dead/parallel duplication (`~5,800–8,200` LOC removed immediately in Waves F1–F3) and promoting `AL-MIR` (`SemIR`) to the **single canonical typed CFG IR** feeding `{LLVM C-API, C11 Seed, TPDE Native, FormalSAT/Faial}` (Waves F4–F5) — yields a net **`~7,500–13,500` LOC reduction** and gives **every `BSOTA-19..23` feature ONE authoritative implementation site**.

---

## Pass 1 — Primary External Literature & Production Compiler Architectures

All primary technical guides, compiler source files, and peer-reviewed papers below were fetched and verified directly during this study.

### 1.1 `rustc`: Multi-Stage IR (`AST -> HIR -> THIR -> MIR -> LLVM`) & Demand-Driven Queries
- **Primary Citations:**
  - Rust Compiler Development Guide, *"Overview of the compiler"* ([overview.html](https://rustc-dev-guide.rust-lang.org/overview.html)) and *"The MIR (Mid-level IR)"* ([mir/index.html](https://rustc-dev-guide.rust-lang.org/mir/index.html)).
- **Key Architectural Lessons for `al`:**
  - **Radical desugaring once, before analysis AND codegen:** `rustc` desugars syntax sugar (`for`, `async`, `?`, closures, method calls) *once* (`AST -> HIR -> THIR -> MIR`). Neither the borrow checker (`rustc_borrowck`), constant evaluator (`Miri`), optimizer (`rustc_mir_transform`), nor any backend (`LLVM`, `Cranelift`, `GCC`) ever touches raw AST!
  - **CFG + Places + Projections (`Place` + `ProjectionElem`):** MIR separates memory locations (`Place`) from computations (`Rvalue`), making ownership/borrow checking, `StorageLive`/`StorageDead` stack coloring, and `yield`/`yield mut` projections (`BSOTA-20`) uniform and backend-agnostic.
  - **Interned `TyCtxt` + On-Demand Queries:** Types and constants (`ty::Ty`, `ty::ValTree`) are arena-interned IDs compared in `O(1)`, and analyses pull results via memoized queries instead of ad-hoc sequential table mutations.

### 1.2 Swift SIL: Raw -> Canonical SIL & Ownership SSA (OSSA)
- **Primary Citation:**
  - Apple / Swift Compiler Specification, *"Swift Intermediate Language (SIL)"* ([docs/SIL/SIL.md](https://raw.githubusercontent.com/swiftlang/swift/main/docs/SIL/SIL.md)).
- **Key Architectural Lessons for `al`:**
  - **Two-stage canonicalization (`Raw SIL -> Canonical SIL`):** `SILGen` lowers AST into *Raw SIL*; mandatory diagnostic/canonicalization passes run *always* (even at `-O0`) to verify definite initialization, returns, and ownership, producing *Canonical SIL* — the **sole input** to optimization and `IRGen`.
  - **Ownership SSA (OSSA) + Explicit Effects & Witness Tables in IR:** SIL attaches ownership (`@owned`, `@guaranteed`, `begin_borrow`/`end_borrow`), function effects (`[global: allocate, read, write]`), and protocol witness tables (`sil_witness_table`) directly onto the IR. This eliminates duplicate AST-level effect/ownership/existential walkers — directly inspiring how `al`'s `SemIR` should unify `verify/` + `emit/existential_synth.al` (`BSOTA-21`)!
  - **Formal vs. Lowered Types:** SIL cleanly separates user-facing canonical types from lowered ABI types (`$T` loadable vs. `$*T` address-only), preventing ABI lowering details from leaking back into type checking.

### 1.3 Zig: `AST -> ZIR -> AIR -> MIR` + Central `InternPool` & `Air.Legalize`
- **Primary Citations:**
  - Zig Compiler Source Specifications: *"Zig Intermediate Representation (`Zir.zig`)"* ([lib/std/zig/Zir.zig](https://raw.githubusercontent.com/ziglang/zig/master/lib/std/zig/Zir.zig)) and *"Analyzed Intermediate Representation (`Air.zig`)"* ([src/Air.zig](https://raw.githubusercontent.com/ziglang/zig/master/src/Air.zig)).
- **Key Architectural Lessons for `al`:**
  - **Zero-AST-Retention Boundary (`ZIR`):** Once `AstGen` emits `ZIR` (packed `MultiArrayList(Inst)` + `extra: []u32` + `string_bytes`), **nothing downstream ever touches tokens, AST, or source bytes** (except error reporting). Notice how closely Zig's `MultiArrayList` + `extra: []u32` mirrors `al`'s own flat SoA `AstArena` and `SemIR` — except `al` currently leaks `src`/`tokens`/`ast`/`extra` all the way down into 40 `emit/` files and 34 `verify/` files!
  - **Per-function Typed `AIR` + `Air.Legalize`:** `Sema` produces one typed `Air` per function referencing a central `InternPool`. Target-independent legalizations (`Air.Legalize`: scalarizing unsupported vectors, soft-float calls, overflow traps) run **once on `AIR`**, so `LLVM`, `C`, `x86_64`, `aarch64`, and `wasm` backends stay tiny and semantically identical!

### 1.4 MLIR: Progressive Lowering Across Abstraction Levels
- **Primary Citation:**
  - Chris Lattner, Mehdi Amini, Uday Bondhugula, Albert Cohen, Andy Davis, Jacques Pienaar, River Riddle, Tatiana Shpeisman, Nicolas Vasilache, Oleksandr Zinenko, *"MLIR: A Compiler Infrastructure for the End of Moore's Law"*, **CGO 2021** / `arXiv:2002.11054` ([abstract](https://arxiv.org/abs/2002.11054)).
- **Key Architectural Lessons for `al`:**
  - **Eliminate the "High-Level AST -> Low-Level LLVM Cliff":** Jumping straight from AST to LLVM IR (what `al`'s `emit/llvm_*` currently does across 18.1 KLOC!) destroys high-level semantic invariants (`packed(be|le)` bit offsets, `seam` ABI boundaries, `yield` borrow scopes, `effects`, GPU barrier structure for `Faial`, SIMD-vs-scalar equivalence proofs). Progressive lowering (`AST -> Canonical SemIR -> Lowered Machine/LLVM/C11`) lets each analysis run at the exact abstraction level where its invariants are explicit and cheap to check.

### 1.5 Salsa & Adapton: Demand-Driven Incremental Query Engines
- **Primary Citations:**
  - Salsa Framework Documentation, *"Salsa Overview & Red-Green Algorithm"* ([salsa-rs.github.io/salsa/overview.html](https://salsa-rs.github.io/salsa/overview.html)).
  - Matthew A. Hammer, Yit Phang Khoo, Michael Hicks, Jeffrey S. Foster, *"Adapton: Composable, Demand-Driven Incremental Computation"*, **PLDI 2014**; and Matthew A. Hammer et al., *"Incremental Computation with Names"*, **OOPSLA 2015** / `arXiv:1503.07792` ([Adapton project page](https://plum-umd.github.io/adapton/)).
- **Key Architectural Lessons for `al`:**
  - **Early-Cutoff Red-Green Validation (`H_iface` vs. `H_body`):** Separating *tracked inputs* (source files) from *derived queries* (`parse`, `iface_summary`, `body_semir`, `verify_verdict`, `codegen_obj`) with **identity vs. tracked fields** means editing a function body re-hashes `H_body` without invalidating `H_iface` — avoiding downstream cascade across all importing modules. `al` already has the raw pieces (`SemHash` 128-bit digests, `DriverLspExt` `H_iface`/`H_body`, `AlCache` SHA-256 sidecars, `AlPipelineCache`), but they are scattered across 4 separate driver modules rather than unified behind one per-module query table!

---

## Pass 2 — Whole-Compiler Empirical Audit (`HEAD = 20370290`)

### 2.1 Complete Inventory of `compiler/`, `std/compiler/`, and `std/formal/`

Measured directly via `find` + `wc -l` at `HEAD = 20370290`:

| Directory / Subsystem | Files | LOC | Share of `compiler/` | Primary Role & Health Verdict |
| :--- | ---: | ---: | ---: | :--- |
| `compiler/emit/` | 80 | 30,800 | 25.9% | **Split 3 ways:** `llvm_*` (47f, `18,120`L) + `c11_*` (8f, `3,121`L) + pre-parse `*_synth`/bindgen/macros (25f, `9,559`L) |
| `compiler/driver/` | 58 | 24,937 | 21.0% | `al_capi_*` (15f, `6,329`L), `al_llvm*` (5f, `2,475`L), CLI/LSP/cache/par/derive/tools (38f, `16,133`L) |
| `compiler/verify/` | 60 | 20,497 | 17.3% | Ownership (`2,264`L), specs/invariants/axioms, effects/caps, CT, switch, actors, `checker*.al` (`1,079`L) |
| `compiler/tests/` | 106 | 8,605 | 7.2% | Compiler integration & regression test suite (healthy) |
| `compiler/semir/` | 28 | 8,569 | 7.2% | Canonical `AL-MIR` (`SemIR`) lowering (`1,217`L), analyses (`4,851`L), **unused** LLVM/C11 emitters (`1,293`L) |
| `compiler/lint/` | 16 | 6,024 | 5.1% | Lint rules + auto-fixers (imports legacy `compiler.checker.check`) |
| `compiler/sema/` | 14 | 4,678 | 3.9% | Symbol tables, `SemaLayout`, protocols, `intrinsic_registry`, `target_mask`, `symbols_target` |
| `compiler/ast/` | 11 | 4,352 | 3.7% | Flat SoA `AstArena` + recursive-descent parser (clean, compact) |
| `compiler/pkg/` | 7 | 2,432 | 2.0% | Package manifest, lockfile, `.alcert` bundle (clean) |
| `compiler/tpde/` | 7 | 2,155 | 1.8% | Production TPDE backend (`arm64`, `x86_64`, `riscv64`, `jit`, `macho`, `seam`, `driver`) |
| `compiler/tcb/` | 8 | 1,471 | 1.2% | C11-seed-safe zero-alloc formal proof TCB kernels (`sat`, `rup`, `tnum`, `farkas`, `diff_replay`, `al_cert`) |
| `compiler/lexer/` + `parser/` | 4 | 1,396 | 1.2% | Lexer + token cursor (clean, fast) |
| `compiler/analyze/` | 3 | 1,020 | 0.9% | Clone detection & static metrics |
| `compiler/checker/` | 2 | 822 | 0.7% | **Misplaced split:** legacy `check.al` (`328`L) + modern `target_prop.al` (`495`L, belongs in `sema/`) |
| `compiler/graph/` + `crypto/` + `abi/` | 4 | 1,023 | 0.9% | Import graph/SCC, SHA-256, ABI wire constants (clean) |
| **TOTAL `compiler/`** | **408** | **118,781** | **100.0%** | **87 of 302 non-test files (`28.8%`) sit at `480–500` LOC!** |
| `std/compiler/` | 21 | 6,468 | *(stdlib)* | **7 `tpde_*` files (`2,538`L) duplicate `compiler/tpde/` with 0 prod callers**; plus `wasm_emit`, `metal_emit`, `egraph`, `pco_lower`, `proof_opt` |
| `std/formal/` | 55 | 15,588 | *(stdlib)* | Full CDCL/SMT/IC3/LRAT/RUP/Farkas/Octagon library — **duplicates 7 kernels in `compiler/tcb/` + `semir/verify_lrat.al`** |

### 2.2 Exact Measured Duplication & Overlap Map (All 6 Structural Fault Lines)

#### Fault Line 1: `std/compiler/tpde_*` (`2,538` LOC) vs. `compiler/tpde/*` (`2,155` LOC)
- **Exact Overlap:** Both independently implement ARM64 encoders (`TpdeArm64` vs `TpdeArm64Enc`: `emitAddSub`, `emitAlu64`, `emitMulh`, `emitNeonLdSt1`, `emitNeonOp`, `emitAtomicLdSt`, `emitLseRmw64`, `emitMsrDit`, `emitRet`, `emitBranchPlaceholder`, `patchBranch`), x86-64 encoders (`TpdeX8664` vs `TpdeX64Enc`), Mach-O builders (`tpde_macho_exec.al` `449`L + `tpde_obj.al` `409`L vs `compiler/tpde/macho.al` `195`L), `MAP_JIT` trampolines (`tpde_jit.al` `334`L vs `compiler/tpde/jit.al` `162`L), and hot-patch seam tables (`SeamTable` in `std/compiler/tpde_arm64.al:208` vs `TpdeSeam` in `compiler/tpde/seam.al` `327`L).
- **Exact Import Census:**
  - `compiler/` imports `al.std.compiler.*`: **`0` occurrences**.
  - `std/` + `examples/` imports of `std/compiler/tpde_*` outside `std/compiler/` itself: **`0` direct callers** (only `std/compiler/pco_lower.al` references `tpde_arm64`/`tpde_x86_64`, and `examples/frontier_perf_demo.al` imports `pco_lower` + `proof_opt`).
- **Actionable Savings:** Consolidate into ONE canonical `compiler/tpde/` encoder/emitter (or delete the shadowed `std/compiler/tpde_*` duplicates, pointing `pco_lower` at a single shared ISA table): **saves `~2,100–2,538` LOC** and removes the #1 source of encoder drift for `BSOTA-19` (`seam mod` / `al dev --hot`).

#### Fault Line 2: 3-Way AST-to-Backend Split + Dual LLVM Emitters (`29,810` LOC)
- **Measured Footprint:**
  1. `compiler/emit/llvm_*` (`47` files, **`18,120` LOC**): directly walks `AstArena` -> emits binary `LlvmBuilder` opcode buffer (`ir: Span<u64>`).
     - **Emitter 1a (Production):** `compiler/driver/al_capi_*.al` (`15` files, **`6,329` LOC**) translates `ir: Span<u64>` directly to `libLLVM.dylib` C-API calls (`LLVMBuild*`).
     - **Emitter 1b (Textual `.ll`):** `compiler/emit/llvm_render.al` (`482`L) + `llvm_render_names.al` (`403`L) + `llvm_obj_render.al` (`499`L) + `llvm_rt_hdr.al` (`495`L) + `llvm_rt_neon.al` (`104`L) = **`1,983` LOC** — emits textual LLVM IR strings from the *same* `LlvmBuilder` opcodes, imported only by `al1_driver`, `llvm_ast*`, and `t_llvm_emit_suite`! Note: `libLLVM` C-API already provides `LLVMPrintModuleToString` in **1 FFI call**!
  2. `compiler/emit/c11_*` (`8` files, **`3,121` LOC**): directly walks `AstArena` -> emits C11 source text for `seed/al_seed.c.gz` (`758 KB`) and `scripts/test_c11_diff.sh`. Note: `c11_buf.al` (`358` LOC) is actually a generic byte-buffer builder imported by **8 `llvm_*` files** and `compiler/graph/imports.al` — misnamed and misplaced inside `c11_*`!
  3. `compiler/semir/` (`28` files, **`8,569` LOC**): directly walks `AstArena` a *third* time (`lower_ast.al` `272`L + `lower_cfg.al` `488`L + `lower_expr.al` `457`L = `1,217` LOC), runs all modern formal passes (`verify_octagon`, `verify_tnum`, `verify_pentagon`, `verify_lrat`, `check_effects`, `check_ifc`, `check_ownership`, `emit_ct_audit`), AND includes **4 prototype emitters** (`emit_llvm.al` `462`L + `emit_llvm_op.al` `302`L + `emit_llvm_text.al` `205`L + `emit_c11.al` `324`L = **`1,293` LOC**) that are only invoked inside `SemPipeline.runOnWords` and `emit_tests.al`!
- **Root-Cause Metric:** **`98` files** in `compiler/` directly inspect `AstKind.*` (`40` in `emit/`, `34` in `verify/`), and **`71` non-test files** sit at `490–500` LOC (e.g., `llvm_expr_p1.al` `494`L, `p2` `498`L, `p3` `479`L, `p4` `491`L, `p5` `498`L, `llvm_lower_expr` `497`L, `llvm_lower_call` `499`L, `llvm_ast_stmt` `499`L).

#### Fault Line 3: Pre-Parse Source-Text Synthesis (`16` `*_synth.al` + `al_derive.al` = `6,817` LOC)
- `compiler/emit/*_synth.al` (`16` files, `5,148` LOC) + `synth_core.al` (`432`L) + `macro_expand.al` (`497`L) + `macro_reflect.al` (`278`L) + `compiler/driver/al_derive.al` (`462`L) perform byte-level pre-parse rewriting using `SynthCore.pushBytes` (called **1,240+ times** across 20 files).
- **Specific DX & Correctness Costs:**
  - Diagnostics and LSP byte offsets drift whenever `expr_sugar_synth.al` (`454`L) or `attr_synth.al` (`416`L) injects synthetic text before parsing.
  - `existential_synth.al` (`472`L) synthesizes closed-world `AlAny` tagged wrappers as text — directly conflicting with `BSOTA-21`'s open-world 2-word `(dataPtr, vtablePtr)` `&any P`!
  - `codable_synth{,_json,_wire}.al` (`1,324`L), `value_derive_synth.al` (`332`L), `optionset_synth.al` (`240`L), `property_wrapper_synth.al` (`349`L), `result_builder_synth.al` (`380`L), `observable_synth.al` (`208`L), `tls_synth.al` (`249`L), and `keypath_tls_synth.al` (`338`L) each implement bespoke ad-hoc brace/field scanners over raw source bytes instead of consuming a parsed `AstArena` / `SemaTable` struct-field query!

#### Fault Line 4: `compiler/checker/` (`822` LOC) vs. `compiler/verify/checker*.al` (`1,079` LOC) + Dual Analyses in `verify/` vs. `semir/`
- `compiler/checker/check.al` (`328` LOC) is a **legacy Stage-1 token scanner** (`proven mod al.compiler.checker`) still matching obsolete hard-coded linear type names `"Arena"` and `"Socket"` (`check.al:29-42`), imported only by `linter.al`, `al_cli.al`, and `al_cli_aux.al`.
- `compiler/checker/target_prop.al` (`495` LOC) is modern `target(all)` transitive propagation (imported by `sema/symbols_target.al`, `verify/checker*.al`, `driver/al_project.al`) — it belongs directly in `compiler/sema/` next to `target_mask.al` (`277`L) and `symbols_target.al` (`404`L)!
- **Shadowed analyses between `compiler/verify/` and `compiler/semir/`:**
  - Ownership: `verify/ownership*.al` (`5` files, `2,264`L) vs. `semir/check_ownership.al` (`294`L).
  - Effects: `verify/effect_caps.al` (`319`L) + `cross_caps.al` (`421`L) vs. `semir/check_effects.al` (`397`L) + `check_effects_ct.al` (`145`L).
  - IFC/CT: `verify/checker.al` + `checker_walk.al` (`916`L) vs. `semir/audit_ast.al` (`398`L) + `check_ifc.al` (`350`L) + `emit_ct_audit.al` (`262`L).

#### Fault Line 5: `compiler/tcb/` (`1,471` LOC) vs. `std/formal/` (`15,588` LOC)
- **7 exact overlapping proof kernels:**

| Formal Kernel | `compiler/tcb/` or `semir/` | `std/formal/` | Combined LOC | Why Split Happened |
| :--- | :--- | :--- | ---: | :--- |
| Verdict enum | `compiler/tcb/verdict.al` (`47`L) | `std/formal/verdict.al` (`121`L) | 168 | C11-seed isolation |
| Checked math | `compiler/tcb/checked_math.al` (`96`L) | `std/formal/checked_math.al` (`209`L) | 305 | C11-seed isolation |
| Farkas checker | `compiler/tcb/farkas_core.al` (`89`L) | `std/formal/farkas.al` (`227`L) | 316 | C11-seed isolation |
| Difference replay | `compiler/tcb/diff_replay.al` (`118`L) | `std/formal/diff_graph.al` (`480`L) | 598 | C11-seed isolation |
| RUP proof checker | `compiler/tcb/rup_core.al` (`276`L) | `std/formal/rup.al` (`414`L) | 690 | C11-seed isolation |
| SAT core / CDCL | `compiler/tcb/sat_core.al` (`183`L) | `std/formal/cdcl.al` (`405`L) | 588 | C11-seed isolation |
| LRAT proof checker | `compiler/semir/verify_lrat.al` (`372`L) | `std/formal/lrat.al` (`409`L) | 781 | `semir` standalone |
| **Total overlapping** | **`1,181` LOC** | **`2,265` LOC** | **`3,446` LOC** | **7 diverging TCB copies!** |

#### Fault Line 6: Micro-Duplication & Magic-Index ABI Sprawl (`bst[25]`, `bst[78]`, 21 Token Hashers)
- **21 separate private copies** of token/byte hashing (`hashIdentTok` / `hashTok` / `fnvHashRange`) exist across `compiler/` (`verify/` alone has **11 copies**!), with FNV-1a constants `2166136261` / `16777619` duplicated 18 times across 9 files.
- `compiler/emit/llvm_*` passes untyped mutable state arrays (`bst: inout Span<u32>`, `cpool: inout Span<u32>`, `lvars: inout Span<u64>`) indexed by magic integer slots (`bst[21]`, `bst[25]`, `bst[78]`), and `compiler/sema/` spreads symbol metadata across 14 files (`4,678` LOC) without a unified query struct (contrast `rustc`'s `TyCtxt` / Zig's `InternPool`).

---

## Pass 3 — Adversarial Red-Team Challenge: The `BSOTA-19..23` Multiplication Bomb

### 3.1 What Happens If We Add `BSOTA-19..23` *Without* Consolidating First?

Mapping each `BSOTA-19..23` feature onto the **current** architecture vs. a **Consolidated Canonical-`SemIR` (`AL-MIR`)** architecture reveals an unmistakable `3×–4×` implementation multiplier:

| `BSOTA` Feature | Touchpoints on **Current** Architecture (Duplicated!) | Touchpoints After **Canonical `SemIR` Factorization** |
| :--- | :--- | :--- |
| **`BSOTA-19`: `seam mod`, `migrate(old -> new)`, `al dev --hot`, `--freeze`** | Must touch **both** `compiler/tpde/` AND `std/compiler/tpde_*` (confusion), `emit/llvm_*`, `driver/al_capi_*`, `emit/c11_*`, `verify/checker.al`, AND `driver/al_lsp_ext` / `al_cache` separately (`6+` subsystems!). | **1 place:** `compiler/tpde/` (sole TPDE backend) + `SemIR` seam call op + unified `QueryCache` (`H_iface`/`H_body`). `--freeze` simply devirtualizes seam ops in `SemIR` before LLVM/TPDE! |
| **`BSOTA-20`: Addressor `yield` / `yield mut` projections** | Must hack `emit/llvm_collections.al`, `emit/llvm_lower_expr.al`, `emit/c11_expr.al`, `verify/ownership.al`, `semir/lower_expr.al`, AND `semir/check_ownership.al` (`6` files across 3 IRs!). | **1 place:** `SemIR` `PROJECT_ADDR` / `END_PROJECT` place op checked once by unified `SemOwnCheck` + lowered uniformly to `LLVM` GEP, `C11` `&(...)`, and `TPDE` address reg. |
| **`BSOTA-21`: `effects(f)`, 2-word `&any P`, fused iterators** | Must replace text-based `existential_synth.al`, patch `llvm_proto.al` + `llvm_lower_call.al` + `c11_expr.al` + `verify/effect_caps.al` + `verify/cross_caps.al` + `semir/check_effects.al` (`7+` places!). | **1 place:** Delete `existential_synth.al`; represent `&any P` witness tables + polymorphic `effects(f)` + iterator fusion passes directly in `SemIR` (like Swift SIL witness tables + effects)! |
| **`BSOTA-22`: `packed(be\|le)` bitfields & `@export("wit")`** | Must duplicate bit-shift/mask/bswap lowering in `emit/llvm_obj.al`, `emit/c11_expr.al`, `semir/lower_expr.al`, `verify/ownership.al` (forbid `&packed.field`), AND text-rewrite `ffi_export_synth.al` (`5+` places!). | **1 place:** `SemaLayout` computes canonical `(bitOffset, bitWidth, endian)`; `SemIR` legalizes `BITFIELD_LOAD`/`STORE` once (Zig `Air.Legalize` style!) so LLVM, C11, and TPDE get bit-exact wire layouts automatically! |
| **`BSOTA-23`: `proves equiv(simd, scalar)` & `Faial` GPU DRF** | Cannot reliably extract LLVM-lowered SIMD semantics from `al_capi_neon.al`/`al_capi_simd*.al` (`1,483` LOC of opaque C-API calls) without duplicating semantics back into `verify/`! | **1 place:** SIMD and GPU kernel ops exist as typed `SemIR` nodes verified by `compiler/tcb/` + `Faial` *before* lowering to `al_capi_neon` / Metal / WASM SIMD! |

### 3.2 Red-Team Attacks Against Our Own Consolidation Proposal (And How We Defeat Them)

1. **Attack 1 — *"Rewriting `emit/llvm_*` (`18.1 KLOC`) onto `SemIR` is a classic 'Second-System Rewrite Trap' that could stall shipping features for months and break `seed/al_seed.c.gz` DDC bootstrap!"***
   - **Verdict: 100% VALID — and decisive for sequencing!**
   - A big-bang rewrite replacing all `47` `llvm_*` files + `8` `c11_*` files at once would risk regressions across `106` compiler tests, `seed/bootstrap.sh`, and `verify_ddc.sh`.
   - **Defense (Strangler-Fig Progressive Factorization):** Split consolidation into **Zero-Risk Immediate Deletions (Waves F1–F3, ~1–2 weeks, deletes `~5,800–7,000` LOC immediately with ZERO bootstrap risk)** followed by **Incremental `SemIR` Strangler Cutover (Waves F4–F5)** where:
     - `seed/al_seed.c.gz` stays untouched and green at every single commit (`scripts/verify_ddc.sh` gate after every wave),
     - `compiler/semir/` first becomes the **sole verification IR** (retiring duplicate AST walkers in `verify/`), and THEN progressively absorbs lowering of *new* `BSOTA-19..23` features + existing `LlvmBuilder` ops one category at a time — **never a flag-day rewrite!**

2. **Attack 2 — *"Wait: `al_capi_*.al` (`6,329` LOC) is huge, but isn't it already consuming a flat binary IR (`LlvmBuilder`'s `ir: Span<u64>`)? Why have BOTH `LlvmBuilder` IR AND `SemIR`?"***
   - **Verdict: BULLSEYE INSIGHT!!**
   - Look closely at `compiler/`: `al` ALREADY has a fast, battle-tested, flat binary 64-bit SSA IR (`LlvmBuilder` `ir: Span<u64>` consumed by `al_capi_ops.al` + `al_capi_decl.al` at `90 ms`!) **AND** a second flat binary 64-bit SSA IR (`SemIR` `words: Span<u64>` in `compiler/semir/inst.al`!).
   - **Why maintain TWO 64-bit flat SSA IRs?!** Instead of building a third layer, **unify `SemIR` (`AL-MIR`) and `LlvmBuilder` IR into a SINGLE two-level progressive IR (MLIR / Swift Raw->Canonical SIL style)**:
     - **High-level Canonical `SemIR` ops** (ownership, effects, `yield` place projections, `packed` bitfields, `seam` calls, `&any P` witnesses, `spec` obligations, SIMD/GPU ops) run all verification + `FormalSAT` + `BSOTA-19..23` passes, then
     - **Legalize in-place** (Zig `Air.Legalize` style) down to the **exact low-level opcodes** already consumed by `al_capi_ops.al` (zero-text LLVM C-API), `compiler/tpde/driver.al` (native JIT/AOT), and `semir/emit_c11.al` (C11 seed)!
   - That eliminates `llvm_render*.al` (`1,983` LOC — replaced by 1-call `LLVMPrintModuleToString`), eliminates `semir/emit_llvm*.al` (`969` LOC duplicate emitter), and eventually retires `c11_{ast,expr,expr_ops,prop,raii,stmt}.al` (`2,614` LOC duplicate AST->C11 walker)!

3. **Attack 3 — *"Doesn't deleting `compiler/tcb/` into `std/formal/` break C11-seed compilation?"***
   - **Verdict: YES — do the OPPOSITE direction!**
   - Keep `compiler/tcb/` (`1,471` LOC, zero-alloc, C11-seed-safe, `proven mod`) as the **single minimal Trusted Computing Base leaf** (moving `semir/verify_lrat.al`'s core LRAT kernel into `compiler/tcb/lrat_core.al`), and make `std/formal/{verdict,checked_math,farkas,rup,lrat,diff_graph}.al` **thin public wrappers / extensions over `compiler/tcb/`** (or a single shared `core_tcb` package)! Zero C11-seed breakage, 100% single source of formal truth!

4. **Attack 4 — *"If `<= 500` LOC/file caused `87` files to hit `480–500` LOC, won't consolidating files violate the `<= 500` LOC gate?"***
   - **Verdict: Clarify the difference between *horizontal bloat* and *clean decomposition*!**
   - Those `87` files hit `490–500` LOC *because* duplicated boilerplate (`hashIdentTok`, `SynthCore.pushBytes`, manual `AstKind` switches, raw `bst[]` plumbing) inflated every file! Deleting duplicate code and factoring shared helpers (`TokenHash`, `ByteBuf`, `SemIrLegalize`) **shrinks existing files from `495` LOC down to `250–350` LOC** while keeping every single file cleanly `<= 500` LOC and `CC <= 12`!

---

## Pass 4 — Concrete 5-Wave Consolidation Roadmap & Projected LOC Savings

### 4.1 Wave-by-Wave Factorization Plan (Zero Big-Bang Risk, DDC-Safe at Every Wave)

| Wave | Scope & Exact Files Consolidated / Deleted | Projected LOC Deleted / Avoided | Risk & Verification Gate | Unlocks Which `BSOTA-19..23` Features |
| :--- | :--- | ---: | :--- | :--- |
| **Wave F1: Dead & Parallel Duplicate Pruning** *(Immediate, 100% safe)* | 1. Retire shadowed `std/compiler/tpde_*.al` (`7`f, `2,538`L, 0 prod callers; redirect `pco_lower.al` to single encoder table or `compiler/tpde/`).<br>2. Retire legacy Stage-1 `compiler/checker/check.al` (`328`L) after moving its remaining 2 policy checks into `verify/checker.al`; move `compiler/checker/target_prop.al` (`495`L) into `compiler/sema/` (deletes `compiler/checker/` dir!).<br>3. Move `compiler/emit/c11_buf.al` (`358`L) to `compiler/ast/byte_buf.al` and extract ONE shared `compiler/lexer/token_hash.al` replacing all **21 duplicate** `hashIdentTok`/`fnv` copies (`~350`L saved). | **`-3,200` LOC net** (`-9` files) | **Very Low** (`scripts/gate.sh` + `verify_ddc.sh`) | Clean single `compiler/tpde/` for **`BSOTA-19`** (`seam mod`, `al dev --hot`); clean `sema/` for all features |
| **Wave F2: Single LLVM Text/C-API Emitter + Single Formal TCB** | 1. Replace `compiler/emit/llvm_render*.al` + `llvm_obj_render.al` + `llvm_rt_{hdr,neon}.al` (`1,983`L) with `LLVMPrintModuleToString` from `al_capi_rt` for `--emit-llvm` (keeping C11-only seed builds strictly on C11!).<br>2. Delete unused duplicate `compiler/semir/emit_llvm*.al` (`969`L).<br>3. Unify `compiler/tcb/` (`+ lrat_core`) as the **sole** verified TCB leaf and delegate `std/formal/{verdict,checked_math,farkas,rup,lrat}.al` to it (`~1,100`L duplicate TCB deleted). | **`-4,050` LOC net** (`-10` files) | **Low–Medium** (verify `--emit-llvm`, `t_llvm_emit_suite`, `test_cert_corrupt_fuzz.sh`) | Single certified TCB for **`BSOTA-23`** (`proves equiv`, `Faial`) and single LLVM backend for **`BSOTA-20..22`** |
| **Wave F3: Unified Query & Verification Facade (`verify/` + `semir/`)** | 1. Retire duplicate AST-walking checkers in `verify/` that `semir/` already supersedes (`verify/effect_caps.al` + `cross_caps.al` -> single `SemEffectCheck` supporting `BSOTA-21` `effects(f)`; unify `verify/checker_walk.al` IFC with `semir/check_ifc.al`).<br>2. Consolidate `al_cache.al`, `al_pipeline_cache.al`, `al_lsp_ext.al` (`H_iface`/`H_body`), and `semir/hash.al` behind a single `QueryCache` (`Salsa` red-green early-cutoff) table.<br>3. Replace magic `bst[25]`/`bst[78]` indices with a typed `EmitContext` struct (`1` file, zero runtime overhead). | **`-1,600` LOC net** (`~-5` files) | **Medium** (`al check`, `al verify`, `test_inc_cache_soundness.sh`, `< 90 ms` speed gate) | Single effect/ownership/IFC engine for **`BSOTA-20`** (`yield`), **`BSOTA-21`** (`effects(f)`), **`BSOTA-19`** (`H_iface` hot-reload) |
| **Wave F4: Retire Pre-Parse Text Synthesizers (`*_synth.al` -> Typed AST/SemIR Desugaring)** | 1. Replace `existential_synth.al` (`472`L) with native `SemIR` 2-word `&any P` witness tables (`BSOTA-21`).<br>2. Replace `expr_sugar_synth.al` (`454`L) and `attr_synth.al` (`416`L) with AST/SemIR lowering (fixes LSP byte-offset drift!).<br>3. Upgrade `codable_synth*.al` (`1,324`L), `value_derive_synth.al` (`332`L), and `ffi_export_synth.al` (`498`L) to consume `SemaLayout` / `SemaTable` directly instead of bespoke byte scanners, unlocking `@export("wit")` (`BSOTA-22`). | **`-1,800` to `-2,400` LOC net** | **Medium** (`test_devtools_e2e.sh`, `t_c11_and_derive_suite.al`, LSP hover/diag tests) | **`BSOTA-21`** (`&any P`, iterator fusion) + **`BSOTA-22`** (`packed(be\|le)`, `@export("wit")`) |
| **Wave F5: Unified Canonical `SemIR` (`AL-MIR`) Backend Cutover (Strangler-Fig)** | 1. Extend `SemIR` (`AL-MIR`) with Zig-style `SemLegalize` lowering high-level ops (`yield` places, `packed` bitfields, `seam` calls, SIMD/GPU ops) into `LlvmBuilder` low-level opcodes.<br>2. Route **all new `BSOTA-19..23` lowering exclusively through `SemIR -> {al_capi, tpde, semir/emit_c11}`**.<br>3. Incrementally migrate remaining `emit/c11_{ast,expr,stmt,prop,raii}.al` (`2,614`L) onto `semir/emit_c11.al` so C11 seed + LLVM + TPDE share **100% identical lowered semantics**. | **`-2,600` to `-4,500` LOC net** (plus prevents **`+12,000` LOC** of 3× `BSOTA-19..23` duplication!) | **Medium–High** (staged feature-by-feature under `test_c11_diff.sh` + `verify_ddc.sh`) | **Zero 3× duplication** for every future feature, backend (`riscv64`, `wasm32`), and formal proof pass |

**Conservative Total Impact:**
- **Direct LOC deleted across Waves F1–F5:** **`~13,250–15,750` LOC** (`~11–13%` of `compiler/` + `std/compiler/`).
- **Avoided duplication on `BSOTA-19..23`:** **`~10,000–14,000` LOC** that would otherwise be written 3–4× across LLVM, C11, `SemIR`, and `*_synth.al`.
- **DX & AI velocity win:** `AstKind.*` touchpoints drop from **`98` files** down to **`~18` files** (parser + sema + `SemIR` lowering + linter), and `480–500` LOC ceiling pressure drops sharply across `emit/` and `driver/`.

---

## Decision-Grade Refining Questions for the User

Before opening any consolidation implementation wave, three concrete architectural choices determine how aggressively we cut duplication:

1. **Sequence of Consolidation vs. `BSOTA-19..23` Features?**
   - Should we execute **Waves F1 + F2 immediately (`-7,250` LOC in ~1–2 waves, low risk)** as a dedicated hygiene/consolidation pass *before* landing any `BSOTA-19..23` feature, and then interleave **Waves F3–F5** directly alongside the selected `BSOTA` features (so each new feature pays for its own clean `SemIR` hook)?
2. **Policy on `std/compiler/` (`6,468` LOC) and Textual `--emit-llvm` (`1,983` LOC)?**
   - **(a) `std/compiler/tpde_*` (`2,538` LOC, 0 prod callers):** Approve deleting the shadowed `std/compiler/tpde_*` duplicates and unifying on `compiler/tpde/` as the single TPDE ISA/Mach-O/JIT/seam codebase (keeping `std/compiler/` focused strictly on public metaprogramming/e-graph/Metal/WASM user libraries, or moving those under `compiler/` too)?
   - **(b) `--emit-llvm` textual IR (`1,983` LOC):** Approve replacing the hand-maintained textual `llvm_render*.al` emitter with `libLLVM`'s `LLVMPrintModuleToString` (1 C-API call, guaranteed 100% bit-identical to compiled code) — noting that C11-only seed builds without `libLLVM` emit C11 anyway?
3. **Should `al` Adopt `SemIR` (`AL-MIR`) as the Single Mandatory Lowering IR for C11-Seed + LLVM + TPDE (Wave F5), or Keep `c11_*` Frozen as a Bootstrap-Only Minimal Subset?**
   - **(a) Full `SemIR -> {LLVM C-API, C11, TPDE}` (Zig `AIR` / Swift `Canonical SIL` model):** Best long-term zero-duplication architecture; `test_c11_diff.sh` automatically tests every new `BSOTA-19..23` feature through one C11 emitter.
   - **(b) Freeze `emit/c11_*` as minimal bootstrap-only (only features used by `compiler/` itself):** Faster near-term delivery of user-facing `BSOTA-19..23` features (only `SemIR -> LLVM/TPDE` needs them), while keeping `seed/al_seed.c.gz` ultra-small and untouched.

---

## Verified Primary References

1. Rust Compiler Development Guide. *Overview of the compiler* & *The MIR (Mid-level IR)*. https://rustc-dev-guide.rust-lang.org/overview.html and https://rustc-dev-guide.rust-lang.org/mir/index.html.
2. Swift Compiler Documentation. *Swift Intermediate Language (`SIL.md` — Raw/Canonical SIL, OSSA, Effects, Witness Tables)*. https://raw.githubusercontent.com/swiftlang/swift/main/docs/SIL/SIL.md.
3. Zig Compiler Source Specifications. *Zig Intermediate Representation (`Zir.zig`)* and *Analyzed Intermediate Representation (`Air.zig`, `Air.Legalize`, `InternPool`)*. https://raw.githubusercontent.com/ziglang/zig/master/lib/std/zig/Zir.zig and https://raw.githubusercontent.com/ziglang/zig/master/src/Air.zig.
4. Lattner, C., Amini, M., Bondhugula, U., Cohen, A., Davis, A., Pienaar, J., Riddle, R., Shpeisman, T., Vasilache, N., & Zinenko, O. (2020/2021). *MLIR: A Compiler Infrastructure for the End of Moore's Law*. CGO 2021 / `arXiv:2002.11054` — https://arxiv.org/abs/2002.11054.
5. Salsa Incremental Recomputation Framework. *Salsa Overview & Red-Green Dependency Algorithm*. https://salsa-rs.github.io/salsa/overview.html.
6. Hammer, M. A., Khoo, Y. P., Hicks, M., & Foster, J. S. (2014). *Adapton: Composable, Demand-Driven Incremental Computation* (PLDI 2014); Hammer, M. A. et al. (2015). *Incremental Computation with Names* (OOPSLA 2015 / `arXiv:1503.07792`) — https://plum-umd.github.io/adapton/.
