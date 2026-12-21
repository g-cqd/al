/// RFC 9000 / RFC 9001 QUIC v1 Packet Protection, Header Protection (AES-128-ECB),
/// Initial Key Derivation (`RFC 9001 §5.2`) & Core Frame Codecs (`STREAM`, `CRYPTO`, `ACK`, `proven`).
proven mod al.std.net.quic.quic_packet

use al.std.crypto.aes_gcm
use al.std.crypto.constant_time
use al.std.crypto.hkdf
use al.std.net.quic.quic
use al.std.net.tls.tls13

/// Outcome of unprotecting & authenticating a QUIC v1 Short-Header (`1-RTT`) or Initial packet.
pub struct QUICPacketOpenResult: Sendable {
    /// `true` when header protection removal and AEAD opening succeeded.
    pub let ok: bool
    /// Reconstructed 62-bit QUIC packet number.
    pub let packetNumber: u64
    /// Length in bytes of the decrypted QUIC frame payload.
    pub let payloadLength: usize
}

/// Decoded RFC 9000 §19.8 `STREAM` frame header & slice offsets.
pub struct QUICStreamFrameResult: Sendable {
    /// `true` when the `STREAM` frame decoded cleanly.
    pub let ok: bool
    /// 62-bit QUIC stream identifier.
    pub let streamId: u64
    /// Byte offset of this chunk within the stream.
    pub let offset: u64
    /// Start offset of stream payload bytes inside the packet buffer.
    pub let dataStart: usize
    /// Byte length of stream payload data.
    pub let dataLength: usize
    /// `true` when the `FIN` bit (`0x01`) marks the end of the stream.
    pub let fin: bool
    /// Total wire bytes consumed by this `STREAM` frame.
    pub let consumed: usize
}

/// RFC 9001 QUIC v1 cryptographic packet protection & RFC 9000 frame codec (`proven`, zero heap).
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
        var emptyCtx = Span<u8>(capacity: 1)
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
        var salt = Span<u8>(capacity: 20)
        var initSecret = Span<u8>(capacity: 32)
        var dirSecret = Span<u8>(capacity: 32)
        var emptyCtx = Span<u8>(capacity: 1)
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
        var rk = Span<u8>(capacity: 176)
        var full = Span<u8>(capacity: 16)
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
        outPacket[0] = 0x43
        for i in 0..dcidLen {
            outPacket[1 +% i] = dcid[i]
        }
        let pnOff: usize = 1 +% dcidLen
        outPacket[pnOff] = ((packetNumber >> 24) & 0xFF) as u8
        outPacket[pnOff + 1] = ((packetNumber >> 16) & 0xFF) as u8
        outPacket[pnOff + 2] = ((packetNumber >> 8) & 0xFF) as u8
        outPacket[pnOff + 3] = (packetNumber & 0xFF) as u8

        var aad = Span<u8>(capacity: 25)
        var nonce = Span<u8>(capacity: 12)
        var ct = Span<u8>(capacity: 1400)
        var tag = Span<u8>(capacity: 16)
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
        var sample = Span<u8>(capacity: 16)
        var mask = Span<u8>(capacity: 5)
        for i in 0..16 {
            sample[i] = outPacket[hdrLen +% i]
        }
        QUICPacket.headerProtectionMask(hpKey16, sample, &mask)
        outPacket[0] = outPacket[0] ^ (mask[0] & 0x1F)
        for i in 0..4 {
            outPacket[pnOff +% i] = outPacket[pnOff +% i] ^ mask[1 +% i]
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
        let pnLen: usize = ((clearFirst & 0x03) as usize) +% 1
        let keyPhase: u8 = (clearFirst >> 2) & 1
        let hdrLen: usize = pnOff +% pnLen
        if (clearFirst & 0x18) != 0 || keyPhase != (expectedKeyPhase & 1) || packetLen < hdrLen +% 16 {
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

    /// Encodes one RFC 9000 §19.8 `STREAM` frame (`OFF=1, LEN=1, FIN=fin`) into `out[offset..)`.
    pub static fun encodeStreamFrame(
        out: inout Span<u8>, at offset: usize, streamId: u64, streamOffset: u64,
        _ data: Span<u8>, dataLen: usize, fin: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 100_000 && streamId <= 4_611_686_018_427_387_903 && streamOffset <= 4_611_686_018_427_387_903
        requires dataLen <= 65_536 && dataLen <= data.count && offset + 25 + dataLen <= out.count
    } {
        out[offset] = fin ? 0x0F : 0x0E // 0x08 | OFF(0x04) | LEN(0x02) | FIN(0x01)
        var p: usize = offset +% 1
        p = p +% QUICWire.encodeVariableInteger(&out, at: p, streamId)
        p = p +% QUICWire.encodeVariableInteger(&out, at: p, streamOffset)
        p = p +% QUICWire.encodeVariableInteger(&out, at: p, dataLen as u64)
        for i in 0..dataLen {
            out[p +% i] = data[i]
        }
        (p +% dataLen) -% offset
    }

    /// Decodes one RFC 9000 §19.8 `STREAM` frame (`0x08..0x0F`) from `buf[offset..limit)`.
    pub static fun decodeStreamFrame(_ buf: Span<u8>, at offset: usize, limit: usize) -> QUICStreamFrameResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= limit && limit <= buf.count && limit <= 1_000_000
    } {
        if offset >= limit {
            return QUICStreamFrameResult(ok: false, streamId: 0, offset: 0, dataStart: 0, dataLength: 0, fin: false, consumed: 0)
        }
        let fType: u8 = buf[offset]
        if (fType & 0xF8) != 0x08 {
            return QUICStreamFrameResult(ok: false, streamId: 0, offset: 0, dataStart: 0, dataLength: 0, fin: false, consumed: 0)
        }
        var p: usize = offset +% 1
        let sid: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buf, at: p, limit: limit)
        if !sid.ok || sid.consumed > limit -% p {
            return QUICStreamFrameResult(ok: false, streamId: 0, offset: 0, dataStart: 0, dataLength: 0, fin: false, consumed: 0)
        }
        p = p +% sid.consumed
        var sOff: u64 = 0
        if (fType & 0x04) != 0 {
            let offR: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buf, at: p, limit: limit)
            if !offR.ok || offR.consumed > limit -% p {
                return QUICStreamFrameResult(ok: false, streamId: 0, offset: 0, dataStart: 0, dataLength: 0, fin: false, consumed: 0)
            }
            sOff = offR.value
            p = p +% offR.consumed
        }
        var dLen: usize = limit -% p
        if (fType & 0x02) != 0 {
            let lenR: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(buf, at: p, limit: limit)
            if !lenR.ok || lenR.consumed > limit -% p || lenR.value > ((limit -% (p +% lenR.consumed)) as u64) {
                return QUICStreamFrameResult(ok: false, streamId: 0, offset: 0, dataStart: 0, dataLength: 0, fin: false, consumed: 0)
            }
            dLen = lenR.value as usize
            p = p +% lenR.consumed
        }
        QUICStreamFrameResult(ok: true, streamId: sid.value, offset: sOff, dataStart: p, dataLength: dLen, fin: (fType & 0x01) != 0, consumed: (p +% dLen) -% offset)
    }
}

