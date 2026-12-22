/// Positive contrast fixture: valid unsigned bound + RUP-certified implication `x <= 50 ==> result <= 51`.
proven mod fixtures.verify.accept.valid_bounded_implication

pub fun addOne(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 100
    ensures result <= 101
    ensures x <= 50 ==> result <= 51
} {
    x +% 1
}
