/// Zero-object flat Arena DOM tree (`al.std.text.markup.tree`) ported from `AemiHTML.HTMLDocument`.
///
/// Stores nodes in a single contiguous `8 * u32` record arena linked by `u32` indices (`parent`,
/// `firstChild`, `lastChild`, `nextSibling`, `prevSibling`, `tokenSlot`, `kind`, `namespace`).
/// Zero per-node allocations, zero recursion, iterative stack-free `nextPreorder` traversal, and
/// automatic HTML/SVG/MathML namespace tracking for mXSS-safe sanitization.
mod al.std.text.markup.tree

use al.std.text.markup.document
use al.std.text.markup.html_rules
use al.std.text.markup.parser
use al.std.text.markup.tape

/// Node kind tags stored in `MarkupTree`.
pub struct MarkupNodeKind: Sendable {
    /// Synthetic document root (`0`).
    pub static let document: u8 = 0
    /// Element node pointing to a `MarkupTag.startElement` tape slot (`1`).
    pub static let element: u8 = 1
    /// Text or CDATA node pointing to a `MarkupTag.text` / `cdata` tape slot (`2`).
    pub static let text: u8 = 2
    /// Comment node (`3`).
    pub static let comment: u8 = 3
    /// Processing instruction node (`4`).
    pub static let processingInstruction: u8 = 4
}

/// Element namespace discriminators matching WHATWG HTML5 (`html`, `svg`, `mathml`).
pub struct MarkupNamespace: Sendable {
    /// Standard HTML namespace (`0`).
    pub static let html: u8 = 0
    /// Foreign SVG namespace (`1`).
    pub static let svg: u8 = 1
    /// Foreign MathML namespace (`2`).
    pub static let mathml: u8 = 2
}

/// Sentinel index indicating "no node" (`0xFFFF_FFFF`).
pub struct MarkupNodeID: Sendable {
    /// Sentinel value for absent parent/child/sibling (`0xFFFF_FFFF`).
    pub static let none: u32 = 0xFFFF_FFFF
}

struct MarkupTreeOps {
    static fun resolveNamespace(_ doc: MarkupDocument, nameSlot: u64, parentNS: u8) -> u8 {
        if parentNS != MarkupNamespace.html {
            return parentNS
        }
        if doc.rangeEqualsLower(nameSlot, "svg") {
            return MarkupNamespace.svg
        }
        if doc.rangeEqualsLower(nameSlot, "math") {
            return MarkupNamespace.mathml
        }
        MarkupNamespace.html
    }

    static fun sameRangeLower(_ doc: MarkupDocument, _ a: u64, _ b: u64, len: u32) -> bool {
        for i in 0..(len as usize) {
            let ca: u8 = doc.rangeByte(a, at: i as u32)
            let cb: u8 = doc.rangeByte(b, at: i as u32)
            let la: u8 = (ca >= 65 && ca <= 90) ? (ca + 32) : ca
            let lb: u8 = (cb >= 65 && cb <= 90) ? (cb + 32) : cb
            if la != lb {
                return false
            }
        }
        true
    }
}

