/// Unified Zero-Wrapper `StructuredView` & `StructuredMut` Protocols + Thin Format Adapters (`al.std.encoding.view`).
///
/// Implements `BSOTA-50` Option C: static-dispatch generic read/mutation interfaces shared across
/// `JSONTape`, `PlistDocument`, and `MarkupTree` (`XML`/`HTML`/`SVG`) with ZERO universal wrapper DOM,
/// zero double-parsing, and zero hidden heap allocations.
///
/// ```al
/// let src: Span<u8> = b"{\"a\":42}"
/// var tape = Span<u64>(stack: 16)
/// var stk = Span<u32>(stack: 8)
/// let _r: u64 = JSONTape.parse(src, &tape, &stk, maxDepth: 4)
/// let view = JsonTapeView(src, tape)
/// view.nodeKind(view.rootNode()) == DataKind.objectVal && view.childCount(view.rootNode()) == 1
/// ```
proven mod al.std.encoding.view

use al.std.core.bytes
use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.json_string
use al.std.encoding.json.query
use al.std.encoding.plist.document
use al.std.text.markup.document
use al.std.text.markup.parser
use al.std.text.markup.tape
use al.std.text.markup.tree

/// Unified node discriminator shared across JSON, Plist, XML/HTML/SVG, TOML, and YAML.
pub enum DataKind: Equatable, Hashable, Sendable {
    /// Absent or invalid node sentinel.
    case null
    /// Boolean literal (`true` / `false`).
    case boolVal
    /// Signed 64-bit integer.
    case intVal
    /// Unsigned 64-bit integer.
    case uintVal
    /// IEEE-754 floating-point number.
    case floatVal
    /// UTF-8 string scalar (or markup text/attribute value).
    case stringVal
    /// Raw byte sequence (e.g. Plist `<data>`).
    case bytesVal
    /// Indexed sequence (JSON array, Plist array/set).
    case arrayVal
    /// String-keyed map (JSON object, Plist dict).
    case objectVal
    /// Markup element (XML/HTML/SVG tag supporting `@attr` and ordered child elements/text).
    case elementVal
}

/// Sentinel node ID meaning "not found / invalid" (`0xFFFF_FFFF`).
pub struct DataNode: Sendable {
    /// Sentinel value (`0xFFFF_FFFF`).
    pub static var none: u32 spec { effects no_alloc, no_recursion; ensures result == 0xFFFF_FFFF } { 0xFFFF_FFFF }
}

/// Zero-allocation static-dispatch read protocol over ANY structured or markup format.
pub protocol StructuredView {
    /// Returns the root node ID (`DataNode.none` if empty/invalid).
    fun rootNode() -> u32
    /// Returns the semantic `DataKind` of `node`.
    fun nodeKind(_ node: u32) -> DataKind
    /// Looks up a child by decoded UTF-8 `key` (`last-wins` on maps; `@attr` = attribute, `tag` = child on markup).
    fun childByKey(_ node: u32, key: Span<u8>) -> u32
    /// Returns the `index`-th child of an array, map (in document order), or markup element (`DataNode.none` if OOB).
    fun childAt(_ node: u32, index: usize) -> u32
    /// Number of direct children of `node` (`0` for scalars).
    fun childCount(_ node: u32) -> usize
    /// Copies decoded UTF-8 scalar bytes of `node` into `out`, returning byte length written.
    fun copyScalar(_ node: u32, out: inout Span<u8>) -> usize
}

/// Optional mutation companion protocol for mutable SoA documents (e.g. `PlistDocument`).
pub protocol StructuredMut: StructuredView {
    /// Sets string `value` under `key` in `parent` (last-wins).
    mutating fun setString(_ parent: u32, key: Span<u8>, value: Span<u8>) -> bool
    /// Sets signed integer `value` under `key` in `parent`.
    mutating fun setInt(_ parent: u32, key: Span<u8>, value: i64) -> bool
    /// Sets boolean `value` under `key` in `parent`.
    mutating fun setBool(_ parent: u32, key: Span<u8>, value: bool) -> bool
    /// Removes `key` from `parent`, returning `true` if removed.
    mutating fun removeKey(_ parent: u32, key: Span<u8>) -> bool
}

