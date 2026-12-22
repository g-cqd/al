/// Negative fixture: early return returns `20` (violating `<= 10`) even though the dead tail expression returns `0`.
proven mod fixtures.verify.reject.spec_early_return_violates_tail_ok

pub fun earlyViolation(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 10
} {
    if x <= 10 {
        return 20
    }
    0
}
