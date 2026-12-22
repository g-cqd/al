/// Negative fixture: `x % 10` ranges over `[0, 9]`, violating `ensures result <= 5`.
proven mod fixtures.verify.reject.spec_modulo_overclaim

pub fun badMod(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 100
    ensures result <= 5
} {
    x % 10
}
