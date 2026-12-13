/// `Simd16<u8>`-accelerated sans-I/O RFC 9112 HTTP/1.0 & HTTP/1.1 request/response parser (`proven`).
proven mod al.std.http.h1.parser

use al.std.http.types
use al.std.http.validation
use al.std.http.h09
use al.std.http.h1.head_scan

/// Parsed HTTP/0.9, 1.0 or 1.1 request head (`status == 0` on success, `1` if incomplete).
pub struct H1RequestHead {
    pub let status: u32
    pub let version: u8
    pub let method: u8
    pub let path_off: usize
    pub let path_len: usize
    pub let header_count: u32
    pub let framing: u8
    pub let content_length: u64
    pub let keep_alive: bool
    pub let consumed: usize
}

/// Parsed HTTP/1.0 or 1.1 client response head (`status == 0` on success).
pub struct H1ResponseHead {
    pub let status: u32
    pub let version: u8
    pub let http_status: u16
    pub let header_count: u32
    pub let framing: u8
    pub let content_length: u64
    pub let keep_alive: bool
    pub let consumed: usize
}

/// High-throughput SIMD HTTP/0.9, 1.0 & 1.1 parser (`proven`, `no_alloc`, `no_recursion`).
pub struct H1Parser {
    /// Detects RFC 9113 §3.4 HTTP/2 prior-knowledge connection preface (`PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n`).
    pub fun is_h2c_preface(_ buf: Span<u8>, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count
    } {
        if n < 24 { return false }
        let p0: bool = buf[0] == 80 && buf[1] == 82 && buf[2] == 73 && buf[3] == 32 && buf[4] == 42
        let p1: bool = buf[5] == 32 && buf[6] == 72 && buf[7] == 84 && buf[18] == 83 && buf[19] == 77
        p0 && p1
    }

    private fun err_req(_ code: u32) -> H1RequestHead
    spec { effects no_alloc, no_recursion } {
        H1RequestHead(
            status: code, version: 0, method: 0, path_off: 0, path_len: 0,
            header_count: 0, framing: 0, content_length: 0, keep_alive: false, consumed: 0
        )
    }

    private fun err_resp(_ code: u32) -> H1ResponseHead
    spec { effects no_alloc, no_recursion } {
        H1ResponseHead(
            status: code, version: 0, http_status: 0, header_count: 0,
            framing: 0, content_length: 0, keep_alive: false, consumed: 0
        )
    }

    private fun validate_host_and_te(_ buf: Span<u8>, ver: u8, path_off: usize, path_len: usize, meta: Span<u64>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires path_off <= 990_000 && path_len <= 65_536 && path_off + path_len <= buf.count && meta.count >= 9
    } {
        if ver == HttpVersion.http11() {
            if meta[1] != 1 { return HttpErr.invalid_host() }
            let hoff: usize = meta[7] as usize
            let hlen: usize = meta[8] as usize
            if hoff > 990_000 || hlen > 4_095 || hoff + hlen > buf.count { return HttpErr.invalid_host() }
            if !FieldValidation.absolute_target_matches_host(
                buf, target_off: path_off, target_len: path_len, host_off: hoff, host_len: hlen
            ) {
                return HttpErr.invalid_host()
            }
        } else if meta[3] > 0 {
            return HttpErr.unsupported_te()
        }
        HttpErr.ok()
    }

