/// Zero-allocation, `proven` syntax-highlight tokenizer backed by `al`'s real `lexTokenize` (`t831`).
///
/// Emits sorted, non-overlapping 8-byte spans `[offset: u32 LE][len: u24 LE | classId: u8]` into caller memory:
/// - `1` = `tok-kw` (hard & contextual keywords, `spec`/`requires`/`ensures`/`true`/`false`/`nil`/`self`)
/// - `2` = `tok-type` (primitive scalar types & `PascalCase` types)
/// - `3` = `tok-fn` (function declarations & call targets)
/// - `4` = `tok-prop` (member/enum-case accesses `.name` & keypaths `\.field`)
/// - `5` = `tok-string` (string, raw string, byte-string, and char literals; splits `\(...)` interpolation)
/// - `6` = `tok-num` (integer & floating-point literals)
/// - `7` = `tok-attr` (`@attribute` & `#macro` directives)
/// - `8` = `tok-comment` (`//`, `///`, and nested `/* ... */` comments)
proven mod al_playground_hl

use compiler.lexer.lexer
use compiler.lexer.scanners
use compiler.lexer.token

/// Real-lexer syntax-highlight span encoder for the browser WASM playground.
pub struct PlaygroundHighlight {
    private static fun writeSpan(off: usize, len: usize, cls: u8, out: inout Span<u8>, pos: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        let p: usize = pos[0]
        if len == 0 || cls == 0 || p > out.count || out.count - p < 8 { return }
        let o = off as u32
        let clamped: u32 = len > 0xFFFFFF ? 0xFFFFFF : (len as u32)
        let w1: u32 = (clamped << 8) | (cls as u32)
        out[p] = (o & 0xFF) as u8
        out[p + 1] = ((o >> 8) & 0xFF) as u8
        out[p + 2] = ((o >> 16) & 0xFF) as u8
        out[p + 3] = ((o >> 24) & 0xFF) as u8
        out[p + 4] = (w1 & 0xFF) as u8
        out[p + 5] = ((w1 >> 8) & 0xFF) as u8
        out[p + 6] = ((w1 >> 16) & 0xFF) as u8
        out[p + 7] = ((w1 >> 24) & 0xFF) as u8
        pos[0] = p +% 8
    }

    private static fun sliceEq(_ src: Span<u8>, off: usize, _ table: Span<u8>, tOff: usize, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= src.count && len <= src.count - off
        requires tOff <= table.count && len <= table.count - tOff
    } {
        var k: usize = 0
        while k < len invariant k <= len limit len - k {
            if src[off + k] != table[tOff + k] { return false }
            k += 1
        }
        true
    }

    private static fun inWordList(_ src: Span<u8>, off: usize, len: usize, _ table: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= src.count && len <= src.count - off
    } {
        if len == 0 || len > 32 { return false }
        let n: usize = table.count
        var i: usize = 0
        while i < n invariant i <= n limit n - i {
            if table[i] == '|' {
                i += 1
                continue
            }
            let start: usize = i
            while i < n && table[i] != '|' invariant i >= start && i <= n limit n - i {
                i += 1
            }
            if i - start == len && PlaygroundHighlight.sliceEq(src, off: off, table, tOff: start, len: len) {
                return true
            }
        }
        false
    }

    private static fun isContextualKw(_ src: Span<u8>, off: usize, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= src.count && len <= src.count - off
    } {
        let decls: Span<u8> = b"|proven|private|internal|static|mutating|consuming|borrowing|inout|linear|actor|protocol|trait|extension|where|"
        let flow: Span<u8> = b"|while|guard|break|continue|try|catch|throw|throws|extern|target|import|async|await|unsafe|self|Self|nil|"
        let specs: Span<u8> = b"|spec|requires|ensures|invariant|effects|limit|result|test|suite|no_alloc|no_recursion|pure|io|"
        PlaygroundHighlight.inWordList(src, off: off, len: len, decls)
            || PlaygroundHighlight.inWordList(src, off: off, len: len, flow)
            || PlaygroundHighlight.inWordList(src, off: off, len: len, specs)
    }

    private static fun isPrimitiveType(_ src: Span<u8>, off: usize, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires off <= src.count && len <= src.count - off
    } {
        let tbl: Span<u8> = b"|i8|i16|i32|i64|u8|u16|u32|u64|usize|isize|f32|f64|bool|void|never|Str|"
        PlaygroundHighlight.inWordList(src, off: off, len: len, tbl)
    }