/// Linear zero-object flat Arena DOM tree built over a `MarkupDocument` flat tape.
///
/// Record layout (`8 * u32 = 32` bytes per node):
/// `[0] packed = kind | (ns << 8) | (depth << 16)`, `[1] tokenSlot`, `[2] parent`,
/// `[3] firstChild`, `[4] lastChild`, `[5] nextSibling`, `[6] prevSibling`, `[7] reserved`.
pub linear struct MarkupTree {
    let nodes: u64
    let meta: u64
    let cap: u64

    /// Builds a flat Arena DOM tree from `doc` (`isHTML: true` enforces WHATWG HTML5 §13.2.6.1 where
    /// trailing `/` only self-closes foreign SVG/MathML elements, never non-void HTML elements).
    ///
    /// ```al
    /// do {
    ///     let doc: MarkupDocument = try MarkupParser.parseString(
    ///         "<div><p>Hello</p><svg><g/></svg></div>",
    ///         options: MarkupOptions.html()
    ///     )
    ///     let tree: MarkupTree = MarkupTree.build(from: doc)
    ///     let svgNode: u32 = tree.findFirstElement(doc, tagLower: "svg")
    ///     tree.nodeCount() >= 4 && tree.namespace(svgNode) == MarkupNamespace.svg
    /// } catch _ { false }
    /// ```
    pub static fun build(from doc: MarkupDocument, isHTML: bool = true) -> MarkupTree {
        let req: u64 = (doc.slotCount() as u64) +% 16
        let cap: u64 = req < 32 ? 32 : (req > 1_048_576 ? 1_048_576 : req)
        let nodes: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: cap *% 32) }
        let meta: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 16) }
        if nodes == 0 || meta == 0 {
            if nodes != 0 {
                unsafe { UnsafeRawBuffer.free(nodes) }
            }
            if meta != 0 {
                unsafe { UnsafeRawBuffer.free(meta) }
            }
            return MarkupTree(nodes: 0, meta: 0, cap: 0)
        }
        unsafe { UnsafeRawBuffer.store<u64>(meta, at: 0, 0) }
        let tree: MarkupTree = MarkupTree(nodes: nodes, meta: meta, cap: cap)
        let _root: u32 = tree.allocNode(
            kind: MarkupNodeKind.document, ns: MarkupNamespace.html, depth: 0, tokenSlot: 0
        )
        tree.populate(from: doc, isHTML: isHTML)
        tree
    }

    /// Releases the arena buffers cleanly.
    pub consuming fun release() {
        if self.nodes != 0 {
            unsafe { UnsafeRawBuffer.free(self.nodes) }
        }
        if self.meta != 0 {
            unsafe { UnsafeRawBuffer.free(self.meta) }
        }
    }

    /// Returns `true` when the tree arena was allocated successfully.
    pub fun isValid() -> bool { self.nodes != 0 && self.meta != 0 && self.cap > 0 }

    /// Total number of nodes allocated in the arena (including root `0`).
    pub fun nodeCount() -> u32 {
        self.meta == 0 ? 0 : (unsafe { UnsafeRawBuffer.load<u64>(self.meta, at: 0) } as u32)
    }

    /// Root document node index (`0`).
    pub fun root() -> u32 { 0 }

    private fun loadWord(_ node: u32, field: u64) -> u32 {
        if self.nodes == 0 || (node as u64) >= (self.nodeCount() as u64) {
            return MarkupNodeID.none
        }
        unsafe { UnsafeRawBuffer.load<u32>(self.nodes, at: (node as u64) *% 8 +% field) }
    }

    private fun storeWord(_ node: u32, field: u64, _ val: u32) {
        if self.nodes == 0 || (node as u64) >= self.cap {
            return
        }
        unsafe { UnsafeRawBuffer.store<u32>(self.nodes, at: (node as u64) *% 8 +% field, val) }
    }

    /// Returns the `MarkupNodeKind` of `node` (`0` if out of bounds).
    pub fun kind(_ node: u32) -> u8 {
        if (node as u64) >= (self.nodeCount() as u64) {
            return 0
        }
        (self.loadWord(node, field: 0) & 0xFF) as u8
    }

    /// Returns the `MarkupNamespace` of `node` (`html`, `svg`, or `mathml`).
    pub fun namespace(_ node: u32) -> u8 {
        if (node as u64) >= (self.nodeCount() as u64) {
            return 0
        }
        ((self.loadWord(node, field: 0) >> 8) & 0xFF) as u8
    }

    /// Returns the nesting depth of `node` (`0` for root).
    pub fun depth(_ node: u32) -> u32 {
        if (node as u64) >= (self.nodeCount() as u64) {
            return 0
        }
        (self.loadWord(node, field: 0) >> 16) & 0xFFFF
    }

    /// Returns the `MarkupDocument` tape slot index backing `node`.
    pub fun tokenSlot(_ node: u32) -> u32 { self.loadWord(node, field: 1) }
    /// Returns the parent node index (`MarkupNodeID.none` for root or out of bounds).
    pub fun parent(_ node: u32) -> u32 { self.loadWord(node, field: 2) }
    /// Returns the first child node index (`MarkupNodeID.none` if leaf).
    pub fun firstChild(_ node: u32) -> u32 { self.loadWord(node, field: 3) }
    /// Returns the last child node index (`MarkupNodeID.none` if leaf).
    pub fun lastChild(_ node: u32) -> u32 { self.loadWord(node, field: 4) }
    /// Returns the next sibling node index (`MarkupNodeID.none` if last child).
    pub fun nextSibling(_ node: u32) -> u32 { self.loadWord(node, field: 5) }
    /// Returns the previous sibling node index (`MarkupNodeID.none` if first child).
    pub fun prevSibling(_ node: u32) -> u32 { self.loadWord(node, field: 6) }

    /// Iterative stack-free preorder successor of `node` strictly inside subtree `within`.
    /// Returns `MarkupNodeID.none` when traversal of `within` completes.
    pub fun nextPreorder(after node: u32, within root: u32) -> u32 {
        if (node as u64) >= (self.nodeCount() as u64) {
            return MarkupNodeID.none
        }
        let fc: u32 = self.firstChild(node)
        if fc != MarkupNodeID.none {
            return fc
        }
        if node == root {
            return MarkupNodeID.none
        }
        var cur: u32 = node
        for _ in 0..512 {
            let ns: u32 = self.nextSibling(cur)
            if ns != MarkupNodeID.none {
                return ns
            }
            let p: u32 = self.parent(cur)
            if p == MarkupNodeID.none || p == root {
                return MarkupNodeID.none
            }
            cur = p
        }
        MarkupNodeID.none
    }

    /// Iterative stack-free next node skipping the entire subtree rooted at `node`.
    pub fun nextAfterSubtree(skipping node: u32, within root: u32) -> u32 {
        if (node as u64) >= (self.nodeCount() as u64) || node == root {
            return MarkupNodeID.none
        }
        var cur: u32 = node
        for _ in 0..512 {
            let ns: u32 = self.nextSibling(cur)
            if ns != MarkupNodeID.none {
                return ns
            }
            let p: u32 = self.parent(cur)
            if p == MarkupNodeID.none || p == root {
                return MarkupNodeID.none
            }
            cur = p
        }
        MarkupNodeID.none
    }

    /// Finds the first element node in document order matching lowercase `tagLower` (`MarkupNodeID.none` if absent).
    pub fun findFirstElement(_ doc: MarkupDocument, tagLower: Str) -> u32 {
        var cur: u32 = self.firstChild(0)
        for _ in 0..1_048_576 {
            if cur == MarkupNodeID.none {
                break
            }
            if self.kind(cur) == MarkupNodeKind.element
                && doc.rangeEqualsLower(doc.elementNameSlot(self.tokenSlot(cur)), tagLower) {
                return cur
            }
            cur = self.nextPreorder(after: cur, within: 0)
        }
        MarkupNodeID.none
    }

    private fun allocNode(kind: u8, ns: u8, depth: u32, tokenSlot: u32) -> u32 {
        if self.meta == 0 || self.nodes == 0 {
            return MarkupNodeID.none
        }
        let idx: u64 = unsafe { UnsafeRawBuffer.load<u64>(self.meta, at: 0) }
        if idx >= self.cap {
            return MarkupNodeID.none
        }
        unsafe { UnsafeRawBuffer.store<u64>(self.meta, at: 0, idx +% 1) }
        let n: u32 = idx as u32
        let packed: u32 = (kind as u32) | ((ns as u32) << 8) | ((depth & 0xFFFF) << 16)
        self.storeWord(n, field: 0, packed)
        self.storeWord(n, field: 1, tokenSlot)
        self.storeWord(n, field: 2, MarkupNodeID.none)
        self.storeWord(n, field: 3, MarkupNodeID.none)
        self.storeWord(n, field: 4, MarkupNodeID.none)
        self.storeWord(n, field: 5, MarkupNodeID.none)
        self.storeWord(n, field: 6, MarkupNodeID.none)
        self.storeWord(n, field: 7, 0)
        n
    }

    private fun appendChild(parent: u32, child: u32) {
        if parent == MarkupNodeID.none || child == MarkupNodeID.none {
            return
        }
        let last: u32 = self.lastChild(parent)
        self.storeWord(child, field: 2, parent)
        self.storeWord(child, field: 6, last)
        if last == MarkupNodeID.none {
            self.storeWord(parent, field: 3, child)
        } else {
            self.storeWord(last, field: 5, child)
        }
        self.storeWord(parent, field: 4, child)
    }

    private fun unwindToMatch(_ doc: MarkupDocument, curParent: u32, closeSlot: u64) -> u32 {
        var p: u32 = curParent
        for _ in 0..256 {
            if p == 0 || p == MarkupNodeID.none {
                return curParent
            }
            let openSlot: u64 = doc.elementNameSlot(self.tokenSlot(p))
            let lenA: u32 = doc.rangeSafeLength(openSlot)
            let lenB: u32 = doc.rangeSafeLength(closeSlot)
            if lenA == lenB && MarkupTreeOps.sameRangeLower(doc, openSlot, closeSlot, len: lenA) {
                return self.parent(p)
            }
            p = self.parent(p)
        }
        curParent
    }

    private fun stepStartElement(
        _ doc: MarkupDocument, tok: u32, curParent: u32, pDepth: u32, pNS: u8, isHTML: bool
    ) -> u32 {
        let nameSlot: u64 = doc.elementNameSlot(tok)
        let ns: u8 = MarkupTreeOps.resolveNamespace(doc, nameSlot: nameSlot, parentNS: pNS)
        let nd: u32 = self.allocNode(kind: MarkupNodeKind.element, ns: ns, depth: pDepth +% 1, tokenSlot: tok)
        self.appendChild(parent: curParent, child: nd)
        let allowSelfClose: bool = !isHTML || ns != MarkupNamespace.html
        let isVoid: bool = (allowSelfClose && doc.isSelfClosing(tok))
            || (isHTML && ns == MarkupNamespace.html && HTMLRules.isVoidTag(doc, nameSlot))
        (!isVoid && nd != MarkupNodeID.none && pDepth < 255) ? nd : curParent
    }

    private fun stepToken(_ doc: MarkupDocument, tok: u32, curParent: u32, isHTML: bool) -> u32 {
        let tag: u8 = TapeSlot.tag(doc.slot(tok))
        let pDepth: u32 = self.depth(curParent)
        let pNS: u8 = self.namespace(curParent)
        if tag == MarkupTag.startElement() {
            return self.stepStartElement(doc, tok: tok, curParent: curParent, pDepth: pDepth, pNS: pNS, isHTML: isHTML)
        }
        if tag == MarkupTag.endElement() {
            return self.unwindToMatch(doc, curParent: curParent, closeSlot: doc.elementNameSlot(tok))
        }
        if tag == MarkupTag.text() || tag == MarkupTag.cdata() {
            let nd: u32 = self.allocNode(kind: MarkupNodeKind.text, ns: pNS, depth: pDepth +% 1, tokenSlot: tok)
            self.appendChild(parent: curParent, child: nd)
        } else if tag == MarkupTag.comment() || tag == MarkupTag.processingInstruction() {
            let k: u8 = tag == MarkupTag.comment()
            ? MarkupNodeKind.comment
            : MarkupNodeKind.processingInstruction
            let nd: u32 = self.allocNode(kind: k, ns: pNS, depth: pDepth +% 1, tokenSlot: tok)
            self.appendChild(parent: curParent, child: nd)
        }
        curParent
    }

    private fun populate(from doc: MarkupDocument, isHTML: bool) {
        let total: u32 = doc.slotCount()
        var tok: u32 = 0
        var curParent: u32 = 0
        for tok < total limit 1_048_576 {
            curParent = self.stepToken(doc, tok: tok, curParent: curParent, isHTML: isHTML)
            let nxt: u32 = doc.nextToken(tok)
            if nxt <= tok {
                break
            }
            tok = nxt
        }
    }
}

