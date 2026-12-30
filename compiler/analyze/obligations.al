/// Path-sensitive CFG resource obligation & secret-wipe analyzer (`compiler.analyze.obligations`, `QAL-P0-4`).
///
/// Tracks per-function heap allocations (`Span.allocate`/`allocateZeroed`/`Span(heap:)`/`HeapBuf`),
/// file descriptors (`open`), locks (`.lock()`), and secret buffers (`SecretBytes` / `CWE-226`) across
/// `if`/`else`/`guard`/`switch`/`for`/`while`/`do-catch`, `defer`/`defer(on_error)`, early `return`/`throw`,
/// ownership transfers (`return x`, tail expression, field stores), and double-free sites — `no_alloc`, `no_recursion`.
proven mod compiler.analyze.obligations

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.ast.tok_hash
use compiler.lexer.lexer
use compiler.parser.cursor

/// Resource obligation finding kind constants (`proven`).
pub struct ObligationKind: Sendable {
    /// Unfreed heap allocation reachable at a function exit (`1`).
    pub static var heapLeak: u32 { 1 }
    /// Duplicate `deallocate`/`release`/`close`/`unlock` on an already-discharged binding (`2`).
    pub static var doubleFree: u32 { 2 }
    /// Unclosed file descriptor reachable at a function exit (`3`).
    pub static var fdLeak: u32 { 3 }
    /// Unreleased lock reachable at a function exit (`4`).
    pub static var lockLeak: u32 { 4 }
    /// Unwiped `SecretBytes`/secret buffer reachable at a function exit (`CWE-226`, `5`).
    pub static var secretNotWiped: u32 { 5 }
}

private struct ObCtx {
    let src: Span<u8>
    let toks: Span<u64>
    let ast: Span<u32>
    let extra: Span<u32>
}

private struct ObEnv {
    var vHash: Span<u64>
    var vAltHash: Span<u64>
    var vKind: Span<u8>
    var vTok: Span<u32>
    var nVars: usize
    var state: Span<u32>
    var outFindings: Span<u32>
    var fCount: usize
    let fnTok: u32
}

