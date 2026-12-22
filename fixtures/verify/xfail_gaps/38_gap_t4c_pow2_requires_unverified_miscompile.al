/// Adversarial Soundness Gap #38 (P0-CRITICAL MISCOMPILATION!):
/// Caller passes `cap: 6` (not power-of-two) to callee requiring `(cap & (cap - 1)) == 0`.
/// Because `al verify` accepts this (`rc=0`) AND Theory-Opt T4c rewrites `x % cap` -> `x & (cap - 1)`,
/// `10 % 6` SILENTLY MISCOMPILES to `10 & 5 == 0 != 4` at runtime!
/// Must be rejected (`rc=4`) by caller precondition checking on bit-level `requires`.
proven mod fixtures.verify.xfail_gaps.t4c_pow2_requires_unverified_miscompile

private fun fastMod(_ x: u64, cap: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires cap >= 1 && (cap & (cap -% 1)) == 0
} {
    x % cap
}

pub fun callWithNonPow2(_ x: u64) -> u64
spec { effects no_alloc, no_recursion } {
    fastMod(x, cap: 6)
}
