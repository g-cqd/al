/// WHATWG HTML5 element/attribute allowlists, namespace classification, and strict URL scheme
/// validation (`al.std.text.markup.html_rules`) ported from `AemiHTML.HTMLSanitizer.Policy`.
///
/// ```al
/// let src: Span<u8> = "script>x</SCRIPT>"
/// let pos: u64 = unsafe { HTMLRules.findRawTextClose(src.rawPtr as u64, from: 7, len: src.count as u64, tagStart: 0, tagLen: 6) }
/// expect(pos == 8)
/// ```
proven mod al.std.text.markup.html_rules

use al.std.text.markup.document
use al.std.text.markup.tape
use al.std.text.markup.url_rules
use al.std.text.scan

/// Compact space-delimited ASCII word-list matcher (zero allocation, `O(n)` branch-free loop).
struct WordSet {
    private static fun wordMatches(
        _ doc: MarkupDocument, _ slot: u64, slotLen: u32, _ list: Str, start: u64, len: u64
    ) -> bool {
        if len != (slotLen as u64) {
            return false
        }
        let lp = list as *u8
        for k in 0..(slotLen as usize) {
            let b: u8 = doc.rangeByte(slot, at: k as u32)
            let low: u8 = (b >= 'A' && b <= 'Z') ? (b + 32) : b
            if low != unsafe { lp[start +% (k as u64)] } {
                return false
            }
        }
        true
    }

    static fun containsLower(_ doc: MarkupDocument, _ slot: u64, words list: Str) -> bool {
        let slotLen: u32 = doc.rangeSafeLength(slot)
        if slotLen == 0 {
            return false
        }
        let lp = list as *u8
        var i: u64 = 0
        for _ in 0..512 {
            let b: u8 = unsafe { lp[i] }
            if b == 0 {
                break
            }
            if b == ' ' {
                i +%= 1
                continue
            }
            let start: u64 = i
            for _ in 0..32 {
                let c: u8 = unsafe { lp[i] }
                if c == 0 || c == ' ' {
                    break
                }
                i +%= 1
            }
            if WordSet.wordMatches(doc, slot, slotLen: slotLen, list, start: start, len: i -% start) {
                return true
            }
        }
        false
    }
}

