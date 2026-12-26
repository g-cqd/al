/// Pure Executable Documentation & Synced Built-Snippet Engine (`proven mod`).
///
/// Parses fenced ```` ```al ```` blocks and `<!-- al:snippet path[#region] -->` directives from
/// Markdown (`.md`) files, decodes `<code class="lang-al">` blocks from rendered HTML site pages,
/// extracts named `// al:region <name>` slices from compiled `.al` files, and wraps snippets for
/// live `al test` / `al verify` / `al check` execution.
proven mod compiler.emit.md_doctest

/// Stateless pure Markdown/HTML snippet scanner, region extractor, and `.al` test wrapper.
pub struct MdDocTest {
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..s.count {
            MdDocTest.pushByte(s[i], &out, &pos)
        }
    }

    private static fun pushSlice(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi && i < s.count limit 262_144 {
            MdDocTest.pushByte(s[i], &out, &pos)
            i +%= 1
        }
    }

    private static fun matchAt(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > hi || idx +% pat.count > s.count {
            return false
        }
        for j in 0..pat.count {
            if s[idx +% j] != pat[j] {
                return false
            }
        }
        true
    }

    private static fun hasSubstr(_ s: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || hi < lo || hi -% lo < pat.count {
            return false
        }
        let lim: usize = hi -% pat.count +% 1
        for i in lo..lim {
            if MdDocTest.matchAt(s, at: i, hi: hi, pat) {
                return true
            }
        }
        false
    }

    private static fun skipHorizWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && (s[i] == ' ' || s[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun findLineEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && s[i] != '\n' limit 16_384 {
            i +%= 1
        }
        i
    }

    private static fun trimRightWs(_ s: Span<u8>, lo: usize, hi0: usize) -> usize {
        var hi: usize = hi0
        while hi > lo && (s[hi -% 1] == ' ' || s[hi -% 1] == '\t' || s[hi -% 1] == '\r') limit 256 {
            hi -%= 1
        }
        hi
    }

    /// Classifies fence info line (`0=ignore`, `1=runnable`, `2=no-run/check`, `3=compile-fail/verify-fail`).
    pub static fun classifyInfo(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        if MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"ignore")
            || MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"skip")
            || MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"pseudo") {
            return 0
        }
        if MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"compile-fail")
            || MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"compile_fail")
            || MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"verify-fail")
            || MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"verify_fail") {
            return 3
        }
        if MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"no-run")
            || MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"no_run")
            || MdDocTest.hasSubstr(s, lo: lo, hi: hi, b"check") {
            return 2
        }
        1
    }

    /// Checks for inline `// al:verify-fail|compile-fail|no-run|ignore` pragma on the first line of `code`.
    pub static fun effectiveKind(_ code: Span<u8>, baseKind: u32) -> u32 {
        if baseKind != 1 {
            return baseKind
        }
        let le: usize = MdDocTest.findLineEnd(code, pos0: 0, hi: code.count)
        let ws: usize = MdDocTest.skipHorizWs(code, pos0: 0, hi: le)
        if !MdDocTest.matchAt(code, at: ws, hi: le, b"// al:") {
            return baseKind
        }
        MdDocTest.classifyInfo(code, lo: ws +% 6, hi: le)
    }

    /// Appends non-`test`/non-`main` declarations from `code` into `ctxBuf` for same-page tutorial continuity.
    pub static fun appendPageContext(_ code: Span<u8>, ctxBuf: inout Span<u8>, ctxPos: inout Span<usize>) {
        let ws: usize = MdDocTest.findFirstCodeLine(code)
        if !MdDocTest.startsTopDecl(code, at: ws) && !MdDocTest.matchAt(code, at: ws, hi: code.count, b"mod ")
            && !MdDocTest.matchAt(code, at: ws, hi: code.count, b"proven mod ") {
            return
        }
        if MdDocTest.hasSubstr(code, lo: 0, hi: code.count, b"fun main(")
            || MdDocTest.matchAt(code, at: ws, hi: code.count, b"test ")
            || MdDocTest.matchAt(code, at: ws, hi: code.count, b"suite ") {
            return
        }
        var p: usize = 0
        while p < code.count limit 16_384 {
            let le: usize = MdDocTest.findLineEnd(code, pos0: p, hi: code.count)
            let lws: usize = MdDocTest.skipHorizWs(code, pos0: p, hi: le)
            let isModLine: bool = MdDocTest.matchAt(code, at: lws, hi: le, b"mod ")
                || MdDocTest.matchAt(code, at: lws, hi: le, b"proven mod ")
                || MdDocTest.matchAt(code, at: lws, hi: le, b"sealed mod ")
            if !isModLine {
                MdDocTest.pushSlice(code, lo: p, hi: le, &ctxBuf, &ctxPos)
                MdDocTest.pushByte('\n', &ctxBuf, &ctxPos)
            }
            p = le < code.count ? (le +% 1) : code.count
        }
    }

    private static fun parseSnippetDirective(_ s: Span<u8>, lo: usize, hi: usize, outSpec: inout Span<u32>) -> bool {
        let p: usize = MdDocTest.skipHorizWs(s, pos0: lo, hi: hi)
        if !MdDocTest.matchAt(s, at: p, hi: hi, b"<!-- al:snippet ") {
            return false
        }
        let specLo: usize = MdDocTest.skipHorizWs(s, pos0: p +% 16, hi: hi)
        var specHi: usize = specLo
        while specHi < hi && s[specHi] != ' ' && s[specHi] != '\t' && s[specHi] != '-' && s[specHi] != '\r' limit 512 {
            specHi +%= 1
        }
        if specHi <= specLo {
            return false
        }
        outSpec[0] = specLo as u32
        outSpec[1] = (specHi -% specLo) as u32
        true
    }

    private static fun isAlFenceOpen(_ s: Span<u8>, p: usize, le: usize) -> bool {
        if !MdDocTest.matchAt(s, at: p, hi: le, b"```al") {
            return false
        }
        let a: usize = p +% 5
        a >= le || s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == ','
    }

    /// Scans Markdown `src` for fenced ```` ```al ```` blocks and optional preceding `<!-- al:snippet ... -->` directives.
    pub static fun scanMarkdown(
        _ src: Span<u8>,
        bOffs: inout Span<u32>, bLens: inout Span<u32>, bLines: inout Span<u32>,
        bKinds: inout Span<u32>, sOffs: inout Span<u32>, sLens: inout Span<u32>
    ) -> usize {
        var count: usize = 0
        var pos: usize = 0
        var lineNo: u32 = 1
        var inBlock = false
        var pendSpec = Span<u32>(stack: 2)
        while pos < src.count limit 131_072 {
            let le: usize = MdDocTest.findLineEnd(src, pos0: pos, hi: src.count)
            let p: usize = MdDocTest.skipHorizWs(src, pos0: pos, hi: le)
            if inBlock {
                if MdDocTest.matchAt(src, at: p, hi: le, b"```") {
                    if count > 0 {
                        let k: usize = count -% 1
                        bLens[k] = (pos >= (bOffs[k] as usize)) ? ((pos -% (bOffs[k] as usize)) as u32) : 0
                    }
                    inBlock = false
                }
            } else if MdDocTest.parseSnippetDirective(src, lo: pos, hi: le, &pendSpec) {
                // Pending snippet directive latched for the immediately following fence.
            } else if MdDocTest.isAlFenceOpen(src, p: p, le: le) && count < bOffs.count {
                bOffs[count] = (le < src.count ? (le +% 1) : le) as u32
                bLens[count] = 0
                bLines[count] = lineNo
                bKinds[count] = MdDocTest.classifyInfo(src, lo: p +% 5, hi: le)
                sOffs[count] = pendSpec[0]
                sLens[count] = pendSpec[1]
                pendSpec[0] = 0
                pendSpec[1] = 0
                count +%= 1
                inBlock = true
            } else if p < le {
                pendSpec[0] = 0
                pendSpec[1] = 0
            }
            pos = le < src.count ? (le +% 1) : src.count
            lineNo +%= 1
        }
        count
    }

    private static fun findCloseCodeTag(_ s: Span<u8>, from: usize, hi: usize) -> usize {
        var i: usize = from
        while i +% 7 <= hi limit 262_144 {
            if MdDocTest.matchAt(s, at: i, hi: hi, b"</code>") {
                return i
            }
            i +%= 1
        }
        hi
    }

    /// Scans rendered HTML `src` for `<code class="lang-al...">...</code>` blocks.
    pub static fun scanHtml(
        _ src: Span<u8>,
        bOffs: inout Span<u32>, bLens: inout Span<u32>, bLines: inout Span<u32>, bKinds: inout Span<u32>
    ) -> usize {
        var count: usize = 0
        var i: usize = 0
        var lineNo: u32 = 1
        while i < src.count && count < bOffs.count limit 524_288 {
            if src[i] == '\n' {
                lineNo +%= 1
                i +%= 1
                continue
            }
            if src[i] == '<' && MdDocTest.matchAt(src, at: i, hi: src.count, b"<code class=\"lang-al") {
                var gt: usize = i +% 20
                while gt < src.count && src[gt] != '>' limit 128 {
                    gt +%= 1
                }
                if gt < src.count {
                    let bodyLo: usize = gt +% 1
                    let bodyHi: usize = MdDocTest.findCloseCodeTag(src, from: bodyLo, hi: src.count)
                    bOffs[count] = bodyLo as u32
                    bLens[count] = (bodyHi -% bodyLo) as u32
                    bLines[count] = lineNo
                    bKinds[count] = MdDocTest.classifyInfo(src, lo: i +% 20, hi: gt)
                    count +%= 1
                    i = bodyHi +% 7
                    continue
                }
            }
            i +%= 1
        }
        count
    }

    private static fun decodeHtmlEntity(_ s: Span<u8>, at i: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        if MdDocTest.matchAt(s, at: i, hi: hi, b"&lt;") {
            MdDocTest.pushByte('<', &out, &pos)
            return i +% 4
        }
        if MdDocTest.matchAt(s, at: i, hi: hi, b"&gt;") {
            MdDocTest.pushByte('>', &out, &pos)
            return i +% 4
        }
        if MdDocTest.matchAt(s, at: i, hi: hi, b"&amp;") {
            MdDocTest.pushByte('&', &out, &pos)
            return i +% 5
        }
        if MdDocTest.matchAt(s, at: i, hi: hi, b"&quot;") {
            MdDocTest.pushByte('"', &out, &pos)
            return i +% 6
        }
        if MdDocTest.matchAt(s, at: i, hi: hi, b"&#39;") || MdDocTest.matchAt(s, at: i, hi: hi, b"&#x27;") {
            MdDocTest.pushByte('\'', &out, &pos)
            return MdDocTest.matchAt(s, at: i, hi: hi, b"&#39;") ? (i +% 5) : (i +% 6)
        }
        MdDocTest.pushByte('&', &out, &pos)
        i +% 1
    }

    /// Strips syntax-highlighting `<span ...>` tags and decodes HTML entities from `src[lo..hi]`.
    pub static fun decodeHtmlCode(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi && i < src.count limit 262_144 {
            if src[i] == '<' {
                while i < hi && src[i] != '>' limit 256 {
                    i +%= 1
                }
                if i < hi {
                    i +%= 1
                }
            } else if src[i] == '&' {
                i = MdDocTest.decodeHtmlEntity(src, at: i, hi: hi, &out, &pos)
            } else {
                MdDocTest.pushByte(src[i], &out, &pos)
                i +%= 1
            }
        }
    }

    private static fun isRegionLine(_ s: Span<u8>, lo: usize, hi: usize, _ tag: Span<u8>, _ name: Span<u8>) -> bool {
        let p: usize = MdDocTest.skipHorizWs(s, pos0: lo, hi: hi)
        if !MdDocTest.matchAt(s, at: p, hi: hi, tag) {
            return false
        }
        if name.count == 0 {
            return true
        }
        let ns: usize = MdDocTest.skipHorizWs(s, pos0: p +% tag.count, hi: hi)
        let ne: usize = MdDocTest.trimRightWs(s, lo: ns, hi0: hi)
        ne -% ns == name.count && MdDocTest.matchAt(s, at: ns, hi: ne, name)
    }

    private static fun computeMinIndent(_ s: Span<u8>, lo: usize, hi: usize) -> usize {
        var minInd: usize = 64
        var pos: usize = lo
        while pos < hi limit 16_384 {
            let le: usize = MdDocTest.findLineEnd(s, pos0: pos, hi: hi)
            let p: usize = MdDocTest.skipHorizWs(s, pos0: pos, hi: le)
            if p < le && !MdDocTest.isRegionLine(s, lo: pos, hi: le, b"// al:region", b"")
                && !MdDocTest.isRegionLine(s, lo: pos, hi: le, b"// al:endregion", b"") {
                let ind: usize = p -% pos
                if ind < minInd {
                    minInd = ind
                }
            }
            pos = le < hi ? (le +% 1) : hi
        }
        minInd == 64 ? 0 : minInd
    }

    private static fun emitDedentedRange(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let dedent: usize = MdDocTest.computeMinIndent(s, lo: lo, hi: hi)
        var p: usize = lo
        while p < hi limit 16_384 {
            let le: usize = MdDocTest.findLineEnd(s, pos0: p, hi: hi)
            let isMarker: bool = MdDocTest.isRegionLine(s, lo: p, hi: le, b"// al:region", b"")
                || MdDocTest.isRegionLine(s, lo: p, hi: le, b"// al:endregion", b"")
            if !isMarker {
                let ws: usize = MdDocTest.skipHorizWs(s, pos0: p, hi: le)
                let start: usize = ws < le ? (p +% dedent <= ws ? (p +% dedent) : ws) : le
                MdDocTest.pushSlice(s, lo: start, hi: le, &out, &pos)
                MdDocTest.pushByte('\n', &out, &pos)
            }
            p = le < hi ? (le +% 1) : hi
        }
    }

    /// Extracts full file (when `region.count == 0`) or `// al:region <region>` .. `// al:endregion <region>` slice.
    pub static fun extractRegion(_ alSrc: Span<u8>, _ region: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        if region.count == 0 {
            MdDocTest.emitDedentedRange(alSrc, lo: 0, hi: alSrc.count, &out, &pos)
            return true
        }
        var p: usize = 0
        var rLo: usize = 0
        var foundLo = false
        while p < alSrc.count limit 65_536 {
            let le: usize = MdDocTest.findLineEnd(alSrc, pos0: p, hi: alSrc.count)
            let nextP: usize = le < alSrc.count ? (le +% 1) : alSrc.count
            if !foundLo && MdDocTest.isRegionLine(alSrc, lo: p, hi: le, b"// al:region ", region) {
                rLo = nextP
                foundLo = true
            } else if foundLo && MdDocTest.isRegionLine(alSrc, lo: p, hi: le, b"// al:endregion", b"") {
                MdDocTest.emitDedentedRange(alSrc, lo: rLo, hi: p, &out, &pos)
                return true
            }
            p = nextP
        }
        false
    }

    /// Returns `true` iff two slices contain byte-identical code (ignoring trailing newlines).
    pub static fun codeEquals(_ a: Span<u8>, _ b: Span<u8>) -> bool {
        var al: usize = a.count
        var bl: usize = b.count
        while al > 0 && (a[al -% 1] == '\n' || a[al -% 1] == '\r') limit 16 {
            al -%= 1
        }
        while bl > 0 && (b[bl -% 1] == '\n' || b[bl -% 1] == '\r') limit 16 {
            bl -%= 1
        }
        if al != bl {
            return false
        }
        for i in 0..al {
            if a[i] != b[i] {
                return false
            }
        }
        true
    }

    private static fun findFirstCodeLine(_ code: Span<u8>) -> usize {
        var p: usize = 0
        while p < code.count limit 4096 {
            let le: usize = MdDocTest.findLineEnd(code, pos0: p, hi: code.count)
            let ws: usize = MdDocTest.skipHorizWs(code, pos0: p, hi: le)
            if ws < le && !MdDocTest.matchAt(code, at: ws, hi: le, b"//") {
                return ws
            }
            p = le < code.count ? (le +% 1) : code.count
        }
        code.count
    }

    private static fun startsTypeOrTestDecl(_ code: Span<u8>, at ws: usize, hi: usize) -> bool {
        MdDocTest.matchAt(code, at: ws, hi: hi, b"struct ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"enum ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"protocol ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"actor ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"test ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"suite ")
    }

    private static fun startsModOrExtDecl(_ code: Span<u8>, at ws: usize, hi: usize) -> bool {
        MdDocTest.matchAt(code, at: ws, hi: hi, b"use ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"extend ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"macro ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"native ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"linear ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"local ")
    }

    private static fun startsTopDecl(_ code: Span<u8>, at ws: usize) -> bool {
        let hi: usize = code.count
        MdDocTest.matchAt(code, at: ws, hi: hi, b"pub ")
            || MdDocTest.matchAt(code, at: ws, hi: hi, b"fun ")
            || MdDocTest.startsTypeOrTestDecl(code, at: ws, hi: hi)
            || MdDocTest.startsModOrExtDecl(code, at: ws, hi: hi)
            || (ws < hi && code[ws] == '@')
    }

    /// Wraps `code` into a self-contained `.al` module in `out`; returns action (`1=test`, `2=run`, `3=verify`).
    pub static fun wrapSnippetAsAl(_ code: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        let ws: usize = MdDocTest.findFirstCodeLine(code)
        let hasMod: bool = MdDocTest.matchAt(code, at: ws, hi: code.count, b"mod ")
            || MdDocTest.matchAt(code, at: ws, hi: code.count, b"proven mod ")
            || MdDocTest.matchAt(code, at: ws, hi: code.count, b"sealed mod ")
        if hasMod {
            MdDocTest.pushBytes(code, &out, &pos)
            MdDocTest.pushByte('\n', &out, &pos)
        } else if MdDocTest.startsTopDecl(code, at: ws) {
            MdDocTest.pushBytes(b"mod al_doc_snip\n", &out, &pos)
            MdDocTest.pushBytes(code, &out, &pos)
            MdDocTest.pushByte('\n', &out, &pos)
        } else {
            MdDocTest.pushBytes(b"mod al_doc_snip\ntest \"doc_snippet\" {\n", &out, &pos)
            MdDocTest.pushBytes(code, &out, &pos)
            MdDocTest.pushBytes(b"\n    expect(true)\n}\n", &out, &pos)
            return 1
        }
        if MdDocTest.hasSubstr(code, lo: 0, hi: code.count, b"test \"")
            || MdDocTest.hasSubstr(code, lo: 0, hi: code.count, b"suite \"") {
            return 1
        }
        MdDocTest.hasSubstr(code, lo: 0, hi: code.count, b"fun main(") ? 2 : 3
    }
}

test "MdDocTest scans Markdown directives, HTML lang-al blocks, regions, and auto-wraps snippets" {
    let md: Span<u8> = b"# Doc\n<!-- al:snippet demo.al#hello -->\n```al\nlet x: i32 = 1\n```\n```al verify-fail\nlet bad: i32 = 2\n```\n```al ignore\npseudo\n```\n"
    var bOffs = Span<u32>(stack: 8)
    var bLens = Span<u32>(stack: 8)
    var bLines = Span<u32>(stack: 8)
    var bKinds = Span<u32>(stack: 8)
    var sOffs = Span<u32>(stack: 8)
    var sLens = Span<u32>(stack: 8)
    let n: usize = MdDocTest.scanMarkdown(md, &bOffs, &bLens, &bLines, &bKinds, &sOffs, &sLens)
    expect(n == 3)
    expect(bKinds[0] == 1 && bKinds[1] == 3 && bKinds[2] == 0)
    expect(bLines[0] == 3 && sLens[0] == 13)

    let htmlDoc: Span<u8> = b"<pre><code class=\"lang-al\"><span class=\"k\">let</span> x: i32 = 1 &lt; 2 ? 3 : 4</code></pre>"
    let hn: usize = MdDocTest.scanHtml(htmlDoc, &bOffs, &bLens, &bLines, &bKinds)
    expect(hn == 1 && bKinds[0] == 1)
    var dec = Span<u8>(stack: 256)
    var dpos = Span<usize>(stack: 1)
    MdDocTest.decodeHtmlCode(htmlDoc, lo: bOffs[0] as usize, hi: (bOffs[0] as usize) +% (bLens[0] as usize), &dec, &dpos)
    expect(MdDocTest.codeEquals(dec[0..dpos[0]], b"let x: i32 = 1 < 2 ? 3 : 4"))

    let alSrc: Span<u8> = b"mod demo\n// al:region hello\n    let a: i32 = 42\n    let b: i32 = a\n// al:endregion hello\n"
    var regOut = Span<u8>(stack: 256)
    var rpos = Span<usize>(stack: 1)
    expect(MdDocTest.extractRegion(alSrc, b"hello", &regOut, &rpos))
    expect(MdDocTest.codeEquals(regOut[0..rpos[0]], b"let a: i32 = 42\nlet b: i32 = a"))

    var wrapOut = Span<u8>(stack: 512)
    var wpos = Span<usize>(stack: 1)
    let act: u32 = MdDocTest.wrapSnippetAsAl(regOut[0..rpos[0]], &wrapOut, &wpos)
    expect(act == 1 && wpos[0] > 40)
}
