# BSOTA-27: 4-Pass Study — End-to-End Diagnostics, Error Recovery, Verifier Counterexample UX, LSP & CLI Consolidation

**Task:** `t791`
**Date:** 2026-04-20
**Status:** Design Study & Refining Questions (Research Deliverable — Zero Compiler/Code Edits)
**Scope:** Whole-toolchain DX rationalization, consolidation, and factorization across `al`'s CLI (currently **50+ top-level verbs**), diagnostic/error-recovery pipeline, verifier counterexample UX, SARIF/JSON output, LSP server (`al lsp 1.3`), and browser playground — explicitly designed to absorb `BSOTA-19`–`BSOTA-23` (`al dev --hot`, `--embed-manifest`, `al bindgen --wit`, `al verify --deep`, `packed(be|le) struct`) **without** CLI sprawl or fragmented diagnostic engines.

---

## Pass 1 — External Primary Literature & Toolchain UX Benchmarks

We consulted six primary references on compiler diagnostics, proof-repair UX, LSP architecture, and unified CLI design:

1. **Elm — *Compiler Errors for Humans* (Evan Czaplicki, 2015–present)** [1]
   - Established the modern golden rule of compiler UX: diagnostics are **not compiler stack traces** — they are human-centered conversations that (a) quote the exact offending source line with targeted underlines, (b) explain *what* mismatched in plain domain language (*"I found a `Str` where I expected an `i64`"*), (c) separate primary cause from secondary context, and (d) offer **concrete, contextual hints** rather than generic boilerplates.
   - Elm's key architectural insight: rich errors require the type-checker and parser to preserve *context* (expected type, reason it was expected, declaration site) rather than discarding errors into a single boolean or opaque error counter.

2. **Rust `rustc-dev-guide` — Diagnostic Architecture & Structured Machine-Applicable Suggestions** [2, 3]
   - `rustc` routes every warning and error through **one typed `Diag` / `#[derive(Diagnostic)]` IR** (`level`, `code`, `primary_span`, `labeled_spans`, `notes`, `help`, `suggestions: Vec<CodeSuggestion>`), then renders that *same* IR to terminal human output, `--error-format=short`, `--error-format=json` (consumed by `rust-analyzer`/IDEs and `cargo fix`), and CI tooling.
   - **Machine-applicable suggestions (`Applicability`):** Rust splits suggestions into 4 explicit tiers — `MachineApplicable` (safe for `al fix` / LSP quick-fix auto-apply!), `MaybeIncorrect`, `HasPlaceholders`, and `Unspecified`. Every suggestion carries an exact `(byte_lo, byte_hi, replacement)` edit so CLI `al fix` and LSP `textDocument/codeAction` execute the **exact same code** with zero drift.
   - **Multi-span & error-tainting recovery:** When an expression fails type-checking, `rustc` assigns it a `Ty::Error` poison type so downstream uses don't trigger cascading nonsense errors, while independent functions and statements continue checking and report all real errors in one pass.

3. **Becker et al. — *Compiler Error Messages Considered Unhelpful: The Landscape of Text-Based Programming Error Message Research* (ITiCSE 2019 Working Group, DOI `10.1145/3344429.3372508`; arXiv survey companion)** [4]
   - Systematic review of 50+ years of empirical programming error-message studies identifying the top failure modes that actively harm developer productivity:
     1. **Imprecise location** (reporting function header line `2` or module line `1` instead of the offending expression or `ensures` clause);
     2. **Vague/generic messages** (one catch-all message for 10 different error causes — e.g., *"semantic check failed (type, call, effect, or constant-time check)"*);
     3. **Cascading / duplicated noise** (printing the exact same error 3 times, or stopping at the first syntax error so the user plays whack-a-mole);
     4. **Jargon without actionable next step** (failing to name the concrete symbol, expected vs found type, or minimal fix).

4. **Counterexample-Guided Automated Proof Repair & ExVerus-Class Feedback (Yang et al., *AutoVerus* / ICML–OOPSLA 2024–2026 proof-repair lineage)** [5, 6]
   - Modern deductive verifiers (Verus, Dafny, Kani, Lean) and LLM-assisted proof repair systems (e.g., *VeriStruct* / *ExVerus* counterexample-guided repair) show that a raw counterexample `{ a = 0, b = -1 }` is **far** more actionable when coupled with:
     1. **The exact failing obligation span** (which `ensures` / `requires` / bounds check / overflow failed — not just the `fun` signature!);
     2. **The evaluated LHS vs RHS under the counterexample** (e.g. `result = a - 20 = -20`, violating `ensures result >= 0` on line 5);
     3. **Machine-readable JSON witness payload** (`"witness": {"bindings": {"a": 0}, "failedClause": "result >= 0", "evaluated": -20}`) so both human developers, LSP hover/inlay hints, `al verify-witness --pbt-tape`, and AI coding agents can repair proofs in **1 turn instead of 5**!

