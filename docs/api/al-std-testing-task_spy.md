# al.std.testing.task_spy · API · al

> Injectable structured-concurrency test seam (TaskProvider, LiveTaskProvider, and linear TaskSpy) for deterministic task settling. (11 symbols in testing/task_spy.al).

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

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-testing-task_spy#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-testing-task_spy#structures)
3. [Enumerations](https://g-cqd.github.io/al/api/al-std-testing-task_spy#enumerations)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.testing.task_spy

TESTING · safe · 4 TYPES · 11 SYMBOLS

## al.std.testing.task_spy

Injectable structured-concurrency test seam ([`TaskProvider`](/api/al-std-testing-task_spy/taskprovider), [`LiveTaskProvider`](/api/al-std-testing-task_spy/livetaskprovider), and linear [`TaskSpy`](/api/al-std-testing-task_spy/taskspy)) for deterministic task settling.

Source [testing/task_spy.al](https://g-cqd.github.io/al/api/source/testing-task_spy-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al)

## Protocols & Sessions

[TaskProviderprotocol](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskprovider)

Injectable task-spawning seam mirroring `Task` so library code defaults to `LiveTaskProvider` in production while tests inject `TaskSpy` to settle all spawned work deterministically.

## Structures

[LiveTaskProviderstruct 1](https://g-cqd.github.io/al/api/al-std-testing-task_spy/livetaskprovider)

Zero-overhead production `TaskProvider` forwarding directly to `Task`.

[TaskSpylinear struct 5](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskspy)

Deterministic test spy implementing `TaskProvider`.

## Enumerations

[TaskRoleenum 1](https://g-cqd.github.io/al/api/al-std-testing-task_spy/taskrole)

Role of a spawned task in a `TaskProvider`: - `work`: bounded application work settled transitively by `TaskSpy.wait_for_all_tasks()` - `observation`: long-lived stream / observation loop excluded from `wait_for_all_tasks()` so settling never hangs on background observers.

[Previous Module al.std.testing.registry](https://g-cqd.github.io/al/api/al-std-testing-registry)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-testing-task_spy#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-testing-task_spy#structures)
3. [Enumerations](https://g-cqd.github.io/al/api/al-std-testing-task_spy#enumerations)
