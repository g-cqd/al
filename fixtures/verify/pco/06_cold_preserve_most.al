/// W6 Red-TDD (Study 31 Cold `preserve_most` Outlining — `1.18x` & `-O3` Whole-Program):
/// Cold trap/error helpers (`@UnsafeRawBuffer__trap`) SHOULD carry `preserve_mostcc` on ARM64/x86-64.
proven mod fixtures.verify.pco.w6_cold_preserve_most

/// Hot loop with cold trap guard; trap helper should carry `preserve_mostcc` to protect hot registers.
pub fun pcoHotLoopWithColdTrap(_ xs: Span<u64>, len: usize) -> u64
spec {
    effects no_alloc, no_recursion
    requires len <= xs.count && len <= 65_536
} {
    var s0: u64 = 0
    var s1: u64 = 1
    for i in 0..len {
        let v: u64 = xs[i]
        s0 +%= v
        s1 = (s1 *% 3) +% v
    }
    s0 ^ s1
}

suite "W6 Red-TDD — Cold preserve_most Outlining" {
    test "hot loop computes deterministic checksum" {
        let xs: Span<u64> = [1, 2, 3, 4]
        expect(pcoHotLoopWithColdTrap(xs, len: xs.count) != 0)
    }
}
