/// RFC 9000 / RFC 9001 QUIC v1 Packet Protection, Header Protection (AES-128-ECB),
/// and Initial Key Derivation (`RFC 9001 §5.2`, `proven`).
///
/// ```al
/// expect(QUICPacket.decodePacketNumber(largestPn: 0xa82f30ea, truncatedPn: 0x9b32, pnLenBytes: 2) == 0xa82f9b32)
/// ```
proven mod al.std.net.quic.quic_packet

use al.std.crypto.aes_gcm
use al.std.crypto.constant_time
use al.std.crypto.hkdf
use al.std.net.quic.quic
use al.std.net.quic.quic_stream
use al.std.net.tls.tls13

/// RFC 9000 §17.3 1-byte QUIC v1 Short-Header (`1-RTT`) flags (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct QUICShortHeaderFlags: Sendable {
    /// Header Form bit (`0` = Short Header `1-RTT`).
    @bits(1) pub let headerForm: u8
    /// Fixed Bit (must be `1` per RFC 9000 §17.3).
    @bits(1) pub let fixedBit: u8
    /// Latency Spin Bit.
    @bits(1) pub let spinBit: u8
    /// Reserved Bits (must be `0` after header-protection removal).
    @bits(2) pub let reservedBits: u8
    /// Key Phase Bit (`0` or `1`).
    @bits(1) pub let keyPhase: u8
    /// Packet Number Length minus 1 (`0..3` -> `1..4` bytes).
    @bits(2) pub let pnLengthMinus1: u8
}

/// RFC 9000 §17.2 5-byte QUIC v1 Long-Header fixed prefix (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct QUICLongHeaderPrefix: Sendable {
    /// Header Form bit (`1` = Long Header).
    @bits(1) pub let headerForm: u8
    /// Fixed Bit (must be `1`).
    @bits(1) pub let fixedBit: u8
    /// Long Packet Type (`0`=Initial, `1`=0-RTT, `2`=Handshake, `3`=Retry).
    @bits(2) pub let packetType: u8
    /// Type-specific bits (reserved + packet number length).
    @bits(4) pub let typeSpecific: u8
    /// 32-bit big-endian QUIC version (`0x0000_0001` for RFC 9000 v1).
    pub let version: u32
}

/// RFC 9000 §17.1 4-byte big-endian wire packet number (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct QUICPacketNumber32: Sendable {
    /// 32-bit big-endian truncated packet number.
    pub let value: u32
}

#assert(reflect.sizeOf(QUICShortHeaderFlags) == 1)
#assert(reflect.layout(QUICShortHeaderFlags).bits == 8)
#assert(reflect.sizeOf(QUICLongHeaderPrefix) == 5)
#assert(reflect.layout(QUICLongHeaderPrefix).bits == 40)
#assert(reflect.sizeOf(QUICPacketNumber32) == 4)

/// Outcome of unprotecting & authenticating a QUIC v1 Short-Header (`1-RTT`) or Initial packet.
pub struct QUICPacketOpenResult: Sendable {
    /// `true` when header protection removal and AEAD opening succeeded.
    pub let ok: bool
    /// Reconstructed 62-bit QUIC packet number.
    pub let packetNumber: u64
    /// Length in bytes of the decrypted QUIC frame payload.
    pub let payloadLength: usize
}

#assert(reflect.sizeOf(QUICPacketOpenResult) == 24)
#assert(reflect.alignOf(QUICPacketOpenResult) == 8)
#assert(reflect.hasField(QUICPacketOpenResult, "packetNumber"))
#assert(reflect.hasField(QUICPacketOpenResult, "payloadLength"))
#assert(reflect.isValueType(QUICPacketOpenResult))

