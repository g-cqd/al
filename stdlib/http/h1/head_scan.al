/// `Simd16<u8>` line scanner & RFC 9112 header-section parser (`proven`, zero heap).
proven mod al.std.http.h1.head_scan

use al.std.http.types
use al.std.http.headers
use al.std.http.validation

/// Low-level SIMD CRLF scanner and zero-copy header section parser (`proven`).
pub struct H1Scan {
    /// 16-byte-at-a-time NEON/AVX2 `Simd16<u8>` scan for `'\n'` (`0x0A`) in `buf[start..lim)`.
    pub fun simd_find_lf(_ buf: Span<u8>, from start: usize, lim: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= lim && lim <= buf.count && lim <= 1_000_000
        ensures  result >= start && result <= lim
    } {
        var i: usize = start
        let lf_vec: Simd16<u8> = Simd16<u8>.splat(10)
        for i + 16 <= lim
        invariant i >= start && i <= lim
        limit (lim - i) + 1 {
            let chunk: Simd16<u8> = Simd16<u8>.load(buf, at: i)
            if chunk.eq_mask(lf_vec).any_nonzero() {
                return H1Scan.find_byte(buf, from: i, lim: lim, 10)
            }
            i = i + 16
        }
        if i < start || i > lim { return lim }
        H1Scan.find_byte(buf, from: i, lim: lim, 10)
    }

    /// Scans for `needle` byte in `buf[start..lim)`; returns `lim` if absent.
    pub fun find_byte(_ buf: Span<u8>, from start: usize, lim: usize, _ needle: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= lim && lim <= buf.count && lim <= 1_000_000
        ensures  result >= start && result <= lim
    } {
        var i: usize = start
        for i < lim
        invariant i >= start && i <= lim
        limit (lim -% i) +% 1 {
            if buf[i] == needle { return i }
            i = i +% 1
        }
        lim
    }

    /// Checks exact 8-byte `"HTTP/1.1"` or `"HTTP/1.0"` via 1 SWAR u64 compare.
    pub fun parse_version8(_ buf: Span<u8>, off: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && off + 8 <= buf.count
        ensures  result <= 2 || result == 255
    } {
        var w: u64 = 0
        for i in 0..8 {
            w = w | ((buf[off + i] as u64) << ((i *% 8) as u64))
        }
        if w == 0x312E312F50545448 { return HttpVersion.http11() }
        if w == 0x302E312F50545448 { return HttpVersion.http10() }
        255
    }

    private fun trim_ows_start(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && end <= 1_000_000
        ensures  result >= start && result <= end
    } {
        var p: usize = start
        for p < end
        invariant p >= start && p <= end
        limit (end -% p) +% 1 {
            let b: u8 = buf[p]
            if b != 32 && b != 9 { return p }
            p = p +% 1
        }
        end
    }

    private fun trim_ows_end(_ buf: Span<u8>, start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && end <= 1_000_000
        ensures  result >= start && result <= end
    } {
        var e: usize = end
        for e > start
        invariant e >= start && e <= end
        limit (e -% start) +% 1 {
            let b: u8 = buf[e - 1]
            if b != 32 && b != 9 { return e }
            e = e - 1
        }
        start
    }

    private fun check_val_chars(_ buf: Span<u8>, off: usize, len n: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000 && n <= 65_536 && off + n <= buf.count
    } {
        for i in 0..n {
            if !HeaderCodec.is_field_vchar(buf[off + i]) { return false }
        }
        true
    }

