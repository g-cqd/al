/// Strongly-typed expectation helpers (`Expect`) and Swift-Testing-inspired event counters (`Confirmation`).
mod al.std.testing.expect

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
            idx = idx + 1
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
            idx = idx + 1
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
            idx = idx + 1
        }
        false
    }
}

/// Deterministic event confirmation counter inspired by Swift Testing's `Confirmation`.
///
/// Tracks how many times an expected callback or event fired during a test and verifies exact or
/// lower-bound satisfaction without sleeps or heap allocations.
pub struct Confirmation {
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

    /// Returns `true` iff `actualCount == expectedCount`.
    pub fun isSatisfied() -> bool
    spec {
        ensures result == (self.actualCount == self.expectedCount)
    } {
        self.actualCount == self.expectedCount
    }

    /// Returns `true` iff at least `expectedCount` events were recorded.
    pub fun isSatisfiedAtLeast() -> bool
    spec {
        ensures result == (self.actualCount >= self.expectedCount)
    } {
        self.actualCount >= self.expectedCount
    }

    /// Returns how many more confirmations are still required (`0` once satisfied or exceeded).
    pub fun remaining() -> u64
    spec {
        ensures (self.actualCount >= self.expectedCount) ==> (result == 0)
        ensures (self.actualCount < self.expectedCount) ==> (result == self.expectedCount - self.actualCount)
    } {
        self.actualCount >= self.expectedCount ? 0 : (self.expectedCount - self.actualCount)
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

    test "Expect byte span helpers verify equality, prefix, and membership" {
        var left: Span<u8> = Span<u8>(stack: 4)
        var right: Span<u8> = Span<u8>(stack: 4)
        var pref: Span<u8> = Span<u8>(stack: 2)
        left[0] = 72
        left[1] = 84
        left[2] = 84
        left[3] = 80
        right[0] = 72
        right[1] = 84
        right[2] = 84
        right[3] = 80
        pref[0] = 72
        pref[1] = 84
        expect(Expect.equalBytes(left, right))
        expect(Expect.hasPrefix(left, pref))
        expect(Expect.containsByte(left, 80))
        expect(!Expect.containsByte(left, 90))
        right[3] = 81
        expect(!Expect.equalBytes(left, right))
    }

    test "Confirmation tracks exact counts and remaining events" {
        var conf: Confirmation = Confirmation(expectedCount: 3)
        expect(conf.remaining() == 3)
        expect(!conf.isSatisfied())
        let _c1: u64 = conf.confirm()
        let _c2: u64 = conf.confirmCount(count: 2)
        expect(conf.actualCount == 3)
        expect(conf.isSatisfied())
        expect(conf.isSatisfiedAtLeast())
        expect(conf.remaining() == 0)
    }
}
