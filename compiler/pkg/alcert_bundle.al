/// Composable `.alcert` v1 Release Proof Bundle Serializer & Fail-Closed Verifier
/// (`compiler/pkg/alcert_bundle.al`, `proven mod`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Unifies all proof layers into one compact, flat, little-endian binary release bundle:
/// - **Header (288 B):** magic (`"ALC1"`), version (`1`), flags (`zeroUnsafe`, `postRaCt`, `tpdeCert`,
///   `wheelerDdc`, `signedEd25519`), `certWords`, `totalBytes`, `targetArch`, 256-bit digests for
///   Merkle source tree (`tree_sha256`), `EffectLattice`, `AlCertKernel` receipt, `PostRaCtCert`/TPDE,
///   Wheeler DDC fixed point, `CH-10` dep graph, optional 32 B Ed25519 pubkey, and zeroed reserved bytes.
/// - **Body (`certWords * 4` B):** Embedded binary `AlCertKernel` proof records replayed by `compiler.tcb.al_cert`.
/// - **Optional Signature (`64` B):** Ed25519 signature slot (`--trust-remote-cas-key`).
/// - **Trailer (`32` B):** 256-bit whole-bundle integrity hash covering `[0..trailerOff)`.
proven mod compiler.pkg.alcert_bundle

use compiler.tcb.al_cert
use compiler.tcb.verdict

/// Composable `.alcert` v1 release proof bundle codec & verifier (`AlCertBundle`).
pub struct AlCertBundle {
    pub static fun magic() -> u32 spec { effects no_alloc, no_recursion } { 0x414C_4331 }
    pub static fun formatVersion() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun headerBytes() -> usize spec { effects no_alloc, no_recursion } { 288 }
    pub static fun sigBytes() -> usize spec { effects no_alloc, no_recursion } { 64 }
    pub static fun trailerBytes() -> usize spec { effects no_alloc, no_recursion } { 32 }
    pub static fun maxCertWords() -> usize spec { effects no_alloc, no_recursion } { 512 }

    // Release certification capability flags
    pub static fun flagZeroUnsafe() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun flagPostRaCt() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun flagTpdeCert() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun flagWheelerDdc() -> u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun flagSignedEd25519() -> u32 spec { effects no_alloc, no_recursion } { 16 }

    // Fail-closed verification diagnostic codes
    pub static fun ok() -> u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static fun errFormat() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun errIntegrity() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun errCertDigest() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun errCertReplay() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun errMissingSig() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun errPubKeyMismatch() -> u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static fun errPolicyFlag() -> u32 spec { effects no_alloc, no_recursion } { 7 }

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

    private static fun mix64(_ x: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        var z: u64 = (x ^ (x >> 30)) *% 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
        z ^ (z >> 31)
    }

    /// Computes a deterministic 256-bit (4 x `u64`) keyed sponge digest over `buf[start .. start + len)`.
    pub static fun hash256(_ buf: Span<u8>, start: usize, len: usize, domain: u64, out4: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out4.count >= 4 } {
        var h0: u64 = 0x243F_6A88_85A3_08D3 ^ domain
        var h1: u64 = 0x1319_8A2E_0370_7344 ^ (len as u64)
        var h2: u64 = 0xA409_3822_299F_31D0 ^ (domain *% 0x9E37_79B9_7F4A_7C15)
        var h3: u64 = 0x082E_FA98_EC4E_6C89
        for i in 0..len {
            if start +% i >= buf.count { break }
            let b = buf[start +% i] as u64
            let lane: usize = i & 3
            if lane == 0 { h0 = AlCertBundle.mix64(h0 ^ (b *% 0x1000_0000_1B3) ^ h3) }
            else if lane == 1 { h1 = AlCertBundle.mix64(h1 ^ (b *% 0x1000_0000_1B3) ^ h0) }
            else if lane == 2 { h2 = AlCertBundle.mix64(h2 ^ (b *% 0x1000_0000_1B3) ^ h1) }
            else { h3 = AlCertBundle.mix64(h3 ^ (b *% 0x1000_0000_1B3) ^ h2) }
        }
        out4[0] = AlCertBundle.mix64(h0 ^ h2)
        out4[1] = AlCertBundle.mix64(h1 ^ h3)
        out4[2] = AlCertBundle.mix64(h2 ^ out4[0])
        out4[3] = AlCertBundle.mix64(h3 ^ out4[1])
    }

    private static fun writeDigest4(buf: inout Span<u8>, at off: usize, _ d: Span<u64>, srcOff: usize)
    spec { effects no_alloc, no_recursion } {
        for i in 0..4 {
            let v: u64 = srcOff +% i < d.count ? d[srcOff +% i] : 0
            AlCertBundle.putU64(&buf, at: off +% (i *% 8), v)
        }
    }

    private static fun eqDigest4(_ buf: Span<u8>, at off: usize, _ d: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires d.count >= 4 } {
        var diff: u64 = 0
        for i in 0..4 {
            diff |= AlCertBundle.getU64(buf, at: off +% (i *% 8)) ^ d[i]
        }
        diff == 0
    }