/// RFC 9001 QUIC v1 cryptographic packet protection (`proven`, zero heap).
pub struct QUICPacket: Sendable {
    /// RFC 9001 §5.2 QUIC v1 Initial salt (`0x38762cf7f55934b34d179ae6a4c80cadccbb7f0a`).
    private static fun writeV1Salt(salt20: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires salt20.count >= 20
    } {
        salt20[0]=0x38
        salt20[1]=0x76
        salt20[2]=0x2c
        salt20[3]=0xf7
        salt20[4]=0xf5
        salt20[5]=0x59
        salt20[6]=0x34
        salt20[7]=0xb3
        salt20[8]=0x4d
        salt20[9]=0x17
        salt20[10]=0x9a
        salt20[11]=0xe6
        salt20[12]=0xa4
        salt20[13]=0xc8
        salt20[14]=0x0c
        salt20[15]=0xad
        salt20[16]=0xcc
        salt20[17]=0xbb
        salt20[18]=0x7f
        salt20[19]=0x0a
    }

    /// RFC 9001 §5.2: derives 16-byte `quic key`, 12-byte `quic iv`, and 16-byte `quic hp` from a 32-byte traffic secret.
    pub static fun derivePacketKeys(_ secret32: Span<u8>, key16: inout Span<u8>, iv12: inout Span<u8>, hp16: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires secret32.count >= 32 && key16.count >= 16 && iv12.count >= 12 && hp16.count >= 16
    } {
        var emptyCtx = Span<u8>(stack: 1)
        HKDFSHA256.expandLabel(secret32, "quic key", labelLength: 8, emptyCtx, contextLength: 0, &key16, outputLength: 16)
        HKDFSHA256.expandLabel(secret32, "quic iv", labelLength: 7, emptyCtx, contextLength: 0, &iv12, outputLength: 12)
        HKDFSHA256.expandLabel(secret32, "quic hp", labelLength: 7, emptyCtx, contextLength: 0, &hp16, outputLength: 16)
    }

    /// RFC 9001 §5.2 / Appendix A.1: derives client or server Initial traffic secret (`32B`) + `(key16, iv12, hp16)` from DCID.
    pub static fun deriveInitialKeys(
        _ dcid: Span<u8>, dcidLen: usize, forClient: bool,
        key16: inout Span<u8>, iv12: inout Span<u8>, hp16: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires dcidLen <= dcid.count && dcidLen <= 20 && key16.count >= 16 && iv12.count >= 12 && hp16.count >= 16
    } {
        var salt = Span<u8>(stack: 20)
        var initSecret = Span<u8>(stack: 32)
        var dirSecret = Span<u8>(stack: 32)
        var emptyCtx = Span<u8>(stack: 1)
        QUICPacket.writeV1Salt(&salt)
        HKDFSHA256.extract(salt, saltLength: 20, dcid, inputKeyMaterialLength: dcidLen, &initSecret)
        if forClient {
            HKDFSHA256.expandLabel(initSecret, "client in", labelLength: 9, emptyCtx, contextLength: 0, &dirSecret, outputLength: 32)
        } else {
            HKDFSHA256.expandLabel(initSecret, "server in", labelLength: 9, emptyCtx, contextLength: 0, &dirSecret, outputLength: 32)
        }
        QUICPacket.derivePacketKeys(dirSecret, &key16, &iv12, &hp16)
        ConstantTime.wipe(&initSecret)
        ConstantTime.wipe(&dirSecret)
    }

    /// RFC 9001 §5.4.1 AES-128-ECB Header Protection mask (`mask5 = AES_ECB(hpKey16, sample16)[0..5)`).
    pub static fun headerProtectionMask(_ hpKey16: Span<u8>, _ sample16: Span<u8>, mask5: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires hpKey16.count >= 16 && sample16.count >= 16 && mask5.count >= 5
    } {
        var rk = Span<u8>(stack: 176)
        var full = Span<u8>(stack: 16)
        AES128GCM.expandKey(hpKey16, &rk)
        AES128GCM.encryptBlock(rk, sample16, &full)
        for i in 0..5 {
            mask5[i] = full[i]
        }
        ConstantTime.wipe(&rk)
        ConstantTime.wipe(&full)
    }