suite "al.std.text.markup.tree flat Arena DOM and namespace tracking" {
    test "builds Arena DOM, links siblings, tracks html/svg/mathml namespaces, and traverses preorder" {
        let html: Str = "<html><body><p>hi<br>there</p><svg><g/></svg><math><mtext>x</mtext></math></body></html>"
        do {
            let doc: MarkupDocument = try MarkupParser.parseString(html, options: MarkupOptions.html())
            let tree: MarkupTree = MarkupTree.build(from: doc)
            let body: u32 = tree.findFirstElement(doc, tagLower: "body")
            let svg: u32 = tree.findFirstElement(doc, tagLower: "svg")
            let gNode: u32 = tree.findFirstElement(doc, tagLower: "g")
            let mtext: u32 = tree.findFirstElement(doc, tagLower: "mtext")
            var visited: u32 = 0
            var cur: u32 = tree.firstChild(0)
            for _ in 0..128 {
                if cur == MarkupNodeID.none {
                    break
                }
                visited = visited +% 1
                cur = tree.nextPreorder(after: cur, within: 0)
            }
            expect(body != MarkupNodeID.none)
            expect(svg != MarkupNodeID.none)
            expect(tree.namespace(body) == MarkupNamespace.html)
            expect(tree.namespace(svg) == MarkupNamespace.svg)
            expect(tree.namespace(gNode) == MarkupNamespace.svg)
            expect(tree.namespace(mtext) == MarkupNamespace.mathml)
            expect(visited == tree.nodeCount() -% 1)
        } catch _ {
            expect(false, "valid HTML must parse into MarkupTree")
        }
    }
}
