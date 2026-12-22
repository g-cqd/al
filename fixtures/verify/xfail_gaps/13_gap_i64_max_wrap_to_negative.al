/// Soundness gap: `x: i64` with `requires x >= 0` includes `i64.max`; `x +% 1` wraps to `i64.min < 0`!
/// Currently passes (`rc=0`) because `ub=2` ignores two's-complement wrap-around on `+%`.
proven mod fixtures.verify.xfail_gaps.gap_i64_max_wrap_to_negative

pub fun wrapI64Max(x: i64) -> i64
spec {
    effects no_alloc, no_recursion
    requires x >= 0
    ensures result >= 0
} {
    x +% 1
}
