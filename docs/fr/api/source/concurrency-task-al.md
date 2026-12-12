# concurrency/task.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.task (concurrency/task.al) with line anchors and clickable API links.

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
3. concurrency/task.al

SOURCE · al.std.concurrency.task

## concurrency/task.al

Structured concurrency tasks ([`Task`](/fr/api/al-std-concurrency-task/task)), parallel POSIX worker pools ([`TaskGroup`](/fr/api/al-std-concurrency-task/taskgroup)), and global [`MainActor`](/fr/api/al-std-concurrency-task/mainactor).

[← Back to al.std.concurrency.task API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task) [View concurrency/task.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al)

Jump to definition

[MainActor :10](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L10) [TaskState :28](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L28) [Task :36](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L36) [TaskGroup :74](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L74)

1.

/// Structured concurrency tasks (`Task`), parallel POSIX worker pools (`TaskGroup`), and global `MainActor`.

2.

mod al.std.concurrency.task

3.
4.

use al.std.concurrency.atomic

5.

use al.std.concurrency.sync

6.
7.

/// Global actor serializing main-thread / UI state mutations (`isolated(main)`).

8.

/// Every method inside `MainActor` is isolated to `MainActor` by default;

9.

/// use `nonisolated` or `concurrent` to opt individual methods out.

10.

pub global actor MainActor {

11.

    let executor_id: u32

12.
13.

    /// Isolated to `MainActor` by default (zero boilerplate!).

14.

    pub async fun tick(_ frame: u32) -> u32

15.

    spec {

16.

        requires frame < 0xFFFFFFFF

17.

        ensures result == frame + 1

18.

    } {

19.

        frame + 1

20.

    }

21.
22.

    /// Opts a pure helper out of `MainActor` isolation via `nonisolated`.

23.

    nonisolated

24.

    pub fun executor_tag() -> u32 { 1 }

25.

}

26.
27.

/// Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).

28.

pub enum TaskState: u8 {

29.

    case pending = 0

30.

    case running = 1

31.

    case completed = 2

32.

    case cancelled = 3

33.

}

34.
35.

/// Structured asynchronous task (`Task<T>`) with FormalSAT-proven lifecycle & cancellation.

36.

pub struct Task<T> {

37.

    var state: u8

38.
39.

    /// Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.

40.

    pub fun start(_ state: u8) -> u8

41.

    spec {

42.

        requires state <= 3

43.

        ensures result <= 3

44.

        ensures state == 0 ==> result == 1

45.

        ensures state >= 2 ==> result == state

46.

    } {

47.

        state == 0 ? 1 : state

48.

    }

49.
50.

    /// Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.

51.

    pub fun cancel(_ state: u8) -> u8

52.

    spec {

53.

        requires state <= 3

54.

        ensures result <= 3

55.

        ensures state == 2 ==> result == 2

56.

        ensures (state == 0 || state == 1) ==> result == 3

57.

    } {

58.

        state == 2 ? 2 : 3

59.

    }

60.
61.

    /// Runs background work on the global cooperative pool and commits on `isolated(main)`.

62.

    concurrent

63.

    pub async fun compute_and_commit(_ frame: u32) -> u32

64.

    spec {

65.

        requires frame < 0xFFFFFFFE

66.

        ensures result == frame + 1

67.

    } {

68.

        async let next_frame: u32 = MainActor.tick(frame)

69.

        await next_frame

70.

    }

71.

}

72.
73.

/// Structured `TaskGroup<T>` bounding child task lifetimes & in-flight accounting.

74.

pub struct TaskGroup<T> {

75.

    var in_flight: u32

76.

    let max_children: u32

77.
78.

    /// Accounts for spawning one child task up to `max_children`.

79.

    pub fun spawn(_ in_flight: u32, max_children: u32) -> u32

80.

    spec {

81.

        requires in_flight < max_children

82.

        ensures result == in_flight + 1

83.

        ensures result <= max_children

84.

    } {

85.

        in_flight + 1

86.

    }

87.
88.

    /// Accounts for joining one completed child task; never underflows `0`.

89.

    pub fun join(_ in_flight: u32) -> u32

90.

    spec {

91.

        ensures in_flight == 0 ==> result == 0

92.

        ensures in_flight > 0 ==> result == in_flight - 1

93.

    } {

94.

        in_flight == 0 ? 0 : (in_flight - 1)

95.

    }

96.

}

97.
98.

suite "Task<T> & TaskGroup<T>" {

99.

    test "Task lifecycle and cooperative cancellation preserve terminal states" {

100.

        let s1: u8 = Task<u32>.start(0)

101.

        s1 == 1 && Task<u32>.cancel(s1) == 3 && Task<u32>.cancel(2) == 2

102.

    }

103.
104.

    test "TaskGroup spawn and join accounting" for count in [0, 1, 4, 7] {

105.

        TaskGroup<u32>.spawn(count as u32, max_children: 8) == (count as u32) + 1

106.

            && TaskGroup<u32>.join((count as u32) + 1) == (count as u32)

107.

    }

108.
109.

    test "Pure-al TaskGroup.run spawns 8 real POSIX threads updating Atomic<u64> and Mutex<u64> with zero C harness" {

110.

        var hits: Atomic<u64> = Atomic<u64>.create(0)

111.

        var wid_sum: Mutex<u64> = Mutex<u64>.create(0)

112.

        TaskGroup<u64>.run(workers: 8) { wid in

113.

            for _ in 0..5000 {

114.

                let _ = hits.fetch_add(1)

115.

            }

116.

            let _ = wid_sum.with_lock { acc in

117.

                acc += (wid as u64) + 1

118.

                acc

119.

            }

120.

        }

121.

        let final_hits: u64 = hits.load()

122.

        let final_sum: u64 = wid_sum.with_lock { acc in acc }

123.

        final_hits == 40000 && final_sum == 36

124.

    }

125.

}

126.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
