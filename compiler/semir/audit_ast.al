/// `al` AST-level IFC (`secret`/`untrusted`), capability scan, and transitive module call-graph effect auditor.
proven mod compiler.semir.audit_ast

use compiler.ast.arena
use compiler.emit.synth_core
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
        let sec: u8 = (aux & 2) != 0 ? SemType.qualSecret : 0
        let unt: u8 = (aux & 4) != 0 ? SemType.qualUntrusted : 0
        let lin: u8 = (aux & 8) != 0 ? SemType.qualLinear : 0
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
            armsT |= SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: extra[p +% 1], depth: depth +% 1)
        }
        cT | armsT | ((cT & 1) != 0 ? 4 : 0)
    }
    private static fun binaryOrIndexTaint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ tbl: Span<u32>, node: u32, k: u32, depth: u32
    ) -> u8 {
        let aT: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, node), depth: depth +% 1)
        let bT: u8 = SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeB(ast, node), depth: depth +% 1)
        let op: u32 = AstArena.nodeAux(ast, node)
        let isSecretDivRem: bool = k == 36 && (op == 55 || op == 56) && (((aT | bT) & 1) != 0)
        aT | bT | ((k == 39 && (bT & 1) != 0) || isSecretDivRem ? 4 : 0)
    }
    private static fun callArgTaint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ tbl: Span<u32>, node: u32, depth: u32
    ) -> u8 {
        let callee: u32 = AstArena.nodeA(ast, node)
        let nameTok: u32 = AstArena.nodeToken(ast, callee)
        if (nameTok as usize) < tokens.count && AstArena.tokenMatches(src, tokens[nameTok as usize], b"declassify") {
            return 0
        }
        let off = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        var acc: u8 = 0
        for i in 0..argc {
            if off +% i >= extra.count {
                break
            }
            acc |= SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, extra[off +% i]), depth: depth +% 1)
        }
        acc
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
        if k == 38 {
            return SemAstAudit.callArgTaint(src, tokens, ast, extra, tbl, node: node, depth: depth)
        }
        if k == 36 || k == 39 {
            return SemAstAudit.binaryOrIndexTaint(src, tokens, ast, extra, tbl, node: node, k: k, depth: depth)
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
                errs +%= 1
            }
        } else if sk == 18 && (SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0) & 5) != 0 {
            errs +%= 1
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
                let arm: u32 = extra[aOff +% j]
                let armAux: u32 = AstArena.nodeAux(ast, arm)
                if (armAux & 0x100) != 0 {
                    let gOff: usize = (AstArena.nodeA(ast, arm) as usize) +% ((armAux & 0xFF) as usize)
                    if gOff < extra.count && (SemAstAudit.exprTaint(src, tokens, ast, extra, tbl, node: extra[gOff], depth: 0) & 5) != 0 {
                        errs +%= 1
                    }
                }
                errs = errs +% SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: AstArena.nodeB(ast, arm), depth: depth +% 1)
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
            errs +%= SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: extra[pair], depth: depth +% 1)
            errs +%= SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: extra[pair +% 1], depth: depth +% 1)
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
            errs +%= SemAstAudit.auditStmtIfc(src, tokens, ast, extra, &tbl, retQual: retQual, st: extra[off +% i], isLast: i +% 1 == n, depth: depth)
        }
        errs
    }
    private static fun isRawHeapAllocName(_ src: Span<u8>, _ t: u64) -> bool {
        AstArena.tokenIsWord(src, t, 0x66754270616548, len: 7)
            || AstArena.tokenIsWord(src, t, 0x657461636F6C6C61, len: 8)
            || AstArena.tokenMatches(src, t, b"allocateZeroed")
            || AstArena.tokenMatches(src, t, b"malloc")
            || AstArena.tokenMatches(src, t, b"calloc")
            || AstArena.tokenMatches(src, t, b"realloc")
    }
    private static fun isUnsafeRawBufAlloc(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize) -> bool {
        if !AstArena.tokenMatches(src, tokens[i], b"UnsafeRawBuffer") || i +% 2 >= tokens.count || tokenKind(tokens[i +% 1]) != 42 { return false }
        let m: u64 = tokens[i +% 2]
        AstArena.tokenMatches(src, m, b"alloc") || AstArena.tokenMatches(src, m, b"realloc") || AstArena.tokenMatches(src, m, b"mmap")
    }
    private static fun isSpanHeapAllocTok(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize) -> bool {
        if SemAstAudit.isRawHeapAllocName(src, tokens[i]) || SemAstAudit.isUnsafeRawBufAlloc(src, tokens, at: i) { return true }
        if !AstArena.tokenMatches(src, tokens[i], b"Span") || i +% 6 >= tokens.count || tokenKind(tokens[i +% 1]) != 45 { return false }
        var j: usize = i +% 2
        while j +% 2 < tokens.count && tokenKind(tokens[j]) != 46 limit 8 { j +%= 1 }
        if j +% 2 >= tokens.count || tokenKind(tokens[j]) != 46 || tokenKind(tokens[j +% 1]) != 35 { return false }
        let lbl: u64 = tokens[j +% 2]
        AstArena.tokenMatches(src, lbl, b"heap") || AstArena.tokenMatches(src, lbl, b"capacity") || AstArena.tokenMatches(src, lbl, b"mapped")
    }
    /// Detects whether a function body token range contains a heap allocation (`HeapBuf`, `allocate`, `Span<T>(capacity:|mapped:)`).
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
            let k: u8 = tokenKind(tokens[i])
            if k == 0 {
                break
            }
            if k == 33 {
                depth +%= 1
                sawOpen = true
            }
            else if k == 34 {
                if depth <= 1 {
                    break
                }
                depth -%= 1
            }
            else if sawOpen && SemAstAudit.isSpanHeapAllocTok(src, tokens, at: i) {
                return SemEffectCheck.effAlloc()
            }
        }
        0
    }
    private static fun resolveCallOwner(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: usize, callerOwner: u32) -> u32 {
        if tokIdx < 2 || tokenKind(tokens[tokIdx -% 1]) != 42 {
            return 0
        }
        let prev: u64 = tokens[tokIdx -% 2]
        if tokenKind(prev) == 36 || tokenKind(prev) == 38 {
            return 0xFFFF_FFFE
        }
        if tokenKind(prev) == 25 && !AstArena.tokenMatches(src, prev, b"self") && !AstArena.tokenMatches(src, prev, b"Self") {
            return SemAstAudit.hashIdentTok(src, tokens, tokIdx: (tokIdx -% 2) as u32)
        }
        callerOwner
    }
    private static fun recordCallIfKnown(
        _ src: Span<u8>, _ tokens: Span<u64>, tokIdx: usize,
        _ fnHashes: Span<u32>, _ fnOwners: Span<u32>, fnCount: usize, callerIdx: usize, colIdx: inout Span<u32>, cur: usize
    ) -> usize {
        if tokIdx +% 1 >= tokens.count || tokenKind(tokens[tokIdx +% 1]) != 35 {
            return cur
        }
        let callerOwner: u32 = callerIdx < fnOwners.count ? fnOwners[callerIdx] : 0
        let reqOwner: u32 = SemAstAudit.resolveCallOwner(src, tokens, tokIdx: tokIdx, callerOwner: callerOwner)
        if reqOwner == 0xFFFF_FFFE {
            return cur
        }
        let mh: u32 = SemAstAudit.hashIdentTok(src, tokens, tokIdx: tokIdx as u32)
        for t in 0..fnCount {
            if t < fnHashes.count && fnHashes[t] == mh && fnOwners[t] == reqOwner {
                if cur < colIdx.count {
                    colIdx[cur] = t as u32
                    return cur +% 1
                }
                return cur
            }
        }
        cur
    }
    /// Scans `bodyNode`'s token slice for direct function/method calls into `(fnHashes, fnOwners)[0..fnCount]`.
    pub static fun scanBodyCalls(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, bodyNode: u32,
        _ fnHashes: Span<u32>, _ fnOwners: Span<u32>, fnCount: usize, callerIdx: usize, colIdx: inout Span<u32>, edgeCursor: usize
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
                depth +%= 1
                sawOpen = true
            }
            else if k == 34 {
                if depth <= 1 {
                    break
                }
                depth -%= 1
            }
            else if sawOpen && k == 25 {
                cur = SemAstAudit.recordCallIfKnown(src, tokens, tokIdx: i, fnHashes, fnOwners, fnCount: fnCount, callerIdx: callerIdx, &colIdx, cur: cur)
            }
        }
        cur
    }
    private static fun findSomeProtoSpan(_ src: Span<u8>, hdrLo: usize, hdrHi: usize, out: inout Span<usize>) -> bool {
        var p: usize = hdrLo
        while p +% 6 < hdrHi limit 512 {
            if SynthCore.matchAt(src, at: p, hi: hdrHi, b"some ") && (p == hdrLo || !SynthCore.isIdentByte(src[p -% 1])) {
                let pLo: usize = SynthCore.skipHorizWs(src, pos0: p +% 5, hi: hdrHi)
                let pHi: usize = SynthCore.scanIdentEnd(src, pos0: pLo, hi: hdrHi)
                if pHi > pLo { out[0] = pLo
                    out[1] = pHi
                    return true }
            }
            p +%= 1
        }
        false
    }
    private static fun structConformsToProto(_ src: Span<u8>, _ tokens: Span<u64>, ownerTok: u32, pLo: usize, pHi: usize) -> bool {
        let ot = ownerTok as usize
        if ot >= tokens.count { return false }
        let sOff: usize = tokenOffset(tokens[ot]) +% tokenLength(tokens[ot])
        let cap: usize = sOff +% 96 < src.count ? (sOff +% 96) : src.count
        let col: usize = SynthCore.findByte(src, from: sOff, hi: cap, ch: ':')
        let lb: usize = SynthCore.findByte(src, from: sOff, hi: cap, ch: '{')
        if col >= lb { return false }
        let pLen: usize = pHi -% pLo
        var i: usize = col +% 1
        while i +% pLen <= lb limit 96 {
            if SynthCore.sliceEq(src, aLo: i, aHi: i +% pLen, bLo: pLo, bHi: pHi) && !SynthCore.isIdentByte(src[i -% 1]) && (i +% pLen >= lb || !SynthCore.isIdentByte(src[i +% pLen])) { return true }
            i +%= 1
        }
        false
    }
    private static fun anyConformerLacksBit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, _ bounds: Span<usize>, reqAuxBit: u32) -> bool {
        for k in 0..fnCount {
            if k >= fnNodes.count || k >= fnOwnerToks.count { break }
            let ot: u32 = fnOwnerToks[k]
            let nt = AstArena.nodeToken(ast, fnNodes[k]) as usize
            if ot == 0xFFFF_FFFF || nt >= tokens.count { continue }
            let nLo: usize = tokenOffset(tokens[nt])
            if SynthCore.sliceEq(src, aLo: nLo, aHi: nLo +% tokenLength(tokens[nt]), bLo: bounds[2], bHi: bounds[3])
                && SemAstAudit.structConformsToProto(src, tokens, ownerTok: ot, pLo: bounds[0], pHi: bounds[1])
                && (AstArena.nodeAux(ast, fnNodes[k]) & reqAuxBit) == 0 { return true }
        }
        false
    }
    /// Audits `some P` protocol method calls in `openOff..closeOff` against all same-file conformers (`BSOTA-48B F-04`).
    pub static fun hasSomeParamViolation(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, hdrLo: usize, hdrHi: usize, openOff: usize, closeOff: usize, reqAuxBit: u32) -> bool {
        var bnd = Span<usize>(stack: 4)
        if !SemAstAudit.findSomeProtoSpan(src, hdrLo: hdrLo, hdrHi: hdrHi, &bnd) { return false }
        var i: usize = openOff +% 1
        while i +% 3 < closeOff limit 8192 {
            if src[i] == '.' && i > openOff +% 1 && SynthCore.isIdentByte(src[i -% 1]) {
                let mHi: usize = SynthCore.scanIdentEnd(src, pos0: i +% 1, hi: closeOff)
                bnd[2] = i +% 1
                bnd[3] = mHi
                if mHi > i +% 1 && mHi < closeOff && src[mHi] == '(' && SemAstAudit.anyConformerLacksBit(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, bnd, reqAuxBit: reqAuxBit) { return true }
                i = mHi
            } else { i +%= 1 }
        }
        false
    }
    private static fun parseSmallDec(_ src: Span<u8>, _ tok: u64) -> u64 {
        var v: u64 = 0
        let off: usize = tokenOffset(tok)
        for k in 0..tokenLength(tok) {
            let ch: u8 = src[off +% k]
            if ch >= 48 && ch <= 57 { v = v *% 10 +% ((ch -% 48) as u64) }
        }
        v
    }
    private static fun envUpperBound(_ env: Span<u64>, rHash: u32) -> i64 {
        let nVars = env.count > 0 ? (env[0] as usize) : 0
        for vi in 0..nVars {
            let b: usize = 4 +% (vi *% 4)
            if b +% 3 < env.count && (env[b] as u32) == rHash && (env[b +% 3] & 2) == 0 { return env[b +% 2] as i64 }
        }
        -1
    }
    private static fun findInvExprStart(_ src: Span<u8>, _ tokens: Span<u64>, lo: usize, hi: usize) -> usize {
        for i in lo..hi { if AstArena.tokenMatches(src, tokens[i], b"invariant") { return i +% 1 } }
        hi
    }
    private static fun isSimpleCmpConst(_ tokens: Span<u64>, idx: usize, hi: usize) -> bool {
        if idx +% 2 >= hi || tokenKind(tokens[idx]) != 25 || (tokenKind(tokens[idx +% 1]) != 50 && tokenKind(tokens[idx +% 1]) != 45) || tokenKind(tokens[idx +% 2]) != 26 { return false }
        idx +% 3 >= hi || tokenKind(tokens[idx +% 3]) != 66
    }
    /// Returns `false` if a `while ... invariant v <= K` claims an upper bound smaller than `condN`'s RHS upper bound in `env`.
    pub static fun whileInvIsPreserved(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, whileTok: u32, bodyTok: u32, rhsHash: u32, _ env: Span<u64>) -> bool {
        let lo = whileTok as usize
        let hi = bodyTok as usize
        if lo >= hi || hi > tokens.count { return false }
        let invIdx: usize = SemAstAudit.findInvExprStart(src, tokens, lo: lo, hi: hi)
        if !SemAstAudit.isSimpleCmpConst(tokens, idx: invIdx, hi: hi) || condN == 0 || AstArena.nodeKind(ast, condN) != AstKind.binary || AstArena.nodeAux(ast, condN) != 45 { return true }
        let lhs: u32 = AstArena.nodeA(ast, condN)
        if AstArena.nodeKind(ast, lhs) != AstKind.ident || SemAstAudit.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, lhs)) != SemAstAudit.hashIdentTok(src, tokens, tokIdx: invIdx as u32) { return true }
        let rHi: i64 = SemAstAudit.envUpperBound(env, rHash: rhsHash)
        rHi < 0 || rHi <= (SemAstAudit.parseSmallDec(src, tokens[invIdx +% 2]) as i64)
    }
}
test "SemAstAudit scans empty body node with zero edges recorded" {
    let src: Span<u8> = "{ }"
    var toks = Span<u64>(stack: 3)
    toks[0] = (33 as u64) << 56
    toks[1] = (34 as u64) << 56
    toks[2] = 0
    var ast = Span<u32>(stack: 16)
    var fnHashes = Span<u32>(stack: 4)
    var fnOwners = Span<u32>(stack: 4)
    var colIdx = Span<u32>(stack: 4)
    expect(SemAstAudit.scanBodyCalls(src, toks, ast, bodyNode: 0, fnHashes, fnOwners, fnCount: 0, callerIdx: 0, &colIdx, edgeCursor: 0) == 0)
}
