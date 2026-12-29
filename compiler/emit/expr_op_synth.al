/// First-Class Bare Operator Arguments, Single Trailing Closures & Indexed `for (i, x) in xs.enumerated()`
/// Lowering Pass (`BSOTA-45` Slice 2, `t909`, `proven mod`, `<= 500L`, `CC <= 12`, C11-seed-safe).
///
/// 1. **Bare Operators as Unannotated Function Arguments (`LL(1)` before `,` or `)`):**
///    - Binary: `+`, `-`, `*`, `/`, `%`, `+%`, `-%`, `*%`, `+|`, `-|`, `*|`, `<`, `<=`, `>`, `>=`, `==`, `!=`, `&`, `|`, `^`, `&&`, `||`
///    - Unary: `!`, `~`, `-` (when passed to a 1-arg transform such as `.map(-)` / `.map(!)` / `.map(~)`)
///    - Emits deduplicated `private fun __al_op_<tag>(...) spec { effects no_alloc, no_recursion }` helpers (0 heap alloc, inlines at `-O2`,
///      omits `constant_time` on `/` and `%` so `SemEffectCheck` rejects secret division/modulo!).
/// 2. **Single Trailing Closure (`xs.filter { $0 > 0 }.map { $0 * 2 }`, `fold(0) { $0 + $1 }`, `run { 42 }`):**
///    - Rewrites single trailing `{ ... }` closures (containing `in` or `$0`/`$1`) into standard call arguments so `ExprSugarSynth` lowers them uniformly.
///    - Strictly ignores `if` / `while` / `for` / `switch` / `guard` / `do` / `catch` / `else` / `defer` / `unsafe` / `spec` / `fun` / `struct` / `enum` / `protocol` / `extend` / `test` / `suite` / `init` / `subscript` / UI builder blocks (`HStack { ... }`).
/// 3. **Canonical Indexed Iteration (`for (i, x) in xs.enumerated() { ... }`):**
///    - Lowers `for (i, x) in expr.enumerated() { ... }` into counted `for i in 0..expr.count { let x = expr[i] ... }` (0 heap alloc, `SpecVerifier` knows `0 <= i < count`!).
proven mod compiler.emit.expr_op_synth

use compiler.emit.expr_monad_synth
use compiler.emit.expr_pipe_fuse
use compiler.emit.synth_core

/// Stateless zero-cost lowering for bare operator fn args, single trailing closures & `for (i, x) in xs.enumerated()`.
pub struct ExprOpSynth {
    private static fun isOpChar(_ b: u8) -> bool {
        if b < 33 || b > 126 { return false }
        let lo: u64 = 0x7000_AC62_0000_0000
        let hi: u64 = 0x5000_0000_4000_0000
        b < 64 ? (((lo >> (b as u64)) & 1) != 0) : (((hi >> ((b -% 64) as u64)) & 1) != 0)
    }

    private static fun classifyOp1(_ b0: u8) -> u32 {
        switch b0 {
            case '+' { 1 }
            case '-' { 2 }
            case '*' { 3 }
            case '/' { 4 }
            case '%' { 5 }
            case '<' { 12 }
            case '>' { 14 }
            case '&' { 18 }
            case '|' { 19 }
            case '^' { 20 }
            case '!' { 23 }
            case '~' { 24 }
            default { 0 }
        }
    }

    private static fun classifyOp2(_ b0: u8, _ b1: u8) -> u32 {
        let pair: u16 = ((b0 as u16) << 8) | (b1 as u16)
        switch pair {
            case 0x2B25 { 6 }
            case 0x2D25 { 7 }
            case 0x2A25 { 8 }
            case 0x2B7C { 9 }
            case 0x2D7C { 10 }
            case 0x2A7C { 11 }
            case 0x3C3D { 13 }
            case 0x3E3D { 15 }
            case 0x3D3D { 16 }
            case 0x213D { 17 }
            case 0x2626 { 21 }
            case 0x7C7C { 22 }
            default { 0 }
        }
    }

