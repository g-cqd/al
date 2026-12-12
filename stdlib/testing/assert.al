/// Formally verified equality and inclusive range-check assertion helpers for native `al test` suites.
mod al.std.testing.assert

/// Formally verified assertion helpers organized on the `Assert` value namespace.
pub struct Assert {
    /// Checks exact 32-bit signed integer equality (`actual == expected`).
    ///
    /// @param actual Observed value under test.
    /// @param expected Reference value to compare against.
    /// @returns `true` iff `actual == expected`.
    pub fun eq_i32(_ actual: i32, _ expected: i32) -> bool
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
    pub fun eq_u64(_ actual: u64, _ expected: u64) -> bool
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
    pub fun eq_usize(_ actual: usize, _ expected: usize) -> bool
    spec {
        ensures result == (actual == expected)
    } {
        actual == expected
    }

    /// Checks whether `value` lies within the closed interval `[lo, hi]`.
    ///
    /// @param value Value to check.
    /// @param lo Inclusive lower bound (`lo <= hi`).
    /// @param hi Inclusive upper bound.
    /// @returns `true` iff `lo <= value && value <= hi`.
    pub fun in_range(_ value: i32, from lo: i32, to hi: i32) -> bool
    spec {
        requires lo <= hi
        ensures  result == (value >= lo && value <= hi)
    } {
        value >= lo && value <= hi
    }
}

suite "Assert" {
    test "Assert comparisons and bounds match exact predicates" for v in [0, 5, 10] {
        Assert.eq_i32(v, v)
            && Assert.eq_u64(42, 42)
            && Assert.eq_usize(128, 128)
            && Assert.in_range(v, from: 0, to: 10)
    }
}
