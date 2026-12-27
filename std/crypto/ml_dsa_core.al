// style:disable:file lint function_body_length -- FIPS 204 ML-DSA matrix expansion, hints & w1 reconstruction
/// NIST FIPS 204 ML-DSA core matrix/vector arithmetic, challenge hashing, hints & `w1` reconstruction (zero heap).
proven mod al.std.crypto.ml_dsa_core

use al.std.crypto.constant_time
use al.std.crypto.keccak
use al.std.crypto.ml_dsa_ntt
use al.std.crypto.ml_dsa_poly
use al.std.crypto.ml_dsa_sample

/// Internal FIPS 204 ML-DSA matrix, norm-check, hint, and verification helpers (`no_alloc`, `no_recursion`).
pub struct MLDSACore: Sendable {
    pub static fun loadParams(level: usize, params: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires (level == 44 || level == 65 || level == 87) && params.count >= 8 } {
        let p44: Span<usize> = [4, 4, 2, 39, 78, 17, 80, 32]
        let p65: Span<usize> = [6, 5, 4, 49, 196, 19, 55, 48]
        let p87: Span<usize> = [8, 7, 2, 60, 120, 19, 75, 64]
        for i in 0..8 {
            params[i] = level == 44 ? p44[i] : (level == 65 ? p65[i] : p87[i])
        }
    }

    pub static fun computeMu(
        _ tr: Span<u8>,
        _ msg: Span<u8>, msgLen: usize,
        _ ctx: Span<u8>, ctxLen: usize,
        pure: bool,
        muOut: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires tr.count >= 64 && msgLen <= msg.count && msgLen <= 1_000_000_000
        requires ctxLen <= ctx.count && ctxLen <= 255 && muOut.count >= 64
    } {
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var pos: usize = 0
        Keccak.absorb(&st, &pos, rate: 136, tr, len: 64)
        if pure {
            let hdr: Span<u8> = [0, ctxLen as u8]
            Keccak.absorb(&st, &pos, rate: 136, hdr, len: 2)
            if ctxLen > 0 { Keccak.absorb(&st, &pos, rate: 136, ctx, len: ctxLen) }
        }
        Keccak.absorb(&st, &pos, rate: 136, msg, len: msgLen)
        Keccak.finalizeSponge(&st, pos: pos, rate: 136, pad: 0x1f)
        var spos: usize = 0
        Keccak.squeeze(&st, &spos, rate: 136, &muOut, outputLength: 64)
        ConstantTime.wipe(&st)
    }

    pub static fun hashChallenge(
        _ mu: Span<u8>, _ w1Packed: Span<u8>, w1Len: usize, cLen: usize, cOut: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires mu.count >= 64 && w1Len <= w1Packed.count && cLen <= cOut.count && cLen <= 64
    } {
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var pos: usize = 0
        Keccak.absorb(&st, &pos, rate: 136, mu, len: 64)
        Keccak.absorb(&st, &pos, rate: 136, w1Packed, len: w1Len)
        Keccak.finalizeSponge(&st, pos: pos, rate: 136, pad: 0x1f)
        var spos: usize = 0
        Keccak.squeeze(&st, &spos, rate: 136, &cOut, outputLength: cLen)
    }

    pub static fun expandMatrixA(_ rho: Span<u8>, k: usize, l: usize, matA: inout Span<i32>)
    spec { effects no_alloc, no_recursion; requires rho.count >= 32 && k <= 8 && l <= 7 && matA.count >= k * l * 256 } {
        var idx: usize = 0
        let total: usize = k * l
        while idx + 2 <= total limit 56 invariant idx <= total {
            let i0: usize = idx / l
            let j0: usize = idx % l
            let i1: usize = (idx + 1) / l
            let j1: usize = (idx + 1) % l
            MLDSASample.rejNTTPoly2x(
                rho,
                colJ0: j0 as u8, rowI0: i0 as u8, off0: idx * 256,
                colJ1: j1 as u8, rowI1: i1 as u8, off1: (idx + 1) * 256,
                &matA
            )
            idx += 2
        }
        if idx < total {
            let i0: usize = idx / l
            let j0: usize = idx % l
            MLDSASample.rejNTTPoly(rho, colJ: j0 as u8, rowI: i0 as u8, &matA, at: idx * 256)
        }
    }

