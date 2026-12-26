# BSOTA-28: Human & AI-Agent DX, Day-1 Onboarding, Real-World Interop (`C`/`C++`/`Swift`/`WASM`) & Playground/Docs Cohesion

> **4-Pass Beyond-SOTA Architecture & DX Study (`t792`)**
> **Date:** 2026-04-20 · **Scope:** Consolidating and rationalizing `al`'s Day-1 human + AI-agent developer experience, cross-language interop (`C`/`C++`, `Swift`/Apple, `WASM`/JS), and Playground/Docs cohesion while integrating the `BSOTA-19`–`BSOTA-23` architectural roadmap (`seam mod`, addressor `yield`/`yield mut` + 3-primitive memory model, `effects(f)` + pull/fold iterators, bit-exact `packed(be|le)` + `@export("wit")`, tiered `proves equiv` + `MetalGpuAnalyzer`/`WarpDRF` + `.alcert`).
> **Standing Constraints:** Zero code/git edits in this study; all proposed solutions must preserve `al`'s `<= 500`L/file, `CC <= 12`, `proven mod`, C11-seed safety, 3-primitive buffer model (`Span<T>`, `OutputRawSpan`/`OutputSpan<T>`, `Array<T>(inline: scratch)`), and zero redundant wrapper types.

---

## Executive Summary

`al` has achieved extraordinary technical depth (`537/537` `proven mod` stdlib modules, `< 90 ms` self-hosted verification, `603 KiB` real self-hosted compiler + SAT/RUP prover in WebAssembly, `al bundle --xcframework`, `al bindgen --c-header|--python|--cmake|--swift`, `al pipeline` SHA-256 caching, and `al map`/`show`/`context`/`guide`).

Yet our empirical codebase & real-world consumer audit reveals **five high-leverage DX cracks** that silently trip brand-new developers AND AI coding agents on Day 1:

1. **Dual-World Trap (`compiler/` C11-seed rules vs. idiomatic `al`, plus `Str` vs. `Span<u8>` vs. `b"..."` & `+%` vs. `+`):** Humans and LLMs routinely hit silent friction on `proven mod` overflow traps (`+` vs `+%`), mandatory `limit N` on `for cond` loops, and 3 overlapping byte-string types (`Str`, `Span<u8>`, `b"..."`).
2. **Real-World Interop Rough Edges (`C`/`C++`, `Swift`, `WASM`):**
   - **C/C++ (`GeneralsX`, `140` modules):** `BindgenEmit` only maps scalar primitives + `Span<T>` (any user `struct`/`enum` parameter silently degrades to **`void *`**!), `al bindgen --cmake` hardcodes `--shared` instead of `--emit-bc` ThinLTO static/bitcode linking, and `packed struct` currently emits a contradicting C11 `_Static_assert` (`sizeof == 12` vs `reflect.sizeOf == 7`).
   - **Swift/iOS/macOS (`Windscribe`/`Passepartout`, `al-ui`):** `al bundle --xcframework` emits `<name>.xcframework` + C `module.modulemap` — **but omits the `--swift` proof-carrying `AlBridge_*`/`AlSecretBytes` Swift wrapper AND `Package.swift`**, forcing manual Xcode/SPM glue; and `AlSecretBytes` is duplicated verbatim in every generated `.swift` file!
   - **WASM/Browser (`Taquin`/`Sudoku` + `docs-site/playground/`):** Core `wasm32` `@export("C")` trampolines pass `usize` (`Span.count`) as `i64` — forcing JS callers to write **`BigInt(s.length)`** and `120+` lines of manual `Uint8Array` scratch-offset arithmetic; and zero `al bindgen --wit` / `--js` or `al bundle --wasm` exists yet.
