/// Injectable structured-concurrency test seam (`TaskProvider`, `LiveTaskProvider`, and linear `TaskSpy`) for deterministic task settling.
proven mod al.std.testing.task_spy

/// Role of a spawned task in a [[LiveTaskProvider]] or [[TaskSpy]]:
///   - `work`: bounded application work settled transitively by `TaskSpy.wait_for_all_tasks()`
///   - `observation`: long-lived stream / observation loop excluded from `wait_for_all_tasks()`
///     so settling never hangs on background observers.
///
/// ```al
/// TaskRole.isWork(0) && !TaskRole.isWork(1) && !LiveTaskProvider.tracksHandles() && TaskSpy.tracksHandles()
/// ```
pub enum TaskRole: u8 {
    case work = 0
    case observation = 1

    /// Returns `true` when `role` represents bounded application `.work` (`0`).
    ///
    /// @param role Encoded [[TaskRole]] discriminant (`0` or `1`).
    /// @returns `true` iff `role == 0`.
    pub static fun isWork(_ role: u8) -> bool
    spec {
        requires role <= 1
        ensures result == (role == 0)
    } {
        role == 0
    }
}

/// Zero-overhead production task seam forwarding directly to `Task`.
pub struct LiveTaskProvider: Sendable {
    /// Returns `false` because production tasks are not intercepted by a spy handle registry.
    pub static fun tracksHandles() -> bool
    spec { ensures result == false } { false }
}

/// Deterministic test spy for tracking spawned work vs observation tasks.
///
/// Declared `linear` so the compiler statically enforces teardown (`cancel_all` / `finish`)
/// on every exit path — preventing leaked background tasks across test suites!
pub linear struct TaskSpy {
    var workSpawned: u64
    var workFinished: u64
    var observedSpawned: u64
    var observedFinished: u64

    /// Returns `true` because [[TaskSpy]] tracks every spawned task handle for deterministic settling.
    pub static fun tracksHandles() -> bool
    spec { ensures result == true } { true }

    /// Counts a newly spawned task under its `TaskRole` (`.work` vs `.observation`).
    pub static fun recordSpawn(_ currentCount: u64) -> u64
    spec {
        ensures result >= currentCount
    } {
        currentCount +| 1
    }

    /// Computes remaining in-flight `.work` tasks (never underflows).
    pub static fun pendingWork(_ spawned: u64, finished: u64) -> u64
    spec {
        requires finished <= spawned
        ensures result == spawned - finished
    } {
        spawned - finished
    }

    /// Transitive settling predicate for `wait_for_all_tasks()`:
    /// settled iff every spawned `.work` task has finished AND spawn count stabilized across checks.
    /// Long-lived `.observation` tasks are intentionally excluded!
    pub static fun isWorkSettled(_ spawnedBefore: u64, spawnedAfter: u64, finished: u64) -> bool
    spec {
        requires spawnedBefore <= spawnedAfter
        requires finished <= spawnedAfter
        ensures result == (spawnedBefore == spawnedAfter && finished == spawnedAfter)
    } {
        spawnedBefore == spawnedAfter && finished == spawnedAfter
    }

    /// Computes remaining live `.observation` tasks awaiting `cancel_observations()`.
    pub static fun activeObservations(_ spawned: u64, finished: u64) -> u64
    spec {
        requires finished <= spawned
        ensures result == spawned - finished
    } {
        spawned - finished
    }
}

suite "TaskRole, TaskProvider & linear TaskSpy" {
    test "LiveTaskProvider is transparent and TaskSpy tracks work vs observation roles" {
        expect(!LiveTaskProvider.tracksHandles())
        expect(TaskSpy.tracksHandles())
        expect(TaskRole.isWork(0))
        expect(!TaskRole.isWork(1))
        expect(TaskSpy.recordSpawn(3) == 4)
    }

    test "TaskSpy transitive settling rejects unstable spawn counts" for extra in [0, 1, 3] {
        let settled: bool = TaskSpy.isWorkSettled(4, spawnedAfter: 4 + (extra as u64), finished: 4)
        let expected: bool = extra == 0
        expect(settled == expected)
        expect(TaskSpy.pendingWork(4 + (extra as u64), finished: 4) == (extra as u64))
        expect(TaskSpy.activeObservations(2, finished: 1) == 1)
    }
}
