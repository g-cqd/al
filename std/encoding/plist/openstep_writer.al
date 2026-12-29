/// Canonical OpenStep / Old-Style ASCII Plist Serializer (`al.std.encoding.plist.openstep_writer`).
///
/// Emits deterministic OpenStep `{ key = value; }`, `( elem1, elem2 )`, `<deadbeef>` hex data,
/// sorted dictionary keys, and minimal quoting (safe unquoted identifiers vs `\\`/`\"`/`\n`/`\r`/`\t`
/// double-quoted strings) iteratively (`no_recursion`, `0` leaks).
///
/// ```al
/// var doc: PlistDocument = PlistDocument.emptyDict()
/// defer { doc.release() }
/// let r: u32 = doc.root
/// let _ok: bool = doc.setString(r, key: b"Name", value: b"Keystone")
/// var txt: String = PlistOpenStepWriter.encode(doc)
/// defer { txt.release() }
/// txt.count > 10
/// ```
proven mod al.std.encoding.plist.openstep_writer

use al.std.collections.array
use al.std.encoding.base64
use al.std.encoding.plist.document
use al.std.math.float_math
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// Canonical OpenStep / ASCII property list serializer.
pub struct PlistOpenStepWriter: Sendable {
    private static fun isSafeChar(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9')
            || b == '_' || b == '$' || b == '/' || b == ':' || b == '.' || b == '-'
    }

    private static fun isSafeUnquoted(_ sub: Substring) -> bool {
        if sub.count == 0 { return false }
        for i in 0..sub.count { if !PlistOpenStepWriter.isSafeChar(sub.byteAt(i)) { return false } }
        true
    }

    private static fun writeIndent(out: inout String, depth: usize, pretty: bool) {
        if !pretty { return }
        for _ in 0..depth { out.appendBytes(b"  ") }
    }

    private static fun writeQuotedSub(out: inout String, _ sub: Substring) {
        if PlistOpenStepWriter.isSafeUnquoted(sub) {
            out.appendSubstring(sub)
            return
        }
        out.append('"')
        for i in 0..sub.count {
            let b: u8 = sub.byteAt(i)
            if b == '\\' { out.appendBytes(b"\\\\") }
            else if b == '"' { out.appendBytes(b"\\\"") }
            else if b == '\n' { out.appendBytes(b"\\n") }
            else if b == '\r' { out.appendBytes(b"\\r") }
            else if b == '\t' { out.appendBytes(b"\\t") }
            else { out.append(b) }
        }
        out.append('"')
    }

    private static fun writeHexData(out: inout String, _ sub: Substring) {
        out.append('<')
        for i in 0..sub.count {
            let b: u8 = sub.byteAt(i)
            out.append(Hex.digit((b >> 4) & 0x0F))
            out.append(Hex.digit(b & 0x0F))
        }
        out.append('>')
    }

    private static fun writeScalar(out: inout String, _ doc: PlistDocument, nodeId: u32) {
        let n: PlistNode = doc.nodeAt(nodeId)
        let k = n.kind as u32
        if k == PlistKind.string { PlistOpenStepWriter.writeQuotedSub(&out, doc.nodeSubstring(nodeId))
            return }
        if k == PlistKind.data { PlistOpenStepWriter.writeHexData(&out, doc.nodeSubstring(nodeId))
            return }
        if k == PlistKind.signedInt { out.appendI64(n.payload as i64)
            return }
        if k == PlistKind.unsignedInt { out.appendU64(n.payload)
            return }
        if k == PlistKind.boolTrue { out.appendBytes(b"YES")
            return }
        if k == PlistKind.boolFalse || k == PlistKind.nullVal { out.appendBytes(b"NO")
            return }
        if k == PlistKind.real { out.appendFixed(Math.bitsToF64(n.payload), decimals: 6)
            return }
        if k == PlistKind.uid { out.appendU64(n.payload & 0xFFFF_FFFF)
            return }
        out.appendBytes(b"\"\"")
    }

    private static fun appendContainerItems(_ doc: PlistDocument, nodeId: u32, isDict: bool, cnt: usize, items: inout Array<u32>) {
        if isDict {
            var ks = Span<u32>.allocate(count: cnt)
            var vs = Span<u32>.allocate(count: cnt)
            defer { ks.deallocate()
                vs.deallocate() }
            let n: usize = doc.collectDictEntries(nodeId, &ks, &vs)
            doc.sortDictEntries(&ks, &vs, count: n)
            for i in 0..n { items.append(ks[i])
                items.append(vs[i]) }
            return
        }
        var cs = Span<u32>.allocate(count: cnt)
        defer { cs.deallocate() }
        let n: usize = doc.collectArrayItems(nodeId, &cs)
        for i in 0..n { items.append(cs[i]) }
    }

