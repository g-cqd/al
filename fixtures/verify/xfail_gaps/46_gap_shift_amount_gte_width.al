/// Adversarial Soundness Gap #46 (Oversized Shift Poison):
/// `x << s` when `s == 64` (`>= bitwidth`) produces LLVM `poison`!
/// `requires s <= 64` permits `s = 64`; verifier must require `s < 64` (`rc=4`).
proven mod fixtures.verify.xfail_gaps.shift_amount_gte_width

pub fun shiftOversized(_ x: u64, _ s: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires s <= 64
} {
    x << s
}
