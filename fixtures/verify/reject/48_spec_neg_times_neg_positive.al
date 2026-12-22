/// Negative fixture: product of two negative intervals `[-5, -1] * [-5, -1]` is `[1, 25]`, refuting `result <= 0`.
proven mod fixtures.verify.reject.spec_neg_times_neg_positive

pub fun negMul(a: i64, b: i64) -> i64
spec {
    effects no_alloc, no_recursion
    requires a >= -5 && a <= -1 && b >= -5 && b <= -1
    ensures result <= 0
} {
    a * b
}
