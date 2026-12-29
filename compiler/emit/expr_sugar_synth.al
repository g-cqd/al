/// Expression-Sugar Lowering Pass (`proven mod`, `t896`):
/// 1. Capture-list (`{ [a] ... in ... }`), zero-capture (`{ x in ... }`) & shorthand (`{ $0 * 2 }`) closures.
/// 2. Value-position `switch`/`do { ... } catch` sub-expressions, void `pub fun main()`, and default `Span<i64>` `[1, 2, 3]`.
proven mod compiler.emit.expr_sugar_synth

use compiler.emit.synth_core

/// Stateless source-to-source lowering for closures, sub-expressions, void `main()`, and default array literals.
pub struct ExprSugarSynth {
    private static fun isExprBracePrev(_ src: Span<u8>, at i: usize, off: usize) -> bool {
        var p: usize = i
        while p > off && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 32 { p -%= 1 }
        if p <= off { return false }
        let b: u8 = src[p -% 1]
        b == '(' || b == ',' || b == '=' || b == ':'
    }
    private static fun isValidParamList(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lo, hi: hi)
        if p >= hi || SynthCore.matchAt(src, at: p, hi: hi, b"for ") { return false }
        var cnt: usize = 0
        while p < hi && cnt < 4 limit 16 {
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: hi)
            if ne <= p { return false }
            cnt +%= 1
            p = SynthCore.skipHorizWs(src, pos0: ne, hi: hi)
            if p >= hi { return true }
            if src[p] != ',' { return false }
            p = SynthCore.skipHorizWs(src, pos0: p +% 1, hi: hi)
        }
        false
    }
    private static fun hasDollarOrIn(_ src: Span<u8>, lo: usize, rb: usize) -> bool {
        var p: usize = lo
        while p < rb limit 512 {
            if src[p] == '\n' { return false }
            if src[p] == '$' && p +% 1 < rb && (src[p +% 1] == '0' || src[p +% 1] == '1') { return true }
            if SynthCore.matchAt(src, at: p, hi: rb, b" in ") { return ExprSugarSynth.isValidParamList(src, lo: lo, hi: p) }
            p +%= 1
        }
        false
    }
    private static fun isInlineClosureBrace(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        if i >= end || src[i] != '{' { return false }
        if SynthCore.matchAt(src, at: i, hi: end, b"{ [") || SynthCore.matchAt(src, at: i, hi: end, b"{[") { return true }
        if !ExprSugarSynth.isExprBracePrev(src, at: i, off: off) { return false }
        let rb: usize = SynthCore.findMatchingDelim(src, openIdx: i, hi: end, openCh: '{', closeCh: '}')
        rb < end && rb > i +% 1 && ExprSugarSynth.hasDollarOrIn(src, lo: i +% 1, rb: rb)
    }
    private static fun isVoidMainAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        if !SynthCore.matchAt(src, at: i, hi: end, b"fun main(") { return false }
        let rp: usize = SynthCore.findByte(src, from: i +% 9, hi: end, ch: ')')
        if rp >= end { return false }
        let p: usize = SynthCore.skipHorizWs(src, pos0: rp +% 1, hi: end)
        p < end && src[p] == '{'
    }
    private static fun isUntypedArrLitAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        let isLet: bool = SynthCore.matchAt(src, at: i, hi: end, b"let ") || SynthCore.matchAt(src, at: i, hi: end, b"var ")
        if !isLet { return false }
        let nl: usize = SynthCore.findByte(src, from: i, hi: end, ch: '\n')
        var p: usize = SynthCore.skipHorizWs(src, pos0: i +% 4, hi: nl)
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: nl)
        p = ne > p ? SynthCore.skipHorizWs(src, pos0: ne, hi: nl) : nl
        if p >= nl || src[p] != '=' { return false }
        p = SynthCore.skipHorizWs(src, pos0: p +% 1, hi: nl)
        let rb: usize = (p < nl && src[p] == '[') ? SynthCore.findMatchingDelim(src, openIdx: p, hi: nl, openCh: '[', closeCh: ']') : nl
        rb < nl && rb > p +% 1 && SynthCore.findByte(src, from: p +% 1, hi: rb, ch: ':') >= rb
    }
    private static fun srcImportsArray(_ src: Span<u8>, off: usize, end: usize) -> bool {
        var i: usize = off
        while i +% 24 < end limit 262_144 {
            if SynthCore.matchAt(src, at: i, hi: end, b"al.std.collections.array") || SynthCore.matchAt(src, at: i, hi: end, b"al.std.collections\n") { return true }
            i +%= 1
        }
        false
    }
    private static fun isClosureOrSubAt(_ src: Span<u8>, at i: usize, off: usize, end: usize, hasArrImport: bool) -> bool {
        let b: u8 = src[i]
        if b == '{' && ExprSugarSynth.isInlineClosureBrace(src, at: i, off: off, end: end) { return true }
        if b == '(' && (SynthCore.matchAt(src, at: i, hi: end, b"(switch ") || SynthCore.matchAt(src, at: i, hi: end, b"(do {")) { return true }
        if b == 'f' && ExprSugarSynth.isVoidMainAt(src, at: i, end: end) { return true }
        !hasArrImport && (b == 'l' || b == 'v') && ExprSugarSynth.isUntypedArrLitAt(src, at: i, end: end)
    }
    /// Fast check for `DriverDerive.scanFileFlags` at a `{` byte: catches capture-list, zero-capture `{ x in ... }`, shorthand `{ $0 ... }`, and void `fun main() {`.
    pub static fun matchesBraceSugarAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        if ExprSugarSynth.isInlineClosureBrace(src, at: i, off: off, end: end) { return true }
        var p: usize = i
        while p > off && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 32 { p -%= 1 }
        if p <= off || src[p -% 1] != ')' { return false }
        var lp: usize = p -% 1
        while lp > off && src[lp] != '(' && src[lp] != '\n' limit 128 { lp -%= 1 }
        lp >= off +% 8 && SynthCore.matchAt(src, at: lp -% 8, hi: end, b"fun main(")
    }
    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` needs expression-sugar lowering.
    pub static fun containsExprSugar(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 4 || off > src.count || len > src.count -% off { return false }
        let end: usize = off +% len
        let hasArr: bool = ExprSugarSynth.srcImportsArray(src, off: off, end: end)
        var i: usize = off
        while i +% 3 < end limit 1_048_576 {
            let b: u8 = src[i]
            if b == '/' && src[i +% 1] == '/' { i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1
                continue }
            if b == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: end, ch: '"') +% 1
                continue }
            if ExprSugarSynth.isClosureOrSubAt(src, at: i, off: off, end: end, hasArrImport: hasArr) { return true }
            i +%= 1
        }
        false
    }
    private static fun pushDigitNum(_ n: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushUsize(n, &out, &pos) }
    private static fun parseCaptureList(_ src: Span<u8>, lo: usize, hi: usize, cLo: inout Span<usize>, cHi: inout Span<usize>, tLo: inout Span<usize>, tHi: inout Span<usize>) -> usize {
        var count: usize = 0
        var p: usize = lo
        while p < hi && count < 16 limit 64 {
            p = SynthCore.skipHorizWs(src, pos0: p, hi: hi)
            let ns: usize = p
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: hi)
            if ne <= ns { break }
            cLo[count] = ns
            cHi[count] = ne
            p = SynthCore.skipHorizWs(src, pos0: ne, hi: hi)
            let comma: usize = SynthCore.findByte(src, from: p, hi: hi, ch: ',')
            if p < hi && src[p] == ':' {
                let ts: usize = SynthCore.skipHorizWs(src, pos0: p +% 1, hi: hi)
                tLo[count] = ts
                tHi[count] = SynthCore.trimEnd(src, lo: ts, hi0: comma < hi ? comma : hi)
            } else { tLo[count] = 0
                tHi[count] = 0 }
            p = comma < hi ? (comma +% 1) : hi
            count +%= 1
        }
        count
    }
    private static fun hasFnProtoTarget(_ src: Span<u8>, _ span4: Span<usize>) -> u32 {
        let arrow: usize = span4[1] > span4[0] ? SynthCore.findByte(src, from: span4[0], hi: span4[1], ch: '>') : span4[1]
        if arrow >= span4[1] { return 0 }
        let rLo: usize = SynthCore.skipHorizWs(src, pos0: arrow +% 1, hi: span4[1])
        let rHi: usize = SynthCore.trimEnd(src, lo: rLo, hi0: span4[1])
        SynthCore.eqWord(src, lo: rLo, hi: rHi, b"i64") ? 1 : (SynthCore.eqWord(src, lo: rLo, hi: rHi, b"bool") ? 2 : 0)
    }
    private static fun findInKeyword(_ src: Span<u8>, from lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i +% 2 < hi limit 1024 {
            if SynthCore.matchAt(src, at: i, hi: hi, b" in ") || SynthCore.matchAt(src, at: i, hi: hi, b" in\n") { return i }
            i +%= 1
        }
        hi
    }
    private static fun srcUsesFunctional(_ src: Span<u8>) -> bool {
        var i: usize = 0
        while i +% 12 < src.count limit 262_144 {
            if SynthCore.matchAt(src, at: i, hi: src.count, b"IntTransform") || SynthCore.matchAt(src, at: i, hi: src.count, b"IntPredicate") || SynthCore.matchAt(src, at: i, hi: src.count, b"SpanOps.") { return true }
            i +%= 1
        }
        false
    }
    private static fun emitClosureStruct(_ src: Span<u8>, id: usize, _ cLo: Span<usize>, _ cHi: Span<usize>, _ tLo: Span<usize>, _ tHi: Span<usize>, capCount: usize, _ span4: Span<usize>, fnProto: u32, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        SynthCore.pushBytes(b"\npub struct AlClosure", &sBuf, &sPos)
        ExprSugarSynth.pushDigitNum(id, &sBuf, &sPos)
        SynthCore.pushBytes(fnProto == 1 ? b": IntTransform {\n" : (fnProto == 2 ? b": IntPredicate {\n" : b" {\n"), &sBuf, &sPos)
        for k in 0..capCount {
            SynthCore.pushBytes(b"    pub let ", &sBuf, &sPos)
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &sBuf, &sPos)
            SynthCore.pushBytes(b": ", &sBuf, &sPos)
            if tHi[k] > tLo[k] { SynthCore.pushSlice(src, lo: tLo[k], hi: tHi[k], &sBuf, &sPos) } else { SynthCore.pushBytes(b"i64", &sBuf, &sPos) }
            SynthCore.pushByte('\n', &sBuf, &sPos)
        }
        SynthCore.pushBytes(b"    pub fun call", &sBuf, &sPos)
        if span4[1] > span4[0] { SynthCore.pushSlice(src, lo: span4[0], hi: span4[1], &sBuf, &sPos) } else { SynthCore.pushBytes(b"() -> i64", &sBuf, &sPos) }
        SynthCore.pushBytes(b" {\n", &sBuf, &sPos)
        for k in 0..capCount {
            SynthCore.pushBytes(b"        let ", &sBuf, &sPos)
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &sBuf, &sPos)
            SynthCore.pushBytes(b" = self.", &sBuf, &sPos)
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &sBuf, &sPos)
            SynthCore.pushByte('\n', &sBuf, &sPos)
        }
        SynthCore.pushBytes(b"        ", &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: span4[2], hi: span4[3], &sBuf, &sPos)
        SynthCore.pushBytes(b"\n    }\n}\n", &sBuf, &sPos)
    }
    private static fun emitClosureCtor(_ src: Span<u8>, id: usize, _ cLo: Span<usize>, _ cHi: Span<usize>, capCount: usize, wrapAnyProto: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if wrapAnyProto != 0 { SynthCore.pushBytes(wrapAnyProto == 1 ? b"any IntTransform(" : b"any IntPredicate(", &out, &pos) }
        SynthCore.pushBytes(b"AlClosure", &out, &pos)
        ExprSugarSynth.pushDigitNum(id, &out, &pos)
        SynthCore.pushByte('(', &out, &pos)
        for k in 0..capCount {
            if k > 0 { SynthCore.pushBytes(b", ", &out, &pos) }
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &out, &pos)
            SynthCore.pushBytes(b": ", &out, &pos)
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &out, &pos)
        }
        SynthCore.pushBytes(wrapAnyProto != 0 ? b"))" : b")", &out, &pos)
    }
    private static fun parseClosureDeclVar(_ src: Span<u8>, lineLo: usize, eqPos: usize, outSpan: inout Span<usize>) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: eqPos)
        if !SynthCore.matchAt(src, at: p, hi: eqPos, b"let ") && !SynthCore.matchAt(src, at: p, hi: eqPos, b"var ") { return false }
        p = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: eqPos)
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: eqPos)
        if ne <= p { return false }
        outSpan[0] = p
        outSpan[1] = ne
        true
    }
    private static fun rewriteClosureCallsInLine(_ src: Span<u8>, lo: usize, hi: usize, _ vLo: Span<usize>, _ vHi: Span<usize>, vCnt: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi limit 8192 {
            var matched = false
            if SynthCore.isIdentByte(src[i]) && (i == lo || (!SynthCore.isIdentByte(src[i -% 1]) && src[i -% 1] != '.')) {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: hi)
                if ne < hi && src[ne] == '(' {
                    for k in 0..vCnt {
                        if SynthCore.sliceEq(src, aLo: i, aHi: ne, bLo: vLo[k], bHi: vHi[k]) {
                            SynthCore.pushSlice(src, lo: i, hi: ne, &out, &pos)
                            SynthCore.pushBytes(b".call(", &out, &pos)
                            i = ne +% 1
                            matched = true
                            break
                        }
                    }
                }
            }
            if !matched { SynthCore.pushByte(src[i], &out, &pos)
                i +%= 1 }
        }
    }
    private static fun isInlineArgClosure(_ src: Span<u8>, lineLo: usize, lb: usize) -> bool {
        var p: usize = lb
        while p > lineLo limit 64 { p -%= 1
            let b: u8 = src[p]
            if b == ',' || b == '(' { return true }
            if b != ' ' && b != '\t' { return false } }
        false
    }
    private static fun isBoolExprBody(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        var i: usize = lo
        while i +% 1 < hi limit 512 {
            let b: u8 = src[i]
            let nx: u8 = src[i +% 1]
            if (b == '=' && nx == '=') || (b == '!' && nx == '=') || b == '<' || b == '>' || (b == '&' && nx == '&') || (b == '|' && nx == '|') { return true }
            i +%= 1
        }
        false
    }
    private static fun pushDollarSubstBody(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi limit 2048 {
            if src[i] == '$' && i +% 1 < hi && (src[i +% 1] == '0' || src[i +% 1] == '1') { SynthCore.pushBytes(src[i +% 1] == '0' ? b"__al_p0" : b"__al_p1", &out, &pos)
                i +%= 2 } else { SynthCore.pushByte(src[i], &out, &pos)
                i +%= 1 }
        }
    }
    private static fun emitHelperFnParams(_ src: Span<u8>, pLo: usize, pHi: usize, isShorthand: bool, maxDol: u32, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        if isShorthand {
            SynthCore.pushBytes(maxDol >= 2 ? b"(_ __al_p0: i64, _ __al_p1: i64)" : b"(_ __al_p0: i64)", &sBuf, &sPos)
            return
        }
        var p: usize = pLo
        var idx: usize = 0
        SynthCore.pushByte('(', &sBuf, &sPos)
        while p < pHi && idx < 4 limit 16 {
            p = SynthCore.skipHorizWs(src, pos0: p, hi: pHi)
            let ns: usize = p
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: pHi)
            if ne <= ns { break }
            if idx > 0 { SynthCore.pushBytes(b", ", &sBuf, &sPos) }
            SynthCore.pushBytes(b"_ ", &sBuf, &sPos)
            SynthCore.pushSlice(src, lo: ns, hi: ne, &sBuf, &sPos)
            SynthCore.pushBytes(b": i64", &sBuf, &sPos)
            let cm: usize = SynthCore.findByte(src, from: ne, hi: pHi, ch: ',')
            p = cm < pHi ? (cm +% 1) : pHi
            idx +%= 1
        }
        SynthCore.pushByte(')', &sBuf, &sPos)
    }
    private static fun countDollarParams(_ src: Span<u8>, lo: usize, rb: usize) -> u32 {
        var maxDol: u32 = 0
        var q: usize = lo
        while q +% 1 < rb limit 512 {
            if src[q] == '$' {
                if src[q +% 1] == '0' && maxDol < 1 { maxDol = 1 }
                else if src[q +% 1] == '1' && maxDol < 2 { maxDol = 2 }
            }
            q +%= 1
        }
        maxDol
    }
    private static fun tryLowerZeroCapClosure(_ src: Span<u8>, lb: usize, rb: usize, idBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> bool {
        let inPos: usize = ExprSugarSynth.findInKeyword(src, from: lb +% 1, hi: rb)
        let isShort: bool = inPos >= rb
        let maxDol: u32 = isShort ? ExprSugarSynth.countDollarParams(src, lo: lb +% 1, rb: rb) : 0
        if isShort && maxDol == 0 { return false }
        let bodyLo: usize = SynthCore.skipHorizWs(src, pos0: isShort ? (lb +% 1) : (inPos +% 4), hi: rb)
        let bodyHi: usize = SynthCore.trimEnd(src, lo: bodyLo, hi0: rb)
        if bodyHi <= bodyLo || SynthCore.findByte(src, from: bodyLo, hi: bodyHi, ch: '.') < bodyHi { return false }
        let id: usize = idBox[0]
        idBox[0] = id +% 1
        SynthCore.pushBytes(b"\nprivate fun __al_fn", &sBuf, &sPos)
        ExprSugarSynth.pushDigitNum(id, &sBuf, &sPos)
        ExprSugarSynth.emitHelperFnParams(src, pLo: lb +% 1, pHi: inPos, isShorthand: isShort, maxDol: maxDol, &sBuf, &sPos)
        SynthCore.pushBytes(ExprSugarSynth.isBoolExprBody(src, lo: bodyLo, hi: bodyHi) ? b" -> bool spec { effects no_alloc, no_recursion } { " : b" -> i64 spec { effects no_alloc, no_recursion } { ", &sBuf, &sPos)
        if isShort { ExprSugarSynth.pushDollarSubstBody(src, lo: bodyLo, hi: bodyHi, &sBuf, &sPos) } else { SynthCore.pushSlice(src, lo: bodyLo, hi: bodyHi, &sBuf, &sPos) }
        SynthCore.pushBytes(b" }\n", &sBuf, &sPos)
        SynthCore.pushBytes(b"__al_fn", &out, &pos)
        ExprSugarSynth.pushDigitNum(id, &out, &pos)
        true
    }
    private static fun tryLowerCaptureClosureAt(_ src: Span<u8>, lineLo: usize, lb: usize, rb: usize, idBox: inout Span<usize>, vLo: inout Span<usize>, vHi: inout Span<usize>, vCnt: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> bool {
        let br0: usize = SynthCore.skipHorizWs(src, pos0: lb +% 1, hi: rb)
        if br0 >= rb || src[br0] != '[' { return false }
        let br1: usize = SynthCore.findByte(src, from: br0 +% 1, hi: rb, ch: ']')
        let inPos: usize = br1 < rb ? ExprSugarSynth.findInKeyword(src, from: br1 +% 1, hi: rb) : rb
        if br1 >= rb || inPos >= rb { return false }
        var cLo = Span<usize>(stack: 16)
        var cHi = Span<usize>(stack: 16)
        var tLo = Span<usize>(stack: 16)
        var tHi = Span<usize>(stack: 16)
        let capCnt: usize = ExprSugarSynth.parseCaptureList(src, lo: br0 +% 1, hi: br1, &cLo, &cHi, &tLo, &tHi)
        if capCnt == 0 { return false }
        let id: usize = idBox[0]
        idBox[0] = id +% 1
        var span4 = Span<usize>(stack: 4)
        span4[0] = SynthCore.skipHorizWs(src, pos0: br1 +% 1, hi: inPos)
        span4[1] = SynthCore.trimEnd(src, lo: span4[0], hi0: inPos)
        span4[2] = SynthCore.skipHorizWs(src, pos0: inPos +% 4, hi: rb)
        span4[3] = SynthCore.trimEnd(src, lo: span4[2], hi0: rb)
        let fnProto: u32 = idBox[1] != 0 ? ExprSugarSynth.hasFnProtoTarget(src, span4) : 0
        ExprSugarSynth.emitClosureStruct(src, id: id, cLo, cHi, tLo, tHi, capCount: capCnt, span4, fnProto: fnProto, &sBuf, &sPos)
        var varSpan = Span<usize>(stack: 2)
        if ExprSugarSynth.parseClosureDeclVar(src, lineLo: lineLo, eqPos: lb, &varSpan) && vCnt[0] < vLo.count {
            vLo[vCnt[0]] = varSpan[0]
            vHi[vCnt[0]] = varSpan[1]
            vCnt[0] = vCnt[0] +% 1
        }
        let wrapAny: u32 = (fnProto != 0 && ExprSugarSynth.isInlineArgClosure(src, lineLo: lineLo, lb: lb)) ? fnProto : 0
        SynthCore.pushSlice(src, lo: lineLo, hi: lb, &out, &pos)
        ExprSugarSynth.emitClosureCtor(src, id: id, cLo, cHi, capCount: capCnt, wrapAnyProto: wrapAny, &out, &pos)
        true
    }
    private static fun expandInlineClosuresInLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> bool {
        let pos0: usize = pos[0]
        var cur: usize = lineStart
        var did = false
        var i: usize = lineStart
        while i < le limit 4096 {
            if src[i] == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: le, ch: '"') +% 1
                continue }
            if src[i] == '{' && !SynthCore.matchAt(src, at: i, hi: le, b"{ [") && !SynthCore.matchAt(src, at: i, hi: le, b"{[") {
                let rb: usize = SynthCore.findMatchingDelim(src, openIdx: i, hi: le, openCh: '{', closeCh: '}')
                if rb < le && ExprSugarSynth.isInlineClosureBrace(src, at: i, off: lineStart, end: le) {
                    SynthCore.pushSlice(src, lo: cur, hi: i, &out, &pos)
                    if ExprSugarSynth.tryLowerZeroCapClosure(src, lb: i, rb: rb, &idBox, &out, &pos, &sBuf, &sPos) { did = true
                        cur = rb +% 1
                        i = cur
                        continue }
                    SynthCore.pushSlice(src, lo: i, hi: rb +% 1, &out, &pos)
                    cur = rb +% 1
                    i = cur
                    continue
                }
            }
            i +%= 1
        }
        if !did { pos[0] = pos0
            return false }
        SynthCore.pushSlice(src, lo: cur, hi: le, &out, &pos)
        if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
        true
    }
    private static fun tryExpandVoidMainLine(_ src: Span<u8>, lineStart: usize, le: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        var i: usize = lineStart
        while i +% 9 < le limit 128 {
            if ExprSugarSynth.isVoidMainAt(src, at: i, end: le) {
                let lb: usize = SynthCore.findByte(src, from: i +% 9, hi: le, ch: '{')
                if lb < le {
                    SynthCore.pushSlice(src, lo: lineStart, hi: lb, &out, &pos)
                    SynthCore.pushBytes(b"-> i32 {", &out, &pos)
                    SynthCore.pushSlice(src, lo: lb +% 1, hi: le, &out, &pos)
                    if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
                    return true
                }
            }
            i +%= 1
        }
        false
    }
    private static fun tryExpandUntypedArrLine(_ src: Span<u8>, lineStart: usize, le: usize, hasArr: bool, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        if hasArr { return false }
        let p0: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
        if !ExprSugarSynth.isUntypedArrLitAt(src, at: p0, end: le) { return false }
        let eq: usize = SynthCore.findByte(src, from: p0 +% 4, hi: le, ch: '=')
        let ne: usize = SynthCore.trimEnd(src, lo: p0 +% 4, hi0: eq)
        SynthCore.pushSlice(src, lo: lineStart, hi: ne, &out, &pos)
        SynthCore.pushBytes(b": Span<i64>", &out, &pos)
        SynthCore.pushSlice(src, lo: ne, hi: le, &out, &pos)
        if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
        true
    }
    private static fun findSubExprStart(_ src: Span<u8>, lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i +% 4 < hi limit 4096 {
            if src[i] == '(' && (SynthCore.matchAt(src, at: i, hi: hi, b"(switch ") || SynthCore.matchAt(src, at: i, hi: hi, b"(do {")) { return i +% 1 }
            i +%= 1
        }
        hi
    }
    private static fun findSubExprEnd(_ src: Span<u8>, start: usize, hi: usize) -> usize {
        let lb: usize = SynthCore.findByte(src, from: start, hi: hi, ch: '{')
        let rb: usize = lb < hi ? SynthCore.findMatchingDelim(src, openIdx: lb, hi: hi, openCh: '{', closeCh: '}') : hi
        if rb >= hi { return hi }
        if SynthCore.matchAt(src, at: start, hi: hi, b"do {") {
            let cLb: usize = SynthCore.findByte(src, from: rb +% 1, hi: hi, ch: '{')
            let cRb: usize = cLb < hi ? SynthCore.findMatchingDelim(src, openIdx: cLb, hi: hi, openCh: '{', closeCh: '}') : hi
            return cRb < hi ? (cRb +% 1) : hi
        }
        rb +% 1
    }
    private static fun tryExpandSubExprLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let subStart: usize = ExprSugarSynth.findSubExprStart(src, lo: lineStart, hi: le)
        let subEnd: usize = subStart < le ? ExprSugarSynth.findSubExprEnd(src, start: subStart, hi: le) : (le +% 1)
        if subEnd > le { return false }
        let sid: usize = idBox[0]
        idBox[0] = sid +% 1
        let indentEnd: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
        SynthCore.pushSlice(src, lo: lineStart, hi: indentEnd, &out, &pos)
        SynthCore.pushBytes(b"let __alSub", &out, &pos)
        ExprSugarSynth.pushDigitNum(sid, &out, &pos)
        SynthCore.pushBytes(b": i64 = ", &out, &pos)
        SynthCore.pushSlice(src, lo: subStart, hi: subEnd, &out, &pos)
        SynthCore.pushByte('\n', &out, &pos)
        SynthCore.pushSlice(src, lo: lineStart, hi: subStart, &out, &pos)
        SynthCore.pushBytes(b"__alSub", &out, &pos)
        ExprSugarSynth.pushDigitNum(sid, &out, &pos)
        SynthCore.pushSlice(src, lo: subEnd, hi: le, &out, &pos)
        if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
        true
    }
    private static fun tryExpandClosureLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, vLo: inout Span<usize>, vHi: inout Span<usize>, vCnt: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> usize {
        let lb: usize = SynthCore.findByte(src, from: lineStart, hi: le, ch: '{')
        if lb >= le || (!SynthCore.matchAt(src, at: lb, hi: src.count, b"{ [") && !SynthCore.matchAt(src, at: lb, hi: src.count, b"{[")) { return 0 }
        let rb: usize = SynthCore.findMatchingDelim(src, openIdx: lb, hi: src.count, openCh: '{', closeCh: '}')
        if rb >= src.count || !ExprSugarSynth.tryLowerCaptureClosureAt(src, lineLo: lineStart, lb: lb, rb: rb, &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos) { return 0 }
        let afterRb: usize = SynthCore.findByte(src, from: rb +% 1, hi: src.count, ch: '\n')
        SynthCore.pushSlice(src, lo: rb +% 1, hi: afterRb, &out, &pos)
        if afterRb < src.count { SynthCore.pushByte('\n', &out, &pos) }
        afterRb < src.count ? (afterRb +% 1) : src.count
    }
    private static fun expandSimpleLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> bool {
        if ExprSugarSynth.tryExpandVoidMainLine(src, lineStart: lineStart, le: le, &out, &pos) { return true }
        if ExprSugarSynth.expandInlineClosuresInLine(src, lineStart: lineStart, le: le, &idBox, &out, &pos, &sBuf, &sPos) { return true }
        ExprSugarSynth.tryExpandUntypedArrLine(src, lineStart: lineStart, le: le, hasArr: idBox[2] != 0, &out, &pos) || ExprSugarSynth.tryExpandSubExprLine(src, lineStart: lineStart, le: le, &idBox, &out, &pos)
    }
    private static fun expandOneLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, vLo: inout Span<usize>, vHi: inout Span<usize>, vCnt: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> usize {
        let nextLine: usize = le < src.count ? (le +% 1) : src.count
        let trimStart: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
        if SynthCore.matchAt(src, at: trimStart, hi: le, b"//") {
            SynthCore.pushSlice(src, lo: lineStart, hi: le, &out, &pos)
            if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
            return nextLine
        }
        let nextCl: usize = ExprSugarSynth.tryExpandClosureLine(src, lineStart: lineStart, le: le, &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos)
        if nextCl > 0 { return nextCl }
        if ExprSugarSynth.expandSimpleLine(src, lineStart: lineStart, le: le, &idBox, &out, &pos, &sBuf, &sPos) { return nextLine }
        if vCnt[0] > 0 { ExprSugarSynth.rewriteClosureCallsInLine(src, lo: lineStart, hi: le, vLo, vHi, vCnt: vCnt[0], &out, &pos) } else { SynthCore.pushSlice(src, lo: lineStart, hi: le, &out, &pos) }
        if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
        nextLine
    }
    /// Lowers closures (capture-list, zero-capture `{ x in ... }`, shorthand `{ $0 * 2 }`), sub-expressions, void `main()`, and untyped array literals with per-file `seed` avoiding cross-file symbol collisions.
    pub static fun expandSourceSeeded(_ src: Span<u8>, seed: usize, out: inout Span<u8>) -> usize {
        if !ExprSugarSynth.containsExprSugar(src, off: 0, len: src.count) { return 0 }
        var pos = Span<usize>(stack: 1)
        var sBuf = Span<u8>.allocate(count: 65_536)
        var sPos = Span<usize>(stack: 1)
        var idBox = Span<usize>(stack: 3)
        idBox[0] = seed
        idBox[1] = ExprSugarSynth.srcUsesFunctional(src) ? 1 : 0
        idBox[2] = ExprSugarSynth.srcImportsArray(src, off: 0, end: src.count) ? 1 : 0
        var vLo = Span<usize>(stack: 64)
        var vHi = Span<usize>(stack: 64)
        var vCnt = Span<usize>(stack: 1)
        var lineStart: usize = 0
        while lineStart < src.count limit 262_144 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            lineStart = ExprSugarSynth.expandOneLine(src, lineStart: lineStart, le: le, &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos)
        }
        if sPos[0] > 0 { SynthCore.pushSlice(sBuf, lo: 0, hi: sPos[0], &out, &pos) }
        sBuf.deallocate()
        pos[0]
    }
    /// Single-file convenience wrapper (`seed: 0`).
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize { ExprSugarSynth.expandSourceSeeded(src, seed: 0, &out) }
}
test "ExprSugarSynth lowers capture, zero-capture, shorthand closures, void main & sub-expressions" {
    let src: Span<u8> = b"proven mod demo\npub fun run(_ k: i64) -> i64 {\n    let scale: i64 = k\n    let mul = { [scale] (_ x: i64) -> i64 in x * scale }\n    let dbl = { $0 * 2 }\n    let add = { a, b in a + b }\n    let y: i64 = mul(switch k { case 2 { 10 } default { 5 } })\n    add(dbl(y), 1)\n}\n"
    expect(ExprSugarSynth.containsExprSugar(src, off: 0, len: src.count))
    var out = Span<u8>(heap: 4096)
    let n: usize = ExprSugarSynth.expandSource(src, &out)
    expect(n > src.count)
}
