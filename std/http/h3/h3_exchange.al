/// RFC 9114 HTTP/3 over RFC 9000/9001 QUIC v1 Pure-`al` Live UDP Exchange (`safe`, zero external deps).
mod al.std.http.h3.h3_exchange

use al.std.http.h2.h2_headers
use al.std.http.h3.h3
use al.std.http.h3.qpack
use al.std.net.quic.quic
use al.std.net.quic.quic_packet
use al.std.net.udp

/// Pure-`al` HTTP/3 over QUIC v1 request/response framing & live loopback UDP exchange.
pub struct HTTP3Exchange: Sendable {
    /// Encodes an HTTP/3 `GET /` request (`HEADERS` frame containing RFC 9204 QPACK Huffman fields) into `out[0..)`.
    pub static fun encodeGetRequest(out: inout Span<u8>, authority: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires authority.count <= 256 && out.count >= 512
    } {
        var qpack = Span<u8>(capacity: 384)
        var qPos: usize = QPACKCodec.encodePrefixZero(inout qpack, at: 0)
        qPos = qPos +% QPACKCodec.encodeStaticIndexed(inout qpack, at: qPos, staticIndex: 17) // :method: GET
        qPos = qPos +% QPACKCodec.encodeStaticIndexed(inout qpack, at: qPos, staticIndex: 23) // :scheme: https
        qPos = qPos +% QPACKCodec.encodeStaticIndexed(inout qpack, at: qPos, staticIndex: 1) // :path: /
        let wAuth: usize = QPACKCodec.encodeStaticNameLiteral(inout qpack, at: qPos, staticIndex: 0, value: authority, useHuffman: true)
        if wAuth == 0 || qPos +% wAuth > 384 {
            return 0
        }
        qPos = qPos +% wAuth
        let hBytes: usize = HTTP3Codec.encodeFrameHeader(inout out, at: 0, frameType: HTTP3FrameType.headers, payloadLength: qPos as u64)
        for i in 0..qPos {
            out[hBytes +% i] = qpack[i]
        }
        hBytes +% qPos
    }

    /// Encodes an HTTP/3 `200 OK` response (`HEADERS` + `DATA` frames) into `out[0..)`.
    pub static fun encode200Response(out: inout Span<u8>, body: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires body.count <= 1024 && out.count >= 128 + body.count
    } {
        var qpack = Span<u8>(capacity: 32)
        var qPos: usize = QPACKCodec.encodePrefixZero(inout qpack, at: 0)
        qPos = qPos +% QPACKCodec.encodeStaticIndexed(inout qpack, at: qPos, staticIndex: 25) // :status: 200
        qPos = qPos +% QPACKCodec.encodeStaticIndexed(inout qpack, at: qPos, staticIndex: 54) // content-type: text/plain;charset=utf-8
        let hBytes: usize = HTTP3Codec.encodeFrameHeader(inout out, at: 0, frameType: HTTP3FrameType.headers, payloadLength: qPos as u64)
        for i in 0..qPos {
            out[hBytes +% i] = qpack[i]
        }
        var pos: usize = hBytes +% qPos
        let dBytes: usize = HTTP3Codec.encodeFrameHeader(inout out, at: pos, frameType: HTTP3FrameType.data, payloadLength: body.count as u64)
        pos = pos +% dBytes
        for i in 0..body.count {
            out[pos +% i] = body[i]
        }
        pos +% body.count
    }

