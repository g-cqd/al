/// `al.std.text.markup.entities` — Zero-allocation HTML5 & XML 1.0 character reference decoder
/// (`&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`, common HTML5 named entities, decimal `&#NNN;`,
/// and hexadecimal `&#xHHH;` with strict Unicode scalar / surrogate / U+0000 validation per
/// WHATWG HTML §13.2.5.72 and XML 1.0 §4.1) (`proven`, `no_alloc`, `no_recursion`),
/// completing `AemiHTML` / `AemiXML` entity decoding parity.
///
/// ```al
/// let src: Span<u8> = "&amp;&#65;&#x42;"
/// var out = Span<u8>(stack: 16)
/// let n: usize = MarkupEntities.unescape(src, length: src.count, &out)
/// expect(n == 3 && out[0] == '&' && out[1] == 'A' && out[2] == 'B')
/// ```
proven mod al.std.text.markup.entities

/// Decoded character reference result returned by `MarkupEntities.decodeRef`.
pub struct EntityDecodeResult: Sendable {
    /// `true` iff a valid character reference was decoded starting at `&`.
    pub let ok: bool
    /// Decoded Unicode scalar value (`0xFFFD` for disallowed control/surrogate numeric refs).
    pub let codePoint: u32
    /// Total bytes consumed from the input (including leading `&` and trailing `;`).
    pub let consumed: usize
}

/// Zero-allocation HTML5 / XML character reference decoder and UTF-8 unescaper (`proven`).
pub struct MarkupEntities: Sendable {
    /// Compares `src[start..end)` against ASCII string literal `lit`.
    private static fun eqLit(_ src: Span<u8>, start: usize, end: usize, _ lit: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && lit.count <= 32
    } {
        if end -% start != lit.count {
            return false
        }
        for i in 0..lit.count {
            if src[start +% i] != lit[i] {
                return false
            }
        }
        true
    }

    /// Maps the 5 core XML 1.0 predefined entities (`amp`, `lt`, `gt`, `quot`, `apos`).
    private static fun lookupCoreXML(_ src: Span<u8>, start: usize, end: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
    } {
        if MarkupEntities.eqLit(src, start: start, end: end, "amp") {
            return 0x26
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "lt") {
            return 0x3C
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "gt") {
            return 0x3E
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "quot") {
            return 0x22
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "apos") {
            return 0x27
        }
        0
    }

    /// Maps common HTML5 typographic named entities (`nbsp`, `copy`, `reg`, `mdash`, `ndash`, `hellip`, `euro`, `trade`).
    private static fun lookupHTMLNamed(_ src: Span<u8>, start: usize, end: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
    } {
        if MarkupEntities.eqLit(src, start: start, end: end, "nbsp") {
            return 0x00A0
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "copy") {
            return 0x00A9
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "reg") {
            return 0x00AE
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "mdash") {
            return 0x2014
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "ndash") {
            return 0x2013
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "hellip") {
            return 0x2026
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "euro") {
            return 0x20AC
        }
        if MarkupEntities.eqLit(src, start: start, end: end, "trade") {
            return 0x2122
        }
        0
    }

    /// Maps a named entity token `src[start..end)` (without `&` and `;`) to its Unicode scalar (`0` if unknown).
    private static fun lookupNamed(_ src: Span<u8>, start: usize, end: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
    } {
        let core: u32 = MarkupEntities.lookupCoreXML(src, start: start, end: end)
        core != 0 ? core : MarkupEntities.lookupHTMLNamed(src, start: start, end: end)
    }

    /// Returns hex digit value `0..=15` or `255` if `c` is not a hex digit.
    private static fun hexVal(_ c: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        if c >= '0' && c <= '9' {
            return c -% '0'
        }
        if c >= 'a' && c <= 'f' {
            return (c -% 'a') +% 10
        }
        if c >= 'A' && c <= 'F' {
            return (c -% 'A') +% 10
        }
        255
    }

    /// Parses one decimal or hexadecimal digit byte (`255` when invalid).
    private static fun parseDigit(_ b: u8, isHex: bool) -> u8
    spec { effects no_alloc, no_recursion } {
        if isHex {
            return MarkupEntities.hexVal(b)
        }
        (b >= '0' && b <= '9') ? (b -% '0') : 255
    }

    /// Returns `true` when numeric entity code point `cp` must be replaced by `U+FFFD` (NUL, surrogate, or > U+10FFFF).
    private static fun isInvalidScalar(_ cp: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        cp == 0 || cp > 0x10_FFFF || (cp >= 0xD800 && cp <= 0xDFFF)
    }

