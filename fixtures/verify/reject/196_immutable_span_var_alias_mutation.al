/// Negative soundness fixture: mutating an immutable `Span<u8>` parameter via a `var` alias must be rejected.
proven mod fixtures.verify.reject.r196

pub fun mutateImmutableSpan(_ s: Span<u8>) {
    var alias: Span<u8> = s
    alias[0] = 77
}
