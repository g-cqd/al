# TaskSpy · al.std.testing.task_spy · al

> Deterministic test spy implementing TaskProvider. — linear struct in al.std.testing.task_spy.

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

1. [tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#tracks-handles)
2. [record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#record-spawn)
3. [pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#pending-work)
4. [is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#is-work-settled)
5. [active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#active-observations)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.task_spy](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy) / TaskSpy

LINEAR STRUCT · al.std.testing.task_spy

## TaskSpy

[testing/task_spy.al:41](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L41) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L41)

```al
pub linear struct TaskSpy: TaskProvider
```

Deterministic test spy implementing [`TaskProvider`](/fr/api/al-std-testing-task_spy/taskprovider).

Declared `linear` so the compiler statically enforces teardown (`cancel_all` / `finish`)
on every exit path — preventing leaked background tasks across test suites!

Fields

`var work_spawned: u64`

`var work_finished: u64`

`var obs_spawned: u64`

`var obs_finished: u64`

Methods (5)

[tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#tracks-handles)

Returns `true` because `TaskSpy` tracks every spawned task handle for deterministic settling.

[record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#record-spawn)

Counts a newly spawned task under its `TaskRole` (`.work` vs `.observation`).

[pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#pending-work)

Computes remaining in-flight `.work` tasks (never underflows).

[is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#is-work-settled)

Transitive settling predicate for `wait_for_all_tasks()`: settled iff every spawned `.work` task has finished AND spawn count stabilized across checks. Long-lived `.observation` tasks are intentionally excluded!

[active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#active-observations)

Computes remaining live `.observation` tasks awaiting `cancel_observations()`.

## [tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#tracks-handles)

 FormalSAT VERIFIED

[L48](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L48) [GitHub L48](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L48)

```al
pub fun tracks_handles() -> bool
```

Returns `true` because `TaskSpy` tracks every spawned task handle for deterministic settling.

## [record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#record-spawn)

1 ensures FormalSAT PROVEN (1)

[L51](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L51) [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L51)

```al
pub fun record_spawn(_ current_count: u64) -> u64
```

Counts a newly spawned task under its [`TaskRole`](/fr/api/al-std-testing-task_spy/taskrole) (`.work` vs `.observation`).

## [pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#pending-work)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L59](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L59) [GitHub L59](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L59)

```al
pub fun pending_work(_ spawned: u64, finished: u64) -> u64
```

Computes remaining in-flight `.work` tasks (never underflows).

## [is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#is-work-settled)

2 requires · 1 ensures FormalSAT PROVEN (1)

[L70](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L70) [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L70)

```al
pub fun is_work_settled(_ spawned_before: u64, spawned_after: u64, finished: u64) -> bool
```

Transitive settling predicate for `wait_for_all_tasks()`: settled iff every spawned `.work` task has finished AND spawn count stabilized across checks. Long-lived `.observation` tasks are intentionally excluded!

## [active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#active-observations)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L80](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L80) [GitHub L80](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al#L80)

```al
pub fun active_observations(_ spawned: u64, finished: u64) -> u64
```

Computes remaining live `.observation` tasks awaiting `cancel_observations()`.

[Previous in al.std.testing.task_spy LiveTaskProvider](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/livetaskprovider)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [tracks_handles](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#tracks-handles)
2. [record_spawn](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#record-spawn)
3. [pending_work](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#pending-work)
4. [is_work_settled](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#is-work-settled)
5. [active_observations](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy/taskspy#active-observations)
