# `al` Style Guide & Formatter/Linter Reference

This document defines the canonical formatting, modularity, naming, and technical writing conventions for `al` source code and documentation. Formatting and linting are enforced by `al format` and `al lint` (`compiler/lint/`).

---

## 1. Commands

```bash
al format -i <file_or_dir>...         # Format in place (omit -i to write to stdout)
al format --check <file_or_dir>...    # Exit non-zero if any file requires formatting
al lint <file_or_dir>...              # Run all lint rules (500-line ceiling, complexity, naming)
al lint --auto <file.al>              # Lint a file along with its transitive imports
```

---

## 2. Canonical Defaults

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
require_public_docs = false  # true for std/
strict = false
```

---

## 3. Code Layout & Modularity

- **4-space indentation**, never tabs (`indentation`).
- **120-column maximum line length** (`line_length`).
- **500-line hard file ceiling (`file_length`):** Every `.al` source file must be `<= 500` physical lines (`0` exceptions, `0` `file_length` suppressions). Target `<= 350` lines for new modules.
- **Split rather than compress:** Place `if`, `else`, `for`, `while`, and `guard ... else` bodies on indented lines. When a module grows toward 500 lines, split cohesive responsibilities into collaborating modules instead of packing multiple statements onto one line.
- **Blank lines:** At most 1 consecutive blank line (`vertical_whitespace`).
- **No trailing whitespace** (`trailing_whitespace`) and a **single trailing newline (`\n`)** (`trailing_newline`).
- Single space before `{`, single space after `,`, no space inside `(...)` or `[...]`.

### Size & Complexity Limits
- **File length:** `<= 500` lines (`file_length`)
- **Function body length:** `<= 60` lines (`function_body_length`)
- **Type body length:** `<= 250` lines (`type_body_length`)
- **Cyclomatic complexity:** `<= 12` (`cyclomatic_complexity`)
- **Nesting depth:** `<= 4` (`nesting`)
- **Parameters per function:** `<= 6` (`max_parameters`)

---

## 4. Syntax & Language Idioms

- **No semicolons (`;`)** (`redundant_semicolon`): separate statements and declarations with line breaks.
- **No trailing commas (`,`)** before `)`, `]`, or `}` (`trailing_comma`).
- **Omit `-> void`** (`redundant_void_return`): write `pub mutating fun reset() { ... }`.
- **Omit `effects total`** (`redundant_total`): `total` is the default effect.
- **Use `proven mod`** for modules whose functions are side-effect-free and formally checked.
- **Compound assignments:** prefer `+=`, `-=`, `*=`, `+%=`, `-%=`, `*%=`, `|=`, `&=`, `^=`, `<<=`, `>>=`.
- **Sorted `use` imports** (`unsorted_imports`): keep contiguous top-level `use` blocks sorted lexicographically and deduplicated.
- **Avoid redundant casts** (`redundant_type_cast`) and **avoid `@derive` for protocol-backed traits** (`redundant_protocol_derive` — conform directly to `: Equatable`, `: Hashable`, `: Identifiable`, `: Sendable`, `: CaseIterable`, `: RawRepresentable`, `: OptionSet`; reserve `@derive(...)` strictly for `Codable` and `Observable`).

### Naming & FFI Boundaries
- **`lowerCamelCase`** for functions, methods, variables, parameters, and enum cases; prefer `.count` for collection/span lengths.
- **`UpperCamelCase`** for `struct`, `enum`, `actor`, `trait`, and `protocol` types.
- **Constants, constructors & computed properties:** prefer `pub static let name: T = <expr>` for compile-time constants, `pub var prop: T spec { ... } { ... }` / `pub static var preset: Self { ... }` for O(1) pure queries and presets (`prefer_computed_property` / `W0212`), and overloaded `pub init(...)` constructors over `.create(...)` static factory methods.
- **Buffer & slice primitives:** prefer the 3-primitive buffer model (`Span<T>` / `Span(ptr, count:)` / `unsafe { ptr[lo..hi] }`, `OutputRawSpan` / `OutputSpan<T>`, and `Array<T>(inline: scratch)`) rather than introducing ad-hoc allocator wrapper types.
- **Leading-dot syntax & type inference:** avoid repeating type names on both sides of `=` (write `var buf = Span<u64>(stack: 128)`, `let p: Point2D = .zero`, `if mode == .active { ... }`).
- **C-ABI / FFI:** `native fun` and `extern "C" { ... }` declarations mirror foreign C/POSIX symbols verbatim with explicit `_` labels and fixed-width types (`i32`, `i64`, `u64`, `usize`, `Str`). `@export("C")` function names are exempted from `W0032` (`naming_convention`), while local variables inside exported functions remain `lowerCamelCase`. Keep `@export("C")` wrappers thin, validating all pointer/length preconditions before calling idiomatic `al` implementations.
- **Tests (`suite` + `expect` / `require` / `expectTrap`):** use explicit `expect(...)`, `require(...)`, and `expectTrap { ... }` assertions rather than coalescing assertions into a single boolean return.

---

## 5. Factual-Only Documentation & Comment Standard

All `///` doc comments, `//` inline comments, and Markdown files under `docs/` and `docs-site/` must remain strictly factual and verifiable against the current implementation:

