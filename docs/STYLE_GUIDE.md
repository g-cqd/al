# Official `al` Style Guide & Formatter/Linter Reference

This document defines the canonical style, modular structure, and documentation conventions for `al` code across `compiler/`, `std/`, `examples/`, and user packages. Formatting and linting are enforced by the `proven` pure-`al` formatter and linter (`al format` and `al lint`).

All formatting and linting modules (`compiler/lint/{format_helpers,format_semi,style_directives,formatter,style_config,style_linter}.al`) are written in `proven` pure `al` and share a single `.al-style.toml` configuration schema so formatting and linting stay consistent.

---

## 1. Quick Start

```bash
al format -i <file_or_dir>...         # Format in-place (omit -i for stdout)
al format --check <file_or_dir>...    # CI gate: exit non-zero if any file needs formatting
al lint <file_or_dir>...              # Run unified lint rules (500-line ceiling, complexity, naming)
al lint --auto <file.al>              # Lint a file along with its transitive imports
```

*(Note: a unified `al style <check|format|lint|fix>` wrapper alias is tracked in [`IMPLEMENTATION_GAPS.md`](IMPLEMENTATION_GAPS.md); use `al format` and `al lint` directly today.)*

---

## 2. Canonical Defaults (`.al-style.toml`)

```toml
[format]
indent_width = 4
line_length = 120
max_blank_lines = 1
sort_imports = true
no_trailing_semicolon = true
no_trailing_comma = true
no_blank_around_braces = false
no_trailing_whitespace = true
trailing_newline = true
strip_void_return = true

[lint]
file_length = 500
function_body_length = 60
type_body_length = 250
cyclomatic_complexity = 12
nesting = 4
max_parameters = 6
check_indentation = true
require_public_docs = false  # true in std/.al-style.toml
strict = false
```

---

## 3. Idiomatic `al` Rules

### Layout, Vertical Rhythm & Modularity
- **4-space indentation**, never tabs (`indentation`).
- **120-column maximum line length** (`line_length`).
- **Idiomatic multi-line blocks:** Put `if`, `else`, `for`, `while`, and `guard ... else` bodies on indented lines rather than packing control-flow blocks onto a single line. Use single blank lines to separate distinct logical phases inside a function and between declarations.
- **Split rather than compress:** If expanding packed control flow causes a file to approach the 500-line ceiling, factor cohesive helpers into dedicated modules following SOLID (Single Responsibility), KISS, YAGNI, and Law of Demeter rather than compressing code back onto single lines.
- **Flexible blank lines inside `{ ... }`**: blank lines may be used inside blocks for visual grouping, capped at **1 consecutive blank line** (`vertical_whitespace`).
- **No trailing whitespace** (spaces or tabs) on any line (`trailing_whitespace`).
- **Single trailing newline (`\n`)** at the end of every non-empty file (`trailing_newline`).
- Single space before `{`, single space after `,`, no space inside `(...)` or `[...]`.

### Clean, Minimal Syntax
- **No semicolons (`;`)** (`redundant_semicolon`) — neither trailing nor mid-line statement separators; use one statement per line (`al format` automatically splits top-level `a; b` lines while preserving strings, `"""..."""`, and comments).
- **No trailing commas (`,`)** before `)`, `]`, or `}` (`trailing_comma`).
- **Omit `-> void`** (`redundant_void_return`) — write `pub mutating fun reset() { ... }`, not `-> void`.
- **Omit `effects total`** (`redundant_total`) — `total` is the implicit default effect.
- **Prefer compound assignment operators:** Use `+=`, `-=`, `*=`, `+%=`, `-%=`, `*%=`, `|=`, `&=`, `^=`, `<<=`, `>>=` over verbose `x = x + 1` or `x = x +% 1`.
- **Auto-sorted & deduplicated `use` imports** (`unsorted_imports`) — contiguous top-level `use` blocks are sorted lexicographically and deduplicated automatically.

### Size & Complexity Budgets
- **File length:** `<= 500` lines (`file_length`) — hard limit across all source files; split large modules into focused files.
- **Function body length:** `<= 60` lines (`function_body_length`).
- **Type body length:** `<= 250` lines (`type_body_length`).
- **Cyclomatic complexity:** `<= 12` (`cyclomatic_complexity`).
- **Control-flow nesting depth:** `<= 4` (`nesting`).
- **Parameters per function:** `<= 6` (`max_parameters`).

### Naming & C-ABI / FFI Conventions
- **`lowerCamelCase`** for functions, methods, variables, parameters, and enum cases; prefer `.count` for collection/span lengths.
- **`UpperCamelCase`** for `struct`, `enum`, `actor`, `trait`, and `protocol` types.
- **FFI & C-ABI boundaries:**
  - `native fun` declarations mirror the foreign C/POSIX symbol name verbatim (exempt from `lowerCamelCase`).
  - Exported C-ABI entry points (`al_*` in compiler/C-interop layers) should keep a thin, cleanly formatted `al` wrapper delegating to an idiomatic `UpperCamelCase.lowerCamelCase` implementation (e.g. `pub fun al_format_source(...) -> usize { AlFormatter.formatSource(...) }`).
  - Group `native fun` declarations together at the top of the module right after `use` imports with explicit parameter labels (`_`) and exact fixed-width C types (`i32`, `i64`, `u64`, `usize`, `Str`).

