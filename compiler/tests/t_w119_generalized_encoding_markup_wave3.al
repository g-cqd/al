/// Wave 119 (`t1243` — `W119-D`) Verification Suite: Codebase-Wide Generalization Wave 3
/// (`Simd16<u8>.tbl` Muła-Lemire Base64 decode & 64B `anyNonzero + movemask64` across `base64`,
/// `csv_table`, `config_lines`, `openstep_parser`, `markup/lexer`, & `markup/sanitize`).
///
/// Exhaustive differential & adversarial parity across lengths `0, 1, 15, 16, 17, 31, 32, 33, 63,
/// 64, 65, 127, 128, 129, 257` + hostile bytes/invalid Base64 chars/quotes/tags at every offset `0..64` (`0` leaks).
proven mod compiler.tests.t_w119_generalized_encoding_markup_wave3

use al.std.data.csv_table
use al.std.encoding.base64
use al.std.encoding.config_lines
use al.std.encoding.plist.document
use al.std.encoding.plist.openstep_parser
use al.std.text.markup.escape
use al.std.text.markup.lexer
use al.std.text.markup.sanitize
use al.std.text.string
use al.std.text.text_stream

/// Exported kernel exercising all Wave 3 SIMD paths for cross-target (`x86_64` & `wasm32`) compilation.
pub fun kernelWave3Scan(_ src: Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000 } {
    CsvTable.findNextDelimiter(src, from: 0, delimiter: ',')
        +% MarkupLexer.scanPlainTextRun(src, from: 0)
        +% HTMLSanitizer.findUnsafeHtmlByte(src, from: 0)
}

throws test "W119-D: Base64 Muła-Lemire 64B/16B decode parity (std & URL-safe) + hostile byte at every offset 0..64" {
    let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
    var raw = Span<u8>.allocate(count: 257)
    var enc = Span<u8>.allocate(count: 356)
    var dec = Span<u8>.allocate(count: 257)
    defer { raw.deallocate() }
    defer { enc.deallocate() }
    defer { dec.deallocate() }
    for i in 0..257 { raw[i] = ((i *% 53 +% 11) & 0xFF) as u8 }

    for li in 0..lens.count {
        let n: usize = lens[li]
        let eStd: usize = Base64.encode(raw[0..n], &enc, url: false)
        let dStd: usize = try Base64.decode(enc[0..eStd], &dec, url: false)
        expect(dStd == n)
        for k in 0..n { expect(dec[k] == raw[k]) }

        let eUrl: usize = Base64.encode(raw[0..n], &enc, url: true)
        let dUrl: usize = try Base64.decode(enc[0..eUrl], &dec, url: true)
        expect(dUrl == n)
        for k in 0..n { expect(dec[k] == raw[k]) }
    }

    // Inject hostile invalid characters at every offset 0..64 in an 80-byte valid Base64 stream
    let e80: usize = Base64.encode(raw[0..60], &enc, url: false)
    expect(e80 == 80)
    let badStd: Span<u8> = [0, 0x20, '-', '_', '@', '[', '`', '{', 0x7F, 0x80, 0xFF]
    for pos in 0..65 {
        let orig: u8 = enc[pos]
        enc[pos] = badStd[pos % badStd.count]
        let rejected: bool = do { let _n: usize = try Base64.decode(enc[0..80], &dec, url: false)
            false } catch _ { true }
        expect(rejected)
        enc[pos] = orig
    }
    // Cross-alphabet rejection: '+' and '/' must fail in URL-safe decode at every offset 0..64
    let e80u: usize = Base64.encode(raw[0..60], &enc, url: true)
    expect(e80u == 80)
    for pos in 0..65 {
        let orig: u8 = enc[pos]
        enc[pos] = (pos & 1) == 0 ? '+' : '/'
        let rejected: bool = do { let _n: usize = try Base64.decode(enc[0..80], &dec, url: true)
            false } catch _ { true }
        expect(rejected)
        enc[pos] = orig
    }
}

