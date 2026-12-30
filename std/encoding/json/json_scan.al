/// `al` SIMD-accelerated RFC 8259 JSON lexical scanners (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let src: Span<u8> = "  123"
/// let p: usize = JSONScan.skipWhitespace(src, from: 0, end: src.count)
/// expect(p == 2 && JSONScan.scanNumber(src, from: p, end: src.count) > 0)
/// ```
proven mod al.std.encoding.json.json_scan

use al.std.core.endian
use al.std.text.ascii

/// Low-level RFC 8259 whitespace, string, number, and literal scanners used by [[JSONTape]].
pub struct JSONScan: Sendable {
    /// Portable scalar RFC 8259 whitespace scanner (also used for differential parity testing).
    pub static fun skipWhitespaceScalar(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        while p < end && ASCII.isJSONSpace(buf[p]) invariant p >= start && p <= end limit end - p {
            p += 1
        }
        p
    }

    @inline(always)
    private static fun nonWsMask16(
        _ chunk: Simd16<u8>, _ vSp: Simd16<u8>, _ vTab: Simd16<u8>, _ vLf: Simd16<u8>, _ vCr: Simd16<u8>, _ vAll: Simd16<u8>
    ) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        (chunk.eqMask(vSp) | chunk.eqMask(vTab) | chunk.eqMask(vLf) | chunk.eqMask(vCr)) ^ vAll
    }

    @inline(always)
    private static fun strSpecialMask16(
        _ chunk: Simd16<u8>, _ vQuote: Simd16<u8>, _ vSlash: Simd16<u8>, _ vCtrlMask: Simd16<u8>, _ vZero: Simd16<u8>
    ) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        chunk.eqMask(vQuote) | chunk.eqMask(vSlash) | (chunk & vCtrlMask).eqMask(vZero)
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B `Simd16<u8>` whitespace skipper.
    private @target(simd) static fun skipWhitespaceSlow(_ buf: Span<u8>, from start: usize, end: usize) -> usize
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
        while p + 64 <= end invariant p >= start && p <= end limit end - p {
            let m0 = JSONScan.nonWsMask16(Simd16<u8>.load(buf, at: p), vSp, vTab, vLf, vCr, vAll)
            let m1 = JSONScan.nonWsMask16(Simd16<u8>.load(buf, at: p + 16), vSp, vTab, vLf, vCr, vAll)
            let m2 = JSONScan.nonWsMask16(Simd16<u8>.load(buf, at: p + 32), vSp, vTab, vLf, vCr, vAll)
            let m3 = JSONScan.nonWsMask16(Simd16<u8>.load(buf, at: p + 48), vSp, vTab, vLf, vCr, vAll)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let target: usize = p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return target <= end ? target : end
            }
            p += 64
        }
        while p + 16 <= end invariant p >= start && p <= end limit end - p {
            let nonWS: u32 = JSONScan.nonWsMask16(Simd16<u8>.load(buf, at: p), vSp, vTab, vLf, vCr, vAll).movemask()
            if nonWS != 0 {
                let target: usize = p + (Bits.trailingZeros32(nonWS) as usize)
                return target <= end ? target : end
            }
            p += 16
        }
        JSONScan.skipWhitespaceScalar(buf, from: p, end: end)
    }

    /// Single-proxy `@target(scalar)` fallback for `skipWhitespaceSlow`.
    private @target(scalar) static fun skipWhitespaceSlow(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        JSONScan.skipWhitespaceScalar(buf, from: start, end: end)
    }

    /// Skips RFC 8259 whitespace (`SP`, `HTAB`, `LF`, `CR`) with a 1-branch non-WS fast-exit
    /// and a single-proxy `@target(simd|scalar)` 64B/16B `Simd16<u8>` + `TZCNT` fast-path.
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

    /// Portable scalar plain JSON string byte skipper (stops at `"`, `\`, or control `< 0x20`).
    pub static fun skipPlainStringBytesScalar(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        while p < end invariant p >= start && p <= end limit end - p {
            let c: u8 = buf[p]
            if c == '"' || c == '\\' || c < 0x20 { return p }
            p += 1
        }
        p
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B `Simd16<u8>` plain JSON string byte skipper.
    pub @target(simd) static fun skipPlainStringBytes(_ buf: Span<u8>, from start: usize, end: usize) -> usize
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
        while p + 64 <= end invariant p >= start && p <= end limit end - p {
            let m0 = JSONScan.strSpecialMask16(Simd16<u8>.load(buf, at: p), vQuote, vSlash, vCtrlMask, vZero)
            let m1 = JSONScan.strSpecialMask16(Simd16<u8>.load(buf, at: p + 16), vQuote, vSlash, vCtrlMask, vZero)
            let m2 = JSONScan.strSpecialMask16(Simd16<u8>.load(buf, at: p + 32), vQuote, vSlash, vCtrlMask, vZero)
            let m3 = JSONScan.strSpecialMask16(Simd16<u8>.load(buf, at: p + 48), vQuote, vSlash, vCtrlMask, vZero)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let target: usize = p + (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize)
                return target <= end ? target : end
            }
            p += 64
        }
        while p + 16 <= end invariant p >= start && p <= end limit end - p {
            let mask: u32 = JSONScan.strSpecialMask16(Simd16<u8>.load(buf, at: p), vQuote, vSlash, vCtrlMask, vZero).movemask()
            if mask != 0 {
                let target: usize = p + (Bits.trailingZeros32(mask) as usize)
                return target <= end ? target : end
            }
            p += 16
        }
        JSONScan.skipPlainStringBytesScalar(buf, from: p, end: end)
    }

    /// Single-proxy `@target(scalar)` fallback for `skipPlainStringBytes`.
    pub @target(scalar) static fun skipPlainStringBytes(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        JSONScan.skipPlainStringBytesScalar(buf, from: start, end: end)
    }

    private static fun scanHexUnit(_ buf: Span<u8>, at position: usize, end: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires position <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result <= 65_536
    } {
        if position + 4 > end { return 65_536 }
        for i in 0..4 {
            if !ASCII.isHexDigit(buf[position + i]) { return 65_536 }
        }
        (ASCII.hexValue(buf[position]) << 12)
            | (ASCII.hexValue(buf[position + 1]) << 8)
            | (ASCII.hexValue(buf[position + 2]) << 4)
            | ASCII.hexValue(buf[position + 3])
    }

    private static fun isSimpleEscape(_ byte: u8) -> bool spec { effects no_alloc, no_recursion } {
        switch byte {
            case '"', '\\', '/', 'b', 'f', 'n', 'r', 't' { true }
            default { false }
        }
    }

    private static fun scanLowSurrogate(_ buf: Span<u8>, at nextPos: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nextPos <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || (result > nextPos && result <= end)
    } {
        if nextPos + 6 > end || buf[nextPos] != '\\' || buf[nextPos + 1] != 'u' { return 0 }
        let low: u32 = JSONScan.scanHexUnit(buf, at: nextPos + 2, end: end)
        (low < 0xDC00 || low > 0xDFFF) ? 0 : (nextPos + 6)
    }

    private static fun scanEscape(_ buf: Span<u8>, at position: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || (result > position && result <= end)
    } {
        if position + 1 >= end { return 0 }
        let e: u8 = buf[position + 1]
        if e != 'u' { return JSONScan.isSimpleEscape(e) ? position + 2 : 0 }
        let unit: u32 = JSONScan.scanHexUnit(buf, at: position + 2, end: end)
        if unit > 0xFFFF || (unit >= 0xDC00 && unit <= 0xDFFF) { return 0 }
        let nextPos: usize = position + 6
        if unit < 0xD800 || unit > 0xDBFF { return nextPos }
        JSONScan.scanLowSurrogate(buf, at: nextPos, end: end)
    }

    private static fun scanStringSlow(_ buf: Span<u8>, from p0: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires p0 <= end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        var p: usize = p0 + 16 <= end ? JSONScan.skipPlainStringBytes(buf, from: p0, end: end) : p0
        var escaped: u64 = 0
        while p < end invariant p >= p0 && p <= end && escaped <= 1 limit end - p {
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
        while p < fastLim invariant p >= start + 1 && p <= end limit 16 {
            let c: u8 = buf[p]
            if c == '"' { return ((p + 1) as u64) << 1 }
            if c == '\\' || c < 0x20 { return JSONScan.scanStringSlow(buf, from: p, end: end) }
            p += 1
        }
        JSONScan.scanStringSlow(buf, from: p, end: end)
    }

    @inline(always)
    private static fun skipDigits(_ buf: Span<u8>, from start: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result >= start && result <= end
    } {
        var p: usize = start
        while p < end && (buf[p] -% '0') <= 9 invariant p >= start && p <= end limit end - p {
            p += 1
        }
        p
    }

    private static fun scanExponent(_ buf: Span<u8>, from position: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || (result > position && result <= end)
    } {
        var expPos: usize = position
        if expPos < end && (buf[expPos] == '+' || buf[expPos] == '-') { expPos += 1 }
        let afterExp: usize = JSONScan.skipDigits(buf, from: expPos, end: end)
        afterExp == expPos ? 0 : afterExp
    }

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
            if afterFrac == p + 1 { return 0 }
            p = afterFrac
        }
        if p < end && (buf[p] == 'e' || buf[p] == 'E') {
            integer = 0
            let afterExp: usize = JSONScan.scanExponent(buf, from: p + 1, end: end)
            if afterExp == 0 { return 0 }
            p = afterExp
        }
        ((p as u64) << 1) | integer
    }

    /// Scans an RFC 8259 number; returns `(endIndex << 1) | isInteger`, or `0` if invalid.
    /// Fast-paths common integers without calling `scanNumberTail` when the byte after digits is not `.`/`e`/`E`.
    @inline(always)
    pub static fun scanNumber(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 1) > (start as u64) && (result >> 1) <= (end as u64))
    } {
        var p: usize = start
        if buf[p] == '-' {
            p += 1
            if p >= end { return 0 }
        }
        let d0: u8 = buf[p]
        if d0 == '0' {
            p += 1
        } else if (d0 -% '1') <= 8 {
            p = JSONScan.skipDigits(buf, from: p + 1, end: end)
        } else {
            return 0
        }
        if p >= end || (buf[p] != '.' && buf[p] != 'e' && buf[p] != 'E') {
            return ((p as u64) << 1) | 1
        }
        JSONScan.scanNumberTail(buf, from: p, end: end)
    }

    /// Matches `true`/`false`/`null` at `start` via 1-instruction `Endian.loadLE32`; returns `(endIndex << 4) | kind`, or `0`.
    @inline(always)
    pub static fun scanLiteral(_ buf: Span<u8>, from start: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start < end && end <= buf.count && buf.count <= 1_000_000_000
        ensures result == 0 || ((result >> 4) > (start as u64) && (result >> 4) <= (end as u64) && (result >> 4) <= (start as u64) + 5)
    } {
        let rem: usize = end - start
        if rem < 4 { return 0 }
        let w: u32 = Endian.loadLE32(buf, at: start)
        if w == 0x6575_7274 { return (((start + 4) as u64) << 4) | 2 }
        if w == 0x6C6C_756E { return (((start + 4) as u64) << 4) | 8 }
        if w == 0x736C_6166 && rem >= 5 && buf[start + 4] == 'e' {
            return (((start + 5) as u64) << 4) | 1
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

    test "SIMD skipWhitespace & skipPlainStringBytes match scalar parity across 0,1,15,16,17,31,32,33,65 & hostile control bytes" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 65]
        var ws = Span<u8>(stack: 65)
        var s = Span<u8>(stack: 67)
        for li in 0..lens.count {
            let n: usize = lens[li]
            for i in 0..n { ws[i] = (i & 3) == 0 ? ' ' : ((i & 3) == 1 ? '\t' : ((i & 3) == 2 ? '\n' : '\r')) }
            if n > 0 { ws[n - 1] = '{' }
            expect(JSONScan.skipWhitespace(ws, from: 0, end: n) == JSONScan.skipWhitespaceScalar(ws, from: 0, end: n))
            for i in 0..n { s[i] = 'a' }
            if n > 0 { s[n - 1] = (li & 1) == 0 ? '"' : 0x07 }
            expect(JSONScan.skipPlainStringBytes(s, from: 0, end: n) == JSONScan.skipPlainStringBytesScalar(s, from: 0, end: n))
            // Hostile control byte inside a quoted string must be rejected by scanString
            s[0] = '"'
            for i in 1..(n + 1) { s[i] = 'x' }
            s[n + 1] = '"'
            let good: u64 = JSONScan.scanString(s, from: 0, end: n + 2)
            expect((good >> 1) == ((n + 2) as u64) && (good & 1) == 0)
            if n > 0 {
                s[n] = 0x1F
                expect(JSONScan.scanString(s, from: 0, end: n + 2) == 0)
            }
        }
    }
}