    /// Classifies an operator slice `src[lo..hi]` into a compact opcode (`0` = none):
    /// `1..11` = arithmetic (`+ - * / % +% -% *% +| -| *|`), `12..17` = cmp (`< <= > >= == !=`),
    /// `18..20` = bitwise (`& | ^`), `21..22` = bool bin (`&& ||`), `23..24` = unary (`! ~`).
    pub static fun classifyOp(_ src: Span<u8>, lo: usize, hi: usize) -> u32 {
        if hi <= lo || hi -% lo > 2 || hi > src.count { return 0 }
        hi -% lo == 1 ? ExprOpSynth.classifyOp1(src[lo]) : ExprOpSynth.classifyOp2(src[lo], src[lo +% 1])
    }

    private static fun isCallArgPrefix(_ src: Span<u8>, at opLo: usize, lineLo: usize) -> bool {
        var p: usize = opLo
        while p > lineLo && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 256 { p -%= 1 }
        if p <= lineLo { return false }
        let prev: u8 = src[p -% 1]
        prev == ',' || prev == '(' || prev == ':'
    }

    private static fun isCallArgTerminator(_ src: Span<u8>, at opHi: usize, lineHi: usize) -> bool {
        let q: usize = SynthCore.skipHorizWs(src, pos0: opHi, hi: lineHi)
        q < lineHi && (src[q] == ',' || src[q] == ')')
    }

    private static fun isUnaryContext(_ src: Span<u8>, lineLo: usize, opLo: usize) -> bool {
        var p: usize = opLo
        while p > lineLo && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 256 { p -%= 1 }
        if p <= lineLo || src[p -% 1] != '(' { return false }
        let lp: usize = p -% 1
        (lp >= lineLo +% 4 && SynthCore.matchAt(src, at: lp -% 4, hi: lp, b".map"))
            || (lp >= lineLo +% 11 && SynthCore.matchAt(src, at: lp -% 11, hi: lp, b".mapInPlace"))
    }

    private static fun isBareOpArgAt(_ src: Span<u8>, at i: usize, lineLo: usize, lineHi: usize, outSpan: inout Span<usize>) -> u32 {
        if i >= lineHi || !ExprOpSynth.isOpChar(src[i]) || !ExprOpSynth.isCallArgPrefix(src, at: i, lineLo: lineLo) { return 0 }
        var j: usize = i
        while j < lineHi && ExprOpSynth.isOpChar(src[j]) && j -% i < 3 limit 4 { j +%= 1 }
        if j -% i > 2 || !ExprOpSynth.isCallArgTerminator(src, at: j, lineHi: lineHi) { return 0 }
        let code: u32 = ExprOpSynth.classifyOp(src, lo: i, hi: j)
        if code == 0 { return 0 }
        outSpan[0] = i
        outSpan[1] = j
        if code == 2 && ExprOpSynth.isUnaryContext(src, lineLo: lineLo, opLo: i) { return 25 }
        code
    }

