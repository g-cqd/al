/// Negative fixture #124 (Wave-2 Adversarial Attack): signed negative `i64` cast to `u8` wraps `-1 -> 255` (`rc=4`).
proven mod fixtures.verify.reject.spec_neg_i64_cast_u8

pub fun negCastToU8(_ x: i64) -> u8
spec {
    effects no_alloc, no_recursion
    requires x >= -5 && x <= 5
    ensures result <= 10
} {
    x as u8
}
