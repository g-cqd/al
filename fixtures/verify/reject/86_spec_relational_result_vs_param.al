/// Soundness gap challenge: `ensures result > x` on identity function `x` is FALSE for every `x`, yet non-constant RHS parameter in `ensures` is skipped (`rc=0`).
proven mod fixtures.verify.xfail_gaps.gap_relational_result_vs_param

pub fun identityLiar(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result > x
} {
    x
}
