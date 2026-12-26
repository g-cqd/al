/// Reject #265: `Span<u8>(capacity: 64)` lowers to stack (`<= 4096 B`) and MUST NOT escape its defining frame (`CH-10-1`).
proven mod fixtures.verify.reject.stack_capacity_span_escape

pub fun bad() -> Span<u8> {
    var buf = Span<u8>(capacity: 64)
    buf[0] = 7
    buf
}
