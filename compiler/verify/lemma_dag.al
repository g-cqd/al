/// Acyclic Kahn-SCC Lemma Dependency DAG Verifier (`proven mod`, R2 / t656).
///
/// Certifies that all `lemma` declarations in a module form a well-founded, acyclic
/// directed graph (DAG): rejects direct self-cycles (`L1 -> L1`), mutual cycles
/// (`L1 -> L2 -> L1`), and arbitrary n-cycles via `no_alloc`, `no_recursion`,
/// C11-seed-safe Kahn topological sort (`SelfHostGraph.kahnTopoSort`).
proven mod compiler.verify.lemma_dag

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.graph.scc
use compiler.lexer.lexer
use compiler.parser.cursor

/// Zero-allocation, iterative Kahn-SCC acyclicity checker for `lemma` declarations.
pub struct LemmaDag {
    /// Returns `true` iff `tok` starts with the 5-byte prefix `lemma` (e.g. `lemmaAddComm`, `lemma_1`).
    private static fun hasLemmaPrefix(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        len >= 5 && off +% 5 <= src.count
            && src[off] == 'l' && src[off +% 1] == 'e' && src[off +% 2] == 'm'
            && src[off +% 3] == 'm' && src[off +% 4] == 'a'
    }

    /// Returns `true` iff the token stream right before `fnTok` contains an `@lemma` attribute.
    private static fun hasLemmaAttrBefore(_ src: Span<u8>, _ tokens: Span<u64>, fnTok: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let end = fnTok as usize
        let start: usize = end > 12 ? (end -% 12) : 0
        var i: usize = end
        while i > start limit 12 {
            i -%= 1
            if i < tokens.count && tokenKind(tokens[i]) == 32 && i +% 1 < tokens.count {
                if AstArena.tokenMatches(src, tokens[i +% 1], b"lemma") { return true }
            }
        }
        false
    }

    /// Returns `true` iff `fnNode` is a `lemma` declaration (`lemma*` name or `@lemma` attribute).
    pub static fun isLemmaFun(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if fnNode == 0 || AstArena.nodeKind(ast, fnNode) != AstKind.funDeclaration { return false }
        let ft: u32 = AstArena.nodeToken(ast, fnNode)
        if (ft as usize) >= tokens.count { return false }
        LemmaDag.hasLemmaPrefix(src, tokens[ft as usize]) || LemmaDag.hasLemmaAttrBefore(src, tokens, fnTok: ft)
    }

    /// Maximum `lemma` declarations verified per module (`512`); any overflow fails closed (`> 0`).
    pub static fun maxLemmaNodes() -> usize spec { effects no_alloc, no_recursion; ensures result == 512 } { 512 }

    /// Runs zero-alloc Kahn topological sort on CSR graph `(rowPtr, colIdx)` of size `nodeCount <= 512`.
    /// Fail-closed (`VRF-T04`): returns `0` ONLY when `nodeCount == 0` or proven acyclic DAG;
    /// returns `nodeCount as u32` (never `0`!) if `nodeCount > 512` or `rowPtr` is undersized.
    pub static fun checkGraphAcyclic(_ rowPtr: Span<u32>, _ colIdx: Span<u32>, nodeCount: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if nodeCount == 0 { return 0 }
        if nodeCount > 512 || rowPtr.count <= nodeCount {
            return nodeCount <= 0xFFFF_FFFF ? (nodeCount as u32) : 0xFFFF_FFFF
        }
        var indeg = Span<u32>(stack: 512)
        var visited = Span<u8>(stack: 512)
        var order = Span<u32>(stack: 512)
        let written: usize = SelfHostGraph.kahnTopoSort(
            nodeCount2: nodeCount, rowPtr, colIdx, &indeg, &visited, &order
        )
        SelfHostGraph.isDag(visited: written, nodeCount2: nodeCount) ? 0 : ((nodeCount -% written) as u32)
    }

