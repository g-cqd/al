/// Soundness gap challenge: function declares `effects no_recursion` yet calls itself directly (`rec(n -% 1)`).
proven mod fixtures.verify.xfail_gaps.gap_no_recursion_direct

pub fun rec(n: u64) -> u64
spec {
    effects no_alloc, no_recursion
} {
    n == 0 ? 0 : rec(n -% 1)
}