3. **Playground Evaluator Drift (1,899 LOC Parallel Re-Implementation!):** Even though `docs-site/playground/al_playground.wasm` (`603 KiB`, `113` modules) compiles `al`'s **real** lexer, parser, `SemaTable`, `SpecVerifier`, `SelfHostLinter`, and `AlFormatter`, runtime execution still lives in a **1,899-LOC hand-maintained AST interpreter** (`al_playground_eval{,_ops,_fp,_cls}.al`) that must manually mirror every new language feature (`packed(be|le)`, `yield`, `effects(f)`, generics, protocols, `throws`).
4. **CLI & Tooling Surface Sprawl (`46` Subcommand Branches + Fragmented Agent Introspection):** `compiler/driver/` currently dispatches **`46` CLI command branches** (including overlapping `al map`/`al show`/`al context`/`al doc` vs missing `al doc --symbols` and stale `al guide ffi` that omits `--cmake`, `--swift`, `--emit-header`, and `al import-c`!).
5. **Onboarding Fragmentation:** `al new` emits a great starter, yet has no `--ffi` / `--wasm` / `--swift` template, and `al check`/`al verify` default to `--target all` (awesome for portability!), which can surprise a Day-1 developer writing a quick Darwin/Linux FFI call unless the diagnostic fix-it explains `target(darwin)`/`--target host` in one line.

---

## Pass 1 — Primary External Literature & Specification Survey

We grounded every DX claim in peer-reviewed human-factors studies, LLM code-generation benchmarks, and production interop specifications fetched live:

