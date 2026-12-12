# MemoryOrder · al.std.concurrency.atomic · al

> C++20 / Rust / ARM64 LSE memory ordering semantics for Atomic<T>. — enum in al.std.concurrency.atomic.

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

1. [has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder#has-acquire)
2. [has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder#has-release)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) / MemoryOrder

ENUM · al.std.concurrency.atomic

## MemoryOrder

[concurrency/atomic.al:5](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L5) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L5)

```al
pub enum MemoryOrder: u8
```

C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic<T>`.

Cases

`case relaxed`

`case acquire`

`case release`

`case acq_rel`

`case seq_cst`

Methods (2)

[has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder#has-acquire)

Returns `true` when `order` guarantees acquire visibility for subsequent reads.

[has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder#has-release)

Returns `true` when `order` guarantees release visibility for prior writes.

## [has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder#has-acquire)

1 requires · 1 ensures FormalSAT PROVEN (1)

[L13](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L13) [GitHub L13](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L13)

```al
pub fun has_acquire(_ order: u8) -> bool
```

Returns `true` when `order` guarantees acquire visibility for subsequent reads.

## [has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder#has-release)

1 requires · 1 ensures FormalSAT PROVEN (1)

[L22](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L22) [GitHub L22](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L22)

```al
pub fun has_release(_ order: u8) -> bool
```

Returns `true` when `order` guarantees release visibility for prior writes.

[Back to Module al.std.concurrency.atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) [Next in al.std.concurrency.atomic Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder#has-acquire)
2. [has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder#has-release)
