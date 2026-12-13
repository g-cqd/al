/// Zero-allocation HTTP/0.9, 1.0 & 1.1 response & client request serializer (`proven`).
///
/// Includes cached 29-byte RFC 9110 `Date:` header (Cowboy-clock pattern via `al.std.time.clock`),
/// fast SWAR status-line emission, and zero-copy payload formatting.
proven mod al.std.http.h1.serializer

use al.std.time.clock
use al.std.http.types

/// Zero-allocation HTTP/1.x wire serializer (`proven`, `no_alloc`, `no_recursion`).
pub struct HTTP1Serializer {
    /// Writes `len` little-endian ASCII bytes from `word` into `out[pos..pos+len)`.
    pub fun writeWord(mut out: Span<u8>, at position: usize, _ word: u64, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000 && n <= 8 && position + n <= out.count
        ensures  result == position + n
    } {
        for i in 0..n {
            out[position + i] = ((word >> ((i *% 8) as u64)) & 0xFF) as u8
        }
        position + n
    }

    /// Writes `src[0..n)` into `out[pos..pos+n)`.
    pub fun writeBytes(mut out: Span<u8>, at position: usize, _ source: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000 && n <= source.count && n <= 1_000_000 && position + n <= out.count
        ensures  result == position + n
    } {
        for i in 0..n {
            out[position + i] = source[i]
        }
        position + n
    }

    /// Writes unsigned decimal `v` into `out[pos..)` and returns the new cursor position.
    pub fun writeU64Decimal(mut out: Span<u8>, at position: usize, _ v: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000 && position + 20 <= out.count
        ensures  result >= position + 1 && result <= position + 20
    } {
        if v == 0 {
            out[position] = 48
            return position + 1
        }
        var tmp = Span<u8>(capacity: 20)
        var x: u64 = v
        tmp[0] = (48 +% ((x % 10) as u32)) as u8
        x = x / 10
        var cnt: usize = 1
        for x > 0 && cnt < 20
        invariant cnt >= 1 && cnt <= 20
        limit 20 - cnt {
            tmp[cnt] = (48 +% ((x % 10) as u32)) as u8
            x = x / 10
            cnt = cnt +% 1
        }
        for i in 0..cnt {
            if position +% i < out.count && (cnt -% 1 -% i) < tmp.count {
                out[position +% i] = tmp[cnt -% 1 -% i]
            }
        }
        position +% cnt
    }

