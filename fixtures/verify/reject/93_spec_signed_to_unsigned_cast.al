/// Soundness gap: `(-1 as u64) == u64.max > 10`, yet `x in [-5, 5]; x as u64; ensures result <= 10` passes (`rc=0`)!
proven mod fixtures.verify.xfail_gaps.gap_signed_to_unsigned_cast

pub fun negToUnsigned(x: i64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x >= -5 && x <= 5
    ensures result <= 10
} {
    x as u64
}
