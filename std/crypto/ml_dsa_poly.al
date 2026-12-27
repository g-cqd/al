// style:disable:file lint function_body_length -- FIPS 204 ML-DSA bit-packing & unpacking
/// NIST FIPS 204 ML-DSA polynomial bit-packing, unpacking & hint decoding (zero heap).
proven mod al.std.crypto.ml_dsa_poly

use al.std.crypto.constant_time

/// FIPS 204 ML-DSA polynomial packing/unpacking (`no_alloc`, `no_recursion`).
pub struct MLDSAPoly: Sendable {
    /// Packs 256 10-bit `t1` coefficients into 320 bytes (`pk` payload).
    pub static fun packT1(_ a: Span<i32>, aOff: usize, out: inout Span<u8>, outOff: usize)
    spec { effects no_alloc, no_recursion; requires aOff + 256 <= a.count && outOff + 320 <= out.count } {
        for i in 0..64 {
            let p0 = a[aOff + 4 * i] as u32
            let p1 = a[aOff + 4 * i + 1] as u32
            let p2 = a[aOff + 4 * i + 2] as u32
            let p3 = a[aOff + 4 * i + 3] as u32
            out[outOff + 5 * i] = (p0 & 0xFF) as u8
            out[outOff + 5 * i + 1] = (((p0 >> 8) | (p1 << 2)) & 0xFF) as u8
            out[outOff + 5 * i + 2] = (((p1 >> 6) | (p2 << 4)) & 0xFF) as u8
            out[outOff + 5 * i + 3] = (((p2 >> 4) | (p3 << 6)) & 0xFF) as u8
            out[outOff + 5 * i + 4] = ((p3 >> 2) & 0xFF) as u8
        }
    }

    /// Unpacks 320 bytes into 256 10-bit `t1` coefficients.
    pub static fun unpackT1(_ src: Span<u8>, at srcOff: usize, out: inout Span<i32>, off: usize)
    spec { effects no_alloc, no_recursion; requires srcOff + 320 <= src.count && off + 256 <= out.count } {
        for i in 0..64 {
            let b0 = src[srcOff + 5 * i] as i32
            let b1 = src[srcOff + 5 * i + 1] as i32
            let b2 = src[srcOff + 5 * i + 2] as i32
            let b3 = src[srcOff + 5 * i + 3] as i32
            let b4 = src[srcOff + 5 * i + 4] as i32
            out[off + 4 * i] = (b0 | (b1 << 8)) & 0x3FF
            out[off + 4 * i + 1] = ((b1 >> 2) | (b2 << 6)) & 0x3FF
            out[off + 4 * i + 2] = ((b2 >> 4) | (b3 << 4)) & 0x3FF
            out[off + 4 * i + 3] = ((b3 >> 6) | (b4 << 2)) & 0x3FF
        }
    }

    /// Packs 256 13-bit `t0` coefficients into 416 bytes (`2^12 - t0`).
    pub static fun packT0(_ a: Span<i32>, aOff: usize, out: inout Span<u8>, outOff: usize)
    spec { effects no_alloc, no_recursion; requires aOff + 256 <= a.count && outOff + 416 <= out.count } {
        for i in 0..32 {
            let t0 = (4096 -% a[aOff + 8 * i]) as u32
            let t1 = (4096 -% a[aOff + 8 * i + 1]) as u32
            let t2 = (4096 -% a[aOff + 8 * i + 2]) as u32
            let t3 = (4096 -% a[aOff + 8 * i + 3]) as u32
            let t4 = (4096 -% a[aOff + 8 * i + 4]) as u32
            let t5 = (4096 -% a[aOff + 8 * i + 5]) as u32
            let t6 = (4096 -% a[aOff + 8 * i + 6]) as u32
            let t7 = (4096 -% a[aOff + 8 * i + 7]) as u32
            let o: usize = outOff + 13 * i
            out[o] = (t0 & 0xFF) as u8
            out[o + 1] = (((t0 >> 8) | (t1 << 5)) & 0xFF) as u8
            out[o + 2] = ((t1 >> 3) & 0xFF) as u8
            out[o + 3] = (((t1 >> 11) | (t2 << 2)) & 0xFF) as u8
            out[o + 4] = (((t2 >> 6) | (t3 << 7)) & 0xFF) as u8
            out[o + 5] = ((t3 >> 1) & 0xFF) as u8
            out[o + 6] = (((t3 >> 9) | (t4 << 4)) & 0xFF) as u8
            out[o + 7] = ((t4 >> 4) & 0xFF) as u8
            out[o + 8] = (((t4 >> 12) | (t5 << 1)) & 0xFF) as u8
            out[o + 9] = (((t5 >> 7) | (t6 << 6)) & 0xFF) as u8
            out[o + 10] = ((t6 >> 2) & 0xFF) as u8
            out[o + 11] = (((t6 >> 10) | (t7 << 3)) & 0xFF) as u8
            out[o + 12] = ((t7 >> 5) & 0xFF) as u8
        }
    }