test "W119-D: CsvTable & ConfigLines 64B movemask64 parity across 0..257B and every offset 0..64" {
    let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
    var buf = Span<u8>.allocate(count: 260)
    defer { buf.deallocate() }

    for li in 0..lens.count {
        let n: usize = lens[li]
        for k in 0..n { buf[k] = 'a' }
        expect(CsvTable.findNextDelimiter(buf[0..n], from: 0, delimiter: ',') == n)
        expect(CsvTable.countUnquotedNewlines(buf[0..n], from: 0, quote: '"') == 0)
        if n > 0 {
            let hit: usize = n -% 1
            buf[hit] = ','
            expect(CsvTable.findNextDelimiter(buf[0..n], from: 0, delimiter: ',') == hit)
            buf[hit] = '\n'
            expect(CsvTable.findNextDelimiter(buf[0..n], from: 0, delimiter: ',') == hit)
            expect(CsvTable.countUnquotedNewlines(buf[0..n], from: 0, quote: '"') == 1)
        }
    }

    // Delimiter & quoted-newline sweeps at every single offset 0..64 inside a 140-byte buffer
    for pos in 0..65 {
        for k in 0..140 { buf[k] = 'x' }
        buf[pos] = ','
        expect(CsvTable.findNextDelimiter(buf[0..140], from: 0, delimiter: ',') == pos)
        buf[pos] = '\n'
        expect(CsvTable.countUnquotedNewlines(buf[0..140], from: 0, quote: '"') == 1)
        buf[pos] = '"'
        buf[pos +% 1] = '\n'
        buf[pos +% 2] = '"'
        buf[139] = '\n'
        expect(CsvTable.countUnquotedNewlines(buf[0..140], from: 0, quote: '"') == 1)
    }

    // ConfigLines long whitespace (>64B), long key (>64B), long value (>64B), and comment lines
    var cfg = String(capacity: 512)
    defer { cfg.release() }
    for _ in 0..70 { cfg.append(' ') }
    cfg.appendBytes(b"# comment spanning more than sixty four bytes of horizontal text here!!\n")
    for _ in 0..68 { cfg.append(' ') }
    for _ in 0..66 { cfg.append('k') }
    cfg.appendBytes(b" = ")
    for _ in 0..72 { cfg.append('v') }
    cfg.append('\n')
    let ent: ConfigEntry = ConfigLines.nextEntry(cfg.utf8, from: 0, end: cfg.count)
    expect(ent.kind == ConfigLineKind.pair && ent.keyLength == 66 && ent.valueLength == 72)
}

throws test "W119-D: PlistOpenStepParser, MarkupLexer & HTMLSanitizer 64B movemask64 parity (0..257B & offsets 0..64)" {
    // 1. OpenStep plist with >64B whitespace, >64B line & block comments, and >64B plain & escaped strings
    var plist = String(capacity: 1024)
    defer { plist.release() }
    for _ in 0..72 { plist.append(' ') }
    plist.appendBytes(b"// ")
    for _ in 0..70 { plist.append('c') }
    plist.appendBytes(b"\n/* ")
    for _ in 0..75 { plist.append('b') }
    plist.appendBytes(b" */ { plain = \"")
    for _ in 0..130 { plist.append('P') }
    plist.appendBytes(b"\"; esc = \"")
    for _ in 0..70 { plist.append('E') }
    plist.appendBytes(b"\\n")
    for _ in 0..70 { plist.append('F') }
    plist.appendBytes(b"\"; }\n")
    var doc: PlistDocument = try PlistOpenStepParser.parse(plist.utf8)
    defer { doc.release() }
    var outBuf = Span<u8>(stack: 256)
    let pLen: usize = doc.getString(doc.root, key: b"plain", &outBuf)
    expect(pLen == 130 && outBuf[0] == 'P' && outBuf[129] == 'P')
    let eLen: usize = doc.getString(doc.root, key: b"esc", &outBuf)
    expect(eLen == 141 && outBuf[0] == 'E' && outBuf[70] == '\n' && outBuf[140] == 'F')

    // 2. MarkupLexer.scanPlainTextRun & HTMLSanitizer.findUnsafeHtmlByte / isPlainSafeText across 0..257B & every offset 0..64
    let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
    var text = Span<u8>.allocate(count: 258)
    defer { text.deallocate() }
    for li in 0..lens.count {
        let n: usize = lens[li]
        for k in 0..n { text[k] = 'z' }
        let s: Span<u8> = text[0..n]
        expect(MarkupLexer.scanPlainTextRun(s, from: 0) == n)
        expect(HTMLSanitizer.findUnsafeHtmlByte(s, from: 0) == n && HTMLSanitizer.isPlainSafeText(s))
        var sinkBuf = Span<u8>(stack: 260)
        var sink = TextSpanSink(buffer: sinkBuf)
        expect(HTMLSanitizer.writeSafe(to: &sink, s) && sink.written.count == n)
    }
    let stops: Span<u8> = ['<', '>', '&', '"', '\'', 0]
    for pos in 0..65 {
        for k in 0..140 { text[k] = 'm' }
        let bad: u8 = stops[pos % stops.count]
        text[pos] = bad
        expect(MarkupLexer.scanPlainTextRun(text[0..140], from: 0) == pos)
        expect(HTMLSanitizer.findUnsafeHtmlByte(text[0..140], from: 0) == pos && !HTMLSanitizer.isPlainSafeText(text[0..140]))
    }
    let cleanStr: String = HTMLSanitizer.sanitizeString(b"<p>hello</p><script>alert(1)</script>")
    expect(cleanStr.utf8 == b"<p>hello</p>")
}
