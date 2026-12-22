/// Negative fixture: first conjunct (`result <= 11`) holds, second conjunct (`result >= 5`) fails at `x = 0`.
proven mod fixtures.verify.reject.spec_conjunction_second_false

pub fun partialConjunct(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 11 && result >= 5
} {
    x +% 1
}
