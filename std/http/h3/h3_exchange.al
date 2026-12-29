/// RFC 9114 HTTP/3 over RFC 9000/9001 QUIC v1 `al` Live UDP Exchange (`safe`, zero external deps).
///
/// ```al
/// var out = Span<u8>(stack: 512)
/// let auth: Span<u8> = "example.com"
/// let n: usize = HTTP3Exchange.encodeGetRequest(&out, authority: auth)
/// expect(n > 0 && HTTP3Exchange.validateRequestPayload(out, length: n))
/// ```
proven mod al.std.http.h3.h3_exchange

use al.std.http.h2.h2_headers
use al.std.http.h3.h3
use al.std.http.h3.qpack
use al.std.net.quic.quic
use al.std.net.quic.quic_packet
use al.std.net.quic.quic_stream
use al.std.net.udp
use al.std.text.string
use al.std.text.text_stream

/// Structured HTTP/3 exchange inspection summary (`TextOutputStreamable`, `Equatable`, `Sendable`, `0`-alloc).
pub struct HTTP3ExchangeResult: Equatable, TextOutputStreamable, Sendable {
    /// `true` iff the HTTP/3 response stream decoded and validated cleanly.
    pub let ok: bool
    /// HTTP status code (`200` on validated `200 OK`, `0` when invalid).
    pub let status: u16
    /// Number of decoded QPACK header fields.
    pub let headerCount: usize
    /// Exact `DATA` frame payload length in bytes.
    pub let bodyBytes: usize
    /// Total HTTP/3 stream bytes inspected.
    pub let wireBytes: usize

    /// Fail-closed invalid `HTTP3ExchangeResult`.
    pub static var invalid: HTTP3ExchangeResult spec { effects no_alloc, no_recursion } {
        HTTP3ExchangeResult(ok: false, status: 0, headerCount: 0, bodyBytes: 0, wireBytes: 0)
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
        var p: usize = HTTP3ExchangeResult.appendLit(label, &dst, at: pos)
        if p > dst.count { return dst.count +% 1 }
        var nb = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(val, into: &nb)
        HTTP3ExchangeResult.appendLit(nb[0..n], &dst, at: p)
    }