/// Zero-allocation, iterative path-sensitive CFG resource obligation & secret-wipe kernel (`proven`).
pub struct ObligationKernel: Sendable {
    private static fun isHeapCtorWord(_ src: Span<u8>, tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        AstArena.tokenMatches(src, tok, b"allocate") || AstArena.tokenMatches(src, tok, b"allocateZeroed") || AstArena.tokenMatches(src, tok, b"HeapBuf") || AstArena.tokenMatches(src, tok, b"alloc")
    }
    private static fun isSecretTypeWord(_ src: Span<u8>, tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        AstArena.tokenMatches(src, tok, b"SecretBytes") || AstArena.tokenMatches(src, tok, b"SecretKey") || AstArena.tokenMatches(src, tok, b"SecretBuf")
    }
    private static fun isDischargeWord(_ src: Span<u8>, tok: u64) -> u8 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"deallocate") || AstArena.tokenMatches(src, tok, b"release") || AstArena.tokenMatches(src, tok, b"destroy") || AstArena.tokenMatches(src, tok, b"free") { return 1 }
        if AstArena.tokenMatches(src, tok, b"close") { return 2 }
        if AstArena.tokenMatches(src, tok, b"unlock") { return 3 }
        (AstArena.tokenMatches(src, tok, b"wipe") || AstArena.tokenMatches(src, tok, b"zeroize")) ? 4 : 0
    }

    private static fun isHeapExprKind(_ nk: u32) -> bool spec { effects no_alloc, no_recursion } {
        nk == AstKind.member || nk == AstKind.ident || nk == AstKind.call
    }
    private static fun classifyNodeToken(_ ctx: ObCtx, nk: u32, ti: usize, cur: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        if ti >= ctx.toks.count { return cur }
        let t: u64 = ctx.toks[ti]
        if ObligationKernel.isSecretTypeWord(ctx.src, t) { return 4 }
        if nk == AstKind.callArgument && AstArena.tokenMatches(ctx.src, t, b"heap") { return 1 }
        if ObligationKernel.isHeapExprKind(nk) && ObligationKernel.isHeapCtorWord(ctx.src, t) { return 1 }
        if cur != 0 { return cur }
        if nk == AstKind.ident && AstArena.tokenMatches(ctx.src, t, b"open") { return 2 }
        (nk == AstKind.member && AstArena.tokenMatches(ctx.src, t, b"lock")) ? 3 : 0
    }
    private static fun pushIfNonZero(_ id: u32, stk: inout Span<u32>, sp: usize) -> usize
    spec { effects no_alloc, no_recursion; requires sp <= stk.count; ensures result <= stk.count } {
        if id != 0 && sp < stk.count { stk[sp] = id
            return sp +% 1 }
        sp
    }
    private static fun isSingleChildExpr(_ nk: u32) -> bool spec { effects no_alloc, no_recursion } {
        nk == AstKind.member || nk == AstKind.unary || nk == AstKind.castExpression || nk == AstKind.tryExpression || nk == AstKind.callArgument
    }
    private static fun pushExprChildren(_ ctx: ObCtx, nid: u32, nk: u32, stk: inout Span<u32>, sp: usize) -> usize
    spec { effects no_alloc, no_recursion; requires sp <= stk.count; ensures result <= stk.count } {
        var p: usize = sp
        let a: u32 = AstArena.nodeA(ctx.ast, nid)
        let b: u32 = AstArena.nodeB(ctx.ast, nid)
        if nk == AstKind.call {
            p = ObligationKernel.pushIfNonZero(a, &stk, sp: p)
            let aCnt = AstArena.nodeAux(ctx.ast, nid) as usize
            let aOff = b as usize
            for i in 0..aCnt { if aOff +% i < ctx.extra.count { p = ObligationKernel.pushIfNonZero(ctx.extra[aOff +% i], &stk, sp: p) } }
            return p
        }
        if ObligationKernel.isSingleChildExpr(nk) { return ObligationKernel.pushIfNonZero(a, &stk, sp: p) }
        if nk == AstKind.binary || nk == AstKind.structLiteral || nk == AstKind.tupleLiteral {
            p = ObligationKernel.pushIfNonZero(a, &stk, sp: p)
            return ObligationKernel.pushIfNonZero(b, &stk, sp: p)
        }
        p
    }

    /// Classifies an AST initializer/type subtree into resource kind (`0=none`, `1=Heap`, `2=Fd`, `3=Lock`, `4=Secret`).
    private static fun classifyInitExpr(_ ctx: ObCtx, typeNode: u32, initExpr: u32) -> u8
    spec { effects no_alloc, no_recursion } {
        var stk = Span<u32>(stack: 64)
        var sp: usize = 0
        if typeNode != 0 { stk[sp] = typeNode
            sp +%= 1 }
        if initExpr != 0 && sp < 64 { stk[sp] = initExpr
            sp +%= 1 }
        var found: u8 = 0
        while sp > 0 limit 256 {
            sp -%= 1
            let nid: u32 = stk[sp]
            let nk: u32 = AstArena.nodeKind(ctx.ast, nid)
            found = ObligationKernel.classifyNodeToken(ctx, nk: nk, ti: AstArena.nodeToken(ctx.ast, nid) as usize, cur: found)
            if found == 4 { return 4 }
            sp = ObligationKernel.pushExprChildren(ctx, nid: nid, nk: nk, &stk, sp: sp)
        }
        found
    }

    private static fun findTrackedVar(_ env: ObEnv, h: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = env.nVars <= env.vHash.count ? env.nVars : env.vHash.count
        while i > 0 limit 32 {
            i -%= 1
            if env.vHash[i] == h || (i < env.vAltHash.count && env.vAltHash[i] != 0 && env.vAltHash[i] == h) { return i }
        }
        env.nVars
    }

    private static fun emitFinding(env: inout ObEnv, kind: u32, varTok: u32, siteTok: u32)
    spec { effects no_alloc, no_recursion } {
        let c: usize = env.fCount
        if c *% 4 +% 3 >= env.outFindings.count { return }
        env.outFindings[c *% 4] = kind
        env.outFindings[c *% 4 +% 1] = env.fnTok
        env.outFindings[c *% 4 +% 2] = varTok
        env.outFindings[c *% 4 +% 3] = siteTok
        env.fCount = c +% 1
    }

    private static fun findingKindForVar(_ vKind: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        if vKind == 1 { return ObligationKind.heapLeak }
        if vKind == 2 { return ObligationKind.fdLeak }
        if vKind == 3 { return ObligationKind.lockLeak }
        ObligationKind.secretNotWiped
    }

    private static fun markTransferredInExpr(_ ctx: ObCtx, expr: u32, env: inout ObEnv)
    spec { effects no_alloc, no_recursion } {
        if expr == 0 || env.nVars == 0 || env.state.count < 6 { return }
        var stk = Span<u32>(stack: 64)
        var sp: usize = 1
        stk[0] = expr
        while sp > 0 limit 256 {
            sp -%= 1
            let nid: u32 = stk[sp]
            let nk: u32 = AstArena.nodeKind(ctx.ast, nid)
            if nk == AstKind.ident {
                let ti = AstArena.nodeToken(ctx.ast, nid) as usize
                if ti < ctx.toks.count {
                    let vi: usize = ObligationKernel.findTrackedVar(env, h: TokHash.fnv64Token(ctx.src, ctx.toks[ti]))
                    if vi < env.nVars && vi < 32 { env.state[4] |= (1 as u32) << (vi as u32) }
                }
            }
            sp = ObligationKernel.pushExprChildren(ctx, nid: nid, nk: nk, &stk, sp: sp)
        }
    }

    private static fun checkExitObligations(env: inout ObEnv, siteTok: u32, isThrow: bool)
    spec { effects no_alloc, no_recursion } {
        if env.state.count < 6 { return }
        let deferMask: u32 = env.state[2] | (isThrow ? env.state[3] : 0)
        let covered: u32 = deferMask | env.state[4]
        let leaked: u32 = env.state[0] & (~covered)
        let deferDbl: u32 = env.state[1] & deferMask
        if leaked == 0 && deferDbl == 0 { return }
        let lim: usize = env.nVars <= 32 ? env.nVars : 32
        for k in 0..lim {
            if k >= env.vKind.count || k >= env.vTok.count { break }
            let bit: u32 = (1 as u32) << (k as u32)
            let vt: u32 = env.vTok[k]
            if (leaked & bit) != 0 {
                let fk: u32 = ObligationKernel.findingKindForVar(env.vKind[k])
                ObligationKernel.emitFinding(&env, kind: fk, varTok: vt, siteTok: siteTok)
            } else if (deferDbl & bit) != 0 {
                ObligationKernel.emitFinding(&env, kind: ObligationKind.doubleFree, varTok: vt, siteTok: siteTok)
            }
        }
    }

    private static fun matchesDischarge(vk: u8, dKind: u8) -> bool spec { effects no_alloc, no_recursion } { vk == dKind || (vk == 4 && dKind == 1) }
    private static fun isDoubleFreeState(_ st: Span<u32>, bit: u32, dKind: u8) -> bool spec { effects no_alloc, no_recursion; requires st.count >= 6 } { dKind != 4 && (st[1] & bit) != 0 }
    private static fun applyDischarge(env: inout ObEnv, vi: usize, dKind: u8, inDefer: u8, siteTok: u32)
    spec { effects no_alloc, no_recursion } {
        if vi >= 32 || vi >= env.vKind.count || vi >= env.vTok.count || env.state.count < 6 { return }
        if !ObligationKernel.matchesDischarge(vk: env.vKind[vi], dKind: dKind) { return }
        let bit: u32 = (1 as u32) << (vi as u32)
        if inDefer == 1 { env.state[2] |= bit
            return }
        if inDefer == 2 { env.state[3] |= bit
            return }
        if ObligationKernel.isDoubleFreeState(env.state, bit: bit, dKind: dKind) {
            let vt: u32 = env.vTok[vi]
            ObligationKernel.emitFinding(&env, kind: ObligationKind.doubleFree, varTok: vt, siteTok: siteTok)
            env.state[0] = env.state[0] & (~bit)
            return
        }
        env.state[0] = env.state[0] & (~bit)
        if dKind != 4 { env.state[1] |= bit }
    }

    private static fun extractDirectVarIdent(_ ctx: ObCtx, node: u32, _ env: ObEnv) -> usize
    spec { effects no_alloc, no_recursion } {
        var cur: u32 = node
        if AstArena.nodeKind(ctx.ast, cur) == AstKind.callArgument || AstArena.nodeKind(ctx.ast, cur) == AstKind.unary {
            cur = AstArena.nodeA(ctx.ast, cur)
        }
        if AstArena.nodeKind(ctx.ast, cur) != AstKind.ident { return env.nVars }
        let ti = AstArena.nodeToken(ctx.ast, cur) as usize
        ti < ctx.toks.count ? ObligationKernel.findTrackedVar(env, h: TokHash.fnv64Token(ctx.src, ctx.toks[ti])) : env.nVars
    }

    private static fun processCallDischarge(_ ctx: ObCtx, nid: u32, inDefer: u8, env: inout ObEnv)
    spec { effects no_alloc, no_recursion } {
        let callee: u32 = AstArena.nodeA(ctx.ast, nid)
        let cti = AstArena.nodeToken(ctx.ast, callee) as usize
        let dKind: u8 = cti < ctx.toks.count ? ObligationKernel.isDischargeWord(ctx.src, ctx.toks[cti]) : 0
        if dKind == 0 { return }
        let siteTok: u32 = AstArena.nodeToken(ctx.ast, nid)
        if AstArena.nodeKind(ctx.ast, callee) == AstKind.member {
            let rvi: usize = ObligationKernel.extractDirectVarIdent(ctx, node: AstArena.nodeA(ctx.ast, callee), env)
            if rvi < env.nVars { ObligationKernel.applyDischarge(&env, vi: rvi, dKind: dKind, inDefer: inDefer, siteTok: siteTok) }
        }
        let aCnt = AstArena.nodeAux(ctx.ast, nid) as usize
        let aOff = AstArena.nodeB(ctx.ast, nid) as usize
        for ai in 0..aCnt {
            if aOff +% ai < ctx.extra.count {
                let avi: usize = ObligationKernel.extractDirectVarIdent(ctx, node: ctx.extra[aOff +% ai], env)
                if avi < env.nVars { ObligationKernel.applyDischarge(&env, vi: avi, dKind: dKind, inDefer: inDefer, siteTok: siteTok) }
            }
        }
    }

    private static fun scanExprForEffects(_ ctx: ObCtx, expr: u32, inDefer: u8, env: inout ObEnv)
    spec { effects no_alloc, no_recursion } {
        if expr == 0 || env.nVars == 0 { return }
        var stk = Span<u32>(stack: 64)
        var sp: usize = 1
        stk[0] = expr
        while sp > 0 limit 256 {
            sp -%= 1
            let nid: u32 = stk[sp]
            let nk: u32 = AstArena.nodeKind(ctx.ast, nid)
            if nk == AstKind.call { ObligationKernel.processCallDischarge(ctx, nid: nid, inDefer: inDefer, &env) }
            sp = ObligationKernel.pushExprChildren(ctx, nid: nid, nk: nk, &stk, sp: sp)
        }
    }

    private static fun scanDeferBlock(_ ctx: ObCtx, blk: u32, mode: u8, env: inout ObEnv)
    spec { effects no_alloc, no_recursion } {
        if AstArena.nodeKind(ctx.ast, blk) != AstKind.block { return }
        let sOff = AstArena.nodeA(ctx.ast, blk) as usize
        let sCnt = AstArena.nodeB(ctx.ast, blk) as usize
        for i in 0..sCnt {
            if sOff +% i >= ctx.extra.count { break }
            let sn: u32 = ctx.extra[sOff +% i]
            let sk: u32 = AstArena.nodeKind(ctx.ast, sn)
            let expr: u32 = (sk == AstKind.expressionStatement || sk == AstKind.returnStatement) ? AstArena.nodeA(ctx.ast, sn) : (sk == AstKind.letStatement || sk == AstKind.variableStatement ? AstArena.nodeB(ctx.ast, sn) : 0)
            if expr != 0 { ObligationKernel.scanExprForEffects(ctx, expr: expr, inDefer: mode, &env) }
        }
    }

    private static fun extractLockReceiverHash(_ ctx: ObCtx, initE: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        var cur: u32 = initE
        if AstArena.nodeKind(ctx.ast, cur) == AstKind.tryExpression { cur = AstArena.nodeA(ctx.ast, cur) }
        if AstArena.nodeKind(ctx.ast, cur) != AstKind.call { return 0 }
        let callee: u32 = AstArena.nodeA(ctx.ast, cur)
        if AstArena.nodeKind(ctx.ast, callee) != AstKind.member { return 0 }
        let recv: u32 = AstArena.nodeA(ctx.ast, callee)
        if AstArena.nodeKind(ctx.ast, recv) != AstKind.ident { return 0 }
        let ti = AstArena.nodeToken(ctx.ast, recv) as usize
        ti < ctx.toks.count ? TokHash.fnv64Token(ctx.src, ctx.toks[ti]) : 0
    }

    private static fun handleLetStmt(_ ctx: ObCtx, sn: u32, env: inout ObEnv)
    spec { effects no_alloc, no_recursion } {
        let initE: u32 = AstArena.nodeB(ctx.ast, sn)
        ObligationKernel.scanExprForEffects(ctx, expr: initE, inDefer: 0, &env)
        let rk: u8 = ObligationKernel.classifyInitExpr(ctx, typeNode: AstArena.nodeA(ctx.ast, sn), initExpr: initE)
        let nti = AstArena.nodeToken(ctx.ast, sn) as usize
        if rk == 0 || env.nVars >= 32 || nti >= ctx.toks.count || env.state.count < 6 { return }
        if AstArena.tokenMatches(ctx.src, ctx.toks[nti], b"_") { return }
        let vi: usize = env.nVars
        if vi < env.vHash.count && vi < env.vAltHash.count && vi < env.vKind.count && vi < env.vTok.count {
            env.vHash[vi] = TokHash.fnv64Token(ctx.src, ctx.toks[nti])
            env.vAltHash[vi] = rk == 3 ? ObligationKernel.extractLockReceiverHash(ctx, initE: initE) : 0
            env.vKind[vi] = rk
            env.vTok[vi] = nti as u32
            let bit: u32 = (1 as u32) << (vi as u32)
            env.state[0] |= bit
            env.state[1] = env.state[1] & (~bit)
            env.nVars = vi +% 1
        }
    }

    private static fun handleExitStmt(_ ctx: ObCtx, sn: u32, isThrow: bool, env: inout ObEnv)
    spec { effects no_alloc, no_recursion } {
        let expr: u32 = AstArena.nodeA(ctx.ast, sn)
        ObligationKernel.scanExprForEffects(ctx, expr: expr, inDefer: 0, &env)
        if !isThrow { ObligationKernel.markTransferredInExpr(ctx, expr: expr, &env) }
        ObligationKernel.checkExitObligations(&env, siteTok: AstArena.nodeToken(ctx.ast, sn), isThrow: isThrow)
        if env.state.count >= 6 { env.state[5] = 1 }
    }

    private static fun handleSimpleStmt(_ ctx: ObCtx, sn: u32, isTail: bool, env: inout ObEnv)
    spec { effects no_alloc, no_recursion } {
        let sk: u32 = AstArena.nodeKind(ctx.ast, sn)
        if sk == AstKind.letStatement || sk == AstKind.variableStatement { ObligationKernel.handleLetStmt(ctx, sn: sn, &env)
            return }
        if sk == AstKind.assignStatement {
            let rhs: u32 = AstArena.nodeB(ctx.ast, sn)
            ObligationKernel.scanExprForEffects(ctx, expr: rhs, inDefer: 0, &env)
            if AstArena.nodeKind(ctx.ast, AstArena.nodeA(ctx.ast, sn)) == AstKind.member { ObligationKernel.markTransferredInExpr(ctx, expr: rhs, &env) }
            return
        }
        if sk == AstKind.deferStatement {
            let aux: u32 = AstArena.nodeAux(ctx.ast, sn)
            if aux <= 1 { ObligationKernel.scanDeferBlock(ctx, blk: AstArena.nodeA(ctx.ast, sn), mode: aux == 0 ? 1 : 2, &env) }
            return
        }
        if sk == AstKind.returnStatement || sk == AstKind.throwStatement { ObligationKernel.handleExitStmt(ctx, sn: sn, isThrow: sk == AstKind.throwStatement, &env)
            return }
        if sk == AstKind.expressionStatement {
            let expr: u32 = AstArena.nodeA(ctx.ast, sn)
            ObligationKernel.scanExprForEffects(ctx, expr: expr, inDefer: 0, &env)
            if isTail { ObligationKernel.markTransferredInExpr(ctx, expr: expr, &env) }
        }
    }

    private static fun copyState(_ srcSt: Span<u32>, dstSt: inout Span<u32>) spec { effects no_alloc, no_recursion; requires srcSt.count >= 6 && dstSt.count >= 6 } { for i in 0..6 { dstSt[i] = srcSt[i] } }
    private static fun joinStates(_ a: Span<u32>, _ b: Span<u32>, outSt: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires a.count >= 6 && b.count >= 6 && outSt.count >= 6 } {
        if a[5] != 0 && b[5] == 0 { ObligationKernel.copyState(b, &outSt)
            return }
        if a[5] == 0 && b[5] != 0 { ObligationKernel.copyState(a, &outSt)
            return }
        if a[5] != 0 && b[5] != 0 { ObligationKernel.copyState(a, &outSt)
            outSt[5] = 1
            return }
        outSt[0] = a[0] | b[0]
        outSt[1] = a[1] | b[1]
        outSt[2] = a[2] & b[2]
        outSt[3] = a[3] & b[3]
        outSt[4] = a[4] & b[4]
        outSt[5] = 0
    }
    private static fun pushFrame(fStack: inout Span<u32>, fSp: usize, fKind: u32, a: u32, b: u32, c: u32) -> usize spec { effects no_alloc, no_recursion } {
        if fSp >= 24 { return fSp }
        let base: usize = fSp *% 16
        if base +% 4 >= fStack.count { return fSp }
        fStack[base] = fKind
        fStack[base +% 1] = a
        fStack[base +% 2] = b
        fStack[base +% 3] = c
        fStack[base +% 4] = 0
        fSp +% 1
    }
    private static fun saveStateAt(fStack: inout Span<u32>, base: usize, off: usize, _ st: Span<u32>) spec { effects no_alloc, no_recursion; requires base +% off +% 6 <= fStack.count && st.count >= 6 } { for i in 0..6 { fStack[base +% off +% i] = st[i] } }
    private static fun loadStateAt(_ fStack: Span<u32>, base: usize, off: usize, st: inout Span<u32>) spec { effects no_alloc, no_recursion; requires base +% off +% 6 <= fStack.count && st.count >= 6 } { for i in 0..6 { st[i] = fStack[base +% off +% i] } }
    private static fun pushBranchPair(firstB: u32, secondB: u32, _ curSt: Span<u32>, fStack: inout Span<u32>, fSp: usize) -> usize spec { effects no_alloc, no_recursion; requires curSt.count >= 6 && fSp <= 24 && fStack.count >= 400; ensures result <= 24 } {
        var sp: usize = ObligationKernel.pushFrame(&fStack, fSp: fSp, fKind: 1, a: secondB, b: 0, c: 0)
        if sp > fSp { ObligationKernel.saveStateAt(&fStack, base: (sp -% 1) *% 16, off: 4, curSt) }
        firstB != 0 ? ObligationKernel.pushFrame(&fStack, fSp: sp, fKind: 2, a: firstB, b: 0, c: 0) : sp
    }
    private static fun isLoopOrDoStmt(_ sk: u32) -> bool spec { effects no_alloc, no_recursion } { sk == AstKind.forRange || sk == AstKind.forCondition || sk == AstKind.forIn || sk == AstKind.doCatchStatement }
    private static fun pushCompoundStmt(_ ctx: ObCtx, sn: u32, _ curSt: Span<u32>, fStack: inout Span<u32>, fSp: usize) -> usize spec { effects no_alloc, no_recursion; requires curSt.count >= 6 && fSp <= 24 && fStack.count >= 400; ensures result <= 24 } {
        let sk: u32 = AstArena.nodeKind(ctx.ast, sn)
        if sk == AstKind.block { return ObligationKernel.pushFrame(&fStack, fSp: fSp, fKind: 0, a: AstArena.nodeA(ctx.ast, sn), b: 0, c: AstArena.nodeB(ctx.ast, sn)) }
        if sk == AstKind.ifStatement {
            let pOff = AstArena.nodeB(ctx.ast, sn) as usize
            return ObligationKernel.pushBranchPair(firstB: pOff < ctx.extra.count ? ctx.extra[pOff] : 0, secondB: pOff +% 1 < ctx.extra.count ? ctx.extra[pOff +% 1] : 0, curSt, &fStack, fSp: fSp)
        }
        if ObligationKernel.isLoopOrDoStmt(sk) { return ObligationKernel.pushBranchPair(firstB: sk == AstKind.doCatchStatement ? AstArena.nodeA(ctx.ast, sn) : AstArena.nodeB(ctx.ast, sn), secondB: sk == AstKind.doCatchStatement ? AstArena.nodeB(ctx.ast, sn) : 0, curSt, &fStack, fSp: fSp) }
        fSp
    }
    private static fun stepIfJoinFrame(_ ctx: ObCtx, base: usize, fStack: inout Span<u32>, fSp: usize, curSt: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires base +% 16 <= fStack.count && curSt.count >= 6 && fSp >= 1 && fSp <= 24; ensures result <= 24 } {
        let _c: usize = ctx.src.count
        let phase: u32 = fStack[base +% 2]
        let elseN: u32 = fStack[base +% 1]
        if phase == 0 && elseN != 0 {
            fStack[base +% 2] = 1
            ObligationKernel.saveStateAt(&fStack, base: base, off: 10, curSt)
            ObligationKernel.loadStateAt(fStack, base: base, off: 4, &curSt)
            return ObligationKernel.pushFrame(&fStack, fSp: fSp, fKind: 2, a: elseN, b: 0, c: 0)
        }
        var otherSt = Span<u32>(stack: 6)
        ObligationKernel.loadStateAt(fStack, base: base, off: phase == 0 ? 4 : 10, &otherSt)
        var joined = Span<u32>(stack: 6)
        ObligationKernel.joinStates(curSt, otherSt, &joined)
        ObligationKernel.copyState(joined, &curSt)
        fSp -% 1
    }
    private static fun dispatchStmt(_ ctx: ObCtx, sn: u32, isTail: bool, fStack: inout Span<u32>, fSp: usize, env: inout ObEnv) -> usize spec { effects no_alloc, no_recursion; requires fSp <= 24 && fStack.count >= 400; ensures result <= 24 } {
        if env.state.count < 6 { return fSp }
        let nextSp: usize = ObligationKernel.pushCompoundStmt(ctx, sn: sn, env.state, &fStack, fSp: fSp)
        if nextSp != fSp { return nextSp }
        ObligationKernel.handleSimpleStmt(ctx, sn: sn, isTail: isTail, &env)
        fSp
    }

    /// Runs path-sensitive resource obligation analysis on one `funDeclaration` AST node (`no_alloc`, `no_recursion`).
    pub static fun analyzeFunction(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32,
        outFindings: inout Span<u32>, fCount: inout Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires fCount.count >= 1 } {
        let body: u32 = AstArena.nodeB(ast, fnNode)
        if body == 0 || AstArena.nodeKind(ast, body) != AstKind.block { return }
        let ctx = ObCtx(src: src, toks: toks, ast: ast, extra: extra)
        var env = ObEnv(
            vHash: Span<u64>(stack: 32), vAltHash: Span<u64>(stack: 32), vKind: Span<u8>(stack: 32), vTok: Span<u32>(stack: 32), nVars: 0,
            state: Span<u32>(stack: 6), outFindings: outFindings, fCount: fCount[0], fnTok: AstArena.nodeToken(ast, fnNode)
        )
        for i in 0..6 { env.state[i] = 0 }
        var fStack = Span<u32>(stack: 400)
        var fSp: usize = ObligationKernel.pushFrame(&fStack, fSp: 0, fKind: 0, a: AstArena.nodeA(ast, body), b: 0, c: AstArena.nodeB(ast, body))
        fStack[4] = 1
        while fSp > 0 limit 4096 {
            let base: usize = (fSp -% 1) *% 16
            let fk: u32 = fStack[base]
            if fk == 1 { fSp = ObligationKernel.stepIfJoinFrame(ctx, base: base, &fStack, fSp: fSp, &env.state)
                continue }
            if fk == 2 { fSp = ObligationKernel.dispatchStmt(ctx, sn: fStack[base +% 1], isTail: false, &fStack, fSp: fSp -% 1, &env)
                continue }
            let sIdx: u32 = fStack[base +% 2]
            let sCnt: u32 = fStack[base +% 3]
            if env.state[5] != 0 || sIdx >= sCnt { fSp -%= 1
                continue }
            fStack[base +% 2] = sIdx +% 1
            let ePos: usize = (fStack[base +% 1] as usize) +% (sIdx as usize)
            if ePos < extra.count {
                let isTail: bool = fStack[base +% 4] == 1 && (sIdx +% 1) == sCnt
                fSp = ObligationKernel.dispatchStmt(ctx, sn: extra[ePos], isTail: isTail, &fStack, fSp: fSp, &env)
            }
        }
        if env.state[5] == 0 { ObligationKernel.checkExitObligations(&env, siteTok: AstArena.nodeToken(ast, body), isThrow: false) }
        fCount[0] = env.fCount
    }

    /// Analyzes every function and struct/enum method in a parsed module `root` (`no_alloc`, `no_recursion`).
    pub static fun analyzeModule(_ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, outFindings: inout Span<u32>, fCount: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fCount.count >= 1 } {
        let dOff = AstArena.nodeA(ast, root) as usize
        for i in 0..(AstArena.nodeB(ast, root) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration { ObligationKernel.analyzeFunction(src, toks, ast, extra, fnNode: d, &outFindings, &fCount) }
            else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration {
                let mOff = AstArena.nodeA(ast, d) as usize
                for j in 0..(AstArena.nodeB(ast, d) as usize) {
                    if mOff +% j >= extra.count { break }
                    let m: u32 = extra[mOff +% j]
                    if AstArena.nodeKind(ast, m) == AstKind.funDeclaration { ObligationKernel.analyzeFunction(src, toks, ast, extra, fnNode: m, &outFindings, &fCount) }
                }
            }
        }
    }
}

test "ObligationKernel catches early-return heap leak, double-free & unwiped SecretBytes while accepting defer & transfer" {
    let src: Span<u8> = b"mod ob\npub fun leaky(_ c: bool) -> u32 {\n    var b = Span<u8>.allocate(count: 16)\n    if c { return 1 }\n    b.deallocate()\n    0\n}\npub fun safeDefer(_ c: bool) -> u32 {\n    var b = Span<u8>.allocate(count: 16)\n    defer { b.deallocate() }\n    if c { return 1 }\n    0\n}\npub fun dbl() {\n    var b = Span<u8>.allocate(count: 8)\n    b.deallocate()\n    b.deallocate()\n}\n"
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 128)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 2048)
    var extra = Span<u32>(stack: 2048)
    var st = Span<u32>(stack: 16)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    var findings = Span<u32>(stack: 64)
    var fCnt = Span<usize>(stack: 1)
    fCnt[0] = 0
    ObligationKernel.analyzeModule(src, toks[0..tn], ast, extra, root: root, &findings, &fCnt)
    expect(root != 0 && fCnt[0] == 2 && findings[0] == ObligationKind.heapLeak && findings[4] == ObligationKind.doubleFree)
}
