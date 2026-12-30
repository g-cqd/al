/// Linear UTF-8 markup sink (`MarkupBuffer` backed by single-allocation `CheckedByteWriter` + `Span<u8>`)
/// & SIMD-accelerated `<script>`/`<style>` raw-text escaping (`al.std.text.markup.escape`, `t624`).
proven mod al.std.text.markup.escape

use al.std.core.byte_writer
use al.std.text.markup.document
use al.std.text.scan
use al.std.text.string
use al.std.text.text_stream

/// Single-allocation linear UTF-8 byte sink delegating bounds-checked writes and overflow latching
/// to `al.std.core.byte_writer.CheckedByteWriter` over `[16 B header | cap B payload]`.
pub linear struct MarkupBuffer {
    let base: u64
    let cap: u64

    /// Allocates an empty single-block linear UTF-8 byte sink (`capacity` clamped to `[64, 16_777_216]`).
    pub init(capacity: u64 = 1024) {
        let c: u64 = capacity < 64 ? 64 : (capacity > 16_777_216 ? 16_777_216 : capacity)
        let base: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: c +% 16) }
        if base == 0 {
            return MarkupBuffer(base: 0, cap: 0)
        }
        unsafe {
            var hdr: *u64 = base
            hdr[0] = 0
            hdr[1] = 0
        }
        MarkupBuffer(base: base, cap: c)
    }

    /// Releases the single backing allocation cleanly.
    pub consuming fun release() {
        if self.base != 0 {
            unsafe { UnsafeRawBuffer.free(self.base) }
        }
    }

    /// `true` when the underlying allocation succeeded.
    pub var isValid: bool { self.base != 0 }

    /// `true` when any write attempted to exceed buffer capacity (fail-closed latch).
    pub var didOverflow: bool {
        self.base == 0 || unsafe { (self.base as *u64)[1] } != 0
    }

    /// Number of UTF-8 bytes currently written into this buffer.
    pub var byteCount: u64 {
        self.base == 0 ? 0 : unsafe { (self.base as *u64)[0] }
    }

    /// Zero-copy `Span<u8>` view over the currently written `0..<byteCount` bytes.
    pub fun asSpan() -> Span<u8> {
        if self.base == 0 {
            return unsafe { Span(0 as *u8, count: 0) }
        }
        unsafe { Span((self.base +% 16) as *u8, count: self.byteCount as usize) }
    }

    /// Resets written length to `0` (used to fail closed on truncation).
    pub fun clear() {
        if self.base != 0 {
            unsafe {
                var hdr: *u64 = self.base
                hdr[0] = 0
            }
        }
    }

    /// Raw backing byte address (`effects unsafe`).
    pub var rawBytes: u64 spec { effects unsafe } {
        self.base == 0 ? 0 : (self.base +% 16)
    }

    /// Reads byte `index` (`0` if out of bounds).
    pub fun byte(at index: u64) -> u8 {
        if self.base == 0 || index >= self.byteCount {
            return 0
        }
        unsafe { ((self.base +% 16) as *u8)[index] }
    }

    private fun openWriter() -> CheckedByteWriter {
        let len: usize = self.base == 0 ? 0 : (unsafe { (self.base as *u64)[0] } as usize)
        let poisoned: bool = self.base == 0 || unsafe { (self.base as *u64)[1] } != 0
        CheckedByteWriter.at(len, poisoned: poisoned)
    }

    private fun commitWriter(_ w: CheckedByteWriter) {
        if self.base != 0 {
            unsafe {
                var hdr: *u64 = self.base
                hdr[0] = w.len as u64
                hdr[1] = w.poisoned ? 1 : 0
            }
        }
    }

    /// Appends a single byte via `CheckedByteWriter`; latches `didOverflow()` on exhaustion.
    pub fun pushByte(_ b: u8) {
        if self.base == 0 { return }
        var dst: Span<u8> = unsafe { Span((self.base +% 16) as *u8, count: self.cap as usize) }
        var w: CheckedByteWriter = self.openWriter()
        let _ok: bool = w.putByte(&dst, b)
        self.commitWriter(w)
    }

    /// Appends a raw `Span<u8>` slice via `CheckedByteWriter`; latches `didOverflow` on exhaustion.
    pub fun pushSlice(_ src: Span<u8>) {
        if self.base == 0 || src.count == 0 { return }
        var dst: Span<u8> = unsafe { Span((self.base +% 16) as *u8, count: self.cap as usize) }
        var w: CheckedByteWriter = self.openWriter()
        let _ok: bool = w.putSlice(&dst, src)
        self.commitWriter(w)
    }

    /// Appends a static ASCII/UTF-8 string literal via `CheckedByteWriter`.
    pub fun pushStr(_ lit: Str) {
        if self.base == 0 { return }
        let lp = lit as *u8
        var n: usize = 0
        for i in 0..256 {
            if unsafe { lp[i] } == 0 { break }
            n +%= 1
        }
        self.pushSlice(unsafe { Span(lp, count: n) })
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
            if b == '&' { self.pushStr("&amp;") }
            else if b == '<' { self.pushStr("&lt;") }
            else if b == '>' { self.pushStr("&gt;") }
            else { self.pushByte(b) }
        }
    }

    /// Appends a `MarkupDocument` attribute value with strict HTML attribute escaping (`&`, `"`, `<`, `>`).
    pub fun pushEscapedAttr(_ doc: MarkupDocument, _ slot: u64) {
        let len: u32 = doc.rangeSafeLength(slot)
        for i in 0..(len as usize) {
            let b: u8 = doc.rangeByte(slot, at: i as u32)
            if b == '&' { self.pushStr("&amp;") }
            else if b == '"' { self.pushStr("&quot;") }
            else if b == '<' { self.pushStr("&lt;") }
            else if b == '>' { self.pushStr("&gt;") }
            else { self.pushByte(b) }
        }
    }

    /// Returns `true` when this buffer's bytes equal `other`'s bytes exactly.
    pub fun equals(_ other: MarkupBuffer) -> bool {
        let a: Span<u8> = self.asSpan()
        let b: Span<u8> = other.asSpan()
        if a.count != b.count { return false }
        for i in 0..a.count {
            if a[i] != b[i] { return false }
        }
        true
    }

    /// Returns `true` when `needleLower` (ASCII lowercase) occurs anywhere in this buffer (case-insensitive).
    pub fun containsLower(_ needleLower: Str) -> bool {
        let np = needleLower as *u8
        var nLen: usize = 0
        for i in 0..64 {
            if unsafe { np[i] } == 0 { break }
            nLen +%= 1
        }
        if nLen == 0 { return true }
        let hay: Span<u8> = self.asSpan()
        if nLen > hay.count { return false }
        let limitPos: usize = hay.count -% nLen +% 1
        for i in 0..limitPos {
            var ok = true
            for k in 0..nLen {
                let b: u8 = hay[i +% k]
                let low: u8 = (b >= 'A' && b <= 'Z') ? (b + 32) : b
                if low != unsafe { np[k] } {
                    ok = false
                    break
                }
            }
            if ok { return true }
        }
        false
    }
}

