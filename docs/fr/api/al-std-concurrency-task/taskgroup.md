# TaskGroup · al.std.concurrency.task · al

> Structured TaskGroup<T> bounding child task lifetimes & in-flight accounting. — struct in al.std.concurrency.task.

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

1. [spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup#spawn)
2. [join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup#join)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task) / TaskGroup

STRUCT · al.std.concurrency.task

## TaskGroup

[concurrency/task.al:74](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L74) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L74)

```al
pub struct TaskGroup<T>
```

Structured `TaskGroup<T>` bounding child task lifetimes & in-flight accounting.

Fields

`var in_flight: u32`

`let max_children: u32`

Methods (2)

[spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup#spawn)

Accounts for spawning one child task up to `max_children`.

[join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup#join)

Accounts for joining one completed child task; never underflows `0`.

## [spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup#spawn)

1 requires · 2 ensures FormalSAT PROVEN (3)

[L79](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L79) [GitHub L79](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L79)

```al
pub fun spawn(_ in_flight: u32, max_children: u32) -> u32
```

Accounts for spawning one child task up to `max_children`.

## [join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup#join)

2 ensures FormalSAT PROVEN (3)

[L89](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L89) [GitHub L89](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L89)

```al
pub fun join(_ in_flight: u32) -> u32
```

Accounts for joining one completed child task; never underflows `0`.

[Previous in al.std.concurrency.task Task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup#spawn)
2. [join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup#join)
