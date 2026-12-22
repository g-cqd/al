/// Positive Contrast #06: wrapping arithmetic (`+%=`, `-%=`) within bounded `requires`/`ensures`.
proven mod fixtures.verify.accept.valid_wrapping_arith_spec

pub fun boundedStep(_ x: u32) -> u32
spec {
    effects no_alloc, no_recursion
    requires x <= 100
    ensures result >= 1 && result <= 101
} {
    var v: u32 = x
    v +%= 1
    v
}
