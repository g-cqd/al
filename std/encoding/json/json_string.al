/// `al` RFC 8259 §7 JSON string unescaping and minimal escaping (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let raw: Span<u8> = "a\\nb"
/// var out = Span<u8>(stack: 16)
/// let n: usize = JSONString.unescape(raw, start: 0, end: raw.count, &out)
/// expect(n == 3 && out[0] == 'a' && out[1] == 10 && out[2] == 'b')
/// ```
proven mod al.std.encoding.json.json_string

use al.std.intrinsics.simd
use al.std.text.ascii

/// JSON string content decoding/encoding (RFC 8259 §7): `\uXXXX` including surrogate pairs -> UTF-8, and minimal escaping.
/// Every span access is bounds-guarded so the module verifies stand-alone under `proven mod`.
pub struct JSONString: Sendable {
    private static fun isHex4(_ buf: Span<u8>, at position: usize) -> bool
    spec { effects no_alloc, no_recursion; requires position <= 1_000_000_000 && position + 4 <= buf.count } {
        ASCII.isHexDigit(buf[position]) && ASCII.isHexDigit(buf[position + 1])
            && ASCII.isHexDigit(buf[position + 2]) && ASCII.isHexDigit(buf[position + 3])
    }

    /// Reads 4 hex digits at `buf[at..at+4)` (caller guarantees `at + 4 <= buf.count`).
    private static fun hex4(_ buf: Span<u8>, at position: usize) -> u32
    spec { effects no_alloc, no_recursion; requires position <= 1_000_000_000 && position + 4 <= buf.count; ensures result <= 65_535 } {
        (ASCII.hexValue(buf[position]) << 12) | (ASCII.hexValue(buf[position + 1]) << 8) | (ASCII.hexValue(buf[position + 2]) << 4) | ASCII.hexValue(buf[position + 3])
    }

    private static fun isValidSimpleEscape(_ byte: u8) -> bool spec { effects no_alloc, no_recursion } {
        byte == '"' || byte == '\\' || byte == '/' || byte == 'b' || byte == 'f' || byte == 'n' || byte == 'r' || byte == 't'
    }

    /// Maps a single-character RFC 8259 escape code (`b`, `f`, `n`, `r`, `t`, or literal) to its byte value.
    private static fun decodeSimpleEscape(_ byte: u8) -> u8 spec { effects no_alloc, no_recursion } {
        switch byte {
            case 'b' { 8 }
            case 'f' { 12 }
            case 'n' { '\n' }
            case 'r' { '\r' }
            case 't' { '\t' }
            default { byte }
        }
    }

    private static fun utf8Width(_ cp: u32) -> usize spec { effects no_alloc, no_recursion; ensures result >= 1 && result <= 4 } {
        cp < 0x80 ? 1 : (cp < 0x800 ? 2 : (cp < 0x10000 ? 3 : 4))
    }

    /// Appends the UTF-8 encoding of `codePoint` (`<= 0x10FFFF`) at `out[at..)`; returns the new cursor.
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

    private static fun putUTF8Checked(out: inout Span<u8>, at position: usize, _ codePoint: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count && out.count <= 1_000_000_000 && codePoint <= 1_114_111
        ensures result <= out.count + 1
    } {
        let need: usize = JSONString.utf8Width(codePoint)
        if need > out.count - position {
            return out.count + 1
        }
        if position + 4 <= out.count {
            return JSONString.putUTF8(&out, at: position, codePoint)
        }
        if codePoint < 0x80 {
            out[position] = codePoint as u8
            return position + 1
        }
        if codePoint < 0x800 {
            out[position] = (0xC0 | (codePoint >> 6)) as u8
            out[position + 1] = (0x80 | (codePoint & 0x3F)) as u8
            return position + 2
        }
        out[position] = (0xE0 | (codePoint >> 12)) as u8
        out[position + 1] = (0x80 | ((codePoint >> 6) & 0x3F)) as u8
        out[position + 2] = (0x80 | (codePoint & 0x3F)) as u8
        position + 3
    }

