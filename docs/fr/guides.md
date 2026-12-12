# Guides · al

> Guides progressifs des premières variables et fonctions jusqu’aux arènes mémoire, keypaths, preuves, SIMD, WebAssembly et hot reload.

[Retour](https://g-cqd.github.io/al/fr/)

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

Compilé · Vérifié · Natif & WASM

## Guides

Guides progressifs des premières variables et fonctions jusqu’aux arènes mémoire, keypaths, preuves, SIMD, WebAssembly et hot reload.

[Basics First Steps Primitive types, variables, operators, strings, functions, loops, spacing rules, and # compile-time checks. 5 min de lecture](https://g-cqd.github.io/al/fr/guides/01-getting-started) [Basics Data: Structs & Enums Define structs with defaults and methods, algebraic enums, Option\<T> (T?), raw/packed wire enums, and exhaustive switches. 3 min de lecture](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums) [Basics Collections & Errors Work with Arrays, Maps, zero-copy Spans, exclusive yield accessors, typed errors, ?, catch, and defer on_err cleanup. 5 min de lecture](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections) [Core Concepts Memory Without Headaches Values, Span\<T>, branded Arenas with Rooted\<T>, immutable Shared\<T>, and Free vs Linear kinds — zero classes, cycles, or \<'a>. 4 min de lecture](https://g-cqd.github.io/al/fr/guides/04-memory-model) [Core Concepts Protocols & Functional Style Swift-style protocols with #derive-proven laws, fused .iter() chains with { x in ... }, FBIP trees, and protocol-bound custom operators. 4 min de lecture](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp) [Expressiveness KeyPaths, Builders & Metaprogramming Contextual .() construction, zero-cost \\.keypaths, 2-phase # metaprogramming, Callable, DynamicKeyPath/DynamicMember, and inline streaming builders. 5 min de lecture](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls) [Assurance Contracts, Proofs & Reflection Verify bounds, overflow, 32-bit-portable usize, module policies (draft/safe/proven/sealed), and compile/runtime reflect.\* manifests. 4 min de lecture](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection) [Performance & Security SIMD, Constant-Time & WebAssembly Write one scalar reference and specialize NEON, AVX2, and WASM SIMD128 with proven equivalence, honest constant-time, and WIT components. 5 min de lecture](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm) [Concurrency & Runtime Actors & Native Hot Reload Isolated non-reentrant actors, linear on_fault cleanup, monomorphic seam boundaries, and proof-carrying migrate lenses. 3 min de lecture](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload) [Tooling Backends, Linking & Packages Three parallel compilation lanes (Direct Silicon/WASM, LLVM IR, FFI), Mach-O/ELF linking, and capability-sandboxed al.toml packages. 5 min de lecture](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages) [Tooling Syntax Highlighting & Tooling How al code is highlighted across this site, AemiLexers, VS Code (TextMate), and Neovim/Helix/Zed (Tree-sitter). 3 min de lecture](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting) [Concurrency & Runtime Concurrency, Sync, Native FFI & Testing Global actors with isolated(main)/concurrent, async let, Lock\<T> & Semaphore, native OS syscalls, type-scoped stdlib, FormalSAT verification, and parameterized test suites. 14 min de lecture](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing) [Tooling & Documentation Documentation Format & API Site Generation Structured /// Markdown doc comments, @param/@returns/@throws/@see directives, \[\[Symbol\]\] cross-links, cross-file reference graphs, and Esperluette API website generation. 3 min de lecture](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
