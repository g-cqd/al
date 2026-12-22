/// Soundness gap: `caller` declares `effects no_alloc` and calls `makeBuf()` which allocates heap `Span<u8>(capacity: 64)`.
/// Direct `Span(capacity:)` is caught (`reject/14`), but transitive allocation through a helper is not yet propagated!
proven mod fixtures.verify.xfail_gaps.gap_no_alloc_transitive_callee

private fun makeBuf() -> usize {
    var s = Span<u8>(capacity: 64)
    s.count
}

pub fun caller() -> usize
spec { effects no_alloc, no_recursion } {
    makeBuf()
}
