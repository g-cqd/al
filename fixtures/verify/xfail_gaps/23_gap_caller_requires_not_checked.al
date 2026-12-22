/// Soundness gap: caller invokes `needsSmall(x: 999)` directly violating callee's `requires x <= 10`!
/// `SpecVerifier` checks callee bodies but does not yet check call-site `requires` obligations.
proven mod fixtures.verify.xfail_gaps.gap_caller_requires_not_checked

pub fun needsSmall(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 11
} {
    x +% 1
}

pub fun badCaller() -> u64 {
    needsSmall(x: 999)
}
