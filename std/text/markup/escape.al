/// Linear UTF-8 markup sink & SIMD-accelerated `<script>`/`<style>` raw-text escaping
/// (`al.std.text.markup.escape`) ported from `AemiKernel.ByteSink` & `AemiHTML.HTMLScriptEscape`.
mod al.std.text.markup.escape

use al.std.text.markup.document
use al.std.text.scan

/// Linear owning UTF-8 byte sink with bounds-checked appends, strict HTML escaping, and comparisons.
pub linear struct MarkupBuffer {
    let data: u64
    let meta: u64
    let cap: u64

    /// Allocates an empty linear UTF-8 byte sink (`capacity` clamped to `[64, 16_777_216]`).
    pub static fun create(capacity: u64 = 1024) -> MarkupBuffer {
        let c: u64 = capacity < 64 ? 64 : (capacity > 16_777_216 ? 16_777_216 : capacity)
        let data: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: c) }
        let meta: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 16) }
        if data == 0 || meta == 0 {
            if data != 0 {
                unsafe { UnsafeRawBuffer.free(data) }
            }
            if meta != 0 {
                unsafe { UnsafeRawBuffer.free(meta) }
            }
            return MarkupBuffer(data: 0, meta: 0, cap: 0)
        }
        unsafe { UnsafeRawBuffer.store<u64>(meta, at: 0, 0) }
        unsafe { UnsafeRawBuffer.store<u64>(meta, at: 1, 0) }
        MarkupBuffer(data: data, meta: meta, cap: c)
    }

    /// Releases the underlying buffer cleanly.
    pub consuming fun release() {
        if self.data != 0 {
            unsafe { UnsafeRawBuffer.free(self.data) }
        }
        if self.meta != 0 {
            unsafe { UnsafeRawBuffer.free(self.meta) }
        }
    }

    /// Returns `true` when the underlying allocation succeeded.
    pub fun isValid() -> bool { self.data != 0 && self.meta != 0 }
    /// Returns `true` when any write attempted to exceed buffer capacity (enables fail-closed callers).
    pub fun didOverflow() -> bool {
        self.meta == 0 || unsafe { UnsafeRawBuffer.load<u64>(self.meta, at: 1) } != 0
    }
    /// Number of UTF-8 bytes currently written into this buffer.
    pub fun byteCount() -> u64 {
        self.meta == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u64>(self.meta, at: 0) }
    }
    /// Resets written length to `0` (used to fail closed on truncation).
    pub fun clear() {
        if self.meta != 0 {
            unsafe { UnsafeRawBuffer.store<u64>(self.meta, at: 0, 0) }
        }
    }
    /// Raw backing byte address (`effects unsafe`).
    pub fun rawBytes() -> u64 spec { effects unsafe } { self.data }

    /// Reads byte `index` (`0` if out of bounds).
    pub fun byte(at index: u64) -> u8 {
        if self.data == 0 || index >= self.byteCount() {
            return 0
        }
        unsafe { UnsafeRawBuffer.load<u8>(self.data, at: index) }
    }

    /// Appends a single byte if capacity permits; sets `didOverflow()` on capacity exhaustion.
    pub fun pushByte(_ b: u8) {
        if self.data == 0 || self.meta == 0 {
            return
        }
        let n: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.meta, at: 0) }
        if n >= self.cap {
            unsafe { UnsafeRawBuffer.store<u64>(self.meta, at: 1, 1) }
            return
        }
        unsafe { UnsafeRawBuffer.store<u8>(self.data, at: n, b) }
        unsafe { UnsafeRawBuffer.store<u64>(self.meta, at: 0, n +% 1) }
    }

    /// Appends a static ASCII/UTF-8 string literal.
    pub fun pushStr(_ lit: Str) {
        for i in 0..256 {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(lit, at: i as u64) }
            if b == 0 {
                break
            }
            self.pushByte(b)
        }
    }

    /// Appends a `MarkupDocument` range lowercased (for canonical lowercase HTML tag/attribute names).
    pub fun pushLowerRange(_ doc: MarkupDocument, _ slot: u64) {
        let len: u32 = doc.rangeSafeLength(slot)
        for i in 0..(len as usize) {
            let b: u8 = doc.rangeByte(slot, at: i as u32)
            self.pushByte((b >= 'A' && b <= 'Z') ? (b + 32) : b)
        }
    }

    /// Appends a `MarkupDocument` text range with strict HTML text escaping (`&`, `<`, `>`).
    pub fun pushEscapedText(_ doc: MarkupDocument, _ slot: u64) {
        let len: u32 = doc.rangeSafeLength(slot)
        for i in 0..(len as usize) {
            let b: u8 = doc.rangeByte(slot, at: i as u32)
            if b == '&' {
                self.pushStr("&amp;")
            } else if b == '<' {
                self.pushStr("&lt;")
            } else if b == '>' {
                self.pushStr("&gt;")
            } else {
                self.pushByte(b)
            }
        }
    }

    /// Appends a `MarkupDocument` attribute value with strict HTML attribute escaping (`&`, `"`, `<`, `>`).
    pub fun pushEscapedAttr(_ doc: MarkupDocument, _ slot: u64) {
        let len: u32 = doc.rangeSafeLength(slot)
        for i in 0..(len as usize) {
            let b: u8 = doc.rangeByte(slot, at: i as u32)
            if b == '&' {
                self.pushStr("&amp;")
            } else if b == '"' {
                self.pushStr("&quot;")
            } else if b == '<' {
                self.pushStr("&lt;")
            } else if b == '>' {
                self.pushStr("&gt;")
            } else {
                self.pushByte(b)
            }
        }
    }

    /// Returns `true` when this buffer's bytes equal `other`'s bytes exactly.
    pub fun equals(_ other: MarkupBuffer) -> bool {
        let n: u64 = self.byteCount()
        if n != other.byteCount() {
            return false
        }
        for i in 0..(n as usize) {
            if self.byte(at: i as u64) != other.byte(at: i as u64) {
                return false
            }
        }
        true
    }

    /// Returns `true` when `needleLower` (ASCII lowercase) occurs anywhere in this buffer (case-insensitive).
    pub fun containsLower(_ needleLower: Str) -> bool {
        var nLen: u64 = 0
        for i in 0..64 {
            if unsafe { UnsafeRawBuffer.stringByte(needleLower, at: i as u64) } == 0 {
                break
            }
            nLen = nLen +% 1
        }
        let total: u64 = self.byteCount()
        if nLen == 0 {
            return true
        }
        if nLen > total {
            return false
        }
        let limitPos: u64 = total -% nLen +% 1
        for i in 0..(limitPos as usize) {
            var ok = true
            for k in 0..(nLen as usize) {
                let b: u8 = self.byte(at: (i as u64) +% (k as u64))
                let low: u8 = (b >= 'A' && b <= 'Z') ? (b + 32) : b
                if low != unsafe { UnsafeRawBuffer.stringByte(needleLower, at: k as u64) } {
                    ok = false
                    break
                }
            }
            if ok {
                return true
            }
        }
        false
    }
}

