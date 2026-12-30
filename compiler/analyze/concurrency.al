/// Actor & Lock Concurrency Hazard Analyzer (`compiler.analyze.concurrency`, `QAL-P1-1`).
///
/// Iterative, zero-allocation (`no_alloc`, `no_recursion`) AST/CFG analyzer implementing 5
/// `fcheck` + `RacerD`-style concurrency rules:
/// - `E0310` (`lockHeldAcrossAwait = 1`): `await` while a lock (`.lock()` / `withLock`) is held.
/// - `W0311` (`actorReentrancy = 2`): `self.<field>` mutated before `await` and accessed again after `await` in an `actor`.
/// - `E0312` (`staleIndexAcrossAwait = 3`): index/count computed before `await` used in `xs[idx]` after `await` without bounds re-check.
/// - `W0313` (`lockGap = 4`): check-then-act TOCTOU gap where a lock is released and re-acquired to mutate state.
/// - `W0314` (`lockOrderInversion = 5`): cross-function AB/BA nested lock acquisition order deadlock.
proven mod compiler.analyze.concurrency

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.ast.tok_hash
use compiler.lexer.lexer
use compiler.parser.cursor

/// Concurrency diagnostic kind constants (`E0310`–`W0314`, `proven`).
pub struct ConcurrencyKind: Sendable {
    /// `E0310`: `await` executed while a `Mutex`/`Lock` is held (`1`).
    pub static var lockHeldAcrossAwait: u32 { 1 }
    /// `W0311`: `actor` method mutates `self.<field>` before `await` and accesses it after `await` (`2`).
    pub static var actorReentrancy: u32 { 2 }
    /// `E0312`: index/count computed before `await` used in `xs[idx]` after `await` without bounds re-check (`3`).
    pub static var staleIndexAcrossAwait: u32 { 3 }
    /// `W0313`: lock released and re-acquired in the same function to mutate state across a TOCTOU gap (`4`).
    pub static var lockGap: u32 { 4 }
    /// `W0314`: cross-function AB/BA nested lock acquisition order inversion deadlock (`5`).
    pub static var lockOrderInversion: u32 { 5 }
}

private struct ConcCtx {
    let src: Span<u8>
    let toks: Span<u64>
    let ast: Span<u32>
    let extra: Span<u32>
    let isActor: bool
}

private struct ConcState {
    var heldHash: Span<u64>
    var heldCount: usize
    var relHash: Span<u64>
    var relCount: usize
    var gapLock: u64
    var sawAwait: bool
    var selfMutPre: Span<u64>
    var selfMutN: usize
    var preIdxHash: Span<u64>
    var preIdxN: usize
    var checkedIdx: Span<u64>
    var checkedIdxN: usize
    var orderA: Span<u64>
    var orderB: Span<u64>
    var orderFn: Span<u32>
    var orderSite: Span<u32>
    var orderN: usize
    var outFindings: Span<u32>
    var fCount: usize
    var fnTok: u32
}