5. **Cargo & Zig Unified CLI Ergonomics (`doc.rust-lang.org/cargo/commands`, Zig CLI Reference)** [7, 8]
   - **Cargo** maintains **~12 daily-driver top-level verbs** (`new`, `init`, `build`, `check`, `test`, `run`, `bench`, `doc`, `clean`, `fix`, `fmt`, `clippy`/`lint`, `publish`/`pkg`), and folds secondary modes into **sub-flags** (`--message-format=json|sarif`, `--emit=llvm-ir|llvm-bc|obj`, `--target`, `--release`) or **grouped subcommands** (`cargo pkg ...`, `cargo audit ...`).
   - **Zig** organizes its entire toolchain around **< 12 top-level verbs** (`init`, `build`, `run`, `test`, `fmt`, `ast-check`, `translate-c`, `fetch`, `targets`, `env`) — avoiding verb explosion even while supporting cross-compilation, C translation, and multiple emit formats.

6. **LSP 3.17 Specification (`microsoft.github.io/language-server-protocol/specifications/lsp/3.17`)** [9]
   - Modern editor DX relies on five tightly integrated primitives: `textDocument/publishDiagnostics` (with `code`, `relatedInformation`, `data` for quick-fixes), `textDocument/codeAction` (applying `MachineApplicable` fixes), `textDocument/hover` (showing inferred types + `spec` contracts + doc comments), `textDocument/inlayHint` (showing inferred types & verified RUP intervals), and `textDocument/definition` / `references` backed by the **real semantic symbol table** rather than line-by-line regex scanning.

---

## Pass 2 — Empirical Whole-Toolchain Audit of `al` (`HEAD = 209b9fc6`)

### 2.1 Live Diagnostic Audit (10 Real Broken `.al` Snippets Executed Against `~/.local/bin/al`)

We ran `al check`, `al verify`, `al lint`, `al build`, `--message-format=json`, and `al sarif` on 10 realistic broken programs. **Seven concrete, high-impact DX defects surfaced immediately:**

| # | Broken Snippet | Observed Output (Verbatim Summary) | Concrete DX Defect Found |
| :-: | :--- | :--- | :--- |
| **1** | **Syntax error** (`let a = x +\n let b = a * 2`) | `error[E0002]: syntax error in expression or declaration` at `3:13` (`let b` — stops after 1st error) | **Single-error parser (`st[3]` holds only 1 token index!)** — second syntax error in the file is never reported; no "expected expression after `+`". |
| **2** | **Type mismatch** (`let x: i64 = a + b` where `b: Str`, plus `let y: bool = "hello"`) | **`error[E0100]: semantic check failed (type, call, effect, or constant-time check)`** at `2:1` (`pub fun add`), only 1 diagnostic, **does NOT say `expected i64, found Str`**! | **Catch-all `E0100` hides the actual error!** Both errors collapse into a single generic message pointing at the function signature instead of lines 3 & 4, and neither names the expected vs found types! |
| **3** | **Missing `target(macos)` (`E0419`)** (`kqueue()` called from ungated `openQ()`) | `al check: error [E0419]: function 'openQ' calls target-gated 'kqueue' without a matching target(...) guard or switch Target.os` — **AND `--message-format=json` prints raw plain text instead of JSON, plus `al check` prints `al check: 1 files \| 0 errors`? No, exits 1 with raw text + zero line/col/caret!** | **Bypassed `DriverDiag` completely!** `E0419` prints an ad-hoc plain line (no `file:line:col`, no source snippet, no caret, **breaks `--message-format=json` parsers**!). |
| **4** | **Failing `spec ensures`** (`badDiv`: `requires a >= 0 && a <= 10; ensures result >= 0` with body `a - 20`) | `verify-witness: fun badDiv -> counterexample { a = 0, b = -1 }` + `error[E0201]` at `2:9` (`pub fun badDiv`) | **(a) Witness printed as plain text BEFORE JSON** (corrupts `--message-format=json` stdout — invalid JSON!); **(b) `witness` is omitted from the JSON object**; **(c) Caret points to `fun badDiv` line 2 instead of `ensures result >= 0` line 5**; **(d) Unused param `b = -1` shown without evaluated `result = -20`!** |
| **5** | **Linear ownership double-consume** (`l.release(); l.release()`) | Prints `al check: line 9: use of a value after 'consume' / 'move'...` **THREE TIMES** on stdout, THEN `error[E0102]` pointing at `6:9` (`pub fun doubleFree`)! | **(a) Duplicate 3× stdout print** (because `OwnershipStmts` prints during check AND `DriverDiag.diagOneFn` re-runs it!); **(b) Corrupts `--message-format=json` with 3 plain-text lines before the JSON object!**; **(c) Caret points to `doubleFree` (line 6) instead of line 9!**; **(d) Linear leak (`leakLease` without `.release()`) wasn't caught by `al check` / `al verify` at all on non-`proven` mod!** |
| **6** | **Effect violation** (`effects no_alloc` calling `Span<u8>(capacity: 16)`) | `error[E0100]: semantic check failed (type, call, effect, or constant-time check)` at `4:13` (`Span`) + says **`2 errors`** while only emitting 1 diagnostic! | Generic `E0100` does not say *"heap allocation `Span(capacity:)` forbidden by `effects no_alloc`"* — and summary count (`2 errors`) disagrees with emitted diagnostic count (`1`)! |
| **7** | **Multi-error + `al sarif`** (`04b`, `05b`, `07`, `08`) | **`al sarif` emitted `"results": []` (EMPTY!) for ALL FOUR broken files!** And `al check --auto 06_import_lint.al` silently ignored missing `use al.std.nonexistent.widget` (`0 errors`)! | **`al sarif` ONLY runs `AlStyleLinter` — it NEVER includes parse, type, ownership, target, or verifier errors!** Even lint SARIF emits opaque `"ruleId": "al-lint-mask-2048"` with no line number or message! |