/// WHATWG HTML5 §13.2.5.17–13.2.5.32 raw-text `<script>` / `<style>` escaping accelerated by
/// hardware `Simd16<u8>` `ByteScan.findByte(..., needle: 60)` (ported from `AemiHTML.HTMLScriptEscape`).
pub struct HTMLScriptEscape: Sendable {
    private static fun matchLowerAt(_ ptr: u64, at pos: u64, len: u64, _ lit: Str, litLen: u64) -> bool
    spec { effects unsafe } {
        if pos > len || litLen > len -% pos {
            return false
        }
        for k in 0..(litLen as usize) {
            let b: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos +% (k as u64))
            let low: u8 = (b >= 'A' && b <= 'Z') ? (b + 32) : b
            if low != UnsafeRawBuffer.stringByte(lit, at: k as u64) {
                return false
            }
        }
        true
    }

    private static fun copySpan(_ dst: MarkupBuffer, _ src: u64, from start: u64, to end: u64)
    spec { effects unsafe } {
        var i: u64 = start
        for i < end limit 1_048_576 {
            dst.pushByte(UnsafeRawBuffer.load<u8>(src, at: i))
            i = i +% 1
        }
    }

    private static fun copyStr(_ source: Str, len: inout u64) -> u64
    spec { effects unsafe } {
        len = 0
        for i in 0..4_194_304 {
            if UnsafeRawBuffer.stringByte(source, at: i as u64) == 0 {
                break
            }
            len = len +% 1
        }
        if UnsafeRawBuffer.stringByte(source, at: len) != 0 {
            return 0
        }
        let raw: u64 = UnsafeRawBuffer.alloc(bytes: len +% 1)
        if raw == 0 {
            return 0
        }
        for i in 0..(len as usize) {
            UnsafeRawBuffer.store<u8>(raw, at: i as u64, UnsafeRawBuffer.stringByte(source, at: i as u64))
        }
        raw
    }

    /// Neutralizes `<!--`, `<script`, and `</script` (ASCII case-insensitive) inside inline JS via SIMD scan.
    ///
    /// ```al
    /// let out: MarkupBuffer = HTMLScriptEscape.escapeScript("const s = \"<!-- <SCRIPT>x</ScRiPt>\";")
    /// !out.containsLower("<!--") && !out.containsLower("<script") && !out.containsLower("</script")
    /// ```
    pub static fun escapeScript(_ source: Str) -> MarkupBuffer {
        var len: u64 = 0
        let raw: u64 = unsafe { HTMLScriptEscape.copyStr(source, &len) }
        if raw == 0 {
            return MarkupBuffer.create(capacity: 64)
        }
        defer {
            unsafe { UnsafeRawBuffer.free(raw) }
        }
        unsafe { HTMLScriptEscape.escapeScriptBytes(raw, length: len) }
    }

    /// SIMD-accelerated `escapeScript` over borrowed raw bytes `ptr[0..length)`.
    pub static fun escapeScriptBytes(_ ptr: u64, length: u64) -> MarkupBuffer
    spec { effects unsafe } {
        let out = MarkupBuffer.create(capacity: length *% 3 +% 64)
        if ptr == 0 || !out.isValid() {
            return out
        }
        var pos: u64 = 0
        for pos < length limit 1_048_576 {
            let lt: u64 = ByteScan.findByte(ptr, from: pos, to: length, needle: '<')
            HTMLScriptEscape.copySpan(out, ptr, from: pos, to: lt)
            pos = lt
            if lt >= length {
                break
            }
            if HTMLScriptEscape.matchLowerAt(ptr, at: lt, len: length, "</script", litLen: 8) {
                out.pushStr(#"\u003C\/"#)
                HTMLScriptEscape.copySpan(out, ptr, from: lt +% 2, to: lt +% 8)
                pos = lt +% 8
            } else if HTMLScriptEscape.matchLowerAt(ptr, at: lt, len: length, "<script", litLen: 7) {
                out.pushStr(#"\u003C"#)
                HTMLScriptEscape.copySpan(out, ptr, from: lt +% 1, to: lt +% 7)
                pos = lt +% 7
            } else if HTMLScriptEscape.matchLowerAt(ptr, at: lt, len: length, "<!--", litLen: 4) {
                out.pushStr(#"\u003C!--"#)
                pos = lt +% 4
            } else {
                out.pushByte('<')
                pos = lt +% 1
            }
        }
        if pos < length || out.didOverflow() {
            out.clear()
        }
        out
    }

    /// Neutralizes `</style` (ASCII case-insensitive) inside inline CSS `<style>` raw text via SIMD scan.
    ///
    /// ```al
    /// let out: MarkupBuffer = HTMLScriptEscape.escapeStyle("body{content:'</STYLE>'}")
    /// !out.containsLower("</style") && out.containsLower("<\\/style")
    /// ```
    pub static fun escapeStyle(_ css: Str) -> MarkupBuffer {
        var len: u64 = 0
        let raw: u64 = unsafe { HTMLScriptEscape.copyStr(css, &len) }
        if raw == 0 {
            return MarkupBuffer.create(capacity: 64)
        }
        defer {
            unsafe { UnsafeRawBuffer.free(raw) }
        }
        unsafe { HTMLScriptEscape.escapeStyleBytes(raw, length: len) }
    }

    /// SIMD-accelerated `escapeStyle` over borrowed raw bytes `ptr[0..length)`.
    pub static fun escapeStyleBytes(_ ptr: u64, length: u64) -> MarkupBuffer
    spec { effects unsafe } {
        let out = MarkupBuffer.create(capacity: length *% 2 +% 32)
        if ptr == 0 || !out.isValid() {
            return out
        }
        var pos: u64 = 0
        for pos < length limit 1_048_576 {
            let lt: u64 = ByteScan.findByte(ptr, from: pos, to: length, needle: '<')
            HTMLScriptEscape.copySpan(out, ptr, from: pos, to: lt)
            pos = lt
            if lt >= length {
                break
            }
            if HTMLScriptEscape.matchLowerAt(ptr, at: lt, len: length, "</style", litLen: 7) {
                out.pushStr(#"<\/"#)
                HTMLScriptEscape.copySpan(out, ptr, from: lt +% 2, to: lt +% 7)
                pos = lt +% 7
            } else {
                out.pushByte('<')
                pos = lt +% 1
            }
        }
        if pos < length || out.didOverflow() {
            out.clear()
        }
        out
    }
}

suite "HTMLScriptEscape Script & Style XSS Neutralization" {
    test "escapeStyle neutralizes case-insensitive </STYLE> closing tags" {
        let out: MarkupBuffer = HTMLScriptEscape.escapeStyle("body{content:'</STYLE>'}")
        expect(out.isValid())
        expect(!out.containsLower("</style"))
        expect(out.containsLower(#"<\/style"#))
    }

    test "escapeScript neutralizes <!--, <SCRIPT>, and </ScRiPt> tokens" {
        let out: MarkupBuffer = HTMLScriptEscape.escapeScript(#"const s = "<!-- <SCRIPT>x</ScRiPt>";"#)
        expect(out.isValid())
        expect(!out.containsLower("<!--") && !out.containsLower("<script") && !out.containsLower("</script"))
    }
}