    /// Resolves a `\uXXXX` escape (and optional trailing low surrogate `\uYYYY`) starting at `position`.
    /// Returns `(codePoint << 32) | nextPosition`, replacing lone surrogates with U+FFFD, or `0xFFFF_FFFF_0000_0000` on non-hex.
    private static fun decodeUnicodeEscape(_ buf: Span<u8>, at position: usize, end: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires position + 6 <= end && end <= buf.count && buf.count <= 1_000_000_000
    } {
        if !JSONString.isHex4(buf, at: position + 2) {
            return 0xFFFF_FFFF_0000_0000
        }
        var cp: u32 = JSONString.hex4(buf, at: position + 2)
        var nextPos: usize = position + 6
        if cp >= 0xD800 && cp <= 0xDBFF && nextPos + 6 <= end && buf[nextPos] == '\\' && buf[nextPos + 1] == 'u' {
            if !JSONString.isHex4(buf, at: nextPos + 2) {
                return 0xFFFF_FFFF_0000_0000
            }
            let low: u32 = JSONString.hex4(buf, at: nextPos + 2)
            if low >= 0xDC00 && low <= 0xDFFF {
                cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
                nextPos += 6
            }
        }
        if cp >= 0xD800 && cp <= 0xDFFF {
            cp = 0xFFFD
        }
        ((cp as u64) << 32) | (nextPos as u64)
    }

    private static fun unescapeOneEscape(
        _ buf: Span<u8>, p: usize, end: usize, o: usize, out: inout Span<u8>, nextPos: inout Span<usize>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires p < end && end <= buf.count && buf.count <= 1_000_000_000 && o <= out.count && out.count <= 1_000_000_000 && nextPos.count >= 1
        ensures result <= out.count + 1
    } {
        if p + 1 >= end { return out.count + 1 }
        let esc: u8 = buf[p + 1]
        if esc == 'u' {
            if p + 6 > end { return out.count + 1 }
            let decoded: u64 = JSONString.decodeUnicodeEscape(buf, at: p, end: end)
            let cp = (decoded >> 32) as u32
            let np = (decoded & 0xFFFF_FFFF) as usize
            if cp > 1_114_111 || np <= p || np > end { return out.count + 1 }
            nextPos[0] = np
            return JSONString.putUTF8Checked(&out, at: o, cp)
        }
        if o >= out.count || !JSONString.isValidSimpleEscape(esc) { return out.count + 1 }
        out[o] = JSONString.decodeSimpleEscape(esc)
        nextPos[0] = p + 2
        o + 1
    }

    @inline(always)
    private static fun copyTail(_ src: Span<u8>, from s0: usize, out: inout Span<u8>, at d0: usize, take: usize, rem: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires s0 + rem <= src.count && d0 + rem <= out.count && src.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= rem
    } {
        let n: usize = take <= rem ? take : rem
        for j in 0..n { out[d0 + j] = src[s0 + j] }
        n
    }

