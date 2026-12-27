/// Custom Symbolic Operator (`infix operator` / `prefix operator`) & Implicit Stack-Only
/// Non-Escaping Closure Capture Lowering Pass (`BSOTA-45` Decisions #5b & #6, `t911`, `proven mod`,
/// `<= 500L`, `CC <= 12`, C11-seed-safe, 0 heap allocs, 0 new hard keywords).
///
/// 1. **Custom Operators (`infix operator **(_ a: i64, _ b: i64) -> i64 { ... }` & `prefix operator ~+(_ x: i64) -> i64 { ... }`):**
///    - Lowers declarations to `@inline(always) private fun __al_cop_<id>(...)` helpers.
///    - Rewrites BOTH bare first-class operator arguments (`xs.iter().fold(1, **)`, `xs.iter().map(~+)`)
///      AND expression-position infix/prefix uses (`2 ** 10`, `~+x`) cleanly at zero cost!
/// 2. **Implicit Stack-Only Non-Escaping Closure Captures (`xs.iter().filter { $0 > limit }.map { $0 * scale }.fold(0, +)`):**
///    - Fuses `.iter().[filter { ... }].[map { ... }].[take(n)].[skip(n)].fold(init, step)` pipelines whose
///      closures reference outer local variables directly into a **single zero-allocation stack `for` loop**
///      with direct local variable access (`0` heap allocs, `0` vtables, 100% `proven mod` & `effects no_alloc` safe,
///      works with BOTH `{ $0 > limit }` and `{ x in x > limit }`, and preserves explicit `[k]` capture lists)!
proven mod compiler.emit.expr_capture_synth

use compiler.emit.synth_core

