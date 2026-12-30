/// AST-based, iterative (zero-recursion), mXSS-safe HTML5 sanitizer (`al.std.text.markup.sanitize`)
/// ported & upgraded from `AemiHTML.HTMLSanitizer`.
///
/// Parses untrusted HTML into `MarkupDocument` + `MarkupTree`, drops foreign SVG/MathML namespaces
/// and dangerous subtrees (`script`, `style`, `iframe`, `template`, `noscript`, etc.), filters tags,
/// attributes, and URL schemes via `HTMLRules`, and re-serializes deterministically into
/// `MarkupBuffer` (satisfying the mXSS idempotency invariant `sanitize(sanitize(x)) == sanitize(x)`).
proven mod al.std.text.markup.sanitize

use al.std.text.markup.document
use al.std.text.markup.escape
use al.std.text.markup.html_rules
use al.std.text.markup.parser
use al.std.text.markup.tape
use al.std.text.markup.tree
use al.std.text.string
use al.std.text.text_stream

/// AST-based, iterative (zero-recursion), mXSS-safe HTML5 sanitizer ported from `AemiHTML.HTMLSanitizer`.
pub struct HTMLSanitizer: Sendable {
    /// Sentinel returned by `findDirectBody`/`findTopLevelBody` when top-level sibling cap is exceeded (`AL-BUG-21`).
    private static let siblingCapExceeded: u32 = 0xFFFF_FFFE
    /// Maximum top-level sibling scan budget before failing closed (`AL-BUG-21`).
    pub static let maxTopLevelSiblings: usize = 4096

    @inline(always)
    private static fun clampEnd(_ pos: usize, end: usize) -> usize spec { effects no_alloc, no_recursion } { pos <= end ? pos : end }

    @inline(always)
    private static fun unsafeHtmlMask16(_ c: Simd16<u8>, _ vLt: Simd16<u8>, _ vGt: Simd16<u8>, _ vAmp: Simd16<u8>, _ vDq: Simd16<u8>, _ vSq: Simd16<u8>, _ vCr: Simd16<u8>, _ vNul: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        c.eqMask(vLt) | c.eqMask(vGt) | c.eqMask(vAmp) | c.eqMask(vDq) | c.eqMask(vSq) | c.eqMask(vCr) | c.eqMask(vNul)
    }