    pub static fun matVecMulCached(
        _ matA: Span<i32>, _ vecHat: Span<i32>, k: usize, l: usize, _ zetas: Span<i32>, outVec: inout Span<i32>
    )
    spec {
        effects no_alloc, no_recursion
        requires k >= 1 && k <= 8 && l >= 1 && l <= 7 && zetas.count >= 256
        requires matA.count >= k * l * 256 && vecHat.count >= l * 256 && outVec.count >= k * 256
    } {
        for i in 0..k {
            let rowOff: usize = i * 256
            for n in 0..256 { outVec[rowOff + n] = 0 }
            for j in 0..l {
                MLDSARing.pointwiseMac(&outVec, cOff: rowOff, matA, aOff: (i * l + j) * 256, vecHat, bOff: j * 256)
            }
            MLDSARing.polyReduce(&outVec, at: rowOff)
            MLDSARing.invNttToMont(&outVec, at: rowOff, zetas)
        }
    }

    pub static fun matVecMul(
        _ rho: Span<u8>, _ vecHat: Span<i32>, k: usize, l: usize, _ zetas: Span<i32>, outVec: inout Span<i32>
    )
    spec {
        effects no_alloc, no_recursion
        requires rho.count >= 32 && k >= 1 && k <= 8 && l >= 1 && l <= 7 && zetas.count >= 256
        requires vecHat.count >= l * 256 && outVec.count >= k * 256
    } {
        var aPair = Span<i32>(stack: 512)
        for i in 0..k {
            let rowOff: usize = i * 256
            for n in 0..256 { outVec[rowOff + n] = 0 }
            var j: usize = 0
            while j + 2 <= l limit 4 invariant j <= l {
                MLDSASample.rejNTTPoly2x(
                    rho,
                    colJ0: j as u8, rowI0: i as u8, off0: 0,
                    colJ1: (j + 1) as u8, rowI1: i as u8, off1: 256,
                    &aPair
                )
                MLDSARing.pointwiseMac(&outVec, cOff: rowOff, aPair, aOff: 0, vecHat, bOff: j * 256)
                MLDSARing.pointwiseMac(&outVec, cOff: rowOff, aPair, aOff: 256, vecHat, bOff: (j + 1) * 256)
                j += 2
            }
            if j < l {
                MLDSASample.rejNTTPoly(rho, colJ: j as u8, rowI: i as u8, &aPair, at: 0)
                MLDSARing.pointwiseMac(&outVec, cOff: rowOff, aPair, aOff: 0, vecHat, bOff: j * 256)
            }
            MLDSARing.polyReduce(&outVec, at: rowOff)
            MLDSARing.invNttToMont(&outVec, at: rowOff, zetas)
        }
    }

    pub static fun buildHints(
        k: usize, omega: usize, gamma2: i32, g2Is95: bool,
        _ cHat: Span<i32>, _ t0Hat: Span<i32>, _ wVec: Span<i32>, _ cs2: Span<i32>,
        _ zetas: Span<i32>, hintBytes: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires k <= 8 && omega <= 80 && cHat.count >= 256 && t0Hat.count >= 2048
        requires wVec.count >= 2048 && cs2.count >= 2048 && zetas.count >= 256 && hintBytes.count >= 96
    } {
        for i in 0..96 { hintBytes[i] = 0 }
        var tmp = Span<i32>(stack: 256)
        var hCount: usize = 0
        for i in 0..k {
            MLDSARing.pointwiseMul(&tmp, cOff: 0, cHat, aOff: 0, t0Hat, bOff: i * 256)
            MLDSARing.invNttToMont(&tmp, at: 0, zetas)
            MLDSARing.polyReduce(&tmp, at: 0)
            if !MLDSARing.checkNorm(tmp, at: 0, bound: gamma2) {
                ConstantTime.wipe(&tmp)
                return false
            }
            let rowOff: usize = i * 256
            for n in 0..256 {
                let ct0Val: i32 = tmp[n]
                let rVal: i32 = wVec[rowOff + n] -% cs2[rowOff + n] +% ct0Val
                if MLDSARing.makeHint(0 -% ct0Val, rVal, gamma2Is95232: g2Is95) != 0 {
                    if hCount >= omega {
                        ConstantTime.wipe(&tmp)
                        return false
                    }
                    hintBytes[hCount] = n as u8
                    hCount += 1
                }
            }
            hintBytes[omega + i] = hCount as u8
        }
        ConstantTime.wipe(&tmp)
        true
    }

