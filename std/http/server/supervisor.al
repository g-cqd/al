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

use al.std.text.string
use al.std.text.text_stream

/// Erlang/OTP restart intensity tracker (`one_for_one` / `rest_for_one` child restart guard, 100% `proven`, `TextOutputStreamable`).
pub struct SupervisorBudget: TextOutputStreamable {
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

    /// `TextOutputStreamable`: formats `"SupervisorBudget(window=<w>/<max>, total=<t>, draining=<bool>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var wb = Span<u8>(stack: 16)
        var mb = Span<u8>(stack: 16)
        var tb = Span<u8>(stack: 24)
        let wn: usize = TextFormatBuf.formatU64(self.windowCount as u64, into: &wb)
        let mn: usize = TextFormatBuf.formatU64(self.maximumRestarts as u64, into: &mb)
        let tn: usize = TextFormatBuf.formatU64(self.totalRestarts, into: &tb)
        out.write(text: b"SupervisorBudget(window=") && out.write(text: wb[0..wn])
            && out.write(text: b"/") && out.write(text: mb[0..mn])
            && out.write(text: b", total=") && out.write(text: tb[0..tn])
            && out.write(text: self.draining ? b", draining=true)" : b", draining=false)")
    }

    /// Formats this supervisor health summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Erlang `{active, N}` credit-based backpressure & connection admission cap per reactor thread (`TextOutputStreamable`).
pub struct ReactorQuantum: TextOutputStreamable {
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

    /// `TextOutputStreamable`: formats `"ReactorQuantum(active=<a>/<max>, pipeline=<p>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var ab = Span<u8>(stack: 16)
        var mb = Span<u8>(stack: 16)
        var pb = Span<u8>(stack: 16)
        let an: usize = TextFormatBuf.formatU64(self.activeConnections as u64, into: &ab)
        let mn: usize = TextFormatBuf.formatU64(self.maximumConnections as u64, into: &mb)
        let pn: usize = TextFormatBuf.formatU64(self.maximumPipelinedPerTurn as u64, into: &pb)
        out.write(text: b"ReactorQuantum(active=") && out.write(text: ab[0..an])
            && out.write(text: b"/") && out.write(text: mb[0..mn])
            && out.write(text: b", pipeline=") && out.write(text: pb[0..pn]) && out.write(text: b")")
    }

    /// Formats this reactor admission state into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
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
