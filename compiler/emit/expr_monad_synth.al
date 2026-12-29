/// Zero-Alloc Monadic Combinator Lowering for `bool.then`/`thenSome`, `Optional<T>`, and `Result<T, E>`
/// (`BSOTA-54` W74-C, `t1014`, `proven mod`, `<= 500L`, `CC <= 12`, C11-seed-safe, `effects no_alloc` safe).
///
/// 1. **`bool`:** `flag.then { expr } -> T?` (lazy: evaluates `expr` ONLY when `flag == true`) and `flag.thenSome(val) -> T?`.
/// 2. **`Optional<T>`:** `opt.map { ... }`, `opt.flatMap { ... }`, `opt.filter { ... }` (0 allocs, nil short-circuit, implicit captures, chaining, `??`).
/// 3. **`Result<T, E>`:** `r.ok()` / `r.err()` sugar (maps to `.okValue()`/`.errValue()` avoiding enum case collision)
///    and closure-based `r.map { ... }`, `r.flatMap { ... }`, `r.mapError { ... }`, `r.orElse { ... }` (0 allocs, implicit captures).
proven mod compiler.emit.expr_monad_synth

use compiler.emit.expr_pipe_fuse
use compiler.emit.synth_core

/// Zero-alloc lowering for `bool.then`/`thenSome`, `Optional<T>`, and `Result<T, E>` monadic chains.
pub struct ExprMonadSynth {
    private static fun isWordChar(_ b: u8) -> bool { ExprPipeFuse.isIdentChar(b) }

    private static fun skipBalancedLeft(_ src: Span<u8>, closePos: usize, limLo: usize) -> usize {
        let cl: u8 = src[closePos]
        let op: u8 = cl == ')' ? '(' : '['
        var d: usize = 1
        var cur: usize = closePos
        while cur > limLo && d > 0 limit 4096 {
            cur -%= 1
            if src[cur] == cl { d +%= 1 } else if src[cur] == op { d -%= 1 }
        }
        cur
    }

    private static fun scanRecvLeft(_ src: Span<u8>, dotPos: usize, limLo: usize) -> usize {
        var cur: usize = dotPos
        while cur > limLo && (src[cur -% 1] == ' ' || src[cur -% 1] == '\t') limit 256 { cur -%= 1 }
        if cur <= limLo { return dotPos }
        if src[cur -% 1] == ')' || src[cur -% 1] == ']' { cur = ExprMonadSynth.skipBalancedLeft(src, closePos: cur -% 1, limLo: limLo) }
        while cur > limLo && (ExprMonadSynth.isWordChar(src[cur -% 1]) || src[cur -% 1] == '.') limit 1024 { cur -%= 1 }
        if cur > limLo && src[cur -% 1] == '!' { cur -%= 1 }
        cur
    }

    private static fun sliceEq2(_ a: Span<u8>, aLo: usize, aHi: usize, _ b: Span<u8>, bLo: usize, bHi: usize) -> bool {
        let n: usize = aHi -% aLo
        if n != (bHi -% bLo) || aHi > a.count || bHi > b.count { return false }
        for k in 0..n { if a[aLo +% k] != b[bLo +% k] { return false } }
        true
    }

    private static fun matchThenSomeAt(_ src: Span<u8>, dotPos: usize, hi: usize, out3: inout Span<usize>) -> u32 {
        if !SynthCore.matchAt(src, at: dotPos, hi: hi, b".thenSome(") { return 0 }
        let rp: usize = SynthCore.findMatchingDelim(src, openIdx: dotPos +% 9, hi: hi, openCh: '(', closeCh: ')')
        if rp >= hi { return 0 }
        let aLo: usize = SynthCore.skipHorizWs(src, pos0: dotPos +% 10, hi: rp)
        let aHi: usize = SynthCore.trimEnd(src, lo: aLo, hi0: rp)
        if aHi <= aLo { return 0 }
        out3[0] = aLo
        out3[1] = aHi
        out3[2] = rp +% 1
        2
    }

