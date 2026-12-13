/// Strict RFC 9110 / RFC 9112 / RFC 3986 validators (`AemiHTTP` security parity, 100% `proven`).
///
/// Covers request-target injection filtering, strict `Host = uri-host [ ":" port ]` (including
/// bracketed IPv6 literals and port `<= 65535`), `absolute-form` authority-vs-`Host` matching
/// (rejecting `@` userinfo per RFC 9110 §4.2.4), and comma-separated `Connection:` option scanning.
proven mod al.std.http.validation

use al.std.http.headers

/// Strict zero-allocation RFC 9110 / 9112 security validators (`proven`, `no_alloc`, `no_recursion`).
pub struct FieldValidation {
    /// RFC 9112 §3.2 request-target validation: non-empty visible ASCII (`0x21..0x7E`, no CTLs/SP/DEL).
    pub fun is_valid_request_target(_ buf: Span<u8>, off: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= buf.len
    } {
        if n == 0 { return false }
        for i in 0..n {
            let b: u8 = buf[off + i]
            if b <= 32 || b >= 127 { return false }
        }
        true
    }

    /// Validates an optional numeric TCP port slice `buf[off..off+n)` (`0..=65535`, digits only).
    pub fun is_valid_port(_ buf: Span<u8>, off: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_255 && n <= 255 && off + n <= buf.len
    } {
        if n == 0 || n > 5 { return false }
        var acc: u32 = 0
        for i in 0..n {
            let b: u8 = buf[off + i]
            if b < 48 || b > 57 { return false }
            acc = (acc *% 10) +% ((b -% 48) as u32)
        }
        acc <= 65_535
    }

    private fun is_ipv6_byte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 48 && b <= 57) || (b >= 65 && b <= 70) || (b >= 97 && b <= 102) || b == 58 || b == 46
    }

    private fun is_reg_host_byte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b > 32 && b < 127 && b != 64 && b != 47 && b != 63 && b != 35 && b != 92 && b != 91 && b != 93
    }

    /// Validates bracketed IPv6 literal `[::1]` with optional `:port` (RFC 3986 §3.2.2).
    private fun is_valid_ipv6_host(_ buf: Span<u8>, off: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n >= 1 && n <= 255 && off + n <= buf.len
    } {
        var close: usize = n
        for i in 1..n {
            if buf[off + i] == 93 { close = i; break }
            if !FieldValidation.is_ipv6_byte(buf[off + i]) { return false }
        }
        if close <= 1 || close >= n { return false }
        if close + 1 == n { return true }
        if buf[off + close + 1] != 58 { return false }
        let port_start: usize = close + 2
        if port_start > n { return false }
        FieldValidation.is_valid_port(buf, off: off + port_start, len: n - port_start)
    }

    /// RFC 9110 §7.2 / RFC 3986 §3.2.2 strict `Host = uri-host [ ":" port ]` validator.
    /// Rejects empty, whitespace, CTLs, `@`, `/`, `?`, `#`, `\`, duplicate `:`, and invalid/overflow ports.
    pub fun is_valid_host(_ buf: Span<u8>, off: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 4_096 && off + n <= buf.len
    } {
        if n == 0 || n > 255 { return false }
        if buf[off] == 91 { return FieldValidation.is_valid_ipv6_host(buf, off: off, len: n) }
        var colon: usize = n
        for i in 0..n {
            let b: u8 = buf[off + i]
            if b == 58 {
                if colon != n { return false }
                colon = i
            } else if !FieldValidation.is_reg_host_byte(b) {
                return false
            }
        }
        if colon == 0 { return false }
        if colon < n {
            let port_start: usize = colon + 1
            return FieldValidation.is_valid_port(buf, off: off + port_start, len: n - port_start)
        }
        true
    }

    /// Detects `http://` (returns 7) or `https://` (returns 8) scheme prefix; `0` otherwise.
    private fun http_scheme_len(_ buf: Span<u8>, off: usize, len n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= buf.len
        ensures  result == 0 || (result >= 7 && result <= 8 && result <= n)
    } {
        if n < 7 { return 0 }
        if HeaderCodec.ascii_lower(buf[off]) != 104 { return 0 }
        if HeaderCodec.eq_word_ci(buf, off: off, len: 7, 0x2F2F3A70747468, word_len: 7) { return 7 }
        if n >= 8 && HeaderCodec.eq_word_ci(buf, off: off, len: 8, 0x2F2F3A7370747468, word_len: 8) { return 8 }
        0
    }

    /// RFC 9112 §3.2.2: if request-target is `http://` or `https://` (`absolute-form`), rejects `@`
    /// userinfo (RFC 9110 §4.2.4) and verifies authority matches `Host` case-insensitively.
    pub fun absolute_target_matches_host(
        _ buf: Span<u8>,
        target_off: usize,
        target_len: usize,
        host_off: usize,
        host_len: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires target_off <= 1_000_000 && target_len <= 65_536 && target_off + target_len <= buf.len
        requires host_off <= 1_000_000 && host_len <= 4_096 && host_off + host_len <= buf.len
    } {
        let auth_start: usize = FieldValidation.http_scheme_len(buf, off: target_off, len: target_len)
        if auth_start == 0 { return true }
        var auth_end: usize = auth_start
        for i in auth_start..target_len {
            let c: u8 = buf[target_off + i]
            if c == 47 || c == 63 || c == 35 { break }
            if c == 64 { return false }
            auth_end = i + 1
        }
        if auth_end <= auth_start || auth_end > target_len { return false }
        let alen: usize = auth_end - auth_start
        if alen != host_len { return false }
        for i in 0..alen {
            if HeaderCodec.ascii_lower(buf[target_off + auth_start + i]) != HeaderCodec.ascii_lower(buf[host_off + i]) {
                return false
            }
        }
        true
    }

    private fun match_conn_token(_ buf: Span<u8>, off: usize, len n: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_004_096 && n <= 4_096 && off + n <= buf.len
    } {
        if n == 5 && off <= 1_000_000 && HeaderCodec.eq_word_ci(buf, off: off, len: 5, 0x65736F6C63, word_len: 5) {
            return 1
        }
        if n == 10 && off <= 1_000_000 && HeaderCodec.eq_pair_ci(
            buf, off: off, len: 10, lo: 0x696C612D7065656B, hi: 0x6576, total_len: 10
        ) {
            return 2
        }
        0
    }

    /// RFC 9110 §7.6.1 comma-separated `Connection:` option scanner (`bit 0 = close`, `bit 1 = keep-alive`).
    pub fun scan_connection_flags(_ buf: Span<u8>, off: usize, len n: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires off <= 990_000 && n <= 4_096 && off + n <= buf.len
    } {
        var flags: u64 = 0
        var tok_start: usize = 0
        for i in 0..n invariant tok_start <= i {
            if buf[off + i] == 44 {
                flags = flags | FieldValidation.classify_trimmed_conn(buf, off: off, from: tok_start, to: i)
                tok_start = i + 1
            }
        }
        if tok_start < n {
            flags = flags | FieldValidation.classify_trimmed_conn(buf, off: off, from: tok_start, to: n)
        }
        flags
    }

    private fun classify_trimmed_conn(_ buf: Span<u8>, off: usize, from s0: usize, to e0: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires off <= 990_000 && s0 <= e0 && e0 <= 4_096 && off + e0 <= buf.len
    } {
        var ts: usize = s0
        for i in s0..e0 invariant ts <= e0 {
            let c: u8 = buf[off + i]
            if c != 32 && c != 9 { break }
            ts = i + 1
        }
        var te: usize = e0
        for _ in 0..e0 invariant te <= e0 {
            if te <= ts { break }
            let c: u8 = buf[off + (te - 1)]
            if c != 32 && c != 9 { break }
            te = te - 1
        }
        if te <= ts || te > e0 || ts > e0 { return 0 }
        FieldValidation.match_conn_token(buf, off: off + ts, len: te - ts)
    }
}

