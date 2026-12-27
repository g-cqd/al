// style:disable:file lint function_body_length,cyclomatic_complexity -- FIPS 204 SHAKE128/SHAKE256 2-way ARMv8.2 parallel polynomial sampling
/// NIST FIPS 204 ML-DSA polynomial sampling (`RejNTTPoly`, `RejBoundedPoly`, `ExpandMask`, `SampleInBall`, zero heap).
proven mod al.std.crypto.ml_dsa_sample

use al.std.crypto.constant_time
use al.std.crypto.keccak
use al.std.crypto.ml_dsa_poly

/// FIPS 204 ML-DSA rejection & challenge polynomial samplers (`no_alloc`, `no_recursion`).
pub struct MLDSASample: Sendable {
    /// 2-way parallel FIPS 204 Algorithm 30 `RejNTTPoly` via ARMv8.2 SHA3 `Keccak.permute2x` (2× matrix A speedup!).
    /// Writes two polynomials into `out[off0..off0+256)` and `out[off1..off1+256)`.
    pub static fun rejNTTPoly2x(
        _ rho: Span<u8>,
        colJ0: u8, rowI0: u8, off0: usize,
        colJ1: u8, rowI1: u8, off1: usize,
        out: inout Span<i32>
    )
    spec {
        effects no_alloc, no_recursion
        requires rho.count >= 32 && off0 <= 65_536 && off0 + 256 <= out.count
        requires off1 <= 65_536 && off1 + 256 <= out.count
    } {
        var st = Span<u64>(stack: 50)
        for i in 0..50 { st[i] = 0 }
        for w in 0..4 {
            let b: usize = w * 8
            let word: u64 = (rho[b] as u64) | ((rho[b + 1] as u64) << 8)
                | ((rho[b + 2] as u64) << 16) | ((rho[b + 3] as u64) << 24)
                | ((rho[b + 4] as u64) << 32) | ((rho[b + 5] as u64) << 40)
                | ((rho[b + 6] as u64) << 48) | ((rho[b + 7] as u64) << 56)
            st[w * 2] = word
            st[w * 2 + 1] = word
        }
        st[8] = (colJ0 as u64) | ((rowI0 as u64) << 8) | 0x001f_0000
        st[9] = (colJ1 as u64) | ((rowI1 as u64) << 8) | 0x001f_0000
        st[40] = 0x8000_0000_0000_0000
        st[41] = 0x8000_0000_0000_0000

        var buf0 = Span<u8>(stack: 168)
        var buf1 = Span<u8>(stack: 168)
        var ctr0: usize = 0
        var ctr1: usize = 0
        while (ctr0 < 256 || ctr1 < 256) limit 16 invariant ctr0 <= 256 && ctr1 <= 256 {
            Keccak.permute2x(&st)
            for w in 0..21 {
                let v0: u64 = st[w * 2]
                let v1: u64 = st[w * 2 + 1]
                let o: usize = w * 8
                for k in 0..8 {
                    let sh = (k * 8) as u64
                    buf0[o + k] = ((v0 >> sh) & 0xFF) as u8
                    buf1[o + k] = ((v1 >> sh) & 0xFF) as u8
                }
            }
            var b: usize = 0
            while b + 3 <= 168 limit 56 invariant b <= 168 && ctr0 <= 256 && ctr1 <= 256 {
                if ctr0 < 256 {
                    let t0: i32 = (buf0[b] as i32) | ((buf0[b + 1] as i32) << 8) | (((buf0[b + 2] & 0x7F) as i32) << 16)
                    if t0 < 8380417 {
                        out[off0 + ctr0] = t0
                        ctr0 += 1
                    }
                }
                if ctr1 < 256 {
                    let t1: i32 = (buf1[b] as i32) | ((buf1[b + 1] as i32) << 8) | (((buf1[b + 2] & 0x7F) as i32) << 16)
                    if t1 < 8380417 {
                        out[off1 + ctr1] = t1
                        ctr1 += 1
                    }
                }
                b += 3
            }
        }
    }

    /// FIPS 204 Algorithm 30 `RejNTTPoly(rho || j || i)`: uniform polynomial in NTT domain via SHAKE128.
    pub static fun rejNTTPoly(_ rho: Span<u8>, colJ: u8, rowI: u8, out: inout Span<i32>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires rho.count >= 32 && off <= 65_536 && off + 256 <= out.count
    } {
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var pos: usize = 0
        Keccak.absorb(&st, &pos, rate: 168, rho, len: 32)
        let dom: Span<u8> = [colJ, rowI]
        Keccak.absorb(&st, &pos, rate: 168, dom, len: 2)
        Keccak.finalizeSponge(&st, pos: pos, rate: 168, pad: 0x1f)
        var spos: usize = 0
        var buf = Span<u8>(stack: 168)
        var ctr: usize = 0
        while ctr < 256 limit 64 invariant ctr <= 256 && spos <= 168 {
            Keccak.squeeze(&st, &spos, rate: 168, &buf, outputLength: 168)
            var b: usize = 0
            while b + 3 <= 168 && ctr < 256 limit 56 invariant b <= 168 && ctr <= 256 {
                let b0 = buf[b] as i32
                let b1 = buf[b + 1] as i32
                let b2 = (buf[b + 2] & 0x7F) as i32
                let t: i32 = b0 | (b1 << 8) | (b2 << 16)
                b += 3
                if t < 8380417 {
                    out[off + ctr] = t
                    ctr += 1
                }
            }
        }
    }