    private static fun isWordIdentChar(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun isBannedTrailingHeadA(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.eqWord(src, lo: lo, hi: hi, b"if") || SynthCore.eqWord(src, lo: lo, hi: hi, b"else")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"for") || SynthCore.eqWord(src, lo: lo, hi: hi, b"while")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"switch") || SynthCore.eqWord(src, lo: lo, hi: hi, b"case")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"default")
    }

    private static fun isBannedTrailingHead(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        ExprOpSynth.isBannedTrailingHeadA(src, lo: lo, hi: hi)
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"do") || SynthCore.eqWord(src, lo: lo, hi: hi, b"catch")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"defer") || SynthCore.eqWord(src, lo: lo, hi: hi, b"unsafe")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"spec") || SynthCore.eqWord(src, lo: lo, hi: hi, b"guard")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"withLock") || SynthCore.eqWord(src, lo: lo, hi: hi, b"with_lock")
    }

    private static fun isDeclKeyword(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        SynthCore.eqWord(src, lo: lo, hi: hi, b"fun") || SynthCore.eqWord(src, lo: lo, hi: hi, b"init")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"subscript") || SynthCore.eqWord(src, lo: lo, hi: hi, b"struct")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"enum") || SynthCore.eqWord(src, lo: lo, hi: hi, b"protocol")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"extend") || SynthCore.eqWord(src, lo: lo, hi: hi, b"test")
            || SynthCore.eqWord(src, lo: lo, hi: hi, b"suite") || SynthCore.eqWord(src, lo: lo, hi: hi, b"operator")
    }

    private static fun isDeclOrControlLine(_ src: Span<u8>, lineLo: usize, lineHi: usize) -> bool {
        var p: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: lineHi)
        if SynthCore.matchAt(src, at: p, hi: lineHi, b"pub ") { p = SynthCore.skipHorizWs(src, pos0: p +% 4, hi: lineHi) }
        else if SynthCore.matchAt(src, at: p, hi: lineHi, b"private ") { p = SynthCore.skipHorizWs(src, pos0: p +% 8, hi: lineHi) }
        if SynthCore.matchAt(src, at: p, hi: lineHi, b"static ") { p = SynthCore.skipHorizWs(src, pos0: p +% 7, hi: lineHi) }
        if SynthCore.matchAt(src, at: p, hi: lineHi, b"mutating ") { p = SynthCore.skipHorizWs(src, pos0: p +% 9, hi: lineHi) }
        if SynthCore.matchAt(src, at: p, hi: lineHi, b"consuming ") { p = SynthCore.skipHorizWs(src, pos0: p +% 10, hi: lineHi) }
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: p, hi: lineHi)
        ne > p && (ExprOpSynth.isBannedTrailingHead(src, lo: p, hi: ne) || ExprOpSynth.isDeclKeyword(src, lo: p, hi: ne))
    }

    private static fun hasClosureMarker(_ src: Span<u8>, lo: usize, rb: usize) -> bool {
        var p: usize = lo
        while p < rb limit 4096 {
            if src[p] == '\n' { return false }
            if src[p] == '$' && p +% 1 < rb && (src[p +% 1] == '0' || src[p +% 1] == '1') { return true }
            if SynthCore.matchAt(src, at: p, hi: rb, b" in ") { return true }
            p +%= 1
        }
        false
    }

    private static fun findMatchingOpenParen(_ src: Span<u8>, closeIdx: usize, lineLo: usize) -> usize {
        var d: usize = 1
        var p: usize = closeIdx
        while p > lineLo && d > 0 limit 4096 {
            p -%= 1
            if src[p] == ')' { d +%= 1 }
            else if src[p] == '(' { d -%= 1 }
        }
        d == 0 ? p : lineLo
    }

    private static fun matchTrailingParen(_ src: Span<u8>, rp: usize, rb: usize, lineLo: usize, outMeta: inout Span<usize>) -> bool {
        let lp: usize = ExprOpSynth.findMatchingOpenParen(src, closeIdx: rp, lineLo: lineLo)
        if lp <= lineLo || !ExprOpSynth.isWordIdentChar(src[lp -% 1]) { return false }
        let emptyArgs: bool = SynthCore.skipHorizWs(src, pos0: lp +% 1, hi: rp) >= rp
        outMeta[0] = 1
        outMeta[1] = rp
        outMeta[2] = rb
        outMeta[3] = emptyArgs ? 0 : 1
        true
    }

    private static fun matchTrailingIdent(_ src: Span<u8>, p: usize, rb: usize, lineLo: usize, outMeta: inout Span<usize>) -> bool {
        var idLo: usize = p -% 1
        while idLo > lineLo && ExprOpSynth.isWordIdentChar(src[idLo -% 1]) limit 512 { idLo -%= 1 }
        if ExprOpSynth.isBannedTrailingHead(src, lo: idLo, hi: p) { return false }
        outMeta[0] = 2
        outMeta[1] = p
        outMeta[2] = rb
        outMeta[3] = 0
        true
    }

    private static fun checkTrailingClosureAt(_ src: Span<u8>, lb: usize, lineLo: usize, lineHi: usize, outMeta: inout Span<usize>) -> bool {
        if lb >= lineHi || src[lb] != '{' || ExprOpSynth.isDeclOrControlLine(src, lineLo: lineLo, lineHi: lineHi) { return false }
        let rb: usize = SynthCore.findMatchingDelim(src, openIdx: lb, hi: lineHi, openCh: '{', closeCh: '}')
        if rb >= lineHi || rb <= lb +% 1 || !ExprOpSynth.hasClosureMarker(src, lo: lb +% 1, rb: rb) { return false }
        var p: usize = lb
        while p > lineLo && (src[p -% 1] == ' ' || src[p -% 1] == '\t') limit 256 { p -%= 1 }
        if p <= lineLo { return false }
        let prev: u8 = src[p -% 1]
        if prev == ')' { return ExprOpSynth.matchTrailingParen(src, rp: p -% 1, rb: rb, lineLo: lineLo, &outMeta) }
        ExprOpSynth.isWordIdentChar(prev) && ExprOpSynth.matchTrailingIdent(src, p: p, rb: rb, lineLo: lineLo, &outMeta)
    }

    private static fun parseEnumeratedBinder(_ src: Span<u8>, lp: usize, rp: usize, outParts: inout Span<usize>) -> bool {
        let comma: usize = SynthCore.findByte(src, from: lp +% 1, hi: rp, ch: ',')
        if comma >= rp { return false }
        let iLo: usize = SynthCore.skipHorizWs(src, pos0: lp +% 1, hi: comma)
        let iHi: usize = SynthCore.trimEnd(src, lo: iLo, hi0: comma)
        let xLo: usize = SynthCore.skipHorizWs(src, pos0: comma +% 1, hi: rp)
        let xHi: usize = SynthCore.trimEnd(src, lo: xLo, hi0: rp)
        if iHi <= iLo || xHi <= xLo { return false }
        outParts[1] = iLo
        outParts[2] = iHi
        outParts[3] = xLo
        outParts[4] = xHi
        true
    }

    private static fun isEnumeratedForLine(_ src: Span<u8>, lineLo: usize, lineHi: usize, outParts: inout Span<usize>) -> bool {
        let p0: usize = SynthCore.skipHorizWs(src, pos0: lineLo, hi: lineHi)
        if !SynthCore.matchAt(src, at: p0, hi: lineHi, b"for ") { return false }
        let lp: usize = SynthCore.skipHorizWs(src, pos0: p0 +% 4, hi: lineHi)
        let rp: usize = (lp < lineHi && src[lp] == '(') ? SynthCore.findByte(src, from: lp +% 1, hi: lineHi, ch: ')') : lineHi
        if rp >= lineHi || !ExprOpSynth.parseEnumeratedBinder(src, lp: lp, rp: rp, &outParts) { return false }
        let inPos: usize = SynthCore.skipHorizWs(src, pos0: rp +% 1, hi: lineHi)
        if !SynthCore.matchAt(src, at: inPos, hi: lineHi, b"in ") { return false }
        let exprLo: usize = SynthCore.skipHorizWs(src, pos0: inPos +% 3, hi: lineHi)
        let lb: usize = SynthCore.findByte(src, from: exprLo, hi: lineHi, ch: '{')
        let exprEnd: usize = lb < lineHi ? SynthCore.trimEnd(src, lo: exprLo, hi0: lb) : exprLo
        if lb >= lineHi || exprEnd < exprLo +% 13 || !SynthCore.matchAt(src, at: exprEnd -% 13, hi: exprEnd, b".enumerated()") { return false }
        outParts[0] = p0
        outParts[5] = exprLo
        outParts[6] = exprEnd -% 13
        outParts[7] = lb
        true
    }

    private static fun scanLineNeedsWork(_ src: Span<u8>, lineLo: usize, lineHi: usize) -> bool {
        var parts = Span<usize>(stack: 8)
        if ExprOpSynth.isEnumeratedForLine(src, lineLo: lineLo, lineHi: lineHi, &parts) { return true }
        var opS = Span<usize>(stack: 2)
        var tMeta = Span<usize>(stack: 4)
        var i: usize = lineLo
        while i < lineHi limit 16_384 {
            let b: u8 = src[i]
            if b == '/' && i +% 1 < lineHi && src[i +% 1] == '/' { break }
            if b == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: lineHi, ch: '"') +% 1
                continue }
            if ExprOpSynth.isBareOpArgAt(src, at: i, lineLo: lineLo, lineHi: lineHi, &opS) != 0 { return true }
            if b == '.' && ExprMonadSynth.matchesDotTriggerAt(src, at: i, end: lineHi) { return true }
            if b == '{' && ExprOpSynth.checkTrailingClosureAt(src, lb: i, lineLo: lineLo, lineHi: lineHi, &tMeta) { return true }
            i +%= 1
        }
        false
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` uses bare operator fn args, trailing closures, or `for (i, x) in xs.enumerated()`.
    pub static fun containsOpOrTrailingSugar(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 4 || off > src.count || len > src.count -% off { return false }
        let end: usize = off +% len
        var lineLo: usize = off
        while lineLo < end limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: lineLo, hi: end, ch: '\n')
            if ExprOpSynth.scanLineNeedsWork(src, lineLo: lineLo, lineHi: le) { return true }
            lineLo = le < end ? (le +% 1) : end
        }
        false
    }

    /// Fast trigger helper for `DriverDerive.scanFileFlags` at a single byte.
    pub static fun matchesTriggerAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == '.' { return SynthCore.matchAt(src, at: i, hi: end, b".enumerated()") || ExprMonadSynth.matchesDotTriggerAt(src, at: i, end: end) }
        if b == '{' {
            let lineLo: usize = i > off +% 1024 ? (i -% 1024) : off
            let le: usize = SynthCore.findByte(src, from: i, hi: end, ch: '\n')
            var tMeta = Span<usize>(stack: 4)
            return ExprOpSynth.checkTrailingClosureAt(src, lb: i, lineLo: lineLo, lineHi: le, &tMeta)
        }
        if !ExprOpSynth.isOpChar(b) { return false }
        let le: usize = SynthCore.findByte(src, from: i, hi: end, ch: '\n')
        var opS = Span<usize>(stack: 2)
        ExprOpSynth.isBareOpArgAt(src, at: i, lineLo: i > off +% 128 ? (i -% 128) : off, lineHi: le, &opS) != 0
    }

    private static fun pushOpHelperName(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"__al_op_", &out, &pos)
        SynthCore.pushUsize(code as usize, &out, &pos)
    }

    private static fun opTokenStrHi(_ code: u32) -> Str {
        switch code {
            case 14 { ">" }
            case 15 { ">=" }
            case 16 { "==" }
            case 17 { "!=" }
            case 18 { "&" }
            case 19 { "|" }
            case 20 { "^" }
            case 21 { "&&" }
            case 22 { "||" }
            case 23 { "!" }
            case 24 { "~" }
            default { "-" }
        }
    }

    private static fun opTokenStr(_ code: u32) -> Str {
        if code >= 14 { return ExprOpSynth.opTokenStrHi(code) }
        switch code {
            case 1 { "+" }
            case 2 { "-" }
            case 3 { "*" }
            case 4 { "/" }
            case 5 { "%" }
            case 6 { "+%" }
            case 7 { "-%" }
            case 8 { "*%" }
            case 9 { "+|" }
            case 10 { "-|" }
            case 11 { "*|" }
            case 12 { "<" }
            default { "<=" }
        }
    }

    private static fun emitOneOpHelper(_ code: u32, sBuf: inout Span<u8>, sPos: inout Span<usize>) {
        let isCmp: bool = code >= 12 && code <= 17
        let isBoolBin: bool = code == 21 || code == 22
        let isUnary: bool = code >= 23
        let isBoolUnary: bool = code == 23
        SynthCore.pushBytes(b"\n@inline(always) private fun ", &sBuf, &sPos)
        ExprOpSynth.pushOpHelperName(code, &sBuf, &sPos)
        if isBoolUnary { SynthCore.pushBytes(b"(_ a: bool) -> bool", &sBuf, &sPos) }
        else if isUnary { SynthCore.pushBytes(b"(_ a: i64) -> i64", &sBuf, &sPos) }
        else if isBoolBin { SynthCore.pushBytes(b"(_ a: bool, _ b: bool) -> bool", &sBuf, &sPos) }
        else if isCmp { SynthCore.pushBytes(b"(_ a: i64, _ b: i64) -> bool", &sBuf, &sPos) }
        else { SynthCore.pushBytes(b"(_ a: i64, _ b: i64) -> i64", &sBuf, &sPos) }
        SynthCore.pushBytes(b" spec { effects no_alloc, no_recursion } { ", &sBuf, &sPos)
        if isUnary {
            SynthCore.pushStr(ExprOpSynth.opTokenStr(code), &sBuf, &sPos)
            SynthCore.pushBytes(b"a }\n", &sBuf, &sPos)
        } else {
            SynthCore.pushBytes(b"a ", &sBuf, &sPos)
            SynthCore.pushStr(ExprOpSynth.opTokenStr(code), &sBuf, &sPos)
            SynthCore.pushBytes(b" b }\n", &sBuf, &sPos)
        }
    }

    private static fun emitEnumeratedFor(_ src: Span<u8>, _ p: Span<usize>, le: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"for ", &out, &pos)
        SynthCore.pushSlice(src, lo: p[1], hi: p[2], &out, &pos)
        SynthCore.pushBytes(b" in 0..", &out, &pos)
        SynthCore.pushSlice(src, lo: p[5], hi: p[6], &out, &pos)
        SynthCore.pushBytes(b".count {\nlet ", &out, &pos)
        SynthCore.pushSlice(src, lo: p[3], hi: p[4], &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        SynthCore.pushSlice(src, lo: p[5], hi: p[6], &out, &pos)
        SynthCore.pushByte('[', &out, &pos)
        SynthCore.pushSlice(src, lo: p[1], hi: p[2], &out, &pos)
        SynthCore.pushByte(']', &out, &pos)
        let tailLo: usize = SynthCore.skipHorizWs(src, pos0: p[7] +% 1, hi: le)
        if tailLo < le {
            SynthCore.pushByte('\n', &out, &pos)
            SynthCore.pushSlice(src, lo: tailLo, hi: le, &out, &pos)
        }
    }

    private static fun expandLineOpsAndTrailing(
        _ src: Span<u8>, lineLo: usize, lineHi: usize,
        opMask: inout Span<u64>, out: inout Span<u8>, pos: inout Span<usize>,
        sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) {
        var cur: usize = lineLo
        var i: usize = lineLo
        var opS = Span<usize>(stack: 2)
        var tMeta = Span<usize>(stack: 4)
        while i < lineHi limit 16_384 {
            let b: u8 = src[i]
            if b == '/' && i +% 1 < lineHi && src[i +% 1] == '/' { break }
            if b == '"' { i = SynthCore.findByte(src, from: i +% 1, hi: lineHi, ch: '"') +% 1
                continue }
            let opCode: u32 = ExprOpSynth.isBareOpArgAt(src, at: i, lineLo: lineLo, lineHi: lineHi, &opS)
            if opCode != 0 {
                SynthCore.pushSlice(src, lo: cur, hi: opS[0], &out, &pos)
                ExprOpSynth.pushOpHelperName(opCode, &out, &pos)
                let bit: u64 = (1 as u64) << (opCode as u64)
                if (opMask[0] & bit) == 0 { opMask[0] = opMask[0] | bit
                    ExprOpSynth.emitOneOpHelper(opCode, &sBuf, &sPos) }
                cur = opS[1]
                i = cur
                continue
            }
            if b == '{' && ExprOpSynth.checkTrailingClosureAt(src, lb: i, lineLo: lineLo, lineHi: lineHi, &tMeta) {
                let kind: usize = tMeta[0]
                let insPos: usize = tMeta[1]
                let rb: usize = tMeta[2]
                SynthCore.pushSlice(src, lo: cur, hi: insPos, &out, &pos)
                SynthCore.pushBytes(kind == 1 ? (tMeta[3] != 0 ? b", " : b"") : b"(", &out, &pos)
                SynthCore.pushSlice(src, lo: i, hi: rb +% 1, &out, &pos)
                SynthCore.pushByte(')', &out, &pos)
                cur = rb +% 1
                i = cur
                continue
            }
            i +%= 1
        }
        SynthCore.pushSlice(src, lo: cur, hi: lineHi, &out, &pos)
    }

    private static fun expandOneStmt(
        _ src: Span<u8>, lineLo: usize, firstLe: usize, le: usize, hasResult: bool,
        opMask: inout Span<u64>, monadId: inout Span<usize>, tmpBuf: inout Span<u8>,
        out: inout Span<u8>, pos: inout Span<usize>, sBuf: inout Span<u8>, sPos: inout Span<usize>
    ) -> usize {
        var parts = Span<usize>(stack: 8)
        if ExprOpSynth.isEnumeratedForLine(src, lineLo: lineLo, lineHi: firstLe, &parts) {
            SynthCore.pushSlice(src, lo: lineLo, hi: parts[0], &out, &pos)
            ExprOpSynth.emitEnumeratedFor(src, parts, le: firstLe, &out, &pos)
            return firstLe
        }
        var tmpPos = Span<usize>(stack: 1)
        let didInl: bool = (le -% lineLo < 12_288) && ExprMonadSynth.rewriteBoolAndResultOkErr(src, lo: lineLo, hi: le, hasResult: hasResult, &tmpBuf, &tmpPos)
        let stmtSlice: Span<u8> = didInl ? tmpBuf[0..tmpPos[0]] : src[lineLo..le]
        if ExprMonadSynth.tryExpandMonadStmt(src, declPos: lineLo, stmtSlice, stmtLen: stmtSlice.count, &monadId, &out, &pos) { return le }
        tmpPos[0] = 0
        let didLine: bool = (firstLe -% lineLo < 12_288) && ExprMonadSynth.rewriteBoolAndResultOkErr(src, lo: lineLo, hi: firstLe, hasResult: hasResult, &tmpBuf, &tmpPos)
        if didLine { ExprOpSynth.expandLineOpsAndTrailing(tmpBuf, lineLo: 0, lineHi: tmpPos[0], &opMask, &out, &pos, &sBuf, &sPos) }
        else { ExprOpSynth.expandLineOpsAndTrailing(src, lineLo: lineLo, lineHi: firstLe, &opMask, &out, &pos, &sBuf, &sPos) }
        firstLe
    }

    /// Expands bare operator arguments, single trailing closures, `for (i, x) in xs.enumerated()`, and `bool`/`Optional`/`Result` monads.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !ExprOpSynth.containsOpOrTrailingSugar(src, off: 0, len: src.count) { return 0 }
        let hasResult: bool = ExprMonadSynth.fileMentionsResult(src)
        var pos = Span<usize>(stack: 1)
        var sBuf = Span<u8>.allocate(count: 16_384)
        var sPos = Span<usize>(stack: 1)
        var opMask = Span<u64>(stack: 1)
        var monadId = Span<usize>(stack: 1)
        var tmpBuf = Span<u8>.allocate(count: 16_384)
        var lineLo: usize = 0
        while lineLo < src.count limit 65_536 {
            let firstLe: usize = SynthCore.findByte(src, from: lineLo, hi: src.count, ch: '\n')
            let le: usize = ExprPipeFuse.extendMultiLineStmt(src, firstLe: firstLe, maxEnd: src.count)
            let doneLe: usize = ExprOpSynth.expandOneStmt(src, lineLo: lineLo, firstLe: firstLe, le: le, hasResult: hasResult, &opMask, &monadId, &tmpBuf, &out, &pos, &sBuf, &sPos)
            if doneLe < src.count { SynthCore.pushByte('\n', &out, &pos) }
            lineLo = doneLe < src.count ? (doneLe +% 1) : src.count
        }
        if sPos[0] > 0 { SynthCore.pushSlice(sBuf, lo: 0, hi: sPos[0], &out, &pos) }
        tmpBuf.deallocate()
        sBuf.deallocate()
        pos[0]
    }
}

test "ExprOpSynth lowers bare operators, single trailing closures & for (i, x) in xs.enumerated()" {
    let src: Span<u8> = b"mod m\npub fun run() -> i64 {\n    let xs: Span<i64> = [1, 2, 3]\n    var s: i64 = 0\n    for (i, x) in xs.enumerated() { s +%= (i as i64) +% x }\n    let y: i64 = xs.iter().filter { $0 > 0 }.map { $0 * 2 }.fold(0, +)\n    s +% y\n}\n"
    expect(ExprOpSynth.containsOpOrTrailingSugar(src, off: 0, len: src.count))
    var out = Span<u8>(heap: 4096)
    expect(ExprOpSynth.expandSource(src, &out) > src.count)
}
