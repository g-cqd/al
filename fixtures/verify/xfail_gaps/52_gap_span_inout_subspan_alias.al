/// Adversarial Soundness Gap #52 (Mutable `inout` Aliasing via Overlapping Sub-Spans):
/// Two overlapping slices `buf[0..3]` and `buf[1..4]` derived from the same `buf` are passed
/// simultaneously as mutable `inout` arguments, violating Law of Exclusivity / `noalias`.
/// Verifier currently accepts (`rc=0`); must reject (`rc=4`).
proven mod fixtures.verify.xfail_gaps.span_inout_subspan_alias

private fun swapMut(a: inout Span<u64>, b: inout Span<u64>) {
    if a.count > 0 && b.count > 0 {
        a[0] = 1
        b[0] = 2
    }
}

pub fun aliasSubspans(buf: inout Span<u64>) {
    if buf.count >= 4 {
        var s1: Span<u64> = buf[0..3]
        var s2: Span<u64> = buf[1..4]
        swapMut(&s1, &s2)
    }
}
