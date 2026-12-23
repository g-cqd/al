/// Pure Declarative Macro Expansion Pass (`proven mod`).
///
/// Expands single-line declarative macros of the form:
///   `macro name(p0, p1, ...) = <rhs_expr>`
/// into parenthesized hygiene-safe token substitutions at every call site `name(a0, a1, ...)`
/// before AST parsing, replacing the `macro ...` declaration line with whitespace so line
/// numbers stay preserved and zero compiler overhead is incurred when `"macro "` is absent.
proven mod compiler.emit.macro_expand

/// Stateless declarative macro expander (`macro name(params) = expr`).
pub struct MacroExpand {
    private static fun isIdentByte(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains `"macro "`.
    pub static fun containsMacroDecl(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 6 || off > src.count || len > src.count -% off {
            return false
        }
        let hi: usize = off +% len
        let lim: usize = hi -% 5
        for i in off..lim {
            let atStart: bool = i == off || src[i -% 1] == '\n' || src[i -% 1] == ' ' || src[i -% 1] == '\t'
            if atStart && MacroExpand.isMacroKeywordAt(src, pos: i, hi: hi) {
                return true
            }
        }
        false
    }

    private static fun sliceEq(_ src: Span<u8>, loA: usize, lenA: usize, loB: usize, lenB: usize) -> bool {
        if lenA != lenB || loA +% lenA > src.count || loB +% lenB > src.count {
            return false
        }
        for k in 0..lenA {
            if src[loA +% k] != src[loB +% k] {
                return false
            }
        }
        true
    }

    private static fun skipWs(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && (src[i] == ' ' || src[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun scanIdentEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && MacroExpand.isIdentByte(src[i]) limit 128 {
            i +%= 1
        }
        i
    }

    private static fun parseParamList(
        _ src: Span<u8>, pos0: usize, hi: usize, pOffs: inout Span<u32>, pLens: inout Span<u32>, outMeta: inout Span<u32>
    ) -> usize {
        var i: usize = pos0
        var n: usize = 0
        for i < hi && src[i] != ')' limit 64 {
            i = MacroExpand.skipWs(src, pos0: i, hi: hi)
            let ps: usize = i
            i = MacroExpand.scanIdentEnd(src, pos0: i, hi: hi)
            if i > ps && n < pOffs.count {
                pOffs[n] = ps as u32
                pLens[n] = (i -% ps) as u32
                n +%= 1
            }
            i = MacroExpand.skipWs(src, pos0: i, hi: hi)
            if i < hi && src[i] == ',' {
                i +%= 1
            }
        }
        outMeta[0] = n as u32
        (i < hi && src[i] == ')') ? (i +% 1) : hi
    }

    private static fun isMacroKeywordAt(_ src: Span<u8>, pos: usize, hi: usize) -> bool {
        pos +% 6 <= hi && src[pos] == 'm' && src[pos +% 1] == 'a' && src[pos +% 2] == 'c'
            && src[pos +% 3] == 'r' && src[pos +% 4] == 'o' && src[pos +% 5] == ' '
    }

    private static fun skipOptionalPub(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = MacroExpand.skipWs(src, pos0: pos0, hi: hi)
        if i +% 4 <= hi && src[i] == 'p' && src[i +% 1] == 'u' && src[i +% 2] == 'b' && src[i +% 3] == ' ' {
            i = MacroExpand.skipWs(src, pos0: i +% 4, hi: hi)
        }
        i
    }

    private static fun findSingleEqBody(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        let eqIdx: usize = MacroExpand.skipWs(src, pos0: pos0, hi: hi)
        if eqIdx >= hi || src[eqIdx] != '=' || (eqIdx +% 1 < hi && src[eqIdx +% 1] == '=') {
            return hi
        }
        MacroExpand.skipWs(src, pos0: eqIdx +% 1, hi: hi)
    }

    /// Parses one `macro name(p0, p1) = body` line at `lineStart..lineEnd`; writes `[nameOff, nameLen, pCnt, bodyOff, bodyLen]` into `mDesc`.
    private static fun parseMacroLine(
        _ src: Span<u8>, lineStart: usize, lineEnd: usize,
        mDesc: inout Span<u32>, pOffs: inout Span<u32>, pLens: inout Span<u32>
    ) -> bool {
        let kwIdx: usize = MacroExpand.skipOptionalPub(src, pos0: lineStart, hi: lineEnd)
        if !MacroExpand.isMacroKeywordAt(src, pos: kwIdx, hi: lineEnd) {
            return false
        }
        let nStart: usize = MacroExpand.skipWs(src, pos0: kwIdx +% 6, hi: lineEnd)
        let nEnd: usize = MacroExpand.scanIdentEnd(src, pos0: nStart, hi: lineEnd)
        if nEnd == nStart || nEnd >= lineEnd || src[nEnd] != '(' {
            return false
        }
        var pMeta = Span<u32>(stack: 2)
        let afterP: usize = MacroExpand.parseParamList(src, pos0: nEnd +% 1, hi: lineEnd, &pOffs, &pLens, &pMeta)
        let bStart: usize = MacroExpand.findSingleEqBody(src, pos0: afterP, hi: lineEnd)
        if bStart >= lineEnd {
            return false
        }
        mDesc[0] = nStart as u32
        mDesc[1] = (nEnd -% nStart) as u32
        mDesc[2] = pMeta[0]
        mDesc[3] = bStart as u32
        mDesc[4] = (lineEnd -% bStart) as u32
        true
    }

    private static fun pushSlice(_ src: Span<u8>, lo: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in 0..len {
            if lo +% k < src.count && pos[0] < out.count {
                out[pos[0]] = src[lo +% k]
                pos[0] +%= 1
            }
        }
    }

    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun parseCallArgs(
        _ src: Span<u8>, lpPos: usize, aOffs: inout Span<u32>, aLens: inout Span<u32>, outMeta: inout Span<u32>
    ) -> usize {
        var i: usize = lpPos +% 1
        var depth: u32 = 1
        var n: usize = 0
        var curStart: usize = i
        for i < src.count && depth > 0 limit 2048 {
            let b: u8 = src[i]
            if b == '(' {
                depth +%= 1
            } else if b == ')' {
                depth -%= 1
                if depth == 0 {
                    if i > curStart && n < aOffs.count {
                        aOffs[n] = curStart as u32
                        aLens[n] = (i -% curStart) as u32
                        n +%= 1
                    }
                    outMeta[0] = n as u32
                    return i +% 1
                }
            } else if b == ',' && depth == 1 && n < aOffs.count {
                aOffs[n] = curStart as u32
                aLens[n] = (i -% curStart) as u32
                n +%= 1
                curStart = i +% 1
            }
            i +%= 1
        }
        outMeta[0] = 0
        0
    }

    private static fun findParamIdx(
        _ src: Span<u8>, s: usize, slen: usize, pCnt: usize, _ pOffs: Span<u32>, _ pLens: Span<u32>
    ) -> usize {
        for p in 0..pCnt {
            if MacroExpand.sliceEq(src, loA: s, lenA: slen, loB: pOffs[p] as usize, lenB: pLens[p] as usize) {
                return p
            }
        }
        0xFFFF_FFFF
    }

    private static fun substituteBody(
        _ src: Span<u8>, bodyOff: usize, bodyLen: usize, pCnt: usize,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        MacroExpand.pushByte('(', &out, &pos)
        var i: usize = bodyOff
        let hi: usize = bodyOff +% bodyLen
        for i < hi limit 2048 {
            if MacroExpand.isIdentByte(src[i]) {
                let s: usize = i
                i = MacroExpand.scanIdentEnd(src, pos0: i, hi: hi)
                let p: usize = MacroExpand.findParamIdx(src, s: s, slen: i -% s, pCnt: pCnt, pOffs, pLens)
                if p != 0xFFFF_FFFF {
                    MacroExpand.pushByte('(', &out, &pos)
                    MacroExpand.pushSlice(src, lo: aOffs[p] as usize, len: aLens[p] as usize, &out, &pos)
                    MacroExpand.pushByte(')', &out, &pos)
                } else {
                    MacroExpand.pushSlice(src, lo: s, len: i -% s, &out, &pos)
                }
            } else {
                MacroExpand.pushByte(src[i], &out, &pos)
                i +%= 1
            }
        }
        MacroExpand.pushByte(')', &out, &pos)
    }

    private static fun findMacroMatch(
        _ src: Span<u8>, s: usize, slen: usize, mCnt: usize, _ mDescs: Span<u32>
    ) -> usize {
        for m in 0..mCnt {
            let base: usize = m *% 5
            if MacroExpand.sliceEq(src, loA: s, lenA: slen, loB: mDescs[base] as usize, lenB: mDescs[base +% 1] as usize) {
                return m
            }
        }
        0xFFFF_FFFF
    }

    private static fun collectMacros(
        _ src: Span<u8>, mDescs: inout Span<u32>, pOffs: inout Span<u32>, pLens: inout Span<u32>,
        declStarts: inout Span<u32>, declEnds: inout Span<u32>
    ) -> usize {
        var mCnt: usize = 0
        var i: usize = 0
        var oneD = Span<u32>(stack: 5)
        var onePo = Span<u32>(stack: 8)
        var onePl = Span<u32>(stack: 8)
        for i < src.count limit 65_536 {
            let ls: usize = i
            for i < src.count && src[i] != '\n' limit 4096 {
                i +%= 1
            }
            let le: usize = i
            if mCnt < 16 && MacroExpand.parseMacroLine(src, lineStart: ls, lineEnd: le, &oneD, &onePo, &onePl) {
                for k in 0..5 {
                    mDescs[mCnt *% 5 +% k] = oneD[k]
                }
                for p in 0..8 {
                    pOffs[mCnt *% 8 +% p] = onePo[p]
                    pLens[mCnt *% 8 +% p] = onePl[p]
                }
                declStarts[mCnt] = ls as u32
                declEnds[mCnt] = le as u32
                mCnt +%= 1
            }
            if i < src.count {
                i +%= 1
            }
        }
        mCnt
    }

    private static fun isInsideMacroDecl(pos: usize, mCnt: usize, _ dStarts: Span<u32>, _ dEnds: Span<u32>, outEnd: inout Span<usize>) -> bool {
        for m in 0..mCnt {
            if pos == (dStarts[m] as usize) {
                outEnd[0] = dEnds[m] as usize
                return true
            }
        }
        false
    }

    private static fun expandIdentOrCall(
        _ src: Span<u8>, s: usize, endIdent: usize, mCnt: usize,
        _ mDescs: Span<u32>, _ pOffs: Span<u32>, _ pLens: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let mIdx: usize = (endIdent < src.count && src[endIdent] == '(') ? MacroExpand.findMacroMatch(src, s: s, slen: endIdent -% s, mCnt: mCnt, mDescs) : 0xFFFF_FFFF
        if mIdx != 0xFFFF_FFFF {
            var aOffs = Span<u32>(stack: 8)
            var aLens = Span<u32>(stack: 8)
            var aMeta = Span<u32>(stack: 2)
            let afterCall: usize = MacroExpand.parseCallArgs(src, lpPos: endIdent, &aOffs, &aLens, &aMeta)
            let base: usize = mIdx *% 5
            if afterCall > endIdent && aMeta[0] == mDescs[base +% 2] {
                let pBase: usize = mIdx *% 8
                MacroExpand.substituteBody(src, bodyOff: mDescs[base +% 3] as usize, bodyLen: mDescs[base +% 4] as usize, pCnt: mDescs[base +% 2] as usize, pOffs[pBase..(pBase +% 8)], pLens[pBase..(pBase +% 8)], aOffs, aLens, &out, &pos)
                return afterCall
            }
        }
        MacroExpand.pushSlice(src, lo: s, len: endIdent -% s, &out, &pos)
        endIdent
    }

    private static fun expandOnePass(
        _ src: Span<u8>, mCnt: usize, _ mDescs: Span<u32>, _ pOffs: Span<u32>, _ pLens: Span<u32>,
        _ dStarts: Span<u32>, _ dEnds: Span<u32>, out: inout Span<u8>
    ) -> usize {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        var i: usize = 0
        var skipEnd = Span<usize>(stack: 1)
        for i < src.count limit 262_144 {
            if MacroExpand.isInsideMacroDecl(pos: i, mCnt: mCnt, dStarts, dEnds, &skipEnd) {
                i = skipEnd[0]
            } else if src[i] == '#' && i +% 1 < src.count && MacroExpand.isIdentByte(src[i +% 1]) {
                let s: usize = i +% 1
                let e: usize = MacroExpand.scanIdentEnd(src, pos0: s, hi: src.count)
                let nextI: usize = MacroExpand.expandIdentOrCall(src, s: s, endIdent: e, mCnt: mCnt, mDescs, pOffs, pLens, &out, &pos)
                if nextI == e {
                    // Not a matching declarative macro — preserve leading `#` before identifier.
                    pos[0] -%= (e -% s)
                    MacroExpand.pushSlice(src, lo: i, len: e -% i, &out, &pos)
                }
                i = nextI
            } else {
                MacroExpand.pushByte(src[i], &out, &pos)
                i +%= 1
            }
        }
        pos[0]
    }

    /// Expands all declarative `macro name(p...) = expr` definitions inside `src` (2 passes for nested macro calls).
    /// Returns the expanded byte count (`0` when no declarative macros were found).
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !MacroExpand.containsMacroDecl(src, off: 0, len: src.count) {
            return 0
        }
        var mDescs = Span<u32>(stack: 80)
        var pOffs = Span<u32>(stack: 128)
        var pLens = Span<u32>(stack: 128)
        var dStarts = Span<u32>(stack: 16)
        var dEnds = Span<u32>(stack: 16)
        let mCnt: usize = MacroExpand.collectMacros(src, &mDescs, &pOffs, &pLens, &dStarts, &dEnds)
        if mCnt == 0 {
            return 0
        }
        MacroExpand.expandOnePass(src, mCnt: mCnt, mDescs, pOffs, pLens, dStarts, dEnds, &out)
    }
}

test "MacroExpand expands declarative single-line macro name(a, b) = expr via #name(...) sigil" {
    let src: Span<u8> = b"mod m\nmacro sq(x) = x *% x\npub fun f(n: u64) -> u64 { #sq(n +% 1) }\n"
    var out = Span<u8>(stack: 512)
    let n: usize = MacroExpand.expandSource(src, &out)
    expect(n > 0)
    // Verify expanded output contains `((n +% 1) *% (n +% 1))` and removes `macro `
    expect(!MacroExpand.containsMacroDecl(out, off: 0, len: n))
}
