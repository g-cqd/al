/// RFC 8446 §7.1 TLS 1.3 Key Schedule (HKDF-based secret derivation, traffic keys, `Finished` MACs) and the
/// `X25519MLKEM768` (`0x11EC`) hybrid combiner. Record protection lives in [[TLS13RecordLayer]].
///
/// ```al
/// var a = Span<u8>(stack: 32)
/// var b = Span<u8>(stack: 32)
/// var out = Span<u8>(stack: 64)
/// a[0] = 0xAA
/// b[31] = 0x55
/// TLS13KeySchedule.combineHybridPQ(a, b, &out)
/// expect(out[0] == 0xAA && out[63] == 0x55)
/// ```
proven mod al.std.net.tls.tls13_keys

use al.std.crypto.aes_gcm
use al.std.crypto.constant_time
use al.std.crypto.hkdf
use al.std.crypto.hmac
use al.std.crypto.poly1305
use al.std.crypto.sha256
use al.std.crypto.x25519
use al.std.net.tls.tls13
use al.std.net.tls.tls13_record

/// RFC 8446 §7.1 Key Schedule (`proven`, `no_alloc`, `no_recursion`).
pub struct TLS13KeySchedule: Sendable {
    /// RFC 8446 §7.1 `Derive-Secret(secret, label, transcriptHash32)` -> 32-byte secret.
    pub static fun deriveSecret(
        _ secret32: Span<u8>, _ label: Span<u8>, labelLength: usize, _ transcriptHash32: Span<u8>, out32: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires secret32.count >= 32 && labelLength <= label.count && labelLength <= 64
        requires transcriptHash32.count >= 32 && out32.count >= 32
    } {
        HKDFSHA256.expandLabel(secret32, label, labelLength: labelLength, transcriptHash32, contextLength: 32, &out32, outputLength: 32)
    }

    /// Computes `Early Secret = HKDF-Extract(0^32, 0^32)` (no PSK, RFC 8446 §7.1).
    pub static fun deriveEarlySecret(earlySecret32: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires earlySecret32.count >= 32
    } {
        var zeros = Span<u8>(stack: 32)
        for i in 0..32 {
            zeros[i] = 0
        }
        HKDFSHA256.extract(zeros, saltLength: 32, zeros, inputKeyMaterialLength: 32, &earlySecret32)
    }

    /// RFC 8446 §7.1 `Handshake Secret = HKDF-Extract(Derive-Secret(earlySecret, "derived", SHA256("")), sharedSecret)`.
    /// Supports both 32-byte X25519 AND 64-byte PQ Hybrid `X25519MLKEM768` (`mlKemSS32 || x25519SS32`).
    pub static fun deriveHandshakeSecret(
        _ earlySecret32: Span<u8>, _ sharedSecret: Span<u8>, sharedLength: usize, handshakeSecret32: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires earlySecret32.count >= 32 && handshakeSecret32.count >= 32
        requires sharedLength <= sharedSecret.count && (sharedLength == 32 || sharedLength == 64)
    } {
        var emptyHash = Span<u8>(stack: 32)
        var emptyIn = Span<u8>(stack: 1)
        SHA256.hash(emptyIn, len: 0, &emptyHash)
        var derived = Span<u8>(stack: 32)
        TLS13KeySchedule.deriveSecret(earlySecret32, "derived", labelLength: 7, emptyHash, &derived)
        HKDFSHA256.extract(derived, saltLength: 32, sharedSecret, inputKeyMaterialLength: sharedLength, &handshakeSecret32)
        ConstantTime.wipe(&derived)
    }

    /// RFC 8446 §7.1 `Master Secret = HKDF-Extract(Derive-Secret(handshakeSecret, "derived", SHA256("")), 0^32)`.
    pub static fun deriveMasterSecret(_ handshakeSecret32: Span<u8>, masterSecret32: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires handshakeSecret32.count >= 32 && masterSecret32.count >= 32
    } {
        var emptyHash = Span<u8>(stack: 32)
        var emptyIn = Span<u8>(stack: 1)
        SHA256.hash(emptyIn, len: 0, &emptyHash)
        var derived = Span<u8>(stack: 32)
        var zeros = Span<u8>(stack: 32)
        for i in 0..32 {
            zeros[i] = 0
        }
        TLS13KeySchedule.deriveSecret(handshakeSecret32, "derived", labelLength: 7, emptyHash, &derived)
        HKDFSHA256.extract(derived, saltLength: 32, zeros, inputKeyMaterialLength: 32, &masterSecret32)
        ConstantTime.wipe(&derived)
    }

