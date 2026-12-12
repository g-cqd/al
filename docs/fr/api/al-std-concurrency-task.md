# al.std.concurrency.task · API · al

> API documentation for al.std.concurrency.task (11 symbols) in concurrency/task.al.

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
3. [MainActor.executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-executor_tag)
4. [TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskstate)
5. [Task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task)
6. [Task.start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-start)
7. [Task.cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-cancel)
8. [Task.compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-compute_and_commit)
9. [TaskGroup](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup)
10. [TaskGroup.spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-spawn)
11. [TaskGroup.join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-join)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.task

CONCURRENCY · safe · 11 SYMBOLS

## al.std.concurrency.task

Source: [`concurrency/task.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al) · [View concurrency/task.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al)

**Imports:** [`al.std.concurrency.atomic`](/fr/api/al-std-concurrency-atomic), [`al.std.concurrency.sync`](/fr/api/al-std-concurrency-sync)

## MainActor {#mainactor}

`global actor`

```al
global actor MainActor
```

**Definition:** [`concurrency/task.al:9`](/fr/api/source/concurrency-task-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L9)

Global actor serializing main-thread / UI state mutations (`isolated(main)`). Every method inside [`MainActor`](#mainactor) is isolated to [`MainActor`](#mainactor) by default; use `nonisolated` or `concurrent` to opt individual methods out.

**Referenced by (1):**

- [`concurrency/task.al:67`](/fr/api/source/concurrency-task-al#L67) — `async let next_frame: u32 = MainActor.tick(frame)`

---

### MainActor.tick {#mainactor-tick}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
async fun MainActor.tick(frame: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/task.al:13`](/fr/api/source/concurrency-task-al#L13) · [GitHub `L13`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L13)

Isolated to [`MainActor`](#mainactor) by default (zero boilerplate!).

**Referenced by (1):**

- [`concurrency/task.al:67`](/fr/api/source/concurrency-task-al#L67) — `async let next_frame: u32 = MainActor.tick(frame)`

---

### MainActor.executor_tag {#mainactor-executor_tag}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MainActor.executor_tag() -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/task.al:23`](/fr/api/source/concurrency-task-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L23)

---

## TaskState {#taskstate}

`enum`

```al
enum TaskState { pending, running, completed, cancelled }
```

**Definition:** [`concurrency/task.al:27`](/fr/api/source/concurrency-task-al#L27) · [GitHub `L27`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L27)

Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).

---

## Task {#task}

`struct`

```al
public struct Task
```

**Definition:** [`concurrency/task.al:35`](/fr/api/source/concurrency-task-al#L35) · [GitHub `L35`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L35)

Structured asynchronous task (`Task<T>`) with FormalSAT-proven lifecycle & cancellation.

**Referenced by (2):**

- [`concurrency/task.al:99`](/fr/api/source/concurrency-task-al#L99) — `let s1: u8 = Task<u32>.start(0)`
- [`concurrency/task.al:100`](/fr/api/source/concurrency-task-al#L100) — `s1 == 1 && Task<u32>.cancel(s1) == 3 && Task<u32>.cancel(2) == 2`

---

### Task.start {#task-start}

`method` · `1 requires · 3 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun Task.start(state: named(name: "u8", args: [])) -> named(name: "u8", args: [])
```

**Definition:** [`concurrency/task.al:39`](/fr/api/source/concurrency-task-al#L39) · [GitHub `L39`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L39)

Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.

---

### Task.cancel {#task-cancel}

`method` · `1 requires · 3 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun Task.cancel(state: named(name: "u8", args: [])) -> named(name: "u8", args: [])
```

**Definition:** [`concurrency/task.al:50`](/fr/api/source/concurrency-task-al#L50) · [GitHub `L50`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L50)

Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.

---

### Task.compute_and_commit {#task-compute_and_commit}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
async fun Task.compute_and_commit(frame: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/task.al:62`](/fr/api/source/concurrency-task-al#L62) · [GitHub `L62`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L62)

---

## TaskGroup {#taskgroup}

`struct`

```al
public struct TaskGroup
```

**Definition:** [`concurrency/task.al:73`](/fr/api/source/concurrency-task-al#L73) · [GitHub `L73`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L73)

Structured `TaskGroup<T>` bounding child task lifetimes & in-flight accounting.

**Referenced by (4):**

- [`concurrency/task.al:104`](/fr/api/source/concurrency-task-al#L104) — `TaskGroup<u32>.spawn(count as u32, max_children: 8) == (count as u32) + 1`
- [`concurrency/task.al:105`](/fr/api/source/concurrency-task-al#L105) — `&& TaskGroup<u32>.join((count as u32) + 1) == (count as u32)`
- [`concurrency/task.al:111`](/fr/api/source/concurrency-task-al#L111) — `TaskGroup<u64>.run(workers: 8) { wid in`
- [`crypto/argon2.al:238`](/fr/api/source/crypto-argon2-al#L238) — `TaskGroup<u64>.run(workers: workers) { wid in`

---

### TaskGroup.spawn {#taskgroup-spawn}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun TaskGroup.spawn(in_flight: named(name: "u32", args: []), max_children: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/task.al:78`](/fr/api/source/concurrency-task-al#L78) · [GitHub `L78`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L78)

Accounts for spawning one child task up to `max_children`.

---

### TaskGroup.join {#taskgroup-join}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun TaskGroup.join(in_flight: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/task.al:88`](/fr/api/source/concurrency-task-al#L88) · [GitHub `L88`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al#L88)

Accounts for joining one completed child task; never underflows `0`.

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MainActor](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor)
2. [MainActor.tick](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-tick)
3. [MainActor.executor_tag](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#mainactor-executor_tag)
4. [TaskState](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskstate)
5. [Task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task)
6. [Task.start](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-start)
7. [Task.cancel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-cancel)
8. [Task.compute_and_commit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#task-compute_and_commit)
9. [TaskGroup](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup)
10. [TaskGroup.spawn](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-spawn)
11. [TaskGroup.join](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task#taskgroup-join)
