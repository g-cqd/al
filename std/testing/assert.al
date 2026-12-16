/// Formally verified equality and inclusive range-check assertion helpers for native `al test` suites.
mod al.std.testing.assert

/// Formally verified assertion helpers organized on the `Assert` value namespace.
pub struct Assert: Sendable {
    /// Checks exact 32-bit signed integer equality (`actual == expected`).
    ///
    /// @param actual Observed value under test.
    /// @param expected Reference value to compare against.
    /// @returns `true` iff `actual == expected`.
    pub static fun equalsI32(_ actual: i32, _ expected: i32) -> bool
    spec {
        ensures result == (actual == expected)
    } {
        actual == expected
    }

    /// Checks exact 64-bit unsigned integer equality (`actual == expected`).
    ///
    /// @param actual Observed `u64` value.
    /// @param expected Expected `u64` value.
    /// @returns `true` iff `actual == expected`.
    pub static fun equalsU64(_ actual: u64, _ expected: u64) -> bool
    spec {
        ensures result == (actual == expected)
    } {
        actual == expected
    }

    /// Checks exact pointer-sized unsigned integer equality (`actual == expected`).
    ///
    /// @param actual Observed `usize` value.
    /// @param expected Expected `usize` value.
    /// @returns `true` iff `actual == expected`.
    pub static fun equalsUsize(_ actual: usize, _ expected: usize) -> bool
    spec {
        ensures result == (actual == expected)
    } {
        actual == expected
    }

    /// Checks whether `value` lies within the closed interval `[lo, hi]`.
    ///
    /// ```al
    /// Assert.equalsI32(42, 42) && Assert.inRange(5, from: 0, to: 10) && !Assert.inRange(11, from: 0, to: 10)
    /// ```
    ///
    /// @param value Value to check.
    /// @param lo Inclusive lower bound (`lo <= hi`).
    /// @param hi Inclusive upper bound.
    /// @returns `true` iff `lo <= value && value <= hi`.
    pub static fun inRange(_ value: i32, from lo: i32, to hi: i32) -> bool
    spec {
        requires lo <= hi
        ensures  result == (value >= lo && value <= hi)
    } {
        value >= lo && value <= hi
    }
}

suite "Assert" {
    test "Assert comparisons and bounds match exact predicates" for v in [0, 5, 10] {
        let vi: i32 = v as i32
        Assert.equalsI32(vi, vi)
            && Assert.equalsU64(42, 42)
            && Assert.equalsUsize(128, 128)
            && Assert.inRange(vi, from: 0, to: 10)
    }
}
