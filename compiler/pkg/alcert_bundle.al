/// Composable `.alcert` v1 Release Proof Bundle Serializer & Fail-Closed Verifier
/// (`compiler/pkg/alcert_bundle.al`, `proven mod`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Unifies all proof layers into one compact, flat, little-endian binary release bundle:
/// - **Header (288 B):** magic (`"ALC1"`), version (`1`), flags (`zeroUnsafe`, `postRaCt`, `tpdeCert`,
///   `wheelerDdc`, `signedEd25519`), `certWords`, `totalBytes`, `targetArch`, 256-bit digests for
///   Merkle source tree / artifact (`digests[0..4)`), `EffectLattice`, `AlCertKernel` receipt, `PostRaCtCert`/TPDE,
///   Wheeler DDC fixed point, `CH-10` dep graph, optional 32 B Ed25519 pubkey, and zeroed reserved bytes.
/// - **Body (`certWords * 4` B):** Embedded binary `AlCertKernel` proof records replayed by `compiler.tcb.al_cert`.
/// - **Optional Signature (`64` B):** Real RFC 8032 Ed25519 signature over `[0..sigOff)` verified via `Ed25519Verify.verify`.
/// - **Trailer (`32` B):** Streaming FIPS 180-4 SHA-256 whole-bundle integrity hash covering `[0..trailerOff)`.
proven mod compiler.pkg.alcert_bundle

use compiler.crypto.ed25519_fe
use compiler.crypto.ed25519_verify
use compiler.crypto.sha256
use compiler.crypto.sha512
use compiler.tcb.al_cert
use compiler.tcb.verdict

/// Composable `.alcert` v1 release proof bundle codec & verifier (`AlCertBundle`).
pub struct AlCertBundle {
    pub static fun magic() -> u32 spec { effects no_alloc, no_recursion } { 0x414C_4331 }
    pub static fun formatVersion() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun headerBytes() -> usize spec { effects no_alloc, no_recursion } { 288 }
    pub static fun sigBytes() -> usize spec { effects no_alloc, no_recursion } { 64 }
    pub static fun trailerBytes() -> usize spec { effects no_alloc, no_recursion } { 32 }
    pub static fun maxCertWords() -> usize spec { effects no_alloc, no_recursion } { 2_048 }

    // Release certification capability flags
    pub static var flagZeroUnsafe: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var flagPostRaCt: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var flagTpdeCert: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var flagWheelerDdc: u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static var flagSignedEd25519: u32 spec { effects no_alloc, no_recursion } { 16 }

    // Fail-closed verification diagnostic codes
    pub static fun ok() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var errFormat: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var errIntegrity: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var errCertDigest: u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static var errCertReplay: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var errMissingSig: u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static var errPubKeyMismatch: u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static var errPolicyFlag: u32 spec { effects no_alloc, no_recursion } { 7 }

    private static fun putU32(buf: inout Span<u8>, at off: usize, _ v: u32)
    spec { effects no_alloc, no_recursion } {
        if off +% 3 >= buf.count { return }
        buf[off] = (v & 0xFF) as u8
        buf[off +% 1] = ((v >> 8) & 0xFF) as u8
        buf[off +% 2] = ((v >> 16) & 0xFF) as u8
        buf[off +% 3] = ((v >> 24) & 0xFF) as u8
    }

    private static fun getU32(_ buf: Span<u8>, at off: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if off +% 3 >= buf.count { return 0 }
        (buf[off] as u32) | ((buf[off +% 1] as u32) << 8)
            | ((buf[off +% 2] as u32) << 16) | ((buf[off +% 3] as u32) << 24)
    }

    private static fun putU64(buf: inout Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion } {
        AlCertBundle.putU32(&buf, at: off, (v & 0xFFFF_FFFF) as u32)
        AlCertBundle.putU32(&buf, at: off +% 4, ((v >> 32) & 0xFFFF_FFFF) as u32)
    }

    private static fun getU64(_ buf: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        (AlCertBundle.getU32(buf, at: off) as u64) | ((AlCertBundle.getU32(buf, at: off +% 4) as u64) << 32)
    }

    private static fun getBe64(_ buf: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if off +% 7 >= buf.count { return 0 }
        ((buf[off] as u64) << 56) | ((buf[off +% 1] as u64) << 48)
            | ((buf[off +% 2] as u64) << 40) | ((buf[off +% 3] as u64) << 32)
            | ((buf[off +% 4] as u64) << 24) | ((buf[off +% 5] as u64) << 16)
            | ((buf[off +% 6] as u64) << 8) | (buf[off +% 7] as u64)
    }

