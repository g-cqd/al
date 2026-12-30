/// `al` Symbolic Affine Difference (`x - y ∈ [lo, hi]`) & Disjunction Case-Split (`!A => B`) Verifier (`PRF-P0-2`, `VRF-T05`).
///
/// Tracks exact affine offsets `var = base + [offLo, offHi]` across straight-line `let`/`var`, assignments,
/// and `if`/`else`/ternary joins so relational `ensures` like `x + 2` claiming `result == x + 1` (`P5e`) or
/// `x + 5` claiming `result <= x` (`PRF-C2`) are refuted fail-closed while `result >= x` is RUP-certified.
/// Also implements `!A => B` / `!B => A` disjunction case-splitting and exact-interval gap refutation (`PRF-C3`).
proven mod compiler.verify.spec_rel_diff

use compiler.ast.arena
use compiler.verify.rup_interval
use compiler.verify.spec_math_alg
use compiler.verify.spec_safety_ext
use compiler.verify.spec_verify_env
use compiler.verify.spec_verify_eval

/// Symbolic affine difference tracker and disjunction case-split prover for `SpecVerifier`.
pub struct SpecRelDiff {
    /// Reserved sentinel key storing `result`'s affine relation `[offLo, offHi, baseKey]` inside `env`.
    pub static fun retAffKey() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x0A37_AFF1 } { 0x0A37_AFF1 }

    private static fun typeBounds(_ ty: u64, out: inout Span<i64>) {
        switch ty {
            case 1 { out[0] = 0
                out[1] = 255 }
            case 2 { out[0] = 0
                out[1] = 65_535 }
            case 3 { out[0] = 0
                out[1] = 4_294_967_295 }
            case 5 { out[0] = -128
                out[1] = 127 }
            case 6 { out[0] = -32_768
                out[1] = 32_767 }
            case 7 { out[0] = -2_147_483_648
                out[1] = 2_147_483_647 }
            default { out[0] = -4_611_686_018_427_387_904
                out[1] = 4_611_686_018_427_387_903 }
        }
    }

    private static fun wrapAddSafe(_ env: Span<u64>, baseKey: u32, offLo: i64, offHi: i64) -> bool {
        let slot: usize = SpecEnv.findVar(env, k: baseKey)
        if slot == 0xFFFF_FFFF || (env[slot +% 3] & 3) != 0 { return false }
        let xLo = env[slot +% 1] as i64
        let xHi = env[slot +% 2] as i64
        var lim = Span<i64>(stack: 2)
        SpecRelDiff.typeBounds((env[slot +% 3] >> 8) & 15, &lim)
        if xLo < -2_000_000_000_000 || xHi > 2_000_000_000_000 || offLo < -2_000_000_000_000 || offHi > 2_000_000_000_000 { return false }
        (xLo +% offLo) >= lim[0] && (xHi +% offHi) <= lim[1]
    }

    private static fun findRel(_ rel: Span<u64>, k: u32) -> usize {
        let n = rel[0] as usize
        for i in 0..n {
            let b: usize = 1 +% (i *% 4)
            if b +% 3 < rel.count && (rel[b] as u32) == k { return b }
        }
        0xFFFF_FFFF
    }

    private static fun setRel(rel: inout Span<u64>, k: u32, baseKey: u32, offLo: i64, offHi: i64) {
        let ex: usize = SpecRelDiff.findRel(rel, k: k)
        if ex != 0xFFFF_FFFF {
            rel[ex +% 1] = baseKey as u64
            rel[ex +% 2] = offLo as u64
            rel[ex +% 3] = offHi as u64
            return
        }
        let n = rel[0] as usize
        let b: usize = 1 +% (n *% 4)
        if n < 64 && b +% 3 < rel.count {
            rel[b] = k as u64
            rel[b +% 1] = baseKey as u64
            rel[b +% 2] = offLo as u64
            rel[b +% 3] = offHi as u64
            rel[0] = (n +% 1) as u64
        }
    }

    private static fun shiftAff(_ env: Span<u64>, _ sub: Span<u64>, delta: i64, isWrap: bool, out: inout Span<u64>) -> bool {
        let nLo: i64 = (sub[1] as i64) +% delta
        let nHi: i64 = (sub[2] as i64) +% delta
        if isWrap && !SpecRelDiff.wrapAddSafe(env, baseKey: sub[0] as u32, offLo: nLo, offHi: nHi) { return false }
        out[0] = sub[0]
        out[1] = nLo as u64
        out[2] = nHi as u64
        true
    }

    private static fun isAffOp(_ op: u32) -> bool { op == 52 || op == 53 || op == 57 || op == 58 }

    private static fun evalBinaryAffine(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ env: Span<u64>, _ rel: Span<u64>,
        exprN: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        let op: u32 = AstArena.nodeAux(ast, exprN)
        if !SpecRelDiff.isAffOp(op) { return false }
        let isWrap: bool = op == 57 || op == 58
        let isSub: bool = op == 53 || op == 58
        var cv = Span<u64>(stack: 4)
        var sub = Span<u64>(stack: 4)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if SpecEnv.evalIntLit(src, tokens, ast, node: rhs, &cv) && SpecRelDiff.evalAffineExpr(src, tokens, ast, env, rel, exprN: lhs, depth: depth +% 1, &sub) {
            let k = cv[0] as i64
            return SpecRelDiff.shiftAff(env, sub, delta: isSub ? (0 -% k) : k, isWrap: isWrap, &out)
        }
        (!isSub && SpecEnv.evalIntLit(src, tokens, ast, node: lhs, &cv) && SpecRelDiff.evalAffineExpr(src, tokens, ast, env, rel, exprN: rhs, depth: depth +% 1, &sub))
            ? SpecRelDiff.shiftAff(env, sub, delta: cv[0] as i64, isWrap: isWrap, &out) : false
    }

    /// Evaluates `exprN` into affine form `out = [baseKey, offLo, offHi]` relative to `rel` and `env`.
    pub static fun evalAffineExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ env: Span<u64>, _ rel: Span<u64>,
        exprN: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        if exprN == 0 || depth > 16 { return false }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.ident {
            let vh: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, exprN))
            if vh == 0x0A37_7624 {
                let rs: usize = SpecEnv.findVar(env, k: SpecRelDiff.retAffKey())
                if rs != 0xFFFF_FFFF && env[rs +% 3] != 0 {
                    out[0] = env[rs +% 3] & 0xFFFF_FFFF
                    out[1] = env[rs +% 1]
                    out[2] = env[rs +% 2]
                    return true
                }
                out[0] = 0x0A37_7624
                out[1] = 0
                out[2] = 0
                return true
            }
            let rb: usize = SpecRelDiff.findRel(rel, k: vh)
            if rb != 0xFFFF_FFFF {
                if rel[rb +% 1] == 0 { return false }
                out[0] = rel[rb +% 1]
                out[1] = rel[rb +% 2]
                out[2] = rel[rb +% 3]
                return true
            }
            out[0] = vh as u64
            out[1] = 0
            out[2] = 0
            return true
        }
        k == AstKind.binary ? SpecRelDiff.evalBinaryAffine(src, tokens, ast, env, rel, exprN: exprN, depth: depth, &out) : false
    }

    private static fun mergeAff(out: inout Span<u64>, hasIn: bool, _ tmp: Span<u64>) -> bool {
        if !hasIn {
            out[0] = tmp[0]
            out[1] = tmp[1]
            out[2] = tmp[2]
            return true
        }
        if out[0] == 0 || out[0] != tmp[0] {
            out[0] = 0
            return true
        }
        if (tmp[1] as i64) < (out[1] as i64) { out[1] = tmp[1] }
        if (tmp[2] as i64) > (out[2] as i64) { out[2] = tmp[2] }
        true
    }

    private static fun walkRetExprAff(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ baseEnv: Span<u64>, _ rel: Span<u64>, exprN: u32, depth: u32, out: inout Span<u64>, hasIn: bool
    ) -> bool {
        if exprN == 0 || depth > 16 { return false }
        if AstArena.nodeKind(ast, exprN) == AstKind.ternary {
            let pair = AstArena.nodeB(ast, exprN) as usize
            if pair +% 1 >= extra.count { return false }
            var aT = Span<u64>(stack: 4)
            var aE = Span<u64>(stack: 4)
            if !SpecRelDiff.walkRetExprAff(src, tokens, ast, extra, baseEnv, rel, exprN: extra[pair], depth: depth +% 1, &aT, hasIn: false)
                || !SpecRelDiff.walkRetExprAff(src, tokens, ast, extra, baseEnv, rel, exprN: extra[pair +% 1], depth: depth +% 1, &aE, hasIn: false) { return false }
            let h1: bool = SpecRelDiff.mergeAff(&out, hasIn: hasIn, aT)
            return SpecRelDiff.mergeAff(&out, hasIn: h1, aE) && out[0] != 0
        }
        var tmp = Span<u64>(stack: 4)
        if !SpecRelDiff.evalAffineExpr(src, tokens, ast, baseEnv, rel, exprN: exprN, depth: 0, &tmp) { return false }
        SpecRelDiff.mergeAff(&out, hasIn: hasIn, tmp) && out[0] != 0
    }

    private static fun stepStmtAff(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ baseEnv: Span<u64>, st: u32, isLast: bool, depth: u32, rel: inout Span<u64>, out: inout Span<u64>, hasR: inout Span<u8>
    ) -> bool {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.letStatement || sk == AstKind.variableStatement {
            var av = Span<u64>(stack: 4)
            let ok: bool = SpecRelDiff.evalAffineExpr(src, tokens, ast, baseEnv, rel, exprN: AstArena.nodeB(ast, st), depth: 0, &av)
            SpecRelDiff.setRel(&rel, k: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, st)), baseKey: ok ? (av[0] as u32) : 0, offLo: ok ? (av[1] as i64) : 0, offHi: ok ? (av[2] as i64) : 0)
            return true
        }
        if sk == AstKind.returnStatement || (sk == AstKind.expressionStatement && isLast) {
            if !SpecRelDiff.walkRetExprAff(src, tokens, ast, extra, baseEnv, rel, exprN: AstArena.nodeA(ast, st), depth: depth +% 1, &out, hasIn: hasR[0] != 0) { return false }
            hasR[0] = 1
            return true
        }
        if sk == AstKind.assignStatement {
            let lhs: u32 = AstArena.nodeA(ast, st)
            if AstArena.nodeKind(ast, lhs) == AstKind.ident { SpecRelDiff.setRel(&rel, k: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)), baseKey: 0, offLo: 0, offHi: 0) }
            return true
        }
        false
    }

    private static fun walkBlockAff(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ baseEnv: Span<u64>, blk: u32, depth: u32, rel: inout Span<u64>, out: inout Span<u64>
    ) -> bool {
        if blk == 0 || depth > 12 { return false }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        var hasR = Span<u8>(stack: 1)
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            if !SpecRelDiff.stepStmtAff(src, tokens, ast, extra, baseEnv, st: extra[off +% i], isLast: i +% 1 == cnt, depth: depth, &rel, &out, &hasR) { return false }
        }
        hasR[0] != 0 && out[0] != 0
    }

    private static fun classifyMinMaxTernary(cop: u32, hL: u32, hR: u32, hT: u32, hE: u32) -> u32 {
        let sameOrd: bool = hT == hL && hE == hR
        let swapOrd: bool = hT == hR && hE == hL
        if !sameOrd && !swapOrd { return 0 }
        let cmpDir: u32 = (cop == 45 || cop == 50) ? 1 : ((cop == 46 || cop == 51) ? 2 : 0)
        cmpDir == 0 ? 0 : (sameOrd ? cmpDir : (3 -% cmpDir))
    }

    private static fun recordMinMaxReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, exprN: u32, env: inout Span<u64>
    ) {
        if exprN == 0 || AstArena.nodeKind(ast, exprN) != AstKind.ternary { return }
        let condN: u32 = AstArena.nodeA(ast, exprN)
        let pair = AstArena.nodeB(ast, exprN) as usize
        if condN == 0 || AstArena.nodeKind(ast, condN) != AstKind.binary || pair +% 1 >= extra.count { return }
        let cL: u32 = AstArena.nodeA(ast, condN)
        let cR: u32 = AstArena.nodeB(ast, condN)
        let tN: u32 = extra[pair]
        let eN: u32 = extra[pair +% 1]
        if AstArena.nodeKind(ast, cL) != AstKind.ident || AstArena.nodeKind(ast, cR) != AstKind.ident || AstArena.nodeKind(ast, tN) != AstKind.ident || AstArena.nodeKind(ast, eN) != AstKind.ident { return }
        let hL: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, cL))
        let hR: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, cR))
        let kind: u32 = SpecRelDiff.classifyMinMaxTernary(cop: AstArena.nodeAux(ast, condN), hL: hL, hR: hR, hT: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, tN)), hE: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, eN)))
        if kind != 0 {
            let ub: u32 = kind == 1 ? 1 : 2
            SpecMathAlg.narrowDiff(&env, a: 0x0A37_7624, b: hL, lo: 0, hi: 0, ub: ub)
            SpecMathAlg.narrowDiff(&env, a: 0x0A37_7624, b: hR, lo: 0, hi: 0, ub: ub)
        }
    }

    /// Extracts `bodyNode`'s symbolic affine return relation (`result = base + [offLo, offHi]`) and binds it into `env`.
    pub static fun bindReturnAffine(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ baseEnv: Span<u64>, bodyNode: u32, env: inout Span<u64>
    ) {
        var rel = Span<u64>(stack: 260)
        var out = Span<u64>(stack: 4)
        if SpecRelDiff.walkBlockAff(src, tokens, ast, extra, baseEnv, blk: bodyNode, depth: 0, &rel, &out) && out[0] != 0 && (out[1] as i64) <= (out[2] as i64) {
            SpecEnv.bindVar(&env, k: SpecRelDiff.retAffKey(), lo: out[1] as i64, hi: out[2] as i64, ub: out[0] as u32)
            return
        }
        let off = AstArena.nodeA(ast, bodyNode) as usize
        let cnt = AstArena.nodeB(ast, bodyNode) as usize
        if cnt > 0 && off +% cnt -% 1 < extra.count {
            let last: u32 = extra[off +% cnt -% 1]
            let lk: u32 = AstArena.nodeKind(ast, last)
            if lk == AstKind.expressionStatement || lk == AstKind.returnStatement {
                SpecRelDiff.recordMinMaxReturn(src, tokens, ast, extra, exprN: AstArena.nodeA(ast, last), &env)
            }
        }
    }

    /// Evaluates a relational `ensures` (`lhsN op rhsN`) using symbolic affine difference `lhs - rhs ∈ [dLo, dHi]`
    /// or 2-variable difference constraints (`x - y op c`). Returns `0` = N/A, `1` = PROVED (`rep[3] +%= 1`), `2` = REFUTED.
    pub static fun checkAffineRelational(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ env: Span<u64>,
        op: u32, lhsN: u32, rhsN: u32, strict: bool, rep: inout Span<u32>
    ) -> u32 {
        var emptyRel = Span<u64>(stack: 4)
        var la = Span<u64>(stack: 4)
        var ra = Span<u64>(stack: 4)
        if !SpecRelDiff.evalAffineExpr(src, tokens, ast, env, emptyRel, exprN: lhsN, depth: 0, &la)
            || !SpecRelDiff.evalAffineExpr(src, tokens, ast, env, emptyRel, exprN: rhsN, depth: 0, &ra)
            || la[0] == 0 || ra[0] == 0 { return 0 }
        if la[0] != ra[0] {
            return SpecMathAlg.checkTwoVarAffine(env, op: op, baseA: la[0] as u32, lOffLo: la[1] as i64, lOffHi: la[2] as i64, baseB: ra[0] as u32, rOffLo: ra[1] as i64, rOffHi: ra[2] as i64, strict: strict, &rep)
        }
        let dLo: i64 = (la[1] as i64) -% (ra[2] as i64)
        let dHi: i64 = (la[2] as i64) -% (ra[1] as i64)
        if RupIntervalCert.certifyBound(op: op, xLo: dLo, xHi: dHi, c: 0) {
            if rep.count >= 4 { rep[3] +%= 1 }
            return 1
        }
        let negOp: u32 = SpecEval.negateCmpOp(op)
        (negOp != 0 && RupIntervalCert.certifyBound(op: negOp, xLo: dLo, xHi: dHi, c: 0)) ? 2 : 0
    }

    /// Narrows `env` by `!condN`, including endpoint peeling for `x != lo` -> `[lo+1, hi]` and `x != hi` -> `[lo, hi-1]`.
    pub static fun applyNegatedCondWithEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condN: u32, env: inout Span<u64>
    ) -> bool {
        if SpecSafetyExt.applyNegatedCond(src, tokens, ast, condN: condN, &env) { return true }
        if condN == 0 || AstArena.nodeKind(ast, condN) != AstKind.binary || AstArena.nodeAux(ast, condN) != 48 { return false }
        var norm = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: 48, lhsN: AstArena.nodeA(ast, condN), rhsN: AstArena.nodeB(ast, condN), &norm) { return false }
        var cv = Span<u64>(stack: 4)
        var isS = Span<u8>(stack: 1)
        let k: u32 = SpecEval.varOrSelfKey(src, tokens, ast, node: norm[0], &isS)
        if k == 0 || !SpecEnv.evalIntLit(src, tokens, ast, node: norm[1], &cv) { return false }
        let slot: usize = SpecEnv.findVar(env, k: k)
        if slot == 0xFFFF_FFFF || (env[slot +% 3] & 3) != 0 { return false }
        let c = cv[0] as i64
        let lo = env[slot +% 1] as i64
        let hi = env[slot +% 2] as i64
        if c == lo { SpecEnv.narrowVar(&env, k: k, nLo: lo +% 1, nHi: hi, nUb: 0)
            return true }
        if c == hi { SpecEnv.narrowVar(&env, k: k, nLo: lo, nHi: hi -% 1, nUb: 0)
            return true }
        false
    }

    private static fun isAtomProven(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, exprN: u32
    ) -> bool {
        if exprN == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral { return AstArena.nodeAux(ast, exprN) != 0 }
        if k != AstKind.binary { return false }
        var norm = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: AstArena.nodeAux(ast, exprN), lhsN: AstArena.nodeA(ast, exprN), rhsN: AstArena.nodeB(ast, exprN), &norm) { return false }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[0], depth: 0, &lv)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[1], depth: 0, &rv)
            || (lv[2] & 3) != 0 || (rv[2] & 3) != 0 { return false }
        RupIntervalCert.certifyBound(op: norm[2], xLo: lv[0] as i64, xHi: lv[1] as i64, c: rv[0] as i64)
    }

    private static fun caseSplitDisjProven(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, a: u32, b: u32
    ) -> bool {
        var envNoA = Span<u64>(stack: 516)
        SpecEnv.copyEnv(env, &envNoA)
        if SpecRelDiff.applyNegatedCondWithEq(src, tokens, ast, condN: a, &envNoA)
            && (SpecEnv.hasEmptyInterval(envNoA) || SpecRelDiff.isAtomProven(src, tokens, ast, extra, envNoA, exprN: b)) { return true }
        var envNoB = Span<u64>(stack: 516)
        SpecEnv.copyEnv(env, &envNoB)
        SpecRelDiff.applyNegatedCondWithEq(src, tokens, ast, condN: b, &envNoB)
            && (SpecEnv.hasEmptyInterval(envNoB) || SpecRelDiff.isAtomProven(src, tokens, ast, extra, envNoB, exprN: a))
    }

    private static fun certifyRelEqNe(isEq: bool, lLo: i64, lHi: i64, rLo: i64, rHi: i64, strict: bool, rep: inout Span<u32>) -> u32 {
        let samePt: bool = lLo == lHi && rLo == rHi && lLo == rLo
        let disj: bool = lHi < rLo || rHi < lLo
        if isEq ? samePt : disj { if rep.count >= 4 { rep[3] +%= 1 }
            return 0 }
        ((isEq ? disj : samePt) || strict) ? 1 : 0
    }

    /// Checks interval ordering or equality/inequality between `[lLo, lHi]` and `[rLo, rHi]` (with `--strict-specs` support).
    pub static fun certifyRelInterval(op: u32, lLo: i64, lHi: i64, rLo: i64, rHi: i64, strict: bool, rep: inout Span<u32>) -> u32 {
        if op == 48 || op == 49 { return SpecRelDiff.certifyRelEqNe(isEq: op == 48, lLo: lLo, lHi: lHi, rLo: rLo, rHi: rHi, strict: strict, &rep) }
        if SpecSafetyExt.intervalOrderHolds(op: op, lLo: lLo, lHi: lHi, rLo: rLo, rHi: rHi) { if rep.count >= 4 { rep[3] +%= 1 }
            return 0 }
        let negOp: u32 = SpecEval.negateCmpOp(op)
        ((negOp != 0 && SpecSafetyExt.intervalOrderHolds(op: negOp, lLo: lLo, lHi: lHi, rLo: rLo, rHi: rHi)) || strict) ? 1 : 0
    }

    private static fun hasTwoEqUncovered(cA: i64, cB: i64, xLo: i64, xHi: i64, hasHullGap: bool) -> bool {
        (xLo != cA && xLo != cB) || (xHi != cA && xHi != cB) || (!hasHullGap && xHi > xLo +% 1)
    }

    private static fun hasOrderedGap(opLo: u32, cLo: i64, opHi: u32, cHi: i64, xLo: i64, xHi: i64) -> bool {
        if (opLo != 50 && opLo != 45) || (opHi != 51 && opHi != 46) { return false }
        let gLo: i64 = opLo == 50 ? (cLo +% 1) : cLo
        let gHi: i64 = opHi == 51 ? (cHi -% 1) : cHi
        gLo <= gHi && xLo <= gLo && xHi >= gLo
    }

    private static fun normDisjPair(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, a: u32, b: u32, na: inout Span<u32>, nb: inout Span<u32>
    ) -> bool {
        if AstArena.nodeKind(ast, a) != AstKind.binary || AstArena.nodeKind(ast, b) != AstKind.binary { return false }
        if !SpecEval.normalizeConstBound(ast, op: AstArena.nodeAux(ast, a), lhsN: AstArena.nodeA(ast, a), rhsN: AstArena.nodeB(ast, a), &na)
            || !SpecEval.normalizeConstBound(ast, op: AstArena.nodeAux(ast, b), lhsN: AstArena.nodeA(ast, b), rhsN: AstArena.nodeB(ast, b), &nb) { return false }
        AstArena.nodeKind(ast, na[0]) == AstKind.ident && AstArena.nodeKind(ast, nb[0]) == AstKind.ident
            && SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, na[0])) == SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, nb[0]))
    }

    private static fun isExactDisjGapRefuted(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, a: u32, b: u32
    ) -> bool {
        var na = Span<u32>(stack: 4)
        var nb = Span<u32>(stack: 4)
        if !SpecRelDiff.normDisjPair(src, tokens, ast, a: a, b: b, &na, &nb) { return false }
        var lv = Span<u64>(stack: 4)
        var ca = Span<u64>(stack: 4)
        var cb = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: na[0], depth: 0, &lv)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: na[1], depth: 0, &ca)
            || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: nb[1], depth: 0, &cb)
            || (lv[2] & 7) != 0 { return false }
        let xLo = lv[0] as i64
        let xHi = lv[1] as i64
        let hasGap: bool = (lv[2] & 0x8_0000) != 0
        if na[2] == 48 && nb[2] == 48 { return SpecRelDiff.hasTwoEqUncovered(cA: ca[0] as i64, cB: cb[0] as i64, xLo: xLo, xHi: xHi, hasHullGap: hasGap) }
        if hasGap { return false }
        SpecRelDiff.hasOrderedGap(opLo: na[2], cLo: ca[0] as i64, opHi: nb[2], cHi: cb[0] as i64, xLo: xLo, xHi: xHi)
            || SpecRelDiff.hasOrderedGap(opLo: nb[2], cLo: cb[0] as i64, opHi: na[2], cHi: ca[0] as i64, xLo: xLo, xHi: xHi)
    }

    /// Checks `ensures a || b` via direct proof, `!A => B` / `!B => A` case-split, and exact-interval refutation.
    /// Under `strict`, unproved disjunctions fail closed (`1`).
    pub static fun checkDisjunctionEnsures(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>,
        a: u32, b: u32, depth: u32, strict: bool, rep: inout Span<u32>
    ) -> u32 {
        if SpecRelDiff.isAtomProven(src, tokens, ast, extra, env, exprN: a)
            || SpecRelDiff.isAtomProven(src, tokens, ast, extra, env, exprN: b)
            || SpecRelDiff.caseSplitDisjProven(src, tokens, ast, extra, env, a: a, b: b) {
            if rep.count >= 4 { rep[3] +%= 1 }
            return 0
        }
        if SpecEval.checkDisjunctionRefuted(src, tokens, ast, extra, env, a: a, b: b, depth: depth) != 0
            || SpecRelDiff.isExactDisjGapRefuted(src, tokens, ast, extra, env, a: a, b: b) { return 1 }
        strict ? 1 : 0
    }
}

