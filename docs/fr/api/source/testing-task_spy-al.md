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

Injectable structured-concurrency test seam ([`TaskProvider`](/fr/api/al-std-testing-task_spy/taskprovider), [`LiveTaskProvider`](/fr/api/al-std-testing-task_spy/livetaskprovider), and linear [`TaskSpy`](/fr/api/al-std-testing-task_spy/taskspy)) for deterministic task settling.

[← Back to al.std.testing.task_spy API](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy) [View testing/task_spy.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al)

Jump to definition

[TaskRole :8](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L8) [TaskProvider :27](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L27) [LiveTaskProvider :32](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L32) [TaskSpy :41](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L41)

1.

/// Injectable structured-concurrency test seam (`TaskProvider`, `LiveTaskProvider`, and linear `TaskSpy`) for deterministic task settling.

2.

mod al.std.testing.task_spy

3.
4.

/// Role of a spawned task in a [[TaskProvider]]:

5.

/// - `work`: bounded application work settled transitively by `TaskSpy.wait_for_all_tasks()`

6.

/// - `observation`: long-lived stream / observation loop excluded from `wait_for_all_tasks()`

7.

/// so settling never hangs on background observers.

8.

pub enum TaskRole: u8 {

9.

    case work = 0

10.

    case observation = 1

11.
12.

    /// Returns `true` when `role` represents bounded application `.work` (`0`).

13.

    ///

14.

    /// @param role Encoded [[TaskRole]] discriminant (`0` or `1`).

15.

    /// @returns `true` iff `role == 0`.

16.

    pub fun is_work(_ role: u8) -> bool

17.

    spec {

18.

        requires role <= 1

19.

        ensures result == (role == 0)

20.

    } {

21.

        role == 0

22.

    }

23.

}

24.
25.

/// Injectable task-spawning seam mirroring `Task` so library code defaults to [[LiveTaskProvider]]

26.

/// in production while tests inject [[TaskSpy]] to settle all spawned work deterministically.

27.

pub protocol TaskProvider {

28.

    fun tracks_handles() -> bool

29.

}

30.
31.

/// Zero-overhead production [[TaskProvider]] forwarding directly to `Task`.

32.

pub struct LiveTaskProvider: TaskProvider {

33.

    /// Returns `false` because production tasks are not intercepted by a spy handle registry.

34.

    pub fun tracks_handles() -> bool { false }

35.

}

36.
37.

/// Deterministic test spy implementing [[TaskProvider]].

38.

///

39.

/// Declared `linear` so the compiler statically enforces teardown (`cancel_all` / `finish`)

40.

/// on every exit path — preventing leaked background tasks across test suites!

41.

pub linear struct TaskSpy: TaskProvider {

42.

    var work_spawned: u64

43.

    var work_finished: u64

44.

    var obs_spawned: u64

45.

    var obs_finished: u64

46.
47.

    /// Returns `true` because [[TaskSpy]] tracks every spawned task handle for deterministic settling.

48.

    pub fun tracks_handles() -> bool { true }

49.
50.

    /// Counts a newly spawned task under its `TaskRole` (`.work` vs `.observation`).

51.

    pub fun record_spawn(_ current_count: u64) -> u64

52.

    spec {

53.

        ensures result >= current_count

54.

    } {

55.

        current_count +| 1

56.

    }

57.
58.

    /// Computes remaining in-flight `.work` tasks (never underflows).

59.

    pub fun pending_work(_ spawned: u64, finished: u64) -> u64

60.

    spec {

61.

        requires finished <= spawned

62.

        ensures result == spawned - finished

63.

    } {

64.

        spawned - finished

65.

    }

66.
67.

    /// Transitive settling predicate for `wait_for_all_tasks()`:

68.

    /// settled iff every spawned `.work` task has finished AND spawn count stabilized across checks.

69.

    /// Long-lived `.observation` tasks are intentionally excluded!

70.

    pub fun is_work_settled(_ spawned_before: u64, spawned_after: u64, finished: u64) -> bool

71.

    spec {

72.

        requires spawned_before <= spawned_after

73.

        requires finished <= spawned_after

74.

        ensures result == (spawned_before == spawned_after && finished == spawned_after)

75.

    } {

76.

        spawned_before == spawned_after && finished == spawned_after

77.

    }

78.
79.

    /// Computes remaining live `.observation` tasks awaiting `cancel_observations()`.

80.

    pub fun active_observations(_ spawned: u64, finished: u64) -> u64

81.

    spec {

82.

        requires finished <= spawned

83.

        ensures result == spawned - finished

84.

    } {

85.

        spawned - finished

86.

    }

87.

}

88.
89.

suite "TaskRole, TaskProvider & linear TaskSpy" {

90.

    test "LiveTaskProvider is transparent and TaskSpy tracks work vs observation roles" {

91.

        !LiveTaskProvider.tracks_handles()

92.

            && TaskSpy.tracks_handles()

93.

            && TaskRole.is_work(0)

94.

            && !TaskRole.is_work(1)

95.

    }

96.
97.

    test "TaskSpy transitive settling rejects unstable spawn counts" for extra in [0, 1, 3] {

98.

        let settled: bool = TaskSpy.is_work_settled(4, spawned_after: 4 + (extra as u64), finished: 4)

99.

        let expected: bool = extra == 0

100.

        settled == expected

101.

            && TaskSpy.pending_work(4 + (extra as u64), finished: 4) == (extra as u64)

102.

            && TaskSpy.active_observations(2, finished: 1) == 1

103.

    }

104.

}

105.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
