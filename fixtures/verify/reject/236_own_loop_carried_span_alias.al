/// Reject #236: Loop-carried `Span` aliasing (`b = a` on iteration 0 causes `(&a, &b)` alias on iteration 1).
proven mod fixtures.verify.reject.own_loop_carried_span_alias

fun mutateBoth(_ x: inout Span<u8>, _ y: inout Span<u8>) {
    if x.count > 0 && y.count > 0 {
        x[0] = 1
        y[0] = 2
    }
}

pub fun bad() {
    var a = Span<u8>(stack: 8)
    var b = Span<u8>(stack: 8)
    for _i in 0..2 {
        b = a
        mutateBoth(&a, &b)
    }
}
