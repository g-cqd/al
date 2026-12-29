/// Custom Symbolic Operator (`infix operator` / `prefix operator`) & Universal Implicit-Capture
/// Collection Pipeline Lowering Pass (`BSOTA-45` #5b/#6 + `BSOTA-54` W74-C `t1014`, `proven mod`,
/// `<= 500L`, `CC <= 12`, C11-seed-safe, 0 heap allocs, 0 new hard keywords).
///
/// 1. **Custom Operators (`infix operator **(...)`, `prefix operator ~+(...)`):**
///    Lowers declarations to `@inline(always) private fun __al_cop_<id>(...)` and rewrites both
///    bare first-class operator arguments and infix/prefix expressions at zero cost.
/// 2. **Universal Single- & Multi-Line Collection Pipeline Fusion (`ExprPipeFuse`):**
///    Fuses `<recv>[.iter()][.filter { ... }][.map { ... }]<terminal>` across `.fold`, `.sum()`,
///    `.count()`, `.any`, `.all`, `.find`, `.firstIndex`, `.forEach`, and `.collectInto(&out)` into
///    a single zero-allocation stack `for` loop with direct outer-local capture (`effects no_alloc` safe).
proven mod compiler.emit.expr_capture_synth

use compiler.emit.expr_pipe_fuse
use compiler.emit.synth_core

/// Stateless zero-alloc lowering for custom symbolic operators & universal capture-fused pipelines.
pub struct ExprCaptureSynth {
    private static fun isOpGlyph(_ b: u8) -> bool {
        if b < 33 || b > 126 { return false }
        let lo: u64 = 0x7000_AC62_0000_0000
        let hi: u64 = 0x5000_0000_4000_0000
        b < 64 ? (((lo >> (b as u64)) & 1) != 0) : (((hi >> ((b -% 64) as u64)) & 1) != 0)
    }

    private static fun isIdentChar(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun pushCustomOpName(_ id: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"__al_cop_", &out, &pos)
        SynthCore.pushUsize(id, &out, &pos)
    }

