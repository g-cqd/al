/// RFC 8446 TLS 1.3 Full Key Schedule, PQ Hybrid `X25519MLKEM768` (`0x11EC`) Combiner
/// & Encrypted Record Layer (`TLS_AES_128_GCM_SHA256` + `TLS_CHACHA20_POLY1305_SHA256`, `proven`).
proven mod al.std.net.tls.tls13_record

use al.std.crypto.aes_gcm
use al.std.crypto.constant_time
use al.std.crypto.hkdf
use al.std.crypto.hmac
use al.std.crypto.poly1305
use al.std.crypto.sha256
use al.std.crypto.x25519
use al.std.net.tls.tls13

/// RFC 8446 TLS 1.3 cipher suite & named group identifiers (`proven`).
pub struct TLS13Constants: Sendable {
    /// `TLS_AES_128_GCM_SHA256` cipher suite (`0x1301`).
    pub static let aes128GcmSha256: u16 = 0x1301
    /// `TLS_CHACHA20_POLY1305_SHA256` cipher suite (`0x1303`).
    pub static let chacha20Poly1305Sha256: u16 = 0x1303
    /// X25519 ECDHE named group (`0x001D`).
    pub static let groupX25519: u16 = 0x001D
    /// Post-quantum hybrid `X25519MLKEM768` named group (`0x11EC`).
    pub static let groupX25519MLKEM768: u16 = 0x11EC
    /// TLS record inner content type `alert` (`21`).
    pub static let contentAlert: u8 = 21
    /// TLS record inner content type `handshake` (`22`).
    pub static let contentHandshake: u8 = 22
    /// TLS record inner content type `application_data` (`23`).
    pub static let contentApplicationData: u8 = 23
}

/// Outcome of opening one RFC 8446 §5.2 `TLSCiphertext` record.
pub struct TLS13RecordOpenResult: Sendable {
    /// `true` when AEAD tag authentication and inner content-type unpadding succeeded.
    pub let ok: bool
    /// Decrypted RFC 8446 §5.2 inner content type (see [[TLS13Constants]]).
    pub let contentType: u8
    /// Length in bytes of the decrypted plaintext excluding inner padding and content-type byte.
    pub let plaintextLength: usize
}

/// Complete RFC 8446 §7.1 Key Schedule & §5.2 AEAD Record Layer (`proven`, `no_alloc`, `no_recursion`).
pub struct TLS13RecordLayer: Sendable {
    /// RFC 8446 §7.1 `Derive-Secret(secret, label, transcriptHash32)` -> 32-byte secret.
    pub fun deriveSecret(
        _ secret32: Span<u8>, _ label: Span<u8>, labelLength: usize, _ transcriptHash32: Span<u8>, mut out32: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires secret32.count >= 32 && labelLength <= label.count && labelLength <= 64
        requires transcriptHash32.count >= 32 && out32.count >= 32
    } {
        HKDFSHA256.expandLabel(secret32, label, labelLength: labelLength, transcriptHash32, contextLength: 32, mut out32, outputLength: 32)
    }

    /// Computes `Early Secret = HKDF-Extract(0^32, 0^32)` (no PSK, RFC 8446 §7.1).
    pub fun deriveEarlySecret(mut earlySecret32: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires earlySecret32.count >= 32
    } {
        var zeros = Span<u8>(capacity: 32)
        for i in 0..32 { zeros[i] = 0 }
        HKDFSHA256.extract(zeros, saltLength: 32, zeros, inputKeyMaterialLength: 32, mut earlySecret32)
    }

    /// RFC 8446 §7.1 `Handshake Secret = HKDF-Extract(Derive-Secret(earlySecret, "derived", SHA256("")), sharedSecret)`.
    /// Supports both 32-byte X25519 AND 64-byte PQ Hybrid `X25519MLKEM768` (`mlKemSS32 || x25519SS32`).
    pub fun deriveHandshakeSecret(
        _ earlySecret32: Span<u8>, _ sharedSecret: Span<u8>, sharedLength: usize, mut handshakeSecret32: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires earlySecret32.count >= 32 && handshakeSecret32.count >= 32
        requires sharedLength <= sharedSecret.count && (sharedLength == 32 || sharedLength == 64)
    } {
        var emptyHash = Span<u8>(capacity: 32)
        var emptyIn = Span<u8>(capacity: 1)
        SHA256.hash(emptyIn, len: 0, mut emptyHash)
        var derived = Span<u8>(capacity: 32)
        TLS13RecordLayer.deriveSecret(earlySecret32, "derived", labelLength: 7, emptyHash, mut derived)
        HKDFSHA256.extract(derived, saltLength: 32, sharedSecret, inputKeyMaterialLength: sharedLength, mut handshakeSecret32)
        ConstantTime.wipe(mut derived)
    }

