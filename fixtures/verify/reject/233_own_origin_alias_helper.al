// Reject (BSOTA P1-A / CH-8 / t535): a helper returning an aliased `Span<u8>` (`var aliased = alias(buf)`)
// MUST inherit `buf`'s 64-bit originMask via union-of-args return origin so passing `(&buf, &aliased)`
// into two `inout` parameters is rejected as an exclusivity violation (preventing LLVM `noalias` UB!).
mod fixtures.verify.reject.own_origin_alias_helper

fun alias(_ s: Span<u8>) -> Span<u8> {
    s
}

fun mutateBoth(_ a: inout Span<u8>, _ b: inout Span<u8>) {
    if a.count > 0 && b.count > 0 {
        a[0] = 1
        b[0] = 2
    }
}

pub fun bad() {
    var buf = Span<u8>(stack: 8)
    var aliased = alias(buf)
    mutateBoth(&buf, &aliased)
}
