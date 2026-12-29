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
        while i < hi && (src[i] == ' ' || src[i] == '\t') limit 2048 { i +%= 1 }
        i
    }

    private static fun scanIdentEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && MacroExpand.isIdentByte(src[i]) limit 1024 { i +%= 1 }
        i
    }

    private static fun parseParamList(
        _ src: Span<u8>, pos0: usize, hi: usize, pOffs: inout Span<u32>, pLens: inout Span<u32>, outMeta: inout Span<u32>
    ) -> usize {
        var i: usize = pos0
        var n: usize = 0
        while i < hi && src[i] != ')' limit 512 {
            i = MacroExpand.skipWs(src, pos0: i, hi: hi)
            let ps: usize = i
            i = MacroExpand.scanIdentEnd(src, pos0: i, hi: hi)
            if i > ps && n < pOffs.count {
                pOffs[n] = ps as u32
                pLens[n] = (i -% ps) as u32
                n +%= 1
            }
            i = MacroExpand.skipWs(src, pos0: i, hi: hi)
            if i < hi && src[i] == ',' { i +%= 1 }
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
        if eqIdx >= hi || src[eqIdx] != '=' || (eqIdx +% 1 < hi && src[eqIdx +% 1] == '=') { return hi }
        MacroExpand.skipWs(src, pos0: eqIdx +% 1, hi: hi)
    }

    /// Parses one `macro name(p0, p1) = body` line at `lineStart..lineEnd`; writes `[nameOff, nameLen, pCnt, bodyOff, bodyLen]` into `mDesc`.
    private static fun parseMacroLine(
        _ src: Span<u8>, lineStart: usize, lineEnd: usize,
        mDesc: inout Span<u32>, pOffs: inout Span<u32>, pLens: inout Span<u32>
    ) -> bool {
        let kwIdx: usize = MacroExpand.skipOptionalPub(src, pos0: lineStart, hi: lineEnd)
        if !MacroExpand.isMacroKeywordAt(src, pos: kwIdx, hi: lineEnd) { return false }
        let nStart: usize = MacroExpand.skipWs(src, pos0: kwIdx +% 6, hi: lineEnd)
        let nEnd: usize = MacroExpand.scanIdentEnd(src, pos0: nStart, hi: lineEnd)
        if nEnd == nStart || nEnd >= lineEnd || src[nEnd] != '(' { return false }
        var pMeta = Span<u32>(stack: 2)
        let afterP: usize = MacroExpand.parseParamList(src, pos0: nEnd +% 1, hi: lineEnd, &pOffs, &pLens, &pMeta)
        let bStart: usize = MacroExpand.findSingleEqBody(src, pos0: afterP, hi: lineEnd)
        if bStart >= lineEnd { return false }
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
        if pos[0] < out.count { out[pos[0]] = b
            pos[0] +%= 1 }
    }

    private static fun parseCallArgs(
        _ src: Span<u8>, lpPos: usize, aOffs: inout Span<u32>, aLens: inout Span<u32>, outMeta: inout Span<u32>
    ) -> usize {
        var i: usize = lpPos +% 1
        var depth: u32 = 1
        var n: usize = 0
        var curStart: usize = i
        while i < src.count && depth > 0 limit 16_384 {
            let b: u8 = src[i]
            if b == '(' { depth +%= 1 }
            else if b == ')' {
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
            if MacroExpand.sliceEq(src, loA: s, lenA: slen, loB: pOffs[p] as usize, lenB: pLens[p] as usize) { return p }
        }
        0xFFFF_FFFF
    }

    private static fun pushU32Dec(val: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var tmp = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u32 = val
        if v == 0 { tmp[0] = '0'
            n = 1 }
        else {
            while v > 0 && n < 24 limit 24 {
                tmp[n] = '0' +% ((v % 10) as u8)
                v = v / 10
                n +%= 1
            }
        }
        var k: usize = n
        while k > 0 limit 24 {
            k -%= 1
            MacroExpand.pushByte(tmp[k], &out, &pos)
        }
    }

    private static fun skipStringLit(_ src: Span<u8>, from i0: usize, hi: usize, q: u8) -> usize {
        var i: usize = i0 +% 1
        while i < hi limit 16_384 {
            if src[i] == '\\' && i +% 1 < hi { i +%= 2 }
            else if src[i] == q { return i +% 1 }
            else { i +%= 1 }
        }
        hi
    }

    private static fun isLetOrVarKw(_ src: Span<u8>, lo: usize, len: usize) -> bool {
        len == 3 && ((src[lo] == 'l' && src[lo +% 1] == 'e' && src[lo +% 2] == 't')
            || (src[lo] == 'v' && src[lo +% 1] == 'a' && src[lo +% 2] == 'r'))
    }

    /// Scans `src[bodyOff..bodyOff+bodyLen)` for local `let`/`var <name>` bindings outside strings (`BS13-C2`).
    private static fun collectBodyLocals(
        _ src: Span<u8>, bodyOff: usize, bodyLen: usize,
        lOffs: inout Span<u32>, lLens: inout Span<u32>
    ) -> usize {
        var n: usize = 0
        var i: usize = bodyOff
        let hi: usize = bodyOff +% bodyLen
        while i < hi && n < lOffs.count limit 16_384 {
            let b: u8 = src[i]
            if b == '"' || b == '\'' { i = MacroExpand.skipStringLit(src, from: i, hi: hi, q: b) }
            else if MacroExpand.isIdentByte(b) {
                let s: usize = i
                i = MacroExpand.scanIdentEnd(src, pos0: i, hi: hi)
                let afterKw: usize = MacroExpand.skipWs(src, pos0: i, hi: hi)
                if MacroExpand.isLetOrVarKw(src, lo: s, len: i -% s) && afterKw > i && afterKw < hi && MacroExpand.isIdentByte(src[afterKw]) {
                    let ne: usize = MacroExpand.scanIdentEnd(src, pos0: afterKw, hi: hi)
                    if ne > afterKw && MacroExpand.findParamIdx(src, s: afterKw, slen: ne -% afterKw, pCnt: n, lOffs, lLens) == 0xFFFF_FFFF {
                        lOffs[n] = afterKw as u32
                        lLens[n] = (ne -% afterKw) as u32
                        n +%= 1
                    }
                    i = ne
                }
            } else { i +%= 1 }
        }
        n
    }

    private static fun isMemberAccessAt(_ src: Span<u8>, bodyOff: usize, s: usize) -> bool {
        s > bodyOff && src[s -% 1] == '.' && !(s >= bodyOff +% 2 && src[s -% 2] == '.')
    }

    private static fun isFollowedByAssign(_ src: Span<u8>, from i0: usize, hi: usize) -> bool {
        let j: usize = MacroExpand.skipWs(src, pos0: i0, hi: hi)
        j < hi && src[j] == '=' && !(j +% 1 < hi && src[j +% 1] == '=')
    }

    private static fun emitMangledLocal(
        _ src: Span<u8>, lo: usize, len: usize, callId: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let pfx: Span<u8> = b"__al_m_"
        MacroExpand.pushSlice(pfx, lo: 0, len: 7, &out, &pos)
        MacroExpand.pushU32Dec(val: callId, &out, &pos)
        MacroExpand.pushByte('_', &out, &pos)
        MacroExpand.pushSlice(src, lo: lo, len: len, &out, &pos)
    }

    private static fun trimOuterBlockBounds(_ src: Span<u8>, bodyOff: usize, bodyLen: usize, outSpan: inout Span<usize>) {
        var lo: usize = MacroExpand.skipWs(src, pos0: bodyOff, hi: bodyOff +% bodyLen)
        var hi: usize = bodyOff +% bodyLen
        while hi > lo && (src[hi -% 1] == ' ' || src[hi -% 1] == '\t' || src[hi -% 1] == '\r') limit 512 { hi -%= 1 }
        if hi >= lo +% 2 && src[lo] == '{' && src[hi -% 1] == '}' {
            lo = MacroExpand.skipWs(src, pos0: lo +% 1, hi: hi -% 1)
            hi -%= 1
            while hi > lo && (src[hi -% 1] == ' ' || src[hi -% 1] == '\t') limit 512 { hi -%= 1 }
        }
        outSpan[0] = lo
        outSpan[1] = hi
    }

    private static fun emitIdentSub(
        _ src: Span<u8>, _ rng: Span<usize>, _ pTbl: Span<u32>,
        _ lTbl: Span<u32>, _ aTbl: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        // rng: [0]=s, [1]=slen, [2]=bodyLo, [3]=pCnt, [4]=lCnt, [5]=callId, [6]=isLhs
        // pTbl/aTbl: 0..32 offsets, 32..64 lengths; lTbl: 0..64 offsets, 64..128 lengths
        let s: usize = rng[0]
        let slen: usize = rng[1]
        let isMem: bool = MacroExpand.isMemberAccessAt(src, bodyOff: rng[2], s: s)
        let lIdx: usize = isMem ? 0xFFFF_FFFF : MacroExpand.findParamIdx(src, s: s, slen: slen, pCnt: rng[4], lTbl[0..64], lTbl[64..128])
        if lIdx != 0xFFFF_FFFF {
            MacroExpand.emitMangledLocal(src, lo: s, len: slen, callId: rng[5] as u32, &out, &pos)
            return
        }
        let pIdx: usize = !isMem ? MacroExpand.findParamIdx(src, s: s, slen: slen, pCnt: rng[3], pTbl[0..32], pTbl[32..64]) : 0xFFFF_FFFF
        if pIdx != 0xFFFF_FFFF {
            if rng[6] == 0 { MacroExpand.pushByte('(', &out, &pos) }
            MacroExpand.pushSlice(src, lo: aTbl[pIdx] as usize, len: aTbl[32 +% pIdx] as usize, &out, &pos)
            if rng[6] == 0 { MacroExpand.pushByte(')', &out, &pos) }
            return
        }
        MacroExpand.pushSlice(src, lo: s, len: slen, &out, &pos)
    }

    private static fun substituteBody(
        _ src: Span<u8>, _ bDesc: Span<usize>,
        _ pTbl: Span<u32>, _ aTbl: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        // bDesc: [0]=bodyOff, [1]=bodyLen, [2]=pCnt, [3]=callId
        var lOffs = Span<u32>(stack: 64)
        var lLens = Span<u32>(stack: 64)
        let lCnt: usize = MacroExpand.collectBodyLocals(src, bodyOff: bDesc[0], bodyLen: bDesc[1], &lOffs, &lLens)
        var lTbl = Span<u32>(stack: 128)
        for k in 0..lCnt { lTbl[k] = lOffs[k]
            lTbl[64 +% k] = lLens[k] }
        let wrapParens: bool = lCnt == 0
        var bnd = Span<usize>(stack: 2)
        if wrapParens {
            bnd[0] = bDesc[0]
            bnd[1] = bDesc[0] +% bDesc[1]
            MacroExpand.pushByte('(', &out, &pos)
        } else {
            MacroExpand.trimOuterBlockBounds(src, bodyOff: bDesc[0], bodyLen: bDesc[1], &bnd)
        }
        var rng = Span<usize>(stack: 7)
        rng[2] = bnd[0]
        rng[3] = bDesc[2]
        rng[4] = lCnt
        rng[5] = bDesc[3]
        var i: usize = bnd[0]
        let hi: usize = bnd[1]
        while i < hi limit 16_384 {
            let b: u8 = src[i]
            if b == '"' || b == '\'' {
                let se: usize = MacroExpand.skipStringLit(src, from: i, hi: hi, q: b)
                MacroExpand.pushSlice(src, lo: i, len: se -% i, &out, &pos)
                i = se
            } else if MacroExpand.isIdentByte(b) {
                let s: usize = i
                i = MacroExpand.scanIdentEnd(src, pos0: i, hi: hi)
                rng[0] = s
                rng[1] = i -% s
                rng[6] = (!wrapParens && MacroExpand.isFollowedByAssign(src, from: i, hi: hi)) ? 1 : 0
                MacroExpand.emitIdentSub(src, rng, pTbl, lTbl, aTbl, &out, &pos)
            } else if !wrapParens && b == ';' {
                MacroExpand.pushByte('\n', &out, &pos)
                i +%= 1
            } else {
                MacroExpand.pushByte(b, &out, &pos)
                i +%= 1
            }
        }
        if wrapParens { MacroExpand.pushByte(')', &out, &pos) }
    }

    private static fun findMacroMatch(_ src: Span<u8>, s: usize, slen: usize, mCnt: usize, _ mDescs: Span<u32>) -> usize {
        for m in 0..mCnt {
            let base: usize = m *% 5
            if MacroExpand.sliceEq(src, loA: s, lenA: slen, loB: mDescs[base] as usize, lenB: mDescs[base +% 1] as usize) { return m }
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
        var onePo = Span<u32>(stack: 32)
        var onePl = Span<u32>(stack: 32)
        while i < src.count limit 65_536 {
            let ls: usize = i
            while i < src.count && src[i] != '\n' limit 16_384 { i +%= 1 }
            let le: usize = i
            if mCnt < 128 && MacroExpand.parseMacroLine(src, lineStart: ls, lineEnd: le, &oneD, &onePo, &onePl) {
                for k in 0..5 { mDescs[mCnt *% 5 +% k] = oneD[k] }
                for p in 0..32 {
                    pOffs[mCnt *% 32 +% p] = onePo[p]
                    pLens[mCnt *% 32 +% p] = onePl[p]
                }
                declStarts[mCnt] = ls as u32
                declEnds[mCnt] = le as u32
                mCnt +%= 1
            }
            if i < src.count { i +%= 1 }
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
        callSeq: inout Span<u32>, out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let mIdx: usize = (endIdent < src.count && src[endIdent] == '(') ? MacroExpand.findMacroMatch(src, s: s, slen: endIdent -% s, mCnt: mCnt, mDescs) : 0xFFFF_FFFF
        if mIdx != 0xFFFF_FFFF {
            var aOffs = Span<u32>(stack: 32)
            var aLens = Span<u32>(stack: 32)
            var aMeta = Span<u32>(stack: 2)
            let afterCall: usize = MacroExpand.parseCallArgs(src, lpPos: endIdent, &aOffs, &aLens, &aMeta)
            let base: usize = mIdx *% 5
            if afterCall > endIdent && aMeta[0] == mDescs[base +% 2] {
                callSeq[0] +%= 1
                let pBase: usize = mIdx *% 32
                var bDesc = Span<usize>(stack: 4)
                bDesc[0] = mDescs[base +% 3] as usize
                bDesc[1] = mDescs[base +% 4] as usize
                bDesc[2] = mDescs[base +% 2] as usize
                bDesc[3] = callSeq[0] as usize
                var pTbl = Span<u32>(stack: 64)
                var aTbl = Span<u32>(stack: 64)
                for k in 0..32 {
                    pTbl[k] = pOffs[pBase +% k]
                    pTbl[32 +% k] = pLens[pBase +% k]
                    aTbl[k] = aOffs[k]
                    aTbl[32 +% k] = aLens[k]
                }
                MacroExpand.substituteBody(src, bDesc, pTbl, aTbl, &out, &pos)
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
        var callSeq = Span<u32>(stack: 1)
        callSeq[0] = 0
        var i: usize = 0
        var skipEnd = Span<usize>(stack: 1)
        while i < src.count limit 1_048_576 {
            if MacroExpand.isInsideMacroDecl(pos: i, mCnt: mCnt, dStarts, dEnds, &skipEnd) {
                i = skipEnd[0]
            } else if src[i] == '#' && i +% 1 < src.count && MacroExpand.isIdentByte(src[i +% 1]) {
                let s: usize = i +% 1
                let e: usize = MacroExpand.scanIdentEnd(src, pos0: s, hi: src.count)
                let nextI: usize = MacroExpand.expandIdentOrCall(src, s: s, endIdent: e, mCnt: mCnt, mDescs, pOffs, pLens, &callSeq, &out, &pos)
                if nextI == e {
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

    /// Expands all declarative `macro name(p...) = expr` definitions inside `src` (up to `128` macros, `32` params, `64` locals).
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !MacroExpand.containsMacroDecl(src, off: 0, len: src.count) { return 0 }
        var mDescs = Span<u32>.allocate(count: 640)
        var pOffs = Span<u32>.allocate(count: 4096)
        var pLens = Span<u32>.allocate(count: 4096)
        defer { mDescs.deallocate() }
        defer { pOffs.deallocate() }
        defer { pLens.deallocate() }
        var dStarts = Span<u32>(stack: 128)
        var dEnds = Span<u32>(stack: 128)
        let mCnt: usize = MacroExpand.collectMacros(src, &mDescs, &pOffs, &pLens, &dStarts, &dEnds)
        mCnt == 0 ? 0 : MacroExpand.expandOnePass(src, mCnt: mCnt, mDescs, pOffs, pLens, dStarts, dEnds, &out)
    }
}

test "MacroExpand expands declarative macros and hygienically mangles macro-local let/var bindings" {
    let src: Span<u8> = b"mod m\nmacro sq(x) = x *% x\npub fun f(n: u64) -> u64 { #sq(n +% 1) }\n"
    var out = Span<u8>(stack: 512)
    let n: usize = MacroExpand.expandSource(src, &out)
    expect(n > 0 && !MacroExpand.containsMacroDecl(out, off: 0, len: n))

    // BS13-C2: local `let tmp` mangled to `__al_m_1_tmp`, while `.tmp` is preserved untouched!
    let hyg: Span<u8> = b"mod m\nmacro bump(x, dst) = { let tmp: i64 = x *% 2; dst = tmp +% s.tmp }\npub fun f(x: i64) -> i64 { let tmp: i64 = 99\n var dst: i64 = 0\n #bump(x, dst)\n tmp +% dst }\n"
    var out2 = Span<u8>(stack: 512)
    let n2: usize = MacroExpand.expandSource(hyg, &out2)
    expect(n2 > 0)
    var foundMangled = false
    var foundDotTmp = false
    for i in 0..(n2 -% 11) {
        if out2[i] == '_' && out2[i +% 5] == 'm' && out2[i +% 7] == '1' && out2[i +% 9] == 't' && out2[i +% 11] == 'p' {
            foundMangled = true
        }
    }
    for i in 0..(n2 -% 3) {
        if out2[i] == '.' && out2[i +% 1] == 't' && out2[i +% 2] == 'm' && out2[i +% 3] == 'p' { foundDotTmp = true }
    }
    expect(foundMangled && foundDotTmp)
}
