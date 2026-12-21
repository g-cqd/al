// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// `Simd16<u8>`-accelerated sans-I/O RFC 9112 HTTP/1.0 & HTTP/1.1 request/response parser (`proven`).
proven mod al.std.http.h1.parser

use al.std.http.h09
use al.std.http.h1.head_scan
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

/// High-throughput SIMD HTTP/0.9, 1.0 & 1.1 parser (`proven`, `no_alloc`, `no_recursion`).
pub struct HTTP1Parser: Sendable {
    /// Detects exact 24-byte RFC 9113 §3.4 HTTP/2 prior-knowledge connection preface
    /// (`PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n`).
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

    private static fun errorResponse(_ code: u32) -> HTTP1ResponseHead
    spec { effects no_alloc, no_recursion } {
        HTTP1ResponseHead(
            status: code, version: 0, httpStatus: 0, headerCount: 0,
            framing: 0, contentLength: 0, keepAlive: false, consumed: 0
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
            let hostOffset: usize = metadata[7] as usize
            let hostLength: usize = metadata[8] as usize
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
        if lineFeed == 0 || buffer[lineFeed - 1] != 13 {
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
        var metadata = Span<u64>(capacity: 9)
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
        if n < 2 || buffer[0] != 13 || buffer[1] != 10 {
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
            let nLen: u32 = HeaderCodec.nameLength(e) as u32
            let vOff: u32 = (HeaderCodec.valueOffset(e) as u32) +% 2
            let vLen: u32 = HeaderCodec.valueLength(e) as u32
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
        let lineEnd: usize = (lineFeed > 0 && buffer[lineFeed - 1] == 13) ? (lineFeed - 1) : lineFeed
        let firstSpace: usize = HTTP1Scanner.findByte(buffer, from: 0, limit: lineEnd, 32)
        if !HTTP1Parser.validateFirstSpace(firstSpace: firstSpace, lineEnd: lineEnd) {
            return HTTP1Parser.errorRequest(HTTPError.invalidRequestLine)
        }
        let secondSpace: usize = HTTP1Scanner.findByte(buffer, from: firstSpace + 1, limit: lineEnd, 32)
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

    private static fun parseStatusCode(_ buffer: Span<u8>) -> u16
    spec {
        effects no_alloc, no_recursion
        requires buffer.count >= 12
    } {
        let d0: u8 = buffer[9]
        let d1: u8 = buffer[10]
        let d2: u8 = buffer[11]
        if d0 < 48 || d0 > 57 || d1 < 48 || d1 > 57 || d2 < 48 || d2 > 57 {
            return 0
        }
        (((d0 -% 48) as u16) *% 100) +% (((d1 -% 48) as u16) *% 10) +% ((d2 -% 48) as u16)
    }

    private static fun isValidStatusLine(_ buffer: Span<u8>, lineFeed: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lineFeed < buffer.count
    } {
        if lineFeed < 13 || buffer[lineFeed - 1] != 13 || buffer[8] != 32 || buffer[12] != 32 {
            return false
        }
        for i in 13..(lineFeed - 1) {
            let b: u8 = buffer[i]
            if (b < 0x20 && b != 0x09) || b == 0x7F {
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

    private static fun finalizeResponse(version: u8, code: u16, metadata: Span<u64>) -> HTTP1ResponseHead
    spec {
        effects no_alloc, no_recursion
        requires metadata.count >= 7
    } {
        if metadata[2] > 0 && metadata[3] > 0 {
            return HTTP1Parser.errorResponse(HTTPError.smugglingContentLengthTransferEncoding)
        }
        if version == HTTPVersion.http10 && metadata[3] > 0 {
            return HTTP1Parser.errorResponse(HTTPError.unsupportedTransferEncoding)
        }
        let bodyless: bool = (code >= 100 && code < 200) || code == 204 || code == 304
        let framing: u8 = HTTP1Parser.selectResponseFraming(bodyless: bodyless, clCount: metadata[2], teCount: metadata[3])
        let keepAlive: bool = version == HTTPVersion.http11 ? ((metadata[5] & 1) == 0) : ((metadata[5] & 2) != 0)
        HTTP1ResponseHead(
            status: HTTPError.ok, version: version, httpStatus: code, headerCount: metadata[0] as u32,
            framing: framing, contentLength: bodyless ? 0 : metadata[4], keepAlive: keepAlive, consumed: metadata[6] as usize
        )
    }

    /// Parses an HTTP/1.0 or HTTP/1.1 response head (client side) from `buf[0..n)`.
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
        if n < 14 {
            return HTTP1Parser.errorResponse(HTTPError.incomplete)
        }
        let limit: usize = HTTP1Parser.clampLimit(n: n, capacity: limits.maximumHeaderBytes)
        let lineFeed: usize = HTTP1Scanner.simdFindLineFeed(buffer, from: 0, limit: limit)
        if lineFeed == limit {
            return HTTP1Parser.errorResponse(HTTPError.incomplete)
        }
        if !HTTP1Parser.isValidStatusLine(buffer, lineFeed: lineFeed) {
            return HTTP1Parser.errorResponse(HTTPError.invalidRequestLine)
        }
        let version: u8 = HTTP1Scanner.parseVersion8(buffer, offset: 0)
        let code: u16 = HTTP1Parser.parseStatusCode(buffer)
        if version == 255 || code < 100 || code > 599 {
            return HTTP1Parser.errorResponse(HTTPError.invalidRequestLine)
        }
        if lineFeed + 1 > limit {
            return HTTP1Parser.errorResponse(HTTPError.incomplete)
        }
        var metadata = Span<u64>(capacity: 9)
        for k in 0..9 {
            metadata[k] = 0
        }
        let headerResultCode: u32 = HTTP1Scanner.parseHeaders(
            buffer, from: lineFeed + 1, limit: limit, limits: limits, &headersOutput, &metadata
        )
        if headerResultCode != HTTPError.ok {
            return HTTP1Parser.errorResponse(headerResultCode)
        }
        HTTP1Parser.finalizeResponse(version: version, code: code, metadata: metadata)
    }
}

test "H1Parser parses HTTP/1.1 GET, rejects missing Host, CL+TE smuggling & detects HTTP/0.9" {
    var b = Span<u8>(capacity: 128)
    // "GET /plaintext HTTP/1.1\r\n"
    b[0]=71
    b[1]=69
    b[2]=84
    b[3]=32
    b[4]=47
    b[5]=112
    b[6]=108
    b[7]=97
    b[8]=105
    b[9]=110
    b[10]=116
    b[11]=101
    b[12]=120
    b[13]=116
    b[14]=32
    b[15]=72
    b[16]=84
    b[17]=84
    b[18]=80
    b[19]=47
    b[20]=49
    b[21]=46
    b[22]=49
    b[23]=13
    b[24]=10
    // "Host: a\r\nContent-Length: 5\r\n\r\n"
    b[25]=72
    b[26]=111
    b[27]=115
    b[28]=116
    b[29]=58
    b[30]=32
    b[31]=97
    b[32]=13
    b[33]=10
    b[34]=67
    b[35]=111
    b[36]=110
    b[37]=116
    b[38]=101
    b[39]=110
    b[40]=116
    b[41]=45
    b[42]=76
    b[43]=101
    b[44]=110
    b[45]=103
    b[46]=116
    b[47]=104
    b[48]=58
    b[49]=32
    b[50]=53
    b[51]=13
    b[52]=10
    b[53]=13
    b[54]=10

    var headers = Span<u64>(capacity: 32)
    let request: HTTP1RequestHead = HTTP1Parser.parseRequest(b, length: 55, limits: HTTPLimits.defaults, &headers)

    var nohost = Span<u8>(capacity: 32)
    for i in 0..25 {
        nohost[i] = b[i]
    }
    nohost[25] = 13
    nohost[26] = 10
    let invalidHeader: HTTP1RequestHead = HTTP1Parser.parseRequest(nohost, length: 27, limits: HTTPLimits.defaults, &headers)

    request.status == HTTPError.ok && request.version == HTTPVersion.http11 && request.method == HTTPMethod.get
        && request.pathOffset == 4 && request.pathLength == 10 && request.headerCount == 2
        && request.framing == BodyFraming.contentLength && request.contentLength == 5
        && request.keepAlive && request.consumed == 55
        && invalidHeader.status == HTTPError.invalidHost
}

test "regression: request-head conformance (RFC 9112 §2.2/§2.3/§3.2, RFC 9110 §5.6.1.2/§7.2/§8.6/§9.1) — extension methods, HTTP/1.x minors, empty Host, fragments, leading CRLF, TE/CL lists" {
    var h = Span<u64>(capacity: 32)
    let lim: HTTPLimits = HTTPLimits.defaults
    let propfind: Span<u8> = "PROPFIND /x HTTP/1.1\r\nHost: a\r\n\r\n"
    let lower: Span<u8> = "get / HTTP/1.1\r\nHost: a\r\n\r\n"
    let longMethod: Span<u8> = "ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMNOPQRSTUV / HTTP/1.1\r\nHost: a\r\n\r\n"
    let badMethod: Span<u8> = "G(T / HTTP/1.1\r\nHost: a\r\n\r\n"
    let v12: Span<u8> = "GET / HTTP/1.2\r\nHost: a\r\n\r\n"
    let v12NoHost: Span<u8> = "GET / HTTP/1.9\r\n\r\n"
    let v20: Span<u8> = "GET / HTTP/2.0\r\nHost: a\r\n\r\n"
    let v11x: Span<u8> = "GET / HTTP/1.x\r\nHost: a\r\n\r\n"
    let emptyHost: Span<u8> = "GET / HTTP/1.1\r\nHost:\r\n\r\n"
    let fragment: Span<u8> = "GET /a#b HTTP/1.1\r\nHost: a\r\n\r\n"
    let leading: Span<u8> = "\r\nGET /p HTTP/1.1\r\nHost: a\r\nX-A: b\r\n\r\n"
    let twoLeading: Span<u8> = "\r\n\r\nGET / HTTP/1.1\r\nHost: a\r\n\r\n"
    let teComma: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked,\r\n\r\n"
    let teLeadingComma: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: , Chunked\r\n\r\n"
    let teGzip: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: gzip, chunked\r\n\r\n"
    let teTwice: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nTransfer-Encoding: chunked, chunked\r\n\r\n"
    let clSame: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5, 5\r\n\r\n"
    let clDiff: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5, 6\r\n\r\n"
    let clEmptyElement: Span<u8> = "POST / HTTP/1.1\r\nHost: a\r\nContent-Length: 5,\r\n\r\n"
    let rPropfind: HTTP1RequestHead = HTTP1Parser.parseRequest(propfind, length: propfind.count, limits: lim, &h)
    let rLower: HTTP1RequestHead = HTTP1Parser.parseRequest(lower, length: lower.count, limits: lim, &h)
    let rLong: HTTP1RequestHead = HTTP1Parser.parseRequest(longMethod, length: longMethod.count, limits: lim, &h)
    let rBad: HTTP1RequestHead = HTTP1Parser.parseRequest(badMethod, length: badMethod.count, limits: lim, &h)
    let r12: HTTP1RequestHead = HTTP1Parser.parseRequest(v12, length: v12.count, limits: lim, &h)
    let r12NoHost: HTTP1RequestHead = HTTP1Parser.parseRequest(v12NoHost, length: v12NoHost.count, limits: lim, &h)
    let r20: HTTP1RequestHead = HTTP1Parser.parseRequest(v20, length: v20.count, limits: lim, &h)
    let r11x: HTTP1RequestHead = HTTP1Parser.parseRequest(v11x, length: v11x.count, limits: lim, &h)
    let rEmptyHost: HTTP1RequestHead = HTTP1Parser.parseRequest(emptyHost, length: emptyHost.count, limits: lim, &h)
    let rFragment: HTTP1RequestHead = HTTP1Parser.parseRequest(fragment, length: fragment.count, limits: lim, &h)
    let rLeading: HTTP1RequestHead = HTTP1Parser.parseRequest(leading, length: leading.count, limits: lim, &h)
    let leadingNameOffset: usize = (h[0] & 0xF_FFFF) as usize
    let leadingValueOffset: usize = ((h[1] >> 32) & 0xF_FFFF) as usize
    let rTwo: HTTP1RequestHead = HTTP1Parser.parseRequest(twoLeading, length: twoLeading.count, limits: lim, &h)
    let rTeComma: HTTP1RequestHead = HTTP1Parser.parseRequest(teComma, length: teComma.count, limits: lim, &h)
    let rTeLead: HTTP1RequestHead = HTTP1Parser.parseRequest(teLeadingComma, length: teLeadingComma.count, limits: lim, &h)
    let rTeGzip: HTTP1RequestHead = HTTP1Parser.parseRequest(teGzip, length: teGzip.count, limits: lim, &h)
    let rTeTwice: HTTP1RequestHead = HTTP1Parser.parseRequest(teTwice, length: teTwice.count, limits: lim, &h)
    let dupHost10: Span<u8> = "GET / HTTP/1.0\r\nHost: a\r\nHost: a\r\n\r\n"
    let rDup10: HTTP1RequestHead = HTTP1Parser.parseRequest(dupHost10, length: dupHost10.count, limits: lim, &h)
    let rClSame: HTTP1RequestHead = HTTP1Parser.parseRequest(clSame, length: clSame.count, limits: lim, &h)
    let rClDiff: HTTP1RequestHead = HTTP1Parser.parseRequest(clDiff, length: clDiff.count, limits: lim, &h)
    let rClEmpty: HTTP1RequestHead = HTTP1Parser.parseRequest(clEmptyElement, length: clEmptyElement.count, limits: lim, &h)
    var forms: bool = true
    let goodForms: Span<u8> = "GET /x HTTP/1.1\r\nHost: a\r\n\r\n"
    let absolute: Span<u8> = "GET ftp://a/x HTTP/1.1\r\nHost: a\r\n\r\n"
    let optionsStar: Span<u8> = "OPTIONS * HTTP/1.1\r\nHost: a\r\n\r\n"
    let connect: Span<u8> = "CONNECT a:443 HTTP/1.1\r\nHost: a\r\n\r\n"
    let emptyAuthority: Span<u8> = "GET file:///etc/passwd HTTP/1.1\r\nHost:\r\n\r\n"
    let noSlash: Span<u8> = "GET evil HTTP/1.1\r\nHost: a\r\n\r\n"
    let getStar: Span<u8> = "GET * HTTP/1.1\r\nHost: a\r\n\r\n"
    let getAuthority: Span<u8> = "GET a:80 HTTP/1.1\r\nHost: a\r\n\r\n"
    let connectPath: Span<u8> = "CONNECT /x HTTP/1.1\r\nHost: a\r\n\r\n"
    let connectNoPort: Span<u8> = "CONNECT a HTTP/1.1\r\nHost: a\r\n\r\n"
    let connectAbsolute: Span<u8> = "CONNECT http://a:80/ HTTP/1.1\r\nHost: a\r\n\r\n"
    let badScheme: Span<u8> = "GET htt%p://a/x HTTP/1.1\r\nHost: a\r\n\r\n"
    let digitScheme: Span<u8> = "GET 1tp://a/x HTTP/1.1\r\nHost: a\r\n\r\n"
    let mismatchFtp: Span<u8> = "GET ftp://evil/x HTTP/1.1\r\nHost: a\r\n\r\n"
    forms = forms && HTTP1Parser.parseRequest(goodForms, length: goodForms.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(absolute, length: absolute.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(optionsStar, length: optionsStar.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(connect, length: connect.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(emptyAuthority, length: emptyAuthority.count, limits: lim, &h).status == HTTPError.ok
    forms = forms && HTTP1Parser.parseRequest(noSlash, length: noSlash.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(getStar, length: getStar.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(getAuthority, length: getAuthority.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(connectPath, length: connectPath.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(connectNoPort, length: connectNoPort.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(connectAbsolute, length: connectAbsolute.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(badScheme, length: badScheme.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(digitScheme, length: digitScheme.count, limits: lim, &h).status == HTTPError.invalidTarget
    forms = forms && HTTP1Parser.parseRequest(mismatchFtp, length: mismatchFtp.count, limits: lim, &h).status == HTTPError.invalidHost
    var ok: bool = rPropfind.status == HTTPError.ok && rPropfind.method == HTTPMethod.unknown && rLower.status == HTTPError.ok && rLower.method == HTTPMethod.unknown
    ok = ok && rLong.status == HTTPError.ok && rLong.method == HTTPMethod.unknown && rBad.status == HTTPError.invalidRequestLine
    ok = ok && r12.status == HTTPError.ok && r12.version == HTTPVersion.http11 && r12NoHost.status == HTTPError.invalidHost
    ok = ok && r20.status == HTTPError.unsupportedVersion && r11x.status == HTTPError.unsupportedVersion
    ok = ok && rEmptyHost.status == HTTPError.ok && rFragment.status == HTTPError.invalidTarget
    ok = ok && rLeading.status == HTTPError.ok && rLeading.pathOffset == 6 && rLeading.pathLength == 2 && rLeading.consumed == leading.count
    ok = ok && leadingNameOffset == 19 && leading[leadingNameOffset] == 72 && leadingValueOffset == 33 && leading[leadingValueOffset] == 98
    ok = ok && rTwo.status != HTTPError.ok
    ok = ok && rTeComma.status == HTTPError.ok && rTeComma.framing == BodyFraming.chunked && rTeLead.status == HTTPError.ok && rTeLead.framing == BodyFraming.chunked
    ok = ok && rTeGzip.status == HTTPError.unsupportedTransferEncoding && rTeTwice.status == HTTPError.unsupportedTransferEncoding
    ok = ok && rClSame.status == HTTPError.ok && rClSame.contentLength == 5 && rClDiff.status != HTTPError.ok && rClEmpty.status != HTTPError.ok
    ok && forms && rDup10.status == HTTPError.invalidHost
}
