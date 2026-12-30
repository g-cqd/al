// style:disable:file lint function_body_length -- fully register-unrolled ARMv8.2 `EOR3`/`XAR` Keccak-f[1600] rounds
/// NIST FIPS 202 Keccak-f[1600] permutation, SHA3-256 / SHA3-512, and SHAKE128 / SHAKE256
/// (register-unrolled scalar + ARMv8.2 SHA3 `EOR3`/`XAR` 2-way parallel Keccak-f[1600]x2, zero heap).
///
/// ```al
/// var digest = Span<u8>(stack: 32)
/// Keccak.digest256(b"abc", len: 3, &digest)
/// expect(digest[0] == 0x3a && digest[1] == 0x98 && digest[31] == 0x32)
/// ```
proven mod al.std.crypto.keccak

use al.std.crypto.constant_time
use al.std.crypto.sha256
use al.std.crypto.sha512
use al.std.intrinsics.simd

/// Keccak-f[1600] over 25 little-endian 64-bit lanes indexed `x + 5 * y`, plus ARMv8.2 SHA3 2-way parallel `permute2x`.
pub struct Keccak: CryptographicDigest, Sendable {
    /// Default SHA3-256 digest length (`32` bytes).
    pub static var digestByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Default SHA3-256 sponge rate / block length (`136` bytes).
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 136 } { 136 }

    /// Round constant `RC[i]` for round `i` in `[0, 23]` (FIPS 202 §3.2.5).
    @inline(always)
    pub static fun roundConstant(_ i: usize) -> u64
    spec { effects no_alloc, no_recursion; requires i < 24 } {
        let rcs: Span<u64> = [
            0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
            0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
            0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
            0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
            0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
            0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008
        ]
        rcs[i]
    }

    /// Constant-time 64-bit left rotation by `n` (`n < 64`).
    @inline(always)
    pub static fun rotl(_ x: u64, _ n: u64) -> u64
    spec { effects no_alloc, no_recursion; requires n < 64 } {
        n == 0 ? x : ((x << n) | (x >> (64 - n)))
    }

    /// Single fully unrolled register-resident Keccak-f[1600] round (`a -> out`), zero modulo/switch overhead.
    @inline(always, force)
    private static fun roundUnrolled(_ a: Span<u64>, out: inout Span<u64>, rc: u64)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && out.count >= 25 } {
        let c0: u64 = a[0] ^ a[5] ^ a[10] ^ a[15] ^ a[20]
        let c1: u64 = a[1] ^ a[6] ^ a[11] ^ a[16] ^ a[21]
        let c2: u64 = a[2] ^ a[7] ^ a[12] ^ a[17] ^ a[22]
        let c3: u64 = a[3] ^ a[8] ^ a[13] ^ a[18] ^ a[23]
        let c4: u64 = a[4] ^ a[9] ^ a[14] ^ a[19] ^ a[24]
        let d0: u64 = c4 ^ ((c1 << 1) | (c1 >> 63))
        let d1: u64 = c0 ^ ((c2 << 1) | (c2 >> 63))
        let d2: u64 = c1 ^ ((c3 << 1) | (c3 >> 63))
        let d3: u64 = c2 ^ ((c4 << 1) | (c4 >> 63))
        let d4: u64 = c3 ^ ((c0 << 1) | (c0 >> 63))

        let b0: u64 = a[0] ^ d0
        let t1: u64 = a[6] ^ d1
        let b1: u64 = (t1 << 44) | (t1 >> 20)
        let t2: u64 = a[12] ^ d2
        let b2: u64 = (t2 << 43) | (t2 >> 21)
        let t3: u64 = a[18] ^ d3
        let b3: u64 = (t3 << 21) | (t3 >> 43)
        let t4: u64 = a[24] ^ d4
        let b4: u64 = (t4 << 14) | (t4 >> 50)
        out[0] = (b0 ^ ((~b1) & b2)) ^ rc
        out[1] = b1 ^ ((~b2) & b3)
        out[2] = b2 ^ ((~b3) & b4)
        out[3] = b3 ^ ((~b4) & b0)
        out[4] = b4 ^ ((~b0) & b1)

        let t5: u64 = a[3] ^ d3
        let b5: u64 = (t5 << 28) | (t5 >> 36)
        let t6: u64 = a[9] ^ d4
        let b6: u64 = (t6 << 20) | (t6 >> 44)
        let t7: u64 = a[10] ^ d0
        let b7: u64 = (t7 << 3) | (t7 >> 61)
        let t8: u64 = a[16] ^ d1
        let b8: u64 = (t8 << 45) | (t8 >> 19)
        let t9: u64 = a[22] ^ d2
        let b9: u64 = (t9 << 61) | (t9 >> 3)
        out[5] = b5 ^ ((~b6) & b7)
        out[6] = b6 ^ ((~b7) & b8)
        out[7] = b7 ^ ((~b8) & b9)
        out[8] = b8 ^ ((~b9) & b5)
        out[9] = b9 ^ ((~b5) & b6)

        let t10: u64 = a[1] ^ d1
        let b10: u64 = (t10 << 1) | (t10 >> 63)
        let t11: u64 = a[7] ^ d2
        let b11: u64 = (t11 << 6) | (t11 >> 58)
        let t12: u64 = a[13] ^ d3
        let b12: u64 = (t12 << 25) | (t12 >> 39)
        let t13: u64 = a[19] ^ d4
        let b13: u64 = (t13 << 8) | (t13 >> 56)
        let t14: u64 = a[20] ^ d0
        let b14: u64 = (t14 << 18) | (t14 >> 46)
        out[10] = b10 ^ ((~b11) & b12)
        out[11] = b11 ^ ((~b12) & b13)
        out[12] = b12 ^ ((~b13) & b14)
        out[13] = b13 ^ ((~b14) & b10)
        out[14] = b14 ^ ((~b10) & b11)

        let t15: u64 = a[4] ^ d4
        let b15: u64 = (t15 << 27) | (t15 >> 37)
        let t16: u64 = a[5] ^ d0
        let b16: u64 = (t16 << 36) | (t16 >> 28)
        let t17: u64 = a[11] ^ d1
        let b17: u64 = (t17 << 10) | (t17 >> 54)
        let t18: u64 = a[17] ^ d2
        let b18: u64 = (t18 << 15) | (t18 >> 49)
        let t19: u64 = a[23] ^ d3
        let b19: u64 = (t19 << 56) | (t19 >> 8)
        out[15] = b15 ^ ((~b16) & b17)
        out[16] = b16 ^ ((~b17) & b18)
        out[17] = b17 ^ ((~b18) & b19)
        out[18] = b18 ^ ((~b19) & b15)
        out[19] = b19 ^ ((~b15) & b16)

        let t20: u64 = a[2] ^ d2
        let b20: u64 = (t20 << 62) | (t20 >> 2)
        let t21: u64 = a[8] ^ d3
        let b21: u64 = (t21 << 55) | (t21 >> 9)
        let t22: u64 = a[14] ^ d4
        let b22: u64 = (t22 << 39) | (t22 >> 25)
        let t23: u64 = a[15] ^ d0
        let b23: u64 = (t23 << 41) | (t23 >> 23)
        let t24: u64 = a[21] ^ d1
        let b24: u64 = (t24 << 2) | (t24 >> 62)
        out[20] = b20 ^ ((~b21) & b22)
        out[21] = b21 ^ ((~b22) & b23)
        out[22] = b22 ^ ((~b23) & b24)
        out[23] = b23 ^ ((~b24) & b20)
        out[24] = b24 ^ ((~b20) & b21)
    }

    /// Full 24-round Keccak-f[1600] permutation applied in place to `a[0..25]` (double-buffered ping-pong, zero copies).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun permute(a: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 } {
        var b = Span<u64>(stack: 25)
        let rcs: Span<u64> = [
            0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
            0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
            0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
            0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
            0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
            0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008
        ]
        for r in 0..12 {
            Keccak.roundUnrolled(a, &b, rc: rcs[r * 2])
            Keccak.roundUnrolled(b, &a, rc: rcs[r * 2 + 1])
        }
        ConstantTime.wipe(&b)
    }

    @inline(always)
    private static fun chiRow2x(_ b0: Simd2<u64>, _ b1: Simd2<u64>, _ b2: Simd2<u64>, _ allOnes: Simd2<u64>) -> Simd2<u64>
    spec { effects no_alloc, no_recursion } {
        b0.xor(b1.xor(allOnes).and(b2))
    }

    @inline(always)
    private @target(neon) static fun eor3Vec(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64>
    spec { effects no_alloc, no_recursion } {
        a.eor3(b, c)
    }

    @inline(always)
    private @target(scalar) static fun eor3Vec(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64>
    spec { effects no_alloc, no_recursion } {
        a.xor(b).xor(c)
    }

    @inline(always)
    private @target(neon) static fun xarVec(_ a: Simd2<u64>, _ b: Simd2<u64>, _ rot: u64) -> Simd2<u64>
    spec { effects no_alloc, no_recursion; requires rot >= 1 && rot < 64 } {
        a.xar(b, rot)
    }

    @inline(always)
    private @target(scalar) static fun xarVec(_ a: Simd2<u64>, _ b: Simd2<u64>, _ rot: u64) -> Simd2<u64>
    spec { effects no_alloc, no_recursion; requires rot >= 1 && rot < 64 } {
        let x: Simd2<u64> = a.xor(b)
        x.shr(rot).or(x.shl(64 - rot))
    }

    /// Single 2-way parallel Keccak-f[1600]x2 round (`s[0..50)` -> `o[0..50)`), transparently dispatching
    /// `eor3Vec`/`xarVec` via single-proxy `@target(neon|scalar)` (hardware ARMv8.2 `EOR3`/`XAR` on NEON,
    /// portable `Simd2<u64>` XOR+rotate on AVX2/AVX-512/scalar).
    @inline(always, force)
    private static fun round2x(_ s: Span<u64>, o: inout Span<u64>, rc: u64)
    spec { effects no_alloc, no_recursion; requires s.count >= 50 && o.count >= 50 } {
        let ones: Simd2<u64> = Simd2<u64>.splat(0xFFFF_FFFF_FFFF_FFFF)
        let zero: Simd2<u64> = Simd2<u64>.splat(0)
        let s0 = Simd2<u64>.load(s, at: 0)
        let s1 = Simd2<u64>.load(s, at: 2)
        let s2 = Simd2<u64>.load(s, at: 4)
        let s3 = Simd2<u64>.load(s, at: 6)
        let s4 = Simd2<u64>.load(s, at: 8)
        let s5 = Simd2<u64>.load(s, at: 10)
        let s6 = Simd2<u64>.load(s, at: 12)
        let s7 = Simd2<u64>.load(s, at: 14)
        let s8 = Simd2<u64>.load(s, at: 16)
        let s9 = Simd2<u64>.load(s, at: 18)
        let s10 = Simd2<u64>.load(s, at: 20)
        let s11 = Simd2<u64>.load(s, at: 22)
        let s12 = Simd2<u64>.load(s, at: 24)
        let s13 = Simd2<u64>.load(s, at: 26)
        let s14 = Simd2<u64>.load(s, at: 28)
        let s15 = Simd2<u64>.load(s, at: 30)
        let s16 = Simd2<u64>.load(s, at: 32)
        let s17 = Simd2<u64>.load(s, at: 34)
        let s18 = Simd2<u64>.load(s, at: 36)
        let s19 = Simd2<u64>.load(s, at: 38)
        let s20 = Simd2<u64>.load(s, at: 40)
        let s21 = Simd2<u64>.load(s, at: 42)
        let s22 = Simd2<u64>.load(s, at: 44)
        let s23 = Simd2<u64>.load(s, at: 46)
        let s24 = Simd2<u64>.load(s, at: 48)

        let c0 = Keccak.eor3Vec(Keccak.eor3Vec(s0, s5, s10), s15, s20)
        let c1 = Keccak.eor3Vec(Keccak.eor3Vec(s1, s6, s11), s16, s21)
        let c2 = Keccak.eor3Vec(Keccak.eor3Vec(s2, s7, s12), s17, s22)
        let c3 = Keccak.eor3Vec(Keccak.eor3Vec(s3, s8, s13), s18, s23)
        let c4 = Keccak.eor3Vec(Keccak.eor3Vec(s4, s9, s14), s19, s24)
        let d0 = c4.xor(Keccak.xarVec(c1, zero, 63))
        let d1 = c0.xor(Keccak.xarVec(c2, zero, 63))
        let d2 = c1.xor(Keccak.xarVec(c3, zero, 63))
        let d3 = c2.xor(Keccak.xarVec(c4, zero, 63))
        let d4 = c3.xor(Keccak.xarVec(c0, zero, 63))

        let b0 = s0.xor(d0)
        let b1 = Keccak.xarVec(s6, d1, 20)
        let b2 = Keccak.xarVec(s12, d2, 21)
        let b3 = Keccak.xarVec(s18, d3, 43)
        let b4 = Keccak.xarVec(s24, d4, 50)
        Keccak.chiRow2x(b0, b1, b2, ones).xor(Simd2<u64>.splat(rc)).store(&o, at: 0)
        Keccak.chiRow2x(b1, b2, b3, ones).store(&o, at: 2)
        Keccak.chiRow2x(b2, b3, b4, ones).store(&o, at: 4)
        Keccak.chiRow2x(b3, b4, b0, ones).store(&o, at: 6)
        Keccak.chiRow2x(b4, b0, b1, ones).store(&o, at: 8)

        let b5 = Keccak.xarVec(s3, d3, 36)
        let b6 = Keccak.xarVec(s9, d4, 44)
        let b7 = Keccak.xarVec(s10, d0, 61)
        let b8 = Keccak.xarVec(s16, d1, 19)
        let b9 = Keccak.xarVec(s22, d2, 3)
        Keccak.chiRow2x(b5, b6, b7, ones).store(&o, at: 10)
        Keccak.chiRow2x(b6, b7, b8, ones).store(&o, at: 12)
        Keccak.chiRow2x(b7, b8, b9, ones).store(&o, at: 14)
        Keccak.chiRow2x(b8, b9, b5, ones).store(&o, at: 16)
        Keccak.chiRow2x(b9, b5, b6, ones).store(&o, at: 18)

        let b10 = Keccak.xarVec(s1, d1, 63)
        let b11 = Keccak.xarVec(s7, d2, 58)
        let b12 = Keccak.xarVec(s13, d3, 39)
        let b13 = Keccak.xarVec(s19, d4, 56)
        let b14 = Keccak.xarVec(s20, d0, 46)
        Keccak.chiRow2x(b10, b11, b12, ones).store(&o, at: 20)
        Keccak.chiRow2x(b11, b12, b13, ones).store(&o, at: 22)
        Keccak.chiRow2x(b12, b13, b14, ones).store(&o, at: 24)
        Keccak.chiRow2x(b13, b14, b10, ones).store(&o, at: 26)
        Keccak.chiRow2x(b14, b10, b11, ones).store(&o, at: 28)

        let b15 = Keccak.xarVec(s4, d4, 37)
        let b16 = Keccak.xarVec(s5, d0, 28)
        let b17 = Keccak.xarVec(s11, d1, 54)
        let b18 = Keccak.xarVec(s17, d2, 49)
        let b19 = Keccak.xarVec(s23, d3, 8)
        Keccak.chiRow2x(b15, b16, b17, ones).store(&o, at: 30)
        Keccak.chiRow2x(b16, b17, b18, ones).store(&o, at: 32)
        Keccak.chiRow2x(b17, b18, b19, ones).store(&o, at: 34)
        Keccak.chiRow2x(b18, b19, b15, ones).store(&o, at: 36)
        Keccak.chiRow2x(b19, b15, b16, ones).store(&o, at: 38)

        let b20 = Keccak.xarVec(s2, d2, 2)
        let b21 = Keccak.xarVec(s8, d3, 9)
        let b22 = Keccak.xarVec(s14, d4, 25)
        let b23 = Keccak.xarVec(s15, d0, 23)
        let b24 = Keccak.xarVec(s21, d1, 62)
        Keccak.chiRow2x(b20, b21, b22, ones).store(&o, at: 40)
        Keccak.chiRow2x(b21, b22, b23, ones).store(&o, at: 42)
        Keccak.chiRow2x(b22, b23, b24, ones).store(&o, at: 44)
        Keccak.chiRow2x(b23, b24, b20, ones).store(&o, at: 46)
        Keccak.chiRow2x(b24, b20, b21, ones).store(&o, at: 48)
    }

    /// ARMv8.2 SHA3 (`EOR3`/`XAR`) 2-way interleaved Keccak-f[1600]x2 permutation on `s[0..50)` (`lane i = (s[2i], s[2i+1])`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun permute2x(s: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires s.count >= 50 } {
        var tmp = Span<u64>(stack: 50)
        let rcs: Span<u64> = [
            0x0000000000000001, 0x0000000000008082, 0x800000000000808a, 0x8000000080008000,
            0x000000000000808b, 0x0000000080000001, 0x8000000080008081, 0x8000000000008009,
            0x000000000000008a, 0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
            0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
            0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
            0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008
        ]
        for r in 0..12 {
            Keccak.round2x(s, &tmp, rc: rcs[r * 2])
            Keccak.round2x(tmp, &s, rc: rcs[r * 2 + 1])
        }
        ConstantTime.wipe(&tmp)
    }

    @inline(always)
    private static fun loadLE64(_ buf: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 8 <= buf.count } {
        (buf[off] as u64) | ((buf[off + 1] as u64) << 8)
            | ((buf[off + 2] as u64) << 16) | ((buf[off + 3] as u64) << 24)
            | ((buf[off + 4] as u64) << 32) | ((buf[off + 5] as u64) << 40)
            | ((buf[off + 6] as u64) << 48) | ((buf[off + 7] as u64) << 56)
    }

    @inline(always)
    private static fun storeLE64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 8 <= out.count } {
        out[off] = (v & 0xFF) as u8
        out[off + 1] = ((v >> 8) & 0xFF) as u8
        out[off + 2] = ((v >> 16) & 0xFF) as u8
        out[off + 3] = ((v >> 24) & 0xFF) as u8
        out[off + 4] = ((v >> 32) & 0xFF) as u8
        out[off + 5] = ((v >> 40) & 0xFF) as u8
        out[off + 6] = ((v >> 48) & 0xFF) as u8
        out[off + 7] = ((v >> 56) & 0xFF) as u8
    }

    @inline(always)
    private static fun xorByte(a: inout Span<u64>, at pos: usize, _ byte: u8)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && pos < 200 } {
        a[pos >> 3] = a[pos >> 3] ^ ((byte as u64) << (((pos & 7) << 3) as u64))
    }

    @inline(always)
    private static fun stateByte(_ a: Span<u64>, at pos: usize) -> u8
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && pos < 200 } {
        ((a[pos >> 3] >> (((pos & 7) << 3) as u64)) & 0xff) as u8
    }

    /// Streaming absorb into Keccak state `a[0..25)` with word-aligned fast path (`pos < rate`).
    pub static fun absorb(a: inout Span<u64>, pos: inout usize, rate: usize, _ msg: Span<u8>, len count: usize)
    spec {
        effects no_alloc, no_recursion
        requires a.count >= 25 && rate >= 8 && rate <= 168 && rate % 8 == 0
        requires pos < rate && count <= msg.count && count <= 1_000_000_000
        ensures pos < rate
    } {
        var i: usize = 0
        if pos == 0 {
            let words: usize = rate >> 3
            while i + rate <= count limit count - i invariant i <= count && pos < rate {
                for w in 0..words {
                    a[w] = a[w] ^ Keccak.loadLE64(msg, at: i + w * 8)
                }
                Keccak.permute(&a)
                i += rate
            }
        }
        while i < count limit count - i invariant i <= count && pos < rate {
            Keccak.xorByte(&a, at: pos, msg[i])
            pos += 1
            if pos >= rate {
                Keccak.permute(&a)
                pos = 0
            }
            i += 1
        }
    }

    /// Finalizes Keccak XOF (`pad = 0x1f` for SHAKE128/256, `0x06` for SHA3) and permutes once, ready to squeeze.
    pub static fun finalizeSponge(a: inout Span<u64>, pos: usize, rate: usize, pad: u8)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && rate >= 8 && rate <= 168 && rate % 8 == 0 && pos < rate } {
        Keccak.xorByte(&a, at: pos, pad)
        Keccak.xorByte(&a, at: rate - 1, 0x80)
        Keccak.permute(&a)
    }

    /// Squeezes `outputLength` bytes from finalized Keccak state `a` with word-aligned fast path.
    pub static fun squeeze(a: inout Span<u64>, spos: inout usize, rate: usize, out: inout Span<u8>, outputLength: usize)
    spec {
        effects no_alloc, no_recursion
        requires a.count >= 25 && rate >= 8 && rate <= 168 && rate % 8 == 0
        requires spos <= rate && outputLength <= out.count && outputLength <= 1_000_000_000
        ensures spos <= rate
    } {
        var o: usize = 0
        while o < outputLength invariant o <= outputLength && spos <= rate limit outputLength - o {
            if spos >= rate {
                Keccak.permute(&a)
                spos = 0
            }
            let avail: usize = rate - spos
            let left: usize = outputLength - o
            let take: usize = left < avail ? left : avail
            if (spos & 7) == 0 && (take & 7) == 0 {
                let nWords: usize = take >> 3
                let baseWord: usize = spos >> 3
                for w in 0..nWords {
                    Keccak.storeLE64(&out, at: o + w * 8, a[baseWord + w])
                }
            } else {
                for j in 0..take { out[o + j] = Keccak.stateByte(a, at: spos + j) }
            }
            spos += take
            o += take
        }
    }

    /// Keccak sponge: absorbs `msg[0..len]` at byte rate `rate`, pads with domain byte `pad`, and squeezes `outputLength` bytes.
    pub static fun sponge(_ msg: Span<u8>, len count: usize, rate: usize, pad: u8, out: inout Span<u8>, outputLength: usize)
    spec { effects no_alloc, no_recursion; requires count <= msg.count && count <= 1_000_000_000 && rate >= 8 && rate <= 168 && rate % 8 == 0 && outputLength <= out.count && outputLength <= 1_000_000_000 } {
        var a = Span<u64>(stack: 25)
        for i in 0..25 { a[i] = 0 }
        var pos: usize = 0
        Keccak.absorb(&a, &pos, rate: rate, msg, len: count)
        Keccak.finalizeSponge(&a, pos: pos, rate: rate, pad: pad)
        var spos: usize = 0
        Keccak.squeeze(&a, &spos, rate: rate, &out, outputLength: outputLength)
        ConstantTime.wipe(&a)
    }

    /// SHAKE256 (FIPS 202): `outputLength` bytes of output for `msg[0..count)`.
    pub static fun shake256(_ msg: Span<u8>, len count: usize, out: inout Span<u8>, outputLength: usize)
    spec { effects no_alloc, no_recursion; requires count <= msg.count && count <= 1_000_000_000 && outputLength <= out.count && outputLength <= 1_000_000_000 } {
        Keccak.sponge(msg, len: count, rate: 136, pad: 0x1f, &out, outputLength: outputLength)
    }
    /// SHAKE128 (FIPS 202): `outputLength` bytes of output for `msg[0..count)`.
    pub static fun shake128(_ msg: Span<u8>, len count: usize, out: inout Span<u8>, outputLength: usize)
    spec { effects no_alloc, no_recursion; requires count <= msg.count && count <= 1_000_000_000 && outputLength <= out.count && outputLength <= 1_000_000_000 } {
        Keccak.sponge(msg, len: count, rate: 168, pad: 0x1f, &out, outputLength: outputLength)
    }
    /// SHA3-256 (FIPS 202): 32-byte digest into `out[0..32)`.
    pub static fun digest256(_ msg: Span<u8>, len count: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires count <= msg.count && count <= 1_000_000_000 && out.count >= 32 } {
        Keccak.sponge(msg, len: count, rate: 136, pad: 0x06, &out, outputLength: 32)
    }
    /// SHA3-512 (FIPS 202): 64-byte digest into `out[0..64)`.
    pub static fun digest512(_ msg: Span<u8>, len count: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires count <= msg.count && count <= 1_000_000_000 && out.count >= 64 } {
        Keccak.sponge(msg, len: count, rate: 72, pad: 0x06, &out, outputLength: 64)
    }
    /// Buffer-free FIPS 202 SHA3-256 returning a 32-byte `Digest32` value struct (0 heap allocs, volatile wipe).
    pub static fun sha3Digest256(_ msg: Span<u8>) -> Digest32
    spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000_000 } {
        var out = Span<u8>(stack: 32)
        Keccak.digest256(msg, len: msg.count, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }
    /// Buffer-free FIPS 202 SHA3-512 returning a 64-byte `Digest64` value struct (0 heap allocs, volatile wipe).
    pub static fun sha3Digest512(_ msg: Span<u8>) -> Digest64
    spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000_000 } {
        var out = Span<u8>(stack: 64)
        Keccak.digest512(msg, len: msg.count, &out)
        let d: Digest64 = Digest64.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }
}

