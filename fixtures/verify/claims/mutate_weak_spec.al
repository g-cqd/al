/// Claim fixture (MutDafny `al mutate`): weak postcondition `ensures result <= 1000` on a
/// bounded branch (`x <= 5 ? x +% 1 : x +% 2`, `requires x <= 10`) allows mutating the body
/// comparison (`<=` -> `>=`) to survive formal verification (`killed < total`), proving
/// `al mutate` exposes genuinely under-specified proofs even with sound wraparound checking.
proven mod fixtures.verify.claims.mutate_weak_spec

pub fun weakSpec(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 1000
} {
    x <= 5 ? (x +% 1) : (x +% 2)
}
