/// WHATWG HTML5 element/attribute allowlists, namespace classification, and strict URL scheme
/// validation (`al.std.text.markup.html_rules`) ported from `AemiHTML.HTMLSanitizer.Policy`.
mod al.std.text.markup.html_rules

use al.std.text.markup.document
use al.std.text.markup.tape
use al.std.text.scan

/// Compact space-delimited ASCII word-list matcher (zero allocation, `O(n)` branch-free loop).
struct WordSet {
    private fun wordMatches(
        _ doc: MarkupDocument, _ slot: u64, slotLen: u32, _ list: Str, start: u64, len: u64
    ) -> bool {
        if len != (slotLen as u64) { return false }
        for k in 0..(slotLen as usize) {
            let b: u8 = doc.rangeByte(slot, at: k as u32)
            let low: u8 = (b >= 65 && b <= 90) ? (b + 32) : b
            if low != UnsafeRawBuffer.stringByte(list, at: start +% (k as u64)) { return false }
        }
        true
    }

    fun containsLower(_ doc: MarkupDocument, _ slot: u64, words list: Str) -> bool {
        let slotLen: u32 = doc.rangeSafeLength(slot)
        if slotLen == 0 { return false }
        var i: u64 = 0
        for _ in 0..512 {
            let b: u8 = UnsafeRawBuffer.stringByte(list, at: i)
            if b == 0 { break }
            if b == 32 {
                i = i +% 1
                continue
            }
            let start: u64 = i
            for _ in 0..32 {
                let c: u8 = UnsafeRawBuffer.stringByte(list, at: i)
                if c == 0 || c == 32 { break }
                i = i +% 1
            }
            if WordSet.wordMatches(doc, slot, slotLen: slotLen, list, start: start, len: i -% start) {
                return true
            }
        }
        false
    }
}