/// WHATWG HTML5 §13.2.5.17–13.2.5.32 raw-text `<script>` / `<style>` escaping accelerated by
/// hardware `Simd16<u8>` `ByteScan.findByte(..., needle: '<')`.
pub struct HTMLScriptEscape: Sendable {
    private static fun matchLowerAt(_ ptr: u64, at pos: u64, len: u64, _ lit: Str, litLen: u64) -> bool
    spec { effects unsafe } {
        if pos > len || litLen > len -% pos { return false }
        let p: *u8 = ptr
        let lp = lit as *u8
        for k in 0..(litLen as usize) {
            let b: u8 = p[pos +% (k as u64)]
            let low: u8 = (b >= 'A' && b <= 'Z') ? (b + 32) : b
            if low != lp[k] { return false }
        }
        true
    }

    private static fun copySpan(_ dst: MarkupBuffer, _ src: u64, from start: u64, to end: u64)
    spec { effects unsafe } {
        if end > start { dst.pushSlice(Span((src +% start) as *u8, count: (end -% start) as usize)) }
    }

    private static fun copyStr(_ source: Str, len: inout u64) -> u64
    spec { effects unsafe } {
        let sp = source as *u8
        len = 0
        for i in 0..4_194_304 {
            if sp[i] == 0 { break }
            len +%= 1
        }
        if sp[len] != 0 { return 0 }
        let raw: u64 = UnsafeRawBuffer.alloc(bytes: len +% 1)
        if raw == 0 { return 0 }
        var dp: *u8 = raw
        for i in 0..(len as usize) { dp[i] = sp[i] }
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
        if raw == 0 { return MarkupBuffer(capacity: 64) }
        defer { unsafe { UnsafeRawBuffer.free(raw) } }
        unsafe { HTMLScriptEscape.escapeScriptBytes(raw, length: len) }
    }