    /// Combines 32-byte ML-KEM-768 shared secret and 32-byte X25519 shared secret into 64-byte `X25519MLKEM768` IKM.
    pub static fun combineHybridPQ(_ mlKemSS32: Span<u8>, _ x25519SS32: Span<u8>, out64: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires mlKemSS32.count >= 32 && x25519SS32.count >= 32 && out64.count >= 64
    } {
        for i in 0..32 {
            out64[i] = mlKemSS32[i]
            out64[32 + i] = x25519SS32[i]
        }
    }

    /// Derives traffic key (`16` bytes for AES-128-GCM, `32` bytes for ChaCha20-Poly1305) + 12-byte IV (RFC 8446 §7.3).
    /// Explicitly requires a supported TLS 1.3 cipher suite (`0x1301` or `0x1303`) — zero silent fallback.
    pub static fun deriveTrafficKeys(
        _ trafficSecret32: Span<u8>, cipherSuite: u16, keyOut: inout Span<u8>, iv12: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires cipherSuite == 0x1301 || cipherSuite == 0x1303
        requires trafficSecret32.count >= 32 && keyOut.count >= 32 && iv12.count >= 12
    } {
        let keyLen: usize = cipherSuite == TLS13Constants.aes128GcmSha256 ? 16 : 32
        var emptyCtx = Span<u8>(stack: 1)
        HKDFSHA256.expandLabel(trafficSecret32, "key", labelLength: 3, emptyCtx, contextLength: 0, &keyOut, outputLength: keyLen)
        HKDFSHA256.expandLabel(trafficSecret32, "iv", labelLength: 2, emptyCtx, contextLength: 0, &iv12, outputLength: 12)
    }

    /// RFC 8446 §7.2 `KeyUpdate`: `nextSecret = HKDF-Expand-Label(currentSecret, "traffic upd", "", 32)`.
    pub static fun updateTrafficSecret(_ currentSecret32: Span<u8>, nextSecret32: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires currentSecret32.count >= 32 && nextSecret32.count >= 32
    } {
        var emptyCtx = Span<u8>(stack: 1)
        HKDFSHA256.expandLabel(currentSecret32, "traffic upd", labelLength: 11, emptyCtx, contextLength: 0, &nextSecret32, outputLength: 32)
    }

    /// RFC 8446 §4.4.4 `Finished` verify_data = `HMAC-SHA256(HKDF-Expand-Label(baseSecret, "finished", "", 32), transcriptHash32)`.
    pub static fun computeFinishedMac(_ baseSecret32: Span<u8>, _ transcriptHash32: Span<u8>, mac32: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires baseSecret32.count >= 32 && transcriptHash32.count >= 32 && mac32.count >= 32
    } {
        var finKey = Span<u8>(stack: 32)
        var emptyCtx = Span<u8>(stack: 1)
        HKDFSHA256.expandLabel(baseSecret32, "finished", labelLength: 8, emptyCtx, contextLength: 0, &finKey, outputLength: 32)
        HMACSHA256.mac(finKey, keyLength: 32, transcriptHash32, messageLength: 32, &mac32)
        ConstantTime.wipe(&finKey)
    }

    /// Constant-time verification of peer's 32-byte `Finished` MAC.
    pub static fun verifyFinishedMac(_ baseSecret32: Span<u8>, _ transcriptHash32: Span<u8>, _ peerMac32: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires baseSecret32.count >= 32 && transcriptHash32.count >= 32 && peerMac32.count >= 32
    } {
        var expected = Span<u8>(stack: 32)
        TLS13KeySchedule.computeFinishedMac(baseSecret32, transcriptHash32, &expected)
        var peerSlice = Span<u8>(stack: 32)
        for i in 0..32 {
            peerSlice[i] = peerMac32[i]
        }
        let ok: bool = ConstantTime.equalBytes(expected, peerSlice)
        ConstantTime.wipe(&expected)
        ok
    }
}

