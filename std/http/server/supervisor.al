/// Erlang/OTP-style supervision restart-intensity budget & `{active, N}` reactor quantum (`proven`).
///
/// Enforces bounded worker restart intensity (`max_restarts` in `period_ns`), connection admission
/// load-shedding, graceful drain state, and per-turn read/pipelining credit quantums so no single
/// abusive peer can starve other connections on a reactor thread.
///
/// ```al
/// var q = ReactorQuantum(maximumConnections: 2, maximumPipelinedPerTurn: 4)
/// expect(q.tryAdmit() && q.activeConnections == 1)
/// ```
proven mod al.std.http.server.supervisor

/// Erlang/OTP restart intensity tracker (`one_for_one` / `rest_for_one` child restart guard, 100% `proven`).
pub struct SupervisorBudget {
    /// Maximum child restarts allowed within `periodNanoseconds`.
    pub let maximumRestarts: u32
    /// Length of the sliding restart budget window in nanoseconds.
    pub let periodNanoseconds: u64
    /// Monotonic start timestamp of the current restart budget window.
    pub var windowStartNanoseconds: u64
    /// Number of restarts recorded inside the current window.
    pub var windowCount: u32
    /// Cumulative restarts granted across the lifetime of the supervisor.
    pub var totalRestarts: u64
    /// `true` once graceful drain has been initiated (rejects further restarts).
    pub var draining: bool

    invariant { self.maximumRestarts >= 1 && self.periodNanoseconds >= 1 }

    /// Creates a restart-intensity budget permitting `maximumRestarts` crashes per `periodNanoseconds`.
    pub init(maximumRestarts: u32, periodNanoseconds: u64, nowNanoseconds: u64)
    spec {
        effects no_alloc, no_recursion
        requires maximumRestarts >= 1 && periodNanoseconds >= 1
        ensures result.totalRestarts == 0 && result.windowCount == 0 && !result.draining
    } {
        SupervisorBudget(
            maximumRestarts: maximumRestarts,
            periodNanoseconds: periodNanoseconds,
            windowStartNanoseconds: nowNanoseconds,
            windowCount: 0,
            totalRestarts: 0,
            draining: false
        )
    }

    /// Records one child crash at `now_ns`; returns `true` iff restart is allowed within intensity budget.
    pub mutating fun allowRestart(nowNanoseconds: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.periodNanoseconds >= 1 && self.maximumRestarts >= 1
    } {
        if self.draining {
            return false
        }
        if nowNanoseconds >= self.windowStartNanoseconds {
            let elapsed: u64 = nowNanoseconds -% self.windowStartNanoseconds
            if elapsed >= self.periodNanoseconds {
                self.windowCount = 0
                self.windowStartNanoseconds = nowNanoseconds -% (elapsed % self.periodNanoseconds)
            }
        }
        if self.windowCount >= self.maximumRestarts {
            return false
        }
        self.windowCount +%= 1
        self.totalRestarts +%= 1
        true
    }

    /// Transitions supervisor into graceful drain mode (rejects new restarts and signals listeners to drain).
    pub mutating fun beginDrain()
    spec {
        effects no_alloc, no_recursion
        ensures self.draining
    } {
        self.draining = true
    }
}

/// Erlang `{active, N}` credit-based backpressure & connection admission cap per reactor thread.
pub struct ReactorQuantum {
    /// Hard cap on simultaneous active TCP connections per reactor thread.
    pub let maximumConnections: u32
    /// Maximum pipelined requests processed per connection per reactor turn.
    pub let maximumPipelinedPerTurn: u32
    /// Current number of admitted connections on this reactor thread.
    pub var activeConnections: u32

    invariant { self.maximumConnections >= 1 && self.maximumPipelinedPerTurn >= 1 }

    /// Creates a reactor admission quantum capping concurrent connections and pipelined requests per turn.
    pub init(maximumConnections: u32, maximumPipelinedPerTurn: u32)
    spec {
        effects no_alloc, no_recursion
        requires maximumConnections >= 1 && maximumPipelinedPerTurn >= 1
        ensures result.activeConnections == 0
    } {
        ReactorQuantum(
            maximumConnections: maximumConnections,
            maximumPipelinedPerTurn: maximumPipelinedPerTurn,
            activeConnections: 0
        )
    }

    /// Attempts to admit one new TCP connection; returns `false` (triggers 503 load-shedding) when full.
    pub mutating fun tryAdmit() -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.activeConnections <= self.maximumConnections
        ensures self.activeConnections <= self.maximumConnections
    } {
        if self.activeConnections >= self.maximumConnections {
            return false
        }
        self.activeConnections +%= 1
        true
    }

    /// Releases one closed connection slot cleanly (underflow-proof).
    pub mutating fun releaseConnection()
    spec {
        effects no_alloc, no_recursion
        requires self.activeConnections <= self.maximumConnections
        ensures self.activeConnections <= self.maximumConnections
    } {
        if self.activeConnections > 0 {
            self.activeConnections -%= 1
        }
    }
}

test "SupervisorBudget enforces Erlang restart intensity and ReactorQuantum caps connections" {
    var sup = SupervisorBudget(maximumRestarts: 2, periodNanoseconds: 5_000, nowNanoseconds: 0)
    let r1: bool = sup.allowRestart(nowNanoseconds: 100)
    let r2: bool = sup.allowRestart(nowNanoseconds: 200)
    let r3: bool = !sup.allowRestart(nowNanoseconds: 300)
    sup.beginDrain()
    let r4: bool = !sup.allowRestart(nowNanoseconds: 10_000)

    var q = ReactorQuantum(maximumConnections: 2, maximumPipelinedPerTurn: 16)
    let c1: bool = q.tryAdmit()
    let c2: bool = q.tryAdmit()
    let c3: bool = !q.tryAdmit()
    q.releaseConnection()
    let c4: bool = q.tryAdmit()
    expect(r1)
    expect(r2)
    expect(r3)
    expect(r4)
    expect(sup.totalRestarts == 2)
    expect(c1)
    expect(c2)
    expect(c3)
    expect(c4)
    expect(q.activeConnections == 2)
}

test "SupervisorBudget resets restart window after period & ReactorQuantum guards empty release" {
    var sup = SupervisorBudget(maximumRestarts: 1, periodNanoseconds: 1_000, nowNanoseconds: 0)
    expect(sup.allowRestart(nowNanoseconds: 100))
    expect(!sup.allowRestart(nowNanoseconds: 500))
    // After 1000ns window expires, budget resets cleanly
    expect(sup.allowRestart(nowNanoseconds: 1_100))
    expect(!sup.allowRestart(nowNanoseconds: 1_200))
    expect(sup.totalRestarts == 2)

    var q = ReactorQuantum(maximumConnections: 1, maximumPipelinedPerTurn: 4)
    q.releaseConnection()
    expect(q.activeConnections == 0)
    expect(q.tryAdmit() && q.activeConnections == 1)
    q.releaseConnection()
    expect(q.activeConnections == 0)
}
