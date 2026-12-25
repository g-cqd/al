/// RFC 9113 HTTP/2 `al` End-to-End Server & Client Exchange (`safe`, zero external deps).
///
/// ```al
/// var out = Span<u8>(stack: 128)
/// let n: usize = HTTP2Exchange.encodeSimple200Response(&out, streamId: 1, body: b"ok")
/// expect(n > 18)
/// ```
proven mod al.std.http.h2.h2_exchange

use al.std.http.h2.h2
use al.std.http.h2.h2_connection
use al.std.http.h2.h2_frames
use al.std.http.h2.h2_headers
use al.std.http.h2.h2_streams
use al.std.http.h2.hpack
use al.std.http.h2.hpack_codec
use al.std.http.h2.hpack_encode
use al.std.http.h2.hpack_huffman
use al.std.net.tcp

/// `al` HTTP/2 server & client frame exchange over linear `TCPStream` sockets.
pub struct HTTP2Exchange: Sendable {
    /// Sends `length` bytes from `buffer[offset..offset+length)` over `stream`.
    pub static fun writeAll(_ stream: TCPStream, _ buffer: Span<u8>, at offset: usize, length: usize) throws(NetError) -> bool
    spec {
        effects io.net
        requires offset <= 1_000_000 && length <= 65_536 && offset + length <= buffer.count
    } {
        if length == 0 {
            return true
        }
        let slice: Span<u8> = buffer[offset..(offset +% length)]
        (try stream.sendBytes(slice, length: length)) == (length as i64)
    }

    /// Reads exactly `exactLength` bytes from `stream` into `buffer[offset..offset+exactLength)` using a zero-heap stack chunk.
    pub static fun readExact(_ stream: TCPStream, buffer: inout Span<u8>, at offset: usize, exactLength: usize) throws(NetError) -> bool
    spec {
        effects io.net
        requires offset <= 1_000_000 && exactLength <= 65_536 && offset + exactLength <= buffer.count
    } {
        var got: usize = 0
        var chunk = Span<u8>(stack: 4096)
        for _ in 0..1024 {
            if got >= exactLength {
                return true
            }
            if !(try stream.waitReadable()) {
                return false
            }
            let rem: usize = exactLength -% got
            let want: usize = rem <= 4096 ? rem : 4096
            let n: i64 = try stream.receiveInto(&chunk, length: want)
            if n <= 0 {
                return false
            }
            let count: usize = (n as usize) <= want ? (n as usize) : want
            for i in 0..count {
                buffer[offset +% got +% i] = chunk[i]
            }
            got = got +% count
        }
        got == exactLength
    }

    /// Reads one complete HTTP/2 frame (`9 + hdr.length` bytes) into `frameBuf[0..)`.
    pub static fun readFrame(_ stream: TCPStream, frameBuf: inout Span<u8>, maxFrameSize: u32) throws(NetError) -> usize
    spec {
        effects io.net
        requires frameBuf.count >= 16_393 && maxFrameSize >= 16_384 && maxFrameSize <= 65_520
    } {
        if !(try HTTP2Exchange.readExact(stream, &frameBuf, at: 0, exactLength: 9)) {
            return 0
        }
        let hdr: HTTP2FrameHeader = HTTP2Codec.decodeHeader(frameBuf, at: 0)
        if hdr.length > maxFrameSize || (9 +% (hdr.length as usize)) > frameBuf.count {
            return 0
        }
        if hdr.length > 0 && !(try HTTP2Exchange.readExact(stream, &frameBuf, at: 9, exactLength: hdr.length as usize)) {
            return 0
        }
        9 +% (hdr.length as usize)
    }

    /// Encodes a `200 OK` HTTP/2 response (`HEADERS` + `DATA` with `END_STREAM`) into `out[0..)`.
    pub static fun encodeSimple200Response(out: inout Span<u8>, streamId: u32, body: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires streamId >= 1 && streamId <= 2_147_483_647 && body.count <= 16_000 && out.count >= 256 + body.count
        ensures result <= out.count
    } {
        var hPos: usize = 9
        let w1: usize = HPACKEncoder.encodeIndexed(&out, at: hPos, index: 8)
        if w1 > 16 {
            return 0
        }
        hPos = hPos +% w1
        let w2: usize = HPACKEncoder.encodeLiteralIndexedName(&out, at: hPos, mode: 1, nameIndex: 31, value: "text/plain", useHuffman: true)
        if w2 > 64 {
            return 0
        }
        hPos = hPos +% w2
        let hFlags: u8 = body.count == 0 ? (HTTP2Flags.endHeaders | HTTP2Flags.endStream) : HTTP2Flags.endHeaders
        HTTP2Codec.encodeHeader(&out, at: 0, hdr: HTTP2FrameHeader(length: (hPos -% 9) as u32, frameType: HTTP2FrameType.headers, flags: hFlags, streamIdentifier: streamId))
        if body.count == 0 {
            return hPos
        }
        HTTP2Codec.encodeHeader(&out, at: hPos, hdr: HTTP2FrameHeader(length: body.count as u32, frameType: HTTP2FrameType.data, flags: HTTP2Flags.endStream, streamIdentifier: streamId))
        let dPayOff: usize = hPos +% 9
        for i in 0..body.count {
            out[dPayOff +% i] = body[i]
        }
        dPayOff +% body.count
    }