    /// Validates an incoming HTTP/3 request stream payload (`HEADERS` frame -> QPACK decode -> RFC 9114 smuggling check).
    pub static fun validateRequestPayload(_ payload: Span<u8>, length: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires length <= 1500 && length <= payload.count
    } {
        let fh: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(payload, at: 0, limit: length)
        if !fh.ok || fh.frameType != HTTP3FrameType.headers || fh.headerBytes > length {
            return false
        }
        let qLen: usize = fh.payloadLength as usize
        if qLen > 1024 || fh.headerBytes +% qLen > length {
            return false
        }
        var qBuf = Span<u8>(capacity: 1024)
        for i in 0..qLen {
            qBuf[i] = payload[fh.headerBytes +% i]
        }
        var meta = Span<u32>(capacity: 160)
        var arena = Span<u8>(capacity: 1024)
        let dec: QPACKDecodeResult = QPACKCodec.decodeFieldSection(qBuf, length: qLen, maxHeaderListSize: 8192, inout meta, inout arena)
        dec.ok && dec.headerCount <= 32 && HTTP2HeaderValidator.validateRequestHeaders(meta, headerCount: dec.headerCount, arena: arena)
    }

    private static fun isStatusName(_ arena: Span<u8>, at nOff: usize, length nLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let target: Span<u8> = ":status"
        if nLen != 7 || nOff > arena.count || 7 > arena.count -% nOff {
            return false
        }
        for i in 0..7 {
            if arena[nOff +% i] != target[i] {
                return false
            }
        }
        true
    }

    private static fun isStatus200(_ dec: QPACKDecodeResult, _ meta: Span<u32>, _ arena: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires meta.count >= 4
    } {
        let nOff: usize = meta[0] as usize
        let nLen: usize = meta[1] as usize
        let vOff: usize = meta[2] as usize
        dec.ok && dec.headerCount >= 1
            && HTTP3Exchange.isStatusName(arena, at: nOff, length: nLen)
            && meta[3] == 3 && vOff <= arena.count && 3 <= arena.count -% vOff
            && arena[vOff] == 50 && arena[vOff +% 1] == 48 && arena[vOff +% 2] == 48
    }

    /// Parses an HTTP/3 `200 OK` response stream payload (`HEADERS` + `DATA`) and verifies `:status: 200` + complete DATA body.
    pub static fun verify200Response(_ payload: Span<u8>, length: usize, expectedBodyLength: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires length <= 1500 && length <= payload.count
    } {
        let h1: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(payload, at: 0, limit: length)
        if !h1.ok || h1.frameType != HTTP3FrameType.headers || h1.payloadLength > 512 || h1.headerBytes > length {
            return false
        }
        let qLen: usize = h1.payloadLength as usize
        let dataOff: usize = h1.headerBytes +% qLen
        if dataOff > length {
            return false
        }
        var qBuf = Span<u8>(capacity: 512)
        for i in 0..qLen {
            qBuf[i] = payload[h1.headerBytes +% i]
        }
        var meta = Span<u32>(capacity: 80)
        var arena = Span<u8>(capacity: 512)
        let dec: QPACKDecodeResult = QPACKCodec.decodeFieldSection(qBuf, length: qLen, maxHeaderListSize: 4096, inout meta, inout arena)
        let h2: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(payload, at: dataOff, limit: length)
        let remAfterH2: usize = h2.headerBytes <= (length -% dataOff) ? ((length -% dataOff) -% h2.headerBytes) : 0
        HTTP3Exchange.isStatus200(dec, meta, arena) && h2.ok && h2.frameType == HTTP3FrameType.data
            && (h2.payloadLength as usize) == expectedBodyLength && remAfterH2 == expectedBodyLength
    }
}