    private static fun unpackSha256(_ dig: Span<u8>, out4: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires dig.count >= 32 && out4.count >= 4 } {
        for i in 0..4 { out4[i] = AlCertBundle.getBe64(dig, at: i *% 8) }
    }

    /// Computes a full-length streaming FIPS 180-4 SHA-256 digest (4 x big-endian `u64` words) over ALL bytes
    /// `buf[start .. start + len)` with zero 4 KB truncation limit. When `domain != 0`, prefixes the 8-byte LE `domain`.
    pub static fun hash256(_ buf: Span<u8>, start: usize, len: usize, domain: u64, out4: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out4.count >= 4 } {
        if domain == 0 && start == 0 && len <= buf.count && len <= 1_000_000_000 {
            var dig = Span<u8>(stack: 32)
            sha256Bytes(buf, totalLen: len, &dig)
            AlCertBundle.unpackSha256(dig, &out4)
            return
        }
        SelfHostSha512.sha256StreamDomain(buf, start: start, len: len, domain: domain, &out4)
    }

    private static fun writeDigest4(buf: inout Span<u8>, at off: usize, _ d: Span<u64>, srcOff: usize)
    spec { effects no_alloc, no_recursion } {
        for i in 0..4 { AlCertBundle.putU64(&buf, at: off +% (i *% 8), srcOff +% i < d.count ? d[srcOff +% i] : 0) }
    }

    private static fun eqDigest4(_ buf: Span<u8>, at off: usize, _ d: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires d.count >= 4 } {
        var diff: u64 = 0
        for i in 0..4 { diff |= AlCertBundle.getU64(buf, at: off +% (i *% 8)) ^ d[i] }
        diff == 0
    }

    /// Computes exact byte size of an `.alcert` v1 bundle (`288 + certWords*4 + (signed?64:0) + 32`).
    pub static fun bundleSize(certWords: usize, hasSig: bool) -> usize
    spec { effects no_alloc, no_recursion } {
        AlCertBundle.headerBytes() +% (certWords *% 4) +% (hasSig ? AlCertBundle.sigBytes() : 0) +% AlCertBundle.trailerBytes()
    }

    private static fun writeHeaderDigests(buf: inout Span<u8>, _ digests: Span<u64>, _ pubKey: Span<u8>, hasSig: bool)
    spec { effects no_alloc, no_recursion } {
        AlCertBundle.writeDigest4(&buf, at: 32, digests, srcOff: 0)
        AlCertBundle.writeDigest4(&buf, at: 64, digests, srcOff: 4)
        AlCertBundle.writeDigest4(&buf, at: 128, digests, srcOff: 8)
        AlCertBundle.writeDigest4(&buf, at: 160, digests, srcOff: 12)
        AlCertBundle.writeDigest4(&buf, at: 192, digests, srcOff: 16)
        for i in 0..32 {
            buf[224 +% i] = (hasSig && i < pubKey.count) ? pubKey[i] : 0
            buf[256 +% i] = 0
        }
    }

    /// Serializes an `.alcert` v1 bundle (`sig64` signs `outBuf[0..sigOff)` with RFC 8032 Ed25519 when `flagSignedEd25519` is set).
    pub static fun emitBundle(
        flags: u32, targetArch: u64, _ digests: Span<u64>,
        _ certStream: Span<u32>, certWords: usize,
        _ pubKey: Span<u8>, _ sig64: Span<u8>,
        outBuf: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if certWords > AlCertBundle.maxCertWords() || certWords > certStream.count || digests.count < 20 { return 0 }
        let hasSig: bool = (flags & AlCertBundle.flagSignedEd25519) != 0
        let total: usize = AlCertBundle.bundleSize(certWords: certWords, hasSig: hasSig)
        if total > outBuf.count || (hasSig && (pubKey.count < 32 || sig64.count < 64)) { return 0 }
        AlCertBundle.putU32(&outBuf, at: 0, AlCertBundle.magic())
        AlCertBundle.putU32(&outBuf, at: 4, AlCertBundle.formatVersion())
        AlCertBundle.putU32(&outBuf, at: 8, flags)
        AlCertBundle.putU32(&outBuf, at: 12, certWords as u32)
        AlCertBundle.putU64(&outBuf, at: 16, total as u64)
        AlCertBundle.putU64(&outBuf, at: 24, targetArch)
        AlCertBundle.writeHeaderDigests(&outBuf, digests, pubKey, hasSig: hasSig)
        let bodyOff: usize = AlCertBundle.headerBytes()
        for i in 0..certWords { AlCertBundle.putU32(&outBuf, at: bodyOff +% (i *% 4), certStream[i]) }
        var certDig = Span<u64>(stack: 4)
        AlCertBundle.hash256(outBuf, start: bodyOff, len: certWords *% 4, domain: 0x4345_5254, &certDig)
        AlCertBundle.writeDigest4(&outBuf, at: 96, certDig, srcOff: 0)
        let sigOff: usize = bodyOff +% (certWords *% 4)
        if hasSig { for i in 0..64 { outBuf[sigOff +% i] = sig64[i] } }
        let trailerOff: usize = sigOff +% (hasSig ? 64 : 0)
        var wholeDig = Span<u64>(stack: 4)
        AlCertBundle.hash256(outBuf, start: 0, len: trailerOff, domain: 0x414C_4331, &wholeDig)
        AlCertBundle.writeDigest4(&outBuf, at: trailerOff, wholeDig, srcOff: 0)
        total
    }

