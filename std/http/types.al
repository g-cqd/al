/// Core HTTP/0.9, 1.0, 1.1, 2 & 3 currency types, error codes, limits & `RollingRateBudget` (`proven`).
proven mod al.std.http.types

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Wire protocol version constants shared by HTTP/0.9, 1.0, 1.1, 2 & 3 servers and clients.
pub struct HTTPVersion: Sendable {
    /// Legacy HTTP/0.9 (`0`).
    pub static let http09: u8 = 0
    /// HTTP/1.0 (`1`).
    pub static let http10: u8 = 1
    /// HTTP/1.1 (`2`).
    pub static let http11: u8 = 2
    /// HTTP/2 (`3`).
    pub static let http2: u8 = 3
    /// HTTP/3 over QUIC (`4`).
    pub static let http3: u8 = 4

    /// Returns the canonical wire version name (`"HTTP/0.9"`..`"HTTP/3"`, or `"UNKNOWN"`).
    pub static fun name(_ version: u8) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch version {
            case 0 { b"HTTP/0.9" } case 1 { b"HTTP/1.0" } case 2 { b"HTTP/1.1" }
            case 3 { b"HTTP/2" } case 4 { b"HTTP/3" } default { b"UNKNOWN" }
        }
    }

    /// Streams the HTTP version name directly into `stream` (`0` heap allocs on `TextSpanSink`).
    pub static fun write(to stream: inout some TextOutputStream, _ version: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, HTTPVersion.name(version))
    }

    /// Formats the HTTP version name into a 100% inline SSO `String` (`<= 8 B`, `0` heap allocs!).
    pub static fun toString(_ version: u8) -> String {
        var s = String()
        _ = HTTPVersion.write(to: &s, version)
        s
    }
}

/// HTTP request method codes with O(1) SWAR recognition (RFC 9110 §9).
pub struct HTTPMethod: Sendable {
    /// Unrecognized or extension HTTP method (`0`).
    pub static let unknown: u8 = 0
    /// `GET` method (`1`).
    pub static let get: u8 = 1
    /// `HEAD` method (`2`).
    pub static let head: u8 = 2
    /// `POST` method (`3`).
    pub static let post: u8 = 3
    /// `PUT` method (`4`).
    pub static let put: u8 = 4
    /// `DELETE` method (`5`).
    pub static let delete: u8 = 5
    /// `OPTIONS` method (`6`).
    pub static let options: u8 = 6
    /// `PATCH` method (`7`).
    pub static let patch: u8 = 7
    /// `CONNECT` method (`8`).
    pub static let connect: u8 = 8
    /// `TRACE` method (`9`).
    pub static let trace: u8 = 9

    /// Classifies `buf[off..off+len)` into a known `HttpMethod` code in O(1) via packed SWAR word.
    ///
    /// ```al
    /// var req: Span<u8> = Span<u8>(capacity: 4)
    /// req[0] = 80
    /// req[1] = 79
    /// req[2] = 83
    /// req[3] = 84
    /// HTTPMethod.parse(req, offset: 0, length: 4) == HTTPMethod.post
    /// ```
    pub static fun parse(_ buffer: Span<u8>, offset: usize, length n: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 16 && offset + n <= buffer.count
        ensures result <= 9
    } {
        if n < 3 || n > 7 {
            return 0
        }
        var w: u64 = 0
        for i in 0..n {
            w = w | ((buffer[offset + i] as u64) << ((i *% 8) as u64))
        }
        switch w {
            case 0x544547 { 1 } // GET
            case 0x44414548 { 2 } // HEAD
            case 0x54534F50 { 3 } // POST
            case 0x545550 { 4 } // PUT
            case 0x4554454C4544 { 5 } // DELETE
            case 0x534E4F4954504F { 6 } // OPTIONS
            case 0x4843544150 { 7 } // PATCH
            case 0x5443454E4E4F43 { 8 } // CONNECT
            case 0x4543415254 { 9 } // TRACE
            default { 0 }
        }
    }

