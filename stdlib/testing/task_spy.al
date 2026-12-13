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
    pub fun tracks_handles() -> bool
    spec { ensures result == false } { false }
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
    pub fun tracks_handles() -> bool
    spec { ensures result == true } { true }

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
            && TaskSpy.record_spawn(3) == 4
    }

    test "TaskSpy transitive settling rejects unstable spawn counts" for extra in [0, 1, 3] {
        let settled: bool = TaskSpy.is_work_settled(4, spawned_after: 4 + (extra as u64), finished: 4)
        let expected: bool = extra == 0
        settled == expected
            && TaskSpy.pending_work(4 + (extra as u64), finished: 4) == (extra as u64)
            && TaskSpy.active_observations(2, finished: 1) == 1
    }
}