    private fun update_known(
        _ buf: Span<u8>,
        kid: u8,
        val_off: usize,
        val_len: usize,
        mut meta: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires val_off <= 990_000 && val_len <= 4_095 && val_off + val_len <= buf.count && meta.count >= 9
    } {
        switch kid {
            case 1 {
                if !FieldValidation.is_valid_host(buf, off: val_off, len: val_len) { return HttpErr.invalid_host() }
                meta[1] = meta[1] +% 1
                meta[7] = val_off as u64
                meta[8] = val_len as u64
            }
            case 2 {
                var parsed_cl: Span<u64> = StackBuf.alloc_u64(1)
                if !HeaderCodec.parse_content_length(buf, off: val_off, len: val_len, mut parsed_cl) {
                    return HttpErr.invalid_cl()
                }
                if meta[2] > 0 && meta[4] != parsed_cl[0] { return HttpErr.duplicate_cl() }
                meta[2] = meta[2] +% 1
                meta[4] = parsed_cl[0]
            }
            case 3 {
                if meta[3] > 0 || !HeaderCodec.eq_word_ci(buf, off: val_off, len: val_len, 0x64656B6E756863, word_len: 7) {
                    return HttpErr.unsupported_te()
                }
                meta[3] = meta[3] +% 1
            }
            case 4 {
                meta[5] = meta[5] | FieldValidation.scan_connection_flags(buf, off: val_off, len: val_len)
            }
            default {}
        }
        HttpErr.ok()
    }

    private fun parse_one_header(
        _ buf: Span<u8>,
        pos: usize,
        line_end: usize,
        idx: u32,
        mut headers_out: Span<u64>,
        mut meta: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires pos < line_end && line_end <= buf.count && line_end <= 990_000 && meta.count >= 9
    } {
        if buf[pos] == 32 || buf[pos] == 9 { return HttpErr.obs_fold() }
        let colon: usize = H1Scan.find_byte(buf, from: pos, lim: line_end, 58)
        if colon == line_end || colon == pos { return HttpErr.invalid_header_name() }
        let nlen: usize = colon - pos
        if nlen > 4_095 || !HeaderCodec.is_valid_name(buf, off: pos, len: nlen) {
            return HttpErr.invalid_header_name()
        }
        let vs: usize = H1Scan.trim_ows_start(buf, from: colon + 1, end: line_end)
        let ve: usize = H1Scan.trim_ows_end(buf, start: vs, end: line_end)
        let vlen: usize = ve - vs
        if vlen > 4_095 || !H1Scan.check_val_chars(buf, off: vs, len: vlen) {
            return HttpErr.invalid_header_value()
        }
        if (idx as usize) < headers_out.count && pos < 1_048_576 && vs < 1_048_576 {
            headers_out[idx as usize] = HeaderCodec.pack_entry(
                name_off: pos as u32, name_len: nlen as u32, val_off: vs as u32, val_len: vlen as u32
            )
        }
        let kid: u8 = HeaderCodec.classify_name(buf, off: pos, len: nlen)
        H1Scan.update_known(buf, kid: kid, val_off: vs, val_len: vlen, mut meta)
    }

    /// Parses RFC 9112 header section starting at `start` into SoA `headers_out` and `meta[0..9)`.
    pub fun parse_headers(
        _ buf: Span<u8>,
        from start: usize,
        lim: usize,
        limits: HttpLimits,
        mut headers_out: Span<u64>,
        mut meta: Span<u64>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= lim && lim <= buf.count && lim <= 990_000 && meta.count >= 9
    } {
        var pos: usize = start
        var hcnt: u32 = 0
        for pos < lim
        invariant pos >= start && pos <= lim
        limit (lim -% pos) +% 1 {
            let lf: usize = H1Scan.simd_find_lf(buf, from: pos, lim: lim)
            if lf == lim { return HttpErr.incomplete() }
            if lf == pos || buf[lf - 1] != 13 { return HttpErr.invalid_header_value() }
            let line_end: usize = lf - 1
            if line_end == pos {
                meta[0] = hcnt as u64
                meta[6] = (lf +% 1) as u64
                return HttpErr.ok()
            }
            if line_end - pos > (limits.max_field_bytes as usize) { return HttpErr.field_too_large() }
            if hcnt >= limits.max_header_count { return HttpErr.too_many_headers() }
            let rc: u32 = H1Scan.parse_one_header(
                buf, pos: pos, line_end: line_end, idx: hcnt, mut headers_out, mut meta
            )
            if rc != HttpErr.ok() { return rc }
            hcnt = hcnt +% 1
            pos = lf +% 1
        }
        HttpErr.incomplete()
    }
}