    private static fun parseCustomOpDeclLine(_ src: Span<u8>, lineLo: usize, lineHi: usize, out5: inout Span<usize>) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: lineHi)
        let kwStart: usize = p
        if SynthCore.matchAt(src, at: p, hi: lineHi, b"pub ") { p = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: lineHi) }
        else if SynthCore.matchAt(src, at: p, hi: lineHi, b"private ") { p = SynthCore.skipHorizWs(src, pos0: p +% 8, hi: lineHi) }
        var isPrefix: usize = 0
        if SynthCore.matchAt(src, at: p, hi: lineHi, b"infix ") { p = SynthCore.skipHorizWs(src, pos0: p +% 6, hi: lineHi) }
        else if SynthCore.matchAt(src, at: p, hi: lineHi, b"prefix ") {
            isPrefix = 1
            p = SynthCore.skipHorizWs(src, pos0: p +% 7, hi: lineHi)
        } else { return false }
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
        while lineLo < src.count && cnt < 128 limit 65_536 {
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
        while p > lineLo && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 256 { p -%= 1 }
        if p <= lineLo { return false }
        let prev: u8 = src[p -% 1]
        if prev != ',' && prev != '(' && prev != ':' { return false }
        let q: usize = SynthCore.skipHorizWs(src, pos0: opHi, hi: lineHi)
        q < lineHi && (src[q] == ',' || src[q] == ')')
    }

    private static fun scanOperandLeft(_ src: Span<u8>, before endPos: usize, lineLo: usize) -> usize {
        var p: usize = endPos
        while p > lineLo && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 256 { p -%= 1 }
        if p <= lineLo { return endPos }
        var cur: usize = p
        if src[cur -% 1] == ')' || src[cur -% 1] == ']' {
            let cl: u8 = src[cur -% 1]
            let op: u8 = cl == ')' ? '(' : '['
            var d: usize = 1
            cur -%= 1
            while cur > lineLo && d > 0 limit 2048 {
                cur -%= 1
                if src[cur] == cl { d +%= 1 } else if src[cur] == op { d -%= 1 }
            }
        }
        while cur > lineLo && (ExprCaptureSynth.isIdentChar(src[cur -% 1]) || src[cur -% 1] == '.') limit 1024 { cur -%= 1 }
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
        while p < lineHi && (ExprCaptureSynth.isIdentChar(src[p]) || src[p] == '.') limit 1024 { p +%= 1 }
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
        while i < lineHi limit 16_384 {
            let b: u8 = src[i]
            if b == '/' && i +% 1 < lineHi && src[i +% 1] == '/' { break }
            if b == '"' {
                i = SynthCore.findByte(src, from: i +% 1, hi: lineHi, ch: '"') +% 1
                continue
            }
            let id: usize = ExprCaptureSynth.matchCustomOpAt(src, at: i, hi: lineHi, symLo, symHi, opCnt: opCnt)
            if id == 0xFFFF_FFFF {
                i +%= 1
                continue
            }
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
            if nxt > 0 {
                cur = nxt
                i = cur
            } else { i = opEnd }
        }
        SynthCore.pushSlice(src, lo: cur, hi: lineHi, &out, &pos)
    }

    private static fun tryFusePipelineStmt(
        _ src: Span<u8>, lineLo: usize, le: usize, fuseBox: inout Span<usize>,
        _ symLo: Span<usize>, _ symHi: Span<usize>, opCnt: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool {
        var hdr = Span<usize>(stack: 8)
        var fP = Span<usize>(stack: 4)
        var mP = Span<usize>(stack: 4)
        var tP = Span<usize>(stack: 4)
        if !ExprPipeFuse.parsePipeHeader(src, lineLo: lineLo, le: le, &hdr, &fP, &mP, &tP) { return false }
        let id: usize = fuseBox[0]
        fuseBox[0] = id +% 1
        var customOpId: usize = 0xFFFF_FFFF
        if hdr[5] == 1 && opCnt > 0 {
            let cid: usize = ExprCaptureSynth.matchCustomOpAt(src, at: tP[2], hi: tP[3], symLo, symHi, opCnt: opCnt)
            if cid != 0xFFFF_FFFF && (tP[3] -% tP[2]) == (symHi[cid] -% symLo[cid]) { customOpId = cid }
        }
        ExprPipeFuse.emitFusedLoop(src, lineLo: lineLo, le: le, hdr, fP, mP, tP, id: id, customOpId: customOpId, &out, &pos)
        true
    }

    private static fun lineHasWork(_ src: Span<u8>, lineLo: usize, firstLe: usize, le: usize) -> bool {
        var info = Span<usize>(stack: 5)
        if ExprCaptureSynth.parseCustomOpDeclLine(src, lineLo: lineLo, lineHi: firstLe, &info) { return true }
        var hdr = Span<usize>(stack: 8)
        var fP = Span<usize>(stack: 4)
        var mP = Span<usize>(stack: 4)
        var tP = Span<usize>(stack: 4)
        ExprPipeFuse.parsePipeHeader(src, lineLo: lineLo, le: le, &hdr, &fP, &mP, &tP)
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` declares a custom operator or has a fusable collection pipeline.
    pub static fun containsCustomOpOrCapture(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 10 || off > src.count || len > src.count -% off { return false }
        let end: usize = off +% len
        var lineLo: usize = off
        while lineLo < end limit 65_536 {
            let firstLe: usize = SynthCore.findByte(src, from: lineLo, hi: end, ch: '\n')
            let le: usize = ExprPipeFuse.extendMultiLineStmt(src, firstLe: firstLe, maxEnd: end)
            if ExprCaptureSynth.lineHasWork(src, lineLo: lineLo, firstLe: firstLe, le: le) { return true }
            lineLo = le < end ? (le +% 1) : end
        }
        false
    }

    /// Fast trigger helper for `DriverDerive.scanFileFlags`.
    pub static fun matchesTriggerAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == '.' { return ExprPipeFuse.matchesDotTriggerAt(src, at: i, end: end) }
        (b == 'i' && (i == off || !ExprCaptureSynth.isIdentChar(src[i -% 1])) && SynthCore.matchAt(src, at: i, hi: end, b"infix operator "))
            || (b == 'p' && (i == off || !ExprCaptureSynth.isIdentChar(src[i -% 1])) && SynthCore.matchAt(src, at: i, hi: end, b"prefix operator "))
    }

    /// Expands custom `infix`/`prefix operator` declarations + call/infix/prefix sites AND universal capture-fused collection pipelines.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !ExprCaptureSynth.containsCustomOpOrCapture(src, off: 0, len: src.count) { return 0 }
        var symLo = Span<usize>(stack: 128)
        var symHi = Span<usize>(stack: 128)
        var symKind = Span<usize>(stack: 128)
        let opCnt: usize = ExprCaptureSynth.collectCustomOps(src, &symLo, &symHi, &symKind)
        var pos = Span<usize>(stack: 1)
        var fuseBox = Span<usize>(stack: 1)
        var declInfo = Span<usize>(stack: 5)
        var declIdx: usize = 0
        var lineLo: usize = 0
        while lineLo < src.count limit 65_536 {
            let firstLe: usize = SynthCore.findByte(src, from: lineLo, hi: src.count, ch: '\n')
            let le: usize = ExprPipeFuse.extendMultiLineStmt(src, firstLe: firstLe, maxEnd: src.count)
            if opCnt > 0 && ExprCaptureSynth.parseCustomOpDeclLine(src, lineLo: lineLo, lineHi: firstLe, &declInfo) {
                SynthCore.pushSlice(src, lo: lineLo, hi: declInfo[0], &out, &pos)
                SynthCore.pushBytes(b"@inline(always) private fun ", &out, &pos)
                ExprCaptureSynth.pushCustomOpName(declIdx, &out, &pos)
                SynthCore.pushSlice(src, lo: declInfo[4], hi: firstLe, &out, &pos)
                declIdx +%= 1
                if firstLe < src.count { SynthCore.pushByte('\n', &out, &pos) }
                lineLo = firstLe < src.count ? (firstLe +% 1) : src.count
                continue
            }
            if ExprCaptureSynth.tryFusePipelineStmt(src, lineLo: lineLo, le: le, &fuseBox, symLo, symHi, opCnt: opCnt, &out, &pos) {
                if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
                lineLo = le < src.count ? (le +% 1) : src.count
                continue
            }
            if opCnt > 0 { ExprCaptureSynth.rewriteCustomOpsInLine(src, lineLo: lineLo, lineHi: firstLe, symLo, symHi, symKind, opCnt: opCnt, &out, &pos) }
            else { SynthCore.pushSlice(src, lo: lineLo, hi: firstLe, &out, &pos) }
            if firstLe < src.count { SynthCore.pushByte('\n', &out, &pos) }
            lineLo = firstLe < src.count ? (firstLe +% 1) : src.count
        }
        pos[0]
    }
}

test "ExprCaptureSynth lowers custom infix/prefix operators and universal direct/multi-line capture pipelines" {
    let src: Span<u8> = b"mod m\ninfix operator **(_ a: i64, _ b: i64) -> i64 spec { effects no_alloc, no_recursion } { a *% b }\npub fun run(_ xs: Span<i64>, _ limit: i64, _ scale: i64) -> i64 {\n    let p: i64 = 3 ** 4\n    let s: i64 = xs\n        .filter { $0 > limit }\n        .map { $0 *% scale }\n        .sum()\n    let c: usize = xs.filter { $0 > limit }.count()\n    p +% s +% (c as i64)\n}\n"
    expect(ExprCaptureSynth.containsCustomOpOrCapture(src, off: 0, len: src.count))
    var out = Span<u8>(heap: 4096)
    expect(ExprCaptureSynth.expandSource(src, &out) > src.count)
}