> **Root Cause of Defects #2–#7 (Single Architectural Discovery):**
> `al` currently has **FIVE disconnected diagnostic emitters** that do not share one structured diagnostic list:
> 1. `DriverDiag` (`compiler/driver/al_diag.al` — runs *after* failure by re-running checkers to guess error tokens, which is why `OwnershipStmts` prints 3× and why `CheckerDiag` loses specific type/effect messages into catch-all `E0100`);
> 2. Ad-hoc `DriverFS.printStr(...)` calls scattered across `check.al`, `ownership_stmts.al`, `witness_report.al`, and `al_capi_rt.al` (which bypass `--message-format=json` and corrupt JSON stdout!);
> 3. `DriverDiagEmit` (`E0301..E0321` for LLVM emit rejections);
> 4. `DriverCliTools.runSarif` (only runs `AlStyleLinter`, ignores compiler/verifier errors, emits raw bitmask `al-lint-mask-N`);
> 5. `DriverLsp` (`al_lsp.al` — ONLY publishes `hasSyntaxError` at **line 0, col 0–1** + `al-style rule <N>` — it NEVER runs `al check` or `al verify`!).

### 2.2 Complete Inventory of All 50+ Top-Level CLI Verbs in `compiler/driver/`

Auditing `al_cli.al`, `al_cli_aux.al`, `al_tools.al`, `al_pkg.al`, `al_ml_cli.al`, and `al_cert.al` reveals **50 distinct top-level CLI subcommands** (plus `-e`, `-h`/`--help`, `--version`):

