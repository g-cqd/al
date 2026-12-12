# al.std.concurrency.task · API · al

> Structured concurrency tasks (Task), parallel POSIX worker pools (TaskGroup), and global MainActor. (11 symbols in concurrency/task.al).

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

1. [MainActor](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor)
2. [MainActor.tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-tick)
3. [MainActor.executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-executor-tag)
4. [TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskstate)
5. [Task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task)
6. [Task.start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-start)
7. [Task.cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-cancel)
8. [Task.compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-compute-and-commit)
9. [TaskGroup](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup)
10. [TaskGroup.spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-spawn)
11. [TaskGroup.join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-join)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.task

CONCURRENCY · safe · 11 SYMBOLS · 7 VERIFIED

## al.std.concurrency.task

Structured concurrency tasks ([`Task`](#task)), parallel POSIX worker pools ([`TaskGroup`](#taskgroup)), and global [`MainActor`](#mainactor).

Source [concurrency/task.al](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al)· Imports [al.std.concurrency.atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) [al.std.concurrency.sync](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync)

Topics

Actors

[MainActor](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor)

Global actor serializing main-thread / UI state mutations (`isolated(main)`). Every method inside `MainActor` is isolated to `MainActor` by default; use `nonisolated` or `concurrent` to opt individual methods out.

Structures

[Task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task)

Structured asynchronous task (`Task\<T>`) with FormalSAT-proven lifecycle & cancellation.

[TaskGroup](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup)

Structured `TaskGroup\<T>` bounding child task lifetimes & in-flight accounting.

Enumerations

[TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskstate)

Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).

## [MainActor](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor)

global actor

[concurrency/task.al:10](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L10) [GitHub L10](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L10)

```al
pub global actor MainActor
```

Global actor serializing main-thread / UI state mutations (`isolated(main)`). Every method inside [`MainActor`](#mainactor) is isolated to [`MainActor`](#mainactor) by default; use `nonisolated` or `concurrent` to opt individual methods out.

Fields

`let executor_id: u32`

Methods

### [MainActor.tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-tick)

method 1 requires · 1 ensures FormalSAT PROVEN (2)

[concurrency/task.al:14](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L14) [GitHub L14](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L14)

```al
pub isolated(MainActor) async fun tick(_ frame: u32) -> u32
```

Isolated to [`MainActor`](#mainactor) by default (zero boilerplate!).

### [MainActor.executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-executor-tag)

method FormalSAT VERIFIED

[concurrency/task.al:24](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L24)

```al
pub nonisolated fun executor_tag() -> u32
```

Opts a pure helper out of [`MainActor`](#mainactor) isolation via `nonisolated`.

## [TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskstate)

enum

[concurrency/task.al:28](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L28) [GitHub L28](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L28)

```al
pub enum TaskState: u8
```

Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).

Cases

`case pending`

`case running`

`case completed`

`case cancelled`

## [Task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task)

struct

[concurrency/task.al:36](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L36) [GitHub L36](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L36)

```al
pub struct Task<T>
```

Structured asynchronous task (`Task<T>`) with FormalSAT-proven lifecycle & cancellation.

Fields

`var state: u8`

Methods

### [Task.start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-start)

method 1 requires · 3 ensures FormalSAT PROVEN (3)

[concurrency/task.al:40](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L40) [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L40)

```al
pub fun start(_ state: u8) -> u8
```

Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.

### [Task.cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-cancel)

method 1 requires · 3 ensures FormalSAT PROVEN (3)

[concurrency/task.al:51](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L51) [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L51)

```al
pub fun cancel(_ state: u8) -> u8
```

Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.

### [Task.compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-compute-and-commit)

method 1 requires · 1 ensures FormalSAT PROVEN (2)

[concurrency/task.al:63](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L63) [GitHub L63](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L63)

```al
pub concurrent async fun compute_and_commit(_ frame: u32) -> u32
```

Runs background work on the global cooperative pool and commits on `isolated(main)`.

## [TaskGroup](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup)

struct

[concurrency/task.al:74](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L74) [GitHub L74](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L74)

```al
pub struct TaskGroup<T>
```

Structured `TaskGroup<T>` bounding child task lifetimes & in-flight accounting.

Fields

`var in_flight: u32`

`let max_children: u32`

Methods

### [TaskGroup.spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-spawn)

method 1 requires · 2 ensures FormalSAT PROVEN (3)

[concurrency/task.al:79](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L79) [GitHub L79](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L79)

```al
pub fun spawn(_ in_flight: u32, max_children: u32) -> u32
```

Accounts for spawning one child task up to `max_children`.

### [TaskGroup.join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-join)

method 2 ensures FormalSAT PROVEN (3)

[concurrency/task.al:89](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L89) [GitHub L89](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L89)

```al
pub fun join(_ in_flight: u32) -> u32
```

Accounts for joining one completed child task; never underflows `0`.

[Previous Module al.std.concurrency.sync](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync) [Next Module al.std.concurrency.thread](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MainActor](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor)
2. [MainActor.tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-tick)
3. [MainActor.executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-executor-tag)
4. [TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskstate)
5. [Task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task)
6. [Task.start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-start)
7. [Task.cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-cancel)
8. [Task.compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-compute-and-commit)
9. [TaskGroup](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup)
10. [TaskGroup.spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-spawn)
11. [TaskGroup.join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-join)
