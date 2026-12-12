# Task · al.std.concurrency.task · al

> Structured asynchronous task (Task<T>) with FormalSAT-proven lifecycle & cancellation. — struct in al.std.concurrency.task.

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

1. [start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#start)
2. [cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#cancel)
3. [compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#compute-and-commit)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task) / Task

STRUCT · al.std.concurrency.task

## Task

[concurrency/task.al:36](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L36) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L36)

```al
pub struct Task<T>
```

Structured asynchronous task (`Task<T>`) with FormalSAT-proven lifecycle & cancellation.

Fields

`var state: u8`

Methods (3)

[start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#start)

Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.

[cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#cancel)

Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.

[compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#compute-and-commit)

Runs background work on the global cooperative pool and commits on `isolated(main)`.

## [start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#start)

1 requires · 3 ensures FormalSAT PROVEN (3)

[L40](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L40) [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L40)

```al
pub fun start(_ state: u8) -> u8
```

Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.

## [cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#cancel)

1 requires · 3 ensures FormalSAT PROVEN (3)

[L51](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L51) [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L51)

```al
pub fun cancel(_ state: u8) -> u8
```

Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.

## [compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#compute-and-commit)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L63](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L63) [GitHub L63](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L63)

```al
pub concurrent async fun compute_and_commit(_ frame: u32) -> u32
```

Runs background work on the global cooperative pool and commits on `isolated(main)`.

[Previous in al.std.concurrency.task TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskstate) [Next in al.std.concurrency.task TaskGroup](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/taskgroup)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#start)
2. [cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#cancel)
3. [compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task/task#compute-and-commit)
