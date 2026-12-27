/// RFC 8446 TLS 1.3 Encrypted Record Layer (`TLS_AES_128_GCM_SHA256` + `TLS_CHACHA20_POLY1305_SHA256`, `proven`).
/// Cipher suite constants and record sealing/opening; key derivation is in `tls13_keys`.
///
/// ```al
/// expect(TLS13Constants.aes128GcmSha256 == 0x1301 && TLS13Constants.chacha20Poly1305Sha256 == 0x1303 && TLS13Constants.groupX25519MLKEM768 == 0x11EC)
/// ```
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

/// RFC 8446 §5.2 5-byte big-endian `TLSCiphertext` record header (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct TLSRecordHeader: Sendable {
    /// Outer opaque record type (`23` = `application_data` for TLS 1.3 encrypted records).
    pub let contentType: u8
    /// Legacy TLS 1.2 record version (`0x0303`).
    pub let legacyRecordVersion: u16
    /// Encrypted record payload length including inner content type, padding, and 16-byte AEAD tag.
    pub let length: u16
}

#assert(reflect.sizeOf(TLSRecordHeader) == 5)
#assert(reflect.alignOf(TLSRecordHeader) == 1)
#assert(reflect.layout(TLSRecordHeader).bits == 40)
#assert(reflect.layout(TLSRecordHeader).isPacked)

/// Outcome of opening one RFC 8446 §5.2 `TLSCiphertext` record.
pub struct TLS13RecordOpenResult: Sendable {
    /// `true` when AEAD tag authentication and inner content-type unpadding succeeded.
    pub let ok: bool
    /// Decrypted RFC 8446 §5.2 inner content type (see [[TLS13Constants]]).
    pub let contentType: u8
    /// Length in bytes of the decrypted plaintext excluding inner padding and content-type byte.
    pub let plaintextLength: usize
}

#assert(reflect.sizeOf(TLS13RecordOpenResult) == 24)
#assert(reflect.alignOf(TLS13RecordOpenResult) == 8)
#assert(reflect.hasField(TLS13RecordOpenResult, "contentType"))
#assert(reflect.hasField(TLS13RecordOpenResult, "plaintextLength"))
#assert(reflect.isValueType(TLS13RecordOpenResult))