    /// Emits and signs an `.alcert` v1 bundle with a real RFC 8032 Ed25519 signature over `outBuf[0..sigOff)`.
    pub static fun emitSignedBundle(
        flags: u32, targetArch: u64, _ digests: Span<u64>,
        _ certStream: Span<u32>, certWords: usize,
        _ seed32: Span<u8>, outPubKey: inout Span<u8>, outBuf: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires seed32.count >= 32 && outPubKey.count >= 32 } {
        Ed25519Verify.publicKey(seed32, &outPubKey)
        var zeroSig = Span<u8>(stack: 64)
        let sFlags: u32 = flags | AlCertBundle.flagSignedEd25519
        let total: usize = AlCertBundle.emitBundle(flags: sFlags, targetArch: targetArch, digests, certStream, certWords: certWords, outPubKey, zeroSig, &outBuf)
        if total == 0 { return 0 }
        let sigOff: usize = AlCertBundle.headerBytes() +% (certWords *% 4)
        var sig64 = Span<u8>(stack: 64)
        Ed25519Verify.sign(seed32, outBuf, msgOff: 0, msgLen: sigOff, &sig64)
        AlCertBundle.emitBundle(flags: sFlags, targetArch: targetArch, digests, certStream, certWords: certWords, outPubKey, sig64, &outBuf)
    }

    /// Returns `true` iff the artifact digest slot (`header[32..64)`) in `buf` matches `artifactSha256[0..32)`.
    pub static fun matchesArtifactSha256(_ buf: Span<u8>, _ artifactSha256: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires artifactSha256.count >= 32 } {
        if buf.count < 64 { return false }
        var exp = Span<u64>(stack: 4)
        AlCertBundle.unpackSha256(artifactSha256, &exp)
        AlCertBundle.eqDigest4(buf, at: 32, exp)
    }

    private static fun hasZeroReserved(_ buf: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var acc: u8 = 0
        for i in 0..32 { acc |= buf[256 +% i] }
        acc == 0
    }

    private static fun checkSigAndKey(_ buf: Span<u8>, sigOff: usize, _ expectedPubKey: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if expectedPubKey.count < 32 || sigOff > 4_000_000 || sigOff +% 64 > buf.count { return AlCertBundle.errPubKeyMismatch }
        var keyDiff: u8 = 0
        for i in 0..32 { keyDiff |= buf[224 +% i] ^ expectedPubKey[i] }
        if keyDiff != 0 { return AlCertBundle.errPubKeyMismatch }
        Ed25519Verify.verify(expectedPubKey, buf, msgOff: 0, msgLen: sigOff, buf, sigOff: sigOff) ? AlCertBundle.ok() : AlCertBundle.errMissingSig
    }

    private static fun replayEmbeddedCert(_ buf: Span<u8>, bodyOff: usize, certWords: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if certWords == 0 { return true }
        if certWords > AlCertBundle.maxCertWords() { return false }
        var words = Span<u32>(stack: 2_048)
        for i in 0..certWords { words[i] = AlCertBundle.getU32(buf, at: bodyOff +% (i *% 4)) }
        AlCertKernel.verify(words, certLen: certWords) == TcbVerdict.proven
    }

