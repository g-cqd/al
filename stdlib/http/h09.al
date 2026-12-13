/// Sans-I/O RFC 1945 §4.1 & §6 HTTP/0.9 parser & serializer (`proven`, strict opt-in gate).
///
/// Security invariant: HTTP/0.9 MUST remain disabled by default (`limits.allow_http09 == false`)
/// to prevent downgrade / response-splitting smuggling against HTTP/1.1 proxies.
proven mod al.std.http.h09

use al.std.http.types

/// Parsed HTTP/0.9 Simple-Request result (`GET <SP> <request-URI> <CRLF|LF>`).
pub struct H09Request {
    pub let status: u32
    pub let path_off: usize
    pub let path_len: usize
    pub let consumed: usize
}

/// Sans-I/O HTTP/0.9 request parser, raw response writer & client request encoder (`proven`).
pub struct Http09 {
    private fun find_lf(_ buf: Span<u8>, lim: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires lim <= buf.count && lim <= 1_000_000
        ensures  result <= lim
    } {
        for i in 0..lim {
            if buf[i] == 10 { return i }
        }
        lim
    }

    private fun is_valid_h09_path(_ buf: Span<u8>, off: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 1_000_000 && off + n <= buf.count
    } {
        for j in 0..n {
            let b: u8 = buf[off + j]
            if b <= 32 || b >= 127 { return false }
        }
        true
    }

    private fun is_get_prefix(_ buf: Span<u8>, line_end: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires line_end <= buf.count
    } {
        line_end >= 5 && buf[0] == 71 && buf[1] == 69 && buf[2] == 84 && buf[3] == 32
    }

    /// Parses an HTTP/0.9 Simple-Request from `buf[0..n)`.
    /// Rejects non-`GET`, rejects empty paths, rejects any second SP (HTTP/1.x version token),
    /// and fails closed with `HttpErr.http09_disabled()` unless `allow_http09 == true`.
    pub fun parse_request(_ buf: Span<u8>, len n: usize, allow_http09: bool, max_line: u32) -> H09Request
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && n <= 1_000_000
    } {
        if !allow_http09 {
            return H09Request(status: HttpErr.http09_disabled(), path_off: 0, path_len: 0, consumed: 0)
        }
        let scan_lim: usize = n <= (max_line as usize) ? n : (max_line as usize)
        let lf_pos: usize = Http09.find_lf(buf, lim: scan_lim)
        if lf_pos == scan_lim {
            let st: u32 = n > (max_line as usize) ? HttpErr.bad_request_line() : HttpErr.incomplete()
            return H09Request(status: st, path_off: 0, path_len: 0, consumed: 0)
        }
        let line_end: usize = (lf_pos > 0 && buf[lf_pos - 1] == 13) ? (lf_pos - 1) : lf_pos
        if !Http09.is_get_prefix(buf, line_end: line_end) {
            return H09Request(status: HttpErr.bad_request_line(), path_off: 0, path_len: 0, consumed: 0)
        }
        let path_len: usize = line_end - 4
        if !Http09.is_valid_h09_path(buf, off: 4, len: path_len) {
            return H09Request(status: HttpErr.bad_request_line(), path_off: 0, path_len: 0, consumed: 0)
        }
        H09Request(status: HttpErr.ok(), path_off: 4, path_len: path_len, consumed: lf_pos + 1)
    }

    /// Encodes an HTTP/0.9 client Simple-Request (`GET <path>\r\n`) into `out`.
    pub fun write_client_request(_ path: Span<u8>, path_len plen: usize, mut out: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires plen <= path.count && plen <= 8_192 && plen + 6 <= out.count
        ensures  result == plen + 6
    } {
        out[0] = 71; out[1] = 69; out[2] = 84; out[3] = 32 // "GET "
        for i in 0..plen { out[4 + i] = path[i] }
        out[4 + plen] = 13 // '\r'
        out[5 + plen] = 10 // '\n'
        plen + 6
    }

    /// Writes an HTTP/0.9 raw response body (no status line, no headers — pure RFC 1945 §6).
    pub fun write_response_body(_ body: Span<u8>, body_len blen: usize, mut out: Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires blen <= body.count && blen <= out.count && blen <= 1_000_000
        ensures  result == blen
    } {
        for i in 0..blen { out[i] = body[i] }
        blen
    }
}

test "Http09 enforces opt-in gate, parses GET /index and rejects HTTP/1.1 line" {
    var path: Span<u8> = StackBuf.alloc(6)
    path[0]=47;path[1]=105;path[2]=110;path[3]=100;path[4]=101;path[5]=120 // "/index"
    var req: Span<u8> = StackBuf.alloc(32)
    let rlen: usize = Http09.write_client_request(path, path_len: 6, mut req)

    let denied: H09Request = Http09.parse_request(req, len: rlen, allow_http09: false, max_line: 1024)
    let parsed: H09Request = Http09.parse_request(req, len: rlen, allow_http09: true, max_line: 1024)

    // "GET / HTTP/1.1\r\n" has a second space -> must be rejected by Http09!
    var h1: Span<u8> = StackBuf.alloc(16)
    h1[0]=71;h1[1]=69;h1[2]=84;h1[3]=32;h1[4]=47;h1[5]=32;h1[6]=72;h1[7]=13;h1[8]=10
    let bad: H09Request = Http09.parse_request(h1, len: 9, allow_http09: true, max_line: 1024)

    denied.status == HttpErr.http09_disabled()
        && parsed.status == HttpErr.ok() && parsed.path_off == 4 && parsed.path_len == 6 && parsed.consumed == 12
        && bad.status == HttpErr.bad_request_line()
}