### Constants (`pub static let`), Computed Properties & Contextual Leading-Dot Sugar
- **Constants:** Prefer `pub static let name: T = <expr>` for compile-time constants on types rather than zero-argument getter functions (`pub fun name() -> T { ... }`). `al doc` and `al lsp` surface them as `.constant` entries with their values and types, and LLVM/C11 fold them directly at call sites.
- **Computed properties (`pub var` / `pub static var`):** Prefer `pub var prop: T { ... }` for O(1) pure queries (`isEmpty`, `area`, `midX`, `usedBytes`, `satisfied`, `marginOfError95`) and `pub static var preset: Self { ... }` for default/preset instances (`Point2D.zero`, `UITheme.darkPalette`, `CivilDate.unixEpoch`).
- **Contextual leading-dot syntax (`.(...)`, `.prop`, `.method(...)`) & type inference:** Never repeat a type name on both sides of `=` when it is already obvious from the RHS or LHS:
  - Prefer `var buf = Span<u64>(stack: 128)` or `var buf: Span<u64> = .(stack: 128)` instead of `var buf: Span<u64> = Span<u64>(stack: 128)`
  - `let r: Rect = .(x: 0.0, y: 0.0, width: 100.0, height: 40.0)` instead of `let r: Rect = Rect(...)`
  - `let p: Point2D = .zero`, `let cfg: BenchConfig = .fast()`, `if mode == .active { ... }`
- **Testing idioms (`suite` + `expect` / `require`):** Always write tests using `expect(cond[, "msg"])` and `require(cond[, "msg"])` rather than coalescing assertions into a trailing `a && b && c` boolean return. `expect(...)` accumulates multiple failures per test and prints exact `[left=..., right=...]` operand diagnostics. *(Note: `expectTrap { ... }` is planned — see [`IMPLEMENTATION_GAPS.md`](IMPLEMENTATION_GAPS.md).)*

### Documentation, Tone, Wiki-Links & Examples (`al doc`)
- **Factual, calm prose (MDN / Swift DocC / Rustdoc / Go Doc style):** Write clear, objective, present-tense technical prose across both public (`///`) and internal (`//`) comments. Do not use exclamation marks (`!`) or promotional phrasing in comments.
  - Begin every `///` block with a concise one-sentence summary of what the symbol represents or does.
  - Follow with concrete details where relevant: complexity, thread-safety, ownership/linearity, preconditions, postconditions, invariants, and error conditions.
  - Keep internal (`//`) comments focused on invariants, bit layouts, memory safety, and non-obvious design trade-offs rather than restating obvious code.
- **`///` doc comments** are required on all `pub` declarations in `std/` (configured via `std/.al-style.toml` and audited by `al doc`) and recommended everywhere else.
- Document struct/actor fields, enum cases, and protocol requirements with `///` directly above each member — `al doc` attaches member summaries to the owning type's member table without inheriting type docs.
- Use structured tags where helpful: `@param name description`, `@returns description`, `@throws ErrorType description`, `@see QualifiedName`, `@note ...`, and `@warning ...`.
- Cross-link types, methods, constants, fields, and enum cases with **`[[Symbol]]`** (e.g. `[[CheckedMath.divide]]` or `[[MathError.divisionByZero]]`).
- Embed clear, self-contained ` ```al ` examples inside `///` comments (` ```al no-run ` for I/O or non-deterministic snippets, ` ```al verify-fail ` for intentional verification rejections, ` ```al ignore ` for pseudocode). Every runnable block is checked by `al doc --verify`, `al doc --check`, and `al test --doc`, and Markdown tutorials can stay synced with compiled `.al` files via `<!-- al:snippet path.al#region -->` + `al doc --sync` / `al doc --sync-check`.
- **`TODO` / `FIXME`** comments emit a `todo_comment` warning so unfinished work is never silently forgotten.

---

## 4. Inline Directives (`// style:...`)

`al-style` uses **one unified directive prefix** for formatting, linting, and style:

```text
// style:<ignore|disable|enable>[:this|:next|:file] [lint|format]? [rules...] [-- <reason>]
```

- **Actions:** `ignore`, `disable`, `enable`
- **Scopes:**
  - `:this` — current line only
  - `:next` — next line only
  - `:file` — entire file from this line onward
  - *(omitted)* — region toggle for `disable`/`enable` (or `:this` if trailing on a code line); `:next` for standalone `ignore` (or `:this` if trailing)
- **Targets & Rules:**
  - **Nothing passed** -> **`all`** (formatting **and** every lint rule)
  - `format` -> formatting only
  - `lint` -> all lint rules (or narrowed when followed by specific rule names)
  - Rule names: `line_length`, `file_length`, `function_body_length`, `type_body_length`, `cyclomatic_complexity`, `nesting`, `trailing_whitespace`, `trailing_newline`, `vertical_whitespace`, `redundant_semicolon`, `redundant_void_return`, `unsorted_imports`, `indentation`, `trailing_comma`, `todo_comment`, `all`
- **Optional `-- <reason>`:** supported everywhere and **required in `--strict` mode** (`directive_missing_reason`) for `ignore`/`disable`.
- **Fail-closed:** any unrecognized scope or misspelled rule name disables **nothing** (never silently suppresses all checks).

### Examples

```al
// style:ignore:file -- generated lookup table

pub fun directiveExamples() -> u32 {
    // style:ignore:next -- hand-aligned byte matrix
    let lut: Span<u8> = [0x00, 0x01,   0x02, 0x03]

    // style:disable lint line_length, todo_comment -- RFC 8439 test vector
    let _vec: Str = "0123456789abcdef..." // TODO: move to fixture
    // style:enable lint line_length, todo_comment

    let raw: u32 = 42 // style:disable:this lint redundant_semicolon -- legacy macro test
    raw +% (lut[0] as u32)
}
```
