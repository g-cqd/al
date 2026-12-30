/// Acyclic Kahn-SCC Lemma Dependency DAG Verifier & `decreases` Termination Checker (`proven mod`, R2 / t656 / VRF-T11).
///
/// Certifies that all `lemma` declarations (within a module or across multiple modules) form a
/// well-founded, acyclic DAG via `no_recursion`, C11-seed-safe Kahn topological sort, and proves
/// well-founded `decreases <var>` strict descent on recursive self-calls.
proven mod compiler.verify.lemma_dag

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.graph.scc
use compiler.lexer.lexer
use compiler.parser.cursor

/// Zero-allocation, iterative Kahn-SCC acyclicity & `decreases` termination checker.
pub struct LemmaDag {
    private static fun hasLemmaPrefix(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        let off: usize = tokenOffset(tok)
        tokenLength(tok) >= 5 && off +% 5 <= src.count && src[off] == 'l' && src[off +% 1] == 'e'
            && src[off +% 2] == 'm' && src[off +% 3] == 'm' && src[off +% 4] == 'a'
    }
    private static fun hasLemmaAttrBefore(_ src: Span<u8>, _ tokens: Span<u64>, fnTok: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let end = fnTok as usize
        let start: usize = end > 12 ? (end -% 12) : 0
        var i: usize = end
        while i > start limit 12 {
            i -%= 1
            if i < tokens.count && tokenKind(tokens[i]) == 32 && i +% 1 < tokens.count
                && AstArena.tokenMatches(src, tokens[i +% 1], b"lemma") { return true }
        }
        false
    }
    /// Returns `true` iff `fnNode` is a `lemma` declaration (`lemma*` name or `@lemma` attribute).
    pub static fun isLemmaFun(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if fnNode == 0 || AstArena.nodeKind(ast, fnNode) != AstKind.funDeclaration { return false }
        let ft: u32 = AstArena.nodeToken(ast, fnNode)
        (ft as usize) < tokens.count && (LemmaDag.hasLemmaPrefix(src, tokens[ft as usize]) || LemmaDag.hasLemmaAttrBefore(src, tokens, fnTok: ft))
    }
    /// Maximum `lemma` declarations verified per module/group (`512`); overflow fails closed (`> 0`).
    pub static fun maxLemmaNodes() -> usize spec { effects no_alloc, no_recursion; ensures result == 512 } { 512 }
    /// Runs zero-alloc Kahn topological sort on CSR graph `(rowPtr, colIdx)` of size `nodeCount <= 512`.
    pub static fun checkGraphAcyclic(_ rowPtr: Span<u32>, _ colIdx: Span<u32>, nodeCount: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if nodeCount == 0 { return 0 }
        if nodeCount > 512 || rowPtr.count <= nodeCount {
            return nodeCount <= 0xFFFF_FFFF ? (nodeCount as u32) : 0xFFFF_FFFF
        }
        var indeg = Span<u32>(stack: 512)
        var visited = Span<u8>(stack: 512)
        var order = Span<u32>(stack: 512)
        let written: usize = SelfHostGraph.kahnTopoSort(nodeCount2: nodeCount, rowPtr, colIdx, &indeg, &visited, &order)
        SelfHostGraph.isDag(visited: written, nodeCount2: nodeCount) ? 0 : ((nodeCount -% written) as u32)
    }
    private static fun collectStructLemmas(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, fnNodes: inout Span<u32>, fnHashes: inout Span<u64>, count: usize, overflow: inout Span<u32>
    ) -> usize spec { effects no_alloc, no_recursion; requires overflow.count >= 1 } {
        var n: usize = count
        let mOff = AstArena.nodeA(ast, structNode) as usize
        for j in 0..(AstArena.nodeB(ast, structNode) as usize) {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if LemmaDag.isLemmaFun(src, tokens, ast, fnNode: m) {
                if n >= 512 || n >= fnNodes.count || n >= fnHashes.count { overflow[0] = 1
                    break }
                fnNodes[n] = m
                fnHashes[n] = AstArena.tokenHash(src, tokens[AstArena.nodeToken(ast, m) as usize])
                n +%= 1
            }
        }
        n
    }
    private static fun collectModuleLemmas(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, fnNodes: inout Span<u32>, fnHashes: inout Span<u64>, overflow: inout Span<u32>
    ) -> usize spec { effects no_alloc, no_recursion; requires overflow.count >= 1 } {
        if moduleRoot == 0 { return 0 }
        var n: usize = 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        for i in 0..(AstArena.nodeB(ast, moduleRoot) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration && LemmaDag.isLemmaFun(src, tokens, ast, fnNode: d) {
                if n >= 512 || n >= fnNodes.count || n >= fnHashes.count { overflow[0] = 1
                    break }
                fnNodes[n] = d
                fnHashes[n] = AstArena.tokenHash(src, tokens[AstArena.nodeToken(ast, d) as usize])
                n +%= 1
            } else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration {
                n = LemmaDag.collectStructLemmas(src, tokens, ast, extra, structNode: d, &fnNodes, &fnHashes, count: n, &overflow)
                if overflow[0] != 0 { break }
            }
        }
        n
    }
    private static fun findLemmaByHash(_ fnHashes: Span<u64>, n: usize, h: u64) -> usize spec { effects no_alloc, no_recursion } {
        for i in 0..n { if fnHashes[i] == h { return i } }
        0xFFFF_FFFF
    }
    private static fun pushWork(work: inout Span<u32>, sp: inout Span<usize>, node: u32, overflow: inout Span<u32>) spec { effects no_alloc, no_recursion; requires sp.count >= 1 && overflow.count >= 1 } {
        if node == 0 { return }
        if sp[0] >= work.count { overflow[0] = 1
            return }
        work[sp[0]] = node
        sp[0] +%= 1
    }
    private static fun pushExtraSlice(_ extra: Span<u32>, off: usize, cnt: usize, work: inout Span<u32>, sp: inout Span<usize>, overflow: inout Span<u32>) spec { effects no_alloc, no_recursion; requires sp.count >= 1 && overflow.count >= 1 } {
        for i in 0..cnt { if off +% i < extra.count { LemmaDag.pushWork(&work, &sp, node: extra[off +% i], &overflow) } }
    }
    private static fun recordLemmaEdge(
        calleeTok: u32, _ src: Span<u8>, _ tokens: Span<u64>, _ fnHashes: Span<u64>, n: usize,
        seen: inout Span<u64>, colIdx: inout Span<u32>, edgePos: inout Span<usize>, overflow: inout Span<u32>
    ) spec { effects no_alloc, no_recursion; requires edgePos.count >= 1 && overflow.count >= 1 } {
        if (calleeTok as usize) >= tokens.count { return }
        let target: usize = LemmaDag.findLemmaByHash(fnHashes, n: n, h: AstArena.tokenHash(src, tokens[calleeTok as usize]))
        if target >= n || target >= 512 { return }
        let word: usize = target >> 6
        let bit: u64 = (1 as u64) << ((target & 63) as u64)
        if word >= seen.count { overflow[0] = 1
            return }
        if (seen[word] & bit) != 0 { return }
        if edgePos[0] >= colIdx.count { overflow[0] = 1
            return }
        seen[word] = seen[word] | bit
        colIdx[edgePos[0]] = target as u32
        edgePos[0] +%= 1
    }
    private static fun enqueueNodeChildren(_ ast: Span<u32>, _ extra: Span<u32>, cur: u32, work: inout Span<u32>, sp: inout Span<usize>, overflow: inout Span<u32>) spec { effects no_alloc, no_recursion; requires sp.count >= 1 && overflow.count >= 1 } {
        let a: u32 = AstArena.nodeA(ast, cur)
        let b: u32 = AstArena.nodeB(ast, cur)
        switch AstArena.nodeKind(ast, cur) {
            case 10, 60 { LemmaDag.pushExtraSlice(extra, off: a as usize, cnt: b as usize, &work, &sp, &overflow) }
            case 14, 37 { LemmaDag.pushWork(&work, &sp, node: a, &overflow)
                LemmaDag.pushExtraSlice(extra, off: b as usize, cnt: 2, &work, &sp, &overflow) }
            case 15, 38 { LemmaDag.pushWork(&work, &sp, node: a, &overflow)
                LemmaDag.pushExtraSlice(extra, off: b as usize, cnt: AstArena.nodeAux(ast, cur) as usize, &work, &sp, &overflow) }
            case 11, 12, 17, 47 { LemmaDag.pushWork(&work, &sp, node: b, &overflow) }
            case 19, 22, 23, 24, 35, 41, 43, 44, 61 { LemmaDag.pushWork(&work, &sp, node: a, &overflow) }
            case 13, 16, 18, 25, 36, 39 { LemmaDag.pushWork(&work, &sp, node: a, &overflow)
                LemmaDag.pushWork(&work, &sp, node: b, &overflow) }
            default { }
        }
    }
    private static fun scanLemmaEdges(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, _ fnHashes: Span<u64>, n: usize,
        colIdx: inout Span<u32>, edgePos: inout Span<usize>, overflow: inout Span<u32>
    ) spec { effects no_alloc, no_recursion; requires edgePos.count >= 1 && overflow.count >= 1 } {
        var work = Span<u32>(stack: 512)
        var sp = Span<usize>(stack: 1)
        var seen = Span<u64>(stack: 8)
        sp[0] = 0
        for z in 0..8 { seen[z] = 0 }
        LemmaDag.pushWork(&work, &sp, node: AstArena.nodeB(ast, fnNode), &overflow)
        let metaOff = AstArena.nodeA(ast, fnNode) as usize
        if metaOff +% 3 < extra.count && extra[metaOff +% 3] != 0 { LemmaDag.pushWork(&work, &sp, node: extra[metaOff +% 3], &overflow) }
        for _ in 0..2048 {
            if sp[0] == 0 { break }
            sp[0] -%= 1
            let cur: u32 = work[sp[0]]
            if cur == 0 { continue }
            if AstArena.nodeKind(ast, cur) == AstKind.call {
                let callee: u32 = AstArena.nodeA(ast, cur)
                if callee != 0 && (AstArena.nodeKind(ast, callee) == AstKind.ident || AstArena.nodeKind(ast, callee) == AstKind.member) {
                    LemmaDag.recordLemmaEdge(calleeTok: AstArena.nodeToken(ast, callee), src, tokens, fnHashes, n: n, &seen, &colIdx, &edgePos, &overflow)
                }
            }
            LemmaDag.enqueueNodeChildren(ast, extra, cur: cur, &work, &sp, &overflow)
        }
        if sp[0] != 0 { overflow[0] = 1 }
    }
    /// Certifies that all `lemma` declarations in `moduleRoot` form an acyclic DAG (`0` = valid DAG, `> 0` = cyclic or overflow).
    pub static fun checkModuleAcyclic(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32
    ) -> u32 spec { effects no_alloc, no_recursion } {
        var fnNodes = Span<u32>(stack: 512)
        var fnHashes = Span<u64>(stack: 512)
        var overflow = Span<u32>(stack: 1)
        overflow[0] = 0
        let n: usize = LemmaDag.collectModuleLemmas(src, tokens, ast, extra, moduleRoot: moduleRoot, &fnNodes, &fnHashes, &overflow)
        if overflow[0] != 0 { return (n +% 1) as u32 }
        if n == 0 { return 0 }
        var rowPtr = Span<u32>(stack: 513)
        var colIdx = Span<u32>(stack: 2048)
        var edgePos = Span<usize>(stack: 1)
        edgePos[0] = 0
        for u in 0..n {
            rowPtr[u] = edgePos[0] as u32
            LemmaDag.scanLemmaEdges(src, tokens, ast, extra, fnNode: fnNodes[u], fnHashes, n: n, &colIdx, &edgePos, &overflow)
            if overflow[0] != 0 { return n as u32 }
        }
        rowPtr[n] = edgePos[0] as u32
        LemmaDag.checkGraphAcyclic(rowPtr, colIdx, nodeCount: n)
    }
    private static fun parseSmallModule(_ src: Span<u8>, toks: inout Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, tnBox: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires tnBox.count >= 1 } {
        var sc = Span<u8>(stack: 16)
        var st = Span<u32>(stack: 8)
        let tn: usize = lexTokenize(src, &toks, &sc)
        tnBox[0] = tn
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        (root != 0 && st[3] == 0) ? root : 0
    }
    private static fun collectAllModuleHashes(
        _ srcs: Span<u8>, _ srcOffs: Span<usize>, _ srcLens: Span<usize>, moduleCount: usize,
        toks: inout Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, allHashes: inout Span<u64>, totalOut: inout Span<usize>
    ) -> u32 spec { effects no_alloc, no_recursion; requires totalOut.count >= 1 } {
        var tnBox = Span<usize>(stack: 1)
        var modNodes = Span<u32>(stack: 512)
        var modHashes = Span<u64>(stack: 512)
        var overflow = Span<u32>(stack: 1)
        overflow[0] = 0
        var totalN: usize = 0
        for m in 0..moduleCount {
            if srcOffs[m] +% srcLens[m] > srcs.count { return 1 }
            let mSrc: Span<u8> = srcs[srcOffs[m]..(srcOffs[m] +% srcLens[m])]
            let root: u32 = LemmaDag.parseSmallModule(mSrc, &toks, &ast, &extra, &tnBox)
            if root == 0 { return 1 }
            let mn: usize = LemmaDag.collectModuleLemmas(mSrc, toks[0..tnBox[0]], ast, extra, moduleRoot: root, &modNodes, &modHashes, &overflow)
            if overflow[0] != 0 || totalN +% mn > 512 { return (totalN +% mn +% 1) as u32 }
            for i in 0..mn { allHashes[totalN +% i] = modHashes[i] }
            totalN +%= mn
        }
        totalOut[0] = totalN
        0
    }
    private static fun buildCrossModuleEdges(
        _ srcs: Span<u8>, _ srcOffs: Span<usize>, _ srcLens: Span<usize>, moduleCount: usize,
        toks: inout Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, _ allHashes: Span<u64>, rowPtr: inout Span<u32>, colIdx: inout Span<u32>
    ) -> u32 spec { effects no_alloc, no_recursion } {
        var tnBox = Span<usize>(stack: 1)
        var modNodes = Span<u32>(stack: 512)
        var modHashes = Span<u64>(stack: 512)
        var overflow = Span<u32>(stack: 1)
        var edgePos = Span<usize>(stack: 1)
        overflow[0] = 0
        edgePos[0] = 0
        let totalN = rowPtr[512] as usize
        var curU: usize = 0
        for m in 0..moduleCount {
            let mSrc: Span<u8> = srcs[srcOffs[m]..(srcOffs[m] +% srcLens[m])]
            let root: u32 = LemmaDag.parseSmallModule(mSrc, &toks, &ast, &extra, &tnBox)
            if root == 0 { return 1 }
            let mn: usize = LemmaDag.collectModuleLemmas(mSrc, toks[0..tnBox[0]], ast, extra, moduleRoot: root, &modNodes, &modHashes, &overflow)
            for i in 0..mn {
                rowPtr[curU] = edgePos[0] as u32
                LemmaDag.scanLemmaEdges(mSrc, toks[0..tnBox[0]], ast, extra, fnNode: modNodes[i], allHashes, n: totalN, &colIdx, &edgePos, &overflow)
                if overflow[0] != 0 { return totalN as u32 }
                curU +%= 1
            }
        }
        rowPtr[totalN] = edgePos[0] as u32
        0
    }
    /// Cross-module lemma acyclicity check (`VRF-T11`): rejects any cross-module cycle or `> 512` overflow.
    pub static fun checkMultiModuleAcyclic(
        _ srcs: Span<u8>, _ srcOffs: Span<usize>, _ srcLens: Span<usize>, moduleCount: usize
    ) -> u32 spec { effects no_recursion } {
        if moduleCount == 0 { return 0 }
        if moduleCount > srcOffs.count || moduleCount > srcLens.count || moduleCount > 64 { return 1 }
        var toks = Span<u64>.allocate(count: 8192)
        var ast = Span<u32>.allocate(count: 32_768)
        var extra = Span<u32>.allocate(count: 16_384)
        defer {
            toks.deallocate()
            ast.deallocate()
            extra.deallocate()
        }
        var allHashes = Span<u64>(stack: 512)
        var totalBox = Span<usize>(stack: 1)
        totalBox[0] = 0
        let cErr: u32 = LemmaDag.collectAllModuleHashes(srcs, srcOffs, srcLens, moduleCount: moduleCount, &toks, &ast, &extra, &allHashes, &totalBox)
        if cErr != 0 { return cErr }
        let totalN: usize = totalBox[0]
        if totalN == 0 { return 0 }
        var rowPtr = Span<u32>(stack: 513)
        var colIdx = Span<u32>(stack: 2048)
        rowPtr[512] = totalN as u32
        let eErr: u32 = LemmaDag.buildCrossModuleEdges(srcs, srcOffs, srcLens, moduleCount: moduleCount, &toks, &ast, &extra, allHashes, &rowPtr, &colIdx)
        eErr != 0 ? eErr : LemmaDag.checkGraphAcyclic(rowPtr, colIdx, nodeCount: totalN)
    }
    private static fun parseSmallUint(_ src: Span<u8>, _ tok: u64) -> i64 spec { effects no_alloc, no_recursion } {
        if tokenKind(tok) != 26 || tokenLength(tok) == 0 || tokenOffset(tok) +% tokenLength(tok) > src.count { return -1 }
        var acc: i64 = 0
        for i in 0..tokenLength(tok) {
            let ch: u8 = src[tokenOffset(tok) +% i]
            if ch == '_' { continue }
            if ch < '0' || ch > '9' || acc > 1_000_000_000 { return -1 }
            acc = acc *% 10 +% ((ch -% '0') as i64)
        }
        acc
    }
    private static fun matchVarOpLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, expr: u32, varH: u64, out: inout Span<i64>) -> bool
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        if expr == 0 || AstArena.nodeKind(ast, expr) != AstKind.binary { return false }
        let lhs: u32 = AstArena.nodeA(ast, expr)
        let rhs: u32 = AstArena.nodeB(ast, expr)
        if AstArena.nodeKind(ast, lhs) != AstKind.ident || AstArena.nodeKind(ast, rhs) != AstKind.intLiteral { return false }
        let lt = AstArena.nodeToken(ast, lhs) as usize
        let rt = AstArena.nodeToken(ast, rhs) as usize
        if lt >= tokens.count || rt >= tokens.count || AstArena.tokenHash(src, tokens[lt]) != varH { return false }
        let c: i64 = LemmaDag.parseSmallUint(src, tokens[rt])
        if c < 0 { return false }
        out[0] = AstArena.nodeAux(ast, expr) as i64
        out[1] = c
        true
    }
    private static fun findDecreasesVarHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32) -> u64 spec { effects no_alloc, no_recursion } {
        let body: u32 = AstArena.nodeB(ast, fnNode)
        let end: usize = (body != 0 && (AstArena.nodeToken(ast, body) as usize) < tokens.count) ? (AstArena.nodeToken(ast, body) as usize) : tokens.count
        var i = AstArena.nodeToken(ast, fnNode) as usize
        while i +% 1 < end limit 512 {
            if AstArena.tokenMatches(src, tokens[i], b"decreases") && tokenKind(tokens[i +% 1]) == 25 { return AstArena.tokenHash(src, tokens[i +% 1]) }
            i +%= 1
        }
        0
    }
    private static fun findParamIndexByHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, varH: u64) -> usize spec { effects no_alloc, no_recursion } {
        let metaOff = AstArena.nodeA(ast, fnNode) as usize
        if metaOff +% 1 >= extra.count { return 0xFFFF_FFFF }
        let pOff = extra[metaOff] as usize
        for i in 0..(extra[metaOff +% 1] as usize) {
            if pOff +% i >= extra.count { break }
            let pt = AstArena.nodeToken(ast, extra[pOff +% i]) as usize
            if pt < tokens.count && AstArena.tokenHash(src, tokens[pt]) == varH { return i }
        }
        0xFFFF_FFFF
    }
    private static fun isPosCondFor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cond: u32, varH: u64, wantPos: bool) -> bool spec { effects no_alloc, no_recursion } {
        var pair = Span<i64>(stack: 2)
        if !LemmaDag.matchVarOpLit(src, tokens, ast, expr: cond, varH: varH, &pair) { return false }
        let op: i64 = pair[0]
        let c: i64 = pair[1]
        wantPos ? ((op == 46 && c >= 0) || (op == 51 && c >= 1)) : ((op == 50 && c >= 0) || (op == 48 && c == 0) || (op == 45 && c >= 1))
    }
    private static fun blockAlwaysReturns(_ ast: Span<u32>, _ extra: Span<u32>, blk: u32) -> bool spec { effects no_alloc, no_recursion } {
        if blk == 0 { return false }
        if AstArena.nodeKind(ast, blk) == AstKind.returnStatement { return true }
        if AstArena.nodeKind(ast, blk) != AstKind.block { return false }
        let off = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) { if off +% i < extra.count && AstArena.nodeKind(ast, extra[off +% i]) == AstKind.returnStatement { return true } }
        false
    }
    private static fun isStrictlyDecreasingArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, argNode: u32, varH: u64) -> bool spec { effects no_alloc, no_recursion } {
        var pair = Span<i64>(stack: 2)
        let expr: u32 = AstArena.nodeKind(ast, argNode) == AstKind.callArgument ? AstArena.nodeA(ast, argNode) : argNode
        LemmaDag.matchVarOpLit(src, tokens, ast, expr: expr, varH: varH, &pair) && (((pair[0] == 53 || pair[0] == 58 || pair[0] == 91) && pair[1] >= 1) || (pair[0] == 55 && pair[1] >= 2))
    }
    private static fun pushDec(work: inout Span<u32>, sp: inout Span<usize>, node: u32, g: u32, errs: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires sp.count >= 1 && errs.count >= 1 } {
        if node == 0 { return }
        if sp[0] +% 2 > work.count { errs[0] +%= 1
            return }
        work[sp[0]] = node
        work[sp[0] +% 1] = g
        sp[0] +%= 2
    }
    private static fun stepDecCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        cur: u32, g: u32, _ decMeta: Span<u64>, work: inout Span<u32>, sp: inout Span<usize>
    ) -> u32 spec { effects no_alloc, no_recursion; requires decMeta.count >= 3 && sp.count >= 1 } {
        var errs = Span<u32>(stack: 1)
        errs[0] = 0
        let a: u32 = AstArena.nodeA(ast, cur)
        let b = AstArena.nodeB(ast, cur) as usize
        let aCnt = AstArena.nodeAux(ast, cur) as usize
        let pIdx = decMeta[2] as usize
        let ct = a != 0 ? (AstArena.nodeToken(ast, a) as usize) : tokens.count
        if a != 0 && AstArena.nodeKind(ast, a) == AstKind.ident && ct < tokens.count && AstArena.tokenHash(src, tokens[ct]) == decMeta[0] {
            if g == 0 || pIdx >= aCnt || b +% pIdx >= extra.count || !LemmaDag.isStrictlyDecreasingArg(src, tokens, ast, argNode: extra[b +% pIdx], varH: decMeta[1]) { errs[0] +%= 1 }
        }
        for j in 0..aCnt { if b +% j < extra.count { LemmaDag.pushDec(&work, &sp, node: extra[b +% j], g: g, &errs) } }
        errs[0]
    }
    private static fun stepDecSimple(k: u32, a: u32, b: u32, g: u32, work: inout Span<u32>, sp: inout Span<usize>, errs: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires sp.count >= 1 && errs.count >= 1 } {
        switch k {
            case 11, 12, 17, 47 { LemmaDag.pushDec(&work, &sp, node: b, g: g, &errs) }
            case 19, 22, 23, 24, 35, 41, 43, 44 { LemmaDag.pushDec(&work, &sp, node: a, g: g, &errs) }
            case 13, 16, 18, 25, 36, 39 {
                LemmaDag.pushDec(&work, &sp, node: a, g: g, &errs)
                LemmaDag.pushDec(&work, &sp, node: b, g: g, &errs)
            }
            default { }
        }
    }
    private static fun stepDecBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        cur: u32, g: u32, varH: u64, work: inout Span<u32>, sp: inout Span<usize>
    ) -> u32 spec { effects no_alloc, no_recursion; requires sp.count >= 1 } {
        var errs = Span<u32>(stack: 1)
        errs[0] = 0
        var bg: u32 = g
        let a = AstArena.nodeA(ast, cur) as usize
        for i in 0..(AstArena.nodeB(ast, cur) as usize) {
            if a +% i >= extra.count { break }
            let stN: u32 = extra[a +% i]
            LemmaDag.pushDec(&work, &sp, node: stN, g: bg, &errs)
            if AstArena.nodeKind(ast, stN) == AstKind.ifStatement && (AstArena.nodeB(ast, stN) as usize) < extra.count
                && LemmaDag.isPosCondFor(src, tokens, ast, cond: AstArena.nodeA(ast, stN), varH: varH, wantPos: false)
                && LemmaDag.blockAlwaysReturns(ast, extra, blk: extra[AstArena.nodeB(ast, stN) as usize]) { bg = 1 }
        }
        errs[0]
    }
    private static fun stepDecNode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        cur: u32, g: u32, _ decMeta: Span<u64>, work: inout Span<u32>, sp: inout Span<usize>
    ) -> u32 spec { effects no_alloc, no_recursion; requires decMeta.count >= 3 && sp.count >= 1 } {
        let k: u32 = AstArena.nodeKind(ast, cur)
        if k == AstKind.call { return LemmaDag.stepDecCall(src, tokens, ast, extra, cur: cur, g: g, decMeta, &work, &sp) }
        if k == AstKind.block { return LemmaDag.stepDecBlock(src, tokens, ast, extra, cur: cur, g: g, varH: decMeta[1], &work, &sp) }
        var errs = Span<u32>(stack: 1)
        errs[0] = 0
        let a: u32 = AstArena.nodeA(ast, cur)
        let b: u32 = AstArena.nodeB(ast, cur)
        if k == AstKind.ifStatement || k == AstKind.ternary {
            let pOff = b as usize
            LemmaDag.pushDec(&work, &sp, node: a, g: g, &errs)
            let tG: u32 = (g != 0 || LemmaDag.isPosCondFor(src, tokens, ast, cond: a, varH: decMeta[1], wantPos: true)) ? 1 : 0
            let eG: u32 = (g != 0 || LemmaDag.isPosCondFor(src, tokens, ast, cond: a, varH: decMeta[1], wantPos: false)) ? 1 : 0
            if pOff < extra.count { LemmaDag.pushDec(&work, &sp, node: extra[pOff], g: tG, &errs) }
            if pOff +% 1 < extra.count { LemmaDag.pushDec(&work, &sp, node: extra[pOff +% 1], g: eG, &errs) }
        } else { LemmaDag.stepDecSimple(k: k, a: a, b: b, g: g, &work, &sp, &errs) }
        errs[0]
    }
    private static fun checkFunDecreases(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let varH: u64 = LemmaDag.findDecreasesVarHash(src, tokens, ast, fnNode: fnNode)
        if varH == 0 { return 0 }
        let pIdx: usize = LemmaDag.findParamIndexByHash(src, tokens, ast, extra, fnNode: fnNode, varH: varH)
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        if pIdx == 0xFFFF_FFFF || fnTok >= tokens.count { return 1 }
        var decMeta = Span<u64>(stack: 3)
        decMeta[0] = AstArena.tokenHash(src, tokens[fnTok])
        decMeta[1] = varH
        decMeta[2] = pIdx as u64
        var work = Span<u32>(stack: 512)
        var sp = Span<usize>(stack: 1)
        var errs = Span<u32>(stack: 1)
        sp[0] = 0
        errs[0] = 0
        LemmaDag.pushDec(&work, &sp, node: AstArena.nodeB(ast, fnNode), g: 0, &errs)
        for _ in 0..1024 {
            if sp[0] < 2 { break }
            sp[0] -%= 2
            errs[0] +%= LemmaDag.stepDecNode(src, tokens, ast, extra, cur: work[sp[0]], g: work[sp[0] +% 1], decMeta, &work, &sp)
        }
        sp[0] != 0 ? (errs[0] +% 1) : errs[0]
    }
    /// Verifies well-founded `decreases <var>` termination on every annotated recursive function in `moduleRoot` (`0` = valid).
    pub static fun checkDecreasesTermination(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if moduleRoot == 0 { return 0 }
        var errs: u32 = 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        for i in 0..(AstArena.nodeB(ast, moduleRoot) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration { errs +%= LemmaDag.checkFunDecreases(src, tokens, ast, extra, fnNode: d) }
            else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration {
                let mOff = AstArena.nodeA(ast, d) as usize
                for j in 0..(AstArena.nodeB(ast, d) as usize) {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration { errs +%= LemmaDag.checkFunDecreases(src, tokens, ast, extra, fnNode: extra[mOff +% j]) }
                }
            }
        }
        errs
    }
}