    @inline(always)
    private static fun pushEtaNibble(_ nib: i32, eta: i32, out: inout Span<i32>, off: usize, ctr: inout usize)
    spec { effects no_alloc, no_recursion; requires (eta == 2 || eta == 4) && off <= 65_536 && off + 256 <= out.count && ctr <= 256 } {
        if ctr >= 256 { return }
        if eta == 2 {
            if nib < 15 {
                let rem: i32 = nib -% (((205 *% nib) >> 10) *% 5)
                out[off + ctr] = 2 -% rem
                ctr += 1
            }
        } else if nib < 9 {
            out[off + ctr] = 4 -% nib
            ctr += 1
        }
    }

    /// FIPS 204 Algorithm 31 `RejBoundedPoly(rhoPrime || nonce)` for `eta == 2` (ML-DSA-44/87) or `eta == 4` (ML-DSA-65).
    pub static fun rejBoundedPoly(_ rhoPrime: Span<u8>, nonce: u16, eta: i32, out: inout Span<i32>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires rhoPrime.count >= 64 && (eta == 2 || eta == 4) && off <= 65_536 && off + 256 <= out.count
    } {
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var pos: usize = 0
        Keccak.absorb(&st, &pos, rate: 136, rhoPrime, len: 64)
        let nb: Span<u8> = [(nonce & 0xFF) as u8, ((nonce >> 8) & 0xFF) as u8]
        Keccak.absorb(&st, &pos, rate: 136, nb, len: 2)
        Keccak.finalizeSponge(&st, pos: pos, rate: 136, pad: 0x1f)
        var spos: usize = 0
        var buf = Span<u8>(stack: 136)
        var ctr: usize = 0
        while ctr < 256 limit 32 invariant ctr <= 256 && spos <= 136 {
            Keccak.squeeze(&st, &spos, rate: 136, &buf, outputLength: 136)
            for b in 0..136 {
                let byteVal: u8 = buf[b]
                MLDSASample.pushEtaNibble((byteVal & 0x0F) as i32, eta: eta, &out, off: off, &ctr)
                MLDSASample.pushEtaNibble(((byteVal >> 4) & 0x0F) as i32, eta: eta, &out, off: off, &ctr)
            }
        }
        ConstantTime.wipe(&st)
        ConstantTime.wipe(&buf)
    }

    /// FIPS 204 Algorithm 29 `SampleInBall(cTilde)` outputting challenge polynomial `c` with `tau` nonzeros in `{-1, +1}`.
    pub static fun sampleInBall(_ cTilde: Span<u8>, cLen: usize, tau: usize, out: inout Span<i32>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires cLen <= cTilde.count && (cLen == 32 || cLen == 48 || cLen == 64)
        requires tau >= 1 && tau <= 60 && off <= 65_536 && off + 256 <= out.count
    } {
        for i in 0..256 { out[off + i] = 0 }
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var pos: usize = 0
        Keccak.absorb(&st, &pos, rate: 136, cTilde, len: cLen)
        Keccak.finalizeSponge(&st, pos: pos, rate: 136, pad: 0x1f)
        var spos: usize = 0
        var signBytes = Span<u8>(stack: 8)
        Keccak.squeeze(&st, &spos, rate: 136, &signBytes, outputLength: 8)
        var signs: u64 = 0
        for i in 0..8 { signs |= (signBytes[i] as u64) << ((i * 8) as u64) }
        var oneByte = Span<u8>(stack: 1)
        let startIdx: usize = 256 - tau
        for i in startIdx..256 {
            var j: usize = 256
            while j > i limit 256 invariant spos <= 136 {
                Keccak.squeeze(&st, &spos, rate: 136, &oneByte, outputLength: 1)
                j = oneByte[0] as usize
            }
            out[off + i] = out[off + j]
            out[off + j] = 1 -% (2 *% ((signs & 1) as i32))
            signs = signs >> 1
        }
    }

