/// Adversarial Soundness Gap #51 (Inverted `Span` Slice Bounds):
/// Slicing `xs[5..2]` where `start > end` is invalid even when `xs.count >= 10`.
/// Verifier currently accepts (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.span_slice_inverted_bounds

pub fun invertedSlice(_ xs: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires xs.count >= 10
} {
    let s: Span<u8> = xs[5..2]
    s.count
}
