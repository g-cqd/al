/// Soundness gap: `x / y` with `requires x <= 100 && y <= 10` allows `y == 0` (division by zero trap in `proven mod`)!
proven mod fixtures.verify.xfail_gaps.gap_div_by_zero_unproven

pub fun divZero(x: u64, y: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 100 && y <= 10
    ensures result <= 100
} {
    x / y
}
