/// Zero-copy HTTP/0.9, 1.0 & 1.1 parity route responder (`proven`, modern `al` `Span<u8>` literals).
///
/// Uses zero-copy `.rodata` `Span<u8>` string literal templates (`al` `941d23d`) to emit `/plaintext`,
/// `/json`, and `/payload` HTTP/1.1 keep-alive responses in 3 contiguous copies with zero decimal
/// formatting, zero intermediate buffers, and full RFC 9112 §6.3 `HEAD` (0-body) conformance.
///
/// ```al
/// let req: Span<u8> = "Ada"
/// let date: Span<u8> = "Thu, 01 Jan 1970 00:00:00 GMT"
/// let info: Span<u64> = [1, 0, 0, HTTPVersion.http11 as u64, 0, 1]
/// var tx = Span<u8>(stack: 256)
/// let n: usize = ParityResponder.writeGetAt(req, info, date, &tx, at: 0)
/// expect(n > 60 && tx[9] == '2' && tx[11] == '0')
/// ```
proven mod al.std.http.server.responder

use al.std.http.h1.serializer
use al.std.http.types
use al.std.text.string
use al.std.text.text_stream

/// Zero-allocation HTTP response metadata summary (`TextOutputStreamable`, `Equatable`, `Sendable`).
pub struct ResponseSummary: Equatable, TextOutputStreamable, Sendable {
    /// HTTP status code (`200`, `404`, etc.).
    pub let status: u16
    /// Total wire bytes emitted for this response.
    pub let bytesWritten: usize
    /// `true` when persistent keep-alive connection remains open.
    pub let keepAlive: bool
    /// `true` when body was omitted (`HEAD` request).
    pub let omitBody: bool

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
        var p: usize = ResponseSummary.appendLit(label, &dst, at: pos)
        if p > dst.count { return dst.count +% 1 }
        var nb = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(val, into: &nb)
        ResponseSummary.appendLit(nb[0..n], &dst, at: p)
    }

    /// `TextOutputStreamable`: formats `"HTTPResponse(status=..., bytes=..., keepAlive=..., head=...)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 96)
        var p: usize = ResponseSummary.appendLabeledU64(b"HTTPResponse(status=", self.status as u64, &buf, at: 0)
        p = ResponseSummary.appendLabeledU64(b", bytes=", self.bytesWritten as u64, &buf, at: p)
        p = ResponseSummary.appendLit(self.keepAlive ? b", keepAlive=true" : b", keepAlive=false", &buf, at: p)
        p = ResponseSummary.appendLit(self.omitBody ? b", head=true)" : b", head=false)", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Formats this response summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Direct-into-TX parity route responder (`proven`, `no_alloc`, `no_recursion`).
pub struct ParityResponder: Sendable {
    /// Emits `prefix + date29 + suffix` directly into `tx[off..]` (single-pass hot path).
    private static fun emitTemplate(
        transmitBuffer: inout Span<u8>,
        at offset: usize,
        _ prefix: Span<u8>,
        _ dateHeader: Span<u8>,
        _ suffix: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 980_000 && prefix.count <= 128 && dateHeader.count >= 29 && suffix.count <= 128
        requires offset + prefix.count + 29 + suffix.count <= transmitBuffer.count
        ensures result == offset + prefix.count + 29 + suffix.count
    } {
        var p: usize = HTTP1Serializer.writeBytes(&transmitBuffer, at: offset, prefix, length: prefix.count)
        p = HTTP1Serializer.writeBytes(&transmitBuffer, at: p, dateHeader, length: 29)
        HTTP1Serializer.writeBytes(&transmitBuffer, at: p, suffix, length: suffix.count)
    }

    private static fun writeStaticBody(
        version: u8,
        omitBody: bool,
        keepAlive: bool,
        contentTypeKind: u8,
        _ fastPrefix: Span<u8>,
        _ fastSuffix: Span<u8>,
        _ body: Span<u8>,
        _ dateHeader: Span<u8>,
        transmitBuffer: inout Span<u8>,
        at transmitOffset: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires fastPrefix.count <= 128 && fastSuffix.count <= 128 && body.count <= 128
        requires dateHeader.count >= 29 && transmitOffset <= 980_000 && transmitOffset + 2_048 <= transmitBuffer.count
        ensures result >= transmitOffset && result <= transmitBuffer.count
    } {
        if version == HTTPVersion.http11 && keepAlive && !omitBody {
            return ParityResponder.emitTemplate(&transmitBuffer, at: transmitOffset, fastPrefix, dateHeader, fastSuffix)
        }
        let p: usize = HTTP1Serializer.writeHeadAt(
            &transmitBuffer, at: transmitOffset, version: version, status: 200,
            contentTypeKind: contentTypeKind, bodyLength: body.count, dateHeader, keepAlive: keepAlive
        )
        if omitBody {
            return p
        }
        HTTP1Serializer.writeBytes(&transmitBuffer, at: p, body, length: body.count)
    }

    private static fun writePayload(
        version: u8, omitBody: bool, keepAlive: bool,
        _ dateHeader: Span<u8>, transmitBuffer: inout Span<u8>, at transmitOffset: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires dateHeader.count >= 29 && transmitOffset <= 980_000 && transmitOffset + 2_048 <= transmitBuffer.count
        ensures result >= transmitOffset && result <= transmitBuffer.count
    } {
        var cursor: usize = 0
        if version == HTTPVersion.http11 && keepAlive {
            let pre: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: 1024\r\nDate: "
            let crlfcrlf: Span<u8> = "\r\n\r\n"
            cursor = ParityResponder.emitTemplate(&transmitBuffer, at: transmitOffset, pre, dateHeader, crlfcrlf)
        } else {
            cursor = HTTP1Serializer.writeHeadAt(
                &transmitBuffer, at: transmitOffset, version: version, status: 200,
                contentTypeKind: 2, bodyLength: 1_024, dateHeader, keepAlive: keepAlive
            )
        }
        if omitBody {
            return cursor
        }
        for i in 0..1_024 {
            transmitBuffer[cursor + i] = 'a'
        }
        cursor + 1_024
    }

    private static fun writeHelloBody(_ receiveBuffer: Span<u8>, parameterOffset: usize, parameterLength: usize, transmitBuffer: inout Span<u8>, at offset: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires parameterOffset <= 990_000 && parameterLength <= 1_000 && parameterOffset + parameterLength <= receiveBuffer.count
        requires offset <= 990_000 && offset + parameterLength + 8 <= transmitBuffer.count
        ensures result == offset + parameterLength + 8
    } {
        let greeting: Span<u8> = "Hello, "
        let p0: usize = HTTP1Serializer.writeBytes(&transmitBuffer, at: offset, greeting, length: 7)
        for i in 0..parameterLength {
            transmitBuffer[p0 + i] = receiveBuffer[parameterOffset + i]
        }
        transmitBuffer[p0 + parameterLength] = '!'
        offset + parameterLength + 8
    }

    /// Writes a zero-copy GET/HEAD route response at `tx[tx_off..]`.
    /// `info`: `[route_id, param_off, param_len, version, omit_body_01, keep_alive_01]`.
    pub static fun writeGetAt(
        _ receiveBuffer: Span<u8>,
        _ info: Span<u64>,
        _ dateHeader: Span<u8>,
        transmitBuffer: inout Span<u8>,
        at transmitOffset: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires info.count >= 6 && dateHeader.count >= 29 && transmitOffset <= 980_000 && transmitOffset + 2_048 <= transmitBuffer.count
        ensures result >= transmitOffset && result <= transmitBuffer.count
    } {
        let routeIdentifier = info[0] as u32
        let parameterOffset = info[1] as usize
        let parameterLength = info[2] as usize
        let version = info[3] as u8
        let omitBody: bool = info[4] != 0
        let keepAlive: bool = info[5] != 0
        switch routeIdentifier {
            case 1 {
                let pre: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nContent-Length: 13\r\nDate: "
                let suf: Span<u8> = "\r\n\r\nHello, World!"
                let body: Span<u8> = "Hello, World!"
                return ParityResponder.writeStaticBody(
                    version: version, omitBody: omitBody, keepAlive: keepAlive,
                    contentTypeKind: 0, pre, suf, body, dateHeader, &transmitBuffer, at: transmitOffset
                )
            }
            case 2 {
                let pre: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 27\r\nDate: "
                let suf: Span<u8> = "\r\n\r\n{\"message\":\"Hello, World!\"}"
                let body: Span<u8> = "{\"message\":\"Hello, World!\"}"
                return ParityResponder.writeStaticBody(
                    version: version, omitBody: omitBody, keepAlive: keepAlive,
                    contentTypeKind: 1, pre, suf, body, dateHeader, &transmitBuffer, at: transmitOffset
                )
            }
            case 3 {
                return ParityResponder.writePayload(
                    version: version, omitBody: omitBody, keepAlive: keepAlive, dateHeader, &transmitBuffer, at: transmitOffset
                )
            }
            case 4 {
                let capped: usize = parameterLength <= 1_000 ? parameterLength : 1_000
                if parameterOffset <= 990_000 && parameterOffset + capped <= receiveBuffer.count {
                    let p: usize = HTTP1Serializer.writeHeadAt(
                        &transmitBuffer, at: transmitOffset, version: version, status: 200,
                        contentTypeKind: 0, bodyLength: capped + 8, dateHeader, keepAlive: keepAlive
                    )
                    return omitBody ? p : ParityResponder.writeHelloBody(receiveBuffer, parameterOffset: parameterOffset, parameterLength: capped, &transmitBuffer, at: p)
                }
                return HTTP1Serializer.writeHeadAt(
                    &transmitBuffer, at: transmitOffset, version: version, status: 404,
                    contentTypeKind: 0, bodyLength: 0, dateHeader, keepAlive: keepAlive
                )
            }
            default {
                let p: usize = HTTP1Serializer.writeHeadAt(
                    &transmitBuffer, at: transmitOffset, version: version, status: 404,
                    contentTypeKind: 0, bodyLength: 9, dateHeader, keepAlive: keepAlive
                )
                if omitBody {
                    return p
                }
                let nf: Span<u8> = "Not Found"
                return HTTP1Serializer.writeBytes(&transmitBuffer, at: p, nf, length: 9)
            }
        }
    }

    /// Writes `POST /echo` response for `body[b_off..b_off+b_len)` directly at `tx[tx_off..]`.
    pub static fun writeEchoAt(
        _ body: Span<u8>,
        bodyOffset: usize,
        bodyLength: usize,
        version: u8,
        keepAlive: bool,
        _ dateHeader: Span<u8>,
        transmitBuffer: inout Span<u8>,
        at transmitOffset: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires bodyOffset <= 990_000 && bodyLength <= 4_096 && bodyOffset + bodyLength <= body.count
        requires dateHeader.count >= 29 && transmitOffset <= 980_000 && transmitOffset + 256 + bodyLength <= transmitBuffer.count
        ensures result >= transmitOffset && result <= transmitBuffer.count
    } {
        let p: usize = HTTP1Serializer.writeHeadAt(
            &transmitBuffer, at: transmitOffset, version: version, status: 200,
            contentTypeKind: 2, bodyLength: bodyLength, dateHeader, keepAlive: keepAlive
        )
        for i in 0..bodyLength {
            transmitBuffer[p + i] = body[bodyOffset + i]
        }
        p + bodyLength
    }

    /// Streams a zero-alloc GET/HEAD parity response directly into any `TextOutputStream` (`TextSpanSink`, `String`, `File`).
    pub static fun writeGet(
        to out: inout some TextOutputStream,
        _ receiveBuffer: Span<u8>,
        _ info: Span<u64>,
        _ dateHeader: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires info.count >= 6 && dateHeader.count >= 29 } {
        var tx = Span<u8>(stack: 2048)
        let n: usize = ParityResponder.writeGetAt(receiveBuffer, info, dateHeader, &tx, at: 0)
        n <= tx.count && out.write(text: tx[0..n])
    }

    /// Streams a `POST /echo` response directly into any `TextOutputStream` (`0` heap allocs for `body.count <= 1536`).
    pub static fun writeEcho(
        to out: inout some TextOutputStream,
        _ body: Span<u8>,
        version: u8,
        keepAlive: bool,
        _ dateHeader: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires body.count <= 1536 && dateHeader.count >= 29 } {
        var tx = Span<u8>(stack: 2048)
        let n: usize = ParityResponder.writeEchoAt(body, bodyOffset: 0, bodyLength: body.count, version: version, keepAlive: keepAlive, dateHeader, &tx, at: 0)
        n <= tx.count && out.write(text: tx[0..n])
    }
}

test "ParityResponder covers plaintext, json, payload, hello, 404, HEAD, HTTP/1.0, close & echo" {
    let dateHeader: Span<u8> = "Sun, 06 Nov 1994 08:49:37 GMT"
    let requestBytes: Span<u8> = "Ada"
    var transmitBuffer = Span<u8>(capacity: 4_096)

    // 1. /plaintext fast template (HTTP/1.1 keep-alive) vs HTTP/1.0 close vs HEAD omitBody
    let infoPlainFast: Span<u64> = [1, 0, 0, HTTPVersion.http11 as u64, 0, 1]
    let nPlainFast: usize = ParityResponder.writeGetAt(requestBytes, infoPlainFast, dateHeader, &transmitBuffer, at: 0)
    let plainFastValid: bool = nPlainFast == 115 && transmitBuffer[0] == 'H' && transmitBuffer[69] == 'S'
        && transmitBuffer[102] == 'H' && transmitBuffer[114] == '!'

    let infoPlain10: Span<u64> = [1, 0, 0, HTTPVersion.http10 as u64, 0, 0]
    let nPlain10: usize = ParityResponder.writeGetAt(requestBytes, infoPlain10, dateHeader, &transmitBuffer, at: 10)
    let plain10Valid: bool = nPlain10 > 130 && transmitBuffer[17] == '0' && transmitBuffer[nPlain10 - 1] == '!'

    let infoPlainHead: Span<u64> = [1, 0, 0, HTTPVersion.http11 as u64, 1, 1]
    let nPlainHead: usize = ParityResponder.writeGetAt(requestBytes, infoPlainHead, dateHeader, &transmitBuffer, at: 0)
    let plainHeadValid: bool = nPlainHead == 102 && transmitBuffer[101] == '\n' && transmitBuffer[100] == '\r'

    // 2. /json fast template + HEAD
    let infoJSON: Span<u64> = [2, 0, 0, HTTPVersion.http11 as u64, 0, 1]
    let nJSON: usize = ParityResponder.writeGetAt(requestBytes, infoJSON, dateHeader, &transmitBuffer, at: 0)
    let jsonValid: bool = nJSON == 135 && transmitBuffer[108] == '{' && transmitBuffer[134] == '}'

    // 3. /payload (1024 'a' bytes) fast + non-keepAlive + HEAD
    let infoPayload: Span<u64> = [3, 0, 0, HTTPVersion.http11 as u64, 0, 1]
    let nPayload: usize = ParityResponder.writeGetAt(requestBytes, infoPayload, dateHeader, &transmitBuffer, at: 0)
    let payloadValid: bool = nPayload == 1_142 && transmitBuffer[118] == 'a' && transmitBuffer[1_141] == 'a'

    let infoPayloadClose: Span<u64> = [3, 0, 0, HTTPVersion.http10 as u64, 1, 0]
    let nPayloadHead: usize = ParityResponder.writeGetAt(requestBytes, infoPayloadClose, dateHeader, &transmitBuffer, at: 0)
    let payloadHeadValid: bool = nPayloadHead > 100 && nPayloadHead < 180

    // 4. /hello/Ada (valid param, HEAD, and out-of-bounds param -> 404)
    let infoHello: Span<u64> = [4, 0, 3, HTTPVersion.http11 as u64, 0, 1]
    let nHello: usize = ParityResponder.writeGetAt(requestBytes, infoHello, dateHeader, &transmitBuffer, at: 0)
    let helloValid: bool = nHello > 100 && transmitBuffer[nHello - 11] == 'H' && transmitBuffer[nHello - 4] == 'A'
        && transmitBuffer[nHello - 1] == '!'

    let infoHelloBad: Span<u64> = [4, 50, 3, HTTPVersion.http11 as u64, 0, 1]
    let nHelloBad: usize = ParityResponder.writeGetAt(requestBytes, infoHelloBad, dateHeader, &transmitBuffer, at: 0)
    let helloBadValid: bool = nHelloBad > 60 && transmitBuffer[9] == '4' && transmitBuffer[11] == '4'

    // 5. 404 Not Found (with body & HEAD) + POST /echo
    let info404: Span<u64> = [0, 0, 0, HTTPVersion.http11 as u64, 0, 1]
    let n404: usize = ParityResponder.writeGetAt(requestBytes, info404, dateHeader, &transmitBuffer, at: 0)
    let notFoundValid: bool = n404 > 80 && transmitBuffer[9] == '4' && transmitBuffer[n404 - 9] == 'N' && transmitBuffer[n404 - 1] == 'd'

    let info404Head: Span<u64> = [0, 0, 0, HTTPVersion.http11 as u64, 1, 1]
    let n404Head: usize = ParityResponder.writeGetAt(requestBytes, info404Head, dateHeader, &transmitBuffer, at: 0)
    let notFoundHeadValid: bool = n404Head + 9 == n404

    let nEcho: usize = ParityResponder.writeEchoAt(
        requestBytes, bodyOffset: 0, bodyLength: 3, version: HTTPVersion.http11, keepAlive: false, dateHeader, &transmitBuffer, at: 0
    )
    let echoValid: bool = nEcho > 100 && transmitBuffer[nEcho - 3] == 65 && transmitBuffer[nEcho - 2] == 100 && transmitBuffer[nEcho - 1] == 97

    expect(plainFastValid)
    expect(plain10Valid)
    expect(plainHeadValid)
    expect(jsonValid)
    expect(payloadValid)
    expect(payloadHeadValid)
    expect(helloValid)
    expect(helloBadValid)
    expect(notFoundValid)
    expect(notFoundHeadValid)
    expect(echoValid)
}
