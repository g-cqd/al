// Reject: returning a stack-backed `Span` wrapped inside a tuple literal `(buf, 1)` MUST be rejected
// as a stack-escape violation (`E0102`) — tests `AstKind.tupleLiteral` `aux` element count in `AstExprWalk`.
mod fixtures.verify.reject.stack_span_tuple_escape

pub fun escapeInTuple() -> (Span<u8>, u32) {
    var buf = Span<u8>(stack: 16)
    buf[0] = 7
    (buf, 1)
}
