/// End-to-end native AOT showcase exercising `al` `proven mod` stdlib parity modules
/// across encoding, markup, text, color science, observability, and UI virtualization.
proven mod examples.stdlib_parity_demo

use al.std.encoding.config_lines
use al.std.encoding.front_matter
use al.std.encoding.kdl
use al.std.encoding.protobuf.proto_idl
use al.std.encoding.protobuf.schema
use al.std.graphics.render.apca
use al.std.graphics.render.color_mix
use al.std.graphics.render.oklab
use al.std.io.stdio
use al.std.lisp.parser
use al.std.observation.metrics
use al.std.text.glob
use al.std.text.interner
use al.std.text.markup.entities
use al.std.text.markup.xml_writer
use al.std.text.unicode_fold
use al.std.ui.core.virtual_window

/// Self-verifying end-to-end stdlib parity check helpers (`proven`, `no_alloc`, `no_recursion`).
pub struct StdlibParityChecks: Sendable {
    /// Verifies `FrontMatter`, `KDL`, and `ConfigLines`.
    pub static fun checkConfigFormats() -> bool
    spec { effects no_alloc, no_recursion } {
        let md: Span<u8> = "---\ntitle: al\n---\nbody\n"
        let fm: FrontMatterSpan = FrontMatter.locate(md, length: md.count)
        let kdlSrc: Span<u8> = "node 123\n"
        let kdlItem: KDLItem = KDLParser.nextItem(kdlSrc, from: 0, end: kdlSrc.count, inNodeLine: false)
        let ini: Span<u8> = "[*.al]\nindent = 4\n"
        let e1: ConfigEntry = ConfigLines.nextEntry(ini, from: 0, end: ini.count)
        let e2: ConfigEntry = ConfigLines.nextEntry(ini, from: e1.nextOffset, end: ini.count)
        fm.hasFrontMatter && kdlItem.kind == KDLItemKind.node && e1.kind == ConfigLineKind.section && e2.kind == ConfigLineKind.pair
    }

    /// Verifies `SExprParser` S-expression parsing (`al.std.lisp`).
    pub static fun checkLisp() -> bool
    spec { effects no_alloc, no_recursion } {
        let sexp: Span<u8> = b"(allow file-read*)"
        var nodes = Span<u32>(stack: 32)
        var cnt = Span<usize>(stack: 1)
        var roots = Span<u32>(stack: 4)
        let lr: SExprParseResult = SExprParser.parse(sexp, &nodes, &cnt, &roots)
        lr.errorCode == 0 && lr.rootCount == 1 && cnt[0] == 3
    }

    /// Verifies `ProtoIDLParser` and `ProtoSchemaChecker` wire-compatibility checking.
    pub static fun checkProto() -> bool
    spec { effects no_alloc, no_recursion } {
        let v1Src: Span<u8> = "message User { int32 id = 1; string name = 2; }"
        let v2Src: Span<u8> = "message User { int32 id = 1; string name = 2; bool active = 3; }"
        var f1 = Span<ProtoFieldDesc>(stack: 8)
        var f2 = Span<ProtoFieldDesc>(stack: 8)
        var findings = Span<ProtoBreakFinding>(stack: 8)
        let p1: ProtoIDLResult = ProtoIDLParser.parseMessage(v1Src, length: v1Src.count, &f1)
        let p2: ProtoIDLResult = ProtoIDLParser.parseMessage(v2Src, length: v2Src.count, &f2)
        let brk: usize = ProtoSchemaChecker.checkBreakingChanges(f1, oldCount: p1.fieldCount, f2, newCount: p2.fieldCount, &findings)
        brk == 0
    }

