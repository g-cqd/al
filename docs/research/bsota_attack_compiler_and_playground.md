# 4p-bSOTA-33: Adversarial Red-Team Attack on `al` Compiler Architecture, `*_synth.al` Text Rewriters, `500`L Compression, Diagnostics/LSP & Deleting `1,699`L `al_playground_eval*.al`

- **Audit Baseline:** `al` commit `4345beae` (post-Wave 52, 16/16 CI green, `309` non-test `compiler/**/*.al` files)
- **Scope:** Compiler front-end/lowering architecture (`compiler/emit/*_synth*.al`, `compiler/driver/al_derive.al`), `W0001` (`<= 500`L) horizontal compression, diagnostic accuracy / multi-error recovery / `al lsp 2.0`, and the browser playground dual-backend (`compiler/tpde/wasm32*.al` vs `docs-site/playground/al_playground_eval*.al`)
- **Methodology:** 4-Pass Best-of-State-of-the-Art (4p-bSOTA) adversarial engineering audit combining primary external compiler literature (Pass 1), reproducible live experiments and static telemetry against `4345beae` (Pass 2), ruthless triage separating real pre-1.0 defects from churn (Pass 3), and a sequenced C11-seed-safe Wave 54+ strangler-fig remediation plan (Pass 4).

---

## Executive Summary (Red-Team Verdict)

At `4345beae`, `al`'s compiler compiles itself in `< 80 ms` (`al check --auto compiler/driver/al_cli.al`: `281` files, `7,171` functions, `79.37 ms`), proves `465+` RUP-certified theorems, and achieves `1.09 ms` zero-LLVM `wasm32` builds. However, adversarial testing exposed **five concrete architectural liabilities** that actively harm correctness, IDE usability, and long-term maintainability:

1. **Pre-Parse Raw-Byte Text Rewriters (`9` in-place mutators in `DriverDerive`, `6,681` LOC across `17` `compiler/emit/*_synth*.al` + `al_derive.al`) Corrupt Source Locations, Break Nested Constructs, and Blind `al lsp 2.0`:**
   - **Live +31-line / +3-line Diagnostic Drift:** A `6`-line file using `@threadLocal` reports an error on **line 36** (`--> file.al:35:9`); an `18`-line file using `@propertyWrapper` drifts by `+3` lines (`line 17 -> line 20`).
   - **Live Silent Check Pass / Build Crash on Nested Closures:** `ExprSugarSynth` silently ignores nested capture closures (`outer` containing `inner`), passing `al check` with `0 errors` before crashing `al build` with `E0301` on a phantom line `13` of a `10`-line file.
   - **Live `al lsp 2.0` Blindness:** `DriverLsp.analyzeSourceToBag` never runs `DriverDerive`, producing false red squiggles on every `@propertyWrapper`, `@resultBuilder`, `@threadLocal`, `\.keypath`, `any Proto`, `macro ... -> Code`, and `@derive(...)` file.
2. **Browser Playground `[WASM JIT]` Currently Covers Only `1` of `7` Runnable Presets (`14.3%`), Leaving `1,699` LOC of `al_playground_eval*.al` Alive:**
   - Live Node.js V8 probing of all `8` presets in `docs-site/playground/index.html` shows only `lint` (and broken-spec `liar`) compiles via `pg_compile_wasm` today; `contracts`, `float`, `closures`, `structs`, `enums`, and `collatz` all return `0` bytes and fall back to `PlaygroundEval`.
   - **Crucial empirical finding:** Stripping only `IO.println("...\(x)...")` immediately makes `contracts` (`528 B`) and `float` (`1,294 B`, including `newtonSqrt`, `.abs`, `f32 as f64`, `-0.0`, `bitPattern`) compile to valid `.wasm` **today**! Closing the exact remaining `5`-item delta (`~360` LOC in `TpdeWasm32`) lets us **permanently delete all `1,699` LOC of `al_playground_eval*.al`** (net **`~ -1,340` LOC** and zero dual-semantics drift!).
3. **Diagnostic & Parser Recovery Blind Spots Hurt Real-World DX:**
   - **Single-Error Parser Bailout:** `3` independent syntax errors in `3` separate functions emit only **1** error (`fileMeta[32_782..32_783]` holds a single `failPlus1`/`errTokPlus1` slot).
   - **Misrouted `E0102` Ownership Code + Wrong Span on Unbound Identifiers:** Calling `unknown1()` prints raw stderr `unbound identifier 'unknown1'` AND then emits `error[E0102]: ownership, linear-type, or immutability violation` pointing at the *enclosing function name* (`pub fun f1`) instead of `E0301` at `unknown1`.
   - **Single-Buffer `al lsp 2.0`:** `DriverLsp` holds only one `docBuf`/`uriBuf` pair; opening a second tab overwrites unsaved edits of the first.
   - **Bonus Soundness Finding:** In a `proven mod` with zero `unsafe`, `let x: i64 = "wrong"` passes `al check` with `0 errors` and emits `@UnsafeRawBuffer__pointerToU64(ptr @.str.0)` in LLVM IR!