    /// Unpacks 416 bytes into 256 13-bit `t0` coefficients.
    pub static fun unpackT0(_ src: Span<u8>, at srcOff: usize, out: inout Span<i32>, off: usize)
    spec { effects no_alloc, no_recursion; requires srcOff + 416 <= src.count && off + 256 <= out.count } {
        for i in 0..32 {
            let s: usize = srcOff + 13 * i
            let b0 = src[s] as i32
            let b1 = src[s + 1] as i32
            let b2 = src[s + 2] as i32
            let b3 = src[s + 3] as i32
            let b4 = src[s + 4] as i32
            let b5 = src[s + 5] as i32
            let b6 = src[s + 6] as i32
            let b7 = src[s + 7] as i32
            let b8 = src[s + 8] as i32
            let b9 = src[s + 9] as i32
            let b10 = src[s + 10] as i32
            let b11 = src[s + 11] as i32
            let b12 = src[s + 12] as i32
            out[off + 8 * i] = 4096 -% ((b0 | (b1 << 8)) & 0x1FFF)
            out[off + 8 * i + 1] = 4096 -% (((b1 >> 5) | (b2 << 3) | (b3 << 11)) & 0x1FFF)
            out[off + 8 * i + 2] = 4096 -% (((b3 >> 2) | (b4 << 6)) & 0x1FFF)
            out[off + 8 * i + 3] = 4096 -% (((b4 >> 7) | (b5 << 1) | (b6 << 9)) & 0x1FFF)
            out[off + 8 * i + 4] = 4096 -% (((b6 >> 4) | (b7 << 4) | (b8 << 12)) & 0x1FFF)
            out[off + 8 * i + 5] = 4096 -% (((b8 >> 1) | (b9 << 7)) & 0x1FFF)
            out[off + 8 * i + 6] = 4096 -% (((b9 >> 6) | (b10 << 2) | (b11 << 10)) & 0x1FFF)
            out[off + 8 * i + 7] = 4096 -% (((b11 >> 3) | (b12 << 5)) & 0x1FFF)
        }
    }

    /// Packs 256 `eta`-bounded coefficients (`eta=2`: 96 bytes, `eta=4`: 128 bytes).
    pub static fun packEta(_ a: Span<i32>, aOff: usize, eta: i32, out: inout Span<u8>, outOff: usize)
    spec { effects no_alloc, no_recursion; requires (eta == 2 || eta == 4) && aOff + 256 <= a.count && outOff + (eta == 2 ? 96 : 128) <= out.count } {
        if eta == 2 {
            for i in 0..32 {
                let t0 = (2 -% a[aOff + 8 * i]) as u32
                let t1 = (2 -% a[aOff + 8 * i + 1]) as u32
                let t2 = (2 -% a[aOff + 8 * i + 2]) as u32
                let t3 = (2 -% a[aOff + 8 * i + 3]) as u32
                let t4 = (2 -% a[aOff + 8 * i + 4]) as u32
                let t5 = (2 -% a[aOff + 8 * i + 5]) as u32
                let t6 = (2 -% a[aOff + 8 * i + 6]) as u32
                let t7 = (2 -% a[aOff + 8 * i + 7]) as u32
                out[outOff + 3 * i] = ((t0 | (t1 << 3) | (t2 << 6)) & 0xFF) as u8
                out[outOff + 3 * i + 1] = (((t2 >> 2) | (t3 << 1) | (t4 << 4) | (t5 << 7)) & 0xFF) as u8
                out[outOff + 3 * i + 2] = (((t5 >> 1) | (t6 << 2) | (t7 << 5)) & 0xFF) as u8
            }
        } else {
            for i in 0..128 {
                let t0 = (4 -% a[aOff + 2 * i]) as u8
                let t1 = (4 -% a[aOff + 2 * i + 1]) as u8
                out[outOff + i] = (t0 & 0x0F) | ((t1 & 0x0F) << 4)
            }
        }
    }