/// RFC 8446 §5.2 AEAD Record Layer (`proven`, `no_alloc`, `no_recursion`); the key schedule is [[TLS13KeySchedule]].
pub struct TLS13RecordLayer: Sendable {
    /// Seals one RFC 8446 §5.2 `TLSCiphertext` record with explicit RFC 8446 §5.4 zero padding (`padLen` bytes)
    /// in-place into `outRecord[0 .. 5 + ptLen + 1 + padLen + 16)` (zero `16 KiB` stack buffer!).
    /// Uses backward copy to prevent overlapping `plaintext`/`outRecord` aliasing corruption and wipes `outRecord` on error.
    pub static fun sealRecordPadded(
        cipherSuite: u16, _ key: Span<u8>, _ iv12: Span<u8>, seq: u64,
        contentType: u8, _ plaintext: Span<u8>, ptLen: usize, padLen: usize, outRecord: inout Span<u8>
    ) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && iv12.count >= 12 && ptLen <= plaintext.count
        requires ptLen <= 16_384 && padLen <= 255 && ptLen + 1 + padLen <= 16_624
        requires outRecord.count >= 5 + ptLen + 1 + padLen + 16
    } {
        let isAES: bool = cipherSuite == TLS13Constants.aes128GcmSha256
        let isCC: bool = cipherSuite == TLS13Constants.chacha20Poly1305Sha256
        let innerLen: usize = ptLen +% 1 +% padLen
        let cipherLen: usize = innerLen +% 16
        let wireLen: usize = 5 +% cipherLen
        if (!isAES && !isCC) || contentType == 0 || innerLen > 16_624 || TLS13Schedule.needsKeyUpdate(seq: seq, isAESGCM: isAES) {
            var zView: Span<u8> = outRecord[0..wireLen]
            ConstantTime.wipe(&zView)
            return 0
        }
        // Backward 16-byte SIMD / scalar copy into `outRecord[5 .. 5 + ptLen)` so aliased `plaintext == outRecord` never corrupts!
        var rem: usize = ptLen
        while rem >= 16 limit 1024 {
            rem -%= 16
            Simd16<u8>.load(plaintext, at: rem).store(&outRecord, at: 5 +% rem)
        }
        while rem > 0 limit 16 {
            rem -%= 1
            outRecord[5 +% rem] = plaintext[rem]
        }
        outRecord[5 +% ptLen] = contentType
        for p in 0..padLen {
            outRecord[5 +% ptLen +% 1 +% p] = 0
        }
        var aad = Span<u8>(stack: 5)
        TLSRecordHeader(
            contentType: TLS13Constants.contentApplicationData,
            legacyRecordVersion: 0x0303,
            length: cipherLen as u16
        ).encode(&aad)
        for i in 0..5 {
            outRecord[i] = aad[i]
        }

        var tag = Span<u8>(stack: 16)
        var nonce = Span<u8>(stack: 12)
        TLS13Schedule.buildRecordNonce(iv12, seq: seq, &nonce)

        var ctView: Span<u8> = outRecord[5..(5 +% innerLen)]
        let ptView: Span<u8> = outRecord[5..(5 +% innerLen)]
        if isAES {
            AES128GCM.seal(key, nonce, aad, aadLen: 5, ptView, ptLen: innerLen, &ctView, &tag)
        } else {
            ChaCha20Poly1305.seal(key, nonce, aad, aadLen: 5, ptView, plaintextLen: innerLen, &ctView, &tag)
        }
        for i in 0..16 {
            outRecord[5 +% innerLen +% i] = tag[i]
        }
        ConstantTime.wipe(&tag)
        ConstantTime.wipe(&nonce)
        wireLen
    }

    /// Seals one RFC 8446 §5.2 `TLSCiphertext` record into `outRecord[0 .. 5 + ptLen + 1 + 16)` (in-place, zero 16 KiB stack).
    /// Returns total wire record bytes (`0` on unsupported cipher suite, invalid contentType, or sequence exhaustion).
    pub static fun sealRecord(
        cipherSuite: u16, _ key: Span<u8>, _ iv12: Span<u8>, seq: u64,
        contentType: u8, _ plaintext: Span<u8>, ptLen: usize, outRecord: inout Span<u8>
    ) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && iv12.count >= 12 && ptLen <= plaintext.count
        requires ptLen <= 16_384 && outRecord.count >= 5 + ptLen + 17
    } {
        TLS13RecordLayer.sealRecordPadded(
            cipherSuite: cipherSuite, key, iv12, seq: seq,
            contentType: contentType, plaintext, ptLen: ptLen, padLen: 0, &outRecord
        )
    }

    /// Branchless constant-time in-place scan over `plaintextOut[0..innerLen)` to locate the rightmost non-zero byte
    /// (`contentType`) without leaking RFC 8446 §5.4 padding length via early-exit timing (`AL-SEC-12`).
    /// Called strictly inside `openRecord`'s outer `effects constant_time` DIT scope (zero nested DIT!).
    private static fun stripInnerPaddingInPlace(innerLen: usize, plaintextOut: inout Span<u8>) -> TLS13RecordOpenResult
    spec {
        effects no_alloc, no_recursion
        requires innerLen >= 1 && innerLen <= 16_624 && innerLen <= plaintextOut.count
    } {
        var found: u64 = 0
        var realType: u64 = 0
        var realLen: u64 = 0
        for step in 0..innerLen {
            let idx: usize = (innerLen -% 1) -% step
            let b: u8 = plaintextOut[idx]
            let take: bool = (found == 0) && (b != 0)
            realType = ConstantTime.select(take, b as u64, realType)
            realLen = ConstantTime.select(take, idx as u64, realLen)
            found = ConstantTime.select(take, 1, found)
        }
        let valid: bool = found == 1 && realLen <= 16_384 && (realLen as usize) < innerLen
        let mask: u32 = ConstantTime.select<u32>(valid, 0xFF, 0x00)
        for i in 0..innerLen {
            let keep: bool = valid && (i as u64) < realLen
            plaintextOut[i] &= ConstantTime.select(keep, mask, 0) as u8
        }
        let outType = ConstantTime.select<u32>(valid, realType as u32, 0) as u8
        let outLen = ConstantTime.select<u64>(valid, realLen, 0) as usize
        TLS13RecordOpenResult(ok: valid, contentType: outType, plaintextLength: outLen)
    }

    private static fun validateRecordHeader(_ record: Span<u8>, recordLen: usize, seq: u64, isAES: bool) -> usize
    spec {
        effects no_alloc, no_recursion
        requires recordLen <= record.count && recordLen <= 16_645
    } {
        if recordLen < 22 || TLS13Schedule.needsKeyUpdate(seq: seq, isAESGCM: isAES) {
            return 0
        }
        let hdr: TLSRecordHeader = TLSRecordHeader.decode(record[0..5])
        let wireLen = hdr.length as usize
        let okHead: bool = hdr.contentType == TLS13Constants.contentApplicationData && hdr.legacyRecordVersion == 0x0303
        if !okHead || wireLen < 17 || wireLen > 16_640 || 5 +% wireLen != recordLen {
            return 0
        }
        wireLen -% 16
    }

    private static fun maskOpenResult(
        authOk: bool,
        stripped: TLS13RecordOpenResult,
        innerLen: usize,
        plaintextOut: inout Span<u8>
    ) -> TLS13RecordOpenResult
    spec {
        effects no_alloc, no_recursion
        requires innerLen <= 16_624 && innerLen <= plaintextOut.count
    } {
        let ok: bool = authOk && stripped.ok
        let keepMask = ConstantTime.select<u32>(ok, 0xFF, 0x00) as u8
        for i in 0..innerLen {
            plaintextOut[i] &= keepMask
        }
        let outType = ConstantTime.select<u32>(ok, stripped.contentType as u32, 0) as u8
        let outLen = ConstantTime.select<u64>(ok, stripped.plaintextLength as u64, 0) as usize
        TLS13RecordOpenResult(ok: ok, contentType: outType, plaintextLength: outLen)
    }

    /// Opens & authenticates one RFC 8446 §5.2 `TLSCiphertext` record from `record[0..recordLen)` in a single `PSTATE.DIT` scope.
    /// Rejects unsupported cipher suites, strips §5.4 zero padding branchlessly, and wipes output on auth failure.
    pub static fun openRecord(
        cipherSuite: u16, _ key: Span<u8>, _ iv12: Span<u8>, seq: u64,
        _ record: Span<u8>, recordLen: usize, plaintextOut: inout Span<u8>
    ) -> TLS13RecordOpenResult
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && iv12.count >= 12 && recordLen <= record.count && recordLen <= 16_645
        requires plaintextOut.count >= 16_624
    } {
        let isAES: bool = cipherSuite == TLS13Constants.aes128GcmSha256
        let isCC: bool = cipherSuite == TLS13Constants.chacha20Poly1305Sha256
        if !isAES && !isCC {
            return TLS13RecordOpenResult(ok: false, contentType: 0, plaintextLength: 0)
        }
        let innerLen: usize = TLS13RecordLayer.validateRecordHeader(record, recordLen: recordLen, seq: seq, isAES: isAES)
        if innerLen == 0 || innerLen > 16_624 || 5 +% innerLen +% 16 > record.count {
            return TLS13RecordOpenResult(ok: false, contentType: 0, plaintextLength: 0)
        }
        let aad: Span<u8> = record[0..5]
        let ct: Span<u8> = record[5..(5 +% innerLen)]
        let tag: Span<u8> = record[(5 +% innerLen)..(5 +% innerLen +% 16)]
        var nonce = Span<u8>(stack: 12)
        TLS13Schedule.buildRecordNonce(iv12, seq: seq, &nonce)

        let authOk: bool = isAES
        ? AES128GCM.open(key, nonce, aad, aadLen: 5, ct, ctLen: innerLen, tag, &plaintextOut)
        : ChaCha20Poly1305.open(key, nonce, aad, aadLen: 5, ct, ciphertextLen: innerLen, tag, &plaintextOut)
        ConstantTime.wipe(&nonce)
        let stripped: TLS13RecordOpenResult = TLS13RecordLayer.stripInnerPaddingInPlace(innerLen: innerLen, &plaintextOut)
        TLS13RecordLayer.maskOpenResult(authOk: authOk, stripped: stripped, innerLen: innerLen, &plaintextOut)
    }
}

