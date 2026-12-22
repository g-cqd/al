/// Adversarial Soundness Gap #43 (Narrow Signed Wrapping Arithmetic):
/// `i8(100) +% i8(50)` wraps modulo `256` to signed `-106 < 0`, falsifying `ensures result >= 0`.
/// Verifier currently falsely certifies (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.i8_add_wrap_negative

pub fun i8Wrap(_ a: i8, _ b: i8) -> i8
spec {
    effects no_alloc, no_recursion
    requires a >= 80 && a <= 100 && b >= 40 && b <= 50
    ensures result >= 0
} {
    a +% b
}
