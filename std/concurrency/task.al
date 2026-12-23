/// Structured concurrency tasks (`Task`), parallel POSIX worker pools (`TaskGroup`), and global `MainActor`.
///
/// ```al
/// expect(MainActor.executorTag() == 1)
/// expect(Task<u64>.start(0) == 1 && Task<u64>.cancel(1) == 3)
/// ```
proven mod al.std.concurrency.task

use al.std.concurrency.atomic
use al.std.concurrency.sync

/// Global actor serializing main-thread / UI state mutations (`isolated(main)`).
/// Every method inside `MainActor` is isolated to `MainActor` by default;
/// use `nonisolated` or `concurrent` to opt individual methods out.
pub global actor MainActor {
    let executorIdentifier: u32

    /// Isolated to `MainActor` by default (zero boilerplate).
    pub async static isolated(MainActor) fun tick(_ frame: u32) -> u32
    spec {
        requires frame < 0xFFFFFFFF
        ensures result == frame + 1
    } {
        frame + 1
    }

    /// Opts a pure helper out of `MainActor` isolation via `nonisolated`.
    nonisolated
    pub static fun executorTag() -> u32
    spec { ensures result == 1 } { 1 }
}

/// Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).
pub enum TaskState: u8 {
    case pending = 0
    case running = 1
    case completed = 2
    case cancelled = 3
}

/// Structured asynchronous task (`Task<T>`) with FormalSAT-proven lifecycle & cancellation.
pub struct Task<T> {
    var state: u8

    /// Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.
    ///
    /// ```al
    /// let running: u8 = Task<u64>.start(0)
    /// let cancelled: u8 = Task<u64>.cancel(running)
    /// let stayedCompleted: u8 = Task<u64>.cancel(2)
    /// running == 1 && cancelled == 3 && stayedCompleted == 2
    /// ```
    pub static fun start(_ state: u8) -> u8
    spec {
        requires state <= 3
        ensures result <= 3
        ensures state == 0 ==> result == 1
        ensures state >= 2 ==> result == state
    } {
        state == 0 ? 1 : state
    }

    /// Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.
    pub static fun cancel(_ state: u8) -> u8
    spec {
        requires state <= 3
        ensures result <= 3
        ensures state == 2 ==> result == 2
        ensures (state == 0 || state == 1) ==> result == 3
    } {
        state == 2 ? 2 : 3
    }

    /// Runs background work on the global cooperative pool and commits on `isolated(main)`.
    concurrent
    pub async static fun computeAndCommit(_ frame: u32) -> u32
    spec {
        requires frame < 0xFFFFFFFE
        ensures result == frame + 1
    } {
        async let nextFrame: u32 = MainActor.tick(frame)
        await nextFrame
    }
}

/// Structured `TaskGroup<T>` bounding child task lifetimes & in-flight accounting.
pub struct TaskGroup<T> {
    var inFlight: u32
    let maximumChildren: u32

    invariant {
        self.inFlight <= self.maximumChildren
    }

    /// Accounts for spawning one child task up to `max_children`.
    pub static fun spawn(_ inFlight: u32, maximumChildren: u32) -> u32
    spec {
        requires inFlight < maximumChildren
        ensures result == inFlight + 1
        ensures result <= maximumChildren
    } {
        inFlight + 1
    }

    /// Accounts for joining one completed child task; never underflows `0`.
    pub static fun join(_ inFlight: u32) -> u32
    spec {
        ensures inFlight == 0 ==> result == 0
        ensures inFlight > 0 ==> result == inFlight - 1
    } {
        inFlight == 0 ? 0 : (inFlight - 1)
    }
}

suite "Task<T> & TaskGroup<T>" {
    test "Task lifecycle, MainActor tag, async compute_and_commit & cooperative cancellation" {
        let s1: u8 = Task<u32>.start(0)
        let committed: u32 = await Task<u32>.computeAndCommit(41)
        expect(s1 == 1)
        expect(Task<u32>.cancel(s1) == 3)
        expect(Task<u32>.cancel(2) == 2)
        expect(MainActor.executorTag() == 1)
        expect(committed == 42)
    }

    test "TaskGroup spawn and join accounting" for count in [0, 1, 4, 7] {
        expect(TaskGroup<u32>.spawn(count as u32, maximumChildren: 8) == (count as u32) + 1)
        expect(TaskGroup<u32>.join((count as u32) + 1) == (count as u32))
    }

    test "Pure-al TaskGroup.run spawns 8 real POSIX threads updating Atomic<u64> and Mutex<u64> with zero C harness" {
        var hits = Atomic<u64>(0)
        var widSum = Mutex<u64>(0)
        TaskGroup<u64>.run(workers: 8) { wid in
            for _ in 0..5000 {
                let _ = hits.fetchAdd(1)
            }
            let _ = widSum.withLock { acc in
                acc += (wid as u64) + 1
                acc
            }
        }
        let finalHits: u64 = hits.load()
        let finalSum: u64 = widSum.withLock { acc in acc }
        expect(finalHits == 40000)
        expect(finalSum == 36)
    }
}
