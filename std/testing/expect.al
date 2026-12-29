/// Strongly-typed expectation helpers (`Expect`) and Swift-Testing-inspired event counters (`Confirmation`).
///
/// ```al
/// expect(Expect.nearF64(3.14159, 3.1416, tolerance: 0.001))
/// expect(Expect.inRangeI64(42, from: 0, to: 100))
/// ```
proven mod al.std.testing.expect

use al.std.text.string
use al.std.text.text_stream

/// Zero-allocation expectation predicates for floating-point tolerances, spans, and verified integer bounds.
pub struct Expect: Sendable {
    /// Returns `true` iff `actual` and `expected` are both non-NaN and `|actual - expected| <= tolerance`.
    ///
    /// @param actual Observed `f64` value.
    /// @param expected Target `f64` value.
    /// @param tolerance Non-negative maximum absolute difference.
    /// @returns `true` when within tolerance and neither operand is NaN.
    pub static fun nearF64(_ actual: f64, _ expected: f64, tolerance: f64) -> bool {
        if tolerance < 0.0 {
            return false
        }
        if actual != actual || expected != expected {
            return false
        }
        let diff: f64 = actual >= expected ? (actual - expected) : (expected - actual)
        diff <= tolerance
    }

    /// Returns `true` iff `actual` and `expected` are both non-NaN and `|actual - expected| <= tolerance`.
    pub static fun nearF32(_ actual: f32, _ expected: f32, tolerance: f32) -> bool {
        if tolerance < 0.0 {
            return false
        }
        if actual != actual || expected != expected {
            return false
        }
        let diff: f32 = actual >= expected ? (actual - expected) : (expected - actual)
        diff <= tolerance
    }

    /// Checks whether `value` lies within the closed 64-bit interval `[lo, hi]`.
    pub static fun inRangeI64(_ value: i64, from lo: i64, to hi: i64) -> bool
    spec {
        requires lo <= hi
        ensures result == (value >= lo && value <= hi)
    } {
        value >= lo && value <= hi
    }

    /// Checks whether an unsigned `value` lies within `[lo, hi]`.
    pub static fun inRangeU64(_ value: u64, from lo: u64, to hi: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lo <= hi
        ensures result == (value >= lo && value <= hi)
    } {
        value >= lo && value <= hi
    }

    /// Returns `true` iff every byte in `data` is `0`.
    pub static fun allZero(_ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var idx: usize = 0
        while idx < data.count limit 65536 {
            if data[idx] != 0 {
                return false
            }
            idx +%= 1
        }
        true
    }

    /// Returns `true` iff `data` ends with all bytes of `suffix`.
    pub static fun hasSuffix(_ data: Span<u8>, _ suffix: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if suffix.count > data.count {
            return false
        }
        let start: usize = data.count -% suffix.count
        var idx: usize = 0
        while idx < suffix.count limit 65536 {
            if data[start +% idx] != suffix[idx] {
                return false
            }
            idx +%= 1
        }
        true
    }

    /// Returns `true` iff `left` and `right` have identical `u64` lengths and values.
    pub static fun equalU64(_ left: Span<u64>, _ right: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion } {
        if left.count != right.count {
            return false
        }
        var idx: usize = 0
        while idx < left.count limit 65536 {
            if left[idx] != right[idx] {
                return false
            }
            idx +%= 1
        }
        true
    }

    /// Returns `true` iff `left` and `right` have identical lengths and identical bytes at every index.
    pub static fun equalBytes(_ left: Span<u8>, _ right: Span<u8>) -> bool {
        if left.count != right.count {
            return false
        }
        var idx: usize = 0
        while idx < left.count limit 65536 {
            if left[idx] != right[idx] {
                return false
            }
            idx += 1
        }
        true
    }

    /// Returns `true` iff `data` starts with all bytes of `prefix`.
    pub static fun hasPrefix(_ data: Span<u8>, _ prefix: Span<u8>) -> bool {
        if prefix.count > data.count {
            return false
        }
        var idx: usize = 0
        while idx < prefix.count limit 65536 {
            if data[idx] != prefix[idx] {
                return false
            }
            idx += 1
        }
        true
    }

