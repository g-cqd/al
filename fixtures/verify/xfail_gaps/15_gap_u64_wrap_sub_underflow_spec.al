/// Soundness gap: `x: u64` with `x <= 10` wraps under `x -% 5` at `x = 0` to `u64.max - 4 > 10`!
/// Currently passes (`rc=0`) because `SpecEval` computes signed `[0 - 5, 10 - 5] = [-5, 5] <= 10` instead of unsigned wrap!
proven mod fixtures.verify.xfail_gaps.gap_u64_wrap_sub_underflow_spec

pub fun badWrapSub(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 10
} {
    x -% 5
}
