/// Negative Soundness Fixture 163: capturing a borrowed `Span<u8>` local across an `async let`
/// boundary MUST be rejected by `al verify` (Audit P0-3 / 2H).
proven mod fixtures.verify.reject.sendable_borrowed_span_async

pub fun badBorrowedSpanAsync(_ s: Span<u8>) -> usize {
    async let r: usize = {
        s.count
    }
    await r
}