    /// `TextOutputStreamable`: formats `"HTTP3Exchange(status=..., headers=..., body=..., wire=...)"` or `"HTTP3Exchange(invalid)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"HTTP3Exchange(invalid)") }
        var buf = Span<u8>(stack: 96)
        var p: usize = HTTP3ExchangeResult.appendLabeledU64(b"HTTP3Exchange(status=", self.status as u64, &buf, at: 0)
        p = HTTP3ExchangeResult.appendLabeledU64(b", headers=", self.headerCount as u64, &buf, at: p)
        p = HTTP3ExchangeResult.appendLabeledU64(b", body=", self.bodyBytes as u64, &buf, at: p)
        p = HTTP3ExchangeResult.appendLabeledU64(b", wire=", self.wireBytes as u64, &buf, at: p)
        p = HTTP3ExchangeResult.appendLit(b")", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Formats this HTTP/3 exchange summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// `al` HTTP/3 over QUIC v1 request/response framing & live loopback UDP exchange.
pub struct HTTP3Exchange: Sendable {
    /// Encodes an HTTP/3 `GET /` request (`HEADERS` frame containing RFC 9204 QPACK Huffman fields) into `out[0..)`.
    pub static fun encodeGetRequest(out: inout Span<u8>, authority: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires authority.count <= 256 && out.count >= 512
    } {
        var qpack = Span<u8>(stack: 384)
        var qPos: usize = QPACKCodec.encodePrefixZero(&qpack, at: 0)
        qPos +%= QPACKCodec.encodeStaticIndexed(&qpack, at: qPos, staticIndex: 17) // :method: GET
        qPos +%= QPACKCodec.encodeStaticIndexed(&qpack, at: qPos, staticIndex: 23) // :scheme: https
        qPos +%= QPACKCodec.encodeStaticIndexed(&qpack, at: qPos, staticIndex: 1) // :path: /
        let wAuth: usize = QPACKCodec.encodeStaticNameLiteral(&qpack, at: qPos, staticIndex: 0, value: authority, useHuffman: true)
        if wAuth == 0 || qPos +% wAuth > 384 {
            return 0
        }
        qPos +%= wAuth
        let hBytes: usize = HTTP3Codec.encodeFrameHeader(&out, at: 0, frameType: HTTP3FrameType.headers, payloadLength: qPos as u64)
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
        var qpack = Span<u8>(stack: 32)
        var qPos: usize = QPACKCodec.encodePrefixZero(&qpack, at: 0)
        qPos +%= QPACKCodec.encodeStaticIndexed(&qpack, at: qPos, staticIndex: 25) // :status: 200
        qPos +%= QPACKCodec.encodeStaticIndexed(&qpack, at: qPos, staticIndex: 54) // content-type: text/plain;charset=utf-8
        let hBytes: usize = HTTP3Codec.encodeFrameHeader(&out, at: 0, frameType: HTTP3FrameType.headers, payloadLength: qPos as u64)
        for i in 0..qPos {
            out[hBytes +% i] = qpack[i]
        }
        var pos: usize = hBytes +% qPos
        let dBytes: usize = HTTP3Codec.encodeFrameHeader(&out, at: pos, frameType: HTTP3FrameType.data, payloadLength: body.count as u64)
        pos +%= dBytes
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
        let qLen = fh.payloadLength as usize
        if qLen > 1024 || fh.headerBytes +% qLen > length {
            return false
        }
        var qBuf = Span<u8>(stack: 1024)
        for i in 0..qLen {
            qBuf[i] = payload[fh.headerBytes +% i]
        }
        var meta = Span<u32>(stack: 160)
        var arena = Span<u8>(stack: 1024)
        let dec: QPACKDecodeResult = QPACKCodec.decodeFieldSection(qBuf, length: qLen, maxHeaderListSize: 8192, &meta, &arena)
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
        let nOff = meta[0] as usize
        let nLen = meta[1] as usize
        let vOff = meta[2] as usize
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
        let qLen = h1.payloadLength as usize
        let dataOff: usize = h1.headerBytes +% qLen
        if dataOff > length {
            return false
        }
        var qBuf = Span<u8>(stack: 512)
        for i in 0..qLen {
            qBuf[i] = payload[h1.headerBytes +% i]
        }
        var meta = Span<u32>(stack: 80)
        var arena = Span<u8>(stack: 512)
        let dec: QPACKDecodeResult = QPACKCodec.decodeFieldSection(qBuf, length: qLen, maxHeaderListSize: 4096, &meta, &arena)
        let h2: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(payload, at: dataOff, limit: length)
        let remAfterH2: usize = h2.headerBytes <= (length -% dataOff) ? ((length -% dataOff) -% h2.headerBytes) : 0
        HTTP3Exchange.isStatus200(dec, meta, arena) && h2.ok && h2.frameType == HTTP3FrameType.data
            && (h2.payloadLength as usize) == expectedBodyLength && remAfterH2 == expectedBodyLength
    }

    /// Inspects an HTTP/3 `200 OK` response stream (`HEADERS` + `DATA`), returning a `TextOutputStreamable` `HTTP3ExchangeResult`.
    pub static fun inspect200Response(_ payload: Span<u8>, length: usize) -> HTTP3ExchangeResult
    spec { effects no_alloc, no_recursion; requires length <= 1500 && length <= payload.count } {
        let h1: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(payload, at: 0, limit: length)
        guard h1.ok, h1.frameType == HTTP3FrameType.headers, h1.payloadLength <= 512, h1.headerBytes <= length else { return HTTP3ExchangeResult.invalid }
        let qLen = h1.payloadLength as usize
        let dataOff: usize = h1.headerBytes +% qLen
        guard dataOff <= length else { return HTTP3ExchangeResult.invalid }
        var qBuf = Span<u8>(stack: 512)
        for i in 0..qLen { qBuf[i] = payload[h1.headerBytes +% i] }
        var meta = Span<u32>(stack: 80)
        var arena = Span<u8>(stack: 512)
        let dec: QPACKDecodeResult = QPACKCodec.decodeFieldSection(qBuf, length: qLen, maxHeaderListSize: 4096, &meta, &arena)
        let h2: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(payload, at: dataOff, limit: length)
        let remAfterH2: usize = h2.headerBytes <= (length -% dataOff) ? ((length -% dataOff) -% h2.headerBytes) : 0
        guard HTTP3Exchange.isStatus200(dec, meta, arena), h2.ok, h2.frameType == HTTP3FrameType.data, (h2.payloadLength as usize) == remAfterH2 else {
            return HTTP3ExchangeResult.invalid
        }
        HTTP3ExchangeResult(ok: true, status: 200, headerCount: dec.headerCount, bodyBytes: remAfterH2, wireBytes: length)
    }
}

serialized throws test "HTTP3Exchange runs full al RFC 9114 HTTP/3 + QPACK + QUIC v1 AES-128-GCM + HP over loopback UDP" {
    let serverSock: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: true)
    let clientSock: UDPSocket = try UDPSocket.bindLoopback(port: 0, reusePort: true)

    // Derive RFC 9001 v1 keys from 8-byte DCID
    var dcid = Span<u8>(stack: 8)
    dcid[0]=0x83
    dcid[1]=0x94
    dcid[2]=0xc8
    dcid[3]=0xf0
    dcid[4]=0x3e
    dcid[5]=0x51
    dcid[6]=0x57
    dcid[7]=0x08
    var cKey = Span<u8>(stack: 16)
    var cIv = Span<u8>(stack: 12)
    var cHp = Span<u8>(stack: 16)
    var sKey = Span<u8>(stack: 16)
    var sIv = Span<u8>(stack: 12)
    var sHp = Span<u8>(stack: 16)
    QUICPacket.deriveInitialKeys(dcid, dcidLen: 8, forClient: true, &cKey, &cIv, &cHp)
    QUICPacket.deriveInitialKeys(dcid, dcidLen: 8, forClient: false, &sKey, &sIv, &sHp)

    // 1. Client encodes HTTP/3 GET / (QPACK Huffman) inside QUIC STREAM 0 -> AES-128-GCM + HP -> UDP sendto
    var h3Req = Span<u8>(stack: 512)
    var quicFrame = Span<u8>(stack: 600)
    var wirePkt = Span<u8>(stack: 1200)
    let reqLen: usize = HTTP3Exchange.encodeGetRequest(&h3Req, authority: "localhost")
    let sfLen: usize = QUICStreamFrame.encode(&quicFrame, at: 0, streamId: 0, streamOffset: 0, h3Req, dataLen: reqLen, fin: true)
    let pktLen: usize = QUICPacket.protectShortPacket(cKey, cIv, cHp, dcid, dcidLen: 8, packetNumber: 1, quicFrame, payloadLen: sfLen, &wirePkt)
    let sent1: i64 = try clientSock.sendToLoopback(wirePkt, length: pktLen, port: serverSock.port)

    // 2. Server receives UDP datagram, unprotects QUIC packet, validates HTTP/3 QPACK request, replies 200 OK + DATA.
    var rxPkt = Span<u8>(stack: 1500)
    var peerAddr = Span<u8>(stack: 16)
    var decPay = Span<u8>(stack: 1500)
    let got1: i64 = try serverSock.receiveFrom(&rxPkt, length: 1500, &peerAddr)
    let srvOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacket(cKey, cIv, cHp, dcidLen: 8, rxPkt, packetLen: got1 as usize, &decPay)
    let srvSf: QUICStreamFrameResult = QUICStreamFrame.decode(decPay, at: 0, limit: srvOpen.payloadLength)
    var h3ReqIn = Span<u8>(stack: 512)
    for i in 0..srvSf.dataLength {
        h3ReqIn[i] = decPay[srvSf.dataStart +% i]
    }
    let reqValid: bool = srvOpen.ok && srvSf.ok && srvSf.streamId == 0 && HTTP3Exchange.validateRequestPayload(h3ReqIn, length: srvSf.dataLength)

    let body: Span<u8> = "hello-h3-quic-al!"
    var h3Resp = Span<u8>(stack: 512)
    var respSf = Span<u8>(stack: 600)
    var respPkt = Span<u8>(stack: 1200)
    let respLen: usize = HTTP3Exchange.encode200Response(&h3Resp, body: body)
    let respSfLen: usize = QUICStreamFrame.encode(&respSf, at: 0, streamId: 0, streamOffset: 0, h3Resp, dataLen: respLen, fin: true)
    let respPktLen: usize = QUICPacket.protectShortPacket(sKey, sIv, sHp, dcid, dcidLen: 8, packetNumber: 1, respSf, payloadLen: respSfLen, &respPkt)
    let sent2: i64 = try serverSock.sendToLoopback(respPkt, length: respPktLen, port: UDP.decodePort(peerAddr))

    // 3. Client receives & authenticates QUIC v1 HTTP/3 200 OK + DATA response over UDP.
    let got2: i64 = try clientSock.receiveFrom(&rxPkt, length: 1500, &peerAddr)
    let cliOpen: QUICPacketOpenResult = QUICPacket.unprotectShortPacket(sKey, sIv, sHp, dcidLen: 8, rxPkt, packetLen: got2 as usize, &decPay)
    let cliSf: QUICStreamFrameResult = QUICStreamFrame.decode(decPay, at: 0, limit: cliOpen.payloadLength)
    var h3RespIn = Span<u8>(stack: 512)
    for i in 0..cliSf.dataLength {
        h3RespIn[i] = decPay[cliSf.dataStart +% i]
    }
    let respValid: bool = cliOpen.ok && cliSf.ok && HTTP3Exchange.verify200Response(h3RespIn, length: cliSf.dataLength, expectedBodyLength: body.count)

    expect(sent1 > 0)
    expect(got1 > 0)
    expect(reqValid)
    expect(sent2 > 0)
    expect(got2 > 0)
    expect(respValid)
}
