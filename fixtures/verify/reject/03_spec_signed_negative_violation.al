/// Negative fixture: signed subtraction pushes `[-100, 100]` to `[-150, 50]`, violating `result >= 0`.
proven mod fixtures.verify.reject.spec_signed_negative_violation

pub fun signedSub(x: i64) -> i64
spec {
    effects no_alloc, no_recursion
    requires x >= -100 && x <= 100
    ensures result >= 0
} {
    x - 50
}
