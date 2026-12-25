/// `al` RFC 9112 HTTP/1.0 & HTTP/1.1 client response head parser (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// var hdrs = Span<u64>(stack: 32)
/// let resp: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\n"
/// let res: HTTP1ResponseHead = HTTP1ResponseParser.parseResponse(resp, length: resp.count, limits: HTTPLimits.defaults, &hdrs)
/// expect(res.status == HTTPError.ok && res.httpStatus == 200 && res.contentLength == 5)
/// ```
proven mod al.std.http.h1.response_parser

use al.std.http.h1.head_scan
use al.std.http.types

/// Parsed HTTP/1.0 or 1.1 client response head (`status == 0` on success).
pub struct HTTP1ResponseHead: Sendable {
    /// Parse status code (`HTTPError.ok` on success).
    pub let status: u32
    /// Parsed HTTP wire version (see [[HTTPVersion]]).
    pub let version: u8
    /// 3-digit HTTP status code (e.g. `200`, `404`).
    pub let httpStatus: u16
    /// Number of parsed header fields written to the header index span.
    pub let headerCount: u32
    /// Resolved body framing mode (see [[BodyFraming]]).
    pub let framing: u8
    /// Parsed `Content-Length` value (`0` when not present).
    pub let contentLength: u64
    /// Whether the connection may be reused for subsequent requests.
    pub let keepAlive: bool
    /// Total header bytes consumed including the terminating `CRLFCRLF`.
    pub let consumed: usize
}

/// Client-side RFC 9112 HTTP/1.x response parser (`proven`, `no_alloc`, `no_recursion`).
pub struct HTTP1ResponseParser: Sendable {
    private static fun errorResponse(_ code: u32) -> HTTP1ResponseHead
    spec { effects no_alloc, no_recursion } {
        HTTP1ResponseHead(
            status: code, version: 0, httpStatus: 0, headerCount: 0,
            framing: 0, contentLength: 0, keepAlive: false, consumed: 0
        )
    }

    private static fun clampLimit(n: usize, capacity: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= n
    } {
        n < (capacity as usize) ? n : (capacity as usize)
    }

    private static fun parseStatusCode(_ buffer: Span<u8>) -> u16
    spec {
        effects no_alloc, no_recursion
        requires buffer.count >= 12
    } {
        let d0: u8 = buffer[9]
        let d1: u8 = buffer[10]
        let d2: u8 = buffer[11]
        if d0 < '0' || d0 > '9' || d1 < '0' || d1 > '9' || d2 < '0' || d2 > '9' {
            return 0
        }
        (((d0 -% '0') as u16) *% 100) +% (((d1 -% '0') as u16) *% 10) +% ((d2 -% '0') as u16)
    }

    private static fun isValidStatusLine(_ buffer: Span<u8>, lineFeed: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lineFeed < buffer.count
    } {
        if lineFeed < 13 || buffer[lineFeed - 1] != '\r' || buffer[8] != ' ' || buffer[12] != ' ' {
            return false
        }
        for i in 13..(lineFeed - 1) {
            let b: u8 = buffer[i]
            if (b < ' ' && b != '\t') || b == 0x7F {
                return false
            }
        }
        true
    }

    private static fun selectResponseFraming(bodyless: bool, clCount: u64, teCount: u64) -> u8
    spec { effects no_alloc, no_recursion } {
        if bodyless {
            return BodyFraming.none
        }
        if teCount > 0 {
            return BodyFraming.chunked
        }
        clCount > 0 ? BodyFraming.contentLength : BodyFraming.untilEOF
    }

    private static fun teForbiddenForResponse(version: u8, code: u16) -> bool
    spec { effects no_alloc, no_recursion } {
        version == HTTPVersion.http10 || (code >= 100 && code < 200) || code == 204
    }

    private static fun finalizeResponse(version: u8, code: u16, metadata: Span<u64>) -> HTTP1ResponseHead
    spec {
        effects no_alloc, no_recursion
        requires metadata.count >= 7
    } {
        if metadata[2] > 0 && metadata[3] > 0 {
            return HTTP1ResponseParser.errorResponse(HTTPError.smugglingContentLengthTransferEncoding)
        }
        if metadata[3] > 0 && HTTP1ResponseParser.teForbiddenForResponse(version: version, code: code) {
            return HTTP1ResponseParser.errorResponse(HTTPError.unsupportedTransferEncoding)
        }
        let bodyless: bool = (code >= 100 && code < 200) || code == 204 || code == 304
        let framing: u8 = HTTP1ResponseParser.selectResponseFraming(bodyless: bodyless, clCount: metadata[2], teCount: metadata[3])
        let connAlive: bool = version == HTTPVersion.http11 ? ((metadata[5] & 1) == 0) : ((metadata[5] & 2) != 0 && (metadata[5] & 1) == 0)
        let keepAlive: bool = framing != BodyFraming.untilEOF && connAlive
        HTTP1ResponseHead(
            status: HTTPError.ok, version: version, httpStatus: code, headerCount: metadata[0] as u32,
            framing: framing, contentLength: bodyless ? 0 : metadata[4], keepAlive: keepAlive, consumed: metadata[6] as usize
        )
    }

