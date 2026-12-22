/// Soundness gap challenge: `result <= 5 || result >= 99` fails at `x = 6` (`result = 7`), yet `||` in `ensures` is currently unmodelled (`rc=0`).
proven mod fixtures.verify.xfail_gaps.gap_disjunction_both_false

pub fun badOr(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 5 || result >= 99
} {
    x +% 1
}
