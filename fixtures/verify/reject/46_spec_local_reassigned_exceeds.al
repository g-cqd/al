/// Negative fixture: local `v` starts at `x <= 5` but is overwritten with `50`, violating `result <= 10`.
proven mod fixtures.verify.reject.spec_local_reassigned_exceeds

pub fun reassignExceeds(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 5
    ensures result <= 10
} {
    var v: u64 = x
    v = 50
    v
}
