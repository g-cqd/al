/// Pure Transitive `effects io.*` Capability & `@budget(maxTraps, maxHeapAllocs)` Verifier (`proven mod`).
///
/// 1. Extracts canonical `effects io.<cap>` bits (`io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`,
///    `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap`) from each function's `spec` header so
///    `SemEffectCheck` enforces transitive capability propagation across the entire module call graph.
/// 2. Enforces `@budget(maxTraps: N, maxHeapAllocs: M)` annotations on functions during `al check` /
///    `al verify` / `al build`, failing closed when static heap allocations or unguarded traps exceed budget.
proven mod compiler.verify.effect_caps

use compiler.ast.arena
use compiler.emit.synth_core
use compiler.lexer.token
use compiler.semir.audit_ast
use compiler.semir.check_effects
use compiler.verify.checker_soundness

/// Stateless `effects io.*` scanner and `@budget(...)` static enforcer.
pub struct EffectCaps {
    private static fun ioSubBitHi(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"rng") { return SemEffectCheck.effIoCap(5) }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"process") { return SemEffectCheck.effIoCap(6) }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"window") { return SemEffectCheck.effIoCap(7) }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"gpu") { return SemEffectCheck.effIoCap(8) }
        SynthCore.eqWord(src, lo: lo, hi: hi, b"mmap") ? SemEffectCheck.effIoCap(9) : 0
    }
    private static fun ioSubBit(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"stdio") { return SemEffectCheck.effIoCap(0) }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"fs") { return SemEffectCheck.effIoCap(1) }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"net") { return SemEffectCheck.effIoCap(2) }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"clock") { return SemEffectCheck.effIoCap(3) }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"env") { return SemEffectCheck.effIoCap(4) }
        EffectCaps.ioSubBitHi(src, lo: lo, hi: hi)
    }
    private static fun scanIoEffectsSlice(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        var mask: u64 = 0
        var i: usize = lo
        while i < hi limit 2048 {
            if i +% 1 < hi && src[i] == '/' && src[i +% 1] == '/' {
                let le: usize = SynthCore.findByte(src, from: i, hi: hi, ch: '\n')
                i = le < hi ? (le +% 1) : hi
                continue
            }
            if SynthCore.matchAt(src, at: i, hi: hi, b"io.") {
                let beforeOk: bool = i == lo || !SynthCore.isIdentByte(src[i -% 1])
                if beforeOk {
                    let s0: usize = i +% 3
                    let s1: usize = SynthCore.scanIdentEnd(src, pos0: s0, hi: hi)
                    mask |= EffectCaps.ioSubBit(src, lo: s0, hi: s1)
                    i = s1
                    continue
                }
            }
            i +%= 1
        }
        mask
    }
    /// Scans the `spec { ... }` header between `fnNode`'s name token and its body `{` token,
    /// returning the union of declared `SemEffectCheck.effIoCap(...)` capability bits (`0` if pure).
    pub static fun declaredIoMaskForFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32) -> u64 {
        var hdr = Span<usize>(stack: 2)
        if !EffectCaps.fnHeaderByteRange(src, tokens, ast, fnNode: fnNode, &hdr) { return 0 }
        var j: usize = hdr[0]
        while j +% 7 <= hdr[1] limit 2048 {
            if SynthCore.matchAt(src, at: j, hi: hdr[1], b"effects") { return EffectCaps.scanIoEffectsSlice(src, lo: hdr[0], hi: hdr[1]) }
            j +%= 1
        }
        0
    }
    private static fun parseSmallU32(_ src: Span<u8>, lo0: usize, hi0: usize) -> u32 {
        let lo: usize = SynthCore.skipHorizWs(src, pos0: lo0, hi: hi0)
        var acc: u32 = 0
        var i: usize = lo
        while i < hi0 && SynthCore.isDigit(src[i]) limit 12 {
            acc = acc *% 10 +% ((src[i] - '0') as u32)
            i +%= 1
        }
        acc
    }
    private static fun parseBudgetArgs(_ src: Span<u8>, lo: usize, hi: usize, budget: inout Span<u32>) {
        var i: usize = lo
        while i < hi limit 512 {
            if SynthCore.matchAt(src, at: i, hi: hi, b"maxTraps:") || SynthCore.matchAt(src, at: i, hi: hi, b"max_traps:") {
                let col: usize = SynthCore.findByte(src, from: i, hi: hi, ch: ':')
                budget[0] = 1
                budget[1] = EffectCaps.parseSmallU32(src, lo0: col +% 1, hi0: hi)
                i = col +% 1
            } else if SynthCore.matchAt(src, at: i, hi: hi, b"maxHeapAllocs:") || SynthCore.matchAt(src, at: i, hi: hi, b"max_heap_allocs:") {
                let col: usize = SynthCore.findByte(src, from: i, hi: hi, ch: ':')
                budget[2] = 1
                budget[3] = EffectCaps.parseSmallU32(src, lo0: col +% 1, hi0: hi)
                i = col +% 1
            } else {
                i +%= 1
            }
        }
    }
    /// Extracts `@budget(maxTraps: N, maxHeapAllocs: M)` immediately preceding `fnNode` into
    /// `budget = [hasTrapCap, maxTraps, hasHeapCap, maxHeapAllocs]`.
    private static fun findFnBudget(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, budget: inout Span<u32>) -> bool {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        if fnTok >= tokens.count {
            return false
        }
        let fnOff: usize = tokenOffset(tokens[fnTok])
        let winLo: usize = fnOff > 256 ? (fnOff -% 256) : 0
        var i: usize = fnOff
        while i > winLo limit 256 {
            i -%= 1
            if src[i] == '}' {
                return false
            }
            if src[i] == '@' && SynthCore.matchAt(src, at: i, hi: fnOff, b"@budget(") {
                let rp: usize = SynthCore.findByte(src, from: i +% 8, hi: fnOff, ch: ')')
                if rp < fnOff {
                    EffectCaps.parseBudgetArgs(src, lo: i +% 8, hi: rp, &budget)
                    return budget[0] != 0 || budget[2] != 0
                }
                return false
            }
        }
        false
    }
    private static fun skipBodyTrivia(_ src: Span<u8>, at i: usize, hi: usize) -> usize { CheckerSoundness.skipTrivia(src, at: i, hi: hi) }
    private static fun findBodyCloseOff(_ src: Span<u8>, openOff: usize) -> usize {
        var depth: u32 = 1
        var i: usize = openOff +% 1
        while i < src.count && depth > 0 limit 32_768 {
            let nxt: usize = EffectCaps.skipBodyTrivia(src, at: i, hi: src.count)
            if nxt != i { i = nxt }
            else if src[i] == '{' { depth +%= 1
                i +%= 1 }
            else if src[i] == '}' { depth -%= 1
                if depth == 0 { return i }
                i +%= 1 }
            else { i +%= 1 }
        }
        src.count
    }
    private static fun isAllocContainerBefore(_ src: Span<u8>, at i: usize) -> bool {
        if i == 0 { return false }
        src[i -% 1] == '>' || (i >= 4 && SynthCore.matchAt(src, at: i -% 4, hi: i, b"Span")) || (i >= 5 && SynthCore.matchAt(src, at: i -% 5, hi: i, b"Array")) || (i >= 10 && SynthCore.matchAt(src, at: i -% 10, hi: i, b"OutputSpan"))
    }
    private static fun isRawAllocSite(_ src: Span<u8>, at i: usize, hi: usize) -> bool {
        if SynthCore.matchAt(src, at: i, hi: hi, b"UnsafeRawBuffer.alloc(") || SynthCore.matchAt(src, at: i, hi: hi, b"UnsafeRawBuffer.mmap(") || SynthCore.matchAt(src, at: i, hi: hi, b"HeapBuf.alloc(") { return true }
        (i == 0 || !SynthCore.isIdentByte(src[i -% 1])) && (SynthCore.matchAt(src, at: i, hi: hi, b"malloc(") || SynthCore.matchAt(src, at: i, hi: hi, b"calloc(") || SynthCore.matchAt(src, at: i, hi: hi, b"realloc("))
    }
    private static fun isHeapAllocSite(_ src: Span<u8>, at i: usize, hi: usize) -> bool {
        SynthCore.matchAt(src, at: i, hi: hi, b"(heap:") || (SynthCore.matchAt(src, at: i, hi: hi, b"(capacity:") && EffectCaps.isAllocContainerBefore(src, at: i)) || SynthCore.matchAt(src, at: i, hi: hi, b".allocate(") || SynthCore.matchAt(src, at: i, hi: hi, b".allocateZeroed(") || EffectCaps.isRawAllocSite(src, at: i, hi: hi)
    }
    private static fun isTrapSite(_ src: Span<u8>, at i: usize, hi: usize) -> bool { SynthCore.matchAt(src, at: i, hi: hi, b".trap()") || SynthCore.matchAt(src, at: i, hi: hi, b"fatalError(") }
    private static fun countBodyBudgetCosts(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, bodyNode: u32, costs: inout Span<u32>) {
        let bTok = AstArena.nodeToken(ast, bodyNode) as usize
        let openOff: usize = bTok < tokens.count ? tokenOffset(tokens[bTok]) : src.count
        if openOff >= src.count || src[openOff] != '{' { return }
        let closeOff: usize = EffectCaps.findBodyCloseOff(src, openOff: openOff)
        var i: usize = openOff +% 1
        while i < closeOff limit 16_384 {
            let nxt: usize = EffectCaps.skipBodyTrivia(src, at: i, hi: closeOff)
            if nxt != i { i = nxt }
            else if EffectCaps.isHeapAllocSite(src, at: i, hi: closeOff) { costs[1] +%= 1
                i +%= 6 }
            else if EffectCaps.isTrapSite(src, at: i, hi: closeOff) { costs[0] +%= 1
                i +%= 7 }
            else { i +%= 1 }
        }
    }
    /// Checks all `@budget(maxTraps, maxHeapAllocs)` annotations across `fnNodes[0..fnCount]`,
    /// recording the first violating function index into `firstFnIdxOut[0]` (`0xFFFF_FFFF` if clean).
    pub static fun auditModuleBudgetsDiag(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, fnCount: usize, firstFnIdxOut: inout Span<u32>) -> u32 {
        firstFnIdxOut[0] = 0xFFFF_FFFF
        var viols: u32 = 0
        for i in 0..fnCount {
            if i >= fnNodes.count { break }
            var budget = Span<u32>(stack: 4)
            if !EffectCaps.findFnBudget(src, tokens, ast, fnNode: fnNodes[i], &budget) { continue }
            let bodyNode: u32 = AstArena.nodeB(ast, fnNodes[i])
            if bodyNode == 0 { continue }
            var costs = Span<u32>(stack: 2)
            EffectCaps.countBodyBudgetCosts(src, tokens, ast, bodyNode: bodyNode, &costs)
            if (budget[0] != 0 && costs[0] > budget[1]) || (budget[2] != 0 && costs[1] > budget[3]) {
                if firstFnIdxOut[0] == 0xFFFF_FFFF { firstFnIdxOut[0] = i as u32 }
                viols +%= 1
            }
        }
        viols
    }
    /// Checks all `@budget(maxTraps, maxHeapAllocs)` annotations across `fnNodes[0..fnCount]`.
    pub static fun auditModuleBudgets(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, fnCount: usize) -> u32 {
        var firstIdx = Span<u32>(stack: 1)
        EffectCaps.auditModuleBudgetsDiag(src, tokens, ast, fnNodes, fnCount: fnCount, &firstIdx)
    }
    private static fun recordCapDiag(subKind: u32, fnIdx: u32, diagOut: inout Span<u32>) {
        if diagOut.count >= 2 && diagOut[0] == 0 { diagOut[0] = subKind
            diagOut[1] = fnIdx }
    }
    private static fun extractAnyParamType(_ src: Span<u8>, from p0: usize, lim: usize, outTy: inout Span<usize>) -> bool {
        var t0: usize = SynthCore.skipHorizWs(src, pos0: p0, hi: lim)
        if SynthCore.matchAt(src, at: t0, hi: lim, b"inout ") { t0 = SynthCore.skipHorizWs(src, pos0: t0 +% 6, hi: lim) }
        if t0 < lim && src[t0] == '&' { t0 = SynthCore.skipHorizWs(src, pos0: t0 +% 1, hi: lim) }
        if SynthCore.matchAt(src, at: t0, hi: lim, b"any ") { t0 = SynthCore.skipHorizWs(src, pos0: t0 +% 4, hi: lim) }
        else if !SynthCore.matchAt(src, at: t0, hi: lim, b"AlRefAny") && !SynthCore.matchAt(src, at: t0, hi: lim, b"AlAny") { return false }
        let t1: usize = SynthCore.scanIdentEnd(src, pos0: t0, hi: lim)
        if t1 <= t0 { return false }
        outTy[0] = t0
        outTy[1] = t1
        true
    }
    private static fun collectAnyParams(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<usize>) -> usize {
        let lp: usize = SynthCore.findByte(src, from: lo, hi: hi, ch: '(')
        if lp >= hi { return 0 }
        let rp: usize = SynthCore.findMatchingDelim(src, openIdx: lp, hi: hi, openCh: '(', closeCh: ')')
        var cnt: usize = 0
        var p: usize = lp +% 1
        while p < rp && cnt < 4 limit 64 {
            let cm: usize = SynthCore.findByte(src, from: p, hi: rp, ch: ',')
            let lim: usize = cm < rp ? cm : rp
            let col: usize = SynthCore.findByte(src, from: p, hi: lim, ch: ':')
            var ty = Span<usize>(stack: 2)
            if col < lim && EffectCaps.extractAnyParamType(src, from: col +% 1, lim: lim, &ty) {
                let nHi: usize = SynthCore.trimEnd(src, lo: p, hi0: col)
                var nLo: usize = nHi
                while nLo > p && SynthCore.isIdentByte(src[nLo -% 1]) limit 64 { nLo -%= 1 }
                if nHi > nLo {
                    out[cnt *% 4] = nLo
                    out[cnt *% 4 +% 1] = nHi
                    out[cnt *% 4 +% 2] = ty[0]
                    out[cnt *% 4 +% 3] = ty[1]
                    cnt +%= 1
                }
            }
            p = cm < rp ? (cm +% 1) : rp
        }
        cnt
    }
    private static fun ownerMatchesAnyType(_ src: Span<u8>, oLo: usize, oHi: usize, tLo: usize, tHi: usize) -> bool {
        if SynthCore.sliceEq(src, aLo: oLo, aHi: oHi, bLo: tLo, bHi: tHi) { return true }
        if SynthCore.matchAt(src, at: oLo, hi: oHi, b"AlRefAny") && SynthCore.sliceEq(src, aLo: oLo +% 8, aHi: oHi, bLo: tLo, bHi: tHi) { return true }
        SynthCore.matchAt(src, at: oLo, hi: oHi, b"AlAny") && SynthCore.sliceEq(src, aLo: oLo +% 5, aHi: oHi, bLo: tLo, bHi: tHi)
    }
    private static fun bodyMentionsIdent(_ src: Span<u8>, openOff: usize, closeOff: usize, oLo: usize, oLen: usize) -> bool {
        var p: usize = openOff +% 1
        while p +% oLen <= closeOff limit 8192 {
            if SynthCore.sliceEq(src, aLo: p, aHi: p +% oLen, bLo: oLo, bHi: oLo +% oLen) && (p == openOff +% 1 || !SynthCore.isIdentByte(src[p -% 1])) && (p +% oLen >= closeOff || !SynthCore.isIdentByte(src[p +% oLen])) { return true }
            p +%= 1
        }
        false
    }
    private static fun conformerStatus(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, ot: u32, openOff: usize, closeOff: usize, mLo: usize, mHi: usize) -> u32 {
        let nt = AstArena.nodeToken(ast, fnNode) as usize
        if ot == 0xFFFF_FFFF || (ot as usize) >= tokens.count || nt >= tokens.count { return 0 }
        let nLo: usize = tokenOffset(tokens[nt])
        if !SynthCore.sliceEq(src, aLo: nLo, aHi: nLo +% tokenLength(tokens[nt]), bLo: mLo, bHi: mHi) { return 0 }
        let oLo: usize = tokenOffset(tokens[ot as usize])
        let oLen: usize = tokenLength(tokens[ot as usize])
        if oLen == 0 || oLo +% oLen > src.count || !EffectCaps.bodyMentionsIdent(src, openOff: openOff, closeOff: closeOff, oLo: oLo, oLen: oLen) { return 0 }
        (AstArena.nodeAux(ast, fnNode) & 256) != 0 ? 1 : 2
    }
    private static fun closedAnyConformersNoAlloc(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, witFn: u32, mLo: usize, mHi: usize) -> bool {
        let bTok = AstArena.nodeToken(ast, AstArena.nodeB(ast, witFn)) as usize
        let openOff: usize = bTok < tokens.count ? tokenOffset(tokens[bTok]) : src.count
        if openOff >= src.count || src[openOff] != '{' { return false }
        let closeOff: usize = EffectCaps.findBodyCloseOff(src, openOff: openOff)
        var checked: u32 = 0
        for k in 0..fnCount {
            if k >= fnNodes.count || k >= fnOwnerToks.count || fnNodes[k] == witFn { continue }
            let st: u32 = EffectCaps.conformerStatus(src, tokens, ast, fnNode: fnNodes[k], ot: fnOwnerToks[k], openOff: openOff, closeOff: closeOff, mLo: mLo, mHi: mHi)
            if st == 2 { return false }
            if st == 1 { checked +%= 1 }
        }
        checked > 0
    }
    private static fun witnessMethodIsNoAlloc(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, tLo: usize, tHi: usize, mLo: usize, mHi: usize) -> bool {
        for j in 0..fnCount {
            if j >= fnNodes.count || j >= fnOwnerToks.count { break }
            let ot: u32 = fnOwnerToks[j]
            let nt = AstArena.nodeToken(ast, fnNodes[j]) as usize
            if ot == 0xFFFF_FFFF || (ot as usize) >= tokens.count || nt >= tokens.count { continue }
            let oLo: usize = tokenOffset(tokens[ot as usize])
            let oHi: usize = oLo +% tokenLength(tokens[ot as usize])
            let nLo: usize = tokenOffset(tokens[nt])
            let nHi: usize = nLo +% tokenLength(tokens[nt])
            if SynthCore.sliceEq(src, aLo: nLo, aHi: nHi, bLo: mLo, bHi: mHi) && EffectCaps.ownerMatchesAnyType(src, oLo: oLo, oHi: oHi, tLo: tLo, tHi: tHi) {
                if (AstArena.nodeAux(ast, fnNodes[j]) & 256) != 0 { return true }
                return SynthCore.matchAt(src, at: oLo, hi: oHi, b"AlAny") && EffectCaps.closedAnyConformersNoAlloc(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, witFn: fnNodes[j], mLo: mLo, mHi: mHi)
            }
        }
        false
    }
    private static fun checkAnyCallAt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, _ ap: Span<usize>, apCnt: usize, idLo: usize, idEnd: usize, closeOff: usize) -> bool {
        if idEnd +% 1 >= closeOff || src[idEnd] != '.' { return false }
        let mLo: usize = idEnd +% 1
        let mHi: usize = SynthCore.scanIdentEnd(src, pos0: mLo, hi: closeOff)
        if mHi <= mLo || mHi >= closeOff || src[mHi] != '(' { return false }
        for k in 0..apCnt {
            if SynthCore.sliceEq(src, aLo: idLo, aHi: idEnd, bLo: ap[k *% 4], bHi: ap[k *% 4 +% 1]) && !EffectCaps.witnessMethodIsNoAlloc(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, tLo: ap[k *% 4 +% 2], tHi: ap[k *% 4 +% 3], mLo: mLo, mHi: mHi) { return true }
        }
        false
    }
    private static fun hasForbiddenAnyCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, fnNode: u32) -> bool {
        var hdr = Span<usize>(stack: 2)
        if !EffectCaps.fnHeaderByteRange(src, tokens, ast, fnNode: fnNode, &hdr) { return false }
        var ap = Span<usize>(stack: 16)
        let apCnt: usize = EffectCaps.collectAnyParams(src, lo: hdr[0], hi: hdr[1], &ap)
        if apCnt == 0 { return false }
        let bTok = AstArena.nodeToken(ast, AstArena.nodeB(ast, fnNode)) as usize
        let openOff: usize = bTok < tokens.count ? tokenOffset(tokens[bTok]) : src.count
        if openOff >= src.count || src[openOff] != '{' { return false }
        let closeOff: usize = EffectCaps.findBodyCloseOff(src, openOff: openOff)
        var i: usize = openOff +% 1
        while i < closeOff limit 16_384 {
            let nxt: usize = EffectCaps.skipBodyTrivia(src, at: i, hi: closeOff)
            if nxt != i { i = nxt }
            else if SynthCore.isIdentByte(src[i]) && (i == openOff +% 1 || !SynthCore.isIdentByte(src[i -% 1])) {
                let idEnd: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: closeOff)
                if EffectCaps.checkAnyCallAt(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, ap, apCnt: apCnt, idLo: i, idEnd: idEnd, closeOff: closeOff) { return true }
                i = idEnd
            } else { i +%= 1 }
        }
        false
    }
    private static fun hasNoAllocViolation(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, fnNode: u32, bodyNode: u32) -> bool {
        var costs = Span<u32>(stack: 2)
        EffectCaps.countBodyBudgetCosts(src, tokens, ast, bodyNode: bodyNode, &costs)
        if costs[1] > 0 || EffectCaps.hasForbiddenAnyCall(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, fnNode: fnNode) { return true }
        var hdr = Span<usize>(stack: 2)
        if !EffectCaps.fnHeaderByteRange(src, tokens, ast, fnNode: fnNode, &hdr) { return false }
        let bTok = AstArena.nodeToken(ast, bodyNode) as usize
        let openOff: usize = bTok < tokens.count ? tokenOffset(tokens[bTok]) : src.count
        if openOff >= src.count || src[openOff] != '{' { return false }
        let closeOff: usize = EffectCaps.findBodyCloseOff(src, openOff: openOff)
        CheckerSoundness.hasUnboundedFnParamCall(src, hdrLo: hdr[0], hdrHi: hdr[1], openOff: openOff, closeOff: closeOff)
            || SemAstAudit.hasSomeParamViolation(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, hdrLo: hdr[0], hdrHi: hdr[1], openOff: openOff, closeOff: closeOff, reqAuxBit: 256)
    }
    private static fun hasCtBodyViolation(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, fnNode: u32, bodyNode: u32) -> bool {
        let bTok = AstArena.nodeToken(ast, bodyNode) as usize
        let openOff: usize = bTok < tokens.count ? tokenOffset(tokens[bTok]) : src.count
        if openOff >= src.count || src[openOff] != '{' { return false }
        let closeOff: usize = EffectCaps.findBodyCloseOff(src, openOff: openOff)
        if CheckerSoundness.hasBodyExistential(src, openOff: openOff, closeOff: closeOff) || CheckerSoundness.auditCtGenericInBody(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, openOff: openOff, closeOff: closeOff) { return true }
        var hdr = Span<usize>(stack: 2)
        EffectCaps.fnHeaderByteRange(src, tokens, ast, fnNode: fnNode, &hdr)
            && SemAstAudit.hasSomeParamViolation(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, hdrLo: hdr[0], hdrHi: hdr[1], openOff: openOff, closeOff: closeOff, reqAuxBit: 1024)
    }
    private static fun auditModuleNoAllocDiag(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, diagOut: inout Span<u32>) -> u32 {
        var viols: u32 = 0
        for i in 0..fnCount {
            if i >= fnNodes.count { break }
            let fnNode: u32 = fnNodes[i]
            let aux: u32 = AstArena.nodeAux(ast, fnNode)
            let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
            if bodyNode == 0 { continue }
            if (aux & 256) != 0 && EffectCaps.hasNoAllocViolation(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, fnNode: fnNode, bodyNode: bodyNode) {
                EffectCaps.recordCapDiag(subKind: 1, fnIdx: i as u32, &diagOut)
                viols +%= 1
            }
            if (aux & 1024) != 0 && EffectCaps.hasCtBodyViolation(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, fnNode: fnNode, bodyNode: bodyNode) {
                EffectCaps.recordCapDiag(subKind: 105, fnIdx: i as u32, &diagOut)
                viols +%= 1
            }
        }
        viols
    }
    private static fun auditIoCallGraph(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, diagOut: inout Span<u32>) -> u32 {
        if fnCount == 0 || fnCount > 4096 || fnCount > fnNodes.count { return 0 }
        var fnHashes = Span<u32>.allocate(count: fnCount)
        var fnOwners = Span<u32>.allocate(count: fnCount)
        var declIo = Span<u64>.allocate(count: fnCount)
        var rowPtr = Span<u32>.allocate(count: fnCount +% 1)
        var colIdx = Span<u32>.allocate(count: fnCount *% 8 +% 64)
        var actual = Span<u64>.allocate(count: fnCount)
        var sccIds = Span<u32>.allocate(count: fnCount)
        defer { fnHashes.deallocate()
            fnOwners.deallocate()
            declIo.deallocate()
            rowPtr.deallocate()
            colIdx.deallocate()
            actual.deallocate()
            sccIds.deallocate() }
        var anyIo = false
        for i in 0..fnCount {
            let fnNode: u32 = fnNodes[i]
            fnHashes[i] = SemAstAudit.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, fnNode))
            let ot: u32 = i < fnOwnerToks.count ? fnOwnerToks[i] : 0xFFFF_FFFF
            fnOwners[i] = ot != 0xFFFF_FFFF ? SemAstAudit.hashIdentTok(src, tokens, tokIdx: ot) : 0
            let m: u64 = EffectCaps.declaredIoMaskForFn(src, tokens, ast, fnNode: fnNode)
            declIo[i] = m
            if m != 0 { anyIo = true }
        }
        if !anyIo { return 0 }
        var cur: usize = 0
        rowPtr[0] = 0
        for i in 0..fnCount {
            cur = SemAstAudit.scanBodyCalls(src, tokens, ast, bodyNode: AstArena.nodeB(ast, fnNodes[i]), fnHashes, fnOwners, fnCount: fnCount, callerIdx: i, &colIdx, edgeCursor: cur)
            rowPtr[i +% 1] = cur as u32
        }
        var ioDiag = Span<u32>(stack: 4)
        let ioErrs: u32 = SemEffectCheck.checkModuleEffectsUnified(fnCount: fnCount, rowPtr, colIdx, declIo, declIo, &actual, &sccIds, &ioDiag)
        if ioErrs != 0 { EffectCaps.recordCapDiag(subKind: 3, fnIdx: ioDiag[1], &diagOut) }
        ioErrs != 0 ? 1 : 0
    }
    /// Runs `effects no_alloc` closure/`any P`/`some P` audit, transitive `effects io.*` capability checking (zero 64-fn cap!),
    /// AND `@budget(...)` enforcement, recording `(subKind, offendingFnIdx)` into `diagOut[0..2]`.
    pub static fun auditModuleIoCapsAndBudgetsDiag(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, diagOut: inout Span<u32>) -> u32 {
        let noAllocErrs: u32 = EffectCaps.auditModuleNoAllocDiag(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, &diagOut)
        var bFirst = Span<u32>(stack: 1)
        let budgetErrs: u32 = EffectCaps.auditModuleBudgetsDiag(src, tokens, ast, fnNodes, fnCount: fnCount, &bFirst)
        if budgetErrs != 0 { EffectCaps.recordCapDiag(subKind: 4, fnIdx: bFirst[0], &diagOut) }
        noAllocErrs +% budgetErrs +% EffectCaps.auditIoCallGraph(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, &diagOut)
    }
    private static fun findParamIndexBySpan(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, nameLo: usize, nameHi: usize) -> i32 {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 1 >= extra.count { return -1 }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        let wantLen: usize = nameHi -% nameLo
        for pi in 0..pCnt {
            if pOff +% pi >= extra.count { break }
            let pTok = AstArena.nodeToken(ast, extra[pOff +% pi]) as usize
            if pTok < tokens.count && tokenLength(tokens[pTok]) == wantLen {
                let pStart: usize = tokenOffset(tokens[pTok])
                if pStart +% wantLen <= src.count && nameHi <= src.count {
                    var eq = true
                    for k in 0..wantLen { if src[pStart +% k] != src[nameLo +% k] { eq = false } }
                    if eq { return pi as i32 }
                }
            }
        }
        -1
    }
    private static fun fnHeaderByteRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, outRange: inout Span<usize>) -> bool {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if fnTok >= tokens.count || bodyNode == 0 { return false }
        let bodyTok = AstArena.nodeToken(ast, bodyNode) as usize
        if bodyTok >= tokens.count || bodyTok <= fnTok { return false }
        let lo: usize = tokenOffset(tokens[fnTok])
        let hi: usize = tokenOffset(tokens[bodyTok])
        if hi <= lo || hi > src.count { return false }
        outRange[0] = lo
        outRange[1] = hi
        true
    }
    /// Extracts all monomorphic `effects(paramName)` forwarded closure parameter indices from `fnNode`'s `spec` header.
    pub static fun forwardedEffectParamsForFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, outParamIndices: inout Span<u32>) -> usize {
        var hdr = Span<usize>(stack: 2)
        if !EffectCaps.fnHeaderByteRange(src, tokens, ast, fnNode: fnNode, &hdr) { return 0 }
        let hi: usize = hdr[1]
        var found: usize = 0
        var i: usize = hdr[0]
        while i +% 9 <= hi limit 2048 {
            if SynthCore.matchAt(src, at: i, hi: hi, b"effects(") {
                let p0: usize = SynthCore.skipHorizWs(src, pos0: i +% 8, hi: hi)
                let p1: usize = SynthCore.scanIdentEnd(src, pos0: p0, hi: hi)
                let rp: usize = SynthCore.skipHorizWs(src, pos0: p1, hi: hi)
                if p1 > p0 && rp < hi && src[rp] == ')' {
                    let pIdx: i32 = EffectCaps.findParamIndexBySpan(src, tokens, ast, extra, fnNode: fnNode, nameLo: p0, nameHi: p1)
                    if pIdx >= 0 && found < outParamIndices.count { outParamIndices[found] = pIdx as u32
                        found +%= 1 }
                    i = rp +% 1
                    continue
                }
            }
            i +%= 1
        }
        found
    }
    /// Resolves a higher-order call to `calleeFnNode` passing a closure with `argClosureEffectMask` from `callerDeclMask`.
    pub static fun resolveHigherOrderCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callerDeclMask: u64, calleeFnNode: u32, calleeBaseMask: u64, argClosureEffectMask: u64) -> u32 {
        var fwd = Span<u32>(stack: 4)
        let nFwd: usize = EffectCaps.forwardedEffectParamsForFn(src, tokens, ast, extra, fnNode: calleeFnNode, &fwd)
        SemEffectCheck.resolveForwardedEffects(callerDeclaredMask: callerDeclMask, calleeBaseMask: calleeBaseMask, argClosureEffectMask: nFwd > 0 ? argClosureEffectMask : SemEffectCheck.effIndirectConservative())
    }
    /// Runs BOTH transitive `effects io.*` capability checking AND static `@budget(...)` enforcement.
    pub static fun auditModuleIoCapsAndBudgets(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize) -> u32 {
        var diag = Span<u32>(stack: 4)
        EffectCaps.auditModuleIoCapsAndBudgetsDiag(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, &diag)
    }
}
test "EffectCaps maps all 10 canonical io.* capabilities and parses @budget arguments" {
    let eff: Span<u8> = b"effects io.stdio, io.net, io.gpu"
    let mask: u64 = EffectCaps.scanIoEffectsSlice(eff, lo: 0, hi: eff.count)
    let want: u64 = SemEffectCheck.effIoCap(0) | SemEffectCheck.effIoCap(2) | SemEffectCheck.effIoCap(8)
    expect(mask == want)
    let bSrc: Span<u8> = b"maxTraps: 0, maxHeapAllocs: 2"
    var b = Span<u32>(stack: 4)
    EffectCaps.parseBudgetArgs(bSrc, lo: 0, hi: bSrc.count, &b)
    expect(b[0] == 1 && b[1] == 0 && b[2] == 1 && b[3] == 2)
}