    private static fun parseThenBrace(_ src: Span<u8>, p: usize, hi: usize, out3: inout Span<usize>) -> u32 {
        let isParen: bool = src[p] == '('
        let lb: usize = isParen ? SynthCore.skipHorizWs(src, pos0: p +% 1, hi: hi) : p
        let rb: usize = (lb < hi && src[lb] == '{') ? SynthCore.findMatchingDelim(src, openIdx: lb, hi: hi, openCh: '{', closeCh: '}') : hi
        if rb >= hi { return 0 }
        let bLo: usize = SynthCore.skipHorizWs(src, pos0: lb +% 1, hi: rb)
        let bHi: usize = SynthCore.trimEnd(src, lo: bLo, hi0: rb)
        let endPos: usize = isParen ? SynthCore.skipHorizWs(src, pos0: rb +% 1, hi: hi) : (rb +% 1)
        if bHi <= bLo || (isParen && (endPos >= hi || src[endPos] != ')')) { return 0 }
        out3[0] = bLo
        out3[1] = bHi
        out3[2] = isParen ? (endPos +% 1) : endPos
        1
    }

    private static fun matchThenCallAt(_ src: Span<u8>, dotPos: usize, hi: usize, out3: inout Span<usize>) -> u32 {
        let ts: u32 = ExprMonadSynth.matchThenSomeAt(src, dotPos: dotPos, hi: hi, &out3)
        if ts != 0 { return ts }
        if !SynthCore.matchAt(src, at: dotPos, hi: hi, b".then") || (dotPos +% 5 < hi && ExprMonadSynth.isWordChar(src[dotPos +% 5])) { return 0 }
        let p: usize = SynthCore.skipHorizWs(src, pos0: dotPos +% 5, hi: hi)
        p < hi ? ExprMonadSynth.parseThenBrace(src, p: p, hi: hi, &out3) : 0
    }

    private static fun isLowerRecvBeforeDot(_ src: Span<u8>, dotPos: usize, limLo: usize) -> bool {
        if dotPos <= limLo { return false }
        let prev: u8 = src[dotPos -% 1]
        if prev == ')' || prev == ']' { return true }
        if !ExprMonadSynth.isWordChar(prev) { return false }
        var p: usize = dotPos
        while p > limLo && ExprMonadSynth.isWordChar(src[p -% 1]) limit 512 { p -%= 1 }
        p < dotPos && !(src[p] >= 'A' && src[p] <= 'Z')
    }

    /// Returns `true` if `src[0..src.count]` references `Result` (so `.ok()`/`.err()` sugar applies).
    pub static fun fileMentionsResult(_ src: Span<u8>) -> bool {
        var i: usize = 0
        while i +% 6 <= src.count limit 524_288 {
            if src[i] == 'R' && SynthCore.matchAt(src, at: i, hi: src.count, b"Result") {
                let nx: usize = i +% 6
                if nx < src.count && (src[nx] == '<' || src[nx] == '.') { return true }
            }
            if src[i] == '.' && SynthCore.matchAt(src, at: i, hi: src.count, b".result") { return true }
            i +%= 1
        }
        false
    }

