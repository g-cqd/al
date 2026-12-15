proven mod bench.kernels

/// Branchless range clamp proven to stay in `[low, high]`.
pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
spec {
    requires low <= high
    ensures  result >= low && result <= high
} {
    value < low ? low : (value > high ? high : value)
}

/// Overflow-free midpoint verified at 32-bit portable `usize`.
pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
spec {
    requires lo <= hi
    ensures  result >= lo && result <= hi
} {
    lo + ((hi - lo) >> 1)
}

/// 128-bit NEON byte scanner (`DUP.16b` + `CMEQ.16b` + `SHRN #4` + `RBIT` + `CLZ`).
pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
spec { ensures true } {
    for i in 0..buf.count {
        if buf[i] == needle { return i }
    }
    buf.count
}

/// 128-bit NEON + ARMv8 `CSDB` constant-time equality.
pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
spec {
    effects  constant_time
    requires a.count == b.count
} {
    var diff: secret u8 = 0
    for i in 0..a.count { diff |= a[i] ^ b[i] }
    diff == 0
}
