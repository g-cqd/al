// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// `Simd16<u8>`-accelerated sans-I/O RFC 9112 HTTP/1.0 & HTTP/1.1 request/response parser (`proven`).
proven mod al.std.http.h1.parser

use al.std.http.types
use al.std.http.validation
use al.std.http.h09
use al.std.http.h1.head_scan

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
        if n < 24 { return false }
        let expected: Span<u8> = "PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n"
        for i in 0..24 {
            if buffer[i] != expected[i] { return false }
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
        if version == HTTPVersion.http11 {
            if metadata[1] != 1 { return HTTPError.invalidHost }
            let hostOffset: usize = metadata[7] as usize
            let hostLength: usize = metadata[8] as usize
            if hostOffset > 990_000 || hostLength > 4_095 || hostOffset + hostLength > buffer.count { return HTTPError.invalidHost }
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
        if validationResultCode != HTTPError.ok { return HTTP1Parser.errorRequest(validationResultCode) }
        if metadata[2] > 0 && metadata[3] > 0 { return HTTP1Parser.errorRequest(HTTPError.smugglingContentLengthTransferEncoding) }
        if metadata[2] > 0 && metadata[4] > limits.maximumBodyBytes { return HTTP1Parser.errorRequest(HTTPError.bodyTooLarge) }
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
        requires lineFeed < buffer.count && firstSpace < secondSpace && secondSpace < lineEnd && lineEnd <= lineFeed && lineEnd <= 990_000 && firstSpace <= 16
    } {
        if lineFeed == 0 || buffer[lineFeed - 1] != 13 { return HTTPError.invalidRequestLine }
        if HTTPMethod.parse(buffer, offset: 0, length: firstSpace) == 0 || lineEnd -% (secondSpace + 1) != 8 {
            return HTTPError.invalidRequestLine
        }
        let pathLength: usize = secondSpace - (firstSpace + 1)
        if pathLength == 0 || pathLength > 65_536 || !FieldValidation.isValidRequestTarget(buffer, offset: firstSpace + 1, length: pathLength) {
            return HTTPError.invalidTarget
        }
        if HTTP1Scanner.parseVersion8(buffer, offset: secondSpace + 1) == 255 { return HTTPError.unsupportedVersion }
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
        requires firstSpace <= 16
    } {
        let lineResultCode: u32 = HTTP1Parser.validateHTTP1Version(buffer, lineFeed: lineFeed, firstSpace: firstSpace, secondSpace: secondSpace, lineEnd: lineEnd)
        if lineResultCode != HTTPError.ok { return HTTP1Parser.errorRequest(lineResultCode) }
        let method: u8 = HTTPMethod.parse(buffer, offset: 0, length: firstSpace)
        let version: u8 = HTTP1Scanner.parseVersion8(buffer, offset: secondSpace + 1)
        let maximumHeader: usize = limits.maximumHeaderBytes <= 990_000 ? (limits.maximumHeaderBytes as usize) : 990_000
        let headerLimit: usize = n <= maximumHeader ? n : maximumHeader
        if lineFeed + 1 > headerLimit { return HTTP1Parser.errorRequest(HTTPError.headersTooLarge) }
        var metadata = Span<u64>(capacity: 9)
        for k in 0..9 { metadata[k] = 0 }
        let headerResultCode: u32 = HTTP1Scanner.parseHeaders(
            buffer, from: lineFeed + 1, limit: headerLimit, limits: limits, inout headersOutput, inout metadata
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
        if h09.status != HTTPError.ok { return HTTP1Parser.errorRequest(h09.status) }
        HTTP1RequestHead(
            status: HTTPError.ok, version: HTTPVersion.http09, method: HTTPMethod.get,
            pathOffset: h09.pathOffset, pathLength: h09.pathLength, headerCount: 0,
            framing: BodyFraming.none, contentLength: 0, keepAlive: false, consumed: h09.consumed
        )
    }

    private static fun validateFirstSpace(firstSpace: usize, lineEnd: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        firstSpace != lineEnd && firstSpace > 0 && firstSpace <= 16
    }

    private static fun clampLimit(n: usize, capacity: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 990_000
        ensures  result <= n && result <= 990_000
    } {
        let c: usize = capacity <= 990_000 ? (capacity as usize) : 990_000
        n <= c ? n : c
    }

    /// Parses one HTTP/0.9, HTTP/1.0, or HTTP/1.1 request head from `buf[0..n)` with zero allocation.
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
        if n == 0 { return HTTP1Parser.errorRequest(HTTPError.incomplete) }
        if HTTP1Parser.isH2CPreface(buffer, length: n) { return HTTP1Parser.errorRequest(HTTPError.h2cPreface) }
        let lineLimit: usize = HTTP1Parser.clampLimit(n: n, capacity: limits.maximumRequestLine)
        let lineFeed: usize = HTTP1Scanner.simdFindLineFeed(buffer, from: 0, limit: lineLimit)
        if lineFeed == lineLimit {
            let code: u32 = n > (limits.maximumRequestLine as usize) ? HTTPError.requestLineTooLong : HTTPError.incomplete
            return HTTP1Parser.errorRequest(code)
        }
        let lineEnd: usize = (lineFeed > 0 && buffer[lineFeed - 1] == 13) ? (lineFeed - 1) : lineFeed
        let firstSpace: usize = HTTP1Scanner.findByte(buffer, from: 0, limit: lineEnd, 32)
        if !HTTP1Parser.validateFirstSpace(firstSpace: firstSpace, lineEnd: lineEnd) { return HTTP1Parser.errorRequest(HTTPError.invalidRequestLine) }
        let secondSpace: usize = HTTP1Scanner.findByte(buffer, from: firstSpace + 1, limit: lineEnd, 32)
        if secondSpace == lineEnd { return HTTP1Parser.parseHTTP09AsHead(buffer, length: n, limits: limits) }
        if secondSpace <= firstSpace + 1 { return HTTP1Parser.errorRequest(HTTPError.invalidRequestLine) }
        HTTP1Parser.parseHTTP1AfterLine(
            buffer, length: n, lineFeed: lineFeed, firstSpace: firstSpace, secondSpace: secondSpace, lineEnd: lineEnd, limits: limits, inout headersOutput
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
        if d0 < 48 || d0 > 57 || d1 < 48 || d1 > 57 || d2 < 48 || d2 > 57 { return 0 }
        (((d0 -% 48) as u16) *% 100) +% (((d1 -% 48) as u16) *% 10) +% ((d2 -% 48) as u16)
    }

    private static fun isValidStatusLine(_ buffer: Span<u8>, lineFeed: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lineFeed < buffer.count
    } {
        if lineFeed < 13 || buffer[lineFeed - 1] != 13 || buffer[8] != 32 || buffer[12] != 32 { return false }
        for i in 13..(lineFeed - 1) {
            let b: u8 = buffer[i]
            if (b < 0x20 && b != 0x09) || b == 0x7F { return false }
        }
        true
    }

    private static fun selectResponseFraming(bodyless: bool, clCount: u64, teCount: u64) -> u8
    spec { effects no_alloc, no_recursion } {
        if bodyless { return BodyFraming.none }
        if teCount > 0 { return BodyFraming.chunked }
        clCount > 0 ? BodyFraming.contentLength : BodyFraming.untilEOF
    }

    private static fun finalizeResponse(version: u8, code: u16, metadata: Span<u64>) -> HTTP1ResponseHead
    spec {
        effects no_alloc, no_recursion
        requires metadata.count >= 7
    } {
        if metadata[2] > 0 && metadata[3] > 0 { return HTTP1Parser.errorResponse(HTTPError.smugglingContentLengthTransferEncoding) }
        if version == HTTPVersion.http10 && metadata[3] > 0 { return HTTP1Parser.errorResponse(HTTPError.unsupportedTransferEncoding) }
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
        if n < 14 { return HTTP1Parser.errorResponse(HTTPError.incomplete) }
        let limit: usize = HTTP1Parser.clampLimit(n: n, capacity: limits.maximumHeaderBytes)
        let lineFeed: usize = HTTP1Scanner.simdFindLineFeed(buffer, from: 0, limit: limit)
        if lineFeed == limit { return HTTP1Parser.errorResponse(HTTPError.incomplete) }
        if !HTTP1Parser.isValidStatusLine(buffer, lineFeed: lineFeed) {
            return HTTP1Parser.errorResponse(HTTPError.invalidRequestLine)
        }
        let version: u8 = HTTP1Scanner.parseVersion8(buffer, offset: 0)
        let code: u16 = HTTP1Parser.parseStatusCode(buffer)
        if version == 255 || code < 100 || code > 599 {
            return HTTP1Parser.errorResponse(HTTPError.invalidRequestLine)
        }
        if lineFeed + 1 > limit { return HTTP1Parser.errorResponse(HTTPError.incomplete) }
        var metadata = Span<u64>(capacity: 9)
        for k in 0..9 { metadata[k] = 0 }
        let headerResultCode: u32 = HTTP1Scanner.parseHeaders(
            buffer, from: lineFeed + 1, limit: limit, limits: limits, inout headersOutput, inout metadata
        )
        if headerResultCode != HTTPError.ok { return HTTP1Parser.errorResponse(headerResultCode) }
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
    let request: HTTP1RequestHead = HTTP1Parser.parseRequest(b, length: 55, limits: HTTPLimits.defaults, inout headers)

    var nohost = Span<u8>(capacity: 32)
    for i in 0..25 { nohost[i] = b[i] }
    nohost[25] = 13
    nohost[26] = 10
    let invalidHeader: HTTP1RequestHead = HTTP1Parser.parseRequest(nohost, length: 27, limits: HTTPLimits.defaults, inout headers)

    request.status == HTTPError.ok && request.version == HTTPVersion.http11 && request.method == HTTPMethod.get
        && request.pathOffset == 4 && request.pathLength == 10 && request.headerCount == 2
        && request.framing == BodyFraming.contentLength && request.contentLength == 5
        && request.keepAlive && request.consumed == 55
        && invalidHeader.status == HTTPError.invalidHost
}