- **Objective, present-tense technical prose:** Describe what the code currently does, its exact invariants, complexity, preconditions, postconditions, ownership/linearity, thread-safety, and failure behavior.
- **No subjectivity or promotional language:** Do not use superlatives, marketing adjectives, or exclamation marks (`!`) in comments or technical documentation (e.g., avoid terms like "revolutionary", "best-in-class", "world-first", "SOTA", "bSOTA", "crushing", or competitive boasts).
- **No process, roadmap, or diary artifacts in documentation:** Do not reference internal development phase numbers, sprint/wave tags, journal entry IDs, planned/future roadmaps, or implementation history inside code comments, API docs, or reference guides. Document only what exists in the repository today (release history belongs strictly in factual `CHANGELOG.md` entries).
- **Public API comments (`///`):**
  - Required on all `pub` declarations in `std/` (enforced by `al doc`).
  - Open with a concise one-sentence summary of what the type, method, field, or constant does.
  - Document fields, enum cases, and protocol requirements directly above each member.
  - Cross-link symbols with `[[Symbol]]` and include runnable ` ```al ` examples (` ```al no-run ` for I/O or non-deterministic code, ` ```al verify-fail ` for intentional verification rejections, ` ```al ignore ` for pseudocode).
  - Verify examples with `al doc --sync-check`, `al doc --verify`, and `al test --doc`.
- **Inline comments (`//`):** Explain non-obvious invariants, ABI/bit layouts, aliasing rules, or safety requirements ("why"), not mechanical restatements of syntax ("what").
- **`TODO` / `FIXME`** comments trigger `todo_comment` diagnostics.

---

## 6. Inline Directives (`// style:...`)

Formatting and linting share one directive syntax:

```text
// style:<ignore|disable|enable>[:this|:next|:file] [lint|format]? [rules...] [-- <reason>]
```

- **Actions:** `ignore`, `disable`, `enable`.
- **Scopes:** `:this` (current line), `:next` (next line), `:file` (rest of file), or omitted (region toggle for `disable`/`enable`, `:next` for standalone `ignore`).
- **Targets:** omitted (`all`), `format`, or `lint` (optionally followed by specific rule names: `line_length`, `file_length`, `function_body_length`, `type_body_length`, `cyclomatic_complexity`, `nesting`, `trailing_whitespace`, `trailing_newline`, `vertical_whitespace`, `redundant_semicolon`, `redundant_void_return`, `unsorted_imports`, `indentation`, `trailing_comma`, `todo_comment`, `naming_convention`, `redundant_type_cast`, `redundant_protocol_derive`, `redundant_inline_dit`, `compiler_seed_unsafe`, `inline_budget_explosion`, `prefer_computed_property`, `write_only_private_field`, `all`).
- **Reason (`-- <reason>`):** required in `--strict` mode (`directive_missing_reason`).
- **Fail-closed:** unrecognized scopes or rule names disable nothing.
