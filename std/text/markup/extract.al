/// Iterative, zero-recursion readable plain-text extractor over `MarkupDocument` + `MarkupTree`
/// (`al.std.text.markup.extract`) ported from `AemiHTML/Extract/HTMLExtractor`.
///
/// Walks an HTML5 Arena DOM iteratively, skips non-content subtrees (`head`, `script`, `style`,
/// `noscript`, `template`, `iframe`, `svg`, `math`), collapses whitespace runs into single spaces,
/// emits clean `\n` boundaries on BOTH block entry and block exit (`p`, `div`, `li`, `h1..h6`, `br`,
/// `tr`, `blockquote`, `pre`, `article`, `section`), and fails closed on `MarkupBuffer.didOverflow()`.
mod al.std.text.markup.extract

use al.std.text.markup.document
use al.std.text.markup.escape
use al.std.text.markup.html_rules
use al.std.text.markup.parser
use al.std.text.markup.tree

/// Extracts clean, whitespace-normalized readable plain text from untrusted HTML5 documents.
pub struct HTMLExtractor: Sendable {
    private static fun isHeadingTag(_ doc: MarkupDocument, _ s: u64) -> bool {
        doc.rangeEqualsLower(s, "h1") || doc.rangeEqualsLower(s, "h2")
            || doc.rangeEqualsLower(s, "h3") || doc.rangeEqualsLower(s, "h4")
            || doc.rangeEqualsLower(s, "h5") || doc.rangeEqualsLower(s, "h6")
    }

    private static fun isBlockTag(_ doc: MarkupDocument, _ s: u64) -> bool {
        doc.rangeEqualsLower(s, "p") || doc.rangeEqualsLower(s, "div")
            || doc.rangeEqualsLower(s, "li") || doc.rangeEqualsLower(s, "br")
            || doc.rangeEqualsLower(s, "tr") || doc.rangeEqualsLower(s, "blockquote")
            || doc.rangeEqualsLower(s, "pre") || doc.rangeEqualsLower(s, "article")
            || doc.rangeEqualsLower(s, "section") || doc.rangeEqualsLower(s, "hr")
            || HTMLExtractor.isHeadingTag(doc, s)
    }

    private static fun isSkippedTag(_ doc: MarkupDocument, _ nameSlot: u64) -> bool {
        HTMLRules.isDropSubtreeTag(doc, nameSlot) || doc.rangeEqualsLower(nameSlot, "head")
    }