    /// Protects one RFC 9000 §17.3 Short-Header (`1-RTT`) QUIC packet with 4-byte packet number, AES-128-GCM AEAD,
    /// and RFC 9001 §5.4.1 Header Protection. Returns total packet length (`0` on limit violation).
    pub static fun protectShortPacket(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ hpKey16: Span<u8>,
        _ dcid: Span<u8>, dcidLen: usize, packetNumber: u64,
        _ payload: Span<u8>, payloadLen: usize, outPacket: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && hpKey16.count >= 16
        requires dcidLen <= 20 && dcidLen <= dcid.count && payloadLen >= 4 && payloadLen <= 1400 && payloadLen <= payload.count
        requires outPacket.count >= 1 + dcidLen + 4 + payloadLen + 16
    } {
        if QUICWire.needsKeyUpdate(packetsEncrypted: packetNumber, isAESGCM: true) {
            return 0
        }
        // First byte: Short Header (0), Fixed Bit (1), Spin (0), Reserved (00), Key Phase (0), PN Len = 4 bytes (11) -> 0x43
        let hdrLen: usize = 1 +% dcidLen +% 4
        var firstBuf = Span<u8>(stack: 1)
        QUICShortHeaderFlags(headerForm: 0, fixedBit: 1, spinBit: 0, reservedBits: 0, keyPhase: 0, pnLengthMinus1: 3).encode(&firstBuf)
        outPacket[0] = firstBuf[0]
        for i in 0..dcidLen {
            outPacket[1 +% i] = dcid[i]
        }
        let pnOff: usize = 1 +% dcidLen
        var pnSlice: Span<u8> = outPacket[pnOff..(pnOff +% 4)]
        QUICPacketNumber32(value: packetNumber as u32).encode(&pnSlice)

        var aad = Span<u8>(stack: 25)
        var nonce = Span<u8>(stack: 12)
        var ct = Span<u8>(stack: 1400)
        var tag = Span<u8>(stack: 16)
        for i in 0..hdrLen {
            aad[i] = outPacket[i]
        }
        TLS13Schedule.buildRecordNonce(iv12, seq: packetNumber, &nonce)
        AES128GCM.seal(key16, nonce, aad, aadLen: hdrLen, payload, ptLen: payloadLen, &ct, &tag)
        for i in 0..payloadLen {
            outPacket[hdrLen +% i] = ct[i]
        }
        for i in 0..16 {
            outPacket[hdrLen +% payloadLen +% i] = tag[i]
        }

        // Apply RFC 9001 §5.4.1 Header Protection using 16-byte sample at `pnOff + 4` (= `hdrLen`)
        var sample = Span<u8>(stack: 16)
        var mask = Span<u8>(stack: 5)
        for i in 0..16 {
            sample[i] = outPacket[hdrLen +% i]
        }
        QUICPacket.headerProtectionMask(hpKey16, sample, &mask)
        outPacket[0] = outPacket[0] ^ (mask[0] & 0x1F)
        for i in 0..4 {
            outPacket[pnOff +% i] ^= mask[1 +% i]
        }
        ConstantTime.wipe(&nonce)
        hdrLen +% payloadLen +% 16
    }

    /// Unprotects & authenticates one RFC 9000 §17.3 Short-Header (`1-RTT`) QUIC packet.
    /// Reverses RFC 9001 §5.4.1 Header Protection, verifies Fixed Bit == 1 & Reserved Bits == 0, and opens AES-128-GCM.
    /// **RFC 9000 Appendix A.3 `DecodePacketNumber` (AL-SEC-03):**
    /// Reconstructs the full 62-bit packet number from wire-truncated `truncatedPn` (`pnLenBytes` in `1..4`)
    /// relative to the largest successfully authenticated packet number `largestPn`.
    /// Prevents nonce reuse / replay corruption across 1–3 B wire PNs and `pn >= 2^32`.
    pub static fun decodePacketNumber(largestPn: u64, truncatedPn: u64, pnLenBytes: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires pnLenBytes >= 1 && pnLenBytes <= 4 && largestPn <= 4_611_686_018_427_387_903
    } {
        let pnNbits: u64 = (pnLenBytes as u64) *% 8
        let expectedPn: u64 = largestPn +% 1
        let pnWin: u64 = (1 as u64) << pnNbits
        let pnHwin: u64 = pnWin >> 1
        let pnMask: u64 = pnWin -% 1
        let candidatePn: u64 = (expectedPn & (0xFFFF_FFFF_FFFF_FFFF ^ pnMask)) | (truncatedPn & pnMask)
        if candidatePn <= expectedPn -% pnHwin && candidatePn < ((1 as u64) << 62) -% pnWin && expectedPn >= pnHwin {
            return candidatePn +% pnWin
        }
        if candidatePn > expectedPn +% pnHwin && candidatePn >= pnWin {
            return candidatePn -% pnWin
        }
        candidatePn
    }