    private static fun pushNodeFrame(
        _ doc: PlistDocument, nodeId: u32, depth: usize, pretty: bool,
        out: inout String, stack: inout Array<u64>, items: inout Array<u32>
    ) {
        let k: u32 = doc.nodeKind(nodeId)
        if k != PlistKind.array && k != PlistKind.set && k != PlistKind.dict {
            PlistOpenStepWriter.writeScalar(&out, doc, nodeId: nodeId)
            return
        }
        let isDict: bool = k == PlistKind.dict
        let cnt: usize = isDict ? doc.dictCount(nodeId) : doc.arrayCount(nodeId)
        if cnt == 0 { out.appendBytes(isDict ? b"{}" : b"()")
            return }
        out.append(isDict ? '{' : '(')
        if pretty { out.append('\n') }
        let base = items.count as u32
        PlistOpenStepWriter.appendContainerItems(doc, nodeId: nodeId, isDict: isDict, cnt: cnt, &items)
        stack.append((isDict ? 1 : 0) | ((depth as u64) << 1))
        stack.append((base as u64) | ((cnt as u64) << 32))
        stack.append(0)
    }

    private static fun emitOneChild(
        _ doc: PlistDocument, isDict: bool, depth: usize, base: usize, idx: usize, pretty: bool,
        out: inout String, stack: inout Array<u64>, items: inout Array<u32>
    ) {
        if idx > 0 {
            out.append(isDict ? ';' : ',')
            out.append(pretty ? '\n' : ' ')
        }
        PlistOpenStepWriter.writeIndent(&out, depth: depth +% 1, pretty: pretty)
        if isDict {
            let kn: u32 = items.get(base +% (idx *% 2))
            let vn: u32 = items.get(base +% (idx *% 2) +% 1)
            PlistOpenStepWriter.writeQuotedSub(&out, doc.nodeSubstring(kn))
            out.appendBytes(b" = ")
            PlistOpenStepWriter.pushNodeFrame(doc, nodeId: vn, depth: depth +% 1, pretty: pretty, &out, &stack, &items)
            return
        }
        let cn: u32 = items.get(base +% idx)
        PlistOpenStepWriter.pushNodeFrame(doc, nodeId: cn, depth: depth +% 1, pretty: pretty, &out, &stack, &items)
    }

    /// Serializes `doc` into canonical OpenStep/ASCII plist bytes (`0` leaks, iterative `no_recursion`).
    pub static fun encode(_ doc: PlistDocument, pretty: bool = true) -> String {
        var out = String(capacity: 256)
        if doc.root == PlistDocument.noNode || doc.nodeCount == 0 { return out }
        var stack = Array<u64>()
        var items = Array<u32>()
        defer { stack.release()
            items.release() }
        PlistOpenStepWriter.pushNodeFrame(doc, nodeId: doc.root, depth: 0, pretty: pretty, &out, &stack, &items)
        var steps: usize = 0
        let maxSteps: usize = doc.nodeCount *% 4 +% 64
        while stack.count >= 3 && steps < maxSteps limit maxSteps {
            steps +%= 1
            let top: usize = stack.count -% 3
            let hdr: u64 = stack.get(top)
            let isDict: bool = (hdr & 1) != 0
            let depth = (hdr >> 1) as usize
            let meta: u64 = stack.get(top +% 1)
            let base = (meta & 0xFFFF_FFFF) as usize
            let cnt = (meta >> 32) as usize
            let idx = stack.get(top +% 2) as usize
            if idx < cnt {
                stack.set(top +% 2, (idx +% 1) as u64)
                PlistOpenStepWriter.emitOneChild(doc, isDict: isDict, depth: depth, base: base, idx: idx, pretty: pretty, &out, &stack, &items)
            } else {
                let _p2: u64 = stack.popOr(0)
                let _p1: u64 = stack.popOr(0)
                let _p0: u64 = stack.popOr(0)
                if isDict { out.append(';') }
                if pretty { out.append('\n') }
                PlistOpenStepWriter.writeIndent(&out, depth: depth, pretty: pretty)
                out.append(isDict ? '}' : ')')
            }
        }
        if pretty { out.append('\n') }
        out
    }

    /// Streams canonical OpenStep / ASCII plist bytes directly into any `TextOutputStream` (`TextSpanSink`, `String`, `File`; zero caller scratch!).
    pub static fun write(to out: inout some TextOutputStream, _ doc: PlistDocument, pretty: bool = true) -> bool {
        var encoded: String = PlistOpenStepWriter.encode(doc, pretty: pretty)
        defer { encoded.release() }
        guard !encoded.isEmpty else { return false }
        out.write(text: encoded.utf8)
    }

    /// Buffer-free helper returning canonical OpenStep / ASCII plist `String?` (`nil` on empty/unrooted document).
    pub static fun toString(_ doc: PlistDocument, pretty: bool = true) -> String? {
        guard doc.root != PlistDocument.noNode, doc.nodeCount > 0 else { return nil }
        PlistOpenStepWriter.encode(doc, pretty: pretty)
    }
}
