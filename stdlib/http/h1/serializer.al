/// Zero-allocation HTTP/0.9, 1.0 & 1.1 response & client request serializer (`proven`).
///
/// Includes cached 29-byte RFC 9110 `Date:` header (Cowboy-clock pattern via `al.std.time.clock`),
/// fast SWAR status-line emission, and zero-copy payload formatting.
proven mod al.std.http.h1.serializer

use al.std.time.clock
use al.std.http.types

/// Zero-allocation HTTP/1.x wire serializer (`proven`, `no_alloc`, `no_recursion`).
pub struct H1Serializer {
    /// Writes `len` little-endian ASCII bytes from `word` into `out[pos..pos+len)`.
    pub fun put_w(mut out: Span<u8>, at pos: usize, _ word: u64, len n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000 && n <= 8 && pos + n <= out.count
        ensures  result == pos + n
    } {
        for i in 0..n {
            out[pos + i] = ((word >> ((i *% 8) as u64)) & 0xFF) as u8
        }
        pos + n
    }

    /// Writes `src[0..n)` into `out[pos..pos+n)`.
    pub fun put_bytes(mut out: Span<u8>, at pos: usize, _ src: Span<u8>, len n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000 && n <= src.count && n <= 1_000_000 && pos + n <= out.count
        ensures  result == pos + n
    } {
        for i in 0..n {
            out[pos + i] = src[i]
        }
        pos + n
    }

    /// Writes unsigned decimal `v` into `out[pos..)` and returns the new cursor position.
    pub fun put_u64_dec(mut out: Span<u8>, at pos: usize, _ v: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000 && pos + 20 <= out.count
        ensures  result >= pos + 1 && result <= pos + 20
    } {
        if v == 0 {
            out[pos] = 48
            return pos + 1
        }
        var tmp: Span<u8> = StackBuf.alloc(20)
        var x: u64 = v
        tmp[0] = (48 +% ((x % 10) as u32)) as u8
        x = x / 10
        var cnt: usize = 1
        for x > 0 && cnt < 20
        invariant cnt >= 1 && cnt <= 20
        limit 20 - cnt {
            tmp[cnt] = (48 +% ((x % 10) as u32)) as u8
            x = x / 10
            cnt = cnt +% 1
        }
        for i in 0..cnt {
            if pos +% i < out.count && (cnt -% 1 -% i) < tmp.count {
                out[pos +% i] = tmp[cnt -% 1 -% i]
            }
        }
        pos +% cnt
    }

