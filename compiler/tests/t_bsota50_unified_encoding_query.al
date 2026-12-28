/// BSOTA-50 + BSOTA-55 (`t998` / `t1020`): Unified Zero-Wrapper `StructuredView`, Strict RFC 6901
/// `DataPointer.resolve(_ view: some StructuredView, ...)`, Bounded Linear-Time RFC 9535
/// `DataQuery.select(_ view: some StructuredView, ...)`, and Comment-Preserving `SpanPatch` (`proven`).
///
/// Proves:
///   1. ONE `DataPointer.resolve` + ONE `DataQuery.select` (`6 -> 2` zero-alias collapse!) queries ALL 3
///      native formats zero-wrapper with zero vtables and zero leaks:
///      - `JsonTapeView` (`JSONTape`),
///      - `PlistView` (`PlistDocument` XML & `bplist00` binary round-trip + `StructuredMut` mutation!),
///      - `MarkupView` (`MarkupTree` XML with `@attr` attributes & repeated child elements!).
///   2. Strict RFC 6901 `~1`/`~0` escape ordering (`~01` -> `~1`), leading-zero `01` rejection,
///      NUL-safe `Span<u8>` tokens, and `CWE-643` injection-immune `escapeToken` + `resolveKey`.
///   3. Adversarial `$..a..a..a..a` linear-time DoS bound (`visited <= maxVisited`, zero exponential blowup!).
///   4. `SpanPatch` comment-preserving surgical edits on `al.toml` + fail-closed overlapping-span rejection.
proven mod compiler.tests.t_bsota50_unified_encoding_query

use al.std.core.bytes
use al.std.encoding.json.json
use al.std.encoding.plist.bplist_parser
use al.std.encoding.plist.bplist_writer
use al.std.encoding.plist.document
use al.std.encoding.plist.xml_parser
use al.std.encoding.pointer
use al.std.encoding.query
use al.std.encoding.span_patch
use al.std.encoding.view
use al.std.text.markup.document
use al.std.text.markup.parser
use al.std.text.markup.tree
use al.std.text.string