    /// Encodes a client `GET /` request into a single `HEADERS` (`END_HEADERS | END_STREAM`) frame.
    pub static fun encodeSimpleGetRequest(out: inout Span<u8>, streamId: u32, authority: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires streamId >= 1 && streamId <= 2_147_483_647 && authority.count <= 256 && out.count >= 512
        ensures result <= out.count
    } {
        var hPos: usize = 9
        let w1: usize = HPACKEncoder.encodeIndexed(&out, at: hPos, index: 2)
        let w2: usize = HPACKEncoder.encodeIndexed(&out, at: hPos +% (w1 <= 8 ? w1 : 0), index: 6)
        let w3: usize = HPACKEncoder.encodeIndexed(&out, at: hPos +% (w1 <= 8 ? w1 : 0) +% (w2 <= 8 ? w2 : 0), index: 4)
        if w1 > 8 || w2 > 8 || w3 > 8 {
            return 0
        }
        hPos = hPos +% w1 +% w2 +% w3
        let w4: usize = HPACKEncoder.encodeLiteralIndexedName(&out, at: hPos, mode: 0, nameIndex: 1, value: authority, useHuffman: true)
        if w4 > 300 {
            return 0
        }
        hPos = hPos +% w4
        HTTP2Codec.encodeHeader(&out, at: 0, hdr: HTTP2FrameHeader(length: (hPos -% 9) as u32, frameType: HTTP2FrameType.headers, flags: HTTP2Flags.endHeaders | HTTP2Flags.endStream, streamIdentifier: streamId))
        hPos
    }