    private static fun tryRewriteInlineDot(
        _ src: Span<u8>, i: usize, cur: usize, hi: usize, hasResult: bool,
        out: inout Span<u8>, pos: inout Span<usize>, outChanged: inout Span<usize>
    ) -> usize {
        var t3 = Span<usize>(stack: 3)
        if ExprMonadSynth.matchThenCallAt(src, dotPos: i, hi: hi, &t3) != 0 {
            let rStart: usize = ExprMonadSynth.scanRecvLeft(src, dotPos: i, limLo: cur)
            let rEnd: usize = SynthCore.trimEnd(src, lo: rStart, hi0: i)
            if rEnd > rStart {
                SynthCore.pushSlice(src, lo: cur, hi: rStart, &out, &pos)
                SynthCore.pushBytes(b"((", &out, &pos)
                SynthCore.pushSlice(src, lo: rStart, hi: rEnd, &out, &pos)
                SynthCore.pushBytes(b") ? (", &out, &pos)
                SynthCore.pushSlice(src, lo: t3[0], hi: t3[1], &out, &pos)
                SynthCore.pushBytes(b") : nil)", &out, &pos)
                outChanged[0] = 1
                return t3[2]
            }
        }
        if hasResult && ExprMonadSynth.isLowerRecvBeforeDot(src, dotPos: i, limLo: cur) {
            if SynthCore.matchAt(src, at: i, hi: hi, b".ok()") {
                SynthCore.pushSlice(src, lo: cur, hi: i, &out, &pos)
                SynthCore.pushBytes(b".okValue()", &out, &pos)
                outChanged[0] = 1
                return i +% 5
            }
            if SynthCore.matchAt(src, at: i, hi: hi, b".err()") {
                SynthCore.pushSlice(src, lo: cur, hi: i, &out, &pos)
                SynthCore.pushBytes(b".errValue()", &out, &pos)
                outChanged[0] = 1
                return i +% 6
            }
        }
        0
    }