    /// Streams `yHatPoly` 1 polynomial at a time (`1 KiB` scratch instead of `7 KiB` `yHat` vector!),
    /// keeping time-domain `y` intact for FIPS 204 Alg 7 Step 21 (`z = y + INTT(cHat·s1Hat)`).
    /// When `useCachedA == true`, multiplies against pre-expanded `matA`; otherwise streams `A` row-by-row from `rho` (`2 KiB`!).
    pub static fun matVecMulStreamY(
        useCachedA: bool, _ matA: Span<i32>, _ rho: Span<u8>, _ y: Span<i32>,
        k: usize, l: usize, _ zetas: Span<i32>, outVec: inout Span<i32>
    )
    spec {
        effects no_alloc, no_recursion
        requires k >= 1 && k <= 8 && l >= 1 && l <= 7 && zetas.count >= 256
        requires rho.count >= 32 && y.count >= l * 256 && outVec.count >= k * 256
        requires !useCachedA || matA.count >= k * l * 256
    } {
        for i in 0..(k * 256) { outVec[i] = 0 }
        var yHatPoly = Span<i32>(stack: 256)
        var aPoly = Span<i32>(stack: 256)
        for j in 0..l {
            let yOff: usize = j * 256
            for n in 0..256 { yHatPoly[n] = y[yOff + n] }
            MLDSARing.ntt(&yHatPoly, at: 0, zetas)
            for i in 0..k {
                let rowOff: usize = i * 256
                if useCachedA {
                    MLDSARing.pointwiseMac(&outVec, cOff: rowOff, matA, aOff: (i * l + j) * 256, yHatPoly, bOff: 0)
                } else {
                    MLDSASample.rejNTTPoly(rho, colJ: j as u8, rowI: i as u8, &aPoly, at: 0)
                    MLDSARing.pointwiseMac(&outVec, cOff: rowOff, aPoly, aOff: 0, yHatPoly, bOff: 0)
                }
            }
        }
        for i in 0..k {
            let rowOff: usize = i * 256
            MLDSARing.polyReduce(&outVec, at: rowOff)
            MLDSARing.invNttToMont(&outVec, at: rowOff, zetas)
        }
        ConstantTime.wipe(&yHatPoly)
    }

    /// Recomputes `lowBits(w)` on the fly from `wVec` instead of storing an `8 KiB` `w0Vec` on the stack!
    pub static fun checkLowBitsNormOnTheFly(
        k: usize, bound: i32, g2Is95: bool, _ cHat: Span<i32>, _ s2Hat: Span<i32>, _ wVec: Span<i32>,
        _ zetas: Span<i32>, cs2: inout Span<i32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires k <= 8 && cHat.count >= 256 && s2Hat.count >= 2048 && wVec.count >= 2048
        requires zetas.count >= 256 && cs2.count >= 2048
    } {
        var tmp = Span<i32>(stack: 256)
        for i in 0..k {
            let rowOff: usize = i * 256
            MLDSARing.pointwiseMul(&cs2, cOff: rowOff, cHat, aOff: 0, s2Hat, bOff: rowOff)
            MLDSARing.invNttToMont(&cs2, at: rowOff, zetas)
            for n in 0..256 {
                var r1: i32 = 0
                var r0: i32 = 0
                MLDSARing.decompose(wVec[rowOff + n], gamma2Is95232: g2Is95, &r1, &r0)
                tmp[n] = MLDSARing.reduce32(r0 -% cs2[rowOff + n])
            }
            if !MLDSARing.checkNorm(tmp, at: 0, bound: bound) {
                ConstantTime.wipe(&tmp)
                return false
            }
        }
        ConstantTime.wipe(&tmp)
        true
    }

