# Outcome · al.std.concurrency.session · al

> Tagged algebraic enum carrying heterogeneous payloads (%enum.Outcome = type { i8, i64 }) with compile-time exhaustive switch checking in AlCheck. — enum in al.std.concurrency.session.

[Retour](https://g-cqd.github.io/al/fr/api)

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

1. [unwrap_or](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session/outcome#unwrap-or)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.session](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session) / Outcome

ENUM · al.std.concurrency.session

## Outcome

[concurrency/session.al:18](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L18) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L18)

```al
pub enum Outcome
```

Tagged algebraic `enum` carrying heterogeneous payloads (`%enum.Outcome = type { i8, i64 }`) with compile-time exhaustive `switch` checking in `AlCheck`.

Cases

`case empty`

`case ok(i64)`

`case failed(i32)`

Methods (1)

[unwrap_or](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session/outcome#unwrap-or)

Evaluates an `Outcome` exhaustively via tagged payload pattern matching.

## [unwrap_or](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session/outcome#unwrap-or)

 FormalSAT VERIFIED

[L24](https://g-cqd.github.io/al/fr/api/source/concurrency-session-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/session.al#L24)

```al
pub fun unwrap_or(_ outcome: Outcome, fallback: i64) -> i64
```

Evaluates an `Outcome` exhaustively via tagged payload pattern matching.

[Previous in al.std.concurrency.session ConnectionSession](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session/connectionsession)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [unwrap_or](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session/outcome#unwrap-or)