    private static fun isASCIIWhitespace(_ b: u8) -> bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0C || b == 0x0D
    }

    private static fun appendCollapsedText(
        _ doc: MarkupDocument, _ slot: u64, needSpace: inout bool, hasContent: inout bool, into out: MarkupBuffer
    ) {
        let len: u32 = doc.rangeSafeLength(slot)
        for i in 0..(len as usize) {
            let b: u8 = doc.rangeByte(slot, at: i as u32)
            if HTMLExtractor.isASCIIWhitespace(b) {
                if hasContent {
                    needSpace = true
                }
            } else {
                if needSpace && hasContent {
                    out.pushByte(0x20)
                }
                out.pushByte(b)
                needSpace = false
                hasContent = true
            }
        }
    }

    private static fun emitNewlineIfNeeded(needSpace: inout bool, hasContent: bool, into out: MarkupBuffer) {
        let n: u64 = out.byteCount()
        if hasContent && n > 0 && out.byte(at: n -% 1) != 0x0A {
            out.pushByte(0x0A)
        }
        needSpace = false
    }

    private static fun unwindBlocks(
        _ stack: Span<u32>, top: inout usize, untilDepth: u32,
        needSpace: inout bool, hasContent: bool, into out: MarkupBuffer
    ) {
        for _ in 0..256 {
            if top == 0 || top > 256 {
                break
            }
            let idx: usize = top - 1
            if stack[idx] < untilDepth {
                break
            }
            top = idx
            HTMLExtractor.emitNewlineIfNeeded(inout needSpace, hasContent: hasContent, into: out)
        }
    }

    private static fun stepNode(
        _ doc: MarkupDocument, _ tree: MarkupTree, cur: u32,
        blockStack: inout Span<u32>, blockTop: inout usize,
        needSpace: inout bool, hasContent: inout bool, into out: MarkupBuffer
    ) -> u32 {
        let k: u8 = tree.kind(cur)
        if k == MarkupNodeKind.text {
            HTMLExtractor.appendCollapsedText(
                doc, doc.slot(tree.tokenSlot(cur)), inout needSpace, inout hasContent, into: out
            )
            return tree.nextPreorder(after: cur, within: 0)
        }
        if k != MarkupNodeKind.element {
            return tree.nextAfterSubtree(skipping: cur, within: 0)
        }
        let name: u64 = doc.elementNameSlot(tree.tokenSlot(cur))
        if tree.namespace(cur) != MarkupNamespace.html || HTMLExtractor.isSkippedTag(doc, name) {
            return tree.nextAfterSubtree(skipping: cur, within: 0)
        }
        if HTMLExtractor.isBlockTag(doc, name) {
            HTMLExtractor.emitNewlineIfNeeded(inout needSpace, hasContent: hasContent, into: out)
            if !HTMLRules.isVoidTag(doc, name) && blockTop < 256 {
                blockStack[blockTop] = tree.depth(cur)
                blockTop = blockTop +% 1
            }
        }
        tree.nextPreorder(after: cur, within: 0)
    }

    /// Extracts readable plain text from an already-parsed `MarkupDocument` into a linear `MarkupBuffer`.
    /// Fails closed (returns empty buffer) if output capacity overflows.
    pub static fun extractDocument(_ doc: MarkupDocument) -> MarkupBuffer {
        let tree: MarkupTree = MarkupTree.build(from: doc, isHTML: true)
        let cap: u64 = doc.sourceLength() +% (doc.scratchCount() as u64) +% 256
        let out: MarkupBuffer = MarkupBuffer.create(capacity: cap)
        if !tree.isValid() || !out.isValid() {
            return out
        }
        var blockStack: Span<u32> = Span<u32>(stack: 256)
        var blockTop: usize = 0
        var needSpace: bool = false
        var hasContent: bool = false
        var cur: u32 = tree.firstChild(0)
        for _ in 0..1_048_576 {
            if cur == MarkupNodeID.none {
                break
            }
            HTMLExtractor.unwindBlocks(
                blockStack, inout blockTop, untilDepth: tree.depth(cur),
                inout needSpace, hasContent: hasContent, into: out
            )
            cur = HTMLExtractor.stepNode(
                doc, tree, cur: cur, inout blockStack, inout blockTop,
                inout needSpace, inout hasContent, into: out
            )
        }
        if out.didOverflow() {
            out.clear()
        }
        out
    }

    /// Parses untrusted HTML `source` and extracts clean readable plain text into a linear `MarkupBuffer`.
    ///
    /// ```al
    /// let raw: Str = "<head><title>Skip</title></head><body><h1>Hi</h1><script>x()</script><p>A  &amp;  B</p></body>"
    /// let txt: MarkupBuffer = HTMLExtractor.extractText(raw)
    /// txt.containsLower("hi\na & b") && !txt.containsLower("skip") && !txt.containsLower("x()")
    /// ```
    pub static fun extractText(_ source: Str) -> MarkupBuffer {
        do {
            let doc: MarkupDocument = try MarkupParser.parseString(source, options: MarkupOptions.html())
            HTMLExtractor.extractDocument(doc)
        } catch _ {
            MarkupBuffer.create(capacity: 64)
        }
    }
}

suite "al.std.text.markup.extract AemiHTML readable plain-text extractor" {
    test "strips head/script/style/svg/math, preserves root text & block-exit newlines" {
        let html: Str = "<html><head><title>Hidden</title><style>p{color:red}</style></head>"
        let body: Str = "<body><h1>Hi  All</h1><script>x()</script><svg><text>q</text></svg><p>A &amp; B</p>End</body>"
        let frag: Str = "<p>Hello</p>World"
        let b1: MarkupBuffer = HTMLExtractor.extractText(html)
        let b2: MarkupBuffer = HTMLExtractor.extractText(body)
        let b3: MarkupBuffer = HTMLExtractor.extractText(frag)
        b1.byteCount() == 0
            && b2.containsLower("hi all\na & b\nend")
            && !b2.containsLower("x()")
            && !b2.containsLower("q")
            && b3.containsLower("hello\nworld")
    }
}
