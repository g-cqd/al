/// Structured concurrency tasks (`Task`), parallel POSIX worker pools (`TaskGroup`), and global `MainActor`.
///
/// ```al
/// expect(MainActor.executorTag() == 1)
/// expect(Task<u64>.start(0) == 1 && Task<u64>.cancel(1) == 3)
/// ```
proven mod al.std.concurrency.task

use al.std.concurrency.atomic
use al.std.concurrency.sync
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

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

    /// Returns the canonical lowercase lifecycle state name (`"pending"`, `"running"`, `"completed"`, `"cancelled"`).
    pub fun name() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .pending { b"pending" }
            case .running { b"running" }
            case .completed { b"completed" }
            case .cancelled { b"cancelled" }
        }
    }

    /// Streams the lifecycle state name directly into any `inout some TextOutputStream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, self.name())
    }

    /// Formats the lifecycle state name into a 100% inline SSO `String` (`<= 9 B`, `0` heap allocs!).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Immutable diagnostic summary for a structured task or task group (`Equatable`, `TextOutputStreamable`, zero heap).
pub struct TaskSummary: Equatable, TextOutputStreamable, Sendable {
    /// Lifecycle state code (`0=pending`, `1=running`, `2=completed`, `3=cancelled`).
    pub let stateCode: u8
    /// Number of currently in-flight child tasks.
    pub let inFlight: u32
    /// Configured maximum concurrent children.
    pub let maximumChildren: u32

    private static fun stateName(_ code: u8) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch code {
            case 0 { b"pending" } case 1 { b"running" } case 2 { b"completed" } case 3 { b"cancelled" }
            default { b"unknown" }
        }
    }

    /// `TextOutputStreamable`: writes `"Task(state=<name>, inFlight=<n>/<max>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"Task(state=")
            && TextStreamFmt.writeText(to: &stream, TaskSummary.stateName(self.stateCode))
            && TextStreamFmt.writeText(to: &stream, b", inFlight=")
        okHead
            && TextStreamFmt.writeU64(to: &stream, self.inFlight as u64)
            && TextStreamFmt.writeByte(to: &stream, '/')
            && TextStreamFmt.writeU64(to: &stream, self.maximumChildren as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"Task(state=<name>, inFlight=<n>/<max>)"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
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

    /// Streams `"TaskGroup(inFlight=<n>, max=<m>)"` directly into `stream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"TaskGroup(inFlight=")
            && TextStreamFmt.writeU64(to: &stream, self.inFlight as u64)
            && TextStreamFmt.writeText(to: &stream, b", max=")
            && TextStreamFmt.writeU64(to: &stream, self.maximumChildren as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"TaskGroup(inFlight=<n>, max=<m>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 40)
        _ = self.writeSummary(to: &s)
        s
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

    test "al TaskGroup.run spawns 8 real POSIX threads updating Atomic<u64> and Mutex<u64> with zero C harness" {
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