    private static fun validateFraming(_ buf: Span<u8>, bufLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if bufLen < AlCertBundle.headerBytes() +% AlCertBundle.trailerBytes() || bufLen > buf.count { return false }
        if AlCertBundle.getU32(buf, at: 0) != AlCertBundle.magic() || AlCertBundle.getU32(buf, at: 4) != AlCertBundle.formatVersion() { return false }
        let flags: u32 = AlCertBundle.getU32(buf, at: 8)
        let certWords = AlCertBundle.getU32(buf, at: 12) as usize
        let hasSig: bool = (flags & AlCertBundle.flagSignedEd25519) != 0
        if certWords > AlCertBundle.maxCertWords() { return false }
        AlCertBundle.bundleSize(certWords: certWords, hasSig: hasSig) == bufLen && AlCertBundle.getU64(buf, at: 16) == (bufLen as u64) && AlCertBundle.hasZeroReserved(buf)
    }

    pub static fun embeddedManifestBytes() -> usize spec { effects no_alloc, no_recursion } { 352 }
    pub static fun embeddedManifestMagic() -> u32 spec { effects no_alloc, no_recursion } { 0x414C_534D }

    /// Encodes a fixed `352`-byte opt-in `--embed-manifest` binary `SafetyManifest` header (`sig64` signs `[0..96)`).
    pub static fun encodeEmbeddedManifest(
        policyFlags: u32, targetMask: u32, effectMask: u64, proofCount: u32,
        _ binarySha256: Span<u8>, _ pubKey: Span<u8>, _ sig64: Span<u8>,
        outBuf: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if outBuf.count < 352 || binarySha256.count < 32 { return 0 }
        let hasSig: bool = (policyFlags & AlCertBundle.flagSignedEd25519) != 0
        if hasSig && (pubKey.count < 32 || sig64.count < 64) { return 0 }
        for i in 0..352 { outBuf[i] = 0 }
        AlCertBundle.putU32(&outBuf, at: 0, AlCertBundle.embeddedManifestMagic())
        AlCertBundle.putU32(&outBuf, at: 4, AlCertBundle.formatVersion())
        AlCertBundle.putU32(&outBuf, at: 8, policyFlags)
        AlCertBundle.putU32(&outBuf, at: 12, targetMask)
        AlCertBundle.putU64(&outBuf, at: 16, effectMask)
        AlCertBundle.putU32(&outBuf, at: 24, proofCount)
        for i in 0..32 { outBuf[32 +% i] = binarySha256[i] }
        if hasSig {
            for i in 0..32 { outBuf[64 +% i] = pubKey[i] }
            for i in 0..64 { outBuf[96 +% i] = sig64[i] }
        }
        var dig = Span<u64>(stack: 4)
        AlCertBundle.hash256(outBuf, start: 0, len: 320, domain: 0x414C_534D, &dig)
        AlCertBundle.writeDigest4(&outBuf, at: 320, dig, srcOff: 0)
        352
    }

    /// Encodes and signs a `352`-byte `SafetyManifest` with a real RFC 8032 Ed25519 signature over `[0..96)`.
    pub static fun encodeSignedEmbeddedManifest(
        policyFlags: u32, targetMask: u32, effectMask: u64, proofCount: u32,
        _ binarySha256: Span<u8>, _ seed32: Span<u8>, outPubKey: inout Span<u8>, outBuf: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires seed32.count >= 32 && outPubKey.count >= 32 } {
        Ed25519Verify.publicKey(seed32, &outPubKey)
        var zeroSig = Span<u8>(stack: 64)
        let sFlags: u32 = policyFlags | AlCertBundle.flagSignedEd25519
        if AlCertBundle.encodeEmbeddedManifest(policyFlags: sFlags, targetMask: targetMask, effectMask: effectMask, proofCount: proofCount, binarySha256, outPubKey, zeroSig, &outBuf) != 352 { return 0 }
        var sig64 = Span<u8>(stack: 64)
        Ed25519Verify.sign(seed32, outBuf, msgOff: 0, msgLen: 96, &sig64)
        AlCertBundle.encodeEmbeddedManifest(policyFlags: sFlags, targetMask: targetMask, effectMask: effectMask, proofCount: proofCount, binarySha256, outPubKey, sig64, &outBuf)
    }

    private static fun checkEmbeddedReservedZero(_ buf: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var acc: u8 = buf[28] | buf[29] | buf[30] | buf[31]
        for i in 160..320 { acc |= buf[i] }
        acc == 0
    }

