// Reject (R6-P1-3 / 1G): borrowing two `Span`-typed fields of the same struct (`&p.a, &p.b`) MUST be rejected
// because both `Span` fields can alias the same underlying buffer (`Pair(a: buf, b: buf)`).
mod fixtures.verify.reject.own_span_field_aliasing_inout

pub struct SpanPair {
    pub var a: Span<u8>
    pub var b: Span<u8>
}

fun mutateBoth(_ x: inout Span<u8>, _ y: inout Span<u8>) {
    x[0] = 1
    y[0] = 2
}

pub fun bad() {
    var buf = Span<u8>(stack: 8)
    var p = SpanPair(a: buf, b: buf)
    mutateBoth(&p.a, &p.b)
}
