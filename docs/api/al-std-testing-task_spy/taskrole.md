# TaskRole · al.std.testing.task_spy · al

> Role of a spawned task in a TaskProvider: - work: bounded application work settled transitively by TaskSpy.wait_for_all_tasks() - observation: long-lived stream / observation loop excluded from wait_for_all_tasks() so settling never hangs on background observers. — enum in al.std.testing.task_spy.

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

1. [is_work](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskrole#is-work)

[API](https://g-cqd.github.io/al/api) / [al.std.testing.task_spy](https://g-cqd.github.io/al/api/al-std-testing-task_spy) / TaskRole

ENUM · al.std.testing.task_spy

## TaskRole

[testing/task_spy.al:8](https://g-cqd.github.io/al/api/source/testing-task_spy-al#L8) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L8)

```al
pub enum TaskRole: u8
```

Role of a spawned task in a [`TaskProvider`](/api/al-std-testing-task_spy/taskprovider): - `work`: bounded application work settled transitively by `TaskSpy.wait_for_all_tasks()` - `observation`: long-lived stream / observation loop excluded from `wait_for_all_tasks()` so settling never hangs on background observers.

Cases

`case work`

`case observation`

Methods (1)

[is_work](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskrole#is-work)

Returns `true` when `role` represents bounded application `.work` (`0`).

## [is_work](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskrole#is-work)

1 requires · 1 ensures FormalSAT PROVEN (1)

[L16](https://g-cqd.github.io/al/api/source/testing-task_spy-al#L16) [GitHub L16](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L16)

```al
pub fun is_work(_ role: u8) -> bool
```

Returns `true` when `role` represents bounded application `.work` (`0`).

**Returns:** `true` iff `role == 0`.

| Parameter | Description |
| --- | --- |
| `role` |

Encoded `TaskRole` discriminant (`0` or `1`).

 |

[Back to Module al.std.testing.task_spy](https://g-cqd.github.io/al/api/al-std-testing-task_spy) [Next in al.std.testing.task_spy TaskProvider](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskprovider)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [is_work](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskrole#is-work)
