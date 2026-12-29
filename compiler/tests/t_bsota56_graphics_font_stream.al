/// End-to-End Cross-Platform Regression Suite — `BSOTA-56 W97-C` (`t1132`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/graphics/font/{font,text_layout,font_name}.al` (`0` leaks, macOS + Linux + Wasm).
proven mod compiler.tests.t_bsota56_graphics_font_stream

use al.std.graphics.font.font
use al.std.graphics.font.font_name
use al.std.graphics.font.text_layout
use al.std.text.string
use al.std.text.text_stream

test "t1132 #1: FontFaceSummary TextOutputStreamable parity across TextSpanSink & String (0 leaks)" {
    let summary = FontFaceSummary(unitsPerEm: 2048, ascender: 1854, descender: -434, glyphCount: 3420)
    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(summary.write(to: &s1))
    expect(s1.written == b"FontFaceSummary(upem=2048, asc=1854, desc=-434, glyphs=3420)")
    expect(summary.toString().utf8 == s1.written)
}

test "t1132 #2: TextLine byteCount & TextOutputStreamable parity across TextSpanSink & String (0 leaks)" {
    let line = TextLine(byteStart: 12, byteEnd: 37, nextLineStart: 38, width: 184.25, glyphCount: 25)
    expect(line.byteCount == 25)
    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(line.write(to: &s1))
    expect(s1.written == b"TextLine(range=12..37, width=184.25, glyphs=25)")
    expect(line.toString().utf8 == s1.written)
}

test "t1132 #3: FontNameRecord & OpenTypeName.nameLabel TextOutputStreamable parity (0 leaks)" {
    let fam = FontNameRecord(nameID: 16, platformID: 3, encodingID: 1, byteLength: 14, isUTF16: true)
    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(fam.write(to: &s1))
    expect(s1.written == b"FontNameRecord(id=16, kind=typoFamily, len=14, utf16=true)")
    expect(fam.toString().utf8 == s1.written)

    let sub = FontNameRecord(nameID: 2, platformID: 1, encodingID: 0, byteLength: 7, isUTF16: false)
    expect(sub.toString().utf8 == b"FontNameRecord(id=2, kind=subfamily, len=7, utf16=false)")
    expect(OpenTypeName.nameLabel(nameID: 6) == b"postScript" && OpenTypeName.nameLabel(nameID: 99) == b"custom")
}