| Group | Current Top-Level Verbs (50 Total!) | Overlaps, Drift & Fragmentation Flagged |
| :--- | :--- | :--- |
| **Core Build / Run (9)** | `build`, `build-obj`, `run`, `test`, `jit`, `repl`, `-e`, `dev`, `clean` | `jit` is a legacy alias for `test`; `build-obj` overlaps with `build --emit=obj` / `emit-llvm` / `emit-c`; `al dev` exists only for a single project mode (will gain `--hot` from BSOTA-19!). |
| **Emit / FFI (4)** | `emit-llvm`, `emit-c`, `bindgen`, `import-c` | `emit-llvm`, `emit-c`, `build-obj`, and `--emit-bc` are 4 different ways to select an artifact format! (`al build --emit=exe\|obj\|llvm-ir\|llvm-bc\|c11\|wasm\|wit` unifies all of them!). |
| **Static Check / Verify / Cert (9)** | `check`, `verify`, `verify-witness`, `obligations`, `audit`, `cert-ct`, `cert-llvm`, `cert-asm`, `--verify-targets` | **Worst fragmentation in the CLI!** `verify`, `verify-witness`, `obligations`, `cert-ct`, `cert-llvm`, `cert-asm`, `audit`, and `--verify-targets` are **8 separate top-level verbs** for formal verification & certification — and BSOTA-21 proposes `--deep` on top! |
| **Style / Lint / Analysis (10)** | `lint`, `format`, `style`, `sarif`, `deadcode`, `clones`, `leaks`, `coverage`, `mutate`, `expand` | `style` is an undocumented alias of `format`; `sarif` is a separate verb instead of `--message-format=sarif` on `check`/`verify`/`lint`; `deadcode`/`clones`/`leaks` are lint/audit analyses pretending to be top-level verbs; `al fix` is half-wired in `al_lint_dir.al` but **not even dispatched** in `al_cli.al`! |
| **Project / Package / Release (8)** | `new`, `init`, `pkg`, `resolve`, `bundle`, `release`, `doctor`, `version` | `new` vs `init` is standard (Cargo); `resolve` is just `pkg resolve`; `bundle` & `release` overlap with `build --release` / `pkg release`; `al --help` lists `resolve`, `bundle`, `release` but omits `dev`, `lsp`, `cert-*`, `import-c`, `deadcode`, `clones`, `leaks`, `search`, `coverage`, `obligations`, `verify-witness`! |
| **CI / Pipeline / Bench (4)** | `pipeline`, `ci`, `bench`, `bench-suite` | `test --emit-matrix` AND `ci --emit-matrix` both exist; `pipeline` and `ci` overlap heavily (`al ci` could be `al pipeline` + `--emit-matrix`); `bench` vs `bench-suite` should be one `al bench` verb! |
| **Inspection / Docs / IDE (6)** | `doc`, `lsp`, `map`, `show`, `context`, `guide`, `search`, `profile` *(8 verbs!)* | `map`, `show`, `context`, `guide`, `search` are 5 separate top-level verbs for codebase/doc inspection (great for AI agents & humans, but noisy at top level — cleanly groupable under `al inspect <map\|show\|context\|search>` or `al doc`!). |

**Help-Text Drift:** `al --help` prints a single unwrapped 440-character wall of text listing 35 verbs, omitting 17 real commands (`dev`, `lsp`, `import-c`, `cert-ct`, `cert-llvm`, `cert-asm`, `verify-witness`, `deadcode`, `clones`, `leaks`, `search`, `coverage`, `obligations`, `jit`, `style`, `--verify-targets`, `version`), with zero grouping or one-line descriptions.

### 2.3 `al lsp` (`compiler/driver/al_lsp.al`, `al_lsp_ext.al`, `al_lsp_util.al`) Audit

`al lsp` already has impressive zero-dependency engineering:
- **What works well:** Stdio JSON-RPC 2.0 framing, `H_iface`/`H_body` span-free early-cutoff cache (`classifyEditCutoff`, skipping work on comment/whitespace edits), UTF-16 column conversion, `documentSymbol`, `hover` (single-file + 1-hop `use`), `definition` (single-file + 1-hop `use`), `completion` (in-file decls + 14 keywords), `rename` (whole-word), `codeLens` (`proven mod`/`spec`/`test`), and `formatting` (`AlFormatter`).
- **Critical DX gaps vs real daily-driver editor experience:**
  1. **No semantic or verifier diagnostics in LSP:** `handleDidOpenOrChange` ONLY runs `hasSyntaxError` (which always reports **line 0, char 0–1**, message `"syntax/parse error"`!) and `AlStyleLinter` (message `"al-style rule 2048"` without explanation!). Type errors, ownership errors, `E0419` target errors, and `al verify` spec counterexamples **never appear in the editor**!
  2. **Single open document buffer (`docBuf`):** `al_lsp.al` stores only *one* active document (`docBuf`/`uriBuf`) — switching tabs in VS Code/Zed/Neovim without re-editing loses state for other open files!
  3. **Line-scanning heuristic instead of semantic index:** `handleHover`, `handleDefinition`, `handleCompletion`, and `handleRename` scan lines textually (`parseDeclOnLine`), so they cannot resolve struct fields/methods (`foo.bar`), local variable types, or cross-module transitive symbols, and `rename` renames matching words even inside comments/strings!
  4. **Zero `textDocument/codeAction` (quick-fixes)** and **zero `textDocument/inlayHint`** (inferred types / verified `spec` bounds).
  5. **Browser Playground parity gap:** `docs-site/playground/al_playground_wasm.al` implements its own separate 4-function wrapper (`pg_check_verify`, `pg_lint_source`, `pg_format_source`, `pg_run_source`) with its own text formatting instead of sharing the unified diagnostic IR.

