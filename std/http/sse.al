/// WHATWG Server-Sent Events (SSE) `TextOutputStream` Codec, Erlang/OTP Supervision Tree (`one_for_one` / `one_for_all` /
/// `rest_for_one`) & Seam Hot-Reload Generation Drain Coordinator (`proven`, zero heap on `TextSpanSink`).
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// var sink = TextSpanSink(buffer: out)
/// expect(SSECodec.writeEvent(to: &sink, event: b"msg", id: b"1", data: b"hi", retryMs: 0) && sink.count > 10 && sink.written[0] == 'e')
/// ```
proven mod al.std.http.sse

use al.std.http.server.supervisor
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// WHATWG Server-Sent Events (SSE) wire encoder over `TextOutputStream` with strict CR/LF/NUL injection prevention (`proven`).
pub struct SSECodec: Sendable {
    @inline(always)
    private static fun crLfNulMask16(_ v: Simd16<u8>, _ vZero: Simd16<u8>, _ vLf: Simd16<u8>, _ vCr: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { v.eqMask(vZero) | v.eqMask(vLf) | v.eqMask(vCr) }

    /// Single-proxy `@target(simd)` 64B `anyNonzero` + 16B scan rejecting CR, LF, or NUL bytes in SSE fields.
    private @target(simd) static fun hasLineBreakOrNull(_ s: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let count: usize = s.count
        let vZero = Simd16<u8>.zero()
        let vLf = Simd16<u8>.splat('\n')
        let vCr = Simd16<u8>.splat('\r')
        var i: usize = 0
        while count -% i >= 64 invariant i <= count limit count -% i {
            let m0 = SSECodec.crLfNulMask16(Simd16<u8>.load(s, at: i), vZero, vLf, vCr)
            let m1 = SSECodec.crLfNulMask16(Simd16<u8>.load(s, at: i +% 16), vZero, vLf, vCr)
            let m2 = SSECodec.crLfNulMask16(Simd16<u8>.load(s, at: i +% 32), vZero, vLf, vCr)
            let m3 = SSECodec.crLfNulMask16(Simd16<u8>.load(s, at: i +% 48), vZero, vLf, vCr)
            if (m0 | m1 | m2 | m3).anyNonzero() { return true }
            i +%= 64
        }
        while count -% i >= 16 invariant i <= count limit count -% i {
            if SSECodec.crLfNulMask16(Simd16<u8>.load(s, at: i), vZero, vLf, vCr).anyNonzero() { return true }
            i +%= 16
        }
        while i < count invariant i <= count limit 16 {
            let b: u8 = s[i]
            if b == 0 || b == '\n' || b == '\r' { return true }
            i +%= 1
        }
        false
    }

    private @target(scalar) static fun hasLineBreakOrNull(_ s: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        for i in 0..s.count {
            let b: u8 = s[i]
            if b == 0 || b == '\n' || b == '\r' { return true }
        }
        false
    }

    private static fun writeField(to out: inout some TextOutputStream, prefix: Span<u8>, value: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        value.count == 0 || (out.write(text: prefix) && out.write(text: value) && TextStreamFmt.writeByte(to: &out, '\n'))
    }

    private static fun writeRetry(to out: inout some TextOutputStream, retryMs: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        retryMs == 0 || (out.write(text: b"retry: ") && TextStreamFmt.writeU64(to: &out, retryMs as u64) && TextStreamFmt.writeByte(to: &out, '\n'))
    }

    @inline(always)
    private static fun crLfMask16(_ v: Simd16<u8>, _ vCr: Simd16<u8>, _ vLf: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { v.eqMask(vCr) | v.eqMask(vLf) }

    /// Scalar reference scanner for the next `\r` or `\n` in `data[start..data.count)`.
    pub static fun nextLineEndScalar(_ data: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= data.count; ensures result >= start && result <= data.count } {
        var i: usize = start
        while i < data.count && data[i] != '\r' && data[i] != '\n' invariant i >= start && i <= data.count limit data.count -% start +% 1 { i +%= 1 }
        i
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B scan for the next `\r` or `\n` SSE line break.
    pub @target(simd) static fun nextLineEnd(_ data: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= data.count; ensures result >= start && result <= data.count } {
        var i: usize = start
        let count: usize = data.count
        let vCr = Simd16<u8>.splat('\r')
        let vLf = Simd16<u8>.splat('\n')
        while count -% i >= 64 invariant i >= start && i <= count limit count -% i {
            let m0 = SSECodec.crLfMask16(Simd16<u8>.load(data, at: i), vCr, vLf)
            let m1 = SSECodec.crLfMask16(Simd16<u8>.load(data, at: i +% 16), vCr, vLf)
            let m2 = SSECodec.crLfMask16(Simd16<u8>.load(data, at: i +% 32), vCr, vLf)
            let m3 = SSECodec.crLfMask16(Simd16<u8>.load(data, at: i +% 48), vCr, vLf)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let hit: usize = i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return hit <= count ? hit : count
            }
            i +%= 64
        }
        while count -% i >= 16 invariant i >= start && i <= count limit count -% i {
            let mask: u32 = SSECodec.crLfMask16(Simd16<u8>.load(data, at: i), vCr, vLf).movemask()
            if mask != 0 {
                let hit: usize = i +% (Bits.trailingZeros32(mask) as usize)
                return hit <= count ? hit : count
            }
            i +%= 16
        }
        SSECodec.nextLineEndScalar(data, from: i)
    }

    /// Single-proxy `@target(scalar)` fallback for `nextLineEnd`.
    pub @target(scalar) static fun nextLineEnd(_ data: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= data.count; ensures result >= start && result <= data.count } {
        SSECodec.nextLineEndScalar(data, from: start)
    }

    private static fun writeDataLines(to out: inout some TextOutputStream, _ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var pos: usize = 0
        while true limit data.count +% 2 {
            let end: usize = SSECodec.nextLineEnd(data, from: pos)
            if !out.write(text: b"data: ") { return false }
            if end > pos && !out.write(text: data[pos..end]) { return false }
            if !TextStreamFmt.writeByte(to: &out, '\n') { return false }
            if end >= data.count { break }
            let crlf: bool = data[end] == '\r' && end +% 1 < data.count && data[end +% 1] == '\n'
            pos = end +% (crlf ? 2 : 1)
        }
        TextStreamFmt.writeByte(to: &out, '\n')
    }

    /// Streams one WHATWG SSE event (`event:`, `id:`, optional `retry:`, multi-line `data:` + blank line)
    /// into any `inout some TextOutputStream` (`TextSpanSink` 0-alloc stack or owned `String`).
    /// Returns `false` without writing if `event` or `id` contains CR, LF, or NUL (blocks SSE stream injection).
    pub static fun writeEvent(
        to out: inout some TextOutputStream,
        event: Span<u8>,
        id: Span<u8>,
        data: Span<u8>,
        retryMs: u32
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if SSECodec.hasLineBreakOrNull(event) || SSECodec.hasLineBreakOrNull(id) { return false }
        SSECodec.writeField(to: &out, prefix: b"event: ", value: event)
            && SSECodec.writeField(to: &out, prefix: b"id: ", value: id)
            && SSECodec.writeRetry(to: &out, retryMs: retryMs)
            && SSECodec.writeDataLines(to: &out, data)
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

test "SSECodec streams events to TextSpanSink & String, blocks injection; SupervisionTree & SeamDrainCoordinator hold invariants" {
    var out = Span<u8>(stack: 256)
    var sink = TextSpanSink(buffer: out)
    let ok1: bool = SSECodec.writeEvent(to: &sink, event: b"update", id: b"42", data: b"line1\nline2", retryMs: 0)
    var sStr = String(capacity: 128)
    let okStr: bool = SSECodec.writeEvent(to: &sStr, event: b"update", id: b"42", data: b"line1\nline2", retryMs: 0)
    var badSink = TextSpanSink(buffer: out)
    let injRej: bool = !SSECodec.writeEvent(to: &badSink, event: b"bad\nevent", id: b"1", data: b"x", retryMs: 0)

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

    expect(ok1 && okStr && sink.count == sStr.count && Substring(sink.written) == "event: update\nid: 42\ndata: line1\ndata: line2\n\n")
    expect(injRej && badSink.count == 0)
    expect(m1 == 14 && m2 == 12 && m3 == 0)
    expect(g1 == 1 && reloaded && secondBlocked && g2 == 2 && gen1ReadyToUnload && gen2Done && nextReloadOk)
}

test "SSECodec rejects CR & NUL injection while SupervisionTree oneForOne isolates single child" {
    var out = Span<u8>(stack: 128)
    var s1 = TextSpanSink(buffer: out)
    expect(!SSECodec.writeEvent(to: &s1, event: b"ok", id: b"bad\rid", data: b"hi", retryMs: 0) && s1.count == 0)
    var nulName = Span<u8>(stack: 3)
    nulName[0] = 'a'
    nulName[1] = 0
    nulName[2] = 'b'
    var s2 = TextSpanSink(buffer: out)
    expect(!SSECodec.writeEvent(to: &s2, event: nulName, id: b"1", data: b"payload", retryMs: 1000) && s2.count == 0)

    var ofo = SupervisionTree(strategy: SupervisionStrategy.oneForOne, childCount: 4, maxRestarts: 2, periodNs: 1000, nowNs: 0)
    expect(ofo.restartMaskOnCrash(failedChild: 2, nowNs: 10) == 4)
    expect(ofo.restartMaskOnCrash(failedChild: 0, nowNs: 20) == 1)
    expect(ofo.restartMaskOnCrash(failedChild: 1, nowNs: 30) == 0)
    expect(ofo.restartMaskOnCrash(failedChild: 1, nowNs: 1500) == 2)
}