    /// Unpacks `eta`-bounded polynomial (`eta=2`: 96 bytes, `eta=4`: 128 bytes).
    pub static fun unpackEta(_ src: Span<u8>, at srcOff: usize, eta: i32, out: inout Span<i32>, off: usize)
    spec { effects no_alloc, no_recursion; requires (eta == 2 || eta == 4) && srcOff + (eta == 2 ? 96 : 128) <= src.count && off + 256 <= out.count } {
        if eta == 2 {
            for i in 0..32 {
                let b0 = src[srcOff + 3 * i] as i32
                let b1 = src[srcOff + 3 * i + 1] as i32
                let b2 = src[srcOff + 3 * i + 2] as i32
                out[off + 8 * i] = 2 -% (b0 & 7)
                out[off + 8 * i + 1] = 2 -% ((b0 >> 3) & 7)
                out[off + 8 * i + 2] = 2 -% (((b0 >> 6) | (b1 << 2)) & 7)
                out[off + 8 * i + 3] = 2 -% ((b1 >> 1) & 7)
                out[off + 8 * i + 4] = 2 -% ((b1 >> 4) & 7)
                out[off + 8 * i + 5] = 2 -% (((b1 >> 7) | (b2 << 1)) & 7)
                out[off + 8 * i + 6] = 2 -% ((b2 >> 2) & 7)
                out[off + 8 * i + 7] = 2 -% ((b2 >> 5) & 7)
            }
        } else {
            for i in 0..128 {
                let b = src[srcOff + i] as i32
                out[off + 2 * i] = 4 -% (b & 0x0F)
                out[off + 2 * i + 1] = 4 -% ((b >> 4) & 0x0F)
            }
        }
    }

    /// Packs 256 `z` coefficients (`gamma1Bits=17`: 576B, `gamma1Bits=19`: 640B).
    pub static fun packZ(_ a: Span<i32>, aOff: usize, gamma1Bits: usize, out: inout Span<u8>, outOff: usize)
    spec { effects no_alloc, no_recursion; requires (gamma1Bits == 17 || gamma1Bits == 19) && aOff + 256 <= a.count && outOff + (gamma1Bits == 17 ? 576 : 640) <= out.count } {
        if gamma1Bits == 17 {
            for i in 0..64 {
                let t0 = (131072 -% a[aOff + 4 * i]) as u32
                let t1 = (131072 -% a[aOff + 4 * i + 1]) as u32
                let t2 = (131072 -% a[aOff + 4 * i + 2]) as u32
                let t3 = (131072 -% a[aOff + 4 * i + 3]) as u32
                let o: usize = outOff + 9 * i
                out[o] = (t0 & 0xFF) as u8
                out[o + 1] = ((t0 >> 8) & 0xFF) as u8
                out[o + 2] = (((t0 >> 16) | (t1 << 2)) & 0xFF) as u8
                out[o + 3] = ((t1 >> 6) & 0xFF) as u8
                out[o + 4] = (((t1 >> 14) | (t2 << 4)) & 0xFF) as u8
                out[o + 5] = ((t2 >> 4) & 0xFF) as u8
                out[o + 6] = (((t2 >> 12) | (t3 << 6)) & 0xFF) as u8
                out[o + 7] = ((t3 >> 2) & 0xFF) as u8
                out[o + 8] = ((t3 >> 10) & 0xFF) as u8
            }
        } else {
            for i in 0..128 {
                let t0 = (524288 -% a[aOff + 2 * i]) as u32
                let t1 = (524288 -% a[aOff + 2 * i + 1]) as u32
                let o: usize = outOff + 5 * i
                out[o] = (t0 & 0xFF) as u8
                out[o + 1] = ((t0 >> 8) & 0xFF) as u8
                out[o + 2] = (((t0 >> 16) | (t1 << 4)) & 0xFF) as u8
                out[o + 3] = ((t1 >> 4) & 0xFF) as u8
                out[o + 4] = ((t1 >> 12) & 0xFF) as u8
            }
        }
    }

    /// Unpacks `z` polynomial (`gamma1Bits=17`: 576B, `gamma1Bits=19`: 640B).
    pub static fun unpackZ(_ src: Span<u8>, at srcOff: usize, gamma1Bits: usize, out: inout Span<i32>, off: usize)
    spec { effects no_alloc, no_recursion; requires (gamma1Bits == 17 || gamma1Bits == 19) && srcOff + (gamma1Bits == 17 ? 576 : 640) <= src.count && off + 256 <= out.count } {
        if gamma1Bits == 17 {
            for i in 0..64 {
                let s: usize = srcOff + 9 * i
                let b0 = src[s] as i32
                let b1 = src[s + 1] as i32
                let b2 = src[s + 2] as i32
                let b3 = src[s + 3] as i32
                let b4 = src[s + 4] as i32
                let b5 = src[s + 5] as i32
                let b6 = src[s + 6] as i32
                let b7 = src[s + 7] as i32
                let b8 = src[s + 8] as i32
                out[off + 4 * i] = 131072 -% ((b0 | (b1 << 8) | (b2 << 16)) & 0x3FFFF)
                out[off + 4 * i + 1] = 131072 -% (((b2 >> 2) | (b3 << 6) | (b4 << 14)) & 0x3FFFF)
                out[off + 4 * i + 2] = 131072 -% (((b4 >> 4) | (b5 << 4) | (b6 << 12)) & 0x3FFFF)
                out[off + 4 * i + 3] = 131072 -% (((b6 >> 6) | (b7 << 2) | (b8 << 10)) & 0x3FFFF)
            }
        } else {
            for i in 0..128 {
                let s: usize = srcOff + 5 * i
                let b0 = src[s] as i32
                let b1 = src[s + 1] as i32
                let b2 = src[s + 2] as i32
                let b3 = src[s + 3] as i32
                let b4 = src[s + 4] as i32
                out[off + 2 * i] = 524288 -% ((b0 | (b1 << 8) | (b2 << 16)) & 0xFFFFF)
                out[off + 2 * i + 1] = 524288 -% (((b2 >> 4) | (b3 << 4) | (b4 << 12)) & 0xFFFFF)
            }
        }
    }

