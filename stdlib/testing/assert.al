mod al.std.testing.assert

/// Checks that `actual == expected` for 32-bit signed integers.
pub fun assert_eq_i32(_ actual: i32, _ expected: i32) -> bool
spec {
    ensures result == (actual == expected)
} {
    actual == expected
}

/// Checks that `actual == expected` for 64-bit unsigned integers.
pub fun assert_eq_u64(_ actual: u64, _ expected: u64) -> bool
spec {
    ensures result == (actual == expected)
} {
    actual == expected
}

/// Checks that `actual == expected` for pointer-sized `usize` values.
pub fun assert_eq_usize(_ actual: usize, _ expected: usize) -> bool
spec {
    ensures result == (actual == expected)
} {
    actual == expected
}

/// Checks that `value` lies within the inclusive interval `[low, high]`.
pub fun assert_in_range(_ value: i32, low: i32, high: i32) -> bool
spec {
    requires low <= high
    ensures  result == (value >= low && value <= high)
} {
    value >= low && value <= high
}

test "testing assertion helpers match exact comparisons" {
    assert_eq_i32(42, 42)
        && !assert_eq_i32(41, 42)
        && assert_eq_u64(0xCAFEBABE, 0xCAFEBABE)
        && assert_in_range(50, low: 0, high: 100)
        && !assert_in_range(101, low: 0, high: 100)
}