    /// RFC 8446 §7.1 `Master Secret = HKDF-Extract(Derive-Secret(handshakeSecret, "derived", SHA256("")), 0^32)`.
    pub fun deriveMasterSecret(_ handshakeSecret32: Span<u8>, mut masterSecret32: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires handshakeSecret32.count >= 32 && masterSecret32.count >= 32
    } {
        var emptyHash = Span<u8>(capacity: 32)
        var emptyIn = Span<u8>(capacity: 1)
        SHA256.hash(emptyIn, len: 0, mut emptyHash)
        var derived = Span<u8>(capacity: 32)
        var zeros = Span<u8>(capacity: 32)
        for i in 0..32 { zeros[i] = 0 }
        TLS13RecordLayer.deriveSecret(handshakeSecret32, "derived", labelLength: 7, emptyHash, mut derived)
        HKDFSHA256.extract(derived, saltLength: 32, zeros, inputKeyMaterialLength: 32, mut masterSecret32)
        ConstantTime.wipe(mut derived)
    }

    /// Combines 32-byte ML-KEM-768 shared secret and 32-byte X25519 shared secret into 64-byte `X25519MLKEM768` IKM.
    pub fun combineHybridPQ(_ mlKemSS32: Span<u8>, _ x25519SS32: Span<u8>, mut out64: Span<u8>)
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
    /// Explicitly requires a supported TLS 1.3 cipher suite (`0x1301` or `0x1303`) — zero silent fallback!
    pub fun deriveTrafficKeys(
        _ trafficSecret32: Span<u8>, cipherSuite: u16, mut keyOut: Span<u8>, mut iv12: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires cipherSuite == 0x1301 || cipherSuite == 0x1303
        requires trafficSecret32.count >= 32 && keyOut.count >= 32 && iv12.count >= 12
    } {
        let keyLen: usize = cipherSuite == TLS13Constants.aes128GcmSha256 ? 16 : 32
        var emptyCtx = Span<u8>(capacity: 1)
        HKDFSHA256.expandLabel(trafficSecret32, "key", labelLength: 3, emptyCtx, contextLength: 0, mut keyOut, outputLength: keyLen)
        HKDFSHA256.expandLabel(trafficSecret32, "iv", labelLength: 2, emptyCtx, contextLength: 0, mut iv12, outputLength: 12)
    }

    /// RFC 8446 §7.2 `KeyUpdate`: `nextSecret = HKDF-Expand-Label(currentSecret, "traffic upd", "", 32)`.
    pub fun updateTrafficSecret(_ currentSecret32: Span<u8>, mut nextSecret32: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires currentSecret32.count >= 32 && nextSecret32.count >= 32
    } {
        var emptyCtx = Span<u8>(capacity: 1)
        HKDFSHA256.expandLabel(currentSecret32, "traffic upd", labelLength: 11, emptyCtx, contextLength: 0, mut nextSecret32, outputLength: 32)
    }

    /// RFC 8446 §4.4.4 `Finished` verify_data = `HMAC-SHA256(HKDF-Expand-Label(baseSecret, "finished", "", 32), transcriptHash32)`.
    pub fun computeFinishedMac(_ baseSecret32: Span<u8>, _ transcriptHash32: Span<u8>, mut mac32: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires baseSecret32.count >= 32 && transcriptHash32.count >= 32 && mac32.count >= 32
    } {
        var finKey = Span<u8>(capacity: 32)
        var emptyCtx = Span<u8>(capacity: 1)
        HKDFSHA256.expandLabel(baseSecret32, "finished", labelLength: 8, emptyCtx, contextLength: 0, mut finKey, outputLength: 32)
        HMACSHA256.mac(finKey, keyLength: 32, transcriptHash32, messageLength: 32, mut mac32)
        ConstantTime.wipe(mut finKey)
    }