    /// Constant-time verification that the received short-header DCID matches `expectedDcid[0..dcidLen)`.
    private static fun dcidMatches(_ packet: Span<u8>, _ expectedDcid: Span<u8>, dcidLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires dcidLen <= 20 && 1 + dcidLen <= packet.count && dcidLen <= expectedDcid.count
    } {
        var diff: u8 = 0
        for i in 0..dcidLen {
            diff = diff | (packet[1 +% i] ^ expectedDcid[i])
        }
        diff == 0
    }

    private static fun parseShortPacketPn(
        _ packet: Span<u8>,
        _ mask: Span<u8>,
        dcidLen: usize,
        pnOff: usize,
        pnLen: usize,
        clearFirst: u8,
        aad: inout Span<u8>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires dcidLen <= 20 && pnLen >= 1 && pnLen <= 4 && pnOff == 1 + dcidLen
        requires pnOff + pnLen <= packet.count && pnOff + pnLen <= aad.count && mask.count >= 5
    } {
        var truncPn: u64 = 0
        aad[0] = clearFirst
        for i in 0..dcidLen {
            aad[1 +% i] = packet[1 +% i]
        }
        for i in 0..pnLen {
            let b: u8 = packet[pnOff +% i] ^ mask[1 +% i]
            aad[pnOff +% i] = b
            truncPn = (truncPn << 8) | (b as u64)
        }
        truncPn
    }

    /// Unprotects and authenticates an RFC 9001 §5.4 Short-Header 1-RTT packet with full RFC 9000 Appendix A.3
    /// 62-bit packet-number reconstruction, explicit Key Phase (`0` or `1`), and expected DCID verification (`AL-SEC-03`).
    pub static fun unprotectShortPacketWithState(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ hpKey16: Span<u8>,
        _ expectedDcid: Span<u8>, dcidLen: usize,
        largestPn: u64, expectedKeyPhase: u8,
        _ packet: Span<u8>, packetLen: usize, payloadOut: inout Span<u8>
    ) -> QUICPacketOpenResult
    spec {
        effects no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && hpKey16.count >= 16
        requires dcidLen <= 20 && dcidLen <= expectedDcid.count && largestPn <= 4_611_686_018_427_387_903
        requires packetLen <= packet.count && packetLen <= 1500 && payloadOut.count >= 1500
    } {
        let minLen: usize = 1 +% dcidLen +% 4 +% 16
        if packetLen < minLen || (packet[0] & 0xC0) != 0x40 || !QUICPacket.dcidMatches(packet, expectedDcid, dcidLen: dcidLen) {
            return QUICPacketOpenResult(ok: false, packetNumber: 0, payloadLength: 0)
        }
        let pnOff: usize = 1 +% dcidLen
        let sampleOff: usize = pnOff +% 4
        var sample = Span<u8>(stack: 16)
        var mask = Span<u8>(stack: 5)
        for i in 0..16 {
            sample[i] = packet[sampleOff +% i]
        }
        QUICPacket.headerProtectionMask(hpKey16, sample, &mask)

        let clearFirst: u8 = packet[0] ^ (mask[0] & 0x1F)
        var clearBuf = Span<u8>(stack: 1)
        clearBuf[0] = clearFirst
        let flags: QUICShortHeaderFlags = QUICShortHeaderFlags.decode(clearBuf)
        let pnLen: usize = (flags.pnLengthMinus1 as usize) +% 1
        let hdrLen: usize = pnOff +% pnLen
        if flags.reservedBits != 0 || flags.keyPhase != (expectedKeyPhase & 1) || packetLen < hdrLen +% 16 {
            return QUICPacketOpenResult(ok: false, packetNumber: 0, payloadLength: 0)
        }

        var aad = Span<u8>(stack: 25)
        let truncPn: u64 = QUICPacket.parseShortPacketPn(
            packet, mask, dcidLen: dcidLen, pnOff: pnOff, pnLen: pnLen, clearFirst: clearFirst, &aad
        )
        let fullPn: u64 = QUICPacket.decodePacketNumber(
            largestPn: largestPn, truncatedPn: truncPn, pnLenBytes: pnLen
        )

        let ctLen: usize = (packetLen -% hdrLen) -% 16
        var ct = Span<u8>(stack: 1500)
        var tag = Span<u8>(stack: 16)
        var nonce = Span<u8>(stack: 12)
        for i in 0..ctLen {
            ct[i] = packet[hdrLen +% i]
        }
        for i in 0..16 {
            tag[i] = packet[hdrLen +% ctLen +% i]
        }
        TLS13Schedule.buildRecordNonce(iv12, seq: fullPn, &nonce)
        let ok: bool = AES128GCM.open(key16, nonce, aad, aadLen: hdrLen, ct, ctLen: ctLen, tag, &payloadOut)
        ConstantTime.wipe(&nonce)
        ok ? QUICPacketOpenResult(ok: true, packetNumber: fullPn, payloadLength: ctLen)
        : QUICPacketOpenResult(ok: false, packetNumber: 0, payloadLength: 0)
    }