    /// Returns `true` iff `needle` appears at least once in `data`.
    pub static fun containsByte(_ data: Span<u8>, _ needle: u8) -> bool {
        var idx: usize = 0
        while idx < data.count limit 65536 {
            if data[idx] == needle {
                return true
            }
            idx += 1
        }
        false
    }

    private static fun writeQuotedBytes(to out: inout some TextOutputStream, _ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard out.write(text: b"\"") else { return false }
        var esc = Span<u8>(stack: 4)
        esc[0] = '\\'
        esc[1] = 'x'
        var seg: usize = 0
        for i in 0..data.count {
            let b: u8 = data[i]
            if b < 0x20 || b >= 0x7F || b == '"' || b == '\\' {
                if i > seg { guard out.write(text: data[seg..i]) else { return false } }
                let hi: u8 = (b >> 4) & 0x0F
                let lo: u8 = b & 0x0F
                esc[2] = hi < 10 ? ('0' +% hi) : ('a' +% (hi -% 10))
                esc[3] = lo < 10 ? ('0' +% lo) : ('a' +% (lo -% 10))
                guard out.write(text: esc) else { return false }
                seg = i +% 1
            }
        }
        if seg < data.count { guard out.write(text: data[seg..data.count]) else { return false } }
        out.write(text: b"\"")
    }

    /// Streams `"expected <expected>, got <actual>"` for `i64` into any `TextOutputStream` (`0`-alloc on `TextSpanSink`, works on `String`).
    pub static fun writeExpectedActualI64(to out: inout some TextOutputStream, expected: i64, got actual: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        var eb = Span<u8>(stack: 24)
        var ab = Span<u8>(stack: 24)
        let en: usize = TextFormatBuf.formatI64(expected, into: &eb)
        let an: usize = TextFormatBuf.formatI64(actual, into: &ab)
        out.write(text: b"expected ") && out.write(text: eb[0..en]) && out.write(text: b", got ") && out.write(text: ab[0..an])
    }

    /// Streams `"expected <expected>, got <actual>"` for `u64` into any `TextOutputStream` (`0`-alloc on `TextSpanSink`, works on `String`).
    pub static fun writeExpectedActualU64(to out: inout some TextOutputStream, expected: u64, got actual: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        var eb = Span<u8>(stack: 24)
        var ab = Span<u8>(stack: 24)
        let en: usize = TextFormatBuf.formatU64(expected, into: &eb)
        let an: usize = TextFormatBuf.formatU64(actual, into: &ab)
        out.write(text: b"expected ") && out.write(text: eb[0..en]) && out.write(text: b", got ") && out.write(text: ab[0..an])
    }

    /// Streams `"expected \"<expected>\", got \"<actual>\""` into any `TextOutputStream` (hex-escaping control/quote bytes).
    pub static fun writeExpectedActualBytes(to out: inout some TextOutputStream, expected: Span<u8>, got actual: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        out.write(text: b"expected ")
            && Expect.writeQuotedBytes(to: &out, expected)
            && out.write(text: b", got ")
            && Expect.writeQuotedBytes(to: &out, actual)
    }
}

/// Deterministic event confirmation counter inspired by Swift Testing's `Confirmation`.
///
/// Tracks how many times an expected callback or event fired during a test and verifies exact or
/// lower-bound satisfaction without sleeps or heap allocations.
pub struct Confirmation: TextOutputStreamable {
    /// Expected number of event confirmations required for satisfaction.
    pub let expectedCount: u64
    /// Actual number of confirmations recorded so far.
    pub var actualCount: u64

    /// Creates a new confirmation expecting `expectedCount` invocations.
    pub init(expectedCount: u64)
    spec {
        ensures result.expectedCount == expectedCount
        ensures result.actualCount == 0
    } {
        Confirmation(expectedCount: expectedCount, actualCount: 0)
    }

    /// Records a single event occurrence (saturating at `u64` maximum).
    pub mutating fun confirm() -> u64 {
        self.actualCount = self.actualCount +| 1
        self.actualCount
    }

    /// Records `count` event occurrences (saturating at `u64` maximum).
    pub mutating fun confirmCount(count: u64) -> u64 {
        self.actualCount = self.actualCount +| count
        self.actualCount
    }

