/// Negative fixture: `result` ranges over `[1, 11]`, which includes `5`, refuting `ensures result != 5`.
proven mod fixtures.verify.reject.spec_neq_value_inside_range

pub fun badNeq(x: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires x <= 10
    ensures result != 5
} {
    x +% 1
}
