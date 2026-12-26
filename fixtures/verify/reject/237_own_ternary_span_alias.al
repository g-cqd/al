/// Reject #237: Ternary branch `Span` aliasing (`var c = cond ? a : b; mutateBoth(&a, &c)`)
/// MUST propagate union of origins `{a, b}` into `c` and reject `&a, &c` exclusivity violation.
proven mod fixtures.verify.reject.own_ternary_span_alias

fun mutateBoth(_ x: inout Span<u8>, _ y: inout Span<u8>) {
    if x.count > 0 && y.count > 0 {
        x[0] = 1
        y[0] = 2
    }
}

pub fun bad(_ cond: bool) {
    var a = Span<u8>(stack: 8)
    var b = Span<u8>(stack: 8)
    var c: Span<u8> = cond ? a : b
    mutateBoth(&a, &c)
}