suite "FIPS 202 Keccak-f[1600] & ARMv8.2 SHA3 2-Way Parallel permute2x" {
    test "SHA3-256, SHA3-512, SHAKE128, SHAKE256 official NIST vectors" {
        var empty = Span<u8>(stack: 1)
        var d32 = Span<u8>(stack: 32)
        var d64 = Span<u8>(stack: 64)
        Keccak.digest256(empty, len: 0, &d32)
        expect(d32[0] == 0xa7 && d32[1] == 0xff && d32[31] == 0x4a)
        Keccak.digest256("abc", len: 3, &d32)
        expect(d32[0] == 0x3a && d32[1] == 0x98 && d32[31] == 0x32)
        Keccak.digest512("abc", len: 3, &d64)
        expect(d64[0] == 0xb7 && d64[1] == 0x51 && d64[63] == 0xf0)
        Keccak.shake256("abc", len: 3, &d32, outputLength: 32)
        expect(d32[0] == 0x48 && d32[1] == 0x33 && d32[31] == 0x39)
    }

    test "ARMv8.2 SHA3 EOR3/XAR permute2x matches two independent scalar Keccak.permute calls bit-for-bit" {
        var a0 = Span<u64>(stack: 25)
        var a1 = Span<u64>(stack: 25)
        var both = Span<u64>(stack: 50)
        for i in 0..25 {
            a0[i] = ((i as u64) *% 0x9E37_79B9_7F4A_7C15) ^ 0x1111_2222_3333_4444
            a1[i] = ((i as u64) *% 0xBF58_476D_1CE4_E5B9) ^ 0xAAAA_BBBB_CCCC_DDDD
            both[i * 2] = a0[i]
            both[i * 2 + 1] = a1[i]
        }
        Keccak.permute(&a0)
        Keccak.permute(&a1)
        Keccak.permute2x(&both)
        for i in 0..25 { expect(both[i * 2] == a0[i] && both[i * 2 + 1] == a1[i]) }
    }
}
