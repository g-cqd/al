/// `al` Spec Interval Evaluator & Precondition Narrowing (`proven`).
///
/// Evaluates expressions over `SpecEnv` intervals (literals, variables, checked/wrapping arithmetic,
/// constant masks, shifts, ternaries) and extracts variable bounds from `requires` clauses.
proven mod compiler.verify.spec_verify_eval

use compiler.ast.arena
use compiler.lexer.token
use compiler.verify.rup_interval
use compiler.verify.spec_math_alg
use compiler.verify.spec_verify_env

/// Expression interval evaluation, `requires` narrowing, and typed-parameter seeding for `SpecVerifier`.
pub struct SpecEval {
    /// Delegates token hashing, variable lookup, binding, copy, join, and arithmetic combinators to `SpecEnv`.
    pub static fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, _ tokIdx: u32) -> u32 { SpecEnv.hashTok(src, tokens, tokIdx) }
    pub static fun findVar(_ env: Span<u64>, k: u32) -> usize { SpecEnv.findVar(env, k: k) }
    pub static fun bindVar(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) { SpecEnv.bindVar(&env, k: k, lo: lo, hi: hi, ub: ub) }
    pub static fun pushVar(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) -> bool { SpecEnv.pushVar(&env, k: k, lo: lo, hi: hi, ub: ub) }
    pub static fun copyEnv(_ srcEnv: Span<u64>, dstEnv: inout Span<u64>) { SpecEnv.copyEnv(srcEnv, &dstEnv) }
    pub static fun joinEnvs(env: inout Span<u64>, _ envT: Span<u64>, _ envE: Span<u64>) { SpecEnv.joinEnvs(&env, envT, envE) }
    pub static fun hasEmptyInterval(_ env: Span<u64>) -> bool { SpecEnv.hasEmptyInterval(env) }
    pub static fun mergeRet(out: inout Span<u64>, hasIn: bool, _ tmp: Span<u64>) -> bool { SpecMathAlg.mergeRetExact(&out, hasIn: hasIn, tmp) }
    pub static fun combineAddSub(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool { SpecEnv.combineAddSub(op: op, aLo: aLo, aHi: aHi, bLo: bLo, bHi: bHi, &out) }
    pub static fun combineMul(isWrap: bool, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool { SpecEnv.combineMul(isWrap: isWrap, aLo: aLo, aHi: aHi, bLo: bLo, bHi: bHi, &out) }

    private static fun isMaskConst(_ rv: Span<u64>) -> bool { rv[2] == 0 && (rv[0] as i64) == (rv[1] as i64) && (rv[0] as i64) >= 0 && (rv[0] as i64) <= 0x7FFF_FFFF }
    private static fun isSameIdentPair(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, a: u32, b: u32) -> bool { AstArena.nodeKind(ast, a) == AstKind.ident && AstArena.nodeKind(ast, b) == AstKind.ident && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, a)) == SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, b)) }

    private static fun evalMaskAnd(lOk: bool, _ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>) -> bool {
        let mask = rv[0] as i64
        out[0] = 0
        out[1] = rv[0]
        // Exact `[0, mask]` iff `mask` is a contiguous all-ones bitmask `(mask & (mask + 1)) == 0`
        // (e.g. `7`, `15`, `255`) and LHS spans `[0, >= mask]`; non-contiguous masks like `13` (`0b1101`)
        // omit intermediate values (e.g. bit 1 is always 0) so `out[2]` must keep the inexact bit (`4`).
        let isPow2M1: bool = mask >= 0 && ((mask & (mask +% 1)) == 0)
        let exactMask: bool = isPow2M1 && lOk && (lv[2] & 3) == 0 && (lv[0] as i64) == 0 && (lv[1] as i64) >= mask
        out[2] = exactMask ? 0 : 4
        true
    }

    private static fun depInexactBit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhsN: u32, rhsN: u32, _ lv: Span<u64>, _ rv: Span<u64>
    ) -> u64 {
        let bothSimple: bool = AstArena.nodeKind(ast, lhsN) == AstKind.ident
            && AstArena.nodeKind(ast, rhsN) == AstKind.ident
            && !SpecEval.isSameIdentPair(src, tokens, ast, lhsN, rhsN)
        let bothVary: bool = lv[0] != lv[1] && rv[0] != rv[1]
        ((lv[2] | rv[2]) & 4) | ((bothVary && !bothSimple) ? 4 : 0)
    }

    private static fun tryWrapOrMask(op: u32, lOk: bool, rOk: bool, _ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>) -> bool {
        if op == 65 && rOk && SpecEval.isMaskConst(rv) { return SpecEval.evalMaskAnd(lOk: lOk, lv, rv, &out) }
        if op == 65 && lOk && SpecEval.isMaskConst(lv) { return SpecEval.evalMaskAnd(lOk: rOk, rv, lv, &out) }
        (op == 57 || op == 58 || op == 59) && lOk && rOk && SpecEnv.evalWrapOverflow(op: op, lv, rv, &out)
    }

    /// Evaluates a binary arithmetic/bitwise/shift expression interval into `out`.
    pub static fun evalBinaryInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        let op: u32 = AstArena.nodeAux(ast, node)
        let lhsN: u32 = AstArena.nodeA(ast, node)
        let rhsN: u32 = AstArena.nodeB(ast, node)
        let lOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: lhsN, depth: depth +% 1, &lv)
        let rOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhsN, depth: depth +% 1, &rv)
        if SpecMathAlg.evalDiffSubInterval(src, tokens, ast, env, op: op, lhsN: lhsN, rhsN: rhsN, lOk: lOk, rOk: rOk, lv, rv, &out) { return true }
        if SpecMathAlg.evalSquareInterval(src, tokens, ast, op: op, lhsN: lhsN, rhsN: rhsN, lOk: lOk, lv, &out) { return true }
        if SpecEval.tryWrapOrMask(op: op, lOk: lOk, rOk: rOk, lv, rv, &out) { return true }
        if SpecMathAlg.evalBitOrModInterval(op: op, lOk: lOk, rOk: rOk, lv, rv, &out) { return true }
        if !lOk || !rOk || (lv[2] & 3) != 0 || (rv[2] & 3) != 0 { return false }
        let inexact: u64 = SpecEval.depInexactBit(src, tokens, ast, lhsN: lhsN, rhsN: rhsN, lv, rv)
        if SpecMathAlg.evalGuardedWrapAddSub(op: op, lv, rv, inexact: inexact, &out) { return true }
        if SpecEnv.combineAddSub(op: op, aLo: lv[0] as i64, aHi: lv[1] as i64, bLo: rv[0] as i64, bHi: rv[1] as i64, &out)
            || SpecEnv.combineMulDivShift(op: op, aLo: lv[0] as i64, aHi: lv[1] as i64, bLo: rv[0] as i64, bHi: rv[1] as i64, &out) {
            out[2] |= inexact
            return true
        }
        false
    }

    private static fun shouldPropagateSignedWrapTernary(_ ast: Span<u32>, node: u32, _ tv: Span<u64>, _ ev: Span<u64>) -> bool {
        if ((tv[2] & 3) != 3 && (ev[2] & 3) != 3) || (tv[2] & 4) != 0 || (ev[2] & 4) != 0 { return false }
        let condN: u32 = AstArena.nodeA(ast, node)
        AstArena.nodeKind(ast, condN) == AstKind.binary && AstArena.nodeAux(ast, condN) == 45
    }

    private static fun applyNegatedTernaryCond(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, env: inout Span<u64>) {
        if condN == 0 { return }
        let ck: u32 = AstArena.nodeKind(ast, condN)
        if ck == AstKind.unary && AstArena.nodeAux(ast, condN) == 71 { SpecEval.applyRequires(src, tokens, ast, exprN: AstArena.nodeA(ast, condN), depth: 0, &env)
            return }
        if ck != AstKind.binary { return }
        let op: u32 = AstArena.nodeAux(ast, condN)
        if op == 68 { SpecEval.applyNegatedTernaryCond(src, tokens, ast, condN: AstArena.nodeA(ast, condN), &env)
            SpecEval.applyNegatedTernaryCond(src, tokens, ast, condN: AstArena.nodeB(ast, condN), &env)
            return }
        let negOp: u32 = SpecEval.negateCmpOp(op)
        if negOp != 0 { SpecEval.applyOneRequireCmp(src, tokens, ast, op: negOp, lhs: AstArena.nodeA(ast, condN), rhs: AstArena.nodeB(ast, condN), &env) }
    }

    private static fun isSimpleExactCmp(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ env: Span<u64>, condN: u32) -> bool {
        if condN == 0 || AstArena.nodeKind(ast, condN) != AstKind.binary || SpecEval.negateCmpOp(AstArena.nodeAux(ast, condN)) == 0 { return false }
        var norm = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: AstArena.nodeAux(ast, condN), lhsN: AstArena.nodeA(ast, condN), rhsN: AstArena.nodeB(ast, condN), &norm) || AstArena.nodeKind(ast, norm[0]) != AstKind.ident { return false }
        let b: usize = SpecEnv.findVar(env, k: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, norm[0])))
        b != 0xFFFF_FFFF && (env[b +% 3] & 4) == 0
    }

    private static fun evalTernaryNarrowed(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, pair: usize, depth: u32, out: inout Span<u64>
    ) -> bool {
        let condN: u32 = AstArena.nodeA(ast, node)
        var envT = Span<u64>(stack: 516)
        var envE = Span<u64>(stack: 516)
        SpecEnv.copyEnv(env, &envT)
        SpecEnv.copyEnv(env, &envE)
        SpecEval.applyRequires(src, tokens, ast, exprN: condN, depth: 0, &envT)
        SpecEval.applyNegatedTernaryCond(src, tokens, ast, condN: condN, &envE)
        let tDead: bool = SpecEnv.hasEmptyInterval(envT)
        let eDead: bool = SpecEnv.hasEmptyInterval(envE)
        if tDead && eDead { return false }
        var tv = Span<u64>(stack: 4)
        var ev = Span<u64>(stack: 4)
        if tDead { return SpecEval.evalInterval(src, tokens, ast, extra, envE, node: extra[pair +% 1], depth: depth +% 1, &ev) && SpecMathAlg.copyInterval(ev, &out) }
        if eDead { return SpecEval.evalInterval(src, tokens, ast, extra, envT, node: extra[pair], depth: depth +% 1, &tv) && SpecMathAlg.copyInterval(tv, &out) }
        if !SpecEval.evalInterval(src, tokens, ast, extra, envT, node: extra[pair], depth: depth +% 1, &tv) || !SpecEval.evalInterval(src, tokens, ast, extra, envE, node: extra[pair +% 1], depth: depth +% 1, &ev) { return false }
        SpecMathAlg.joinTernaryArms(tv, ev, isIdentCond: AstArena.nodeKind(ast, condN) == AstKind.ident, isSimpleExactCond: SpecEval.isSimpleExactCmp(src, tokens, ast, env, condN: condN), propSignedWrap: SpecEval.shouldPropagateSignedWrapTernary(ast, node: node, tv, ev), &out)
    }

    /// Evaluates a ternary expression `c ? t : e` by narrowing and joining both arm intervals.
    pub static fun evalTernaryInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        let pair = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count { return false }
        if depth <= 10 { return SpecEval.evalTernaryNarrowed(src, tokens, ast, extra, env, node: node, pair: pair, depth: depth, &out) }
        var tv = Span<u64>(stack: 4)
        var ev = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair], depth: depth +% 1, &tv) || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair +% 1], depth: depth +% 1, &ev) { return false }
        SpecMathAlg.joinTernaryArms(tv, ev, isIdentCond: AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.ident, isSimpleExactCond: false, propSignedWrap: SpecEval.shouldPropagateSignedWrapTernary(ast, node: node, tv, ev), &out)
    }

    private static fun evalCastInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        var sv = Span<u64>(stack: 4)
        let tyN: u32 = AstArena.nodeB(ast, node)
        let ti = tyN != 0 ? (AstArena.nodeToken(ast, tyN) as usize) : 0xFFFF_FFFF
        if ti >= tokens.count || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1, &sv) { return false }
        SpecMathAlg.evalIntCastInterval(src, dstTok: tokens[ti], sv, &out)
    }

    /// Computes the prophetic `old(x)` snapshot key for variable key `k`.
    pub static fun oldVarKey(_ k: u32) -> u32 { k ^ 0x6F6C_645F }

    /// Snapshots all current pre-state variable bindings in `baseEnv` into `dstEnv` under `oldVarKey(k)`.
    pub static fun snapshotOldVars(_ baseEnv: Span<u64>, dstEnv: inout Span<u64>) {
        if baseEnv.count < 4 { return }
        let n = baseEnv[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 >= baseEnv.count { break }
            let k = baseEnv[b] as u32
            if k != 0x0A37_7624 {
                SpecEnv.bindVar(&dstEnv, k: SpecEval.oldVarKey(k), lo: baseEnv[b +% 1] as i64, hi: baseEnv[b +% 2] as i64, ub: baseEnv[b +% 3] as u32)
            }
        }
    }

    private static fun evalOldCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, out: inout Span<u64>
    ) -> bool {
        if AstArena.nodeAux(ast, node) != 1 { return false }
        let callee: u32 = AstArena.nodeA(ast, node)
        if callee == 0 || AstArena.nodeKind(ast, callee) != AstKind.ident { return false }
        let ctok = AstArena.nodeToken(ast, callee) as usize
        if ctok >= tokens.count || !AstArena.tokenMatches(src, tokens[ctok], b"old") { return false }
        let argOff = AstArena.nodeB(ast, node) as usize
        if argOff >= extra.count { return false }
        let argN: u32 = AstArena.nodeKind(ast, extra[argOff]) == AstKind.callArgument ? AstArena.nodeA(ast, extra[argOff]) : extra[argOff]
        if argN == 0 || AstArena.nodeKind(ast, argN) != AstKind.ident { return false }
        let k: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, argN))
        let b: usize = SpecEnv.findVar(env, k: SpecEval.oldVarKey(k))
        if b == 0xFFFF_FFFF { return false }
        out[0] = env[b +% 1]
        out[1] = env[b +% 2]
        out[2] = env[b +% 3]
        true
    }

    /// Tag bit (`0x1_0000`) on `env[b + 3]` marking a `self.<field>` slot, and (`0x2_0000`) marking `havocedByAwait`.
    pub static var selfFieldTag: u32 { 0x1_0000 }
    pub static var awaitHavocTag: u32 { 0x2_0000 }

    /// Computes a collision-free key for either an `ident` (`isSelfOut[0]=0`) or `self.<field>` (`isSelfOut[0]=1`).
    pub static fun varOrSelfKey(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, isSelfOut: inout Span<u8>
    ) -> u32 {
        isSelfOut[0] = 0
        if node == 0 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident { return SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node)) }
        if k == AstKind.member {
            let base: u32 = AstArena.nodeA(ast, node)
            if base != 0 && AstArena.nodeKind(ast, base) == AstKind.ident {
                let bt = AstArena.nodeToken(ast, base) as usize
                if bt < tokens.count && AstArena.tokenMatches(src, tokens[bt], b"self") {
                    isSelfOut[0] = 1
                    return SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node)) ^ 0x5345_4C46
                }
            }
        }
        0
    }

    /// Havocs every cached `self.<field>` binding in `env` across an `await` suspension point (`AL-BUG-16`).
    pub static fun havocSelfFields(env: inout Span<u64>) {
        if env.count < 4 { return }
        let n = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 >= env.count { break }
            if (env[b +% 3] & 0x1_0000) != 0 {
                env[b +% 1] = 0
                env[b +% 2] = 0
                env[b +% 3] = (env[b +% 3] & 0x1_0F00) | 7 | 0x2_0000
            }
        }
    }

    private static fun checkCallArgsAwait(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32
    ) -> bool {
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        for i in 0..argc {
            if argOff +% i < extra.count && SpecEval.exprContainsAwait(src, tokens, ast, extra, node: extra[argOff +% i], depth: depth +% 1) { return true }
        }
        false
    }

    /// Returns `true` iff `node` contains an `await` suspension expression (`AstKind.tryExpression` with token `"await"`).
    pub static fun exprContainsAwait(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32
    ) -> bool {
        if node == 0 || depth > 48 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.tryExpression {
            let tt = AstArena.nodeToken(ast, node) as usize
            return (tt < tokens.count && AstArena.tokenMatches(src, tokens[tt], b"await"))
                || SpecEval.exprContainsAwait(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
        }
        if k == AstKind.binary {
            return SpecEval.exprContainsAwait(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
                || SpecEval.exprContainsAwait(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1)
        }
        if k == AstKind.unary || k == AstKind.castExpression || k == AstKind.callArgument {
            return SpecEval.exprContainsAwait(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
        }
        k == AstKind.call && SpecEval.checkCallArgsAwait(src, tokens, ast, extra, node: node, depth: depth)
    }

    private static fun evalIdentOrMemberInterval(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ env: Span<u64>, node: u32, out: inout Span<u64>) -> bool {
        var isSelf = Span<u8>(stack: 1)
        let key: u32 = SpecEval.varOrSelfKey(src, tokens, ast, node: node, &isSelf)
        let b: usize = key != 0 ? SpecEnv.findVar(env, k: key) : 0xFFFF_FFFF
        if b == 0xFFFF_FFFF { return false }
        out[0] = env[b +% 1]
        out[1] = env[b +% 2]
        out[2] = env[b +% 3]
        true
    }

    private static fun evalUnaryNegNode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        var sv = Span<u64>(stack: 4)
        AstArena.nodeAux(ast, node) == 53 && SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1, &sv) && SpecMathAlg.evalUnaryNeg(sv, &out)
    }

    /// Evaluates any supported expression AST node (including `self.<field>` and prophetic `old(x)`) into `out = [lo, hi, flags]`.
    pub static fun evalInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        if node == 0 || depth > 48 { return false }
        if SpecEnv.evalIntLit(src, tokens, ast, node: node, &out) { return true }
        switch AstArena.nodeKind(ast, node) {
            case 34, 40 { SpecEval.evalIdentOrMemberInterval(src, tokens, ast, env, node: node, &out) }
            case 35 { SpecEval.evalUnaryNegNode(src, tokens, ast, extra, env, node: node, depth: depth, &out) }
            case 36 { SpecEval.evalBinaryInterval(src, tokens, ast, extra, env, node: node, depth: depth, &out) }
            case 37 { SpecEval.evalTernaryInterval(src, tokens, ast, extra, env, node: node, depth: depth, &out) }
            case 38 { SpecEval.evalOldCall(src, tokens, ast, extra, env, node: node, &out) }
            case 41 { SpecEval.evalCastInterval(src, tokens, ast, extra, env, node: node, depth: depth, &out) }
            default { false }
        }
    }

    pub static fun negateCmpOp(_ op: u32) -> u32 { op == 45 ? 51 : (op == 50 ? 46 : (op == 46 ? 50 : (op == 51 ? 45 : (op == 48 ? 49 : (op == 49 ? 48 : 0))))) }

    pub static fun isConstNode(_ ast: Span<u32>, node: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        (k == AstKind.intLiteral && AstArena.nodeAux(ast, node) == 0)
            || (k == AstKind.unary && AstArena.nodeAux(ast, node) == 53 && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.intLiteral && AstArena.nodeAux(ast, AstArena.nodeA(ast, node)) == 0)
    }

    pub static fun normalizeConstBound(_ ast: Span<u32>, op: u32, lhsN: u32, rhsN: u32, norm: inout Span<u32>) -> bool {
        if SpecEval.isConstNode(ast, node: rhsN) { norm[0] = lhsN
            norm[1] = rhsN
            norm[2] = op
            return true }
        if SpecEval.isConstNode(ast, node: lhsN) { norm[0] = rhsN
            norm[1] = lhsN
            norm[2] = SpecEval.flipCmpOp(op)
            return true }
        false
    }

    private static fun checkDisjunctBound(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, op: u32, lhsN: u32, rhsN: u32) -> u32 {
        var norm = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: op, lhsN: lhsN, rhsN: rhsN, &norm) { return 0 }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[0], depth: 0, &lv) || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[1], depth: 0, &rv) || (lv[2] & 3) != 0 || (rv[2] & 3) != 0 { return 0 }
        let negOp: u32 = SpecEval.negateCmpOp(norm[2])
        (negOp != 0 && RupIntervalCert.certifyBound(op: negOp, xLo: lv[0] as i64, xHi: lv[1] as i64, c: rv[0] as i64)) ? 1 : 0
    }

    private static fun hasUncoveredOrGap(opA: u32, opB: u32, cA: i64, cB: i64, xLo: i64, xHi: i64) -> bool {
        if (opA != 50 && opA != 45) || (opB != 51 && opB != 46) { return false }
        let gapLo: i64 = opA == 50 ? (cA +% 1) : cA
        let gapHi: i64 = opB == 51 ? (cB -% 1) : cB
        gapLo <= gapHi && xLo <= gapLo && xHi >= gapLo
    }

    private static fun isTwoDisjunctsRefuted(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, a: u32, b: u32) -> bool {
        if AstArena.nodeKind(ast, a) != AstKind.binary || AstArena.nodeKind(ast, b) != AstKind.binary { return false }
        var na = Span<u32>(stack: 4)
        var nb = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: AstArena.nodeAux(ast, a), lhsN: AstArena.nodeA(ast, a), rhsN: AstArena.nodeB(ast, a), &na) || !SpecEval.normalizeConstBound(ast, op: AstArena.nodeAux(ast, b), lhsN: AstArena.nodeA(ast, b), rhsN: AstArena.nodeB(ast, b), &nb) || !SpecEval.isSameIdentPair(src, tokens, ast, na[0], nb[0]) { return false }
        var lv = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        var cb = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: na[0], depth: 0, &lv) || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: na[1], depth: 0, &ca) || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: nb[1], depth: 0, &cb) || (lv[2] & 7) != 0 { return false }
        SpecEval.hasUncoveredOrGap(opA: na[2], opB: nb[2], cA: ca[0] as i64, cB: cb[0] as i64, xLo: lv[0] as i64, xHi: lv[1] as i64)
    }

    pub static fun checkDisjunctionRefuted(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, a: u32, b: u32, depth: u32) -> u32 {
        let e1: u32 = SpecEval.checkDisjunctImpossible(src, tokens, ast, extra, env, exprN: a, depth: depth)
        let e2: u32 = SpecEval.checkDisjunctImpossible(src, tokens, ast, extra, env, exprN: b, depth: depth)
        if e1 != 0 && e2 != 0 { return 1 }
        SpecEval.isTwoDisjunctsRefuted(src, tokens, ast, extra, env, a: a, b: b) ? 1 : 0
    }

    pub static fun checkDisjunctImpossible(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, exprN: u32, depth: u32) -> u32 {
        guard exprN != 0 && depth <= 32 else { return 0 }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral { return AstArena.nodeAux(ast, exprN) == 0 ? 1 : 0 }
        guard k == AstKind.binary else { return 0 }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        if op == 68 {
            return (SpecEval.checkDisjunctImpossible(src, tokens, ast, extra, env, exprN: AstArena.nodeA(ast, exprN), depth: depth +% 1) != 0 && SpecEval.checkDisjunctImpossible(src, tokens, ast, extra, env, exprN: AstArena.nodeB(ast, exprN), depth: depth +% 1) != 0) ? 1 : 0
        }
        SpecEval.checkDisjunctBound(src, tokens, ast, extra, env, op: op, lhsN: AstArena.nodeA(ast, exprN), rhsN: AstArena.nodeB(ast, exprN))
    }

    /// Flips directional comparison opcodes (`<` <-> `>`, `<=` <-> `>=`).
    pub static fun flipCmpOp(_ op: u32) -> u32 { op == 45 ? 46 : (op == 46 ? 45 : (op == 50 ? 51 : (op == 51 ? 50 : op))) }

    private static fun applyOneRequireCmp(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, env: inout Span<u64>) {
        var cval = Span<u64>(stack: 4)
        var isSelf = Span<u8>(stack: 1)
        var k: u32 = 0
        var effOp: u32 = op
        if SpecEnv.evalIntLit(src, tokens, ast, node: rhs, &cval) { k = SpecEval.varOrSelfKey(src, tokens, ast, node: lhs, &isSelf) }
        else if SpecEnv.evalIntLit(src, tokens, ast, node: lhs, &cval) { k = SpecEval.varOrSelfKey(src, tokens, ast, node: rhs, &isSelf)
            effOp = SpecEval.flipCmpOp(op) }
        if k == 0 { SpecMathAlg.applyTwoVarDiffRequire(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, &env)
            return }
        let c = cval[0] as i64
        switch effOp {
            case 48 { SpecEnv.narrowVar(&env, k: k, nLo: c, nHi: c, nUb: 0) }
            case 51 { SpecEnv.narrowVar(&env, k: k, nLo: c, nHi: 0, nUb: 2) }
            case 46 { if c < (9_223_372_036_854_775_807 as i64) { SpecEnv.narrowVar(&env, k: k, nLo: c +% 1, nHi: 0, nUb: 2) } }
            case 50 { SpecEnv.narrowVar(&env, k: k, nLo: 0, nHi: c, nUb: 1) }
            case 45 { SpecEnv.narrowVar(&env, k: k, nLo: 0, nHi: c -% 1, nUb: 1) }
            default {}
        }
        if isSelf[0] != 0 { let sb: usize = SpecEnv.findVar(env, k: k)
            if sb != 0xFFFF_FFFF && sb +% 3 < env.count { env[sb +% 3] = (env[sb +% 3] | 0x1_0000) & (~(0x2_0000 as u64)) } }
    }

    private static fun applyEqDisjRequires(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, rhs: u32, env: inout Span<u64>) {
        if AstArena.nodeKind(ast, lhs) != AstKind.binary || AstArena.nodeAux(ast, lhs) != 48 || AstArena.nodeKind(ast, rhs) != AstKind.binary || AstArena.nodeAux(ast, rhs) != 48 { return }
        var c1 = Span<u64>(stack: 4)
        var c2 = Span<u64>(stack: 4)
        var s = Span<u8>(stack: 1)
        if !SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, lhs), &c1) || !SpecEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, rhs), &c2) { return }
        let k1: u32 = SpecEval.varOrSelfKey(src, tokens, ast, node: AstArena.nodeA(ast, lhs), &s)
        if k1 == 0 || k1 != SpecEval.varOrSelfKey(src, tokens, ast, node: AstArena.nodeA(ast, rhs), &s) { return }
        SpecMathAlg.narrowEqDisjHull(&env, k: k1, v1: c1[0] as i64, v2: c2[0] as i64)
    }

    /// Recursively narrows `env` from `requires` conjunctions (`A && B`), same-var equality disjunctions (`x == c1 || x == c2`), and constant bounds.
    pub static fun applyRequires(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, env: inout Span<u64>) {
        if exprN == 0 || depth > 32 || AstArena.nodeKind(ast, exprN) != AstKind.binary { return }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 { SpecEval.applyRequires(src, tokens, ast, exprN: lhs, depth: depth +% 1, &env)
            SpecEval.applyRequires(src, tokens, ast, exprN: rhs, depth: depth +% 1, &env)
            return }
        if op == 68 { SpecEval.applyEqDisjRequires(src, tokens, ast, lhs: lhs, rhs: rhs, &env)
            return }
        SpecEval.applyOneRequireCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, &env)
    }

    private static fun seedSignedParam(_ src: Span<u8>, tk: u64, k: u32, env: inout Span<u64>) {
        let isSkip: bool = AstArena.tokenMatches(src, tk, b"f64") || AstArena.tokenMatches(src, tk, b"f32") || AstArena.tokenMatches(src, tk, b"u128") || AstArena.tokenMatches(src, tk, b"i128")
        if isSkip { return }
        if AstArena.tokenMatches(src, tk, b"i8") { SpecEnv.bindVar(&env, k: k, lo: -128, hi: 127, ub: 5 << 8) }
        else if AstArena.tokenMatches(src, tk, b"i16") { SpecEnv.bindVar(&env, k: k, lo: -32_768, hi: 32_767, ub: 6 << 8) }
        else if AstArena.tokenMatches(src, tk, b"i32") { SpecEnv.bindVar(&env, k: k, lo: -2_147_483_648, hi: 2_147_483_647, ub: 7 << 8) }
        else if AstArena.tokenMatches(src, tk, b"i64") || AstArena.tokenMatches(src, tk, b"isize") { SpecEnv.bindVar(&env, k: k, lo: 0, hi: 0, ub: 3 | (8 << 8)) }
        else { SpecEnv.bindVar(&env, k: k, lo: 0, hi: 0, ub: 3) }
    }

    /// Seeds a parameter in `env` with sound type-derived interval bounds (`u8..usize`, `i8..i64`, `bool`).
    pub static fun seedTypedParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, paramNode: u32, env: inout Span<u64>) {
        let k: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, paramNode))
        let tyN: u32 = AstArena.nodeA(ast, paramNode)
        let ti = tyN != 0 ? (AstArena.nodeToken(ast, tyN) as usize) : 0xFFFF_FFFF
        if ti >= tokens.count { SpecEnv.bindVar(&env, k: k, lo: 0, hi: 0, ub: 3)
            return }
        let tk: u64 = tokens[ti]
        if AstArena.tokenMatches(src, tk, b"u8") { SpecEnv.bindVar(&env, k: k, lo: 0, hi: 255, ub: 1 << 8) }
        else if AstArena.tokenMatches(src, tk, b"u16") { SpecEnv.bindVar(&env, k: k, lo: 0, hi: 65_535, ub: 2 << 8) }
        else if AstArena.tokenMatches(src, tk, b"u32") { SpecEnv.bindVar(&env, k: k, lo: 0, hi: 4_294_967_295, ub: 3 << 8) }
        else if AstArena.tokenMatches(src, tk, b"u64") || AstArena.tokenMatches(src, tk, b"usize") { SpecEnv.bindVar(&env, k: k, lo: 0, hi: 0, ub: 2 | (4 << 8)) }
        else if AstArena.tokenMatches(src, tk, b"bool") { SpecEnv.bindVar(&env, k: k, lo: 0, hi: 1, ub: 0) }
        else { SpecEval.seedSignedParam(src, tk: tk, k: k, &env) }
    }
}