4. **Horizontal Compression Under `W0001` (`<= 500`L):** `75` of `309` non-test compiler files (`24.3%`) sit at `490–500`L, and **`36` files (`11.7%`)** exhibit severe horizontal minification (`>= 40` lines exceeding `120` chars, led by `llvm_lower_call.al` with `96` >120ch lines and `existential_synth.al` with `42` single-line multi-statement brace blocks).

---

## Pass 1: Primary External Compiler Architecture Literature

| System / Paper | Key Architectural Pattern | Direct Lesson for `al` |
|---|---|---|
| **`rustc` Pipeline & HIR** ([rustc-dev-guide: Overview](https://rustc-dev-guide.rust-lang.org/overview.html), [HIR](https://rustc-dev-guide.rust-lang.org/hir.html)) | Source -> TokenStream -> AST -> **Macro Expansion on TokenTrees/AST** -> HIR (desugared AST with stable `DefId`/`HirId`) -> THIR -> MIR (CFG for borrowck/opts) -> LLVM. Desugaring (`for`, `async fn`, `?`) happens during AST->HIR lowering, **never** by mutating raw source text. | Keep user source bytes **immutable** after disk load. Desugar `ExprSugar`, `KeyPath`, `Existential`, `PropertyWrapper`, `Tls` on **AST / AL-MIR**, not raw UTF-8 text. |
| **`rustc` Macro Expansion & Hygiene** ([rustc-dev-guide: Macro Expansion](https://rustc-dev-guide.rust-lang.org/macro-expansion.html)) | Macros operate on delimited `TokenTree`s and integrate `AstFragment`s with `Span = (byte_lo, byte_hi, SyntaxContext)`. Three hierarchies (`ExpnData::parent`, `SyntaxContext`, `ExpnData::call_site`) preserve exact original file:line:col and macro backtraces — eliminating line-number drift permanently. | Even while `al` retains source-generating derives (`Codable`, `PackedCodec`, `ProcMacro`), every synthetic fragment must attach to an **out-of-band `ExpnTable` / `callSiteSpan`** or append-only virtual buffer so original file line numbers **never shift**. |
| **`rustc` Diagnostics & Recovery** ([rustc-dev-guide: Errors & Lints](https://rustc-dev-guide.rust-lang.org/diagnostics.html)) | Primary spans point to the **smallest offending token**; parser recovers by parsing a superset grammar into `ExprKind::Err` so multiple syntax errors report in one pass; every `Diagnostic` maps 1:1 to its true error code (never piggybacking unbound-ident onto borrowck) and carries `Applicability::MachineApplicable` for JSON/LSP quick fixes. | Fix `al`'s `OwnershipStmts` -> `E0102` misclassification, report offending token spans (not `fnTok`), and accumulate up to `N` parse errors per file via declaration-boundary resynchronization (`pub`/`fun`/`struct`/`enum`/`test`). |
| **Swift SIL & OSSA** ([Swift SIL.md](https://raw.githubusercontent.com/swiftlang/swift/main/docs/SIL/SIL.md)) | Parser -> Sema -> **SILGen (raw SIL)** -> mandatory diagnostics/definitive-init -> canonical SIL (OSSA ownership + formal vs lowered types + witness tables for `any P`) -> IRGen. Every SIL instruction carries `sil_loc` (`file:line:col`) and `sil_scope`. Existentials (`any P`) and property wrappers desugar in Sema/SILGen with exact AST source locations, never pre-parse string rewriting. | `al`'s `ExistentialSynth` (witness tables), `PropertyWrapperSynth`, and `ResultBuilderSynth` belong in Sema/AL-MIR lowering (or token-stream AST expansion with `originTok`), not raw byte splicing. |
| **Zig Front-End & Language Design** ([Zig Language Reference](https://ziglang.org/documentation/master/)) | Single-line `//` comments allow line-independent lexing; `comptime` executes on typed IR (ZIR -> AIR) with full reference traces (`file:line:col`) and zero text preprocessors; explicit casts (`@as`, `@intCast`) prohibit implicit pointer-to-integer coercion (`"str"` cannot silently become `i64`). | Ban implicit `Str -> i64` pointer-to-integer coercion in `proven mod` (`UnsafeRawBuffer.pointerToU64` must require explicit `unsafe`), and keep all compile-time evaluation AST/IR-backed. |
| **TPDE (CGO 2026 / TU Munich)** ([arXiv:2505.22610](https://arxiv.org/abs/2505.22610)) & **V8 Liftoff** ([v8.dev/blog/liftoff](https://v8.dev/blog/liftoff)) | Single-pass SSA-to-machine/bytecode lowering achieves **8–24x faster compilation** than LLVM `-O0` while avoiding dual-interpreter semantics (V8 explicitly notes a Wasm interpreter was **20x+ slower** and unnecessary once single-pass baseline compilation exists). | Matches `al`'s `TpdeWasm32Enc` (`1.09 ms` zero-LLVM!) directly: extending `TpdeWasm32` to cover linear-memory structs, `Span`, `Optional`, `IO.println` interpolation, and `call_indirect` closures lets us **delete the entire `1,699`L AST interpreter** and run 100% of playground presets on one compiler backend. |
| **WebAssembly 2.0 + GC Types** ([Wasm GC Spec: Types](https://webassembly.github.io/gc/core/syntax/types.html)) | Distinguishes transparent linear-memory number types (`i32`/`i64`/`f32`/`f64`) from opaque GC heap types (`struct`/`array`/`funcref`). Linear-memory structs + `Table` (`funcref`) + `call_indirect` work universally in **WebAssembly 1.0** (Safari, Firefox, Chrome, Node V8, Wasmtime) without requiring WasmGC flags. | For `TpdeWasm32`, lower `al` structs/Spans/Optionals/closures using **WebAssembly 1.0 shadow-stack linear memory + `Table`/`call_indirect`** — 100% compatible with `al`'s zero-GC value semantics and every browser/WASI runtime. |

---

## Pass 2: Ruthless Empirical Audit at Commit `4345beae`

### 2.1 Audit of All `19` `*_synth.al` Rewriters & `DriverDerive` (`6,681` LOC of Source Synthesis)

Inventory of every `*synth*` file in `compiler/` (`8,556` LOC gross; **`6,681` LOC** of actual source-text synthesizers excluding `llvm_synth_tok.al` [`288`L, stateless LLVM token classifier], `al_capi_synth.al` [`423`L, C-API symbol table], `layout_synth.al` [`304`L, bit-packed layout verifier], `simd_dfa_synth.al` [`223`L, SIMD verifier], and `t_protocol_synthesis_and_props.al` [`59`L, test]):

| File (`compiler/`) | LOC | Architecture | Uses `lexTokenize`? | Skips Comments? | Skips Strings? | Shifts User Line Numbers? |
|---|---:|---|:---:|:---:|:---:|:---:|
| `driver/al_derive.al` | 466 | Orchestrator (`replaceWithExpanded` + append-only) | Yes | N/A | N/A | Triggers all below |
| `emit/synth_core.al` | 440 | Shared byte-scan/emit helpers | No | Partial | Partial | Helper |
| **Category A: Append-Only Synthesizers (`2,521` LOC — Safe Line Numbers)** | | | | | | |
| `emit/value_derive_synth.al` | 332 | Post-parse AST -> appends `extend S` at EOF | **Yes** | Yes | No | **No** (appends at EOF) |
| `emit/codable_synth.al` (+ `_json` 446, `_wire` 393) | 1,324 | Post-parse AST -> appends `extend S` at EOF | **Yes** | Yes | No | **No** (appends at EOF) |
| `emit/packed_codec_synth.al` | 339 | Post-parse AST -> appends `extend S` at EOF | **Yes** | No* | No* | **No** (appends at EOF) |
| `emit/observable_synth.al` | 208 | Post-parse AST -> appends `extend S` at EOF | **Yes** | No* | No* | **No** (appends at EOF) |
| `emit/attr_synth.al` (+ `optionset_synth.al` 240) | 656 | Raw-byte scan -> appends `extend` at EOF | **No** | Yes | **No** | **No** (appends at EOF) |
| **Category B: Pre-Parse In-Place Raw-Byte Text Mutators (`3,586` LOC — High Risk!)** | | | | | | |
| `emit/existential_synth.al` | 499 | In-place text rewrite (runs **2x**: per-file + universe) | **No** | Yes | Yes | **YES** (rewrites signatures/calls) |
| `emit/ffi_export_synth.al` | 498 | In-place `@export(...)` strip + wrapper injection | **No** | **NO** | Yes | **YES** |
| `emit/expr_sugar_synth.al` | 454 | In-place closure `{ [a] ... }` rewrite (runs **2x**!) | **No** | Yes | Yes | **YES (+7L proven!)** |
| `emit/proc_macro_synth.al` | 386 | In-place `macro ... -> Code` byte expansion | **No** | **NO** | Yes | **YES** |
| `emit/result_builder_synth.al` | 380 | In-place `@Builder` body rewrite | **No** | Yes | Yes | **YES** |
| `emit/property_wrapper_synth.al` | 349 | In-place `@Wrapper var` rewrite | **No** | Yes | Yes | **YES (+3L proven!)** |
| `emit/dynamic_synth.al` | 341 | In-place `@dynamicMemberLookup`/`Callable` rewrite | **No** | Yes | Yes | **YES** |
| `emit/keypath_tls_synth.al` | 338 | In-place `\Type.field` & `[keyPath:]` rewrite | **No** | Yes | Yes | **YES** |
| `emit/tls_synth.al` | 249 | In-place `@threadLocal var` rewrite | **No** | Yes | Yes | **YES (+31L proven!)** |

*\*`packed_codec_synth.al` and `observable_synth.al` use `lexTokenize` (so the lexer skips comments/strings automatically).*

#### Live Reproduced Failures in Category B Rewriters (`4345beae`)

1. **Failure 1 — `+31` Line-Number Drift in `TlsSynth` (`compiler/emit/tls_synth.al`):**
   - Input (`6`-line file): `@threadLocal var counter: i64 = 1` on line 3; `unknownAfterTls()` on **line 5**.
   - Live `al check` output:
     ```text
     al check: line 36: unbound identifier 'unknownAfterTls'
     error[E0102]: ownership, linear-type, or immutability violation
       --> /tmp/rt_tls_poison.al:35:9
        |
     35 | pub fun buggyAfterTls() -> i64 {
     ```
   - `DriverDerive.replaceWithExpanded` replaced `srcPool[fi]` in-place with a 37-line synthesized file; `DriverDiag` then rendered the **synthesized line 35** while printing the original filename `/tmp/rt_tls_poison.al` (which only has 6 lines!).
2. **Failure 2 — `+3` Line-Number Drift in `PropertyWrapperSynth` (`compiler/emit/property_wrapper_synth.al`):**
   - Input (`18`-line file): `@Clamped var n: i64 = 5` on line 13; `unknownAfterPw()` on **line 17**.
   - Live `al check` output: `al check: line 20: unbound identifier 'unknownAfterPw'` and `--> /tmp/rt_pw_drift.al:19:9` (`+3` lines off!).
3. **Failure 3 — Silent `al check` Pass + `al build` Crash on Nested Capture Closures (`compiler/emit/expr_sugar_synth.al`):**
   - Input (`10`-line file): `let outer = { [a] (_ x: i64) -> i64 in let b: i64 = a +% x; let inner = { [b] (_ y: i64) -> i64 in b *% y }; inner(2) }`.
   - Live `al check`: **`0 errors` (false negative!)**.
   - Live `al build`: **`error[E0301]: unbound identifier in expression --> /tmp/rt_nested_cls.al:13:28`** (phantom line 13 in a 10-line file!). Single-pass text rewriting lifted `outer` into a struct method and left `inner` un-expanded.
4. **Failure 4 — Redundant Byte Scans & Double Execution in `al_derive.al`:**
   - `al_derive.al` invokes `ExprSugarSynth.containsExprSugar` + `expandSource` **twice** (lines 251–253 and 313–315) and `ExistentialSynth.containsAnyProtocol` **twice** (per-file at line 317 + whole-universe at line 357), plus `11` separate raw-byte scans per source file on every `al check` / `al build`.
   - Across `compiler/driver/al_cli.al` (`281` files), `parse+sema` (which includes `DriverDerive`) accounts for **`56.03 ms` of `79.37 ms` (`70.6%`)** of total `al check` wall-clock time.
5. **Failure 5 — `al lsp 2.0` Does Not Run `DriverDerive`:**
   - `DriverLsp.analyzeSourceToBag` (`compiler/driver/al_lsp.al:210–228`) lexes and parses raw editor bytes directly. Any user file containing `@propertyWrapper`, `@resultBuilder`, `@threadLocal`, `\.keypath`, `any Proto`, `macro ... -> Code`, or `@derive(Codable)` gets **broken IDE diagnostics**, while running `DriverDerive` as-is would shift every squiggle by `+3` to `+31` lines!

---

### 2.2 Audit of the `75` Non-Test Compiler Files at `490–500`L (`W0001` Compression)

Measured across all **`309`** non-test `compiler/**/*.al` files at `4345beae`:

| LOC Bucket | File Count | Share |
|---|---:|---:|
| `<= 250` L | 62 | 20.1% |
| `251–400` L | 93 | 30.1% |
| `401–489` L | 79 | 25.6% |
| **`490–500` L (ceiling-hugging)** | **75** | **24.3%** |
| `> 500` L | 0 | 0.0% |

Of the **`75`** files squeezed into `490–500`L, **`36` files (`11.7%` of the compiler)** exhibit severe artificial horizontal compression (`>= 40` lines exceeding `120` characters):

| Rank | File (`compiler/`) | LOC | Avg Line Len | `> 120`ch Lines | Dense Multi-Stmt `{ ... }` Lines | Diagnosis |
|---:|---|---:|---:|---:|---:|---|
| 1 | `emit/llvm_lower_call.al` | 499 | 66.5 | **96** | 12 | Overloaded call dispatcher; needs split into built-in vs user/method call lowering |
| 2 | `driver/al_capi_neon.al` | 499 | 73.8 | **91** | 10 | Repetitive C-API intrinsic binding tables (data-driven table shrinks it cleanly) |
| 3 | `driver/al_capi_rt.al` | 499 | 70.7 | **91** | 16 | Runtime symbol declaration hub; split runtime math/mem vs sync/IO |
| 4 | `emit/llvm_prim_props.al` | 498 | 71.0 | **90** | 29 | Dense one-line `if ... { ... }` arms to stay at 498L |
| 5 | `driver/al_capi_rt_buf.al` | 493 | 68.3 | **79** | 7 | C-API runtime buffer helper declarations |
| 6 | `verify/checker_walk.al` | 498 | 66.8 | **79** | 22 | Core AST check walker; compressed conditionals |
| 7 | `emit/llvm_lower_expr.al` | 497 | 62.3 | **79** | 21 | Expression lowering dispatcher |
| 8 | `emit/c11_ast.al` | 496 | 64.7 | **78** | 34 | C11 seed emitter; heavy one-line block packing |
| 9 | `verify/ownership_stmts.al` | 496 | 58.8 | **72** | 19 | Ownership statement checker (also mixes unbound-ident errors!) |
| 10 | `verify/ownership.al` | 497 | 63.0 | **71** | 25 | Ownership core |
| 11 | `emit/existential_synth.al` | 499 | 65.7 | **59** | **42** | Highest single-line brace-packing density in the entire repo |
| 12 | `driver/al_diag.al` | 497 | 61.9 | **61** | 20 | Diagnostic orchestrator; squeezed at 497L |

**Crucial distinction:** Roughly half of the 75 files (`39` files) are well-formatted `490–500`L modules that simply landed near the cap, whereas **`~12–15` hot architectural files** (`llvm_lower_call.al`, `llvm_prim_props.al`, `checker_walk.al`, `ownership_stmts.al`, `existential_synth.al`, `al_diag.al`, `al_lsp.al`, `al_capi_rt.al`) were visibly mangled horizontally to dodge `W0001`.

---

### 2.3 Audit of `TpdeWasm32` vs `1,699` LOC `al_playground_eval*.al`

Current browser playground source footprint (`2,271` LOC total):
- `docs-site/playground/al_playground_eval.al` (`488`L)
- `docs-site/playground/al_playground_eval_ops.al` (`494`L)
- `docs-site/playground/al_playground_eval_fp.al` (`407`L)
- `docs-site/playground/al_playground_eval_cls.al` (`310`L)
  - **Subtotal pure-`al` AST interpreter to DELETE: `1,699` LOC**
- `docs-site/playground/al_playground_hl.al` (`328`L) — keep (real-lexer `pg_tokenize` syntax highlighter)
- `docs-site/playground/al_playground_wasm.al` (`244`L) — keep (WASM ABI bridge)

#### Live Node.js V8 Preset Coverage Audit (`4345beae`)

| Playground Preset | `pg_check_verify` Fails | Raw `pg_compile_wasm` Bytes | Without `IO.println("...\(...\)")` | Exact Missing Lowering in `TpdeWasm32` |
|---|---:|---:|---:|---|
| `lint` | 0 | **226 B** (`valid`) | **226 B** | **NONE — Already `[WASM JIT]`!** |
| `liar` | 1 | **128 B** (`valid`) | **128 B** | **NONE** (expected verify failure) |
| `contracts` | 0 | `0` (fallback!) | **528 B** (`valid`) | **ONLY** `IO.println` string interpolation (`"clamped score = \(s)"`)! |
| `float` | 0 | `0` (fallback!) | **1,294 B** (`valid`) | **ONLY** `IO.println` string interpolation! (`newtonSqrt`, `.abs`, `f32 as f64`, `-0.0`, `.bitPattern` ALREADY compile!) |
| `collatz` | 0 | `0` (fallback!) | `0` | 1) `IO.println` interpolation; 2) Static struct method registration/call (`MathBox.collatzSteps`: `registerBinRec` skips `ownerTok != 0xFFFF_FFFF` & `rewriteCall` requires `ot == 0xFFFF_FFFF`!). |
| `structs` | 0 | `0` (fallback!) | `0` | 1) `IO.println` interpolation; 2) Struct methods & `mutating` `&self` pointer; 3) `op == 36/37/38` (`structNew1/2`/`fieldGet`), `op == 41/42/43` (`objectZero`/`Set`/`Get`), stack `Span<i64>(stack: 8)` + array literal `[10, 20, 30]`. |
| `enums` | 0 | `0` (fallback!) | `0` | 1) `IO.println` interpolation; 2) `Optional` `{ isSome, val }` (`op == 36/37/38` — shared with `structs`!) + `while let` + `??`; (raw-value `enum` + `switch` already lower to `i64` + `icmp`/`br`!). |
| `closures` | 0 | `0` (fallback!) | `0` | 1) `IO.println` interpolation; 2) Run `ExprSugarSynth.expandSource` (or AST closure pass) before `LlvmBinEmit` in `pg_compile_wasm`; 3) WebAssembly `Table` (`id = 4`) + `Element` (`id = 9`) + `call_indirect` (`0x11`) for `fn: (i64) -> i64` + trailing closure `{ x in x +% 1 }`. |

**Key Insight:** `al_playground_eval*.al` (`1,699` LOC) is NOT defending a giant language gap — **2 of the 6 failing presets (`contracts`, `float`) are blocked literally ONLY by `IO.println` interpolation**, `collatz` needs ~35 LOC of `(ownerTok, nameTok)` method dispatch, and `structs`/`enums`/`closures` share just **three** WebAssembly 1.0 primitives (`structNew`/`fieldGet`/`object*` on shadow stack, `IO.println` segmented print, and `Table`/`call_indirect`). Total implementation cost in `compiler/tpde/wasm32_agg.al` (`proven mod`, `<= 420`L): **`~380` LOC** -> deletes **`1,699` LOC** (**net `-1,319` LOC**, shrinks `al_playground.wasm` by `~90–120 KiB`, and makes **8/8 presets 100% native `[WASM JIT]`**!).

---

### 2.4 Audit of `DiagBag`, `al_diag.al`, `al_lsp 2.0`, & Parser Error Recovery

| Blind Spot | Location | Live Reproduction at `4345beae` | Severity |
|---|---|---|---|
| **1. Unbound identifier misclassified as `E0102` ownership error + wrong span** | `compiler/driver/al_diag.al:277` + `compiler/verify/ownership_stmts.al` | `pub fun f1() -> i64 { unknown1() }` prints duplicate raw `al check: line 3: unbound identifier 'unknown1'` AND `error[E0102]: ownership, linear-type, or immutability violation` pointing at `f1` (col 9), not `unknown1` (col 23). | **P0 (User-facing lie!)** |
| **2. Parser stops at 1st syntax error (zero multi-error recovery)** | `compiler/ast/ast_mod.al` (`st[3]`) + `compiler/driver/al_diag.al:244` (`fileMeta[32_782..32_783]`) | File with 3 broken functions (`@@@`, `$$$`, `???` on lines 4, 9, 14) emits **only line 4**; lines 9 and 14 vanish until fixed one-by-one. | **P1 (Major DX drag)** |
| **3. Implicit `Str -> i64` pointer-to-integer coercion in `proven mod` without `unsafe`** | `compiler/verify/checker_walk.al` + `compiler/emit/llvm_expr_emit.al` | `proven mod rt; pub fun f() -> i64 { let x: i64 = "wrong"; x }` passes `al check` (`0 errors`) and emits `call i64 @UnsafeRawBuffer__pointerToU64(ptr @.str.0)`! | **P0 (Type-safety hole!)** |
| **4. `al lsp 2.0` single-document buffer & zero `DriverDerive` / semanticTokens** | `compiler/driver/al_lsp.al:253–262` (`docBuf`, `uriBuf`) | Opening file `B.al` clobbers `A.al`'s unsaved in-memory buffer; no `textDocument/semanticTokens/full` (even though `PlaygroundHighlight.tokenize` already exists as a `proven` `no_alloc` 8-class tokenizer!); no `DriverDerive` support. | **P1 (IDE readiness)** |

---

## Pass 3: Adversarial Red-Team Challenge & Priority Triage

An honest red team must attack **its own recommendations** to avoid destabilizing `al` before 1.0 or breaking the C11 seed (`al_seed.c` bootstrap invariants):

### What We MUST NOT Do (Unnecessary Churn / High Risk)
1. **Do NOT rewrite all `17` `*_synth*.al` files in one "big-bang" HIR rewrite before 1.0.**
   - Category A append-only synthesizers (`ValueDeriveSynth`, `CodableSynth`, `PackedCodecSynth`, `ObservableSynth`, `AttrSynth`, `OptionSetSynth` — `2,521` LOC) ALREADY parse cleanly and append `extend T` at EOF with **zero line-number drift**! Rewriting them into AST-fragment builders gives negligible DX gain while risking regressions in JSON/Protobuf/TOML/YAML/`@packed` codecs and C11 seed parity.
2. **Do NOT raise or abolish the `W0001` (`<= 500`L) lint rule, and do NOT mass-churn all `75` files at `490–500`L.**
   - Keeping `<= 500`L forces modular architecture; the real culprit is *unconstrained horizontal line packing*. Only split the top `~6–8` worst-mangled core files opportunistically when touching them, and add a warn-level line-length / `al fmt --check` guard so new code splits cleanly instead of minifying.
3. **Do NOT adopt WasmGC in `TpdeWasm32`.**
   - `al` is a zero-GC systems language with deterministic value/Span layouts. WebAssembly 1.0 linear memory + `Table`/`call_indirect` preserves 100% ABI fidelity with native `al` and works in every browser, Node.js, and WASI runtime without feature flags.

### What ACTUALLY Hurts Correctness, Soundness, and DX (Highest ROI, Strangler-Fig Order)
1. **P0 — Fix the Type-Safety Hole & Misleading Diagnostics FIRST:**
   - Reject implicit `Str -> i64`/`u64` coercion in `proven mod` (unless explicit `unsafe { UnsafeRawBuffer.pointerToU64(...) }`).
   - Fix `OwnershipStmts` / `DriverDiag.diagOneFn` so unbound identifiers emit **`E0301` at the exact offending identifier token** (eliminating the false `E0102` ownership error and duplicate stderr line).
2. **P0 — Delete `1,699` LOC `al_playground_eval*.al` by Upgrading `TpdeWasm32` to 8/8 Presets (`~ -1,319` Net LOC!):**
   - Immediate, self-contained win with zero risk to native LLVM/C11 compilation (`compiler/tpde/wasm32*.al` is isolated!).
   - Guarantees 100% semantic parity between browser playground and `al build --fast --target wasm32` — **one compiler, zero duplicate interpreter**.
3. **P1 — Eliminate Source Line-Number Drift & Comment/Nested Bugs in Category B `*_synth.al` via Strangler-Fig:**
   - **Step 1 (Immediate, `< 150` LOC, fixes ALL 9 Category B rewriters at once!):** Record a compact per-file **Line-Map / `ExpnMap` (`origLineOfExpandedLine`)** in `DriverDerive.replaceWithExpanded` (and keep `origSrc` intact for diagnostic snippet rendering!), delete the duplicate `ExprSugarSynth` pass in `al_derive.al:313–315`, and make `FfiExportSynth`/`ProcMacroSynth` token-stream aware (`lexTokenize`) so comments/strings can never poison them! That fixes the `+31`L `TlsSynth` drift, `+3`L `PropertyWrapperSynth` drift, and unlocks `DriverDerive` safely inside `al lsp 2.0` **immediately**.
   - **Step 2 (Strangler-Fig Retirement of the 3 Most Fragile Text Mutators — BSOTA-25 F3–F5 order):**
     1. Retire `FfiExportSynth` (`498`L) into direct `@export` AST attribute handling in `SemaTable`/`LlvmBinEmit` (already partially present for `@export("C")`!).
     2. Retire `ExprSugarSynth` (`454`L) into AST/AL-MIR closure lowering (fixing nested capture closures permanently and making `TpdeWasm32` handle closures without text rewriting!).
     3. Retire `TlsSynth` (`249`L) & `KeyPathTlsSynth` (`338`L) into direct AST/LLVM lowering.
4. **P1 — Multi-Error Parser Recovery + Multi-Document `al lsp 2.0` + `semanticTokens`:**
   - Add declaration-boundary error recovery (`syncToTopLevelDecl`) in `AstModParser` recording up to `8` parse error tokens per file in `DiagBag`.
   - Upgrade `al lsp 2.0` from 1 `docBuf` to a fixed 16-slot LRU open-document table + wire `textDocument/semanticTokens/full` directly to `PlaygroundHighlight.tokenize` (shared into `compiler/lexer/` so CLI, LSP, and WASM Playground share **one** real-lexer highlighter!).

---

## Pass 4: Concrete Subatomic Wave 54+ Execution Plan

All waves below strictly obey C11-seed safety (`al emit-c --auto` + `clang -std=c11 -Wpedantic -Werror`), `<= 500`L/file, `CC <= 12`, and `0` `al lint` violations under `ruleMask = 8191`:

| Wave / Task | Scope & Exact Files | Projected Net LOC | Verification & Risk Guard |
|---|---|---:|---|
| **Wave 54A (`P0` Soundness & Diagnostic Honesty)** | `compiler/verify/checker_walk.al` (+ split helper if needed), `compiler/verify/ownership_stmts.al`, `compiler/driver/al_diag.al`, `compiler/lint/diag_codes.al`, NEW `compiler/tests/t_diag_exact_unbound_and_str_ty.al` | `+40`L | 1) Reject implicit `Str -> i64`/`u64` in `proven mod` (guard compiler self-host C-interop sites first!). 2) Return distinct error tag + offending `tokIdx` from `OwnershipStmts` so `unknown1()` emits `E0301` at `unknown1` with zero duplicate raw stderr. |
| **Wave 54B (`P0` Delete `1,699`L `al_playground_eval*.al` — 8/8 `[WASM JIT]`)** | NEW `compiler/tpde/wasm32_agg.al` (`proven mod`, `<= 420`L: `IO.println` segmented interpolation, `(ownerTok, nameTok)` struct/static methods, shadow-stack `structNew`/`fieldGet`/`object*`/`Span` + `Optional`, `Table`/`call_indirect` closures), `compiler/tpde/wasm32{,_ext}.al`, `docs-site/playground/al_playground_wasm.al`, **DELETE** `docs-site/playground/al_playground_eval{,_ops,_fp,_cls}.al` (`-1,699`L), `docs-site/playground/{build_wasm.sh,index.html}`, `docs-site/Sources/Site/PlaygroundPage.swift` | **`-1,300`L net!** | Node.js V8 test proves **all 7 runnable presets** (`contracts`, `float`, `closures`, `structs`, `enums`, `collatz`, `lint`) compile to valid `.wasm` via `pg_compile_wasm` and execute natively in V8 with exact output; `al_playground.wasm` shrinks by `~100 KiB`; `Site check` `0` errors. |
| **Wave 54C (`P1` Zero Line-Drift `ExpnLineMap` + Remove Duplicate Synth Passes)** | `compiler/driver/al_derive.al`, NEW `compiler/driver/al_derive_map.al` (`<= 220`L), `compiler/driver/al_diag.al`, `compiler/emit/{ffi_export_synth,proc_macro_synth}.al`, NEW `compiler/tests/t_derive_line_map_and_hygiene.al` | `+160`L | Store per-file original-vs-expanded line mapping + original source slice in `DriverDerive`; map all diagnostic offsets back to exact original file:line:col (`TlsSynth` line 5 stays **line 5**, `PropertyWrapperSynth` line 17 stays **line 17**); remove duplicate `ExprSugarSynth` pass in `al_derive.al:313–315`; skip comments in `FfiExportSynth`/`ProcMacroSynth`. |
| **Wave 55A (`P1` Strangler-Fig Retire `FfiExportSynth` & `ExprSugarSynth` + Nested Closures)** | `compiler/emit/{llvm_bin,llvm_lower_expr,llvm_expr_emit}.al`, `compiler/driver/al_derive.al`, **DELETE** `compiler/emit/ffi_export_synth.al` (`-498`L) and `compiler/emit/expr_sugar_synth.al` (`-454`L), NEW `compiler/tests/t_nested_closures_and_ffi_ast.al` | **`-650`L net!** | Lower `@export("...")` and value-capturing closures directly on AST/AL-MIR; nested capture closures (`outer` -> `inner`) pass BOTH `al check` and `al build` natively; full `al_cli.al` Stage-1 + C11 seed parity gate. |
| **Wave 55B (`P1` Multi-Error Parser Recovery + Multi-Doc `al lsp 2.0` + Shared `semanticTokens`)** | `compiler/ast/ast_mod.al`, `compiler/driver/{al_diag,al_lsp,al_lsp_ext}.al`, NEW `compiler/lexer/hl_tokens.al` (shared between `al lsp` `textDocument/semanticTokens/full` and `docs-site/playground/`), NEW `compiler/tests/t_multi_parse_recovery_and_lsp_multidoc.al` | `+120`L (deletes duplicate `al_playground_hl.al` -> net **`-180`L**) | 3 broken functions in 1 file report all **3** `E0002` errors; `al lsp` retains up to 16 open unsaved documents simultaneously and serves `textDocument/semanticTokens/full` + `DriverDerive`-aware diagnostics with mapped line numbers. |
| **Wave 56 (`P2` Decompress Top Compressed Core Files + `W0033` / `al fmt --check` Guard)** | Split `llvm_lower_call.al`, `llvm_prim_props.al`, `checker_walk.al`, `al_capi_rt.al` along clean module boundaries; add `al fmt --check` / line-width telemetry check in `scripts/ci_check.sh` | `~0`L (readability win) | Reduces `>120`-char lines in core compiler hot paths by `>70%` while preserving `W0001` (`<= 500`L) strictly. |

### Projected Total Impact (Waves 54–56)
- **Net LOC Reduction:** **`~ -1,930` LOC deleted** (`-1,699`L playground interpreter, `-952`L retired `ffi_export_synth` + `expr_sugar_synth`, `-328`L deduplicated highlighter, offset by `~ +1,050`L clean `TpdeWasm32` aggregates + `ExpnLineMap` + AST lowering).
- **Correctness & DX Wins:** Zero line-number drift under derives/wrappers/TLS, zero `E0102` false-ownership errors on typos, zero silent `Str -> i64` pointer leaks in `proven mod`, nested capture closures working end-to-end, multi-error parser recovery, multi-document `al lsp 2.0` with `semanticTokens`, and **8/8 browser playground presets running natively on `[WASM JIT]`**.

---

## Primary References

1. **Rust Compiler Development Guide — Overview of the Compiler:** <https://rustc-dev-guide.rust-lang.org/overview.html>
2. **Rust Compiler Development Guide — The HIR (High-level IR):** <https://rustc-dev-guide.rust-lang.org/hir.html>
3. **Rust Compiler Development Guide — Macro Expansion & Hygiene Hierarchies:** <https://rustc-dev-guide.rust-lang.org/macro-expansion.html>
4. **Rust Compiler Development Guide — Errors, Diagnostics & Suggestions:** <https://rustc-dev-guide.rust-lang.org/diagnostics.html>
5. **Swift Intermediate Language (SIL) & Ownership SSA (OSSA) Reference:** <https://raw.githubusercontent.com/swiftlang/swift/main/docs/SIL/SIL.md>
6. **Zig Programming Language Reference (`comptime`, Explicit Casts, Single-Line Comments):** <https://ziglang.org/documentation/master/>
7. **Schwarz, Kamm, Engelke (TU Munich), "TPDE: A Fast Adaptable Compiler Back-End Framework" (arXiv:2505.22610, 2025 / CGO 2026):** <https://arxiv.org/abs/2505.22610>
8. **Backes (V8 Team), "Liftoff: A New Baseline Compiler for WebAssembly in V8" (2018):** <https://v8.dev/blog/liftoff>
9. **WebAssembly 2.0 + GC Core Specification — Types:** <https://webassembly.github.io/gc/core/syntax/types.html>
