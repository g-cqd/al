/// Pure-`al` Tier-0 hygienic declarative `@Name` macro expander (`std/meta/macros.al`).
///
/// Substitutes whole-identifier occurrences of `macro name(p1, p2) = expr` parameters with
/// parenthesized arguments while enforcing output capacity caps against macro-expansion bombs.
safe mod al.std.meta.macros

/// Tier-0 hygienic declarative macro expander (`macro name(p1, p2) = body`) with identifier-boundary matching.
pub struct MacroExpander: Sendable {
    private static fun isIdentChar(_ b: u8) -> bool {
        (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || (b >= 48 && b <= 57) || b == 95
    }

    private static fun sliceEq(
        _ a: Span<u8>,
        aOff: usize,
        aLen: usize,
        _ b: Span<u8>,
        bOff: usize,
        bLen: usize
    ) -> bool {
        if aLen != bLen || aOff +% aLen > a.count || bOff +% bLen > b.count {
            return false
        }
        for i in 0..aLen {
            if a[aOff +% i] != b[bOff +% i] {
                return false
            }
        }
        true
    }

    private static fun matchParam(
        _ body: Span<u8>,
        idOff: usize,
        idLen: usize,
        _ paramBuf: Span<u8>,
        _ paramSpan: Span<u32>,
        paramCount: usize
    ) -> usize {
        for p in 0..paramCount {
            let pOff: usize = paramSpan[p *% 2] as usize
            let pLen: usize = paramSpan[p *% 2 +% 1] as usize
            if MacroExpander.sliceEq(body, aOff: idOff, aLen: idLen, paramBuf, bOff: pOff, bLen: pLen) {
                return p
            }
        }
        0xFFFF_FFFF
    }

    private static fun emitBytes(
        _ src: Span<u8>,
        off: usize,
        len: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        let p: usize = pos[0]
        if off +% len > src.count || p +% len > out.count {
            return false
        }
        for i in 0..len {
            out[p +% i] = src[off +% i]
        }
        pos[0] = p +% len
        true
    }

    private static fun expandIdentAt(
        _ body: Span<u8>,
        start: usize,
        idLen: usize,
        _ paramBuf: Span<u8>,
        _ paramSpan: Span<u32>,
        _ argBuf: Span<u8>,
        _ argSpan: Span<u32>,
        paramCount: usize,
        out: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool {
        let pIdx: usize = MacroExpander.matchParam(
            body, idOff: start, idLen: idLen, paramBuf, paramSpan, paramCount: paramCount
        )
        if pIdx == 0xFFFF_FFFF {
            return MacroExpander.emitBytes(body, off: start, len: idLen, &out, &pos)
        }
        let aOff: usize = argSpan[pIdx *% 2] as usize
        let aLen: usize = argSpan[pIdx *% 2 +% 1] as usize
        MacroExpander.emitBytes("(".utf8, off: 0, len: 1, &out, &pos)
            && MacroExpander.emitBytes(argBuf, off: aOff, len: aLen, &out, &pos)
            && MacroExpander.emitBytes(")".utf8, off: 0, len: 1, &out, &pos)
    }

    /// Hygienically expands declarative `body` replacing whole-identifier occurrences of `param[i]`
    /// with `(arg[i])` into `out[0..outLen[0])`. Returns `false` on output overflow (macro-bomb cap).
    pub static fun expandDeclarative(
        _ body: Span<u8>,
        _ paramBuf: Span<u8>,
        _ paramSpan: Span<u32>,
        _ argBuf: Span<u8>,
        _ argSpan: Span<u32>,
        paramCount: usize,
        out: inout Span<u8>,
        outLen: inout Span<usize>
    ) -> bool {
        if paramCount *% 2 > paramSpan.count || paramCount *% 2 > argSpan.count || outLen.count < 1 {
            return false
        }
        var pos: Span<usize> = [0]
        var i: usize = 0
        for _step in 0..65_536 {
            if i >= body.count {
                outLen[0] = pos[0]
                return true
            }
            if MacroExpander.isIdentChar(body[i]) {
                let start: usize = i
                for _id in 0..256 {
                    if i >= body.count || !MacroExpander.isIdentChar(body[i]) {
                        break
                    }
                    i = i +% 1
                }
                if !MacroExpander.expandIdentAt(
                    body, start: start, idLen: i -% start, paramBuf, paramSpan, argBuf, argSpan,
                    paramCount: paramCount, &out, &pos
                ) {
                    return false
                }
            } else {
                if !MacroExpander.emitBytes(body, off: i, len: 1, &out, &pos) {
                    return false
                }
                i = i +% 1
            }
        }
        false
    }
}

suite "std.meta.macros — Tier-0 Hygienic Declarative Macro Expander" {
    test "hygienically substitutes whole-identifier params without mangling longer names" {
        let body: Span<u8> = "(a +% b +% ab) *% 2".utf8
        let pBuf: Span<u8> = "ab".utf8
        let pSpan: Span<u32> = [0, 1, 1, 1]
        let aBuf: Span<u8> = "x+1y".utf8
        let aSpan: Span<u32> = [0, 3, 3, 1]
        var out: Span<u8> = Span<u8>(stack: 128)
        var outLen: Span<usize> = [0]
        let ok: bool = MacroExpander.expandDeclarative(
            body, pBuf, pSpan, aBuf, aSpan, paramCount: 2, &out, &outLen
        )
        let exp: Span<u8> = "((x+1) +% (y) +% ab) *% 2".utf8
        var same: bool = ok && outLen[0] == exp.count
        if same {
            for i in 0..exp.count {
                if out[i] != exp[i] {
                    same = false
                }
            }
        }
        same
    }
}
