/// `Simd16<u8>`-accelerated sans-I/O RFC 9112 HTTP/1.0 & HTTP/1.1 request/response parser (`proven`).
///
/// ```al
/// let req: Span<u8> = "GET /ping HTTP/1.1\r\nHost: example.com\r\n\r\n"
/// var hdrs = Span<u64>(stack: 32)
/// let head: HTTP1RequestHead = HTTP1Parser.parseRequest(req, length: req.count, limits: HTTPLimits.defaults, &hdrs)
/// expect(head.status == HTTPError.ok && head.method == HTTPMethod.get)
/// ```
proven mod al.std.http.h1.parser

use al.std.http.h09
use al.std.http.h1.head_scan
use al.std.http.h1.response_parser
use al.std.http.headers
use al.std.http.types
use al.std.http.validation

/// Parsed HTTP/0.9, 1.0 or 1.1 request head (`status == 0` on success, `1` if incomplete).
pub struct HTTP1RequestHead: Sendable {
    /// Parse status code (`HTTPError.ok` on success).
    pub let status: u32
    /// Negotiated HTTP wire version (see [[HTTPVersion]]).
    pub let version: u8
    /// Parsed HTTP method code (see [[HTTPMethod]]).
    pub let method: u8
    /// Byte offset of the request target path in the input buffer.
    pub let pathOffset: usize
    /// Byte length of the request target path.
    pub let pathLength: usize
    /// Number of parsed header fields written to the header index span.
    pub let headerCount: u32
    /// Resolved body framing mode (see [[BodyFraming]]).
    pub let framing: u8
    /// Parsed `Content-Length` value (`0` when not present).
    pub let contentLength: u64
    /// Whether the connection should be kept alive after this request.
    pub let keepAlive: bool
    /// Total header bytes consumed including the terminating `CRLFCRLF`.
    pub let consumed: usize
}

