# LiveTaskProvider · al.std.testing.task_spy · al

> Zero-overhead production TaskProvider forwarding directly to Task. — struct in al.std.testing.task_spy.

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

1. [tracks_handles](https://g-cqd.github.io/al/api/al-std-testing-task_spy/livetaskprovider#tracks-handles)

[API](https://g-cqd.github.io/al/api) / [al.std.testing.task_spy](https://g-cqd.github.io/al/api/al-std-testing-task_spy) / LiveTaskProvider

STRUCT · al.std.testing.task_spy

## LiveTaskProvider

[testing/task_spy.al:32](https://g-cqd.github.io/al/api/source/testing-task_spy-al#L32) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L32)

```al
pub struct LiveTaskProvider: TaskProvider
```

Zero-overhead production [`TaskProvider`](/api/al-std-testing-task_spy/taskprovider) forwarding directly to [`Task`](/api/al-std-concurrency-task/task).

Methods (1)

[tracks_handles](https://g-cqd.github.io/al/api/al-std-testing-task_spy/livetaskprovider#tracks-handles)

Returns `false` because production tasks are not intercepted by a spy handle registry.

## [tracks_handles](https://g-cqd.github.io/al/api/al-std-testing-task_spy/livetaskprovider#tracks-handles)

 FormalSAT VERIFIED

[L34](https://g-cqd.github.io/al/api/source/testing-task_spy-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L34)

```al
pub fun tracks_handles() -> bool
```

Returns `false` because production tasks are not intercepted by a spy handle registry.

[Previous in al.std.testing.task_spy TaskProvider](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskprovider) [Next in al.std.testing.task_spy TaskSpy](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskspy)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [tracks_handles](https://g-cqd.github.io/al/api/al-std-testing-task_spy/livetaskprovider#tracks-handles)
