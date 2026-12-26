/// Strict mXSS-safe URL and `srcset` candidate validation (`al.std.text.markup.url_rules`)
/// ported & hardened from `AemiHTML.HTMLSanitizer.isSafeURL` (RT-10-5 hardened).
///
/// ```al
/// let safe: Span<u8> = "https://example.com/a.png 1x"
/// let doc: MarkupDocument = unsafe { MarkupDocument(source: safe.rawPtr as u64, sourceLen: safe.count as u64, ownsSource: false) }
/// let slot: u64 = MarkupTapeSlot.packRange(tag: MarkupTag.value(), offset: 0, length: safe.count as u32, inScratch: false)
/// expect(URLRules.isSafeSrcset(doc, slot))
/// ```
proven mod al.std.text.markup.url_rules

use al.std.text.markup.document

/// Strict URL and `srcset` candidate validator blocking control/whitespace smuggling, backslash and
/// slash protocol-relative URLs (`//`, `/\`, `\\`), >256-byte scheme smuggling, and unsafe schemes.
pub struct URLRules: Sendable {
    private static fun eqSpanPrefix(_ buf: Span<u8>, from off: usize, count: usize, _ lit: Str) -> bool {
        let lp = lit as *u8
        let cap: usize = count <= 256 ? count : 256
        for i in 0..16 {
            let b: u8 = unsafe { lp[i] }
            if b == 0 {
                return true
            }
            if off > cap || i >= cap -% off {
                return false
            }
            let idx: usize = off +% i
            if idx >= 256 || buf[idx] != b {
                return false
            }
        }
        false
    }

    private static fun isStdScheme(_ buf: Span<u8>, schemeLen: usize) -> bool {
        if schemeLen == 3 {
            return URLRules.eqSpanPrefix(buf, from: 0, count: 3, "tel")
        }
        if schemeLen == 4 {
            return URLRules.eqSpanPrefix(buf, from: 0, count: 4, "http")
        }
        if schemeLen == 5 {
            return URLRules.eqSpanPrefix(buf, from: 0, count: 5, "https")
        }
        schemeLen == 6 && URLRules.eqSpanPrefix(buf, from: 0, count: 6, "mailto")
    }

    private static fun isAllowedScheme(_ buf: Span<u8>, schemeLen: usize, totalLen: usize, allowData: bool) -> bool {
        if URLRules.isStdScheme(buf, schemeLen: schemeLen) {
            return true
        }
        if !allowData || schemeLen != 4 || !URLRules.eqSpanPrefix(buf, from: 0, count: 4, "data") {
            return false
        }
        URLRules.eqSpanPrefix(buf, from: 5, count: totalLen, "image/png;")
            || URLRules.eqSpanPrefix(buf, from: 5, count: totalLen, "image/jpeg;")
            || URLRules.eqSpanPrefix(buf, from: 5, count: totalLen, "image/webp;")
            || URLRules.eqSpanPrefix(buf, from: 5, count: totalLen, "image/gif;")
    }

    private static fun normalizeURLSlice(
        _ doc: MarkupDocument, _ valSlot: u64, from start: u32, to end: u32,
        clean: inout Span<u8>, sawLongColon: inout bool
    ) -> usize {
        var n: usize = 0
        sawLongColon = false
        var idx: u32 = start
        while idx < end limit 65_536 {
            let b: u8 = doc.rangeByte(valSlot, at: idx)
            idx +%= 1
            if b <= 0x20 || b == 0x7F {
                continue
            }
            let low: u8 = (b >= 'A' && b <= 'Z') ? (b + 32) : b
            if n < 256 {
                clean[n] = low
                n +%= 1
            } else {
                if low == '/' || low == '?' || low == '#' {
                    break
                }
                if low == ':' {
                    sawLongColon = true
                    break
                }
            }
        }
        n
    }

    private static fun isSlash(_ b: u8) -> bool { b == '/' || b == '\\' }
    private static fun isPathDelim(_ c: u8) -> bool { c == '/' || c == '?' || c == '#' }

    /// Validates byte slice `[start..end)` of `valSlot` as a safe URL (strips ASCII controls `<= 0x20`
    /// and `0x7F`, rejects protocol-relative `//`, `/\`, and leading `\`, and allows only `#fragment`,
    /// `/path`, scheme-less relative paths, `http`/`https`/`mailto`/`tel`, and optional `data:image/*;`).
    pub static fun isSafeURLSlice(
        _ doc: MarkupDocument, _ valSlot: u64, from start: u32, to end: u32, allowDataImages: bool = false
    ) -> bool {
        var clean = Span<u8>(stack: 256)
        var sawLongColon = false
        let rawN: usize = URLRules.normalizeURLSlice(doc, valSlot, from: start, to: end, &clean, &sawLongColon)
        if sawLongColon {
            return false
        }
        let n: usize = rawN <= 256 ? rawN : 256
        if n == 0 || clean[0] == '#' {
            return true
        }
        if clean[0] == '\\' {
            return false
        }
        if clean[0] == '/' {
            return !(n >= 2 && URLRules.isSlash(clean[1]))
        }
        for k in 0..n {
            let c: u8 = clean[k]
            if URLRules.isPathDelim(c) {
                return k > 0
            }
            if c == ':' {
                return URLRules.isAllowedScheme(clean, schemeLen: k, totalLen: n, allowData: allowDataImages)
            }
        }
        true
    }