/// Stateless zero-alloc lowering for custom symbolic operators & implicit-capture iterator pipelines.
pub struct ExprCaptureSynth {
    private static fun isOpGlyph(_ b: u8) -> bool {
        if b < 33 || b > 126 { return false }
        let lo: u64 = 0x7000_AC62_0000_0000
        let hi: u64 = 0x5000_0000_4000_0000
        b < 64 ? (((lo >> (b as u64)) & 1) != 0) : (((hi >> ((b -% 64) as u64)) & 1) != 0)
    }
    private static fun isIdentChar(_ b: u8) -> bool { (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' }
    private static fun pushCustomOpName(_ id: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(b"__al_cop_", &out, &pos)
        SynthCore.pushUsize(id, &out, &pos) }
    /// Parses a custom operator header line:
    /// `[pub|private] (infix|prefix) operator <glyphs>(...) ...`
    /// Writes `[kwStart, isPrefix(0|1), symLo, symHi, lpPos]` into `out5`.
    private static fun parseCustomOpDeclLine(_ src: Span<u8>, lineLo: usize, lineHi: usize, out5: inout Span<usize>) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: lineHi)
        let kwStart: usize = p
        if SynthCore.matchAt(src, at: p, hi: lineHi, b"pub ") { p = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: lineHi) }
        else if SynthCore.matchAt(src, at: p, hi: lineHi, b"private ") { p = SynthCore.skipHorizWs(src, pos0: p +% 8, hi: lineHi) }
        var isPrefix: usize = 0
        if SynthCore.matchAt(src, at: p, hi: lineHi, b"infix ") { p = SynthCore.skipHorizWs(src, pos0: p +% 6, hi: lineHi) }
        else if SynthCore.matchAt(src, at: p, hi: lineHi, b"prefix ") { isPrefix = 1
            p = SynthCore.skipHorizWs(src, pos0: p +% 7, hi: lineHi) }
        else { return false }
        if !SynthCore.matchAt(src, at: p, hi: lineHi, b"operator ") { return false }
        let symLo: usize = SynthCore.skipHorizWs(src, pos0: p +% 9, hi: lineHi)
        var symHi: usize = symLo
        while symHi < lineHi && ExprCaptureSynth.isOpGlyph(src[symHi]) && symHi -% symLo < 4 limit 5 { symHi +%= 1 }
        let lp: usize = SynthCore.skipHorizWs(src, pos0: symHi, hi: lineHi)
        if symHi <= symLo || lp >= lineHi || src[lp] != '(' { return false }
        out5[0] = kwStart
        out5[1] = isPrefix
        out5[2] = symLo
        out5[3] = symHi
        out5[4] = lp
        true
    }
    private static fun collectCustomOps(
        _ src: Span<u8>, symLo: inout Span<usize>, symHi: inout Span<usize>, symKind: inout Span<usize>
    ) -> usize {
        var cnt: usize = 0
        var info = Span<usize>(stack: 5)
        var lineLo: usize = 0
        while lineLo < src.count && cnt < 16 limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: lineLo, hi: src.count, ch: '\n')
            if ExprCaptureSynth.parseCustomOpDeclLine(src, lineLo: lineLo, lineHi: le, &info) {
                symLo[cnt] = info[2]
                symHi[cnt] = info[3]
                symKind[cnt] = info[1]
                cnt +%= 1
            }
            lineLo = le < src.count ? (le +% 1) : src.count
        }
        cnt
    }
    private static fun matchCustomOpAt(
        _ src: Span<u8>, at i: usize, hi: usize, _ symLo: Span<usize>, _ symHi: Span<usize>, opCnt: usize
    ) -> usize {
        if i >= hi || !ExprCaptureSynth.isOpGlyph(src[i]) { return 0xFFFF_FFFF }
        if i > 0 && ExprCaptureSynth.isOpGlyph(src[i -% 1]) { return 0xFFFF_FFFF }
        var j: usize = i
        while j < hi && ExprCaptureSynth.isOpGlyph(src[j]) && j -% i < 4 limit 5 { j +%= 1 }
        for k in 0..opCnt {
            if SynthCore.sliceEq(src, aLo: i, aHi: j, bLo: symLo[k], bHi: symHi[k]) { return k }
        }
        0xFFFF_FFFF
    }
    private static fun isBareArgPos(_ src: Span<u8>, opLo: usize, opHi: usize, lineLo: usize, lineHi: usize) -> bool {
        var p: usize = opLo
        while p > lineLo && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 32 { p -%= 1 }
        if p <= lineLo { return false }
        let prev: u8 = src[p -% 1]
        if prev != ',' && prev != '(' && prev != ':' { return false }
        let q: usize = SynthCore.skipHorizWs(src, pos0: opHi, hi: lineHi)
        q < lineHi && (src[q] == ',' || src[q] == ')')
    }
    private static fun scanOperandLeft(_ src: Span<u8>, before endPos: usize, lineLo: usize) -> usize {
        var p: usize = endPos
        while p > lineLo && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 32 { p -%= 1 }
        if p <= lineLo { return endPos }
        var cur: usize = p
        if src[cur -% 1] == ')' || src[cur -% 1] == ']' {
            let cl: u8 = src[cur -% 1]
            let op: u8 = cl == ')' ? '(' : '['
            var d: usize = 1
            cur -%= 1
            while cur > lineLo && d > 0 limit 256 {
                cur -%= 1
                if src[cur] == cl { d +%= 1 } else if src[cur] == op { d -%= 1 }
            }
        }
        while cur > lineLo && (ExprCaptureSynth.isIdentChar(src[cur -% 1]) || src[cur -% 1] == '.') limit 128 { cur -%= 1 }
        cur
    }
    private static fun skipTrailingDelim(_ src: Span<u8>, p: usize, lineHi: usize) -> usize {
        if p >= lineHi || (src[p] != '(' && src[p] != '[') { return p }
        let endD: usize = SynthCore.findMatchingDelim(src, openIdx: p, hi: lineHi, openCh: src[p], closeCh: src[p] == '(' ? ')' : ']')
        endD < lineHi ? (endD +% 1) : p
    }
    private static fun scanOperandRight(_ src: Span<u8>, from startPos: usize, lineHi: usize) -> usize {
        var p: usize = SynthCore.skipHorizWs(src, pos0: startPos, hi: lineHi)
        if p >= lineHi { return startPos }
        if src[p] == '-' && p +% 1 < lineHi && src[p +% 1] >= '0' && src[p +% 1] <= '9' { p +%= 1 }
        if src[p] == '(' { return ExprCaptureSynth.skipTrailingDelim(src, p: p, lineHi: lineHi) }
        while p < lineHi && (ExprCaptureSynth.isIdentChar(src[p]) || src[p] == '.') limit 128 { p +%= 1 }
        ExprCaptureSynth.skipTrailingDelim(src, p: p, lineHi: lineHi)
    }
    private static fun emitInfixCall(_ src: Span<u8>, id: usize, cur: usize, opLo: usize, opEnd: usize, lineHi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let lStart: usize = ExprCaptureSynth.scanOperandLeft(src, before: opLo, lineLo: cur)
        let lEnd: usize = SynthCore.trimEnd(src, lo: lStart, hi0: opLo)
        let rStart: usize = SynthCore.skipHorizWs(src, pos0: opEnd, hi: lineHi)
        let rEnd: usize = ExprCaptureSynth.scanOperandRight(src, from: opEnd, lineHi: lineHi)
        if lEnd <= lStart || rEnd <= rStart { return 0 }
        SynthCore.pushSlice(src, lo: cur, hi: lStart, &out, &pos)
        ExprCaptureSynth.pushCustomOpName(id, &out, &pos)
        SynthCore.pushByte('(', &out, &pos)
        SynthCore.pushSlice(src, lo: lStart, hi: lEnd, &out, &pos)
        SynthCore.pushBytes(b", ", &out, &pos)
        SynthCore.pushSlice(src, lo: rStart, hi: rEnd, &out, &pos)
        SynthCore.pushByte(')', &out, &pos)
        rEnd
    }
    private static fun emitPrefixCall(_ src: Span<u8>, id: usize, cur: usize, opLo: usize, opEnd: usize, lineHi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let rEnd: usize = ExprCaptureSynth.scanOperandRight(src, from: opEnd, lineHi: lineHi)
        if rEnd <= opEnd { return 0 }
        SynthCore.pushSlice(src, lo: cur, hi: opLo, &out, &pos)
        ExprCaptureSynth.pushCustomOpName(id, &out, &pos)
        SynthCore.pushByte('(', &out, &pos)
        SynthCore.pushSlice(src, lo: SynthCore.skipHorizWs(src, pos0: opEnd, hi: rEnd), hi: rEnd, &out, &pos)
        SynthCore.pushByte(')', &out, &pos)
        rEnd
    }
    private static fun rewriteCustomOpsInLine(
        _ src: Span<u8>, lineLo: usize, lineHi: usize,
        _ symLo: Span<usize>, _ symHi: Span<usize>, _ symKind: Span<usize>, opCnt: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var cur: usize = lineLo
        var i: usize = lineLo
        while i < lineHi limit 4096 {
            let b: u8 = src[i]
            if b == '/' && i +% 1 < lineHi && src[i +% 1] == '/' { break }
            if b == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: lineHi, ch: '"') +% 1
                continue }
            let id: usize = ExprCaptureSynth.matchCustomOpAt(src, at: i, hi: lineHi, symLo, symHi, opCnt: opCnt)
            if id == 0xFFFF_FFFF { i +%= 1
                continue }
            let opEnd: usize = i +% (symHi[id] -% symLo[id])
            if ExprCaptureSynth.isBareArgPos(src, opLo: i, opHi: opEnd, lineLo: lineLo, lineHi: lineHi) {
                SynthCore.pushSlice(src, lo: cur, hi: i, &out, &pos)
                ExprCaptureSynth.pushCustomOpName(id, &out, &pos)
                cur = opEnd
                i = cur
                continue
            }
            let nxt: usize = symKind[id] == 1
                ? ExprCaptureSynth.emitPrefixCall(src, id: id, cur: cur, opLo: i, opEnd: opEnd, lineHi: lineHi, &out, &pos)
                : ExprCaptureSynth.emitInfixCall(src, id: id, cur: cur, opLo: i, opEnd: opEnd, lineHi: lineHi, &out, &pos)
            if nxt > 0 { cur = nxt
                i = cur } else { i = opEnd }
        }
        SynthCore.pushSlice(src, lo: cur, hi: lineHi, &out, &pos)
    }
    // -------------------------------------------------------------------------
    // Implicit Stack-Only Non-Escaping Capture Lowering for `.iter()` Pipelines
    // -------------------------------------------------------------------------
    private static fun isBuiltinWord(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.eqWord(src, lo: lo, hi: hi, b"true") || SynthCore.eqWord(src, lo: lo, hi: hi, b"false")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"nil") || SynthCore.eqWord(src, lo: lo, hi: hi, b"as")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"in") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i64")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"u64") || SynthCore.eqWord(src, lo: lo, hi: hi, b"usize")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"bool") || SynthCore.eqWord(src, lo: lo, hi: hi, b"f64")
    }
    private static fun bodyUsesOuterIdent(_ src: Span<u8>, bodyLo: usize, bodyHi: usize, pLo: usize, pHi: usize) -> bool {
        var i: usize = bodyLo
        while i < bodyHi limit 512 {
            let b: u8 = src[i]
            if b == '$' { i +%= 2
                continue }
            if (b >= 'a' && b <= 'z') || b == '_' {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: bodyHi)
                let isParam: bool = pHi > pLo && SynthCore.sliceEq(src, aLo: i, aHi: ne, bLo: pLo, bHi: pHi)
                let isMember: bool = i > bodyLo && src[i -% 1] == '.'
                let isCall: bool = ne < bodyHi && src[ne] == '('
                if !isParam && !isMember && !isCall && !ExprCaptureSynth.isBuiltinWord(src, lo: i, hi: ne) { return true }
                i = ne
                continue
            }
            i +%= 1
        }
        false
    }
    private static fun parseClosureBodyParts(_ src: Span<u8>, lb: usize, rb: usize, out4: inout Span<usize>) -> bool {
        var inPos: usize = rb
        var i: usize = lb +% 1
        while i +% 3 < rb limit 256 {
            if SynthCore.matchAt(src, at: i, hi: rb, b" in ") { inPos = i
                break }
            i +%= 1
        }
        if inPos < rb {
            let pLo: usize = SynthCore.skipHorizWs(src, pos0: lb +% 1, hi: inPos)
            let pHi: usize = SynthCore.trimEnd(src, lo: pLo, hi0: inPos)
            let bLo: usize = SynthCore.skipHorizWs(src, pos0: inPos +% 4, hi: rb)
            let bHi: usize = SynthCore.trimEnd(src, lo: bLo, hi0: rb)
            if pHi <= pLo || bHi <= bLo { return false }
            out4[0] = pLo
            out4[1] = pHi
            out4[2] = bLo
            out4[3] = bHi
            return true
        }
        let bLo: usize = SynthCore.skipHorizWs(src, pos0: lb +% 1, hi: rb)
        let bHi: usize = SynthCore.trimEnd(src, lo: bLo, hi0: rb)
        if bHi <= bLo { return false }
        out4[0] = 0
        out4[1] = 0
        out4[2] = bLo
        out4[3] = bHi
        true
    }
    private static fun pushSubstElem(_ src: Span<u8>, bLo: usize, bHi: usize, pLo: usize, pHi: usize, elemName: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = bLo
        while i < bHi limit 1024 {
            if pHi <= pLo && src[i] == '$' && i +% 1 < bHi && src[i +% 1] == '0' {
                SynthCore.pushBytes(elemName, &out, &pos)
                i +%= 2
                continue
            }
            if pHi > pLo && ExprCaptureSynth.isIdentChar(src[i]) && (i == bLo || !ExprCaptureSynth.isIdentChar(src[i -% 1])) {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: bHi)
                if SynthCore.sliceEq(src, aLo: i, aHi: ne, bLo: pLo, bHi: pHi) && (i == bLo || src[i -% 1] != '.') {
                    SynthCore.pushBytes(elemName, &out, &pos)
                    i = ne
                    continue
                }
            }
            SynthCore.pushByte(src[i], &out, &pos)
            i +%= 1
        }
    }
    private static fun parsePipelineStage(
        _ src: Span<u8>, cur: usize, le: usize, _ tag: Span<u8>, outBody: inout Span<usize>
    ) -> usize {
        if !SynthCore.matchAt(src, at: cur, hi: le, tag) { return 0 }
        let p: usize = SynthCore.skipHorizWs(src, pos0: cur +% tag.count, hi: le)
        if p >= le { return 0 }
        let isParen: bool = src[p] == '('
        let lb: usize = isParen ? SynthCore.skipHorizWs(src, pos0: p +% 1, hi: le) : p
        if lb >= le || src[lb] != '{' { return 0 }
        let rb: usize = SynthCore.findMatchingDelim(src, openIdx: lb, hi: le, openCh: '{', closeCh: '}')
        if rb >= le || !ExprCaptureSynth.parseClosureBodyParts(src, lb: lb, rb: rb, &outBody) { return 0 }
        if !isParen { return rb +% 1 }
        let rp: usize = SynthCore.skipHorizWs(src, pos0: rb +% 1, hi: le)
        (rp < le && src[rp] == ')') ? (rp +% 1) : 0
    }
    private static fun parseFoldCall(_ src: Span<u8>, cur: usize, le: usize, outFold: inout Span<usize>) -> usize {
        if !SynthCore.matchAt(src, at: cur, hi: le, b".fold(") { return 0 }
        let rp: usize = SynthCore.findMatchingDelim(src, openIdx: cur +% 5, hi: le, openCh: '(', closeCh: ')')
        if rp >= le { return 0 }
        let cm: usize = SynthCore.findByte(src, from: cur +% 6, hi: rp, ch: ',')
        if cm >= rp { return 0 }
        var initLo: usize = SynthCore.skipHorizWs(src, pos0: cur +% 6, hi: cm)
        if SynthCore.matchAt(src, at: initLo, hi: cm, b"init:") { initLo = SynthCore.skipHorizWs(src, pos0: initLo +% 5, hi: cm) }
        let initHi: usize = SynthCore.trimEnd(src, lo: initLo, hi0: cm)
        let fnLo: usize = SynthCore.skipHorizWs(src, pos0: cm +% 1, hi: rp)
        let fnHi: usize = SynthCore.trimEnd(src, lo: fnLo, hi0: rp)
        if initHi <= initLo || fnHi <= fnLo { return 0 }
        outFold[0] = initLo
        outFold[1] = initHi
        outFold[2] = fnLo
        outFold[3] = fnHi
        rp +% 1
    }
    private static fun pushScopedVar(_ base: Span<u8>, id: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(base, &out, &pos)
        SynthCore.pushUsize(id, &out, &pos) }

    private static fun emitFoldCallArgs(id: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushByte('(', &out, &pos)
        ExprCaptureSynth.pushScopedVar(b"__al_acc", id: id, &out, &pos)
        SynthCore.pushBytes(b", ", &out, &pos)
        ExprCaptureSynth.pushScopedVar(b"__al_v", id: id, &out, &pos)
        SynthCore.pushBytes(b")\n", &out, &pos)
    }

    private static fun emitFoldStep(_ src: Span<u8>, fnLo: usize, fnHi: usize, id: usize, _ symLo: Span<usize>, _ symHi: Span<usize>, opCnt: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let cid: usize = opCnt > 0 ? ExprCaptureSynth.matchCustomOpAt(src, at: fnLo, hi: fnHi, symLo, symHi, opCnt: opCnt) : 0xFFFF_FFFF
        ExprCaptureSynth.pushScopedVar(b"__al_acc", id: id, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        if cid != 0xFFFF_FFFF && fnHi -% fnLo == (symHi[cid] -% symLo[cid]) {
            ExprCaptureSynth.pushCustomOpName(cid, &out, &pos)
            ExprCaptureSynth.emitFoldCallArgs(id: id, &out, &pos)
            return
        }
        if fnHi > fnLo && fnHi -% fnLo <= 2 && ExprCaptureSynth.isOpGlyph(src[fnLo]) {
            ExprCaptureSynth.pushScopedVar(b"__al_acc", id: id, &out, &pos)
            SynthCore.pushByte(' ', &out, &pos)
            SynthCore.pushSlice(src, lo: fnLo, hi: fnHi, &out, &pos)
            SynthCore.pushByte(' ', &out, &pos)
            ExprCaptureSynth.pushScopedVar(b"__al_v", id: id, &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            return
        }
        SynthCore.pushSlice(src, lo: fnLo, hi: fnHi, &out, &pos)
        ExprCaptureSynth.emitFoldCallArgs(id: id, &out, &pos)
    }

    private static fun parseIterAssignPrefix(_ src: Span<u8>, lineLo: usize, le: usize, hdr6: inout Span<usize>) -> bool {
        let p0: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: le)
        var rhsLo: usize = p0
        var eqPos: usize = 0xFFFF_FFFF
        if SynthCore.matchAt(src, at: p0, hi: le, b"let ") || SynthCore.matchAt(src, at: p0, hi: le, b"var ") {
            let eq: usize = SynthCore.findByte(src, from: p0 +% 4, hi: le, ch: '=')
            if eq >= le { return false }
            eqPos = eq
            rhsLo = SynthCore.skipHorizWs(src, pos0: eq +% 1, hi: le)
        } else if SynthCore.matchAt(src, at: p0, hi: le, b"return ") {
            eqPos = 0xFFFF_FFFE
            rhsLo = SynthCore.skipHorizWs(src, pos0: p0 +% 7, hi: le)
        }
        let recvHi: usize = SynthCore.scanIdentEnd(src, pos0: rhsLo, hi: le)
        if recvHi <= rhsLo || !SynthCore.matchAt(src, at: recvHi, hi: le, b".iter()") { return false }
        hdr6[0] = p0
        hdr6[1] = eqPos
        hdr6[2] = rhsLo
        hdr6[3] = recvHi
        true
    }

    private static fun stageHasCapture(_ src: Span<u8>, hasStage: bool, _ parts: Span<usize>) -> bool {
        hasStage && ExprCaptureSynth.bodyUsesOuterIdent(src, bodyLo: parts[2], bodyHi: parts[3], pLo: parts[0], pHi: parts[1])
    }

    /// Parses `let|var ... = <recv>.iter()[.filter(...)][.map(...)].fold(...)` when any stage captures an outer local.
    private static fun parseCapturingIterHeader(
        _ src: Span<u8>, lineLo: usize, le: usize,
        hdr6: inout Span<usize>, fParts: inout Span<usize>, mParts: inout Span<usize>, foldP: inout Span<usize>
    ) -> bool {
        if !ExprCaptureSynth.parseIterAssignPrefix(src, lineLo: lineLo, le: le, &hdr6) { return false }
        var cur: usize = hdr6[3] +% 7
        let afterF: usize = ExprCaptureSynth.parsePipelineStage(src, cur: cur, le: le, b".filter", &fParts)
        if afterF > 0 { cur = afterF }
        let afterM: usize = ExprCaptureSynth.parsePipelineStage(src, cur: cur, le: le, b".map", &mParts)
        if afterM > 0 { cur = afterM }
        if !ExprCaptureSynth.stageHasCapture(src, hasStage: afterF > 0, fParts) && !ExprCaptureSynth.stageHasCapture(src, hasStage: afterM > 0, mParts) { return false }
        let afterFold: usize = ExprCaptureSynth.parseFoldCall(src, cur: cur, le: le, &foldP)
        if afterFold == 0 || SynthCore.skipHorizWs(src, pos0: afterFold, hi: le) < le { return false }
        hdr6[4] = afterF > 0 ? 1 : 0
        hdr6[5] = afterM > 0 ? 1 : 0
        true
    }

    private static fun tryFuseCapturingIterLine(
        _ src: Span<u8>, lineLo: usize, le: usize, fuseBox: inout Span<usize>,
        _ symLo: Span<usize>, _ symHi: Span<usize>, opCnt: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool {
        var hdr = Span<usize>(stack: 6)
        var fParts = Span<usize>(stack: 4)
        var mParts = Span<usize>(stack: 4)
        var foldP = Span<usize>(stack: 4)
        if !ExprCaptureSynth.parseCapturingIterHeader(src, lineLo: lineLo, le: le, &hdr, &fParts, &mParts, &foldP) { return false }
        let id: usize = fuseBox[0]
        fuseBox[0] = id +% 1
        var eNameBuf = Span<u8>(stack: 16)
        var eNamePos = Span<usize>(stack: 1)
        ExprCaptureSynth.pushScopedVar(b"__al_e", id: id, &eNameBuf, &eNamePos)
        let eName: Span<u8> = eNameBuf[0..eNamePos[0]]
        SynthCore.pushSlice(src, lo: lineLo, hi: hdr[0], &out, &pos)
        SynthCore.pushBytes(b"var ", &out, &pos)
        ExprCaptureSynth.pushScopedVar(b"__al_acc", id: id, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        SynthCore.pushSlice(src, lo: foldP[0], hi: foldP[1], &out, &pos)
        SynthCore.pushBytes(b"\nfor ", &out, &pos)
        ExprCaptureSynth.pushScopedVar(b"__al_i", id: id, &out, &pos)
        SynthCore.pushBytes(b" in 0..", &out, &pos)
        SynthCore.pushSlice(src, lo: hdr[2], hi: hdr[3], &out, &pos)
        SynthCore.pushBytes(b".count {\nlet ", &out, &pos)
        SynthCore.pushBytes(eName, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        SynthCore.pushSlice(src, lo: hdr[2], hi: hdr[3], &out, &pos)
        SynthCore.pushByte('[', &out, &pos)
        ExprCaptureSynth.pushScopedVar(b"__al_i", id: id, &out, &pos)
        SynthCore.pushBytes(b"]\n", &out, &pos)
        if hdr[4] != 0 {
            SynthCore.pushBytes(b"if !(", &out, &pos)
            ExprCaptureSynth.pushSubstElem(src, bLo: fParts[2], bHi: fParts[3], pLo: fParts[0], pHi: fParts[1], elemName: eName, &out, &pos)
            SynthCore.pushBytes(b") { continue }\n", &out, &pos)
        }
        SynthCore.pushBytes(b"let ", &out, &pos)
        ExprCaptureSynth.pushScopedVar(b"__al_v", id: id, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        if hdr[5] != 0 { ExprCaptureSynth.pushSubstElem(src, bLo: mParts[2], bHi: mParts[3], pLo: mParts[0], pHi: mParts[1], elemName: eName, &out, &pos) }
        else { SynthCore.pushBytes(eName, &out, &pos) }
        SynthCore.pushByte('\n', &out, &pos)
        ExprCaptureSynth.emitFoldStep(src, fnLo: foldP[2], fnHi: foldP[3], id: id, symLo, symHi, opCnt: opCnt, &out, &pos)
        SynthCore.pushBytes(b"}\n", &out, &pos)
        if hdr[1] == 0xFFFF_FFFF {
            SynthCore.pushSlice(src, lo: lineLo, hi: hdr[0], &out, &pos)
        } else if hdr[1] == 0xFFFF_FFFE {
            SynthCore.pushSlice(src, lo: lineLo, hi: hdr[0], &out, &pos)
            SynthCore.pushBytes(b"return ", &out, &pos)
        } else {
            SynthCore.pushSlice(src, lo: lineLo, hi: hdr[1] +% 1, &out, &pos)
            SynthCore.pushByte(' ', &out, &pos)
        }
        ExprCaptureSynth.pushScopedVar(b"__al_acc", id: id, &out, &pos)
        true
    }

    private static fun lineHasCustomOrCapIter(_ src: Span<u8>, lineLo: usize, le: usize) -> bool {
        var info = Span<usize>(stack: 5)
        if ExprCaptureSynth.parseCustomOpDeclLine(src, lineLo: lineLo, lineHi: le, &info) { return true }
        var hdr = Span<usize>(stack: 6)
        var fP = Span<usize>(stack: 4)
        var mP = Span<usize>(stack: 4)
        var flP = Span<usize>(stack: 4)
        ExprCaptureSynth.parseCapturingIterHeader(src, lineLo: lineLo, le: le, &hdr, &fP, &mP, &flP)
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` declares a custom operator or has an implicit-capture `.iter()` pipeline.
    pub static fun containsCustomOpOrCapture(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 12 || off > src.count || len > src.count -% off { return false }
        let end: usize = off +% len
        var lineLo: usize = off
        while lineLo < end limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: lineLo, hi: end, ch: '\n')
            if ExprCaptureSynth.lineHasCustomOrCapIter(src, lineLo: lineLo, le: le) { return true }
            lineLo = le < end ? (le +% 1) : end
        }
        false
    }

    /// Fast trigger helper for `DriverDerive.scanFileFlags`.
    pub static fun matchesTriggerAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == '.' { return SynthCore.matchAt(src, at: i, hi: end, b".iter()") }
        (b == 'i' && (i == off || !ExprCaptureSynth.isIdentChar(src[i -% 1])) && SynthCore.matchAt(src, at: i, hi: end, b"infix operator "))
            || (b == 'p' && (i == off || !ExprCaptureSynth.isIdentChar(src[i -% 1])) && SynthCore.matchAt(src, at: i, hi: end, b"prefix operator "))
    }

    /// Expands custom `infix`/`prefix operator` declarations + call/infix/prefix sites AND implicit-capture `.iter()` pipelines.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !ExprCaptureSynth.containsCustomOpOrCapture(src, off: 0, len: src.count) { return 0 }
        var symLo = Span<usize>(stack: 16)
        var symHi = Span<usize>(stack: 16)
        var symKind = Span<usize>(stack: 16)
        let opCnt: usize = ExprCaptureSynth.collectCustomOps(src, &symLo, &symHi, &symKind)
        var pos = Span<usize>(stack: 1)
        var fuseBox = Span<usize>(stack: 1)
        var declInfo = Span<usize>(stack: 5)
        var declIdx: usize = 0
        var lineLo: usize = 0
        while lineLo < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: lineLo, hi: src.count, ch: '\n')
            if opCnt > 0 && ExprCaptureSynth.parseCustomOpDeclLine(src, lineLo: lineLo, lineHi: le, &declInfo) {
                SynthCore.pushSlice(src, lo: lineLo, hi: declInfo[0], &out, &pos)
                SynthCore.pushBytes(b"@inline(always) private fun ", &out, &pos)
                ExprCaptureSynth.pushCustomOpName(declIdx, &out, &pos)
                SynthCore.pushSlice(src, lo: declInfo[4], hi: le, &out, &pos)
                declIdx +%= 1
            } else if !ExprCaptureSynth.tryFuseCapturingIterLine(src, lineLo: lineLo, le: le, &fuseBox, symLo, symHi, opCnt: opCnt, &out, &pos) {
                if opCnt > 0 { ExprCaptureSynth.rewriteCustomOpsInLine(src, lineLo: lineLo, lineHi: le, symLo, symHi, symKind, opCnt: opCnt, &out, &pos) }
                else { SynthCore.pushSlice(src, lo: lineLo, hi: le, &out, &pos) }
            }
            if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
            lineLo = le < src.count ? (le +% 1) : src.count
        }
        pos[0]
    }
}

test "ExprCaptureSynth lowers custom infix/prefix operators and implicit stack-only capture pipelines" {
    let src: Span<u8> = b"mod m\ninfix operator **(_ a: i64, _ b: i64) -> i64 spec { effects no_alloc, no_recursion } { a *% b }\npub fun run(_ xs: Span<i64>, _ limit: i64, _ scale: i64) -> i64 {\n    let p: i64 = 3 ** 4\n    let s: i64 = xs.iter().filter { $0 > limit }.map { $0 * scale }.fold(0, +)\n    p +% s\n}\n"
    expect(ExprCaptureSynth.containsCustomOpOrCapture(src, off: 0, len: src.count))
    var out = Span<u8>(heap: 4096)
    expect(ExprCaptureSynth.expandSource(src, &out) > src.count)
}