    /// Rewrites `flag.then { expr }`, `flag.thenSome(val)`, and `<res>.ok()`/`<res>.err()` within `src[lo..hi]`.
    pub static fun rewriteBoolAndResultOkErr(_ src: Span<u8>, lo: usize, hi: usize, hasResult: bool, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        var cur: usize = lo
        var i: usize = lo
        var ch = Span<usize>(stack: 1)
        while i < hi limit 16_384 {
            let b: u8 = src[i]
            if b == '/' && i +% 1 < hi && src[i +% 1] == '/' { break }
            if b == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: hi, ch: '"') +% 1
                continue }
            if b == '.' {
                let nxt: usize = ExprMonadSynth.tryRewriteInlineDot(src, i: i, cur: cur, hi: hi, hasResult: hasResult, &out, &pos, &ch)
                if nxt > 0 { cur = nxt
                    i = cur
                    continue }
            }
            i +%= 1
        }
        SynthCore.pushSlice(src, lo: cur, hi: hi, &out, &pos)
        ch[0] != 0
    }

    private static fun parseLhsType(_ src: Span<u8>, p0: usize, eqPos: usize, out2: inout Span<usize>) -> bool {
        if eqPos >= src.count || eqPos <= p0 +% 4 { return false }
        let colon: usize = SynthCore.findByte(src, from: p0 +% 4, hi: eqPos, ch: ':')
        if colon >= eqPos { return false }
        let tLo: usize = SynthCore.skipHorizWs(src, pos0: colon +% 1, hi: eqPos)
        let tHi: usize = SynthCore.trimEnd(src, lo: tLo, hi0: eqPos)
        if tHi <= tLo { return false }
        out2[0] = tLo
        out2[1] = tHi
        true
    }

    private static fun typeIsOptional(_ src: Span<u8>, tLo: usize, tHi: usize) -> bool {
        tHi > tLo && (src[tHi -% 1] == '?' || SynthCore.matchAt(src, at: tLo, hi: tHi, b"Optional<"))
    }

    private static fun typeIsResult(_ src: Span<u8>, tLo: usize, tHi: usize) -> bool {
        tHi > tLo +% 7 && SynthCore.matchAt(src, at: tLo, hi: tHi, b"Result<")
    }

    private static fun scanTypeEnd(_ src: Span<u8>, tLo: usize, le: usize) -> usize {
        var tHi: usize = tLo
        var d: usize = 0
        while tHi < le limit 1024 {
            let ch: u8 = src[tHi]
            if ch == '<' { d +%= 1 } else if ch == '>' && d > 0 { d -%= 1 }
            else if d == 0 && (ch == '=' || ch == ',' || ch == ')') { break }
            tHi +%= 1
        }
        SynthCore.trimEnd(src, lo: tLo, hi0: tHi)
    }

    private static fun scanDeclType(_ fullSrc: Span<u8>, before pos0: usize, _ stmt: Span<u8>, rLo: usize, rHi: usize, out2: inout Span<usize>) -> u32 {
        let scanLo: usize = pos0 > 8192 ? (pos0 -% 8192) : 0
        let rLen: usize = rHi -% rLo
        var p: usize = pos0
        while p > scanLo limit 8192 {
            p -%= 1
            if p +% rLen < pos0 && (p == 0 || !ExprMonadSynth.isWordChar(fullSrc[p -% 1])) && ExprMonadSynth.sliceEq2(fullSrc, aLo: p, aHi: p +% rLen, stmt, bLo: rLo, bHi: rHi) {
                let c: usize = SynthCore.skipHorizWs(fullSrc, pos0: p +% rLen, hi: pos0)
                if c < pos0 && fullSrc[c] == ':' {
                    let tLo: usize = SynthCore.skipHorizWs(fullSrc, pos0: c +% 1, hi: pos0)
                    let tHi: usize = ExprMonadSynth.scanTypeEnd(fullSrc, tLo: tLo, le: SynthCore.findByte(fullSrc, from: tLo, hi: pos0, ch: '\n'))
                    if ExprMonadSynth.typeIsResult(fullSrc, tLo: tLo, tHi: tHi) { out2[0] = tLo
                        out2[1] = tHi
                        return 2 }
                    if ExprMonadSynth.typeIsOptional(fullSrc, tLo: tLo, tHi: tHi) { out2[0] = tLo
                        out2[1] = tHi
                        return 1 }
                }
            }
        }
        0
    }

    private static fun parseMonadStage(_ src: Span<u8>, cur0: usize, le: usize, out5: inout Span<usize>) -> usize {
        var b4 = Span<usize>(stack: 4)
        var after: usize = ExprPipeFuse.parseStage(src, cur0: cur0, le: le, b".filter", &b4)
        var kind: usize = 1
        if after == 0 { after = ExprPipeFuse.parseStage(src, cur0: cur0, le: le, b".mapError", &b4)
            kind = 4 }
        if after == 0 { after = ExprPipeFuse.parseStage(src, cur0: cur0, le: le, b".map", &b4)
            kind = 2 }
        if after == 0 { after = ExprPipeFuse.parseStage(src, cur0: cur0, le: le, b".flatMap", &b4)
            kind = 3 }
        if after == 0 { after = ExprPipeFuse.parseStage(src, cur0: cur0, le: le, b".orElse", &b4)
            kind = 5 }
        if after == 0 { return 0 }
        out5[0] = kind
        out5[1] = b4[0]
        out5[2] = b4[1]
        out5[3] = b4[2]
        out5[4] = b4[3]
        after
    }

    private static fun scanRecvHead(_ src: Span<u8>, rhsLo: usize, le: usize) -> usize {
        if rhsLo >= le { return rhsLo }
        if src[rhsLo] == '(' {
            let rp: usize = SynthCore.findMatchingDelim(src, openIdx: rhsLo, hi: le, openCh: '(', closeCh: ')')
            return rp < le ? (rp +% 1) : rhsLo
        }
        var cur: usize = SynthCore.scanIdentEnd(src, pos0: rhsLo, hi: le)
        if cur <= rhsLo { return rhsLo }
        if cur < le && src[cur] == '(' {
            let rp: usize = SynthCore.findMatchingDelim(src, openIdx: cur, hi: le, openCh: '(', closeCh: ')')
            if rp < le { cur = rp +% 1 }
        }
        if SynthCore.matchAt(src, at: cur, hi: le, b".okValue()") { cur +%= 10 }
        else if SynthCore.matchAt(src, at: cur, hi: le, b".errValue()") { cur +%= 11 }
        cur
    }

    private static fun recvLooksOptional(_ stmt: Span<u8>, rLo: usize, rHi: usize) -> bool {
        if rHi < rLo +% 6 { return false }
        SynthCore.matchAt(stmt, at: rHi -% 6, hi: rHi, b": nil)")
            || (rHi >= rLo +% 10 && SynthCore.matchAt(stmt, at: rHi -% 10, hi: rHi, b".okValue()"))
            || (rHi >= rLo +% 11 && SynthCore.matchAt(stmt, at: rHi -% 11, hi: rHi, b".errValue()"))
    }

    private static fun lookupDeclKind(_ fullSrc: Span<u8>, declPos: usize, _ stmt: Span<u8>, rLo: usize, rHi: usize, declT: inout Span<usize>) -> u32 {
        (rHi > rLo && ExprMonadSynth.isWordChar(stmt[rLo])) ? ExprMonadSynth.scanDeclType(fullSrc, before: declPos, stmt, rLo: rLo, rHi: rHi, &declT) : 0
    }

    private static fun classifyMonadKind(
        _ fullSrc: Span<u8>, declPos: usize, _ stmt: Span<u8>, _ hd: Span<usize>,
        flags: usize, resTyOut: inout Span<usize>
    ) -> u32 {
        var lhsT = Span<usize>(stack: 2)
        let hasLhs: bool = ExprMonadSynth.parseLhsType(stmt, p0: hd[0], eqPos: hd[1], &lhsT)
        if hasLhs && ExprMonadSynth.typeIsResult(stmt, tLo: lhsT[0], tHi: lhsT[1]) {
            resTyOut[0] = lhsT[0]
            resTyOut[1] = lhsT[1]
            resTyOut[2] = 1
            return 2
        }
        var declT = Span<usize>(stack: 2)
        let declK: u32 = ExprMonadSynth.lookupDeclKind(fullSrc, declPos: declPos, stmt, rLo: hd[2], rHi: hd[3], &declT)
        if (flags & 2) != 0 || declK == 2 {
            resTyOut[0] = declT[0]
            resTyOut[1] = declT[1]
            resTyOut[2] = 0
            return declK == 2 ? 2 : 0
        }
        if (flags & 5) != 0 || declK == 1 || ExprMonadSynth.recvLooksOptional(stmt, rLo: hd[2], rHi: hd[3]) { return 1 }
        (hasLhs && ExprMonadSynth.typeIsOptional(stmt, tLo: lhsT[0], tHi: lhsT[1])) ? 1 : 0
    }

    private static fun emitMonadTail(_ stmt: Span<u8>, _ hd: Span<usize>, le: usize, varBase: Span<u8>, id: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let p0: usize = hd[0]
        let eqPos: usize = hd[1]
        let tailLo: usize = hd[4]
        if eqPos == 0xFFFF_FFFF { SynthCore.pushSlice(stmt, lo: 0, hi: p0, &out, &pos) }
        else if eqPos == 0xFFFF_FFFE { SynthCore.pushSlice(stmt, lo: 0, hi: p0, &out, &pos)
            SynthCore.pushBytes(b"return ", &out, &pos) }
        else { SynthCore.pushSlice(stmt, lo: 0, hi: eqPos +% 1, &out, &pos)
            SynthCore.pushByte(' ', &out, &pos) }
        ExprPipeFuse.pushScopedVar(varBase, id: id, &out, &pos)
        if tailLo < le {
            if stmt[tailLo] != '.' { SynthCore.pushByte(' ', &out, &pos) }
            SynthCore.pushSlice(stmt, lo: tailLo, hi: le, &out, &pos)
        }
    }

    private static fun emitOptChain(
        _ stmt: Span<u8>, _ hd: Span<usize>, le: usize, stageCnt: usize, _ st: Span<usize>,
        id: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var lhsT = Span<usize>(stack: 2)
        let useExplicitLhs: bool = stageCnt == 1 && st[0] != 1 && ExprMonadSynth.parseLhsType(stmt, p0: hd[0], eqPos: hd[1], &lhsT) && ExprMonadSynth.typeIsOptional(stmt, tLo: lhsT[0], tHi: lhsT[1])
        SynthCore.pushSlice(stmt, lo: 0, hi: hd[0], &out, &pos)
        SynthCore.pushBytes(b"var ", &out, &pos)
        ExprPipeFuse.pushScopedVar(b"__al_om", id: id, &out, &pos)
        if useExplicitLhs {
            SynthCore.pushBytes(b": ", &out, &pos)
            SynthCore.pushSlice(stmt, lo: lhsT[0], hi: lhsT[1], &out, &pos)
            SynthCore.pushBytes(b" = nil\n", &out, &pos)
        } else {
            SynthCore.pushBytes(b" = ", &out, &pos)
            SynthCore.pushSlice(stmt, lo: hd[2], hi: hd[3], &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
        }
        for s in 0..stageCnt {
            let k: usize = st[s *% 5]
            var vBuf = Span<u8>(stack: 64)
            var vPos = Span<usize>(stack: 1)
            ExprPipeFuse.pushScopedVar(b"__al_ov", id: id *% 32 +% s, &vBuf, &vPos)
            let vN: Span<u8> = vBuf[0..vPos[0]]
            SynthCore.pushBytes(b"if let ", &out, &pos)
            SynthCore.pushBytes(vN, &out, &pos)
            SynthCore.pushBytes(b" = ", &out, &pos)
            if useExplicitLhs { SynthCore.pushSlice(stmt, lo: hd[2], hi: hd[3], &out, &pos) } else { ExprPipeFuse.pushScopedVar(b"__al_om", id: id, &out, &pos) }
            SynthCore.pushBytes(k == 1 ? b" { if !(" : b" { ", &out, &pos)
            if k != 1 { ExprPipeFuse.pushScopedVar(b"__al_om", id: id, &out, &pos)
                SynthCore.pushBytes(b" = (", &out, &pos) }
            ExprPipeFuse.pushSubstElem2(stmt, bLo: st[s *% 5 +% 3], bHi: st[s *% 5 +% 4], pLo: st[s *% 5 +% 1], pHi: st[s *% 5 +% 2], e0: vN, e1: vN, &out, &pos)
            if k == 1 { SynthCore.pushBytes(b") { ", &out, &pos)
                ExprPipeFuse.pushScopedVar(b"__al_om", id: id, &out, &pos)
                SynthCore.pushBytes(b" = nil } }\n", &out, &pos) }
            else { SynthCore.pushBytes(b") }\n", &out, &pos) }
        }
        ExprMonadSynth.emitMonadTail(stmt, hd, le: le, varBase: b"__al_om", id: id, &out, &pos)
    }

    private static fun emitResStage(_ stmt: Span<u8>, _ st: Span<usize>, off: usize, id: usize, s: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let k: usize = st[off]
        let pLo: usize = st[off +% 1]
        let pHi: usize = st[off +% 2]
        let isWild: bool = pHi == pLo +% 1 && stmt[pLo] == '_'
        var vBuf = Span<u8>(stack: 64)
        var vPos = Span<usize>(stack: 1)
        ExprPipeFuse.pushScopedVar(b"__al_rv", id: id *% 32 +% s, &vBuf, &vPos)
        let vN: Span<u8> = vBuf[0..vPos[0]]
        SynthCore.pushBytes(b"switch ", &out, &pos)
        ExprPipeFuse.pushScopedVar(b"__al_rm", id: id, &out, &pos)
        SynthCore.pushBytes(b" {\n", &out, &pos)
        let onOk: bool = k == 2 || k == 3
        SynthCore.pushBytes(onOk ? b"case .ok(" : b"case .err(", &out, &pos)
        if isWild { SynthCore.pushByte('_', &out, &pos) } else { SynthCore.pushBytes(vN, &out, &pos) }
        SynthCore.pushBytes(b") { ", &out, &pos)
        ExprPipeFuse.pushScopedVar(b"__al_rm", id: id, &out, &pos)
        SynthCore.pushBytes(k == 2 ? b" = Result.ok(" : (k == 4 ? b" = Result.err(" : b" = ("), &out, &pos)
        if isWild { SynthCore.pushSlice(stmt, lo: st[off +% 3], hi: st[off +% 4], &out, &pos) }
        else { ExprPipeFuse.pushSubstElem2(stmt, bLo: st[off +% 3], bHi: st[off +% 4], pLo: pLo, pHi: pHi, e0: vN, e1: vN, &out, &pos) }
        SynthCore.pushBytes(b") }\n", &out, &pos)
        SynthCore.pushBytes(onOk ? b"case .err(_) { }\n}\n" : b"case .ok(_) { }\n}\n", &out, &pos)
    }

    private static fun emitResChain(
        _ fullSrc: Span<u8>, _ stmt: Span<u8>, _ hd: Span<usize>, le: usize, stageCnt: usize,
        _ st: Span<usize>, _ resTy: Span<usize>, id: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushSlice(stmt, lo: 0, hi: hd[0], &out, &pos)
        SynthCore.pushBytes(b"var ", &out, &pos)
        ExprPipeFuse.pushScopedVar(b"__al_rm", id: id, &out, &pos)
        SynthCore.pushBytes(b": ", &out, &pos)
        if resTy[2] != 0 { SynthCore.pushSlice(stmt, lo: resTy[0], hi: resTy[1], &out, &pos) }
        else { SynthCore.pushSlice(fullSrc, lo: resTy[0], hi: resTy[1], &out, &pos) }
        SynthCore.pushBytes(b" = ", &out, &pos)
        SynthCore.pushSlice(stmt, lo: hd[2], hi: hd[3], &out, &pos)
        SynthCore.pushByte('\n', &out, &pos)
        for s in 0..stageCnt { ExprMonadSynth.emitResStage(stmt, st, off: s *% 5, id: id, s: s, &out, &pos) }
        ExprMonadSynth.emitMonadTail(stmt, hd, le: le, varBase: b"__al_rm", id: id, &out, &pos)
    }

    private static fun parseStmtHead(_ stmt: Span<u8>, le: usize, out5: inout Span<usize>) -> bool {
        let p0: usize = SynthCore.skipHorizWs(stmt, pos0: 0, hi: le)
        var rhsLo: usize = p0
        var eqPos: usize = 0xFFFF_FFFF
        if SynthCore.matchAt(stmt, at: p0, hi: le, b"let ") || SynthCore.matchAt(stmt, at: p0, hi: le, b"var ") {
            let eq: usize = SynthCore.findByte(stmt, from: p0 +% 4, hi: le, ch: '=')
            if eq >= le || (eq +% 1 < le && stmt[eq +% 1] == '=') { return false }
            eqPos = eq
            rhsLo = SynthCore.skipHorizWs(stmt, pos0: eq +% 1, hi: le)
        } else if SynthCore.matchAt(stmt, at: p0, hi: le, b"return ") {
            eqPos = 0xFFFF_FFFE
            rhsLo = SynthCore.skipHorizWs(stmt, pos0: p0 +% 7, hi: le)
        }
        let rHi: usize = ExprMonadSynth.scanRecvHead(stmt, rhsLo: rhsLo, le: le)
        if rHi <= rhsLo { return false }
        out5[0] = p0
        out5[1] = eqPos
        out5[2] = rhsLo
        out5[3] = rHi
        true
    }

    private static fun isValidTail(_ stmt: Span<u8>, tailLo: usize, le: usize) -> bool {
        tailLo >= le || SynthCore.matchAt(stmt, at: tailLo, hi: le, b"??")
            || (stmt[tailLo] == '.' && (SynthCore.matchAt(stmt, at: tailLo, hi: le, b".okValue()")
                || SynthCore.matchAt(stmt, at: tailLo, hi: le, b".errValue()")
                || SynthCore.matchAt(stmt, at: tailLo, hi: le, b".getOr(")))
    }

    private static fun collectMonadStages(_ stmt: Span<u8>, cur0: usize, stmtLen: usize, st: inout Span<usize>, meta3: inout Span<usize>) -> usize {
        var stageCnt: usize = 0
        var cur: usize = cur0
        var flags: usize = 0
        for _step in 0..32 {
            var s5 = Span<usize>(stack: 5)
            let nxt: usize = ExprMonadSynth.parseMonadStage(stmt, cur0: cur, le: stmtLen, &s5)
            if nxt == 0 { break }
            if s5[0] == 1 { flags = flags | 1 }
            if s5[0] == 4 || s5[0] == 5 { flags = flags | 2 }
            for j in 0..5 { st[stageCnt *% 5 +% j] = s5[j] }
            stageCnt +%= 1
            cur = nxt
        }
        meta3[0] = stageCnt
        meta3[1] = cur
        meta3[2] = flags
        stageCnt
    }

    /// Tries to lower a single- or multi-line `Optional` or `Result` monadic closure chain statement.
    pub static fun tryExpandMonadStmt(
        _ fullSrc: Span<u8>, declPos: usize, _ stmt: Span<u8>, stmtLen: usize,
        idBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool {
        var hd = Span<usize>(stack: 5)
        if !ExprMonadSynth.parseStmtHead(stmt, le: stmtLen, &hd) { return false }
        var st = Span<usize>(stack: 160)
        var meta = Span<usize>(stack: 3)
        let stageCnt: usize = ExprMonadSynth.collectMonadStages(stmt, cur0: hd[3], stmtLen: stmtLen, &st, &meta)
        if stageCnt == 0 { return false }
        let tailLo: usize = ExprPipeFuse.skipWsNl(stmt, pos0: meta[1], hi: stmtLen)
        if !ExprMonadSynth.isValidTail(stmt, tailLo: tailLo, le: stmtLen) { return false }
        let flags: usize = (tailLo < stmtLen && SynthCore.matchAt(stmt, at: tailLo, hi: stmtLen, b"??")) ? (meta[2] | 4) : meta[2]
        hd[4] = tailLo
        var resTy = Span<usize>(stack: 3)
        let mk: u32 = ExprMonadSynth.classifyMonadKind(fullSrc, declPos: declPos, stmt, hd, flags: flags, &resTy)
        if mk == 0 { return false }
        let id: usize = idBox[0]
        idBox[0] = id +% 1
        if mk == 1 { ExprMonadSynth.emitOptChain(stmt, hd, le: stmtLen, stageCnt: stageCnt, st, id: id, &out, &pos) }
        else { ExprMonadSynth.emitResChain(fullSrc, stmt, hd, le: stmtLen, stageCnt: stageCnt, st, resTy, id: id, &out, &pos) }
        true
    }

    /// Fast dot-trigger check for `ExprOpSynth.matchesTriggerAt` and `containsOpOrTrailingSugar`.
    pub static fun matchesDotTriggerAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        var t3 = Span<usize>(stack: 3)
        if ExprMonadSynth.matchThenCallAt(src, dotPos: i, hi: end, &t3) != 0 { return true }
        if SynthCore.matchAt(src, at: i, hi: end, b".ok()") || SynthCore.matchAt(src, at: i, hi: end, b".err()") { return true }
        SynthCore.matchAt(src, at: i, hi: end, b".flatMap") || SynthCore.matchAt(src, at: i, hi: end, b".mapError") || SynthCore.matchAt(src, at: i, hi: end, b".orElse")
    }
}

test "ExprMonadSynth lowers bool.then/thenSome, Optional chains, and Result combinators" {
    let src: Span<u8> = b"let x: i64 = isReady.then { compute() } ?? 0\nlet y: i64? = opt.filter { $0 > 0 }.map { $0 *% 2 }\n"
    var out = Span<u8>(heap: 1024)
    var pos = Span<usize>(stack: 1)
    expect(ExprMonadSynth.rewriteBoolAndResultOkErr(src, lo: 0, hi: 44, hasResult: false, &out, &pos))
    var idBox = Span<usize>(stack: 1)
    let st: Span<u8> = src[45..(src.count -% 1)]
    expect(ExprMonadSynth.tryExpandMonadStmt(src, declPos: 45, st, stmtLen: st.count, &idBox, &out, &pos))
    expect(pos[0] > 80)
}
