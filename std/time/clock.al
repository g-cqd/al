/// Canonical `Clock` Protocol, `ContinuousClock` (monotonic ns), `WallClock` (epoch + RFC 9110 IMF-fixdate),
/// deterministic zero-flake `MockClock`, and `ClockOps` generic helpers (`al.std.time.clock`, `proven`).
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// let n: usize = WallClock.formatIMFFixdate(0, &out)
/// expect(n == 29 && out[0] == 'T' && out[1] == 'h' && out[2] == 'u')
/// ```
proven mod al.std.time.clock

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Direct POSIX OS time syscalls (zero C wrapper; works on macOS, iOS, and Linux).
@target(posix)
extern "C" {
    fun clock_gettime(_ clockIdentifier: i32, timespec: inout Span<u64>) -> i32
    fun time(_ timeLocation: i64) -> i64
}

/// Canonical clock protocol separating monotonic/wall OS time from deterministic virtual test time.
///
/// Conforming types (`ContinuousClock`, `WallClock`, `MockClock`) monomorphize statically via
/// `some Clock` with zero vtables and zero heap allocations.
pub protocol Clock {
    /// Returns `true` iff this clock is deterministic / manually controlled (`MockClock`).
    static var isDeterministic: bool { get }
    /// Returns the current timestamp in nanoseconds.
    fun nowNanos() -> u64
}

/// Monotonic high-resolution OS clock (`CLOCK_UPTIME_RAW` on Darwin, `CLOCK_MONOTONIC` on Linux).
pub struct ContinuousClock: Clock, Sendable {
    /// Always `false` because `ContinuousClock` reads real monotonic OS uptime.
    pub static var isDeterministic: bool spec { effects no_alloc, no_recursion; ensures result == false } { false }

    /// Monotonic nanosecond timer (`CLOCK_UPTIME_RAW` = 8 on Darwin, `CLOCK_MONOTONIC` = 1 on Linux).
    pub static fun nowNanoseconds() -> u64
    spec { effects io.clock, no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return 0
        }
        var ts = Span<u64>(stack: 2)
        let clockId: i32 = Target.os == .linux ? 1 : 8
        let rc: i32 = switch Target.os {
            case .macOS, .iOS, .linux { clock_gettime(clockId, &ts) }
        }
        if rc != 0 {
            return 0
        }
        (ts[0] *% 1_000_000_000) +% ts[1]
    }

    /// `Clock.nowNanos`: returns the current monotonic nanosecond timestamp.
    pub fun nowNanos() -> u64
    spec { effects io.clock, no_alloc, no_recursion } {
        ContinuousClock.nowNanoseconds()
    }
}

/// Wall-clock Unix epoch time and zero-allocation RFC 9110 HTTP IMF-fixdate formatter.
pub struct WallClock: Clock, Sendable {
    /// Always `false` because `WallClock` reads real POSIX epoch wall time.
    pub static var isDeterministic: bool spec { effects no_alloc, no_recursion; ensures result == false } { false }

    /// Current Unix epoch time in whole seconds (`>= 0` on valid systems).
    pub static fun unixSeconds() -> i64
    spec { effects io.clock, no_alloc, no_recursion } {
        if Target.arch == .wasm32 {
            return 0
        }
        switch Target.os {
            case .macOS, .iOS, .linux { time(0) }
        }
    }

    /// `Clock.nowNanos`: current Unix epoch time scaled to nanoseconds (`0` if unavailable).
    pub fun nowNanos() -> u64
    spec { effects io.clock, no_alloc, no_recursion } {
        let secs: i64 = WallClock.unixSeconds()
        secs > 0 ? ((secs as u64) *% 1_000_000_000) : 0
    }

