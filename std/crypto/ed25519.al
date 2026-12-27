/// RFC 8032 Ed25519 Digital Signature Algorithm (DNSSEC Algorithm 15, `proven`, `constant_time`, zero heap).
///
/// Uses `al.std.crypto.ed25519_scalar.Ed25519Group` (`Field25519` extended twisted Edwards coordinates)
/// and `al.std.crypto.sha512.SHA512` with strict canonical (`S < L`, `y < p`) verification.
proven mod al.std.crypto.ed25519

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.curve25519_field
use al.std.crypto.dmp_slot
use al.std.crypto.ed25519_curve
use al.std.crypto.ed25519_scalar
use al.std.crypto.sha512

/// RFC 8032 Ed25519 signing and strict verification (`effects no_alloc, no_recursion`).
pub struct Ed25519: Sendable {
    /// Public key size in bytes (`32`).
    pub static var publicKeyByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Signature size in bytes (`64`).
    pub static var signatureByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }

    private static fun pointEncode(_ p: Span<u64>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires p.count >= 20 && out.count >= 32 } {
        var zInv = Span<u64>(stack: 5)
        var x = Span<u64>(stack: 5)
        var y = Span<u64>(stack: 5)
        var xBytes = Span<u8>(stack: 32)
        Ed25519Curve.feInvert(p[10..15], &zInv)
        Field25519.mul(p[0..5], zInv, &x)
        Field25519.mul(p[5..10], zInv, &y)
        Field25519.encode(x, &xBytes)
        Field25519.encode(y, &out)
        out[31] = out[31] | ((xBytes[0] & 1) << 7)
        ConstantTime.wipe(&zInv)
        ConstantTime.wipe(&x)
        ConstantTime.wipe(&y)
        ConstantTime.wipe(&xBytes)
    }

    private static fun isCanonicalFieldBytes(_ src: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires src.count >= 32 } {
        let w0: u64 = Field25519.loadLE64(src, at: 0)
        let w1: u64 = Field25519.loadLE64(src, at: 8)
        let w2: u64 = Field25519.loadLE64(src, at: 16)
        let w3: u64 = Field25519.loadLE64(src, at: 24) & 0x7FFF_FFFF_FFFF_FFFF
        if w3 < 0x7FFF_FFFF_FFFF_FFFF { return true }
        if w2 < 0xFFFF_FFFF_FFFF_FFFF { return true }
        if w1 < 0xFFFF_FFFF_FFFF_FFFF { return true }
        w0 < 0xFFFF_FFFF_FFFF_FFED
    }

    /// Strict RFC 8032 §5.1.3 point decompression: rejects `y >= p`, off-curve points, and negative zero `x`.
    private static fun pointDecode(_ src: Span<u8>, out: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires src.count >= 32 && out.count >= 20 } {
        if !Ed25519.isCanonicalFieldBytes(src) { return false }
        let d: Span<u64> = [0x34dca135978a3, 0x1a8283b156ebd, 0x5e7a26001c029, 0x739c663a03cbb, 0x52036cee2b6ff]
        let sqrtm1: Span<u64> = [0x61b274a0ea0b0, 0x0d5a5fc8f189d, 0x7ef5e9cbd0c60, 0x78595a6804c9e, 0x2b8324804fc1d]
        let signBit: u8 = (src[31] >> 7) & 1
        var y = Span<u64>(stack: 5)
        let one: Span<u64> = [1, 0, 0, 0, 0]
        var y2 = Span<u64>(stack: 5)
        var u = Span<u64>(stack: 5)
        var v = Span<u64>(stack: 5)
        var v3 = Span<u64>(stack: 5)
        var v7 = Span<u64>(stack: 5)
        var uv7 = Span<u64>(stack: 5)
        var pow = Span<u64>(stack: 5)
        var x = Span<u64>(stack: 5)
        var x2 = Span<u64>(stack: 5)
        var vx2 = Span<u64>(stack: 5)
        var uBytes = Span<u8>(stack: 32)
        var vx2Bytes = Span<u8>(stack: 32)
        Field25519.decodeU(src, &y)
        Field25519.square(y, &y2)
        Ed25519Curve.feSubNorm(y2, one, &u)
        Field25519.mul(d, y2, &v)
        Field25519.add(v, one, &v)
        Ed25519Curve.feCarry(&v)
        Field25519.square(v, &x2)
        Field25519.mul(x2, v, &v3)
        Field25519.square(v3, &v7)
        Field25519.mul(v7, v, &v7)
        Field25519.mul(u, v7, &uv7)
        Ed25519Curve.fePow22523(uv7, &pow)
        Field25519.mul(u, v3, &x)
        Field25519.mul(x, pow, &x)
        Field25519.square(x, &x2)
        Field25519.mul(v, x2, &vx2)
        Field25519.encode(u, &uBytes)
        Field25519.encode(vx2, &vx2Bytes)
        if !ConstantTime.equalBytes(vx2Bytes, uBytes) {
            var negU = Span<u64>(stack: 5)
            var negUBytes = Span<u8>(stack: 32)
            Ed25519Curve.feNeg(u, &negU)
            Field25519.encode(negU, &negUBytes)
            if !ConstantTime.equalBytes(vx2Bytes, negUBytes) { return false }
            var xm = Span<u64>(stack: 5)
            Field25519.mul(x, sqrtm1, &xm)
            Ed25519Curve.feCopy(xm, &x)
        }
        var xBytes = Span<u8>(stack: 32)
        Field25519.encode(x, &xBytes)
        var xOr: u8 = 0
        for i in 0..32 { xOr |= xBytes[i] }
        if xOr == 0 && signBit == 1 { return false }
        if (xBytes[0] & 1) != signBit {
            var nx = Span<u64>(stack: 5)
            Ed25519Curve.feNeg(x, &nx)
            Ed25519Curve.feCopy(nx, &x)
        }
        var t = Span<u64>(stack: 5)
        Field25519.mul(x, y, &t)
        for i in 0..5 {
            out[i] = x[i]
            out[5 + i] = y[i]
            out[10 + i] = one[i]
            out[15 + i] = t[i]
        }
        true
    }

    /// Derives the 32-byte RFC 8032 Ed25519 public key from a 32-byte secret seed (`out[0..32)`).
    ///
    /// @req(RFC-8032)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun publicKey(_ seed: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires seed.count >= 32 && out.count >= 32 } {
        var h = Span<u8>(stack: 64)
        SHA512.hash(seed[0..32], &h)
        h[0] = h[0] & 248
        h[31] = (h[31] & 127) | 64
        var pubPt = Span<u64>(stack: 20)
        Ed25519Group.scalarMultBase(h[0..32], &pubPt)
        Ed25519.pointEncode(pubPt, &out)
        ConstantTime.wipe(&h)
        ConstantTime.wipe(&pubPt)
    }

    /// Stores a 32-byte Ed25519 secret seed in M1/M2 GoFetch DMP-safe `0x5555` tagged-half slots (`backing8[0..8)`).
    pub static fun storeSeedDmp(_ seed32: Span<u8>, backing8: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires seed32.count >= 32 && backing8.count >= 8 } {
        for i in 0..4 {
            DmpSecretSlot.storeWord(Endian.loadLE64(seed32, at: i * 8), into: &backing8, at: i)
        }
    }

    /// Produces a deterministic 64-byte RFC 8032 Ed25519 signature directly from DMP-safe `seedSlots8`.
    pub static fun signDmp(_ seedSlots8: Span<u64>, _ msg: Span<u8>, len msgLen: usize, sig: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires seedSlots8.count >= 8 && msgLen <= msg.count && msgLen <= 1_000_000_000 && sig.count >= 64
    } {
        var seed = Span<u8>(stack: 32)
        for i in 0..4 {
            let _e: usize = Endian.storeLE64(&seed, at: i * 8, DmpSecretSlot.loadWord(from: seedSlots8, at: i))
        }
        Ed25519.sign(seed, msg, len: msgLen, &sig)
        ConstantTime.wipe(&seed)
    }

    /// Produces a deterministic 64-byte RFC 8032 Ed25519 signature over `msg[0..msgLen)`.
    ///
    /// @req(RFC-8032)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun sign(_ seed: Span<u8>, _ msg: Span<u8>, len msgLen: usize, sig: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires seed.count >= 32 && msgLen <= msg.count && msgLen <= 1_000_000_000 && sig.count >= 64 } {
        var az = Span<u8>(stack: 64)
        SHA512.hash(seed[0..32], &az)
        az[0] = az[0] & 248
        az[31] = (az[31] & 127) | 64
        var aPt = Span<u64>(stack: 20)
        var aBytes = Span<u8>(stack: 32)
        Ed25519Group.scalarMultBase(az[0..32], &aPt)
        Ed25519.pointEncode(aPt, &aBytes)
        var rHash = Span<u8>(stack: 64)
        var rScalar = Span<u8>(stack: 32)
        SHA512.hashParts2(az[32..64], lenA: 32, msg, lenB: msgLen, &rHash)
        Ed25519Group.reduceScalar512(rHash, &rScalar)
        var rPt = Span<u64>(stack: 20)
        var rBytes = Span<u8>(stack: 32)
        Ed25519Group.scalarMultBase(rScalar, &rPt)
        Ed25519.pointEncode(rPt, &rBytes)
        var kHash = Span<u8>(stack: 64)
        var kScalar = Span<u8>(stack: 32)
        SHA512.hashParts3(rBytes, lenA: 32, aBytes, lenB: 32, msg, lenC: msgLen, &kHash)
        Ed25519Group.reduceScalar512(kHash, &kScalar)
        var sBytes = Span<u8>(stack: 32)
        Ed25519Group.scalarMulAddModL(rScalar, kScalar, az[0..32], &sBytes)
        for i in 0..32 {
            sig[i] = rBytes[i]
            sig[32 + i] = sBytes[i]
        }
        ConstantTime.wipe(&az)
        ConstantTime.wipe(&rHash)
        ConstantTime.wipe(&rScalar)
        ConstantTime.wipe(&rPt)
        ConstantTime.wipe(&kHash)
        ConstantTime.wipe(&kScalar)
        ConstantTime.wipe(&sBytes)
    }

    /// Rejects all 8 small-order torsion points (orders 1, 2, 4, 8) by verifying `[8]P != O` (`X != 0 mod p`).
    private static fun isSmallOrderPoint(_ p: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires p.count >= 20 } {
        var d1 = Span<u64>(stack: 20)
        var d2 = Span<u64>(stack: 20)
        var d3 = Span<u64>(stack: 20)
        Ed25519Curve.pointDouble(p, &d1)
        Ed25519Curve.pointDouble(d1, &d2)
        Ed25519Curve.pointDouble(d2, &d3)
        var xBytes = Span<u8>(stack: 32)
        Field25519.encode(d3[0..5], &xBytes)
        var xOr: u8 = 0
        for i in 0..32 { xOr |= xBytes[i] }
        xOr == 0
    }

    /// Strict RFC 8032 §5.1.7 Ed25519 verification (`[S]B - [k]A == R`, canonical `S < L` & `y < p`, rejects small-order keys).
    ///
    /// @req(RFC-8032)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verify(_ pubKey: Span<u8>, _ msg: Span<u8>, len msgLen: usize, _ sig: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey.count >= 32 && msgLen <= msg.count && msgLen <= 1_000_000_000 && sig.count >= 64 } {
        if !Ed25519Group.isCanonicalScalar(sig[32..64]) { return false }
        var aPt = Span<u64>(stack: 20)
        if !Ed25519.pointDecode(pubKey, &aPt) { return false }
        if Ed25519.isSmallOrderPoint(aPt) { return false }
        var rCheck = Span<u64>(stack: 20)
        if !Ed25519.pointDecode(sig[0..32], &rCheck) { return false }
        var kHash = Span<u8>(stack: 64)
        var kScalar = Span<u8>(stack: 32)
        SHA512.hashParts3(sig[0..32], lenA: 32, pubKey, lenB: 32, msg, lenC: msgLen, &kHash)
        Ed25519Group.reduceScalar512(kHash, &kScalar)
        var negAPt = Span<u64>(stack: 20)
        var computedR = Span<u64>(stack: 20)
        Ed25519Curve.pointNegate(aPt, &negAPt)
        Ed25519Group.doubleScalarMultPublic(sig[32..64], kScalar, negAPt, &computedR)
        // ZERO-INVERSION VERIFY CHECK! `computedR == rCheck` in projective coordinates:
        // `X1 * Z2 == X2 * Z1 (mod p)` AND `Y1 * Z2 == Y2 * Z1 (mod p)` (rCheck has Z2 = 1 -> `X1 == X2 * Z1 && Y1 == Y2 * Z1`!)
        // Eliminates the final 255-bit modular inversion completely!
        var lhsX = Span<u8>(stack: 32)
        var rhsX = Span<u8>(stack: 32)
        var lhsY = Span<u8>(stack: 32)
        var rhsY = Span<u8>(stack: 32)
        var x2z1 = Span<u64>(stack: 5)
        var y2z1 = Span<u64>(stack: 5)
        Field25519.mul(rCheck[0..5], computedR[10..15], &x2z1)
        Field25519.mul(rCheck[5..10], computedR[10..15], &y2z1)
        Field25519.encode(computedR[0..5], &lhsX)
        Field25519.encode(x2z1, &rhsX)
        Field25519.encode(computedR[5..10], &lhsY)
        Field25519.encode(y2z1, &rhsY)
        ConstantTime.equalBytes(lhsX, rhsX) && ConstantTime.equalBytes(lhsY, rhsY)
    }
}

