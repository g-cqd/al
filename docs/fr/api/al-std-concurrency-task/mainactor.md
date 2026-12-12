# MainActor · al.std.concurrency.task · al

> Global actor serializing main-thread / UI state mutations (isolated(main)). Every method inside MainActor is isolated to MainActor by default; use nonisolated or concurrent to opt individual methods out. — global actor in al.std.concurrency.task.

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

1. [tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/mainactor#tick)
2. [executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/mainactor#executor-tag)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task) / MainActor

GLOBAL ACTOR · al.std.concurrency.task

## MainActor

[concurrency/task.al:10](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L10) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L10)

```al
pub global actor MainActor
```

Global actor serializing main-thread / UI state mutations (`isolated(main)`). Every method inside `MainActor` is isolated to `MainActor` by default; use `nonisolated` or `concurrent` to opt individual methods out.

Fields

`let executor_id: u32`

Methods (2)

[tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/mainactor#tick)

Isolated to `MainActor` by default (zero boilerplate!).

[executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/mainactor#executor-tag)

Opts a pure helper out of `MainActor` isolation via `nonisolated`.

## [tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/mainactor#tick)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L14](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L14) [GitHub L14](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L14)

```al
pub isolated(MainActor) async fun tick(_ frame: u32) -> u32
```

Isolated to `MainActor` by default (zero boilerplate!).

## [executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/mainactor#executor-tag)

 FormalSAT VERIFIED

[L24](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L24)

```al
pub nonisolated fun executor_tag() -> u32
```

Opts a pure helper out of `MainActor` isolation via `nonisolated`.

[Back to Module al.std.concurrency.task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task) [Next in al.std.concurrency.task TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskstate)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/mainactor#tick)
2. [executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/mainactor#executor-tag)