    /// Writes an HTTP/1.1 or HTTP/1.0 status line covering all RFC 9110 §15 fail-closed codes.
    private fun writeStatusLine(mut out: Span<u8>, at position: usize, version: u8, status: u16) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 999_900 && position + 48 <= out.count
        ensures  result >= position && result <= position + 48
    } {
        var cursor: usize = 0
        if version == HTTPVersion.http10() {
            let v10: Span<u8> = "HTTP/1.0"
            cursor = HTTP1Serializer.writeBytes(mut out, at: position, v10, length: 8)
        } else {
            let v11: Span<u8> = "HTTP/1.1"
            cursor = HTTP1Serializer.writeBytes(mut out, at: position, v11, length: 8)
        }
        switch status {
            case 200 { let s: Span<u8> = " 200 OK\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 9) }
            case 400 { let s: Span<u8> = " 400 Bad Request\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 18) }
            case 404 { let s: Span<u8> = " 404 Not Found\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 16) }
            case 408 { let s: Span<u8> = " 408 Request Timeout\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 22) }
            case 413 { let s: Span<u8> = " 413 Content Too Large\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 24) }
            case 414 { let s: Span<u8> = " 414 URI Too Long\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 19) }
            case 431 { let s: Span<u8> = " 431 Headers Too Large\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 24) }
            case 501 { let s: Span<u8> = " 501 Not Implemented\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 22) }
            case 503 { let s: Span<u8> = " 503 Service Unavailable\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 26) }
            case 505 { let s: Span<u8> = " 505 Version Not Supported\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 28) }
            default  { let s: Span<u8> = " 500 Internal Error\r\n"; HTTP1Serializer.writeBytes(mut out, at: cursor, s, length: 21) }
        }
    }

    /// Writes `Content-Type: <kind>\r\n` (`0 = text/plain`, `1 = application/json`, `2 = application/octet-stream`).
    private fun writeContentType(mut out: Span<u8>, at position: usize, kind: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 999_900 && position + 48 <= out.count
        ensures  result >= position && result <= position + 48
    } {
        if kind == 1 {
            let contentType: Span<u8> = "Content-Type: application/json\r\n"
            return HTTP1Serializer.writeBytes(mut out, at: position, contentType, length: 32)
        }
        if kind == 2 {
            let contentType: Span<u8> = "Content-Type: application/octet-stream\r\n"
            return HTTP1Serializer.writeBytes(mut out, at: position, contentType, length: 40)
        }
        let contentType: Span<u8> = "Content-Type: text/plain\r\n"
        HTTP1Serializer.writeBytes(mut out, at: position, contentType, length: 26)
    }

    /// Writes `Content-Length: <blen>\r\nDate: <29 bytes>\r\n[Connection: close\r\n]\r\n`.
    private fun writeStandardHeaders(
        mut out: Span<u8>,
        at position: usize,
        bodyLength: usize,
        _ dateHeader: Span<u8>,
        keepAlive: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 999_800 && dateHeader.count >= 29 && position + 128 <= out.count
        ensures  result >= position && result <= position + 128
    } {
        let contentLengthHeader: Span<u8> = "Content-Length: "
        let datePrefix: Span<u8> = "\r\nDate: "
        let crlf: Span<u8> = "\r\n"
        var p: usize = HTTP1Serializer.writeBytes(mut out, at: position, contentLengthHeader, length: 16)
        p = HTTP1Serializer.writeU64Decimal(mut out, at: p, bodyLength as u64)
        p = HTTP1Serializer.writeBytes(mut out, at: p, datePrefix, length: 8)
        p = HTTP1Serializer.writeBytes(mut out, at: p, dateHeader, length: 29)
        p = HTTP1Serializer.writeBytes(mut out, at: p, crlf, length: 2)
        if !keepAlive {
            let contentLength: Span<u8> = "Connection: close\r\n"
            p = HTTP1Serializer.writeBytes(mut out, at: p, contentLength, length: 19)
        }
        HTTP1Serializer.writeBytes(mut out, at: p, crlf, length: 2)
    }

    /// Writes HTTP/1.x status line + standard headers directly at `out[off..)` (zero intermediate copy!).
    /// Returns the cursor immediately after `\r\n\r\n` (for HTTP/0.9 returns `off` unchanged).
    pub fun writeHeadAt(
        mut out: Span<u8>,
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
        ensures  result >= offset && result <= offset + 256
    } {
        if version == HTTPVersion.http09() { return offset }
        var p: usize = HTTP1Serializer.writeStatusLine(mut out, at: offset, version: version, status: status)
        p = HTTP1Serializer.writeContentType(mut out, at: p, kind: contentTypeKind)
        HTTP1Serializer.writeStandardHeaders(mut out, at: p, bodyLength: bodyLength, dateHeader, keepAlive: keepAlive)
    }

    /// Writes a fail-closed RFC 9110 §15 error response (`Connection: close`, `Content-Length: 0`) at `out[off..)`.
    pub fun writeErrorAt(
        mut out: Span<u8>,
        at offset: usize,
        errorCode: u32,
        _ dateHeader: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 990_000 && dateHeader.count >= 29 && offset + 256 <= out.count
        ensures  result >= offset && result <= offset + 256
    } {
        HTTP1Serializer.writeHeadAt(
            mut out, at: offset, version: HTTPVersion.http11(),
            status: HTTPError.httpStatus(errorCode), contentTypeKind: 0,
            bodyLength: 0, dateHeader, keepAlive: false
        )
    }

    /// Serializes a complete HTTP/0.9, HTTP/1.0, or HTTP/1.1 response into `out`.
    pub fun writeResponse(
        mut out: Span<u8>,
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
        ensures  result <= out.count
    } {
        let p: usize = HTTP1Serializer.writeHeadAt(
            mut out, at: 0, version: version, status: status,
            contentTypeKind: contentTypeKind, bodyLength: bodyLength, dateHeader, keepAlive: keepAlive
        )
        HTTP1Serializer.writeBytes(mut out, at: p, body, length: bodyLength)
    }

    /// Serializes a client HTTP/1.1 GET or POST request into `out`.
    pub fun writeClientRequest(
        mut out: Span<u8>,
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
        ensures  result <= out.count
    } {
        var p: usize = 0
        if method == HTTPMethod.post() {
            p = HTTP1Serializer.writeWord(mut out, at: p, 0x2054534F50, length: 5) // "POST "
        } else {
            p = HTTP1Serializer.writeWord(mut out, at: p, 0x20544547, length: 4)   // "GET "
        }
        p = HTTP1Serializer.writeBytes(mut out, at: p, path, length: plen)
        p = HTTP1Serializer.writeWord(mut out, at: p, 0x54544820, length: 4)       // " HTT"
        p = HTTP1Serializer.writeWord(mut out, at: p, 0x0A0D312E312F50, length: 7) // "P/1.1\r\n"
        p = HTTP1Serializer.writeWord(mut out, at: p, 0x203A74736F48, length: 6)   // "Host: "
        p = HTTP1Serializer.writeBytes(mut out, at: p, host, length: hostLength)
        p = HTTP1Serializer.writeWord(mut out, at: p, 0x0A0D, length: 2)
        if bodyLength > 0 {
            p = HTTP1Serializer.writeWord(mut out, at: p, 0x2D746E65746E6F43, length: 8)
            p = HTTP1Serializer.writeWord(mut out, at: p, 0x203A6874676E654C, length: 8)
            p = HTTP1Serializer.writeU64Decimal(mut out, at: p, bodyLength as u64)
            p = HTTP1Serializer.writeWord(mut out, at: p, 0x0A0D, length: 2)
        }
        p = HTTP1Serializer.writeWord(mut out, at: p, 0x0A0D, length: 2)
        if bodyLength > 0 { p = HTTP1Serializer.writeBytes(mut out, at: p, body, length: bodyLength) }
        p
    }
}

test "H1Serializer writes valid HTTP/1.1 200 OK with RFC 9110 Date and HTTP/0.9 raw body" {
    var dateHeader = Span<u8>(capacity: 32)
    let _dn: usize = Clock.formatIMFFixdate(784_111_777, mut dateHeader)
    var body = Span<u8>(capacity: 16)
    body[0]=72;body[1]=101;body[2]=108;body[3]=108;body[4]=111 // "Hello"

    var out = Span<u8>(capacity: 512)
    let n1: usize = HTTP1Serializer.writeResponse(
        mut out, version: HTTPVersion.http11(), status: 200, contentTypeKind: 0,
        dateHeader, keepAlive: true, body, bodyLength: 5
    )
    var out09 = Span<u8>(capacity: 32)
    let n09: usize = HTTP1Serializer.writeResponse(
        mut out09, version: HTTPVersion.http09(), status: 200, contentTypeKind: 0,
        dateHeader, keepAlive: false, body, bodyLength: 5
    )
    // Verify HTTP/1.1 starts with "HTTP/1.1 200 OK\r\n" and ends with "Hello"
    let ok1: bool = n1 > 80 && out[0] == 72 && out[9] == 50 && out[10] == 48 && out[11] == 48
        && out[n1 - 5] == 72 && out[n1 - 1] == 111
    let ok09: bool = n09 == 5 && out09[0] == 72 && out09[4] == 111
    ok1 && ok09
}