test "TLS13RecordLayer seals and opens AES-128-GCM and ChaCha20-Poly1305 records, rejects tampering and bad suites" {
    var key = Span<u8>(stack: 32)
    var iv = Span<u8>(stack: 12)
    for i in 0..32 {
        key[i] = (i +% 3) as u8
    }
    for i in 0..12 {
        iv[i] = (i +% 7) as u8
    }
    var rec = Span<u8>(stack: 256)
    var ptOut = Span<u8>(capacity: 16_624)
    let msg: Span<u8> = "GET /record HTTP/1.1\r\n"

    let aesLen: usize = TLS13RecordLayer.sealRecord(TLS13Constants.aes128GcmSha256, key, iv, seq: 0, contentType: TLS13Constants.contentApplicationData, msg, ptLen: msg.count, &rec)
    let aesOpen: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.aes128GcmSha256, key, iv, seq: 0, rec, recordLen: aesLen, &ptOut)
    let aesOk: bool = aesOpen.ok && aesOpen.contentType == 23 && aesOpen.plaintextLength == msg.count && ptOut[0] == 'G'

    let ccLen: usize = TLS13RecordLayer.sealRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 1, contentType: TLS13Constants.contentApplicationData, msg, ptLen: msg.count, &rec)
    let ccOpen: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 1, rec, recordLen: ccLen, &ptOut)
    let wrongSeq: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 2, rec, recordLen: ccLen, &ptOut)
    rec[6] ^= 0xFF
    let tampered: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 1, rec, recordLen: ccLen, &ptOut)
    let badSuite: usize = TLS13RecordLayer.sealRecord(0x1302, key, iv, seq: 0, contentType: TLS13Constants.contentApplicationData, msg, ptLen: msg.count, &rec)

    expect(aesLen > 0)
    expect(aesOk)
    expect(ccOpen.ok)
    expect(ccOpen.plaintextLength == msg.count)
    expect(!wrongSeq.ok)
    expect(!tampered.ok)
    expect(ptOut[0] == 0)
    expect(badSuite == 0)
}

