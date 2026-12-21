// style:disable:file lint cyclomatic_complexity -- RFC 8259 SIMD string/number/literal lexer scanners.
/// Pure-`al` SIMD-accelerated RFC 8259 JSON lexical scanners (`proven`, `no_alloc`, `no_recursion`).
proven mod al.std.encoding.json.json_scan

use al.std.text.ascii
use al.std.text.utf8

/// Low-level RFC 8259 whitespace, string, number, and literal scanners used by [[JSONTape]].
pub struct JSONScan {
    /// Skips RFC 8259 whitespace (`SP`, `HTAB`, `LF`, `CR`) using a 16-byte `Simd16<u8>` fast-path
    /// before falling back to scalar tail checks (Langdale & Lemire `simdjson` Stage-1 technique).
    pub static fun skipWhitespace(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        let vSp = Simd16<u8>.splat(' ')
        let vTab = Simd16<u8>.splat('\t')
        let vLf = Simd16<u8>.splat('\n')
        let vCr = Simd16<u8>.splat('\r')
        let vAll = Simd16<u8>.splat(0xFF)
        for p + 16 <= end invariant p >= start && p <= end limit end - p {
            let chunk = Simd16<u8>.load(buf, at: p)
            let isWS: Simd16<u8> = chunk.eq_mask(vSp) | chunk.eq_mask(vTab) | chunk.eq_mask(vLf) | chunk.eq_mask(vCr)
            if (isWS ^ vAll).any_nonzero() {
                break
            }
            p += 16
        }
        if p < start || p > end {
            return start
        }
        for p < end && ASCII.isJSONSpace(buf[p]) invariant p >= start && p <= end limit end - p {
            p = p + 1
        }
        p
    }

    /// Advances past 16-byte blocks of plain unescaped JSON string bytes (no `"`, no `\`, no control `< 0x20`).
    /// Uses unsigned SIMD range/equality masks (`Simd16<u8>`, zero allocations, verified bounds).
    pub static fun skipPlainStringBytes(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        let vQuote = Simd16<u8>.splat('"')
        let vSlash = Simd16<u8>.splat('\\')
        let vCtrlMask = Simd16<u8>.splat(0xE0)
        let vZero = Simd16<u8>.zero()
        for p + 16 <= end invariant p >= start && p <= end limit end - p {
            let chunk = Simd16<u8>.load(buf, at: p)
            let special: Simd16<u8> = chunk.eq_mask(vQuote) | chunk.eq_mask(vSlash) | (chunk & vCtrlMask).eq_mask(vZero)
            if special.any_nonzero() {
                break
            }
            p += 16
        }
        p < start ? start : (p > end ? end : p)
    }

