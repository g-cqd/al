# BSOTA-13 (4-Pass Study): Pre-1.0 Legacy Strip & `@attribute` / `#macro` / `@propertyWrapper` / `@resultBuilder` Consolidation

**Status:** Wave 26 Authoring + Immediate Execution (`t702`, `t707`, `t710`)
**Baseline:** `al 0.52.0` (commit `a03d704b`, `261` compiler modules, `6,433` LOC across 17 synthesis/attribute modules)
**Scope:** Forensic inventory of pre-1.0 legacy compatibility artifacts, strict `lowerCamelCase` attribute/intrinsic normalization, and architectural consolidation of `al`'s `@attribute`, `#macro`, `@propertyWrapper`, `@resultBuilder`, and `@dynamic*` surfaces.

---

## Pass 1 — Forensic Codebase Audit (Exact `file:line` Ground Truth)

### 1.1 Pre-1.0 Legacy `SemaTable` Stride Fallbacks (`stride < 10` / `stride == 4` / `stride == 8`)

Historically, Stage-0 bootstrap allocated tiny 4-word (`syms.count < 16_384`) and 8-word (`16_384 <= syms.count < 40_960`) symbol tables alongside the full 10-word `SemaTable` (`syms.count >= 40_960`). Because `SemaMeta.symTableCap(fileCount:)` (`compiler/sema/symbols_meta.al:237`) unconditionally allocates `40_960` / `163_840` / `655_360` `u64` words (all stride-10), every `stride < 10`, `stride == 4`, and `stride == 8` fallback branch is dead in production and introduced two latent bugs caught during this audit:

1. **Latent Stride-8 Mask Bug (`compiler/sema/symbols_meta.al:244`):** `symMask` previously switched to mask `4095` at `syms.count >= 32_768` (`4096 * 8`), which under stride-10 requires `40_960` words (`4096 * 10`). Fixed in Wave 26 (`t707`) to `syms.count >= 40_960`.
2. **Latent Stride-4 Hash-Table Threshold Bug (`compiler/sema/symbols_meta.al:256, 378`):** `lookup` and `findInsertSlot` previously entered open-addressed hashing at `syms.count >= 8192` (`2048 * 4`). Under stride-10, mask `2047` requires `20_480` words (`2048 * 10`). Fixed in Wave 26 (`t707`) to `syms.count >= 20_480`.

| Location | Legacy Artifact | Status |
| --- | --- | --- |
| `compiler/sema/symbols_meta.al:208-262, 377-390` | `symStride` 4/8/10 branch, `stride < 10` checks, `32_768`/`8192` legacy thresholds | **Stripped in Wave 26 (`t707`)** |
| `compiler/sema/symbols_query.al:59-388` | 16 `if stride < 10` guards + 4-bit legacy param unpacking in `symbolParameterType` | **Stripped in Wave 26 (`t707`)** |
| `compiler/sema/symbols_defaults.al:80-108, 340, 396-409` | 4 `if stride < 10` guards + 4-bit legacy param packing in `packParams` | **Stripped in Wave 26 (`t707`)** |
| `compiler/sema/symbols_index.al:70, 91, 119, 165, 341, 476` | 6 `stride < 10` / `stride >= 8` guards | **Stripped in Wave 26 (`t707`)** |
| `compiler/emit/llvm_proto.al:76-79` | Inline `syms.count >= 40_960 ? 10 : (syms.count >= 16_384 ? 8 : 4)` + `stride < 10` | **Stripped in Wave 26 (`t707`)** |
| `compiler/sema/symbols_overload.al:{246,408,423,451,461}` | 5 remaining `stride < 10` / `stride >= 10` guards | **Wave 27 Follow-Up** |
| `compiler/sema/symbols_traits.al:{31,118,143,176}` | 4 remaining `stride < 10` guards | **Wave 27 Follow-Up** |
| `compiler/sema/symbols_proto.al:360` | 1 remaining `stride < 10` guard | **Wave 27 Follow-Up** |
| `compiler/emit/llvm_raii.al:112` | 1 remaining `stride >= 10` guard | **Wave 27 Follow-Up** |

### 1.2 Legacy `snake_case` Runtime Stubs & Old `RawBuf` Namespace Spellings

Cross-referencing `rg` across `compiler/`, `std/`, `examples/`, and `scripts/` separates **zero-caller dead stubs** (safe to delete immediately) from **still-active call sites** (requiring caller migration first):

