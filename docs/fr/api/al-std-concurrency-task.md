# al.std.concurrency.task · API · al

> Structured concurrency tasks (`Task`), parallel POSIX worker pools (`TaskGroup`), and global `MainActor`. (11 symbols in concurrency/task.al).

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

CONCURRENCY · safe · 11 SYMBOLS · ☑ 7 VERIFIED

## al.std.concurrency.task

Structured concurrency tasks (\`Task\`), parallel POSIX worker pools (\`TaskGroup\`), and global \`MainActor\`.

Source: [`concurrency/task.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al)· [View concurrency/task.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al)· Imports: [`al.std.concurrency.atomic`](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) [`al.std.concurrency.sync`](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync)

Symbols in al.std.concurrency.task

[MainActor (global actor)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor) [TaskState (enum)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskstate) [Task (struct)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task) [TaskGroup (struct)](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup)

## [MainActor](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor)

global actor

```al
pub global actor MainActor
```

Definition: [concurrency/task.al:10](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L10)· [GitHub L10](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L10)

Global actor serializing main-thread / UI state mutations (`isolated(main)`). Every method inside [`MainActor`](#mainactor) is isolated to [`MainActor`](#mainactor) by default; use `nonisolated` or `concurrent` to opt individual methods out.

Fields

`let executor_id: u32`

Referenced by (1)

- [concurrency/task.al:68](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L68) — `async let next_frame: u32 = MainActor.tick(frame)`

### [MainActor.tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-tick)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub isolated(MainActor) async fun tick(_ frame: u32) -> u32
```

Definition: [concurrency/task.al:14](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L14)· [GitHub L14](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L14)

Isolated to [`MainActor`](#mainactor) by default (zero boilerplate!).

Referenced by (1)

- [concurrency/task.al:68](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L68) — `async let next_frame: u32 = MainActor.tick(frame)`

### [MainActor.executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-executor-tag)

method ☑ FormalSAT VERIFIED

```al
pub nonisolated fun executor_tag() -> u32
```

Definition: [concurrency/task.al:24](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L24)· [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L24)

Opts a pure helper out of [`MainActor`](#mainactor) isolation via `nonisolated`.

## [TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskstate)

enum

```al
pub enum TaskState: u8
```

Definition: [concurrency/task.al:28](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L28)· [GitHub L28](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L28)

Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).

Cases

`case pending`

`case running`

`case completed`

`case cancelled`

## [Task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task)

struct

```al
pub struct Task<T>
```

Definition: [concurrency/task.al:36](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L36)· [GitHub L36](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L36)

Structured asynchronous task (`Task<T>`) with FormalSAT-proven lifecycle & cancellation.

Fields

`var state: u8`

Referenced by (2)

- [concurrency/task.al:100](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L100) — `let s1: u8 = Task\<u32>.start(0)`
- [concurrency/task.al:101](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L101) — `s1 == 1 && Task\<u32>.cancel(s1) == 3 && Task\<u32>.cancel(2) == 2`

### [Task.start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-start)

method 1 requires · 3 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun start(_ state: u8) -> u8
```

Definition: [concurrency/task.al:40](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L40)· [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L40)

Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.

### [Task.cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-cancel)

method 1 requires · 3 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun cancel(_ state: u8) -> u8
```

Definition: [concurrency/task.al:51](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L51)· [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L51)

Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.

### [Task.compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-compute-and-commit)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub concurrent async fun compute_and_commit(_ frame: u32) -> u32
```

Definition: [concurrency/task.al:63](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L63)· [GitHub L63](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L63)

Runs background work on the global cooperative pool and commits on `isolated(main)`.

## [TaskGroup](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup)

struct

```al
pub struct TaskGroup<T>
```

Definition: [concurrency/task.al:74](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L74)· [GitHub L74](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L74)

Structured `TaskGroup<T>` bounding child task lifetimes & in-flight accounting.

Fields

`var in_flight: u32`

`let max_children: u32`

Referenced by (4)

- [concurrency/task.al:105](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L105) — `TaskGroup\<u32>.spawn(count as u32, max_children: 8) == (count as u32) + 1`
- [concurrency/task.al:106](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L106) — `&& TaskGroup\<u32>.join((count as u32) + 1) == (count as u32)`
- [concurrency/task.al:112](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L112) — `TaskGroup\<u64>.run(workers: 8) { wid in`
- [crypto/argon2.al:239](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L239) — `TaskGroup\<u64>.run(workers: workers) { wid in`

### [TaskGroup.spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-spawn)

method 1 requires · 2 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun spawn(_ in_flight: u32, max_children: u32) -> u32
```

Definition: [concurrency/task.al:79](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L79)· [GitHub L79](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L79)

Accounts for spawning one child task up to `max_children`.

### [TaskGroup.join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-join)

method 2 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun join(_ in_flight: u32) -> u32
```

Definition: [concurrency/task.al:89](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L89)· [GitHub L89](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L89)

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
