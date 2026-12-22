/// Soundness gap: classic `abs(i64.min) == i64.min < 0` overflow bug (`0 -% i64.min == i64.min`)!
/// Currently passes (`rc=0`) because ternary arm join & two's-complement negation wrap are not yet modeled.
proven mod fixtures.verify.xfail_gaps.gap_i64_min_abs_overflow

pub fun badAbs(x: i64) -> i64
spec {
    effects no_alloc, no_recursion
    ensures result >= 0
} {
    x < 0 ? (0 -% x) : x
}
