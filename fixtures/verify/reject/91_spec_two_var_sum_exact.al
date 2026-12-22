/// Soundness gap (subtle!): `a <= 10 && b <= 10` -> `a +% b` reaches `20`, violating `result <= 15`!
/// Currently passes (`rc=0`) because combining two non-constant intervals sets `bit 4` (`inexact`), which causes
/// `decideUnprovedBound` to skip refutation (`if (lv[2] & 4) == 0`) — even though `a` and `b` are independent!
proven mod fixtures.verify.xfail_gaps.gap_two_var_sum_inexact_skip

pub fun twoParamsSum(a: u64, b: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires a <= 10 && b <= 10
    ensures result <= 15
} {
    a +% b
}