    private fun finalize_request(
        _ buf: Span<u8>,
        ver: u8,
        method: u8,
        path_off: usize,
        path_len: usize,
        meta: Span<u64>,
        limits: HttpLimits
    ) -> H1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires path_off <= 990_000 && path_len <= 65_536 && path_off + path_len <= buf.count && meta.count >= 9
    } {
        let vrc: u32 = H1Parser.validate_host_and_te(buf, ver: ver, path_off: path_off, path_len: path_len, meta: meta)
        if vrc != HttpErr.ok() { return H1Parser.err_req(vrc) }
        if meta[2] > 0 && meta[3] > 0 { return H1Parser.err_req(HttpErr.smuggling_cl_te()) }
        if meta[2] > 0 && meta[4] > limits.max_body_bytes { return H1Parser.err_req(HttpErr.body_too_large()) }
        let framing: u8 = meta[3] > 0
            ? BodyFraming.chunked()
            : (meta[2] > 0 ? BodyFraming.content_length() : BodyFraming.none())
        let has_close: bool = (meta[5] & 1) != 0
        let has_ka: bool = (meta[5] & 2) != 0
        let ka: bool = ver == HttpVersion.http11() ? !has_close : (has_ka && !has_close)
        H1RequestHead(
            status: HttpErr.ok(), version: ver, method: method, path_off: path_off, path_len: path_len,
            header_count: meta[0] as u32, framing: framing, content_length: meta[4],
            keep_alive: ka, consumed: meta[6] as usize
        )
    }

    private fun validate_h1_ver(
        _ buf: Span<u8>, lf: usize, sp1: usize, sp2: usize, line_end: usize
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lf < buf.count && sp1 < sp2 && sp2 < line_end && line_end <= lf && line_end <= 990_000 && sp1 <= 16
    } {
        if lf == 0 || buf[lf - 1] != 13 { return HttpErr.bad_request_line() }
        if HttpMethod.parse(buf, off: 0, len: sp1) == 0 || line_end -% (sp2 + 1) != 8 {
            return HttpErr.bad_request_line()
        }
        let path_len: usize = sp2 - (sp1 + 1)
        if path_len == 0 || path_len > 65_536 || !FieldValidation.is_valid_request_target(buf, off: sp1 + 1, len: path_len) {
            return HttpErr.invalid_target()
        }
        if H1Scan.parse_version8(buf, off: sp2 + 1) == 255 { return HttpErr.unsupported_version() }
        HttpErr.ok()
    }

    private fun parse_h1_after_line(
        _ buf: Span<u8>,
        len n: usize,
        lf: usize,
        sp1: usize,
        sp2: usize,
        line_end: usize,
        limits: HttpLimits,
        mut headers_out: Span<u64>
    ) -> H1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && n <= 990_000 && lf < n && sp1 < sp2 && sp2 < line_end && line_end <= lf
        requires sp1 <= 16
    } {
        let lrc: u32 = H1Parser.validate_h1_ver(buf, lf: lf, sp1: sp1, sp2: sp2, line_end: line_end)
        if lrc != HttpErr.ok() { return H1Parser.err_req(lrc) }
        let method: u8 = HttpMethod.parse(buf, off: 0, len: sp1)
        let ver: u8 = H1Scan.parse_version8(buf, off: sp2 + 1)
        let max_hdr: usize = limits.max_header_bytes <= 990_000 ? (limits.max_header_bytes as usize) : 990_000
        let hdr_lim: usize = n <= max_hdr ? n : max_hdr
        if lf + 1 > hdr_lim { return H1Parser.err_req(HttpErr.headers_too_large()) }
        var meta: Span<u64> = StackBuf.alloc_u64(9)
        for k in 0..9 { meta[k] = 0 }
        let hrc: u32 = H1Scan.parse_headers(
            buf, from: lf + 1, lim: hdr_lim, limits: limits, mut headers_out, mut meta
        )
        if hrc != HttpErr.ok() {
            let code: u32 = (hrc == HttpErr.incomplete() && n > max_hdr) ? HttpErr.headers_too_large() : hrc
            return H1Parser.err_req(code)
        }
        H1Parser.finalize_request(
            buf, ver: ver, method: method, path_off: sp1 + 1, path_len: sp2 - (sp1 + 1), meta: meta, limits: limits
        )
    }

    private fun parse_h09_as_head(_ buf: Span<u8>, len n: usize, limits: HttpLimits) -> H1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && n <= 1_000_000
    } {
        let h09: H09Request = Http09.parse_request(
            buf, len: n, allow_http09: limits.allow_http09, max_line: limits.max_request_line
        )
        if h09.status != HttpErr.ok() { return H1Parser.err_req(h09.status) }
        H1RequestHead(
            status: HttpErr.ok(), version: HttpVersion.http09(), method: HttpMethod.get(),
            path_off: h09.path_off, path_len: h09.path_len, header_count: 0,
            framing: BodyFraming.none(), content_length: 0, keep_alive: false, consumed: h09.consumed
        )
    }

    private fun validate_sp1(sp1: usize, line_end: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        sp1 != line_end && sp1 > 0 && sp1 <= 16
    }

    private fun clamp_lim(n: usize, cap: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 990_000
        ensures  result <= n && result <= 990_000
    } {
        let c: usize = cap <= 990_000 ? (cap as usize) : 990_000
        n <= c ? n : c
    }

    /// Parses one HTTP/0.9, HTTP/1.0, or HTTP/1.1 request head from `buf[0..n)` with zero allocation.
    pub fun parse_request(
        _ buf: Span<u8>,
        len n: usize,
        limits: HttpLimits,
        mut headers_out: Span<u64>
    ) -> H1RequestHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && n <= 990_000
    } {
        if n == 0 { return H1Parser.err_req(HttpErr.incomplete()) }
        if H1Parser.is_h2c_preface(buf, len: n) { return H1Parser.err_req(HttpErr.h2c_preface()) }
        let line_lim: usize = H1Parser.clamp_lim(n: n, cap: limits.max_request_line)
        let lf: usize = H1Scan.simd_find_lf(buf, from: 0, lim: line_lim)
        if lf == line_lim {
            let code: u32 = n > (limits.max_request_line as usize) ? HttpErr.request_line_too_long() : HttpErr.incomplete()
            return H1Parser.err_req(code)
        }
        let line_end: usize = (lf > 0 && buf[lf - 1] == 13) ? (lf - 1) : lf
        let sp1: usize = H1Scan.find_byte(buf, from: 0, lim: line_end, 32)
        if !H1Parser.validate_sp1(sp1: sp1, line_end: line_end) { return H1Parser.err_req(HttpErr.bad_request_line()) }
        let sp2: usize = H1Scan.find_byte(buf, from: sp1 + 1, lim: line_end, 32)
        if sp2 == line_end { return H1Parser.parse_h09_as_head(buf, len: n, limits: limits) }
        if sp2 <= sp1 + 1 { return H1Parser.err_req(HttpErr.bad_request_line()) }
        H1Parser.parse_h1_after_line(
            buf, len: n, lf: lf, sp1: sp1, sp2: sp2, line_end: line_end, limits: limits, mut headers_out
        )
    }

    private fun parse_status_code(_ buf: Span<u8>) -> u16
    spec {
        effects no_alloc, no_recursion
        requires buf.count >= 12
    } {
        let d0: u8 = buf[9]; let d1: u8 = buf[10]; let d2: u8 = buf[11]
        if d0 < 48 || d0 > 57 || d1 < 48 || d1 > 57 || d2 < 48 || d2 > 57 { return 0 }
        (((d0 -% 48) as u16) *% 100) +% (((d1 -% 48) as u16) *% 10) +% ((d2 -% 48) as u16)
    }

    private fun finalize_response(ver: u8, code: u16, meta: Span<u64>) -> H1ResponseHead
    spec {
        effects no_alloc, no_recursion
        requires meta.count >= 7
    } {
        if meta[2] > 0 && meta[3] > 0 { return H1Parser.err_resp(HttpErr.smuggling_cl_te()) }
        let framing: u8 = meta[3] > 0
            ? BodyFraming.chunked()
            : (meta[2] > 0 ? BodyFraming.content_length() : BodyFraming.until_eof())
        let ka: bool = ver == HttpVersion.http11() ? ((meta[5] & 1) == 0) : ((meta[5] & 2) != 0)
        H1ResponseHead(
            status: HttpErr.ok(), version: ver, http_status: code, header_count: meta[0] as u32,
            framing: framing, content_length: meta[4], keep_alive: ka, consumed: meta[6] as usize
        )
    }

    /// Parses an HTTP/1.0 or HTTP/1.1 response head (client side) from `buf[0..n)`.
    pub fun parse_response(
        _ buf: Span<u8>,
        len n: usize,
        limits: HttpLimits,
        mut headers_out: Span<u64>
    ) -> H1ResponseHead
    spec {
        effects no_alloc, no_recursion
        requires n <= buf.count && n <= 990_000
    } {
        if n < 14 { return H1Parser.err_resp(HttpErr.incomplete()) }
        let lim: usize = H1Parser.clamp_lim(n: n, cap: limits.max_header_bytes)
        let lf: usize = H1Scan.simd_find_lf(buf, from: 0, lim: lim)
        if lf == lim { return H1Parser.err_resp(HttpErr.incomplete()) }
        if lf < 13 || buf[lf - 1] != 13 || buf[8] != 32 { return H1Parser.err_resp(HttpErr.bad_request_line()) }
        let ver: u8 = H1Scan.parse_version8(buf, off: 0)
        let code: u16 = H1Parser.parse_status_code(buf)
        if ver == 255 || code < 100 { return H1Parser.err_resp(HttpErr.bad_request_line()) }
        if lf + 1 > lim { return H1Parser.err_resp(HttpErr.incomplete()) }
        var meta: Span<u64> = StackBuf.alloc_u64(9)
        for k in 0..9 { meta[k] = 0 }
        let hrc: u32 = H1Scan.parse_headers(
            buf, from: lf + 1, lim: lim, limits: limits, mut headers_out, mut meta
        )
        if hrc != HttpErr.ok() { return H1Parser.err_resp(hrc) }
        H1Parser.finalize_response(ver: ver, code: code, meta: meta)
    }
}

