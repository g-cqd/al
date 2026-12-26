/// Reject #238: Overlapping constant subslices (`buf[0..16]` & `buf[8..24]`) share underlying origin `buf`
/// and MUST be rejected when passed simultaneously to two `inout` parameters.
proven mod fixtures.verify.reject.own_overlapping_subslice_alias

fun mutateBoth(_ x: inout Span<u8>, _ y: inout Span<u8>) {
    if x.count > 0 && y.count > 0 {
        x[0] = 1
        y[0] = 2
    }
}

pub fun bad() {
    var buf = Span<u8>(stack: 32)
    var lo: Span<u8> = buf[0..16]
    var hi: Span<u8> = buf[8..24]
    mutateBoth(&lo, &hi)
}