    /// Returns the canonical RFC 9110 method name (`"GET"`..`"TRACE"`, or `"UNKNOWN"`).
    pub static fun name(_ method: u8) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch method {
            case 1 { b"GET" } case 2 { b"HEAD" } case 3 { b"POST" } case 4 { b"PUT" }
            case 5 { b"DELETE" } case 6 { b"OPTIONS" } case 7 { b"PATCH" }
            case 8 { b"CONNECT" } case 9 { b"TRACE" } default { b"UNKNOWN" }
        }
    }

    /// Streams the HTTP method name directly into `stream` (`no_alloc`).
    pub static fun write(to stream: inout some TextOutputStream, _ method: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, HTTPMethod.name(method))
    }

    /// Formats the HTTP method name into a 100% inline SSO `String` (`<= 7 B`, `0` heap allocs!).
    pub static fun toString(_ method: u8) -> String {
        var s = String()
        _ = HTTPMethod.write(to: &s, method)
        s
    }
}

/// Parse & protocol status codes (0 = OK, 1 = INCOMPLETE, >= 2 = fail-closed protocol errors).
pub struct HTTPError: Sendable {
    /// Parse succeeded (`0`).
    pub static let ok: u32 = 0
    /// More bytes are required before parsing can complete (`1`).
    pub static let incomplete: u32 = 1
    /// Malformed request or status line (`2`).
    pub static let invalidRequestLine: u32 = 2
    /// Unsupported HTTP protocol version (`3`, maps to 505).
    pub static let unsupportedVersion: u32 = 3
    /// HTTP/0.9 request received while HTTP/0.9 is disabled (`4`).
    pub static let http09Disabled: u32 = 4
    /// Header field name contains invalid `tchar` bytes (`5`).
    pub static let invalidHeaderName: u32 = 5
    /// Header field value contains forbidden control characters (`6`).
    pub static let invalidHeaderValue: u32 = 6
    /// Header count exceeded `HTTPLimits.maximumHeaderCount` (`7`, maps to 431).
    pub static let tooManyHeaders: u32 = 7
    /// Total header section bytes exceeded `HTTPLimits.maximumHeaderBytes` (`8`, maps to 431).
    pub static let headersTooLarge: u32 = 8
    /// Missing, duplicate, or invalid `Host` header (`9`).
    pub static let invalidHost: u32 = 9
    /// Both `Content-Length` and `Transfer-Encoding` present — request smuggling rejected (`10`).
    pub static let smugglingContentLengthTransferEncoding: u32 = 10
    /// Conflicting duplicate `Content-Length` headers (`11`).
    pub static let duplicateContentLength: u32 = 11
    /// Non-numeric or overflowing `Content-Length` value (`12`).
    pub static let invalidContentLength: u32 = 12
    /// Unsupported `Transfer-Encoding` coding (`13`, maps to 501).
    pub static let unsupportedTransferEncoding: u32 = 13
    /// Request body exceeded `HTTPLimits.maximumBodyBytes` (`14`, maps to 413).
    pub static let bodyTooLarge: u32 = 14
    /// Malformed chunked transfer-coding framing (`15`).
    pub static let invalidChunk: u32 = 15
    /// Cleartext HTTP/2 (`h2c`) connection preface detected (`16`).
    pub static let h2cPreface: u32 = 16
    /// Request line exceeded `HTTPLimits.maximumRequestLine` (`17`, maps to 414).
    pub static let requestLineTooLong: u32 = 17
    /// Obsolete `obs-fold` line folding rejected per RFC 9112 §5.2 (`18`).
    pub static let obsoleteLineFold: u32 = 18
    /// Invalid request target URI (`19`).
    pub static let invalidTarget: u32 = 19
    /// Single header field exceeded `HTTPLimits.maximumFieldBytes` (`20`, maps to 431).
    pub static let fieldTooLarge: u32 = 20
    /// Request header or body read timed out (`21`, maps to 408).
    pub static let requestTimeout: u32 = 21
    /// Well-formed request method the server does not implement (`22`, maps to 501; RFC 9110 §9.1).
    pub static let notImplemented: u32 = 22

    /// Maps a fail-closed HTTP/1.1 parse/timeout error to its RFC 9110 §15 status code (`AemiHTTP` parity).
    pub static fun httpStatus(_ err: u32) -> u16
    spec {
        effects no_alloc, no_recursion
        ensures result >= 400 && result <= 505
    } {
        switch err {
            case 17 { 414 } // request_line_too_long -> 414 URI Too Long
            case 7, 8, 20 { 431 } // too_many_headers / headers_too_large / field_too_large -> 431
            case 14 { 413 } // body_too_large -> 413 Content Too Large
            case 3 { 505 } // unsupported_version -> 505 HTTP Version Not Supported
            case 13, 22 { 501 } // unsupported_te / unknown method -> 501 Not Implemented (RFC 9112 §6.1, RFC 9110 §9.1)
            case 21 { 408 } // request_timeout -> 408 Request Timeout (Slowloris)
            default { 400 } // fail-closed 400 Bad Request
        }
    }

