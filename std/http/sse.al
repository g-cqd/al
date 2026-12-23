/// WHATWG Server-Sent Events (SSE) Codec, Erlang/OTP Supervision Tree (`one_for_one` / `one_for_all` /
/// `rest_for_one`) & Seam Hot-Reload Generation Drain Coordinator (`proven`, zero heap).
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// let n: usize = SSECodec.encodeEvent(&out, "msg", eventLen: 3, "1", idLen: 1, "hi", dataLen: 2)
/// expect(n > 10 && out[0] == 'e')
/// ```
proven mod al.std.http.sse

use al.std.http.server.supervisor

/// WHATWG Server-Sent Events (SSE) wire encoder with strict CR/LF/NUL injection prevention (`proven`).
pub struct SSECodec: Sendable {
    private static fun hasLineBreakOrNull(_ s: Span<u8>, length: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires length <= 65_536 && length <= s.count
    } {
        for i in 0..length {
            let b: u8 = s[i]
            if b == 0 || b == '\n' || b == '\r' {
                return true
            }
        }
        false
    }

    private static fun writeLiteral(out: inout Span<u8>, at off: usize, _ lit: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && lit.count <= 16 && off + lit.count <= out.count
        ensures result == off + lit.count
    } {
        for i in 0..lit.count {
            out[off + i] = lit[i]
        }
        off + lit.count
    }

    private static fun writeDataLines(out: inout Span<u8>, at startOff: usize, _ data: Span<u8>, dataLen: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires startOff <= 900_000 && dataLen <= 4_096 && dataLen <= data.count
        requires startOff + 16 + (dataLen * 7) <= out.count
        ensures result <= out.count
    } {
        var p: usize = SSECodec.writeLiteral(&out, at: startOff, "data: ")
        let limit: usize = out.count -% 16
        var prevCR = false
        for i in 0..dataLen {
            if p > limit || p > 950_000 {
                return 0
            }
            let b: u8 = data[i]
            if b == '\n' && prevCR {
                prevCR = false
                continue
            }
            if b == '\r' || b == '\n' {
                prevCR = b == '\r'
                out[p] = '\n'
                p +%= 1
                if p <= limit && p <= 950_000 {
                    p = SSECodec.writeLiteral(&out, at: p, "data: ")
                }
            } else {
                prevCR = false
                out[p] = b
                p +%= 1
            }
        }
        if p > out.count || 2 > out.count -% p {
            return 0
        }
        out[p] = '\n'
        out[p +% 1] = '\n'
        p +% 2
    }

    /// Encodes one WHATWG SSE event (`event:`, `id:`, multi-line `data:` + blank line) into `out[0..)`.
    /// Returns `0` if `event` or `id` contains CR/LF/NUL (prevents SSE event-stream injection).
    pub static fun encodeEvent(
        out: inout Span<u8>,
        _ eventName: Span<u8>, eventLen: usize,
        _ eventId: Span<u8>, idLen: usize,
        _ data: Span<u8>, dataLen: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires eventLen <= 256 && eventLen <= eventName.count && idLen <= 256 && idLen <= eventId.count
        requires dataLen <= 4_096 && dataLen <= data.count && out.count >= 600 + (dataLen * 7)
    } {
        if SSECodec.hasLineBreakOrNull(eventName, length: eventLen) || SSECodec.hasLineBreakOrNull(eventId, length: idLen) {
            return 0
        }
        var p: usize = 0
        if eventLen > 0 {
            p = SSECodec.writeLiteral(&out, at: p, "event: ")
            for i in 0..eventLen {
                out[p + i] = eventName[i]
            }
            p += eventLen
            out[p] = '\n'
            p += 1
        }
        if idLen > 0 {
            p = SSECodec.writeLiteral(&out, at: p, "id: ")
            for i in 0..idLen {
                out[p + i] = eventId[i]
            }
            p += idLen
            out[p] = '\n'
            p += 1
        }
        SSECodec.writeDataLines(&out, at: p, data, dataLen: dataLen)
    }
}

/// Erlang/OTP Supervision Strategy identifiers (`proven`).
pub struct SupervisionStrategy: Sendable {
    /// Restart only the single failed child (`0`).
    pub static let oneForOne: u8 = 0
    /// Restart all supervised children when any child fails (`1`).
    pub static let oneForAll: u8 = 1
    /// Restart the failed child and every child started after it (`2`).
    pub static let restForOne: u8 = 2
}

