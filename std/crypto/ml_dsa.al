// style:disable:file lint file_length -- FIPS 204 ML-DSA-44/65/87 KeyGen/Sign/Verify + cached 2-way ARMv8.2 matrix A expansion kept together for LLVM inlining
/// NIST FIPS 204 ML-DSA (Post-Quantum Digital Signatures: ML-DSA-44, ML-DSA-65, ML-DSA-87; DNSSEC Algorithm 18).
///
/// Full zero-heap FIPS 204 KeyGen, Sign, and Strict Canonical Verify built on
/// `al.std.crypto.ml_dsa_ntt.MLDSARing`, `al.std.crypto.ml_dsa_poly.MLDSAPoly`, and `al.std.crypto.keccak.Keccak`.
proven mod al.std.crypto.ml_dsa

use al.std.crypto.constant_time
use al.std.crypto.keccak
use al.std.crypto.ml_dsa_ntt
use al.std.crypto.ml_dsa_poly

/// NIST FIPS 204 ML-DSA parameter sets (`44`, `65`, `87`) with zero-heap KeyGen, Sign, and Verify.
pub struct MLDSA: Sendable {
    private static fun loadParams(level: usize, params: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires (level == 44 || level == 65 || level == 87) && params.count >= 8 } {
        let p44: Span<usize> = [4, 4, 2, 39, 78, 17, 80, 32]
        let p65: Span<usize> = [6, 5, 4, 49, 196, 19, 55, 48]
        let p87: Span<usize> = [8, 7, 2, 60, 120, 19, 75, 64]
        for i in 0..8 {
            params[i] = level == 44 ? p44[i] : (level == 65 ? p65[i] : p87[i])
        }
    }