    /// Returns the canonical RFC 9110 reason phrase for common HTTP status codes.
    pub static fun statusReason(_ status: u16) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch status {
            case 200 { b"OK" } case 204 { b"No Content" } case 400 { b"Bad Request" }
            case 408 { b"Request Timeout" } case 413 { b"Content Too Large" }
            case 414 { b"URI Too Long" } case 431 { b"Request Header Fields Too Large" }
            case 501 { b"Not Implemented" } case 505 { b"HTTP Version Not Supported" }
            default { b"Unknown" }
        }
    }

    /// Streams `"<code> <Reason>"` (e.g., `"200 OK"`, `"400 Bad Request"`) directly into `stream` (`no_alloc`).
    pub static fun writeStatus(to stream: inout some TextOutputStream, _ status: u16) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeU64(to: &stream, status as u64)
            && TextStreamFmt.writeByte(to: &stream, ' ')
            && TextStreamFmt.writeText(to: &stream, HTTPError.statusReason(status))
    }

    /// Formats `"<code> <Reason>"` into an owned `String` (inline SSO for `"200 OK"`, `"400 Bad Request"`, `0` leaks).
    pub static fun statusString(_ status: u16) -> String {
        var s = String()
        _ = HTTPError.writeStatus(to: &s, status)
        s
    }
}

/// Framing modes resolved by HTTP/0.9, 1.0 & 1.1 parsers (RFC 9112 §6).
pub struct BodyFraming: Sendable {
    /// Message carries no body (`0`).
    pub static let none: u8 = 0
    /// Body length is delimited by `Content-Length` (`1`).
    pub static let contentLength: u8 = 1
    /// Body uses RFC 9112 §7.1 chunked transfer coding (`2`).
    pub static let chunked: u8 = 2
    /// Body extends until connection EOF (`3`, HTTP/1.0 / 0.9 responses).
    pub static let untilEOF: u8 = 3
}

/// Hard protocol & resource bounds enforced before buffering any request payload (`AemiHTTP` parity).
pub struct HTTPLimits: Equatable, TextOutputStreamable, Sendable {
    /// Maximum request-line byte length (`8192` default).
    pub let maximumRequestLine: u32
    /// Maximum number of header fields per message (`100` default).
    pub let maximumHeaderCount: u32
    /// Maximum total header section size in bytes (`65536` default).
    pub let maximumHeaderBytes: u32
    /// Maximum single header field line size in bytes (`8192` default).
    pub let maximumFieldBytes: u32
    /// Maximum payload body size in bytes (`16 MiB` default).
    pub let maximumBodyBytes: u64
    /// Whether legacy HTTP/0.9 simple requests are accepted (`false` by default).
    pub let allowHTTP09: bool

    invariant {
        self.maximumRequestLine >= 1 && self.maximumHeaderCount >= 1
            && self.maximumHeaderBytes >= 1 && self.maximumFieldBytes >= 1
    }

    /// Safe default HTTP limits (8 KiB request line, 100 headers, 64 KiB header block, 16 MiB body, HTTP/0.9 off).
    pub static let defaults: HTTPLimits = HTTPLimits(
        maximumRequestLine: 8_192,
        maximumHeaderCount: 100,
        maximumHeaderBytes: 65_536,
        maximumFieldBytes: 8_192,
        maximumBodyBytes: 16_777_216,
        allowHTTP09: false
    )

    /// Default HTTP limits with legacy HTTP/0.9 requests explicitly enabled.
    pub static let withHTTP09Enabled: HTTPLimits = HTTPLimits(
        maximumRequestLine: 8_192,
        maximumHeaderCount: 100,
        maximumHeaderBytes: 65_536,
        maximumFieldBytes: 8_192,
        maximumBodyBytes: 16_777_216,
        allowHTTP09: true
    )

