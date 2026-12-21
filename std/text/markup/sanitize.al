/// AST-based, iterative (zero-recursion), mXSS-safe HTML5 sanitizer (`al.std.text.markup.sanitize`)
/// ported & upgraded from `AemiHTML.HTMLSanitizer`.
///
/// Parses untrusted HTML into `MarkupDocument` + `MarkupTree`, drops foreign SVG/MathML namespaces
/// and dangerous subtrees (`script`, `style`, `iframe`, `template`, `noscript`, etc.), filters tags,
/// attributes, and URL schemes via `HTMLRules`, and re-serializes deterministically into
/// `MarkupBuffer` (satisfying the mXSS idempotency invariant `sanitize(sanitize(x)) == sanitize(x)`).
mod al.std.text.markup.sanitize

use al.std.text.markup.document
use al.std.text.markup.escape
use al.std.text.markup.html_rules
use al.std.text.markup.parser
use al.std.text.markup.tape
use al.std.text.markup.tree

/// AST-based, iterative (zero-recursion), mXSS-safe HTML5 sanitizer ported from `AemiHTML.HTMLSanitizer`.
pub struct HTMLSanitizer: Sendable {
    private static fun emitOpenTag(
        _ doc: MarkupDocument, tok: u32, nameSlot: u64, allowDataImages: bool, into out: MarkupBuffer
    ) {
        out.pushByte(60)
        out.pushLowerRange(doc, nameSlot)
        let cnt: usize = doc.attributeCount(tok) as usize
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
            out.pushByte(32)
            out.pushLowerRange(doc, aName)
            out.pushStr("=\"")
            out.pushEscapedAttr(doc, aVal)
            out.pushByte(34)
        }
        out.pushByte(62)
    }

    private static fun findDirectBody(_ doc: MarkupDocument, _ tree: MarkupTree, parent: u32) -> u32 {
        var sub: u32 = tree.firstChild(parent)
        for _ in 0..4096 {
            if sub == MarkupNodeID.none {
                break
            }
            if tree.kind(sub) == MarkupNodeKind.element
                && tree.namespace(sub) == MarkupNamespace.html
                && doc.rangeEqualsLower(doc.elementNameSlot(tree.tokenSlot(sub)), "body") {
                return sub
            }
            sub = tree.nextSibling(sub)
        }
        MarkupNodeID.none
    }

    private static fun findTopLevelBody(_ doc: MarkupDocument, _ tree: MarkupTree) -> u32 {
        let direct: u32 = HTMLSanitizer.findDirectBody(doc, tree, parent: 0)
        if direct != MarkupNodeID.none {
            return direct
        }
        var child: u32 = tree.firstChild(0)
        for _ in 0..4096 {
            if child == MarkupNodeID.none {
                break
            }
            if tree.kind(child) == MarkupNodeKind.element
                && tree.namespace(child) == MarkupNamespace.html
                && doc.rangeEqualsLower(doc.elementNameSlot(tree.tokenSlot(child)), "html") {
                let b: u32 = HTMLSanitizer.findDirectBody(doc, tree, parent: child)
                if b != MarkupNodeID.none {
                    return b
                }
            }
            child = tree.nextSibling(child)
        }
        MarkupNodeID.none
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
            out.pushByte(62)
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
                closeTop = closeTop +% 1
            }
        }
        tree.nextPreorder(after: cur, within: root)
    }

    /// Sanitizes an already-parsed `MarkupDocument` into an mXSS-safe, deterministic `MarkupBuffer`.
    /// Fails closed (returns empty buffer) if output capacity overflows or depth is corrupted.
    pub static fun sanitizeDocument(_ doc: MarkupDocument, allowDataImages: bool = false) -> MarkupBuffer {
        let tree: MarkupTree = MarkupTree.build(from: doc, isHTML: true)
        let body: u32 = HTMLSanitizer.findTopLevelBody(doc, tree)
        let root: u32 = body != MarkupNodeID.none ? body : 0
        let estCap: u64 = (doc.sourceLength() +% (doc.scratchCount() as u64)) *% 6 +% 256
        let out: MarkupBuffer = MarkupBuffer.create(capacity: estCap)
        if !tree.isValid() || !out.isValid() {
            return out
        }
        var closeStack: Span<u32> = Span<u32>(stack: 256)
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
        if out.didOverflow() {
            out.clear()
        }
        out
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
            MarkupBuffer.create(capacity: 64)
        }
    }

    /// Parses and sanitizes borrowed raw UTF-8 HTML bytes `ptr[0..length)`.
    pub static fun sanitizeBytes(_ ptr: u64, length: u64, allowDataImages: bool = false) -> MarkupBuffer
    spec { effects unsafe } {
        do {
            let doc: MarkupDocument = try MarkupParser.parseBytes(ptr, length: length, options: MarkupOptions.html())
            HTMLSanitizer.sanitizeDocument(doc, allowDataImages: allowDataImages)
        } catch _ {
            MarkupBuffer.create(capacity: 64)
        }
    }
}

suite "al.std.text.markup.sanitize AemiHTML HTMLScriptEscape & mXSS-safe HTMLSanitizer" {
    test "neutralizes script/style tags, blocks mXSS/javascript:/on* handlers, and is idempotent" {
        let js: MarkupBuffer = HTMLScriptEscape.escapeScript("const s = \"<!-- <SCRIPT>alert(1)</ScRiPt>\";")
        let css: MarkupBuffer = HTMLScriptEscape.escapeStyle("body{content:'</STYLE>'}")
        let escOK: bool = !js.containsLower("<!--") && !js.containsLower("<script")
            && !js.containsLower("</script") && !css.containsLower("</style")

        let p1: Str = "<p onclick=\"alert(1)\">Hi <a href=\"  JaVa\tScRiPt:alert(1)\">bad</a></p>Tail"
        let p2: Str = "<svg><desc><img src=x onerror=alert(1)></desc></svg><script>evil()</script><strong>ok</strong>"
        let p3: Str = "<math><mtext><table><mglyph><style><!--</style><img title=\"--&gt;&lt;img src=1 onerror=x&gt;\">"
        let c1: MarkupBuffer = HTMLSanitizer.sanitize(p1)
        let c2: MarkupBuffer = HTMLSanitizer.sanitize(p2)
        let c3: MarkupBuffer = HTMLSanitizer.sanitize(p3)
        let idem1: MarkupBuffer = unsafe { HTMLSanitizer.sanitizeBytes(c1.rawBytes(), length: c1.byteCount()) }
        let idem3: MarkupBuffer = unsafe { HTMLSanitizer.sanitizeBytes(c3.rawBytes(), length: c3.byteCount()) }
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
}
