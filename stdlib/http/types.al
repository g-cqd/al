/// Core HTTP/0.9, 1.0, 1.1, 2 & 3 currency types, error codes, limits & `RollingRateBudget` (`proven`).
proven mod al.std.http.types

/// Wire protocol version constants shared by HTTP/0.9, 1.0, 1.1, 2 & 3 servers and clients.
pub struct HTTPVersion {
    pub fun http09() -> u8 spec { ensures result == 0 } { 0 }
    pub fun http10() -> u8 spec { ensures result == 1 } { 1 }
    pub fun http11() -> u8 spec { ensures result == 2 } { 2 }
    pub fun http2() -> u8 spec { ensures result == 3 } { 3 }
    pub fun http3() -> u8 spec { ensures result == 4 } { 4 }
}

/// HTTP request method codes with O(1) SWAR recognition (RFC 9110 §9).
pub struct HTTPMethod {
    pub fun unknown() -> u8 spec { ensures result == 0 } { 0 }
    pub fun get() -> u8 spec { ensures result == 1 } { 1 }
    pub fun head() -> u8 spec { ensures result == 2 } { 2 }
    pub fun post() -> u8 spec { ensures result == 3 } { 3 }
    pub fun put() -> u8 spec { ensures result == 4 } { 4 }
    pub fun delete() -> u8 spec { ensures result == 5 } { 5 }
    pub fun options() -> u8 spec { ensures result == 6 } { 6 }
    pub fun patch() -> u8 spec { ensures result == 7 } { 7 }
    pub fun connect() -> u8 spec { ensures result == 8 } { 8 }
    pub fun trace() -> u8 spec { ensures result == 9 } { 9 }

    /// Classifies `buf[off..off+len)` into a known `HttpMethod` code in O(1) via packed SWAR word.
    pub fun parse(_ buffer: Span<u8>, offset: usize, length n: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && n <= 16 && offset + n <= buffer.count
        ensures  result <= 9
    } {
        if n < 3 || n > 7 { return 0 }
        var w: u64 = 0
        for i in 0..n {
            w = w | ((buffer[offset + i] as u64) << ((i *% 8) as u64))
        }
        switch w {
            case 0x544547           { 1 } // GET
            case 0x44414548         { 2 } // HEAD
            case 0x54534F50         { 3 } // POST
            case 0x545550           { 4 } // PUT
            case 0x4554454C4544     { 5 } // DELETE
            case 0x534E4F4954504F   { 6 } // OPTIONS
            case 0x4843544150       { 7 } // PATCH
            case 0x5443454E4E4F43   { 8 } // CONNECT
            case 0x4543415254       { 9 } // TRACE
            default                 { 0 }
        }
    }
}

/// Parse & protocol status codes (0 = OK, 1 = INCOMPLETE, >= 2 = fail-closed protocol errors).
pub struct HTTPError {
    pub fun ok() -> u32 spec { ensures result == 0 } { 0 }
    pub fun incomplete() -> u32 spec { ensures result == 1 } { 1 }
    pub fun invalidRequestLine() -> u32 spec { ensures result == 2 } { 2 }
    pub fun unsupportedVersion() -> u32 spec { ensures result == 3 } { 3 }
    pub fun http09Disabled() -> u32 spec { ensures result == 4 } { 4 }
    pub fun invalidHeaderName() -> u32 spec { ensures result == 5 } { 5 }
    pub fun invalidHeaderValue() -> u32 spec { ensures result == 6 } { 6 }
    pub fun tooManyHeaders() -> u32 spec { ensures result == 7 } { 7 }
    pub fun headersTooLarge() -> u32 spec { ensures result == 8 } { 8 }
    pub fun invalidHost() -> u32 spec { ensures result == 9 } { 9 }
    pub fun smugglingContentLengthTransferEncoding() -> u32 spec { ensures result == 10 } { 10 }
    pub fun duplicateContentLength() -> u32 spec { ensures result == 11 } { 11 }
    pub fun invalidContentLength() -> u32 spec { ensures result == 12 } { 12 }
    pub fun unsupportedTransferEncoding() -> u32 spec { ensures result == 13 } { 13 }
    pub fun bodyTooLarge() -> u32 spec { ensures result == 14 } { 14 }
    pub fun invalidChunk() -> u32 spec { ensures result == 15 } { 15 }
    pub fun h2cPreface() -> u32 spec { ensures result == 16 } { 16 }
    pub fun requestLineTooLong() -> u32 spec { ensures result == 17 } { 17 }
    pub fun obsoleteLineFold() -> u32 spec { ensures result == 18 } { 18 }
    pub fun invalidTarget() -> u32 spec { ensures result == 19 } { 19 }
    pub fun fieldTooLarge() -> u32 spec { ensures result == 20 } { 20 }
    pub fun requestTimeout() -> u32 spec { ensures result == 21 } { 21 }

