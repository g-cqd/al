/// Negative fixture: `x - 5` for `x in [0, 10]` reaches `-5`, violating `result >= 0`.
proven mod fixtures.verify.reject.spec_checked_sub_goes_negative

pub fun subNegative(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result >= 0 && result <= 5
} {
    x - 5
}