/// Shared zero-alloc decimal formatter for scalar views (`proven`, `no_alloc`, `no_recursion`).
struct ViewScalarFmt: Sendable {
    static fun copySigned(_ v: i64, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        if out.count == 0 { return 0 }
        var p: usize = 0
        var mag: u64 = v < 0 ? (0 -% (v as u64)) : (v as u64)
        if v < 0 {
            out[0] = '-'
            p = 1
        }
        let end: usize = Bytes.putDecimal(&out, at: p, mag)
        end
    }

    static fun copyBytes(_ src: Span<u8>, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        let n: usize = src.count <= out.count ? src.count : out.count
        for i in 0..n { out[i] = src[i] }
        n
    }
}

/// Zero-copy `StructuredView` adapter over a parsed `JSONTape` + raw UTF-8 `Span<u8>` (`no_alloc`).
pub local struct JsonTapeView: StructuredView {
    /// Source JSON UTF-8 bytes.
    pub let source: Span<u8>
    /// Parsed `JSONTape` slots.
    pub let tape: Span<u64>

    /// Creates a borrowed `JsonTapeView` over `(source, tape)`.
    pub init(_ source: Span<u8>, _ tape: Span<u64>) spec { effects no_alloc, no_recursion } {
        Self(source: source, tape: tape)
    }

    /// Root tape index (`0`, or `DataNode.none` when empty).
    pub fun rootNode() -> u32 spec { effects no_alloc, no_recursion } {
        self.tape.count == 0 ? DataNode.none : 0
    }

    /// Maps `TapeSlot.tag(tape[node])` into canonical `DataKind`.
    pub fun nodeKind(_ node: u32) -> DataKind spec { effects no_alloc, no_recursion } {
        let idx = node as usize
        if idx >= self.tape.count { return .null }
        switch TapeSlot.tag(self.tape[idx]) {
            case 0 { .null }
            case 1, 2 { .boolVal }
            case 3 { (TapeSlot.flags(self.tape[idx]) & 3) == 0 ? .intVal : .floatVal }
            case 4 { .stringVal }
            case 5 { .objectVal }
            case 6 { .arrayVal }
            default { .null }
        }
    }

    /// Looks up object member by decoded UTF-8 `key` (`last-wins` per RFC 6901 / CWE-436).
    pub fun childByKey(_ node: u32, key: Span<u8>) -> u32 {
        var scratch = Span<u8>(stack: 1)
        let res: usize = JSONQuery.member(self.source, self.tape, object: node as usize, key, length: key.count, &scratch)
        res == JSONQuery.none ? DataNode.none : (res as u32)
    }

    /// Returns `index`-th element of a JSON array OR `index`-th value of a JSON object (document order).
    pub fun childAt(_ node: u32, index: usize) -> u32 {
        let idx = node as usize
        if idx >= self.tape.count { return DataNode.none }
        let head: u64 = self.tape[idx]
        let tag: u32 = TapeSlot.tag(head)
        if tag == 6 {
            let res: usize = JSONQuery.element(self.tape, array: idx, index: index)
            return res == JSONQuery.none ? DataNode.none : (res as u32)
        }
        if tag == 5 {
            let count = TapeSlot.aux(head) as usize
            if index >= count { return DataNode.none }
            var i: usize = idx +% 1
            for _ in 0..index {
                if i +% 1 >= self.tape.count { return DataNode.none }
                let nxt = TapeSlot.next(after: (i +% 1) as u64, self.tape[i +% 1]) as usize
                if nxt > self.tape.count || nxt <= i { return DataNode.none }
                i = nxt
            }
            return i +% 1 < self.tape.count ? ((i +% 1) as u32) : DataNode.none
        }
        DataNode.none
    }

    /// Number of elements in a JSON array or members in a JSON object (`0` for scalars).
    pub fun childCount(_ node: u32) -> usize spec { effects no_alloc, no_recursion } {
        let idx = node as usize
        if idx >= self.tape.count { return 0 }
        let tag: u32 = TapeSlot.tag(self.tape[idx])
        (tag == 5 || tag == 6) ? (TapeSlot.aux(self.tape[idx]) as usize) : 0
    }

    /// Copies decoded scalar bytes of `node` into `out` (unescaping JSON strings cleanly).
    pub fun copyScalar(_ node: u32, out: inout Span<u8>) -> usize {
        let idx = node as usize
        if idx >= self.tape.count { return 0 }
        let slot: u64 = self.tape[idx]
        let tag: u32 = TapeSlot.tag(slot)
        if tag == 0 { return ViewScalarFmt.copyBytes(b"null", &out) }
        if tag == 1 { return ViewScalarFmt.copyBytes(b"true", &out) }
        if tag == 2 { return ViewScalarFmt.copyBytes(b"false", &out) }
        if tag == 3 || tag == 4 {
            let st = TapeSlot.low(slot) as usize
            let ln = TapeSlot.length(slot) as usize
            if st > self.source.count || ln > self.source.count -% st { return 0 }
            if tag == 4 && TapeSlot.flags(slot) != 0 {
                let dec: usize = JSONString.unescape(self.source, start: st, end: st +% ln, &out)
                return dec <= out.count ? dec : out.count
            }
            return ViewScalarFmt.copyBytes(self.source[st..(st +% ln)], &out)
        }
        0
    }
}

