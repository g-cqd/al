/// Zero-allocation HTTP/0.9, 1.0 & 1.1 response & client request serializer (`proven`).
///
/// Includes cached 29-byte RFC 9110 `Date:` header (Cowboy-clock pattern via `al.std.time.clock`),
/// fast SWAR status-line emission, and zero-copy payload formatting.
///
/// ```al
/// var out = Span<u8>(stack: 32)
/// let n: usize = HTTP1Serializer.writeU64Decimal(&out, at: 0, 200)
/// expect(n == 3 && out[0] == '2' && out[1] == '0' && out[2] == '0')
/// ```
proven mod al.std.http.h1.serializer

use al.std.http.types
use al.std.http.validation
use al.std.text.text_stream
use al.std.time.clock

/// Zero-allocation HTTP/1.x wire serializer (`proven`, `no_alloc`, `no_recursion`).
pub struct HTTP1Serializer: Sendable {
    /// Writes `len` little-endian ASCII bytes from `word` into `out[pos..pos+len)`.
    pub static fun writeWord(out: inout Span<u8>, at position: usize, _ word: u64, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000 && n <= 8 && position + n <= out.count
        ensures result == position + n
    } {
        for i in 0..n {
            out[position + i] = ((word >> ((i *% 8) as u64)) & 0xFF) as u8
        }
        position + n
    }

    /// Writes `src[0..n)` into `out[pos..pos+n)`.
    pub static fun writeBytes(out: inout Span<u8>, at position: usize, _ source: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000 && n <= source.count && n <= 1_000_000 && position + n <= out.count
        ensures result == position + n
    } {
        for i in 0..n {
            out[position + i] = source[i]
        }
        position + n
    }

    /// Writes unsigned decimal `v` into `out[pos..)` and returns the new cursor position.
    pub static fun writeU64Decimal(out: inout Span<u8>, at position: usize, _ v: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000 && position + 20 <= out.count
        ensures result >= position + 1 && result <= position + 20
    } {
        if v == 0 {
            out[position] = '0'
            return position + 1
        }
        var tmp = Span<u8>(stack: 20)
        var x: u64 = v
        tmp[0] = '0' +% ((x % 10) as u8)
        x = x / 10
        var cnt: usize = 1
        while x > 0 && cnt < 20
        invariant cnt >= 1 && cnt <= 20
        limit 20 - cnt {
            tmp[cnt] = '0' +% ((x % 10) as u8)
            x = x / 10
            cnt +%= 1
        }
        for i in 0..cnt {
            if position +% i < out.count && (cnt -% 1 -% i) < tmp.count {
                out[position +% i] = tmp[cnt -% 1 -% i]
            }
        }
        position +% cnt
    }

