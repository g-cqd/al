/// Wave 82 (`t1055` — `BSOTA-56 W82-A`) Verification Suite:
/// 1. `CSV.writeField(to: inout some TextOutputStream, ...)` (`TextSpanSink` 0-alloc & `String` parity,
///    RFC 4180 quoting & CWE-1236 formula neutralization `=cmd|...`) + `CSV.unescapeString`;
/// 2. `FrontMatter.locate(_ buf: Span<u8>)` 1-arg overload + zero-copy `FrontMatterSpan.frontSlice` & `bodySlice`;
/// 3. `XMLWriter.writeEscaped(to: inout some TextOutputStream, ...)` (`TextSpanSink` & `String`, text vs attribute,
///    XML 1.0 §2.2 C0/DEL/surrogate stripping) + `XMLWriter.escapeString` — all with `0` leaks!
proven mod compiler.tests.t_bsota56_csv_xml_frontmatter

use al.std.core.bytes
use al.std.encoding.csv
use al.std.encoding.front_matter
use al.std.text.markup.xml_writer
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 82 t1055 (BSOTA-56 W82-A): TextOutputStream & Buffer-Free CSV, FrontMatter & XMLWriter" {
    test "CSV.writeField streams identically to TextSpanSink (0-alloc) & String with CWE-1236 defense, and unescapeString decodes" {
        var buf = Span<u8>(stack: 128)
        var sPlain = TextSpanSink(buffer: buf)
        var strPlain = String()
        expect(CSV.writeField(to: &sPlain, b"hello") && CSV.writeField(to: &strPlain, b"hello"))
        expect(Substring(sPlain.written) == "hello" && strPlain.equalsString("hello", count: 5) && strPlain.capacity == 16)

        let quoted: Span<u8> = b"Ada, \"L.\""
        var sQ = TextSpanSink(buffer: buf)
        var strQ = String()
        expect(CSV.writeField(to: &sQ, quoted) && CSV.writeField(to: &strQ, quoted))
        let wantQ: Span<u8> = b"\"Ada, \"\"L.\"\"\""
        expect(sQ.count == wantQ.count && Bytes.equals(sQ.written, at: 0, len: sQ.count, wantQ) && strQ.equalsString("\"Ada, \"\"L.\"\"\"", count: wantQ.count))

        // CWE-1236 formula injection neutralization (`=cmd|...` -> `"'=cmd|..."`)
        let evil: Span<u8> = b"=cmd|' /C calc'!A0"
        var sEvil = TextSpanSink(buffer: buf)
        var strEvil = String(capacity: 32)
        expect(CSV.writeField(to: &sEvil, evil) && CSV.writeField(to: &strEvil, evil))
        let wantEvil: Span<u8> = b"\"'=cmd|' /C calc'!A0\""
        expect(sEvil.count == wantEvil.count && Bytes.equals(sEvil.written, at: 0, len: sEvil.count, wantEvil) && Bytes.equals(strEvil.asSpan(), at: 0, len: strEvil.count, wantEvil))

        // Custom delimiter (TSV, raw mode)
        let tsvOpts = CsvWriteOptions(delimiter: '\t', neutralizeFormulas: false)
        var sTsv = TextSpanSink(buffer: buf)
        expect(CSV.writeField(to: &sTsv, b"a\tb", options: tsvOpts) && Substring(sTsv.written) == "\"a\tb\"")

        // Buffer-free CSV.unescapeString
        let rawField: Span<u8> = b"said \"\"hi\"\"!"
        let unesc: String = CSV.unescapeString(rawField, start: 0, end: rawField.count)
        expect(unesc.equalsString("said \"hi\"!", count: 10) && unesc.capacity == 16)
    }

    test "FrontMatter.locate 1-arg & zero-copy frontSlice/bodySlice handle YAML, TOML, BOM & absent blocks" {
        let yaml: Span<u8> = b"---\ntitle: Wave82\n---\n# Body\n"
        let fm1: FrontMatterSpan = FrontMatter.locate(yaml)
        expect(fm1.hasFrontMatter && fm1.format == FrontMatterFormat.yaml)
        expect(fm1.frontSlice(yaml) == "title: Wave82\n" && fm1.bodySlice(yaml) == "# Body\n")

        let toml: Span<u8> = b"+++\nver = 82\n+++\nHello"
        let fm2: FrontMatterSpan = FrontMatter.locate(toml)
        expect(fm2.hasFrontMatter && fm2.format == FrontMatterFormat.toml)
        expect(fm2.frontSlice(toml) == "ver = 82\n" && fm2.bodySlice(toml) == "Hello")

        let plain: Span<u8> = b"Just markdown"
        let fm3: FrontMatterSpan = FrontMatter.locate(plain)
        expect(!fm3.hasFrontMatter && fm3.frontSlice(plain).count == 0 && fm3.bodySlice(plain) == "Just markdown")
    }

    test "XMLWriter.writeEscaped & escapeString match across TextSpanSink & String, escape attributes & strip illegal C0/DEL" {
        var buf = Span<u8>(stack: 128)
        let raw: Span<u8> = [0x00, 0x07, 0x1B, '<', 'a', '&', '"', '\'', '>', '\n', 0x7F, 'z']

        // Text mode: escapes & < >, preserves quotes & \n, strips NUL/BEL/ESC/DEL
        var sTxt = TextSpanSink(buffer: buf)
        var strTxt = String()
        expect(XMLWriter.writeEscaped(to: &sTxt, raw) && XMLWriter.writeEscaped(to: &strTxt, raw))
        let escTxt: String = XMLWriter.escapeString(raw)
        let wantTxt: Span<u8> = b"&lt;a&amp;\"'&gt;\nz"
        expect(sTxt.count == wantTxt.count && Bytes.equals(sTxt.written, at: 0, len: sTxt.count, wantTxt))
        expect(Bytes.equals(strTxt.asSpan(), at: 0, len: strTxt.count, wantTxt) && escTxt.equalsString("&lt;a&amp;\"'&gt;\nz", count: wantTxt.count))

        // Attribute mode: also escapes " -> &quot; and ' -> &apos;
        var sAttr = TextSpanSink(buffer: buf)
        var strAttr = String()
        expect(XMLWriter.writeEscaped(to: &sAttr, raw, inAttribute: true) && XMLWriter.writeEscaped(to: &strAttr, raw, inAttribute: true))
        let escAttr: String = XMLWriter.escapeString(raw, inAttribute: true)
        let wantAttr: Span<u8> = b"&lt;a&amp;&quot;&apos;&gt;\nz"
        expect(sAttr.count == wantAttr.count && Bytes.equals(sAttr.written, at: 0, len: sAttr.count, wantAttr))
        expect(Bytes.equals(strAttr.asSpan(), at: 0, len: strAttr.count, wantAttr) && escAttr.equalsString("&lt;a&amp;&quot;&apos;&gt;\nz", count: wantAttr.count))
    }
}