suite "BSOTA-50/55 — Unified DataPointer.resolve & DataQuery.select over some StructuredView" {
    throws test "ONE DataPointer.resolve, DataPointer.lookup & ONE DataQuery.select query JSON, XML+bplist00 Plist (+StructuredMut), and XML Markup (@attr)" {
        var st = Span<u32>(stack: 1)
        var out = Span<u8>(stack: 64)
        var matches = Span<u32>(stack: 32)

        // 1. JSONTape via JsonTapeView
        let jSrc: Span<u8> = b"{\"service\":{\"name\":\"keystone\",\"ports\":[8080,8443,9000]}}"
        var jTape = Span<u64>(stack: 64)
        var jStk = Span<u32>(stack: 16)
        let _jr: u64 = JSONTape.parse(jSrc, &jTape, &jStk, maxDepth: 8)
        let jv = JsonTapeView(jSrc, jTape)
        let jName: u32 = DataPointer.resolve(jv, pointer: b"/service/name", statusOut: &st)
        expect(st[0] == PointerStatus.ok && DataPointer.lookup(jv, b"/service/name") == jName && jv.copyScalar(jName, &out) == 8 && Bytes.equals(out, at: 0, len: 8, b"keystone"))
        let jPort: u32 = DataPointer.resolve(jv, pointer: b"/service/ports/1", statusOut: &st)
        expect(st[0] == PointerStatus.ok && jv.copyScalar(jPort, &out) == 4 && Bytes.equals(out, at: 0, len: 4, b"8443"))
        let jq: QueryResult = DataQuery.select(jv, expr: b"$.service.ports[-1]", outMatches: &matches)
        expect(jq.status == QueryStatus.ok && jq.count == 1 && jv.copyScalar(matches[0], &out) == 4 && Bytes.equals(out, at: 0, len: 4, b"9000"))

        // 2. PlistDocument (XML parsed -> binary bplist00 round-trip -> queried & mutated via PlistView!)
        let xmlPlist: Span<u8> = b"<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict><key>Label</key><string>dev.al.agent</string><key>ProgramArguments</key><array><string>/usr/bin/al</string><string>serve</string></array></dict></plist>"
        var pXml: PlistDocument = try PlistXmlParser.parse(xmlPlist)
        defer { pXml.release() }
        var bpBuf: String = PlistBinaryWriter.encode(pXml)
        defer { bpBuf.release() }
        let pBin: PlistDocument = try PlistBinaryParser.parse(bpBuf.asSpan())
        var pv = PlistView(consume pBin)
        defer { pv.release() }
        let pLbl: u32 = DataPointer.resolve(pv, pointer: b"/Label", statusOut: &st)
        expect(st[0] == PointerStatus.ok && DataPointer.lookup(pv, b"/Label") == pLbl && pv.copyScalar(pLbl, &out) == 12 && Bytes.equals(out, at: 0, len: 12, b"dev.al.agent"))
        let pArg0: u32 = DataPointer.resolve(pv, pointer: b"/ProgramArguments/0", statusOut: &st)
        expect(st[0] == PointerStatus.ok && pv.copyScalar(pArg0, &out) == 11 && Bytes.equals(out, at: 0, len: 11, b"/usr/bin/al"))
        let pq: QueryResult = DataQuery.select(pv, expr: b"$..ProgramArguments[-1]", outMatches: &matches)
        expect(pq.status == QueryStatus.ok && pq.count == 1 && pv.copyScalar(matches[0], &out) == 5 && Bytes.equals(out, at: 0, len: 5, b"serve"))
        // StructuredMut mutation through PlistView!
        let pRoot: u32 = pv.rootNode()
        expect(pv.setInt(pRoot, key: b"Port", value: 9090))
        let pPort: u32 = DataPointer.resolve(pv, pointer: b"/Port", statusOut: &st)
        expect(st[0] == PointerStatus.ok && pv.copyScalar(pPort, &out) == 4 && Bytes.equals(out, at: 0, len: 4, b"9090"))
        expect(pv.removeKey(pRoot, key: b"Port") && DataPointer.lookup(pv, b"/Port") == DataNode.none)

        // 3. MarkupTree (XML with @attr attributes & nested elements via MarkupView!)
        let mDoc: MarkupDocument = try MarkupParser.parseString(
            "<app><nav><link href=\"/home\">Home</link><link href=\"/docs\">Docs</link></nav></app>",
            options: MarkupOptions.xmlStrict()
        )
        let mTree: MarkupTree = MarkupTree.build(from: mDoc, isHTML: false)
        let mv = MarkupView(consume mDoc, consume mTree)
        defer { mv.release() }
        let mHref0: u32 = DataPointer.resolve(mv, pointer: b"/app/nav/link/@href", statusOut: &st)
        expect(st[0] == PointerStatus.ok && DataPointer.lookup(mv, b"/app/nav/link/@href") == mHref0 && mv.copyScalar(mHref0, &out) == 5 && Bytes.equals(out, at: 0, len: 5, b"/home"))
        let mHref1: u32 = DataPointer.resolve(mv, pointer: b"/app/nav/1/@href", statusOut: &st)
        expect(st[0] == PointerStatus.ok && mv.copyScalar(mHref1, &out) == 5 && Bytes.equals(out, at: 0, len: 5, b"/docs"))
        let mq: QueryResult = DataQuery.select(mv, expr: b"$..link.@href", outMatches: &matches)
        expect(mq.status == QueryStatus.ok && mq.count == 2)
        expect(mv.copyScalar(matches[0], &out) == 5 && Bytes.equals(out, at: 0, len: 5, b"/home"))
        expect(mv.copyScalar(matches[1], &out) == 5 && Bytes.equals(out, at: 0, len: 5, b"/docs"))
    }

    test "Strict RFC 6901 ~1/~0 ordering, leading-zero 01 rejection, and CWE-643 escapeToken safety" {
        let src: Span<u8> = b"{\"a/b\":\"slash\",\"~1\":\"tilde1\",\"k~0\":\"tildeZero\",\"arr\":[7,8,9]}"
        var tape = Span<u64>(stack: 64)
        var stk = Span<u32>(stack: 8)
        let _r: u64 = JSONTape.parse(src, &tape, &stk, maxDepth: 4)
        let view = JsonTapeView(src, tape)
        var st = Span<u32>(stack: 1)
        var out = Span<u8>(stack: 32)

        let nT1: u32 = DataPointer.resolve(view, pointer: b"/~01", statusOut: &st)
        expect(st[0] == PointerStatus.ok && DataPointer.lookup(view, b"/~01") == nT1 && view.copyScalar(nT1, &out) == 6 && Bytes.equals(out, at: 0, len: 6, b"tilde1"))
        let nBad: u32 = DataPointer.resolve(view, pointer: b"/arr/01", statusOut: &st)
        expect(nBad == DataNode.none && st[0] == PointerStatus.invalidSyntax && DataPointer.lookup(view, b"/arr/01") == DataNode.none)
        let nStray: u32 = DataPointer.resolve(view, pointer: b"/a~", statusOut: &st)
        expect(nStray == DataNode.none && st[0] == PointerStatus.invalidSyntax)
        var ptrBuf = Span<u8>(stack: 32)
        ptrBuf[0] = '/'
        var tail: Span<u8> = ptrBuf[1..32]
        let escLen: usize = DataPointer.escapeToken(b"a/b", &tail)
        let nEsc: u32 = DataPointer.resolve(view, pointer: ptrBuf[0..(1 +% escLen)], statusOut: &st)
        expect(st[0] == PointerStatus.ok && view.copyScalar(nEsc, &out) == 5 && Bytes.equals(out, at: 0, len: 5, b"slash"))
        expect(DataPointer.resolveKey(view, from: view.rootNode(), key: b"k~0") != DataNode.none)
    }

    test "Adversarial $..a..a..a..a completes in strict linear time with visited deduplication (CWE-400)" {
        let deep: Span<u8> = b"{\"a\":{\"a\":{\"a\":{\"a\":{\"a\":{\"a\":{\"a\":{\"a\":{\"a\":{\"a\":99}}}}}}}}}}"
        var tape = Span<u64>(stack: 128)
        var stk = Span<u32>(stack: 32)
        let _r: u64 = JSONTape.parse(deep, &tape, &stk, maxDepth: 16)
        let view = JsonTapeView(deep, tape)
        var matches = Span<u32>(stack: 64)
        let limits = QueryLimits(maxSteps: 16, maxVisited: 512, maxResults: 64, maxTokenBytes: 256)
        let res: QueryResult = DataQuery.selectWithLimits(view, expr: b"$..a..a..a..a", limits: limits, outMatches: &matches)
        expect(res.status == QueryStatus.ok && res.visited <= 512 && res.count > 0 && res.count <= 10)

        let tight = QueryLimits(maxSteps: 16, maxVisited: 5, maxResults: 64, maxTokenBytes: 256)
        let resTight: QueryResult = DataQuery.selectWithLimits(view, expr: b"$..a..a..a..a", limits: tight, outMatches: &matches)
        expect(resTight.status == QueryStatus.limitExceeded)
    }

    test "SpanPatch surgically updates al.toml preserving comments/formatting and rejects overlaps" {
        let alToml: Span<u8> = b"# Project manifest\n[package]\nname = \"keystone\"\nversion = \"0.69.0\" # pinned\n\n# End\n"
        var patch = SpanPatch()
        defer { patch.release() }
        expect(patch.addReplace(start: 58, end: 64, replacement: b"0.70.0"))
        expect(patch.addInsert(at: 76, text: b"edition = \"2026\"\n"))
        var out = String(capacity: 128)
        defer { out.release() }
        expect(patch.apply(to: alToml, into: &out) == SpanPatchStatus.ok)
        let expected: Str = "# Project manifest\n[package]\nname = \"keystone\"\nversion = \"0.70.0\" # pinned\n\nedition = \"2026\"\n# End\n"
        expect(out.equalsString(expected, count: 99))

        var bad = SpanPatch()
        defer { bad.release() }
        let _e1: bool = bad.addDelete(start: 10, end: 25)
        let _e2: bool = bad.addReplace(start: 20, end: 30, replacement: b"oops")
        var untouched = String(capacity: 32)
        defer { untouched.release() }
        expect(bad.apply(to: alToml, into: &untouched) == SpanPatchStatus.overlappingSpans && untouched.count == 0)
    }
}