---

## Pass 3 — Adversarial Red-Team Challenge

### Red-Team #1: CLI Verb Explosion Under `BSOTA-19`–`BSOTA-23`
- *Attack:* Adding `al dev --hot` (BSOTA-19), `--embed-manifest` (BSOTA-20), `al verify --deep` (BSOTA-21), `al bindgen --wit` / `al import-wit` (BSOTA-22), and `al verify --symbolic` (BSOTA-23) naively would push `al` past **55+ top-level verbs**, making `al --help` unreadable and confusing both humans and AI agents about whether to call `check`, `verify`, `audit`, `cert-ct`, `cert-llvm`, `cert-asm`, `verify-witness`, `obligations`, or `sarif`.
- *Defense:* Adopt a **Cargo/Zig-grade 2-tier CLI taxonomy** (**14 Primary Daily-Driver Verbs** + **4 Grouped Tool Namespaces**, with deprecated aliases kept silently working for 100% backward compatibility with all existing CI scripts!):

| Tier | Unified Verb | Consolidates / Absorbs (Including BSOTA-19..23!) |
| :--- | :--- | :--- |
| **Daily Core (8)** | `al new` / `al init` | Project scaffolding (`al.toml`, `src/main.al`) |
| | `al build` | `build`, `build-obj` (`--emit=obj`), `emit-llvm` (`--emit=llvm-ir`), `emit-c` (`--emit=c11`), `--emit-bc` (`--emit=llvm-bc`), `--target wasm32-component`, `--embed-manifest` (BSOTA-20), `--bundle`, `--release` |
| | `al run` | `run`, `-e`, `repl` (`al run` with no file or `al repl`) |
| | `al dev` | Live watch / hot-reload loop (`al dev --hot`, BSOTA-19) |
| | `al test` | `test`, `jit`, `-j N`, `--filter`, `--list`, `--strict-targets`, `--sanitize=all`, `--coverage`, `--mutate` |
| | `al check` | Fast type + ownership + target (`--target all`) + effect check (sub-50 ms, zero codegen) |
| | `al verify` | `verify`, `--deep` (BSOTA-21), `--witness` / `--pbt-tape` (replaces `verify-witness`), `--obligations` (replaces `obligations`), `--cert=ct\|llvm\|asm` (replaces `cert-ct`/`cert-llvm`/`cert-asm`), `--audit` (replaces `audit`), `--targets` (replaces `--verify-targets`) |
| | `al lint` / `al fmt` / `al fix` | `lint`, `format`/`style` (`al fmt`), and **`al fix`** (applies all `MachineApplicable` suggestions from `lint`, `check`, and `verify`!) |
| **Workflow & Ecosystem (6)** | `al bench` | Unifies `bench`, `bench-suite`, and `profile` (`al bench --profile`) |
| | `al doc` | `doc` (`--verify`, `--html`, `--json`) + `guide` |
| | `al pkg` | `pkg`, `resolve` (`al pkg resolve`), `clean` (`al clean` kept top-level too) |
| | `al ffi` | Unifies `bindgen` (`al ffi export --c\|swift\|python\|wit`) and `import-c` / `import-wit` (`al ffi import <header.h\|world.wit>`) |
| | `al pipeline` | Unifies `pipeline` and `ci` (`al pipeline --emit-matrix` replaces both `ci --emit-matrix` and `test --emit-matrix`!) |
| | `al lsp` / `al doctor` | Editor LSP server & environment diagnostics |
| **Agent / Inspection (1)** | `al inspect` | Groups `map`, `show`, `context`, `search`, `expand`, `deadcode`, `clones`, `leaks` under one clean namespace (`al inspect map\|show\|context\|search\|expand\|deadcode\|clones\|leaks`)! |

- **Output format is NEVER a separate verb:** `al sarif` becomes **`--message-format=human|short|json|sarif|xcode`** supported uniformly by `check`, `verify`, `lint`, `build`, and `test`!
- **Zero breakage:** Every legacy top-level verb (`emit-llvm`, `emit-c`, `build-obj`, `cert-ct`, `cert-llvm`, `sarif`, `bindgen`, `import-c`, `map`, `show`, `ci`, etc.) stays routed as a **hidden compatibility alias** (not cluttering `al --help`!) so `scripts/gate.sh`, `test_devtools_e2e.sh`, and existing workflows never break.