    private static fun incompleteOrTooLarge(n: usize, limits: HTTPLimits) -> HTTP1ResponseHead
    spec { effects no_alloc, no_recursion } {
        HTTP1ResponseParser.errorResponse(n > limits.maximumHeaderBytes ? HTTPError.headersTooLarge : HTTPError.incomplete)
    }

    /// Parses an HTTP/1.0 or HTTP/1.1 response head (client side) from `buffer[0..n)`.
    pub static fun parseResponse(
        _ buffer: Span<u8>,
        length n: usize,
        limits: HTTPLimits,
        headersOutput: inout Span<u64>
    ) -> HTTP1ResponseHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buffer.count && n <= 990_000
    } {
        if n < 14 { return HTTP1ResponseParser.errorResponse(HTTPError.incomplete) }
        let limit: usize = HTTP1ResponseParser.clampLimit(n: n, capacity: limits.maximumHeaderBytes)
        let lineFeed: usize = HTTP1Scanner.simdFindLineFeed(buffer, from: 0, limit: limit)
        if lineFeed == limit { return HTTP1ResponseParser.incompleteOrTooLarge(n: n, limits: limits) }
        if !HTTP1ResponseParser.isValidStatusLine(buffer, lineFeed: lineFeed) { return HTTP1ResponseParser.errorResponse(HTTPError.invalidRequestLine) }
        let version: u8 = HTTP1Scanner.parseVersion8(buffer, offset: 0)
        let code: u16 = HTTP1ResponseParser.parseStatusCode(buffer)
        if version == 255 || code < 100 || code > 599 { return HTTP1ResponseParser.errorResponse(HTTPError.invalidRequestLine) }
        if lineFeed + 1 > limit { return HTTP1ResponseParser.incompleteOrTooLarge(n: n, limits: limits) }
        var metadata = Span<u64>(stack: 9)
        for k in 0..9 { metadata[k] = 0 }
        let headerResultCode: u32 = HTTP1Scanner.parseHeaders(
            buffer, from: lineFeed + 1, limit: limit, limits: limits, &headersOutput, &metadata
        )
        if headerResultCode != HTTPError.ok {
            return headerResultCode == HTTPError.incomplete
                ? HTTP1ResponseParser.incompleteOrTooLarge(n: n, limits: limits)
                : HTTP1ResponseParser.errorResponse(headerResultCode)
        }
        HTTP1ResponseParser.finalizeResponse(version: version, code: code, metadata: metadata)
    }
}

suite "HTTP1ResponseParser Framing & Smuggling Rejection" {
    test "parses HTTP/1.1 200 OK with Content-Length and rejects dual CL+TE smuggling responses" {
        let ok: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello"
        let lim = HTTPLimits(
            maximumRequestLine: 8192, maximumHeaderCount: 100,
            maximumHeaderBytes: 65_536, maximumFieldBytes: 8192, maximumBodyBytes: 16_777_216,
            allowHTTP09: false
        )
        var hdrs = Span<u64>(stack: 8)
        let res: HTTP1ResponseHead = HTTP1ResponseParser.parseResponse(ok, length: ok.count, limits: lim, &hdrs)
        expect(res.status == HTTPError.ok && res.httpStatus == 200 && res.contentLength == 5 && res.keepAlive)

        let smug: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Length: 5\r\nTransfer-Encoding: chunked\r\n\r\n"
        let bad: HTTP1ResponseHead = HTTP1ResponseParser.parseResponse(smug, length: smug.count, limits: lim, &hdrs)
        expect(bad.status == HTTPError.smugglingContentLengthTransferEncoding)

        let bad204: Span<u8> = "HTTP/1.1 204 No Content\r\nTransfer-Encoding: chunked\r\n\r\n"
        let r204: HTTP1ResponseHead = HTTP1ResponseParser.parseResponse(bad204, length: bad204.count, limits: lim, &hdrs)
        expect(r204.status == HTTPError.unsupportedTransferEncoding)
    }
}
