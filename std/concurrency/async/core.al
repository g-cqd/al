/// Non-blocking 3-state `Poll` + `WaitInterest` async reactor protocol & deterministic `VirtualTestClock` (`proven`).
///
/// ```al
/// var clk = VirtualTestClock(startNs: 100)
/// clk.advance(byNs: 50)
/// let pv = PollValue.ready(42)
/// expect(clk.nowNs() == 150 && pv.isReady() && pv.value == 42)
/// ```
///
/// Foundation for `std/concurrency/async`:
/// - `PollValue`: non-blocking `ready(v)` / `pending(WaitInterest)` / `done` / `cancelled` (never blocks threads).
/// - `VirtualTestClock`: deterministic virtual nanosecond clock (`no_alloc`, `no_recursion`, zero wall-clock flakes).
/// - `AsyncRange`: cancel-safe async range producer supporting both `poll()` and `for await x in stream` (`next() -> u64?`).
proven mod al.std.concurrency.async.core

use al.std.collections.sequence

/// Non-blocking reactor wake interest returned on `PollStatus.pending`.
pub struct WaitInterest: Sendable {
    /// `0=none`, `1=timer(arg=deadlineNs)`, `2=fdReadable(arg=fd)`, `3=fdWritable(arg=fd)`, `4=channel(arg=id)`.
    pub let kind: u32
    /// Associated deadline in nanoseconds, file descriptor, or channel identifier.
    pub let arg: u64

    /// No reactor registration required.
    pub static fun none() -> WaitInterest
    spec { effects no_alloc, no_recursion } { WaitInterest(kind: 0, arg: 0) }

    /// Wake when virtual or monotonic clock reaches `deadlineNs`.
    pub static fun timer(deadlineNs: u64) -> WaitInterest
    spec { effects no_alloc, no_recursion } { WaitInterest(kind: 1, arg: deadlineNs) }

    /// Wake when file descriptor `fd` becomes readable.
    pub static fun readable(fd: u64) -> WaitInterest
    spec { effects no_alloc, no_recursion } { WaitInterest(kind: 2, arg: fd) }

    /// Wake when bounded channel `id` has space or data.
    pub static fun channel(id: u64) -> WaitInterest
    spec { effects no_alloc, no_recursion } { WaitInterest(kind: 4, arg: id) }
}

/// Non-blocking 3-state (+ cancelled) poll result (`0=pending`, `1=ready`, `2=done`, `3=cancelled`).
pub struct PollValue: Sendable {
    /// Status code: `0=pending`, `1=ready`, `2=done`, `3=cancelled`.
    pub let status: u32
    /// Payload value (valid iff `status == 1`).
    pub let value: u64
    /// Wake interest (valid iff `status == 0`).
    pub let interest: WaitInterest

    /// Constructs a `ready(value)` poll result.
    pub static fun ready(_ value: u64) -> PollValue
    spec {
        effects no_alloc, no_recursion
        ensures result.status == 1 && result.value == value
    } { PollValue(status: 1, value: value, interest: WaitInterest.none()) }

    /// Constructs a `pending(interest)` poll result (caller yields to reactor).
    pub static fun pending(_ interest: WaitInterest) -> PollValue
    spec {
        effects no_alloc, no_recursion
        ensures result.status == 0
    } { PollValue(status: 0, value: 0, interest: interest) }

    /// Constructs a terminal `done` (stream exhausted) poll result.
    pub static fun done() -> PollValue
    spec {
        effects no_alloc, no_recursion
        ensures result.status == 2
    } { PollValue(status: 2, value: 0, interest: WaitInterest.none()) }

    /// Constructs a terminal `cancelled` poll result.
    pub static fun cancelled() -> PollValue
    spec {
        effects no_alloc, no_recursion
        ensures result.status == 3
    } { PollValue(status: 3, value: 0, interest: WaitInterest.none()) }

    /// Returns `true` iff `status == 1` (`ready`).
    pub fun isReady() -> bool
    spec { effects no_alloc, no_recursion } { self.status == 1 }

