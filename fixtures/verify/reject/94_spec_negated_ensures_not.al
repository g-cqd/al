/// Soundness gap: `ensures !(result <= 11)` is unconditionally FALSE for `x <= 10; x +% 1`, yet unary `!` at top of `ensures` is skipped (`rc=0`).
proven mod fixtures.verify.xfail_gaps.gap_negated_ensures_not

pub fun badNot(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures !(result <= 11)
} {
    x +% 1
}