    pub static fun checkResponseAndHints(
        _ p: Span<usize>, _ cTilde: Span<u8>, _ y: Span<i32>, _ wVec: Span<i32>,
        _ s1Hat: Span<i32>, _ s2Hat: Span<i32>, _ t0Hat: Span<i32>, _ zetas: Span<i32>,
        sig: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires p.count >= 8 && p[0] <= 8 && p[1] <= 7 && (p[5] == 17 || p[5] == 19) && p[6] <= 80 && p[7] <= 64
        requires cTilde.count >= 64 && y.count >= 1792 && wVec.count >= 2048
        requires s1Hat.count >= 1792 && s2Hat.count >= 2048 && t0Hat.count >= 2048 && zetas.count >= 256
        requires sig.count >= 2420
    } {
        let k: usize = p[0]
        let l: usize = p[1]
        let beta = p[4] as i32
        let g1Bits: usize = p[5]
        let omega: usize = p[6]
        let cLen: usize = p[7]
        let g2Is95: bool = g1Bits == 17
        let gamma1: i32 = g2Is95 ? 131072 : 524288
        let gamma2: i32 = g2Is95 ? 95232 : 261888
        let zPolyBytes: usize = g2Is95 ? 576 : 640

        var cHat = Span<i32>(stack: 256)
        MLDSASample.sampleInBall(cTilde, cLen: cLen, tau: p[3], &cHat, at: 0)
        MLDSARing.ntt(&cHat, at: 0, zetas)

        var tmp = Span<i32>(stack: 256)
        var zVec = Span<i32>(stack: 1792)
        for j in 0..l {
            MLDSARing.pointwiseMul(&tmp, cOff: 0, cHat, aOff: 0, s1Hat, bOff: j * 256)
            MLDSARing.invNttToMont(&tmp, at: 0, zetas)
            for n in 0..256 { zVec[j * 256 + n] = MLDSARing.reduce32(y[j * 256 + n] +% tmp[n]) }
            if !MLDSARing.checkNorm(zVec, at: j * 256, bound: gamma1 -% beta) {
                ConstantTime.wipe(&tmp)
                ConstantTime.wipe(&zVec)
                return false
            }
        }
        var cs2 = Span<i32>(stack: 2048)
        if !MLDSACore.checkLowBitsNormOnTheFly(k: k, bound: gamma2 -% beta, g2Is95: g2Is95, cHat, s2Hat, wVec, zetas, &cs2) {
            ConstantTime.wipe(&tmp)
            ConstantTime.wipe(&zVec)
            ConstantTime.wipe(&cs2)
            return false
        }
        var hintBytes = Span<u8>(stack: 96)
        if !MLDSACore.buildHints(k: k, omega: omega, gamma2: gamma2, g2Is95: g2Is95, cHat, t0Hat, wVec, cs2, zetas, &hintBytes) {
            ConstantTime.wipe(&tmp)
            ConstantTime.wipe(&zVec)
            ConstantTime.wipe(&cs2)
            return false
        }
        for i in 0..cLen { sig[i] = cTilde[i] }
        for j in 0..l { MLDSAPoly.packZ(zVec, aOff: j * 256, gamma1Bits: g1Bits, &sig, outOff: cLen + j * zPolyBytes) }
        let hintOff: usize = cLen + l * zPolyBytes
        for i in 0..(omega + k) { sig[hintOff + i] = hintBytes[i] }
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&zVec)
        ConstantTime.wipe(&cs2)
        true
    }

    pub static fun reconstructW1(
        k: usize, l: usize, g2Is95: bool, _ pk: Span<u8>, _ zHat: Span<i32>,
        _ cHat: Span<i32>, _ hints: Span<u8>, _ zetas: Span<i32>, w1Packed: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires k <= 8 && l <= 7 && pk.count >= 32 + k * 320 && zHat.count >= 1792
        requires cHat.count >= 256 && hints.count >= 2048 && zetas.count >= 256 && w1Packed.count >= 1024
    } {
        let w1PolyBytes: usize = g2Is95 ? 192 : 128
        var aPair = Span<i32>(stack: 512)
        var t1Poly = Span<i32>(stack: 256)
        var rowAcc = Span<i32>(stack: 256)
        var ct1 = Span<i32>(stack: 256)
        var w1Poly = Span<i32>(stack: 256)
        for i in 0..k {
            for n in 0..256 { rowAcc[n] = 0 }
            var j: usize = 0
            while j + 2 <= l limit 4 invariant j <= l {
                MLDSASample.rejNTTPoly2x(
                    pk[0..32],
                    colJ0: j as u8, rowI0: i as u8, off0: 0,
                    colJ1: (j + 1) as u8, rowI1: i as u8, off1: 256,
                    &aPair
                )
                MLDSARing.pointwiseMac(&rowAcc, cOff: 0, aPair, aOff: 0, zHat, bOff: j * 256)
                MLDSARing.pointwiseMac(&rowAcc, cOff: 0, aPair, aOff: 256, zHat, bOff: (j + 1) * 256)
                j += 2
            }
            if j < l {
                MLDSASample.rejNTTPoly(pk[0..32], colJ: j as u8, rowI: i as u8, &aPair, at: 0)
                MLDSARing.pointwiseMac(&rowAcc, cOff: 0, aPair, aOff: 0, zHat, bOff: j * 256)
            }
            MLDSAPoly.unpackT1(pk, at: 32 + i * 320, &t1Poly, off: 0)
            for n in 0..256 { t1Poly[n] = t1Poly[n] << 13 }
            MLDSARing.ntt(&t1Poly, at: 0, zetas)
            MLDSARing.pointwiseMul(&ct1, cOff: 0, cHat, aOff: 0, t1Poly, bOff: 0)
            for n in 0..256 { rowAcc[n] = rowAcc[n] -% ct1[n] }
            MLDSARing.polyReduce(&rowAcc, at: 0)
            MLDSARing.invNttToMont(&rowAcc, at: 0, zetas)
            for n in 0..256 {
                w1Poly[n] = MLDSARing.useHint(MLDSARing.freeze(rowAcc[n]), hint: hints[i * 256 + n], gamma2Is95232: g2Is95)
            }
            MLDSAPoly.packW1(w1Poly, aOff: 0, gamma2Is95232: g2Is95, &w1Packed, outOff: i * w1PolyBytes)
        }
    }
}

