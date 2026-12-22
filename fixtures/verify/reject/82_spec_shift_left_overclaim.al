/// Soundness gap challenge: `x << 2` for `x = 15` is `60`, violating `ensures result <= 10`!
/// Currently returns `rc=0` because `SpecEval.evalInterval` does not yet evaluate `<<` (`ub=7` -> silent pass).
proven mod fixtures.verify.xfail_gaps.gap_shift_left_overclaim

pub fun badShift(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 15
    ensures result <= 10
} {
    x << 2
}
