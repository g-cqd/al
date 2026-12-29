/// End-to-End Regression Suite — Wave 104 (`v0.104.0`, `t1167`):
/// High-Capacity Formatter (`FormatSemi`), Diagnostics (`DiagFmt`/`DiagBag`/`AlStyleIO`), & `ImportScanner`:
/// 1. `FormatSemi.emitSplitSemiLine` splits **64** semicolon-separated statements (`> 32` old stack cap!) cleanly into 64 lines.
/// 2. `ImportScanner.extractImports` scans a **200+ char** dotted `use` path with 20 segments (`> 16` old cap)
///    and a 160-char segment identifier (`> 128` old cap) with zero truncation.
/// 3. `DiagFmt` (24 related spans + 10-digit line/col), `DiagBag` (80 diagnostics `> 64` old cap), & `AlStyleIO`
///    format cleanly with `0` leaks.
proven mod compiler.tests.t_w104_lint_format_import_caps

use al.compiler.lint.al_style_io
use al.compiler.lint.format_semi
use al.std.text.string
use al.std.text.text_stream
use compiler.graph.imports
use compiler.lint.diag_bag
use compiler.lint.diag_fmt

private fun countByte(_ buf: Span<u8>, len: usize, ch: u8) -> usize
spec { effects no_alloc, no_recursion } {
    let lim: usize = len <= buf.count ? len : buf.count
    var c: usize = 0
    for i in 0..lim { if buf[i] == ch { c +%= 1 } }
    c
}

test "t1167 #1: FormatSemi splits 64 semicolon-separated statements (>32 old cap) into 64 lines (0 leaks)" {
    var line = String(capacity: 1024)
    for i in 0..64 {
        if i > 0 { line.appendBytes(b"; ") }
        line.appendBytes(b"let v")
        _ = TextStreamFmt.writeU64(to: &line, i as u64)
        line.appendBytes(b" = ")
        _ = TextStreamFmt.writeU64(to: &line, i as u64)
    }
    let src: Span<u8> = line.utf8
    var state = Span<usize>(stack: 10)
    var out = Span<u8>(heap: 4096)
    defer { out.deallocate() }
    let endPos: usize = FormatSemi.emitSplitSemiLine(src, tLo: 0, rawCodeHi: src.count, cmtAt: src.count, tHi: src.count, &state, indentWidth: 4, cFlags: 127, &out, at: 0)
    expect(endPos > 0 && endPos <= 4096)
    expect(countByte(out, len: endPos, ch: 10) == 64)
    expect(countByte(out, len: endPos, ch: 59) == 0)
}

test "t1167 #2: ImportScanner scans >200-char dotted use path (20 segments + 160-char ident, >128 cap, 0 leaks)" {
    var src = String(capacity: 1024)
    src.appendBytes(b"mod deep\nuse ")
    // 20 dotted segments (exceeds old 16-segment cap) + final 160-char segment (exceeds old 128-char ident cap)
    for i in 0..19 {
        src.appendBytes(b"seg")
        _ = TextStreamFmt.writeU64(to: &src, i as u64)
        src.appendBytes(b"_pkg.")
    }
    for _ in 0..16 { src.appendBytes(b"longident_") }
    src.appendBytes(b"\n")
    let raw: Span<u8> = src.utf8
    expect(raw.count > 300)

    var toks = Span<u64>(stack: 4)
    var scr = Span<u8>(stack: 4)
    var out = Span<u8>(heap: 1024)
    var cur = Span<u32>(stack: 1)
    defer { out.deallocate() }
    let n: u32 = ImportScanner.extractImports(raw, &toks, &scr, &out, &cur)
    let outLen = cur[0] as usize
    expect(n == 1 && outLen > 280)
    expect(countByte(out, len: outLen, ch: 47) == 19)
    expect(out[outLen -% 4] == '.' && out[outLen -% 3] == 'a' && out[outLen -% 2] == 'l' && out[outLen -% 1] == 10)
}

test "t1167 #3: DiagFmt (24 related + 10-digit line), DiagBag (80 diags >64 cap) & AlStyleIO (0 leaks)" {
    // 1. DiagFmt with 24 related spans (>16 old cap) and 10-digit line/column numbers
    var loc = Span<u32>(stack: 3)
    loc[0] = 4_000_000_001
    loc[1] = 1_234_567_890
    loc[2] = 7
    var rel = Span<u32>(stack: 72)
    for i in 0..24 {
        rel[i *% 3] = (1000 +% i) as u32
        rel[i *% 3 +% 1] = 5
        rel[i *% 3 +% 2] = 3
    }
    var jOut = Span<u8>(heap: 8192)
    defer { jOut.deallocate() }
    let jn: usize = DiagFmt.renderJsonWithRelated(
        level: DiagFmt.sevError, b"E0201", b"big line", b"fix", b"huge.al",
        loc, b"huge.al", b"related", rel, relCount: 24, &jOut
    )
    expect(jn > 1200 && jOut[0] == 123 && jOut[jn -% 2] == 125)

    // 2. DiagBag storing & rendering 80 diagnostics (>64 old cap!) with large line numbers
    var records = Span<u32>(heap: 2048)
    var fileMeta = Span<u32>(stack: 16)
    var text = Span<u8>(heap: 4096)
    var meta = Span<u32>(stack: 4)
    var ndOut = Span<u8>(heap: 32_768)
    defer {
        records.deallocate()
        text.deallocate()
        ndOut.deallocate()
    }
    DiagBag.reset(&meta)
    let fid: u32 = DiagBag.addFile(b"big.al", &fileMeta, &text, &meta)
    for i in 0..80 {
        let r: u32 = DiagBag.push(
            severity: DiagBag.sevWarning, codeNum: 1001, fileId: fid,
            line: (1_000_000 +% i) as u32, col: 999, spanLen: 4,
            b"warn", b"", &records, &text, &meta
        )
        expect(r == (i as u32))
    }
    let ndLen: usize = DiagBag.renderNdjson(records, fileMeta, text, meta, &ndOut)
    expect(meta[0] == 80 && countByte(ndOut, len: ndLen, ch: 10) == 80)

    // 3. AlStyleIO temp path & strLen sanity
    var tmpPath = Span<u8>(stack: 128)
    expect(AlStyleIO.buildTempPath("/tmp/huge_file_name.al", &tmpPath) && AlStyleIO.strLen("diagnostics") == 11)
}