    private static fun classifyIdent(
        _ src: Span<u8>, off: usize, len: usize, prevKind: u8, nextKind: u8
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires off <= src.count && len <= src.count - off
    } {
        if prevKind != 42 && PlaygroundHighlight.isContextualKw(src, off: off, len: len) { return 1 }
        if PlaygroundHighlight.isPrimitiveType(src, off: off, len: len) { return 2 }
        if len > 0 && isUpper(src[off]) { return 2 }
        if prevKind == 4 || nextKind == 35 { return 3 }
        if prevKind == 42 { return 4 }
        0
    }

    private static fun classifyKind(
        _ src: Span<u8>, kind: u8, off: usize, len: usize, prevKind: u8, nextKind: u8
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires off <= src.count && len <= src.count - off
    } {
        if kind >= 1 && kind <= 24 { return 1 }
        if kind == 26 || kind == 27 { return 6 }
        if kind == 28 || kind == 29 || kind == 30 { return 5 }
        if kind == 31 { return 4 }
        if kind == 32 { return 7 }
        if kind == 25 {
            return PlaygroundHighlight.classifyIdent(src, off: off, len: len, prevKind: prevKind, nextKind: nextKind)
        }
        0
    }

    private static fun emitGapComments(
        _ src: Span<u8>, from start: usize, to limitEnd: usize, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires start <= limitEnd && limitEnd <= src.count && src.count <= 1_000_000_000 && pos.count >= 1
    } {
        var j: usize = start
        var nl = Span<u8>(stack: 2)
        while j + 1 < limitEnd invariant j >= start && j <= limitEnd limit limitEnd - j {
            if src[j] == 0x2F && src[j + 1] == 0x2F {
                let rawEnd: usize = skipLineComment(src, from: j)
                let end: usize = rawEnd > limitEnd ? limitEnd : rawEnd
                PlaygroundHighlight.writeSpan(off: j, len: end - j, cls: 8, &out, &pos)
                j = end
            } else if src[j] == 0x2F && src[j + 1] == 0x2A {
                let rawEnd: usize = skipBlockComment(src, from: j, &nl)
                let end: usize = rawEnd > limitEnd ? limitEnd : rawEnd
                PlaygroundHighlight.writeSpan(off: j, len: end - j, cls: 8, &out, &pos)
                j = end
            } else {
                j += 1
            }
        }
    }