serialized throws test "HTTP3Exchange runs full pure-al RFC 9114 HTTP/3 + QPACK + QUIC v1 AES-128-GCM + HP over loopback UDP" {
    let serverSock: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: true)
    let clientSock: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: true)

    // Derive RFC 9001 v1 keys from 8-byte DCID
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
    var sKey = Span<u8>(capacity: 16)
    var sIv = Span<u8>(capacity: 12)
    var sHp = Span<u8>(capacity: 16)
    QUICPacket.deriveInitialKeys(dcid, dcidLen: 8, forClient: true, inout cKey, inout cIv, inout cHp)
    QUICPacket.deriveInitialKeys(dcid, dcidLen: 8, forClient: false, inout sKey, inout sIv, inout sHp)

    // 1. Client encodes HTTP/3 GET / (QPACK Huffman) inside QUIC STREAM 0 -> AES-128-GCM + HP -> UDP sendto
    var h3Req = Span<u8>(capacity: 512)
    var quicFrame = Span<u8>(capacity: 600)
    var wirePkt = Span<u8>(capacity: 1200)
    let reqLen: usize = HTTP3Exchange.encodeGetRequest(inout h3Req, authority: "localhost")
    let sfLen: usize = QUICPacket.encodeStreamFrame(inout quicFrame, at: 0, streamId: 0, streamOffset: 0, h3Req, dataLen: reqLen, fin: true)
    let pktLen: usize = QUICPacket.protectShortPacket(cKey, cIv, cHp, dcid, dcidLen: 8, packetNumber: 1, quicFrame, payloadLen: sfLen, inout wirePkt)
    let sent1: i64 = try clientSock.sendToLoopback(wirePkt, length: pktLen, port: serverSock.port())

    // 2. Server receives UDP datagram, unprotects QUIC packet, validates HTTP/3 QPACK request, replies 200 OK + DATA!
    var rxPkt = Span<u8>(capacity: 1500)
    var peerAddr = Span<u8>(capacity: 16)
    var decPay = Span<u8>(capacity: 1500)
    let got1: i64 = try serverSock.receiveFrom(inout rxPkt, length: 1500, inout peerAddr)
    let srvOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacket(cKey, cIv, cHp, dcidLen: 8, rxPkt, packetLen: got1 as usize, inout decPay)
    let srvSf: QUICStreamFrameResult = QUICPacket.decodeStreamFrame(decPay, at: 0, limit: srvOpen.payloadLength)
    var h3ReqIn = Span<u8>(capacity: 512)
    for i in 0..srvSf.dataLength {
        h3ReqIn[i] = decPay[srvSf.dataStart +% i]
    }
    let reqValid: bool = srvOpen.ok && srvSf.ok && srvSf.streamId == 0 && HTTP3Exchange.validateRequestPayload(h3ReqIn, length: srvSf.dataLength)

    let body: Span<u8> = "hello-h3-quic-al!"
    var h3Resp = Span<u8>(capacity: 512)
    var respSf = Span<u8>(capacity: 600)
    var respPkt = Span<u8>(capacity: 1200)
    let respLen: usize = HTTP3Exchange.encode200Response(inout h3Resp, body: body)
    let respSfLen: usize = QUICPacket.encodeStreamFrame(inout respSf, at: 0, streamId: 0, streamOffset: 0, h3Resp, dataLen: respLen, fin: true)
    let respPktLen: usize = QUICPacket.protectShortPacket(sKey, sIv, sHp, dcid, dcidLen: 8, packetNumber: 1, respSf, payloadLen: respSfLen, inout respPkt)
    let sent2: i64 = try serverSock.sendToLoopback(respPkt, length: respPktLen, port: UDP.decodePort(peerAddr))

    // 3. Client receives & authenticates QUIC v1 HTTP/3 200 OK + DATA response over UDP!
    let got2: i64 = try clientSock.receiveFrom(inout rxPkt, length: 1500, inout peerAddr)
    let cliOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacket(sKey, sIv, sHp, dcidLen: 8, rxPkt, packetLen: got2 as usize, inout decPay)
    let cliSf: QUICStreamFrameResult = QUICPacket.decodeStreamFrame(decPay, at: 0, limit: cliOpen.payloadLength)
    var h3RespIn = Span<u8>(capacity: 512)
    for i in 0..cliSf.dataLength {
        h3RespIn[i] = decPay[cliSf.dataStart +% i]
    }
    let respValid: bool = cliOpen.ok && cliSf.ok && HTTP3Exchange.verify200Response(h3RespIn, length: cliSf.dataLength, expectedBodyLength: body.count)

    sent1 > 0 && got1 > 0 && reqValid && sent2 > 0 && got2 > 0 && respValid
}