/// High-throughput SIMD HTTP/0.9, 1.0 & 1.1 parser (`proven`, `no_alloc`, `no_recursion`).
pub struct HTTP1Parser: Sendable {
    /// Detects exact 24-byte RFC 9113 §3.4 HTTP/2 prior-knowledge connection preface
    /// (`PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun isH2CPreface(_ buffer: Span<u8>, length n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires n <= buffer.count
    } {
        if n < 24 {
            return false
        }
        let expected: Span<u8> = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
        for i in 0..24 {
            if buffer[i] != expected[i] {
                return false
            }
        }
        true
    }

    private static fun errorRequest(_ code: u32) -> HTTP1RequestHead
    spec { effects no_alloc, no_recursion } {
        HTTP1RequestHead(
            status: code, version: 0, method: 0, pathOffset: 0, pathLength: 0,
            headerCount: 0, framing: 0, contentLength: 0, keepAlive: false, consumed: 0
        )
    }

    private static fun validateHostAndTransferEncoding(_ buffer: Span<u8>, version: u8, pathOffset: usize, pathLength: usize, metadata: Span<u64>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires pathOffset <= 990_000 && pathLength <= 65_536 && pathOffset + pathLength <= buffer.count && metadata.count >= 9
    } {
        // RFC 9110 §7.2: more than one Host line is a 400 whatever the version (HTTP/1.0 included).
        if metadata[1] > 1 {
            return HTTPError.invalidHost
        }
        if version == HTTPVersion.http11 {
            if metadata[1] != 1 {
                return HTTPError.invalidHost
            }
            let hostOffset = metadata[7] as usize
            let hostLength = metadata[8] as usize
            if hostOffset > 990_000 || hostLength > 4_095 || hostOffset + hostLength > buffer.count {
                return HTTPError.invalidHost
            }
            if !FieldValidation.absoluteTargetMatchesHost(
                buffer, targetOffset: pathOffset, targetLength: pathLength, hostOffset: hostOffset, hostLength: hostLength
            ) {
                return HTTPError.invalidHost
            }
        } else if metadata[3] > 0 {
            return HTTPError.unsupportedTransferEncoding
        }
        HTTPError.ok
    }

    private static fun finalizeRequest(
        _ buffer: Span<u8>,
        version: u8,
        method: u8,
        pathOffset: usize,
        pathLength: usize,
        metadata: Span<u64>,
        limits: HTTPLimits
    ) -> HTTP1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires pathOffset <= 990_000 && pathLength <= 65_536 && pathOffset + pathLength <= buffer.count && metadata.count >= 9
    } {
        let validationResultCode: u32 = HTTP1Parser.validateHostAndTransferEncoding(buffer, version: version, pathOffset: pathOffset, pathLength: pathLength, metadata: metadata)
        if validationResultCode != HTTPError.ok {
            return HTTP1Parser.errorRequest(validationResultCode)
        }
        if metadata[2] > 0 && metadata[3] > 0 {
            return HTTP1Parser.errorRequest(HTTPError.smugglingContentLengthTransferEncoding)
        }
        if metadata[2] > 0 && metadata[4] > limits.maximumBodyBytes {
            return HTTP1Parser.errorRequest(HTTPError.bodyTooLarge)
        }
        let framing: u8 = metadata[3] > 0
        ? BodyFraming.chunked
        : (metadata[2] > 0 ? BodyFraming.contentLength : BodyFraming.none)
        let hasClose: bool = (metadata[5] & 1) != 0
        let hasKeepAlive: bool = (metadata[5] & 2) != 0
        let keepAlive: bool = version == HTTPVersion.http11 ? !hasClose : (hasKeepAlive && !hasClose)
        HTTP1RequestHead(
            status: HTTPError.ok, version: version, method: method, pathOffset: pathOffset, pathLength: pathLength,
            headerCount: metadata[0] as u32, framing: framing, contentLength: metadata[4],
            keepAlive: keepAlive, consumed: metadata[6] as usize
        )
    }

    private static fun validateHTTP1Version(
        _ buffer: Span<u8>, lineFeed: usize, firstSpace: usize, secondSpace: usize, lineEnd: usize
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lineFeed < buffer.count && firstSpace < secondSpace && secondSpace < lineEnd && lineEnd <= lineFeed && lineEnd <= 990_000 && firstSpace <= 64
    } {
        if lineFeed == 0 || buffer[lineFeed - 1] != '\r' {
            return HTTPError.invalidRequestLine
        }
        // RFC 9110 §9.1: the method is any `token`; one the server does not know reaches the router as `HTTPMethod.unknown` (→ 501).
        if !HeaderCodec.isValidName(buffer, offset: 0, length: firstSpace) || lineEnd -% (secondSpace + 1) != 8 {
            return HTTPError.invalidRequestLine
        }
        let pathLength: usize = secondSpace - (firstSpace + 1)
        if pathLength == 0 || pathLength > 65_536 || !FieldValidation.isValidRequestTarget(buffer, offset: firstSpace + 1, length: pathLength) {
            return HTTPError.invalidTarget
        }
        if !FieldValidation.isValidTargetForm(buffer, methodLength: firstSpace, targetOffset: firstSpace + 1, targetLength: pathLength) {
            return HTTPError.invalidTarget
        }
        if HTTP1Scanner.parseVersion8(buffer, offset: secondSpace + 1) == 255 {
            return HTTPError.unsupportedVersion
        }
        HTTPError.ok
    }

    private static fun parseHTTP1AfterLine(
        _ buffer: Span<u8>,
        length n: usize,
        lineFeed: usize,
        firstSpace: usize,
        secondSpace: usize,
        lineEnd: usize,
        limits: HTTPLimits,
        headersOutput: inout Span<u64>
    ) -> HTTP1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buffer.count && n <= 990_000 && lineFeed < n && firstSpace < secondSpace && secondSpace < lineEnd && lineEnd <= lineFeed
        requires firstSpace <= 64
    } {
        let lineResultCode: u32 = HTTP1Parser.validateHTTP1Version(buffer, lineFeed: lineFeed, firstSpace: firstSpace, secondSpace: secondSpace, lineEnd: lineEnd)
        if lineResultCode != HTTPError.ok {
            return HTTP1Parser.errorRequest(lineResultCode)
        }
        let method: u8 = firstSpace <= 16 ? HTTPMethod.parse(buffer, offset: 0, length: firstSpace) : HTTPMethod.unknown
        let version: u8 = HTTP1Scanner.parseVersion8(buffer, offset: secondSpace + 1)
        let maximumHeader: usize = limits.maximumHeaderBytes <= 990_000 ? (limits.maximumHeaderBytes as usize) : 990_000
        let headerLimit: usize = n <= maximumHeader ? n : maximumHeader
        if lineFeed + 1 > headerLimit {
            return HTTP1Parser.errorRequest(HTTPError.headersTooLarge)
        }
        var metadata = Span<u64>(stack: 9)
        for k in 0..9 {
            metadata[k] = 0
        }
        let headerResultCode: u32 = HTTP1Scanner.parseHeaders(
            buffer, from: lineFeed + 1, limit: headerLimit, limits: limits, &headersOutput, &metadata
        )
        if headerResultCode != HTTPError.ok {
            let code: u32 = (headerResultCode == HTTPError.incomplete && n > maximumHeader) ? HTTPError.headersTooLarge : headerResultCode
            return HTTP1Parser.errorRequest(code)
        }
        HTTP1Parser.finalizeRequest(
            buffer, version: version, method: method, pathOffset: firstSpace + 1, pathLength: secondSpace - (firstSpace + 1), metadata: metadata, limits: limits
        )
    }

    private static fun parseHTTP09AsHead(_ buffer: Span<u8>, length n: usize, limits: HTTPLimits) -> HTTP1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buffer.count && n <= 1_000_000
    } {
        let h09: H09Request = HTTP09.parseRequest(
            buffer, length: n, allowHTTP09: limits.allowHTTP09, maximumLine: limits.maximumRequestLine
        )
        if h09.status != HTTPError.ok {
            return HTTP1Parser.errorRequest(h09.status)
        }
        HTTP1RequestHead(
            status: HTTPError.ok, version: HTTPVersion.http09, method: HTTPMethod.get,
            pathOffset: h09.pathOffset, pathLength: h09.pathLength, headerCount: 0,
            framing: BodyFraming.none, contentLength: 0, keepAlive: false, consumed: h09.consumed
        )
    }

    private static fun validateFirstSpace(firstSpace: usize, lineEnd: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        firstSpace != lineEnd && firstSpace > 0 && firstSpace <= 64
    }

    private static fun clampLimit(n: usize, capacity: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 990_000
        ensures result <= n && result <= 990_000
    } {
        let c: usize = capacity <= 990_000 ? (capacity as usize) : 990_000
        n <= c ? n : c
    }

    /// Parses one HTTP/0.9, HTTP/1.0, or HTTP/1.1 request head from `buf[0..n)` with zero allocation. One empty line before the
    /// request-line is skipped (RFC 9112 §2.2); every returned offset is relative to `buf`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun parseRequest(
        _ buffer: Span<u8>,
        length n: usize,
        limits: HTTPLimits,
        headersOutput: inout Span<u64>
    ) -> HTTP1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buffer.count && n <= 990_000
    } {
        if n < 2 || buffer[0] != '\r' || buffer[1] != '\n' {
            return HTTP1Parser.parseRequestCore(buffer, length: n, limits: limits, &headersOutput)
        }
        let inner: HTTP1RequestHead = HTTP1Parser.parseRequestCore(buffer[2..n], length: n - 2, limits: limits, &headersOutput)
        if inner.status != HTTPError.ok {
            return inner
        }
        let count: usize = (inner.headerCount as usize) <= headersOutput.count ? (inner.headerCount as usize) : headersOutput.count
        for i in 0..count {
            let e: u64 = headersOutput[i]
            let nOff: u32 = (HeaderCodec.nameOffset(e) as u32) +% 2
            let nLen = HeaderCodec.nameLength(e) as u32
            let vOff: u32 = (HeaderCodec.valueOffset(e) as u32) +% 2
            let vLen = HeaderCodec.valueLength(e) as u32
            if nOff < 1_048_576 && nLen < 4_096 && vOff < 1_048_576 && vLen < 4_096 {
                headersOutput[i] = HeaderCodec.packEntry(nameOffset: nOff, nameLength: nLen, valueOffset: vOff, valueLength: vLen)
            }
        }
        HTTP1RequestHead(
            status: inner.status, version: inner.version, method: inner.method, pathOffset: inner.pathOffset +% 2, pathLength: inner.pathLength,
            headerCount: inner.headerCount, framing: inner.framing, contentLength: inner.contentLength, keepAlive: inner.keepAlive,
            consumed: inner.consumed +% 2
        )
    }

    private static fun parseRequestCore(
        _ buffer: Span<u8>,
        length n: usize,
        limits: HTTPLimits,
        headersOutput: inout Span<u64>
    ) -> HTTP1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buffer.count && n <= 990_000
    } {
        if n == 0 {
            return HTTP1Parser.errorRequest(HTTPError.incomplete)
        }
        if HTTP1Parser.isH2CPreface(buffer, length: n) {
            return HTTP1Parser.errorRequest(HTTPError.h2cPreface)
        }
        let lineLimit: usize = HTTP1Parser.clampLimit(n: n, capacity: limits.maximumRequestLine)
        let lineFeed: usize = HTTP1Scanner.simdFindLineFeed(buffer, from: 0, limit: lineLimit)
        if lineFeed == lineLimit {
            let code: u32 = n > (limits.maximumRequestLine as usize) ? HTTPError.requestLineTooLong : HTTPError.incomplete
            return HTTP1Parser.errorRequest(code)
        }
        let lineEnd: usize = (lineFeed > 0 && buffer[lineFeed - 1] == '\r') ? (lineFeed - 1) : lineFeed
        let firstSpace: usize = HTTP1Scanner.findByte(buffer, from: 0, limit: lineEnd, ' ')
        if !HTTP1Parser.validateFirstSpace(firstSpace: firstSpace, lineEnd: lineEnd) {
            return HTTP1Parser.errorRequest(HTTPError.invalidRequestLine)
        }
        let secondSpace: usize = HTTP1Scanner.findByte(buffer, from: firstSpace + 1, limit: lineEnd, ' ')
        if secondSpace == lineEnd {
            return HTTP1Parser.parseHTTP09AsHead(buffer, length: n, limits: limits)
        }
        if secondSpace <= firstSpace + 1 {
            return HTTP1Parser.errorRequest(HTTPError.invalidRequestLine)
        }
        HTTP1Parser.parseHTTP1AfterLine(
            buffer, length: n, lineFeed: lineFeed, firstSpace: firstSpace, secondSpace: secondSpace, lineEnd: lineEnd, limits: limits, &headersOutput
        )
    }

    /// Parses an HTTP/1.0 or HTTP/1.1 response head (client side) from `buffer[0..n)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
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
        HTTP1ResponseParser.parseResponse(buffer, length: n, limits: limits, &headersOutput)
    }
}