test "SpecEval narrows variable bounds and resolves prophetic old(x) pre-state snapshots" {
    let src: Span<u8> = "x 10 20 old"
    var toks = Span<u64>(stack: 4)
    toks[0] = ((25 as u64) << 56) | ((1 as u64) << 32) | 0
    toks[1] = ((26 as u64) << 56) | ((2 as u64) << 32) | 2
    toks[2] = ((26 as u64) << 56) | ((2 as u64) << 32) | 5
    toks[3] = ((25 as u64) << 56) | ((3 as u64) << 32) | 8
    var ast = Span<u32>(stack: 64)
    var extra = Span<u32>(stack: 8)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let vx: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 0, a: 0, b: 0)
    let c10: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 1, a: 0, b: 0)
    let c20: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 2, a: 0, b: 0)
    let ge: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 51, tok: 0, a: vx, b: c10)
    let lt: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 45, tok: 0, a: vx, b: c20)
    let conj: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 66, tok: 0, a: ge, b: lt)
    var baseEnv = Span<u64>(stack: 64)
    SpecEval.applyRequires(src, toks, ast, exprN: conj, depth: 0, &baseEnv)
    let k: u32 = SpecEval.hashTok(src, toks, 0)
    let idx: usize = SpecEval.findVar(baseEnv, k: k)
    expect(idx != 0xFFFF_FFFF && (baseEnv[idx +% 1] as i64) == 10 && (baseEnv[idx +% 2] as i64) == 19)
    // Snapshot pre-state into postEnv, mutate x to [11, 20], and verify old(x) still evaluates to [10, 19]!
    var postEnv = Span<u64>(stack: 64)
    SpecEval.copyEnv(baseEnv, &postEnv)
    SpecEval.bindVar(&postEnv, k: k, lo: 11, hi: 20, ub: 0)
    SpecEval.snapshotOldVars(baseEnv, &postEnv)
    let oldId: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 3, a: 0, b: 0)
    extra[0] = vx
    let oldCall: u32 = AstArena.alloc(&ast, &st, kind: AstKind.call, aux: 1, tok: 3, a: oldId, b: 0)
    var ov = Span<u64>(stack: 4)
    expect(SpecEval.evalInterval(src, toks, ast, extra, postEnv, node: oldCall, depth: 0, &ov))
    expect((ov[0] as i64) == 10 && (ov[1] as i64) == 19 && ov[2] == 0)
    // Verify old(x) +% 10 == [20, 29] and havocSelfFields invalidates cached self.* bindings across await (AL-BUG-16)!
    let c1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 1, a: 0, b: 0)
    let addOld: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 57, tok: 0, a: oldCall, b: c1)
    var av = Span<u64>(stack: 4)
    expect(SpecEval.evalInterval(src, toks, ast, extra, postEnv, node: addOld, depth: 0, &av) && (av[0] as i64) == 20 && (av[1] as i64) == 29)
    let selfK: u32 = k ^ 0x5345_4C46
    SpecEval.bindVar(&postEnv, k: selfK, lo: 100, hi: 200, ub: 0x1_0000)
    SpecEval.havocSelfFields(&postEnv)
    let sb: usize = SpecEval.findVar(postEnv, k: selfK)
    expect(sb != 0xFFFF_FFFF && (postEnv[sb +% 3] & 0x2_0000) != 0 && (postEnv[sb +% 3] & 7) == 7)
}
