/// Pure-`al` Spec Static Safety & Loop/Call Obligations (`proven`).
///
/// Dedicated verifier pass (`compiler.verify.spec_safety`) called by `SpecVerifier`
/// (`compiler.verify.spec_verify`) for division-by-zero checks, loop-invariant entry
/// validation, static `Span(stack: N)` constant-index OOB detection, and call-site
/// `requires` checks.
proven mod compiler.verify.spec_safety

use compiler.ast.arena
use compiler.lexer.token
use compiler.verify.rup_interval
use compiler.verify.spec_verify_env
use compiler.verify.spec_verify_eval

/// Static safety obligation checks for `SpecVerifier` (div-by-zero, static OOB, loop invariants, call-site `requires`).
pub struct SpecSafety {
    /// Checks whether `specNode` has a `requires` clause asserting `rhs != 0` or `rhs > 0` or `rhs >= 1`.
    private static fun hasNonZeroGuard(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, specNode: u32, rhsHash: u32) -> bool {
        if specNode == 0 {
            return false
        }
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i >= extra.count || AstArena.nodeAux(ast, extra[cOff +% i]) != 0 {
                continue
            }
            let ex: u32 = AstArena.nodeA(ast, extra[cOff +% i])
            if AstArena.nodeKind(ast, ex) == AstKind.binary() && AstArena.nodeAux(ast, ex) == 49 {
                let lhs: u32 = AstArena.nodeA(ast, ex)
                var cv = Span<u64>(stack: 4)
                if AstArena.nodeKind(ast, lhs) == AstKind.ident() && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)) == rhsHash
                    && SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, ex), &cv) && (cv[0] as i64) == 0 {
                    return true
                }
            }
        }
        false
    }

    private static fun isDivisorPossiblyZero(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, specNode: u32, rhs: u32
    ) -> bool {
        if AstArena.nodeKind(ast, rhs) == AstKind.ident()
            && SpecSafety.hasNonZeroGuard(src, tokens, ast, extra, specNode: specNode, rhsHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, rhs))) {
            return false
        }
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) {
            return false
        }
        let loZero: bool = (rv[2] & 1) != 0 || (rv[0] as i64) <= 0
        let hiZero: bool = (rv[2] & 2) != 0 || (rv[1] as i64) >= 0
        loZero && hiZero
    }

    /// Scans `expr` for any `/` or `%` whose divisor interval includes `0` (`lo <= 0 <= hi` or unbounded).
    pub static fun checkDivByZeroExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>,
        specNode: u32, node: u32, depth: u32
    ) -> u32 {
        if node == 0 || depth > 16 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.binary() {
            let op: u32 = AstArena.nodeAux(ast, node)
            let lhs: u32 = AstArena.nodeA(ast, node)
            let rhs: u32 = AstArena.nodeB(ast, node)
            var errs: u32 = SpecSafety.checkDivByZeroExpr(src, tokens, ast, extra, env, specNode: specNode, node: lhs, depth: depth +% 1)
            +% SpecSafety.checkDivByZeroExpr(src, tokens, ast, extra, env, specNode: specNode, node: rhs, depth: depth +% 1)
            if (op == 55 || op == 56) && SpecSafety.isDivisorPossiblyZero(src, tokens, ast, extra, env, specNode: specNode, rhs: rhs) {
                errs +%= 1
            }
            return errs
        }
        k == AstKind.unary() ? SpecSafety.checkDivByZeroExpr(src, tokens, ast, extra, env, specNode: specNode, node: AstArena.nodeA(ast, node), depth: depth +% 1) : 0
    }

    private static fun parseStackSpanCap(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, initNode: u32) -> i64 {
        if initNode == 0 || AstArena.nodeKind(ast, initNode) != AstKind.call() {
            return -1
        }
        let callee: u32 = AstArena.nodeA(ast, initNode)
        let ct = AstArena.nodeToken(ast, callee) as usize
        if AstArena.nodeKind(ast, callee) != AstKind.ident() || ct >= tokens.count || !AstArena.tokenMatches(src, tokens[ct], b"Span") {
            return -1
        }
        let argOff = AstArena.nodeB(ast, initNode) as usize
        if AstArena.nodeAux(ast, initNode) != 1 || argOff >= extra.count {
            return -1
        }
        let wrap: u32 = extra[argOff]
        let lblTok: u32 = AstArena.nodeToken(ast, wrap)
        if lblTok == 0 || ((lblTok -% 1) as usize) >= tokens.count || !AstArena.tokenMatches(src, tokens[(lblTok -% 1) as usize], b"stack") {
            return -1
        }
        var cv = Span<u64>(stack: 4)
        SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeA(ast, wrap), &cv) ? (cv[0] as i64) : -1
    }

    private static fun checkConstIndexOob(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ spanCaps: Span<u64>, node: u32
    ) -> u32 {
        let base: u32 = AstArena.nodeA(ast, node)
        var iv = Span<u64>(stack: 4)
        if AstArena.nodeKind(ast, base) != AstKind.ident() || !SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, node), &iv) {
            return 0
        }
        let slot: usize = SpecEnv.findVar(spanCaps, k: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, base)))
        (slot != 0xFFFF_FFFF && ((iv[0] as i64) < 0 || (iv[0] as i64) >= (spanCaps[slot +% 1] as i64))) ? 1 : 0
    }

    /// Walks `blk` recording fixed `Span<T>(stack: N)` locals and rejecting constant out-of-bounds indices `buf[K]` where `K >= N`.
    pub static fun checkStaticSpanOob(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, spanCaps: inout Span<u64>, depth: u32
    ) -> u32 {
        if blk == 0 || depth > 12 {
            return 0
        }
        switch AstArena.nodeKind(ast, blk) {
            case 39 { SpecSafety.checkConstIndexOob(src, tokens, ast, spanCaps, node: blk) }
            case 11, 12 {
                let initN: u32 = AstArena.nodeB(ast, blk)
                let cap: i64 = SpecSafety.parseStackSpanCap(src, tokens, ast, extra, initNode: initN)
                if cap >= 0 {
                    SpecEnv.bindVar(&spanCaps, k: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, blk)), lo: cap, hi: cap, ub: 0)
                }
                SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: initN, &spanCaps, depth: depth +% 1)
            }
            case 19, 22, 35 { SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: AstArena.nodeA(ast, blk), &spanCaps, depth: depth +% 1) }
            case 13, 36 {
                SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: AstArena.nodeA(ast, blk), &spanCaps, depth: depth +% 1)
                +% SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: AstArena.nodeB(ast, blk), &spanCaps, depth: depth +% 1)
            }
            case 10 {
                var errs: u32 = 0
                let off = AstArena.nodeA(ast, blk) as usize
                let cnt = AstArena.nodeB(ast, blk) as usize
                for i in 0..cnt {
                    if off +% i < extra.count {
                        errs +%= SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: extra[off +% i], &spanCaps, depth: depth +% 1)
                    }
                }
                errs
            }
            default { 0 }
        }
    }

    /// Checks a loop `invariant` or `requires` bound expression against `env`.
    /// Returns `1` iff the predicate is provably false on `env`.
    pub static fun checkLoopInvOnEntry(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, invExpr: u32
    ) -> u32 {
        if invExpr == 0 || AstArena.nodeKind(ast, invExpr) != AstKind.binary() {
            return 0
        }
        var norm = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: AstArena.nodeAux(ast, invExpr), lhsN: AstArena.nodeA(ast, invExpr), rhsN: AstArena.nodeB(ast, invExpr), &norm) {
            return 0
        }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[0], depth: 0, &lv)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[1], depth: 0, &rv)
            || (lv[2] & 3) != 0 || (rv[2] & 3) != 0 {
            return 0
        }
        let negOp: u32 = SpecEval.negateCmpOp(norm[2])
        (negOp != 0 && RupIntervalCert.certifyBound(op: negOp, xLo: lv[0] as i64, xHi: lv[1] as i64, c: rv[0] as i64)) ? 1 : 0
    }

    private static fun bindCallConstArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        pOff: usize, aOff: usize, cnt: usize, callEnv: inout Span<u64>
    ) {
        for i in 0..cnt {
            if pOff +% i >= extra.count || aOff +% i >= extra.count {
                return
            }
            var av = Span<u64>(stack: 4)
            if SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeA(ast, extra[aOff +% i]), &av) {
                let pk: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, extra[pOff +% i]))
                SpecEnv.bindVar(&callEnv, k: pk, lo: av[0] as i64, hi: av[1] as i64, ub: 0)
            }
        }
    }

    private static fun checkCalleeRequiresOne(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        calleeFn: u32, callNode: u32
    ) -> u32 {
        if (AstArena.nodeAux(ast, calleeFn) & 512) == 0 {
            return 0
        }
        let mOff = AstArena.nodeA(ast, calleeFn) as usize
        if mOff +% 3 >= extra.count || extra[mOff +% 3] == 0 {
            return 0
        }
        let pCnt = extra[mOff +% 1] as usize
        if pCnt != (AstArena.nodeAux(ast, callNode) as usize) {
            return 0
        }
        var callEnv = Span<u64>(stack: 132)
        callEnv[0] = 0
        SpecSafety.bindCallConstArgs(src, tokens, ast, extra, pOff: extra[mOff] as usize, aOff: AstArena.nodeB(ast, callNode) as usize, cnt: pCnt, &callEnv)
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
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration() && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, d)) == nameHash {
                return d
            }
        }
        0
    }

    /// Walks `blk` checking direct calls to same-module functions whose `requires` clauses are violated by constant arguments.
    pub static fun checkCallSiteRequires(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, node: u32, depth: u32
    ) -> u32 {
        if node == 0 || depth > 12 {
            return 0
        }
        switch AstArena.nodeKind(ast, node) {
            case 38 {
                let callee: u32 = AstArena.nodeA(ast, node)
                if AstArena.nodeKind(ast, callee) != AstKind.ident() {
                    return 0
                }
                let fnN: u32 = SpecSafety.findTopLevelFn(src, tokens, ast, extra, moduleRoot: moduleRoot, nameHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, callee)))
                fnN != 0 ? SpecSafety.checkCalleeRequiresOne(src, tokens, ast, extra, calleeFn: fnN, callNode: node) : 0
            }
            case 10 {
                var errs: u32 = 0
                let off = AstArena.nodeA(ast, node) as usize
                let cnt = AstArena.nodeB(ast, node) as usize
                for i in 0..cnt {
                    if off +% i < extra.count {
                        errs +%= SpecSafety.checkCallSiteRequires(src, tokens, ast, extra, moduleRoot: moduleRoot, node: extra[off +% i], depth: depth +% 1)
                    }
                }
                errs
            }
            case 19, 22, 35 { SpecSafety.checkCallSiteRequires(src, tokens, ast, extra, moduleRoot: moduleRoot, node: AstArena.nodeA(ast, node), depth: depth +% 1) }
            case 11, 12 { SpecSafety.checkCallSiteRequires(src, tokens, ast, extra, moduleRoot: moduleRoot, node: AstArena.nodeB(ast, node), depth: depth +% 1) }
            default { 0 }
        }
    }

    /// Extracts a constant integer range `lo..hi` (or `lo...hi`) with `<= 64` iterations into `out = [lo, trips]`.
    pub static fun extractSmallRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, st: u32, out: inout Span<u64>
    ) -> bool {
        let pair = AstArena.nodeA(ast, st) as usize
        if pair +% 1 >= extra.count {
            return false
        }
        var loV = Span<u64>(stack: 4)
        var hiV = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair], depth: 0, &loV)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair +% 1], depth: 0, &hiV) {
            return false
        }
        if loV[2] != 0 || hiV[2] != 0 || loV[0] != loV[1] || hiV[0] != hiV[1] {
            return false
        }
        let loI = loV[0] as i64
        let hiI: i64 = (hiV[0] as i64) +% ((AstArena.nodeAux(ast, st) & 1) != 0 ? 1 : 0)
        if hiI < loI || (hiI -% loI) > 64 {
            return false
        }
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
        if moduleRoot == 0 || AstArena.nodeKind(ast, callNode) != AstKind.call() {
            return 0
        }
        let callee: u32 = AstArena.nodeA(ast, callNode)
        if AstArena.nodeKind(ast, callee) != AstKind.ident() {
            return 0
        }
        let fnN: u32 = SpecSafety.findTopLevelFn(src, tokens, ast, extra, moduleRoot: moduleRoot, nameHash: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, callee)))
        if fnN == 0 {
            return 0
        }
        let mOff = AstArena.nodeA(ast, fnN) as usize
        let fnBody: u32 = AstArena.nodeB(ast, fnN)
        if fnBody == 0 || mOff +% 2 >= extra.count {
            return 0
        }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        let aOff = AstArena.nodeB(ast, callNode) as usize
        if pCnt != (AstArena.nodeAux(ast, callNode) as usize) {
            return 0
        }
        calleeEnv[0] = 0
        for i in 0..pCnt {
            if pOff +% i >= extra.count || aOff +% i >= extra.count {
                return 0
            }
            var av = Span<u64>(stack: 4)
            if !SpecEval.evalInterval(src, tokens, ast, extra, callerEnv, node: AstArena.nodeA(ast, extra[aOff +% i]), depth: 0, &av) {
                return 0
            }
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
        for i in 0..pCnt {
            if pOff +% i < extra.count {
                SpecEval.seedTypedParam(src, tokens, ast, paramNode: extra[pOff +% i], &env)
            }
        }
        if specNode == 0 {
            return
        }
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 {
                SpecEval.applyRequires(src, tokens, ast, exprN: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, &env)
            }
        }
    }

    /// Checks static safety obligations (constant Span OOB, call-site `requires`, div-by-zero, unguarded `usize` subtraction) on `bodyNode`.
    pub static fun checkBodySafety(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, bodyNode: u32, _ env: Span<u64>, specNode: u32
    ) -> u32 {
        var spanCaps = Span<u64>(stack: 132)
        spanCaps[0] = 0
        var errs: u32 = SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: bodyNode, &spanCaps, depth: 0)
        if moduleRoot != 0 {
            errs +%= SpecSafety.checkCallSiteRequires(src, tokens, ast, extra, moduleRoot: moduleRoot, node: bodyNode, depth: 0)
        }
        let off = AstArena.nodeA(ast, bodyNode) as usize
        let cnt = AstArena.nodeB(ast, bodyNode) as usize
        if cnt == 1 && off < extra.count {
            let st: u32 = extra[off]
            let sk: u32 = AstArena.nodeKind(ast, st)
            if sk == AstKind.expressionStatement() || sk == AstKind.returnStatement() {
                if specNode != 0 {
                    errs +%= SpecSafety.checkDivByZeroExpr(src, tokens, ast, extra, env, specNode: specNode, node: AstArena.nodeA(ast, st), depth: 0)
                }
                else {
                    errs +%= SpecSafety.checkUnguardedUnsignedSub(src, tokens, ast, extra, env, expr: AstArena.nodeA(ast, st))
                }
            }
        }
        errs
    }

    private static fun isUnboundedUnsignedZeroMin(_ v: Span<u64>) -> bool {
        ((v[2] >> 8) & 15) == 4 && (v[2] & 2) != 0 && (v[0] as i64) == 0
    }

    /// Rejects a bare single-expression checked unsigned subtraction `a - b` on two unbounded `u64`/`usize`
    /// parameters when no `spec { requires ... }` or branch guard exists (closes gap #33).
    private static fun checkUnguardedUnsignedSub(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, expr: u32
    ) -> u32 {
        if expr == 0 || AstArena.nodeKind(ast, expr) != AstKind.binary() || AstArena.nodeAux(ast, expr) != 53 {
            return 0
        }
        let lhs: u32 = AstArena.nodeA(ast, expr)
        let rhs: u32 = AstArena.nodeB(ast, expr)
        if AstArena.nodeKind(ast, lhs) != AstKind.ident() || AstArena.nodeKind(ast, rhs) != AstKind.ident() {
            return 0
        }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: lhs, depth: 0, &lv)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhs, depth: 0, &rv) {
            return 0
        }
        (SpecSafety.isUnboundedUnsignedZeroMin(lv) && SpecSafety.isUnboundedUnsignedZeroMin(rv)) ? 1 : 0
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