### Red-Team #2: One Unified Diagnostic IR (`DiagBag`) — Zero Cost on Happy Path, Zero Drift Across 5 Consumers
- *Attack:* Adding structured diagnostics, multi-spans, counterexamples, and fix-it suggestions could bloat compiler memory, hurt compile time (currently `< 25 ms`!), or break C11-seed safety.
- *Defense:* Design **one compact, stack/arena-backed `DiagBag`** (`compiler/lint/diag_bag.al`, `<= 400L`, `no_recursion`, C11-seed-safe) following `rustc`'s single-IR principle:
  - **Zero allocation on clean runs:** Passes only append to `DiagBag` on error (capped at e.g. `64` structured records in a flat `Span<u32>` + `Span<u8>` string arena).
  - **Every diagnostic record stores:**
    1. `severity` (`error | warning | note`), `code` (`E0001..E0499`, `W0001..W0299`),
    2. `primarySpan` (`fileIdx, byteOff, byteLen`) + up to `2` `secondarySpans` (e.g. *first consumed here* for `E0102`, *failing `ensures` clause* + *function signature* for `E0201`, *`target(macos)` declaration* + *ungated call site* for `E0419`!),
    3. `message` (specific formatted text, e.g. `type mismatch: expected 'i64', found 'Str'`, NOT catch-all `E0100`!),
    4. `witness` (optional structured `(varName, value, failedExpr, evalResult)` for `al verify` failures!),
    5. `fix` (optional `(byteOff, byteLen, replacement, applicability: MachineApplicable | MaybeIncorrect)`!).
  - **Five renderers consume the EXACT same `DiagBag`:**
    1. **Human terminal** (Elm/Rust style with color, primary `^^^` + secondary `---` labels, counterexample table, and concrete `help:` / `fix:`),
    2. **JSON (`--message-format=json`)** — strict NDJSON, **ZERO stray `printStr` lines** polluting stdout!
    3. **SARIF 2.1.0 (`--message-format=sarif`)** — real compiler + verifier + lint diagnostics with exact `region.startLine/startColumn` and `ruleId = "E0201"` (fixing the broken empty `al sarif` bug!),
    4. **LSP (`al lsp`)** — converts `DiagBag` directly into `publishDiagnostics` (with `relatedInformation` + exact line/col ranges) AND `textDocument/codeAction` (auto-applying `MachineApplicable` fixes!),
    5. **Browser Playground (`al_playground_wasm.al`)** — returns the exact same JSON diagnostics so the web editor shows inline squiggles, hover, and counterexample badges identical to VS Code & CLI!

### Red-Team #3: Multi-Error Parser & Checker Recovery Without Cascade Noise
- *Attack:* Full error recovery in a hand-written recursive descent parser can easily infinite-loop or spew 30 garbage errors from one missing `}`.
- *Defense:* Two minimal, bounded synchronization points (`<= 80 LOC` total in `compiler/ast/`):
  1. **Statement-level sync:** When parsing a statement fails, record the error in `DiagBag` (up to `8` parse errors per file, instead of stopping at single `st[3]`) and skip tokens until the next `\n` at same/lower brace depth, `;`, or `}` (strictly monotonic `pos` advance — trivially terminating!).
  2. **Declaration-level sync:** When parsing a top-level `fun`/`struct`/`enum` fails, skip to the next top-level keyword (`pub`, `fun`, `struct`, `enum`, `actor`, `protocol`, `test`, `suite`) so all remaining declarations in the file are still parsed, type-checked, and visible to `al lsp`!
  3. **Checker poison type (`Ty.error = 255`):** When an expression fails type checking, record the specific mismatch (`E0110: expected 'i64', found 'Str'`) and return `Ty.error`; any operator receiving `Ty.error` silently propagates `Ty.error` without emitting cascading errors.