1. **Stefik & Siebert (ACM TOCE 2013) + Endrikat/Hanenberg/Robbes/Stefik (ICSE 2014) + Becker et al. (2016) — Empirical PL Syntax, Static Typing & Compiler Error Design** ([quorumlanguage.com/evidence.html](https://quorumlanguage.com/evidence.html); *ACM TOCE* 13(4) Art. 19, 2013; *ICSE* 2014 pp. 632–642 & 724–734):
   - **Token Accuracy Mapping (Stefik & Siebert 2013):** Unfamiliar sigil-heavy syntax measurably degrades human accuracy (in RCTs, arbitrary symbol noise made C-style languages score no better than a randomly generated language for novices), whereas predictable English-like keywords and uniform constructs dramatically raise first-attempt accuracy.
   - **Static Types Beat Docs for API Discovery (Endrikat et al. ICSE 2014; Fischer & Hanenberg DLS 2015):** Static type signatures + IDE completion accelerate unfamiliar API usage **significantly more** than prose documentation alone.
   - **Compiler Diagnostics Decide Productivity (Seo et al. ICSE 2014 at Google; Becker et al. 2016):** Even at Google, build/compiler errors consume major engineering time; non-cascading, programmer-centric diagnostics with **1-line actionable fix-its** outperform spec-jargon messages.
2. **MultiPL-E (Cassano et al., IEEE TSE 2023, [arXiv:2208.08227](https://arxiv.org/abs/2208.08227)) & EvalPlus (Liu et al., NeurIPS 2023, [arXiv:2305.01210](https://arxiv.org/abs/2305.01210)) — LLM Code Generation Friction & Verification Advantage:**
   - **MultiPL-E** evaluated LLMs across 19 programming languages and showed that **low-frequency languages succeed when their syntax transfers cleanly from high-frequency languages (Swift/Rust/TypeScript) and fails sharply on idiosyncratic local quirks, implicit coercions, or undocumented compiler-internal subsets**.
   - **EvalPlus (HumanEval+)** showed that augmenting weak unit tests by `80×` caused pass@k across 26 frontier LLMs to drop by **`19.3%–28.9%`** due to missed edge-case bugs (integer overflow, off-by-one bounds, empty slices). **Strategic insight for `al`:** `al`'s built-in `al verify` (overflow/bounds RUP proofs + `--suggest-specs`) and `std.testing.pbt` directly close the exact `19–29%` LLM edge-case failure gap — *provided* diagnostics are concise, JSON-addressable, and free of hidden traps!
3. **Swift C++ Interoperability Specification (`swift.org/documentation/cxx-interop/`, [Swift.org](https://www.swift.org/documentation/cxx-interop/)):**
   - Swift's production interop design succeeds by **eliminating glue boilerplate at the module boundary**: Clang `module.modulemap` imports value types directly as Swift `struct`s (no wrapper classes), maps `const` vs non-`const` methods to `nonmutating` vs `mutating`, maps non-copyable types (`SWIFT_NONCOPYABLE`) to `~Copyable` (matching `al`'s `linear struct`!), and avoids deep copies on containers via borrowing/`inout`.
   - **Lesson for `al`:** Shipping a C header alone is half a bridge. Real C++/Swift adoption requires **value-type `struct`/`enum` layout emission**, `module.modulemap` + `Package.swift` / XCFramework bundling, and **zero-copy `Span` views** that map straight to C++20 `std::span<T>` and Swift 6 `UnsafeBufferPointer`/`Span<T>` without duplicated boilerplate!
4. **WebAssembly Component Model & WIT Reference (`component-model.bytecodealliance.org/design/wit.html`, [Bytecode Alliance](https://component-model.bytecodealliance.org/design/wit.html)) & RichWasm (PLDI 2024):**
   - WIT cleanly maps `al`'s exact type universe: `record` ↔ `struct`, `enum`/`variant` ↔ `enum`, `option<T>` ↔ `T?`, `result<T, E>` ↔ `throws`, `list<T>` ↔ `Span<T>`, and `resource` (`own`/`borrow`) ↔ `linear struct`!
   - Core WASM32 linear memory is strictly **32-bit (`i32` ptr, `i32` len)**; exposing `i64` lengths forces JavaScript `BigInt` conversions on every call, whereas emitting Canonical ABI `(i32, i32)` + `.d.ts`/JS or WIT bindings eliminates manual `Uint8Array` memory math completely.

---

## Pass 2 — Real-World Consumer & Onboarding Audit (Measured Live)

### 2.1 Consumer Pain-Point Matrix Across Actual `al` Deployments

| Consumer Workload | What Already Works Well in `al` | Exact Friction Hit in Production / Live Codebase Audit |
| --- | --- | --- |
| **1. C/C++ ThinLTO (`GeneralsX`, `140` modules)** | `--emit-bc` LLVM ThinLTO bitcode, `--shared --emit-header`, `al import-c`, `AL_COUNTED_BY(n)`, zero-copy `Span<T>` trampolines, `al bindgen --cmake` | **① `BindgenEmit` (`bindgen_emit.al:39-65`) silently maps ANY user `struct` or `enum` param/return to `void *`** (only 14 scalar types + `Span<scalar>` are typed!). **② `al bindgen --cmake` hardcodes `--shared`**, missing `--emit-bc` ThinLTO / `--static-lib` CMake targets needed by `GeneralsX` for zero-call-overhead C++↔`al` inlining. **③ `packed struct` (`BSOTA-22`) currently emits unpacked C11 `_Static_assert(sizeof == 12)` while `#assert(reflect.sizeOf == 7)` passes!** **④ Late intrinsic errors** (e.g. `Simd4<f32>.div` previously slipping past `al verify` into codegen). |
| **2. Swift / iOS / macOS (`Windscribe` / `Passepartout` VPN, `al-ui`)** | `al bundle --xcframework` (macOS + `arm64-ios` + `arm64-iossim` + `module.modulemap`), `al bindgen --swift` (`AL-SEC-37` precondition-checked spans + `AlSecretBytes` `memset_s`) | **① `al bundle --xcframework` does NOT bundle the generated Swift shim (`--swift`) or a ready-to-import `Package.swift`**, forcing every Apple consumer to hand-author `Package.swift` + binaryTarget + wrapper target. **② `AlSecretBytes` is copy-pasted into every `--swift` output file** (multi-module Swift targets collide with duplicate `public final class AlSecretBytes`!). **③ No `SWIFT_NONCOPYABLE` / `~Copyable` mapping** for `al` `linear struct` opaque handles or Objective-C/Metal bridging helpers. |
| **3. WASM / Browser (`Taquin`/`Sudoku` + `docs-site/playground/`)** | Real `603 KiB` self-hosted compiler + SAT/RUP verifier + linter + formatter compiled to `wasm32` (`113` modules, `0` POSIX/`libm` imports); Node/Deno/Bun live CI | **① `usize` = `i64` `BigInt` ABI trap:** `docs-site/playground/build_wasm.sh` must pass `BigInt(s.length)` and hand-write **`120+` lines of raw `Uint8Array` memory offset & bit-packing glue**. **② Zero `al bindgen --wit` / `--js` (or `al bundle --wasm`)**: `build_wasm.sh` (`459` LOC!) manually invokes `al resolve`, `al build-obj --target wasm32`, `wasm-ld`, and `base64`. **③ Playground evaluator drift:** `1,899` LOC across `al_playground_eval{,_ops,_fp,_cls}.al` re-implements `al` semantics separately from the real compiler! |
| **4. Day-1 Human & AI-Agent Onboarding** | `al new`/`al init`, `al -e`, `al repl`, `al doc --verify` (`38/38` live-tested book snippets across `2,347` LOC), `al map`, `al show`, `al context`, `al guide`, `al verify --suggest-specs`, `al lsp` | **① `46` CLI command branches** with overlapping introspection surfaces (`al map`, `al show`, `al context`, `al inspect` vs missing `al doc --symbols` and stale `al guide ffi` which omits `--cmake`, `--swift`, `--emit-header`, `al import-c`, `al pipeline`, `al ci`). **② `al new` only generates `--bin`/`--lib`** (no `--ffi` / `--wasm` / `--swift` starter). **③ No single `AGENTS.md` / `al guide agent` 1-page machine cheat-sheet** summarizing exact `al` syntax invariants (`+%` vs `+`, `limit N`, 3-primitive buffers, `proven mod`) for AI coding agents! |

### 2.2 Live Codebase Audit Metrics (Measured Directly)

- **CLI Surface:** `46` `DriverFS.strEquals(cmd, ...)` branches across `compiler/driver/*.al`.
- **Documentation Corpus:** `14` book chapters + `5` reference pages = **`2,347` LOC**, `38/38` verified executable snippets (`al doc --verify`).
- **Playground Stack:** `1,899` LOC of pure-`al` evaluator (`al_playground_eval*.al` + `al_playground_wasm.al`) + `459` LOC `build_wasm.sh` = **`2,358` LOC** maintained specifically for browser execution.
- **Memory-Type Cognitive Load (`BSOTA-20` cross-reference):** `8` allocation/storage types exist in `std/` even though `Span<T>` accounts for **`>96%`** (`20,480` uses) and `Shared<T>`/`BumpArena`/`RegionSlab` have `0` production callers.

---

## Pass 3 — Adversarial Red-Team Challenge: Day-1 Human & AI Traps

We red-team `al` from the perspective of **both a first-time systems engineer AND a frontier LLM coding agent** writing `al` cold on Day 1:

### Trap `DX28-C1` (P0): The "3-Strings & Silent Overflow/Loop" Day-1 Wall
- **Attack:** Watch what happens the first time a developer or LLM writes a 20-line utility in `proven mod`:
  1. Writes `i += 1` inside a loop -> `al verify` rejects because `+` traps on overflow without an upper-bound proof (forcing either `+%` wrapping or `requires n < ...`).
  2. Writes `while cond { ... }` or `for cond { ... }` in `proven mod` without `limit N` (or with a non-obvious termination variant) -> rejected unless they know `limit N` / `while` bounds rules.
  3. Mixes `"hello"` (`Str`), `b"hello"` (`Span<u8>`), and `Array<u8>` — hitting type mismatches because `Str` is C-string pointer-oriented while `std/` operates on `Span<u8>`.
  4. **Internal vs. External Dialect Split:** Inside `compiler/`, contributors and AI agents also face C11-seed restrictions (zero `use al.std.*` `W0207`, zero `pub static let`, zero `Span = [...]` array literals) — if an AI agent reads `compiler/` files to learn `al` idioms, it copies C11-seed workarounds (`Span<u8>(stack: N)` + `pub static fun` instead of clean `std/` idioms)!
- **Consolidation Fix (Integrating `BSOTA-20/21/23`):**
  - Emit **1-line machine-applicable `help:` fix-its** directly on overflow (`use '+%' for wrapping arithmetic or add 'requires x <= ...'`), loop bounds (`add 'limit N' or use 'for i in 0..n'`), and `Str`/`Span<u8>` mismatches (`use 'b"..."' for Span<u8> or '.asBytes'`).
  - Run `al verify --suggest-specs` automatically as a hint when a `spec` fails!
  - Consolidate memory types around the **3-primitive model (`BSOTA-20`)** (`Span`/`OutputSpan`, `Array`/`Dictionary`/`Box` with `yield`/`yield mut` addressors, `ObjectPool`), retiring unused `BumpArena`/`RegionSlab`/racy `Shared<T>` so humans and AIs never guess among 8 containers.
  - Clearly stamp `compiler/` seed constraints in `al guide seed` while keeping `al guide` / `al guide agent` 100% idiomatic user `al`!

### Trap `DX28-C2` (P0): Interop "Last-Mile Glue Tax" Across C++, Swift & WASM
- **Attack:** `al`'s core compiler produces blazing-fast `.bc`, `.a`, `.dylib`, `.xcframework`, and `.wasm` artifacts — **yet every real consumer still has to hand-write brittle glue**:
  - `GeneralsX` (`C++`): `BindgenEmit` drops structs/enums to `void *` and `--cmake` lacks ThinLTO `.bc`/`.a` targets.
  - `Windscribe`/`Passepartout` (`Swift`): `al bundle --xcframework` omits `--swift` + `Package.swift`, and multi-module `--swift` output duplicates `AlSecretBytes`.
  - `Taquin`/`Sudoku`/Playground (`WASM`): `usize`=`i64` forces JS `BigInt` everywhere, and `build_wasm.sh` is `459` lines of shell + manual JS pointer math!
- **Consolidation Fix (Integrating `BSOTA-22`):**
  1. **Fix `wasm32` `usize` ABI to `i32`** in `@export("C")` trampolines (zero JS `BigInt` for `Span.count`!), plus add **`@export("wit")` + `al bindgen --wit` / `--js`** (`BSOTA-22`) and **`al bundle --wasm`** so `Taquin`/`Sudoku`/Playground drop `>80%` of their shell + JS glue!
  2. **Upgrade `BindgenEmit` to emit C/Swift `struct` & `enum` definitions** (powered by real `SemaLayout` + `BSOTA-22` bit-exact `packed(be|le)`), emit **`AlSecretBytes` once** behind `#ifndef` / shared `AlRuntime.swift`, and add `--cmake=thinlto|static|shared`!
  3. **Make `al bundle --xcframework --spm`** emit a complete drop-in Swift Package (`Package.swift` + `<name>.xcframework` + Swift wrapper target) in one command!

### Trap `DX28-C3` (P0): Playground Evaluator Semantics Drift vs. Real Compiler
- **Attack:** Every time `al` ships a new feature (`BSOTA-19..23`: `packed(be|le)`, `yield`/`yield mut`, `effects(f)`, pull/fold iterators, `throws` propagation, generics, `any Proto`), `docs-site/playground/al_playground_eval*.al` (`1,899` LOC) silently falls behind native `al` — creating a painful "works natively, broken in the browser playground" credibility gap!
- **Architectural Analysis — Two Concrete Paths to Kill Drift:**
  - **Path 1 — Compile-to-WASM-in-WASM (Zero Drift, Pure Self-Hosted Dream!):** Because `al` ALREADY compiles its pure-`al` TPDE backend (`compiler/tpde/`, `~2,055` LOC) without `libLLVM`, a small **pure-`al` WASM32 binary emitter (`compiler/tpde/wasm32.al`, ~650–900 LOC)** compiled inside `al_playground.wasm` can emit **real, executable WebAssembly bytecode** right in the browser, instantiated directly by V8/SpiderMonkey/JavaScriptCore via `WebAssembly.instantiate(emittedBytes, imports)`! That deletes `1,899` LOC of duplicated AST interpreter, guarantees **100% native semantics & native WASM JIT speed**, and proves `al` truly compiles `al -> wasm32` inside the browser with zero `libLLVM`!
  - **Path 2 — Shared `SemIR` Bytecode VM (Incremental Stepping Stone):** Lower AST -> existing `compiler/semir/` SSA IR inside `al_playground.wasm` and interpret `SemIR` (1 small VM shared with compile-time `#assert`/const-eval), eliminating AST-level duplication without writing a WASM emitter yet.
  - **Verdict:** **Path 1 (`al -> wasm32` pure-`al` TPDE-WASM emitter inside `al_playground.wasm`)** is strictly superior long-term (replaces `1,899` LOC evaluator with `~800` LOC real backend, unlocks sub-5 ms `al build --fast --target wasm32` natively too!), while keeping the current evaluator strictly frozen in maintenance mode until TPDE-WASM passes all 10 playground V8 tests!

### Trap `DX28-C4` (P1): CLI Subcommand Sprawl & Stale Agent Discoverability
- **Attack:** `46` top-level CLI subcommands (`al map`, `al show`, `al context`, `al guide`, `al doc`, `al profile`, `al audit`, `al sarif`, `al expand`, `al mutate`, `al harness`, `al cert-llvm`, `al cert-asm`, `al cert-ct`, `al verify-targets`, `al verify-witness`, `al pkg`, `al pipeline`, `al ci`, `al bundle`, `al release`, `al dev`, ...) create cognitive overload for both humans and tool-calling LLMs. Even `al guide ffi` is already out of date with shipped `--cmake`/`--swift`/`al import-c` flags!
- **Consolidation Fix:**
  - Group advanced verification/certification commands cleanly under existing verbs (`al verify --targets`, `al verify --witness`, `al cert <ct|llvm|asm|bundle>`) while keeping backwards-compatible aliases;
  - Unify agent introspection under **`al inspect <map|show|context|symbols> --json`** (keeping `al map`/`al show`/`al context` as short ergonomic aliases) + add **`al guide agent`** (a compact `< 1,500`-token deterministic machine prompt auto-synced by `al doc --sync-check`, covering syntax laws, 3-primitive buffers, `proven mod`, `spec`, `target(...)`, and CLI recipes!).

---

## Pass 4 — Consolidated DX Roadmap & Decision-Grade Refining Questions

### 4.1 How `BSOTA-19`–`BSOTA-23` Consolidate Into One Cohesive Developer Experience

| Integration Axis | Concrete Action | DX / Maintenance Payoff |
| --- | --- | --- |
| **1. Zero-Glue Interop (`C++`, `Swift`, `WASM`)** | ① Typed `struct`/`enum`/`packed(be\|le)` emission in `BindgenEmit` + `--cmake=thinlto\|static\|shared`; ② `al bundle --xcframework --spm` (deduped `AlRuntime.swift` + `Package.swift`); ③ Fix `wasm32` `usize`=`i32` in `@export("C")` + add `@export("wit")` / `al bindgen --wit\|--js` + `al bundle --wasm`. | Eliminates **~80%** of manual CMake, SwiftPM, and JS/WASM `BigInt`/offset boilerplate for `GeneralsX`, `Windscribe`/`Passepartout`, `Taquin`, and `docs-site/playground/`. |
| **2. Zero-Drift Browser Compiler (`TPDE-WASM`)** | Add pure-`al` `compiler/tpde/wasm32.al` (`~800` LOC) emitting real `.wasm` bytecode inside `al_playground.wasm`, instantiated live by browser `WebAssembly.instantiate` — retiring the `1,899`-LOC AST interpreter once parity hits `10/10` V8 tests. | **Net `-1,100` LOC** deleted, zero native-vs-playground semantics drift, AND unlocks sub-5 ms `al build --fast --target wasm32` on desktop! |
| **3. Day-1 Human & AI Onboarding** | ① Add `al new --ffi\|--wasm\|--swift` templates (`al.toml` + `[pipeline.ci]` pre-wired); ② Add `al guide agent` (`< 1.5k` tokens, CI-checked via `al doc --sync-check`) + refresh `al guide ffi\|prove\|perf`; ③ Rationalize `46` CLI branches into clear grouped namespaces; ④ 1-line fix-its on overflow/`limit`/`target(...)`/`Str`↔`Span<u8>`. | Slashes first-compile friction for new developers and raises LLM single-shot pass rate by pairing `al guide agent` with `al verify --suggest-specs` + JSON diagnostics. |
| **4. Seamless `BSOTA-19..23` Surface** | Expose `seam mod` + `al dev --hot` (instant `< 50 ms` loop), addressor `yield`/`yield mut` (natural `arr[i].append(x)`), `effects(f)` + pull/fold iterators (`.filter().map().fold()`), `packed(be\|le)` wire headers, and `.alcert` proof bundles through the **exact same 5 core everyday commands**: `al new`, `al dev --hot`, `al verify`, `al test`, `al bundle`. | Zero new memory wrapper types, zero extra mental models, one coherent `al.toml` + `al pipeline` workflow from Day 1 prototype to verified multi-arch release. |

### 4.2 Three Sharp Decision-Grade Refining Questions for the User

1. **Playground Long-Term Architecture — Pure-`al` `TPDE-WASM` Emitter vs. Keeping the AST Evaluator:**
   To permanently eliminate the `1,899`-LOC playground evaluator drifting from native `al`, should we build a small pure-`al` **`compiler/tpde/wasm32.al` bytecode emitter (~800 LOC)** so `al_playground.wasm` literally compiles user `al` code to real `.wasm` bytecode executed natively by the browser's V8/JSC JIT (and also gives desktop `al build --fast --target wasm32`), **OR** keep expanding the pure-`al` AST interpreter incrementally?
2. **Interop Packaging Scope — First-Class `al bundle --xcframework --spm` & `al bundle --wasm` + Typed Struct/Enum `BindgenEmit`:**
   For real-world consumers (`GeneralsX` C++ ThinLTO, `Windscribe`/`Passepartout` Swift/iOS, `Taquin`/Browser WASM), should we prioritize **① `BindgenEmit` typed `struct`/`enum`/`packed` + CMake ThinLTO**, **② `al bundle --xcframework --spm` (emitting `Package.swift` + deduplicated `AlSecretBytes`)**, and **③ `wasm32` `usize=i32` + `al bindgen --wit/--js` + `al bundle --wasm`** as a unified v1.0 interop wave — or pick a subset first?
3. **CLI & AI-Agent Rationalization (`46` Subcommands + `al guide agent`):**
   Should we consolidate the `46` top-level CLI subcommands into clean grouped verbs (e.g., `al cert <ct|llvm|asm|bundle>`, `al inspect <map|show|context|symbols> --json`, keeping short aliases for backwards compatibility) AND ship a CI-synced **`al guide agent`** (`< 1,500` tokens) + `al new --ffi|--wasm|--swift` templates, **OR** keep all top-level CLI subcommands flat as-is and only add `al guide agent` + refreshed `al guide` topics?

---

## Primary References Cited

1. **Empirical Programming Language Syntax:** A. Stefik, S. Siebert — *An Empirical Investigation into Programming Language Syntax*, ACM Transactions on Computing Education (TOCE), Vol. 13, No. 4, Art. 19 (Nov 2013), DOI: `10.1145/2534973` · summarized with primary bibliography at [quorumlanguage.com/evidence.html](https://quorumlanguage.com/evidence.html).
2. **Static Typing vs. API Documentation & Build Errors:** S. Endrikat, S. Hanenberg, R. Robbes, A. Stefik — *How do API documentation and static typing affect API usability?*, ICSE 2014 (pp. 632–642); H. Seo et al. — *Programmers' build errors: a case study (at Google)*, ICSE 2014 (pp. 724–734); B. A. Becker et al. — *Effective compiler error message enhancement*, CSE 2016 · indexed at [quorumlanguage.com/evidence.html](https://quorumlanguage.com/evidence.html).
3. **MultiPL-E:** F. Cassano, J. Gouwar, D. Nguyen, S. Nguyen, L. Phipps-Costin, D. Pinckney, M.-H. Yee, Y. Zi, C. J. Anderson, M. Q. Feldman, A. Guha, M. Greenberg, A. Jangda — *MultiPL-E: A Scalable and Extensible Approach to Benchmarking Neural Code Generation*, IEEE TSE 2023 · [arXiv:2208.08227](https://arxiv.org/abs/2208.08227).
4. **EvalPlus:** J. Liu, C. S. Xia, Y. Wang, L. Zhang — *Is Your Code Generated by ChatGPT Really Correct? Rigorous Evaluation of Large Language Models for Code Generation*, NeurIPS 2023 · [arXiv:2305.01210](https://arxiv.org/abs/2305.01210).
5. **Swift C++ Interoperability Documentation:** Swift.org — *Mixing Swift and C++* (`module.modulemap`, `SWIFT_NONCOPYABLE`, `SWIFT_COMPUTED_PROPERTY`, borrowing containers) · [swift.org/documentation/cxx-interop/](https://www.swift.org/documentation/cxx-interop/).
6. **WebAssembly Component Model & WIT Reference:** Bytecode Alliance — *WIT Reference* (`record`, `variant`, `option`, `result`, `list`, `resource` `own`/`borrow`, Canonical ABI) · [component-model.bytecodealliance.org/design/wit.html](https://component-model.bytecodealliance.org/design/wit.html).
7. **Cross-Referenced Internal Studies (`BSOTA-19`–`BSOTA-23`):** `docs/research/bsota_seam_hot_reload_and_migrate.md`, `bsota_yield_projections_and_regions.md`, `bsota_effect_poly_existentials_fusion.md`, `bsota_packed_bitfields_and_wit_abi.md`, `bsota_verified_simd_equiv_and_amx.md`.
