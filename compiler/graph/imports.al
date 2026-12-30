/// `al` Zero-Allocation `use`-Import Discovery Scanner.
///
/// Scans top-level `use a.b.c` declarations directly from raw `.al` source bytes in a single
/// zero-lex pass (skipping `//` comments, `"..."` strings, and nested `{...}` blocks) and writes
/// newline-delimited relative `.al` file paths (`al.std.x` -> `std/x.al`, `a.b.c` -> `a/b/c.al`)
/// into `out[0..cur[0])` without heap allocation or redundant tokenization.
proven mod compiler.graph.imports

use compiler.emit.c11_buf

/// `al` top-level `use`-import extractor feeding `SelfHostGraph.kahn_topo_sort`.
pub struct ImportScanner {
    private static fun isIdentByte(_ b: u8) -> bool {
        (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57) || b == 95
    }

    private static fun isSpace(_ b: u8) -> bool {
        b == 32 || b == 9 || b == 13
    }

    private static fun skipLine(_ src: Span<u8>, from pos: usize) -> usize {
        var i: usize = pos
        let n: usize = src.count
        while i < n limit 262_144 {
            let b: u8 = src[i]
            i +%= 1
            if b == 10 {
                break
            }
        }
        i
    }

    private static fun skipChar(_ src: Span<u8>, from pos: usize) -> usize {
        let n: usize = src.count
        if pos +% 3 < n && src[pos +% 1] == 92 && src[pos +% 3] == 39 {
            return pos +% 4
        }
        if pos +% 2 < n && src[pos +% 2] == 39 {
            return pos +% 3
        }
        pos +% 1
    }

    private static fun skipString(_ src: Span<u8>, from pos: usize) -> usize {
        var i: usize = pos +% 1
        let n: usize = src.count
        while i < n limit 262_144 {
            let b: u8 = src[i]
            if b == 92 && i +% 1 < n {
                i +%= 2
            } else {
                i +%= 1
                if b == 34 {
                    break
                }
            }
        }
        i
    }

    private static fun readIdentEnd(_ src: Span<u8>, from pos: usize) -> usize {
        var i: usize = pos
        let n: usize = src.count
        while i < n && ImportScanner.isIdentByte(src[i]) limit 1024 {
            i = i +% 1
        }
        i
    }

    private static fun skipSpacesAndAlPrefix(_ src: Span<u8>, from pos: usize) -> usize {
        var i: usize = pos
        let n: usize = src.count
        while i < n && ImportScanner.isSpace(src[i]) limit 512 {
            i = i +% 1
        }
        if i +% 2 < n && src[i] == 97 && src[i +% 1] == 108 && src[i +% 2] == 46 {
            return i +% 3
        }
        i
    }

    private static fun parseUsePath(_ src: Span<u8>, start: usize, out: inout Span<u8>, cur: inout Span<u32>) -> usize {
        var i: usize = ImportScanner.skipSpacesAndAlPrefix(src, from: start)
        let n: usize = src.count
        var emitted: u32 = 0
        for _seg in 0..64 {
            let segEnd: usize = ImportScanner.readIdentEnd(src, from: i)
            if segEnd == i {
                break
            }
            if emitted > 0 {
                C11Buf.putB(&out, &cur, 47)
            }
            C11Buf.putSlice(src, off: i, len: segEnd -% i, &out, &cur)
            emitted +%= 1
            i = segEnd
            if i >= n || src[i] != 46 {
                break
            }
            i +%= 1
        }
        if emitted > 0 {
            C11Buf.putW(&out, &cur, 0x0A6C612E, len: 4)
        }
        i
    }

    private static fun isUseKeywordAt(_ src: Span<u8>, at i: usize) -> bool {
        let n: usize = src.count
        i +% 3 < n && src[i] == 117 && src[i +% 1] == 115 && src[i +% 2] == 101 && ImportScanner.isSpace(src[i +% 3])
    }