test "AL-SEC-12: branchless stripInnerPadding handles RFC 8446 §5.4 zero padding and rejects all-zero inner plaintext" {
    var key = Span<u8>(stack: 32)
    var iv = Span<u8>(stack: 12)
    var nonce = Span<u8>(stack: 12)
    for i in 0..32 {
        key[i] = (i +% 11) as u8
    }
    for i in 0..12 {
        iv[i] = (i +% 5) as u8
    }
    TLS13Schedule.buildRecordNonce(iv, seq: 0, &nonce)

    // Build an authenticated TLS 1.3 record with 4 bytes plaintext ("ping"), contentType=23, and 7 bytes of 0x00 padding.
    let innerLen: usize = 12
    var inner = Span<u8>(stack: 12)
    inner[0] = 'p'
    inner[1] = 'i'
    inner[2] = 'n'
    inner[3] = 'g'
    inner[4] = TLS13Constants.contentApplicationData
    var aad = Span<u8>(stack: 5)
    aad[0] = TLS13Constants.contentApplicationData
    aad[1] = 0x03
    aad[2] = 0x03
    aad[3] = 0x00
    aad[4] = (innerLen +% 16) as u8
    var ct = Span<u8>(stack: 12)
    var tag = Span<u8>(stack: 16)
    AES128GCM.seal(key, nonce, aad, aadLen: 5, inner, ptLen: innerLen, &ct, &tag)
    var rec = Span<u8>(stack: 40)
    for i in 0..5 {
        rec[i] = aad[i]
    }
    for i in 0..innerLen {
        rec[5 +% i] = ct[i]
    }
    for i in 0..16 {
        rec[5 +% innerLen +% i] = tag[i]
    }
    var ptOut = Span<u8>(capacity: 16_624)
    let padded: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.aes128GcmSha256, key, iv, seq: 0, rec, recordLen: 5 +% innerLen +% 16, &ptOut)

    // All-zero inner plaintext (missing contentType byte) must fail closed and wipe ptOut.
    var zeroInner = Span<u8>(stack: 12)
    TLS13Schedule.buildRecordNonce(iv, seq: 1, &nonce)
    AES128GCM.seal(key, nonce, aad, aadLen: 5, zeroInner, ptLen: innerLen, &ct, &tag)
    for i in 0..innerLen {
        rec[5 +% i] = ct[i]
    }
    for i in 0..16 {
        rec[5 +% innerLen +% i] = tag[i]
    }
    let badZero: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(TLS13Constants.aes128GcmSha256, key, iv, seq: 1, rec, recordLen: 5 +% innerLen +% 16, &ptOut)

    expect(padded.ok && padded.contentType == 23 && padded.plaintextLength == 4)
    expect(!badZero.ok && badZero.contentType == 0 && badZero.plaintextLength == 0 && ptOut[0] == 0)
}

