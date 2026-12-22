/// Negative fixture: nested implication `x <= 50 ==> (x >= 10 ==> result <= 20)` fails at `x = 20..50`.
proven mod fixtures.verify.reject.spec_chained_implication_false

pub fun chainedImplication(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 100
    ensures x <= 50 ==> (x >= 10 ==> result <= 20)
} {
    x +% 1
}
