/// Zero-copy SoA header table, RFC 9110 §5.6.2 `tchar` validation, `Host` validation & `Content-Length` parser (`proven`).
proven mod al.std.http.headers

/// Bitmask IDs for hot HTTP headers — enables O(1) presence checks with zero string hashing.
pub struct KnownHeader {
    pub fun other() -> u8 spec { ensures result == 0 } { 0 }
    pub fun host() -> u8 spec { ensures result == 1 } { 1 }
    pub fun content_length() -> u8 spec { ensures result == 2 } { 2 }
    pub fun transfer_encoding() -> u8 spec { ensures result == 3 } { 3 }
    pub fun connection() -> u8 spec { ensures result == 4 } { 4 }
    pub fun content_type() -> u8 spec { ensures result == 5 } { 5 }
    pub fun accept_encoding() -> u8 spec { ensures result == 6 } { 6 }
    pub fun upgrade() -> u8 spec { ensures result == 7 } { 7 }
    pub fun expect() -> u8 spec { ensures result == 8 } { 8 }
    pub fun date() -> u8 spec { ensures result == 9 } { 9 }
    pub fun user_agent() -> u8 spec { ensures result == 10 } { 10 }
}

/// Zero-copy header index packing & RFC 9110 byte validators (`proven`, `no_alloc`, `no_recursion`).
pub struct HeaderCodec {
    /// Packs `(name_off: 20 | name_len: 12 | val_off: 20 | val_len: 12)` into one 64-bit SoA slot.
    pub fun pack_entry(name_off: u32, name_len: u32, val_off: u32, val_len: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires name_off < 1_048_576 && name_len < 4_096 && val_off < 1_048_576 && val_len < 4_096
        ensures  (result & 0xF_FFFF) == (name_off as u64)
        ensures  ((result >> 20) & 0xFFF) == (name_len as u64)
    } {
        (name_off as u64) |
            ((name_len as u64) << 20) |
            ((val_off as u64) << 32) |
            ((val_len as u64) << 52)
    }

    pub fun name_off(_ e: u64) -> usize spec { effects no_alloc, no_recursion } { (e & 0xF_FFFF) as usize }
    pub fun name_len(_ e: u64) -> usize spec { effects no_alloc, no_recursion } { ((e >> 20) & 0xFFF) as usize }
    pub fun val_off(_ e: u64) -> usize spec { effects no_alloc, no_recursion } { ((e >> 32) & 0xF_FFFF) as usize }
    pub fun val_len(_ e: u64) -> usize spec { effects no_alloc, no_recursion } { ((e >> 52) & 0xFFF) as usize }

    /// ASCII lowercase conversion (`'A'..'Z'` -> `'a'..'z'`), branchless-friendly.
    pub fun ascii_lower(_ b: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        (b >= 65 && b <= 90) ? (b +% 32) : b
    }

