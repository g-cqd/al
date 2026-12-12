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

```al
/// Structured concurrency tasks (`Task`), parallel POSIX worker pools (`TaskGroup`), and global `MainActor`.
mod al.std.concurrency.task

use al.std.concurrency.atomic
use al.std.concurrency.sync

/// Global actor serializing main-thread / UI state mutations (`isolated(main)`).
/// Every method inside `MainActor` is isolated to `MainActor` by default;
/// use `nonisolated` or `concurrent` to opt individual methods out.
pub global actor MainActor {
    let executor_id: u32

    /// Isolated to `MainActor` by default (zero boilerplate!).
    pub async fun tick(_ frame: u32) -> u32
    spec {
        requires frame < 0xFFFFFFFF
        ensures  result == frame + 1
    } {
        frame + 1
    }

    /// Opts a pure helper out of `MainActor` isolation via `nonisolated`.
    nonisolated
    pub fun executor_tag() -> u32 { 1 }
}

/// Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).
pub enum TaskState: u8 {
    case pending   = 0
    case running   = 1
    case completed = 2
    case cancelled = 3
}

/// Structured asynchronous task (`Task<T>`) with FormalSAT-proven lifecycle & cancellation.
pub struct Task<T> {
    var state: u8

    /// Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.
    pub fun start(_ state: u8) -> u8
    spec {
        requires state <= 3
        ensures  result <= 3
        ensures  state == 0 ==> result == 1
        ensures  state >= 2 ==> result == state
    } {
        state == 0 ? 1 : state
    }

    /// Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.
    pub fun cancel(_ state: u8) -> u8
    spec {
        requires state <= 3
        ensures  result <= 3
        ensures  state == 2 ==> result == 2
        ensures  (state == 0 || state == 1) ==> result == 3
    } {
        state == 2 ? 2 : 3
    }

    /// Runs background work on the global cooperative pool and commits on `isolated(main)`.
    concurrent
    pub async fun compute_and_commit(_ frame: u32) -> u32
    spec {
        requires frame < 0xFFFFFFFE
        ensures  result == frame + 1
    } {
        async let next_frame: u32 = MainActor.tick(frame)
        await next_frame
    }
}

/// Structured `TaskGroup<T>` bounding child task lifetimes & in-flight accounting.
pub struct TaskGroup<T> {
    var in_flight: u32
    let max_children: u32

    /// Accounts for spawning one child task up to `max_children`.
    pub fun spawn(_ in_flight: u32, max_children: u32) -> u32
    spec {
        requires in_flight < max_children
        ensures  result == in_flight + 1
        ensures  result <= max_children
    } {
        in_flight + 1
    }

    /// Accounts for joining one completed child task; never underflows `0`.
    pub fun join(_ in_flight: u32) -> u32
    spec {
        ensures in_flight == 0 ==> result == 0
        ensures in_flight > 0 ==> result == in_flight - 1
    } {
        in_flight == 0 ? 0 : (in_flight - 1)
    }
}

suite "Task<T> & TaskGroup<T>" {
    test "Task lifecycle and cooperative cancellation preserve terminal states" {
        let s1: u8 = Task<u32>.start(0)
        s1 == 1 && Task<u32>.cancel(s1) == 3 && Task<u32>.cancel(2) == 2
    }

    test "TaskGroup spawn and join accounting" for count in [0, 1, 4, 7] {
        TaskGroup<u32>.spawn(count as u32, max_children: 8) == (count as u32) + 1
            && TaskGroup<u32>.join((count as u32) + 1) == (count as u32)
    }

    test "Pure-al TaskGroup.run spawns 8 real POSIX threads updating Atomic<u64> and Mutex<u64> with zero C harness" {
        var hits: Atomic<u64> = Atomic<u64>.create(0)
        var wid_sum: Mutex<u64> = Mutex<u64>.create(0)
        TaskGroup<u64>.run(workers: 8) { wid in
            for _ in 0..5000 {
                let _ = hits.fetch_add(1)
            }
            let _ = wid_sum.with_lock { acc in
                acc += (wid as u64) + 1
                acc
            }
        }
        let final_hits: u64 = hits.load()
        let final_sum: u64 = wid_sum.with_lock { acc in acc }
        final_hits == 40000 && final_sum == 36
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
