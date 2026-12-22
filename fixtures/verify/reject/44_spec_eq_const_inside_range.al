/// Negative fixture: `result` ranges over `[1, 11]`, so `ensures result == 5` is false for `x != 4`.
proven mod fixtures.verify.reject.spec_eq_const_inside_range

pub fun badEq(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result == 5
} {
    x +% 1
}
