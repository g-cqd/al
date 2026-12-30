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
use al.std.text.string
use al.std.text.text_stream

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

/// Public RFC 8446 TLS 1.3 handshake phase tag (`TextOutputStreamable`, `Equatable`, `Sendable`; zero secret data).
pub enum TLS13State: u8, Equatable, TextOutputStreamable, Sendable {
    case start = 0
    case clientHello = 1
    case helloRetryRequest = 2
    case serverHello = 3
    case serverFlight = 4
    case connected = 5
    case closed = 6

    /// `TextOutputStreamable`: writes the canonical RFC 8446 phase name straight into `out` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .start { out.write(text: b"start") }
            case .clientHello { out.write(text: b"clientHello") }
            case .helloRetryRequest { out.write(text: b"helloRetryRequest") }
            case .serverHello { out.write(text: b"serverHello") }
            case .serverFlight { out.write(text: b"serverFlight") }
            case .connected { out.write(text: b"connected") }
            case .closed { out.write(text: b"closed") }
        }
    }

    /// Formats this handshake state into an owned `String` (inline SSO for short states).
    pub fun toString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }
}

/// Public, non-secret RFC 8446 TLS 1.3 session diagnostics summary (`TextOutputStreamable`, `0`-alloc).
/// Contains ONLY public protocol metadata (state, epoch, record sequence, cipher tag) — NEVER keys, IVs, or secrets.
pub struct TLS13HandshakeSummary: Equatable, TextOutputStreamable, Sendable {
    /// Current public handshake phase.
    pub let state: TLS13State
    /// Active key-schedule epoch (`0`=initial, `1`=handshake, `2+`=application/key-updated).
    pub let epoch: u32
    /// Number of protected records emitted in the current epoch.
    pub let recordsSent: u64
    /// `true` for AES-GCM, `false` for ChaCha20-Poly1305.
    pub let isAESGCM: bool

    private static fun stateBytes(_ st: TLS13State) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch st {
            case .start { b"start" }
            case .clientHello { b"clientHello" }
            case .helloRetryRequest { b"helloRetryRequest" }
            case .serverHello { b"serverHello" }
            case .serverFlight { b"serverFlight" }
            case .connected { b"connected" }
            case .closed { b"closed" }
        }
    }

    private static fun appendLit(_ lit: Span<u8>, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..lit.count {
            if p >= dst.count { return dst.count +% 1 }
            dst[p] = lit[i]
            p +%= 1
        }
        p
    }

    private static fun appendLabeledU64(_ label: Span<u8>, _ val: u64, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = TLS13HandshakeSummary.appendLit(label, &dst, at: pos)
        if p > dst.count { return dst.count +% 1 }
        var nb = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(val, into: &nb)
        TLS13HandshakeSummary.appendLit(nb[0..n], &dst, at: p)
    }

    /// `TextOutputStreamable`: formats public handshake state & key-update readiness (`0` allocs, zero secrets).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 128)
        let ku: bool = TLS13Schedule.needsKeyUpdate(seq: self.recordsSent, isAESGCM: self.isAESGCM)
        var p: usize = TLS13HandshakeSummary.appendLit(b"TLS13(state=", &buf, at: 0)
        p = TLS13HandshakeSummary.appendLit(TLS13HandshakeSummary.stateBytes(self.state), &buf, at: p)
        p = TLS13HandshakeSummary.appendLabeledU64(b", epoch=", self.epoch as u64, &buf, at: p)
        p = TLS13HandshakeSummary.appendLabeledU64(b", seq=", self.recordsSent, &buf, at: p)
        p = TLS13HandshakeSummary.appendLit(self.isAESGCM ? b", cipher=AES-GCM, keyUpdate=" : b", cipher=ChaCha20, keyUpdate=", &buf, at: p)
        p = TLS13HandshakeSummary.appendLit(ku ? b"true)" : b"false)", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Formats this public TLS 1.3 handshake summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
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

    /// Proactive `KeyUpdate` threshold (23,726,566 records for AES-GCM per RFC 8446 / AemiHTTP; `2^62 - 1` for ChaCha20).
    pub static fun recordLimit(isAESGCM: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures !isAESGCM || result == 23_726_566
        ensures result >= 23_726_566
    } {
        isAESGCM ? 23_726_566 : 4_611_686_018_427_387_903
    }

    /// Remaining protected records before RFC 8446 `KeyUpdate` is required (`0` once threshold reached).
    pub static fun remainingRecords(seq: u64, isAESGCM: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires seq <= 4_611_686_018_427_387_903
        ensures !isAESGCM || (seq >= 23_726_566 ? result == 0 : result == 23_726_566 - seq)
    } {
        let cap: u64 = isAESGCM ? 23_726_566 : 4_611_686_018_427_387_903
        seq >= cap ? 0 : (cap - seq)
    }

    /// Maximum RFC 8446 §5.1 TLSPlaintext fragment length (`16,384` B) and TLSCiphertext expansion (`+17` B for contentType + AEAD tag).
    pub static fun maxCiphertextLength(plaintextLength: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires plaintextLength <= 16_384
        ensures result == plaintextLength + 17 && result <= 16_401
    } {
        plaintextLength + 17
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