    @inline(always)
    private static fun isUnsafeHtmlScalar(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == '<' || b == '>' || b == '&' || b == '"' || b == '\'' || b == '\r' || b == 0
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` scanner locating the first unsafe HTML byte (`<`, `>`, `&`, `"`, `'`, `\r`, `\0`).
    pub @target(simd) static fun findUnsafeHtmlByte(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count; ensures result >= start && result <= src.count } {
        let end: usize = src.count
        let vLt = Simd16<u8>.splat('<')
        let vGt = Simd16<u8>.splat('>')
        let vAmp = Simd16<u8>.splat('&')
        let vDq = Simd16<u8>.splat('"')
        let vSq = Simd16<u8>.splat('\'')
        let vCr = Simd16<u8>.splat('\r')
        let vNul = Simd16<u8>.splat(0)
        var i: usize = start
        while end -% i >= 64 invariant i >= start && i <= end limit end -% i {
            let m0 = HTMLSanitizer.unsafeHtmlMask16(Simd16<u8>.load(src, at: i), vLt, vGt, vAmp, vDq, vSq, vCr, vNul)
            let m1 = HTMLSanitizer.unsafeHtmlMask16(Simd16<u8>.load(src, at: i +% 16), vLt, vGt, vAmp, vDq, vSq, vCr, vNul)
            let m2 = HTMLSanitizer.unsafeHtmlMask16(Simd16<u8>.load(src, at: i +% 32), vLt, vGt, vAmp, vDq, vSq, vCr, vNul)
            let m3 = HTMLSanitizer.unsafeHtmlMask16(Simd16<u8>.load(src, at: i +% 48), vLt, vGt, vAmp, vDq, vSq, vCr, vNul)
            if (m0 | m1 | m2 | m3).anyNonzero() { return HTMLSanitizer.clampEnd(i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end) }
            i +%= 64
        }
        while end -% i >= 16 invariant i >= start && i <= end limit end -% i {
            let mask: u32 = HTMLSanitizer.unsafeHtmlMask16(Simd16<u8>.load(src, at: i), vLt, vGt, vAmp, vDq, vSq, vCr, vNul).movemask() & 0xFFFF
            if mask != 0 { return HTMLSanitizer.clampEnd(i +% (Bits.trailingZeros32(mask) as usize), end: end) }
            i +%= 16
        }
        while i < end invariant i >= start && i <= end limit 16 {
            if HTMLSanitizer.isUnsafeHtmlScalar(src[i]) { return i }
            i +%= 1
        }
        end
    }

    /// Scalar fallback for `findUnsafeHtmlByte`.
    pub @target(scalar) static fun findUnsafeHtmlByte(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count; ensures result >= start && result <= src.count } {
        for i in start..src.count { if HTMLSanitizer.isUnsafeHtmlScalar(src[i]) { return i } }
        src.count
    }

    /// Returns `true` iff `src` contains no HTML tags, entities, quotes, CR, or NUL bytes (safe for O(N) 64B pass-through).
    pub static fun isPlainSafeText(_ src: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        HTMLSanitizer.findUnsafeHtmlByte(src, from: 0) == src.count
    }

    private static fun emitOpenTag(
        _ doc: MarkupDocument, tok: u32, nameSlot: u64, allowDataImages: bool, into out: MarkupBuffer
    ) {
        out.pushByte('<')
        out.pushLowerRange(doc, nameSlot)
        let cnt = doc.attributeCount(tok) as usize
        for a in 0..cnt {
            let aName: u64 = doc.slot(tok +% 2 +% ((a as u32) *% 2))
            let aVal: u64 = doc.slot(tok +% 3 +% ((a as u32) *% 2))
            if !HTMLRules.isAllowedAttribute(doc, aName, onTag: nameSlot) {
                continue
            }
            if HTMLRules.isURLAttribute(doc, aName)
                && !HTMLRules.isSafeURL(doc, aVal, allowDataImages: allowDataImages) { continue }
            if HTMLRules.isSrcsetAttribute(doc, aName)
                && !HTMLRules.isSafeSrcset(doc, aVal, allowDataImages: allowDataImages) { continue }
            out.pushByte(' ')
            out.pushLowerRange(doc, aName)
            out.pushStr("=\"")
            out.pushEscapedAttr(doc, aVal)
            out.pushByte('"')
        }
        out.pushByte('>')
    }

    private static fun findDirectBody(_ doc: MarkupDocument, _ tree: MarkupTree, parent: u32, maxSiblings: usize) -> u32 {
        var sub: u32 = tree.firstChild(parent)
        for _ in 0..maxSiblings {
            if sub == MarkupNodeID.none {
                return MarkupNodeID.none
            }
            if tree.kind(sub) == MarkupNodeKind.element
                && tree.namespace(sub) == MarkupNamespace.html
                && doc.rangeEqualsLower(doc.elementNameSlot(tree.tokenSlot(sub)), "body") {
                return sub
            }
            sub = tree.nextSibling(sub)
        }
        sub != MarkupNodeID.none ? HTMLSanitizer.siblingCapExceeded : MarkupNodeID.none
    }

    private static fun findTopLevelBody(_ doc: MarkupDocument, _ tree: MarkupTree, maxSiblings: usize) -> u32 {
        let direct: u32 = HTMLSanitizer.findDirectBody(doc, tree, parent: 0, maxSiblings: maxSiblings)
        if direct != MarkupNodeID.none {
            return direct
        }
        var child: u32 = tree.firstChild(0)
        for _ in 0..maxSiblings {
            if child == MarkupNodeID.none {
                return MarkupNodeID.none
            }
            if tree.kind(child) == MarkupNodeKind.element
                && tree.namespace(child) == MarkupNamespace.html
                && doc.rangeEqualsLower(doc.elementNameSlot(tree.tokenSlot(child)), "html") {
                let b: u32 = HTMLSanitizer.findDirectBody(doc, tree, parent: child, maxSiblings: maxSiblings)
                if b != MarkupNodeID.none {
                    return b
                }
            }
            child = tree.nextSibling(child)
        }
        child != MarkupNodeID.none ? HTMLSanitizer.siblingCapExceeded : MarkupNodeID.none
    }

    private static fun closeUnwound(
        _ doc: MarkupDocument, _ tree: MarkupTree, _ stack: Span<u32>, top: inout usize,
        untilDepth: u32, into out: MarkupBuffer
    ) {
        for _ in 0..256 {
            if top == 0 || top > 256 {
                break
            }
            let idx: usize = top - 1
            let openNode: u32 = stack[idx]
            if tree.depth(openNode) < untilDepth {
                break
            }
            top = idx
            out.pushStr("</")
            out.pushLowerRange(doc, doc.elementNameSlot(tree.tokenSlot(openNode)))
            out.pushByte('>')
        }
    }

    private static fun visitNode(
        _ doc: MarkupDocument, _ tree: MarkupTree, cur: u32, root: u32, allowDataImages: bool,
        closeStack: inout Span<u32>, closeTop: inout usize, into out: MarkupBuffer
    ) -> u32 {
        let k: u8 = tree.kind(cur)
        if k == MarkupNodeKind.text {
            out.pushEscapedText(doc, doc.slot(tree.tokenSlot(cur)))
            return tree.nextPreorder(after: cur, within: root)
        }
        if k != MarkupNodeKind.element {
            return tree.nextAfterSubtree(skipping: cur, within: root)
        }
        let tok: u32 = tree.tokenSlot(cur)
        let nameSlot: u64 = doc.elementNameSlot(tok)
        if tree.namespace(cur) != MarkupNamespace.html || HTMLRules.isDropSubtreeTag(doc, nameSlot) {
            return tree.nextAfterSubtree(skipping: cur, within: root)
        }
        if HTMLRules.isAllowedProseTag(doc, nameSlot) {
            HTMLSanitizer.emitOpenTag(doc, tok: tok, nameSlot: nameSlot, allowDataImages: allowDataImages, into: out)
            if !HTMLRules.isVoidTag(doc, nameSlot) && closeTop < 256 {
                closeStack[closeTop] = cur
                closeTop +%= 1
            }
        }
        tree.nextPreorder(after: cur, within: root)
    }

    /// Sanitizes an already-parsed `MarkupDocument` with an explicit top-level sibling scan cap (`AL-BUG-21`).
    /// Fails closed (returns an empty buffer) if sibling cap, preorder step cap, or output capacity is exceeded.
    pub static fun sanitizeDocumentBounded(
        _ doc: MarkupDocument, allowDataImages: bool = false, maxSiblings: usize = 4096
    ) -> MarkupBuffer {
        let tree = MarkupTree.build(from: doc, isHTML: true)
        let body: u32 = HTMLSanitizer.findTopLevelBody(doc, tree, maxSiblings: maxSiblings)
        let estCap: u64 = (doc.sourceLength() +% (doc.scratchCount() as u64)) *% 6 +% 256
        let out = MarkupBuffer(capacity: estCap)
        if !tree.isValid || !out.isValid || body == HTMLSanitizer.siblingCapExceeded {
            return out
        }
        let root: u32 = body != MarkupNodeID.none ? body : 0
        var closeStack = Span<u32>(stack: 256)
        var closeTop: usize = 0
        var cur: u32 = tree.firstChild(root)
        for _ in 0..1_048_576 {
            if cur == MarkupNodeID.none {
                break
            }
            HTMLSanitizer.closeUnwound(doc, tree, closeStack, &closeTop, untilDepth: tree.depth(cur), into: out)
            cur = HTMLSanitizer.visitNode(
                doc, tree, cur: cur, root: root, allowDataImages: allowDataImages,
                &closeStack, &closeTop, into: out
            )
        }
        HTMLSanitizer.closeUnwound(doc, tree, closeStack, &closeTop, untilDepth: 0, into: out)
        if cur != MarkupNodeID.none || out.didOverflow {
            out.clear()
        }
        out
    }

    /// Sanitizes an already-parsed `MarkupDocument` into an mXSS-safe, deterministic `MarkupBuffer`.
    /// Fails closed (returns empty buffer) if output capacity, sibling cap, or step cap overflows.
    pub static fun sanitizeDocument(_ doc: MarkupDocument, allowDataImages: bool = false) -> MarkupBuffer {
        HTMLSanitizer.sanitizeDocumentBounded(doc, allowDataImages: allowDataImages, maxSiblings: HTMLSanitizer.maxTopLevelSiblings)
    }

    /// Parses and sanitizes an untrusted HTML string into an mXSS-safe, idempotent `MarkupBuffer`.
    ///
    /// ```al
    /// let raw: Str = "<p onclick=\"x\"><a href=\"javascript:x\">bad</a><a href=\"https://ex.io\">ok</a></p>"
    /// let clean: MarkupBuffer = HTMLSanitizer.sanitize(raw)
    /// !clean.containsLower("onclick") && !clean.containsLower("javascript:")
    ///     && clean.containsLower("https://ex.io")
    /// ```
    pub static fun sanitize(_ html: Str, allowDataImages: bool = false) -> MarkupBuffer {
        do {
            let doc: MarkupDocument = try MarkupParser.parseString(html, options: MarkupOptions.html())
            HTMLSanitizer.sanitizeDocument(doc, allowDataImages: allowDataImages)
        } catch _ {
            MarkupBuffer(capacity: 64)
        }
    }

    /// Parses and sanitizes borrowed raw UTF-8 HTML bytes `ptr[0..length)`.
    pub static fun sanitizeBytes(_ ptr: u64, length: u64, allowDataImages: bool = false) -> MarkupBuffer
    spec { effects unsafe } {
        if ptr != 0 && length <= 16_777_216 {
            let view: Span<u8> = Span(ptr as *u8, count: length as usize)
            if HTMLSanitizer.isPlainSafeText(view) {
                let out = MarkupBuffer(capacity: length +% 64)
                for i in 0..view.count { out.pushByte(view[i]) }
                return out
            }
        }
        do {
            let doc: MarkupDocument = try MarkupParser.parseBytes(ptr, length: length, options: MarkupOptions.html())
            HTMLSanitizer.sanitizeDocument(doc, allowDataImages: allowDataImages)
        } catch _ {
            MarkupBuffer(capacity: 64)
        }
    }

    /// Parses & sanitizes untrusted HTML via the mXSS-safe AST pipeline and streams safe HTML directly into `out`.
    /// Releases all intermediate parser/buffer allocations automatically (`0` leaks); 0-alloc fast path for plain safe text.
    pub static fun writeSafe(
        to out: inout some TextOutputStream,
        _ html: Span<u8>,
        allowDataImages: bool = false
    ) -> bool {
        if html.count == 0 { return true }
        if html.count <= 16_777_216 && HTMLSanitizer.isPlainSafeText(html) { return out.write(text: html) }
        let clean: MarkupBuffer = unsafe {
            HTMLSanitizer.sanitizeBytes(html.rawPtr as u64, length: html.count as u64, allowDataImages: allowDataImages)
        }
        defer { clean.release() }
        if !clean.isValid || clean.didOverflow { return false }
        out.write(text: clean.asSpan())
    }

    /// Buffer-free mXSS-safe HTML5 sanitizer returning an owned `String` (`0` leaks, zero `MarkupBuffer` ceremony).
    pub static fun sanitizeString(_ html: Span<u8>, allowDataImages: bool = false) -> String {
        var out = String(capacity: html.count)
        _ = HTMLSanitizer.writeSafe(to: &out, html, allowDataImages: allowDataImages)
        out
    }
}

suite "al.std.text.markup.sanitize AemiHTML HTMLScriptEscape & mXSS-safe HTMLSanitizer" {
    test "neutralizes script/style tags, blocks mXSS/javascript:/on* handlers, and is idempotent" {
        let js: MarkupBuffer = HTMLScriptEscape.escapeScript(#"const s = "<!-- <SCRIPT>alert(1)</ScRiPt>";"#)
        let css: MarkupBuffer = HTMLScriptEscape.escapeStyle("body{content:'</STYLE>'}")
        let escOK: bool = !js.containsLower("<!--") && !js.containsLower("<script")
            && !js.containsLower("</script") && !css.containsLower("</style")

        let p1: Str = #"<p onclick="alert(1)">Hi <a href="  JaVa\tScRiPt:alert(1)">bad</a></p>Tail"#
        let p2: Str = "<svg><desc><img src=x onerror=alert(1)></desc></svg><script>evil()</script><strong>ok</strong>"
        let p3: Str = #"<math><mtext><table><mglyph><style><!--</style><img title="--&gt;&lt;img src=1 onerror=x&gt;">"#
        let c1: MarkupBuffer = HTMLSanitizer.sanitize(p1)
        let c2: MarkupBuffer = HTMLSanitizer.sanitize(p2)
        let c3: MarkupBuffer = HTMLSanitizer.sanitize(p3)
        let idem1: MarkupBuffer = unsafe { HTMLSanitizer.sanitizeBytes(c1.rawBytes, length: c1.byteCount) }
        let idem3: MarkupBuffer = unsafe { HTMLSanitizer.sanitizeBytes(c3.rawBytes, length: c3.byteCount) }
        expect(escOK)
        expect(!c1.containsLower("onclick"))
        expect(!c1.containsLower("javascript:"))
        expect(c1.containsLower("</p>tail"))
        expect(!c2.containsLower("<svg"))
        expect(!c2.containsLower("<script"))
        expect(!c2.containsLower("onerror"))
        expect(c2.containsLower("<strong>ok</strong>"))
        expect(!c3.containsLower("<math"))
        expect(!c3.containsLower("onerror"))
        expect(c1.equals(idem1))
        expect(c3.equals(idem3))
    }

    throws test "AL-BUG-21: top-level sibling cap fails closed instead of silently skipping <body>" {
        let doc: MarkupDocument = try MarkupParser.parseString(
            "<!--1--><!--2--><!--3--><html><head><title>x</title></head><body><p>safe</p></body></html>",
            options: MarkupOptions.html()
        )
        let rejected: MarkupBuffer = HTMLSanitizer.sanitizeDocumentBounded(doc, allowDataImages: false, maxSiblings: 2)
        let accepted: MarkupBuffer = HTMLSanitizer.sanitizeDocumentBounded(doc, allowDataImages: false, maxSiblings: 16)
        expect(rejected.byteCount == 0)
        expect(accepted.containsLower("<p>safe</p>"))
    }

    test "blocks vbscript:/data:text/html links while preserving safe https links" {
        let evil: Str = #"<a href="vbscript:msgbox(1)">v</a><a href="data:text/html,<script>alert(1)</script>">d</a><a href="https://al.dev/docs">ok</a>"#
        let clean: MarkupBuffer = HTMLSanitizer.sanitize(evil)
        expect(!clean.containsLower("vbscript:"))
        expect(!clean.containsLower("data:text/html"))
        expect(clean.containsLower("https://al.dev/docs"))
    }
}