    private static fun computeMu(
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

    private static fun hashChallenge(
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

    private static fun expandMatrixA(_ rho: Span<u8>, k: usize, l: usize, matA: inout Span<i32>)
    spec { effects no_alloc, no_recursion; requires rho.count >= 32 && k <= 8 && l <= 7 && matA.count >= k * l * 256 } {
        var idx: usize = 0
        let total: usize = k * l
        for idx + 2 <= total limit 56 invariant idx <= total {
            let i0: usize = idx / l
            let j0: usize = idx % l
            let i1: usize = (idx + 1) / l
            let j1: usize = (idx + 1) % l
            MLDSAPoly.rejNTTPoly2x(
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
            MLDSAPoly.rejNTTPoly(rho, colJ: j0 as u8, rowI: i0 as u8, &matA, at: idx * 256)
        }
    }

    private static fun matVecMulCached(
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

    private static fun matVecMul(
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
            for j + 2 <= l limit 4 invariant j <= l {
                MLDSAPoly.rejNTTPoly2x(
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
                MLDSAPoly.rejNTTPoly(rho, colJ: j as u8, rowI: i as u8, &aPair, at: 0)
                MLDSARing.pointwiseMac(&outVec, cOff: rowOff, aPair, aOff: 0, vecHat, bOff: j * 256)
            }
            MLDSARing.polyReduce(&outVec, at: rowOff)
            MLDSARing.invNttToMont(&outVec, at: rowOff, zetas)
        }
    }

    /// FIPS 204 Algorithm 6 `ML-DSA.KeyGen_internal(xi)` for level `44`, `65`, or `87`.
    ///
    /// @req(FIPS-204)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun keyGen(level: usize, _ xi: Span<u8>, pk: inout Span<u8>, sk: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (level == 44 || level == 65 || level == 87) && xi.count >= 32
        requires pk.count >= (level == 44 ? 1312 : (level == 65 ? 1952 : 2592))
        requires sk.count >= (level == 44 ? 2560 : (level == 65 ? 4032 : 4896))
    } {
        var p = Span<usize>(stack: 8)
        MLDSA.loadParams(level: level, &p)
        let k: usize = p[0]
        let l: usize = p[1]
        let eta = p[2] as i32
        let etaBytes: usize = eta == 2 ? 96 : 128

        var seedIn = Span<u8>(stack: 34)
        for i in 0..32 { seedIn[i] = xi[i] }
        seedIn[32] = k as u8
        seedIn[33] = l as u8
        var expanded = Span<u8>(stack: 128)
        Keccak.shake256(seedIn, len: 34, &expanded, outputLength: 128)

        var zetas = Span<i32>(stack: 256)
        MLDSARing.initZetas(&zetas)
        var s1 = Span<i32>(stack: 1792)
        var s1Hat = Span<i32>(stack: 1792)
        var s2 = Span<i32>(stack: 2048)
        var tVec = Span<i32>(stack: 2048)
        for j in 0..l {
            MLDSAPoly.rejBoundedPoly(expanded[32..96], nonce: j as u16, eta: eta, &s1, at: j * 256)
            for n in 0..256 { s1Hat[j * 256 + n] = s1[j * 256 + n] }
            MLDSARing.ntt(&s1Hat, at: j * 256, zetas)
        }
        for i in 0..k {
            MLDSAPoly.rejBoundedPoly(expanded[32..96], nonce: (l + i) as u16, eta: eta, &s2, at: i * 256)
        }
        MLDSA.matVecMul(expanded[0..32], s1Hat, k: k, l: l, zetas, &tVec)

        for i in 0..32 {
            pk[i] = expanded[i]
            sk[i] = expanded[i]
            sk[32 + i] = expanded[96 + i]
        }
        var t1Poly = Span<i32>(stack: 256)
        var t0Poly = Span<i32>(stack: 256)
        let t0Base: usize = 128 + (l + k) * etaBytes
        for i in 0..k {
            let rowOff: usize = i * 256
            for n in 0..256 {
                let v: i32 = MLDSARing.freeze(tVec[rowOff + n] +% s2[rowOff + n])
                var r1: i32 = 0
                var r0: i32 = 0
                MLDSARing.power2Round(v, &r1, &r0)
                t1Poly[n] = r1
                t0Poly[n] = r0
            }
            MLDSAPoly.packT1(t1Poly, aOff: 0, &pk, outOff: 32 + i * 320)
            MLDSAPoly.packT0(t0Poly, aOff: 0, &sk, outOff: t0Base + i * 416)
        }
        var tr = Span<u8>(stack: 64)
        Keccak.shake256(pk, len: 32 + k * 320, &tr, outputLength: 64)
        for i in 0..64 { sk[64 + i] = tr[i] }
        for j in 0..l { MLDSAPoly.packEta(s1, aOff: j * 256, eta: eta, &sk, outOff: 128 + j * etaBytes) }
        for i in 0..k { MLDSAPoly.packEta(s2, aOff: i * 256, eta: eta, &sk, outOff: 128 + (l + i) * etaBytes) }
        ConstantTime.wipe(&seedIn)
        ConstantTime.wipe(&expanded)
        ConstantTime.wipe(&s1)
        ConstantTime.wipe(&s1Hat)
        ConstantTime.wipe(&s2)
        ConstantTime.wipe(&t0Poly)
    }

    private static fun buildHints(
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
            if !MLDSARing.checkNorm(tmp, at: 0, bound: gamma2) { return false }
            let rowOff: usize = i * 256
            for n in 0..256 {
                let ct0Val: i32 = tmp[n]
                let rVal: i32 = wVec[rowOff + n] -% cs2[rowOff + n] +% ct0Val
                if MLDSARing.makeHint(0 -% ct0Val, rVal, gamma2Is95232: g2Is95) != 0 {
                    if hCount >= omega { return false }
                    hintBytes[hCount] = n as u8
                    hCount += 1
                }
            }
            hintBytes[omega + i] = hCount as u8
        }
        true
    }

    private static fun checkLowBitsNorm(
        k: usize, bound: i32, _ cHat: Span<i32>, _ s2Hat: Span<i32>, _ w0Vec: Span<i32>,
        _ zetas: Span<i32>, cs2: inout Span<i32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires k <= 8 && cHat.count >= 256 && s2Hat.count >= 2048 && w0Vec.count >= 2048
        requires zetas.count >= 256 && cs2.count >= 2048
    } {
        var tmp = Span<i32>(stack: 256)
        for i in 0..k {
            MLDSARing.pointwiseMul(&cs2, cOff: i * 256, cHat, aOff: 0, s2Hat, bOff: i * 256)
            MLDSARing.invNttToMont(&cs2, at: i * 256, zetas)
            for n in 0..256 { tmp[n] = MLDSARing.reduce32(w0Vec[i * 256 + n] -% cs2[i * 256 + n]) }
            if !MLDSARing.checkNorm(tmp, at: 0, bound: bound) { return false }
        }
        true
    }

    private static fun checkResponseAndHints(
        _ p: Span<usize>, _ cTilde: Span<u8>, _ y: Span<i32>, _ wVec: Span<i32>, _ w0Vec: Span<i32>,
        _ s1Hat: Span<i32>, _ s2Hat: Span<i32>, _ t0Hat: Span<i32>, _ zetas: Span<i32>,
        sig: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires p.count >= 8 && p[0] <= 8 && p[1] <= 7 && (p[5] == 17 || p[5] == 19) && p[6] <= 80 && p[7] <= 64
        requires cTilde.count >= 64 && y.count >= 1792 && wVec.count >= 2048 && w0Vec.count >= 2048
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
        MLDSAPoly.sampleInBall(cTilde, cLen: cLen, tau: p[3], &cHat, at: 0)
        MLDSARing.ntt(&cHat, at: 0, zetas)

        var tmp = Span<i32>(stack: 256)
        var zVec = Span<i32>(stack: 1792)
        for j in 0..l {
            MLDSARing.pointwiseMul(&tmp, cOff: 0, cHat, aOff: 0, s1Hat, bOff: j * 256)
            MLDSARing.invNttToMont(&tmp, at: 0, zetas)
            for n in 0..256 { zVec[j * 256 + n] = MLDSARing.reduce32(y[j * 256 + n] +% tmp[n]) }
            if !MLDSARing.checkNorm(zVec, at: j * 256, bound: gamma1 -% beta) { return false }
        }
        var cs2 = Span<i32>(stack: 2048)
        if !MLDSA.checkLowBitsNorm(k: k, bound: gamma2 -% beta, cHat, s2Hat, w0Vec, zetas, &cs2) { return false }
        var hintBytes = Span<u8>(stack: 96)
        if !MLDSA.buildHints(k: k, omega: omega, gamma2: gamma2, g2Is95: g2Is95, cHat, t0Hat, wVec, cs2, zetas, &hintBytes) {
            return false
        }
        for i in 0..cLen { sig[i] = cTilde[i] }
        for j in 0..l { MLDSAPoly.packZ(zVec, aOff: j * 256, gamma1Bits: g1Bits, &sig, outOff: cLen + j * zPolyBytes) }
        let hintOff: usize = cLen + l * zPolyBytes
        for i in 0..(omega + k) { sig[hintOff + i] = hintBytes[i] }
        true
    }

    private static fun trySignAttempt(
        _ p: Span<usize>,
        _ matA: Span<i32>, _ rhoPP: Span<u8>, _ mu: Span<u8>,
        _ s1Hat: Span<i32>, _ s2Hat: Span<i32>, _ t0Hat: Span<i32>,
        _ zetas: Span<i32>, kappa: u16, sig: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires p.count >= 8 && p[0] <= 8 && p[1] <= 7 && (p[5] == 17 || p[5] == 19) && p[6] <= 80 && p[7] <= 64
        requires matA.count >= p[0] * p[1] * 256 && rhoPP.count >= 64 && mu.count >= 64
        requires s1Hat.count >= 1792 && s2Hat.count >= 2048 && t0Hat.count >= 2048 && zetas.count >= 256 && sig.count >= 2420
    } {
        let k: usize = p[0]
        let l: usize = p[1]
        let g1Bits: usize = p[5]
        let g2Is95: bool = g1Bits == 17
        let w1PolyBytes: usize = g2Is95 ? 192 : 128

        var y = Span<i32>(stack: 1792)
        var yHat = Span<i32>(stack: 1792)
        var jMask: usize = 0
        for jMask + 2 <= l limit 4 invariant jMask <= l {
            MLDSAPoly.expandMaskPoly2x(
                rhoPP,
                nonce0: kappa +% (jMask as u16), off0: jMask * 256,
                nonce1: kappa +% ((jMask + 1) as u16), off1: (jMask + 1) * 256,
                gamma1Bits: g1Bits, &y
            )
            jMask += 2
        }
        if jMask < l {
            MLDSAPoly.expandMaskPoly(rhoPP, nonce: kappa +% (jMask as u16), gamma1Bits: g1Bits, &y, at: jMask * 256)
        }
        for j in 0..l {
            let off: usize = j * 256
            for n in 0..256 { yHat[off + n] = y[off + n] }
            MLDSARing.ntt(&yHat, at: off, zetas)
        }
        var wVec = Span<i32>(stack: 2048)
        MLDSA.matVecMulCached(matA, yHat, k: k, l: l, zetas, &wVec)

        var w1Poly = Span<i32>(stack: 256)
        var w0Vec = Span<i32>(stack: 2048)
        var w1Packed = Span<u8>(stack: 1024)
        for i in 0..k {
            let rowOff: usize = i * 256
            for n in 0..256 {
                let v: i32 = MLDSARing.freeze(wVec[rowOff + n])
                wVec[rowOff + n] = v
                var r1: i32 = 0
                var r0: i32 = 0
                MLDSARing.decompose(v, gamma2Is95232: g2Is95, &r1, &r0)
                w1Poly[n] = r1
                w0Vec[rowOff + n] = r0
            }
            MLDSAPoly.packW1(w1Poly, aOff: 0, gamma2Is95232: g2Is95, &w1Packed, outOff: i * w1PolyBytes)
        }
        var cTilde = Span<u8>(stack: 64)
        MLDSA.hashChallenge(mu, w1Packed, w1Len: k * w1PolyBytes, cLen: p[7], &cTilde)
        let ok: bool = MLDSA.checkResponseAndHints(p, cTilde, y, wVec, w0Vec, s1Hat, s2Hat, t0Hat, zetas, &sig)
        ConstantTime.wipe(&y)
        ConstantTime.wipe(&yHat)
        ok
    }

    /// FIPS 204 Algorithm 2/7 `ML-DSA.Sign` (pure FIPS 204 when `pure == true`).
    ///
    /// @req(FIPS-204)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun sign(
        level: usize, _ sk: Span<u8>, _ msg: Span<u8>, len msgLen: usize,
        _ ctx: Span<u8>, ctxLen: usize, _ rnd: Span<u8>, pure: bool, sig: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (level == 44 || level == 65 || level == 87) && rnd.count >= 32
        requires msgLen <= msg.count && msgLen <= 1_000_000_000 && ctxLen <= ctx.count && ctxLen <= 255
        requires sk.count >= (level == 44 ? 2560 : (level == 65 ? 4032 : 4896))
        requires sig.count >= (level == 44 ? 2420 : (level == 65 ? 3309 : 4627))
    } {
        var p = Span<usize>(stack: 8)
        MLDSA.loadParams(level: level, &p)
        let k: usize = p[0]
        let l: usize = p[1]
        let eta = p[2] as i32
        let etaBytes: usize = eta == 2 ? 96 : 128

        var mu = Span<u8>(stack: 64)
        MLDSA.computeMu(sk[64..128], msg, msgLen: msgLen, ctx, ctxLen: ctxLen, pure: pure, &mu)
        var rhoPPIn = Span<u8>(stack: 128)
        for i in 0..32 {
            rhoPPIn[i] = sk[32 + i]
            rhoPPIn[32 + i] = rnd[i]
        }
        for i in 0..64 { rhoPPIn[64 + i] = mu[i] }
        var rhoPP = Span<u8>(stack: 64)
        Keccak.shake256(rhoPPIn, len: 128, &rhoPP, outputLength: 64)

        var zetas = Span<i32>(stack: 256)
        MLDSARing.initZetas(&zetas)
        var s1Hat = Span<i32>(stack: 1792)
        var s2Hat = Span<i32>(stack: 2048)
        var t0Hat = Span<i32>(stack: 2048)
        for j in 0..l {
            MLDSAPoly.unpackEta(sk, at: 128 + j * etaBytes, eta: eta, &s1Hat, off: j * 256)
            MLDSARing.ntt(&s1Hat, at: j * 256, zetas)
        }
        for i in 0..k {
            MLDSAPoly.unpackEta(sk, at: 128 + (l + i) * etaBytes, eta: eta, &s2Hat, off: i * 256)
            MLDSARing.ntt(&s2Hat, at: i * 256, zetas)
            MLDSAPoly.unpackT0(sk, at: 128 + (l + k) * etaBytes + i * 416, &t0Hat, off: i * 256)
            MLDSARing.ntt(&t0Hat, at: i * 256, zetas)
        }
        var matA = Span<i32>(stack: 14336)
        MLDSA.expandMatrixA(sk[0..32], k: k, l: l, &matA)
        var ok: bool = false
        for attempt in 0..256 {
            let kappa = ((attempt * l) & 0xFFFF) as u16
            if MLDSA.trySignAttempt(p, matA, rhoPP, mu, s1Hat, s2Hat, t0Hat, zetas, kappa: kappa, &sig) {
                ok = true
                break
            }
        }
        ConstantTime.wipe(&rhoPPIn)
        ConstantTime.wipe(&rhoPP)
        ConstantTime.wipe(&s1Hat)
        ConstantTime.wipe(&s2Hat)
        ConstantTime.wipe(&t0Hat)
        ok
    }

    private static fun reconstructW1(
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
            for j + 2 <= l limit 4 invariant j <= l {
                MLDSAPoly.rejNTTPoly2x(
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
                MLDSAPoly.rejNTTPoly(pk[0..32], colJ: j as u8, rowI: i as u8, &aPair, at: 0)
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

    /// FIPS 204 Algorithm 3/8 `ML-DSA.Verify` (pure FIPS 204 when `pure == true`, empty `ctx` for DNSSEC Alg 18).
    ///
    /// @req(FIPS-204)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verify(
        level: usize, _ pk: Span<u8>, _ msg: Span<u8>, len msgLen: usize,
        _ ctx: Span<u8>, ctxLen: usize, pure: bool, _ sig: Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires (level == 44 || level == 65 || level == 87)
        requires msgLen <= msg.count && msgLen <= 1_000_000_000 && ctxLen <= ctx.count && ctxLen <= 255
        requires pk.count >= (level == 44 ? 1312 : (level == 65 ? 1952 : 2592))
        requires sig.count >= (level == 44 ? 2420 : (level == 65 ? 3309 : 4627))
    } {
        var p = Span<usize>(stack: 8)
        MLDSA.loadParams(level: level, &p)
        let k: usize = p[0]
        let l: usize = p[1]
        let beta = p[4] as i32
        let g1Bits: usize = p[5]
        let omega: usize = p[6]
        let cLen: usize = p[7]
        let g2Is95: bool = g1Bits == 17
        let gamma1: i32 = g2Is95 ? 131072 : 524288
        let zPolyBytes: usize = g2Is95 ? 576 : 640
        let w1PolyBytes: usize = g2Is95 ? 192 : 128

        var zetas = Span<i32>(stack: 256)
        MLDSARing.initZetas(&zetas)
        var zHat = Span<i32>(stack: 1792)
        for j in 0..l {
            MLDSAPoly.unpackZ(sig, at: cLen + j * zPolyBytes, gamma1Bits: g1Bits, &zHat, off: j * 256)
            if !MLDSARing.checkNorm(zHat, at: j * 256, bound: gamma1 -% beta) { return false }
            MLDSARing.ntt(&zHat, at: j * 256, zetas)
        }
        var hints = Span<u8>(stack: 2048)
        if !MLDSAPoly.unpackHint(sig, at: cLen + l * zPolyBytes, k: k, omega: omega, &hints) { return false }

        var tr = Span<u8>(stack: 64)
        Keccak.shake256(pk, len: 32 + k * 320, &tr, outputLength: 64)
        var mu = Span<u8>(stack: 64)
        MLDSA.computeMu(tr, msg, msgLen: msgLen, ctx, ctxLen: ctxLen, pure: pure, &mu)
        var cHat = Span<i32>(stack: 256)
        MLDSAPoly.sampleInBall(sig, cLen: cLen, tau: p[3], &cHat, at: 0)
        MLDSARing.ntt(&cHat, at: 0, zetas)

        var w1Packed = Span<u8>(stack: 1024)
        MLDSA.reconstructW1(k: k, l: l, g2Is95: g2Is95, pk, zHat, cHat, hints, zetas, &w1Packed)
        var cPrime = Span<u8>(stack: 64)
        MLDSA.hashChallenge(mu, w1Packed, w1Len: k * w1PolyBytes, cLen: cLen, &cPrime)
        ConstantTime.equalBytes(cPrime[0..cLen], sig[0..cLen])
    }
    private static fun roundTripCheck(level: usize, flipIdx: usize) -> bool
    spec { effects no_alloc, no_recursion; requires (level == 44 || level == 65 || level == 87) && flipIdx < 4627 } {
        var xi = Span<u8>(stack: 32)
        var rnd = Span<u8>(stack: 32)
        for i in 0..32 { xi[i] = ((i * 7 + 3) & 0xFF) as u8 }
        for i in 0..32 { rnd[i] = 0 }
        var ctx = Span<u8>(stack: 1)
        let msg: Span<u8> = "DNSSEC-MLDSA44-Alg18-Test"
        var pk = Span<u8>(stack: 2592)
        var sk = Span<u8>(stack: 4896)
        var sig = Span<u8>(stack: 4627)
        MLDSA.keyGen(level: level, xi, &pk, &sk)
        if !MLDSA.sign(level: level, sk, msg, len: 25, ctx, ctxLen: 0, rnd, pure: true, &sig) { return false }
        if !MLDSA.verify(level: level, pk, msg, len: 25, ctx, ctxLen: 0, pure: true, sig) { return false }
        sig[flipIdx] = sig[flipIdx] ^ 0x01
        !MLDSA.verify(level: level, pk, msg, len: 25, ctx, ctxLen: 0, pure: true, sig)
    }
}

suite "NIST FIPS 204 ML-DSA-44 / ML-DSA-65 / ML-DSA-87 Round-Trip & Tamper Tests" {
    test "ML-DSA-44, ML-DSA-65, & ML-DSA-87 round-trip sign, verify & tamper rejection" {
        expect(MLDSA.roundTripCheck(level: 44, flipIdx: 100))
        expect(MLDSA.roundTripCheck(level: 65, flipIdx: 0))
        expect(MLDSA.roundTripCheck(level: 87, flipIdx: 4000))
    }
}
