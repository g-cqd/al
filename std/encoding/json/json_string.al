// style:disable:file lint function_body_length cyclomatic_complexity -- RFC 8259 §7 escape/surrogate codec.
/// Pure-`al` RFC 8259 §7 JSON string unescaping and minimal escaping (`proven`, `no_alloc`, `no_recursion`).
proven mod al.std.encoding.json.json_string

use al.std.text.ascii

/// JSON string content decoding/encoding (RFC 8259 §7): `\uXXXX` incl. surrogate pairs -> UTF-8, and minimal escaping.
/// Port of AemiJSON's `JSONString` decoded-bytes path; every access is bounds-guarded so it is `proven` stand-alone.
pub struct JSONString {
    /// Reads 4 hex digits at `buf[at..at+4)` (caller guarantees `at + 4 <= buf.count`).
    private static fun hex4(_ buf: Span<u8>, at position: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= buf.count
        ensures result <= 65_535
    } {
        (ASCII.hexValue(buf[position]) << 12) | (ASCII.hexValue(buf[position + 1]) << 8) | (ASCII.hexValue(buf[position + 2]) << 4) | ASCII.hexValue(buf[position + 3])
    }

    /// Appends the UTF-8 encoding of `codePoint` (<= 0x10FFFF) at `out[at..)`; returns the new cursor.
    private static fun putUTF8(out: inout Span<u8>, at position: usize, _ codePoint: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= 1_000_000_000 && position + 4 <= out.count && codePoint <= 1_114_111
        ensures result > position && result <= position + 4
    } {
        if codePoint < 0x80 {
            out[position] = codePoint as u8
            return position + 1
        }
        if codePoint < 0x800 {
            out[position] = (0xC0 | (codePoint >> 6)) as u8
            out[position + 1] = (0x80 | (codePoint & 0x3F)) as u8
            return position + 2
        }
        if codePoint < 0x10000 {
            out[position] = (0xE0 | (codePoint >> 12)) as u8
            out[position + 1] = (0x80 | ((codePoint >> 6) & 0x3F)) as u8
            out[position + 2] = (0x80 | (codePoint & 0x3F)) as u8
            return position + 3
        }
        out[position] = (0xF0 | (codePoint >> 18)) as u8
        out[position + 1] = (0x80 | ((codePoint >> 12) & 0x3F)) as u8
        out[position + 2] = (0x80 | ((codePoint >> 6) & 0x3F)) as u8
        out[position + 3] = (0x80 | (codePoint & 0x3F)) as u8
        position + 4
    }

    /// Decodes the string content `buf[start..end)` (between the quotes, as indexed by `JSONTape`) into `out`.
    /// Returns the decoded byte length, or `out.count + 1` if it does not fit or an escape is malformed.
    /// Lone surrogates decode to U+FFFD.
    pub static fun unescape(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = 0
        var p: usize = start
        for p < end invariant p >= start && p <= end && o <= out.count limit end - p {
            if o + 4 > out.count {
                return out.count + 1
            }
            let c: u8 = buf[p]
            if c != '\\' {
                out[o] = c
                o = o + 1
                p = p + 1
            } else {
                if p + 1 >= end {
                    return out.count + 1
                }
                let e: u8 = buf[p + 1]
                if e == 'u' {
                    if p + 6 > end {
                        return out.count + 1
                    }
                    var cp: u32 = JSONString.hex4(buf, at: p + 2)
                    p = p + 6
                    if cp >= 0xD800 && cp <= 0xDBFF && p + 6 <= end && buf[p] == '\\' && buf[p + 1] == 'u' {
                        let low: u32 = JSONString.hex4(buf, at: p + 2)
                        if low >= 0xDC00 && low <= 0xDFFF {
                            cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
                            p = p + 6
                        }
                    }
                    if cp >= 0xD800 && cp <= 0xDFFF {
                        cp = 0xFFFD
                    }
                    o = JSONString.putUTF8(&out, at: o, cp)
                } else {
                    var r: u8 = e
                    if e == 'b' {
                        r = 8
                    }
                    if e == 'f' {
                        r = 12
                    }
                    if e == 'n' {
                        r = '\n'
                    }
                    if e == 'r' {
                        r = '\r'
                    }
                    if e == 't' {
                        r = '\t'
                    }
                    out[o] = r
                    o = o + 1
                    p = p + 2
                }
            }
        }
        o
    }

    /// Appends `src[0..n)` JSON-escaped (no quotes) at `out[at..)` with the short escapes `\" \\ \b \f \n \r \t` and `\u00xx` for other
    /// controls (the escaping AemiJSON and `JSON.stringify` use); returns the new cursor or `out.count + 1` on overflow.
    pub static fun appendEscaped(out: inout Span<u8>, at position: usize, _ src: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && position <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var p: usize = position
        let hexDigits: Span<u8> = "0123456789abcdef"
        for i in 0..n invariant p >= position && p <= out.count {
            if p + 6 > out.count {
                return out.count + 1
            }
            let c: u8 = src[i]
            if c == '"' || c == '\\' {
                out[p] = '\\'
                out[p + 1] = c
                p = p + 2
            } else if c == '\n' {
                out[p] = '\\'
                out[p + 1] = 'n'
                p = p + 2
            } else if c == '\r' {
                out[p] = '\\'
                out[p + 1] = 'r'
                p = p + 2
            } else if c == '\t' {
                out[p] = '\\'
                out[p + 1] = 't'
                p = p + 2
            } else if c == 8 {
                out[p] = '\\'
                out[p + 1] = 'b'
                p = p + 2
            } else if c == 12 {
                out[p] = '\\'
                out[p + 1] = 'f'
                p = p + 2
            } else if c < 0x20 {
                out[p] = '\\'
                out[p + 1] = 'u'
                out[p + 2] = '0'
                out[p + 3] = '0'
                out[p + 4] = hexDigits[(c >> 4) as usize]
                out[p + 5] = hexDigits[(c & 15) as usize]
                p = p + 6
            } else {
                out[p] = c
                p = p + 1
            }
        }
        p
    }
}

suite "JSONString RFC 8259 Escaping & Unescaping" {
    test "appendEscaped encodes quotes, backslashes, newlines, tabs, and control bytes" {
        let raw: Span<u8> = "a\"b\\c\n\t"
        var out = Span<u8>(capacity: 64)
        let n: usize = JSONString.appendEscaped(&out, at: 0, raw, length: raw.count)
        expect(n == 11)
        expect(out[0] == 'a' && out[1] == '\\' && out[2] == '"')
        expect(out[7] == '\\' && out[8] == 'n' && out[9] == '\\' && out[10] == 't')

        var ctrl = Span<u8>(capacity: 1)
        ctrl[0] = 0x01
        let nCtrl: usize = JSONString.appendEscaped(&out, at: 0, ctrl, length: 1)
        expect(nCtrl == 6 && out[0] == '\\' && out[1] == 'u' && out[4] == '0' && out[5] == '1')
    }
}
