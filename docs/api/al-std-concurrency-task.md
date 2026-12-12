# al.std.concurrency.task · API · al

> Structured concurrency tasks (Task), parallel POSIX worker pools (TaskGroup), and global MainActor. (11 symbols in concurrency/task.al).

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

1. [Actors](https://g-cqd.github.io/al/api/al-std-concurrency-task#actors)
2. [Structures](https://g-cqd.github.io/al/api/al-std-concurrency-task#structures)
3. [Enumerations](https://g-cqd.github.io/al/api/al-std-concurrency-task#enumerations)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.concurrency.task

CONCURRENCY · safe · 4 TYPES · 11 SYMBOLS

## al.std.concurrency.task

Structured concurrency tasks ([`Task`](/api/al-std-concurrency-task/task)), parallel POSIX worker pools ([`TaskGroup`](/api/al-std-concurrency-task/taskgroup)), and global [`MainActor`](/api/al-std-concurrency-task/mainactor).

Source [concurrency/task.al](https://g-cqd.github.io/al/api/source/concurrency-task-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al)· Imports [al.std.concurrency.atomic](https://g-cqd.github.io/al/api/al-std-concurrency-atomic) [al.std.concurrency.sync](https://g-cqd.github.io/al/api/al-std-concurrency-sync)

## Actors

[MainActorglobal actor 2](https://g-cqd.github.io/al/api/al-std-concurrency-task/mainactor)

Global actor serializing main-thread / UI state mutations (`isolated(main)`). Every method inside `MainActor` is isolated to `MainActor` by default; use `nonisolated` or `concurrent` to opt individual methods out.

## Structures

[Taskstruct 3](https://g-cqd.github.io/al/api/al-std-concurrency-task/task)

Structured asynchronous task (`Task\<T>`) with FormalSAT-proven lifecycle & cancellation.

[TaskGroupstruct 2](https://g-cqd.github.io/al/api/al-std-concurrency-task/taskgroup)

Structured `TaskGroup\<T>` bounding child task lifetimes & in-flight accounting.

## Enumerations

[TaskStateenum](https://g-cqd.github.io/al/api/al-std-concurrency-task/taskstate)

Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).

[Previous Module al.std.concurrency.sync](https://g-cqd.github.io/al/api/al-std-concurrency-sync) [Next Module al.std.concurrency.thread](https://g-cqd.github.io/al/api/al-std-concurrency-thread)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Actors](https://g-cqd.github.io/al/api/al-std-concurrency-task#actors)
2. [Structures](https://g-cqd.github.io/al/api/al-std-concurrency-task#structures)
3. [Enumerations](https://g-cqd.github.io/al/api/al-std-concurrency-task#enumerations)