/// Zero-copy `StructuredView` adapter taking ownership of a `PlistDocument` (XML / `bplist00` / OpenStep).
/// Also implements `StructuredMut` (`setString`, `setInt`, `setBool`, `removeKey`) and `Releasable`!
pub linear struct PlistView: StructuredView, StructuredMut, Releasable {
    /// Underlying flat SoA `PlistDocument`.
    pub var doc: PlistDocument

    /// Wraps a `PlistDocument` (call `release()` or `intoDocument()` when done).
    pub init(_ doc: consuming PlistDocument) { Self(doc: doc) }

    /// Releases the underlying `PlistDocument` cleanly.
    pub consuming fun release() { self.doc.release() }

    /// Consumes the view and returns the underlying `PlistDocument`.
    pub consuming fun intoDocument() -> PlistDocument { self.doc }

    /// Root plist node ID (`PlistDocument.noNode` if empty).
    pub fun rootNode() -> u32 { self.doc.root }

    /// Maps `PlistKind` into canonical `DataKind`.
    pub fun nodeKind(_ node: u32) -> DataKind {
        switch self.doc.nodeKind(node) {
            case 1 { .stringVal }
            case 2 { .intVal }
            case 3, 4 { .boolVal }
            case 5, 13 { .arrayVal }
            case 6 { .objectVal }
            case 7 { .bytesVal }
            case 8, 9 { .floatVal }
            case 11, 12 { .uintVal }
            default { .null }
        }
    }

    /// Looks up dictionary value by exact UTF-8 `key` (`last-wins`).
    pub fun childByKey(_ node: u32, key: Span<u8>) -> u32 { self.doc.lookup(node, key: key) }

    /// Returns `index`-th item of an array/set or `index`-th value of a dictionary (document order).
    pub fun childAt(_ node: u32, index: usize) -> u32 {
        let k: u32 = self.doc.nodeKind(node)
        if k == PlistKind.array || k == PlistKind.set { return self.doc.arrayItemAt(node, index: index) }
        if k == PlistKind.dict {
            let cnt: usize = self.doc.dictCount(node)
            if index >= cnt || cnt > 256 { return DataNode.none }
            var ks = Span<u32>(stack: 256)
            var vs = Span<u32>(stack: 256)
            let got: usize = self.doc.collectDictEntries(node, &ks, &vs)
            return index < got ? vs[index] : DataNode.none
        }
        DataNode.none
    }

    /// Number of direct children of a plist array, set, or dict (`0` for scalars).
    pub fun childCount(_ node: u32) -> usize {
        let k: u32 = self.doc.nodeKind(node)
        if k == PlistKind.array || k == PlistKind.set { return self.doc.arrayCount(node) }
        k == PlistKind.dict ? self.doc.dictCount(node) : 0
    }

    /// Copies UTF-8 scalar text/number/bool/bytes of `node` into `out`.
    pub fun copyScalar(_ node: u32, out: inout Span<u8>) -> usize {
        let n: PlistNode = self.doc.nodeAt(node)
        let k = n.kind as u32
        if k == PlistKind.string || k == PlistKind.data { return self.doc.copyNodeBytes(node, &out) }
        if k == PlistKind.boolTrue { return ViewScalarFmt.copyBytes(b"true", &out) }
        if k == PlistKind.boolFalse { return ViewScalarFmt.copyBytes(b"false", &out) }
        if k == PlistKind.signedInt { return ViewScalarFmt.copySigned(n.payload as i64, &out) }
        if k == PlistKind.unsignedInt || k == PlistKind.uid { return Bytes.putDecimal(&out, at: 0, n.payload) }
        if k == PlistKind.nullVal { return ViewScalarFmt.copyBytes(b"null", &out) }
        0
    }

    /// Sets string `value` under `key` in dictionary `parent`.
    pub mutating fun setString(_ parent: u32, key: Span<u8>, value: Span<u8>) -> bool {
        self.doc.setString(parent, key: key, value: value)
    }

    /// Sets signed integer `value` under `key` in dictionary `parent`.
    pub mutating fun setInt(_ parent: u32, key: Span<u8>, value: i64) -> bool {
        self.doc.setInt(parent, key: key, value: value)
    }

    /// Sets boolean `value` under `key` in dictionary `parent`.
    pub mutating fun setBool(_ parent: u32, key: Span<u8>, value: bool) -> bool {
        self.doc.setBool(parent, key: key, value: value)
    }

    /// Removes `key` from dictionary `parent`.
    pub mutating fun removeKey(_ parent: u32, key: Span<u8>) -> bool {
        self.doc.removeKey(parent, key: key)
    }
}

