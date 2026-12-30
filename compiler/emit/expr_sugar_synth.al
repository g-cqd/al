/// Expression-Sugar Lowering Pass (`proven mod`, `t896`, Wave 126 `t1305`):
/// Capture-list (`{ [k] x in ... }`, incl. inline HOF monomorphization), zero-capture, shorthand closures,
/// value-position `switch`/`do-catch`, void `main()`, & default `Span<i64>` literals.
proven mod compiler.emit.expr_sugar_synth

use compiler.emit.synth_core

/// Stateless source-to-source lowering for closures, sub-expressions, void `main()`, and default array literals.
pub struct ExprSugarSynth {
    private static fun pushLabeledId(_ pfx: Span<u8>, id: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(pfx, &out, &pos)
        SynthCore.pushUsize(id, &out, &pos) }
    private static fun pushSliceNl(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushSlice(src, lo: lo, hi: hi, &out, &pos)
        if hi < src.count { SynthCore.pushByte('\n', &out, &pos) } }
    private static fun isExprBracePrev(_ src: Span<u8>, at i: usize, off: usize) -> bool {
        var p: usize = i
        while p > off && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 32 { p -%= 1 }
        p > off && (src[p -% 1] == '(' || src[p -% 1] == ',' || src[p -% 1] == '=' || src[p -% 1] == ':')
    }
    private static fun isValidParamList(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lo, hi: hi)
        if p >= hi || SynthCore.matchAt(src, at: p, hi: hi, b"for ") { return false }
        var cnt: usize = 0
        while p < hi && cnt < 4 limit 16 { let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: hi)
            if ne <= p { return false }
            cnt +%= 1
            p = SynthCore.skipHorizWs(src, pos0: ne, hi: hi)
            if p >= hi { return true }
            if src[p] != ',' { return false }
            p = SynthCore.skipHorizWs(src, pos0: p +% 1, hi: hi) }
        false
    }
    private static fun hasDollarOrIn(_ src: Span<u8>, lo: usize, rb: usize) -> bool {
        var p: usize = lo
        while p < rb limit 512 { if src[p] == '\n' { return false }
            if src[p] == '$' && p +% 1 < rb && (src[p +% 1] == '0' || src[p +% 1] == '1') { return true }
            if SynthCore.matchAt(src, at: p, hi: rb, b" in ") { return ExprSugarSynth.isValidParamList(src, lo: lo, hi: p) }
            p +%= 1 }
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
        let p: usize = rp < end ? SynthCore.skipHorizWs(src, pos0: rp +% 1, hi: end) : end
        p < end && src[p] == '{'
    }
    private static fun isUntypedArrLitAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        if !SynthCore.matchAt(src, at: i, hi: end, b"let ") && !SynthCore.matchAt(src, at: i, hi: end, b"var ") { return false }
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
        while i +% 24 < end limit 262_144 { if SynthCore.matchAt(src, at: i, hi: end, b"al.std.collections.array") || SynthCore.matchAt(src, at: i, hi: end, b"al.std.collections\n") { return true }
            i +%= 1 }
        false
    }
    private static fun isClosureOrSubAt(_ src: Span<u8>, at i: usize, off: usize, end: usize, hasArrImport: bool) -> bool {
        let b: u8 = src[i]
        if b == '{' && ExprSugarSynth.isInlineClosureBrace(src, at: i, off: off, end: end) { return true }
        if b == '(' && (SynthCore.matchAt(src, at: i, hi: end, b"(switch ") || SynthCore.matchAt(src, at: i, hi: end, b"(do {")) { return true }
        (b == 'f' && ExprSugarSynth.isVoidMainAt(src, at: i, end: end)) || (!hasArrImport && (b == 'l' || b == 'v') && ExprSugarSynth.isUntypedArrLitAt(src, at: i, end: end))
    }
    /// Fast check for `DriverDerive.scanFileFlags` at a `{` byte.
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
        while i +% 3 < end limit 1_048_576 { let b: u8 = src[i]
            if b == '/' && src[i +% 1] == '/' { i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1
                continue }
            if b == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: end, ch: '"') +% 1
                continue }
            if ExprSugarSynth.isClosureOrSubAt(src, at: i, off: off, end: end, hasArrImport: hasArr) { return true }
            i +%= 1 }
        false
    }
    private static fun parseCaptureList(_ src: Span<u8>, lo: usize, hi: usize, cLo: inout Span<usize>, cHi: inout Span<usize>, tLo: inout Span<usize>, tHi: inout Span<usize>) -> usize {
        var count: usize = 0
        var p: usize = lo
        while p < hi && count < 16 limit 64 { p = SynthCore.skipHorizWs(src, pos0: p, hi: hi)
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: hi)
            if ne <= p { break }
            cLo[count] = p
            cHi[count] = ne
            p = SynthCore.skipHorizWs(src, pos0: ne, hi: hi)
            let comma: usize = SynthCore.findByte(src, from: p, hi: hi, ch: ',')
            tLo[count] = (p < hi && src[p] == ':') ? SynthCore.skipHorizWs(src, pos0: p +% 1, hi: hi) : 0
            tHi[count] = tLo[count] > 0 ? SynthCore.trimEnd(src, lo: tLo[count], hi0: comma < hi ? comma : hi) : 0
            p = comma < hi ? (comma +% 1) : hi
            count +%= 1 }
        count
    }
    private static fun hasFnProtoTarget(_ src: Span<u8>, _ span4: Span<usize>) -> u32 {
        if span4[1] > span4[0] && src[span4[0]] != '(' { return SynthCore.findByte(src, from: span4[0], hi: span4[1], ch: ',') < span4[1] ? 0 : (ExprSugarSynth.isBoolExprBody(src, lo: span4[2], hi: span4[3]) ? 2 : 1) }
        let arrow: usize = span4[1] > span4[0] ? SynthCore.findByte(src, from: span4[0], hi: span4[1], ch: '>') : span4[1]
        if arrow >= span4[1] { return 0 }
        let rLo: usize = SynthCore.skipHorizWs(src, pos0: arrow +% 1, hi: span4[1])
        let rHi: usize = SynthCore.trimEnd(src, lo: rLo, hi0: span4[1])
        SynthCore.eqWord(src, lo: rLo, hi: rHi, b"i64") ? 1 : (SynthCore.eqWord(src, lo: rLo, hi: rHi, b"bool") ? 2 : 0)
    }
    private static fun findInKeyword(_ src: Span<u8>, from lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i +% 2 < hi limit 1024 { if SynthCore.matchAt(src, at: i, hi: hi, b" in ") || SynthCore.matchAt(src, at: i, hi: hi, b" in\n") { return i }
            i +%= 1 }
        hi
    }
    private static fun srcUsesFunctional(_ src: Span<u8>) -> bool {
        var i: usize = 0
        while i +% 12 < src.count limit 262_144 { if SynthCore.matchAt(src, at: i, hi: src.count, b"IntTransform") || SynthCore.matchAt(src, at: i, hi: src.count, b"IntPredicate") || SynthCore.matchAt(src, at: i, hi: src.count, b"SpanOps.") { return true }
            i +%= 1 }
        false
    }
    private static fun emitClosureCallSig(_ src: Span<u8>, _ span4: Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        let retTy: Span<u8> = ExprSugarSynth.isBoolExprBody(src, lo: span4[2], hi: span4[3]) ? b" -> bool" : b" -> i64"
        if span4[1] <= span4[0] { SynthCore.pushBytes(b"()", &sBuf, &sPos)
            SynthCore.pushBytes(retTy, &sBuf, &sPos)
            return }
        if src[span4[0]] == '(' { SynthCore.pushSlice(src, lo: span4[0], hi: span4[1], &sBuf, &sPos)
            if SynthCore.findByte(src, from: span4[0], hi: span4[1], ch: '>') >= span4[1] { SynthCore.pushBytes(retTy, &sBuf, &sPos) }
            return }
        ExprSugarSynth.emitHelperFnParams(src, pLo: span4[0], pHi: span4[1], isShorthand: false, maxDol: 0, &sBuf, &sPos)
        SynthCore.pushBytes(retTy, &sBuf, &sPos)
    }
    private static fun pushPair(_ a: Span<u8>, _ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(a, &out, &pos)
        SynthCore.pushSlice(src, lo: lo, hi: hi, &out, &pos) }
    private static fun emitClosureStruct(_ src: Span<u8>, id: usize, _ cLo: Span<usize>, _ cHi: Span<usize>, _ tLo: Span<usize>, _ tHi: Span<usize>, capCount: usize, _ span4: Span<usize>, fnProto: u32, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        ExprSugarSynth.pushLabeledId(b"\npub struct AlClosure", id: id, &sBuf, &sPos)
        SynthCore.pushBytes(fnProto == 1 ? b": IntTransform {\n" : (fnProto == 2 ? b": IntPredicate {\n" : b" {\n"), &sBuf, &sPos)
        for k in 0..capCount { ExprSugarSynth.pushPair(b"    pub let ", src, lo: cLo[k], hi: cHi[k], &sBuf, &sPos)
            if tHi[k] > tLo[k] { ExprSugarSynth.pushPair(b": ", src, lo: tLo[k], hi: tHi[k], &sBuf, &sPos) } else { SynthCore.pushBytes(b": i64", &sBuf, &sPos) }
            SynthCore.pushByte('\n', &sBuf, &sPos) }
        SynthCore.pushBytes(b"    pub fun call", &sBuf, &sPos)
        ExprSugarSynth.emitClosureCallSig(src, span4, &sBuf, &sPos)
        SynthCore.pushBytes(b" {\n", &sBuf, &sPos)
        for k in 0..capCount { ExprSugarSynth.pushPair(b"        let ", src, lo: cLo[k], hi: cHi[k], &sBuf, &sPos)
            ExprSugarSynth.pushPair(b" = self.", src, lo: cLo[k], hi: cHi[k], &sBuf, &sPos)
            SynthCore.pushByte('\n', &sBuf, &sPos) }
        ExprSugarSynth.pushPair(b"        ", src, lo: span4[2], hi: span4[3], &sBuf, &sPos)
        SynthCore.pushBytes(b"\n    }\n}\n", &sBuf, &sPos) }
    private static fun emitClosureCtor(_ src: Span<u8>, id: usize, _ cLo: Span<usize>, _ cHi: Span<usize>, capCount: usize, wrapAnyProto: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if wrapAnyProto != 0 { SynthCore.pushBytes(wrapAnyProto == 1 ? b"any IntTransform(" : b"any IntPredicate(", &out, &pos) }
        ExprSugarSynth.pushLabeledId(b"AlClosure", id: id, &out, &pos)
        SynthCore.pushByte('(', &out, &pos)
        for k in 0..capCount { if k > 0 { SynthCore.pushBytes(b", ", &out, &pos) }
            SynthCore.pushSlice(src, lo: cLo[k], hi: cHi[k], &out, &pos)
            ExprSugarSynth.pushPair(b": ", src, lo: cLo[k], hi: cHi[k], &out, &pos) }
        SynthCore.pushBytes(wrapAnyProto != 0 ? b"))" : b")", &out, &pos) }
    private static fun parseClosureDeclVar(_ src: Span<u8>, lineLo: usize, eqPos: usize, outSpan: inout Span<usize>) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: eqPos)
        if !SynthCore.matchAt(src, at: p, hi: eqPos, b"let ") && !SynthCore.matchAt(src, at: p, hi: eqPos, b"var ") { return false }
        p = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: eqPos)
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: eqPos)
        if ne <= p { return false }
        outSpan[0] = p
        outSpan[1] = ne
        true }
    private static fun rewriteClosureCallsInLine(_ src: Span<u8>, lo: usize, hi: usize, _ vLo: Span<usize>, _ vHi: Span<usize>, vCnt: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi limit 8192 { var matched = false
            if SynthCore.isIdentByte(src[i]) && (i == lo || (!SynthCore.isIdentByte(src[i -% 1]) && src[i -% 1] != '.')) {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: hi)
                if ne < hi && src[ne] == '(' { for k in 0..vCnt { if SynthCore.sliceEq(src, aLo: i, aHi: ne, bLo: vLo[k], bHi: vHi[k]) { SynthCore.pushSlice(src, lo: i, hi: ne, &out, &pos)
                    SynthCore.pushBytes(b".call(", &out, &pos)
                    i = ne +% 1
                    matched = true
                    break } } } }
            if !matched { SynthCore.pushByte(src[i], &out, &pos)
                i +%= 1 } } }
    private static fun isInlineArgClosure(_ src: Span<u8>, lineLo: usize, lb: usize) -> bool {
        var p: usize = lb
        while p > lineLo limit 64 { p -%= 1
            if src[p] == ',' || src[p] == '(' { return true }
            if src[p] != ' ' && src[p] != '\t' { return false } }
        false }
    private static fun extractCallNameBefore(_ src: Span<u8>, lineLo: usize, lp: usize, argIdx: usize, hoInfo: inout Span<usize>) -> bool {
        var ce: usize = lp
        while ce > lineLo && (src[ce -% 1] == ' ' || src[ce -% 1] == '\t') limit 16 { ce -%= 1 }
        var cs: usize = ce
        while cs > lineLo && SynthCore.isIdentByte(src[cs -% 1]) limit 128 { cs -%= 1 }
        if cs >= ce || (cs > lineLo && src[cs -% 1] == '.') { return false }
        hoInfo[0] = cs
        hoInfo[1] = ce
        hoInfo[2] = argIdx
        true }
    private static fun findEnclosingCallArg(_ src: Span<u8>, lineLo: usize, lb: usize, hoInfo: inout Span<usize>) -> bool {
        var p: usize = lb
        var depth: u32 = 0
        var argIdx: usize = 0
        while p > lineLo limit 512 { p -%= 1
            let b: u8 = src[p]
            if b == ')' { depth +%= 1 } else if b == ',' && depth == 0 { argIdx +%= 1 }
            else if b == '(' { if depth > 0 { depth -%= 1 } else { return ExprSugarSynth.extractCallNameBefore(src, lineLo: lineLo, lp: p, argIdx: argIdx, &hoInfo) } } }
        false }
    private static fun splitParamNameAndType(_ src: Span<u8>, pLo: usize, pHi: usize, fnSpan: inout Span<usize>) -> bool {
        let colon: usize = SynthCore.findByte(src, from: pLo, hi: pHi, ch: ':')
        if colon >= pHi { return false }
        let tLo: usize = SynthCore.skipHorizWs(src, pos0: colon +% 1, hi: pHi)
        let tHi: usize = SynthCore.trimEnd(src, lo: tLo, hi0: pHi)
        if tLo >= tHi || src[tLo] != '(' { return false }
        let ne: usize = SynthCore.trimEnd(src, lo: pLo, hi0: colon)
        var ns: usize = ne
        while ns > pLo && SynthCore.isIdentByte(src[ns -% 1]) limit 128 { ns -%= 1 }
        if ns >= ne { return false }
        fnSpan[4] = ns
        fnSpan[5] = ne
        fnSpan[6] = tLo
        fnSpan[7] = tHi
        true }
    private static fun locateParamAtIdx(_ src: Span<u8>, lp: usize, rp: usize, wantIdx: usize, fnSpan: inout Span<usize>) -> bool {
        var cur: usize = lp +% 1
        var depth: u32 = 0
        var idx: usize = 0
        var p: usize = cur
        while p <= rp limit 512 { let b: u8 = p == rp ? ',' : src[p]
            if p < rp && b == '(' { depth +%= 1 } else if p < rp && b == ')' && depth > 0 { depth -%= 1 }
            else if depth == 0 && b == ',' { if idx == wantIdx { return ExprSugarSynth.splitParamNameAndType(src, pLo: cur, pHi: p, &fnSpan) }
                idx +%= 1
                cur = p +% 1 }
            p +%= 1 }
        false }
    private static fun findBodyOpenAfterRp(_ src: Span<u8>, from rp: usize) -> usize {
        var p: usize = rp +% 1
        while p < src.count limit 512 { let lb: usize = SynthCore.findByte(src, from: p, hi: src.count, ch: '{')
            if lb >= src.count { return src.count }
            let preHi: usize = SynthCore.trimEnd(src, lo: p, hi0: lb)
            if preHi >= 4 && SynthCore.matchAt(src, at: preHi -% 4, hi: preHi, b"spec") { let sRb: usize = SynthCore.findMatchingDelim(src, openIdx: lb, hi: src.count, openCh: '{', closeCh: '}')
                if sRb >= src.count { return src.count }
                p = sRb +% 1
                continue }
            return lb }
        src.count }
    private static fun tryMatchHoDeclAt(_ src: Span<u8>, at i: usize, _ hoInfo: Span<usize>, fnSpan: inout Span<usize>) -> bool {
        let ns: usize = SynthCore.skipHorizWs(src, pos0: i +% 4, hi: src.count)
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: src.count)
        if !SynthCore.sliceEq(src, aLo: ns, aHi: ne, bLo: hoInfo[0], bHi: hoInfo[1]) || ne >= src.count || src[ne] != '(' { return false }
        let rp: usize = SynthCore.findMatchingDelim(src, openIdx: ne, hi: src.count, openCh: '(', closeCh: ')')
        let bodyLb: usize = rp < src.count ? ExprSugarSynth.findBodyOpenAfterRp(src, from: rp) : src.count
        let bodyRb: usize = bodyLb < src.count ? SynthCore.findMatchingDelim(src, openIdx: bodyLb, hi: src.count, openCh: '{', closeCh: '}') : src.count
        if bodyRb >= src.count || !ExprSugarSynth.locateParamAtIdx(src, lp: ne, rp: rp, wantIdx: hoInfo[2], &fnSpan) { return false }
        fnSpan[0] = ne
        fnSpan[1] = rp
        fnSpan[2] = bodyLb
        fnSpan[3] = bodyRb
        true }
    private static fun findHoCalleeDecl(_ src: Span<u8>, _ hoInfo: Span<usize>, fnSpan: inout Span<usize>) -> bool {
        let cLen: usize = hoInfo[1] -% hoInfo[0]
        var i: usize = 0
        while i +% 5 +% cLen < src.count limit 262_144 { if SynthCore.matchAt(src, at: i, hi: src.count, b"fun ") && (i == 0 || !SynthCore.isIdentByte(src[i -% 1])) && ExprSugarSynth.tryMatchHoDeclAt(src, at: i, hoInfo, &fnSpan) { return true }
            i +%= 1 }
        false }
    private static fun emitHoCapWrapper(_ src: Span<u8>, id: usize, _ fnSpan: Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        ExprSugarSynth.pushLabeledId(b"\nprivate fun __al_capcall", id: id, &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: fnSpan[0], hi: fnSpan[6], &sBuf, &sPos)
        ExprSugarSynth.pushLabeledId(b"AlClosure", id: id, &sBuf, &sPos)
        SynthCore.pushSlice(src, lo: fnSpan[7], hi: fnSpan[2] +% 1, &sBuf, &sPos)
        var pLo = Span<usize>(stack: 1)
        var pHi = Span<usize>(stack: 1)
        pLo[0] = fnSpan[4]
        pHi[0] = fnSpan[5]
        ExprSugarSynth.rewriteClosureCallsInLine(src, lo: fnSpan[2] +% 1, hi: fnSpan[3] +% 1, pLo, pHi, vCnt: 1, &sBuf, &sPos)
        SynthCore.pushByte('\n', &sBuf, &sPos) }
    private static fun isBoolExprBody(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        var i: usize = lo
        while i +% 1 < hi limit 512 { let b: u8 = src[i]
            let nx: u8 = src[i +% 1]
            if (b == '=' && nx == '=') || (b == '!' && nx == '=') || b == '<' || b == '>' || (b == '&' && nx == '&') || (b == '|' && nx == '|') { return true }
            i +%= 1 }
        false }
    private static fun pushDollarSubstBody(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi limit 2048 { if src[i] == '$' && i +% 1 < hi && (src[i +% 1] == '0' || src[i +% 1] == '1') { SynthCore.pushBytes(src[i +% 1] == '0' ? b"__al_p0" : b"__al_p1", &out, &pos)
            i +%= 2 } else { SynthCore.pushByte(src[i], &out, &pos)
            i +%= 1 } } }
    private static fun emitHelperFnParams(_ src: Span<u8>, pLo: usize, pHi: usize, isShorthand: bool, maxDol: u32, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        if isShorthand { SynthCore.pushBytes(maxDol >= 2 ? b"(_ __al_p0: i64, _ __al_p1: i64)" : b"(_ __al_p0: i64)", &sBuf, &sPos)
            return }
        var p: usize = pLo
        var idx: usize = 0
        SynthCore.pushByte('(', &sBuf, &sPos)
        while p < pHi && idx < 4 limit 16 { p = SynthCore.skipHorizWs(src, pos0: p, hi: pHi)
            let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: pHi)
            if ne <= p { break }
            if idx > 0 { SynthCore.pushBytes(b", ", &sBuf, &sPos) }
            ExprSugarSynth.pushPair(b"_ ", src, lo: p, hi: ne, &sBuf, &sPos)
            SynthCore.pushBytes(b": i64", &sBuf, &sPos)
            let cm: usize = SynthCore.findByte(src, from: ne, hi: pHi, ch: ',')
            p = cm < pHi ? (cm +% 1) : pHi
            idx +%= 1 }
        SynthCore.pushByte(')', &sBuf, &sPos) }
    private static fun countDollarParams(_ src: Span<u8>, lo: usize, rb: usize) -> u32 {
        var maxDol: u32 = 0
        var q: usize = lo
        while q +% 1 < rb limit 512 { if src[q] == '$' { if src[q +% 1] == '0' && maxDol < 1 { maxDol = 1 } else if src[q +% 1] == '1' && maxDol < 2 { maxDol = 2 } }
            q +%= 1 }
        maxDol }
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
        ExprSugarSynth.pushLabeledId(b"\nprivate fun __al_fn", id: id, &sBuf, &sPos)
        ExprSugarSynth.emitHelperFnParams(src, pLo: lb +% 1, pHi: inPos, isShorthand: isShort, maxDol: maxDol, &sBuf, &sPos)
        SynthCore.pushBytes(ExprSugarSynth.isBoolExprBody(src, lo: bodyLo, hi: bodyHi) ? b" -> bool spec { effects no_alloc, no_recursion } { " : b" -> i64 spec { effects no_alloc, no_recursion } { ", &sBuf, &sPos)
        if isShort { ExprSugarSynth.pushDollarSubstBody(src, lo: bodyLo, hi: bodyHi, &sBuf, &sPos) } else { SynthCore.pushSlice(src, lo: bodyLo, hi: bodyHi, &sBuf, &sPos) }
        SynthCore.pushBytes(b" }\n", &sBuf, &sPos)
        ExprSugarSynth.pushLabeledId(b"__al_fn", id: id, &out, &pos)
        true
    }
    private static fun emitCapturePrefix(_ src: Span<u8>, lineLo: usize, lb: usize, id: usize, wrapAny: u32, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        var hoInfo = Span<usize>(stack: 3)
        var fnSpan = Span<usize>(stack: 8)
        if wrapAny == 0 && ExprSugarSynth.isInlineArgClosure(src, lineLo: lineLo, lb: lb) && ExprSugarSynth.findEnclosingCallArg(src, lineLo: lineLo, lb: lb, &hoInfo) && ExprSugarSynth.findHoCalleeDecl(src, hoInfo, &fnSpan) { ExprSugarSynth.emitHoCapWrapper(src, id: id, fnSpan, &sBuf, &sPos)
            SynthCore.pushSlice(src, lo: lineLo, hi: hoInfo[0], &out, &pos)
            ExprSugarSynth.pushLabeledId(b"__al_capcall", id: id, &out, &pos)
            SynthCore.pushSlice(src, lo: hoInfo[1], hi: lb, &out, &pos)
            return }
        SynthCore.pushSlice(src, lo: lineLo, hi: lb, &out, &pos)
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
        if ExprSugarSynth.parseClosureDeclVar(src, lineLo: lineLo, eqPos: lb, &varSpan) && vCnt[0] < vLo.count { vLo[vCnt[0]] = varSpan[0]
            vHi[vCnt[0]] = varSpan[1]
            vCnt[0] = vCnt[0] +% 1 }
        let wrapAny: u32 = (fnProto != 0 && ExprSugarSynth.isInlineArgClosure(src, lineLo: lineLo, lb: lb)) ? fnProto : 0
        ExprSugarSynth.emitCapturePrefix(src, lineLo: lineLo, lb: lb, id: id, wrapAny: wrapAny, &out, &pos, &sBuf, &sPos)
        ExprSugarSynth.emitClosureCtor(src, id: id, cLo, cHi, capCount: capCnt, wrapAnyProto: wrapAny, &out, &pos)
        true
    }
    private static fun expandInlineClosuresInLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> bool {
        let pos0: usize = pos[0]
        var cur: usize = lineStart
        var did = false
        var i: usize = lineStart
        while i < le limit 4096 { if src[i] == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: le, ch: '"') +% 1
            continue }
            if src[i] == '{' && !SynthCore.matchAt(src, at: i, hi: le, b"{ [") && !SynthCore.matchAt(src, at: i, hi: le, b"{[") { let rb: usize = SynthCore.findMatchingDelim(src, openIdx: i, hi: le, openCh: '{', closeCh: '}')
                if rb < le && ExprSugarSynth.isInlineClosureBrace(src, at: i, off: lineStart, end: le) { SynthCore.pushSlice(src, lo: cur, hi: i, &out, &pos)
                    if ExprSugarSynth.tryLowerZeroCapClosure(src, lb: i, rb: rb, &idBox, &out, &pos, &sBuf, &sPos) { did = true } else { SynthCore.pushSlice(src, lo: i, hi: rb +% 1, &out, &pos) }
                    cur = rb +% 1
                    i = cur
                    continue } }
            i +%= 1 }
        if !did { pos[0] = pos0
            return false }
        ExprSugarSynth.pushSliceNl(src, lo: cur, hi: le, &out, &pos)
        true
    }
    private static fun tryExpandVoidMainLine(_ src: Span<u8>, lineStart: usize, le: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        var i: usize = lineStart
        while i +% 9 < le limit 128 { if ExprSugarSynth.isVoidMainAt(src, at: i, end: le) { let lb: usize = SynthCore.findByte(src, from: i +% 9, hi: le, ch: '{')
            if lb < le { SynthCore.pushSlice(src, lo: lineStart, hi: lb, &out, &pos)
                SynthCore.pushBytes(b"-> i32 {", &out, &pos)
                ExprSugarSynth.pushSliceNl(src, lo: lb +% 1, hi: le, &out, &pos)
                return true } }
            i +%= 1 }
        false
    }
    private static fun tryExpandUntypedArrLine(_ src: Span<u8>, lineStart: usize, le: usize, hasArr: bool, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        if hasArr { return false }
        let p0: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
        if !ExprSugarSynth.isUntypedArrLitAt(src, at: p0, end: le) { return false }
        let ne: usize = SynthCore.trimEnd(src, lo: p0 +% 4, hi0: SynthCore.findByte(src, from: p0 +% 4, hi: le, ch: '='))
        SynthCore.pushSlice(src, lo: lineStart, hi: ne, &out, &pos)
        SynthCore.pushBytes(b": Span<i64>", &out, &pos)
        ExprSugarSynth.pushSliceNl(src, lo: ne, hi: le, &out, &pos)
        true
    }
    private static fun findSubExprStart(_ src: Span<u8>, lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i +% 4 < hi limit 4096 { if src[i] == '(' && (SynthCore.matchAt(src, at: i, hi: hi, b"(switch ") || SynthCore.matchAt(src, at: i, hi: hi, b"(do {")) { return i +% 1 }
            i +%= 1 }
        hi
    }
    private static fun findSubExprEnd(_ src: Span<u8>, start: usize, hi: usize) -> usize {
        let lb: usize = SynthCore.findByte(src, from: start, hi: hi, ch: '{')
        let rb: usize = lb < hi ? SynthCore.findMatchingDelim(src, openIdx: lb, hi: hi, openCh: '{', closeCh: '}') : hi
        if rb >= hi { return hi }
        if SynthCore.matchAt(src, at: start, hi: hi, b"do {") { let cLb: usize = SynthCore.findByte(src, from: rb +% 1, hi: hi, ch: '{')
            let cRb: usize = cLb < hi ? SynthCore.findMatchingDelim(src, openIdx: cLb, hi: hi, openCh: '{', closeCh: '}') : hi
            return cRb < hi ? (cRb +% 1) : hi }
        rb +% 1
    }
    private static fun tryExpandSubExprLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let subStart: usize = ExprSugarSynth.findSubExprStart(src, lo: lineStart, hi: le)
        let subEnd: usize = subStart < le ? ExprSugarSynth.findSubExprEnd(src, start: subStart, hi: le) : (le +% 1)
        if subEnd > le { return false }
        let sid: usize = idBox[0]
        idBox[0] = sid +% 1
        SynthCore.pushSlice(src, lo: lineStart, hi: SynthCore.skipHorizWs(src, pos0: lineStart, hi: le), &out, &pos)
        ExprSugarSynth.pushLabeledId(b"let __alSub", id: sid, &out, &pos)
        ExprSugarSynth.pushPair(b": i64 = ", src, lo: subStart, hi: subEnd, &out, &pos)
        SynthCore.pushByte('\n', &out, &pos)
        SynthCore.pushSlice(src, lo: lineStart, hi: subStart, &out, &pos)
        ExprSugarSynth.pushLabeledId(b"__alSub", id: sid, &out, &pos)
        ExprSugarSynth.pushSliceNl(src, lo: subEnd, hi: le, &out, &pos)
        true
    }
    private static fun findClosureBraceInLine(_ src: Span<u8>, lineStart: usize, le: usize) -> usize {
        var i: usize = lineStart
        while i < le limit 4096 { if src[i] == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: le, ch: '"') +% 1
            continue }
            if src[i] == '{' && (SynthCore.matchAt(src, at: i, hi: src.count, b"{ [") || SynthCore.matchAt(src, at: i, hi: src.count, b"{[")) { return i }
            i +%= 1 }
        le }
    private static fun tryExpandClosureLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, vLo: inout Span<usize>, vHi: inout Span<usize>, vCnt: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> usize {
        let lb: usize = ExprSugarSynth.findClosureBraceInLine(src, lineStart: lineStart, le: le)
        if lb >= le { return 0 }
        let rb: usize = SynthCore.findMatchingDelim(src, openIdx: lb, hi: src.count, openCh: '{', closeCh: '}')
        if rb >= src.count || !ExprSugarSynth.tryLowerCaptureClosureAt(src, lineLo: lineStart, lb: lb, rb: rb, &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos) { return 0 }
        let afterRb: usize = SynthCore.findByte(src, from: rb +% 1, hi: src.count, ch: '\n')
        ExprSugarSynth.pushSliceNl(src, lo: rb +% 1, hi: afterRb, &out, &pos)
        afterRb < src.count ? (afterRb +% 1) : src.count }
    private static fun expandOneLine(_ src: Span<u8>, lineStart: usize, le: usize, idBox: inout Span<usize>, vLo: inout Span<usize>, vHi: inout Span<usize>, vCnt: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>) -> usize {
        let nextLine: usize = le < src.count ? (le +% 1) : src.count
        if SynthCore.matchAt(src, at: SynthCore.skipHorizWs(src, pos0: lineStart, hi: le), hi: le, b"//") { ExprSugarSynth.pushSliceNl(src, lo: lineStart, hi: le, &out, &pos)
            return nextLine }
        let nextCl: usize = ExprSugarSynth.tryExpandClosureLine(src, lineStart: lineStart, le: le, &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos)
        if nextCl > 0 { return nextCl }
        if ExprSugarSynth.tryExpandVoidMainLine(src, lineStart: lineStart, le: le, &out, &pos) || ExprSugarSynth.expandInlineClosuresInLine(src, lineStart: lineStart, le: le, &idBox, &out, &pos, &sBuf, &sPos) || ExprSugarSynth.tryExpandUntypedArrLine(src, lineStart: lineStart, le: le, hasArr: idBox[2] != 0, &out, &pos) || ExprSugarSynth.tryExpandSubExprLine(src, lineStart: lineStart, le: le, &idBox, &out, &pos) { return nextLine }
        if vCnt[0] > 0 { ExprSugarSynth.rewriteClosureCallsInLine(src, lo: lineStart, hi: le, vLo, vHi, vCnt: vCnt[0], &out, &pos) } else { SynthCore.pushSlice(src, lo: lineStart, hi: le, &out, &pos) }
        if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
        nextLine }
    /// Lowers closures (capture-list, zero-capture `{ x in ... }`, shorthand `{ $0 * 2 }`), sub-expressions, void `main()`, and untyped array literals.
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
        while lineStart < src.count limit 262_144 { lineStart = ExprSugarSynth.expandOneLine(src, lineStart: lineStart, le: SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n'), &idBox, &vLo, &vHi, &vCnt, &out, &pos, &sBuf, &sPos) }
        if sPos[0] > 0 { SynthCore.pushSlice(sBuf, lo: 0, hi: sPos[0], &out, &pos) }
        sBuf.deallocate()
        pos[0] }
    /// Single-file convenience wrapper (`seed: 0`).
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize { ExprSugarSynth.expandSourceSeeded(src, seed: 0, &out) }
}
test "ExprSugarSynth lowers capture, zero-capture, shorthand closures, void main & sub-expressions" {
    let src: Span<u8> = b"proven mod demo\npub fun run(_ k: i64) -> i64 {\n    let scale: i64 = k\n    let mul = { [scale] x in x * scale }\n    let dbl = { $0 * 2 }\n    let add = { a, b in a + b }\n    let y: i64 = mul(switch k { case 2 { 10 } default { 5 } })\n    add(dbl(y), 1)\n}\n"
    var out = Span<u8>(heap: 4096)
    let n: usize = ExprSugarSynth.expandSource(src, &out)
    out.deallocate()
    expect(ExprSugarSynth.containsExprSugar(src, off: 0, len: src.count) && n > src.count) }