test "FieldValidation validates IPv6 Host, rejects bad port, matches absolute-form & scans Connection tokens" {
    var b: Span<u8> = StackBuf.alloc(64)
    // "[::1]:8080" at 0..10
    b[0]=91;b[1]=58;b[2]=58;b[3]=49;b[4]=93;b[5]=58;b[6]=56;b[7]=48;b[8]=56;b[9]=48
    // "a:99999" at 10..17 (port > 65535 -> invalid)
    b[10]=97;b[11]=58;b[12]=57;b[13]=57;b[14]=57;b[15]=57;b[16]=57
    // "keep-alive, close" at 20..37
    b[20]=107;b[21]=101;b[22]=101;b[23]=112;b[24]=45;b[25]=97;b[26]=108;b[27]=105;b[28]=118;b[29]=101
    b[30]=44;b[31]=32;b[32]=99;b[33]=108;b[34]=111;b[35]=115;b[36]=101
    // "http://x.com/p" at 40..54, host "X.COM" at 55..60
    b[40]=104;b[41]=116;b[42]=116;b[43]=112;b[44]=58;b[45]=47;b[46]=47;b[47]=120;b[48]=46;b[49]=99;b[50]=111;b[51]=109;b[52]=47;b[53]=112
    b[55]=88;b[56]=46;b[57]=67;b[58]=79;b[59]=77

    FieldValidation.is_valid_host(b, off: 0, len: 10)
        && !FieldValidation.is_valid_host(b, off: 10, len: 7)
        && FieldValidation.scan_connection_flags(b, off: 20, len: 17) == 3
        && FieldValidation.absolute_target_matches_host(b, target_off: 40, target_len: 14, host_off: 55, host_len: 5)
        && !FieldValidation.absolute_target_matches_host(b, target_off: 40, target_len: 14, host_off: 0, host_len: 5)
}
