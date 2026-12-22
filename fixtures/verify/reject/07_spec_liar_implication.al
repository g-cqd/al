/// Negative fixture: false implication (`x <= 50 ==> result >= 100` for `x +% 1`).
proven mod fixtures.verify.reject.spec_liar_implication

pub fun badImplication(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 100
    ensures x <= 50 ==> result >= 100
} {
    x +% 1
}