    @inline(always)
    private static fun escapeMask16(
        _ c: Simd16<u8>, _ vQ: Simd16<u8>, _ vS: Simd16<u8>, _ vC: Simd16<u8>, _ vZ: Simd16<u8>
    ) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { c.eqMask(vQ) | c.eqMask(vS) | (c & vC).eqMask(vZ) }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B `Simd16<u8>` copier for plain unescaped JSON runs (stops at `\`).
    private @target(simd) static fun copyPlainUnescape(
        _ buf: Span<u8>, from p0: usize, end: usize, out: inout Span<u8>, at o0: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires p0 <= end && end <= buf.count && buf.count <= 1_000_000_000 && o0 <= out.count && out.count <= 1_000_000_000
        ensures result <= end - p0 && o0 + result <= out.count
    } {
        var copied: usize = 0
        let vSlash = Simd16<u8>.splat('\\')
        let maxCopy: usize = (end - p0) < (out.count - o0) ? (end - p0) : (out.count - o0)
        while copied + 64 <= maxCopy invariant copied <= maxCopy limit maxCopy - copied {
            let c0 = Simd16<u8>.load(buf, at: p0 + copied)
            let c1 = Simd16<u8>.load(buf, at: p0 + copied + 16)
            let c2 = Simd16<u8>.load(buf, at: p0 + copied + 32)
            let c3 = Simd16<u8>.load(buf, at: p0 + copied + 48)
            let m0 = c0.eqMask(vSlash)
            let m1 = c1.eqMask(vSlash)
            let m2 = c2.eqMask(vSlash)
            let m3 = c3.eqMask(vSlash)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let take = Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize
                return copied + JSONString.copyTail(buf, from: p0 + copied, &out, at: o0 + copied, take: take, rem: maxCopy - copied)
            }
            c0.store(&out, at: o0 + copied)
            c1.store(&out, at: o0 + copied + 16)
            c2.store(&out, at: o0 + copied + 32)
            c3.store(&out, at: o0 + copied + 48)
            copied += 64
        }
        while copied + 16 <= maxCopy invariant copied <= maxCopy limit maxCopy - copied {
            let chunk = Simd16<u8>.load(buf, at: p0 + copied)
            let m: u32 = chunk.eqMask(vSlash).movemask()
            if m != 0 {
                let take = Bits.trailingZeros32(m) as usize
                return copied + JSONString.copyTail(buf, from: p0 + copied, &out, at: o0 + copied, take: take, rem: maxCopy - copied)
            }
            chunk.store(&out, at: o0 + copied)
            copied += 16
        }
        copied
    }

    /// Single-proxy `@target(scalar)` fallback for `copyPlainUnescape`.
    private @target(scalar) static fun copyPlainUnescape(
        _ buf: Span<u8>, from p0: usize, end: usize, out: inout Span<u8>, at o0: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires p0 <= end && end <= buf.count && buf.count <= 1_000_000_000 && o0 <= out.count && out.count <= 1_000_000_000
        ensures result <= end - p0 && o0 + result <= out.count
    } { 0 }

    /// Portable scalar reference for `unescape` (used for differential parity verification).
    pub static fun unescapeScalar(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = 0
        var p: usize = start
        var np = Span<usize>(stack: 1)
        while p < end invariant p >= start && p <= end && o <= out.count limit end - p {
            let c: u8 = buf[p]
            if c != '\\' {
                if o >= out.count { return out.count + 1 }
                out[o] = c
                o += 1
                p += 1
            } else {
                o = JSONString.unescapeOneEscape(buf, p: p, end: end, o: o, &out, &np)
                if o > out.count || np[0] <= p || np[0] > end { return out.count + 1 }
                p = np[0]
            }
        }
        o
    }

    /// Decodes the string content `buf[start..end)` (between the quotes, as indexed by `JSONTape`) into `out`.
    /// Uses single-proxy `@target(simd|scalar)` 16B `Simd16<u8>` bulk copies for unescaped spans.
    /// Returns the decoded byte length, or `out.count + 1` if it does not fit or an escape is malformed.
    pub static fun unescape(_ buf: Span<u8>, start: usize, end: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= buf.count && buf.count <= 1_000_000_000 && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var o: usize = 0
        var p: usize = start
        var np = Span<usize>(stack: 1)
        while p < end invariant p >= start && p <= end && o <= out.count limit end - p {
            if end - p >= 16 && out.count - o >= 16 {
                let bulk: usize = JSONString.copyPlainUnescape(buf, from: p, end: end, &out, at: o)
                if bulk > 0 {
                    p += bulk
                    o += bulk
                    continue
                }
            }
            let c: u8 = buf[p]
            if c != '\\' {
                if o >= out.count { return out.count + 1 }
                out[o] = c
                o += 1
                p += 1
            } else {
                o = JSONString.unescapeOneEscape(buf, p: p, end: end, o: o, &out, &np)
                if o > out.count || np[0] <= p || np[0] > end { return out.count + 1 }
                p = np[0]
            }
        }
        o
    }

    private static fun escapedByteWidth(_ byte: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 6
    } {
        switch byte {
            case '"', '\\', '\n', '\r', '\t', 8, 12 { 2 }
            default { byte < 0x20 ? 6 : 1 }
        }
    }

    /// Appends one minimally JSON-escaped byte at `out[position..)` (exact-fit bounds checked).
    private static fun appendEscapedByte(out: inout Span<u8>, at position: usize, _ byte: u8) -> usize
    spec {
        effects no_alloc, no_recursion
        requires position <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        let need: usize = JSONString.escapedByteWidth(byte)
        if need > out.count - position {
            return out.count + 1
        }
        if need == 1 {
            out[position] = byte
            return position + 1
        }
        if need == 2 {
            out[position] = '\\'
            let ch: u8 = byte == '\n' ? 'n' : (byte == '\r' ? 'r' : (byte == '\t' ? 't' : (byte == 8 ? 'b' : (byte == 12 ? 'f' : byte))))
            out[position + 1] = ch
            return position + 2
        }
        let hexDigits: Span<u8> = "0123456789abcdef"
        out[position] = '\\'
        out[position + 1] = 'u'
        out[position + 2] = '0'
        out[position + 3] = '0'
        out[position + 4] = hexDigits[(byte >> 4) as usize]
        out[position + 5] = hexDigits[(byte & 15) as usize]
        position + 6
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B `Simd16<u8>` copier for plain JSON-safe bytes.
    private @target(simd) static fun copyPlainEscape(
        _ src: Span<u8>, from i0: usize, length n: usize, out: inout Span<u8>, at p0: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i0 <= n && n <= src.count && src.count <= 1_000_000_000 && p0 <= out.count && out.count <= 1_000_000_000
        ensures result <= n - i0 && p0 + result <= out.count
    } {
        var copied: usize = 0
        let vQ = Simd16<u8>.splat('"')
        let vS = Simd16<u8>.splat('\\')
        let vC = Simd16<u8>.splat(0xE0)
        let vZ = Simd16<u8>.zero()
        let maxCopy: usize = (n - i0) < (out.count - p0) ? (n - i0) : (out.count - p0)
        while copied + 64 <= maxCopy invariant copied <= maxCopy limit maxCopy - copied {
            let c0 = Simd16<u8>.load(src, at: i0 + copied)
            let c1 = Simd16<u8>.load(src, at: i0 + copied + 16)
            let c2 = Simd16<u8>.load(src, at: i0 + copied + 32)
            let c3 = Simd16<u8>.load(src, at: i0 + copied + 48)
            let m0 = JSONString.escapeMask16(c0, vQ, vS, vC, vZ)
            let m1 = JSONString.escapeMask16(c1, vQ, vS, vC, vZ)
            let m2 = JSONString.escapeMask16(c2, vQ, vS, vC, vZ)
            let m3 = JSONString.escapeMask16(c3, vQ, vS, vC, vZ)
            if (m0 | m1 | m2 | m3).anyNonzero() {
                let take = Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize
                return copied + JSONString.copyTail(src, from: i0 + copied, &out, at: p0 + copied, take: take, rem: maxCopy - copied)
            }
            c0.store(&out, at: p0 + copied)
            c1.store(&out, at: p0 + copied + 16)
            c2.store(&out, at: p0 + copied + 32)
            c3.store(&out, at: p0 + copied + 48)
            copied += 64
        }
        while copied + 16 <= maxCopy invariant copied <= maxCopy limit maxCopy - copied {
            let chunk = Simd16<u8>.load(src, at: i0 + copied)
            let m: u32 = JSONString.escapeMask16(chunk, vQ, vS, vC, vZ).movemask()
            if m != 0 {
                let take = Bits.trailingZeros32(m) as usize
                return copied + JSONString.copyTail(src, from: i0 + copied, &out, at: p0 + copied, take: take, rem: maxCopy - copied)
            }
            chunk.store(&out, at: p0 + copied)
            copied += 16
        }
        copied
    }

    /// Single-proxy `@target(scalar)` fallback for `copyPlainEscape`.
    private @target(scalar) static fun copyPlainEscape(
        _ src: Span<u8>, from i0: usize, length n: usize, out: inout Span<u8>, at p0: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i0 <= n && n <= src.count && src.count <= 1_000_000_000 && p0 <= out.count && out.count <= 1_000_000_000
        ensures result <= n - i0 && p0 + result <= out.count
    } { 0 }

    /// Portable scalar reference for `appendEscaped` (used for differential parity verification).
    pub static fun appendEscapedScalar(out: inout Span<u8>, at position: usize, _ src: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && position <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var p: usize = position
        for i in 0..n invariant p >= position && p <= out.count {
            p = JSONString.appendEscapedByte(&out, at: p, src[i])
            if p > out.count { return out.count + 1 }
        }
        p
    }

    /// Appends `src[0..n)` JSON-escaped (no quotes) at `out[at..)` using single-proxy `@target(simd|scalar)` 16B
    /// `Simd16<u8>` bulk copies for plain spans. Returns the new cursor or `out.count + 1` on overflow.
    pub static fun appendEscaped(out: inout Span<u8>, at position: usize, _ src: Span<u8>, length n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= src.count && src.count <= 1_000_000_000 && position <= out.count && out.count <= 1_000_000_000
        ensures result <= out.count + 1
    } {
        var p: usize = position
        var i: usize = 0
        while i < n invariant i <= n && p >= position && p <= out.count limit n - i {
            if n - i >= 16 && out.count - p >= 16 {
                let bulk: usize = JSONString.copyPlainEscape(src, from: i, length: n, &out, at: p)
                if bulk > 0 {
                    i += bulk
                    p += bulk
                    continue
                }
            }
            p = JSONString.appendEscapedByte(&out, at: p, src[i])
            if p > out.count { return out.count + 1 }
            i += 1
        }
        p
    }
}

suite "JSONString RFC 8259 Escaping & Unescaping" {
    test "appendEscaped encodes quotes, backslashes, newlines, tabs, and control bytes" {
        let raw: Span<u8> = "a\"b\\c\n\t"
        var out = Span<u8>(stack: 64)
        let n: usize = JSONString.appendEscaped(&out, at: 0, raw, length: raw.count)
        expect(n == 11)
        expect(out[0] == 'a' && out[1] == '\\' && out[2] == '"')
        expect(out[7] == '\\' && out[8] == 'n' && out[9] == '\\' && out[10] == 't')

        var ctrl = Span<u8>(stack: 1)
        ctrl[0] = 0x01
        let nCtrl: usize = JSONString.appendEscaped(&out, at: 0, ctrl, length: 1)
        expect(nCtrl == 6 && out[0] == '\\' && out[1] == 'u' && out[4] == '0' && out[5] == '1')
    }

    test "unescape decodes surrogate pairs to 4-byte UTF-8, maps lone surrogates to U+FFFD & rejects truncated escapes" {
        var out = Span<u8>(stack: 32)
        // U+1F600 (😀) = \uD83D\uDE00 -> F0 9F 98 80
        let emoji: Span<u8> = "\\uD83D\\uDE00"
        let nEmoji: usize = JSONString.unescape(emoji, start: 0, end: emoji.count, &out)
        expect(nEmoji == 4 && out[0] == 0xF0 && out[1] == 0x9F && out[2] == 0x98 && out[3] == 0x80)

        // Lone high surrogate \uD800 -> U+FFFD (EF BF BD)
        let lone: Span<u8> = "\\uD800"
        let nLone: usize = JSONString.unescape(lone, start: 0, end: lone.count, &out)
        expect(nLone == 3 && out[0] == 0xEF && out[1] == 0xBF && out[2] == 0xBD)

        // Truncated, invalid escape & non-hex unicode must fail closed; exact-fit ASCII succeeds
        let trunc: Span<u8> = "\\u12"
        expect(JSONString.unescape(trunc, start: 0, end: trunc.count, &out) == out.count + 1)
        let badEsc: Span<u8> = "a\\xb"
        expect(JSONString.unescape(badEsc, start: 0, end: badEsc.count, &out) == out.count + 1)
        let badHex: Span<u8> = "\\uZZZZ"
        expect(JSONString.unescape(badHex, start: 0, end: badHex.count, &out) == out.count + 1)
        var exact = Span<u8>(stack: 3)
        expect(JSONString.unescape("abc", start: 0, end: 3, &exact) == 3 && exact[0] == 'a' && exact[2] == 'c')
        expect(JSONString.appendEscaped(&exact, at: 0, "xyz", length: 3) == 3 && exact[0] == 'x' && exact[2] == 'z')
    }

    test "SIMD appendEscaped & unescape match scalar parity across 0,1,15,16,17,31,32,33,65 & hostile control bytes" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 65]
        var src = Span<u8>(stack: 65)
        var escSimd = Span<u8>(stack: 256)
        var escRef = Span<u8>(stack: 256)
        var unSimd = Span<u8>(stack: 128)
        var unRef = Span<u8>(stack: 128)
        for li in 0..lens.count {
            let n: usize = lens[li]
            for i in 0..n { src[i] = i == 15 ? '"' : (i == 31 ? '\\' : (i == 32 ? 0x05 : ((('a' as usize) + (i % 26)) as u8))) }
            let nS: usize = JSONString.appendEscaped(&escSimd, at: 0, src, length: n)
            let nR: usize = JSONString.appendEscapedScalar(&escRef, at: 0, src, length: n)
            expect(nS == nR && nS <= 256)
            for j in 0..nS { expect(escSimd[j] == escRef[j]) }
            let uS: usize = JSONString.unescape(escSimd, start: 0, end: nS, &unSimd)
            let uR: usize = JSONString.unescapeScalar(escRef, start: 0, end: nR, &unRef)
            expect(uS == n && uR == n)
            for j in 0..n { expect(unSimd[j] == src[j] && unRef[j] == src[j]) }
        }
    }
}
