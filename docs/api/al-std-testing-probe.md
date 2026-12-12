# al.std.testing.probe · API · al

> Concurrent async test synchronization primitives (EventProbe, AsyncGate, AsyncLatch) for zero-sleep deterministic rendezvous. (14 symbols in testing/probe.al).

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

1. [Structures](https://g-cqd.github.io/al/api/al-std-testing-probe#structures)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.testing.probe

TESTING · safe · 3 TYPES · 14 SYMBOLS

## al.std.testing.probe

Concurrent async test synchronization primitives ([`EventProbe`](/api/al-std-testing-probe/eventprobe), [`AsyncGate`](/api/al-std-testing-probe/asyncgate), [`AsyncLatch`](/api/al-std-testing-probe/asynclatch)) for zero-sleep deterministic rendezvous.

Source [testing/probe.al](https://g-cqd.github.io/al/api/source/testing-probe-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al)· Imports [al.std.concurrency.atomic](https://g-cqd.github.io/al/api/al-std-concurrency-atomic) [al.std.concurrency.sync](https://g-cqd.github.io/al/api/al-std-concurrency-sync)

## Structures

[EventProbestruct 5](https://g-cqd.github.io/al/api/al-std-testing-probe/eventprobe)

Suspend-until-count / suspend-until-predicate event probe (`EventProbe\<Event>`).

[AsyncGatestruct 1](https://g-cqd.github.io/al/api/al-std-testing-probe/asyncgate)

One-shot async gate (`AsyncGate`): starts closed (`0`), opens permanently (`1`), waking all waiters.

[AsyncLatchstruct 5](https://g-cqd.github.io/al/api/al-std-testing-probe/asynclatch)

Countdown synchronization latch (`AsyncLatch`): releases once `remaining` reaches `0`.

[Previous Module al.std.testing.clock](https://g-cqd.github.io/al/api/al-std-testing-clock) [Next Module al.std.testing.property](https://g-cqd.github.io/al/api/al-std-testing-property)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Structures](https://g-cqd.github.io/al/api/al-std-testing-probe#structures)
