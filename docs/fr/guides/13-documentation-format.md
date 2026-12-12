# Documentation Format & API Site Generation · al

> Structured /// Markdown doc comments, @param/@returns/@throws/@see directives, [[Symbol]] cross-links, cross-file reference graphs, and Esperluette API website generation.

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

1. [Structured /// Documentation Comments](https://g-cqd.github.io/al/fr/guides/13-documentation-format#structured-documentation-comments)
2. [Supported Markdown & @ Directives](https://g-cqd.github.io/al/fr/guides/13-documentation-format#supported-markdown-directives)
3. [Definition & Reverse-Reference Graph (al doc)](https://g-cqd.github.io/al/fr/guides/13-documentation-format#definition-reverse-reference-graph-al-doc)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [Guides](https://g-cqd.github.io/al/fr/guides)
3. Documentation Format & API Site Generation

Tooling & Documentation · 2 min de lecture

## Documentation Format & API Site Generation

Structured /// Markdown doc comments, @param/@returns/@throws/@see directives, \[\[Symbol\]\] cross-links, cross-file reference graphs, and Esperluette API website generation.

`al` defines a first-class, Markdown-native documentation format parsed directly by `AlDoc` (`al doc`) and reused by both `al lsp` (VS Code hover & completions) and **Esperluette (`DocsSite`)** to generate the complete, cross-linked API Reference website with source definitions and reverse references.

## Structured `///` Documentation Comments

Place contiguous `///` doc lines directly above any `struct`, `linear struct`, `enum`, `protocol`, `session`, `actor`, or `fun` declaration:

```al
/// Compiles a Metal Shading Language (MSL) compute kernel into a linear [[MetalPipeline]].
///
/// Release the returned pipeline with `defer { pipe.release() }` so `AlCheck` proves
/// zero GPU pipeline leaks on both normal return and `throw` paths.
///
/// ### Example
/// ```al
/// let pipe: MetalPipeline = try dev.compile_pipeline(source: msl, entry: "vec_add")
/// defer { pipe.release() }
/// ```
///
/// @param source Metal Shading Language source code containing the `kernel` function.
/// @param entry Name of the `kernel` entry point inside `source`.
/// @returns Linear [[MetalPipeline]] ready to bind on a [[MetalEncoder]].
/// @throws MetalError `shader_compile_failed`, `function_not_found`, or `pipeline_creation_failed`.
/// @effects io<GpuCap>
/// @note Always pair allocation with `defer { pipe.release() }`.
/// @see MetalEncoder, MetalBuffer
pub fun compile_pipeline(self, source: Str, entry: Str) throws(MetalError) -> MetalPipeline
```

### Supported Markdown & `@` Directives

| Construct | Meaning |
| --- | --- |
| First paragraph | **Summary** shown in search indices, module index cards, and VS Code hover. |
| Subsequent Markdown | **Discussion** supporting headings (`##`/`###`), bullet lists, tables, inline code, and syntax-highlighted ```` ```al ```` code fences. |
| `[[Symbol]]` or `` `Type.member` `` | **Automatic cross-link** resolved against the project symbol graph to the target symbol's Esperluette API page anchor. |
| `@param <name> <desc>` | Documents a parameter (rendered as a Markdown table in Esperluette and bullet list in VS Code hover). |
| `@returns <desc>` | Documents the normal return value. |
| `@throws <ErrorType> <desc>` | Documents a typed error case and links `<ErrorType>` to its enum definition. |
| `@effects <desc>` | Documents runtime or hardware effects (e.g. `constant_time`, `io<Cap>`). |
| `@requires` / `@ensures` | Human-readable explanations accompanying formal `spec { ... }` clauses. |
| `@note` / `@warning` | Callout blockquotes for invariants or safety caveats. |
| `@see <Sym1>, <Sym2>` | Related API cross-links resolved across modules. |

## Definition & Reverse-Reference Graph (`al doc`)

Running `al doc` parses every `.al` file in a directory, resolves `use` imports, attaches `FormalSAT` and `AemiFormal.Symbolic` IC3 verification receipts, records exact `file:line` definition coordinates, and lexes every file with `AlLex` to build a **cross-file reference index** (skipping comments and string literals):

```sh
al doc stdlib/ -o DocsSite/content/api/api-index.json --title "al Standard Library API"
```

The emitted `api-index.json` feeds directly into Esperluette's `ApiStore` (`FileProvider<ApiDocsCatalog>.json("content/api/api-index.json")`), generating:
- **`/api/`** — module index with symbol counts and formal verification coverage.
- **`/api/<module-slug>/`** — full module API reference rendered through `AlMarkdownRenderer` + `AlSyntaxHighlighter`, with right-hand `DocsTOC` navigation, `[[Symbol]]` cross-links, **Definition** links (`file:line` + GitHub permalink), and **Referenced by (`N`)** reverse-reference lists.
- **`/api/source/<file-slug>/`** — line-numbered, syntax-highlighted source pages with `#L<n>` anchors so clicking any definition or reference lands directly on the exact line.

[← Précédent Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Structured /// Documentation Comments](https://g-cqd.github.io/al/fr/guides/13-documentation-format#structured-documentation-comments)
2. [Supported Markdown & @ Directives](https://g-cqd.github.io/al/fr/guides/13-documentation-format#supported-markdown-directives)
3. [Definition & Reverse-Reference Graph (al doc)](https://g-cqd.github.io/al/fr/guides/13-documentation-format#definition-reverse-reference-graph-al-doc)