/// Zero-allocation WHATWG HTML5 tag, attribute, and URL security predicates over `MarkupDocument`.
pub struct HTMLRules {
    /// Returns `true` for all 13 WHATWG HTML5 void elements (`area`, `base`, `br`, `col`, `embed`,
    /// `hr`, `img`, `input`, `link`, `meta`, `source`, `track`, `wbr`).
    pub fun isVoidTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        WordSet.containsLower(doc, nameSlot, words: "area base br col embed hr img input link meta source track wbr")
    }

    /// Returns `true` for elements whose entire subtree must be dropped during HTML sanitization
    /// (`script`, `style`, `iframe`, `object`, `embed`, `applet`, `noscript`, `template`, `textarea`,
    /// `title`, `xmp`, `noembed`, `noframes`, `svg`, `math`).
    pub fun isDropSubtreeTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        WordSet.containsLower(doc, nameSlot, words: "script style iframe object embed applet noscript")
            || WordSet.containsLower(doc, nameSlot, words: "template textarea title xmp noembed noframes svg math")
    }

    /// Returns `true` when `nameSlot` is in `AemiHTML.HTMLSanitizer.Policy.standard.allowedElements`.
    pub fun isAllowedProseTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        WordSet.containsLower(doc, nameSlot, words: "a abbr article aside b bdi bdo blockquote br caption cite code")
            || WordSet.containsLower(doc, nameSlot, words: "col colgroup data dd del details dfn div dl dt em figure")
            || WordSet.containsLower(doc, nameSlot, words: "figcaption footer h1 h2 h3 h4 h5 h6 header hr i img ins")
            || WordSet.containsLower(doc, nameSlot, words: "kbd li main mark nav ol p picture pre q rp rt ruby s samp")
            || WordSet.containsLower(doc, nameSlot, words: "section small source span strong sub summary sup table")
            || WordSet.containsLower(doc, nameSlot, words: "tbody td tfoot th thead time tr u ul var wbr")
    }

    /// Returns `true` for URL-bearing attributes (`href`, `src`, `cite`, `action`, `formaction`).
    pub fun isURLAttribute(_ doc: MarkupDocument, _ attrSlot: u64) -> bool {
        WordSet.containsLower(doc, attrSlot, words: "href src cite action formaction")
    }

    private fun isLinkOrMediaAttr(_ doc: MarkupDocument, _ a: u64, onTag tag: u64) -> bool {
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

    private fun isTableAttr(_ doc: MarkupDocument, _ a: u64, onTag tag: u64) -> bool {
        if doc.rangeEqualsLower(tag, "td") || doc.rangeEqualsLower(tag, "th") {
            return WordSet.containsLower(doc, a, words: "colspan rowspan headers scope")
        }
        if doc.rangeEqualsLower(tag, "ol") { return WordSet.containsLower(doc, a, words: "start reversed type") }
        (doc.rangeEqualsLower(tag, "col") || doc.rangeEqualsLower(tag, "colgroup"))
            && doc.rangeEqualsLower(a, "span")
    }

    private fun isMetaAttr(_ doc: MarkupDocument, _ a: u64, onTag tag: u64) -> bool {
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
    pub fun isAllowedAttribute(_ doc: MarkupDocument, _ attrSlot: u64, onTag tagSlot: u64) -> bool {
        if doc.rangeHasPrefixLower(attrSlot, "on") { return false }
        if doc.rangeHasPrefixLower(attrSlot, "aria-") { return true }
        if WordSet.containsLower(doc, attrSlot, words: "id class title lang dir role tabindex hidden") { return true }
        HTMLRules.isLinkOrMediaAttr(doc, attrSlot, onTag: tagSlot)
            || HTMLRules.isTableAttr(doc, attrSlot, onTag: tagSlot)
            || HTMLRules.isMetaAttr(doc, attrSlot, onTag: tagSlot)
    }

    private fun eqSpanPrefix(_ buf: Span<u8>, from off: usize, count: usize, _ lit: Str) -> bool {
        let cap: usize = count <= 256 ? count : 256
        for i in 0..16 {
            let b: u8 = UnsafeRawBuffer.stringByte(lit, at: i as u64)
            if b == 0 { return true }
            if off > cap || i >= cap -% off { return false }
            let idx: usize = off +% i
            if idx >= 256 || buf[idx] != b { return false }
        }
        false
    }

    private fun isStdScheme(_ buf: Span<u8>, schemeLen: usize) -> bool {
        if schemeLen == 3 { return HTMLRules.eqSpanPrefix(buf, from: 0, count: 3, "tel") }
        if schemeLen == 4 { return HTMLRules.eqSpanPrefix(buf, from: 0, count: 4, "http") }
        if schemeLen == 5 { return HTMLRules.eqSpanPrefix(buf, from: 0, count: 5, "https") }
        schemeLen == 6 && HTMLRules.eqSpanPrefix(buf, from: 0, count: 6, "mailto")
    }

    private fun isAllowedScheme(_ buf: Span<u8>, schemeLen: usize, totalLen: usize, allowData: bool) -> bool {
        if HTMLRules.isStdScheme(buf, schemeLen: schemeLen) { return true }
        if !allowData || schemeLen != 4 || !HTMLRules.eqSpanPrefix(buf, from: 0, count: 4, "data") { return false }
        HTMLRules.eqSpanPrefix(buf, from: 5, count: totalLen, "image/png;")
            || HTMLRules.eqSpanPrefix(buf, from: 5, count: totalLen, "image/jpeg;")
            || HTMLRules.eqSpanPrefix(buf, from: 5, count: totalLen, "image/webp;")
            || HTMLRules.eqSpanPrefix(buf, from: 5, count: totalLen, "image/gif;")
    }

    private fun normalizeURL(
        _ doc: MarkupDocument, _ valSlot: u64, mut clean: Span<u8>, mut sawLongColon: bool
    ) -> usize {
        let len: u32 = doc.rangeSafeLength(valSlot)
        var n: usize = 0
        sawLongColon = false
        for i in 0..(len as usize) {
            let b: u8 = doc.rangeByte(valSlot, at: i as u32)
            if b <= 0x20 || b == 0x7F { continue }
            let low: u8 = (b >= 65 && b <= 90) ? (b + 32) : b
            if n < 256 {
                clean[n] = low
                n = n +% 1
            } else {
                if low == 47 || low == 63 || low == 35 { break }
                if low == 58 {
                    sawLongColon = true
                    break
                }
            }
        }
        n
    }

    /// Strict mXSS-safe URL validator ported from `AemiHTML.HTMLSanitizer.isSafeURL`:
    /// strips all ASCII controls (`<= 0x20`, `0x7F`), rejects protocol-relative `//`, and permits only
    /// `#fragment`, `/path`, scheme-less relative paths, `http`/`https`/`mailto`/`tel`, and optional
    /// raster `data:image/*;` URLs. Never truncates before checking for `:` scheme smuggling.
    pub fun isSafeURL(_ doc: MarkupDocument, _ valSlot: u64, allowDataImages: bool = false) -> bool {
        var clean: Span<u8> = Span<u8>(stack: 256)
        var sawLongColon: bool = false
        let rawN: usize = HTMLRules.normalizeURL(doc, valSlot, mut clean, mut sawLongColon)
        if sawLongColon { return false }
        let n: usize = rawN <= 256 ? rawN : 256
        if n == 0 || clean[0] == 35 { return true }
        if clean[0] == 47 { return !(n >= 2 && clean[1] == 47) }
        for k in 0..n {
            let c: u8 = clean[k]
            if c == 47 || c == 63 || c == 35 { return k > 0 }
            if c == 58 {
                return HTMLRules.isAllowedScheme(clean, schemeLen: k, totalLen: n, allowData: allowDataImages)
            }
        }
        true
    }

    /// Returns `true` for HTML5 raw-text elements (`script`, `style`, `xmp`) whose body must be
    /// scanned verbatim up to the matching closing tag without interpreting `<` or `<!--`.
    pub fun isHTMLRawTextTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        WordSet.containsLower(doc, nameSlot, words: "script style xmp")
    }

    private fun isTagTerm(_ b: u8) -> bool { b == 62 || b == 47 || MarkupCodec.isSpace(b) }

    /// SIMD-accelerated scan for the matching HTML raw-text closing tag `</name` (case-insensitive).
    /// Returns the byte offset of `<` in `</name...>` or `len` if no closing tag exists.
    pub fun findRawTextClose(_ ptr: u64, from start: u64, len: u64, tagStart: u64, tagLen: u64) -> u64
    spec { effects unsafe } {
        var p: u64 = start
        for p < len limit 1_048_576 {
            let lt: u64 = ByteScan.findByte(ptr, from: p, to: len, needle: 60)
            if lt >= len { return len }
            if lt +% 2 +% tagLen < len && UnsafeRawBuffer.load<u8>(ptr, at: lt +% 1) == 47 {
                var matched: bool = true
                for k in 0..(tagLen as usize) {
                    let a: u8 = UnsafeRawBuffer.load<u8>(ptr, at: lt +% 2 +% (k as u64)) | 32
                    let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: tagStart +% (k as u64)) | 32
                    if a != b {
                        matched = false
                        break
                    }
                }
                if matched && HTMLRules.isTagTerm(UnsafeRawBuffer.load<u8>(ptr, at: lt +% 2 +% tagLen)) {
                    return lt
                }
            }
            p = lt +% 1
        }
        len
    }

    /// Emits an HTML raw-text element's body (`<script>`, `<style>`, `<xmp>`) as a zero-copy text slot.
    pub fun emitHTMLRawText(
        _ doc: MarkupDocument, ptr: u64, len: u64, nameSlot: u64, mut pos: u64
    ) throws(MarkupError)
    spec { effects unsafe } {
        let nOff: u64 = TapeSlot.low(nameSlot) as u64
        let nLen: u64 = TapeSlot.rangeLength(nameSlot) as u64
        let rawEnd: u64 = HTMLRules.findRawTextClose(ptr, from: pos, len: len, tagStart: nOff, tagLen: nLen)
        if rawEnd > pos {
            let tSlot: u64 = TapeSlot.packRange(
                tag: MarkupTag.text(), offset: pos as u32, length: (rawEnd -% pos) as u32, inScratch: false
            )
            let _ts: u32 = try doc.pushSlot(tSlot)
        }
        pos = rawEnd
    }
}
