/// W3 Red-TDD (Study 31 High-Water Intra-Block Bounds Coalescing):
/// Five sequential constant-offset loads (`buf[0], buf[14], buf[15], buf[16], buf[22]`)
/// SHOULD collapse from 5 separate `UnsafeRawBuffer__trap` checks down to `<= 1` hoisted check.
proven mod fixtures.verify.pco.w3_highwater_bounds

/// Reads 5 constant offsets from an unchecked `Span<u8>` in one basic block (target: 1 check `len > 22`).
pub fun pcoHighWaterRead5(_ buf: Span<u8>) -> u64
spec {
    effects no_alloc, no_recursion
} {
    let a = buf[0] as u64
    let b = buf[14] as u64
    let c = buf[15] as u64
    let d = buf[16] as u64
    let e = buf[22] as u64
    a +% b +% c +% d +% e
}

suite "W3 Red-TDD — Intra-Block High-Water Bounds Coalescing" {
    test "reads 5 constant offsets accurately when buffer has >= 23 bytes" {
        var buf = Span<u8>(stack: 24)
        for i in 0..24 {
            buf[i] = i as u8
        }
        expect(pcoHighWaterRead5(buf) == (0 +% 14 +% 15 +% 16 +% 22))
    }
}