suite "RFC 8032 §7.1 Ed25519 Official Test Vectors & Strict Malleability Rejection" {
    test "RFC 8032 TEST 1 (empty message): keygen, sign, verify, & 1-bit tamper rejection" {
        let seed: Span<u8> = [
            0x9d, 0x61, 0xb1, 0x9d, 0xef, 0xfd, 0x5a, 0x60, 0xba, 0x84, 0x4a, 0xf4, 0x92, 0xec, 0x2c, 0xc4,
            0x44, 0x49, 0xc5, 0x69, 0x7b, 0x32, 0x69, 0x19, 0x70, 0x3b, 0xac, 0x03, 0x1c, 0xae, 0x7f, 0x60
        ]
        var pk = Span<u8>(stack: 32)
        var sig = Span<u8>(stack: 64)
        var msg = Span<u8>(stack: 1)
        Ed25519.publicKey(seed, &pk)
        expect(Ed25519.publicKeyByteCount == 32 && Ed25519.signatureByteCount == 64)
        expect(pk[0] == 0xd7 && pk[1] == 0x5a && pk[2] == 0x98 && pk[3] == 0x01 && pk[31] == 0x1a)
        Ed25519.sign(seed, msg, len: 0, &sig)
        expect(sig[0] == 0xe5 && sig[1] == 0x56 && sig[2] == 0x43 && sig[3] == 0x00 && sig[62] == 0x10 && sig[63] == 0x0b)
        expect(Ed25519.verify(pk, msg, len: 0, sig))
        sig[0] = sig[0] ^ 0x01
        expect(!Ed25519.verify(pk, msg, len: 0, sig))
    }

    test "RFC 8032 TEST 2 (0x72) & strict canonical S >= L rejection" {
        let seed2: Span<u8> = [
            0x4c, 0xcd, 0x08, 0x9b, 0x28, 0xff, 0x96, 0xda, 0x9d, 0xb6, 0xc3, 0x46, 0xec, 0x11, 0x4e, 0x0f,
            0x5b, 0x8a, 0x31, 0x9f, 0x35, 0xab, 0xa6, 0x24, 0xda, 0x8c, 0xf6, 0xed, 0x4f, 0xb8, 0xa6, 0xfb
        ]
        let msg2: Span<u8> = [0x72]
        var pk2 = Span<u8>(stack: 32)
        var sig2 = Span<u8>(stack: 64)
        Ed25519.publicKey(seed2, &pk2)
        expect(pk2[0] == 0x3d && pk2[1] == 0x40 && pk2[2] == 0x17 && pk2[31] == 0x0c)
        Ed25519.sign(seed2, msg2, len: 1, &sig2)
        expect(sig2[0] == 0x92 && sig2[1] == 0xa0 && sig2[2] == 0x09 && sig2[62] == 0x0c && sig2[63] == 0x00)
        expect(Ed25519.verify(pk2, msg2, len: 1, sig2))
        var badSig = Span<u8>(stack: 64)
        for i in 0..32 { badSig[i] = sig2[i] }
        let lBytes: Span<u8> = [
            0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10
        ]
        for i in 0..32 { badSig[32 + i] = lBytes[i] }
        expect(!Ed25519.verify(pk2, msg2, len: 1, badSig))
    }
}