    /// 2-way parallel FIPS 204 Algorithm 34 `ExpandMask` via ARMv8.2 SHA3 `Keccak.permute2x`.
    /// Samples two mask polynomials `y` into `out[off0..off0+256)` and `out[off1..off1+256)`.
    pub static fun expandMaskPoly2x(
        _ rhoPrime: Span<u8>,
        nonce0: u16, off0: usize,
        nonce1: u16, off1: usize,
        gamma1Bits: usize,
        out: inout Span<i32>
    )
    spec {
        effects no_alloc, no_recursion
        requires rhoPrime.count >= 64 && (gamma1Bits == 17 || gamma1Bits == 19)
        requires off0 <= 65_536 && off0 + 256 <= out.count && off1 <= 65_536 && off1 + 256 <= out.count
    } {
        var st = Span<u64>(stack: 50)
        for i in 0..50 { st[i] = 0 }
        for w in 0..8 {
            let b: usize = w * 8
            let word: u64 = (rhoPrime[b] as u64) | ((rhoPrime[b + 1] as u64) << 8)
                | ((rhoPrime[b + 2] as u64) << 16) | ((rhoPrime[b + 3] as u64) << 24)
                | ((rhoPrime[b + 4] as u64) << 32) | ((rhoPrime[b + 5] as u64) << 40)
                | ((rhoPrime[b + 6] as u64) << 48) | ((rhoPrime[b + 7] as u64) << 56)
            st[w * 2] = word
            st[w * 2 + 1] = word
        }
        // Bytes 64..65 = nonce, byte 66 = 0x1f (SHAKE256 pad), byte 135 = 0x80 (lane 16, top byte)
        st[16] = (nonce0 as u64) | 0x001f_0000
        st[17] = (nonce1 as u64) | 0x001f_0000
        st[32] = 0x8000_0000_0000_0000
        st[33] = 0x8000_0000_0000_0000

        let byteLen: usize = gamma1Bits == 17 ? 576 : 640
        var buf0 = Span<u8>(stack: 680)
        var buf1 = Span<u8>(stack: 680)
        let blocks: usize = 5 // 5 * 136 = 680 >= 640
        for blk in 0..blocks {
            Keccak.permute2x(&st)
            let base: usize = blk * 136
            for w in 0..17 {
                let v0: u64 = st[w * 2]
                let v1: u64 = st[w * 2 + 1]
                let o: usize = base + w * 8
                for k in 0..8 {
                    let sh = (k * 8) as u64
                    buf0[o + k] = ((v0 >> sh) & 0xFF) as u8
                    buf1[o + k] = ((v1 >> sh) & 0xFF) as u8
                }
            }
        }
        MLDSAPoly.unpackZ(buf0[0..byteLen], at: 0, gamma1Bits: gamma1Bits, &out, off: off0)
        MLDSAPoly.unpackZ(buf1[0..byteLen], at: 0, gamma1Bits: gamma1Bits, &out, off: off1)
        ConstantTime.wipe(&st)
        ConstantTime.wipe(&buf0)
        ConstantTime.wipe(&buf1)
    }

    /// FIPS 204 Algorithm 34 `ExpandMask` sampling one polynomial `y` in `[-(gamma1-1), gamma1]`.
    pub static fun expandMaskPoly(_ rhoPrime: Span<u8>, nonce: u16, gamma1Bits: usize, out: inout Span<i32>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires rhoPrime.count >= 64 && (gamma1Bits == 17 || gamma1Bits == 19) && off <= 65_536 && off + 256 <= out.count
    } {
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var pos: usize = 0
        Keccak.absorb(&st, &pos, rate: 136, rhoPrime, len: 64)
        let nb: Span<u8> = [(nonce & 0xFF) as u8, ((nonce >> 8) & 0xFF) as u8]
        Keccak.absorb(&st, &pos, rate: 136, nb, len: 2)
        Keccak.finalizeSponge(&st, pos: pos, rate: 136, pad: 0x1f)
        var spos: usize = 0
        var buf = Span<u8>(stack: 640)
        let byteLen: usize = gamma1Bits == 17 ? 576 : 640
        Keccak.squeeze(&st, &spos, rate: 136, &buf, outputLength: byteLen)
        MLDSAPoly.unpackZ(buf, at: 0, gamma1Bits: gamma1Bits, &out, off: off)
        ConstantTime.wipe(&st)
        ConstantTime.wipe(&buf)
    }

}

suite "FIPS 204 ML-DSA SampleInBall Weight & Range Tests" {
    test "SampleInBall produces exact Hamming weight tau in {-1, +1}" {
        var seed = Span<u8>(stack: 32)
        for i in 0..32 { seed[i] = (i + 1) as u8 }
        var c = Span<i32>(stack: 256)
        MLDSASample.sampleInBall(seed, cLen: 32, tau: 39, &c, at: 0)
        var weight: usize = 0
        for i in 0..256 {
            expect(c[i] == -1 || c[i] == 0 || c[i] == 1)
            if c[i] != 0 { weight += 1 }
        }
        expect(weight == 39)
    }
}