test "H1Parser parses HTTP/1.1 GET and rejects missing Host" {
    let req: Span<u8> = "GET /plaintext HTTP/1.1\r\nHost: a\r\nContent-Length: 5\r\n\r\n"
    let nohost: Span<u8> = "GET /plaintext HTTP/1.1\r\n\r\n"
    var headers = Span<u64>(stack: 32)
    let request: HTTP1RequestHead = HTTP1Parser.parseRequest(req, length: req.count, limits: HTTPLimits.defaults, &headers)
    let invalidHeader: HTTP1RequestHead = HTTP1Parser.parseRequest(nohost, length: nohost.count, limits: HTTPLimits.defaults, &headers)
    expect(request.status == HTTPError.ok)
    expect(request.version == HTTPVersion.http11)
    expect(request.method == HTTPMethod.get)
    expect(request.pathOffset == 4)
    expect(request.pathLength == 10)
    expect(request.headerCount == 2)
    expect(request.framing == BodyFraming.contentLength)
    expect(request.contentLength == 5)
    expect(request.keepAlive)
    expect(request.consumed == 55)
    expect(invalidHeader.status == HTTPError.invalidHost)
}

test "H1Parser rejects CL+TE smuggling, detects h2c preface & parses HTTP/1.1 200 OK response" {
    var headers = Span<u64>(stack: 32)
    let smuggle: Span<u8> = "POST /api HTTP/1.1\r\nHost: a\r\nContent-Length: 4\r\nTransfer-Encoding: chunked\r\n\r\n"
    let rSmug: HTTP1RequestHead = HTTP1Parser.parseRequest(smuggle, length: smuggle.count, limits: HTTPLimits.defaults, &headers)
    expect(rSmug.status != HTTPError.ok)

    let h2c: Span<u8> = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
    let rH2c: HTTP1RequestHead = HTTP1Parser.parseRequest(h2c, length: h2c.count, limits: HTTPLimits.defaults, &headers)
    expect(rH2c.status == HTTPError.h2cPreface)

    let resp: Span<u8> = "HTTP/1.1 200 OK\r\nContent-Length: 12\r\n\r\n"
    let rResp: HTTP1ResponseHead = HTTP1Parser.parseResponse(resp, length: resp.count, limits: HTTPLimits.defaults, &headers)
    expect(rResp.status == HTTPError.ok && rResp.httpStatus == 200 && rResp.contentLength == 12)
}
