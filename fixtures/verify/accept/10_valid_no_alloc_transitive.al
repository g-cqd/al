/// Positive Contrast #10: transitive `effects no_alloc, no_recursion` across nested helpers.
proven mod fixtures.verify.accept.valid_no_alloc_transitive

private fun clampByte(_ x: u32) -> u32
spec {
    effects no_alloc, no_recursion
    ensures result <= 255
} {
    x > 255 ? 255 : x
}

pub fun saturatePair(_ a: u32, _ b: u32) -> u32
spec {
    effects no_alloc, no_recursion
    requires a <= 500 && b <= 500
    ensures result <= 510
} {
    clampByte(a) +% clampByte(b)
}