    private static fun writeTwoDigits(output: inout Span<u8>, at offset: usize, _ value: u32)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 2 <= output.count
    } {
        let clamped: u32 = value % 100
        output[offset] = (48 +% (clamped / 10)) as u8
        output[offset + 1] = (48 +% (clamped % 10)) as u8
    }

    private static fun writeFourDigits(output: inout Span<u8>, at offset: usize, _ value: u32)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 4 <= output.count
    } {
        let clamped: u32 = value % 10_000
        output[offset] = (48 +% (clamped / 1000)) as u8
        output[offset + 1] = (48 +% ((clamped / 100) % 10)) as u8
        output[offset + 2] = (48 +% ((clamped / 10) % 10)) as u8
        output[offset + 3] = (48 +% (clamped % 10)) as u8
    }

    private static fun writeWeekday(output: inout Span<u8>, at offset: usize, _ weekday: u32)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 3 <= output.count
    } {
        let table: Span<u8> = "SunMonTueWedThuFriSat"
        let base: usize = ((weekday % 7) as usize) *% 3
        output[offset] = table[base]
        output[offset + 1] = table[base + 1]
        output[offset + 2] = table[base + 2]
    }

    private static fun writeMonth(output: inout Span<u8>, at offset: usize, _ month: u32)
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && offset + 3 <= output.count
    } {
        let table: Span<u8> = "JanFebMarAprMayJunJulAugSepOctNovDec"
        let index: usize = (month >= 1 && month <= 12) ? ((month -% 1) as usize) : 0
        let base: usize = index *% 3
        output[offset] = table[base]
        output[offset + 1] = table[base + 1]
        output[offset + 2] = table[base + 2]
    }

    /// Formats a Unix timestamp (`seconds >= 0`) into an exact 29-byte RFC 9110 IMF-fixdate:
    /// `"Sun, 06 Nov 1994 08:49:37 GMT"` (Howard Hinnant's civil-from-days algorithm, zero allocation).
    pub static fun formatIMFFixdate(_ seconds: u64, output: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires seconds <= 253_402_300_799 && output.count >= 29
        ensures result == 29
    } {
        let days: u64 = seconds / 86_400
        let remaining = (seconds % 86_400) as u32
        let hour: u32 = remaining / 3_600
        let minute: u32 = (remaining % 3_600) / 60
        let second: u32 = remaining % 60
        let weekday = ((days +% 4) % 7) as u32

        let shiftedDays: u64 = days +% 719_468
        let era: u64 = shiftedDays / 146_097
        let dayOfEra: u64 = shiftedDays -% (era *% 146_097)
        let yearOfEra: u64 = (dayOfEra -% (dayOfEra / 1460) +% (dayOfEra / 36_524) -% (dayOfEra / 146_096)) / 365
        let baseYear: u64 = yearOfEra +% (era *% 400)
        let dayOfYear: u64 = dayOfEra -% ((365 *% yearOfEra) +% (yearOfEra / 4) -% (yearOfEra / 100))
        let shiftedMonth: u64 = ((5 *% dayOfYear) +% 2) / 153
        let day = (dayOfYear -% (((153 *% shiftedMonth) +% 2) / 5) +% 1) as u32
        let month64: u64 = shiftedMonth < 10 ? (shiftedMonth +% 3) : (shiftedMonth -% 9)
        let month = month64 as u32
        let year64: u64 = month <= 2 ? (baseYear +% 1) : baseYear
        let year = year64 as u32

        WallClock.writeWeekday(&output, at: 0, weekday)
        output[3] = 44
        output[4] = 32
        WallClock.writeTwoDigits(&output, at: 5, day)
        output[7] = 32
        WallClock.writeMonth(&output, at: 8, month)
        output[11] = 32
        WallClock.writeFourDigits(&output, at: 12, year)
        output[16] = 32
        WallClock.writeTwoDigits(&output, at: 17, hour)
        output[19] = 58
        WallClock.writeTwoDigits(&output, at: 20, minute)
        output[22] = 58
        WallClock.writeTwoDigits(&output, at: 23, second)
        let suffix: Span<u8> = " GMT"
        for index in 0..4 {
            output[25 + index] = suffix[index]
        }
        29
    }
}