    /// Verifies `GlobMatcher`, `StringInterner`, `UnicodeCaseFold`, `MarkupEntities`, and `XMLWriter`.
    pub static fun checkTextAndMarkup() -> bool
    spec { effects no_alloc, no_recursion } {
        let pat: Span<u8> = "std/**/*.{al,md}"
        let path: Span<u8> = "std/text/glob.al"
        let globOk: bool = GlobMatcher.matches(pat, patLen: pat.count, path, textLen: path.count)

        var pool = Span<u8>(stack: 64)
        var entries = Span<InternedSpan>(stack: 8)
        var buckets = Span<u32>(stack: 16)
        for i in 0..16 {
            buckets[i] = 0
        }
        var meta = Span<usize>(stack: 2)
        meta[0] = 0
        meta[1] = 0
        let k: Span<u8> = "token"
        let id0: u32 = StringInterner.intern(&pool, &entries, &buckets, &meta, k, length: k.count)
        let id1: u32 = StringInterner.intern(&pool, &entries, &buckets, &meta, k, length: k.count)

        let foldOk: bool = UnicodeCaseFold.foldScalar(0x212A) == UnicodeCaseFold.foldScalar('K' as u32)

        let raw: Span<u8> = "A&amp;B"
        var unesc = Span<u8>(stack: 16)
        let unLen: usize = MarkupEntities.unescape(raw, length: raw.count, &unesc)

        var xmlOut = Span<u8>(stack: 64)
        var st = Span<usize>(stack: 2)
        st[0] = 0
        st[1] = 0
        let tag: Span<u8> = "ok"
        XMLWriter.startTag(&xmlOut, &st, name: tag, nameLen: tag.count)
        XMLWriter.closeEmptyTag(&xmlOut, &st)
        globOk && id0 == 0 && id1 == 0 && foldOk && unLen == 3 && st[1] == 0 && st[0] == 5
    }

    /// Verifies `APCA`, `ColorMix`, `MetricHistogram`, and `VirtualWindow`.
    pub static fun checkGraphicsMetricsUI() -> bool
    spec { effects no_alloc, no_recursion } {
        let lc: f32 = APCAContrast.contrast(text: SRGBColor.fromRGBA(0x000000FF), background: SRGBColor.fromRGBA(0xFFFFFFFF))
        let mixed: CSSColorMixResult = CSSColorMix.mix(space: .oklab, first: ColorRGB.rgb(1.0, 0.0, 0.0), p1: 50.0, second: ColorRGB.rgb(0.0, 0.0, 1.0), p2: 50.0)
        var bounds = Span<u64>(stack: 3)
        bounds[0] = 10
        bounds[1] = 50
        bounds[2] = 100
        var counts = Span<u64>(stack: 4)
        for i in 0..4 {
            counts[i] = 0
        }
        MetricHistogram.record(bounds, &counts, sample: 8)
        MetricHistogram.record(bounds, &counts, sample: 42)
        let p50: u64 = MetricHistogram.quantileUpperBound(bounds, counts, permille: 500)
        let vr: VisibleRange = VirtualWindow.visibleRange(scrollOffset: 32_000, viewportHeight: 640, rowHeight: 32, itemCount: 100_000, overscan: 2)
        lc > 100.0 && mixed.ok && p50 == 10 && vr.first == 998 && vr.end == 1022
    }
}

/// Runs all end-to-end `al` stdlib parity checks and prints `stdlib_parity_demo: ALL PASS` on success.
pub fun main() -> i32 {
    let ok0: bool = StdlibParityChecks.checkConfigFormats()
    let ok1: bool = StdlibParityChecks.checkLisp()
    let ok2: bool = StdlibParityChecks.checkProto()
    let ok3: bool = StdlibParityChecks.checkTextAndMarkup()
    let ok4: bool = StdlibParityChecks.checkGraphicsMetricsUI()
    if ok0 && ok1 && ok2 && ok3 && ok4 {
        let msg: Span<u8> = "stdlib_parity_demo: ALL PASS (encodings + text/markup + color/metrics/ui)"
        IO.println(msg)
        return 0
    }
    let failMsg: Span<u8> = "stdlib_parity_demo: FAIL"
    IO.println(failMsg)
    1
}
