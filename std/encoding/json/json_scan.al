/// `al` SIMD-accelerated RFC 8259 JSON lexical scanners (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let src: Span<u8> = "  123"
/// let p: usize = JSONScan.skipWhitespace(src, from: 0, end: src.count)
/// expect(p == 2 && JSONScan.scanNumber(src, from: p, end: src.count) > 0)
/// ```
proven mod al.std.encoding.json.json_scan

use al.std.text.ascii

/// Low-level RFC 8259 whitespace, string, number, and literal scanners used by [[JSONTape]].
pub struct JSONScan: Sendable {
    private static fun skipWhitespaceSlow(_ buf: Span<u8>, from start: usize, end: usize) -> usize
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
            if (isWS ^ vAll).any_nonzero() { break }
            p += 16
        }
        if p < start || p > end { return start }
        for p < end && ASCII.isJSONSpace(buf[p]) invariant p >= start && p <= end limit end - p {
            p += 1
        }
        p
    }

    /// Skips RFC 8259 whitespace (`SP`, `HTAB`, `LF`, `CR`) with a 1-branch non-WS fast-exit
    /// and a 16-byte `Simd16<u8>` fast-path before scalar tail checks.
    @inline(always)
    pub static fun skipWhitespace(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        if start >= end || !ASCII.isJSONSpace(buf[start]) { return start }
        JSONScan.skipWhitespaceSlow(buf, from: start + 1, end: end)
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

    /// Reads 4 hex digits at `buf[position..position+4)`; returns `0x1_0000` if truncated or non-hex.
    private static fun scanHexUnit(_ buf: Span<u8>, at position: usize, end: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires position <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result <= 65_536
    } {
        if position + 4 > end {
            return 65_536
        }
        for i in 0..4 {
            if !ASCII.isHexDigit(buf[position + i]) {
                return 65_536
            }
        }
        (ASCII.hexValue(buf[position]) << 12)
            | (ASCII.hexValue(buf[position + 1]) << 8)
            | (ASCII.hexValue(buf[position + 2]) << 4)
            | ASCII.hexValue(buf[position + 3])
    }

    /// Returns `true` when `byte` is a valid RFC 8259 §7 single-character escape code.
    private static fun isSimpleEscape(_ byte: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        switch byte {
            case '"', '\\', '/', 'b', 'f', 'n', 'r', 't' { true }
            default { false }
        }
    }

    /// Validates the low-surrogate `\uDC00..\uDFFF` pair starting at `nextPos`, returning `nextPos + 6` or `0`.
    private static fun scanLowSurrogate(_ buf: Span<u8>, at nextPos: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nextPos <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || (result > nextPos && result <= end)
    } {
        if nextPos + 6 > end || buf[nextPos] != '\\' || buf[nextPos + 1] != 'u' {
            return 0
        }
        let low: u32 = JSONScan.scanHexUnit(buf, at: nextPos + 2, end: end)
        if low < 0xDC00 || low > 0xDFFF {
            return 0
        }
        nextPos + 6
    }

    /// Validates an escape sequence starting at the backslash `buf[position]`, returning the next index or `0` if invalid.
    private static fun scanEscape(_ buf: Span<u8>, at position: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || (result > position && result <= end)
    } {
        if position + 1 >= end {
            return 0
        }
        let e: u8 = buf[position + 1]
        if e != 'u' {
            return JSONScan.isSimpleEscape(e) ? position + 2 : 0
        }
        let unit: u32 = JSONScan.scanHexUnit(buf, at: position + 2, end: end)
        if unit > 0xFFFF || (unit >= 0xDC00 && unit <= 0xDFFF) {
            return 0
        }
        let nextPos: usize = position + 6
        if unit < 0xD800 || unit > 0xDBFF {
            return nextPos
        }
        JSONScan.scanLowSurrogate(buf, at: nextPos, end: end)
    }

    private static fun scanStringSlow(_ buf: Span<u8>, from p0: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires p0 <= end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        var p: usize = p0 + 16 <= end ? JSONScan.skipPlainStringBytes(buf, from: p0, end: end) : p0
        var escaped: u64 = 0
        for p < end invariant p >= p0 && p <= end && escaped <= 1 limit end - p {
            let c: u8 = buf[p]
            if c == '"' { return (((p + 1) as u64) << 1) | escaped }
            if c < 0x20 { return 0 }
            if c == '\\' {
                escaped = 1
                let nextP: usize = JSONScan.scanEscape(buf, at: p, end: end)
                if nextP == 0 { return 0 }
                p = JSONScan.skipPlainStringBytes(buf, from: nextP, end: end)
            } else {
                p += 1
            }
        }
        0
    }

    /// Scans a string from its opening quote; returns `(endIndexAfterQuote << 1) | hasEscape`, or `0` if invalid.
    /// Fast-paths short unescaped keys/values (`<= 16` bytes) directly in registers before engaging NEON `scanStringSlow`.
    @inline(always)
    pub static fun scanString(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        var p: usize = start + 1
        let fastLim: usize = (end - p) < 16 ? end : (p + 16)
        for p < fastLim invariant p >= start + 1 && p <= end limit 16 {
            let c: u8 = buf[p]
            if c == '"' { return ((p + 1) as u64) << 1 }
            if c == '\\' || c < 0x20 { return JSONScan.scanStringSlow(buf, from: p, end: end) }
            p += 1
        }
        JSONScan.scanStringSlow(buf, from: p, end: end)
    }

    /// Advances past zero or more ASCII decimal digits starting at `start`.
    private static fun skipDigits(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        for p < end && buf[p] >= '0' && buf[p] <= '9' invariant p >= start && p <= end limit end - p {
            p += 1
        }
        p
    }

    /// Scans an exponent `[+-]?DIGITS` starting right after `e`/`E`; returns end index or `0` if no digits follow.
    private static fun scanExponent(_ buf: Span<u8>, from position: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || (result > position && result <= end)
    } {
        var expPos: usize = position
        if expPos < end && (buf[expPos] == '+' || buf[expPos] == '-') {
            expPos += 1
        }
        let afterExp: usize = JSONScan.skipDigits(buf, from: expPos, end: end)
        afterExp == expPos ? 0 : afterExp
    }

    /// Scans an optional fractional part (`.DIGITS`) and optional exponent (`[eE][+-]?DIGITS`) starting at `position`.
    /// Returns `(endIndex << 1) | isInteger`, or `0` if malformed.
    private static fun scanNumberTail(_ buf: Span<u8>, from position: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires position <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 1) >= (position as u64) && (result >> 1) <= (end as u64))
    } {
        var p: usize = position
        var integer: u64 = 1
        if p < end && buf[p] == '.' {
            integer = 0
            let afterFrac: usize = JSONScan.skipDigits(buf, from: p + 1, end: end)
            if afterFrac == p + 1 {
                return 0
            }
            p = afterFrac
        }
        if p < end && (buf[p] == 'e' || buf[p] == 'E') {
            integer = 0
            let afterExp: usize = JSONScan.scanExponent(buf, from: p + 1, end: end)
            if afterExp == 0 {
                return 0
            }
            p = afterExp
        }
        ((p as u64) << 1) | integer
    }

    /// Scans an RFC 8259 number; returns `(endIndex << 1) | isInteger`, or `0` if invalid.
    pub static fun scanNumber(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 1) > (start as u64) && (result >> 1) <= (end as u64))
    } {
        var p: usize = start
        if p < end && buf[p] == '-' {
            p += 1
        }
        if p >= end {
            return 0
        }
        if buf[p] == '0' {
            p += 1
        } else if buf[p] >= '1' && buf[p] <= '9' {
            p = JSONScan.skipDigits(buf, from: p + 1, end: end)
        } else {
            return 0
        }
        JSONScan.scanNumberTail(buf, from: p, end: end)
    }

    /// Returns `true` when `buf[start..end)` begins with exact ASCII bytes `literal`.
    private static fun matchesLiteral(_ buf: Span<u8>, at start: usize, end: usize, _ literal: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        if end - start < literal.count {
            return false
        }
        for i in 0..literal.count {
            if buf[start + i] != literal[i] {
                return false
            }
        }
        true
    }

    /// Matches `true`/`false`/`null` at `start`; returns `(endIndex << 4) | kind`, or `0` if none matches.
    pub static fun scanLiteral(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 4) > (start as u64) && (result >> 4) <= (end as u64) && (result >> 4) <= (start as u64) + 5)
    } {
        if JSONScan.matchesLiteral(buf, at: start, end: end, "true") {
            return (((start + 4) as u64) << 4) | 2
        }
        if JSONScan.matchesLiteral(buf, at: start, end: end, "false") {
            return (((start + 5) as u64) << 4) | 1
        }
        if JSONScan.matchesLiteral(buf, at: start, end: end, "null") {
            return (((start + 4) as u64) << 4) | 8
        }
        0
    }
}

suite "JSONScan RFC 8259 Numbers, Strings & Literals" {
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

    test "scanString validates surrogate pairs & rejects lone surrogates and raw control bytes" {
        let validPair: Span<u8> = "\"\\uD83D\\uDE00\""
        let rOk: u64 = JSONScan.scanString(validPair, from: 0, end: validPair.count)
        expect((rOk >> 1) == (validPair.count as u64) && (rOk & 1) == 1)

        let loneHigh: Span<u8> = "\"\\uD83D\""
        let loneLow: Span<u8> = "\"\\uDE00\""
        let badEsc: Span<u8> = "\"\\x\""
        expect(JSONScan.scanString(loneHigh, from: 0, end: loneHigh.count) == 0)
        expect(JSONScan.scanString(loneLow, from: 0, end: loneLow.count) == 0)
        expect(JSONScan.scanString(badEsc, from: 0, end: badEsc.count) == 0)
    }
}