    /// SIMD-accelerated `escapeScript` over borrowed raw bytes `ptr[0..length)`.
    pub static fun escapeScriptBytes(_ ptr: u64, length: u64) -> MarkupBuffer
    spec { effects unsafe } {
        let out = MarkupBuffer(capacity: length *% 3 +% 64)
        if ptr == 0 || !out.isValid { return out }
        var pos: u64 = 0
        while pos < length limit 1_048_576 {
            let lt: u64 = ByteScan.findByte(ptr, from: pos, to: length, needle: '<')
            HTMLScriptEscape.copySpan(out, ptr, from: pos, to: lt)
            pos = lt
            if lt >= length { break }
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
        if pos < length || out.didOverflow { out.clear() }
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
        if raw == 0 { return MarkupBuffer(capacity: 64) }
        defer { unsafe { UnsafeRawBuffer.free(raw) } }
        unsafe { HTMLScriptEscape.escapeStyleBytes(raw, length: len) }
    }

    /// SIMD-accelerated `escapeStyle` over borrowed raw bytes `ptr[0..length)`.
    pub static fun escapeStyleBytes(_ ptr: u64, length: u64) -> MarkupBuffer
    spec { effects unsafe } {
        let out = MarkupBuffer(capacity: length *% 2 +% 32)
        if ptr == 0 || !out.isValid { return out }
        var pos: u64 = 0
        while pos < length limit 1_048_576 {
            let lt: u64 = ByteScan.findByte(ptr, from: pos, to: length, needle: '<')
            HTMLScriptEscape.copySpan(out, ptr, from: pos, to: lt)
            pos = lt
            if lt >= length { break }
            if HTMLScriptEscape.matchLowerAt(ptr, at: lt, len: length, "</style", litLen: 7) {
                out.pushStr(#"<\/"#)
                HTMLScriptEscape.copySpan(out, ptr, from: lt +% 2, to: lt +% 7)
                pos = lt +% 7
            } else {
                out.pushByte('<')
                pos = lt +% 1
            }
        }
        if pos < length || out.didOverflow { out.clear() }
        out
    }
}

/// Zero-allocation HTML5 text & attribute escaper over `TextOutputStream` plus buffer-free `String` companions (`proven`).
pub struct HtmlEscape: Sendable {
    private static fun entityFor(_ b: u8, inAttr: bool) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch b {
            case '&' { b"&amp;" }
            case '<' { b"&lt;" }
            case '>' { b"&gt;" }
            case '"' { inAttr ? b"&quot;" : b"" }
            case '\'' { inAttr ? b"&apos;" : b"" }
            default { b"" }
        }
    }

    @inline(always)
    private static fun htmlSpecialMask16(
        _ v: Simd16<u8>, _ vAmp: Simd16<u8>, _ vLt: Simd16<u8>, _ vGt: Simd16<u8>, _ vQ: Simd16<u8>, _ vAp: Simd16<u8>
    ) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        v.eqMask(vAmp) | v.eqMask(vLt) | v.eqMask(vGt) | v.eqMask(vQ) | v.eqMask(vAp)
    }

    @inline(always)
    private static fun isHtmlSpecialByte(_ b: u8, inAttr: bool) -> bool spec { effects no_alloc, no_recursion } {
        b == '&' || b == '<' || b == '>' || (inAttr && (b == '"' || b == '\''))
    }