| Symbol / Spelling | Active Callers Repo-Wide | Status |
| --- | --- | --- |
| `UnsafeRawBuffer__str_byte` (`llvm_rt_hdr.al:103`) | **0** `.al` callers (all callers use `UnsafeRawBuffer.stringByte`) | **Stripped in Wave 26 (`t707`)**; remaining copies in `c11_rt.al:33`, `al_capi_rt_buf.al:105`, `intrinsic_registry.al:196` queued for Wave 27 |
| `ConstantTime__begin_timing_safe`, `end_timing_safe`, `is_dit_enabled` (`llvm_rt_hdr.al:67-68`) | **0** `.al` callers (all callers use `lowerCamelCase`) | **Stripped in Wave 26 (`t707`)**; remaining copies in `c11_rt.al:42-45`, `al_capi_rt.al:140-141`, `intrinsic_registry.al:192` queued for Wave 27 |
| `RawBuf` namespace spelling (`llvm_rt_hdr.al:128`) | **0** `.al` callers (all callers use `UnsafeRawBuffer`) | **Stripped in Wave 26 (`t707`)**; remaining scan hint in `compiler/semir/pipeline.al:204-206` queued for Wave 27 |
| `UnsafeRawBuffer__makeSpan{,U32,U64}` (`llvm_rt_hdr.al:51-53`) | **17 active callers** (`scripts/test_devtools_e2e.sh:1414-1478`, `compiler/tests/t_codegen_regressions.al:42`, `std/intrinsics/memory.al:91`) | **Kept in Wave 26**; migrate callers to `Span<T>(rawPtr, count:)` before deleting |

### 1.3 Complete Audit of `al`'s `@attribute` & `#macro` Surface (`6,433` LOC across 17 Files)

| Module | LOC | Role & Live Coverage | Redundancy / Hygiene Finding |
| --- | ---: | --- | --- |
| `compiler/emit/synth_core.al` | 432 | Fail-closed `@attribute` registry & shared byte-scanning primitives | Unified `@trustedBoundary` validation + `collectAnnotatedStructNames` in Wave 26 (`t710`) |
| `compiler/driver/al_derive.al` | 461 | Pre-scan & orchestration of 12 sequential source-text transforms | Removed 35-line duplicate `validateAttributesAllowTrusted`/`nthLineStart` workaround in Wave 26 (`t710`) |
| `compiler/emit/macro_expand.al` | 354 | Declarative single-line `macro name(p...) = expr` (`#name(...)`) | Unhygienic token substitution (Pass 3 risk `BS13-C2`) |
| `compiler/emit/proc_macro_synth.al` | 386 | Tier-1 sandboxed `macro name(...) -> Code { Code.quote(...) }` | Pure deterministic expansion; overlaps syntactically with declarative `macro` |
| `compiler/emit/macro_reflect.al` | 278 | `Code.forCases(E, ...)` / `reflect.cases(E)` helpers | Clean helper layer for `ProcMacroSynth` |
| `compiler/emit/property_wrapper_synth.al` | 349 | `@propertyWrapper` backing `_prop` + `$prop` projectedValue | Deduplicated `collectWrappers` via `SynthCore.collectAnnotatedStructNames` in Wave 26 (`t710`) |
| `compiler/emit/result_builder_synth.al` | 380 | `@resultBuilder` `buildBlock`/`buildPartialBlock`/`buildEither`/`buildOptional` | Stripped 12 single-use forwarding wrappers to `SynthCore` in Wave 26 (`t710`) |
| `compiler/emit/dynamic_synth.al` | 341 | `@dynamicMemberLookup` & `@dynamicCallable` lowering | **100% live & tested** (`t_witnesses_builders_keypaths.al` `4/4` PASS) — do NOT delete |
| `compiler/emit/codable_synth.al` | 485 | `: Codable`/`Encodable`/`Decodable` & `@derive(Codable)` + `@field(N)` | Live wire-format macro synthesis |
| `compiler/emit/observable_synth.al` | 208 | `@derive(Observable)` + `@ignored` dirty-bitmask synthesis | Live reactive observation macro |
| `compiler/emit/value_derive_synth.al` | 332 | Protocol synthesis for `: Equatable` / `: Hashable` (NEVER `@derive`) | Live Tier-1 protocol synthesis |
| `compiler/emit/attr_synth.al` | 416 | Protocol synthesis for `CaseIterable`, `RawRepresentable`, `OptionSet` | Live Tier-1 protocol synthesis |
| `compiler/emit/ffi_export_synth.al` | 498 | `@export("C")` / `@export("sym")` zero-copy `Span<T>` C-ABI trampolines | Live BSOTA-9 P0-3 FFI boundary guard synthesizer |
| `compiler/emit/tls_synth.al` + `keypath_tls_synth.al` | 587 | `@threadLocal` + `\Type.field` / `\.field` KeyPath synthesis | Live; TSan run surfaced non-atomic `__al_bench_g_allocs` counter in runtime (`BS13-C6`) |
| `compiler/emit/existential_synth.al` + `expr_sugar_synth.al` | 926 | `any Proto` witness boxes + expression sugar desugaring | Live; runs post-macro/pre-AST |