    /// Maps a fail-closed HTTP/1.1 parse/timeout error to its RFC 9110 §15 status code (`AemiHTTP` parity).
    pub fun httpStatus(_ err: u32) -> u16
    spec {
        effects no_alloc, no_recursion
        ensures result >= 400 && result <= 505
    } {
        switch err {
            case 17         { 414 } // request_line_too_long -> 414 URI Too Long
            case 7, 8, 20   { 431 } // too_many_headers / headers_too_large / field_too_large -> 431
            case 14         { 413 } // body_too_large -> 413 Content Too Large
            case 3          { 505 } // unsupported_version -> 505 HTTP Version Not Supported
            case 13         { 501 } // unsupported_te -> 501 Not Implemented (RFC 9112 §6.1)
            case 21         { 408 } // request_timeout -> 408 Request Timeout (Slowloris)
            default         { 400 } // fail-closed 400 Bad Request
        }
    }
}

/// Framing modes resolved by HTTP/0.9, 1.0 & 1.1 parsers (RFC 9112 §6).
pub struct BodyFraming {
    pub fun none() -> u8 spec { ensures result == 0 } { 0 }
    pub fun contentLength() -> u8 spec { ensures result == 1 } { 1 }
    pub fun chunked() -> u8 spec { ensures result == 2 } { 2 }
    pub fun untilEOF() -> u8 spec { ensures result == 3 } { 3 }
}

/// Hard protocol & resource bounds enforced before buffering any request payload (`AemiHTTP` parity).
pub struct HTTPLimits {
    pub let maximumRequestLine: u32
    pub let maximumHeaderCount: u32
    pub let maximumHeaderBytes: u32
    pub let maximumFieldBytes: u32
    pub let maximumBodyBytes: u64
    pub let allowHTTP09: bool

    pub fun defaults() -> HTTPLimits
    spec {
        effects no_alloc, no_recursion
        ensures result.maximumRequestLine == 8_192 && result.maximumHeaderCount == 100
        ensures result.maximumHeaderBytes == 65_536 && result.maximumFieldBytes == 8_192 && !result.allowHTTP09
    } {
        HTTPLimits(
            maximumRequestLine: 8_192,
            maximumHeaderCount: 100,
            maximumHeaderBytes: 65_536,
            maximumFieldBytes: 8_192,
            maximumBodyBytes: 16_777_216,
            allowHTTP09: false
        )
    }

    pub fun withHTTP09Enabled() -> HTTPLimits
    spec {
        effects no_alloc, no_recursion
        ensures result.allowHTTP09
    } {
        HTTPLimits(
            maximumRequestLine: 8_192,
            maximumHeaderCount: 100,
            maximumHeaderBytes: 65_536,
            maximumFieldBytes: 8_192,
            maximumBodyBytes: 16_777_216,
            allowHTTP09: true
        )
    }
}

/// Two-slot rolling-window rate budget defending against Rapid Reset (CVE-2023-44487),
/// CONTINUATION floods (CVE-2024-27316), and QUIC control-frame floods (`proven`).
pub struct RollingRateBudget {
    pub let limitPerWindow: u32
    pub let windowNanoseconds: u64
    pub var windowStartNanoseconds: u64
    pub var currentCount: u32
    pub var previousCount: u32

    pub fun make(limitPerWindow: u32, windowNanoseconds: u64, nowNanoseconds: u64) -> RollingRateBudget
    spec {
        effects no_alloc, no_recursion
        requires limitPerWindow >= 1 && windowNanoseconds >= 1
        ensures  result.currentCount == 0 && result.previousCount == 0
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
    pub fun consume(mut self, cost: u32, nowNanoseconds: u64) -> bool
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
}

test "HttpMethod SWAR parser and RollingRateBudget flood defense" {
    var b = Span<u8>(capacity: 16)
    b[0] = 71
    b[1] = 69
    b[2] = 84 // GET
    b[3] = 80
    b[4] = 79
    b[5] = 83
    b[6] = 84 // POST
    let m1: u8 = HTTPMethod.parse(b, offset: 0, length: 3)
    let m2: u8 = HTTPMethod.parse(b, offset: 3, length: 4)

    var budget: RollingRateBudget = RollingRateBudget.make(limitPerWindow: 2, windowNanoseconds: 1_000, nowNanoseconds: 100)
    let a1: bool = budget.consume(cost: 1, nowNanoseconds: 200)
    let a2: bool = budget.consume(cost: 1, nowNanoseconds: 300)
    let a3: bool = !budget.consume(cost: 1, nowNanoseconds: 400) // exceeded!
    let a4: bool = budget.consume(cost: 1, nowNanoseconds: 1_200) // new window resets!
    m1 == HTTPMethod.get() && m2 == HTTPMethod.post() && a1 && a2 && a3 && a4
}
