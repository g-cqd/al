# Syntax Highlighting & Tooling · al

> How al code is highlighted across this site, AemiLexers, VS Code (TextMate), and Neovim/Helix/Zed (Tree-sitter).

[Retour](https://g-cqd.github.io/al/fr/guides)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Sur cette page

1. [Token Categories](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting#token-categories)
2. [Included Grammars & Integrations](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting#included-grammars-integrations)
3. [Highlighting Example](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting#highlighting-example)
4. [VS Code Extension & al lsp (AemiLSP.LanguageServer)](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting#vs-code-extension-al-lsp-aemilsp-languageserver)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Syntax Highlighting & Tooling

Tooling · 2 min de lecture

## Syntax Highlighting & Tooling

How al code is highlighted across this site, AemiLexers, VS Code (TextMate), and Neovim/Helix/Zed (Tree-sitter).

Every `al` snippet on this site is highlighted natively at build time in Swift 6.4 by `AlSyntaxHighlighter` — emitting Esperluette's light/dark CSS token classes with zero client-side JavaScript.

## Token Categories

| CSS Class | Highlighted Constructs |
| --- | --- |
| `tok-kw` | 22 hard keywords (`mod`, `fun`, `struct`, `enum`, `case`, `switch`, `let`, `var`, `return`, `defer`, `with`, …) and modifiers (`seam`, `actor`, `builder`, `linear`, `secret`, `move`, `on_fault`, `proof`) |
| `tok-attr` | Compile-time `#` (`#{`, `#N`, `#fun`, `#derive`), module policies (`draft`, `safe`, `proven`, `sealed`), verification clauses (`spec`, `effects`, `requires`, `ensures`, `invariant`, `limit`, `proves`), and targets (`target`, `@scalar`) |
| `tok-type` | Primitives (`u1`…`u128`, `f16`…`f64`, `usize`, `bool`, `char`, `Str`), nominal types (`Span`, `Vec`, `Arena`, `Rooted`, `Shared`), and versioned schemas (`Session#v2`) |
| `tok-fn` | Function names and call targets (`find_stop`, `load_vec`, `filter`) |
| `tok-prop` | Dot-shorthand cases/properties (`.idle`, `.running`, `.len`) and zero-cost keypaths (`\.active`, `\.url.host`) |
| `tok-string` | `"..."`, `'...'`, `b"..."`, raw `#"..."#`, multiline `"""` / `#"""..."""#`, with nested code highlighting inside `\(expr)` and `\#(expr)` |
| `tok-num` | Decimal, hex (`0xFF`), binary (`0b1010`), floats, and `_` separators |
| `tok-comment` | `//`, `///`, and nested `/* ... /* ... */ ... */` block comments |

## Included Grammars & Integrations

- **Native Esperluette Highlighter:** `DocsSite/Sources/Site/AlSyntaxHighlighter.swift`
- **Drop-In `AemiLexers` Definition:** `syntax/aemi-lexers/AlLanguageSyntax.swift`
- **TextMate Grammar (VS Code, Shiki, Zed, GitHub):** `syntax/textmate/al.tmLanguage.json`
- **Tree-sitter Grammar & Queries (Neovim, Helix, Zed):** `syntax/tree-sitter/grammar.js` & `queries/highlights.scm`

## Highlighting Example

```al
// Nested /* block /* comments */ work */ alongside keypaths, .(), and raw strings
sealed seam mod aemi.highlight.demo

#derive(Equatable)
pub struct Item {
    let name: Str
    let active: bool
}

pub fun inspect(
    _ items: Span<Item>,
    label fallback: Str = #"raw"''value"#,
) -> Str
spec {
    effects alloc, constant_time
} {
    let sample: Item = .(name: fallback, active: true)
    let count = items.iter().filter(\.active).count()
    let nl: u8 = '\n'
    #"""
    item="\#(sample.name)" active=\#(count) nl=\#(nl)
    """#
}

#{
    assert(reflect.policy(inspect) == .sealed)
}
```

## VS Code Extension & `al lsp` (`AemiLSP.LanguageServer`)

`al lsp` runs `AlLanguageService` directly on `AemiLSP.LanguageServer` with per-version document caching and serves:
- **Hover (`textDocument/hover`):** built-in reference docs for every keyword, primitive, intrinsic (`StackBuf`, `HeapBuf`, `Simd2`/`Simd4`/`Simd16`, `ConstantTime`, `MetalDevice`, `MetalBuffer`, `MetalError`, `IoError`), plus parsed `///` doc comments (`@param`, `@returns`, `@throws`, `@see`) from both the active file and `use`-imported modules.
- **Completion & Signature Help:** `.` / `:` member completions and `(` / `,` active-parameter signatures.
- **Navigation & Refactoring:** cross-file `textDocument/definition` jumping into `use`-imported `.al` files, `textDocument/references`, `textDocument/rename`, `textDocument/documentSymbol`, `textDocument/semanticTokens/full`, and 1-click `textDocument/codeAction` quick-fixes.
- **Configurable Verification Display:** set `"al.verificationDisplay"` to `"badge"` (default compact green gutter checkbox + inline `☑ verified` pill), `"codelens"`, or `"off"` (and `"al.showStatusBar": false` to hide the status bar item).

[← Précédent Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages) [Suivant → Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Token Categories](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting#token-categories)
2. [Included Grammars & Integrations](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting#included-grammars-integrations)
3. [Highlighting Example](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting#highlighting-example)
4. [VS Code Extension & al lsp (AemiLSP.LanguageServer)](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting#vs-code-extension-al-lsp-aemilsp-languageserver)