/// Erlang/OTP Supervision Tree planner (`<= 64` children, 100% scalar-flat & FormalSAT `proven`, zero heap).
pub struct SupervisionTree {
    /// Restart strategy code (see [[SupervisionStrategy]]).
    pub let strategy: u8
    /// Total supervised worker count (`1..64`).
    pub let childCount: u8
    /// Maximum restarts permitted per `periodNs` window.
    pub let maxRestarts: u32
    /// Length of one restart-intensity window in nanoseconds.
    pub let periodNs: u64
    /// Monotonic start timestamp of the current window in nanoseconds.
    pub var windowStartNs: u64
    /// Restarts observed during the current window.
    pub var windowCount: u32
    /// Cumulative restarts granted across the tree's lifetime.
    pub var totalRestarts: u64
    /// `true` when the supervision tree is draining for shutdown.
    pub var draining: bool

    invariant {
        self.strategy <= 2 && self.childCount >= 1 && self.childCount <= 64
            && self.maxRestarts >= 1 && self.periodNs >= 1
    }

    /// Creates a new supervision tree planner for `childCount` workers with `strategy` and restart budget.
    pub init(strategy: u8, childCount: u8, maxRestarts: u32, periodNs: u64, nowNs: u64)
    spec {
        effects no_alloc, no_recursion
        requires strategy <= 2 && childCount >= 1 && childCount <= 64 && maxRestarts >= 1 && periodNs >= 1
        ensures result.totalRestarts == 0 && !result.draining
    } {
        SupervisionTree(
            strategy: strategy, childCount: childCount, maxRestarts: maxRestarts, periodNs: periodNs,
            windowStartNs: nowNs, windowCount: 0, totalRestarts: 0, draining: false
        )
    }

    /// Computes bitmask of children (`bit i == 1` -> restart child `i`) when `failedChild` crashes at `nowNs`.
    /// Returns `0` when the supervisor's restart intensity budget is exceeded or draining (escalate/shutdown).
    pub mutating fun restartMaskOnCrash(failedChild: u8, nowNs: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires self.childCount >= 1 && self.childCount <= 64 && failedChild < self.childCount
        requires self.periodNs >= 1 && self.maxRestarts >= 1
    } {
        if self.draining {
            return 0
        }
        if nowNs >= self.windowStartNs {
            let elapsed: u64 = nowNs -% self.windowStartNs
            if elapsed >= self.periodNs {
                self.windowCount = 0
                self.windowStartNs = nowNs -% (elapsed % self.periodNs)
            }
        }
        if self.windowCount >= self.maxRestarts {
            return 0
        }
        self.windowCount +%= 1
        self.totalRestarts +%= 1
        let allMask: u64 = self.childCount == 64 ? 0xFFFF_FFFF_FFFF_FFFF : (((1 as u64) << (self.childCount as u64)) -% 1)
        if self.strategy == SupervisionStrategy.oneForOne {
            return (1 as u64) << (failedChild as u64)
        }
        if self.strategy == SupervisionStrategy.oneForAll {
            return allMask
        }
        let lowerMask: u64 = ((1 as u64) << (failedChild as u64)) -% 1
        allMask & (~lowerMask)
    }
}

/// Seam Hot-Reload Generation Drain Coordinator (`proven`, zero heap):
/// guarantees an old handler generation is NEVER unloaded while any in-flight request is still executing on it.
pub struct SeamDrainCoordinator {
    /// Currently active hot-reload handler generation identifier.
    pub var activeGeneration: u64
    /// Count of requests currently executing on `activeGeneration`.
    pub var activeInFlight: u64
    /// Previous generation awaiting drain before unload (`0` when idle).
    pub var drainingGeneration: u64
    /// Count of in-flight requests still executing on `drainingGeneration`.
    pub var drainingInFlight: u64