**Canonical 13 `lowerCamelCase` Compiler Attributes (Post-Wave 26, Zero `snake_case` Aliases):**
1. **Synthesis / Metaprogramming (4):** `@derive(Codable, Observable)`, `@propertyWrapper`, `@resultBuilder`, `@dynamicMemberLookup`, `@dynamicCallable` (5 total)
2. **Layout / Field Control (2):** `@field(N)`, `@ignored`
3. **FFI / Security Boundaries (2):** `@export("C" | "sym")`, `@trustedBoundary` / `@trustedBoundary("reason")` (renamed from `@trusted_boundary` with zero legacy alias in Wave 26!)
4. **Concurrency / Storage (1):** `@threadLocal`
5. **Optimization / Verification Budgets (3):** `@inline(always | never)`, `@unroll(N)`, `@budget(maxTraps: N, ...)`

---

## Pass 2 — Primary External Scientific & Language-Specification Grounding

To avoid reinventing language design mistakes from mature ecosystems, we ground `al`'s consolidation directly in primary specifications and peer-reviewed compiler/PL literature:

1. **Swift Evolution — Attached Macros vs Property Wrappers & Result Builders:**
   - **SE-0258 (*Property Wrappers*, Gregor & Groff, 2019)** (<https://github.com/swiftlang/swift-evolution/blob/main/proposals/0258-property-wrappers.md>) introduced `@propertyWrapper` to factor storage invariants (`wrappedValue`/`projectedValue`), but required bespoke compiler magic for initialization, composition, and `self` capture.
   - **SE-0289 (*Result Builders*, McCall & Gregor, 2020)** (<https://github.com/swiftlang/swift-evolution/blob/main/proposals/0289-result-builders.md>) and **SE-0373 (*Lift all limitations on variables in result builders*, 2022)** (<https://github.com/swiftlang/swift-evolution/blob/main/proposals/0373-vars-without-limits-in-result-builders.md>) documented severe interaction bugs when `@propertyWrapper` and computed/observer properties collided with `@resultBuilder` transforms.
   - **SE-0382 (*Expression Macros*, 2023)**, **SE-0389 (*Attached Macros*, 2023)** (<https://github.com/swiftlang/swift-evolution/blob/main/proposals/0389-attached-macros.md>), **SE-0397 (*Freestanding Declaration Macros*, 2023)**, and **SE-0402 (*Extension Macros*, 2023)** explicitly observed in SE-0389 §Introduction that attached accessor/member macros *subsume much of SE-0258 (`@propertyWrapper`) and bespoke derive rules*, while introducing a clear syntactic split: **`#macro(...)`** for freestanding expansion vs **`@Attr`** for declaration-attached semantics.
   - **SE-0195 (*Dynamic Member Lookup*, Lattner, 2018)** and **SE-0216 (*Dynamic Callable*, Zheng, 2018)** (<https://github.com/swiftlang/swift-evolution/blob/main/proposals/0216-dynamic-callable.md>) explicitly scoped `@dynamicMemberLookup` and `@dynamicCallable` as thin syntactic sugar strictly for foreign/dynamic interop (Python, JSON, ObjC) without altering the static type system.
2. **Rust Macro & Attribute Separation:**
   - **Rust RFC 1566 (*Procedural Macros*, 2016)** (<https://rust-lang.github.io/rfcs/1566-proc-macros.html>) and **RFC 2103 (*Tool Attributes*, 2017)** (<https://rust-lang.github.io/rfcs/2103-tool-attributes.html>) separate (a) freestanding `foo!(...)` macros, (b) trait-derivation `#[derive(...)]`, and (c) built-in compiler directives (`#[inline]`, `#[export_name]`), preventing ad-hoc attribute proliferation and keeping tool/audit attributes (`@trustedBoundary`) statically verifiable without executing arbitrary host plugins.
3. **Zig `comptime` vs Text-Rewriting Preprocessors:**
   - **Andrew Kelley, *Zig Language Reference — `comptime`*** (<https://ziglang.org/documentation/master/#comptime>) demonstrates that separating compile-time reflection/evaluation from unconstrained textual preprocessing prevents macro-ordering fragility and preserves exact source locations for diagnostics.
4. **Macro Hygiene & Compiler Technical Debt Literature:**
   - **Matthew Flatt, *Binding as Sets of Scopes* (ACM POPL 2016, DOI: `10.1145/2837614.2837620`)** proves that textual/token-level macro substitution suffers from accidental variable capture unless expansion operates over scoped AST/syntax objects with hygiene marks.
   - **Potdar & Shihab, *An Exploratory Study on Self-Admitted Technical Debt* (IEEE ICSME 2014, DOI: `10.1109/ICSME.2014.31`)** and **Bavota & Russo (ACM MSR 2016)** show empirically that dead compatibility branches (like `al`'s `stride < 10` fallbacks and duplicate `snake_case` shims) disproportionately accumulate subtle bugs (exact match to our two latent `symMask`/`lookup` threshold bugs in `symbols_meta.al`!).

---

## Pass 3 — Adversarial Self-Challenge & Blind-Spot Closure (`BS13-C1..C6`)

| ID | Adversarial Challenge | Evidence / Root Cause | Concrete Resolution |
| --- | --- | --- | --- |
| **BS13-C1** | **12-pass sequential source-text ordering fragility in `al_derive.al`** | `al_derive.al:236-304` runs `ProcMacroSynth` -> `MacroExpand` -> `ComptimeReflect` -> `ResultBuilderSynth` -> `KeyPathTlsSynth` -> `TlsSynth` -> `DynamicSynth` -> `FfiExportSynth` -> `PropertyWrapperSynth` -> `ExprSugarSynth` -> `ValueDerive/Codable/Observable/AttrSynth` -> `ExistentialSynth`. A `@resultBuilder` using a `@propertyWrapper` local (exact SE-0373 failure mode!) sees un-desugared `@Wrapper` syntax inside `ResultBuilderSynth`. | Run `PropertyWrapperSynth` *before* `ResultBuilderSynth` (or move both onto parsed `AstArena` nodes post-1.0) and add a cross-feature regression test combining `@resultBuilder` + `@propertyWrapper` + `@derive(Observable)`. |
| **BS13-C2** | **Unhygienic capture in `MacroExpand` & `ProcMacroSynth`** (Flatt POPL 2016) | `macro_expand.al` and `proc_macro_synth.al` substitute raw parameter slices into output bytes; local temp names inside macro bodies can collide with caller bindings. | Document the hygiene rule explicitly (`__al_m_<id>_*` mangled temps) and forbid new ad-hoc text-macro forms; migrate `MacroExpand` onto AST-level hygienic substitution in Phase B. |
| **BS13-C3** | **Attribute proliferation / 4th metaprogramming mechanism temptation** | Swift added `@propertyWrapper`, `@resultBuilder`, `@dynamic*`, *and* SE-0389 attached macros, creating 4 overlapping mechanisms. | **Freeze `al`'s canonical 3-pillar split pre-1.0:** (1) `#name(...)` freestanding macros (`macro ... = expr` / `macro ... -> Code`), (2) zero-annotation Tier-1 protocol synthesis (`Equatable`, `Hashable`, `CaseIterable`, `RawRepresentable`, `OptionSet`, `Codable`), (3) the closed registry of 13 `lowerCamelCase` `@attributes` in `SynthCore`. Do **NOT** add a 4th arbitrary attached-macro plugin mechanism. |
| **BS13-C4** | **Bootstrap staging cliff on attribute renames** | Renaming `@trusted_boundary` -> `@trustedBoundary` caused Wave 25's installed `~/.local/bin/al` to reject `std/io/mmap.al` during `al lint`, whereas building Stage-1 from `compiler/` first (which doesn't import `std/io/mmap.al`) and then linting/testing `std/` with Stage-1 succeeds 100%. | Keep `compiler/` strictly independent of new `std/` attributes during the bootstrap transition; always verify attribute renames with a fresh Stage-1 compiler build before landing. |
| **BS13-C5** | **Premature removal of `UnsafeRawBuffer__makeSpan*`** | Blindly deleting `makeSpan*` from `llvm_rt_hdr.al` would break `compiler/tests/t_codegen_regressions.al:42` and 16 lines in `scripts/test_devtools_e2e.sh:1414-1478`. | Keep `makeSpan*` until Wave 27 migrates those 17 test call sites to `Span<T>(rawPtr, count:)` and removes the intrinsic from `std/intrinsics/memory.al` + `llvm_rt_hdr.al` + `c11_rt.al` + `al_capi_rt_buf.al` + `al_capi_synth.al` atomically. |
| **BS13-C6** | **Live TSan data race in `@threadLocal` runtime accounting** | Running `al test --auto --sanitize=all compiler/tests/t_witnesses_builders_keypaths.al` passed 4/4 on ASan+UBSan and 4/4 on TSan assertions, but TSan flagged 3 non-atomic writes to global `__al_bench_g_allocs`, `__al_bench_g_bytes`, and `__al_bench_g_small` inside `AlTls_tlScore__get` across concurrent threads. | File Wave 27 fix in `compiler/driver/al_capi_rt_core.al` / `al_capi_rt_buf.al` to increment `__al_bench_g_*` counters via `atomicrmw add monotonic` so `--sanitize=all` (ASan+UBSan+TSan) is 100% race-free on multithreaded `@threadLocal` tests! |

---

## Pass 4 — Concrete Execution & Removal Roadmap

### Shipped in Wave 26 (`t702` + `t707` + `t710`)
- **`t707`:** Unconditional stride-10 `SemaTable` across `symbols_meta.al`, `symbols_query.al`, `symbols_defaults.al`, `symbols_index.al`, and `llvm_proto.al` (closing both latent stride-4/8 threshold bugs); removed zero-caller `UnsafeRawBuffer__str_byte`, `ConstantTime__{begin_timing_safe,end_timing_safe,is_dit_enabled}`, and legacy `RawBuf` namespace fallback in `llvm_rt_hdr.al`.
- **`t710`:** Renamed `@trusted_boundary` -> canonical `lowerCamelCase` `@trustedBoundary` with zero legacy alias across `synth_core.al`, `al_derive.al`, `boundary_audit.al`, `std/io/mmap.al`, and `t_trusted_boundary_attr.al`; consolidated all attribute validation into `SynthCore.validateAttributes` (deleting `DriverDerive.validateAttributesAllowTrusted`/`nthLineStart`), deduplicated `PropertyWrapperSynth.collectWrappers` via `SynthCore.collectAnnotatedStructNames`, and deleted 12 redundant single-use forwarding wrappers in `ResultBuilderSynth`.

### Wave 27 Follow-Up Checklist (Remaining Pre-1.0 Strip Outside Wave 26 Exclusive Lane)
1. **Finish stride-10 strip (11 lines, 4 files):** `compiler/sema/symbols_overload.al:{246,408,423,451,461}`, `compiler/sema/symbols_traits.al:{31,118,143,176}`, `compiler/sema/symbols_proto.al:360`, `compiler/emit/llvm_raii.al:112`.
2. **Finish `snake_case` runtime stub strip (4 files):** `compiler/emit/c11_rt.al:{33,42-45}`, `compiler/driver/al_capi_rt_buf.al:105`, `compiler/driver/al_capi_rt.al:{140-141}`, `compiler/sema/intrinsic_registry.al:{192,196}`, `compiler/semir/pipeline.al:{204-206}`.
3. **Migrate & retire `UnsafeRawBuffer.makeSpan` (17 test call sites):** Migrate `compiler/tests/t_codegen_regressions.al:42` and `scripts/test_devtools_e2e.sh:1414-1478` to `Span<T>(rawPtr, count:)`, then remove `makeSpan*` from `std/intrinsics/memory.al`, `llvm_rt_hdr.al`, `c11_rt.al`, `al_capi_rt_buf.al`, `al_capi_synth.al`.
4. **Fix `BS13-C6` TSan race:** Make `__al_bench_g_{allocs,bytes,small}` updates `atomicrmw add monotonic` so `t_witnesses_builders_keypaths.al` is 100% TSan-clean.
5. **Update docs references (`@trusted_boundary` -> `@trustedBoundary`):** Refresh `docs/architecture/compile-time-bug-class-detectors.md` and `docs/research/*.md` references after Wave 26 lands.