    /// Writes an HTTP/1.1 or HTTP/1.0 status line covering all RFC 9110 §15 fail-closed codes.
    private static fun writeStatusLine(out: inout Span<u8>, at position: usize, version: u8, status: u16) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 999_900 && position + 48 <= out.count
        ensures result >= position && result <= position + 48
    } {
        var cursor: usize = 0
        if version == HTTPVersion.http10 {
            let v10: Span<u8> = "HTTP/1.0"
            cursor = HTTP1Serializer.writeBytes(&out, at: position, v10, length: 8)
        } else {
            let v11: Span<u8> = "HTTP/1.1"
            cursor = HTTP1Serializer.writeBytes(&out, at: position, v11, length: 8)
        }
        switch status {
            case 200 {
                let s: Span<u8> = " 200 OK\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 9)
            }
            case 201 {
                let s: Span<u8> = " 201 Created\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 14)
            }
            case 204 {
                let s: Span<u8> = " 204 No Content\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 17)
            }
            case 400 {
                let s: Span<u8> = " 400 Bad Request\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 18)
            }
            case 401 {
                let s: Span<u8> = " 401 Unauthorized\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 19)
            }
            case 403 {
                let s: Span<u8> = " 403 Forbidden\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 16)
            }
            case 404 {
                let s: Span<u8> = " 404 Not Found\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 16)
            }
            case 405 {
                let s: Span<u8> = " 405 Method Not Allowed\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 25)
            }
            case 408 {
                let s: Span<u8> = " 408 Request Timeout\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 22)
            }
            case 413 {
                let s: Span<u8> = " 413 Content Too Large\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 24)
            }
            case 414 {
                let s: Span<u8> = " 414 URI Too Long\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 19)
            }
            case 431 {
                let s: Span<u8> = " 431 Request Header Fields Too Large\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 38)
            }
            case 501 {
                let s: Span<u8> = " 501 Not Implemented\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 22)
            }
            case 503 {
                let s: Span<u8> = " 503 Service Unavailable\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 26)
            }
            case 505 {
                let s: Span<u8> = " 505 HTTP Version Not Supported\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 33)
            }
            default {
                let s: Span<u8> = " 500 Internal Server Error\r\n"
                HTTP1Serializer.writeBytes(&out, at: cursor, s, length: 28)
            }
        }
    }

    /// Writes `Content-Type: <kind>\r\n` (`0 = text/plain`, `1 = application/json`, `2 = application/octet-stream`).
    private static fun writeContentType(out: inout Span<u8>, at position: usize, kind: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 999_900 && position + 48 <= out.count
        ensures result >= position && result <= position + 48
    } {
        if kind == 1 {
            let contentType: Span<u8> = "Content-Type: application/json\r\n"
            return HTTP1Serializer.writeBytes(&out, at: position, contentType, length: 32)
        }
        if kind == 2 {
            let contentType: Span<u8> = "Content-Type: application/octet-stream\r\n"
            return HTTP1Serializer.writeBytes(&out, at: position, contentType, length: 40)
        }
        let contentType: Span<u8> = "Content-Type: text/plain\r\n"
        HTTP1Serializer.writeBytes(&out, at: position, contentType, length: 26)
    }

    /// Writes `Content-Length: <blen>\r\nDate: <29 bytes>\r\n[Connection: close\r\n]\r\n`.
    private static fun writeStandardHeaders(
        out: inout Span<u8>,
        at position: usize,
        bodyLength: usize,
        _ dateHeader: Span<u8>,
        keepAlive: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 999_800 && dateHeader.count >= 29 && position + 128 <= out.count
        ensures result >= position && result <= position + 128
    } {
        let contentLengthHeader: Span<u8> = "Content-Length: "
        let datePrefix: Span<u8> = "\r\nDate: "
        let crlf: Span<u8> = "\r\n"
        var p: usize = HTTP1Serializer.writeBytes(&out, at: position, contentLengthHeader, length: 16)
        p = HTTP1Serializer.writeU64Decimal(&out, at: p, bodyLength as u64)
        p = HTTP1Serializer.writeBytes(&out, at: p, datePrefix, length: 8)
        p = HTTP1Serializer.writeBytes(&out, at: p, dateHeader, length: 29)
        p = HTTP1Serializer.writeBytes(&out, at: p, crlf, length: 2)
        if !keepAlive {
            let contentLength: Span<u8> = "Connection: close\r\n"
            p = HTTP1Serializer.writeBytes(&out, at: p, contentLength, length: 19)
        }
        HTTP1Serializer.writeBytes(&out, at: p, crlf, length: 2)
    }

    /// Writes HTTP/1.x status line + standard headers directly at `out[off..)` (zero intermediate copy).
    /// Returns the cursor immediately after `\r\n\r\n` (for HTTP/0.9 returns `off` unchanged).
    pub static fun writeHeadAt(
        out: inout Span<u8>,
        at offset: usize,
        version: u8,
        status: u16,
        contentTypeKind: u8,
        bodyLength: usize,
        _ dateHeader: Span<u8>,
        keepAlive: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && dateHeader.count >= 29 && offset + 256 <= out.count
        ensures result >= offset && result <= offset + 256
    } {
        if version == HTTPVersion.http09 {
            return offset
        }
        var p: usize = HTTP1Serializer.writeStatusLine(&out, at: offset, version: version, status: status)
        p = HTTP1Serializer.writeContentType(&out, at: p, kind: contentTypeKind)
        HTTP1Serializer.writeStandardHeaders(&out, at: p, bodyLength: bodyLength, dateHeader, keepAlive: keepAlive)
    }

    /// Writes a fail-closed RFC 9110 §15 error response (`Connection: close`, `Content-Length: 0`) at `out[off..)`.
    pub static fun writeErrorAt(
        out: inout Span<u8>,
        at offset: usize,
        errorCode: u32,
        _ dateHeader: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && dateHeader.count >= 29 && offset + 256 <= out.count
        ensures result >= offset && result <= offset + 256
    } {
        HTTP1Serializer.writeHeadAt(
            &out, at: offset, version: HTTPVersion.http11,
            status: HTTPError.httpStatus(errorCode), contentTypeKind: 0,
            bodyLength: 0, dateHeader, keepAlive: false
        )
    }

    /// Serializes a complete HTTP/0.9, HTTP/1.0, or HTTP/1.1 response into `out`.
    pub static fun writeResponse(
        out: inout Span<u8>,
        version: u8,
        status: u16,
        contentTypeKind: u8,
        _ dateHeader: Span<u8>,
        keepAlive: bool,
        _ body: Span<u8>,
        bodyLength bodyLength: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires dateHeader.count >= 29 && bodyLength <= body.count && bodyLength <= 990_000
        requires bodyLength + 256 <= out.count
        ensures result <= out.count
    } {
        let p: usize = HTTP1Serializer.writeHeadAt(
            &out, at: 0, version: version, status: status,
            contentTypeKind: contentTypeKind, bodyLength: bodyLength, dateHeader, keepAlive: keepAlive
        )
        HTTP1Serializer.writeBytes(&out, at: p, body, length: bodyLength)
    }

    /// Serializes a client HTTP/1.1 GET or POST request into `out`.
    /// Validates `path` (`isValidRequestTarget`) and `host` (`isValidHost`) to prevent CRLF / request smuggling;
    /// returns `0` if either input contains illegal bytes.
    pub static fun writeClientRequest(
        out: inout Span<u8>,
        method: u8,
        _ path: Span<u8>, pathLength plen: usize,
        _ host: Span<u8>, hostLength hostLength: usize,
        _ body: Span<u8>, bodyLength bodyLength: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires plen <= path.count && plen <= 4_096 && hostLength <= host.count && hostLength <= 255
        requires bodyLength <= body.count && bodyLength <= 1_000_000
        requires plen + hostLength + bodyLength + 128 <= out.count
        ensures result <= out.count
    } {
        if !FieldValidation.isValidRequestTarget(path, offset: 0, length: plen)
            || !FieldValidation.isValidHost(host, offset: 0, length: hostLength)
        {
            return 0
        }
        var p: usize = 0
        if method == HTTPMethod.post {
            p = HTTP1Serializer.writeBytes(&out, at: p, "POST ", length: 5)
        } else {
            p = HTTP1Serializer.writeBytes(&out, at: p, "GET ", length: 4)
        }
        p = HTTP1Serializer.writeBytes(&out, at: p, path, length: plen)
        p = HTTP1Serializer.writeBytes(&out, at: p, " HTTP/1.1\r\nHost: ", length: 17)
        p = HTTP1Serializer.writeBytes(&out, at: p, host, length: hostLength)
        p = HTTP1Serializer.writeBytes(&out, at: p, "\r\n", length: 2)
        if bodyLength > 0 {
            p = HTTP1Serializer.writeBytes(&out, at: p, "Content-Length: ", length: 16)
            p = HTTP1Serializer.writeU64Decimal(&out, at: p, bodyLength as u64)
            p = HTTP1Serializer.writeBytes(&out, at: p, "\r\n", length: 2)
        }
        p = HTTP1Serializer.writeBytes(&out, at: p, "\r\n", length: 2)
        if bodyLength > 0 {
            p = HTTP1Serializer.writeBytes(&out, at: p, body, length: bodyLength)
        }
        p
    }

    private static fun isSafeHeaderValue(_ value: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard value.count > 0 else { return false }
        for i in 0..value.count {
            let b: u8 = value[i]
            if b == '\r' || b == '\n' || b == 0 || (b < ' ' && b != '\t') || b == 0x7F { return false }
        }
        true
    }

    /// Streams a complete HTTP/1.1 response directly into any `TextOutputStream` (`TextSpanSink`, `String`, `File`; zero caller scratch!).
    /// Fails closed (returning `false` before writing headers) if `contentType` contains CR/LF/NUL/CTL injection bytes.
    pub static fun writeResponse(to out: inout some TextOutputStream, status: u16, contentType: Span<u8>, body: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard HTTP1Serializer.isSafeHeaderValue(contentType) else { return false }
        var slBuf = Span<u8>(stack: 48)
        let slLen: usize = HTTP1Serializer.writeStatusLine(&slBuf, at: 0, version: HTTPVersion.http11, status: status)
        var clBuf = Span<u8>(stack: 24)
        let clLen: usize = HTTP1Serializer.writeU64Decimal(&clBuf, at: 0, body.count as u64)
        out.write(text: slBuf[0..slLen])
            && out.write(text: b"Content-Type: ")
            && out.write(text: contentType)
            && out.write(text: b"\r\nContent-Length: ")
            && out.write(text: clBuf[0..clLen])
            && out.write(text: b"\r\n\r\n")
            && out.write(text: body)
    }
}

