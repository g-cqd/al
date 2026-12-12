# WorkStealingDeque · al.std.concurrency.thread · al

> Chase-Lev work-stealing deque circular slot & victim selection arithmetic. — struct in al.std.concurrency.thread.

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

1. [slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/workstealingdeque#slot)
2. [steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/workstealingdeque#steal-victim)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread) / WorkStealingDeque

STRUCT · al.std.concurrency.thread

## WorkStealingDeque

[concurrency/thread.al:25](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L25) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L25)

```al
pub struct WorkStealingDeque<T>
```

Chase-Lev work-stealing deque circular slot & victim selection arithmetic.

Fields

`var top: usize`

`var bottom: usize`

Methods (2)

[slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/workstealingdeque#slot)

Maps an unbounded deque cursor into `\[0, cap)` for a power-of-two capacity `cap`.

[steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/workstealingdeque#steal-victim)

Selects a victim worker index guaranteed never to equal `self_id`.

## [slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/workstealingdeque#slot)

1 requires · 1 ensures FormalSAT PROVEN (3)

[L30](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L30) [GitHub L30](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L30)

```al
pub fun slot(_ index: usize, cap: usize) -> usize
```

Maps an unbounded deque cursor into `[0, cap)` for a power-of-two capacity `cap`.

## [steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/workstealingdeque#steal-victim)

3 requires · 2 ensures FormalSAT PROVEN (4)

[L39](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L39)

```al
pub fun steal_victim(_ self_id: u32, attempt: u32, workers: u32) -> u32
```

Selects a victim worker index guaranteed never to equal `self_id`.

[Previous in al.std.concurrency.thread Thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/thread)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/workstealingdeque#slot)
2. [steal_victim](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread/workstealingdeque#steal-victim)
