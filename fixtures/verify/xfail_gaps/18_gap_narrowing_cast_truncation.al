/// Soundness gap: `(256 as u8) == 0 < 100`, yet `x in [256, 300]; x as u8; ensures result >= 100` passes (`rc=0`)
/// because `as u8` truncation is not modeled in `SpecEval`.
proven mod fixtures.verify.xfail_gaps.gap_narrowing_cast_truncation

pub fun truncCast(x: u64) -> u8
spec {
    effects no_alloc, no_recursion
    requires x >= 256 && x <= 300
    ensures result >= 100
} {
    x as u8
}