    private static fun decodeAndValidateHeaders(_ blockBuf: Span<u8>, length pLen: usize, _ conn: HTTP2Connection) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pLen <= 4096 && pLen <= blockBuf.count
    } {
        var dynTable = HPACKDynamicTable(capacity: 32, maximumBytes: 4096)
        var dynSizes = Span<u32>(stack: 32)
        var dynMeta = Span<u32>(stack: 128)
        var dynBytes = Span<u8>(stack: 2048)
        var headerMeta = Span<u32>(stack: 160)
        var arena = Span<u8>(stack: 2048)
        let lim = HPACKDecodeLimits(
            wireLength: pLen,
            protocolMaxTableSize: conn.headerTableSize <= 1_048_576 ? conn.headerTableSize : 1_048_576,
            maxHeaderListSize: conn.maxHeaderListSize as u64,
            dynByteCursorIn: 0
        )
        if dynTable.capacity != 32 || dynTable.usedBytes > dynTable.maximumBytes || dynTable.maximumBytes > 1_048_576 || (dynTable.tail -% dynTable.head) > 32 {
            return false
        }
        let dec: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(blockBuf, lim, &dynTable, &dynSizes, &dynMeta, &dynBytes, &headerMeta, &arena)
        dec.ok && dec.headerCount <= 32 && HTTP2HeaderValidator.validateRequestHeaders(headerMeta, headerCount: dec.headerCount, arena: arena)
    }

    private static fun handleRequestHeaders(
        _ serverStream: TCPStream,
        _ hdr: HTTP2FrameHeader,
        _ check: HTTP2FrameCheck,
        _ rxBuf: Span<u8>,
        _ conn: HTTP2Connection,
        responseBody: Span<u8>,
        txBuf: inout Span<u8>
    ) throws(NetError) -> bool
    spec {
        effects io.net
    } {
        let pStart: usize = check.payloadStart
        let pLen: usize = check.payloadLength
        if pLen > 4096 || pStart > 12_000 || (pStart + pLen) > rxBuf.count {
            return false
        }
        let blockSlice: Span<u8> = rxBuf[pStart..(pStart +% pLen)]
        if !HTTP2Exchange.decodeAndValidateHeaders(blockSlice, length: pLen, conn) {
            return false
        }
        let validSid: bool = hdr.streamIdentifier >= 1 && hdr.streamIdentifier <= 2_147_483_647
        if !validSid || responseBody.count > 16_000 || txBuf.count < 256 +% responseBody.count {
            return false
        }
        let respLen: usize = HTTP2Exchange.encodeSimple200Response(&txBuf, streamId: hdr.streamIdentifier, body: responseBody)
        if respLen == 0 || respLen > 65_536 {
            return false
        }
        try HTTP2Exchange.writeAll(serverStream, txBuf, at: 0, length: respLen)
    }

    private static fun replyControlIfNeeded(
        _ serverStream: TCPStream, _ hdr: HTTP2FrameHeader, _ rxBuf: Span<u8>, txBuf: inout Span<u8>
    ) throws(NetError) -> bool
    spec {
        effects io.net
    } {
        if rxBuf.count < 17 || txBuf.count < 64 {
            return false
        }
        if hdr.frameType == HTTP2FrameType.settings && (hdr.flags & HTTP2Flags.ack) == 0 {
            let ackLen: usize = HTTP2FrameEncoder.encodeSettings(&txBuf, at: 0, isAck: true, maxConcurrentStreams: 128, initialWindowSize: 65_535, maxFrameSize: 16_384)
            return ackLen <= txBuf.count && (try HTTP2Exchange.writeAll(serverStream, txBuf, at: 0, length: ackLen))
        }
        if hdr.frameType == HTTP2FrameType.ping && (hdr.flags & HTTP2Flags.ack) == 0 {
            let pAck: usize = HTTP2FrameEncoder.encodePing(&txBuf, at: 0, isAck: true, opaqueData: rxBuf, at: 9)
            return try HTTP2Exchange.writeAll(serverStream, txBuf, at: 0, length: pAck)
        }
        true
    }

    /// Serves one full RFC 9113 HTTP/2 connection exchange using caller-owned reusable `txBuf`/`rxBuf` (zero heap alloc).
    pub static fun serveSingleRequestWithBuffers(
        _ serverStream: TCPStream,
        responseBody: Span<u8>,
        txBuf: inout Span<u8>,
        rxBuf: inout Span<u8>
    ) throws(NetError) -> bool
    spec {
        effects io.net
        requires txBuf.count >= 17_000 && rxBuf.count >= 16_400
    } {
        var preface = Span<u8>(stack: 32)
        if !(try HTTP2Exchange.readExact(serverStream, &preface, at: 0, exactLength: 24)) || !HTTP2FrameEncoder.isClientPreface(preface, length: 24) {
            return false
        }
        var conn = HTTP2Connection(isServer: true, maxConcurrentStreams: 128, maxResetsAllowed: 16)
        let srvSetLen: usize = HTTP2FrameEncoder.encodeSettings(&txBuf, at: 0, isAck: false, maxConcurrentStreams: 128, initialWindowSize: 65_535, maxFrameSize: 16_384)
        if srvSetLen > txBuf.count || !(try HTTP2Exchange.writeAll(serverStream, txBuf, at: 0, length: srvSetLen)) {
            return false
        }
        for _ in 0..16 {
            let nRead: usize = try HTTP2Exchange.readFrame(serverStream, &rxBuf, maxFrameSize: 16_384)
            if nRead < 9 || nRead > rxBuf.count {
                return false
            }
            let hdr: HTTP2FrameHeader = HTTP2Codec.decodeHeader(rxBuf, at: 0)
            let check: HTTP2FrameCheck = conn.validateIncomingFrame(rxBuf, at: 0, available: nRead)
            if !check.ok {
                let gLen: usize = HTTP2FrameEncoder.encodeGoaway(&txBuf, at: 0, lastStreamId: conn.lastPeerStreamId & 0x7FFF_FFFF, errorCode: check.errorCode)
                let _g: bool = try HTTP2Exchange.writeAll(serverStream, txBuf, at: 0, length: gLen)
                return false
            }
            if hdr.frameType == HTTP2FrameType.headers {
                return try HTTP2Exchange.handleRequestHeaders(serverStream, hdr, check, rxBuf, conn, responseBody: responseBody, &txBuf)
            }
            if !(try HTTP2Exchange.replyControlIfNeeded(serverStream, hdr, rxBuf, &txBuf)) {
                return false
            }
        }
        false
    }

    /// Serves one full RFC 9113 HTTP/2 connection exchange on `serverStream`.
    pub static fun serveSingleRequest(_ serverStream: TCPStream, responseBody: Span<u8>) throws(NetError) -> bool
    spec {
        effects io.net
    } {
        var txBuf = Span<u8>(capacity: 17_000)
        var rxBuf = Span<u8>(capacity: 16_400)
        try HTTP2Exchange.serveSingleRequestWithBuffers(serverStream, responseBody: responseBody, &txBuf, &rxBuf)
    }
}

