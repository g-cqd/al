/// Core HTTP/0.9, 1.0, 1.1, 2 & 3 currency types, error codes, limits & `RollingRateBudget` (`proven`).
proven mod al.std.http.types

/// Wire protocol version constants shared by HTTP/0.9, 1.0, 1.1, 2 & 3 servers and clients.
pub struct HttpVersion {
    pub fun http09() -> u8 spec { ensures result == 0 } { 0 }
    pub fun http10() -> u8 spec { ensures result == 1 } { 1 }
    pub fun http11() -> u8 spec { ensures result == 2 } { 2 }
    pub fun http2() -> u8 spec { ensures result == 3 } { 3 }
    pub fun http3() -> u8 spec { ensures result == 4 } { 4 }
}

/// HTTP request method codes with O(1) SWAR recognition (RFC 9110 §9).
pub struct HttpMethod {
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
    pub fun parse(_ buf: Span<u8>, off: usize, len n: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 16 && off + n <= buf.count
        ensures  result <= 9
    } {
        if n < 3 || n > 7 { return 0 }
        var w: u64 = 0
        for i in 0..n {
            w = w | ((buf[off + i] as u64) << ((i *% 8) as u64))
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
pub struct HttpErr {
    pub fun ok() -> u32 spec { ensures result == 0 } { 0 }
    pub fun incomplete() -> u32 spec { ensures result == 1 } { 1 }
    pub fun bad_request_line() -> u32 spec { ensures result == 2 } { 2 }
    pub fun unsupported_version() -> u32 spec { ensures result == 3 } { 3 }
    pub fun http09_disabled() -> u32 spec { ensures result == 4 } { 4 }
    pub fun invalid_header_name() -> u32 spec { ensures result == 5 } { 5 }
    pub fun invalid_header_value() -> u32 spec { ensures result == 6 } { 6 }
    pub fun too_many_headers() -> u32 spec { ensures result == 7 } { 7 }
    pub fun headers_too_large() -> u32 spec { ensures result == 8 } { 8 }
    pub fun invalid_host() -> u32 spec { ensures result == 9 } { 9 }
    pub fun smuggling_cl_te() -> u32 spec { ensures result == 10 } { 10 }
    pub fun duplicate_cl() -> u32 spec { ensures result == 11 } { 11 }
    pub fun invalid_cl() -> u32 spec { ensures result == 12 } { 12 }
    pub fun unsupported_te() -> u32 spec { ensures result == 13 } { 13 }
    pub fun body_too_large() -> u32 spec { ensures result == 14 } { 14 }
    pub fun bad_chunk() -> u32 spec { ensures result == 15 } { 15 }
    pub fun h2c_preface() -> u32 spec { ensures result == 16 } { 16 }
    pub fun request_line_too_long() -> u32 spec { ensures result == 17 } { 17 }
    pub fun obs_fold() -> u32 spec { ensures result == 18 } { 18 }
    pub fun invalid_target() -> u32 spec { ensures result == 19 } { 19 }
    pub fun field_too_large() -> u32 spec { ensures result == 20 } { 20 }
    pub fun request_timeout() -> u32 spec { ensures result == 21 } { 21 }

    /// Maps a fail-closed HTTP/1.1 parse/timeout error to its RFC 9110 §15 status code (`AemiHTTP` parity).
    pub fun http_status(_ err: u32) -> u16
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
    pub fun content_length() -> u8 spec { ensures result == 1 } { 1 }
    pub fun chunked() -> u8 spec { ensures result == 2 } { 2 }
    pub fun until_eof() -> u8 spec { ensures result == 3 } { 3 }
}

/// Hard protocol & resource bounds enforced before buffering any request payload (`AemiHTTP` parity).
pub struct HttpLimits {
    pub let max_request_line: u32
    pub let max_header_count: u32
    pub let max_header_bytes: u32
    pub let max_field_bytes: u32
    pub let max_body_bytes: u64
    pub let allow_http09: bool

    pub fun defaults() -> HttpLimits
    spec {
        effects no_alloc, no_recursion
        ensures result.max_request_line == 8_192 && result.max_header_count == 100
        ensures result.max_header_bytes == 65_536 && result.max_field_bytes == 8_192 && !result.allow_http09
    } {
        HttpLimits(
            max_request_line: 8_192,
            max_header_count: 100,
            max_header_bytes: 65_536,
            max_field_bytes: 8_192,
            max_body_bytes: 16_777_216,
            allow_http09: false
        )
    }

    pub fun with_http09_enabled() -> HttpLimits
    spec {
        effects no_alloc, no_recursion
        ensures result.allow_http09
    } {
        HttpLimits(
            max_request_line: 8_192,
            max_header_count: 100,
            max_header_bytes: 65_536,
            max_field_bytes: 8_192,
            max_body_bytes: 16_777_216,
            allow_http09: true
        )
    }
}

/// Two-slot rolling-window rate budget defending against Rapid Reset (CVE-2023-44487),
/// CONTINUATION floods (CVE-2024-27316), and QUIC control-frame floods (`proven`).
pub struct RollingRateBudget {
    pub let limit_per_window: u32
    pub let window_ns: u64
    pub var window_start_ns: u64
    pub var current_count: u32
    pub var prev_count: u32

    pub fun make(limit_per_window: u32, window_ns: u64, now_ns: u64) -> RollingRateBudget
    spec {
        effects no_alloc, no_recursion
        requires limit_per_window >= 1 && window_ns >= 1
        ensures  result.current_count == 0 && result.prev_count == 0
    } {
        RollingRateBudget(
            limit_per_window: limit_per_window,
            window_ns: window_ns,
            window_start_ns: now_ns,
            current_count: 0,
            prev_count: 0
        )
    }

    /// Consumes `cost` events at `now_ns`; returns `true` iff within budget (fails closed on overflow).
    pub fun consume(mut self, cost: u32, now_ns: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.window_ns >= 1 && self.limit_per_window >= 1
    } {
        if now_ns >= self.window_start_ns {
            let elapsed: u64 = now_ns -% self.window_start_ns
            if elapsed >= self.window_ns {
                let windows: u64 = elapsed / self.window_ns
                self.prev_count = windows == 1 ? self.current_count : 0
                self.current_count = 0
                self.window_start_ns = now_ns -% (elapsed % self.window_ns)
            }
        }
        let next: u64 = (self.current_count as u64) +% (cost as u64)
        if next > (self.limit_per_window as u64) {
            return false
        }
        self.current_count = next as u32
        true
    }
}

test "HttpMethod SWAR parser and RollingRateBudget flood defense" {
    var b: Span<u8> = StackBuf.alloc(16)
    b[0] = 71; b[1] = 69; b[2] = 84 // GET
    b[3] = 80; b[4] = 79; b[5] = 83; b[6] = 84 // POST
    let m1: u8 = HttpMethod.parse(b, off: 0, len: 3)
    let m2: u8 = HttpMethod.parse(b, off: 3, len: 4)

    var budget: RollingRateBudget = RollingRateBudget.make(limit_per_window: 2, window_ns: 1_000, now_ns: 100)
    let a1: bool = budget.consume(cost: 1, now_ns: 200)
    let a2: bool = budget.consume(cost: 1, now_ns: 300)
    let a3: bool = !budget.consume(cost: 1, now_ns: 400) // exceeded!
    let a4: bool = budget.consume(cost: 1, now_ns: 1_200) // new window resets!
    m1 == HttpMethod.get() && m2 == HttpMethod.post() && a1 && a2 && a3 && a4
}
