/// Soundness gap challenge: `f` calls unverified helper `unknownVal(x)` returning `x *% 3 +% 999` and claims `ensures result <= 10`!
/// Currently returns `rc=0` because `SpecVerifier` silently skips checking `ensures` when `evalBodyReturn` returns `2` (unknown/call).
proven mod fixtures.verify.xfail_gaps.gap_unverified_callee_return

private fun unknownVal(x: u64) -> u64 {
    x *% 3 +% 999
}

pub fun liarViaCall(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 10
} {
    unknownVal(x)
}