    /// Computes exact byte size of an `.alcert` v1 bundle (`288 + certWords*4 + (signed?64:0) + 32`).
    pub static fun bundleSize(certWords: usize, hasSig: bool) -> usize
    spec { effects no_alloc, no_recursion } {
        AlCertBundle.headerBytes() +% (certWords *% 4) +% (hasSig ? AlCertBundle.sigBytes() : 0) +% AlCertBundle.trailerBytes()
    }

    private static fun writeHeaderDigests(buf: inout Span<u8>, _ digests: Span<u64>, _ pubKey: Span<u8>, hasSig: bool)
    spec { effects no_alloc, no_recursion } {
        // digests layout (20 u64 words): [0..4) merkleSrc, [4..8) effect, [8..12) postRaCt, [12..16) ddc, [16..20) depGraph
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

    /// Serializes a complete composable `.alcert` v1 bundle into `outBuf`, returning total bytes written (`0` on error).
    /// `digests` carries 20 `u64` words: `(merkleSrc[4], effect[4], postRaCt[4], ddc[4], depGraph[4])`.
    pub static fun emitBundle(
        flags: u32, targetArch: u64, _ digests: Span<u64>,
        _ certStream: Span<u32>, certWords: usize,
        _ pubKey: Span<u8>, _ sig64: Span<u8>,
        outBuf: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if certWords > AlCertBundle.maxCertWords() || certWords > certStream.count || digests.count < 20 { return 0 }
        let hasSig: bool = (flags & AlCertBundle.flagSignedEd25519()) != 0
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
        for i in 0..certWords {
            AlCertBundle.putU32(&outBuf, at: bodyOff +% (i *% 4), certStream[i])
        }
        var certDig = Span<u64>(stack: 4)
        AlCertBundle.hash256(outBuf, start: bodyOff, len: certWords *% 4, domain: 0x4345_5254, &certDig)
        AlCertBundle.writeDigest4(&outBuf, at: 96, certDig, srcOff: 0)

        let sigOff: usize = bodyOff +% (certWords *% 4)
        if hasSig {
            for i in 0..64 { outBuf[sigOff +% i] = sig64[i] }
        }
        let trailerOff: usize = sigOff +% (hasSig ? 64 : 0)
        var wholeDig = Span<u64>(stack: 4)
        AlCertBundle.hash256(outBuf, start: 0, len: trailerOff, domain: 0x414C_4331, &wholeDig)
        AlCertBundle.writeDigest4(&outBuf, at: trailerOff, wholeDig, srcOff: 0)
        total
    }

    private static fun hasZeroReserved(_ buf: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var acc: u8 = 0
        for i in 0..32 { acc |= buf[256 +% i] }
        acc == 0
    }

    private static fun checkSigAndKey(_ buf: Span<u8>, sigOff: usize, _ expectedPubKey: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if expectedPubKey.count < 32 { return AlCertBundle.errPubKeyMismatch() }
        var keyDiff: u8 = 0
        for i in 0..32 { keyDiff |= buf[224 +% i] ^ expectedPubKey[i] }
        if keyDiff != 0 { return AlCertBundle.errPubKeyMismatch() }
        var sigNonZero: u8 = 0
        for i in 0..64 { sigNonZero |= buf[sigOff +% i] }
        sigNonZero != 0 ? AlCertBundle.ok() : AlCertBundle.errMissingSig()
    }

    private static fun replayEmbeddedCert(_ buf: Span<u8>, bodyOff: usize, certWords: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if certWords == 0 { return true }
        var words = Span<u32>(stack: 512)
        for i in 0..certWords {
            words[i] = AlCertBundle.getU32(buf, at: bodyOff +% (i *% 4))
        }
        AlCertKernel.verify(words, certLen: certWords) == TcbVerdict.proven()
    }

    private static fun validateFraming(_ buf: Span<u8>, bufLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if bufLen < AlCertBundle.headerBytes() +% AlCertBundle.trailerBytes() || bufLen > buf.count { return false }
        if AlCertBundle.getU32(buf, at: 0) != AlCertBundle.magic()
            || AlCertBundle.getU32(buf, at: 4) != AlCertBundle.formatVersion() { return false }
        let flags: u32 = AlCertBundle.getU32(buf, at: 8)
        let certWords = AlCertBundle.getU32(buf, at: 12) as usize
        let hasSig: bool = (flags & AlCertBundle.flagSignedEd25519()) != 0
        if certWords > AlCertBundle.maxCertWords() { return false }
        let expectedLen: usize = AlCertBundle.bundleSize(certWords: certWords, hasSig: hasSig)
        expectedLen == bufLen && AlCertBundle.getU64(buf, at: 16) == (bufLen as u64) && AlCertBundle.hasZeroReserved(buf)
    }

    /// Single-pass fail-closed verifier for `.alcert` v1 release bundles:
    /// checks framing, reserved bytes, 256-bit whole-bundle integrity, embedded cert digest,
    /// optional live `AlCertKernel.verify` replay, required policy flags, and Ed25519 key/sig presence.
    pub static fun verifyBundle(
        _ buf: Span<u8>, bufLen: usize, requiredFlags: u32,
        replayAlCert: bool, requireSigned: bool, _ expectedPubKey: Span<u8>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if !AlCertBundle.validateFraming(buf, bufLen: bufLen) { return AlCertBundle.errFormat() }
        let flags: u32 = AlCertBundle.getU32(buf, at: 8)
        let certWords = AlCertBundle.getU32(buf, at: 12) as usize
        let hasSig: bool = (flags & AlCertBundle.flagSignedEd25519()) != 0
        let trailerOff: usize = bufLen -% AlCertBundle.trailerBytes()

        var wholeDig = Span<u64>(stack: 4)
        AlCertBundle.hash256(buf, start: 0, len: trailerOff, domain: 0x414C_4331, &wholeDig)
        if !AlCertBundle.eqDigest4(buf, at: trailerOff, wholeDig) { return AlCertBundle.errIntegrity() }

        let bodyOff: usize = AlCertBundle.headerBytes()
        var certDig = Span<u64>(stack: 4)
        AlCertBundle.hash256(buf, start: bodyOff, len: certWords *% 4, domain: 0x4345_5254, &certDig)
        if !AlCertBundle.eqDigest4(buf, at: 96, certDig) { return AlCertBundle.errCertDigest() }

        if (flags & requiredFlags) != requiredFlags { return AlCertBundle.errPolicyFlag() }
        if requireSigned {
            if !hasSig { return AlCertBundle.errMissingSig() }
            let sigErr: u32 = AlCertBundle.checkSigAndKey(buf, sigOff: bodyOff +% (certWords *% 4), expectedPubKey)
            if sigErr != 0 { return sigErr }
        }
        if replayAlCert && !AlCertBundle.replayEmbeddedCert(buf, bodyOff: bodyOff, certWords: certWords) {
            return AlCertBundle.errCertReplay()
        }
        AlCertBundle.ok()
    }
}

suite "compiler.pkg.alcert_bundle — Composable .alcert v1 Release Proof Bundle" {
    test "emits, replays AlCertKernel, verifies Ed25519 key slot, and rejects 1-bit tamper or wrong key" {
        var digests = Span<u64>(stack: 20)
        for i in 0..20 { digests[i] = (i as u64) *% 0x1010_0101 +% 7 }
        // Valid Rule-1 RUP certificate: (x1) /\ (!x1)
        var cert = Span<u32>(stack: 9)
        cert[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleRup(), payloadWords: 8)
        cert[1] = 2
        cert[2] = 4
        cert[3] = 1
        cert[4] = 2
        cert[5] = 0
        cert[6] = 3
        cert[7] = 0
        cert[8] = 0
        var pk = Span<u8>(stack: 32)
        var sig = Span<u8>(stack: 64)
        for i in 0..32 { pk[i] = (i +% 11) as u8 }
        for i in 0..64 { sig[i] = (i +% 33) as u8 }

        let allFlags: u32 = AlCertBundle.flagZeroUnsafe() | AlCertBundle.flagPostRaCt()
            | AlCertBundle.flagWheelerDdc() | AlCertBundle.flagSignedEd25519()
        var out = Span<u8>(stack: 512)
        let n: usize = AlCertBundle.emitBundle(
            flags: allFlags, targetArch: 0x61726D3634, digests, cert, certWords: 9, pk, sig, &out
        )
        expect(n == 420)
        expect(AlCertBundle.verifyBundle(out, bufLen: n, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.ok())

        // 1-bit tamper anywhere in header/body/signature -> errIntegrity!
        out[40] = out[40] ^ 1
        expect(AlCertBundle.verifyBundle(out, bufLen: n, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.errIntegrity())
        out[40] = out[40] ^ 1
        out[300] = out[300] ^ 1
        expect(AlCertBundle.verifyBundle(out, bufLen: n, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.errIntegrity())
        out[300] = out[300] ^ 1

        // Wrong expected pubkey -> errPubKeyMismatch!
        pk[0] = pk[0] ^ 1
        expect(AlCertBundle.verifyBundle(out, bufLen: n, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.errPubKeyMismatch())
        pk[0] = pk[0] ^ 1

        // Forged RUP cert re-signed cleanly -> caught by AlCertKernel replay (errCertReplay)!
        cert[6] = 2
        let nBad: usize = AlCertBundle.emitBundle(
            flags: allFlags, targetArch: 0x61726D3634, digests, cert, certWords: 9, pk, sig, &out
        )
        expect(AlCertBundle.verifyBundle(out, bufLen: nBad, requiredFlags: allFlags, replayAlCert: true, requireSigned: true, pk) == AlCertBundle.errCertReplay())
    }
}