    /// Returns `true` iff `actualCount == expectedCount` (computed property).
    pub var satisfied: bool { self.actualCount == self.expectedCount }

    /// Remaining confirmations still required (`0` once satisfied, computed property).
    pub var pending: u64 {
        self.actualCount >= self.expectedCount ? 0 : (self.expectedCount -% self.actualCount)
    }

    /// Returns `true` iff `actualCount == expectedCount`.
    pub var isSatisfied: bool spec {
        ensures result == (self.actualCount == self.expectedCount)
    } {
        self.actualCount == self.expectedCount
    }

    /// Returns `true` iff at least `expectedCount` events were recorded.
    pub var isSatisfiedAtLeast: bool spec {
        ensures result == (self.actualCount >= self.expectedCount)
    } {
        self.actualCount >= self.expectedCount
    }

    /// Returns how many more confirmations are still required (`0` once satisfied or exceeded).
    pub var remaining: u64 spec {
        ensures (self.actualCount >= self.expectedCount) ==> (result == 0)
        ensures (self.actualCount < self.expectedCount) ==> (result == self.expectedCount - self.actualCount)
    } {
        self.actualCount >= self.expectedCount ? 0 : (self.expectedCount - self.actualCount)
    }

    /// `TextOutputStreamable`: formats `"Confirmation(<actual>/<expected>)"` straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var ab = Span<u8>(stack: 24)
        var eb = Span<u8>(stack: 24)
        let an: usize = TextFormatBuf.formatU64(self.actualCount, into: &ab)
        let en: usize = TextFormatBuf.formatU64(self.expectedCount, into: &eb)
        out.write(text: b"Confirmation(") && out.write(text: ab[0..an]) && out.write(text: b"/") && out.write(text: eb[0..en]) && out.write(text: b")")
    }

    /// Formats `"Confirmation(<actual>/<expected>)"` into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

suite "Expect & Confirmation" {
    test "Expect float tolerance handles exact, near, outside, and negative tolerance" {
        expect(Expect.nearF64(3.14159, 3.1416, tolerance: 0.001))
        expect(!Expect.nearF64(3.14159, 3.2, tolerance: 0.001))
        expect(!Expect.nearF64(1.0, 1.0, tolerance: -0.01))
        expect(Expect.nearF32(1.5, 1.5001, tolerance: 0.001))
        expect(Expect.inRangeI64(42, from: 0, to: 100))
        expect(!Expect.inRangeI64(-1, from: 0, to: 100))
    }

    test "Expect byte span helpers verify equality, prefix, suffix, allZero, u64 spans, and membership" {
        let left: Span<u8> = "HTTP"
        let right: Span<u8> = "HTTP"
        let diff: Span<u8> = "HTTQ"
        let zeros: Span<u8> = [0, 0, 0, 0]
        let a64: Span<u64> = [1, 2, 3]
        let b64: Span<u64> = [1, 2, 3]
        expect(Expect.equalBytes(left, right))
        expect(!Expect.equalBytes(left, diff))
        expect(Expect.hasPrefix(left, "HT"))
        expect(Expect.hasSuffix(left, "TP"))
        expect(!Expect.hasSuffix(left, "TQ"))
        expect(Expect.allZero(zeros))
        expect(!Expect.allZero(left))
        expect(Expect.equalU64(a64, b64))
        expect(Expect.inRangeU64(50, from: 0, to: 100))
        expect(!Expect.inRangeU64(101, from: 0, to: 100))
        expect(Expect.containsByte(left, 80))
        expect(!Expect.containsByte(left, 90))
    }

    test "Confirmation tracks exact counts, computed properties, and remaining events" {
        var conf = Confirmation(expectedCount: 3)
        expect(conf.remaining == 3 && conf.pending == 3)
        expect(!conf.isSatisfied && !conf.satisfied)
        let _c1: u64 = conf.confirm()
        let _c2: u64 = conf.confirmCount(count: 2)
        expect(conf.actualCount == 3)
        expect(conf.isSatisfied && conf.satisfied)
        expect(conf.isSatisfiedAtLeast)
        expect(conf.remaining == 0 && conf.pending == 0)
    }
}