    /// Public fun `unprotectShortPacket`.
    pub static fun unprotectShortPacket(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ hpKey16: Span<u8>,
        dcidLen: usize, _ packet: Span<u8>, packetLen: usize, payloadOut: inout Span<u8>
    ) -> QUICPacketOpenResult
    spec {
        effects no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && hpKey16.count >= 16
        requires dcidLen <= 20 && packetLen <= packet.count && packetLen <= 1500 && payloadOut.count >= 1500
    } {
        let minLen: usize = 1 +% dcidLen +% 4 +% 16
        if packetLen < minLen || (packet[0] & 0x80) != 0 || (packet[0] & 0x40) == 0 {
            return QUICPacketOpenResult(ok: false, packetNumber: 0, payloadLength: 0)
        }
        var dcidCopy = Span<u8>(stack: 20)
        for i in 0..dcidLen {
            dcidCopy[i] = packet[1 +% i]
        }
        QUICPacket.unprotectShortPacketWithState(
            key16, iv12, hpKey16, dcidCopy, dcidLen: dcidLen,
            largestPn: 0, expectedKeyPhase: 0, packet, packetLen: packetLen, &payloadOut
        )
    }
}

test "QUICPacket matches official RFC 9001 Appendix A.1 Initial keys & protects/unprotects Short Header + STREAM frames" {
    // RFC 9001 Appendix A.1 DCID: 8394c8f03e515708
    let dcid: Span<u8> = [0x83, 0x94, 0xc8, 0xf0, 0x3e, 0x51, 0x57, 0x08]
    var cKey = Span<u8>(stack: 16)
    var cIv = Span<u8>(stack: 12)
    var cHp = Span<u8>(stack: 16)
    QUICPacket.deriveInitialKeys(dcid, dcidLen: 8, forClient: true, &cKey, &cIv, &cHp)
    // RFC 9001 A.1 Client Initial key: 1f369613dd76d5467730efcbe3b1a22d
    // RFC 9001 A.1 Client Initial iv:  fa044b2f42a3fd3b46fb255c
    // RFC 9001 A.1 Client Initial hp:  9f50449e04a0e810283a1e9933adedd2
    let keyOk: bool = cKey[0] == 0x1f && cKey[1] == 0x36 && cKey[14] == 0xa2 && cKey[15] == 0x2d
    let ivOk: bool = cIv[0] == 0xfa && cIv[1] == 0x04 && cIv[10] == 0x25 && cIv[11] == 0x5c
    let hpOk: bool = cHp[0] == 0x9f && cHp[1] == 0x50 && cHp[14] == 0xed && cHp[15] == 0xd2

    // Protect + unprotect Short-Header 1-RTT packet carrying a STREAM frame
    var frameBuf = Span<u8>(stack: 128)
    let data: Span<u8> = "hello-quic-v1!"
    let fLen: usize = QUICStreamFrame.encode(&frameBuf, at: 0, streamId: 4, streamOffset: 0, data, dataLen: data.count, fin: true)
    var pkt = Span<u8>(stack: 256)
    let pLen: usize = QUICPacket.protectShortPacket(cKey, cIv, cHp, dcid, dcidLen: 8, packetNumber: 42, frameBuf, payloadLen: fLen, &pkt)
    var decPayload = Span<u8>(capacity: 1500)
    let opened: QUICPacketOpenResult = QUICPacket.unprotectShortPacket(cKey, cIv, cHp, dcidLen: 8, pkt, packetLen: pLen, &decPayload)
    let sf: QUICStreamFrameResult = QUICStreamFrame.decode(decPayload, at: 0, limit: opened.payloadLength)
    let firstByteOk: bool = sf.ok && sf.streamId == 4 && sf.fin && sf.dataLength == 14 && decPayload[sf.dataStart] == 104

    // AL-SEC-03: RFC 9000 Appendix A.3 62-bit DecodePacketNumber + Key Phase + DCID check
    let rfcPn1: u64 = QUICPacket.decodePacketNumber(largestPn: 0xa82f30ea, truncatedPn: 0x9b32, pnLenBytes: 2)
    let wrapPn: u64 = QUICPacket.decodePacketNumber(largestPn: 0x1_0000_00F0, truncatedPn: 0x05, pnLenBytes: 1)
    var wrongDcid = Span<u8>(stack: 8)
    wrongDcid[0] = 0xFF
    let badDcidOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacketWithState(
        cKey, cIv, cHp, wrongDcid, dcidLen: 8, largestPn: 0, expectedKeyPhase: 0, pkt, packetLen: pLen, &decPayload
    )
    let badPhaseOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacketWithState(
        cKey, cIv, cHp, dcid, dcidLen: 8, largestPn: 0, expectedKeyPhase: 1, pkt, packetLen: pLen, &decPayload
    )
    let goodStateOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacketWithState(
        cKey, cIv, cHp, dcid, dcidLen: 8, largestPn: 0, expectedKeyPhase: 0, pkt, packetLen: pLen, &decPayload
    )

    // RFC 9001 §6.6: at the AES-GCM confidentiality limit the packet is refused (key update required).
    var limitPkt = Span<u8>(stack: 256)
    let atLimit: usize = QUICPacket.protectShortPacket(cKey, cIv, cHp, dcid, dcidLen: 8, packetNumber: 8_388_608, frameBuf, payloadLen: fLen, &limitPkt)

    // Tampered packet MUST fail authentication and wipe decPayload.
    pkt[pLen - 1] ^= 1
    let badOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacket(cKey, cIv, cHp, dcidLen: 8, pkt, packetLen: pLen, &decPayload)

    // Verify @packed(be) QUICLongHeaderPrefix & QUICShortHeaderFlags wire codecs directly
    var longBuf = Span<u8>(stack: 8)
    QUICLongHeaderPrefix(headerForm: 1, fixedBit: 1, packetType: 0, typeSpecific: 3, version: 1).encode(&longBuf)
    let longDec: QUICLongHeaderPrefix = QUICLongHeaderPrefix.decode(longBuf)
    expect(QUICShortHeaderFlags.wireSize == 1 && QUICLongHeaderPrefix.wireSize == 5 && QUICPacketNumber32.wireSize == 4)
    expect(longBuf[0] == 0xC3 && longBuf[4] == 1 && longDec.headerForm == 1 && longDec.fixedBit == 1 && longDec.version == 1)
    expect(keyOk && ivOk && hpOk)
    expect(opened.ok && opened.packetNumber == 42 && firstByteOk)
    expect(!badOpen.ok && decPayload[0] == 0 && atLimit == 0)
    expect(rfcPn1 == 0xa82f9b32 && wrapPn == 0x1_0000_0105)
    expect(!badDcidOpen.ok && !badPhaseOpen.ok && goodStateOpen.ok && goodStateOpen.packetNumber == 42)
}