    /// Constant-time verification of peer's 32-byte `Finished` MAC.
    pub fun verifyFinishedMac(_ baseSecret32: Span<u8>, _ transcriptHash32: Span<u8>, _ peerMac32: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires baseSecret32.count >= 32 && transcriptHash32.count >= 32 && peerMac32.count >= 32
    } {
        var expected = Span<u8>(capacity: 32)
        TLS13RecordLayer.computeFinishedMac(baseSecret32, transcriptHash32, mut expected)
        var peerSlice = Span<u8>(capacity: 32)
        for i in 0..32 { peerSlice[i] = peerMac32[i] }
        let ok: bool = ConstantTime.equalBytes(expected, peerSlice)
        ConstantTime.wipe(mut expected)
        ok
    }

    /// Seals one RFC 8446 §5.2 `TLSCiphertext` record into `outRecord[0 .. 5 + ptLen + 1 + 16)`.
    /// Returns total wire record bytes (`0` on unsupported cipher suite, invalid contentType, or sequence exhaustion).
    pub fun sealRecord(
        cipherSuite: u16, _ key: Span<u8>, _ iv12: Span<u8>, seq: u64,
        contentType: u8, _ plaintext: Span<u8>, ptLen: usize, mut outRecord: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && iv12.count >= 12 && ptLen <= plaintext.count
        requires ptLen <= 16_384 && outRecord.count >= 5 + ptLen + 17
    } {
        let isAES: bool = cipherSuite == TLS13Constants.aes128GcmSha256
        let isCC: bool = cipherSuite == TLS13Constants.chacha20Poly1305Sha256
        if (!isAES && !isCC) || contentType == 0 || TLS13Schedule.needsKeyUpdate(seq: seq, isAESGCM: isAES) { return 0 }
        let innerLen: usize = ptLen +% 1
        let cipherLen: usize = innerLen +% 16
        outRecord[0] = TLS13Constants.contentApplicationData
        outRecord[1] = 0x03
        outRecord[2] = 0x03
        outRecord[3] = ((cipherLen >> 8) & 0xFF) as u8
        outRecord[4] = (cipherLen & 0xFF) as u8

        var inner = Span<u8>(stack: 16_385)
        var ct = Span<u8>(stack: 16_385)
        var tag = Span<u8>(capacity: 16)
        var nonce = Span<u8>(capacity: 12)
        var aad = Span<u8>(capacity: 5)
        for i in 0..5 { aad[i] = outRecord[i] }
        for i in 0..ptLen { inner[i] = plaintext[i] }
        inner[ptLen] = contentType
        TLS13Schedule.buildRecordNonce(iv12, seq: seq, mut nonce)

        if isAES {
            AES128GCM.seal(key, nonce, aad, aadLen: 5, inner, ptLen: innerLen, mut ct, mut tag)
        } else {
            ChaCha20Poly1305.seal(key, nonce, aad, aadLen: 5, inner, plaintextLen: innerLen, mut ct, mut tag)
        }
        for i in 0..innerLen { outRecord[5 +% i] = ct[i] }
        for i in 0..16 { outRecord[5 +% innerLen +% i] = tag[i] }
        ConstantTime.wipe(mut inner)
        ConstantTime.wipe(mut nonce)
        5 +% cipherLen
    }

    /// Branchless scan over `inner[0..innerLen)` to find the rightmost non-zero byte (`contentType`)
    /// without leaking RFC 8446 §5.4 padding length via early exit timing!
    private fun stripInnerPadding(_ inner: Span<u8>, innerLen: usize, mut plaintextOut: Span<u8>) -> TLS13RecordOpenResult
    spec {
        effects no_alloc, no_recursion
        requires innerLen >= 1 && innerLen <= 16_624 && innerLen <= inner.count && innerLen <= plaintextOut.count
    } {
        var found: u64 = 0
        var realType: u64 = 0
        var realLen: u64 = 0
        for step in 0..innerLen {
            let idx: usize = (innerLen -% 1) -% step
            let b: u8 = inner[idx]
            let take: bool = (found == 0) && (b != 0)
            realType = ConstantTime.select(take, b as u64, realType)
            realLen = ConstantTime.select(take, idx as u64, realLen)
            found = ConstantTime.select(take, 1, found)
        }
        let valid: bool = found == 1 && realLen <= 16_384 && (realLen as usize) < innerLen
        let mask: u32 = ConstantTime.select<u32>(valid, 0xFF, 0x00)
        for i in 0..innerLen {
            let keep: bool = valid && (i as u64) < realLen
            plaintextOut[i] = inner[i] & (ConstantTime.select(keep, mask, 0) as u8)
        }
        if !valid { return TLS13RecordOpenResult(ok: false, contentType: 0, plaintextLength: 0) }
        TLS13RecordOpenResult(ok: true, contentType: realType as u8, plaintextLength: realLen as usize)
    }

