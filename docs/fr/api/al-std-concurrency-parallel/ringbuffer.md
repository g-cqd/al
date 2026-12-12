# RingBuffer · al.std.concurrency.parallel · al

> Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic. — struct in al.std.concurrency.parallel.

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

1. [slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/ringbuffer#slot)
2. [len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/ringbuffer#len)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel) / RingBuffer

STRUCT · al.std.concurrency.parallel

## RingBuffer

[concurrency/parallel.al:65](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L65) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L65)

```al
pub struct RingBuffer
```

Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.

Fields

`var head: usize`

`var tail: usize`

Methods (2)

[slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/ringbuffer#slot)

Maps a monotonic cursor into `\[0, cap)` for a power-of-two capacity `cap`.

[len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/ringbuffer#len)

Computes queued item count (`tail - head`).

## [slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/ringbuffer#slot)

1 requires · 1 ensures FormalSAT PROVEN (3)

[L70](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L70) [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L70)

```al
pub fun slot(_ cursor: usize, cap: usize) -> usize
```

Maps a monotonic cursor into `[0, cap)` for a power-of-two capacity `cap`.

## [len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/ringbuffer#len)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L79](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L79) [GitHub L79](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al#L79)

```al
pub fun len(_ head: usize, tail: usize) -> usize
```

Computes queued item count (`tail - head`).

[Previous in al.std.concurrency.parallel Parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/parallel)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [slot](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/ringbuffer#slot)
2. [len](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel/ringbuffer#len)