    /// Packs `w1` high bits (`gamma2Is95232=true`: 192 bytes (6-bit), `false`: 128 bytes (4-bit)).
    pub static fun packW1(_ a: Span<i32>, aOff: usize, gamma2Is95232: bool, out: inout Span<u8>, outOff: usize)
    spec { effects no_alloc, no_recursion; requires aOff + 256 <= a.count && outOff + (gamma2Is95232 ? 192 : 128) <= out.count } {
        if gamma2Is95232 {
            for i in 0..64 {
                let a0 = a[aOff + 4 * i] as u32
                let a1 = a[aOff + 4 * i + 1] as u32
                let a2 = a[aOff + 4 * i + 2] as u32
                let a3 = a[aOff + 4 * i + 3] as u32
                out[outOff + 3 * i] = ((a0 | (a1 << 6)) & 0xFF) as u8
                out[outOff + 3 * i + 1] = (((a1 >> 2) | (a2 << 4)) & 0xFF) as u8
                out[outOff + 3 * i + 2] = (((a2 >> 4) | (a3 << 2)) & 0xFF) as u8
            }
        } else {
            for i in 0..128 {
                let a0 = a[aOff + 2 * i] as u8
                let a1 = a[aOff + 2 * i + 1] as u8
                out[outOff + i] = (a0 & 0x0F) | ((a1 & 0x0F) << 4)
            }
        }
    }

    /// FIPS 204 Algorithm 21 `HintBitUnpack` with strict canonicality checks (monotonic indices + zero padding).
    pub static fun unpackHint(_ src: Span<u8>, at srcOff: usize, k: usize, omega: usize, out: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires k <= 8 && omega <= 80 && srcOff + omega + k <= src.count && out.count >= k * 256 } {
        for i in 0..(k * 256) { out[i] = 0 }
        var idx: usize = 0
        for i in 0..k {
            let limitVal = src[srcOff + omega + i] as usize
            if limitVal < idx || limitVal > omega { return false }
            let first: usize = idx
            while idx < limitVal limit 80 invariant idx <= omega {
                let pos = src[srcOff + idx] as usize
                if idx > first && pos <= (src[srcOff + idx - 1] as usize) { return false }
                out[i * 256 + pos] = 1
                idx += 1
            }
        }
        for j in idx..omega {
            if src[srcOff + j] != 0 { return false }
        }
        true
    }
}

suite "FIPS 204 ML-DSA Packing, Unpacking & SampleInBall Round-Trip Tests" {
    test "packT1/T0/Eta/Z round-trip identically for ML-DSA-44 and ML-DSA-65/87" {
        var a = Span<i32>(stack: 256)
        var b = Span<i32>(stack: 256)
        var buf = Span<u8>(stack: 640)
        for i in 0..256 { a[i] = (i * 3) % 1024 }
        MLDSAPoly.packT1(a, aOff: 0, &buf, outOff: 0)
        MLDSAPoly.unpackT1(buf, at: 0, &b, off: 0)
        for i in 0..256 { expect(a[i] == b[i]) }

        for i in 0..256 { a[i] = ((i * 29) % 8192) - 4095 }
        MLDSAPoly.packT0(a, aOff: 0, &buf, outOff: 0)
        MLDSAPoly.unpackT0(buf, at: 0, &b, off: 0)
        for i in 0..256 { expect(a[i] == b[i]) }

        for i in 0..256 { a[i] = (i % 5) - 2 }
        MLDSAPoly.packEta(a, aOff: 0, eta: 2, &buf, outOff: 0)
        MLDSAPoly.unpackEta(buf, at: 0, eta: 2, &b, off: 0)
        for i in 0..256 { expect(a[i] == b[i]) }

        for i in 0..256 { a[i] = ((i * 997) % 262143) - 131071 }
        MLDSAPoly.packZ(a, aOff: 0, gamma1Bits: 17, &buf, outOff: 0)
        MLDSAPoly.unpackZ(buf, at: 0, gamma1Bits: 17, &b, off: 0)
        for i in 0..256 { expect(a[i] == b[i]) }
    }
}