/// Zero-allocation, iterative AST/CFG actor & lock concurrency hazard analyzer (`proven`).
pub struct ConcurrencyKernel: Sendable {
    /// Returns stable diagnostic code string (`"E0310"`..`"W0314"`).
    pub static fun codeLabel(_ kind: u32) -> Str spec { effects no_alloc, no_recursion } {
        if kind == ConcurrencyKind.lockHeldAcrossAwait { return "E0310" }
        if kind == ConcurrencyKind.actorReentrancy { return "W0311" }
        if kind == ConcurrencyKind.staleIndexAcrossAwait { return "E0312" }
        kind == ConcurrencyKind.lockGap ? "W0313" : "W0314"
    }
    /// Returns concise diagnostic message for `kind`.
    pub static fun messageFor(_ kind: u32) -> Str spec { effects no_alloc, no_recursion } {
        if kind == ConcurrencyKind.lockHeldAcrossAwait { return "lock held across await suspension point" }
        if kind == ConcurrencyKind.actorReentrancy { return "actor self field mutated before await and accessed after await (reentrancy hazard)" }
        if kind == ConcurrencyKind.staleIndexAcrossAwait { return "index/count computed before await used to subscript after await without bounds re-check" }
        if kind == ConcurrencyKind.lockGap { return "TOCTOU lock gap: lock released then re-acquired to mutate state" }
        "cross-function AB/BA lock order inversion (deadlock hazard)"
    }
    private static fun pushFinding(st: inout ConcState, kind: u32, siteTok: u32, auxTok: u32) spec { effects no_alloc, no_recursion } {
        let c: usize = st.fCount
        if c *% 4 +% 3 >= st.outFindings.count { return }
        st.outFindings[c *% 4] = kind
        st.outFindings[c *% 4 +% 1] = st.fnTok
        st.outFindings[c *% 4 +% 2] = siteTok
        st.outFindings[c *% 4 +% 3] = auxTok
        st.fCount = c +% 1
    }
    private static fun pushFindingFn(st: inout ConcState, kind: u32, fnTok: u32, siteTok: u32, auxTok: u32) spec { effects no_alloc, no_recursion } {
        let c: usize = st.fCount
        if c *% 4 +% 3 >= st.outFindings.count { return }
        st.outFindings[c *% 4] = kind
        st.outFindings[c *% 4 +% 1] = fnTok
        st.outFindings[c *% 4 +% 2] = siteTok
        st.outFindings[c *% 4 +% 3] = auxTok
        st.fCount = c +% 1
    }
    private static fun hashIn(_ arr: Span<u64>, count: usize, h: u64) -> bool spec { effects no_alloc, no_recursion } {
        let lim: usize = count <= arr.count ? count : arr.count
        for i in 0..lim { if arr[i] == h { return true } }
        false
    }
    private static fun pushUnique(arr: inout Span<u64>, count: usize, h: u64) -> usize spec { effects no_alloc, no_recursion; ensures result <= arr.count } {
        let lim: usize = count <= arr.count ? count : arr.count
        if h == 0 || ConcurrencyKernel.hashIn(arr, count: lim, h: h) { return lim }
        if lim < arr.count { arr[lim] = h
            return lim +% 1 }
        lim
    }
    private static fun removeHeld(st: inout ConcState, h: u64) spec { effects no_alloc, no_recursion } {
        let lim: usize = st.heldCount <= st.heldHash.count ? st.heldCount : st.heldHash.count
        for i in 0..lim {
            if st.heldHash[i] == h { st.heldHash[i] = st.heldHash[lim -% 1]
                st.heldCount = lim -% 1
                return }
        }
    }
    private static fun recordLockOrder(st: inout ConcState, lockB: u64, siteTok: u32) spec { effects no_alloc, no_recursion } {
        let hLim: usize = st.heldCount <= st.heldHash.count ? st.heldCount : st.heldHash.count
        for i in 0..hLim {
            let lockA: u64 = st.heldHash[i]
            if lockA != 0 && lockA != lockB && st.orderN < st.orderA.count && st.orderN < st.orderB.count && st.orderN < st.orderFn.count && st.orderN < st.orderSite.count {
                let idx: usize = st.orderN
                st.orderA[idx] = lockA
                st.orderB[idx] = lockB
                st.orderFn[idx] = st.fnTok
                st.orderSite[idx] = siteTok
                st.orderN = idx +% 1
            }
        }
    }
    private static fun acquireLock(st: inout ConcState, lockH: u64, siteTok: u32) spec { effects no_alloc, no_recursion } {
        if lockH == 0 { return }
        if ConcurrencyKernel.hashIn(st.relHash, count: st.relCount, h: lockH) { st.gapLock = lockH }
        ConcurrencyKernel.recordLockOrder(&st, lockB: lockH, siteTok: siteTok)
        let hc: usize = st.heldCount
        st.heldCount = ConcurrencyKernel.pushUnique(&st.heldHash, count: hc, h: lockH)
    }
    private static fun releaseLock(st: inout ConcState, lockH: u64) spec { effects no_alloc, no_recursion } {
        if lockH == 0 { return }
        ConcurrencyKernel.removeHeld(&st, h: lockH)
        let rc: usize = st.relCount
        st.relCount = ConcurrencyKernel.pushUnique(&st.relHash, count: rc, h: lockH)
        if st.gapLock == lockH { st.gapLock = 0 }
    }
    private static fun pushChild(_ id: u32, stk: inout Span<u32>, sp: usize) -> usize spec { effects no_alloc, no_recursion; requires sp <= stk.count; ensures result <= stk.count } {
        if id != 0 && sp < stk.count { stk[sp] = id
            return sp +% 1 }
        sp
    }
    private static fun isUnaryLike(_ nk: u32) -> bool spec { effects no_alloc, no_recursion } {
        nk == AstKind.member || nk == AstKind.unary || nk == AstKind.castExpression || nk == AstKind.tryExpression || nk == AstKind.callArgument
    }
    private static fun pushExprChildren(_ ctx: ConcCtx, nid: u32, nk: u32, stk: inout Span<u32>, sp: usize) -> usize spec { effects no_alloc, no_recursion; requires sp <= stk.count; ensures result <= stk.count } {
        var p: usize = sp
        let a: u32 = AstArena.nodeA(ctx.ast, nid)
        let b: u32 = AstArena.nodeB(ctx.ast, nid)
        if nk == AstKind.call {
            p = ConcurrencyKernel.pushChild(a, &stk, sp: p)
            let aOff = b as usize
            for i in 0..(AstArena.nodeAux(ctx.ast, nid) as usize) { if aOff +% i < ctx.extra.count { p = ConcurrencyKernel.pushChild(ctx.extra[aOff +% i], &stk, sp: p) } }
            return p
        }
        if ConcurrencyKernel.isUnaryLike(nk) { return ConcurrencyKernel.pushChild(a, &stk, sp: p) }
        if nk == AstKind.binary || nk == AstKind.index || nk == AstKind.structLiteral || nk == AstKind.tupleLiteral {
            p = ConcurrencyKernel.pushChild(a, &stk, sp: p)
            return ConcurrencyKernel.pushChild(b, &stk, sp: p)
        }
        p
    }
    private static fun identHashOf(_ ctx: ConcCtx, nid: u32) -> u64 spec { effects no_alloc, no_recursion } {
        var cur: u32 = nid
        if AstArena.nodeKind(ctx.ast, cur) == AstKind.callArgument || AstArena.nodeKind(ctx.ast, cur) == AstKind.unary { cur = AstArena.nodeA(ctx.ast, cur) }
        if AstArena.nodeKind(ctx.ast, cur) != AstKind.ident { return 0 }
        let ti = AstArena.nodeToken(ctx.ast, cur) as usize
        ti < ctx.toks.count ? TokHash.fnv64Token(ctx.src, ctx.toks[ti]) : 0
    }
    private static fun selfFieldHash(_ ctx: ConcCtx, nid: u32) -> u64 spec { effects no_alloc, no_recursion } {
        if AstArena.nodeKind(ctx.ast, nid) != AstKind.member { return 0 }
        let recv: u32 = AstArena.nodeA(ctx.ast, nid)
        if AstArena.nodeKind(ctx.ast, recv) != AstKind.ident { return 0 }
        let rti = AstArena.nodeToken(ctx.ast, recv) as usize
        let fti = AstArena.nodeToken(ctx.ast, nid) as usize
        if rti >= ctx.toks.count || fti >= ctx.toks.count { return 0 }
        AstArena.tokenMatches(ctx.src, ctx.toks[rti], b"self") ? TokHash.fnv64Token(ctx.src, ctx.toks[fti]) : 0
    }
    private static fun isAwaitNode(_ ctx: ConcCtx, nid: u32) -> bool spec { effects no_alloc, no_recursion } {
        if AstArena.nodeKind(ctx.ast, nid) != AstKind.tryExpression { return false }
        let ti = AstArena.nodeToken(ctx.ast, nid) as usize
        ti < ctx.toks.count && AstArena.tokenMatches(ctx.src, ctx.toks[ti], b"await")
    }
    private static fun isIndexLikeInit(_ ctx: ConcCtx, expr: u32) -> bool spec { effects no_alloc, no_recursion } {
        if expr == 0 { return false }
        var stk = Span<u32>(stack: 32)
        var sp: usize = 1
        stk[0] = expr
        while sp > 0 limit 64 {
            sp -%= 1
            let nid: u32 = stk[sp]
            let nk: u32 = AstArena.nodeKind(ctx.ast, nid)
            let ti = AstArena.nodeToken(ctx.ast, nid) as usize
            if nk == AstKind.member && ti < ctx.toks.count && (AstArena.tokenMatches(ctx.src, ctx.toks[ti], b"count") || AstArena.tokenMatches(ctx.src, ctx.toks[ti], b"len") || AstArena.tokenMatches(ctx.src, ctx.toks[ti], b"length")) { return true }
            sp = ConcurrencyKernel.pushExprChildren(ctx, nid: nid, nk: nk, &stk, sp: sp)
        }
        false
    }
    private static fun isIndexNameHint(_ src: Span<u8>, tok: u64) -> bool spec { effects no_alloc, no_recursion } {
        AstArena.tokenMatches(src, tok, b"idx") || AstArena.tokenMatches(src, tok, b"index") || AstArena.tokenMatches(src, tok, b"pos") || AstArena.tokenMatches(src, tok, b"count") || AstArena.tokenMatches(src, tok, b"n")
    }
    private static fun scanCondBoundsChecks(_ ctx: ConcCtx, condE: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        if condE == 0 || !st.sawAwait { return }
        var stk = Span<u32>(stack: 32)
        var sp: usize = 1
        stk[0] = condE
        while sp > 0 limit 64 {
            sp -%= 1
            let nid: u32 = stk[sp]
            let nk: u32 = AstArena.nodeKind(ctx.ast, nid)
            if nk == AstKind.ident {
                let h: u64 = ConcurrencyKernel.identHashOf(ctx, nid: nid)
                if ConcurrencyKernel.hashIn(st.preIdxHash, count: st.preIdxN, h: h) {
                    let cn: usize = st.checkedIdxN
                    st.checkedIdxN = ConcurrencyKernel.pushUnique(&st.checkedIdx, count: cn, h: h)
                }
            }
            sp = ConcurrencyKernel.pushExprChildren(ctx, nid: nid, nk: nk, &stk, sp: sp)
        }
    }
    private static fun handleCallExpr(_ ctx: ConcCtx, nid: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        let callee: u32 = AstArena.nodeA(ctx.ast, nid)
        let cti = AstArena.nodeToken(ctx.ast, callee) as usize
        if cti >= ctx.toks.count || AstArena.nodeKind(ctx.ast, callee) != AstKind.member { return }
        let ct: u64 = ctx.toks[cti]
        let rHash: u64 = ConcurrencyKernel.identHashOf(ctx, nid: AstArena.nodeA(ctx.ast, callee))
        let siteTok: u32 = AstArena.nodeToken(ctx.ast, nid)
        if AstArena.tokenMatches(ctx.src, ct, b"lock") || AstArena.tokenMatches(ctx.src, ct, b"withLock") { ConcurrencyKernel.acquireLock(&st, lockH: rHash, siteTok: siteTok) }
        else if AstArena.tokenMatches(ctx.src, ct, b"unlock") { ConcurrencyKernel.releaseLock(&st, lockH: rHash) }
    }
    private static fun checkPostAwaitRead(_ ctx: ConcCtx, nid: u32, nk: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        if ctx.isActor && nk == AstKind.member {
            let fh: u64 = ConcurrencyKernel.selfFieldHash(ctx, nid: nid)
            if fh != 0 && ConcurrencyKernel.hashIn(st.selfMutPre, count: st.selfMutN, h: fh) {
                let tok: u32 = AstArena.nodeToken(ctx.ast, nid)
                ConcurrencyKernel.pushFinding(&st, kind: ConcurrencyKind.actorReentrancy, siteTok: tok, auxTok: tok)
            }
            return
        }
        if nk == AstKind.index {
            let idxN: u32 = AstArena.nodeB(ctx.ast, nid)
            let idxH: u64 = ConcurrencyKernel.identHashOf(ctx, nid: idxN)
            if idxH != 0 && ConcurrencyKernel.hashIn(st.preIdxHash, count: st.preIdxN, h: idxH) && !ConcurrencyKernel.hashIn(st.checkedIdx, count: st.checkedIdxN, h: idxH) {
                ConcurrencyKernel.pushFinding(&st, kind: ConcurrencyKind.staleIndexAcrossAwait, siteTok: AstArena.nodeToken(ctx.ast, nid), auxTok: AstArena.nodeToken(ctx.ast, idxN))
            }
        }
    }
    private static fun checkExprNode(_ ctx: ConcCtx, nid: u32, nk: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        if ConcurrencyKernel.isAwaitNode(ctx, nid: nid) {
            let siteTok: u32 = AstArena.nodeToken(ctx.ast, nid)
            if st.heldCount > 0 { ConcurrencyKernel.pushFinding(&st, kind: ConcurrencyKind.lockHeldAcrossAwait, siteTok: siteTok, auxTok: siteTok) }
            st.sawAwait = true
            return
        }
        if nk == AstKind.call { ConcurrencyKernel.handleCallExpr(ctx, nid: nid, &st)
            return }
        if st.sawAwait { ConcurrencyKernel.checkPostAwaitRead(ctx, nid: nid, nk: nk, &st) }
    }
    private static fun scanExpr(_ ctx: ConcCtx, expr: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        if expr == 0 { return }
        var stk = Span<u32>(stack: 64)
        var sp: usize = 1
        stk[0] = expr
        while sp > 0 limit 256 {
            sp -%= 1
            let nid: u32 = stk[sp]
            let nk: u32 = AstArena.nodeKind(ctx.ast, nid)
            ConcurrencyKernel.checkExprNode(ctx, nid: nid, nk: nk, &st)
            sp = ConcurrencyKernel.pushExprChildren(ctx, nid: nid, nk: nk, &stk, sp: sp)
        }
    }
    private static fun isWithLockCall(_ ctx: ConcCtx, expr: u32) -> u64 spec { effects no_alloc, no_recursion } {
        if AstArena.nodeKind(ctx.ast, expr) != AstKind.call { return 0 }
        let callee: u32 = AstArena.nodeA(ctx.ast, expr)
        if AstArena.nodeKind(ctx.ast, callee) != AstKind.member { return 0 }
        let cti = AstArena.nodeToken(ctx.ast, callee) as usize
        if cti >= ctx.toks.count || !AstArena.tokenMatches(ctx.src, ctx.toks[cti], b"withLock") { return 0 }
        ConcurrencyKernel.identHashOf(ctx, nid: AstArena.nodeA(ctx.ast, callee))
    }
    private static fun handleLetOrVar(_ ctx: ConcCtx, sn: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        let initE: u32 = AstArena.nodeB(ctx.ast, sn)
        ConcurrencyKernel.scanExpr(ctx, expr: initE, &st)
        let nti = AstArena.nodeToken(ctx.ast, sn) as usize
        if !st.sawAwait && nti < ctx.toks.count && (ConcurrencyKernel.isIndexLikeInit(ctx, expr: initE) || ConcurrencyKernel.isIndexNameHint(ctx.src, ctx.toks[nti])) {
            let pn: usize = st.preIdxN
            st.preIdxN = ConcurrencyKernel.pushUnique(&st.preIdxHash, count: pn, h: TokHash.fnv64Token(ctx.src, ctx.toks[nti]))
        }
    }
    private static fun handleAssign(_ ctx: ConcCtx, sn: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        let lhs: u32 = AstArena.nodeA(ctx.ast, sn)
        ConcurrencyKernel.scanExpr(ctx, expr: AstArena.nodeB(ctx.ast, sn), &st)
        if st.gapLock != 0 {
            ConcurrencyKernel.pushFinding(&st, kind: ConcurrencyKind.lockGap, siteTok: AstArena.nodeToken(ctx.ast, sn), auxTok: AstArena.nodeToken(ctx.ast, lhs))
            st.gapLock = 0
        }
        if ctx.isActor {
            let fh: u64 = ConcurrencyKernel.selfFieldHash(ctx, nid: lhs)
            if fh != 0 {
                if !st.sawAwait {
                    let smn: usize = st.selfMutN
                    st.selfMutN = ConcurrencyKernel.pushUnique(&st.selfMutPre, count: smn, h: fh)
                } else if ConcurrencyKernel.hashIn(st.selfMutPre, count: st.selfMutN, h: fh) {
                    ConcurrencyKernel.pushFinding(&st, kind: ConcurrencyKind.actorReentrancy, siteTok: AstArena.nodeToken(ctx.ast, sn), auxTok: AstArena.nodeToken(ctx.ast, lhs))
                }
            }
        }
    }
    private static fun handleSimpleStmt(_ ctx: ConcCtx, sn: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        let sk: u32 = AstArena.nodeKind(ctx.ast, sn)
        if sk == AstKind.letStatement || sk == AstKind.variableStatement { ConcurrencyKernel.handleLetOrVar(ctx, sn: sn, &st)
            return }
        if sk == AstKind.assignStatement { ConcurrencyKernel.handleAssign(ctx, sn: sn, &st)
            return }
        if sk == AstKind.returnStatement || sk == AstKind.throwStatement { ConcurrencyKernel.scanExpr(ctx, expr: AstArena.nodeA(ctx.ast, sn), &st)
            return }
        if sk == AstKind.expressionStatement {
            let expr: u32 = AstArena.nodeA(ctx.ast, sn)
            let wlH: u64 = ConcurrencyKernel.isWithLockCall(ctx, expr: expr)
            ConcurrencyKernel.scanExpr(ctx, expr: expr, &st)
            if wlH != 0 { ConcurrencyKernel.removeHeld(&st, h: wlH) }
        }
    }
    private static fun pushBlock(_ ast: Span<u32>, blk: u32, fStack: inout Span<u32>, fSp: usize) -> usize spec { effects no_alloc, no_recursion } {
        if fSp >= 24 || blk == 0 { return fSp }
        let base: usize = fSp *% 4
        if base +% 3 >= fStack.count { return fSp }
        if AstArena.nodeKind(ast, blk) == AstKind.block {
            fStack[base] = 0
            fStack[base +% 1] = AstArena.nodeA(ast, blk)
            fStack[base +% 2] = 0
            fStack[base +% 3] = AstArena.nodeB(ast, blk)
            return fSp +% 1
        }
        fStack[base] = 1
        fStack[base +% 1] = blk
        fStack[base +% 2] = 0
        fStack[base +% 3] = 0
        fSp +% 1
    }
    private static fun stepCompoundStmt(_ ctx: ConcCtx, sn: u32, fStack: inout Span<u32>, fSp: usize, st: inout ConcState) -> usize spec { effects no_alloc, no_recursion } {
        let sk: u32 = AstArena.nodeKind(ctx.ast, sn)
        if sk == AstKind.block { return ConcurrencyKernel.pushBlock(ctx.ast, blk: sn, &fStack, fSp: fSp) }
        if sk == AstKind.ifStatement {
            let condE: u32 = AstArena.nodeA(ctx.ast, sn)
            ConcurrencyKernel.scanExpr(ctx, expr: condE, &st)
            ConcurrencyKernel.scanCondBoundsChecks(ctx, condE: condE, &st)
            let pOff = AstArena.nodeB(ctx.ast, sn) as usize
            var sp: usize = pOff +% 1 < ctx.extra.count ? ConcurrencyKernel.pushBlock(ctx.ast, blk: ctx.extra[pOff +% 1], &fStack, fSp: fSp) : fSp
            return pOff < ctx.extra.count ? ConcurrencyKernel.pushBlock(ctx.ast, blk: ctx.extra[pOff], &fStack, fSp: sp) : sp
        }
        if sk == AstKind.forRange || sk == AstKind.forCondition || sk == AstKind.forIn {
            ConcurrencyKernel.scanExpr(ctx, expr: AstArena.nodeA(ctx.ast, sn), &st)
            return ConcurrencyKernel.pushBlock(ctx.ast, blk: AstArena.nodeB(ctx.ast, sn), &fStack, fSp: fSp)
        }
        if sk == AstKind.doCatchStatement {
            var sp: usize = ConcurrencyKernel.pushBlock(ctx.ast, blk: AstArena.nodeB(ctx.ast, sn), &fStack, fSp: fSp)
            return ConcurrencyKernel.pushBlock(ctx.ast, blk: AstArena.nodeA(ctx.ast, sn), &fStack, fSp: sp)
        }
        fSp
    }
    private static fun analyzeFunction(_ ctx: ConcCtx, fnNode: u32, st: inout ConcState) spec { effects no_alloc, no_recursion } {
        let body: u32 = AstArena.nodeB(ctx.ast, fnNode)
        if body == 0 || AstArena.nodeKind(ctx.ast, body) != AstKind.block { return }
        st.fnTok = AstArena.nodeToken(ctx.ast, fnNode)
        st.heldCount = 0
        st.relCount = 0
        st.gapLock = 0
        st.sawAwait = false
        st.selfMutN = 0
        st.preIdxN = 0
        st.checkedIdxN = 0
        var fStack = Span<u32>(stack: 128)
        var fSp: usize = ConcurrencyKernel.pushBlock(ctx.ast, blk: body, &fStack, fSp: 0)
        while fSp > 0 limit 4096 {
            let base: usize = (fSp -% 1) *% 4
            if fStack[base] == 1 {
                let sn: u32 = fStack[base +% 1]
                fSp -%= 1
                let nextSp: usize = ConcurrencyKernel.stepCompoundStmt(ctx, sn: sn, &fStack, fSp: fSp, &st)
                if nextSp != fSp { fSp = nextSp } else { ConcurrencyKernel.handleSimpleStmt(ctx, sn: sn, &st) }
                continue
            }
            let sIdx: u32 = fStack[base +% 2]
            let sCnt: u32 = fStack[base +% 3]
            if sIdx >= sCnt { fSp -%= 1
                continue }
            fStack[base +% 2] = sIdx +% 1
            let ePos: usize = (fStack[base +% 1] as usize) +% (sIdx as usize)
            if ePos < ctx.extra.count {
                let sn: u32 = ctx.extra[ePos]
                let nextSp: usize = ConcurrencyKernel.stepCompoundStmt(ctx, sn: sn, &fStack, fSp: fSp, &st)
                if nextSp != fSp { fSp = nextSp } else { ConcurrencyKernel.handleSimpleStmt(ctx, sn: sn, &st) }
            }
        }
    }
    private static fun checkLockOrderInversions(st: inout ConcState) spec { effects no_alloc, no_recursion } {
        let n: usize = st.orderN
        for i in 0..n {
            for j in (i +% 1)..n {
                if st.orderA[i] == st.orderB[j] && st.orderB[i] == st.orderA[j] {
                    let fnTok: u32 = st.orderFn[j]
                    let siteTok: u32 = st.orderSite[j]
                    let auxTok: u32 = st.orderSite[i]
                    ConcurrencyKernel.pushFindingFn(&st, kind: ConcurrencyKind.lockOrderInversion, fnTok: fnTok, siteTok: siteTok, auxTok: auxTok)
                }
            }
        }
    }
    /// Analyzes every function, struct method, and `actor` method in parsed module `root` for `E0310`–`W0314` (`no_alloc`, `no_recursion`).
    pub static fun analyzeModule(_ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, root: u32, outFindings: inout Span<u32>, fCount: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires fCount.count >= 1 } {
        var st = ConcState(
            heldHash: Span<u64>(stack: 16), heldCount: 0, relHash: Span<u64>(stack: 16), relCount: 0,
            gapLock: 0, sawAwait: false, selfMutPre: Span<u64>(stack: 16), selfMutN: 0,
            preIdxHash: Span<u64>(stack: 16), preIdxN: 0, checkedIdx: Span<u64>(stack: 16), checkedIdxN: 0,
            orderA: Span<u64>(stack: 64), orderB: Span<u64>(stack: 64), orderFn: Span<u32>(stack: 64), orderSite: Span<u32>(stack: 64), orderN: 0,
            outFindings: outFindings, fCount: fCount[0], fnTok: 0
        )
        let dOff = AstArena.nodeA(ast, root) as usize
        for i in 0..(AstArena.nodeB(ast, root) as usize) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration {
                ConcurrencyKernel.analyzeFunction(ConcCtx(src: src, toks: toks, ast: ast, extra: extra, isActor: false), fnNode: d, &st)
            } else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration {
                let ctx = ConcCtx(src: src, toks: toks, ast: ast, extra: extra, isActor: (AstArena.nodeAux(ast, d) & Wire.structActorFlag) != 0)
                let mOff = AstArena.nodeA(ast, d) as usize
                for j in 0..(AstArena.nodeB(ast, d) as usize) {
                    if mOff +% j >= extra.count { break }
                    let m: u32 = extra[mOff +% j]
                    if AstArena.nodeKind(ast, m) == AstKind.funDeclaration { ConcurrencyKernel.analyzeFunction(ctx, fnNode: m, &st) }
                }
            }
        }
        ConcurrencyKernel.checkLockOrderInversions(&st)
        fCount[0] = st.fCount
    }
}

test "ConcurrencyKernel catches E0310 lock across await and W0314 AB/BA lock order inversion" {
    let src: Span<u8> = b"mod c0\npub fun badAwait() {\n    let g = mu.lock()\n    let v = await fetch()\n    mu.unlock()\n}\npub fun ab() {\n    let g1 = lockA.lock()\n    let g2 = lockB.lock()\n    lockB.unlock()\n    lockA.unlock()\n}\npub fun ba() {\n    let g1 = lockB.lock()\n    let g2 = lockA.lock()\n    lockA.unlock()\n    lockB.unlock()\n}\n"
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 256)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 2048)
    var extra = Span<u32>(stack: 2048)
    var st = Span<u32>(stack: 16)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    var out = Span<u32>(stack: 64)
    var fCnt = Span<usize>(stack: 1)
    fCnt[0] = 0
    ConcurrencyKernel.analyzeModule(src, toks[0..tn], ast, extra, root: root, &out, &fCnt)
    expect(root != 0 && fCnt[0] == 2 && out[0] == ConcurrencyKind.lockHeldAcrossAwait && out[4] == ConcurrencyKind.lockOrderInversion)
}
