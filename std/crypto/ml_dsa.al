// style:disable:file lint function_body_length -- FIPS 204 ML-DSA-44/65/87 KeyGen, Sign & Verify
/// NIST FIPS 204 ML-DSA-44, ML-DSA-65, and ML-DSA-87 Digital Signatures (DNSSEC Algorithm 18, `proven`, zero heap).
proven mod al.std.crypto.ml_dsa

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.dmp_slot
use al.std.crypto.keccak
use al.std.crypto.ml_dsa_core
use al.std.crypto.ml_dsa_ntt
use al.std.crypto.ml_dsa_poly
use al.std.crypto.ml_dsa_sample

/// NIST FIPS 204 ML-DSA-44 (`level: 44`), ML-DSA-65 (`level: 65`), and ML-DSA-87 (`level: 87`).
pub struct MLDSA: Sendable {
    /// Stores a 32-byte FIPS 204 `ML-DSA` secret seed `xi` in M1/M2 GoFetch DMP-safe `0x5555` tagged-half slots.
    pub static fun storeSeedDmp(_ xi32: Span<u8>, backing8: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires xi32.count >= 32 && backing8.count >= 8 } {
        for i in 0..4 {
            DmpSecretSlot.storeWord(Endian.loadLE64(xi32, at: i * 8), into: &backing8, at: i)
        }
    }