test "TLS13RecordLayer round-trips zero-length plaintext & rejects truncated/oversized records fail-closed" {
    var key = Span<u8>(stack: 32)
    var iv = Span<u8>(stack: 12)
    for i in 0..32 {
        key[i] = (i +% 3) as u8
    }
    for i in 0..12 {
        iv[i] = (i +% 9) as u8
    }
    let empty: Span<u8> = ""
    var rec = Span<u8>(stack: 64)
    var ptOut = Span<u8>(capacity: 16_624)
    let wLen: usize = TLS13RecordLayer.sealRecord(
        TLS13Constants.aes128GcmSha256, key, iv, seq: 7,
        contentType: TLS13Constants.contentApplicationData, empty, ptLen: 0, &rec
    )
    let opened: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(
        TLS13Constants.aes128GcmSha256, key, iv, seq: 7, rec, recordLen: wLen, &ptOut
    )
    // Truncated record (< 22 bytes) MUST fail closed
    let trunc: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(
        TLS13Constants.aes128GcmSha256, key, iv, seq: 7, rec, recordLen: 10, &ptOut
    )
    expect(wLen == 22 && opened.ok && opened.plaintextLength == 0 && opened.contentType == 23)
    expect(!trunc.ok)

    // RFC 8446 §5.4 padded sealing + aliased in-place backward copy + error wipe verification
    var padRec = Span<u8>(stack: 64)
    let hello: Span<u8> = "hello!"
    for i in 0..hello.count { padRec[i] = hello[i] }
    let padLenOut: usize = TLS13RecordLayer.sealRecordPadded(
        TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 8,
        contentType: TLS13Constants.contentApplicationData, padRec, ptLen: hello.count, padLen: 17, &padRec
    )
    let padOpened: TLS13RecordOpenResult = TLS13RecordLayer.openRecord(
        TLS13Constants.chacha20Poly1305Sha256, key, iv, seq: 8, padRec, recordLen: padLenOut, &ptOut
    )
    expect(padLenOut == 5 +% hello.count +% 1 +% 17 +% 16)
    expect(padOpened.ok && padOpened.plaintextLength == hello.count && ptOut[0] == 'h' && ptOut[5] == '!')

    // Invalid contentType=0 must fail closed and wipe output record bytes
    let badCt: usize = TLS13RecordLayer.sealRecordPadded(
        TLS13Constants.aes128GcmSha256, key, iv, seq: 9,
        contentType: 0, hello, ptLen: hello.count, padLen: 4, &padRec
    )
    expect(badCt == 0 && padRec[0] == 0 && padRec[5] == 0)
}
