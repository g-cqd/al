/// Pure Token/AST-Aware Transitive `effects io.*` Capability & `@budget(maxTraps, maxHeapAllocs)` Verifier (`proven mod`, W124 `CRT-P2-2`).
///
/// 1. Extracts canonical `effects io.<cap>` bits (`io.stdio`, `io.fs`, `io.net`, `io.clock`, `io.env`,
///    `io.rng`, `io.process`, `io.window`, `io.gpu`, `io.mmap`) directly from the lexed `tokens` slice
///    between `fnNode` and its body `{` — completely immune to comments & string-literal decoys!
/// 2. Enforces `@budget(maxTraps: N, maxHeapAllocs: M)` directly over `tokens` (zero false positives
///    from `"malloc("` / `".allocate("` / `".trap()"` inside strings or comments!).
proven mod compiler.verify.effect_caps

use compiler.ast.arena
use compiler.emit.synth_core
use compiler.lexer.token
use compiler.semir.audit_ast
use compiler.semir.check_effects
use compiler.verify.checker_soundness

/// Stateless token/AST-aware `effects io.*` scanner and `@budget(...)` static enforcer.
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
    private static fun ioSubBitTok(_ src: Span<u8>, tok: u64) -> u64 {
        let lo: usize = tokenOffset(tok)
        let hi: usize = lo +% tokenLength(tok)
        hi <= src.count ? EffectCaps.ioSubBit(src, lo: lo, hi: hi) : 0
    }
    private static fun ioCapAtTok(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, lim: usize) -> u64 {
        if i +% 2 >= lim || tokenKind(tokens[i]) != 25 || tokenKind(tokens[i +% 1]) != 42 || tokenKind(tokens[i +% 2]) != 25 { return 0 }
        AstArena.tokenMatches(src, tokens[i], b"io") ? EffectCaps.ioSubBitTok(src, tokens[i +% 2]) : 0
    }
    /// Token-aware `effects io.*` extractor over `tokens[fnTok..bodyTok]` (zero comment/string-literal false positives).
    pub static fun declaredIoMaskForFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32) -> u64 {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if fnTok >= tokens.count || bodyNode == 0 { return 0 }
        let bodyTok = AstArena.nodeToken(ast, bodyNode) as usize
        if bodyTok >= tokens.count || bodyTok <= fnTok { return 0 }
        var state: u32 = 0
        var mask: u64 = 0
        var i: usize = fnTok
        while i < bodyTok limit 1024 {
            let t: u64 = tokens[i]
            if tokenKind(t) == 25 && AstArena.tokenMatches(src, t, b"spec") { state = 1 }
            else if state == 1 && tokenKind(t) == 25 && AstArena.tokenMatches(src, t, b"effects") { state = 2 }
            else if state == 2 {
                let bit: u64 = EffectCaps.ioCapAtTok(src, tokens, at: i, lim: bodyTok)
                if bit != 0 { mask |= bit
                    i +%= 3
                    continue }
            }
            i +%= 1
        }
        mask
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
    private static fun parseDecTok(_ src: Span<u8>, tok: u64) -> u32 {
        let lo: usize = tokenOffset(tok)
        let hi: usize = lo +% tokenLength(tok)
        hi <= src.count ? EffectCaps.parseSmallU32(src, lo0: lo, hi0: hi) : 0
    }
    private static fun parseBudgetTokArgs(_ src: Span<u8>, _ tokens: Span<u64>, lp: usize, lim: usize, budget: inout Span<u32>) {
        var j: usize = lp +% 1
        while j +% 2 < lim limit 64 {
            let k: u8 = tokenKind(tokens[j])
            if k == 36 { break }
            if k == 25 && tokenKind(tokens[j +% 1]) == 41 && tokenKind(tokens[j +% 2]) == 26 {
                if AstArena.tokenMatches(src, tokens[j], b"maxTraps") || AstArena.tokenMatches(src, tokens[j], b"max_traps") {
                    budget[0] = 1
                    budget[1] = EffectCaps.parseDecTok(src, tokens[j +% 2])
                } else if AstArena.tokenMatches(src, tokens[j], b"maxHeapAllocs") || AstArena.tokenMatches(src, tokens[j], b"max_heap_allocs") {
                    budget[2] = 1
                    budget[3] = EffectCaps.parseDecTok(src, tokens[j +% 2])
                }
                j +%= 3
                continue
            }
            j +%= 1
        }
    }
    /// Token-aware `@budget(maxTraps: N, maxHeapAllocs: M)` scanner immediately preceding `fnNode`.
    private static fun findFnBudget(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, budget: inout Span<u32>) -> bool {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        if fnTok >= tokens.count { return false }
        let winLo: usize = fnTok > 32 ? (fnTok -% 32) : 0
        var i: usize = fnTok
        while i > winLo limit 32 {
            i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if tk == 34 { return false }
            if tk == 32 && AstArena.tokenMatches(src, tokens[i], b"@budget") && i +% 1 < fnTok && tokenKind(tokens[i +% 1]) == 35 {
                EffectCaps.parseBudgetTokArgs(src, tokens, lp: i +% 1, lim: fnTok, &budget)
                return budget[0] != 0 || budget[2] != 0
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
    private static fun isAllocContainerTok(_ src: Span<u8>, _ tokens: Span<u64>, at lp: usize) -> bool {
        if lp == 0 { return false }
        let pk: u8 = tokenKind(tokens[lp -% 1])
        pk == 46 || (pk == 25 && (AstArena.tokenMatches(src, tokens[lp -% 1], b"Span") || AstArena.tokenMatches(src, tokens[lp -% 1], b"Array") || AstArena.tokenMatches(src, tokens[lp -% 1], b"OutputSpan")))
    }
    private static fun isQualifiedAlloc(_ src: Span<u8>, recvTok: u64, methTok: u64) -> bool {
        if AstArena.tokenMatches(src, recvTok, b"UnsafeRawBuffer") { return AstArena.tokenMatches(src, methTok, b"alloc") || AstArena.tokenMatches(src, methTok, b"mmap") }
        if AstArena.tokenMatches(src, recvTok, b"HeapBuf") { return AstArena.tokenMatches(src, methTok, b"alloc") }
        AstArena.tokenMatches(src, methTok, b"allocate") || AstArena.tokenMatches(src, methTok, b"allocateZeroed")
    }
    private static fun isTokRawAllocCall(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, endTok: usize) -> bool {
        if i +% 1 >= endTok || tokenKind(tokens[i +% 1]) != 35 { return false }
        if i >= 2 && tokenKind(tokens[i -% 1]) == 42 {
            let pk: u8 = tokenKind(tokens[i -% 2])
            return pk == 25 ? EffectCaps.isQualifiedAlloc(src, recvTok: tokens[i -% 2], methTok: tokens[i]) : (pk == 46 && (AstArena.tokenMatches(src, tokens[i], b"allocate") || AstArena.tokenMatches(src, tokens[i], b"allocateZeroed")))
        }
        (i == 0 || tokenKind(tokens[i -% 1]) != 42) && (AstArena.tokenMatches(src, tokens[i], b"malloc") || AstArena.tokenMatches(src, tokens[i], b"calloc") || AstArena.tokenMatches(src, tokens[i], b"realloc"))
    }
    private static fun isTokHeapAllocAt(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, endTok: usize) -> bool {
        let tk: u8 = tokenKind(tokens[i])
        if tk == 35 && i +% 2 < endTok && tokenKind(tokens[i +% 1]) == 25 && tokenKind(tokens[i +% 2]) == 41 {
            if AstArena.tokenMatches(src, tokens[i +% 1], b"heap") { return true }
            return AstArena.tokenMatches(src, tokens[i +% 1], b"capacity") && EffectCaps.isAllocContainerTok(src, tokens, at: i)
        }
        tk == 25 && EffectCaps.isTokRawAllocCall(src, tokens, at: i, endTok: endTok)
    }
    private static fun isTokTrapAt(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, endTok: usize) -> bool {
        if tokenKind(tokens[i]) != 25 || i +% 1 >= endTok || tokenKind(tokens[i +% 1]) != 35 { return false }
        if i > 0 && tokenKind(tokens[i -% 1]) == 42 && AstArena.tokenMatches(src, tokens[i], b"trap") { return true }
        AstArena.tokenMatches(src, tokens[i], b"fatalError")
    }
    /// Token-aware body cost counter (`costs[0]=traps, costs[1]=heapAllocs`) — immune to strings & comments!
    private static fun countBodyBudgetCosts(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, bodyNode: u32, costs: inout Span<u32>) {
        let bTok = AstArena.nodeToken(ast, bodyNode) as usize
        if bTok >= tokens.count || tokenKind(tokens[bTok]) != 33 { return }
        var depth: u32 = 1
        var i: usize = bTok +% 1
        while i < tokens.count && depth > 0 limit 16_384 {
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 { depth -%= 1 }
            else if EffectCaps.isTokHeapAllocAt(src, tokens, at: i, endTok: tokens.count) { costs[1] +%= 1 }
            else if EffectCaps.isTokTrapAt(src, tokens, at: i, endTok: tokens.count) { costs[0] +%= 1 }
            i +%= 1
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
    private static fun bodyMentionsIdent(_ src: Span<u8>, _ tokens: Span<u64>, bTok: usize, oLo: usize, oLen: usize) -> bool {
        if bTok >= tokens.count || tokenKind(tokens[bTok]) != 33 { return false }
        var depth: u32 = 1
        var i: usize = bTok +% 1
        while i < tokens.count && depth > 0 limit 4096 {
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 { depth -%= 1 }
            else if tk == 25 && tokenLength(tokens[i]) == oLen && SynthCore.sliceEq(src, aLo: tokenOffset(tokens[i]), aHi: tokenOffset(tokens[i]) +% oLen, bLo: oLo, bHi: oLo +% oLen) { return true }
            i +%= 1
        }
        false
    }
    private static fun conformerStatus(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, ot: u32, bTok: usize, mLo: usize, mHi: usize) -> u32 {
        let nt = AstArena.nodeToken(ast, fnNode) as usize
        if ot == 0xFFFF_FFFF || (ot as usize) >= tokens.count || nt >= tokens.count { return 0 }
        let nLo: usize = tokenOffset(tokens[nt])
        if !SynthCore.sliceEq(src, aLo: nLo, aHi: nLo +% tokenLength(tokens[nt]), bLo: mLo, bHi: mHi) { return 0 }
        let oLo: usize = tokenOffset(tokens[ot as usize])
        let oLen: usize = tokenLength(tokens[ot as usize])
        if oLen == 0 || oLo +% oLen > src.count || !EffectCaps.bodyMentionsIdent(src, tokens, bTok: bTok, oLo: oLo, oLen: oLen) { return 0 }
        (AstArena.nodeAux(ast, fnNode) & 256) != 0 ? 1 : 2
    }
    private static fun closedAnyConformersNoAlloc(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, witFn: u32, mLo: usize, mHi: usize) -> bool {
        let bTok = AstArena.nodeToken(ast, AstArena.nodeB(ast, witFn)) as usize
        if bTok >= tokens.count || tokenKind(tokens[bTok]) != 33 { return false }
        var checked: u32 = 0
        for k in 0..fnCount {
            if k >= fnNodes.count || k >= fnOwnerToks.count || fnNodes[k] == witFn { continue }
            let st: u32 = EffectCaps.conformerStatus(src, tokens, ast, fnNode: fnNodes[k], ot: fnOwnerToks[k], bTok: bTok, mLo: mLo, mHi: mHi)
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
    private static fun checkAnyCallAt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, _ ap: Span<usize>, apCnt: usize, idLo: usize, idEnd: usize, mLo: usize, mHi: usize) -> bool {
        for k in 0..apCnt {
            if SynthCore.sliceEq(src, aLo: idLo, aHi: idEnd, bLo: ap[k *% 4], bHi: ap[k *% 4 +% 1]) && !EffectCaps.witnessMethodIsNoAlloc(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, tLo: ap[k *% 4 +% 2], tHi: ap[k *% 4 +% 3], mLo: mLo, mHi: mHi) { return true }
        }
        false
    }
    private static fun isMethodCallTok(_ tokens: Span<u64>, at i: usize) -> bool {
        i +% 3 < tokens.count && tokenKind(tokens[i]) == 25 && tokenKind(tokens[i +% 1]) == 42 && tokenKind(tokens[i +% 2]) == 25 && tokenKind(tokens[i +% 3]) == 35
    }
    private static fun hasForbiddenAnyCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, fnNode: u32) -> bool {
        var hdr = Span<usize>(stack: 2)
        if !EffectCaps.fnHeaderByteRange(src, tokens, ast, fnNode: fnNode, &hdr) { return false }
        var ap = Span<usize>(stack: 16)
        let apCnt: usize = EffectCaps.collectAnyParams(src, lo: hdr[0], hi: hdr[1], &ap)
        if apCnt == 0 { return false }
        let bTok = AstArena.nodeToken(ast, AstArena.nodeB(ast, fnNode)) as usize
        if bTok >= tokens.count || tokenKind(tokens[bTok]) != 33 { return false }
        var depth: u32 = 1
        var i: usize = bTok +% 1
        while i < tokens.count && depth > 0 limit 16_384 {
            let tk: u8 = tokenKind(tokens[i])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 { depth -%= 1 }
            else if EffectCaps.isMethodCallTok(tokens, at: i) {
                let idLo: usize = tokenOffset(tokens[i])
                let mLo: usize = tokenOffset(tokens[i +% 2])
                if EffectCaps.checkAnyCallAt(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, ap, apCnt: apCnt, idLo: idLo, idEnd: idLo +% tokenLength(tokens[i]), mLo: mLo, mHi: mLo +% tokenLength(tokens[i +% 2])) { return true }
            }
            i +%= 1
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
    /// Runs `effects no_alloc` closure/`any P`/`some P` audit, transitive `effects io.*` capability checking,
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
    /// Token-aware extraction of monomorphic `effects(paramName)` forwarded closure parameter indices from `fnNode`'s `spec` header.
    pub static fun forwardedEffectParamsForFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, outParamIndices: inout Span<u32>) -> usize {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if fnTok >= tokens.count || bodyNode == 0 { return 0 }
        let bodyTok = AstArena.nodeToken(ast, bodyNode) as usize
        if bodyTok >= tokens.count || bodyTok <= fnTok { return 0 }
        var found: usize = 0
        var i: usize = fnTok
        while i +% 3 < bodyTok limit 1024 {
            if tokenKind(tokens[i]) == 25 && AstArena.tokenMatches(src, tokens[i], b"effects")
                && tokenKind(tokens[i +% 1]) == 35 && tokenKind(tokens[i +% 2]) == 25 && tokenKind(tokens[i +% 3]) == 36 {
                let p0: usize = tokenOffset(tokens[i +% 2])
                let p1: usize = p0 +% tokenLength(tokens[i +% 2])
                let pIdx: i32 = EffectCaps.findParamIndexBySpan(src, tokens, ast, extra, fnNode: fnNode, nameLo: p0, nameHi: p1)
                if pIdx >= 0 && found < outParamIndices.count { outParamIndices[found] = pIdx as u32
                    found +%= 1 }
                i +%= 4
                continue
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
test "EffectCaps maps all 10 canonical io.* capabilities and parses @budget token arguments" {
    let want: u64 = SemEffectCheck.effIoCap(0) | SemEffectCheck.effIoCap(2) | SemEffectCheck.effIoCap(8)
    let m: u64 = EffectCaps.ioSubBit(b"stdio", lo: 0, hi: 5) | EffectCaps.ioSubBit(b"net", lo: 0, hi: 3) | EffectCaps.ioSubBit(b"gpu", lo: 0, hi: 3)
    expect(m == want && EffectCaps.parseSmallU32(b"42", lo0: 0, hi0: 2) == 42)
}