    /// Returns `true` iff `status == 0` (`pending`).
    pub fun isPending() -> bool
    spec { effects no_alloc, no_recursion } { self.status == 0 }

    /// Returns `true` iff `status == 2` (`done`) or `status == 3` (`cancelled`).
    pub fun isTerminal() -> bool
    spec { effects no_alloc, no_recursion } { self.status >= 2 }
}

/// Deterministic virtual nanosecond clock (`proven`, zero syscalls, zero flaky timing tests).
pub struct VirtualTestClock: Sendable {
    var currentNs: u64

    /// Creates a `VirtualTestClock` initialized at `startNs`.
    pub init(startNs: u64)
    spec {
        effects no_alloc, no_recursion
        ensures result.currentNs == startNs
    } { VirtualTestClock(currentNs: startNs) }

    /// Returns the current virtual timestamp in nanoseconds.
    pub fun nowNs() -> u64
    spec {
        effects no_alloc, no_recursion
        ensures result == self.currentNs
    } { self.currentNs }

    /// Advances virtual time monotonically by `deltaNs` (saturating on `u64` overflow).
    pub mutating fun advance(byNs deltaNs: u64)
    spec { effects no_alloc, no_recursion } {
        let next: u64 = self.currentNs +% deltaNs
        self.currentNs = next < self.currentNs ? 0xFFFF_FFFF_FFFF_FFFF : next
    }

    /// Returns `true` iff `currentNs >= deadlineNs`.
    pub fun isExpired(deadlineNs: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.currentNs >= deadlineNs)
    } { self.currentNs >= deadlineNs }
}

/// Cancel-safe async range `[start, end)` supporting both non-blocking `poll()` and `for await x in stream`.
pub struct AsyncRange: Sequence, IteratorProtocol {
    type Element = u64
    type Iterator = AsyncRange
    var cur: u64
    let end: u64
    var isCancelled: bool

    /// Creates an `AsyncRange` yielding `start, start + 1, ..., end - 1`.
    pub init(start: u64, end: u64)
    spec {
        effects no_alloc, no_recursion
        requires start <= end
        ensures result.cur == start && result.end == end && !result.isCancelled
    } { AsyncRange(cur: start, end: end, isCancelled: false) }

    /// Non-blocking 3-state poll (`ready(v)`, `done`, or `cancelled`).
    pub mutating fun poll() -> PollValue
    spec { effects no_alloc, no_recursion } {
        guard !self.isCancelled else {
            return PollValue.cancelled()
        }
        guard self.cur < self.end else {
            return PollValue.done()
        }
        let v: u64 = self.cur
        self.cur +%= 1
        PollValue.ready(v)
    }

    /// Marks the stream cancelled so all subsequent polls immediately return `cancelled`.
    pub mutating fun cancel()
    spec {
        effects no_alloc, no_recursion
        ensures self.isCancelled
    } { self.isCancelled = true }

    /// Returns `self` as its own iterator for `for await x in stream`.
    pub fun makeIterator() -> AsyncRange
    spec { effects no_alloc, no_recursion } { self }

    /// Yields the next element (`u64?`) for `for await` loops (`nil` when done or cancelled).
    pub mutating fun next() -> u64? {
        let p: PollValue = self.poll()
        if p.isReady() {
            return p.value
        }
        nil
    }
}

test "PollValue, VirtualTestClock and AsyncRange with for-await work deterministically" {
    var clk = VirtualTestClock(startNs: 1_000)
    expect(clk.nowNs() == 1_000 && !clk.isExpired(deadlineNs: 2_500))
    clk.advance(byNs: 1_500)
    expect(clk.nowNs() == 2_500 && clk.isExpired(deadlineNs: 2_500))

    var s = AsyncRange(start: 1, end: 6)
    var sum: u64 = 0
    for await x in s {
        sum = sum +% x
    }
    expect(sum == 15)

    var s2 = AsyncRange(start: 10, end: 20)
    let p0: PollValue = s2.poll()
    expect(p0.isReady() && p0.value == 10)
    s2.cancel()
    let p1: PollValue = s2.poll()
    expect(p1.isTerminal() && p1.status == 3)
}
