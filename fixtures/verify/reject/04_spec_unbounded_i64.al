/// Negative fixture: unconstrained `i64` parameter has no lower bound; `ensures result >= 0` is unprovable.
proven mod fixtures.verify.reject.spec_unbounded_i64

pub fun unconstrainedSigned(x: i64) -> i64
spec {
    effects no_alloc, no_recursion
    ensures result >= 0
} {
    x
}