/// Zero-copy `StructuredView` adapter owning a parsed `MarkupDocument` + `MarkupTree` (`XML`/`HTML`/`SVG`).
///
/// Attribute virtual node IDs use bit 31 (`0x8000_0000 | valueSlot`) so `@attr` lookups (e.g. `/html/body/a/@href`
/// or `$..item.@id`) return first-class `DataKind.stringVal` nodes with ZERO allocations!
pub linear struct MarkupView: StructuredView, Releasable {
    let doc: MarkupDocument
    let tree: MarkupTree

    /// Wraps a `(doc, tree)` pair (call `release()` cleanly via `defer { mv.release() }`).
    pub init(_ doc: consuming MarkupDocument, _ tree: consuming MarkupTree) { Self(doc: doc, tree: tree) }

    /// Releases both `MarkupTree` and `MarkupDocument` cleanly (`0` leaks).
    pub consuming fun release() {
        self.tree.release()
        self.doc.release()
    }

    /// Bit 31 sentinel tagging a virtual attribute value slot (`0x8000_0000 | valueSlot`).
    pub static var attrTagBit: u32 spec { effects no_alloc, no_recursion; ensures result == 0x8000_0000 } { 0x8000_0000 }

    /// Document root node (`0`).
    pub fun rootNode() -> u32 { self.tree.isValid ? self.tree.root() : DataNode.none }

    /// Returns `.stringVal` for `@attr` virtual nodes & text nodes, `.elementVal` for document/element nodes.
    pub fun nodeKind(_ node: u32) -> DataKind {
        if node == DataNode.none { return .null }
        if (node & MarkupView.attrTagBit) != 0 { return .stringVal }
        let k: u8 = self.tree.kind(node)
        if k == MarkupNodeKind.document || k == MarkupNodeKind.element { return .elementVal }
        k == MarkupNodeKind.text ? .stringVal : .null
    }

    private fun rangeMatchesBytes(_ rangeSlot: u64, _ target: Span<u8>) -> bool {
        let len = self.doc.rangeSafeLength(rangeSlot) as usize
        if len != target.count { return false }
        for i in 0..len {
            if self.doc.rangeByte(rangeSlot, at: i as u32) != target[i] { return false }
        }
        true
    }

    private fun lookupAttr(_ elemNode: u32, attrName: Span<u8>) -> u32 {
        if self.tree.kind(elemNode) != MarkupNodeKind.element { return DataNode.none }
        let tok: u32 = self.tree.tokenSlot(elemNode)
        let attrCnt = self.doc.attributeCount(tok) as usize
        var found: u32 = DataNode.none
        for a in 0..attrCnt {
            let nameSlot: u64 = self.doc.slot(tok +% 2 +% ((a as u32) *% 2))
            if self.rangeMatchesBytes(nameSlot, attrName) {
                found = MarkupView.attrTagBit | (tok +% 3 +% ((a as u32) *% 2))
            }
        }
        found
    }

    /// Returns `true` iff element `node`'s tag name equals `tag` (exact UTF-8 match).
    pub fun elementMatchesTag(_ node: u32, tag: Span<u8>) -> bool {
        if node == DataNode.none || (node & MarkupView.attrTagBit) != 0 { return false }
        if self.tree.kind(node) != MarkupNodeKind.element { return false }
        self.rangeMatchesBytes(self.doc.elementNameSlot(self.tree.tokenSlot(node)), tag)
    }

    /// Looks up `@attr` attribute value (when `key` starts with `'@'`) or first child element matching tag `key`.
    pub fun childByKey(_ node: u32, key: Span<u8>) -> u32 {
        if node == DataNode.none || (node & MarkupView.attrTagBit) != 0 || key.count == 0 { return DataNode.none }
        if key[0] == '@' { return self.lookupAttr(node, attrName: key[1..key.count]) }
        var cur: u32 = self.tree.firstChild(node)
        while cur != MarkupNodeID.none limit 65_536 {
            if self.tree.kind(cur) == MarkupNodeKind.element {
                let nameSlot: u64 = self.doc.elementNameSlot(self.tree.tokenSlot(cur))
                if self.rangeMatchesBytes(nameSlot, key) { return cur }
            }
            cur = self.tree.nextSibling(cur)
        }
        DataNode.none
    }

    /// Returns the `index`-th direct child node of element/document `node`.
    pub fun childAt(_ node: u32, index: usize) -> u32 {
        if node == DataNode.none || (node & MarkupView.attrTagBit) != 0 { return DataNode.none }
        var cur: u32 = self.tree.firstChild(node)
        var i: usize = 0
        while cur != MarkupNodeID.none limit 65_536 {
            if i == index { return cur }
            cur = self.tree.nextSibling(cur)
            i +%= 1
        }
        DataNode.none
    }

    /// Number of direct children of element/document `node` (`0` for text/attr nodes).
    pub fun childCount(_ node: u32) -> usize {
        if node == DataNode.none || (node & MarkupView.attrTagBit) != 0 { return 0 }
        var cur: u32 = self.tree.firstChild(node)
        var cnt: usize = 0
        while cur != MarkupNodeID.none limit 65_536 {
            cnt +%= 1
            cur = self.tree.nextSibling(cur)
        }
        cnt
    }

    private fun copyRangeSlot(_ rangeSlot: u64, out: inout Span<u8>) -> usize {
        let len = self.doc.rangeSafeLength(rangeSlot) as usize
        let n: usize = len <= out.count ? len : out.count
        for i in 0..n { out[i] = self.doc.rangeByte(rangeSlot, at: i as u32) }
        n
    }

    /// Copies attribute value (for `@attr` virtual nodes), text node bytes, or first text child of an element.
    pub fun copyScalar(_ node: u32, out: inout Span<u8>) -> usize {
        if node == DataNode.none { return 0 }
        if (node & MarkupView.attrTagBit) != 0 {
            return self.copyRangeSlot(self.doc.slot(node & 0x7FFF_FFFF), &out)
        }
        let k: u8 = self.tree.kind(node)
        if k == MarkupNodeKind.text { return self.copyRangeSlot(self.doc.slot(self.tree.tokenSlot(node)), &out) }
        if k == MarkupNodeKind.element {
            var cur: u32 = self.tree.firstChild(node)
            while cur != MarkupNodeID.none limit 65_536 {
                if self.tree.kind(cur) == MarkupNodeKind.text {
                    return self.copyRangeSlot(self.doc.slot(self.tree.tokenSlot(cur)), &out)
                }
                cur = self.tree.nextSibling(cur)
            }
        }
        0
    }
}

