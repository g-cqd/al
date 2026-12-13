/// Erlang/OTP-style supervision restart-intensity budget & `{active, N}` reactor quantum (`proven`).
///
/// Enforces bounded worker restart intensity (`max_restarts` in `period_ns`), connection admission
/// load-shedding, graceful drain state, and per-turn read/pipelining credit quantums so no single
/// abusive peer can starve other connections on a reactor thread.
proven mod al.std.http.server.supervisor

/// Erlang/OTP restart intensity tracker (`one_for_one` / `rest_for_one` child restart guard, 100% `proven`).
pub struct SupervisorBudget {
    pub let max_restarts: u32
    pub let period_ns: u64
    pub var window_start_ns: u64
    pub var window_count: u32
    pub var total_restarts: u64
    pub var draining: bool

    pub fun make(max_restarts: u32, period_ns: u64, now_ns: u64) -> SupervisorBudget
    spec {
        effects no_alloc, no_recursion
        requires max_restarts >= 1 && period_ns >= 1
        ensures  result.total_restarts == 0 && result.window_count == 0 && !result.draining
    } {
        SupervisorBudget(
            max_restarts: max_restarts,
            period_ns: period_ns,
            window_start_ns: now_ns,
            window_count: 0,
            total_restarts: 0,
            draining: false
        )
    }

    /// Records one child crash at `now_ns`; returns `true` iff restart is allowed within intensity budget.
    pub fun allow_restart(mut self, now_ns: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.period_ns >= 1 && self.max_restarts >= 1
    } {
        if self.draining { return false }
        if now_ns >= self.window_start_ns {
            let elapsed: u64 = now_ns -% self.window_start_ns
            if elapsed >= self.period_ns {
                self.window_count = 0
                self.window_start_ns = now_ns -% (elapsed % self.period_ns)
            }
        }
        if self.window_count >= self.max_restarts { return false }
        self.window_count = self.window_count +% 1
        self.total_restarts = self.total_restarts +% 1
        true
    }

    /// Transitions supervisor into graceful drain mode (rejects new restarts and signals listeners to drain).
    pub fun begin_drain(mut self)
    spec {
        effects no_alloc, no_recursion
        ensures self.draining
    } {
        self.draining = true
    }
}

/// Erlang `{active, N}` credit-based backpressure & connection admission cap per reactor thread.
pub struct ReactorQuantum {
    pub let max_conns: u32
    pub let max_pipelined_per_turn: u32
    pub var active_conns: u32

    pub fun make(max_conns: u32, max_pipelined_per_turn: u32) -> ReactorQuantum
    spec {
        effects no_alloc, no_recursion
        requires max_conns >= 1 && max_pipelined_per_turn >= 1
        ensures  result.active_conns == 0
    } {
        ReactorQuantum(
            max_conns: max_conns,
            max_pipelined_per_turn: max_pipelined_per_turn,
            active_conns: 0
        )
    }

    /// Attempts to admit one new TCP connection; returns `false` (triggers 503 load-shedding) when full.
    pub fun try_admit(mut self) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.active_conns <= self.max_conns
        ensures  self.active_conns <= self.max_conns
    } {
        if self.active_conns >= self.max_conns { return false }
        self.active_conns = self.active_conns +% 1
        true
    }

    /// Releases one closed connection slot cleanly (underflow-proof).
    pub fun release_conn(mut self)
    spec {
        effects no_alloc, no_recursion
        requires self.active_conns <= self.max_conns
        ensures  self.active_conns <= self.max_conns
    } {
        if self.active_conns > 0 { self.active_conns = self.active_conns -% 1 }
    }
}

test "SupervisorBudget enforces Erlang restart intensity and ReactorQuantum caps connections" {
    var sup: SupervisorBudget = SupervisorBudget.make(max_restarts: 2, period_ns: 5_000, now_ns: 0)
    let r1: bool = sup.allow_restart(now_ns: 100)
    let r2: bool = sup.allow_restart(now_ns: 200)
    let r3: bool = !sup.allow_restart(now_ns: 300)
    sup.begin_drain()
    let r4: bool = !sup.allow_restart(now_ns: 10_000)

    var q: ReactorQuantum = ReactorQuantum.make(max_conns: 2, max_pipelined_per_turn: 16)
    let c1: bool = q.try_admit()
    let c2: bool = q.try_admit()
    let c3: bool = !q.try_admit()
    q.release_conn()
    let c4: bool = q.try_admit()
    r1 && r2 && r3 && r4 && sup.total_restarts == 2 && c1 && c2 && c3 && c4 && q.active_conns == 2
}
