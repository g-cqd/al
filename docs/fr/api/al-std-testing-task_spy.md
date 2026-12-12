# al.std.testing.task_spy · API · al

> API documentation for al.std.testing.task_spy (11 symbols) in testing/task_spy.al.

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

1. [TaskRole](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole)
2. [TaskRole.is_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole-is_work)
3. [TaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskprovider)
4. [LiveTaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider)
5. [LiveTaskProvider.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider-tracks_handles)
6. [TaskSpy](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy)
7. [TaskSpy.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-tracks_handles)
8. [TaskSpy.record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-record_spawn)
9. [TaskSpy.pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-pending_work)
10. [TaskSpy.is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-is_work_settled)
11. [TaskSpy.active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-active_observations)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.task_spy

TESTING · safe · 11 SYMBOLS

## al.std.testing.task_spy

Source: [`testing/task_spy.al`](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al) · [View testing/task_spy.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al)

## TaskRole {#taskrole}

`enum`

```al
enum TaskRole { work, observation }
```

**Definition:** [`testing/task_spy.al:7`](/fr/api/source/testing-task_spy-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L7)

Role of a spawned task in a [`TaskProvider`](#taskprovider): - `work`: bounded application work settled transitively by `TaskSpy.wait_for_all_tasks()` - `observation`: long-lived stream / observation loop excluded from `wait_for_all_tasks()` so settling never hangs on background observers.

**Referenced by (2):**

- [`testing/task_spy.al:86`](/fr/api/source/testing-task_spy-al#L86) — `&& TaskRole.is_work(0)`
- [`testing/task_spy.al:87`](/fr/api/source/testing-task_spy-al#L87) — `&& !TaskRole.is_work(1)`

---

### TaskRole.is_work {#taskrole-is_work}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun TaskRole.is_work(role: named(name: "u8", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/task_spy.al:11`](/fr/api/source/testing-task_spy-al#L11) · [GitHub `L11`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L11)

**Referenced by (2):**

- [`testing/task_spy.al:86`](/fr/api/source/testing-task_spy-al#L86) — `&& TaskRole.is_work(0)`
- [`testing/task_spy.al:87`](/fr/api/source/testing-task_spy-al#L87) — `&& !TaskRole.is_work(1)`

---

## TaskProvider {#taskprovider}

`protocol`

```al
protocol TaskProvider
```

**Definition:** [`testing/task_spy.al:22`](/fr/api/source/testing-task_spy-al#L22) · [GitHub `L22`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L22)

Injectable task-spawning seam mirroring [`Task`](/fr/api/al-std-concurrency-task#task) so library code defaults to [`LiveTaskProvider`](#livetaskprovider) in production while tests inject [`TaskSpy`](#taskspy) to settle all spawned work deterministically.

**Referenced by (2):**

- [`testing/task_spy.al:27`](/fr/api/source/testing-task_spy-al#L27) — `pub struct LiveTaskProvider: TaskProvider {`
- [`testing/task_spy.al:35`](/fr/api/source/testing-task_spy-al#L35) — `pub linear struct TaskSpy: TaskProvider {`

---

## LiveTaskProvider {#livetaskprovider}

`struct`

```al
public struct LiveTaskProvider: named(name: "TaskProvider", args: [])
```

**Definition:** [`testing/task_spy.al:27`](/fr/api/source/testing-task_spy-al#L27) · [GitHub `L27`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L27)

Zero-overhead production [`TaskProvider`](#taskprovider) forwarding directly to [`Task`](/fr/api/al-std-concurrency-task#task).

**Referenced by (1):**

- [`testing/task_spy.al:84`](/fr/api/source/testing-task_spy-al#L84) — `!LiveTaskProvider.tracks_handles()`

---

### LiveTaskProvider.tracks_handles {#livetaskprovider-tracks_handles}

`method` · **☑ FormalSAT VERIFIED**

```al
fun LiveTaskProvider.tracks_handles() -> named(name: "bool", args: [])
```

**Definition:** [`testing/task_spy.al:23`](/fr/api/source/testing-task_spy-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L23)

**Referenced by (1):**

- [`testing/task_spy.al:84`](/fr/api/source/testing-task_spy-al#L84) — `!LiveTaskProvider.tracks_handles()`

---

## TaskSpy {#taskspy}

`linear struct`

```al
public linear struct TaskSpy: named(name: "TaskProvider", args: [])
```

**Definition:** [`testing/task_spy.al:35`](/fr/api/source/testing-task_spy-al#L35) · [GitHub `L35`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L35)

Deterministic test spy implementing [`TaskProvider`](#taskprovider).

Declared `linear` so the compiler statically enforces teardown (`cancel_all` / `finish`)
on every exit path — preventing leaked background tasks across test suites!

**Referenced by (4):**

- [`testing/task_spy.al:85`](/fr/api/source/testing-task_spy-al#L85) — `&& TaskSpy.tracks_handles()`
- [`testing/task_spy.al:91`](/fr/api/source/testing-task_spy-al#L91) — `let settled: bool = TaskSpy.is_work_settled(4, spawned_after: 4 + (extra as u64), finished: 4)`
- [`testing/task_spy.al:94`](/fr/api/source/testing-task_spy-al#L94) — `&& TaskSpy.pending_work(4 + (extra as u64), finished: 4) == (extra as u64)`
- [`testing/task_spy.al:95`](/fr/api/source/testing-task_spy-al#L95) — `&& TaskSpy.active_observations(2, finished: 1) == 1`

---

### TaskSpy.tracks_handles {#taskspy-tracks_handles}

`method` · **☑ FormalSAT VERIFIED**

```al
fun TaskSpy.tracks_handles() -> named(name: "bool", args: [])
```

**Definition:** [`testing/task_spy.al:23`](/fr/api/source/testing-task_spy-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L23)

**Referenced by (1):**

- [`testing/task_spy.al:85`](/fr/api/source/testing-task_spy-al#L85) — `&& TaskSpy.tracks_handles()`

---

### TaskSpy.record_spawn {#taskspy-record_spawn}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun TaskSpy.record_spawn(current_count: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/task_spy.al:44`](/fr/api/source/testing-task_spy-al#L44) · [GitHub `L44`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L44)

Counts a newly spawned task under its [`TaskRole`](#taskrole) (`.work` vs `.observation`).

---

### TaskSpy.pending_work {#taskspy-pending_work}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun TaskSpy.pending_work(spawned: named(name: "u64", args: []), finished: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/task_spy.al:52`](/fr/api/source/testing-task_spy-al#L52) · [GitHub `L52`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L52)

Computes remaining in-flight `.work` tasks (never underflows).

**Referenced by (1):**

- [`testing/task_spy.al:94`](/fr/api/source/testing-task_spy-al#L94) — `&& TaskSpy.pending_work(4 + (extra as u64), finished: 4) == (extra as u64)`

---

### TaskSpy.is_work_settled {#taskspy-is_work_settled}

`method` · `2 requires · 1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun TaskSpy.is_work_settled(spawned_before: named(name: "u64", args: []), spawned_after: named(name: "u64", args: []), finished: named(name: "u64", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/task_spy.al:63`](/fr/api/source/testing-task_spy-al#L63) · [GitHub `L63`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L63)

Transitive settling predicate for `wait_for_all_tasks()`: settled iff every spawned `.work` task has finished AND spawn count stabilized across checks. Long-lived `.observation` tasks are intentionally excluded!

**Referenced by (1):**

- [`testing/task_spy.al:91`](/fr/api/source/testing-task_spy-al#L91) — `let settled: bool = TaskSpy.is_work_settled(4, spawned_after: 4 + (extra as u64), finished: 4)`

---

### TaskSpy.active_observations {#taskspy-active_observations}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun TaskSpy.active_observations(spawned: named(name: "u64", args: []), finished: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`testing/task_spy.al:73`](/fr/api/source/testing-task_spy-al#L73) · [GitHub `L73`](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L73)

Computes remaining live `.observation` tasks awaiting `cancel_observations()`.

**Referenced by (1):**

- [`testing/task_spy.al:95`](/fr/api/source/testing-task_spy-al#L95) — `&& TaskSpy.active_observations(2, finished: 1) == 1`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [TaskRole](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole)
2. [TaskRole.is_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole-is_work)
3. [TaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskprovider)
4. [LiveTaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider)
5. [LiveTaskProvider.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider-tracks_handles)
6. [TaskSpy](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy)
7. [TaskSpy.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-tracks_handles)
8. [TaskSpy.record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-record_spawn)
9. [TaskSpy.pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-pending_work)
10. [TaskSpy.is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-is_work_settled)
11. [TaskSpy.active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-active_observations)
