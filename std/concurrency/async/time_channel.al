/// Time-based async operators (`AsyncDebounce`, `AsyncThrottle`) and bounded `AsyncChannel` with
/// linear cancel-drain safety (`proven mod`, zero heap, deterministic `VirtualTestClock` testing).
///
/// ```al
/// var clk = VirtualTestClock(startNs: 0)
/// var th = AsyncThrottle(intervalNs: 100)
/// expect(th.offer(1, clk).isReady())
/// clk.advance(byNs: 50)
/// expect(th.offer(2, clk).isPending())
/// ```
proven mod al.std.concurrency.async.time_channel

use al.std.collections.ring
use al.std.concurrency.async.core

/// Debounces bursty events until `quietWindowNs` elapses with no new arrivals (`proven`).
pub struct AsyncDebounce: Sendable {
    let quietWindowNs: u64
    var hasPending: bool
    var pendingVal: u64
    var deadlineNs: u64

    /// Creates an `AsyncDebounce` with quiet period `quietWindowNs`.
    pub init(quietWindowNs: u64)
    spec {
        effects no_alloc, no_recursion
        requires quietWindowNs > 0
        ensures !result.hasPending && result.quietWindowNs == quietWindowNs
    } { AsyncDebounce(quietWindowNs: quietWindowNs, hasPending: false, pendingVal: 0, deadlineNs: 0) }

    /// Records a new incoming event at `nowNs`, resetting the quiet deadline.
    pub mutating fun push(_ value: u64, atNs nowNs: u64)
    spec {
        effects no_alloc, no_recursion
        ensures self.hasPending && self.pendingVal == value
    } {
        self.hasPending = true
        self.pendingVal = value
        let dl: u64 = nowNs +% self.quietWindowNs
        self.deadlineNs = dl < nowNs ? 0xFFFF_FFFF_FFFF_FFFF : dl
    }

    /// Polls against `clock`: returns `ready(v)` once `quietWindowNs` elapsed, else `pending(timer(deadlineNs))`.
    pub mutating fun poll(_ clock: VirtualTestClock) -> PollValue
    spec { effects no_alloc, no_recursion } {
        if !self.hasPending {
            return PollValue.pending(WaitInterest.none())
        }
        if !clock.isExpired(deadlineNs: self.deadlineNs) {
            return PollValue.pending(WaitInterest.timer(deadlineNs: self.deadlineNs))
        }
        self.hasPending = false
        PollValue.ready(self.pendingVal)
    }
}

/// Throttles events to at most one emission per `intervalNs` window (`proven`).
pub struct AsyncThrottle: Sendable {
    let intervalNs: u64
    var hasEmitted: bool
    var nextAllowedNs: u64

    /// Creates an `AsyncThrottle` with minimum spacing `intervalNs`.
    pub init(intervalNs: u64)
    spec {
        effects no_alloc, no_recursion
        requires intervalNs > 0
        ensures !result.hasEmitted && result.intervalNs == intervalNs
    } { AsyncThrottle(intervalNs: intervalNs, hasEmitted: false, nextAllowedNs: 0) }

    /// Offers `value` at `clock.nowNs()`: returns `ready(value)` if window open, else `pending(timer)`.
    pub mutating fun offer(_ value: u64, _ clock: VirtualTestClock) -> PollValue
    spec { effects no_alloc, no_recursion } {
        let now: u64 = clock.nowNs()
        if !self.hasEmitted || now >= self.nextAllowedNs {
            self.hasEmitted = true
            let nxt: u64 = now +% self.intervalNs
            self.nextAllowedNs = nxt < now ? 0xFFFF_FFFF_FFFF_FFFF : nxt
            return PollValue.ready(value)
        }
        PollValue.pending(WaitInterest.timer(deadlineNs: self.nextAllowedNs))
    }
}

/// Zero-allocation bounded power-of-2 backpressure channel state over caller `Span<u64>` (`proven`).
///
/// Enforces linear cancel-drain safety: `cancelAndDrain` atomically closes the channel and returns
/// the exact count of drained buffered items so zero payloads are silently dropped or leaked.
pub struct AsyncChannelState: Sendable {
    var head: usize
    var tail: usize
    let capacity: usize
    var closed: bool
    var cancelled: bool

    invariant {
        self.capacity > 0 && (self.capacity & (self.capacity -% 1)) == 0
    }