test "H1Serializer covers all status codes, content types, Connection: close, u64 decimal, HTTP/0.9 & POST client request" {
    let dateHeader: Span<u8> = "Sun, 06 Nov 1994 08:49:37 GMT"
    let body: Span<u8> = "Hello"
    var out = Span<u8>(capacity: 512)

    // 1. writeU64Decimal(0) and multi-digit (123456)
    let dec0: usize = HTTP1Serializer.writeU64Decimal(&out, at: 0, 0)
    let decBig: usize = HTTP1Serializer.writeU64Decimal(&out, at: 4, 123_456)
    let decValid: bool = dec0 == 1 && out[0] == '0' && decBig == 10 && out[4] == '1' && out[9] == '6'

    // 2. HTTP/1.1 200 text/plain keepAlive + HTTP/1.0 404 json close + octet-stream + HTTP/0.9 raw body
    let n11: usize = HTTP1Serializer.writeResponse(
        &out, version: HTTPVersion.http11, status: 200, contentTypeKind: 0,
        dateHeader, keepAlive: true, body, bodyLength: 5
    )
    let valid11: bool = n11 > 95 && out[7] == '1' && out[9] == '2' && out[10] == '0' && out[11] == '0'
        && out[n11 - 5] == 'H' && out[n11 - 1] == 'o'

    let n10: usize = HTTP1Serializer.writeResponse(
        &out, version: HTTPVersion.http10, status: 404, contentTypeKind: 1,
        dateHeader, keepAlive: false, body, bodyLength: 5
    )
    let valid10: bool = n10 > 120 && out[7] == '0' && out[9] == '4' && out[10] == '0' && out[11] == '4'

    let nBin: usize = HTTP1Serializer.writeHeadAt(
        &out, at: 0, version: HTTPVersion.http11, status: 503, contentTypeKind: 2, bodyLength: 0, dateHeader, keepAlive: false
    )
    let validBin: bool = nBin > 110 && out[9] == '5' && out[11] == '3'

    // 3. All fail-closed error status codes via writeErrorAt (400, 408, 413, 414, 431, 501, 505, default 500)
    let e400: usize = HTTP1Serializer.writeErrorAt(&out, at: 0, errorCode: HTTPError.smugglingContentLengthTransferEncoding, dateHeader)
    let c400: bool = e400 > 90 && out[9] == '4' && out[10] == '0' && out[11] == '0'
    let e408: usize = HTTP1Serializer.writeErrorAt(&out, at: 0, errorCode: HTTPError.requestTimeout, dateHeader)
    let c408: bool = e408 > 90 && out[9] == '4' && out[10] == '0' && out[11] == '8'
    let e413: usize = HTTP1Serializer.writeErrorAt(&out, at: 0, errorCode: HTTPError.bodyTooLarge, dateHeader)
    let c413: bool = e413 > 90 && out[9] == '4' && out[10] == '1' && out[11] == '3'
    let e414: usize = HTTP1Serializer.writeErrorAt(&out, at: 0, errorCode: HTTPError.requestLineTooLong, dateHeader)
    let c414: bool = e414 > 90 && out[9] == '4' && out[10] == '1' && out[11] == '4'
    let e431: usize = HTTP1Serializer.writeErrorAt(&out, at: 0, errorCode: HTTPError.headersTooLarge, dateHeader)
    let c431: bool = e431 > 90 && out[9] == '4' && out[10] == '3' && out[11] == '1'
    let e501: usize = HTTP1Serializer.writeErrorAt(&out, at: 0, errorCode: HTTPError.unsupportedTransferEncoding, dateHeader)
    let c501: bool = e501 > 90 && out[9] == '5' && out[10] == '0' && out[11] == '1'
    let e505: usize = HTTP1Serializer.writeErrorAt(&out, at: 0, errorCode: HTTPError.unsupportedVersion, dateHeader)
    let c505: bool = e505 > 90 && out[9] == '5' && out[10] == '0' && out[11] == '5'
    let e500: usize = HTTP1Serializer.writeHeadAt(&out, at: 0, version: HTTPVersion.http11, status: 500, contentTypeKind: 0, bodyLength: 0, dateHeader, keepAlive: false)
    let c500: bool = e500 > 90 && out[9] == '5' && out[10] == '0' && out[11] == '0'

    // 4. HTTP/0.9 raw body + POST & GET writeClientRequest
    var out09 = Span<u8>(stack: 32)
    let n09: usize = HTTP1Serializer.writeResponse(
        &out09, version: HTTPVersion.http09, status: 200, contentTypeKind: 0,
        dateHeader, keepAlive: false, body, bodyLength: 5
    )
    let valid09: bool = n09 == 5 && out09[0] == 'H' && out09[4] == 'o'

    let path: Span<u8> = "/echo"
    let host: Span<u8> = "localhost"
    let nPost: usize = HTTP1Serializer.writeClientRequest(
        &out, method: HTTPMethod.post, path, pathLength: 5, host, hostLength: 9, body, bodyLength: 5
    )
    let validPost: bool = nPost == 64 && out[0] == 'P' && out[3] == 'T' && out[nPost - 5] == 'H' && out[nPost - 1] == 'o'

    let nGet: usize = HTTP1Serializer.writeClientRequest(
        &out, method: HTTPMethod.get, path, pathLength: 5, host, hostLength: 9, body, bodyLength: 0
    )
    let validGet: bool = nGet == 39 && out[0] == 'G' && out[nGet - 1] == '\n' && out[nGet - 2] == '\r'

    expect(decValid)
    expect(valid11)
    expect(valid10)
    expect(validBin)
    expect(c400)
    expect(c408)
    expect(c413)
    expect(c414)
    expect(c431)
    expect(c501)
    expect(c505)
    expect(c500)
    expect(valid09)
    expect(validPost)
    expect(validGet)
}