serialized throws test "HTTP2Exchange runs full al RFC 9113 h2c client/server handshake + Huffman GET + 200 DATA over loopback TCP" {
    let listener: TCPListener = try TCPListener.bindLoopback(port: 0, backlog: 16)
    let client: TCPStream = try TCPStream.connectLoopback(port: listener.port())
    let server: TCPStream = try listener.acceptStream()

    var clientTx = Span<u8>(capacity: 1024)
    var pos: usize = HTTP2FrameEncoder.writeClientPreface(&clientTx)
    pos = pos +% HTTP2FrameEncoder.encodeSettings(&clientTx, at: pos, isAck: false, maxConcurrentStreams: 64, initialWindowSize: 65_535, maxFrameSize: 16_384)
    var pingPayload = Span<u8>(capacity: 8)
    for i in 0..8 {
        pingPayload[i] = (i +% 1) as u8
    }
    pos = pos +% HTTP2FrameEncoder.encodePing(&clientTx, at: pos, isAck: false, opaqueData: pingPayload, at: 0)
    var reqFrame = Span<u8>(capacity: 512)
    let reqLen: usize = HTTP2Exchange.encodeSimpleGetRequest(&reqFrame, streamId: 1, authority: "localhost")
    for i in 0..reqLen {
        clientTx[pos +% i] = reqFrame[i]
    }
    let sentOk: bool = try HTTP2Exchange.writeAll(client, clientTx, at: 0, length: pos +% reqLen)
    let servedOk: bool = try HTTP2Exchange.serveSingleRequest(server, responseBody: "hello-h2-al!")

    var rx = Span<u8>(capacity: 16_400)
    var gotSettings = false
    var gotSettingsAck = false
    var gotPingAck = false
    var gotHeaders200 = false
    var gotBody = false
    var dynTable = HPACKDynamicTable(capacity: 16, maximumBytes: 4096)
    var dynSizes = Span<u32>(capacity: 16)
    var dynMeta = Span<u32>(capacity: 64)
    var dynBytes = Span<u8>(capacity: 1024)
    var headerMeta = Span<u32>(capacity: 80)
    var arena = Span<u8>(capacity: 512)

    for _ in 0..5 {
        let n: usize = try HTTP2Exchange.readFrame(client, &rx, maxFrameSize: 16_384)
        if n < 9 {
            break
        }
        let hdr: HTTP2FrameHeader = HTTP2Codec.decodeHeader(rx, at: 0)
        if hdr.frameType == HTTP2FrameType.settings {
            if (hdr.flags & HTTP2Flags.ack) != 0 {
                gotSettingsAck = true
            }
            else {
                gotSettings = true
            }
        } else if hdr.frameType == HTTP2FrameType.ping && (hdr.flags & HTTP2Flags.ack) != 0 {
            gotPingAck = rx[9] == 1 && rx[16] == 8
        } else if hdr.frameType == HTTP2FrameType.headers && hdr.streamIdentifier == 1 {
            var hBuf = Span<u8>(capacity: 256)
            for k in 0..(hdr.length as usize) {
                hBuf[k] = rx[9 +% k]
            }
            let cLim = HPACKDecodeLimits(wireLength: hdr.length as usize, protocolMaxTableSize: 4096, maxHeaderListSize: 8192, dynByteCursorIn: 0)
            let dec: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(hBuf, cLim, &dynTable, &dynSizes, &dynMeta, &dynBytes, &headerMeta, &arena)
            let vOff = headerMeta[2] as usize
            gotHeaders200 = dec.ok && dec.headerCount == 2 && headerMeta[3] == 3
                && arena[vOff] == '2' && arena[vOff + 1] == '0' && arena[vOff + 2] == '0'
        } else if hdr.frameType == HTTP2FrameType.data && hdr.streamIdentifier == 1 {
            gotBody = hdr.length == 12 && (hdr.flags & HTTP2Flags.endStream) != 0 && rx[9] == 'h' && rx[20] == '!'
        }
    }
    expect(sentOk)
    expect(servedOk)
    expect(gotSettings)
    expect(gotSettingsAck)
    expect(gotPingAck)
    expect(gotHeaders200)
    expect(gotBody)
}
