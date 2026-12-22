/// Soundness gap challenge: `x: u8` with `x == 255` wraps to `0` under `x +% 1`, so `result >= x` is FALSE (`0 < 255`)!
/// Currently returns `rc=0` because `SpecVerifier` evaluates `x +% 1` in 64-bit signed arithmetic without narrowing to `u8` modular width,
/// and does not check relational `result >= x` when rhs is a parameter.
proven mod fixtures.verify.xfail_gaps.gap_u8_wraparound_in_spec

pub fun wrapU8(x: u8) -> u8
spec {
    effects no_alloc, no_recursion
    requires x <= 255
    ensures result >= x
} {
    x +% 1
}