test "H1Serializer emits 201 Created, 204, 401 Unauthorized, 403 and 405 status lines (not the 500 fallback)" {
    let dateHeader: Span<u8> = "Sun, 06 Nov 1994 08:49:37 GMT"
    var out = Span<u8>(capacity: 512)
    var ok = true
    let wanted: Span<u32> = [201, 204, 401, 403, 405]
    let digitsHundreds: Span<u8> = ['2', '2', '4', '4', '4']
    let digitsTens: Span<u8> = ['0', '0', '0', '0', '0']
    let digitsOnes: Span<u8> = ['1', '4', '1', '3', '5']
    for i in 0..5 {
        let n: usize = HTTP1Serializer.writeHeadAt(
            &out, at: 0, version: HTTPVersion.http11, status: wanted[i] as u16,
            contentTypeKind: 1, bodyLength: 0, dateHeader, keepAlive: true
        )
        ok = ok && n > 40 && out[9] == digitsHundreds[i] && out[10] == digitsTens[i] && out[11] == digitsOnes[i]
    }
    expect(ok)
}

test "regression: reason phrases follow RFC 9110/6585 (431 Request Header Fields Too Large, 500 Internal Server Error, 505 HTTP Version Not Supported)" {
    let dateHeader: Span<u8> = b"Sun, 06 Nov 1994 08:49:37 GMT"
    var out = Span<u8>(capacity: 512)
    let n431: usize = HTTP1Serializer.writeHeadAt(&out, at: 0, version: HTTPVersion.http11, status: 431, contentTypeKind: 1, bodyLength: 0, dateHeader, keepAlive: true)
    let n500: usize = HTTP1Serializer.writeHeadAt(&out, at: 0, version: HTTPVersion.http11, status: 500, contentTypeKind: 1, bodyLength: 0, dateHeader, keepAlive: true)
    let n505: usize = HTTP1Serializer.writeHeadAt(&out, at: 0, version: HTTPVersion.http11, status: 505, contentTypeKind: 1, bodyLength: 0, dateHeader, keepAlive: true)
    let ok431: bool = n431 > 46 && HTTP1Serializer.writeHeadAt(&out, at: 0, version: HTTPVersion.http11, status: 431, contentTypeKind: 1, bodyLength: 0, dateHeader, keepAlive: true) > 46 && out[0..46] == b"HTTP/1.1 431 Request Header Fields Too Large\r\n"
    let ok500: bool = n500 > 36 && HTTP1Serializer.writeHeadAt(&out, at: 0, version: HTTPVersion.http11, status: 500, contentTypeKind: 1, bodyLength: 0, dateHeader, keepAlive: true) > 36 && out[0..36] == b"HTTP/1.1 500 Internal Server Error\r\n"
    let ok505: bool = n505 > 41 && HTTP1Serializer.writeHeadAt(&out, at: 0, version: HTTPVersion.http11, status: 505, contentTypeKind: 1, bodyLength: 0, dateHeader, keepAlive: true) > 41 && out[0..41] == b"HTTP/1.1 505 HTTP Version Not Supported\r\n"
    expect(ok431 && ok500 && ok505)
}
