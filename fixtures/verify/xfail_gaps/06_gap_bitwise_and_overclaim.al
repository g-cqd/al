/// Soundness gap challenge: `x & 7` for `x = 7` is `7`, violating `ensures result <= 3`!
/// Currently returns `rc=0` because `SpecEval.evalInterval` does not yet bound `&` / returns unknown (`ub=7` -> silent pass).
proven mod fixtures.verify.xfail_gaps.gap_bitwise_and_overclaim

pub fun badBitAnd(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 255
    ensures result <= 3
} {
    x & 7
}
