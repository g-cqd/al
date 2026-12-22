/// Adversarial Soundness Gap #42 (Narrow Integer Wrapping Arithmetic):
/// `u16(300) *% u16(300)` wraps modulo `65536` to `24464 < 30000`, falsifying `ensures result >= 30000`.
/// Verifier currently treats `u16` arithmetic in 64-bit integers and falsely certifies (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.u16_mul_wrap_overclaim

pub fun u16MulWrap(_ a: u16, _ b: u16) -> u16
spec {
    effects no_alloc, no_recursion
    requires a >= 250 && a <= 300 && b >= 250 && b <= 300
    ensures result >= 30000
} {
    a *% b
}
