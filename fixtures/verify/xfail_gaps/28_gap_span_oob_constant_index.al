/// Soundness gap: `var buf = Span<u8>(stack: 4); buf[10]` is a static constant out-of-bounds read in `proven mod` that passes `al verify` (`rc=0`).
proven mod fixtures.verify.xfail_gaps.gap_span_oob_constant_index

pub fun oobConst() -> u8 {
    var buf = Span<u8>(stack: 4)
    buf[10]
}