    /// Creates a bounded channel state for a power-of-2 backing `Span<u64>` of length `capacity`.
    pub init(capacity: usize)
    spec {
        effects no_alloc, no_recursion
        requires capacity > 0 && (capacity & (capacity -% 1)) == 0
        ensures result.head == 0 && result.tail == 0 && result.capacity == capacity && !result.closed
    } { AsyncChannelState(head: 0, tail: 0, capacity: capacity, closed: false, cancelled: false) }

    /// Number of buffered elements currently queued (`<= capacity`).
    pub fun count() -> usize
    spec { effects no_alloc, no_recursion } { self.tail -% self.head }

    /// Non-blocking send: writes `value` into `ring` if space available and channel open.
    pub mutating fun trySend(ring: inout Span<u64>, _ value: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.capacity <= ring.count
    } {
        guard !self.closed && !self.cancelled else {
            return false
        }
        guard (self.tail -% self.head) < self.capacity else {
            return false
        }
        ring[RingMath.slot(self.tail, capacity: self.capacity)] = value
        self.tail +%= 1
        true
    }

    /// Non-blocking receive: returns `ready(v)`, `pending(channel)`, `done` (if closed & empty), or `cancelled`.
    pub mutating fun pollRecv(_ ring: Span<u64>) -> PollValue
    spec {
        effects no_alloc, no_recursion
        requires self.capacity <= ring.count
    } {
        guard !self.cancelled else {
            return PollValue.cancelled()
        }
        if self.head == self.tail {
            return self.closed ? PollValue.done() : PollValue.pending(WaitInterest.channel(id: 1))
        }
        let v: u64 = ring[RingMath.slot(self.head, capacity: self.capacity)]
        self.head +%= 1
        PollValue.ready(v)
    }

    /// Gracefully closes the send side; receivers still drain all already-queued items before `done`.
    pub mutating fun close()
    spec {
        effects no_alloc, no_recursion
        ensures self.closed
    } { self.closed = true }

    /// Linear cancel-drain: cancels channel and flushes all buffered elements into `drainedOut`; returns drained count.
    pub mutating fun cancelAndDrain(_ ring: Span<u64>, drainedOut: inout Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires self.capacity <= ring.count
    } {
        self.closed = true
        self.cancelled = true
        var n: usize = 0
        for self.head != self.tail && n < drainedOut.count limit self.capacity {
            drainedOut[n] = ring[RingMath.slot(self.head, capacity: self.capacity)]
            self.head +%= 1
            n +%= 1
        }
        self.head = self.tail
        n
    }
}

test "AsyncDebounce, AsyncThrottle and bounded AsyncChannelState work deterministically with VirtualTestClock" {
    var clk = VirtualTestClock(startNs: 0)
    var db = AsyncDebounce(quietWindowNs: 100)
    db.push(1, atNs: clk.nowNs())
    clk.advance(byNs: 50)
    expect(db.poll(clk).isPending())
    db.push(2, atNs: clk.nowNs())
    clk.advance(byNs: 60)
    expect(db.poll(clk).isPending())
    clk.advance(byNs: 40)
    let dr: PollValue = db.poll(clk)
    expect(dr.isReady() && dr.value == 2)

    var th = AsyncThrottle(intervalNs: 100)
    let t0: PollValue = th.offer(10, clk)
    expect(t0.isReady() && t0.value == 10)
    clk.advance(byNs: 50)
    expect(th.offer(20, clk).isPending())
    clk.advance(byNs: 50)
    let t1: PollValue = th.offer(30, clk)
    expect(t1.isReady() && t1.value == 30)

    var ring = Span<u64>(stack: 4)
    var ch = AsyncChannelState(capacity: 4)
    expect(ch.trySend(&ring, 11) && ch.trySend(&ring, 22) && ch.trySend(&ring, 33) && ch.trySend(&ring, 44))
    expect(!ch.trySend(&ring, 55))
    let r0: PollValue = ch.pollRecv(ring)
    expect(r0.isReady() && r0.value == 11 && ch.count() == 3)
    var drained = Span<u64>(stack: 4)
    let dn: usize = ch.cancelAndDrain(ring, &drained)
    expect(dn == 3 && drained[0] == 22 && drained[1] == 33 && drained[2] == 44 && ch.count() == 0)
    expect(ch.pollRecv(ring).status == 3)
}