### Red-Team #4: Verifier Counterexample UX (Human + Machine + Auto-Repair)
- *Attack:* Today's `verify-witness` prints `counterexample { a = 0, b = -1 }` as unformatted text before the diagnostic, points the caret at the function header instead of the failing `ensures`/`requires`/bounds expression, and never shows *why* the clause failed.
- *Defense:* Upgrade `WitnessReport` + `SpecVerifier` to populate `DiagBag` directly:
  ```text
  error[E0201]: postcondition `result >= 0` may be violated
   --> math.al:5:13
    |
  2 | pub fun badDiv(_ a: i64, _ b: i64) -> i64
    |         ------ in this function
  5 |     ensures result >= 0
    |             ^^^^^^^^^^^ counterexample: a = 0  ==>  result = -20 (expected >= 0)
    |
    = note: replayable PBT seed: `al verify --pbt-tape math.al`
    = help: strengthen `requires a >= 20` or clamp the return expression
  ```
  And in `--message-format=json`, include `"witness": {"bindings": [{"name":"a","value":0}], "clause": "result >= 0", "evaluated": -20}` cleanly inside the single JSON object — zero stray stdout text!

### Red-Team #5: Keeping `al lsp` Sub-10ms While Upgrading to Real Semantic Diagnostics
- *Attack:* Running full `al check --auto` + `al verify --auto` on every keystroke could stall typing if it re-parses `std/` from disk.
- *Defense:* Combine `al lsp`'s **already-working `H_iface`/`H_body` early-cutoff cache** (`DriverLspExt.hashModuleIfaceAndBody`) with a **2-tier LSP pipeline**:
  - **Tier 1 (on every `didChange`, `< 5 ms`):** Lex + recovering parse + `AlStyleLinter` + single-file semantic check (`DiagBag`) using cached parsed `std/` interfaces (skipping re-check entirely on `cutoff == 2` whitespace/comment edits!).
  - **Tier 2 (on `didSave` or idle debounce, `< 30 ms`):** Run `SpecVerifier` (`al verify`) on changed functions only (`H_body` changed) and publish verifier counterexamples + `codeAction` quick-fixes (`add requires ...`, `add target(macos)`, `replace var with let`, `migrate property`)!
  - **Multi-document buffer table:** Replace the single `docBuf` in `al_lsp.al` with an 8–16 slot open-document table (evicting LRU) so multi-tab editing works cleanly.

---

## Pass 4 — Phased Consolidation Plan & Decision-Grade Refining Questions

### Recommended 3-Phase Execution Roadmap (Minimal, High-Leverage, Zero Bloat)

| Phase | Deliverable | Exact Files Touched | Immediate Measurable Impact |
| :--- | :--- | :--- | :--- |
| **Phase 1 — Unified `DiagBag` + JSON/SARIF Purity** *(~350 LOC)* | Create `compiler/lint/diag_bag.al`; stop ad-hoc `printStr` leaks in `ownership_stmts.al`, `check.al` (`E0419`), and `witness_report.al`; split catch-all `E0100` into concrete messages (`E0110` type mismatch with `expected/found`, `E0111` effect violation naming forbidden op, `E0112` unknown symbol with did-you-mean); wire `--message-format=sarif` onto `DiagBag` so `al sarif` reports real compiler + verifier + lint errors with line/col! | `compiler/lint/diag_bag.al`, `diag_fmt.al`, `diag_codes.al`, `compiler/driver/al_diag.al`, `al_tools.al` | **100% valid `--message-format=json` & SARIF**, **0 duplicate 3× prints**, concrete `expected/found` & exact line carets on every failure! |
| **Phase 2 — Multi-Error Recovery + Rich Counterexamples + `al fix`** *(~300 LOC)* | Statement/declaration sync in `compiler/ast/` (up to 8 parse errors/file); `Ty.error` poison propagation; pinpoint `ensures`/`requires` span + evaluated LHS/RHS in `WitnessReport`; wire `al fix [--dry-run]` applying `MachineApplicable` `DiagBag` suggestions. | `compiler/ast/parse_stmt.al`, `parse_mod.al`, `compiler/verify/witness_report.al`, `compiler/driver/al_cli.al` | Eliminates single-error whack-a-mole; turns verifier counterexamples into 1-step human & AI proof repairs! |
| **Phase 3 — Rationalized 14-Verb CLI + Semantic `al lsp 2.0` + Playground Parity** *(~400 LOC)* | Clean grouped `al --help` (14 primary verbs + `al inspect`/`al ffi`, keeping all legacy verbs as silent aliases); wire `DiagBag` into `al lsp` (`publishDiagnostics` + `textDocument/codeAction` + 8-slot open-doc cache) and `al_playground_wasm.al`. | `compiler/driver/al_cli.al`, `al_lsp.al`, `al_lsp_ext.al`, `docs-site/playground/al_playground_wasm.al` | Cuts visible CLI surface from **50 verbs → 14 crisp Cargo/Zig-grade verbs** (absorbing BSOTA-19..23 cleanly); brings real type/ownership/verifier squiggles & quick-fixes into VS Code/Zed/Neovim and the browser playground! |

