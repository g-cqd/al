/// Pure-`al` AST-level IFC (`secret`/`untrusted`), capability scan, and transitive module call-graph effect auditor.
proven mod compiler.semir.audit_ast

use compiler.ast.arena
use compiler.lexer.token
use compiler.semir.check_effects
use compiler.semir.types

/// AST-level IFC flow checker + module-level transitive effect call-graph builder for `SemPipeline`.
pub struct SemAstAudit {
    /// Extracts `(secret | untrusted | linear)` qualifier bits from a parsed `typeReference` AST node.
    pub static fun extractTypeQual(_ ast: Span<u32>, typeNode: u32) -> u8 {
        if typeNode == 0 {
            return 0
        }
        let aux: u32 = AstArena.nodeAux(ast, typeNode)
        let sec: u8 = (aux & 2) != 0 ? SemType.qualSecret() : 0
        let unt: u8 = (aux & 4) != 0 ? SemType.qualUntrusted() : 0
        let lin: u8 = (aux & 8) != 0 ? SemType.qualLinear() : 0
        sec | unt | lin
    }

    pub static fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        let i = tokIdx as usize
        if i >= tokens.count {
            return 0
        }
        (AstArena.tokenHash(src, tokens[i]) & 0xFFFF_FFFF) as u32
    }

    private static fun lookupTaint(_ tbl: Span<u32>, target: u32) -> u8 {
        if tbl.count == 0 {
            return 0
        }
        let cnt = tbl[0] as usize
        var found: u8 = 0
        for i in 0..cnt {
            let b: usize = 1 +% (i *% 2)
            if b +% 1 < tbl.count && tbl[b] == target {
                found = (tbl[b +% 1] & 0xFF) as u8
            }
        }
        found
    }

    /// Records `(hash, taintMask)` into packed table `tbl` (`tbl[0]=cnt`, `[1+2*i]=hash`, `[2+2*i]=mask`).
    pub static fun recordTaint(tbl: inout Span<u32>, h: u32, m: u8) {
        if m == 0 || tbl.count < 3 {
            return
        }
        let n = tbl[0] as usize
        for i in 0..n {
            let b: usize = 1 +% (i *% 2)
            if b +% 1 < tbl.count && tbl[b] == h {
                tbl[b +% 1] = tbl[b +% 1] | (m as u32)
                return
            }
        }
        let b: usize = 1 +% (n *% 2)
        if b +% 1 < tbl.count {
            tbl[b] = h
            tbl[b +% 1] = m as u32
            tbl[0] = (n +% 1) as u32
        }
    }

    private static fun isUnaryKind(_ k: u32) -> bool { k == 35 || k == 40 || k == 41 || k == 44 }
    private static fun isControlStmt(_ sk: u32) -> bool {
        sk == 14 || sk == 15 || sk == 17 || sk == 18 || sk == 47
    }

    private static fun ternaryTaint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ tbl: Span<u32>, node: u32, depth: u32
    ) -> u8 {
        let cT: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, node), depth: depth +% 1)
        let p = AstArena.nodeB(ast, node) as usize
        var armsT: u8 = 0
        if p +% 1 < extra.count {
            armsT = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: extra[p], depth: depth +% 1)
            armsT = armsT | SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: extra[p +% 1], depth: depth +% 1)
        }
        cT | armsT | ((cT & 1) != 0 ? 4 : 0)
    }

    private static fun exprTaint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ tbl: Span<u32>, node: u32, depth: u32
    ) -> u8 {
        if node == 0 || depth > 24 || tbl.count == 0 || tbl[0] == 0 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == 34 {
            return SemAstAudit.lookupTaint(tbl, target: SemAstAudit.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, node)))
        }
        if k == 37 {
            return SemAstAudit.ternaryTaint(src, tokens, ast, extra, tbl, node: node, depth: depth)
        }
        if k == 36 || k == 39 {
            let aT: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, node), depth: depth +% 1)
            let bT: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeB(ast, node), depth: depth +% 1)
            return aT | bT | ((k == 39 && (bT & 1) != 0) ? 4 : 0)
        }
        SemAstAudit.isUnaryKind(k) ? SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, node), depth: depth +% 1) : 0
    }

    private static fun taintMismatchErrs(valTaint: u8, allowedQual: u8) -> usize {
        let sErr: usize = ((valTaint & 1) != 0 && (allowedQual & 1) == 0) ? 1 : 0
        let uErr: usize = ((valTaint & 2) != 0 && (allowedQual & 2) == 0) ? 1 : 0
        let scErr: usize = (valTaint & 4) != 0 ? 1 : 0
        sErr +% uErr +% scErr
    }

    private static fun auditBindIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, tbl: inout Span<u32>, st: u32
    ) -> usize {
        let vt: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeB(ast, st), depth: 0)
        let dq: u8 = SemAstAudit.extractTypeQual(ast, typeNode: AstArena.nodeA(ast, st))
        let h: u32 = SemAstAudit.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, st))
        SemAstAudit.recordTaint(&tbl, h: h, m: (vt | dq) & 3)
        SemAstAudit.taintMismatchErrs(valTaint: vt, allowedQual: dq)
    }

    private static fun auditLoopIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        tbl: inout Span<u32>, retQual: u8, st: u32, sk: u32, depth: u32
    ) -> usize {
        var errs: usize = 0
        if sk == 17 {
            let rOff = AstArena.nodeA(ast, st) as usize
            if rOff +% 1 < extra.count && (SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: extra[rOff +% 1], depth: 0) & 5) != 0 {
                errs = errs +% 1
            }
        } else if sk == 18 && (SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0) & 5) != 0 {
            errs = errs +% 1
        }
        errs +% SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: AstArena.nodeB(ast, st), depth: depth +% 1)
    }

    private static fun auditSwitchIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        tbl: inout Span<u32>, retQual: u8, st: u32, depth: u32
    ) -> usize {
        var errs: usize = (SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0) & 5) != 0 ? 1 : 0
        let aOff = AstArena.nodeB(ast, st) as usize
        let aCnt = AstArena.nodeAux(ast, st) as usize
        for j in 0..aCnt {
            if aOff +% j < extra.count {
                errs = errs +% SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: AstArena.nodeB(ast, extra[aOff +% j]), depth: depth +% 1)
            }
        }
        errs
    }

    private static fun auditControlIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        tbl: inout Span<u32>, retQual: u8, st: u32, sk: u32, depth: u32
    ) -> usize {
        if sk == 15 {
            return SemAstAudit.auditSwitchIfc(src, tokens, ast, extra, &tbl, retQual: retQual, st: st, depth: depth)
        }
        if sk != 14 {
            return SemAstAudit.auditLoopIfc(src, tokens, ast, extra, &tbl, retQual: retQual, st: st, sk: sk, depth: depth)
        }
        var errs: usize = (SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0) & 5) != 0 ? 1 : 0
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 < extra.count {
            errs = errs +% SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: extra[pair], depth: depth +% 1)
            errs = errs +% SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: extra[pair +% 1], depth: depth +% 1)
        }
        errs
    }

    private static fun auditStmtIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        tbl: inout Span<u32>, retQual: u8, st: u32, isLast: bool, depth: u32
    ) -> usize {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == 11 || sk == 12 {
            return SemAstAudit.auditBindIfc(src, tokens, ast, extra, &tbl, st: st)
        }
        if sk == 13 {
            let vt: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeB(ast, st), depth: 0)
            let lt: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0)
            return SemAstAudit.taintMismatchErrs(valTaint: vt, allowedQual: lt)
        }
        if SemAstAudit.isControlStmt(sk) {
            return SemAstAudit.auditControlIfc(src, tokens, ast, extra, &tbl, retQual: retQual, st: st, sk: sk, depth: depth)
        }
        if sk == 19 || sk == 22 {
            let et: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0)
            if sk == 19 || isLast {
                return SemAstAudit.taintMismatchErrs(valTaint: et, allowedQual: retQual)
            }
            return (et & 4) != 0 ? 1 : 0
        }
        0
    }

    /// Audits `secret` & `untrusted` information flow across a parsed AST block.
    pub static fun auditBlockIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        tbl: inout Span<u32>, retQual: u8, blk: u32, depth: u32
    ) -> usize {
        if blk == 0 || depth > 16 || tbl.count == 0 {
            return 0
        }
        let off = AstArena.nodeA(ast, blk) as usize
        let n = AstArena.nodeB(ast, blk) as usize
        var errs: usize = 0
        for i in 0..n {
            if off +% i >= extra.count {
                break
            }
            errs = errs +% SemAstAudit.auditStmtIfc(src, tokens, ast, extra, &tbl, retQual: retQual, st: extra[off +% i], isLast: i +% 1 == n, depth: depth)
        }
        errs
    }

    /// Detects whether a function body token range contains a `HeapBuf` allocation (`effAlloc = 16`).
    pub static fun bodyDirectEffectMask(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, bodyNode: u32) -> u64 {
        if bodyNode == 0 {
            return 0
        }
        let startTok = AstArena.nodeToken(ast, bodyNode) as usize
        if startTok >= tokens.count {
            return 0
        }
        var depth: u32 = 0
        var sawOpen = false
        for i in startTok..tokens.count {
            let t: u64 = tokens[i]
            let k: u8 = tokenKind(t)
            if k == 0 {
                break
            }
            if k == 33 {
                depth = depth +% 1
                sawOpen = true
            }
            else if k == 34 {
                if depth <= 1 {
                    break
                }
                depth = depth -% 1
            } else if sawOpen && (AstArena.tokenIsWord(src, t, 0x66754270616548, len: 7) || AstArena.tokenIsWord(src, t, 0x657461636F6C6C61, len: 8)) {
                return SemEffectCheck.effAlloc()
            }
        }
        0
    }

    private static fun lookupFnByHash(_ fnHashes: Span<u32>, fnCount: usize, h: u32) -> usize {
        for i in 0..fnCount {
            if i < fnHashes.count && fnHashes[i] == h {
                return i
            }
        }
        fnCount
    }

    private static fun recordCallIfKnown(
        _ src: Span<u8>, _ tokens: Span<u64>, tokIdx: usize,
        _ fnHashes: Span<u32>, fnCount: usize, colIdx: inout Span<u32>, cur: usize
    ) -> usize {
        if tokIdx +% 1 >= tokens.count || tokenKind(tokens[tokIdx +% 1]) != 35 {
            return cur
        }
        let target: usize = SemAstAudit.lookupFnByHash(fnHashes, fnCount: fnCount, h: SemAstAudit.hashIdentTok(src, tokens, tokIdx: tokIdx as u32))
        if target < fnCount && cur < colIdx.count {
            colIdx[cur] = target as u32
            return cur +% 1
        }
        cur
    }

    /// Scans `bodyNode`'s token slice for direct function calls into `fnHashes[0..fnCount]`.
    pub static fun scanBodyCalls(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, bodyNode: u32,
        _ fnHashes: Span<u32>, fnCount: usize, colIdx: inout Span<u32>, edgeCursor: usize
    ) -> usize {
        if bodyNode == 0 {
            return edgeCursor
        }
        let startTok = AstArena.nodeToken(ast, bodyNode) as usize
        if startTok >= tokens.count {
            return edgeCursor
        }
        var depth: u32 = 0
        var sawOpen = false
        var cur: usize = edgeCursor
        for i in startTok..tokens.count {
            let k: u8 = tokenKind(tokens[i])
            if k == 0 {
                break
            }
            if k == 33 {
                depth = depth +% 1
                sawOpen = true
            }
            else if k == 34 {
                if depth <= 1 {
                    break
                }
                depth = depth -% 1
            } else if sawOpen && k == 25 {
                cur = SemAstAudit.recordCallIfKnown(src, tokens, tokIdx: i, fnHashes, fnCount: fnCount, &colIdx, cur: cur)
            }
        }
        cur
    }
}

test "SemAstAudit scans empty body node with zero edges recorded" {
    let src: Span<u8> = "{ }"
    var toks = Span<u64>(stack: 3)
    toks[0] = (33 as u64) << 56
    toks[1] = (34 as u64) << 56
    toks[2] = 0
    var ast = Span<u32>(stack: 16)
    var fnHashes = Span<u64>(stack: 4)
    var colIdx = Span<u32>(stack: 4)
    expect(SemAstAudit.scanBodyCalls(src, toks, ast, bodyNode: 0, fnHashes, fnCount: 0, &colIdx, edgeCursor: 0) == 0)
}
