/// Reject #235: Incoming parameter struct with two `Span` fields aliased via locals (`x = p.a`, `y = p.b`)
/// and passed to `mutateBoth(&x, &y)` — caller could pass `SpanPair(a: buf, b: buf)` causing LLVM `noalias` UB.
proven mod fixtures.verify.reject.own_param_struct_span_alias

pub struct SpanPair {
    pub var a: Span<u8>
    pub var b: Span<u8>
}

fun mutateBoth(_ x: inout Span<u8>, _ y: inout Span<u8>) {
    if x.count > 0 && y.count > 0 {
        x[0] = 1
        y[0] = 2
    }
}

pub fun bad(p: inout SpanPair) {
    mutateBoth(&p.a, &p.b)
}