    /// Generates an `ML-DSA` key pair directly from DMP-safe `0x5555` tagged-half seed slots `xiSlots8`.
    pub static fun keyGenDmp(level: usize, _ xiSlots8: Span<u64>, pk: inout Span<u8>, sk: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (level == 44 || level == 65 || level == 87) && xiSlots8.count >= 8
        requires pk.count >= (level == 44 ? 1312 : (level == 65 ? 1952 : 2592))
        requires sk.count >= (level == 44 ? 2560 : (level == 65 ? 4032 : 4896))
    } {
        var xi = Span<u8>(stack: 32)
        for i in 0..4 {
            let _e: usize = Endian.storeLE64(&xi, at: i * 8, DmpSecretSlot.loadWord(from: xiSlots8, at: i))
        }
        MLDSA.keyGen(level: level, xi, &pk, &sk)
        ConstantTime.wipe(&xi)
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
        MLDSACore.loadParams(level: level, &p)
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
            MLDSASample.rejBoundedPoly(expanded[32..96], nonce: j as u16, eta: eta, &s1, at: j * 256)
            for n in 0..256 { s1Hat[j * 256 + n] = s1[j * 256 + n] }
            MLDSARing.ntt(&s1Hat, at: j * 256, zetas)
        }
        for i in 0..k {
            MLDSASample.rejBoundedPoly(expanded[32..96], nonce: (l + i) as u16, eta: eta, &s2, at: i * 256)
        }
        MLDSACore.matVecMul(expanded[0..32], s1Hat, k: k, l: l, zetas, &tVec)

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
        ConstantTime.wipe(&tVec)
        ConstantTime.wipe(&t0Poly)
    }

    /// Non-destructive low-stack rejection-sampling signing attempt:
    /// keeps time-domain `y` intact, streams `yHatPoly` 1 poly at a time (`1 KiB`), and recomputes `lowBits(w)` on the fly
    /// (eliminates both `7 KiB` `yHat` and `8 KiB` `w0Vec` from the stack with zero extra Keccak/NTT on ML-DSA-44!).
    @inline(never)
    private static fun trySignAttempt(
        _ p: Span<usize>,
        useCachedA: bool, _ matA: Span<i32>, _ rho: Span<u8>, _ rhoPP: Span<u8>, _ mu: Span<u8>,
        _ s1Hat: Span<i32>, _ s2Hat: Span<i32>, _ t0Hat: Span<i32>,
        _ zetas: Span<i32>, kappa: u16, sig: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires p.count >= 8 && p[0] <= 8 && p[1] <= 7 && (p[5] == 17 || p[5] == 19) && p[6] <= 80 && p[7] <= 64
        requires rho.count >= 32 && rhoPP.count >= 64 && mu.count >= 64
        requires !useCachedA || matA.count >= p[0] * p[1] * 256
        requires s1Hat.count >= 1792 && s2Hat.count >= 2048 && t0Hat.count >= 2048 && zetas.count >= 256 && sig.count >= 2420
    } {
        let k: usize = p[0]
        let l: usize = p[1]
        let g1Bits: usize = p[5]
        let g2Is95: bool = g1Bits == 17
        let w1PolyBytes: usize = g2Is95 ? 192 : 128

        var y = Span<i32>(stack: 1792)
        var jMask: usize = 0
        while jMask + 2 <= l limit 4 invariant jMask <= l {
            MLDSASample.expandMaskPoly2x(
                rhoPP,
                nonce0: kappa +% (jMask as u16), off0: jMask * 256,
                nonce1: kappa +% ((jMask + 1) as u16), off1: (jMask + 1) * 256,
                gamma1Bits: g1Bits, &y
            )
            jMask += 2
        }
        if jMask < l {
            MLDSASample.expandMaskPoly(rhoPP, nonce: kappa +% (jMask as u16), gamma1Bits: g1Bits, &y, at: jMask * 256)
        }
        var wVec = Span<i32>(stack: 2048)
        MLDSACore.matVecMulStreamY(useCachedA: useCachedA, matA, rho, y, k: k, l: l, zetas, &wVec)

        var w1Poly = Span<i32>(stack: 256)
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
            }
            MLDSAPoly.packW1(w1Poly, aOff: 0, gamma2Is95232: g2Is95, &w1Packed, outOff: i * w1PolyBytes)
        }
        var cTilde = Span<u8>(stack: 64)
        MLDSACore.hashChallenge(mu, w1Packed, w1Len: k * w1PolyBytes, cLen: p[7], &cTilde)
        let ok: bool = MLDSACore.checkResponseAndHints(p, cTilde, y, wVec, s1Hat, s2Hat, t0Hat, zetas, &sig)
        ConstantTime.wipe(&y)
        ConstantTime.wipe(&wVec)
        ok
    }

    @inline(never)
    private static fun signLoopCached44(
        _ p: Span<usize>, _ rho: Span<u8>, _ rhoPP: Span<u8>, _ mu: Span<u8>,
        _ s1Hat: Span<i32>, _ s2Hat: Span<i32>, _ t0Hat: Span<i32>, _ zetas: Span<i32>, sig: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires p.count >= 8 && p[0] == 4 && p[1] == 4 && (p[5] == 17 || p[5] == 19) && p[6] <= 80 && p[7] <= 64
        requires rho.count >= 32 && rhoPP.count >= 64 && mu.count >= 64
        requires s1Hat.count >= 1792 && s2Hat.count >= 2048 && t0Hat.count >= 2048 && zetas.count >= 256 && sig.count >= 2420
    } {
        // ML-DSA-44 only needs 4*4*256 = 4096 i32s (16 KiB) vs 57 KiB for level 87!
        var matA44 = Span<i32>(stack: 4096)
        MLDSACore.expandMatrixA(rho, k: 4, l: 4, &matA44)
        for attempt in 0..256 {
            let kappa = ((attempt * 4) & 0xFFFF) as u16
            if MLDSA.trySignAttempt(p, useCachedA: true, matA44, rho, rhoPP, mu, s1Hat, s2Hat, t0Hat, zetas, kappa: kappa, &sig) {
                return true
            }
        }
        false
    }

    @inline(never)
    private static fun signLoopStreaming(
        _ p: Span<usize>, _ rho: Span<u8>, _ rhoPP: Span<u8>, _ mu: Span<u8>,
        _ s1Hat: Span<i32>, _ s2Hat: Span<i32>, _ t0Hat: Span<i32>, _ zetas: Span<i32>, sig: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires p.count >= 8 && p[0] <= 8 && p[1] <= 7 && (p[5] == 17 || p[5] == 19) && p[6] <= 80 && p[7] <= 64
        requires rho.count >= 32 && rhoPP.count >= 64 && mu.count >= 64
        requires s1Hat.count >= 1792 && s2Hat.count >= 2048 && t0Hat.count >= 2048 && zetas.count >= 256 && sig.count >= 2420
    } {
        var dummyA = Span<i32>(stack: 1)
        let l: usize = p[1]
        for attempt in 0..256 {
            let kappa = ((attempt * l) & 0xFFFF) as u16
            if MLDSA.trySignAttempt(p, useCachedA: false, dummyA, rho, rhoPP, mu, s1Hat, s2Hat, t0Hat, zetas, kappa: kappa, &sig) {
                return true
            }
        }
        false
    }

    /// FIPS 204 Algorithm 2/7 `ML-DSA.Sign` (pure FIPS 204 when `pure == true`).
    /// Low-stack non-destructive implementation (`<= 48 KiB` frame across all levels 44/65/87).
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
        MLDSACore.loadParams(level: level, &p)
        let k: usize = p[0]
        let l: usize = p[1]
        let eta = p[2] as i32
        let etaBytes: usize = eta == 2 ? 96 : 128

        var mu = Span<u8>(stack: 64)
        MLDSACore.computeMu(sk[64..128], msg, msgLen: msgLen, ctx, ctxLen: ctxLen, pure: pure, &mu)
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
        let ok: bool = level == 44
            ? MLDSA.signLoopCached44(p, sk[0..32], rhoPP, mu, s1Hat, s2Hat, t0Hat, zetas, &sig)
            : MLDSA.signLoopStreaming(p, sk[0..32], rhoPP, mu, s1Hat, s2Hat, t0Hat, zetas, &sig)
        ConstantTime.wipe(&rhoPPIn)
        ConstantTime.wipe(&rhoPP)
        ConstantTime.wipe(&s1Hat)
        ConstantTime.wipe(&s2Hat)
        ConstantTime.wipe(&t0Hat)
        ok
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
        MLDSACore.loadParams(level: level, &p)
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
        MLDSACore.computeMu(tr, msg, msgLen: msgLen, ctx, ctxLen: ctxLen, pure: pure, &mu)
        var cHat = Span<i32>(stack: 256)
        MLDSASample.sampleInBall(sig, cLen: cLen, tau: p[3], &cHat, at: 0)
        MLDSARing.ntt(&cHat, at: 0, zetas)

        var w1Packed = Span<u8>(stack: 1024)
        MLDSACore.reconstructW1(k: k, l: l, g2Is95: g2Is95, pk, zHat, cHat, hints, zetas, &w1Packed)
        var cPrime = Span<u8>(stack: 64)
        MLDSACore.hashChallenge(mu, w1Packed, w1Len: k * w1PolyBytes, cLen: cLen, &cPrime)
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
