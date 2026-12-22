/// Negative fixture: off-by-one strict bound (`x <= 10` gives `x +% 1 == 11` at boundary, violating `< 11`).
proven mod fixtures.verify.reject.spec_off_by_one_strict

pub fun offByOne(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result < 11
} {
    x +% 1
}
