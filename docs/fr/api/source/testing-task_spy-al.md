# testing/task_spy.al · Source · al

> Syntax-highlighted source code for al.std.testing.task_spy (testing/task_spy.al) with line anchors and clickable API links.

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

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. testing/task_spy.al

SOURCE · al.std.testing.task_spy

## testing/task_spy.al

Injectable structured-concurrency test seam ([`TaskProvider`](/fr/api/al-std-testing-task_spy#taskprovider), [`LiveTaskProvider`](/fr/api/al-std-testing-task_spy#livetaskprovider), and linear [`TaskSpy`](/fr/api/al-std-testing-task_spy#taskspy)) for deterministic task settling.

[← Back to al.std.testing.task_spy API](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy) [View testing/task_spy.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al)

Jump to definition

[TaskRole :8](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L8) [TaskProvider :27](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L27) [LiveTaskProvider :32](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L32) [TaskSpy :41](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L41)

```al
/// Injectable structured-concurrency test seam (`TaskProvider`, `LiveTaskProvider`, and linear `TaskSpy`) for deterministic task settling.
mod al.std.testing.task_spy

/// Role of a spawned task in a [[TaskProvider]]:
///   - `work`: bounded application work settled transitively by `TaskSpy.wait_for_all_tasks()`
///   - `observation`: long-lived stream / observation loop excluded from `wait_for_all_tasks()`
///     so settling never hangs on background observers.
pub enum TaskRole: u8 {
    case work        = 0
    case observation = 1

    /// Returns `true` when `role` represents bounded application `.work` (`0`).
    ///
    /// @param role Encoded [[TaskRole]] discriminant (`0` or `1`).
    /// @returns `true` iff `role == 0`.
    pub fun is_work(_ role: u8) -> bool
    spec {
        requires role <= 1
        ensures  result == (role == 0)
    } {
        role == 0
    }
}

/// Injectable task-spawning seam mirroring `Task` so library code defaults to [[LiveTaskProvider]]
/// in production while tests inject [[TaskSpy]] to settle all spawned work deterministically.
pub protocol TaskProvider {
    fun tracks_handles() -> bool
}

/// Zero-overhead production [[TaskProvider]] forwarding directly to `Task`.
pub struct LiveTaskProvider: TaskProvider {
    /// Returns `false` because production tasks are not intercepted by a spy handle registry.
    pub fun tracks_handles() -> bool { false }
}

/// Deterministic test spy implementing [[TaskProvider]].
///
/// Declared `linear` so the compiler statically enforces teardown (`cancel_all` / `finish`)
/// on every exit path — preventing leaked background tasks across test suites!
pub linear struct TaskSpy: TaskProvider {
    var work_spawned: u64
    var work_finished: u64
    var obs_spawned: u64
    var obs_finished: u64

    /// Returns `true` because [[TaskSpy]] tracks every spawned task handle for deterministic settling.
    pub fun tracks_handles() -> bool { true }

    /// Counts a newly spawned task under its `TaskRole` (`.work` vs `.observation`).
    pub fun record_spawn(_ current_count: u64) -> u64
    spec {
        ensures result >= current_count
    } {
        current_count +| 1
    }

    /// Computes remaining in-flight `.work` tasks (never underflows).
    pub fun pending_work(_ spawned: u64, finished: u64) -> u64
    spec {
        requires finished <= spawned
        ensures  result == spawned - finished
    } {
        spawned - finished
    }

    /// Transitive settling predicate for `wait_for_all_tasks()`:
    /// settled iff every spawned `.work` task has finished AND spawn count stabilized across checks.
    /// Long-lived `.observation` tasks are intentionally excluded!
    pub fun is_work_settled(_ spawned_before: u64, spawned_after: u64, finished: u64) -> bool
    spec {
        requires spawned_before <= spawned_after
        requires finished <= spawned_after
        ensures  result == (spawned_before == spawned_after && finished == spawned_after)
    } {
        spawned_before == spawned_after && finished == spawned_after
    }

    /// Computes remaining live `.observation` tasks awaiting `cancel_observations()`.
    pub fun active_observations(_ spawned: u64, finished: u64) -> u64
    spec {
        requires finished <= spawned
        ensures  result == spawned - finished
    } {
        spawned - finished
    }
}

suite "TaskRole, TaskProvider & linear TaskSpy" {
    test "LiveTaskProvider is transparent and TaskSpy tracks work vs observation roles" {
        !LiveTaskProvider.tracks_handles()
            && TaskSpy.tracks_handles()
            && TaskRole.is_work(0)
            && !TaskRole.is_work(1)
    }

    test "TaskSpy transitive settling rejects unstable spawn counts" for extra in [0, 1, 3] {
        let settled: bool = TaskSpy.is_work_settled(4, spawned_after: 4 + (extra as u64), finished: 4)
        let expected: bool = extra == 0
        settled == expected
            && TaskSpy.pending_work(4 + (extra as u64), finished: 4) == (extra as u64)
            && TaskSpy.active_observations(2, finished: 1) == 1
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