test "SpecRelDiff refutes x+2 == x+1, proves x+5 >= x, and case-splits result == 0 || result == 1" {
    let src: Span<u8> = "result x 1 2 0"
    var toks = Span<u64>(stack: 5)
    toks[0] = ((25 as u64) << 56) | ((6 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((1 as u64) << 32) | 7
    toks[2] = ((26 as u64) << 56) | ((1 as u64) << 32) | 9
    toks[3] = ((26 as u64) << 56) | ((1 as u64) << 32) | 11
    toks[4] = ((26 as u64) << 56) | ((1 as u64) << 32) | 13
    var ast = Span<u32>(stack: 64)
    var extra = Span<u32>(stack: 8)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let rId: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 0, a: 0, b: 0)
    let xId: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: 1, a: 0, b: 0)
    let c1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 2, a: 0, b: 0)
    let c0: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 4, a: 0, b: 0)
    let xPlus1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 52, tok: 1, a: xId, b: c1)
    let xk: u32 = SpecEnv.hashTok(src, toks, 1)
    var env = Span<u64>(stack: 64)
    SpecEnv.bindVar(&env, k: SpecRelDiff.retAffKey(), lo: 2, hi: 2, ub: xk)
    SpecEnv.bindVar(&env, k: 0x0A37_7624, lo: 0, hi: 1, ub: 0)
    var rep = Span<u32>(stack: 8)
    // result = x + 2 vs x + 1: == refuted (2), >= proved (1)!
    expect(SpecRelDiff.checkAffineRelational(src, toks, ast, env, op: 48, lhsN: rId, rhsN: xPlus1, strict: false, &rep) == 2)
    expect(SpecRelDiff.checkAffineRelational(src, toks, ast, env, op: 51, lhsN: rId, rhsN: xId, strict: false, &rep) == 1 && rep[3] == 1)
    // Case-split: result in [0, 1] proves (result == 0 || result == 1)
    let eq0: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 48, tok: 0, a: rId, b: c0)
    let eq1: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 48, tok: 0, a: rId, b: c1)
    expect(SpecRelDiff.checkDisjunctionEnsures(src, toks, ast, extra, env, a: eq0, b: eq1, depth: 0, strict: true, &rep) == 0 && rep[3] == 2)
}