suite "al.std.crypto.ml_dsa_core — FIPS 204 Parameter Sets & Domain-Separated Mu Hashing" {
    test "loadParams matches FIPS 204 ML-DSA-44/65/87 and computeMu separates context & message bits" {
        var p = Span<usize>(stack: 8)
        MLDSACore.loadParams(level: 44, &p)
        expect(p[0] == 4 && p[1] == 4 && p[3] == 39 && p[7] == 32)
        MLDSACore.loadParams(level: 65, &p)
        expect(p[0] == 6 && p[1] == 5 && p[3] == 49 && p[7] == 48)
        MLDSACore.loadParams(level: 87, &p)
        expect(p[0] == 8 && p[1] == 7 && p[3] == 60 && p[7] == 64)

        var tr = Span<u8>(stack: 64)
        for i in 0..64 { tr[i] = i as u8 }
        var mu1 = Span<u8>(stack: 64)
        var mu2 = Span<u8>(stack: 64)
        var mu3 = Span<u8>(stack: 64)
        MLDSACore.computeMu(tr, b"hello", msgLen: 5, b"ctxA", ctxLen: 4, pure: true, &mu1)
        MLDSACore.computeMu(tr, b"hello", msgLen: 5, b"ctxB", ctxLen: 4, pure: true, &mu2)
        MLDSACore.computeMu(tr, b"hellO", msgLen: 5, b"ctxA", ctxLen: 4, pure: true, &mu3)
        expect(!ConstantTime.equalBytes(mu1, mu2) && !ConstantTime.equalBytes(mu1, mu3))
    }
}
