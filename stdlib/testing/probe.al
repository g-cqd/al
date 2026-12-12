mod al.std.testing.probe

/// Deterministic `AsyncProbe` & `TaskProvider` primitives (inspired by `AemiTestKit`,
/// Swift Testing `confirmation`, and Kotlin `Turbine` / `TestDispatcher`).
///
/// Probe lifecycle states:
///   0 = pending   (awaiting event)
///   1 = signalled (producer fired event)
///   2 = observed  (consumer verified event)
///   3 = timed_out (virtual deadline exceeded)

/// Transitions an `AsyncProbe` when the producer fires (`pending -> signalled`).
///
/// Verified by FormalSAT: once `observed` or `timed_out`, state never regresses.
pub fun probe_signal(_ state: u8) -> u8
spec {
    requires state <= 3
    ensures  result <= 3
    ensures  state == 0 ==> result == 1
    ensures  state >= 2 ==> result == state
} {
    state == 0 ? 1 : state
}

/// Transitions an `AsyncProbe` when the test consumer awaits observation (`signalled -> observed`).
///
/// Verified by FormalSAT: only a signalled probe transitions to `observed` (`2`).
pub fun probe_observe(_ state: u8) -> u8
spec {
    requires state <= 3
    ensures  result <= 3
    ensures  state == 1 ==> result == 2
    ensures  state == 0 ==> result == 0
} {
    state == 1 ? 2 : state
}

/// Marks a still-pending probe as `timed_out` (`3`) when `now_ns >= deadline_ns`.
pub fun probe_check_timeout(_ state: u8, now_ns: u64, deadline_ns: u64) -> u8
spec {
    requires state <= 3
    ensures  result <= 3
    ensures  (state == 0 && now_ns >= deadline_ns) ==> result == 3
} {
    (state == 0 && now_ns >= deadline_ns) ? 3 : state
}

/// Deterministic `TaskProvider` queue step: pops one ready task when `queued > 0`.
///
/// Verified by FormalSAT: never underflows `queued` and strictly decrements when non-empty.
pub fun task_queue_pop(_ queued: u32) -> u32
spec {
    ensures queued == 0 ==> result == 0
    ensures queued > 0 ==> result == queued - 1
} {
    queued == 0 ? 0 : (queued - 1)
}

/// Bounded cooperative drain step for `TaskProvider.run_until_idle(max_steps:)`.
///
/// Verified by FormalSAT: executed steps never exceed `queued` or `max_steps`.
pub fun task_drain_steps(_ queued: u32, max_steps: u32) -> u32
spec {
    ensures result <= queued
    ensures result <= max_steps
} {
    queued < max_steps ? queued : max_steps
}

test "AsyncProbe transitions and TaskProvider deterministic drain" {
    let s0: u8 = 0
    let s1: u8 = probe_signal(s0)
    let s2: u8 = probe_observe(s1)
    let s_to: u8 = probe_check_timeout(0, now_ns: 500, deadline_ns: 400)
    s1 == 1
        && s2 == 2
        && probe_signal(s2) == 2
        && s_to == 3
        && task_queue_pop(0) == 0
        && task_queue_pop(3) == 2
        && task_drain_steps(10, max_steps: 4) == 4
}