    private static fun collectStructLemmas(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, fnNodes: inout Span<u32>, fnHashes: inout Span<u64>, count: usize, overflow: inout Span<u32>
    ) -> usize spec { effects no_alloc, no_recursion; requires overflow.count >= 1 } {
        var n: usize = count
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if LemmaDag.isLemmaFun(src, tokens, ast, fnNode: m) {
                if n >= 512 || n >= fnNodes.count || n >= fnHashes.count {
                    overflow[0] = 1
                    break
                }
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
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration && LemmaDag.isLemmaFun(src, tokens, ast, fnNode: d) {
                if n >= 512 || n >= fnNodes.count || n >= fnHashes.count {
                    overflow[0] = 1
                    break
                }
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

    private static fun findLemmaByHash(_ fnHashes: Span<u64>, n: usize, h: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        for i in 0..n {
            if fnHashes[i] == h { return i }
        }
        0xFFFF_FFFF
    }

    private static fun pushWork(work: inout Span<u32>, sp: inout Span<usize>, node: u32, overflow: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires sp.count >= 1 && overflow.count >= 1 } {
        if node == 0 { return }
        if sp[0] >= work.count {
            overflow[0] = 1
            return
        }
        work[sp[0]] = node
        sp[0] +%= 1
    }

    private static fun pushExtraSlice(_ extra: Span<u32>, off: usize, cnt: usize, work: inout Span<u32>, sp: inout Span<usize>, overflow: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires sp.count >= 1 && overflow.count >= 1 } {
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            LemmaDag.pushWork(&work, &sp, node: extra[off +% i], &overflow)
        }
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
        if word >= seen.count {
            overflow[0] = 1
            return
        }
        if (seen[word] & bit) == 0 {
            if edgePos[0] >= colIdx.count {
                overflow[0] = 1
                return
            }
            seen[word] = seen[word] | bit
            colIdx[edgePos[0]] = target as u32
            edgePos[0] +%= 1
        }
    }

    private static fun enqueueNodeChildren(_ ast: Span<u32>, _ extra: Span<u32>, cur: u32, work: inout Span<u32>, sp: inout Span<usize>, overflow: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires sp.count >= 1 && overflow.count >= 1 } {
        let k: u32 = AstArena.nodeKind(ast, cur)
        let a: u32 = AstArena.nodeA(ast, cur)
        let b: u32 = AstArena.nodeB(ast, cur)
        switch k {
            case 10, 60 { LemmaDag.pushExtraSlice(extra, off: a as usize, cnt: b as usize, &work, &sp, &overflow) }
            case 14, 37 {
                LemmaDag.pushWork(&work, &sp, node: a, &overflow)
                LemmaDag.pushExtraSlice(extra, off: b as usize, cnt: 2, &work, &sp, &overflow)
            }
            case 15, 38 {
                LemmaDag.pushWork(&work, &sp, node: a, &overflow)
                LemmaDag.pushExtraSlice(extra, off: b as usize, cnt: AstArena.nodeAux(ast, cur) as usize, &work, &sp, &overflow)
            }
            case 11, 12, 17, 47 { LemmaDag.pushWork(&work, &sp, node: b, &overflow) }
            case 19, 22, 23, 24, 35, 41, 43, 44, 61 { LemmaDag.pushWork(&work, &sp, node: a, &overflow) }
            case 13, 16, 18, 25, 36, 39 {
                LemmaDag.pushWork(&work, &sp, node: a, &overflow)
                LemmaDag.pushWork(&work, &sp, node: b, &overflow)
            }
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
        let body: u32 = AstArena.nodeB(ast, fnNode)
        LemmaDag.pushWork(&work, &sp, node: body, &overflow)
        let metaOff = AstArena.nodeA(ast, fnNode) as usize
        if metaOff +% 3 < extra.count && extra[metaOff +% 3] != 0 {
            LemmaDag.pushWork(&work, &sp, node: extra[metaOff +% 3], &overflow)
        }
        for _ in 0..2048 {
            if sp[0] == 0 { break }
            sp[0] -%= 1
            let cur: u32 = work[sp[0]]
            if cur == 0 { continue }
            if AstArena.nodeKind(ast, cur) == AstKind.call {
                let callee: u32 = AstArena.nodeA(ast, cur)
                if callee != 0 {
                    let ck: u32 = AstArena.nodeKind(ast, callee)
                    if ck == AstKind.ident || ck == AstKind.member {
                        LemmaDag.recordLemmaEdge(calleeTok: AstArena.nodeToken(ast, callee), src, tokens, fnHashes, n: n, &seen, &colIdx, &edgePos, &overflow)
                    }
                }
            }
            LemmaDag.enqueueNodeChildren(ast, extra, cur: cur, &work, &sp, &overflow)
        }
        if sp[0] != 0 { overflow[0] = 1 }
    }

    /// Certifies that all `lemma` declarations in `moduleRoot` form an acyclic DAG (`0` = valid DAG, `> 0` = cyclic or capacity overflow).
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
}

test "LemmaDag accepts acyclic lemma DAGs and rejects direct & mutual lemma cycles (R2)" {
    // 1. Direct CSR Kahn-SCC checks: acyclic diamond vs self-loop vs mutual 2-cycle
    var rpOk = Span<u32>(stack: 5)
    var ciOk = Span<u32>(stack: 4)
    rpOk[0] = 0
    rpOk[1] = 2
    rpOk[2] = 3
    rpOk[3] = 4
    rpOk[4] = 4
    ciOk[0] = 1
    ciOk[1] = 2
    ciOk[2] = 3
    ciOk[3] = 3
    expect(LemmaDag.checkGraphAcyclic(rpOk, ciOk, nodeCount: 4) == 0)

    var rpCyc = Span<u32>(stack: 3)
    var ciCyc = Span<u32>(stack: 2)
    rpCyc[0] = 0
    rpCyc[1] = 1
    rpCyc[2] = 2
    ciCyc[0] = 1
    ciCyc[1] = 0
    expect(LemmaDag.checkGraphAcyclic(rpCyc, ciCyc, nodeCount: 2) == 2)

    // 2. Full AST source checks: acyclic lemma chain passes, circular lemma L1 -> L2 -> L1 & self-cycle rejected!
    let okSrc: Span<u8> = b"proven mod m\npub fun lemmaBase(_ x: i64) -> i64 { x }\npub fun lemmaMid(_ x: i64) -> i64 { lemmaBase(x) }\npub fun lemmaTop(_ x: i64) -> i64 { lemmaMid(x) }\n"
    let cycSrc: Span<u8> = b"proven mod m\npub fun lemmaL1(_ x: i64) -> i64 { lemmaL2(x) }\npub fun lemmaL2(_ x: i64) -> i64 { lemmaL1(x) }\n"
    let selfSrc: Span<u8> = b"proven mod m\npub fun lemmaSelf(_ x: i64) -> i64 { lemmaSelf(x) }\n"
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 16)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 12)
    let tn1: usize = lexTokenize(okSrc, &toks, &scratch)
    let r1: u32 = AstModParser.parseModule(okSrc, toks[0..tn1], &ast, &extra, &st)
    expect(LemmaDag.checkModuleAcyclic(okSrc, toks[0..tn1], ast, extra, moduleRoot: r1) == 0)
    let tn2: usize = lexTokenize(cycSrc, &toks, &scratch)
    let r2: u32 = AstModParser.parseModule(cycSrc, toks[0..tn2], &ast, &extra, &st)
    expect(LemmaDag.checkModuleAcyclic(cycSrc, toks[0..tn2], ast, extra, moduleRoot: r2) == 2)
    let tn3: usize = lexTokenize(selfSrc, &toks, &scratch)
    let r3: u32 = AstModParser.parseModule(selfSrc, toks[0..tn3], &ast, &extra, &st)
    expect(LemmaDag.checkModuleAcyclic(selfSrc, toks[0..tn3], ast, extra, moduleRoot: r3) == 1)
}