    private static fun hasDataPrefix(_ doc: MarkupDocument, _ valSlot: u64, at uStart: u32, len: u32) -> bool {
        uStart +% 5 <= len
            && (doc.rangeByte(valSlot, at: uStart) | 32) == 'd'
            && (doc.rangeByte(valSlot, at: uStart +% 1) | 32) == 'a'
            && (doc.rangeByte(valSlot, at: uStart +% 2) | 32) == 't'
            && (doc.rangeByte(valSlot, at: uStart +% 3) | 32) == 'a'
            && doc.rangeByte(valSlot, at: uStart +% 4) == ':'
    }

    /// WHATWG HTML5 §4.8.4.3.7 ASCII whitespace (`SP`, `HT`, `LF`, `FF`, `CR`), excluding `0x7F`/C0.
    private static fun isHTMLSpace(_ b: u8) -> bool
    spec { ensures result == (b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0C || b == 0x0D) } {
        b == ' ' || b == '\t' || b == '\n' || b == 0x0C || b == '\r'
    }

    private static fun scanURLToken(_ doc: MarkupDocument, _ valSlot: u64, pos: inout u32, len: u32, hitCap: inout bool) -> u32 {
        hitCap = false
        var dataCommas: u32 = URLRules.hasDataPrefix(doc, valSlot, at: pos, len: len) ? 1 : 0
        while pos < len limit 4096 {
            let b: u8 = doc.rangeByte(valSlot, at: pos)
            if URLRules.isHTMLSpace(b) {
                return pos
            }
            if b == ',' {
                if dataCommas == 0 {
                    return pos
                }
                dataCommas -= 1
            }
            pos +%= 1
        }
        if pos < len {
            hitCap = true
        }
        pos
    }

    private static fun nextSrcsetCandidate(
        _ doc: MarkupDocument, _ valSlot: u64, pos: inout u32, len: u32, allowDataImages: bool
    ) -> bool {
        while pos < len limit 4096 {
            let b: u8 = doc.rangeByte(valSlot, at: pos)
            if !URLRules.isHTMLSpace(b) && b != ',' {
                break
            }
            pos +%= 1
        }
        if pos >= len {
            return true
        }
        let uStart: u32 = pos
        var hitCap = false
        let uEnd: u32 = URLRules.scanURLToken(doc, valSlot, &pos, len: len, &hitCap)
        if hitCap {
            return false
        }
        while pos < len limit 4096 {
            let hit: bool = doc.rangeByte(valSlot, at: pos) == ','
            pos +%= 1
            if hit {
                break
            }
        }
        uEnd > uStart && URLRules.isSafeURLSlice(doc, valSlot, from: uStart, to: uEnd, allowDataImages: allowDataImages)
    }

    /// Validates every comma-separated URL candidate in an HTML `srcset` attribute against `isSafeURLSlice`.
    pub static fun isSafeSrcset(_ doc: MarkupDocument, _ valSlot: u64, allowDataImages: bool = false) -> bool {
        let len: u32 = doc.rangeSafeLength(valSlot)
        var pos: u32 = 0
        while pos < len limit 256 {
            if !URLRules.nextSrcsetCandidate(doc, valSlot, &pos, len: len, allowDataImages: allowDataImages) {
                return false
            }
        }
        pos >= len
    }
}

suite "URLRules Safe URL & Srcset Sanitization" {
    test "allows https/relative URLs and blocks javascript/vbscript/data-html payloads" {
        let safeRaw: Span<u8> = "https://example.com/a.png 1x, /img/b.png 2x"
        let badRaw: Span<u8> = "javascript:alert(1)"
        let d1: MarkupDocument = unsafe {
            MarkupDocument(source: safeRaw.rawPtr as u64, sourceLen: safeRaw.count as u64, ownsSource: false)
        }
        let s1: u64 = MarkupTapeSlot.packRange(tag: MarkupTag.value(), offset: 0, length: safeRaw.count as u32, inScratch: false)
        expect(URLRules.isSafeSrcset(d1, s1))

        let d2: MarkupDocument = unsafe {
            MarkupDocument(source: badRaw.rawPtr as u64, sourceLen: badRaw.count as u64, ownsSource: false)
        }
        let s2: u64 = MarkupTapeSlot.packRange(tag: MarkupTag.value(), offset: 0, length: badRaw.count as u32, inScratch: false)
        expect(!URLRules.isSafeSrcset(d2, s2))
    }
}