    /// Decodes a numeric reference `src[start..end)` (after `&#`, before `;`).
    /// Invalid surrogates, `0`, or scalars `> 0x10FFFF` normalize safely to `U+FFFD`.
    private static fun decodeNumeric(_ src: Span<u8>, start: usize, end: usize, totalConsumed: usize) -> EntityDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count
    } {
        if start >= end {
            return EntityDecodeResult(ok: false, codePoint: 0, consumed: 0)
        }
        let isHex: bool = src[start] == 'x' || src[start] == 'X'
        let dStart: usize = isHex ? (start +% 1) : start
        if dStart >= end || end -% dStart > 8 {
            return EntityDecodeResult(ok: false, codePoint: 0, consumed: 0)
        }
        let radix: u32 = isHex ? 16 : 10
        var acc: u32 = 0
        for i in dStart..end {
            let digit: u8 = MarkupEntities.parseDigit(src[i], isHex: isHex)
            if digit == 255 {
                return EntityDecodeResult(ok: false, codePoint: 0, consumed: 0)
            }
            if acc <= 0x11_0000 {
                acc = (acc *% radix) +% (digit as u32)
            }
        }
        let cp: u32 = MarkupEntities.isInvalidScalar(acc) ? 0xFFFD : acc
        EntityDecodeResult(ok: true, codePoint: cp, consumed: totalConsumed)
    }

    /// Decodes one `&...;` character reference at `pos` inside `src[0..length)`.
    pub static fun decodeRef(_ src: Span<u8>, at pos: usize, length: usize) -> EntityDecodeResult
    spec {
        effects no_alloc, no_recursion
        requires pos <= length && length <= src.count && length <= 1_000_000
    } {
        if pos >= length || src[pos] != '&' {
            return EntityDecodeResult(ok: false, codePoint: 0, consumed: 0)
        }
        let scanMax: usize = (pos +% 16 < length) ? (pos +% 16) : length
        var semi: usize = pos +% 1
        for semi < scanMax && src[semi] != ';' invariant semi <= scanMax limit (scanMax -% semi) +% 1 {
            semi +%= 1
        }
        if semi >= scanMax || src[semi] != ';' || semi <= pos +% 1 {
            return EntityDecodeResult(ok: false, codePoint: 0, consumed: 0)
        }
        let total: usize = (semi -% pos) +% 1
        if src[pos +% 1] == '#' {
            return MarkupEntities.decodeNumeric(src, start: pos +% 2, end: semi, totalConsumed: total)
        }
        let cp: u32 = MarkupEntities.lookupNamed(src, start: pos +% 1, end: semi)
        if cp == 0 {
            return EntityDecodeResult(ok: false, codePoint: 0, consumed: 0)
        }
        EntityDecodeResult(ok: true, codePoint: cp, consumed: total)
    }

    /// Encodes Unicode scalar `cp` (`<= 0x10FFFF`) into `out[at..]` as UTF-8, returning bytes written (`0..=4`).
    pub static fun encodeUTF8(_ cp: u32, out: inout Span<u8>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.count
        ensures result <= 4 && pos +% result <= out.count
    } {
        let avail: usize = out.count -% pos
        if cp <= 0x7F {
            if avail < 1 {
                return 0
            }
            out[pos] = cp as u8
            return 1
        }
        if cp <= 0x7FF {
            if avail < 2 {
                return 0
            }
            out[pos] = (0xC0 | (cp >> 6)) as u8
            out[pos +% 1] = (0x80 | (cp & 0x3F)) as u8
            return 2
        }
        if cp <= 0xFFFF {
            if avail < 3 {
                return 0
            }
            out[pos] = (0xE0 | (cp >> 12)) as u8
            out[pos +% 1] = (0x80 | ((cp >> 6) & 0x3F)) as u8
            out[pos +% 2] = (0x80 | (cp & 0x3F)) as u8
            return 3
        }
        if cp <= 0x10_FFFF && avail >= 4 {
            out[pos] = (0xF0 | (cp >> 18)) as u8
            out[pos +% 1] = (0x80 | ((cp >> 12) & 0x3F)) as u8
            out[pos +% 2] = (0x80 | ((cp >> 6) & 0x3F)) as u8
            out[pos +% 3] = (0x80 | (cp & 0x3F)) as u8
            return 4
        }
        0
    }

    /// Unescapes all recognized HTML5/XML character references in `src[0..length)` into `out`,
    /// preserving unrecognized `&...` sequences verbatim. Returns output byte count.
    pub static fun unescape(_ src: Span<u8>, length: usize, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires length <= src.count && length <= 1_000_000
        ensures result <= out.count
    } {
        var i: usize = 0
        var w: usize = 0
        for _ in 0..(length +% 1) invariant i <= length && w <= out.count {
            if i >= length || w >= out.count {
                break
            }
            if src[i] == '&' {
                let d: EntityDecodeResult = MarkupEntities.decodeRef(src, at: i, length: length)
                if d.ok && d.consumed > 0 && i +% d.consumed <= length {
                    let wrote: usize = MarkupEntities.encodeUTF8(d.codePoint, &out, at: w)
                    if wrote == 0 {
                        break
                    }
                    w +%= wrote
                    i +%= d.consumed
                    continue
                }
            }
            out[w] = src[i]
            w +%= 1
            i +%= 1
        }
        w
    }
}

suite "al.std.text.markup.entities — HTML5 & XML Character Reference Decoder" {
    test "decodes named, decimal, hex & surrogate-safe entities and unescapes UTF-8 cleanly" {
        let s: Span<u8> = "A&amp;B &lt;&#65;&#x20AC;&gt; &#xD800;"
        var out = Span<u8>(stack: 64)
        let n: usize = MarkupEntities.unescape(s, length: s.count, &out)
        // Expected: "A&B <A\xE2\x82\xAC> \xEF\xBF\xBD" -> 4 + 1 + 1 + 3 + 2 + 3 = 14 bytes
        expect(n == 14)
        expect(out[0] == 'A' && out[1] == '&' && out[2] == 'B' && out[4] == '<' && out[5] == 'A')
        expect(out[6] == 0xE2 && out[7] == 0x82 && out[8] == 0xAC && out[9] == '>')
        // U+D800 surrogate safely replaced by U+FFFD (EF BF BD)
        expect(out[11] == 0xEF && out[12] == 0xBF && out[13] == 0xBD)
    }
}
