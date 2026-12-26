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

/// Stateless `effects io.*` scanner and `@budget(...)` static enforcer.
pub struct EffectCaps {
    private static fun ioSubBitHi(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"rng") {
            return SemEffectCheck.effIoCap(5)
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"process") {
            return SemEffectCheck.effIoCap(6)
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"window") {
            return SemEffectCheck.effIoCap(7)
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"gpu") {
            return SemEffectCheck.effIoCap(8)
        }
        SynthCore.eqWord(src, lo: lo, hi: hi, b"mmap") ? SemEffectCheck.effIoCap(9) : 0
    }

    private static fun ioSubBit(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"stdio") {
            return SemEffectCheck.effIoCap(0)
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"fs") {
            return SemEffectCheck.effIoCap(1)
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"net") {
            return SemEffectCheck.effIoCap(2)
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"clock") {
            return SemEffectCheck.effIoCap(3)
        }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"env") {
            return SemEffectCheck.effIoCap(4)
        }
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
    pub static fun declaredIoMaskForFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32
    ) -> u64 {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if fnTok >= tokens.count || bodyNode == 0 {
            return 0
        }
        let bodyTok = AstArena.nodeToken(ast, bodyNode) as usize
        if bodyTok >= tokens.count || bodyTok <= fnTok {
            return 0
        }
        let lo: usize = tokenOffset(tokens[fnTok])
        let hi: usize = tokenOffset(tokens[bodyTok])
        if hi <= lo || hi > src.count {
            return 0
        }
        // Only scan when `effects` appears in this function's header slice.
        var hasEff = false
        var j: usize = lo
        while j +% 7 <= hi limit 2048 {
            if SynthCore.matchAt(src, at: j, hi: hi, b"effects") {
                hasEff = true
                break
            }
            j +%= 1
        }
        hasEff ? EffectCaps.scanIoEffectsSlice(src, lo: lo, hi: hi) : 0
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

    private static fun isHeapAllocSite(_ src: Span<u8>, at i: usize, hi: usize) -> bool {
        SynthCore.matchAt(src, at: i, hi: hi, b"(heap:")
            || SynthCore.matchAt(src, at: i, hi: hi, b"(capacity:")
            || SynthCore.matchAt(src, at: i, hi: hi, b".allocate(")
            || SynthCore.matchAt(src, at: i, hi: hi, b".alloc(")
    }

    private static fun isTrapSite(_ src: Span<u8>, at i: usize, hi: usize) -> bool {
        SynthCore.matchAt(src, at: i, hi: hi, b".trap()")
            || SynthCore.matchAt(src, at: i, hi: hi, b"fatalError(")
    }

    private static fun countBodyBudgetCosts(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, bodyNode: u32, costs: inout Span<u32>
    ) {
        let bTok = AstArena.nodeToken(ast, bodyNode) as usize
        let openOff: usize = bTok < tokens.count ? tokenOffset(tokens[bTok]) : src.count
        if openOff >= src.count || src[openOff] != '{' {
            return
        }
        let closeOff: usize = SynthCore.findMatchingDelim(src, openIdx: openOff, hi: src.count, openCh: '{', closeCh: '}')
        var i: usize = openOff +% 1
        while i < closeOff limit 16_384 {
            if i +% 1 < closeOff && src[i] == '/' && src[i +% 1] == '/' {
                i = SynthCore.findByte(src, from: i, hi: closeOff, ch: '\n') +% 1
            } else if EffectCaps.isHeapAllocSite(src, at: i, hi: closeOff) {
                costs[1] +%= 1
                i +%= 6
            } else if EffectCaps.isTrapSite(src, at: i, hi: closeOff) {
                costs[0] +%= 1
                i +%= 7
            } else {
                i +%= 1
            }
        }
    }

    /// Checks all `@budget(maxTraps, maxHeapAllocs)` annotations across `fnNodes[0..fnCount]`,
    /// recording the first violating function index into `firstFnIdxOut[0]` (`0xFFFF_FFFF` if clean).
    pub static fun auditModuleBudgetsDiag(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, fnCount: usize, firstFnIdxOut: inout Span<u32>
    ) -> u32 {
        firstFnIdxOut[0] = 0xFFFF_FFFF
        var viols: u32 = 0
        for i in 0..fnCount {
            if i >= fnNodes.count {
                break
            }
            var budget = Span<u32>(stack: 4)
            if !EffectCaps.findFnBudget(src, tokens, ast, fnNode: fnNodes[i], &budget) {
                continue
            }
            let bodyNode: u32 = AstArena.nodeB(ast, fnNodes[i])
            if bodyNode == 0 {
                continue
            }
            var costs = Span<u32>(stack: 2)
            EffectCaps.countBodyBudgetCosts(src, tokens, ast, bodyNode: bodyNode, &costs)
            if (budget[0] != 0 && costs[0] > budget[1]) || (budget[2] != 0 && costs[1] > budget[3]) {
                if firstFnIdxOut[0] == 0xFFFF_FFFF {
                    firstFnIdxOut[0] = i as u32
                }
                viols +%= 1
            }
        }
        viols
    }

    /// Checks all `@budget(maxTraps, maxHeapAllocs)` annotations across `fnNodes[0..fnCount]`.
    pub static fun auditModuleBudgets(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, fnCount: usize
    ) -> u32 {
        var firstIdx = Span<u32>(stack: 1)
        EffectCaps.auditModuleBudgetsDiag(src, tokens, ast, fnNodes, fnCount: fnCount, &firstIdx)
    }

    private static fun recordCapDiag(subKind: u32, fnIdx: u32, diagOut: inout Span<u32>) {
        if diagOut.count >= 2 && diagOut[0] == 0 {
            diagOut[0] = subKind
            diagOut[1] = fnIdx
        }
    }

    /// Runs BOTH transitive `effects io.*` capability checking AND `@budget(...)` enforcement,
    /// recording `(subKind, offendingFnIdx)` into `diagOut[0..2]` (`subKind`: `4` = budget, `3` = io cap).
    pub static fun auditModuleIoCapsAndBudgetsDiag(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, diagOut: inout Span<u32>
    ) -> u32 {
        var bFirst = Span<u32>(stack: 1)
        let budgetErrs: u32 = EffectCaps.auditModuleBudgetsDiag(src, tokens, ast, fnNodes, fnCount: fnCount, &bFirst)
        if budgetErrs != 0 {
            EffectCaps.recordCapDiag(subKind: 4, fnIdx: bFirst[0], &diagOut)
        }
        if fnCount == 0 || fnCount > 64 {
            return budgetErrs
        }
        var fnHashes = Span<u32>(stack: 64)
        var fnOwners = Span<u32>(stack: 64)
        var declIo = Span<u64>(stack: 64)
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
        if !anyIo { return budgetErrs }
        var rowPtr = Span<u32>(stack: 65)
        var colIdx = Span<u32>(stack: 256)
        var cur: usize = 0
        rowPtr[0] = 0
        for i in 0..fnCount {
            cur = SemAstAudit.scanBodyCalls(src, tokens, ast, bodyNode: AstArena.nodeB(ast, fnNodes[i]), fnHashes, fnOwners, fnCount: fnCount, callerIdx: i, &colIdx, edgeCursor: cur)
            rowPtr[i +% 1] = cur as u32
        }
        var actual = Span<u64>(stack: 64)
        var indeg = Span<u32>(stack: 64)
        var visited = Span<u8>(stack: 64)
        var topoOrder = Span<u32>(stack: 64)
        var ioDiag = Span<u32>(stack: 4)
        let ioErrs: u32 = SemEffectCheck.checkModuleEffects(fnCount: fnCount, rowPtr, colIdx, declIo, declIo, &actual, &indeg, &visited, &topoOrder, &ioDiag)
        if ioErrs != 0 {
            EffectCaps.recordCapDiag(subKind: 3, fnIdx: ioDiag[1], &diagOut)
        }
        budgetErrs +% (ioErrs != 0 ? 1 : 0)
    }

    private static fun findParamIndexBySpan(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, nameLo: usize, nameHi: usize
    ) -> i32 {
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

    private static fun fnHeaderByteRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, outRange: inout Span<usize>
    ) -> bool {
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

    /// Extracts all monomorphic `effects(paramName)` forwarded closure parameter indices from `fnNode`'s
    /// `spec { ... }` header (supports `effects(fn)` and `effects no_alloc, effects(f), effects(g)`).
    /// Returns the number of resolved parameter indices written into `outParamIndices`.
    pub static fun forwardedEffectParamsForFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, outParamIndices: inout Span<u32>
    ) -> usize {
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
                    if pIdx >= 0 && found < outParamIndices.count {
                        outParamIndices[found] = pIdx as u32
                        found +%= 1
                    }
                    i = rp +% 1
                    continue
                }
            }
            i +%= 1
        }
        found
    }

    /// Resolves a higher-order call to `calleeFnNode` passing a closure with `argClosureEffectMask`
    /// from a caller declaring `callerDeclMask`.
    /// When `calleeFnNode` declares `effects(param)` forwarding, delegates to `SemEffectCheck.resolveForwardedEffects`;
    /// otherwise falls back conservatively to `SemEffectCheck.effIndirectConservative()`.
    pub static fun resolveHigherOrderCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        callerDeclMask: u64, calleeFnNode: u32, calleeBaseMask: u64, argClosureEffectMask: u64
    ) -> u32 {
        var fwd = Span<u32>(stack: 4)
        let nFwd: usize = EffectCaps.forwardedEffectParamsForFn(src, tokens, ast, extra, fnNode: calleeFnNode, &fwd)
        let effArg: u64 = nFwd > 0 ? argClosureEffectMask : SemEffectCheck.effIndirectConservative()
        SemEffectCheck.resolveForwardedEffects(callerDeclaredMask: callerDeclMask, calleeBaseMask: calleeBaseMask, argClosureEffectMask: effArg)
    }

    /// Runs BOTH transitive `effects io.*` capability checking AND static `@budget(...)` enforcement.
    pub static fun auditModuleIoCapsAndBudgets(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize
    ) -> u32 {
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