    private fun validateRecordHeader(_ record: Span<u8>, recordLen: usize, seq: u64, isAES: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires recordLen <= record.count && recordLen <= 16_645
    } {
        if recordLen < 22 || TLS13Schedule.needsKeyUpdate(seq: seq, isAESGCM: isAES) { return 0 }
        let okHead: bool = record[0] == TLS13Constants.contentApplicationData && record[1] == 0x03 && record[2] == 0x03
        let wireLen: usize = (((record[3] as usize) << 8) | (record[4] as usize))
        if !okHead || wireLen < 17 || wireLen > 16_640 || 5 +% wireLen != recordLen { return 0 }
        wireLen -% 16
    }

    /// Opens & authenticates one RFC 8446 §5.2 `TLSCiphertext` record from `record[0..recordLen)`.
    /// Rejects unsupported cipher suites, strips §5.4 zero padding branchlessly, and wipes output on auth failure.
    pub fun openRecord(
        cipherSuite: u16, _ key: Span<u8>, _ iv12: Span<u8>, seq: u64,
        _ record: Span<u8>, recordLen: usize, mut plaintextOut: Span<u8>
    ) -> TLS13RecordOpenResult
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && iv12.count >= 12 && recordLen <= record.count && recordLen <= 16_645
        requires plaintextOut.count >= 16_624
    } {
        let isAES: bool = cipherSuite == TLS13Constants.aes128GcmSha256
        let isCC: bool = cipherSuite == TLS13Constants.chacha20Poly1305Sha256
        if !isAES && !isCC { return TLS13RecordOpenResult(ok: false, contentType: 0, plaintextLength: 0) }
        let innerLen: usize = TLS13RecordLayer.validateRecordHeader(record, recordLen: recordLen, seq: seq, isAES: isAES)
        if innerLen == 0 || innerLen > 16_624 || 5 +% innerLen +% 16 > record.count {
            return TLS13RecordOpenResult(ok: false, contentType: 0, plaintextLength: 0)
        }
        var aad = Span<u8>(capacity: 5)
        var ct = Span<u8>(stack: 16_624)
        var tag = Span<u8>(capacity: 16)
        var inner = Span<u8>(stack: 16_624)
        var nonce = Span<u8>(capacity: 12)
        for i in 0..5 { aad[i] = record[i] }
        for i in 0..innerLen { ct[i] = record[5 +% i] }
        for i in 0..16 { tag[i] = record[5 +% innerLen +% i] }
        TLS13Schedule.buildRecordNonce(iv12, seq: seq, mut nonce)

        let authOk: bool = isAES
            ? AES128GCM.open(key, nonce, aad, aadLen: 5, ct, ctLen: innerLen, tag, mut inner)
            : ChaCha20Poly1305.open(key, nonce, aad, aadLen: 5, ct, ciphertextLen: innerLen, tag, mut inner)
        ConstantTime.wipe(mut nonce)
        if !authOk {
            for i in 0..innerLen { plaintextOut[i] = 0 }
            ConstantTime.wipe(mut inner)
            return TLS13RecordOpenResult(ok: false, contentType: 0, plaintextLength: 0)
        }
        let res: TLS13RecordOpenResult = TLS13RecordLayer.stripInnerPadding(inner, innerLen: innerLen, mut plaintextOut)
        ConstantTime.wipe(mut inner)
        res
    }
}

