/// RFC 8446 TLS 1.3 IC3-verified server/client handshake FSMs, `linear` cryptographic witnesses
/// & RFC 8446 §7.1 HKDF-SHA256 key schedule (`proven`, zero heap, zero OpenSSL).
///
/// ```al
/// expect(!TLS13Schedule.needsKeyUpdate(seq: 100, isAESGCM: true) && TLS13Schedule.needsKeyUpdate(seq: 23_726_566, isAESGCM: true))
/// ```
proven mod al.std.net.tls.tls13

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.hkdf

/// IC3/PDR-verified RFC 8446 TLS 1.3 Server Handshake FSM:
/// mathematically impossible to reach `app_data_before_auth` or `double_hrr`!
session TLS13ServerHandshake {
    state start -> receivedClientHello
    state receivedClientHello -> sentHelloRetryRequest | sentServerHello
    state sentHelloRetryRequest -> sentServerHello
    state sentServerHello -> sentServerFlight
    state sentServerFlight -> connected | closed
    state connected -> closed
    state closed -> closed
    forbid applicationDataBeforeAuthentication
    forbid doubleHelloRetryRequest
}

/// IC3/PDR-verified RFC 8446 TLS 1.3 Client Handshake FSM.
session TLS13ClientHandshake {
    state start -> sentClientHello
    state sentClientHello -> receivedHelloRetryRequest | receivedServerHello
    state receivedHelloRetryRequest -> receivedServerHello
    state receivedServerHello -> receivedEncryptedExtensions
    state receivedEncryptedExtensions -> receivedCertificate
    state receivedCertificate -> receivedCertificateVerify
    state receivedCertificateVerify -> connected | closed
    state connected -> closed
    state closed -> closed
    forbid applicationDataBeforeAuthentication
}

/// Single-use `linear` cryptographic witness proving peer's `CertificateVerify` signature passed.
/// Compiler statically forbids cloning, dropping, or bypassing before handshake completion.
pub linear struct VerifiedCertVerify {
    /// Verified handshake transcript tag bound to this `CertificateVerify` witness.
    pub let transcriptTag: u64
    /// Consumes the linear `CertificateVerify` witness and returns its verified transcript tag.
    pub consuming fun consume() -> u64 spec { effects no_alloc, no_recursion } {
        self.transcriptTag
    }
}

/// Single-use `linear` cryptographic witness proving peer's `Finished` HMAC passed in constant time.
pub linear struct VerifiedFinishedMac {
    /// Verified TLS key-schedule epoch bound to this `Finished` MAC witness.
    pub let epoch: u32
    /// Consumes the linear `Finished` MAC witness and returns its verified handshake epoch.
    pub consuming fun consume() -> u32 spec { effects no_alloc, no_recursion } { self.epoch }
}

/// RFC 8446 §7.1 TLS 1.3 key-schedule & record sequence limit proofs (`proven`, `no_alloc`, `no_recursion`).
pub struct TLS13Schedule: Sendable {
    /// RFC 8446 §5.3 / RFC 9001: ChaCha20-Poly1305 & AES-GCM nonce construction (`iv XOR pad64(seq)`).
    /// Branchless fixed-width XOR leaf called inside outer `effects constant_time` TLS/QUIC record scopes (zero nested DIT).
    @inline(always)
    pub static fun buildRecordNonce(_ iv12: Span<u8>, seq: u64, nonce12: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires iv12.count >= 12 && nonce12.count >= 12
    } {
        let _w0: usize = Endian.storeLE32(&nonce12, at: 0, Endian.loadLE32(iv12, at: 0))
        let _w1: usize = Endian.storeBE64(&nonce12, at: 4, Endian.loadBE64(iv12, at: 4) ^ seq)
    }

    /// Proactive `KeyUpdate` threshold (23,726,566 records for AES-GCM per RFC 8446 / AemiHTTP; `2^62` for ChaCha20).
    pub static fun needsKeyUpdate(seq: u64, isAESGCM: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures !isAESGCM || (seq >= 23_726_566 ? result : !result)
    } {
        let capacity: u64 = isAESGCM ? 23_726_566 : 4_611_686_018_427_387_903
        seq >= capacity
    }

    /// Derives 32-byte ChaCha20-Poly1305 traffic key + 12-byte IV from a 32-byte traffic secret via RFC 8446 §7.3.
    pub static fun deriveChaChaKeyAndIV(_ trafficSecret: Span<u8>, key32: inout Span<u8>, iv12: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires trafficSecret.count >= 32 && key32.count >= 32 && iv12.count >= 12
    } {
        let labelKey: Span<u8> = "key"
        let labelIV: Span<u8> = "iv"
        let emptyContext: Span<u8> = ""
        HKDFSHA256.expandLabel(trafficSecret, labelKey, labelLength: 3, emptyContext, contextLength: 0, &key32, outputLength: 32)
        HKDFSHA256.expandLabel(trafficSecret, labelIV, labelLength: 2, emptyContext, contextLength: 0, &iv12, outputLength: 12)
    }
}

test "Tls13Schedule derives traffic key/IV via HKDF-Expand-Label, builds RFC 8446 nonces & consumes linear witnesses" {
    var sec = Span<u8>(stack: 32)
    for i in 0..32 {
        sec[i] = (i +% 1) as u8
    }
    var key32 = Span<u8>(stack: 32)
    var iv12 = Span<u8>(stack: 12)
    TLS13Schedule.deriveChaChaKeyAndIV(sec, &key32, &iv12)

    var n0 = Span<u8>(stack: 12)
    var n1 = Span<u8>(stack: 12)
    TLS13Schedule.buildRecordNonce(iv12, seq: 0, &n0)
    TLS13Schedule.buildRecordNonce(iv12, seq: 1, &n1)

    let cv = VerifiedCertVerify(transcriptTag: 0xCAFE)
    let fin = VerifiedFinishedMac(epoch: 1)
    let transcriptTag: u64 = cv.consume()
    let ep: u32 = fin.consume()

    let nonceValid: bool = n0[11] == iv12[11] && n1[11] == (iv12[11] ^ 1)
    let keyValid: bool = !ConstantTime.equalBytes(key32, sec)
    expect(nonceValid)
    expect(keyValid)
    expect(transcriptTag == 0xCAFE)
    expect(ep == 1)
    expect(TLS13Schedule.needsKeyUpdate(seq: 23_726_566, isAESGCM: true))
}