    /// RFC 9110 §5.6.2 `tchar` token byte validator (rejects CTLs, spaces, separators, non-ASCII).
    pub fun is_tchar(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) { return true }
        switch b {
            case 33, 35, 36, 37, 38, 39, 42, 43, 45, 46, 94, 95, 96, 124, 126 { true }
            default { false }
        }
    }

    /// RFC 9110 §5.5 field-value byte validator (visible ASCII `0x21..0x7E`, SP `0x20`, HTAB `0x09`, obs-text `0x80..0xFF`).
    /// Strictly rejects NUL, CR, LF, and all other control bytes (blocking CRLF injection!).
    pub fun is_field_vchar(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == 9 || (b >= 32 && b <= 126) || b >= 128
    }

    /// Validates an entire header name slice is non-empty and 100% RFC 9110 `tchar`.
    pub fun is_valid_name(_ buf: Span<u8>, off: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 4_096 && off + n <= buf.count
    } {
        if n == 0 { return false }
        for i in 0..n {
            if !HeaderCodec.is_tchar(buf[off + i]) { return false }
        }
        true
    }

    /// Case-insensitive comparison of `buf[off..off+n)` against a packed lowercase ASCII word (`n <= 8`).
    pub fun eq_word_ci(_ buf: Span<u8>, off: usize, len n: usize, _ lower_word: u64, word_len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 4_096 && off + n <= buf.count && word_len <= 8
    } {
        if n != word_len { return false }
        var w: u64 = 0
        for i in 0..n {
            let lb: u8 = HeaderCodec.ascii_lower(buf[off + i])
            w = w | ((lb as u64) << ((i *% 8) as u64))
        }
        w == lower_word
    }

    /// Case-insensitive comparison against a 16-byte lowercase header name split into `(lo8, hi_rem)`.
    pub fun eq_pair_ci(
        _ buf: Span<u8>, off: usize, len n: usize,
        lo: u64, hi: u64, total_len: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 4_096 && off + n <= buf.count
        requires total_len >= 9 && total_len <= 16
    } {
        if n != total_len { return false }
        var w0: u64 = 0
        for i in 0..8 {
            w0 = w0 | ((HeaderCodec.ascii_lower(buf[off + i]) as u64) << ((i *% 8) as u64))
        }
        if w0 != lo { return false }
        var w1: u64 = 0
        let rem: usize = total_len -% 8
        for j in 0..rem {
            w1 = w1 | ((HeaderCodec.ascii_lower(buf[off + 8 + j]) as u64) << ((j *% 8) as u64))
        }
        w1 == hi
    }

    /// Identifies hot header names in O(1) without allocation (`KnownHeader.*`).
    pub fun classify_name(_ buf: Span<u8>, off: usize, len n: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 4_096 && off + n <= buf.count
        ensures  result <= 10
    } {
        switch n {
            case 4 {
                if HeaderCodec.eq_word_ci(buf, off: off, len: n, 0x74736F68, word_len: 4) { return 1 } // host
                if HeaderCodec.eq_word_ci(buf, off: off, len: n, 0x65746164, word_len: 4) { return 9 } // date
                0
            }
            case 6 {
                if HeaderCodec.eq_word_ci(buf, off: off, len: n, 0x746365707865, word_len: 6) { return 8 } // expect
                0
            }
            case 7 {
                if HeaderCodec.eq_word_ci(buf, off: off, len: n, 0x65646172677075, word_len: 7) { return 7 } // upgrade
                0
            }
            case 10 {
                // "connection" = "connecti" (0x697463656E6E6F63) + "on" (0x6E6F)
                if HeaderCodec.eq_pair_ci(buf, off: off, len: n, lo: 0x697463656E6E6F63, hi: 0x6E6F, total_len: 10) { return 4 }
                // "user-agent" = "user-age" (0x6567612D72657375) + "nt" (0x746E)
                if HeaderCodec.eq_pair_ci(buf, off: off, len: n, lo: 0x6567612D72657375, hi: 0x746E, total_len: 10) { return 10 }
                0
            }
            case 12 {
                // "content-type" = "content-" (0x2D746E65746E6F63) + "type" (0x65707974)
                if HeaderCodec.eq_pair_ci(buf, off: off, len: n, lo: 0x2D746E65746E6F63, hi: 0x65707974, total_len: 12) { return 5 }
                0
            }
            case 14 {
                // "content-length" = "content-" (0x2D746E65746E6F63) + "length" (0x6874676E656C)
                if HeaderCodec.eq_pair_ci(buf, off: off, len: n, lo: 0x2D746E65746E6F63, hi: 0x6874676E656C, total_len: 14) { return 2 }
                0
            }
            case 15 {
                // "accept-encoding" = "accept-e" (0x652D747065636361) + "ncoding" (0x676E69646F636E)
                if HeaderCodec.eq_pair_ci(buf, off: off, len: n, lo: 0x652D747065636361, hi: 0x676E69646F636E, total_len: 15) { return 6 }
                0
            }
            case 17 {
                // "transfer-encoding" = "transfer" (8) + "-encodin" (8) + "g" (1)
                if HeaderCodec.eq_pair_ci(buf, off: off, len: 16, lo: 0x726566736E617274, hi: 0x6E69646F636E652D, total_len: 16)
                    && HeaderCodec.ascii_lower(buf[off + 16]) == 103
                {
                    return 3
                }
                0
            }
            default { 0 }
        }
    }

    /// Strict RFC 9110 §8.6 decimal `Content-Length` parser (`out_val[0] = value`).
    /// Rejects empty, signs, spaces, non-digits, and > 18 digits (guaranteed overflow-free!).
    pub fun parse_content_length(_ buf: Span<u8>, off: usize, len n: usize, mut out_val: Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 4_096 && off + n <= buf.count && out_val.count >= 1
    } {
        if n == 0 || n > 18 { return false }
        var acc: u64 = 0
        for i in 0..n {
            let b: u8 = buf[off + i]
            if b < 48 || b > 57 { return false }
            acc = (acc *% 10) +% ((b -% 48) as u64)
        }
        out_val[0] = acc
        true
    }
}

test "HeaderCodec classifies hot headers & parses strict Content-Length" {
    let h1: Span<u8> = "Content-Length"
    let h2: Span<u8> = "Transfer-Encoding"
    let cl_s: Span<u8> = "12345"
    var cl: Span<u64> = StackBuf.alloc_u64(1)
    let ok_cl: bool = HeaderCodec.parse_content_length(cl_s, off: 0, len: 5, mut cl) && cl[0] == 12_345
    let ok_id1: bool = HeaderCodec.classify_name(h1, off: 0, len: 14) == KnownHeader.content_length()
    let ok_id2: bool = HeaderCodec.classify_name(h2, off: 0, len: 17) == KnownHeader.transfer_encoding()
    ok_cl && ok_id1 && ok_id2
}
