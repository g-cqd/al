/// Reject #259: `Span` slice with inverted constant bounds `s[5..2]` (`lo > hi`) MUST be rejected!
proven mod fixtures.verify.reject.span_slice_lo_gt_hi

pub fun bad(_ s: Span<u8>) -> usize
spec {
    effects no_alloc, no_recursion
    requires s.count >= 16
} {
    let sub: Span<u8> = s[5..2]
    sub.count
}