/// Zero-allocation WHATWG HTML5 tag, attribute, and URL security predicates over `MarkupDocument`.
pub struct HTMLRules: Sendable {
    /// Returns `true` for all 13 WHATWG HTML5 void elements (`area`, `base`, `br`, `col`, `embed`,
    /// `hr`, `img`, `input`, `link`, `meta`, `source`, `track`, `wbr`).
    pub static fun isVoidTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        WordSet.containsLower(doc, nameSlot, words: "area base br col embed hr img input link meta source track wbr")
    }

    /// Returns `true` for elements whose entire subtree must be dropped during HTML sanitization
    /// (`script`, `style`, `iframe`, `object`, `embed`, `applet`, `noscript`, `template`, `textarea`,
    /// `title`, `xmp`, `noembed`, `noframes`, `svg`, `math`).
    pub static fun isDropSubtreeTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        WordSet.containsLower(doc, nameSlot, words: "script style iframe object embed applet noscript")
            || WordSet.containsLower(doc, nameSlot, words: "template textarea title xmp noembed noframes svg math")
    }

    /// Returns `true` when `nameSlot` is in `AemiHTML.HTMLSanitizer.Policy.standard.allowedElements`.
    pub static fun isAllowedProseTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        WordSet.containsLower(doc, nameSlot, words: "a abbr article aside b bdi bdo blockquote br caption cite code")
            || WordSet.containsLower(doc, nameSlot, words: "col colgroup data dd del details dfn div dl dt em figure")
            || WordSet.containsLower(doc, nameSlot, words: "figcaption footer h1 h2 h3 h4 h5 h6 header hr i img ins")
            || WordSet.containsLower(doc, nameSlot, words: "kbd li main mark nav ol p picture pre q rp rt ruby s samp")
            || WordSet.containsLower(doc, nameSlot, words: "section small source span strong sub summary sup table")
            || WordSet.containsLower(doc, nameSlot, words: "tbody td tfoot th thead time tr u ul var wbr")
    }

    /// Returns `true` for URL-bearing attributes (`href`, `src`, `cite`, `action`, `formaction`).
    pub static fun isURLAttribute(_ doc: MarkupDocument, _ attrSlot: u64) -> bool {
        WordSet.containsLower(doc, attrSlot, words: "href src cite action formaction")
    }

    /// Returns `true` for `srcset` attributes requiring per-candidate URL validation.
    pub static fun isSrcsetAttribute(_ doc: MarkupDocument, _ attrSlot: u64) -> bool {
        doc.rangeEqualsLower(attrSlot, "srcset")
    }

    private static fun isLinkOrMediaAttr(_ doc: MarkupDocument, _ a: u64, onTag tag: u64) -> bool {
        if doc.rangeEqualsLower(tag, "a") {
            return WordSet.containsLower(doc, a, words: "href rel target hreflang download")
        }
        if doc.rangeEqualsLower(tag, "img") {
            return WordSet.containsLower(doc, a, words: "src srcset sizes alt width height loading decoding")
        }
        if doc.rangeEqualsLower(tag, "source") {
            return WordSet.containsLower(doc, a, words: "src srcset sizes media type")
        }
        false
    }

    private static fun isTableAttr(_ doc: MarkupDocument, _ a: u64, onTag tag: u64) -> bool {
        if doc.rangeEqualsLower(tag, "td") || doc.rangeEqualsLower(tag, "th") {
            return WordSet.containsLower(doc, a, words: "colspan rowspan headers scope")
        }
        if doc.rangeEqualsLower(tag, "ol") {
            return WordSet.containsLower(doc, a, words: "start reversed type")
        }
        (doc.rangeEqualsLower(tag, "col") || doc.rangeEqualsLower(tag, "colgroup"))
            && doc.rangeEqualsLower(a, "span")
    }

    private static fun isMetaAttr(_ doc: MarkupDocument, _ a: u64, onTag tag: u64) -> bool {
        if doc.rangeEqualsLower(tag, "time") || doc.rangeEqualsLower(tag, "ins")
            || doc.rangeEqualsLower(tag, "del") {
            return WordSet.containsLower(doc, a, words: "datetime cite")
        }
        if doc.rangeEqualsLower(tag, "blockquote") || doc.rangeEqualsLower(tag, "q") {
            return doc.rangeEqualsLower(a, "cite")
        }
        (doc.rangeEqualsLower(tag, "data") && doc.rangeEqualsLower(a, "value"))
            || (doc.rangeEqualsLower(tag, "details") && doc.rangeEqualsLower(a, "open"))
    }

    /// Returns `true` when `attrSlot` is allowed on `tagSlot` under the standard prose policy.
    /// Unconditionally rejects `on*` event handler attributes.
    pub static fun isAllowedAttribute(_ doc: MarkupDocument, _ attrSlot: u64, onTag tagSlot: u64) -> bool {
        if doc.rangeHasPrefixLower(attrSlot, "on") {
            return false
        }
        if doc.rangeHasPrefixLower(attrSlot, "aria-") {
            return true
        }
        if WordSet.containsLower(doc, attrSlot, words: "id class title lang dir role tabindex hidden") {
            return true
        }
        HTMLRules.isLinkOrMediaAttr(doc, attrSlot, onTag: tagSlot)
            || HTMLRules.isTableAttr(doc, attrSlot, onTag: tagSlot)
            || HTMLRules.isMetaAttr(doc, attrSlot, onTag: tagSlot)
    }

    /// Validates byte slice `[start..end)` of `valSlot` as a safe URL (strips ASCII controls `<= 0x20`
    /// and `0x7F`, rejects protocol-relative `//`, `/\`, and leading `\`, and allows only `#fragment`,
    /// `/path`, scheme-less relative paths, `http`/`https`/`mailto`/`tel`, and optional `data:image/*;`).
    pub static fun isSafeURLSlice(
        _ doc: MarkupDocument, _ valSlot: u64, from start: u32, to end: u32, allowDataImages: bool = false
    ) -> bool {
        URLRules.isSafeURLSlice(doc, valSlot, from: start, to: end, allowDataImages: allowDataImages)
    }

    /// Strict mXSS-safe URL validator ported from `AemiHTML.HTMLSanitizer.isSafeURL`.
    pub static fun isSafeURL(_ doc: MarkupDocument, _ valSlot: u64, allowDataImages: bool = false) -> bool {
        let len: u32 = doc.rangeSafeLength(valSlot)
        URLRules.isSafeURLSlice(doc, valSlot, from: 0, to: len, allowDataImages: allowDataImages)
    }

    /// Validates every comma-separated URL candidate in an HTML `srcset` attribute against `isSafeURLSlice`.
    pub static fun isSafeSrcset(_ doc: MarkupDocument, _ valSlot: u64, allowDataImages: bool = false) -> bool {
        URLRules.isSafeSrcset(doc, valSlot, allowDataImages: allowDataImages)
    }

    /// Returns `true` when any open element on `openStack[0..depth)` is a foreign HTML5 root (`svg` or `math`).
    pub static fun inForeignStack(ptr: u64, openStack: u64, depth: u32) -> bool
    spec { effects unsafe } {
        let stk: *u64 = openStack
        let lim: usize = depth <= 256 ? (depth as usize) : 256
        for i in 0..lim {
            let slot: u64 = stk[i]
            let off = MarkupTapeSlot.low(slot) as u64
            let end: u64 = off +% (MarkupTapeSlot.rangeLength(slot) as u64)
            if MarkupCodec.eqLowerASCII(ptr, start: off, end: end, "svg")
                || MarkupCodec.eqLowerASCII(ptr, start: off, end: end, "math") {
                return true
            }
        }
        false
    }

    /// Returns `true` for all 9 WHATWG HTML5 RAWTEXT/RCDATA elements (`script`, `style`, `xmp`, `iframe`,
    /// `noembed`, `noframes`, `noscript`, `textarea`, `title`) whose bodies must not parse nested tags/comments.
    pub static fun isHTMLRawTextTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        WordSet.containsLower(doc, nameSlot, words: "script style xmp iframe noembed noframes noscript textarea title")
    }

    private static fun isTagTerm(_ b: u8) -> bool { b == '>' || b == '/' || MarkupCodec.isSpace(b) }

    /// SIMD-accelerated scan for the matching HTML raw-text closing tag `</name` (case-insensitive).
    /// Returns the byte offset of `<` in `</name...>` or `len` if no closing tag exists.
    pub static fun findRawTextClose(_ ptr: u64, from start: u64, len: u64, tagStart: u64, tagLen: u64) -> u64
    spec { effects unsafe } {
        let bytes: *u8 = ptr
        var p: u64 = start
        while p < len limit 1_048_576 {
            let lt: u64 = ByteScan.findByte(ptr, from: p, to: len, needle: '<')
            if lt >= len {
                return len
            }
            if lt +% 2 +% tagLen < len && bytes[lt +% 1] == '/' {
                var matched = true
                for k in 0..(tagLen as usize) {
                    let a: u8 = bytes[lt +% 2 +% (k as u64)] | 32
                    let b: u8 = bytes[tagStart +% (k as u64)] | 32
                    if a != b {
                        matched = false
                        break
                    }
                }
                if matched && HTMLRules.isTagTerm(bytes[lt +% 2 +% tagLen]) {
                    return lt
                }
            }
            p = lt +% 1
        }
        len
    }

    /// Emits an HTML raw-text element's body (`<script>`, `<style>`, `<xmp>`, etc.) as a zero-copy text slot.
    pub static fun emitHTMLRawText(
        _ doc: MarkupDocument, ptr: u64, len: u64, nameSlot: u64, pos: inout u64
    ) throws(MarkupError)
    spec { effects unsafe } {
        let nOff = MarkupTapeSlot.low(nameSlot) as u64
        let nLen = MarkupTapeSlot.rangeLength(nameSlot) as u64
        let rawEnd: u64 = HTMLRules.findRawTextClose(ptr, from: pos, len: len, tagStart: nOff, tagLen: nLen)
        if rawEnd > pos {
            let tSlot: u64 = MarkupTapeSlot.packRange(
                tag: MarkupTag.text(), offset: pos as u32, length: (rawEnd -% pos) as u32, inScratch: false
            )
            let _ts: u32 = try doc.pushSlot(tSlot)
        }
        pos = rawEnd
    }
}

suite "HTMLRules Raw-Text Close Scanner" {
    test "findRawTextClose locates case-insensitive </SCRIPT> terminator and ignores partial prefixes" {
        let src: Span<u8> = "script>let x = '</scriptx>';</SCRIPT>"
        let found: u64 = unsafe { HTMLRules.findRawTextClose(src.rawPtr as u64, from: 7, len: src.count as u64, tagStart: 0, tagLen: 6) }
        expect(found == 28)
    }
}