test "TLS13KeySchedule + TLS13RecordLayer run full X25519MLKEM768 key schedule, Finished MAC, AES-GCM & ChaCha20 records + KeyUpdate" {
    // 1. Ephemeral X25519 ECDHE + simulated 32B ML-KEM-768 SS -> 64B X25519MLKEM768 hybrid shared secret
    var cliPriv = Span<u8>(stack: 32)
    var srvPriv = Span<u8>(stack: 32)
    var cliPub = Span<u8>(stack: 32)
    var srvPub = Span<u8>(stack: 32)
    var xSSCli = Span<u8>(stack: 32)
    var xSSSrv = Span<u8>(stack: 32)
    var pqSS = Span<u8>(stack: 32)
    for i in 0..32 {
        cliPriv[i] = (i +% 11) as u8
        srvPriv[i] = (i +% 77) as u8
        pqSS[i] = (i ^ 0xA5) as u8
    }
    let kOk: bool = X25519.publicKey(cliPriv, &cliPub) && X25519.publicKey(srvPriv, &srvPub)
        && X25519.scalarMult(cliPriv, srvPub, &xSSCli) && X25519.scalarMult(srvPriv, cliPub, &xSSSrv)
    var hybridSS = Span<u8>(stack: 64)
    TLS13KeySchedule.combineHybridPQ(pqSS, xSSCli, &hybridSS)

    // 2. Full RFC 8446 §7.1 key schedule: Early -> Handshake -> Finished MAC -> Master -> App Traffic
    var early = Span<u8>(stack: 32)
    var hs = Span<u8>(stack: 32)
    var master = Span<u8>(stack: 32)
    var transcript = Span<u8>(stack: 32)
    var srvHsSec = Span<u8>(stack: 32)
    var appSec = Span<u8>(stack: 32)
    SHA256.hash("TLS13-ClientHello-ServerHello", len: 29, &transcript)
    TLS13KeySchedule.deriveEarlySecret(&early)
    TLS13KeySchedule.deriveHandshakeSecret(early, hybridSS, sharedLength: 64, &hs)
    TLS13KeySchedule.deriveSecret(hs, "s hs traffic", labelLength: 12, transcript, &srvHsSec)
    var finMac = Span<u8>(stack: 32)
    TLS13KeySchedule.computeFinishedMac(srvHsSec, transcript, &finMac)
    let finOk: bool = TLS13KeySchedule.verifyFinishedMac(srvHsSec, transcript, finMac)
    finMac[0] ^= 1
    let badFinRejected: bool = !TLS13KeySchedule.verifyFinishedMac(srvHsSec, transcript, finMac)

    TLS13KeySchedule.deriveMasterSecret(hs, &master)
    TLS13KeySchedule.deriveSecret(master, "c ap traffic", labelLength: 12, transcript, &appSec)

    // 3. Seal & open TLS 1.3 record under BOTH AES-128-GCM and ChaCha20-Poly1305 + KeyUpdate rotation.
    var key = Span<u8>(stack: 32)
    var iv = Span<u8>(stack: 12)
    var rec = Span<u8>(stack: 256)
    var ptOut = Span<u8>(capacity: 16_624)
    let msg: Span<u8> = "GET /tls13-pq HTTP/2\r\n"

    TLS13KeySchedule.deriveTrafficKeys(appSec, cipherSuite: TLS13Constants.aes128GcmSha256, &key, &iv)
    let aesLen: usize = TLS13RecordLayer.sealRecord(TLS13Constants.aes128GcmSha256, key, iv, seq: 0, contentType: TLS13Constants.contentApplicationData, msg, ptLen: msg.count, &rec)
    let aesOpen: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.aes128GcmSha256, key, iv, seq: 0, rec, recordLen: aesLen, &ptOut)
    let aesOk: bool = aesOpen.ok && aesOpen.contentType == 23 && aesOpen.plaintextLength == msg.count && ptOut[0] == 71 && ptOut[msg.count - 1] == 10

    var nextSec = Span<u8>(stack: 32)
    TLS13KeySchedule.updateTrafficSecret(appSec, &nextSec)
    TLS13KeySchedule.deriveTrafficKeys(nextSec, cipherSuite: TLS13Constants.chacha20Poly1305Sha256, &key, &iv)
    let ccLen: usize = TLS13RecordLayer.sealRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 0, contentType: TLS13Constants.contentApplicationData, msg, ptLen: msg.count, &rec)
    let ccOpen: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 0, rec, recordLen: ccLen, &ptOut)
    // Tampered record byte MUST fail authentication.
    rec[6] ^= 0xFF
    let tamperFail: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 0, rec, recordLen: ccLen, &ptOut)

    expect(kOk)
    expect(ConstantTime.equalBytes(xSSCli, xSSSrv))
    expect(finOk)
    expect(badFinRejected)
    expect(aesOk)
    expect(ccOpen.ok)
    expect(ccOpen.plaintextLength == msg.count)
    expect(!tamperFail.ok)
}