    /// `TextOutputStreamable`: writes `"HTTPLimits(reqLine=..., headers=..., headerBytes=..., bodyBytes=...)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"HTTPLimits(reqLine=")
            && TextStreamFmt.writeU64(to: &stream, self.maximumRequestLine as u64)
            && TextStreamFmt.writeText(to: &stream, b", headers=")
            && TextStreamFmt.writeU64(to: &stream, self.maximumHeaderCount as u64)
        if !okHead { return false }
        TextStreamFmt.writeText(to: &stream, b", headerBytes=")
            && TextStreamFmt.writeU64(to: &stream, self.maximumHeaderBytes as u64)
            && TextStreamFmt.writeText(to: &stream, b", bodyBytes=")
            && TextStreamFmt.writeU64(to: &stream, self.maximumBodyBytes)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats HTTP resource limits into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

/// Two-slot rolling-window rate budget defending against Rapid Reset (CVE-2023-44487),
/// CONTINUATION floods (CVE-2024-27316), and QUIC control-frame floods (`proven`).
pub struct RollingRateBudget: TextOutputStreamable {
    /// Maximum permitted events per rolling window.
    pub let limitPerWindow: u32
    /// Duration of one rate-limit window in nanoseconds.
    pub let windowNanoseconds: u64
    /// Monotonic start timestamp of the current window in nanoseconds.
    pub var windowStartNanoseconds: u64
    /// Number of events recorded in the current window.
    pub var currentCount: u32
    /// Number of events recorded in the immediately preceding window.
    pub var previousCount: u32

    invariant {
        self.limitPerWindow >= 1 && self.windowNanoseconds >= 1
    }

    /// Creates a new rate budget starting at `nowNanoseconds` with `limitPerWindow` events per `windowNanoseconds`.
    pub init(limitPerWindow: u32, windowNanoseconds: u64, nowNanoseconds: u64)
    spec {
        effects no_alloc, no_recursion
        requires limitPerWindow >= 1 && windowNanoseconds >= 1
        ensures result.currentCount == 0 && result.previousCount == 0
    } {
        RollingRateBudget(
            limitPerWindow: limitPerWindow,
            windowNanoseconds: windowNanoseconds,
            windowStartNanoseconds: nowNanoseconds,
            currentCount: 0,
            previousCount: 0
        )
    }

    /// Consumes `cost` events at `now_ns`; returns `true` iff within budget (fails closed on overflow).
    pub mutating fun consume(cost: u32, nowNanoseconds: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.windowNanoseconds >= 1 && self.limitPerWindow >= 1
    } {
        if nowNanoseconds >= self.windowStartNanoseconds {
            let elapsed: u64 = nowNanoseconds -% self.windowStartNanoseconds
            if elapsed >= self.windowNanoseconds {
                let windows: u64 = elapsed / self.windowNanoseconds
                self.previousCount = windows == 1 ? self.currentCount : 0
                self.currentCount = 0
                self.windowStartNanoseconds = nowNanoseconds -% (elapsed % self.windowNanoseconds)
            }
        }
        let next: u64 = (self.currentCount as u64) +% (cost as u64)
        if next > (self.limitPerWindow as u64) {
            return false
        }
        self.currentCount = next as u32
        true
    }

    /// `TextOutputStreamable`: writes `"RollingRateBudget(current=<c>/<limit>, prev=<p>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"RollingRateBudget(current=")
            && TextStreamFmt.writeU64(to: &stream, self.currentCount as u64)
            && TextStreamFmt.writeByte(to: &stream, '/')
            && TextStreamFmt.writeU64(to: &stream, self.limitPerWindow as u64)
            && TextStreamFmt.writeText(to: &stream, b", prev=")
            && TextStreamFmt.writeU64(to: &stream, self.previousCount as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats rolling rate budget state into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 56)
        _ = self.write(to: &s)
        s
    }
}

test "HttpMethod SWAR parser and RollingRateBudget flood defense" {
    var b = Span<u8>(stack: 16)
    b[0] = 71
    b[1] = 69
    b[2] = 84 // GET
    b[3] = 80
    b[4] = 79
    b[5] = 83
    b[6] = 84 // POST
    let m1: u8 = HTTPMethod.parse(b, offset: 0, length: 3)
    let m2: u8 = HTTPMethod.parse(b, offset: 3, length: 4)

    var budget = RollingRateBudget(limitPerWindow: 2, windowNanoseconds: 1_000, nowNanoseconds: 100)
    let a1: bool = budget.consume(cost: 1, nowNanoseconds: 200)
    let a2: bool = budget.consume(cost: 1, nowNanoseconds: 300)
    let a3: bool = !budget.consume(cost: 1, nowNanoseconds: 400) // exceeded.
    let a4: bool = budget.consume(cost: 1, nowNanoseconds: 1_200) // new window resets.
    expect(m1 == HTTPMethod.get)
    expect(m2 == HTTPMethod.post)
    expect(a1)
    expect(a2)
    expect(a3)
    expect(a4)
}
