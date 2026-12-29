/// Universal Single- & Multi-Line Collection Pipeline Fusion (`BSOTA-54` W74-C, `t1014`, `proven mod`).
///
/// Fuses `<recv>[.iter()][.filter { ... }][.map { ... }]<terminal>` (both single-line and multi-line)
/// across ALL 9 terminals — `.fold(init, op)` / `.fold(init) { ... }`, `.sum()`, `.count()`,
/// `.any { ... }`, `.all { ... }`, `.find { ... }`, `.firstIndex { ... }`, `.forEach { ... }`,
/// and `.collectInto(&out)` (plus optional trailing `?? fallback`) — into a single zero-allocation
/// stack `for` loop with direct outer-local capture (`effects no_alloc, no_recursion` safe, `0` leaks).
proven mod compiler.emit.expr_pipe_fuse

use compiler.emit.synth_core

/// Zero-alloc single- & multi-line collection pipeline fusion helper for `ExprCaptureSynth`.
pub struct ExprPipeFuse {
    private static fun isOpGlyph(_ b: u8) -> bool {
        if b < 33 || b > 126 { return false }
        let lo: u64 = 0x7000_AC62_0000_0000
        let hi: u64 = 0x5000_0000_4000_0000
        b < 64 ? (((lo >> (b as u64)) & 1) != 0) : (((hi >> ((b -% 64) as u64)) & 1) != 0)
    }
    pub static fun isIdentChar(_ b: u8) -> bool { (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' }
    pub static fun skipWsNl(_ src: Span<u8>, pos0: usize, hi: usize) -> usize {
        var p: usize = pos0
        while p < hi && (src[p] == ' ' || src[p] == '\t' || src[p] == '\n' || src[p] == '\r') limit 16_384 { p +%= 1 }
        p
    }
    pub static fun pushScopedVar(_ base: Span<u8>, id: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(base, &out, &pos)
        SynthCore.pushUsize(id, &out, &pos) }
    private static fun isBuiltinWord(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.eqWord(src, lo: lo, hi: hi, b"true") || SynthCore.eqWord(src, lo: lo, hi: hi, b"false")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"nil") || SynthCore.eqWord(src, lo: lo, hi: hi, b"as")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"in") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i64")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"u64") || SynthCore.eqWord(src, lo: lo, hi: hi, b"usize")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"bool") || SynthCore.eqWord(src, lo: lo, hi: hi, b"f64")
    }
    private static fun bodyUsesOuterIdent(_ src: Span<u8>, bodyLo: usize, bodyHi: usize, pLo: usize, pHi: usize) -> bool {
        var i: usize = bodyLo
        while i < bodyHi limit 4096 {
            let b: u8 = src[i]
            if b == '$' { i +%= 2
                continue }
            if (b >= 'a' && b <= 'z') || b == '_' {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: bodyHi)
                let isParam: bool = pHi > pLo && SynthCore.sliceEq(src, aLo: i, aHi: ne, bLo: pLo, bHi: pHi)
                if !isParam && !(i > bodyLo && src[i -% 1] == '.') && !(ne < bodyHi && src[ne] == '(') && !ExprPipeFuse.isBuiltinWord(src, lo: i, hi: ne) { return true }
                i = ne
                continue
            }
            i +%= 1
        }
        false
    }
    /// Parses `{ [param in] body }` inside `src[lb..=rb]` into `out4 = [pLo, pHi, bLo, bHi]`.
    pub static fun parseClosureBodyParts(_ src: Span<u8>, lb: usize, rb: usize, out4: inout Span<usize>) -> bool {
        var inPos: usize = rb
        var i: usize = lb +% 1
        while i +% 3 < rb limit 2048 {
            if SynthCore.matchAt(src, at: i, hi: rb, b" in ") { inPos = i
                break }
            i +%= 1
        }
        let bStart: usize = inPos < rb ? (inPos +% 4) : (lb +% 1)
        let bLo: usize = ExprPipeFuse.skipWsNl(src, pos0: bStart, hi: rb)
        let bHi: usize = SynthCore.trimEnd(src, lo: bLo, hi0: rb)
        if bHi <= bLo { return false }
        if inPos < rb {
            let pLo: usize = ExprPipeFuse.skipWsNl(src, pos0: lb +% 1, hi: inPos)
            let pHi: usize = SynthCore.trimEnd(src, lo: pLo, hi0: inPos)
            if pHi <= pLo { return false }
            out4[0] = pLo
            out4[1] = pHi
        } else {
            out4[0] = 0
            out4[1] = 0
        }
        out4[2] = bLo
        out4[3] = bHi
        true
    }
    private static fun matchesParamAt(_ src: Span<u8>, at i: usize, bLo: usize, bHi: usize, pLo: usize, pHi: usize) -> usize {
        if pHi <= pLo || !ExprPipeFuse.isIdentChar(src[i]) { return 0 }
        if i > bLo && (ExprPipeFuse.isIdentChar(src[i -% 1]) || src[i -% 1] == '.') { return 0 }
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: bHi)
        SynthCore.sliceEq(src, aLo: i, aHi: ne, bLo: pLo, bHi: pHi) ? ne : 0
    }
    /// Substitutes `$0`/`$1` (or named `pLo..pHi`) inside `src[bLo..bHi]` with `(e0, e1)`.
    pub static fun pushSubstElem2(_ src: Span<u8>, bLo: usize, bHi: usize, pLo: usize, pHi: usize, e0: Span<u8>, e1: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = bLo
        while i < bHi limit 8192 {
            if pHi <= pLo && src[i] == '$' && i +% 1 < bHi && (src[i +% 1] == '0' || src[i +% 1] == '1') {
                SynthCore.pushBytes(src[i +% 1] == '0' ? e0 : e1, &out, &pos)
                i +%= 2
                continue
            }
            let ne: usize = ExprPipeFuse.matchesParamAt(src, at: i, bLo: bLo, bHi: bHi, pLo: pLo, pHi: pHi)
            if ne > 0 { SynthCore.pushBytes(e0, &out, &pos)
                i = ne
                continue }
            SynthCore.pushByte(src[i], &out, &pos)
            i +%= 1
        }
    }
    /// Parses `.tag { ... }` or `.tag({ ... })` starting at `cur0`, returning the position past the stage (`0` if no match).
    pub static fun parseStage(_ src: Span<u8>, cur0: usize, le: usize, _ tag: Span<u8>, outBody: inout Span<usize>) -> usize {
        let cur: usize = ExprPipeFuse.skipWsNl(src, pos0: cur0, hi: le)
        if !SynthCore.matchAt(src, at: cur, hi: le, tag) { return 0 }
        let p: usize = ExprPipeFuse.skipWsNl(src, pos0: cur +% tag.count, hi: le)
        if p >= le { return 0 }
        let isParen: bool = src[p] == '('
        let lb: usize = isParen ? ExprPipeFuse.skipWsNl(src, pos0: p +% 1, hi: le) : p
        if lb >= le || src[lb] != '{' { return 0 }
        let rb: usize = SynthCore.findMatchingDelim(src, openIdx: lb, hi: le, openCh: '{', closeCh: '}')
        if rb >= le || !ExprPipeFuse.parseClosureBodyParts(src, lb: lb, rb: rb, &outBody) { return 0 }
        if !isParen { return rb +% 1 }
        let rp: usize = ExprPipeFuse.skipWsNl(src, pos0: rb +% 1, hi: le)
        (rp < le && src[rp] == ')') ? (rp +% 1) : 0
    }
    private static fun parseFoldCall(_ src: Span<u8>, cur0: usize, le: usize, outFold: inout Span<usize>) -> usize {
        let cur: usize = ExprPipeFuse.skipWsNl(src, pos0: cur0, hi: le)
        if !SynthCore.matchAt(src, at: cur, hi: le, b".fold(") { return 0 }
        let rp: usize = SynthCore.findMatchingDelim(src, openIdx: cur +% 5, hi: le, openCh: '(', closeCh: ')')
        if rp >= le { return 0 }
        let cm: usize = SynthCore.findByte(src, from: cur +% 6, hi: rp, ch: ',')
        let lim: usize = cm < rp ? cm : rp
        var initLo: usize = SynthCore.skipHorizWs(src, pos0: cur +% 6, hi: lim)
        if SynthCore.matchAt(src, at: initLo, hi: lim, b"init:") { initLo = SynthCore.skipHorizWs(src, pos0: initLo +% 5, hi: lim) }
        let initHi: usize = SynthCore.trimEnd(src, lo: initLo, hi0: lim)
        if initHi <= initLo { return 0 }
        outFold[0] = initLo
        outFold[1] = initHi
        if cm < rp {
            let fnLo: usize = SynthCore.skipHorizWs(src, pos0: cm +% 1, hi: rp)
            let fnHi: usize = SynthCore.trimEnd(src, lo: fnLo, hi0: rp)
            if fnHi <= fnLo { return 0 }
            outFold[2] = fnLo
            outFold[3] = fnHi
            return rp +% 1
        }
        let lb: usize = ExprPipeFuse.skipWsNl(src, pos0: rp +% 1, hi: le)
        let rb: usize = (lb < le && src[lb] == '{') ? SynthCore.findMatchingDelim(src, openIdx: lb, hi: le, openCh: '{', closeCh: '}') : le
        var fb = Span<usize>(stack: 4)
        if rb >= le || !ExprPipeFuse.parseClosureBodyParts(src, lb: lb, rb: rb, &fb) { return 0 }
        outFold[2] = fb[2]
        outFold[3] = fb[3]
        rb +% 1
    }
    private static fun parseCollectIntoCall(_ src: Span<u8>, cur0: usize, le: usize, outArg: inout Span<usize>) -> usize {
        let cur: usize = ExprPipeFuse.skipWsNl(src, pos0: cur0, hi: le)
        if !SynthCore.matchAt(src, at: cur, hi: le, b".collectInto(") { return 0 }
        let rp: usize = SynthCore.findMatchingDelim(src, openIdx: cur +% 12, hi: le, openCh: '(', closeCh: ')')
        if rp >= le { return 0 }
        var aLo: usize = SynthCore.skipHorizWs(src, pos0: cur +% 13, hi: rp)
        if aLo < rp && src[aLo] == '&' { aLo = SynthCore.skipHorizWs(src, pos0: aLo +% 1, hi: rp) }
        let aHi: usize = SynthCore.trimEnd(src, lo: aLo, hi0: rp)
        if aHi <= aLo { return 0 }
        outArg[0] = aLo
        outArg[1] = aHi
        rp +% 1
    }
    private static fun parseTerminalClosure(_ src: Span<u8>, cur: usize, le: usize, tParts: inout Span<usize>, outKind: inout Span<usize>) -> usize {
        var after: usize = ExprPipeFuse.parseStage(src, cur0: cur, le: le, b".any", &tParts)
        if after > 0 { outKind[0] = 4
            return after }
        after = ExprPipeFuse.parseStage(src, cur0: cur, le: le, b".all", &tParts)
        if after > 0 { outKind[0] = 5
            return after }
        after = ExprPipeFuse.parseStage(src, cur0: cur, le: le, b".find", &tParts)
        if after > 0 { outKind[0] = 6
            return after }
        after = ExprPipeFuse.parseStage(src, cur0: cur, le: le, b".firstIndex", &tParts)
        if after > 0 { outKind[0] = 7
            return after }
        after = ExprPipeFuse.parseStage(src, cur0: cur, le: le, b".forEach", &tParts)
        if after > 0 { outKind[0] = 8
            return after }
        0
    }
    private static fun parseTerminal(_ src: Span<u8>, cur0: usize, le: usize, tParts: inout Span<usize>, outKind: inout Span<usize>) -> usize {
        let cur: usize = ExprPipeFuse.skipWsNl(src, pos0: cur0, hi: le)
        let afterFold: usize = ExprPipeFuse.parseFoldCall(src, cur0: cur, le: le, &tParts)
        if afterFold > 0 { outKind[0] = 1
            return afterFold }
        if SynthCore.matchAt(src, at: cur, hi: le, b".sum()") { outKind[0] = 2
            return cur +% 6 }
        if SynthCore.matchAt(src, at: cur, hi: le, b".count()") { outKind[0] = 3
            return cur +% 8 }
        let afterCl: usize = ExprPipeFuse.parseTerminalClosure(src, cur: cur, le: le, &tParts, &outKind)
        if afterCl > 0 { return afterCl }
        let afterCol: usize = ExprPipeFuse.parseCollectIntoCall(src, cur0: cur, le: le, &tParts)
        if afterCol > 0 { outKind[0] = 9
            return afterCol }
        0
    }
    /// Extends a line across up to 32 continuation lines beginning with `.` (for multi-line pipelines).
    pub static fun extendMultiLineStmt(_ src: Span<u8>, firstLe: usize, maxEnd: usize) -> usize {
        var curLe: usize = firstLe
        for _step in 0..32 {
            if curLe >= maxEnd { break }
            let nextLo: usize = curLe +% 1
            let nextLe: usize = SynthCore.findByte(src, from: nextLo, hi: maxEnd, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: nextLo, hi: nextLe)
            if p >= nextLe || src[p] != '.' { break }
            curLe = nextLe
        }
        curLe
    }
    private static fun isValidRecv(_ src: Span<u8>, rhsLo: usize, recvHi: usize, le: usize) -> bool { recvHi > rhsLo && !(src[rhsLo] >= 'A' && src[rhsLo] <= 'Z') && recvHi < le && (src[recvHi] == '.' || src[recvHi] == '\n') }
    private static fun parseAssignPrefix(_ src: Span<u8>, lineLo: usize, le: usize, hdr8: inout Span<usize>) -> bool {
        let p0: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: le)
        var rhsLo: usize = p0
        var eqPos: usize = 0xFFFF_FFFF
        if SynthCore.matchAt(src, at: p0, hi: le, b"let ") || SynthCore.matchAt(src, at: p0, hi: le, b"var ") {
            let eq: usize = SynthCore.findByte(src, from: p0 +% 4, hi: le, ch: '=')
            if eq >= le || (eq +% 1 < le && src[eq +% 1] == '=') { return false }
            eqPos = eq
            rhsLo = SynthCore.skipHorizWs(src, pos0: eq +% 1, hi: le)
        } else if SynthCore.matchAt(src, at: p0, hi: le, b"return ") {
            eqPos = 0xFFFF_FFFE
            rhsLo = SynthCore.skipHorizWs(src, pos0: p0 +% 7, hi: le)
        }
        let recvHi: usize = SynthCore.scanIdentEnd(src, pos0: rhsLo, hi: le)
        if !ExprPipeFuse.isValidRecv(src, rhsLo: rhsLo, recvHi: recvHi, le: le) { return false }
        let afterDot: usize = ExprPipeFuse.skipWsNl(src, pos0: recvHi, hi: le)
        if afterDot >= le || src[afterDot] != '.' { return false }
        hdr8[0] = p0
        hdr8[1] = eqPos
        hdr8[2] = rhsLo
        hdr8[3] = recvHi
        true
    }
    private static fun stageHasCap(_ src: Span<u8>, has: bool, _ parts: Span<usize>) -> bool {
        has && ExprPipeFuse.bodyUsesOuterIdent(src, bodyLo: parts[2], bodyHi: parts[3], pLo: parts[0], pHi: parts[1])
    }
    private static fun shouldFuseParsedPipe(_ src: Span<u8>, hasIter: bool, hasF: bool, hasM: bool, kind: usize, _ fP: Span<usize>, _ mP: Span<usize>) -> bool {
        if !(hasF || hasM || (kind >= 4 && kind <= 8)) { return false }
        !hasIter || kind != 1 || ExprPipeFuse.stageHasCap(src, has: hasF, fP) || ExprPipeFuse.stageHasCap(src, has: hasM, mP)
    }
    private static fun parsePipeTail(_ src: Span<u8>, afterT: usize, le: usize, kind: usize, hasIter: bool, hasF: bool, hasM: bool, _ fP: Span<usize>, _ mP: Span<usize>, hdr8: inout Span<usize>) -> bool {
        let tailPos: usize = SynthCore.skipHorizWs(src, pos0: afterT, hi: le)
        let hasCoal: bool = (kind == 6 || kind == 7) && SynthCore.matchAt(src, at: tailPos, hi: le, b"??")
        if (tailPos < le && !hasCoal) || !ExprPipeFuse.shouldFuseParsedPipe(src, hasIter: hasIter, hasF: hasF, hasM: hasM, kind: kind, fP, mP) { return false }
        hdr8[4] = (hasF ? 1 : 0) | (hasM ? 2 : 0)
        hdr8[5] = kind
        hdr8[6] = hasCoal ? tailPos : le
        hdr8[7] = hasIter ? 1 : 0
        true
    }
    /// Parses a fusable single- or multi-line collection pipeline into `(hdr8, fP, mP, tP)`.
    pub static fun parsePipeHeader(_ src: Span<u8>, lineLo: usize, le: usize, hdr8: inout Span<usize>, fP: inout Span<usize>, mP: inout Span<usize>, tP: inout Span<usize>) -> bool {
        if !ExprPipeFuse.parseAssignPrefix(src, lineLo: lineLo, le: le, &hdr8) { return false }
        var cur: usize = ExprPipeFuse.skipWsNl(src, pos0: hdr8[3], hi: le)
        let hasIter: bool = SynthCore.matchAt(src, at: cur, hi: le, b".iter()")
        if hasIter { cur +%= 7 }
        let afterF: usize = ExprPipeFuse.parseStage(src, cur0: cur, le: le, b".filter", &fP)
        if afterF > 0 { cur = afterF }
        let afterM: usize = ExprPipeFuse.parseStage(src, cur0: cur, le: le, b".map", &mP)
        if afterM > 0 { cur = afterM }
        var tk = Span<usize>(stack: 1)
        let afterT: usize = ExprPipeFuse.parseTerminal(src, cur0: cur, le: le, &tP, &tk)
        afterT > 0 && ExprPipeFuse.parsePipeTail(src, afterT: afterT, le: le, kind: tk[0], hasIter: hasIter, hasF: afterF > 0, hasM: afterM > 0, fP, mP, &hdr8)
    }
    private static fun parseGenericElemType(_ src: Span<u8>, tLo: usize, lim: usize, out2: inout Span<usize>) -> bool {
        let lt: usize = SynthCore.findByte(src, from: tLo, hi: lim, ch: '<')
        let gt: usize = lt < lim ? SynthCore.findByte(src, from: lt +% 1, hi: lim, ch: '>') : lim
        if gt < lim && gt > lt +% 1 && lt -% tLo <= 10 { out2[0] = lt +% 1
            out2[1] = gt
            return true }
        if tLo < lim && src[tLo] == '[' {
            let rb: usize = SynthCore.findByte(src, from: tLo +% 1, hi: lim, ch: ']')
            if rb < lim && rb > tLo +% 1 { out2[0] = tLo +% 1
                out2[1] = rb
                return true }
        }
        false
    }
    private static fun findRecvElemType(_ src: Span<u8>, before pos0: usize, rLo: usize, rHi: usize, out2: inout Span<usize>) -> bool {
        let scanLo: usize = pos0 > 8192 ? (pos0 -% 8192) : 0
        let rLen: usize = rHi -% rLo
        var p: usize = pos0
        while p > scanLo limit 8192 {
            p -%= 1
            if p +% rLen < pos0 && (p == 0 || !ExprPipeFuse.isIdentChar(src[p -% 1])) && SynthCore.sliceEq(src, aLo: p, aHi: p +% rLen, bLo: rLo, bHi: rHi) {
                let c: usize = SynthCore.skipHorizWs(src, pos0: p +% rLen, hi: pos0)
                if c < pos0 && src[c] == ':' && ExprPipeFuse.parseGenericElemType(src, tLo: SynthCore.skipHorizWs(src, pos0: c +% 1, hi: pos0), lim: pos0, &out2) { return true }
            }
        }
        false
    }
    private static fun varIsArray(_ src: Span<u8>, before pos0: usize, vLo: usize, vHi: usize) -> bool {
        let scanLo: usize = pos0 > 8192 ? (pos0 -% 8192) : 0
        let vLen: usize = vHi -% vLo
        var p: usize = pos0
        while p > scanLo limit 8192 {
            p -%= 1
            if p +% vLen < pos0 && (p == 0 || !ExprPipeFuse.isIdentChar(src[p -% 1])) && SynthCore.sliceEq(src, aLo: p, aHi: p +% vLen, bLo: vLo, bHi: vHi) {
                let le: usize = SynthCore.findByte(src, from: p +% vLen, hi: pos0, ch: '\n')
                var q: usize = p +% vLen
                while q +% 5 < le limit 512 {
                    if SynthCore.matchAt(src, at: q, hi: le, b"Array<") || SynthCore.matchAt(src, at: q, hi: le, b": [") { return true }
                    if SynthCore.matchAt(src, at: q, hi: le, b"OutputSpan") { return false }
                    q +%= 1
                }
            }
        }
        false
    }
    private static fun emitCall2(_ aN: Span<u8>, _ vN: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushByte('(', &out, &pos)
        SynthCore.pushBytes(aN, &out, &pos)
        SynthCore.pushBytes(b", ", &out, &pos)
        SynthCore.pushBytes(vN, &out, &pos)
        SynthCore.pushBytes(b")\n", &out, &pos)
    }
    private static fun emitFoldStep(_ src: Span<u8>, _ tP: Span<usize>, id: usize, customOpId: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let fnLo: usize = tP[2]
        let fnHi: usize = tP[3]
        var aBuf = Span<u8>(stack: 64)
        var aPos = Span<usize>(stack: 1)
        var vBuf = Span<u8>(stack: 64)
        var vPos = Span<usize>(stack: 1)
        ExprPipeFuse.pushScopedVar(b"__al_acc", id: id, &aBuf, &aPos)
        ExprPipeFuse.pushScopedVar(b"__al_v", id: id, &vBuf, &vPos)
        let aN: Span<u8> = aBuf[0..aPos[0]]
        let vN: Span<u8> = vBuf[0..vPos[0]]
        SynthCore.pushBytes(aN, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        if customOpId != 0xFFFF_FFFF {
            SynthCore.pushBytes(b"__al_cop_", &out, &pos)
            SynthCore.pushUsize(customOpId, &out, &pos)
            ExprPipeFuse.emitCall2(aN, vN, &out, &pos)
            return
        }
        if fnHi > fnLo && fnHi -% fnLo <= 2 && ExprPipeFuse.isOpGlyph(src[fnLo]) {
            SynthCore.pushBytes(aN, &out, &pos)
            SynthCore.pushByte(' ', &out, &pos)
            SynthCore.pushSlice(src, lo: fnLo, hi: fnHi, &out, &pos)
            SynthCore.pushByte(' ', &out, &pos)
            SynthCore.pushBytes(vN, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            return
        }
        if SynthCore.findByte(src, from: fnLo, hi: fnHi, ch: '$') < fnHi {
            ExprPipeFuse.pushSubstElem2(src, bLo: fnLo, bHi: fnHi, pLo: 0, pHi: 0, e0: aN, e1: vN, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            return
        }
        SynthCore.pushSlice(src, lo: fnLo, hi: fnHi, &out, &pos)
        ExprPipeFuse.emitCall2(aN, vN, &out, &pos)
    }
    private static fun isFloatElem(_ src: Span<u8>, lineLo: usize, rLo: usize, rHi: usize) -> bool {
        var et = Span<usize>(stack: 2)
        ExprPipeFuse.findRecvElemType(src, before: lineLo, rLo: rLo, rHi: rHi, &et)
            && (SynthCore.eqWord(src, lo: et[0], hi: et[1], b"f64") || SynthCore.eqWord(src, lo: et[0], hi: et[1], b"f32"))
    }
    private static fun emitTypedAccInit(_ src: Span<u8>, lineLo: usize, kind: usize, rLo: usize, rHi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if kind == 2 {
            SynthCore.pushBytes(ExprPipeFuse.isFloatElem(src, lineLo: lineLo, rLo: rLo, rHi: rHi) ? b": f64 = 0.0\n" : b": i64 = 0\n", &out, &pos)
            return
        }
        var et = Span<usize>(stack: 2)
        SynthCore.pushBytes(b": ", &out, &pos)
        if ExprPipeFuse.findRecvElemType(src, before: lineLo, rLo: rLo, rHi: rHi, &et) { SynthCore.pushSlice(src, lo: et[0], hi: et[1], &out, &pos) }
        else { SynthCore.pushBytes(b"i64", &out, &pos) }
        SynthCore.pushBytes(b"? = nil\n", &out, &pos)
    }
    private static fun emitAccInit(_ src: Span<u8>, lineLo: usize, _ hdr: Span<usize>, _ tP: Span<usize>, id: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let kind: usize = hdr[5]
        if kind == 8 { return }
        SynthCore.pushBytes(b"var ", &out, &pos)
        ExprPipeFuse.pushScopedVar(b"__al_acc", id: id, &out, &pos)
        if kind == 1 { SynthCore.pushBytes(b" = ", &out, &pos)
            SynthCore.pushSlice(src, lo: tP[0], hi: tP[1], &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            return }
        if kind == 3 || kind == 9 { SynthCore.pushBytes(b": usize = 0\n", &out, &pos)
            return }
        if kind == 4 || kind == 5 { SynthCore.pushBytes(kind == 4 ? b": bool = false\n" : b": bool = true\n", &out, &pos)
            return }
        if kind == 7 { SynthCore.pushBytes(b": usize? = nil\n", &out, &pos)
            return }
        ExprPipeFuse.emitTypedAccInit(src, lineLo: lineLo, kind: kind, rLo: hdr[2], rHi: hdr[3], &out, &pos)
    }
    private static fun emitTermPred(_ src: Span<u8>, kind: usize, _ tP: Span<usize>, id: usize, vN: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(kind == 5 ? b"if !(" : b"if (", &out, &pos)
        ExprPipeFuse.pushSubstElem2(src, bLo: tP[2], bHi: tP[3], pLo: tP[0], pHi: tP[1], e0: vN, e1: vN, &out, &pos)
        SynthCore.pushBytes(b") { ", &out, &pos)
        ExprPipeFuse.pushScopedVar(b"__al_acc", id: id, &out, &pos)
        if kind == 4 || kind == 5 { SynthCore.pushBytes(kind == 4 ? b" = true\nbreak }\n" : b" = false\nbreak }\n", &out, &pos)
            return }
        SynthCore.pushBytes(b" = ", &out, &pos)
        if kind == 6 { SynthCore.pushBytes(vN, &out, &pos) } else { ExprPipeFuse.pushScopedVar(b"__al_i", id: id, &out, &pos) }
        SynthCore.pushBytes(b"\nbreak }\n", &out, &pos)
    }
    private static fun emitTermBody(_ src: Span<u8>, lineLo: usize, _ hdr: Span<usize>, _ tP: Span<usize>, id: usize, vN: Span<u8>, customOpId: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let kind: usize = hdr[5]
        if kind == 1 { ExprPipeFuse.emitFoldStep(src, tP, id: id, customOpId: customOpId, &out, &pos)
            return }
        if kind == 2 || kind == 3 {
            ExprPipeFuse.pushScopedVar(b"__al_acc", id: id, &out, &pos)
            if kind == 3 { SynthCore.pushBytes(b" +%= 1\n", &out, &pos)
                return }
            SynthCore.pushBytes(ExprPipeFuse.isFloatElem(src, lineLo: lineLo, rLo: hdr[2], rHi: hdr[3]) ? b" += " : b" +%= ", &out, &pos)
            SynthCore.pushBytes(vN, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            return
        }
        if kind == 8 { ExprPipeFuse.pushSubstElem2(src, bLo: tP[2], bHi: tP[3], pLo: tP[0], pHi: tP[1], e0: vN, e1: vN, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            return }
        if kind == 9 {
            let isArr: bool = ExprPipeFuse.varIsArray(src, before: lineLo, vLo: tP[0], vHi: tP[1])
            if !isArr { SynthCore.pushBytes(b"if !", &out, &pos) }
            SynthCore.pushSlice(src, lo: tP[0], hi: tP[1], &out, &pos)
            SynthCore.pushBytes(b".append(", &out, &pos)
            SynthCore.pushBytes(vN, &out, &pos)
            SynthCore.pushBytes(isArr ? b")\n" : b") { break }\n", &out, &pos)
            ExprPipeFuse.pushScopedVar(b"__al_acc", id: id, &out, &pos)
            SynthCore.pushBytes(b" +%= 1\n", &out, &pos)
            return
        }
        ExprPipeFuse.emitTermPred(src, kind: kind, tP, id: id, vN: vN, &out, &pos)
    }
    private static fun emitResultAssign(_ src: Span<u8>, lineLo: usize, le: usize, _ hdr: Span<usize>, id: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if hdr[5] == 8 { return }
        if hdr[1] == 0xFFFF_FFFF { SynthCore.pushSlice(src, lo: lineLo, hi: hdr[0], &out, &pos) }
        else if hdr[1] == 0xFFFF_FFFE { SynthCore.pushSlice(src, lo: lineLo, hi: hdr[0], &out, &pos)
            SynthCore.pushBytes(b"return ", &out, &pos) }
        else { SynthCore.pushSlice(src, lo: lineLo, hi: hdr[1] +% 1, &out, &pos)
            SynthCore.pushByte(' ', &out, &pos) }
        ExprPipeFuse.pushScopedVar(b"__al_acc", id: id, &out, &pos)
        if hdr[6] < le { SynthCore.pushByte(' ', &out, &pos)
            SynthCore.pushSlice(src, lo: hdr[6], hi: le, &out, &pos) }
    }
    /// Emits a zero-alloc fused stack `for` loop for a parsed pipeline `(hdr, fP, mP, tP)`.
    pub static fun emitFusedLoop(_ src: Span<u8>, lineLo: usize, le: usize, _ hdr: Span<usize>, _ fP: Span<usize>, _ mP: Span<usize>, _ tP: Span<usize>, id: usize, customOpId: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var eBuf = Span<u8>(stack: 64)
        var ePos = Span<usize>(stack: 1)
        var vBuf = Span<u8>(stack: 64)
        var vPos = Span<usize>(stack: 1)
        ExprPipeFuse.pushScopedVar(b"__al_e", id: id, &eBuf, &ePos)
        ExprPipeFuse.pushScopedVar(b"__al_v", id: id, &vBuf, &vPos)
        let eN: Span<u8> = eBuf[0..ePos[0]]
        let vN: Span<u8> = vBuf[0..vPos[0]]
        SynthCore.pushSlice(src, lo: lineLo, hi: hdr[0], &out, &pos)
        ExprPipeFuse.emitAccInit(src, lineLo: lineLo, hdr, tP, id: id, &out, &pos)
        SynthCore.pushBytes(b"for ", &out, &pos)
        ExprPipeFuse.pushScopedVar(b"__al_i", id: id, &out, &pos)
        SynthCore.pushBytes(b" in 0..", &out, &pos)
        SynthCore.pushSlice(src, lo: hdr[2], hi: hdr[3], &out, &pos)
        SynthCore.pushBytes(b".count {\nlet ", &out, &pos)
        SynthCore.pushBytes(eN, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        SynthCore.pushSlice(src, lo: hdr[2], hi: hdr[3], &out, &pos)
        SynthCore.pushByte('[', &out, &pos)
        ExprPipeFuse.pushScopedVar(b"__al_i", id: id, &out, &pos)
        SynthCore.pushBytes(b"]\n", &out, &pos)
        if (hdr[4] & 1) != 0 { SynthCore.pushBytes(b"if !(", &out, &pos)
            ExprPipeFuse.pushSubstElem2(src, bLo: fP[2], bHi: fP[3], pLo: fP[0], pHi: fP[1], e0: eN, e1: eN, &out, &pos)
            SynthCore.pushBytes(b") { continue }\n", &out, &pos) }
        SynthCore.pushBytes(b"let ", &out, &pos)
        SynthCore.pushBytes(vN, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        if (hdr[4] & 2) != 0 { ExprPipeFuse.pushSubstElem2(src, bLo: mP[2], bHi: mP[3], pLo: mP[0], pHi: mP[1], e0: eN, e1: eN, &out, &pos) }
        else { SynthCore.pushBytes(eN, &out, &pos) }
        SynthCore.pushByte('\n', &out, &pos)
        ExprPipeFuse.emitTermBody(src, lineLo: lineLo, hdr, tP, id: id, vN: vN, customOpId: customOpId, &out, &pos)
        SynthCore.pushBytes(b"}\n", &out, &pos)
        ExprPipeFuse.emitResultAssign(src, lineLo: lineLo, le: le, hdr, id: id, &out, &pos)
    }
    private static fun dotMatchesBraceCall(_ src: Span<u8>, at i: usize, end: usize, _ tag: Span<u8>) -> bool {
        if !SynthCore.matchAt(src, at: i, hi: end, tag) { return false }
        let p: usize = SynthCore.skipHorizWs(src, pos0: i +% tag.count, hi: end)
        p < end && (src[p] == '{' || (src[p] == '(' && p +% 1 < end && src[p +% 1] == '{'))
    }
    /// Fast dot-trigger check for `ExprCaptureSynth.matchesTriggerAt`.
    pub static fun matchesDotTriggerAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        SynthCore.matchAt(src, at: i, hi: end, b".iter()")
            || ExprPipeFuse.dotMatchesBraceCall(src, at: i, end: end, b".filter")
            || ExprPipeFuse.dotMatchesBraceCall(src, at: i, end: end, b".map")
            || ExprPipeFuse.dotMatchesBraceCall(src, at: i, end: end, b".any")
            || ExprPipeFuse.dotMatchesBraceCall(src, at: i, end: end, b".all")
            || ExprPipeFuse.dotMatchesBraceCall(src, at: i, end: end, b".find")
            || ExprPipeFuse.dotMatchesBraceCall(src, at: i, end: end, b".firstIndex")
            || ExprPipeFuse.dotMatchesBraceCall(src, at: i, end: end, b".forEach")
    }
}
test "ExprPipeFuse parses and emits zero-alloc fused loops for single- and multi-line pipelines" {
    let src: Span<u8> = b"let s: i64 = xs\n    .filter { $0 > limit }\n    .map { $0 *% scale }\n    .sum()"
    var hdr = Span<usize>(stack: 8)
    var fP = Span<usize>(stack: 4)
    var mP = Span<usize>(stack: 4)
    var tP = Span<usize>(stack: 4)
    expect(ExprPipeFuse.parsePipeHeader(src, lineLo: 0, le: src.count, &hdr, &fP, &mP, &tP))
    expect(hdr[5] == 2)
    var out = Span<u8>(heap: 1024)
    var pos = Span<usize>(stack: 1)
    ExprPipeFuse.emitFusedLoop(src, lineLo: 0, le: src.count, hdr, fP, mP, tP, id: 0, customOpId: 0xFFFF_FFFF, &out, &pos)
    expect(pos[0] > 40)
}
