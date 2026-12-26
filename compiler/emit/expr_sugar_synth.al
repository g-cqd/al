/// Expression-Sugar Lowering Pass (`proven mod`):
/// 1. Explicit capture-list closures (`let f = { [a, b] (_ x: i64) -> i64 in body }` + `f(arg)` calls)
///    lowered into zero-GC value structs `__AlClosureN` verified by `FormalSAT` & `OwnershipLinear`.
/// 2. Value-position `switch` & `do { ... } catch` sub-expressions inside function calls / expressions
///    (`foo(switch x { ... })`, `expect(do { try f() } catch { 0 } == 0)`) hoisted cleanly before the statement.
proven mod compiler.emit.expr_sugar_synth

use compiler.emit.synth_core

/// Stateless source-to-source lowering for explicit capture-list closures & sub-expression `switch`/`do`.
pub struct ExprSugarSynth {
    private static fun isClosureOrSubAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == '{' && (SynthCore.matchAt(src, at: i, hi: end, b"{ [") || SynthCore.matchAt(src, at: i, hi: end, b"{[")) {
            return true
        }
        b == '(' && (SynthCore.matchAt(src, at: i, hi: end, b"(switch ") || SynthCore.matchAt(src, at: i, hi: end, b"(do {"))
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains `{ [` (capture-list closure)
    /// or `(switch ` / `(do {` (value-position sub-expression) in non-comment code.
    pub static fun containsExprSugar(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 4 || off > src.count || len > src.count -% off {
            return false
        }
        let end: usize = off +% len
        var i: usize = off
        while i +% 3 < end limit 262_144 {
            let b: u8 = src[i]
            if b == '/' && src[i +% 1] == '/' {
                i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1
                continue
            }
            if b == '"' {
                i = SynthCore.findByte(src, from: i +% 1, hi: end, ch: '"') +% 1
                continue
            }
            if ExprSugarSynth.isClosureOrSubAt(src, at: i, end: end) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun pushDigitNum(_ n: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if n >= 10 {
            SynthCore.pushByte(('0' as usize +% ((n / 10) % 10)) as u8, &out, &pos)
        }
        SynthCore.pushByte(('0' as usize +% (n % 10)) as u8, &out, &pos)
    }

    private static fun parseCaptureList(
        _ src: Span<u8>, lo: usize, hi: usize,
        cLo: inout Span<usize>, cHi: inout Span<usize>, tLo: inout Span<usize>, tHi: inout Span<usize>
    ) -> usize {
        var count: usize = 0
        var p: usize = lo
        while p < hi && count < 8 limit 32 {
            p = SynthCore.skipHorizWs(src, pos0: p, hi: hi)
            if p >= hi {
                break
            }
            let ns: usize = p
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: hi)
            if ne <= ns {
                break
            }
            cLo[count] = ns
            cHi[count] = ne
            p = SynthCore.skipHorizWs(src, pos0: ne, hi: hi)
            if p < hi && src[p] == ':' {
                let ts: usize = SynthCore.skipHorizWs(src, pos0: p +% 1, hi: hi)
                let comma: usize = SynthCore.findByte(src, from: ts, hi: hi, ch: ',')
                let te: usize = SynthCore.trimEnd(src, lo: ts, hi0: comma < hi ? comma : hi)
                tLo[count] = ts
                tHi[count] = te
                p = comma < hi ? (comma +% 1) : hi
            } else {
                tLo[count] = 0
                tHi[count] = 0
                let comma: usize = SynthCore.findByte(src, from: p, hi: hi, ch: ',')
                p = comma < hi ? (comma +% 1) : hi
            }
            count +%= 1
        }
        count
    }

    private static fun findInKeyword(_ src: Span<u8>, from lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i +% 2 < hi limit 1024 {
            if SynthCore.matchAt(src, at: i, hi: hi, b" in ") || SynthCore.matchAt(src, at: i, hi: hi, b" in\n") {
                return i
            }
            i +%= 1
        }
        hi
    }

    private static fun hasFnProtoTarget(_ src: Span<u8>, _ span4: Span<usize>) -> u32 {
        let sigLo: usize = span4[0]
        let sigHi: usize = span4[1]
        if sigHi <= sigLo {
            return 0
        }
        let arrow: usize = SynthCore.findByte(src, from: sigLo, hi: sigHi, ch: '>')
        if arrow >= sigHi {
            return 0
        }
        let rLo: usize = SynthCore.skipHorizWs(src, pos0: arrow +% 1, hi: sigHi)
        let rHi: usize = SynthCore.trimEnd(src, lo: rLo, hi0: sigHi)
        if SynthCore.eqWord(src, lo: rLo, hi: rHi, b"i64") {
            return 1 // IntTransform
        }
        SynthCore.eqWord(src, lo: rLo, hi: rHi, b"bool") ? 2 : 0 // IntPredicate
    }

    private static fun srcUsesFunctional(_ src: Span<u8>) -> bool {
        var i: usize = 0
        while i +% 12 < src.count limit 65_536 {
            if SynthCore.matchAt(src, at: i, hi: src.count, b"IntTransform") || SynthCore.matchAt(src, at: i, hi: src.count, b"IntPredicate") || SynthCore.matchAt(src, at: i, hi: src.count, b"SpanOps.") {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun emitClosureStruct(
        _ src: Span<u8>, id: usize,
        _ cLo: Span<usize>, _ cHi: Span<usize>, _ tLo: Span<usize>, _ tHi: Span<usize>, capCount: usize,
        _ span4: Span<usize>, fnProto: u32, sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"\npub struct AlClosure", &sBuf, &sPos)
        ExprSugarSynth.pushDigitNum(id, &sBuf, &sPos)
        if fnProto == 1 {
            SynthCore.pushBytes(b": IntTransform {\n", &sBuf, &sPos)
        } else if fnProto == 2 {
            SynthCore.pushBytes(b": IntPredicate {\n", &sBuf, &sPos)
        } else {
            SynthCore.pushBytes(b" {\n", &sBuf, &sPos)
        }
        for k in 0..capCount {
            SynthCore.pushBytes(b"    pub let ", &sBuf, &sPos)
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &sBuf, &sPos)
            SynthCore.pushBytes(b": ", &sBuf, &sPos)
            if tHi[k] > tLo[k] {
                SynthCore.pushSlice(src, lo: tLo[k], hi: tHi[k], &sBuf, &sPos)
            } else {
                SynthCore.pushBytes(b"i64", &sBuf, &sPos)
            }
            SynthCore.pushByte('\n', &sBuf, &sPos)
        }
        SynthCore.pushBytes(b"    pub fun call", &sBuf, &sPos)
        if span4[1] > span4[0] {
            SynthCore.pushSlice(src, lo: span4[0], hi: span4[1], &sBuf, &sPos)
        } else {
            SynthCore.pushBytes(b"() -> i64", &sBuf, &sPos)
        }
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

    private static fun emitClosureCtor(
        _ src: Span<u8>, id: usize, _ cLo: Span<usize>, _ cHi: Span<usize>, capCount: usize,
        wrapAnyProto: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if wrapAnyProto == 1 {
            SynthCore.pushBytes(b"any IntTransform(", &out, &pos)
        } else if wrapAnyProto == 2 {
            SynthCore.pushBytes(b"any IntPredicate(", &out, &pos)
        }
        SynthCore.pushBytes(b"AlClosure", &out, &pos)
        ExprSugarSynth.pushDigitNum(id, &out, &pos)
        SynthCore.pushByte('(', &out, &pos)
        for k in 0..capCount {
            if k > 0 {
                SynthCore.pushBytes(b", ", &out, &pos)
            }
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &out, &pos)
            SynthCore.pushBytes(b": ", &out, &pos)
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &out, &pos)
        }
        SynthCore.pushByte(')', &out, &pos)
        if wrapAnyProto != 0 {
            SynthCore.pushByte(')', &out, &pos)
        }
    }

    private static fun parseClosureDeclVar(_ src: Span<u8>, lineLo: usize, eqPos: usize, outSpan: inout Span<usize>) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: eqPos)
        if SynthCore.matchAt(src, at: p, hi: eqPos, b"let ") || SynthCore.matchAt(src, at: p, hi: eqPos, b"var ") {
            p = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: eqPos)
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: eqPos)
            if ne > p {
                outSpan[0] = p
                outSpan[1] = ne
                return true
            }
        }
        false
    }

    private static fun rewriteClosureCallsInLine(
        _ src: Span<u8>, lo: usize, hi: usize,
        _ vLo: Span<usize>, _ vHi: Span<usize>, vCnt: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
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
            if !matched {
                SynthCore.pushByte(src[i], &out, &pos)
                i +%= 1
            }
        }
    }

    private static fun isInlineArgClosure(_ src: Span<u8>, lineLo: usize, lb: usize) -> bool {
        var p: usize = lb
        while p > lineLo limit 64 {
            p -%= 1
            let b: u8 = src[p]
            if b == ',' || b == '(' {
                return true
            }
            if b != ' ' && b != '\t' {
                return false
            }
        }
        false
    }

    private static fun tryLowerClosureAt(
        _ src: Span<u8>, lineLo: usize, lb: usize, rb: usize,
        idBox: inout Span<usize>, vLo: inout Span<usize>, vHi: inout Span<usize>, vCnt: inout Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) -> bool {
        let br0: usize = SynthCore.skipHorizWs(src, pos0: lb +% 1, hi: rb)
        if br0 >= rb || src[br0] != '[' {
            return false
        }
        let br1: usize = SynthCore.findByte(src, from: br0 +% 1, hi: rb, ch: ']')
        let inPos: usize = br1 < rb ? ExprSugarSynth.findInKeyword(src, from: br1 +% 1, hi: rb) : rb
        if br1 >= rb || inPos >= rb {
            return false
        }
        var cLo = Span<usize>(stack: 8)
        var cHi = Span<usize>(stack: 8)
        var tLo = Span<usize>(stack: 8)
        var tHi = Span<usize>(stack: 8)
        let capCnt: usize = ExprSugarSynth.parseCaptureList(src, lo: br0 +% 1, hi: br1, &cLo, &cHi, &tLo, &tHi)
        if capCnt == 0 {
            return false
        }
        let id: usize = idBox[0]
        idBox[0] = id +% 1
        let useFnProto: bool = idBox[1] != 0
        var span4 = Span<usize>(stack: 4)
        span4[0] = SynthCore.skipHorizWs(src, pos0: br1 +% 1, hi: inPos)
        span4[1] = SynthCore.trimEnd(src, lo: span4[0], hi0: inPos)
        span4[2] = SynthCore.skipHorizWs(src, pos0: inPos +% 4, hi: rb)
        span4[3] = SynthCore.trimEnd(src, lo: span4[2], hi0: rb)
        let fnProto: u32 = useFnProto ? ExprSugarSynth.hasFnProtoTarget(src, span4) : 0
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

    private static fun findSubExprStart(_ src: Span<u8>, lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i +% 4 < hi limit 4096 {
            if src[i] == '(' && (SynthCore.matchAt(src, at: i, hi: hi, b"(switch ") || SynthCore.matchAt(src, at: i, hi: hi, b"(do {")) {
                return i +% 1
            }
            i +%= 1
        }
        hi
    }

    private static fun findSubExprEnd(_ src: Span<u8>, start: usize, hi: usize) -> usize {
        let lb: usize = SynthCore.findByte(src, from: start, hi: hi, ch: '{')
        if lb >= hi {
            return hi
        }
        let rb: usize = SynthCore.findMatchingDelim(src, openIdx: lb, hi: hi, openCh: '{', closeCh: '}')
        if rb >= hi {
            return hi
        }
        if SynthCore.matchAt(src, at: start, hi: hi, b"do {") {
            let cLb: usize = SynthCore.findByte(src, from: rb +% 1, hi: hi, ch: '{')
            if cLb < hi {
                let cRb: usize = SynthCore.findMatchingDelim(src, openIdx: cLb, hi: hi, openCh: '{', closeCh: '}')
                return cRb < hi ? (cRb +% 1) : hi
            }
        }
        rb +% 1
    }

    private static fun emitHoistedSubExpr(
        _ src: Span<u8>, lineLo: usize, subStart: usize, subEnd: usize, lineHi: usize,
        id: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let indentEnd: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: lineHi)
        SynthCore.pushSlice(src, lo: lineLo, hi: indentEnd, &out, &pos)
        SynthCore.pushBytes(b"let __alSub", &out, &pos)
        ExprSugarSynth.pushDigitNum(id, &out, &pos)
        SynthCore.pushBytes(b": i64 = ", &out, &pos)
        SynthCore.pushSlice(src, lo: subStart, hi: subEnd, &out, &pos)
        SynthCore.pushByte('\n', &out, &pos)
        SynthCore.pushSlice(src, lo: lineLo, hi: subStart, &out, &pos)
        SynthCore.pushBytes(b"__alSub", &out, &pos)
        ExprSugarSynth.pushDigitNum(id, &out, &pos)
        SynthCore.pushSlice(src, lo: subEnd, hi: lineHi, &out, &pos)
    }

    private static fun tryExpandSubExprLine(
        _ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool {
        let subStart: usize = ExprSugarSynth.findSubExprStart(src, lo: lineStart, hi: le)
        if subStart >= le {
            return false
        }
        let subEnd: usize = ExprSugarSynth.findSubExprEnd(src, start: subStart, hi: le)
        if subEnd > le {
            return false
        }
        let sid: usize = idBox[0]
        idBox[0] = sid +% 1
        ExprSugarSynth.emitHoistedSubExpr(src, lineLo: lineStart, subStart: subStart, subEnd: subEnd, lineHi: le, id: sid, &out, &pos)
        if le < src.count {
            SynthCore.pushByte('\n', &out, &pos)
        }
        true
    }

    private static fun tryExpandClosureLine(
        _ src: Span<u8>, lineStart: usize, le: usize,
        idBox: inout Span<usize>, vLo: inout Span<usize>, vHi: inout Span<usize>, vCnt: inout Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) -> usize {
        let lb: usize = SynthCore.findByte(src, from: lineStart, hi: le, ch: '{')
        if lb >= le || (!SynthCore.matchAt(src, at: lb, hi: src.count, b"{ [") && !SynthCore.matchAt(src, at: lb, hi: src.count, b"{[")) {
            return 0
        }
        let rb: usize = SynthCore.findMatchingDelim(src, openIdx: lb, hi: src.count, openCh: '{', closeCh: '}')
        if rb >= src.count || !ExprSugarSynth.tryLowerClosureAt(src, lineLo: lineStart, lb: lb, rb: rb, &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos) {
            return 0
        }
        let afterRb: usize = SynthCore.findByte(src, from: rb +% 1, hi: src.count, ch: '\n')
        SynthCore.pushSlice(src, lo: rb +% 1, hi: afterRb, &out, &pos)
        if afterRb < src.count {
            SynthCore.pushByte('\n', &out, &pos)
        }
        afterRb < src.count ? (afterRb +% 1) : src.count
    }

    private static fun expandOneLine(
        _ src: Span<u8>, lineStart: usize, le: usize,
        idBox: inout Span<usize>, vLo: inout Span<usize>, vHi: inout Span<usize>, vCnt: inout Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) -> usize {
        let trimStart: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
        if SynthCore.matchAt(src, at: trimStart, hi: le, b"//") {
            SynthCore.pushSlice(src, lo: lineStart, hi: le, &out, &pos)
            if le < src.count {
                SynthCore.pushByte('\n', &out, &pos)
            }
            return le < src.count ? (le +% 1) : src.count
        }
        let nextCl: usize = ExprSugarSynth.tryExpandClosureLine(src, lineStart: lineStart, le: le, &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos)
        if nextCl > 0 {
            return nextCl
        }
        if ExprSugarSynth.tryExpandSubExprLine(src, lineStart: lineStart, le: le, &idBox, &out, &pos) {
            return le < src.count ? (le +% 1) : src.count
        }
        if vCnt[0] > 0 {
            ExprSugarSynth.rewriteClosureCallsInLine(src, lo: lineStart, hi: le, vLo, vHi, vCnt: vCnt[0], &out, &pos)
        } else {
            SynthCore.pushSlice(src, lo: lineStart, hi: le, &out, &pos)
        }
        if le < src.count {
            SynthCore.pushByte('\n', &out, &pos)
        }
        le < src.count ? (le +% 1) : src.count
    }

    /// Lowers explicit capture-list closures & sub-expression `switch`/`do` into canonical `al` in `out`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !ExprSugarSynth.containsExprSugar(src, off: 0, len: src.count) {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        var sBuf = Span<u8>.allocate(count: 16_384)
        var sPos = Span<usize>(stack: 1)
        var idBox = Span<usize>(stack: 2)
        idBox[1] = ExprSugarSynth.srcUsesFunctional(src) ? 1 : 0
        var vLo = Span<usize>(stack: 16)
        var vHi = Span<usize>(stack: 16)
        var vCnt = Span<usize>(stack: 1)
        var lineStart: usize = 0
        while lineStart < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            lineStart = ExprSugarSynth.expandOneLine(src, lineStart: lineStart, le: le, &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos)
        }
        if sPos[0] > 0 {
            SynthCore.pushSlice(sBuf, lo: 0, hi: sPos[0], &out, &pos)
        }
        sBuf.deallocate()
        pos[0]
    }
}

test "ExprSugarSynth lowers explicit capture-list closures & value-position switch/do sub-expressions" {
    let src: Span<u8> = b"proven mod demo\npub fun run(_ k: i64) -> i64 {\n    let scale: i64 = k\n    let mul = { [scale] (_ x: i64) -> i64 in x * scale }\n    let y: i64 = mul(switch k { case 2 { 10 } default { 5 } })\n    y\n}\n"
    expect(ExprSugarSynth.containsExprSugar(src, off: 0, len: src.count))
    var out = Span<u8>(heap: 4096)
    let n: usize = ExprSugarSynth.expandSource(src, &out)
    expect(n > src.count)
}