test "QUICPacket matches official RFC 9001 Appendix A.1 Initial keys & protects/unprotects Short Header + STREAM frames" {
    // RFC 9001 Appendix A.1 DCID: 8394c8f03e515708
    var dcid = Span<u8>(capacity: 8)
    dcid[0]=0x83
    dcid[1]=0x94
    dcid[2]=0xc8
    dcid[3]=0xf0
    dcid[4]=0x3e
    dcid[5]=0x51
    dcid[6]=0x57
    dcid[7]=0x08
    var cKey = Span<u8>(capacity: 16)
    var cIv = Span<u8>(capacity: 12)
    var cHp = Span<u8>(capacity: 16)
    QUICPacket.deriveInitialKeys(dcid, dcidLen: 8, forClient: true, &cKey, &cIv, &cHp)
    // RFC 9001 A.1 Client Initial key: 1f369613dd76d5467730efcbe3b1a22d
    // RFC 9001 A.1 Client Initial iv:  fa044b2f42a3fd3b46fb255c
    // RFC 9001 A.1 Client Initial hp:  9f50449e04a0e810283a1e9933adedd2
    let keyOk: bool = cKey[0] == 0x1f && cKey[1] == 0x36 && cKey[14] == 0xa2 && cKey[15] == 0x2d
    let ivOk: bool = cIv[0] == 0xfa && cIv[1] == 0x04 && cIv[10] == 0x25 && cIv[11] == 0x5c
    let hpOk: bool = cHp[0] == 0x9f && cHp[1] == 0x50 && cHp[14] == 0xed && cHp[15] == 0xd2

    // Protect + unprotect Short-Header 1-RTT packet carrying a STREAM frame
    var frameBuf = Span<u8>(capacity: 128)
    let data: Span<u8> = "hello-quic-v1!"
    let fLen: usize = QUICPacket.encodeStreamFrame(&frameBuf, at: 0, streamId: 4, streamOffset: 0, data, dataLen: data.count, fin: true)
    var pkt = Span<u8>(capacity: 256)
    let pLen: usize = QUICPacket.protectShortPacket(cKey, cIv, cHp, dcid, dcidLen: 8, packetNumber: 42, frameBuf, payloadLen: fLen, &pkt)
    var decPayload = Span<u8>(capacity: 1500)
    let opened: QUICPacketOpenResult = QUICPacket.unprotectShortPacket(cKey, cIv, cHp, dcidLen: 8, pkt, packetLen: pLen, &decPayload)
    let sf: QUICStreamFrameResult = QUICPacket.decodeStreamFrame(decPayload, at: 0, limit: opened.payloadLength)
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
    var limitPkt = Span<u8>(capacity: 256)
    let atLimit: usize = QUICPacket.protectShortPacket(cKey, cIv, cHp, dcid, dcidLen: 8, packetNumber: 8_388_608, frameBuf, payloadLen: fLen, &limitPkt)

    // Tampered packet MUST fail authentication and wipe decPayload!
    pkt[pLen - 1] = pkt[pLen - 1] ^ 1
    let badOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacket(cKey, cIv, cHp, dcidLen: 8, pkt, packetLen: pLen, &decPayload)

    expect(keyOk)
    expect(ivOk)
    expect(hpOk)
    expect(opened.ok)
    expect(opened.packetNumber == 42)
    expect(firstByteOk)
    expect(!badOpen.ok)
    expect(decPayload[0] == 0)
    expect(atLimit == 0)
    expect(rfcPn1 == 0xa82f9b32)
    expect(wrapPn == 0x1_0000_0105)
    expect(!badDcidOpen.ok)
    expect(!badPhaseOpen.ok)
    expect(goodStateOpen.ok)
    expect(goodStateOpen.packetNumber == 42)
}
