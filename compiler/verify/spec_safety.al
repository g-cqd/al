/// `al` Spec Static Safety & Loop/Call Obligations (`proven`).
///
/// Dedicated verifier pass (`compiler.verify.spec_safety`) called by `SpecVerifier`
/// (`compiler.verify.spec_verify`) for division-by-zero checks, loop-invariant entry
/// validation, static `Span(stack: N)` constant-index OOB detection, and call-site
/// `requires` checks.
proven mod compiler.verify.spec_safety

use compiler.ast.arena
use compiler.lexer.token
use compiler.verify.ast_walk
use compiler.verify.rup_interval
use compiler.verify.spec_safety_ext
use compiler.verify.spec_verify_env
use compiler.verify.spec_verify_eval

/// Static safety obligation checks for `SpecVerifier` (div-by-zero, static OOB, loop invariants, call-site `requires`).
pub struct SpecSafety {
    /// Checks whether `specNode` has a `requires` clause asserting `rhs != 0` or `rhs > 0` or `rhs >= 1`.
    private static fun hasNonZeroGuard(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, specNode: u32, rhsHash: u32) -> bool {
        if specNode == 0 { return false }
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i >= extra.count || AstArena.nodeAux(ast, extra[cOff +% i]) != 0 { continue }
            let ex: u32 = AstArena.nodeA(ast, extra[cOff +% i])
            if AstArena.nodeKind(ast, ex) == AstKind.binary && AstArena.nodeAux(ast, ex) == 49 {
                let lhs: u32 = AstArena.nodeA(ast, ex)
                var cv = Span<u64>(stack: 4)
                if AstArena.nodeKind(ast, lhs) == AstKind.ident && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)) == rhsHash
                    && SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, ex), &cv) && (cv[0] as i64) == 0 { return true }
            }
        }
        false
    }

    private static fun isDivisorPossiblyZero(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, specNode: u32, rhs: u32
    ) -> bool {
        if AstArena.nodeKind(ast, rhs) == AstKind.ident
            && SpecSafety.hasNonZeroGuard(src, tokens, ast, extra, specNode: specNode, rhsHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, rhs))) { return false }
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) { return false }
        let loZero: bool = (rv[2] & 1) != 0 || (rv[0] as i64) <= 0
        let hiZero: bool = (rv[2] & 2) != 0 || (rv[1] as i64) >= 0
        loZero && hiZero
    }

    /// Scans `node` (expressions AND nested `if`/`switch`/`do-catch`/`for`/blocks) for any `/` or `%`
    /// whose divisor interval includes `0` (`lo <= 0 <= hi` or unbounded).
    pub static fun checkDivByZeroExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>,
        specNode: u32, node: u32, depth: u32
    ) -> u32 {
        if node == 0 || depth > 64 { return 0 }
        var errs: u32 = 0
        if AstArena.nodeKind(ast, node) == AstKind.binary {
            let op: u32 = AstArena.nodeAux(ast, node)
            if (op == 55 || op == 56) && SpecSafety.isDivisorPossiblyZero(src, tokens, ast, extra, env, specNode: specNode, rhs: AstArena.nodeB(ast, node)) { errs +%= 1 }
        }
        var kids = Span<u32>(stack: 128)
        let n: usize = AstExprWalk.directSubNodes(ast, extra, node: node, &kids)
        for i in 0..n { errs +%= SpecSafety.checkDivByZeroExpr(src, tokens, ast, extra, env, specNode: specNode, node: kids[i], depth: depth +% 1) }
        errs
    }

    private static fun isStackBufferCallee(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        let ct = AstArena.nodeToken(ast, callee) as usize
        if AstArena.nodeKind(ast, callee) != AstKind.ident || ct >= tokens.count { return false }
        let tk: u64 = tokens[ct]
        AstArena.tokenMatches(src, tk, b"Span") || AstArena.tokenMatches(src, tk, b"OutputSpan") || AstArena.tokenMatches(src, tk, b"OutputRawSpan")
    }

    private static fun parseStackSpanCap(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, initNode: u32) -> i64 {
        if initNode == 0 || AstArena.nodeKind(ast, initNode) != AstKind.call || !SpecSafety.isStackBufferCallee(src, tokens, ast, callee: AstArena.nodeA(ast, initNode)) { return -1 }
        let argOff = AstArena.nodeB(ast, initNode) as usize
        if AstArena.nodeAux(ast, initNode) != 1 || argOff >= extra.count { return -1 }
        let wrap: u32 = extra[argOff]
        let lblTok: u32 = AstArena.nodeToken(ast, wrap)
        if lblTok == 0 || ((lblTok -% 1) as usize) >= tokens.count || !AstArena.tokenMatches(src, tokens[(lblTok -% 1) as usize], b"stack") { return -1 }
        var cv = Span<u64>(stack: 4)
        SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeA(ast, wrap), &cv) ? (cv[0] as i64) : -1
    }

    private static fun checkConstIndexOob(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ spanCaps: Span<u64>, node: u32) -> u32 {
        let base: u32 = AstArena.nodeA(ast, node)
        var iv = Span<u64>(stack: 4)
        if AstArena.nodeKind(ast, base) != AstKind.ident || !SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, node), &iv) { return 0 }
        let slot: usize = SpecEnv.findVar(spanCaps, k: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, base)))
        (slot != 0xFFFF_FFFF && ((iv[0] as i64) < 0 || (iv[0] as i64) >= (spanCaps[slot +% 1] as i64))) ? 1 : 0
    }

    /// Walks `blk` recording fixed `Span<T>(stack: N)` locals and rejecting constant out-of-bounds indices `buf[K]` where `K >= N`.
    pub static fun checkStaticSpanOob(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, spanCaps: inout Span<u64>, depth: u32
    ) -> u32 {
        if blk == 0 || depth > 64 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, blk)
        var errs: u32 = k == AstKind.index ? SpecSafety.checkConstIndexOob(src, tokens, ast, spanCaps, node: blk) : 0
        if k == AstKind.letStatement || k == AstKind.variableStatement {
            let cap: i64 = SpecSafety.parseStackSpanCap(src, tokens, ast, extra, initNode: AstArena.nodeB(ast, blk))
            if cap >= 0 { SpecEnv.bindVar(&spanCaps, k: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, blk)), lo: cap, hi: cap, ub: 0) }
        }
        var kids = Span<u32>(stack: 128)
        let n: usize = AstExprWalk.directSubNodes(ast, extra, node: blk, &kids)
        for i in 0..n { errs +%= SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: kids[i], &spanCaps, depth: depth +% 1) }
        errs
    }

    private static fun isOneSidedRefuted(op: u32, _ lv: Span<u64>, c: i64) -> bool {
        if (lv[2] & 4) != 0 { return false }
        if (lv[2] & 2) == 0 { let hi = lv[1] as i64
            return (op == 46 && hi <= c) || ((op == 51 || op == 48) && hi < c) }
        if (lv[2] & 1) == 0 { let lo = lv[0] as i64
            return (op == 45 && lo >= c) || ((op == 50 || op == 48) && lo > c) }
        false
    }

    private static fun checkSingleBoundOnEntry(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, op: u32, invExpr: u32
    ) -> u32 {
        var norm = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: op, lhsN: AstArena.nodeA(ast, invExpr), rhsN: AstArena.nodeB(ast, invExpr), &norm) { return 0 }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[0], depth: 0, &lv)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[1], depth: 0, &rv)
            || (rv[2] & 3) != 0 { return 0 }
        if (lv[2] & 3) != 0 { return SpecSafety.isOneSidedRefuted(op: norm[2], lv, c: rv[0] as i64) ? 1 : 0 }
        let negOp: u32 = SpecEval.negateCmpOp(norm[2])
        (negOp != 0 && RupIntervalCert.certifyBound(op: negOp, xLo: lv[0] as i64, xHi: lv[1] as i64, c: rv[0] as i64)) ? 1 : 0
    }

    /// Checks a loop `invariant` or `requires` bound expression against `env`.
    /// Returns `1` iff the predicate is provably false on `env` (handles conjunctions, bounded & one-sided intervals).
    pub static fun checkLoopInvOnEntry(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, invExpr: u32
    ) -> u32 {
        if invExpr == 0 || AstArena.nodeKind(ast, invExpr) != AstKind.binary { return 0 }
        let op: u32 = AstArena.nodeAux(ast, invExpr)
        if op == 66 {
            return SpecSafety.checkLoopInvOnEntry(src, tokens, ast, extra, env, invExpr: AstArena.nodeA(ast, invExpr))
                +% SpecSafety.checkLoopInvOnEntry(src, tokens, ast, extra, env, invExpr: AstArena.nodeB(ast, invExpr))
        }
        let cErrs: u32 = SpecSafetyExt.evalConstBoolPred(src, tokens, ast, extra, env, node: invExpr, depth: 0)
        cErrs > 0 ? cErrs : SpecSafety.checkSingleBoundOnEntry(src, tokens, ast, extra, env, op: op, invExpr: invExpr)
    }

    private static fun bindCallArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ callerEnv: Span<u64>, pOff: usize, aOff: usize, cnt: usize, callEnv: inout Span<u64>
    ) {
        for i in 0..cnt {
            if pOff +% i >= extra.count || aOff +% i >= extra.count { return }
            let argE: u32 = AstArena.nodeA(ast, extra[aOff +% i])
            let pk: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, extra[pOff +% i]))
            var av = Span<u64>(stack: 4)
            if SpecEnv.evalIntLit(src, tokens, ast, node: argE, &av) {
                SpecEnv.bindVar(&callEnv, k: pk, lo: av[0] as i64, hi: av[1] as i64, ub: 0)
            } else if callerEnv.count >= 4 && callerEnv[0] > 0
                && SpecEval.evalInterval(src, tokens, ast, extra, callerEnv, node: argE, depth: 0, &av) {
                SpecEnv.bindVar(&callEnv, k: pk, lo: av[0] as i64, hi: av[1] as i64, ub: av[2] as u32)
            }
        }
    }

    private static fun checkCalleeRequiresOne(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ callerEnv: Span<u64>, calleeFn: u32, callNode: u32
    ) -> u32 {
        if (AstArena.nodeAux(ast, calleeFn) & 512) == 0 { return 0 }
        let mOff = AstArena.nodeA(ast, calleeFn) as usize
        if mOff +% 3 >= extra.count || extra[mOff +% 3] == 0 { return 0 }
        let pCnt = extra[mOff +% 1] as usize
        if pCnt != (AstArena.nodeAux(ast, callNode) as usize) { return 0 }
        var callEnv = Span<u64>(stack: 516)
        callEnv[0] = 0
        SpecSafety.bindCallArgs(src, tokens, ast, extra, callerEnv, pOff: extra[mOff] as usize, aOff: AstArena.nodeB(ast, callNode) as usize, cnt: pCnt, &callEnv)
        let specN: u32 = extra[mOff +% 3]
        let cOff = AstArena.nodeA(ast, specN) as usize
        let cCnt = AstArena.nodeB(ast, specN) as usize
        var errs: u32 = 0
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 {
                errs +%= SpecSafety.checkLoopInvOnEntry(src, tokens, ast, extra, callEnv, invExpr: AstArena.nodeA(ast, extra[cOff +% i]))
            }
        }
        errs
    }

    pub static fun findTopLevelFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, nameHash: u32) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, d)) == nameHash { return d }
        }
        0
    }

    /// Looks up a same-module struct-scoped static method `Owner.method(...)` by `(ownerHash, methodHash)`.
    pub static fun findStructStaticFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, ownerHash: u32, methodHash: u32) -> u32 {
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) != AstKind.structDeclaration || SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, d)) != ownerHash { continue }
            let mOff = AstArena.nodeA(ast, d) as usize
            let mCnt = AstArena.nodeB(ast, d) as usize
            for j in 0..mCnt {
                if mOff +% j >= extra.count { break }
                let m: u32 = extra[mOff +% j]
                if AstArena.nodeKind(ast, m) == AstKind.funDeclaration && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, m)) == methodHash { return m }
            }
        }
        0
    }

    private static fun resolveCalleeFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, callee: u32) -> u32 {
        let ck: u32 = AstArena.nodeKind(ast, callee)
        if ck == AstKind.ident {
            return SpecSafety.findTopLevelFn(src, tokens, ast, extra, moduleRoot: moduleRoot, nameHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, callee)))
        }
        if ck == AstKind.member && AstArena.nodeKind(ast, AstArena.nodeA(ast, callee)) == AstKind.ident {
            return SpecSafety.findStructStaticFn(src, tokens, ast, extra, moduleRoot: moduleRoot, ownerHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))), methodHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, callee)))
        }
        0
    }

    private static fun checkCallIfStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, _ env: Span<u64>, ifNode: u32, depth: u32
    ) -> u32 {
        let pair = AstArena.nodeB(ast, ifNode) as usize
        if pair +% 1 >= extra.count { return 0 }
        let condN: u32 = AstArena.nodeA(ast, ifNode)
        var errs: u32 = SpecSafety.checkCallSiteRequiresEnv(src, tokens, ast, extra, moduleRoot: moduleRoot, env, node: condN, depth: depth +% 1)
        var envT = Span<u64>(stack: 516)
        var envE = Span<u64>(stack: 516)
        SpecEnv.copyEnv(env, &envT)
        SpecEnv.copyEnv(env, &envE)
        if AstArena.nodeAux(ast, ifNode) == 0 {
            SpecEval.applyRequires(src, tokens, ast, exprN: condN, depth: 0, &envT)
            SpecSafetyExt.applyNegatedCond(src, tokens, ast, condN: condN, &envE)
        }
        if !SpecEnv.hasEmptyInterval(envT) { errs +%= SpecSafety.checkCallSiteRequiresEnv(src, tokens, ast, extra, moduleRoot: moduleRoot, envT, node: extra[pair], depth: depth +% 1) }
        if !SpecEnv.hasEmptyInterval(envE) { errs +%= SpecSafety.checkCallSiteRequiresEnv(src, tokens, ast, extra, moduleRoot: moduleRoot, envE, node: extra[pair +% 1], depth: depth +% 1) }
        errs
    }

    private static fun bindLetIntoEnv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>) {
        let initN: u32 = AstArena.nodeB(ast, st)
        var av = Span<u64>(stack: 4)
        if initN == 0 || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: initN, depth: 0, &av) { return }
        let dk: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, st))
        SpecEnv.bindVar(&env, k: dk, lo: av[0] as i64, hi: av[1] as i64, ub: av[2] as u32)
        if AstArena.nodeKind(ast, initN) == AstKind.ident {
            let s: usize = SpecEnv.findVar(env, k: dk)
            if s != 0xFFFF_FFFF && s +% 3 < env.count { env[s +% 3] = (env[s +% 3] & 0xFFFF_FFFF) | (((av[2] >> 32) != 0 ? (av[2] >> 32) : (SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, initN)) as u64)) << 32) }
        }
    }

    private static fun blockAlwaysExits(_ ast: Span<u32>, _ extra: Span<u32>, blk: u32) -> bool {
        if blk == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, blk)
        if k == AstKind.returnStatement || k == AstKind.throwStatement { return true }
        if k != AstKind.block { return false }
        let off = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) {
            if off +% i >= extra.count { return false }
            let sk: u32 = AstArena.nodeKind(ast, extra[off +% i])
            if sk == AstKind.returnStatement || sk == AstKind.throwStatement { return true }
        }
        false
    }

    private static fun updateCallBlockEnv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, _ baseEnv: Span<u64>, work: inout Span<u64>) {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.letStatement || sk == AstKind.variableStatement {
            SpecSafety.bindLetIntoEnv(src, tokens, ast, extra, st: st, &work)
            return
        }
        if sk == AstKind.ifStatement && AstArena.nodeAux(ast, st) == 0 {
            let pair = AstArena.nodeB(ast, st) as usize
            if pair +% 1 < extra.count && extra[pair +% 1] == 0 && SpecSafety.blockAlwaysExits(ast, extra, blk: extra[pair]) {
                SpecSafetyExt.applyNegatedCond(src, tokens, ast, condN: AstArena.nodeA(ast, st), &work)
                return
            }
        }
        if sk != AstKind.expressionStatement && sk != AstKind.returnStatement { SpecEnv.copyEnv(baseEnv, &work) }
    }

    /// Walks `node` checking calls to same-module free functions and `struct` static methods against `requires` using `env`.
    pub static fun checkCallSiteRequiresEnv(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, _ env: Span<u64>, node: u32, depth: u32
    ) -> u32 {
        if node == 0 || depth > 48 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ifStatement { return SpecSafety.checkCallIfStmt(src, tokens, ast, extra, moduleRoot: moduleRoot, env, ifNode: node, depth: depth) }
        if k == AstKind.block {
            var work = Span<u64>(stack: 516)
            SpecEnv.copyEnv(env, &work)
            let off = AstArena.nodeA(ast, node) as usize
            let cnt = AstArena.nodeB(ast, node) as usize
            var errs: u32 = 0
            for i in 0..cnt {
                if off +% i >= extra.count { break }
                let st: u32 = extra[off +% i]
                errs +%= SpecSafety.checkCallSiteRequiresEnv(src, tokens, ast, extra, moduleRoot: moduleRoot, work, node: st, depth: depth +% 1)
                SpecSafety.updateCallBlockEnv(src, tokens, ast, extra, st: st, env, &work)
            }
            return errs
        }
        var errs: u32 = 0
        if k == AstKind.call {
            let fnN: u32 = SpecSafety.resolveCalleeFn(src, tokens, ast, extra, moduleRoot: moduleRoot, callee: AstArena.nodeA(ast, node))
            if fnN != 0 { errs +%= SpecSafety.checkCalleeRequiresOne(src, tokens, ast, extra, env, calleeFn: fnN, callNode: node) }
        }
        var kids = Span<u32>(stack: 128)
        let n: usize = AstExprWalk.directSubNodes(ast, extra, node: node, &kids)
        for i in 0..n { errs +%= SpecSafety.checkCallSiteRequiresEnv(src, tokens, ast, extra, moduleRoot: moduleRoot, env, node: kids[i], depth: depth +% 1) }
        errs
    }

    /// Backwards-compatible entry point checking constant-argument call-site `requires` across `node`.
    pub static fun checkCallSiteRequires(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, node: u32, depth: u32
    ) -> u32 {
        var emptyEnv = Span<u64>(stack: 4)
        SpecSafety.checkCallSiteRequiresEnv(src, tokens, ast, extra, moduleRoot: moduleRoot, emptyEnv, node: node, depth: depth)
    }

    /// Extracts a constant integer range `lo..hi` (or `lo...hi`) with `<= 256` iterations into `out = [lo, trips]`.
    pub static fun extractSmallRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, st: u32, out: inout Span<u64>
    ) -> bool {
        let pair = AstArena.nodeA(ast, st) as usize
        if pair +% 1 >= extra.count { return false }
        var loV = Span<u64>(stack: 4)
        var hiV = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair], depth: 0, &loV)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair +% 1], depth: 0, &hiV)
            || loV[2] != 0 || hiV[2] != 0 || loV[0] != loV[1] || hiV[0] != hiV[1] { return false }
        let loI = loV[0] as i64
        let hiI: i64 = (hiV[0] as i64) +% ((AstArena.nodeAux(ast, st) & 1) != 0 ? 1 : 0)
        if hiI < loI || (hiI -% loI) > 256 { return false }
        out[0] = loI as u64
        out[1] = (hiI -% loI) as u64
        true
    }

    /// Maps compound assignment opcodes (`+=`, `-=`, `*=`, `+%=`, `-%=`, `*%=`) to binary arithmetic opcodes.
    pub static fun compoundBinOp(_ aop: u32) -> u32 {
        switch aop {
            case 79 { 52 }
            case 80 { 53 }
            case 81 { 54 }
            case 92 { 57 }
            case 93 { 58 }
            case 94 { 59 }
            default { 0 }
        }
    }

    /// Binds caller argument intervals to callee parameter names in `calleeEnv` and returns the callee body node (`0` if unavailable).
    pub static fun prepareInlineCalleeEnv(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, callNode: u32, _ callerEnv: Span<u64>, calleeEnv: inout Span<u64>
    ) -> u32 {
        if moduleRoot == 0 || AstArena.nodeKind(ast, callNode) != AstKind.call { return 0 }
        let callee: u32 = AstArena.nodeA(ast, callNode)
        if AstArena.nodeKind(ast, callee) != AstKind.ident { return 0 }
        let fnN: u32 = SpecSafety.findTopLevelFn(src, tokens, ast, extra, moduleRoot: moduleRoot, nameHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, callee)))
        if fnN == 0 { return 0 }
        let mOff = AstArena.nodeA(ast, fnN) as usize
        let fnBody: u32 = AstArena.nodeB(ast, fnN)
        if fnBody == 0 || mOff +% 2 >= extra.count { return 0 }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        let aOff = AstArena.nodeB(ast, callNode) as usize
        if pCnt != (AstArena.nodeAux(ast, callNode) as usize) { return 0 }
        calleeEnv[0] = 0
        for i in 0..pCnt {
            if pOff +% i >= extra.count || aOff +% i >= extra.count { return 0 }
            var av = Span<u64>(stack: 4)
            if !SpecEval.evalInterval(src, tokens, ast, extra, callerEnv, node: AstArena.nodeA(ast, extra[aOff +% i]), depth: 0, &av) { return 0 }
            SpecEnv.bindVar(&calleeEnv, k: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, extra[pOff +% i])), lo: av[0] as i64, hi: av[1] as i64, ub: av[2] as u32)
        }
        fnBody
    }

    /// Seeds function parameter types and `requires` bounds into `env`.
    pub static fun seedParamsAndRequires(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        metaOff: usize, specNode: u32, env: inout Span<u64>
    ) {
        let pOff = extra[metaOff] as usize
        let pCnt = extra[metaOff +% 1] as usize
        for i in 0..pCnt { if pOff +% i < extra.count { SpecEval.seedTypedParam(src, tokens, ast, paramNode: extra[pOff +% i], &env) } }
        if specNode == 0 { return }
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt { if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 { SpecEval.applyRequires(src, tokens, ast, exprN: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, &env) } }
    }

    private static fun shiftWidthForTy(_ lTy: u64) -> i64 { (lTy == 1 || lTy == 5) ? 8 : ((lTy == 2 || lTy == 6) ? 16 : ((lTy == 3 || lTy == 7) ? 32 : ((lTy == 4 || lTy == 8) ? 64 : 0))) }

    private static fun checkMultiStmtShift(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, ex: u32) -> u32 {
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, ex), depth: 0, &lv)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, ex), depth: 0, &rv) { return 0 }
        let w: i64 = SpecSafety.shiftWidthForTy((lv[2] >> 8) & 15)
        (w > 0 && ((rv[2] & 1) != 0 || (rv[0] as i64) < 0 || (rv[2] & 2) != 0 || (rv[1] as i64) >= w)) ? 1 : 0
    }

    private static fun checkMultiStmtExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ env: Span<u64>, specNode: u32, single: bool, allowIdx: bool, ex: u32
    ) -> u32 {
        if ex == 0 { return 0 }
        let errs: u32 = (specNode != 0 && allowIdx) ? SpecSafety.checkDivByZeroExpr(src, tokens, ast, extra, env, specNode: specNode, node: ex, depth: 0) : 0
        let k: u32 = AstArena.nodeKind(ast, ex)
        if k == AstKind.index { return errs +% (allowIdx ? SpecSafetyExt.checkSingleExprSafety(src, tokens, ast, extra, env, specNode: specNode, expr: ex) : 0) }
        if k != AstKind.binary { return errs }
        let op: u32 = AstArena.nodeAux(ast, ex)
        if single || op == 55 { return errs +% SpecSafetyExt.checkSingleExprSafety(src, tokens, ast, extra, env, specNode: specNode, expr: ex) }
        (op == 90 || op == 91) ? (errs +% SpecSafety.checkMultiStmtShift(src, tokens, ast, extra, env, ex: ex)) : errs
    }

    private static fun evalMultiStmtStep(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st: u32, specNode: u32, single: bool, work: inout Span<u64>, sawGuard: inout Span<u8>
    ) -> u32 {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.expressionStatement || sk == AstKind.returnStatement {
            return SpecSafety.checkMultiStmtExpr(src, tokens, ast, extra, work, specNode: specNode, single: single, allowIdx: sawGuard[0] == 0, ex: AstArena.nodeA(ast, st))
        }
        if sk == AstKind.letStatement || sk == AstKind.variableStatement {
            let e: u32 = SpecSafety.checkMultiStmtExpr(src, tokens, ast, extra, work, specNode: specNode, single: false, allowIdx: false, ex: AstArena.nodeB(ast, st))
            SpecSafety.bindLetIntoEnv(src, tokens, ast, extra, st: st, &work)
            return e
        }
        sawGuard[0] = 1
        (single && specNode != 0) ? SpecSafety.checkDivByZeroExpr(src, tokens, ast, extra, work, specNode: specNode, node: st, depth: 0) : 0
    }

    /// Walks straight-line statements in `bodyNode`, checking div-by-zero, signed `INT_MIN / -1`, bitwidth shift poison, and unguarded dynamic `Span` indexing.
    pub static fun checkMultiStmtBodySafety(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, bodyNode: u32, _ env: Span<u64>, specNode: u32) -> u32 {
        let off = AstArena.nodeA(ast, bodyNode) as usize
        let cnt = AstArena.nodeB(ast, bodyNode) as usize
        if cnt == 0 || off >= extra.count { return 0 }
        var work = Span<u64>(stack: 516)
        SpecEnv.copyEnv(env, &work)
        var sawGuard = Span<u8>(stack: 1)
        var errs: u32 = 0
        let lim: usize = cnt <= 128 ? cnt : 128
        for i in 0..lim { if off +% i < extra.count { errs +%= SpecSafety.evalMultiStmtStep(src, tokens, ast, extra, st: extra[off +% i], specNode: specNode, single: cnt == 1, &work, &sawGuard) } }
        errs
    }

    /// Checks static safety obligations (constant Span OOB, call-site `requires`, div-by-zero, slice bounds, sub-span aliasing, shift/div/overflow poison) on `bodyNode`.
    pub static fun checkBodySafety(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, bodyNode: u32, _ env: Span<u64>, specNode: u32
    ) -> u32 {
        var spanCaps = Span<u64>(stack: 516)
        spanCaps[0] = 0
        var errs: u32 = SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: bodyNode, &spanCaps, depth: 0)
            +% SpecSafetyExt.checkBlockSlicesAndAliases(src, tokens, ast, extra, bodyNode: bodyNode)
        if moduleRoot != 0 { errs +%= SpecSafety.checkCallSiteRequiresEnv(src, tokens, ast, extra, moduleRoot: moduleRoot, env, node: bodyNode, depth: 0) }
        errs +% SpecSafety.checkMultiStmtBodySafety(src, tokens, ast, extra, bodyNode: bodyNode, env, specNode: specNode)
    }
}

test "SpecSafety detects wraparound intervals and constant OOB bounds cleanly" {
    var lv = Span<u64>(stack: 4)
    var rv = Span<u64>(stack: 4)
    var out = Span<u64>(stack: 4)
    lv[0] = 0
    lv[1] = 255
    lv[2] = 1 << 8
    rv[0] = 1
    rv[1] = 1
    rv[2] = 0
    expect(SpecEnv.evalWrapOverflow(op: 57, lv, rv, &out) && out[0] == 0 && out[1] == 255)
    lv[0] = 100
    lv[2] = 2 | (4 << 8)
    expect(SpecEnv.evalWrapOverflow(op: 57, lv, rv, &out) && out[0] == 0 && out[2] == 18)
    lv[0] = 0
    lv[2] = 2 | (8 << 8)
    expect(SpecEnv.evalWrapOverflow(op: 57, lv, rv, &out) && out[2] == 3)
}