---

### Crisp Decision-Grade Refining Questions for the User

1. **CLI Consolidation Strategy (50 Current Verbs → 14 Primary Verbs):**
   - Should we consolidate the CLI around **~14 Cargo/Zig-grade top-level verbs** (`new/init`, `build`, `run`, `dev`, `test`, `check`, `verify`, `lint`, `fmt`, `fix`, `bench`, `doc`, `pkg`, `ffi`, `pipeline`, `inspect`, `lsp`, `doctor`) — folding `emit-llvm`/`emit-c`/`build-obj` into `al build --emit=...`, `cert-ct`/`cert-llvm`/`cert-asm`/`audit`/`verify-witness`/`obligations` into `al verify --cert=.../--audit/--witness`, `sarif` into `--message-format=sarif`, and `map`/`show`/`context`/`search`/`deadcode`/`clones`/`leaks` into `al inspect <subcmd>` — while keeping **all legacy verbs as hidden compatibility aliases** (zero breakage for scripts)? **Or** do you prefer to break/remove legacy aliases cleanly now (pre-1.0) for a strictly smaller binary & simpler `compiler/driver/`?

2. **Diagnostic Engine Priority & `al fix` Scope:**
   - For the unified `DiagBag` engine, should **`al fix`** be limited strictly to **100% safe `MachineApplicable` edits** (lint rules, `var` → `let`, property migration, adding missing `target(...)` / `effects` annotations), **or** should we also support an opt-in **`al fix --suggest-specs`** mode that inserts verifier-synthesized `requires`/`ensures` contracts directly into source files?

3. **LSP Semantic Depth (`al lsp 2.0`) vs Compile-Time Budget:**
   - In `al lsp`, should `didChange` run **real single-file type/ownership/target checking (`DiagBag`)** on every keystroke (`< 5 ms` via cached `std/` interfaces) and run **`al verify` (RUP counterexample proofs)** on **`didSave` only** (avoiding solver jitter while typing), **or** run lightweight `al verify` live on `didChange` for the single function currently being edited (leveraging the existing `H_iface`/`H_body` early-cutoff hash)?

---

## References

1. **E. Czaplicki**, *"Compiler Errors for Humans"*, Elm Blog (2015): <https://elm-lang.org/news/compiler-errors-for-humans>
2. **The Rust Project**, *Guide to `rustc` Development — Diagnostics (Emitter Architecture, Spans, Multi-Span Labels & Structured Suggestions)*: <https://rustc-dev-guide.rust-lang.org/diagnostics.html>
3. **The Rust Project**, *Guide to `rustc` Development — Diagnostic Structs & `Applicability` (`MachineApplicable` Suggestions)*: <https://rustc-dev-guide.rust-lang.org/diagnostics/diagnostic-structs.html>
4. **B. A. Becker, P. Denny, R. Pettit, D. Bouchard, D. J. Bouvier, B. Harrington, A. Kamil, A. Karkare, C. McDonald, P.-M. Osera, J. L. Pearce, J. Prather**, *"Compiler Error Messages Considered Unhelpful: The Landscape of Text-Based Programming Error Message Research"*, Proceedings of the Working Group Reports on Innovation and Technology in Computer Science Education (ITiCSE-WGR '19), ACM, DOI `10.1145/3344429.3372508` (companion survey context: `arXiv:1909.05107`): <https://arxiv.org/abs/1909.05107>
5. **C. Yang, X. Li, M. D. Ernst, et al.**, *Counterexample-Guided Automated Formal Proof Synthesis & Repair (AutoVerus / Verus Proof-Repair Lineage)*, `arXiv:2506.04056`: <https://arxiv.org/abs/2506.04056>
6. **The Cargo Book — Cargo Commands Reference (General & Build Commands)**, The Rust Project: <https://doc.rust-lang.org/cargo/commands/index.html>, <https://doc.rust-lang.org/cargo/commands/build-commands.html>
7. **Zig Language Reference — Command Line Interface**, Zig Software Foundation: <https://ziglang.org/documentation/master/#Command-Line-Interface>
8. **Microsoft**, *Language Server Protocol Specification — Version 3.17 (`publishDiagnostics`, `codeAction`, `inlayHint`, `hover`, `definition`)*: <https://microsoft.github.io/language-server-protocol/specifications/lsp/3.17/specification/>
