# Thread · al.std.concurrency.thread · al

> OS hardware thread topology helpers written directly in al via native syscalls. — struct in al.std.concurrency.thread.

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [sc_nprocessors_onln](https://g-cqd.github.io/al/api/al-std-concurrency-thread/thread#sc-nprocessors-onln)
2. [online_cpus](https://g-cqd.github.io/al/api/al-std-concurrency-thread/thread#online-cpus)

[API](https://g-cqd.github.io/al/api) / [al.std.concurrency.thread](https://g-cqd.github.io/al/api/al-std-concurrency-thread) / Thread

STRUCT · al.std.concurrency.thread

## Thread

[concurrency/thread.al:8](https://g-cqd.github.io/al/api/source/concurrency-thread-al#L8) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L8)

```al
pub struct Thread
```

OS hardware thread topology helpers written directly in `al` via `native` syscalls.

Methods (2)

[sc_nprocessors_onln](https://g-cqd.github.io/al/api/al-std-concurrency-thread/thread#sc-nprocessors-onln)

Darwin `sysconf(3)` selector constant `_SC_NPROCESSORS_ONLN` (`58`).

[online_cpus](https://g-cqd.github.io/al/api/al-std-concurrency-thread/thread#online-cpus)

Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.

## [sc_nprocessors_onln](https://g-cqd.github.io/al/api/al-std-concurrency-thread/thread#sc-nprocessors-onln)

 FormalSAT VERIFIED

[L12](https://g-cqd.github.io/al/api/source/concurrency-thread-al#L12) [GitHub L12](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L12)

```al
pub fun sc_nprocessors_onln() -> i32
```

Darwin `sysconf(3)` selector constant `_SC_NPROCESSORS_ONLN` (`58`).

**Returns:** POSIX sysconf constant for online processor count.

## [online_cpus](https://g-cqd.github.io/al/api/al-std-concurrency-thread/thread#online-cpus)

 FormalSAT VERIFIED

[L18](https://g-cqd.github.io/al/api/source/concurrency-thread-al#L18) [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al#L18)

```al
pub fun online_cpus() -> usize
```

Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.

**Returns:** Number of active logical CPU cores (minimum `1`).

**See also:** [`WorkStealingDeque`](/api/al-std-concurrency-thread/workstealingdeque)

[Back to Module al.std.concurrency.thread](https://g-cqd.github.io/al/api/al-std-concurrency-thread) [Next in al.std.concurrency.thread WorkStealingDeque](https://g-cqd.github.io/al/api/al-std-concurrency-thread/workstealingdeque)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [sc_nprocessors_onln](https://g-cqd.github.io/al/api/al-std-concurrency-thread/thread#sc-nprocessors-onln)
2. [online_cpus](https://g-cqd.github.io/al/api/al-std-concurrency-thread/thread#online-cpus)