    private static fun checkEmbeddedSigAndKey(_ buf: Span<u8>, _ expectedPubKey: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if expectedPubKey.count < 32 || buf.count < 160 { return AlCertBundle.errPubKeyMismatch }
        var keyDiff: u8 = 0
        for i in 0..32 { keyDiff |= buf[64 +% i] ^ expectedPubKey[i] }
        if keyDiff != 0 { return AlCertBundle.errPubKeyMismatch }
        Ed25519Verify.verify(expectedPubKey, buf, msgOff: 0, msgLen: 96, buf, sigOff: 96) ? AlCertBundle.ok() : AlCertBundle.errMissingSig
    }

    /// Fail-closed verifier for an exact `352`-byte `SafetyManifest` (`buf.count == 352`, rejects trailing junk!).
    pub static fun verifyEmbeddedManifest(
        _ buf: Span<u8>, requiredPolicyFlags: u32, requireSigned: bool, _ expectedPubKey: Span<u8>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if buf.count != 352 { return AlCertBundle.errFormat }
        if AlCertBundle.getU32(buf, at: 0) != AlCertBundle.embeddedManifestMagic()
            || AlCertBundle.getU32(buf, at: 4) != AlCertBundle.formatVersion()
            || !AlCertBundle.checkEmbeddedReservedZero(buf) { return AlCertBundle.errFormat }
        var dig = Span<u64>(stack: 4)
        AlCertBundle.hash256(buf, start: 0, len: 320, domain: 0x414C_534D, &dig)
        if !AlCertBundle.eqDigest4(buf, at: 320, dig) { return AlCertBundle.errIntegrity }
        let flags: u32 = AlCertBundle.getU32(buf, at: 8)
        if (flags & requiredPolicyFlags) != requiredPolicyFlags { return AlCertBundle.errPolicyFlag }
        if requireSigned {
            if (flags & AlCertBundle.flagSignedEd25519) == 0 { return AlCertBundle.errMissingSig }
            return AlCertBundle.checkEmbeddedSigAndKey(buf, expectedPubKey)
        }
        AlCertBundle.ok()
    }

    /// Verifies a `352`-byte embedded `SafetyManifest` trailer located at `buf[offset .. offset + 352)`.
    pub static fun verifyEmbeddedManifestAt(
        _ buf: Span<u8>, offset: usize, requiredPolicyFlags: u32, requireSigned: bool, _ expectedPubKey: Span<u8>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if offset > buf.count || buf.count -% offset < 352 { return AlCertBundle.errFormat }
        AlCertBundle.verifyEmbeddedManifest(buf[offset..(offset +% 352)], requiredPolicyFlags: requiredPolicyFlags, requireSigned: requireSigned, expectedPubKey)
    }

    /// Single-pass fail-closed verifier for `.alcert` v1 bundles with real RFC 8032 Ed25519 verification.
    pub static fun verifyBundle(
        _ buf: Span<u8>, bufLen: usize, requiredFlags: u32,
        replayAlCert: bool, requireSigned: bool, _ expectedPubKey: Span<u8>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if !AlCertBundle.validateFraming(buf, bufLen: bufLen) { return AlCertBundle.errFormat }
        let flags: u32 = AlCertBundle.getU32(buf, at: 8)
        let certWords = AlCertBundle.getU32(buf, at: 12) as usize
        let hasSig: bool = (flags & AlCertBundle.flagSignedEd25519) != 0
        let trailerOff: usize = bufLen -% AlCertBundle.trailerBytes()
        var wholeDig = Span<u64>(stack: 4)
        AlCertBundle.hash256(buf, start: 0, len: trailerOff, domain: 0x414C_4331, &wholeDig)
        if !AlCertBundle.eqDigest4(buf, at: trailerOff, wholeDig) { return AlCertBundle.errIntegrity }
        let bodyOff: usize = AlCertBundle.headerBytes()
        var certDig = Span<u64>(stack: 4)
        AlCertBundle.hash256(buf, start: bodyOff, len: certWords *% 4, domain: 0x4345_5254, &certDig)
        if !AlCertBundle.eqDigest4(buf, at: 96, certDig) { return AlCertBundle.errCertDigest }
        if (flags & requiredFlags) != requiredFlags { return AlCertBundle.errPolicyFlag }
        if requireSigned {
            if !hasSig { return AlCertBundle.errMissingSig }
            let sigErr: u32 = AlCertBundle.checkSigAndKey(buf, sigOff: bodyOff +% (certWords *% 4), expectedPubKey)
            if sigErr != 0 { return sigErr }
        }
        if replayAlCert && !AlCertBundle.replayEmbeddedCert(buf, bodyOff: bodyOff, certWords: certWords) { return AlCertBundle.errCertReplay }
        AlCertBundle.ok()
    }
}

