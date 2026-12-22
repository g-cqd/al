/// Negative fixture: unsigned `u64` parameter seeded with `lo = 0`; `x <= 10` implies `x +% 1 <= 11`,
/// so `ensures result >= 20` MUST be refuted by `SpecVerifier`.
proven mod fixtures.verify.reject.spec_unsigned_liar

pub fun badPost(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result >= 20
} {
    x +% 1
}