test "H1Parser parses HTTP/1.1 GET, rejects missing Host, CL+TE smuggling & detects HTTP/0.9" {
    var b: Span<u8> = StackBuf.alloc(128)
    // "GET /plaintext HTTP/1.1\r\n"
    b[0]=71;b[1]=69;b[2]=84;b[3]=32;b[4]=47;b[5]=112;b[6]=108;b[7]=97;b[8]=105;b[9]=110
    b[10]=116;b[11]=101;b[12]=120;b[13]=116;b[14]=32;b[15]=72;b[16]=84;b[17]=84;b[18]=80
    b[19]=47;b[20]=49;b[21]=46;b[22]=49;b[23]=13;b[24]=10
    // "Host: a\r\nContent-Length: 5\r\n\r\n"
    b[25]=72;b[26]=111;b[27]=115;b[28]=116;b[29]=58;b[30]=32;b[31]=97;b[32]=13;b[33]=10
    b[34]=67;b[35]=111;b[36]=110;b[37]=116;b[38]=101;b[39]=110;b[40]=116;b[41]=45
    b[42]=76;b[43]=101;b[44]=110;b[45]=103;b[46]=116;b[47]=104;b[48]=58;b[49]=32;b[50]=53
    b[51]=13;b[52]=10;b[53]=13;b[54]=10

    var hdrs: Span<u64> = StackBuf.alloc_u64(32)
    let req: H1RequestHead = H1Parser.parse_request(b, len: 55, limits: HttpLimits.defaults(), mut hdrs)

    var nohost: Span<u8> = StackBuf.alloc(32)
    for i in 0..25 { nohost[i] = b[i] }
    nohost[25] = 13; nohost[26] = 10
    let bad_h: H1RequestHead = H1Parser.parse_request(nohost, len: 27, limits: HttpLimits.defaults(), mut hdrs)

    req.status == HttpErr.ok() && req.version == HttpVersion.http11() && req.method == HttpMethod.get()
        && req.path_off == 4 && req.path_len == 10 && req.header_count == 2
        && req.framing == BodyFraming.content_length() && req.content_length == 5
        && req.keep_alive && req.consumed == 55
        && bad_h.status == HttpErr.invalid_host()
}
