# al.std.testing.task_spy · API · al

> Injectable structured-concurrency test seam (`TaskProvider`, `LiveTaskProvider`, and linear `TaskSpy`) for deterministic task settling. (11 symbols in testing/task_spy.al).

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
2. [TaskRole.is_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole-is-work)
3. [TaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskprovider)
4. [LiveTaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider)
5. [LiveTaskProvider.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider-tracks-handles)
6. [TaskSpy](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy)
7. [TaskSpy.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-tracks-handles)
8. [TaskSpy.record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-record-spawn)
9. [TaskSpy.pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-pending-work)
10. [TaskSpy.is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-is-work-settled)
11. [TaskSpy.active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-active-observations)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.task_spy

TESTING · safe · 11 SYMBOLS · ☑ 7 VERIFIED

## al.std.testing.task_spy

Injectable structured-concurrency test seam (\`TaskProvider\`, \`LiveTaskProvider\`, and linear \`TaskSpy\`) for deterministic task settling.

Source: [`testing/task_spy.al`](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al)· [View testing/task_spy.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al)

Symbols in al.std.testing.task_spy

[TaskRole (enum)](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole) [TaskProvider (protocol)](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskprovider) [LiveTaskProvider (struct)](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider) [TaskSpy (linear struct)](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy)

## [TaskRole](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole)

enum

```al
pub enum TaskRole: u8
```

Definition: [testing/task_spy.al:8](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L8)· [GitHub L8](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L8)

Role of a spawned task in a [`TaskProvider`](#taskprovider): - `work`: bounded application work settled transitively by `TaskSpy.wait_for_all_tasks()` - `observation`: long-lived stream / observation loop excluded from `wait_for_all_tasks()` so settling never hangs on background observers.

Cases

`case work`

`case observation`

Referenced by (2)

- [testing/task_spy.al:93](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L93) — `&& TaskRole.is_work(0)`
- [testing/task_spy.al:94](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L94) — `&& !TaskRole.is_work(1)`

### [TaskRole.is_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole-is-work)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun is_work(_ role: u8) -> bool
```

Definition: [testing/task_spy.al:16](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L16)· [GitHub L16](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L16)

Returns `true` when `role` represents bounded application `.work` (`0`).

**Returns:** `true` iff `role == 0`.

| Parameter | Description |
| --- | --- |
| `role` |

Encoded [`TaskRole`](#taskrole) discriminant (`0` or `1`).

 |

Referenced by (2)

- [testing/task_spy.al:93](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L93) — `&& TaskRole.is_work(0)`
- [testing/task_spy.al:94](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L94) — `&& !TaskRole.is_work(1)`

## [TaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskprovider)

protocol

```al
pub protocol TaskProvider
```

Definition: [testing/task_spy.al:27](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L27)· [GitHub L27](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L27)

Injectable task-spawning seam mirroring [`Task`](/fr/api/al-std-concurrency-task#task) so library code defaults to [`LiveTaskProvider`](#livetaskprovider) in production while tests inject [`TaskSpy`](#taskspy) to settle all spawned work deterministically.

Protocol Requirements

`pub fun tracks_handles() -> bool`

Referenced by (2)

- [testing/task_spy.al:32](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L32) — `pub struct LiveTaskProvider: TaskProvider {`
- [testing/task_spy.al:41](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L41) — `pub linear struct TaskSpy: TaskProvider {`

## [LiveTaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider)

struct

```al
pub struct LiveTaskProvider: TaskProvider
```

Definition: [testing/task_spy.al:32](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L32)· [GitHub L32](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L32)

Zero-overhead production [`TaskProvider`](#taskprovider) forwarding directly to [`Task`](/fr/api/al-std-concurrency-task#task).

Referenced by (1)

- [testing/task_spy.al:91](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L91) — `!LiveTaskProvider.tracks_handles()`

### [LiveTaskProvider.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider-tracks-handles)

method ☑ FormalSAT VERIFIED

```al
pub fun tracks_handles() -> bool
```

Definition: [testing/task_spy.al:34](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L34)· [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L34)

Returns `false` because production tasks are not intercepted by a spy handle registry.

Referenced by (1)

- [testing/task_spy.al:91](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L91) — `!LiveTaskProvider.tracks_handles()`

## [TaskSpy](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy)

linear struct

```al
pub linear struct TaskSpy: TaskProvider
```

Definition: [testing/task_spy.al:41](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L41)· [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L41)

Deterministic test spy implementing [`TaskProvider`](#taskprovider).

Declared `linear` so the compiler statically enforces teardown (`cancel_all` / `finish`)
on every exit path — preventing leaked background tasks across test suites!

Fields

`var work_spawned: u64`

`var work_finished: u64`

`var obs_spawned: u64`

`var obs_finished: u64`

Referenced by (4)

- [testing/task_spy.al:92](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L92) — `&& TaskSpy.tracks_handles()`
- [testing/task_spy.al:98](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L98) — `let settled: bool = TaskSpy.is_work_settled(4, spawned_after: 4 + (extra as u64), finished: 4)`
- [testing/task_spy.al:101](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L101) — `&& TaskSpy.pending_work(4 + (extra as u64), finished: 4) == (extra as u64)`
- [testing/task_spy.al:102](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L102) — `&& TaskSpy.active_observations(2, finished: 1) == 1`

### [TaskSpy.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-tracks-handles)

method ☑ FormalSAT VERIFIED

```al
pub fun tracks_handles() -> bool
```

Definition: [testing/task_spy.al:48](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L48)· [GitHub L48](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L48)

Returns `true` because [`TaskSpy`](#taskspy) tracks every spawned task handle for deterministic settling.

Referenced by (1)

- [testing/task_spy.al:92](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L92) — `&& TaskSpy.tracks_handles()`

### [TaskSpy.record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-record-spawn)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun record_spawn(_ current_count: u64) -> u64
```

Definition: [testing/task_spy.al:51](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L51)· [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L51)

Counts a newly spawned task under its [`TaskRole`](#taskrole) (`.work` vs `.observation`).

### [TaskSpy.pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-pending-work)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun pending_work(_ spawned: u64, finished: u64) -> u64
```

Definition: [testing/task_spy.al:59](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L59)· [GitHub L59](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L59)

Computes remaining in-flight `.work` tasks (never underflows).

Referenced by (1)

- [testing/task_spy.al:101](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L101) — `&& TaskSpy.pending_work(4 + (extra as u64), finished: 4) == (extra as u64)`

### [TaskSpy.is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-is-work-settled)

method 2 requires · 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun is_work_settled(_ spawned_before: u64, spawned_after: u64, finished: u64) -> bool
```

Definition: [testing/task_spy.al:70](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L70)· [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L70)

Transitive settling predicate for `wait_for_all_tasks()`: settled iff every spawned `.work` task has finished AND spawn count stabilized across checks. Long-lived `.observation` tasks are intentionally excluded!

Referenced by (1)

- [testing/task_spy.al:98](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L98) — `let settled: bool = TaskSpy.is_work_settled(4, spawned_after: 4 + (extra as u64), finished: 4)`

### [TaskSpy.active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-active-observations)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun active_observations(_ spawned: u64, finished: u64) -> u64
```

Definition: [testing/task_spy.al:80](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L80)· [GitHub L80](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L80)

Computes remaining live `.observation` tasks awaiting `cancel_observations()`.

Referenced by (1)

- [testing/task_spy.al:102](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L102) — `&& TaskSpy.active_observations(2, finished: 1) == 1`

[Previous Module al.std.testing.registry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [TaskRole](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole)
2. [TaskRole.is_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskrole-is-work)
3. [TaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskprovider)
4. [LiveTaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider)
5. [LiveTaskProvider.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#livetaskprovider-tracks-handles)
6. [TaskSpy](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy)
7. [TaskSpy.tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-tracks-handles)
8. [TaskSpy.record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-record-spawn)
9. [TaskSpy.pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-pending-work)
10. [TaskSpy.is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-is-work-settled)
11. [TaskSpy.active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy#taskspy-active-observations)