    /// Initializes a generation drain coordinator at generation `1` with zero in-flight requests.
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.activeGeneration == 1 && result.activeInFlight == 0 && result.drainingInFlight == 0
    } {
        SeamDrainCoordinator(activeGeneration: 1, activeInFlight: 0, drainingGeneration: 0, drainingInFlight: 0)
    }

    /// Begins serving a request on the current active generation; returns the generation token.
    pub mutating fun enterRequest() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == self.activeGeneration
    } {
        self.activeInFlight +%= 1
        self.activeGeneration
    }

    /// Completes a request on `generation`; returns `true` iff `drainingGeneration` just reached 0 (safe to unload).
    pub mutating fun leaveRequest(generation: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if generation == self.activeGeneration {
            if self.activeInFlight > 0 {
                self.activeInFlight -%= 1
            }
            return false
        }
        if generation == self.drainingGeneration && self.drainingInFlight > 0 {
            self.drainingInFlight -%= 1
            return self.drainingInFlight == 0
        }
        false
    }

    /// Atomically swaps in a new hot-reloaded `seam` generation if no prior generation is still draining.
    pub mutating fun beginReload() -> bool
    spec { effects no_alloc, no_recursion } {
        if self.drainingInFlight > 0 || self.activeGeneration == 0xFFFF_FFFF_FFFF_FFFF {
            return false
        }
        self.drainingGeneration = self.activeGeneration
        self.drainingInFlight = self.activeInFlight
        self.activeGeneration +%= 1
        self.activeInFlight = 0
        true
    }
}

test "SSECodec prevents injection & splits multiline data; SupervisionTree & SeamDrainCoordinator enforce OTP/reload invariants" {
    var out = Span<u8>(capacity: 512)
    let w1: usize = SSECodec.encodeEvent(&out, "update", eventLen: 6, "42", idLen: 2, "line1\nline2", dataLen: 11)
    let injRej: usize = SSECodec.encodeEvent(&out, "bad\nevent", eventLen: 9, "1", idLen: 1, "x", dataLen: 1)

    var rfo = SupervisionTree(strategy: SupervisionStrategy.restForOne, childCount: 4, maxRestarts: 2, periodNs: 1000, nowNs: 0)
    let m1: u64 = rfo.restartMaskOnCrash(failedChild: 1, nowNs: 10)
    let m2: u64 = rfo.restartMaskOnCrash(failedChild: 2, nowNs: 20)
    let m3: u64 = rfo.restartMaskOnCrash(failedChild: 0, nowNs: 30)

    var drain = SeamDrainCoordinator()
    let g1: u64 = drain.enterRequest()
    let reloaded: bool = drain.beginReload()
    let secondBlocked: bool = !drain.beginReload()
    let g2: u64 = drain.enterRequest()
    let gen1ReadyToUnload: bool = drain.leaveRequest(generation: g1)
    let gen2Done: bool = !drain.leaveRequest(generation: g2)
    let nextReloadOk: bool = drain.beginReload()

    expect(w1 > 30)
    expect(injRej == 0)
    expect(m1 == 14)
    expect(m2 == 12)
    expect(m3 == 0)
    expect(g1 == 1)
    expect(reloaded)
    expect(secondBlocked)
    expect(g2 == 2)
    expect(gen1ReadyToUnload)
    expect(gen2Done)
    expect(nextReloadOk)
}

test "SSECodec rejects CR & NUL injection while SupervisionTree oneForOne isolates single child" {
    var out = Span<u8>(stack: 256)
    expect(SSECodec.encodeEvent(&out, "ok", eventLen: 2, "bad\rid", idLen: 6, "hi", dataLen: 2) == 0)
    var nulName = Span<u8>(stack: 3)
    nulName[0] = 'a'
    nulName[1] = 0
    nulName[2] = 'b'
    expect(SSECodec.encodeEvent(&out, nulName, eventLen: 3, "1", idLen: 1, "payload", dataLen: 7) == 0)

    var ofo = SupervisionTree(strategy: SupervisionStrategy.oneForOne, childCount: 4, maxRestarts: 2, periodNs: 1000, nowNs: 0)
    expect(ofo.restartMaskOnCrash(failedChild: 2, nowNs: 10) == 4)
    expect(ofo.restartMaskOnCrash(failedChild: 0, nowNs: 20) == 1)
    expect(ofo.restartMaskOnCrash(failedChild: 1, nowNs: 30) == 0)
    expect(ofo.restartMaskOnCrash(failedChild: 1, nowNs: 1500) == 2)
}
