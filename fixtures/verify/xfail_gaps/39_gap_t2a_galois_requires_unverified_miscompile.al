/// Adversarial Soundness Gap #39 (P0-CRITICAL MISCOMPILATION!):
/// Caller passes `(25, m: 10)` violating callee's Galois `requires x < 2 * m` (`25 < 20` is FALSE).
/// Because `al verify` accepts this (`rc=0`) AND Theory-Opt T2a rewrites `x % m` -> `x >= m ? x - m : x`,
/// `25 % 10` SILENTLY MISCOMPILES to `25 - 10 == 15 != 5` at runtime!
/// Must be rejected (`rc=4`) by caller precondition checking on relational `requires`.
proven mod fixtures.verify.xfail_gaps.t2a_galois_requires_unverified_miscompile

private fun galoisMod(_ x: u64, m: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires m >= 1 && x < 2 * m
} {
    x % m
}

pub fun callGaloisViolated() -> u64
spec { effects no_alloc, no_recursion } {
    galoisMod(25, m: 10)
}