    /// Scans a string from its opening quote; returns `(endIndexAfterQuote << 1) | hasEscape`, or `0` if invalid.
    pub static fun scanString(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 1) > (start as u64) + 1 && (result >> 1) <= (end as u64))
    } {
        var p: usize = JSONScan.skipPlainStringBytes(buf, from: start + 1, end: end)
        var escaped: u64 = 0
        for p < end invariant p >= start + 1 && p <= end && escaped <= 1 limit end - p {
            let c: u8 = buf[p]
            if c == '"' {
                return (((p + 1) as u64) << 1) | escaped
            }
            if c < 0x20 {
                return 0
            }
            if c == '\\' {
                escaped = 1
                if p + 1 >= end {
                    return 0
                }
                let e: u8 = buf[p + 1]
                if e == 'u' {
                    if p + 5 >= end {
                        return 0
                    }
                    if !ASCII.isHexDigit(buf[p + 2]) || !ASCII.isHexDigit(buf[p + 3]) || !ASCII.isHexDigit(buf[p + 4]) || !ASCII.isHexDigit(buf[p + 5]) {
                        return 0
                    }
                    let unit: u32 = (ASCII.hexValue(buf[p + 2]) << 12) | (ASCII.hexValue(buf[p + 3]) << 8) | (ASCII.hexValue(buf[p + 4]) << 4) | ASCII.hexValue(buf[p + 5])
                    if unit >= 0xDC00 && unit <= 0xDFFF {
                        return 0
                    }
                    p = p + 6
                    if unit >= 0xD800 && unit <= 0xDBFF {
                        if p + 5 >= end || buf[p] != '\\' || buf[p + 1] != 'u' {
                            return 0
                        }
                        if !ASCII.isHexDigit(buf[p + 2]) || !ASCII.isHexDigit(buf[p + 3]) || !ASCII.isHexDigit(buf[p + 4]) || !ASCII.isHexDigit(buf[p + 5]) {
                            return 0
                        }
                        let low: u32 = (ASCII.hexValue(buf[p + 2]) << 12) | (ASCII.hexValue(buf[p + 3]) << 8) | (ASCII.hexValue(buf[p + 4]) << 4) | ASCII.hexValue(buf[p + 5])
                        if low < 0xDC00 || low > 0xDFFF {
                            return 0
                        }
                        p = p + 6
                    }
                } else if e == '"' || e == '\\' || e == '/' || e == 'b' || e == 'f' || e == 'n' || e == 'r' || e == 't' {
                    p = p + 2
                } else {
                    return 0
                }
                p = JSONScan.skipPlainStringBytes(buf, from: p, end: end)
            } else {
                p = p + 1
            }
        }
        0
    }

    /// Scans a number; returns `(endIndex << 1) | isInteger`, or `0` if invalid.
    pub static fun scanNumber(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 1) > (start as u64) && (result >> 1) <= (end as u64))
    } {
        var p: usize = start
        var integer: u64 = 1
        if p < end && buf[p] == '-' {
            p = p + 1
        }
        if p >= end {
            return 0
        }
        if buf[p] == '0' {
            p = p + 1
        } else if buf[p] >= '1' && buf[p] <= '9' {
            p = p + 1
            for p < end && buf[p] >= '0' && buf[p] <= '9' invariant p >= start + 1 && p <= end limit end - p {
                p = p + 1
            }
        } else {
            return 0
        }
        if p < end && buf[p] == '.' {
            integer = 0
            p = p + 1
            let fractionStart: usize = p
            for p < end && buf[p] >= '0' && buf[p] <= '9' invariant p >= start + 1 && p <= end limit end - p {
                p = p + 1
            }
            if p == fractionStart {
                return 0
            }
        }
        if p < end && (buf[p] == 'e' || buf[p] == 'E') {
            integer = 0
            p = p + 1
            if p < end && (buf[p] == '+' || buf[p] == '-') {
                p = p + 1
            }
            let exponentStart: usize = p
            for p < end && buf[p] >= '0' && buf[p] <= '9' invariant p >= start + 1 && p <= end limit end - p {
                p = p + 1
            }
            if p == exponentStart {
                return 0
            }
        }
        ((p as u64) << 1) | integer
    }

    /// Matches `true`/`false`/`null` at `start`; returns `(endIndex << 4) | kind`, or `0` if none matches.
    pub static fun scanLiteral(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 4) > (start as u64) && (result >> 4) <= (end as u64) && (result >> 4) <= (start as u64) + 5)
    } {
        if start + 4 <= end && buf[start] == 't' && buf[start + 1] == 'r' && buf[start + 2] == 'u' && buf[start + 3] == 'e' {
            return (((start + 4) as u64) << 4) | 2
        }
        if start + 5 <= end && buf[start] == 'f' && buf[start + 1] == 'a' && buf[start + 2] == 'l' && buf[start + 3] == 's' && buf[start + 4] == 'e' {
            return (((start + 5) as u64) << 4) | 1
        }
        if start + 4 <= end && buf[start] == 'n' && buf[start + 1] == 'u' && buf[start + 2] == 'l' && buf[start + 3] == 'l' {
            return (((start + 4) as u64) << 4) | 8
        }
        0
    }
}

suite "JSONScan RFC 8259 Numbers & Literals" {
    test "scanNumber distinguishes integers vs floats/exponents and rejects malformed numbers" {
        let sInt: Span<u8> = "-42,"
        let rInt: u64 = JSONScan.scanNumber(sInt, from: 0, end: sInt.count)
        expect((rInt >> 1) == 3 && (rInt & 1) == 1)

        let sFlt: Span<u8> = "3.14e-2}"
        let rFlt: u64 = JSONScan.scanNumber(sFlt, from: 0, end: sFlt.count)
        expect((rFlt >> 1) == 7 && (rFlt & 1) == 0)

        let badDot: Span<u8> = "12.}"
        expect(JSONScan.scanNumber(badDot, from: 0, end: badDot.count) == 0)

        let badExp: Span<u8> = "1e+}"
        expect(JSONScan.scanNumber(badExp, from: 0, end: badExp.count) == 0)

        let litT: Span<u8> = "true,"
        let litF: Span<u8> = "false]"
        let litN: Span<u8> = "null}"
        expect(JSONScan.scanLiteral(litT, from: 0, end: litT.count) == ((4 << 4) | 2))
        expect(JSONScan.scanLiteral(litF, from: 0, end: litF.count) == ((5 << 4) | 1))
        expect(JSONScan.scanLiteral(litN, from: 0, end: litN.count) == ((4 << 4) | 8))
    }
}
