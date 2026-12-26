/// Pure Runnable `///` Fenced Doc-Test Extractor (`proven mod`).
///
/// Extracts fenced ```` ```al ```` blocks from `///` doc comments during `al test --doc`:
/// - ```` ```al ```` -> appended as `test "__al_doctest_N" { ... }` (compiled, verified, executed)
/// - ```` ```al no-run ```` -> appended as `private fun __al_doctest_norun_N() { ... }` (type-checked only)
/// - ```` ```al ignore ```` / `skip` -> skipped cleanly
/// Zero overhead when a file contains no `///` fenced blocks.
proven mod compiler.emit.doctest_extract

/// Stateless `///` fenced doc-test extractor.
pub struct DocTestExtract {
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..s.count {
            DocTestExtract.pushByte(s[i], &out, &pos)
        }
    }

    private static fun pushUsize(_ n0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if n0 == 0 {
            DocTestExtract.pushByte('0', &out, &pos)
            return
        }
        var digits = Span<u8>(stack: 12)
        var dn: usize = 0
        var nc: usize = n0
        while nc > 0 && dn < 12 limit 12 {
            digits[dn] = ('0' as u8) +% ((nc % 10) as u8)
            nc = nc / 10
            dn +%= 1
        }
        for k in 0..dn {
            DocTestExtract.pushByte(digits[dn -% 1 -% k], &out, &pos)
        }
    }

    private static fun matchAt(_ src: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > hi {
            return false
        }
        for j in 0..pat.count {
            if src[idx +% j] != pat[j] {
                return false
            }
        }
        true
    }

    private static fun hasSubstrInRange(_ src: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || hi < lo || hi -% lo < pat.count {
            return false
        }
        let lim: usize = hi -% pat.count +% 1
        for i in lo..lim {
            if DocTestExtract.matchAt(src, at: i, hi: hi, pat) {
                return true
            }
        }
        false
    }

    private static fun skipHorizWs(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && (src[i] == ' ' || src[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun findLineEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && src[i] != '\n' limit 4096 {
            i +%= 1
        }
        i
    }

    /// Returns offset past `///` (and one optional space) if line `lo..hi` is a doc comment, else `hi +% 1`.
    private static fun stripDocPrefix(_ src: Span<u8>, lo: usize, hi: usize) -> usize {
        let p: usize = DocTestExtract.skipHorizWs(src, pos0: lo, hi: hi)
        if !DocTestExtract.matchAt(src, at: p, hi: hi, b"///") {
            return hi +% 1
        }
        let after: usize = p +% 3
        (after < hi && src[after] == ' ') ? (after +% 1) : after
    }

    private static fun isTripleBacktick(_ src: Span<u8>, pos: usize, hi: usize) -> bool {
        pos +% 3 <= hi && src[pos] == 96 && src[pos +% 1] == 96 && src[pos +% 2] == 96
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains triple-backtick `al` fence.
    pub static fun containsDocTest(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 8 || off > src.count || len > src.count -% off {
            return false
        }
        let hi: usize = off +% len
        let lim: usize = hi -% 4
        for i in off..lim {
            if src[i] == 96 && src[i +% 1] == 96 && src[i +% 2] == 96 && src[i +% 3] == 'a' && src[i +% 4] == 'l' {
                return true
            }
        }
        false
    }

    private static fun classifyFence(_ src: Span<u8>, infoLo: usize, lineEnd: usize) -> u32 {
        if DocTestExtract.hasSubstrInRange(src, lo: infoLo, hi: lineEnd, b"ignore")
            || DocTestExtract.hasSubstrInRange(src, lo: infoLo, hi: lineEnd, b"skip") {
            return 0
        }
        if DocTestExtract.hasSubstrInRange(src, lo: infoLo, hi: lineEnd, b"no-run")
            || DocTestExtract.hasSubstrInRange(src, lo: infoLo, hi: lineEnd, b"no_run") {
            return 2
        }
        1
    }

    private static fun emitDocBlockHeader(kind: u32, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if kind == 2 {
            DocTestExtract.pushBytes(b"\nprivate fun __al_doctest_norun_", &out, &pos)
            DocTestExtract.pushUsize(idx, &out, &pos)
            DocTestExtract.pushBytes(b"() {\n", &out, &pos)
            return
        }
        DocTestExtract.pushBytes(b"\ntest \"__al_doctest_", &out, &pos)
        DocTestExtract.pushUsize(idx, &out, &pos)
        DocTestExtract.pushBytes(b"\" {\n", &out, &pos)
    }

    private static fun processDocLine(
        _ src: Span<u8>, dOff: usize, lineEnd: usize,
        inBlock: inout Span<u32>, count: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let trimOff: usize = DocTestExtract.skipHorizWs(src, pos0: dOff, hi: lineEnd)
        if inBlock[0] == 0 {
            if DocTestExtract.isTripleBacktick(src, pos: trimOff, hi: lineEnd)
                && trimOff +% 5 <= lineEnd && src[trimOff +% 3] == 'a' && src[trimOff +% 4] == 'l' {
                let kind: u32 = DocTestExtract.classifyFence(src, infoLo: trimOff +% 5, lineEnd: lineEnd)
                if kind != 0 {
                    DocTestExtract.emitDocBlockHeader(kind: kind, idx: count[0], &out, &pos)
                    count[0] +%= 1
                    inBlock[0] = kind
                }
            }
            return
        }
        if DocTestExtract.isTripleBacktick(src, pos: trimOff, hi: lineEnd) {
            DocTestExtract.pushBytes(b"}\n", &out, &pos)
            inBlock[0] = 0
            return
        }
        DocTestExtract.pushBytes(b"    ", &out, &pos)
        for k in dOff..lineEnd {
            DocTestExtract.pushByte(src[k], &out, &pos)
        }
        DocTestExtract.pushByte('\n', &out, &pos)
    }

    /// Extracts all `///` fenced ```` ```al ```` doc tests in `src` into `out[pos[0]...]`.
    pub static fun extractModule(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        if !DocTestExtract.containsDocTest(src, off: 0, len: src.count) {
            return 0
        }
        var count = Span<usize>(stack: 1)
        var inBlock = Span<u32>(stack: 1)
        var i: usize = 0
        while i < src.count limit 65_536 {
            let lineEnd: usize = DocTestExtract.findLineEnd(src, pos0: i, hi: src.count)
            let dOff: usize = DocTestExtract.stripDocPrefix(src, lo: i, hi: lineEnd)
            if dOff > lineEnd {
                if inBlock[0] != 0 {
                    DocTestExtract.pushBytes(b"}\n", &out, &pos)
                    inBlock[0] = 0
                }
            } else {
                DocTestExtract.processDocLine(src, dOff: dOff, lineEnd: lineEnd, &inBlock, &count, &out, &pos)
            }
            i = lineEnd < src.count ? (lineEnd +% 1) : src.count
        }
        if inBlock[0] != 0 {
            DocTestExtract.pushBytes(b"}\n", &out, &pos)
        }
        count[0]
    }
}

test "DocTestExtract extracts runnable and no-run fenced doc tests cleanly" {
    let src: Span<u8> = b"mod m\n/// Example:\n/// ```al\n/// expect(2 +% 2 == 4)\n/// ```\n/// ```al no-run\n/// let x: i64 = 1\n/// ```\npub fun ok() -> i64 { 1 }\n"
    expect(DocTestExtract.containsDocTest(src, off: 0, len: src.count))
    var out = Span<u8>(stack: 1024)
    var pos = Span<usize>(stack: 1)
    pos[0] = 0
    let n: usize = DocTestExtract.extractModule(src, &out, &pos)
    expect(n == 2 && pos[0] > 60)
}
