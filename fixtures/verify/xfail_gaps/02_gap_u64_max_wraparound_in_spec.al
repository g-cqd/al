/// Soundness gap challenge: `x: u64` with `x == u64.max` satisfies `x >= 100`, yet `x +% 1 == 0 < 100`!
/// Currently returns `rc=0` because `x` has unbounded upper bound (`ub=2`) and `x +% 1` does not model wrap-around to `0`.
proven mod fixtures.verify.xfail_gaps.gap_u64_max_wraparound_in_spec

pub fun wrapU64Max(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x >= 100
    ensures result >= 100
} {
    x +% 1
}
