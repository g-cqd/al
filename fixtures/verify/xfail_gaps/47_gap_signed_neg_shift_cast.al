/// Adversarial Soundness Gap #47 (Signed Negative Shift Cast to `u64`):
/// Casting `s in [-5, 5]` to `u64` makes `s = -1` become `u64.max >= 64`, causing shift poison.
/// Must be rejected (`rc=4`).
proven mod fixtures.verify.xfail_gaps.signed_neg_shift_cast

pub fun negShift(_ x: u64, _ s: i64) -> u64
spec {
    effects no_alloc, no_recursion
    requires s >= -5 && s <= 5
} {
    x << (s as u64)
}
