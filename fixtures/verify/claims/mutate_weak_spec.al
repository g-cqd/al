/// Claim fixture (MutDafny `al mutate`): weak postcondition `ensures result <= 1000` on `x +% 1` (`x <= 10`) allows
/// a body mutant (`x -% 1` / `x +% 2`) to survive formal verification (`killed < total`), proving `al mutate` exposes under-specified proofs.
proven mod fixtures.verify.claims.mutate_weak_spec

pub fun weakSpec(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 1000
} {
    x +% 1
}