test "LemmaDag accepts acyclic lemma DAGs and rejects direct & mutual lemma cycles (R2)" {
    var rpOk: Span<u32> = [0, 2, 3, 4, 4]
    var ciOk: Span<u32> = [1, 2, 3, 3]
    var rpCyc: Span<u32> = [0, 1, 2]
    var ciCyc: Span<u32> = [1, 0]
    expect(LemmaDag.checkGraphAcyclic(rpOk, ciOk, nodeCount: 4) == 0 && LemmaDag.checkGraphAcyclic(rpCyc, ciCyc, nodeCount: 2) == 2)
    let okSrc: Span<u8> = b"proven mod m\npub fun lemmaBase(_ x: i64) -> i64 { x }\npub fun lemmaMid(_ x: i64) -> i64 { lemmaBase(x) }\npub fun lemmaTop(_ x: i64) -> i64 { lemmaMid(x) }\n"
    let cycSrc: Span<u8> = b"proven mod m\npub fun lemmaL1(_ x: i64) -> i64 { lemmaL2(x) }\npub fun lemmaL2(_ x: i64) -> i64 { lemmaL1(x) }\n"
    let selfSrc: Span<u8> = b"proven mod m\npub fun lemmaSelf(_ x: i64) -> i64 { lemmaSelf(x) }\n"
    var toks = Span<u64>.allocate(count: 1024)
    var ast = Span<u32>.allocate(count: 4096)
    var extra = Span<u32>.allocate(count: 2048)
    defer {
        toks.deallocate()
        ast.deallocate()
        extra.deallocate()
    }
    var tn = Span<usize>(stack: 1)
    let r1: u32 = LemmaDag.parseSmallModule(okSrc, &toks, &ast, &extra, &tn)
    expect(LemmaDag.checkModuleAcyclic(okSrc, toks[0..tn[0]], ast, extra, moduleRoot: r1) == 0)
    let r2: u32 = LemmaDag.parseSmallModule(cycSrc, &toks, &ast, &extra, &tn)
    expect(LemmaDag.checkModuleAcyclic(cycSrc, toks[0..tn[0]], ast, extra, moduleRoot: r2) == 2)
    let r3: u32 = LemmaDag.parseSmallModule(selfSrc, &toks, &ast, &extra, &tn)
    expect(LemmaDag.checkModuleAcyclic(selfSrc, toks[0..tn[0]], ast, extra, moduleRoot: r3) == 1)
}
