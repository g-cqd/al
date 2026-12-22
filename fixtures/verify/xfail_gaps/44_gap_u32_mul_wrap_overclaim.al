/// Adversarial Soundness Gap #44 (`u32` Wrapping Multiplication):
/// `u32(70000) *% u32(70000) = 4_900_000_000 mod 2^32 = 605_032_704 < 1_000_000_000`.
/// Verifier currently falsely certifies (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.u32_mul_wrap_overclaim

pub fun u32MulWrap(_ a: u32, _ b: u32) -> u32
spec {
    effects no_alloc, no_recursion
    requires a >= 65536 && a <= 70000 && b >= 65536 && b <= 70000
    ensures result >= 1_000_000_000
} {
    a *% b
}