    @inline(always)
    private static fun clampCount(_ hit: usize, count: usize) -> usize spec { effects no_alloc, no_recursion } {
        hit <= count ? hit : count
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B scan for HTML special bytes (`& < >`, plus `" '` when `inAttr`).
    pub @target(simd) static fun findSpecial64(_ src: Span<u8>, from start: usize, inAttr: bool) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count; ensures result >= start && result <= src.count } {
        var i: usize = start
        let count: usize = src.count
        let vAmp = Simd16<u8>.splat('&')
        let vLt = Simd16<u8>.splat('<')
        let vGt = Simd16<u8>.splat('>')
        let vQ = Simd16<u8>.splat(inAttr ? '"' : '&')
        let vAp = Simd16<u8>.splat(inAttr ? '\'' : '&')
        while count -% i >= 64 invariant i >= start && i <= count limit count -% i {
            let m0 = HtmlEscape.htmlSpecialMask16(Simd16<u8>.load(src, at: i), vAmp, vLt, vGt, vQ, vAp)
            let m1 = HtmlEscape.htmlSpecialMask16(Simd16<u8>.load(src, at: i +% 16), vAmp, vLt, vGt, vQ, vAp)
            let m2 = HtmlEscape.htmlSpecialMask16(Simd16<u8>.load(src, at: i +% 32), vAmp, vLt, vGt, vQ, vAp)
            let m3 = HtmlEscape.htmlSpecialMask16(Simd16<u8>.load(src, at: i +% 48), vAmp, vLt, vGt, vQ, vAp)
            if (m0 | m1 | m2 | m3).anyNonzero() { return HtmlEscape.clampCount(i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), count: count) }
            i +%= 64
        }
        while count -% i >= 16 invariant i >= start && i <= count limit count -% i {
            let mask: u32 = HtmlEscape.htmlSpecialMask16(Simd16<u8>.load(src, at: i), vAmp, vLt, vGt, vQ, vAp).movemask()
            if mask != 0 { return HtmlEscape.clampCount(i +% (Bits.trailingZeros32(mask) as usize), count: count) }
            i +%= 16
        }
        while i < count invariant i >= start && i <= count limit 16 {
            if HtmlEscape.isHtmlSpecialByte(src[i], inAttr: inAttr) { return i }
            i +%= 1
        }
        count
    }

    /// Single-proxy `@target(scalar)` fallback for `findSpecial64`.
    pub @target(scalar) static fun findSpecial64(_ src: Span<u8>, from start: usize, inAttr: bool) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count; ensures result >= start && result <= src.count } {
        var i: usize = start
        while i < src.count invariant i >= start && i <= src.count limit src.count -% i {
            let b: u8 = src[i]
            if b == '&' || b == '<' || b == '>' || (inAttr && (b == '"' || b == '\'')) { return i }
            i +%= 1
        }
        src.count
    }

    private static fun writeStream(to stream: inout some TextOutputStream, _ src: Span<u8>, inAttr: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        var seg: usize = 0
        while seg < src.count limit src.count +% 1 {
            let hit: usize = HtmlEscape.findSpecial64(src, from: seg, inAttr: inAttr)
            if hit > seg && !stream.write(text: src[seg..hit]) { return false }
            if hit >= src.count { return true }
            let ent: Span<u8> = HtmlEscape.entityFor(src[hit], inAttr: inAttr)
            if !stream.write(text: ent) { return false }
            seg = hit +% 1
        }
        true
    }

    /// Streams HTML5 text-escaped bytes (`&`, `<`, `>`) directly into `stream` (`0` heap allocs on `TextSpanSink`).
    pub static fun writeText(to stream: inout some TextOutputStream, _ src: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        HtmlEscape.writeStream(to: &stream, src, inAttr: false)
    }

    /// Streams HTML5 attribute-escaped bytes (`&`, `<`, `>`, `"`, `'`) directly into `stream` (`0` heap allocs on `TextSpanSink`).
    pub static fun writeAttr(to stream: inout some TextOutputStream, _ src: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        HtmlEscape.writeStream(to: &stream, src, inAttr: true)
    }

    /// Buffer-free HTML5 text escaper returning an owned `String` (inline SSO for short strings, `0` leaks).
    pub static fun escapeText(_ src: Span<u8>) -> String {
        var dst = String(capacity: src.count)
        _ = HtmlEscape.writeText(to: &dst, src)
        dst
    }

    /// Buffer-free HTML5 attribute escaper returning an owned `String` (escapes `& < > " '`, `0` leaks).
    pub static fun escapeAttr(_ src: Span<u8>) -> String {
        var dst = String(capacity: src.count)
        _ = HtmlEscape.writeAttr(to: &dst, src)
        dst
    }
}

suite "HTMLScriptEscape Script & Style XSS Neutralization" {
    test "escapeStyle neutralizes case-insensitive </STYLE> closing tags" {
        let out: MarkupBuffer = HTMLScriptEscape.escapeStyle("body{content:'</STYLE>'}")
        expect(out.isValid && out.asSpan().count == (out.byteCount as usize))
        expect(!out.containsLower("</style"))
        expect(out.containsLower(#"<\/style"#))
    }

    test "escapeScript neutralizes <!--, <SCRIPT>, and </ScRiPt> tokens" {
        let out: MarkupBuffer = HTMLScriptEscape.escapeScript(#"const s = "<!-- <SCRIPT>x</ScRiPt>";"#)
        expect(out.isValid)
        expect(!out.containsLower("<!--") && !out.containsLower("<script") && !out.containsLower("</script"))
    }
}
