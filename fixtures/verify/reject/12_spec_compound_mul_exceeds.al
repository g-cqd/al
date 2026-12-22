/// Negative fixture: compound wrapping multiply `v *%= 5` reaches `50`, violating `result <= 25`.
proven mod fixtures.verify.reject.spec_compound_mul_exceeds

pub fun compoundMul(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result <= 25
} {
    var v: u64 = x
    v *%= 5
    v
}
