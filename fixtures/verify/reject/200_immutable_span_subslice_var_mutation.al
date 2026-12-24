/// Negative soundness fixture: mutating an immutable `Span<u8>` via subslice `var` alias must be rejected.
proven mod fixtures.verify.reject.r200

pub fun mutateImmutableSubslice(_ s: Span<u8>) {
    var b: Span<u8> = s[0..1]
    b[0] = 99
}