test "TLS13RecordLayer runs full X25519MLKEM768 key schedule, Finished MAC, AES-GCM & ChaCha20 records + KeyUpdate" {
    // 1. Ephemeral X25519 ECDHE + simulated 32B ML-KEM-768 SS -> 64B X25519MLKEM768 hybrid shared secret
    var cliPriv = Span<u8>(capacity: 32)
    var srvPriv = Span<u8>(capacity: 32)
    var cliPub = Span<u8>(capacity: 32)
    var srvPub = Span<u8>(capacity: 32)
    var xSSCli = Span<u8>(capacity: 32)
    var xSSSrv = Span<u8>(capacity: 32)
    var pqSS = Span<u8>(capacity: 32)
    for i in 0..32 {
        cliPriv[i] = (i +% 11) as u8
        srvPriv[i] = (i +% 77) as u8
        pqSS[i] = (i ^ 0xA5) as u8
    }
    let kOk: bool = X25519.publicKey(cliPriv, mut cliPub) && X25519.publicKey(srvPriv, mut srvPub)
        && X25519.scalarMult(cliPriv, srvPub, mut xSSCli) && X25519.scalarMult(srvPriv, cliPub, mut xSSSrv)
    var hybridSS = Span<u8>(capacity: 64)
    TLS13RecordLayer.combineHybridPQ(pqSS, xSSCli, mut hybridSS)

    // 2. Full RFC 8446 §7.1 key schedule: Early -> Handshake -> Finished MAC -> Master -> App Traffic
    var early = Span<u8>(capacity: 32)
    var hs = Span<u8>(capacity: 32)
    var master = Span<u8>(capacity: 32)
    var transcript = Span<u8>(capacity: 32)
    var srvHsSec = Span<u8>(capacity: 32)
    var appSec = Span<u8>(capacity: 32)
    SHA256.hash("TLS13-ClientHello-ServerHello", len: 29, mut transcript)
    TLS13RecordLayer.deriveEarlySecret(mut early)
    TLS13RecordLayer.deriveHandshakeSecret(early, hybridSS, sharedLength: 64, mut hs)
    TLS13RecordLayer.deriveSecret(hs, "s hs traffic", labelLength: 12, transcript, mut srvHsSec)
    var finMac = Span<u8>(capacity: 32)
    TLS13RecordLayer.computeFinishedMac(srvHsSec, transcript, mut finMac)
    let finOk: bool = TLS13RecordLayer.verifyFinishedMac(srvHsSec, transcript, finMac)
    finMac[0] = finMac[0] ^ 1
    let badFinRejected: bool = !TLS13RecordLayer.verifyFinishedMac(srvHsSec, transcript, finMac)

    TLS13RecordLayer.deriveMasterSecret(hs, mut master)
    TLS13RecordLayer.deriveSecret(master, "c ap traffic", labelLength: 12, transcript, mut appSec)

    // 3. Seal & open TLS 1.3 record under BOTH AES-128-GCM and ChaCha20-Poly1305 + KeyUpdate rotation!
    var key = Span<u8>(capacity: 32)
    var iv = Span<u8>(capacity: 12)
    var rec = Span<u8>(capacity: 256)
    var ptOut = Span<u8>(capacity: 16_624)
    let msg: Span<u8> = "GET /tls13-pq HTTP/2\r\n"

    TLS13RecordLayer.deriveTrafficKeys(appSec, cipherSuite: TLS13Constants.aes128GcmSha256, mut key, mut iv)
    let aesLen: usize = TLS13RecordLayer.sealRecord(TLS13Constants.aes128GcmSha256, key, iv, seq: 0, contentType: TLS13Constants.contentApplicationData, msg, ptLen: msg.count, mut rec)
    let aesOpen: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.aes128GcmSha256, key, iv, seq: 0, rec, recordLen: aesLen, mut ptOut)
    let aesOk: bool = aesOpen.ok && aesOpen.contentType == 23 && aesOpen.plaintextLength == msg.count && ptOut[0] == 71 && ptOut[msg.count - 1] == 10

    var nextSec = Span<u8>(capacity: 32)
    TLS13RecordLayer.updateTrafficSecret(appSec, mut nextSec)
    TLS13RecordLayer.deriveTrafficKeys(nextSec, cipherSuite: TLS13Constants.chacha20Poly1305Sha256, mut key, mut iv)
    let ccLen: usize = TLS13RecordLayer.sealRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 0, contentType: TLS13Constants.contentApplicationData, msg, ptLen: msg.count, mut rec)
    let ccOpen: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 0, rec, recordLen: ccLen, mut ptOut)
    // Tampered record byte MUST fail authentication!
    rec[6] = rec[6] ^ 0xFF
    let tamperFail: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 0, rec, recordLen: ccLen, mut ptOut)

    kOk && ConstantTime.equalBytes(xSSCli, xSSSrv) && finOk && badFinRejected && aesOk
        && ccOpen.ok && ccOpen.plaintextLength == msg.count && !tamperFail.ok
}