    /// Writes an HTTP/1.1 or HTTP/1.0 status line covering all RFC 9110 §15 fail-closed codes.
    private fun put_status_line(mut out: Span<u8>, at pos: usize, version: u8, status: u16) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 999_900 && pos + 48 <= out.count
        ensures  result >= pos && result <= pos + 48
    } {
        var p: usize = pos
        if version == HttpVersion.http10() {
            let v10: Span<u8> = "HTTP/1.0"
            p = H1Serializer.put_bytes(mut out, at: pos, v10, len: 8)
        } else {
            let v11: Span<u8> = "HTTP/1.1"
            p = H1Serializer.put_bytes(mut out, at: pos, v11, len: 8)
        }
        switch status {
            case 200 { let s: Span<u8> = " 200 OK\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 9) }
            case 400 { let s: Span<u8> = " 400 Bad Request\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 18) }
            case 404 { let s: Span<u8> = " 404 Not Found\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 16) }
            case 408 { let s: Span<u8> = " 408 Request Timeout\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 22) }
            case 413 { let s: Span<u8> = " 413 Content Too Large\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 24) }
            case 414 { let s: Span<u8> = " 414 URI Too Long\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 19) }
            case 431 { let s: Span<u8> = " 431 Headers Too Large\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 24) }
            case 501 { let s: Span<u8> = " 501 Not Implemented\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 22) }
            case 503 { let s: Span<u8> = " 503 Service Unavailable\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 26) }
            case 505 { let s: Span<u8> = " 505 Version Not Supported\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 28) }
            default  { let s: Span<u8> = " 500 Internal Error\r\n"; H1Serializer.put_bytes(mut out, at: p, s, len: 21) }
        }
    }

    /// Writes `Content-Type: <kind>\r\n` (`0 = text/plain`, `1 = application/json`, `2 = application/octet-stream`).
    private fun put_content_type(mut out: Span<u8>, at pos: usize, kind: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 999_900 && pos + 48 <= out.count
        ensures  result >= pos && result <= pos + 48
    } {
        if kind == 1 {
            let ct: Span<u8> = "Content-Type: application/json\r\n"
            return H1Serializer.put_bytes(mut out, at: pos, ct, len: 32)
        }
        if kind == 2 {
            let ct: Span<u8> = "Content-Type: application/octet-stream\r\n"
            return H1Serializer.put_bytes(mut out, at: pos, ct, len: 40)
        }
        let ct: Span<u8> = "Content-Type: text/plain\r\n"
        H1Serializer.put_bytes(mut out, at: pos, ct, len: 26)
    }

    /// Writes `Content-Length: <blen>\r\nDate: <29 bytes>\r\n[Connection: close\r\n]\r\n`.
    private fun put_std_headers(
        mut out: Span<u8>,
        at pos: usize,
        blen: usize,
        _ date29: Span<u8>,
        keep_alive: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 999_800 && date29.count >= 29 && pos + 128 <= out.count
        ensures  result >= pos && result <= pos + 128
    } {
        let cl_h: Span<u8> = "Content-Length: "
        let dt_h: Span<u8> = "\r\nDate: "
        let crlf: Span<u8> = "\r\n"
        var p: usize = H1Serializer.put_bytes(mut out, at: pos, cl_h, len: 16)
        p = H1Serializer.put_u64_dec(mut out, at: p, blen as u64)
        p = H1Serializer.put_bytes(mut out, at: p, dt_h, len: 8)
        p = H1Serializer.put_bytes(mut out, at: p, date29, len: 29)
        p = H1Serializer.put_bytes(mut out, at: p, crlf, len: 2)
        if !keep_alive {
            let cl: Span<u8> = "Connection: close\r\n"
            p = H1Serializer.put_bytes(mut out, at: p, cl, len: 19)
        }
        H1Serializer.put_bytes(mut out, at: p, crlf, len: 2)
    }

    /// Writes HTTP/1.x status line + standard headers directly at `out[off..)` (zero intermediate copy!).
    /// Returns the cursor immediately after `\r\n\r\n` (for HTTP/0.9 returns `off` unchanged).
    pub fun write_head_at(
        mut out: Span<u8>,
        at off: usize,
        version: u8,
        status: u16,
        content_type_kind: u8,
        blen: usize,
        _ date29: Span<u8>,
        keep_alive: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires off <= 990_000 && date29.count >= 29 && off + 256 <= out.count
        ensures  result >= off && result <= off + 256
    } {
        if version == HttpVersion.http09() { return off }
        var p: usize = H1Serializer.put_status_line(mut out, at: off, version: version, status: status)
        p = H1Serializer.put_content_type(mut out, at: p, kind: content_type_kind)
        H1Serializer.put_std_headers(mut out, at: p, blen: blen, date29, keep_alive: keep_alive)
    }

    /// Writes a fail-closed RFC 9110 §15 error response (`Connection: close`, `Content-Length: 0`) at `out[off..)`.
    pub fun write_error_at(
        mut out: Span<u8>,
        at off: usize,
        err_code: u32,
        _ date29: Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires off <= 990_000 && date29.count >= 29 && off + 256 <= out.count
        ensures  result >= off && result <= off + 256
    } {
        H1Serializer.write_head_at(
            mut out, at: off, version: HttpVersion.http11(),
            status: HttpErr.http_status(err_code), content_type_kind: 0,
            blen: 0, date29, keep_alive: false
        )
    }

    /// Serializes a complete HTTP/0.9, HTTP/1.0, or HTTP/1.1 response into `out`.
    pub fun write_response(
        mut out: Span<u8>,
        version: u8,
        status: u16,
        content_type_kind: u8,
        _ date29: Span<u8>,
        keep_alive: bool,
        _ body: Span<u8>,
        body_len blen: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires date29.count >= 29 && blen <= body.count && blen <= 990_000
        requires blen + 256 <= out.count
        ensures  result <= out.count
    } {
        let p: usize = H1Serializer.write_head_at(
            mut out, at: 0, version: version, status: status,
            content_type_kind: content_type_kind, blen: blen, date29, keep_alive: keep_alive
        )
        H1Serializer.put_bytes(mut out, at: p, body, len: blen)
    }

    /// Serializes a client HTTP/1.1 GET or POST request into `out`.
    pub fun write_client_request(
        mut out: Span<u8>,
        method: u8,
        _ path: Span<u8>, path_len plen: usize,
        _ host: Span<u8>, host_len hlen: usize,
        _ body: Span<u8>, body_len blen: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires plen <= path.count && plen <= 4_096 && hlen <= host.count && hlen <= 255
        requires blen <= body.count && blen <= 1_000_000
        requires plen + hlen + blen + 128 <= out.count
        ensures  result <= out.count
    } {
        var p: usize = 0
        if method == HttpMethod.post() {
            p = H1Serializer.put_w(mut out, at: p, 0x2054534F50, len: 5) // "POST "
        } else {
            p = H1Serializer.put_w(mut out, at: p, 0x20544547, len: 4)   // "GET "
        }
        p = H1Serializer.put_bytes(mut out, at: p, path, len: plen)
        p = H1Serializer.put_w(mut out, at: p, 0x54544820, len: 4)       // " HTT"
        p = H1Serializer.put_w(mut out, at: p, 0x0A0D312E312F50, len: 7) // "P/1.1\r\n"
        p = H1Serializer.put_w(mut out, at: p, 0x203A74736F48, len: 6)   // "Host: "
        p = H1Serializer.put_bytes(mut out, at: p, host, len: hlen)
        p = H1Serializer.put_w(mut out, at: p, 0x0A0D, len: 2)
        if blen > 0 {
            p = H1Serializer.put_w(mut out, at: p, 0x2D746E65746E6F43, len: 8)
            p = H1Serializer.put_w(mut out, at: p, 0x203A6874676E654C, len: 8)
            p = H1Serializer.put_u64_dec(mut out, at: p, blen as u64)
            p = H1Serializer.put_w(mut out, at: p, 0x0A0D, len: 2)
        }
        p = H1Serializer.put_w(mut out, at: p, 0x0A0D, len: 2)
        if blen > 0 { p = H1Serializer.put_bytes(mut out, at: p, body, len: blen) }
        p
    }
}

test "H1Serializer writes valid HTTP/1.1 200 OK with RFC 9110 Date and HTTP/0.9 raw body" {
    var date29: Span<u8> = StackBuf.alloc(32)
    let _dn: usize = Clock.format_imf_fixdate(784_111_777, mut date29)
    var body: Span<u8> = StackBuf.alloc(16)
    body[0]=72;body[1]=101;body[2]=108;body[3]=108;body[4]=111 // "Hello"

    var out: Span<u8> = StackBuf.alloc(512)
    let n1: usize = H1Serializer.write_response(
        mut out, version: HttpVersion.http11(), status: 200, content_type_kind: 0,
        date29, keep_alive: true, body, body_len: 5
    )
    var out09: Span<u8> = StackBuf.alloc(32)
    let n09: usize = H1Serializer.write_response(
        mut out09, version: HttpVersion.http09(), status: 200, content_type_kind: 0,
        date29, keep_alive: false, body, body_len: 5
    )
    // Verify HTTP/1.1 starts with "HTTP/1.1 200 OK\r\n" and ends with "Hello"
    let ok1: bool = n1 > 80 && out[0] == 72 && out[9] == 50 && out[10] == 48 && out[11] == 48
        && out[n1 - 5] == 72 && out[n1 - 1] == 111
    let ok09: bool = n09 == 5 && out09[0] == 72 && out09[4] == 111
    ok1 && ok09
}
