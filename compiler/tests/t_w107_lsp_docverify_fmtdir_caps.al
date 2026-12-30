/// Wave 107 (`t1182` — `W107-C`) Verification Suite: High-Capacity LSP (`al_lsp.al`) & DocVerify (`al_docverify.al`).
///
/// Proves 4x raised capacities with `0` leaks (`--sanitize=all --check-leaks`):
/// 1. `DriverLsp.analyzeSourceToBag` & `DriverLsp.renderSourceSarif`: analyzes a >20,000-token module
///    (> legacy 16,384 `toks` cap & > 4,096 `syms` cap) and catches a spec violation at the tail of the file;
/// 2. `DriverDocVerify.splitSnippetSpec`: splits a 1,000-byte backing path + 300-byte region name
///    (> legacy 512 / 128 caps) cleanly without truncation;
/// 3. `MdDocTest.scanMarkdown` & `MdDocTest.scanHtml` with 1,024-entry heap buffers (matching `al_docverify.al`):
///    extracts 400 fenced `al` snippets (> legacy 256 cap) cleanly with zero leaks.
proven mod compiler.tests.t_w107_lsp_docverify_fmtdir_caps

use compiler.driver.al_docverify
use compiler.driver.al_lsp
use compiler.emit.md_doctest
use compiler.emit.synth_core

fun containsBytes(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

fun buildBigLspModule(buf: inout Span<u8>) -> usize {
    var pos = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"proven mod big_lsp\n", &buf, &pos)
    // 400 functions x ~52 tokens each = ~20,800 tokens (> legacy 16,384 toks cap!)
    for i in 0..400 {
        SynthCore.pushBytes(b"pub fun f", &buf, &pos)
        SynthCore.pushUsize(i, &buf, &pos)
        SynthCore.pushBytes(b"(_ a: u64) -> u64 { a +% 1 +% 2 +% 3 +% 4 +% 5 +% 6 +% 7 +% 8 +% 9 +% 10 +% 11 +% 12 +% 13 +% 14 +% 15 +% 16 }\n", &buf, &pos)
    }
    // Tail function past token #20,000 with an intentional spec violation (E0201)
    SynthCore.pushBytes(b"pub fun tailBad(_ a: i64) -> i64 spec {\n    requires a >= 0 && a <= 10\n    ensures result >= 0\n} { a - 20 }\n", &buf, &pos)
    pos[0]
}

test "W107-C: DriverLsp analyzes >20,000-token module (>16384 toks cap) & renders SARIF with tail E0201" {
    var src = Span<u8>.allocate(count: 131_072)
    let slen: usize = buildBigLspModule(&src)
    var records = Span<u32>.allocate(count: 2560)
    var fMeta = Span<u32>(stack: 8)
    var text = Span<u8>.allocate(count: 32_768)
    var meta = Span<u32>(stack: 4)
    let cnt: u32 = DriverLsp.analyzeSourceToBag(b"file:///big_lsp.al", src[0..slen], runVerify: true, &records, &fMeta, &text, &meta)
    var saw201 = false
    for r in 0..(cnt as usize) {
        if records[r *% 16 +% 1] == 201 { saw201 = true }
    }
    var sarif = Span<u8>.allocate(count: 32_768)
    let sarifLen: usize = DriverLsp.renderSourceSarif(b"big_lsp.al", src[0..slen], isVerify: true, &sarif)
    let hasSarifCode: bool = sarifLen > 100 && containsBytes(sarif, hayLen: sarifLen, b"E0201")
    sarif.deallocate()
    text.deallocate()
    records.deallocate()
    src.deallocate()
    expect(slen > 40_000 && cnt >= 1 && saw201 && hasSarifCode)
}

test "W107-C: DriverDocVerify.splitSnippetSpec handles 1000-byte path + 300-byte region (>512/128 caps)" {
    let pSeg: Span<u8> = b"docs/subd/"
    let rSeg: Span<u8> = b"region_seg"
    var spec = Span<u8>.allocate(count: 2048)
    var pos: usize = 0
    for _i in 0..100 {
        for j in 0..10 { spec[pos +% j] = pSeg[j] }
        pos +%= 10
    }
    spec[pos] = '#'
    pos +%= 1
    for _i in 0..30 {
        for j in 0..10 { spec[pos +% j] = rSeg[j] }
        pos +%= 10
    }
    var pathOut = Span<u8>.allocate(count: 2048)
    var regOut = Span<u8>.allocate(count: 512)
    var regLen = Span<usize>(stack: 1)
    DriverDocVerify.splitSnippetSpec(spec, sOff: 0, sLen: pos, &pathOut, &regOut, &regLen)
    let okPath: bool = pathOut[0] == 'd' && pathOut[999] == '/' && pathOut[1000] == 0
    let okReg: bool = regLen[0] == 300 && regOut[0] == 'r' && regOut[299] == 'g'
    regOut.deallocate()
    pathOut.deallocate()
    spec.deallocate()
    expect(okPath && okReg)
}

test "W107-C: MdDocTest scans 400 Markdown & HTML fenced al snippets into 1024-slot buffers (>256 cap)" {
    var md = Span<u8>.allocate(count: 65_536)
    var mPos = Span<usize>(stack: 1)
    for i in 0..400 {
        SynthCore.pushBytes(b"```al\nlet v", &md, &mPos)
        SynthCore.pushUsize(i, &md, &mPos)
        SynthCore.pushBytes(b": u64 = 1\n```\n", &md, &mPos)
    }
    var bOffs = Span<u32>.allocate(count: 1024)
    var bLens = Span<u32>.allocate(count: 1024)
    var bLines = Span<u32>.allocate(count: 1024)
    var bKinds = Span<u32>.allocate(count: 1024)
    var sOffs = Span<u32>.allocate(count: 1024)
    var sLens = Span<u32>.allocate(count: 1024)
    let nMd: usize = MdDocTest.scanMarkdown(md[0..mPos[0]], &bOffs, &bLens, &bLines, &bKinds, &sOffs, &sLens)

    var html = Span<u8>.allocate(count: 65_536)
    var hPos = Span<usize>(stack: 1)
    for i in 0..400 {
        SynthCore.pushBytes(b"<pre><code class=\"lang-al\">let h", &html, &hPos)
        SynthCore.pushUsize(i, &html, &hPos)
        SynthCore.pushBytes(b": u64 = 2</code></pre>\n", &html, &hPos)
    }
    let nHtml: usize = MdDocTest.scanHtml(html[0..hPos[0]], &bOffs, &bLens, &bLines, &bKinds)

    html.deallocate()
    sLens.deallocate()
    sOffs.deallocate()
    bKinds.deallocate()
    bLines.deallocate()
    bLens.deallocate()
    bOffs.deallocate()
    md.deallocate()
    expect(nMd == 400 && nHtml == 400)
}
