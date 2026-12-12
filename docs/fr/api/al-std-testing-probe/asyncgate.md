# AsyncGate · al.std.testing.probe · al

> One-shot async gate (AsyncGate): starts closed (0), opens permanently (1), waking all waiters. — struct in al.std.testing.probe.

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

1. [open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/asyncgate#open)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.probe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe) / AsyncGate

STRUCT · al.std.testing.probe

## AsyncGate

[testing/probe.al:60](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L60) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L60)

```al
pub struct AsyncGate
```

One-shot async gate (`AsyncGate`): starts closed (`0`), opens permanently (`1`), waking all waiters.

Fields

`var is_open: bool`

Methods (1)

[open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/asyncgate#open)

Opens the gate monotonically (`false -> true`, idempotent once open).

## [open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/asyncgate#open)

1 ensures FormalSAT PROVEN (1)

[L64](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L64) [GitHub L64](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al#L64)

```al
pub fun open(_ currently_open: bool) -> bool
```

Opens the gate monotonically (`false -> true`, idempotent once open).

[Previous in al.std.testing.probe EventProbe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/eventprobe) [Next in al.std.testing.probe AsyncLatch](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/asynclatch)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [open](https://g-cqd.github.io/al/fr/api/al-std-testing-probe/asyncgate#open)