/// Deterministic zero-flake virtual clock conforming to `Clock` for timeout/retry/scheduler testing.
pub struct MockClock: Clock, Sendable {
    /// Current virtual timestamp in nanoseconds (monotonically non-decreasing).
    pub var currentNanos: u64

    /// Always `true` because `MockClock` advances strictly when `advance(nanos:)` is called.
    pub static var isDeterministic: bool spec { effects no_alloc, no_recursion; ensures result == true } { true }

    /// Creates a `MockClock` starting at `startNanos` (default `0`).
    pub init(startNanos: u64 = 0) spec { effects no_alloc, no_recursion; ensures result.currentNanos == startNanos } {
        MockClock(currentNanos: startNanos)
    }

    /// `Clock.nowNanos`: returns the current virtual timestamp in nanoseconds.
    pub fun nowNanos() -> u64 spec { effects no_alloc, no_recursion } {
        let cur: u64 = self.currentNanos
        cur
    }

    /// Advances virtual time by `nanos` with saturating overflow protection.
    pub mutating fun advance(nanos: u64) spec { effects no_alloc, no_recursion } {
        self.currentNanos = self.currentNanos +| nanos
    }

    /// Advances virtual time to `targetNanos` if later than `currentNanos`; never rewinds time.
    pub mutating fun advanceTo(nanos targetNanos: u64) spec { effects no_alloc, no_recursion } {
        if targetNanos > self.currentNanos { self.currentNanos = targetNanos }
    }
}

/// Zero-vtable generic elapsed-time & deadline helpers over `some Clock` (`ContinuousClock`, `WallClock`, `MockClock`).
pub struct ClockOps: Sendable {
    /// Computes saturating elapsed nanoseconds since `startNanos` using any `some Clock`.
    pub static fun elapsedNanos(_ clock: some Clock, since startNanos: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let now: u64 = clock.nowNanos()
        now >= startNanos ? (now -% startNanos) : 0
    }

    /// Returns `true` iff `clock.nowNanos()` has reached or passed `deadlineNanos`.
    pub static fun isExpired(_ clock: some Clock, deadlineNanos: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        clock.nowNanos() >= deadlineNanos
    }
}

/// Nanosecond-precision non-negative duration (`Equatable`, `Comparable`, `Hashable`, `TextOutputStreamable`)
/// with zero-allocation human-readable formatting (`ns` / `us` / `ms` / `s`) and inline SSO `toHumanString()`.
pub struct Duration: Equatable, Comparable, Hashable, TextOutputStreamable, Sendable {
    /// Total duration length in nanoseconds.
    pub let nanoseconds: u64

    /// Constructs a `Duration` from nanoseconds.
    pub static fun nanoseconds(_ ns: u64) -> Duration spec { effects no_alloc, no_recursion } { Duration(nanoseconds: ns) }
    /// Constructs a `Duration` from microseconds (saturating multiplication).
    pub static fun microseconds(_ us: u64) -> Duration spec { effects no_alloc, no_recursion } { Duration(nanoseconds: us *| 1_000) }
    /// Constructs a `Duration` from milliseconds (saturating multiplication).
    pub static fun milliseconds(_ ms: u64) -> Duration spec { effects no_alloc, no_recursion } { Duration(nanoseconds: ms *| 1_000_000) }
    /// Constructs a `Duration` from whole seconds (saturating multiplication).
    pub static fun seconds(_ s: u64) -> Duration spec { effects no_alloc, no_recursion } { Duration(nanoseconds: s *| 1_000_000_000) }

    /// Strict duration ordering (`a < b`, derived `<=`, `>`, `>=`).
    pub operator fun <(self, _ other: Duration) -> bool spec { effects no_alloc, no_recursion } {
        self.nanoseconds < other.nanoseconds
    }