    private static fun findCloseParen(_ src: Span<u8>, from start: usize, limitEnd: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start <= limitEnd && limitEnd <= src.count
        ensures result == 0 || (result >= start && result < limitEnd)
    } {
        var i: usize = start
        var depth: usize = 1
        while i < limitEnd invariant i >= start && i <= limitEnd limit limitEnd - i {
            let b: u8 = src[i]
            if b == 0x28 {
                depth +%= 1
            } else if b == 0x29 {
                depth -%= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        0
    }

    private static fun emitInterpTokens(
        _ src: Span<u8>, from start: usize, to end: usize, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires start <= end && end <= src.count && src.count <= 1_000_000_000 && pos.count >= 1
    } {
        if start >= end { return }
        let sub: Span<u8> = src[start..end]
        var toks = Span<u64>(stack: 64)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(sub, &toks, &scr)
        var prevKind: u8 = 0
        var i: usize = 0
        while i < tn invariant i <= tn limit tn - i {
            let tok: u64 = toks[i]
            let kind = ((tok >> 56) & 0xFF) as u8
            if kind == 0 { break }
            let tOff = (tok & 0xFFFFFFFF) as usize
            let tLen = ((tok >> 32) & 0xFFFFF) as usize
            let nextKind: u8 = i + 1 < tn ? (((toks[i + 1] >> 56) & 0xFF) as u8) : 0
            if tOff <= sub.count && tLen <= sub.count - tOff {
                let cls: u8 = PlaygroundHighlight.classifyKind(
                    sub, kind: kind, off: tOff, len: tLen, prevKind: prevKind, nextKind: nextKind
                )
                PlaygroundHighlight.writeSpan(off: start + tOff, len: tLen, cls: cls, &out, &pos)
            }
            prevKind = kind
            i += 1
        }
    }

    private static fun emitStringSpan(
        _ src: Span<u8>, off: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires off <= src.count && len <= src.count - off && src.count <= 1_000_000_000 && pos.count >= 1
    } {
        if len < 2 || src[off] != 0x22 {
            PlaygroundHighlight.writeSpan(off: off, len: len, cls: 5, &out, &pos)
            return
        }
        let end: usize = off + len
        var seg: usize = off
        var i: usize = off + 1
        while i + 1 < end invariant i >= off + 1 && i <= end && seg <= end limit end - i {
            if src[i] == 0x5C && src[i + 1] == 0x28 {
                let closeIdx: usize = PlaygroundHighlight.findCloseParen(src, from: i + 2, limitEnd: end)
                if closeIdx > 0 {
                    if i > seg { PlaygroundHighlight.writeSpan(off: seg, len: i - seg, cls: 5, &out, &pos) }
                    PlaygroundHighlight.emitInterpTokens(src, from: i + 2, to: closeIdx, &out, &pos)
                    seg = closeIdx + 1
                    i = closeIdx + 1
                    continue
                }
            }
            i += src[i] == 0x5C ? 2 : 1
        }
        if seg < end { PlaygroundHighlight.writeSpan(off: seg, len: end - seg, cls: 5, &out, &pos) }
    }

    private static fun isMacroPair(
        kind: u8, off: usize, len: usize, nextTok: u64, srcLen: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if kind != 43 { return false }
        let nextKind = ((nextTok >> 56) & 0xFF) as u8
        let nextOff = (nextTok & 0xFFFFFFFF) as usize
        let nextLen = ((nextTok >> 32) & 0xFFFFF) as usize
        nextOff == off + len && (nextKind == 25 || (nextKind >= 1 && nextKind <= 24))
            && nextOff <= srcLen && nextLen <= srcLen - nextOff
    }

    private static fun emitSingleTok(
        _ src: Span<u8>, kind: u8, off: usize, len: usize, prevNext: u16, out: inout Span<u8>, pos: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires off <= src.count && len <= src.count - off && src.count <= 1_000_000_000 && pos.count >= 1
    } {
        if kind == 29 {
            PlaygroundHighlight.emitStringSpan(src, off: off, len: len, &out, &pos)
            return
        }
        let prevKind = (prevNext & 0xFF) as u8
        let nextKind = ((prevNext >> 8) & 0xFF) as u8
        let cls: u8 = PlaygroundHighlight.classifyKind(
            src, kind: kind, off: off, len: len, prevKind: prevKind, nextKind: nextKind
        )
        PlaygroundHighlight.writeSpan(off: off, len: len, cls: cls, &out, &pos)
    }

    /// Tokenizes `src` into packed 8-byte spans `[offset: u32 LE][len: u24 LE | classId: u8]`.
    /// Returns the number of bytes written to `out`.
    pub static fun tokenize(_ src: Span<u8>, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        var toks = Span<u64>(stack: 4096)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        var prevEnd: usize = 0
        var prevKind: u8 = 0
        var i: usize = 0
        while i < tn invariant i <= tn && prevEnd <= src.count limit tn - i {
            let tok: u64 = toks[i]
            let kind = ((tok >> 56) & 0xFF) as u8
            if kind == 0 { break }
            let off = (tok & 0xFFFFFFFF) as usize
            let len = ((tok >> 32) & 0xFFFFF) as usize
            if off > src.count || len > src.count - off { break }
            if off > prevEnd { PlaygroundHighlight.emitGapComments(src, from: prevEnd, to: off, &out, &pos) }
            let nextTok: u64 = i + 1 < tn ? toks[i + 1] : 0
            if PlaygroundHighlight.isMacroPair(kind: kind, off: off, len: len, nextTok: nextTok, srcLen: src.count) {
                let nLen = ((nextTok >> 32) & 0xFFFFF) as usize
                PlaygroundHighlight.writeSpan(off: off, len: len +% nLen, cls: 7, &out, &pos)
                prevEnd = off +% len +% nLen
                prevKind = 43
                i += 2
                continue
            }
            let nextKind = ((nextTok >> 56) & 0xFF) as u8
            let sameLineNext: u8 = ((nextTok >> 52) & 1) == 0 ? nextKind : 0
            let prevNext: u16 = (prevKind as u16) | ((sameLineNext as u16) << 8)
            PlaygroundHighlight.emitSingleTok(src, kind: kind, off: off, len: len, prevNext: prevNext, &out, &pos)
            prevEnd = off + len
            prevKind = kind
            i += 1
        }
        if prevEnd < src.count { PlaygroundHighlight.emitGapComments(src, from: prevEnd, to: src.count, &out, &pos) }
        pos[0]
    }
}

test "PlaygroundHighlight tokenizes keywords, types, funcs, attrs, comments, numbers, and interpolated strings" {
    let src: Span<u8> = b"/// doc\n@export(\"f\")\nproven fun add(_ x: i64) -> i64 { let s = \"v=\\(x + 1)\"\n #assert(true)\n x }\n"
    var out = Span<u8>(stack: 512)
    let n: usize = PlaygroundHighlight.tokenize(src, &out)
    expect(n >= 80 && (n % 8) == 0)
    expect(out[0] == 0 && out[4] == 8 && out[5] == 7)
    expect(out[8] == 8 && out[12] == 7 && out[13] == 7)
}