    private static fun usePathStartAt(_ src: Span<u8>, at i: usize) -> usize {
        if ImportScanner.isUseKeywordAt(src, at: i) { return i +% 4 }
        let n: usize = src.count
        if i +% 3 < n && src[i] == 112 && src[i +% 1] == 117 && src[i +% 2] == 98 && ImportScanner.isSpace(src[i +% 3]) {
            var j: usize = i +% 4
            while j < n && ImportScanner.isSpace(src[j]) limit 64 { j +%= 1 }
            if ImportScanner.isUseKeywordAt(src, at: j) { return j +% 4 }
        }
        0
    }

    private static fun trySkipTrivia(_ src: Span<u8>, i: usize, atLine: inout Span<u8>) -> usize {
        let n: usize = src.count
        let b: u8 = src[i]
        if b == 47 && i +% 1 < n && src[i +% 1] == 47 {
            atLine[0] = 1
            return ImportScanner.skipLine(src, from: i +% 2)
        }
        if b == 39 {
            atLine[0] = 0
            return ImportScanner.skipChar(src, from: i)
        }
        if b == 34 {
            atLine[0] = 0
            return ImportScanner.skipString(src, from: i)
        }
        0
    }

    private static fun tryParseTopUse(_ src: Span<u8>, i: usize, depth: u32, atLine: u8, out: inout Span<u8>, cur: inout Span<u32>, cnt: inout Span<u32>) -> usize {
        if depth != 0 || atLine == 0 { return 0 }
        let pathStart: usize = ImportScanner.usePathStartAt(src, at: i)
        if pathStart == 0 { return 0 }
        let before: u32 = cur[0]
        let nextI: usize = ImportScanner.parseUsePath(src, start: pathStart, &out, &cur)
        if cur[0] > before { cnt[0] = cnt[0] +% 1 }
        nextI
    }

    private static fun stepByte(_ src: Span<u8>, i: usize, depth: inout Span<u32>, atLine: inout Span<u8>, out: inout Span<u8>, cur: inout Span<u32>, cnt: inout Span<u32>) -> usize {
        let nextT: usize = ImportScanner.trySkipTrivia(src, i: i, &atLine)
        if nextT != 0 {
            return nextT
        }
        let b: u8 = src[i]
        if b == 123 {
            depth[0] +%= 1
            atLine[0] = 0
            return i +% 1
        }
        if b == 125 {
            if depth[0] > 0 {
                depth[0] = depth[0] -% 1
            }
            atLine[0] = 0
            return i +% 1
        }
        if b == 10 {
            atLine[0] = 1
            return i +% 1
        }
        if atLine[0] != 0 && ImportScanner.isSpace(b) {
            return i +% 1
        }
        let nextU: usize = ImportScanner.tryParseTopUse(src, i: i, depth: depth[0], atLine: atLine[0], &out, &cur, &cnt)
        atLine[0] = 0
        nextU != 0 ? nextU : (i +% 1)
    }

    /// Scans `src` directly (ZERO lexing) for top-level `use` imports and writes `\n`-terminated `.al` paths into `out`.
    /// Returns the number of extracted imports.
    pub static fun extractImports(
        _ src: Span<u8>, toks: inout Span<u64>, scratch: inout Span<u8>,
        out: inout Span<u8>, cur: inout Span<u32>
    ) -> u32 {
        let _t: usize = toks.count
        let _s: usize = scratch.count
        if cur.count == 0 {
            return 0
        }
        cur[0] = 0
        var depth = Span<u32>(stack: 1)
        var cnt = Span<u32>(stack: 1)
        var atLine = Span<u8>(stack: 1)
        atLine[0] = 1
        var i: usize = 0
        let n: usize = src.count
        while i < n limit 4_194_304 {
            i = ImportScanner.stepByte(src, i: i, &depth, &atLine, &out, &cur, &cnt)
        }
        cnt[0]
    }
}

test "ImportScanner extracts top-level use paths and ignores commented or brace-nested use" {
    let src: Span<u8> = "mod demo\n// use ignored.mod\nuse al.std.core.ops\nuse compiler.abi.wire\npub fun f() {\n    use nested.nope\n}\n"
    var toks = Span<u64>(stack: 4)
    var scratch = Span<u8>(stack: 4)
    var out = Span<u8>(stack: 256)
    var cur = Span<u32>(stack: 1)
    let n: u32 = ImportScanner.extractImports(src, &toks, &scratch, &out, &cur)
    expect(n == 2 && cur[0] > 0)
}
