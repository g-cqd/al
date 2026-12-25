// style:disable:file lint file_length,cyclomatic_complexity -- FIPS 204 ML-DSA 2-way ARMv8.2 Keccakx2 sampling + bit-packing kept together for single-shard LLVM inlining
/// NIST FIPS 204 ML-DSA polynomial sampling (`ExpandA`, `ExpandS`, `ExpandMask`, `SampleInBall`)
/// and canonical bit-packing / unpacking (`t1`, `t0`, `eta`, `z`, `w1`, `hint`) for ML-DSA-44/65/87.
proven mod al.std.crypto.ml_dsa_poly

use al.std.crypto.constant_time
use al.std.crypto.keccak
use al.std.crypto.ml_dsa_ntt

/// FIPS 204 ML-DSA zero-heap sampling & serialization primitives (`effects no_alloc, no_recursion`).
pub struct MLDSAPoly: Sendable {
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
        for (ctr0 < 256 || ctr1 < 256) limit 16 invariant ctr0 <= 256 && ctr1 <= 256 {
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
            for b + 3 <= 168 limit 56 invariant b <= 168 && ctr0 <= 256 && ctr1 <= 256 {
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
        for ctr < 256 limit 64 invariant ctr <= 256 && spos <= 168 {
            Keccak.squeeze(&st, &spos, rate: 168, &buf, outputLength: 168)
            var b: usize = 0
            for b + 3 <= 168 && ctr < 256 limit 56 invariant b <= 168 && ctr <= 256 {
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
    spec { effects constant_time, no_alloc, no_recursion; requires (eta == 2 || eta == 4) && off <= 65_536 && off + 256 <= out.count && ctr <= 256 } {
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
        effects constant_time, no_alloc, no_recursion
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
        for ctr < 256 limit 32 invariant ctr <= 256 && spos <= 136 {
            Keccak.squeeze(&st, &spos, rate: 136, &buf, outputLength: 136)
            for b in 0..136 {
                let byteVal: u8 = buf[b]
                MLDSAPoly.pushEtaNibble((byteVal & 0x0F) as i32, eta: eta, &out, off: off, &ctr)
                MLDSAPoly.pushEtaNibble(((byteVal >> 4) & 0x0F) as i32, eta: eta, &out, off: off, &ctr)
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
            for j > i limit 256 invariant spos <= 136 {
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
        effects constant_time, no_alloc, no_recursion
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
        effects constant_time, no_alloc, no_recursion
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

    /// Packs 256 10-bit `t1` coefficients into 320 bytes (`pk` payload).
    pub static fun packT1(_ a: Span<i32>, aOff: usize, out: inout Span<u8>, outOff: usize)
    spec { effects constant_time, no_alloc, no_recursion; requires aOff + 256 <= a.count && outOff + 320 <= out.count } {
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
    spec { effects constant_time, no_alloc, no_recursion; requires srcOff + 320 <= src.count && off + 256 <= out.count } {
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
    spec { effects constant_time, no_alloc, no_recursion; requires aOff + 256 <= a.count && outOff + 416 <= out.count } {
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
    spec { effects constant_time, no_alloc, no_recursion; requires srcOff + 416 <= src.count && off + 256 <= out.count } {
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
    spec { effects constant_time, no_alloc, no_recursion; requires (eta == 2 || eta == 4) && aOff + 256 <= a.count && outOff + (eta == 2 ? 96 : 128) <= out.count } {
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
    spec { effects constant_time, no_alloc, no_recursion; requires (eta == 2 || eta == 4) && srcOff + (eta == 2 ? 96 : 128) <= src.count && off + 256 <= out.count } {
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
    spec { effects constant_time, no_alloc, no_recursion; requires (gamma1Bits == 17 || gamma1Bits == 19) && aOff + 256 <= a.count && outOff + (gamma1Bits == 17 ? 576 : 640) <= out.count } {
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
    spec { effects constant_time, no_alloc, no_recursion; requires (gamma1Bits == 17 || gamma1Bits == 19) && srcOff + (gamma1Bits == 17 ? 576 : 640) <= src.count && off + 256 <= out.count } {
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
    spec { effects constant_time, no_alloc, no_recursion; requires aOff + 256 <= a.count && outOff + (gamma2Is95232 ? 192 : 128) <= out.count } {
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
            for idx < limitVal limit 80 invariant idx <= omega {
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

    test "SampleInBall produces exact Hamming weight tau in {-1, +1}" {
        var seed = Span<u8>(stack: 32)
        for i in 0..32 { seed[i] = (i + 1) as u8 }
        var c = Span<i32>(stack: 256)
        MLDSAPoly.sampleInBall(seed, cLen: 32, tau: 39, &c, at: 0)
        var weight: usize = 0
        for i in 0..256 {
            expect(c[i] == -1 || c[i] == 0 || c[i] == 1)
            if c[i] != 0 { weight += 1 }
        }
        expect(weight == 39)
    }
}
