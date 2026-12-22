/// Negative fixture: `ensures false` is unconditionally unsatisfiable on reachable return.
proven mod fixtures.verify.reject.spec_false_literal

pub fun ensuresFalse(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    ensures false
} {
    x
}
