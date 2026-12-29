/// Wave 79 (`t1042` / `BSOTA-56 W79-C`): Config Codecs Modernization Gate (`proven mod`).
///
/// Exercises modernized zero-scratch `TOMLDecoder.decodeSubstring` / `decodeOwnedString` (via `TOML.unquoteSlice` &
/// `TOML.unquoteString`), `YAMLDecoder.decodeSubstring`, `YAML` `switch` document-marker & `YAMLEntry.keySpan`/`valueSpan`,
/// `KDLItem.keySpan`/`valueSpan`, and `ConfigScalarEmit` zero-temp `appendSubstringLine` with `0` leaks.
proven mod compiler.tests.t_bsota56_config_codecs

use al.std.encoding.config_codec
use al.std.encoding.kdl
use al.std.encoding.toml
use al.std.encoding.toml_codec
use al.std.encoding.yaml
use al.std.encoding.yaml_codec
use al.std.text.string
use al.std.text.substring

suite "BSOTA-56 W79-C — Modernized Config Codecs (TOML, YAML, KDL & ConfigScalarEmit)" {
    test "TOMLDecoder decodes zero-copy Substring & escaped Unicode SSO String with zero caller scratch" {
        let doc: Span<u8> = "[app]\nname = 'keystone'\ngreet = \"hi\\n\\u0041\"\nport = 0x1F_90\nratio = 1_234.5\n"
        let app: TOMLDecoder = TOMLDecoder.section(b"app")
        expect((app.decodeU64(doc, b"port") ?? 0) == 0x1F90)
        let r: f64 = app.decodeF64(doc, b"ratio") ?? 0.0
        expect(r > 1234.49 && r < 1234.51)

        if let nameSub = app.decodeSubstring(doc, b"name") {
            expect(nameSub == "keystone")
        } else { expect(false) }

        // Basic string with escapes returns nil for zero-copy unquoteSlice, and full decoded String for decodeOwnedString!
        expect(app.decodeSubstring(doc, b"greet") == nil)
        if let gStr = app.decodeOwnedString(doc, b"greet") {
            expect(gStr.count == 4 && gStr.byteAt(0) == 'h' && gStr.byteAt(1) == 'i' && gStr.byteAt(2) == '\n' && gStr.byteAt(3) == 'A')
            gStr.release()
        } else { expect(false) }

        // Table header match uses direct Span == (zero Bytes.equals)
        let tbl: TOMLEntry = TOML.nextEntry(doc, from: 0, end: doc.count)
        expect(tbl.kind == TOMLLineKind.table && TOMLDecoder.tableMatches(doc, tbl, b"app") && !TOMLDecoder.tableMatches(doc, tbl, b"other"))
    }

    test "YAML & YAMLDecoder switch markers, zero-copy keySpan/valueSpan, decodeSubstring & section isolation" {
        var buf = Span<u8>(stack: 256)
        var enc = YAMLEncoder.begin()
        enc.fieldSubstring(&buf, b"service", "api-edge")
        enc.beginMapping(&buf, b"primary")
        enc.fieldU64(&buf, b"workers", 8)
        enc.fieldSubstring(&buf, b"region", "eu-west-1")
        enc.endMapping()
        enc.beginMapping(&buf, b"backup")
        enc.fieldU64(&buf, b"workers", 2)
        enc.endMapping()
        expect(!enc.overflowed && enc.written > 0)

        let doc: Span<u8> = buf[0..enc.written]
        if let svc = YAMLDecoder.root().decodeSubstring(doc, b"service") { expect(svc == "api-edge") } else { expect(false) }
        if let reg = YAMLDecoder.section(b"primary").decodeSubstring(doc, b"region") { expect(reg == "eu-west-1") } else { expect(false) }
        expect((YAMLDecoder.section(b"primary").decodeU64(doc, b"workers") ?? 0) == 8)
        expect((YAMLDecoder.section(b"backup").decodeU64(doc, b"workers") ?? 0) == 2)

        let framed: Span<u8> = "---\nmode: prod\n...\n"
        let d0: YAMLEntry = YAML.nextEntry(framed, from: 0, end: framed.count)
        let d1: YAMLEntry = YAML.nextEntry(framed, from: d0.nextOffset, end: framed.count)
        let d2: YAMLEntry = YAML.nextEntry(framed, from: d1.nextOffset, end: framed.count)
        expect(d0.kind == YAMLLineKind.documentMarker && d2.kind == YAMLLineKind.documentMarker)
        expect(d1.kind == YAMLLineKind.mapping && d1.keySpan(framed) == b"mode" && d1.valueSpan(framed) == b"prod")
    }

    test "KDLItem keySpan/valueSpan & ConfigScalarEmit zero-temp Substring emission work cleanly" {
        let kdlDoc: Span<u8> = "service \"mesh\" tls=true { port 8443 }\n"
        let n0: KDLItem = KDLParser.nextItem(kdlDoc, from: 0, end: kdlDoc.count, inNodeLine: false)
        let a0: KDLItem = KDLParser.nextItem(kdlDoc, from: n0.nextOffset, end: kdlDoc.count, inNodeLine: true)
        let p0: KDLItem = KDLParser.nextItem(kdlDoc, from: a0.nextOffset, end: kdlDoc.count, inNodeLine: true)
        let ob: KDLItem = KDLParser.nextItem(kdlDoc, from: p0.nextOffset, end: kdlDoc.count, inNodeLine: true)
        let n1: KDLItem = KDLParser.nextItem(kdlDoc, from: ob.nextOffset, end: kdlDoc.count, inNodeLine: false)
        let a1: KDLItem = KDLParser.nextItem(kdlDoc, from: n1.nextOffset, end: kdlDoc.count, inNodeLine: true)
        expect(n0.keySpan(kdlDoc) == b"service" && a0.valueSpan(kdlDoc) == b"\"mesh\"")
        expect(p0.keySpan(kdlDoc) == b"tls" && p0.valueSpan(kdlDoc) == b"true")
        expect(n1.keySpan(kdlDoc) == b"port" && a1.valueSpan(kdlDoc) == b"8443")

        var out = Span<u8>(stack: 64)
        let nEmpty: usize = ConfigScalarEmit.appendSubstringLine(&out, at: 0, Substring.empty)
        let nEsc: usize = ConfigScalarEmit.appendSubstringLine(&out, at: nEmpty, Substring(b"a\"b\nc"))
        expect(nEmpty == 3 && out[0..nEmpty] == b"\"\"\n" && out[nEmpty..nEsc] == b"\"a\\\"b\\nc\"\n")
    }
}