suite "al.std.encoding.view — Unified StructuredView across JSON, Plist & XML Markup" {
    test "JsonTapeView, PlistView & MarkupView expose uniform kinds, children, @attr, and scalars zero-wrapper" {
        let jSrc: Span<u8> = b"{\"k\":\"v\",\"a\":[10,20]}"
        var tape = Span<u64>(stack: 32)
        var stk = Span<u32>(stack: 8)
        let _jr: u64 = JSONTape.parse(jSrc, &tape, &stk, maxDepth: 4)
        let jv = JsonTapeView(jSrc, tape)
        let aNode: u32 = jv.childByKey(jv.rootNode(), key: b"a")
        var out = Span<u8>(stack: 32)
        expect(jv.nodeKind(aNode) == .arrayVal && jv.childCount(aNode) == 2)
        expect(jv.copyScalar(jv.childAt(aNode, index: 1), &out) == 2 && Bytes.equals(out, at: 0, len: 2, b"20"))

        var pv = PlistView(PlistDocument.emptyDict())
        defer { pv.release() }
        let pRoot: u32 = pv.rootNode()
        let _ok: bool = pv.setString(pRoot, key: b"Label", value: b"al.test")
        let lNode: u32 = pv.childByKey(pRoot, key: b"Label")
        expect(pv.nodeKind(lNode) == .stringVal && pv.copyScalar(lNode, &out) == 7 && Bytes.equals(out, at: 0, len: 7, b"al.test"))

        let xmlOk: bool = do {
            let mDoc: MarkupDocument = try MarkupParser.parseString("<cfg><item id=\"42\">ok</item></cfg>", options: MarkupOptions.xmlStrict())
            let mTree: MarkupTree = MarkupTree.build(from: mDoc, isHTML: false)
            let mv = MarkupView(consume mDoc, consume mTree)
            defer { mv.release() }
            let cfg: u32 = mv.childByKey(mv.rootNode(), key: b"cfg")
            let item: u32 = mv.childByKey(cfg, key: b"item")
            let idAttr: u32 = mv.childByKey(item, key: b"@id")
            let n1: usize = mv.copyScalar(idAttr, &out)
            let eq1: bool = n1 == 2 && Bytes.equals(out, at: 0, len: 2, b"42")
            let n2: usize = mv.copyScalar(item, &out)
            eq1 && n2 == 2 && Bytes.equals(out, at: 0, len: 2, b"ok")
        } catch _ { false }
        expect(xmlOk)
    }
}