suite "compiler.pkg.alcert_bundle — Composable .alcert v1 Release Proof Bundle" {
    test "AlCertBundle.hash256 matches NIST FIPS 180-4 SHA-256 and hashes > 4096 bytes without truncation (F-02)" {
        var abc = Span<u8>(stack: 3)
        abc[0] = 97
        abc[1] = 98
        abc[2] = 99
        var dig = Span<u64>(stack: 4)
        AlCertBundle.hash256(abc, start: 0, len: 3, domain: 0, &dig)
        expect(dig[0] == 0xBA78_16BF_8F01_CFEA && dig[1] == 0x4141_40DE_5DAE_2223)
        expect(dig[2] == 0xB003_61A3_9617_7A9C && dig[3] == 0xB410_FF61_F200_15AD)
        // Regression F-02: two 5000-byte buffers differing ONLY at byte 4500 MUST hash differently!
        var big1 = Span<u8>(stack: 5000)
        var big2 = Span<u8>(stack: 5000)
        big2[4500] = 0xFF
        var h1 = Span<u64>(stack: 4)
        var h2 = Span<u64>(stack: 4)
        AlCertBundle.hash256(big1, start: 0, len: 5000, domain: 0x414C_4331, &h1)
        AlCertBundle.hash256(big2, start: 0, len: 5000, domain: 0x414C_4331, &h2)
        expect(h1[0] != h2[0] || h1[1] != h2[1] || h1[2] != h2[2] || h1[3] != h2[3])
    }

    test "verifies real RFC 8032 Ed25519 signatures and rejects forged [0x01,0..] sigs, tamper & wrong key (F-01)" {
        var digests = Span<u64>(stack: 20)
        for i in 0..20 { digests[i] = (i as u64) *% 0x1010_0101 +% 7 }
        var cert = Span<u32>(stack: 9)
        cert[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleRup, payloadWords: 8)
        cert[1] = 2
        cert[2] = 4
        cert[3] = 1
        cert[4] = 2
        cert[5] = 0
        cert[6] = 3
        cert[7] = 0
        cert[8] = 0
        var seed = Span<u8>(stack: 32)
        Ed25519Fe.storeLe64(&seed, at: 0, 0x605afdef9db1619d)
        Ed25519Fe.storeLe64(&seed, at: 8, 0xc42cec92f44a84ba)
        Ed25519Fe.storeLe64(&seed, at: 16, 0x1969327b69c54944)
        Ed25519Fe.storeLe64(&seed, at: 24, 0x607fae1c03ac3b70)
        var pk = Span<u8>(stack: 32)
        let allFlags: u32 = AlCertBundle.flagZeroUnsafe | AlCertBundle.flagPostRaCt | AlCertBundle.flagWheelerDdc | AlCertBundle.flagSignedEd25519
        var out = Span<u8>(stack: 512)
        let n: usize = AlCertBundle.emitSignedBundle(flags: allFlags, targetArch: 0x61726D3634, digests, cert, certWords: 9, seed, &pk, &out)
        expect(n == 420 && AlCertBundle.verifyBundle(out, bufLen: n, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.ok())

        // F-01: Forged 1-byte non-zero signature [0x01, 0..] with matching pubKey MUST BE REJECTED!
        var fakeSig = Span<u8>(stack: 64)
        fakeSig[0] = 1
        var forged = Span<u8>(stack: 512)
        let nF: usize = AlCertBundle.emitBundle(flags: allFlags, targetArch: 0x61726D3634, digests, cert, certWords: 9, pk, fakeSig, &forged)
        expect(AlCertBundle.verifyBundle(forged, bufLen: nF, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.errMissingSig)

        // 1-bit tamper -> errIntegrity; wrong pubKey -> errPubKeyMismatch; bad RUP cert -> errCertReplay
        out[40] = out[40] ^ 1
        expect(AlCertBundle.verifyBundle(out, bufLen: n, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.errIntegrity)
        out[40] = out[40] ^ 1
        pk[0] = pk[0] ^ 1
        expect(AlCertBundle.verifyBundle(out, bufLen: n, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.errPubKeyMismatch)
        pk[0] = pk[0] ^ 1
        cert[6] = 2
        let nBad: usize = AlCertBundle.emitSignedBundle(flags: allFlags, targetArch: 0x61726D3634, digests, cert, certWords: 9, seed, &pk, &out)
        expect(AlCertBundle.verifyBundle(out, bufLen: nBad, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.errCertReplay)
    }
}
