mod al.std.testing.probe

/// Deterministic `AsyncProbe` latch state machine (0=pending, 1=signalled, 2=observed, 3=timed_out).
pub struct AsyncProbe {
    var state: u8

    /// Transitions `pending -> signalled`; terminal states never regress.
    pub fun signal(_ state: u8) -> u8
    spec {
        requires state <= 3
        ensures  result <= 3
        ensures  state == 0 ==> result == 1
        ensures  state >= 2 ==> result == state
    } {
        state == 0 ? 1 : state
    }

    /// Transitions `signalled -> observed`.
    pub fun observe(_ state: u8) -> u8
    spec {
        requires state <= 3
        ensures  result <= 3
        ensures  state == 1 ==> result == 2
        ensures  state == 0 ==> result == 0
    } {
        state == 1 ? 2 : state
    }

    /// Marks a still-pending probe as `timed_out (3)` once `now_ns >= deadline_ns`.
    pub fun check_timeout(_ state: u8, now_ns: u64, deadline_ns: u64) -> u8
    spec {
        requires state <= 3
        ensures  result <= 3
        ensures  (state == 0 && now_ns >= deadline_ns) ==> result == 3
    } {
        (state == 0 && now_ns >= deadline_ns) ? 3 : state
    }
}

/// Deterministic cooperative `TaskProvider` scheduler seam for zero-flake concurrent tests.
pub struct TaskProvider {
    var queued: u32

    /// Pops one ready task when `queued > 0`.
    pub fun pop(_ queued: u32) -> u32
    spec {
        ensures queued == 0 ==> result == 0
        ensures queued > 0 ==> result == queued - 1
    } {
        queued == 0 ? 0 : (queued - 1)
    }

    /// Bounds cooperative drain steps to `min(queued, max_steps)`.
    pub fun drain_steps(_ queued: u32, max_steps: u32) -> u32
    spec {
        ensures result <= queued
        ensures result <= max_steps
    } {
        queued < max_steps ? queued : max_steps
    }
}

suite "AsyncProbe & TaskProvider" {
    test "AsyncProbe transitions and timeout detection" {
        let s1: u8 = AsyncProbe.signal(0)
        let s2: u8 = AsyncProbe.observe(s1)
        let s_to: u8 = AsyncProbe.check_timeout(0, now_ns: 500, deadline_ns: 400)
        s1 == 1 && s2 == 2 && AsyncProbe.signal(s2) == 2 && s_to == 3
    }

    test "TaskProvider deterministic pop and drain bounds" for q in [0, 1, 3, 10] {
        TaskProvider.drain_steps(q as u32, max_steps: 4) <= 4
            && TaskProvider.pop(q as u32) <= (q as u32)
    }
}
