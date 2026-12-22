/// Soundness gap challenge: `c ? (x +% 1) : (x +% 50)` returns up to `60` when `c == false`, violating `result <= 15`!
/// Currently returns `rc=0` because `SpecEval.evalInterval` does not yet join ternary expression arms.
proven mod fixtures.verify.xfail_gaps.gap_ternary_false_arm

pub fun badTernary(x: u64, c: bool) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 15
} {
    c ? (x +% 1) : (x +% 50)
}
