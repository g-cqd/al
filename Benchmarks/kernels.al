// style:disable:file naming_convention -- C-ABI benchmark entrypoints `find_byte`/`ct_eq` linked by bench_al_and_c.c & bench_parallel.sh
proven mod bench.kernels

/// Branchless range clamp proven to stay in `[low, high]`.
pub fun clamp(_ value: i32, from low: i32, to high: i32) -> i32
spec {
    requires low <= high
    ensures result >= low && result <= high
} {
    value < low ? low : (value > high ? high : value)
}

/// Overflow-free midpoint verified at 32-bit portable `usize`.
pub fun midpoint(_ lo: usize, _ hi: usize) -> usize
spec {
    requires lo <= hi
    ensures result >= lo && result <= hi
} {
    lo + ((hi - lo) >> 1)
}

/// 64-byte unrolled 128-bit NEON byte scanner (`Simd16<u8>.eq_mask` + `movemask` + `Bits.trailingZeros32`).
pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
spec {
    effects no_alloc, no_recursion
    requires buf.count <= 1_000_000_000
    ensures result <= buf.count
} {
    let v = Simd16<u8>.splat(needle)
    let n: usize = buf.count
    var i: usize = 0
    for i + 64 <= n invariant i <= n limit n - i {
        let m0 = Simd16<u8>.load(buf, at: i).eq_mask(v)
        let m1 = Simd16<u8>.load(buf, at: i +% 16).eq_mask(v)
        let m2 = Simd16<u8>.load(buf, at: i +% 32).eq_mask(v)
        let m3 = Simd16<u8>.load(buf, at: i +% 48).eq_mask(v)
        if m0.or(m1).or(m2).or(m3).any_nonzero() {
            let b0: u32 = m0.movemask()
            if b0 != 0 {
                return i +% ((Bits.trailingZeros32(b0) & 15) as usize)
            }
            let b1: u32 = m1.movemask()
            if b1 != 0 {
                return i +% 16 +% ((Bits.trailingZeros32(b1) & 15) as usize)
            }
            let b2: u32 = m2.movemask()
            if b2 != 0 {
                return i +% 32 +% ((Bits.trailingZeros32(b2) & 15) as usize)
            }
            let b3: u32 = m3.movemask()
            if b3 != 0 {
                return i +% 48 +% ((Bits.trailingZeros32(b3) & 15) as usize)
            }
        }
        i = i +% 64
    }
    for i < n invariant i <= n limit n - i {
        if buf[i] == needle {
            return i
        }
        i = i +% 1
    }
    n
}

/// 64-byte unrolled 128-bit NEON + ARMv8 `PSTATE.DIT` + `CSDB` constant-time equality.
pub fun ct_eq(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool
spec {
    effects constant_time, no_alloc, no_recursion
    requires a.count == b.count && a.count <= 1_000_000_000
} {
    let n: usize = a.count
    let chunks: usize = n >> 6
    var acc0: secret Simd16<u8> = Simd16<u8>.zero()
    var acc1: secret Simd16<u8> = Simd16<u8>.zero()
    var acc2: secret Simd16<u8> = Simd16<u8>.zero()
    var acc3: secret Simd16<u8> = Simd16<u8>.zero()
    for c in 0..chunks {
        let off: usize = c << 6
        acc0 = acc0.or(Simd16<u8>.load(a, at: off).xor(Simd16<u8>.load(b, at: off)))
        acc1 = acc1.or(Simd16<u8>.load(a, at: off +% 16).xor(Simd16<u8>.load(b, at: off +% 16)))
        acc2 = acc2.or(Simd16<u8>.load(a, at: off +% 32).xor(Simd16<u8>.load(b, at: off +% 32)))
        acc3 = acc3.or(Simd16<u8>.load(a, at: off +% 48).xor(Simd16<u8>.load(b, at: off +% 48)))
    }
    let merged: secret Simd16<u8> = acc0.or(acc1).or(acc2).or(acc3)
    var diff: secret u8 = 0
    for lane in 0..16 {
        diff |= merged.lane(lane)
    }
    var i: usize = chunks << 6
    for i < n invariant i <= n limit n - i {
        diff |= a[i] ^ b[i]
        i = i +% 1
    }
    diff == 0
}