    private static fun writeScaled2(to stream: inout some TextOutputStream, ns: u64, unitDiv: u64, suffix: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires unitDiv >= 100 } {
        let step: u64 = unitDiv / 100
        let scaled: u64 = (ns +% (step >> 1)) / step
        let whole: u64 = scaled / 100
        let frac: u64 = scaled % 100
        var dec = Span<u8>(stack: 3)
        dec[0] = '.'
        dec[1] = '0' +% ((frac / 10) as u8)
        dec[2] = '0' +% ((frac % 10) as u8)
        TextStreamFmt.writeU64(to: &stream, whole)
            && TextStreamFmt.writeText(to: &stream, dec)
            && TextStreamFmt.writeText(to: &stream, suffix)
    }

    /// Streams a compact human-readable duration (`"420 ns"`, `"12.50 us"`, `"1.25 ms"`, `"2.50 s"`) into `stream` (`no_alloc`).
    pub fun writeHuman(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let ns: u64 = self.nanoseconds
        if ns < 1_000 {
            return TextStreamFmt.writeU64(to: &stream, ns) && TextStreamFmt.writeText(to: &stream, b" ns")
        }
        if ns < 1_000_000 {
            return Duration.writeScaled2(to: &stream, ns: ns, unitDiv: 1_000, suffix: b" us")
        }
        if ns < 1_000_000_000 {
            return Duration.writeScaled2(to: &stream, ns: ns, unitDiv: 1_000_000, suffix: b" ms")
        }
        Duration.writeScaled2(to: &stream, ns: ns, unitDiv: 1_000_000_000, suffix: b" s")
    }

    /// `TextOutputStreamable`: delegates to `writeHuman(to:)`.
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        self.writeHuman(to: &stream)
    }

    /// Formats this duration as a human-readable `String` (inline SSO `capacity == 16` for typical values, `0` heap allocs!).
    pub fun toHumanString() -> String {
        var s = String()
        _ = self.writeHuman(to: &s)
        s
    }

    /// Formats this duration as a human-readable `String` (alias for `toHumanString()`).
    pub fun toString() -> String { self.toHumanString() }
}

test "WallClock.formatIMFFixdate, ContinuousClock, MockClock & ClockOps work uniformly over some Clock" {
    var epochBuffer = Span<u8>(stack: 32)
    let epochLength: usize = WallClock.formatIMFFixdate(0, &epochBuffer)
    let expectedEpoch: Span<u8> = "Thu, 01 Jan 1970 00:00:00 GMT"
    var epochMatches: bool = epochLength == 29
    for index in 0..29 {
        if epochBuffer[index] != expectedEpoch[index] { epochMatches = false }
    }

    var sampleBuffer = Span<u8>(stack: 32)
    let sampleLength: usize = WallClock.formatIMFFixdate(784_111_777, &sampleBuffer)
    let expectedSample: Span<u8> = "Sun, 06 Nov 1994 08:49:37 GMT"
    var sampleMatches: bool = sampleLength == 29
    for index in 0..29 {
        if sampleBuffer[index] != expectedSample[index] { sampleMatches = false }
    }

    let cc = ContinuousClock()
    let wc = WallClock()
    let t0: u64 = cc.nowNanos()
    let t1: u64 = cc.nowNanos()
    var mc = MockClock(startNanos: 1_000)
    expect(!ClockOps.isExpired(mc, deadlineNanos: 1_500))
    mc.advance(nanos: 600)
    expect(ClockOps.elapsedNanos(mc, since: 1_000) == 600 && ClockOps.isExpired(mc, deadlineNanos: 1_500))
    expect(ClockOps.elapsedNanos(cc, since: t0) <= (cc.nowNanos() -% t0))
    expect(ClockOps.elapsedNanos(wc, since: 0) >= 0 && !ClockOps.isExpired(cc, deadlineNanos: 0xFFFF_FFFF_FFFF_FFFF))
    expect(epochMatches && sampleMatches && t1 >= t0 && MockClock.isDeterministic && !ContinuousClock.isDeterministic)
}
