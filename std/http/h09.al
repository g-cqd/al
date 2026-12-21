/// Sans-I/O RFC 1945 §4.1 & §6 HTTP/0.9 parser & serializer (`proven`, strict opt-in gate).
///
/// Security invariant: HTTP/0.9 MUST remain disabled by default (`limits.allow_http09 == false`)
/// to prevent downgrade / response-splitting smuggling against HTTP/1.1 proxies.
proven mod al.std.http.h09

use al.std.http.types

/// Parsed HTTP/0.9 Simple-Request result (`GET <SP> <request-URI> <CRLF|LF>`).
pub struct H09Request: Sendable {
    /// Parse status code (`HTTPError.ok` on success).
    pub let status: u32
    /// Byte offset of the request path inside the input buffer.
    pub let pathOffset: usize
    /// Byte length of the request path.
    pub let pathLength: usize
    /// Total bytes consumed from the input buffer.
    pub let consumed: usize
}

/// Sans-I/O HTTP/0.9 request parser, raw response writer & client request encoder (`proven`).
pub struct HTTP09: Sendable {
    private static fun findLineFeed(_ buffer: Span<u8>, limit: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires limit <= buffer.count && limit <= 1_000_000
        ensures result <= limit
    } {
        for i in 0..limit {
            if buffer[i] == 10 {
                return i
            }
        }
        limit
    }

    private static fun isValidHTTP09Path(_ buffer: Span<u8>, offset: usize, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 1_000_000 && offset + n <= buffer.count
    } {
        for j in 0..n {
            let b: u8 = buffer[offset + j]
            if b <= 32 || b >= 127 {
                return false
            }
        }
        true
    }

    private static fun isGetPrefix(_ buffer: Span<u8>, lineEnd: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lineEnd <= buffer.count
    } {
        lineEnd >= 5 && buffer[0] == 71 && buffer[1] == 69 && buffer[2] == 84 && buffer[3] == 32
    }

    /// Parses an HTTP/0.9 Simple-Request from `buf[0..n)`.
    /// Rejects non-`GET`, rejects empty paths, rejects any second SP (HTTP/1.x version token),
    /// and fails closed with `HttpErr.http09_disabled()` unless `allow_http09 == true`.
    pub static fun parseRequest(_ buffer: Span<u8>, length n: usize, allowHTTP09: bool, maximumLine: u32) -> H09Request
    spec {
        effects no_alloc, no_recursion
        requires n <= buffer.count && n <= 1_000_000
    } {
        if !allowHTTP09 {
            return H09Request(status: HTTPError.http09Disabled, pathOffset: 0, pathLength: 0, consumed: 0)
        }
        let scanLimit: usize = n <= (maximumLine as usize) ? n : (maximumLine as usize)
        let lineFeedPosition: usize = HTTP09.findLineFeed(buffer, limit: scanLimit)
        if lineFeedPosition == scanLimit {
            let stepIndex: u32 = n > (maximumLine as usize) ? HTTPError.invalidRequestLine : HTTPError.incomplete
            return H09Request(status: stepIndex, pathOffset: 0, pathLength: 0, consumed: 0)
        }
        let lineEnd: usize = (lineFeedPosition > 0 && buffer[lineFeedPosition - 1] == 13) ? (lineFeedPosition - 1) : lineFeedPosition
        if !HTTP09.isGetPrefix(buffer, lineEnd: lineEnd) {
            return H09Request(status: HTTPError.invalidRequestLine, pathOffset: 0, pathLength: 0, consumed: 0)
        }
        let pathLength: usize = lineEnd - 4
        if !HTTP09.isValidHTTP09Path(buffer, offset: 4, length: pathLength) {
            return H09Request(status: HTTPError.invalidRequestLine, pathOffset: 0, pathLength: 0, consumed: 0)
        }
        H09Request(status: HTTPError.ok, pathOffset: 4, pathLength: pathLength, consumed: lineFeedPosition + 1)
    }

    /// Encodes an HTTP/0.9 client Simple-Request (`GET <path>\r\n`) into `out`.
    pub static fun writeClientRequest(_ path: Span<u8>, pathLength plen: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires plen <= path.count && plen <= 8_192 && plen + 6 <= out.count
        ensures result == plen + 6
    } {
        out[0] = 71
        out[1] = 69
        out[2] = 84
        out[3] = 32 // "GET "
        for i in 0..plen {
            out[4 + i] = path[i]
        }
        out[4 + plen] = 13 // '\r'
        out[5 + plen] = 10 // '\n'
        plen + 6
    }

    /// Writes an HTTP/0.9 raw response body (no status line, no headers — pure RFC 1945 §6).
    pub static fun writeResponseBody(_ body: Span<u8>, bodyLength bodyLength: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires bodyLength <= body.count && bodyLength <= out.count && bodyLength <= 1_000_000
        ensures result == bodyLength
    } {
        for i in 0..bodyLength {
            out[i] = body[i]
        }
        bodyLength
    }
}

test "Http09 enforces opt-in gate, parses GET /index and rejects HTTP/1.1 line" {
    var path = Span<u8>(capacity: 6)
    path[0]=47
    path[1]=105
    path[2]=110
    path[3]=100
    path[4]=101
    path[5]=120 // "/index"
    var request = Span<u8>(capacity: 32)
    let responseLength: usize = HTTP09.writeClientRequest(path, pathLength: 6, &request)

    let denied: H09Request = HTTP09.parseRequest(request, length: responseLength, allowHTTP09: false, maximumLine: 1024)
    let parsed: H09Request = HTTP09.parseRequest(request, length: responseLength, allowHTTP09: true, maximumLine: 1024)

    // "GET / HTTP/1.1\r\n" has a second space -> must be rejected by Http09!
    var h1 = Span<u8>(capacity: 16)
    h1[0]=71
    h1[1]=69
    h1[2]=84
    h1[3]=32
    h1[4]=47
    h1[5]=32
    h1[6]=72
    h1[7]=13
    h1[8]=10
    let bad: H09Request = HTTP09.parseRequest(h1, length: 9, allowHTTP09: true, maximumLine: 1024)

    expect(denied.status == HTTPError.http09Disabled)
    expect(parsed.status == HTTPError.ok)
    expect(parsed.pathOffset == 4)
    expect(parsed.pathLength == 6)
    expect(parsed.consumed == 12)
    expect(bad.status == HTTPError.invalidRequestLine)
}
