/// `al` Mathematical Verification Domain: 2-Variable Linear Differences (`x - y ∈ [lo, hi]`),
/// Exact Widening Casts, Quadratic `x * x >= 0`, Bitwise/Modulo Bounds, & `min`/`max`/`abs` (`proven mod`).
///
/// Zero heap allocations (`no_alloc`), zero unbounded recursion, C11-seed-safe.
/// Stores canonical 2-variable difference constraints `val(a) - val(b) ∈ [lo, hi]` (`a < b`) directly
/// inside `SpecEnv` tagged with `diffTag = 0x10_0000`, so `copyEnv`, `joinEnvs`, and `hasEmptyInterval`
/// (2-var vacuity detection like `x < y && y < x`) work automatically with zero extra state threading.
proven mod compiler.verify.spec_math_alg

use compiler.ast.arena
use compiler.lexer.token
use compiler.verify.rup_interval
use compiler.verify.spec_verify_env

/// Algebraic, quadratic, difference-logic, widening-cast, & modular interval engine for `SpecVerifier`.
pub struct SpecMathAlg {
    /// Tag bit in `env[b + 3]` identifying a 2-variable difference slot (`diffPairKey(a, b)`).
    pub static fun diffTag() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x10_0000 } { 0x10_0000 }

    /// Canonical key for ordered pair `(a, b)` representing `val(a) - val(b)` (`a < b`).
    pub static fun diffPairKey(a: u32, b: u32) -> u32 spec { effects no_alloc, no_recursion } {
        ((a *% 0x9E37_79B1) ^ (b *% 0x85EB_CA77)) ^ 0x4449_4646
    }

    /// Records `val(a) - val(b) ∈ [lo, hi]` (respecting `ub`: `bit0=loInf, bit1=hiInf`) in canonical order.
    pub static fun narrowDiff(env: inout Span<u64>, a: u32, b: u32, lo: i64, hi: i64, ub: u32) {
        if a == 0 || b == 0 || a == b { return }
        let flip: bool = a > b
        let k: u32 = flip ? SpecMathAlg.diffPairKey(a: b, b: a) : SpecMathAlg.diffPairKey(a: a, b: b)
        let nLo: i64 = flip ? ((ub & 2) != 0 ? 0 : (0 -% hi)) : lo
        let nHi: i64 = flip ? ((ub & 1) != 0 ? 0 : (0 -% lo)) : hi
        let nUb: u32 = (flip ? (((ub & 1) << 1) | ((ub & 2) >> 1)) : (ub & 3)) | SpecMathAlg.diffTag()
        SpecEnv.narrowVar(&env, k: k, nLo: nLo, nHi: nHi, nUb: nUb)
        let slot: usize = SpecEnv.findVar(env, k: k)
        if slot != 0xFFFF_FFFF && slot +% 3 < env.count { env[slot +% 3] |= SpecMathAlg.diffTag() as u64 }
    }

    private static fun flipUb(_ ub: u64) -> u64 spec { effects no_alloc, no_recursion } {
        ((ub & 1) << 1) | ((ub & 2) >> 1)
    }

    private static fun unpackDiffSlot(flip: bool, rLo: i64, rHi: i64, rawUb: u64, out: inout Span<u64>) {
        out[0] = (flip ? ((rawUb & 2) != 0 ? 0 : (0 -% rHi)) : rLo) as u64
        out[1] = (flip ? ((rawUb & 1) != 0 ? 0 : (0 -% rLo)) : rHi) as u64
        out[2] = (flip ? SpecMathAlg.flipUb(rawUb) : (rawUb & 3)) | (rawUb & 4)
    }

    /// Queries canonical `val(a) - val(b)` from `env` into `out = [lo, hi, ub]`. Returns `false` if unconstrained.
    pub static fun queryDiff(_ env: Span<u64>, a: u32, b: u32, out: inout Span<u64>) -> bool {
        if a == 0 || b == 0 || a == b { return false }
        let flip: bool = a > b
        let slot: usize = SpecEnv.findVar(env, k: flip ? SpecMathAlg.diffPairKey(a: b, b: a) : SpecMathAlg.diffPairKey(a: a, b: b))
        if slot == 0xFFFF_FFFF || slot +% 3 >= env.count || (env[slot +% 3] & 3) == 3 { return false }
        SpecMathAlg.unpackDiffSlot(flip: flip, rLo: env[slot +% 1] as i64, rHi: env[slot +% 2] as i64, rawUb: env[slot +% 3], &out)
        true
    }

    /// Havocs all cached 2-variable difference constraints in `env` (called on variable mutation).
    pub static fun havocAllDiffs(env: inout Span<u64>) {
        if env.count < 4 { return }
        let tag = SpecMathAlg.diffTag() as u64
        for i in 0..(env[0] as usize) { let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && (env[b +% 3] & tag) != 0 { env[b +% 1] = 0
                env[b +% 2] = 0
                env[b +% 3] |= 7 } }
    }

    private static fun parseAddSubIdentConst(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, outK: inout Span<u32>, outOff: inout Span<i64>) -> bool {
        var cv = Span<u64>(stack: 4)
        if AstArena.nodeKind(ast, lhs) == AstKind.ident && SpecEnv.evalIntLit(src, tokens, ast, node: rhs, &cv) { outK[0] = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhs))
            let c = cv[0] as i64
            outOff[0] = (op == 53 || op == 58) ? (0 -% c) : c
            return outK[0] != 0 }
        if (op == 52 || op == 57) && AstArena.nodeKind(ast, rhs) == AstKind.ident && SpecEnv.evalIntLit(src, tokens, ast, node: lhs, &cv) { outK[0] = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, rhs))
            outOff[0] = cv[0] as i64
            return outK[0] != 0 }
        false
    }

    private static fun parseIdentPlusConst(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, outK: inout Span<u32>, outOff: inout Span<i64>) -> bool {
        if node == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident { outK[0] = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node))
            outOff[0] = 0
            return outK[0] != 0 }
        if k != AstKind.binary { return false }
        let op: u32 = AstArena.nodeAux(ast, node)
        (op == 52 || op == 53 || op == 57 || op == 58) && SpecMathAlg.parseAddSubIdentConst(src, tokens, ast, op: op, lhs: AstArena.nodeA(ast, node), rhs: AstArena.nodeB(ast, node), &outK, &outOff)
    }

    private static fun applyDiffBound(op: u32, a: u32, b: u32, c: i64, env: inout Span<u64>) {
        switch op {
            case 48 { SpecMathAlg.narrowDiff(&env, a: a, b: b, lo: c, hi: c, ub: 0) }
            case 51 { SpecMathAlg.narrowDiff(&env, a: a, b: b, lo: c, hi: 0, ub: 2) }
            case 46 { if c < 9_223_372_036_854_775_807 { SpecMathAlg.narrowDiff(&env, a: a, b: b, lo: c +% 1, hi: 0, ub: 2) } }
            case 50 { SpecMathAlg.narrowDiff(&env, a: a, b: b, lo: 0, hi: c, ub: 1) }
            case 45 { if c > (-9_223_372_036_854_775_807 -% 1) { SpecMathAlg.narrowDiff(&env, a: a, b: b, lo: 0, hi: c -% 1, ub: 1) } }
            default {}
        }
    }

    private static fun flipCmp(_ op: u32) -> u32 { op == 45 ? 46 : (op == 46 ? 45 : (op == 50 ? 51 : (op == 51 ? 50 : op))) }

    private static fun tryApplySubConstDiff(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, diffN: u32, c: i64, env: inout Span<u64>) -> bool {
        if diffN == 0 || AstArena.nodeKind(ast, diffN) != AstKind.binary { return false }
        let dop: u32 = AstArena.nodeAux(ast, diffN)
        let dA: u32 = AstArena.nodeA(ast, diffN)
        let dB: u32 = AstArena.nodeB(ast, diffN)
        if (dop != 53 && dop != 58) || AstArena.nodeKind(ast, dA) != AstKind.ident || AstArena.nodeKind(ast, dB) != AstKind.ident { return false }
        SpecMathAlg.applyDiffBound(op: op, a: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, dA)), b: SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, dB)), c: c, &env)
        true
    }

    private static fun isOrderCmpOp(_ op: u32) -> bool { op == 45 || op == 46 || op == 48 || op == 50 || op == 51 }

    /// Extracts 2-variable linear difference constraints from `requires`:
    /// `x <= y`, `x < y`, `x - y >= k`, `k <= x - y`, `x <= y + k`, `x + k1 <= y + k2`.
    pub static fun applyTwoVarDiffRequire(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, env: inout Span<u64>
    ) {
        if !SpecMathAlg.isOrderCmpOp(op) { return }
        var cv = Span<u64>(stack: 4)
        if SpecEnv.evalIntLit(src, tokens, ast, node: rhs, &cv) && SpecMathAlg.tryApplySubConstDiff(src, tokens, ast, op: op, diffN: lhs, c: cv[0] as i64, &env) { return }
        if SpecEnv.evalIntLit(src, tokens, ast, node: lhs, &cv) && SpecMathAlg.tryApplySubConstDiff(src, tokens, ast, op: SpecMathAlg.flipCmp(op), diffN: rhs, c: cv[0] as i64, &env) { return }
        var kL = Span<u32>(stack: 1)
        var kR = Span<u32>(stack: 1)
        var oL = Span<i64>(stack: 1)
        var oR = Span<i64>(stack: 1)
        if SpecMathAlg.parseIdentPlusConst(src, tokens, ast, node: lhs, &kL, &oL)
            && SpecMathAlg.parseIdentPlusConst(src, tokens, ast, node: rhs, &kR, &oR) && kL[0] != kR[0] {
            SpecMathAlg.applyDiffBound(op: op, a: kL[0], b: kR[0], c: oR[0] -% oL[0], &env)
        }
    }

    private static fun inSafeSubRange(a: i64, b: i64) -> bool {
        let lim: i64 = 2_000_000_000_000
        a >= -lim && a <= lim && b >= -lim && b <= lim
    }

    private static fun intersectSubBounds(_ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>) {
        var ub: u64 = out[2]
        if (lv[2] & 1) == 0 && (rv[2] & 2) == 0 && SpecMathAlg.inSafeSubRange(a: lv[0] as i64, b: rv[1] as i64) {
            let sLo: i64 = (lv[0] as i64) -% (rv[1] as i64)
            if (ub & 1) != 0 || sLo > (out[0] as i64) { out[0] = sLo as u64 }
            ub &= (~(1 as u64))
        }
        if (lv[2] & 2) == 0 && (rv[2] & 1) == 0 && SpecMathAlg.inSafeSubRange(a: lv[1] as i64, b: rv[0] as i64) {
            let sHi: i64 = (lv[1] as i64) -% (rv[0] as i64)
            if (ub & 2) != 0 || sHi < (out[1] as i64) { out[1] = sHi as u64 }
            ub &= (~(2 as u64))
        }
        out[2] = ub
    }

    /// Evaluates `lhs - rhs` using stored 2-var difference constraints intersected with interval subtraction.
    pub static fun evalDiffSubInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ env: Span<u64>,
        op: u32, lhsN: u32, rhsN: u32, lOk: bool, rOk: bool, _ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>
    ) -> bool {
        if (op != 53 && op != 58) || AstArena.nodeKind(ast, lhsN) != AstKind.ident || AstArena.nodeKind(ast, rhsN) != AstKind.ident { return false }
        let a: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhsN))
        let b: u32 = SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, rhsN))
        if !SpecMathAlg.queryDiff(env, a: a, b: b, &out) { return false }
        if lOk && rOk { SpecMathAlg.intersectSubBounds(lv, rv, &out) }
        true
    }

    /// Structural AST equality up to depth 8 (detects `x * x` and `(a - b) * (a - b)` for even-square proofs).
    pub static fun sameAstExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, a: u32, b: u32, depth: u32) -> bool {
        if a == b { return true }
        if a == 0 || b == 0 || depth > 8 { return false }
        let ka: u32 = AstArena.nodeKind(ast, a)
        if ka != AstArena.nodeKind(ast, b) || AstArena.nodeAux(ast, a) != AstArena.nodeAux(ast, b) { return false }
        if ka == AstKind.ident || ka == AstKind.intLiteral {
            return SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, a)) == SpecEnv.hashTok(src, tokens, AstArena.nodeToken(ast, b))
        }
        if ka == AstKind.unary { return SpecMathAlg.sameAstExpr(src, tokens, ast, a: AstArena.nodeA(ast, a), b: AstArena.nodeA(ast, b), depth: depth +% 1) }
        ka == AstKind.binary
            && SpecMathAlg.sameAstExpr(src, tokens, ast, a: AstArena.nodeA(ast, a), b: AstArena.nodeA(ast, b), depth: depth +% 1)
            && SpecMathAlg.sameAstExpr(src, tokens, ast, a: AstArena.nodeB(ast, a), b: AstArena.nodeB(ast, b), depth: depth +% 1)
    }

    private static fun squareFinite(lo: i64, hi: i64, flags: u64, out: inout Span<u64>) -> bool {
        let lim: i64 = 3_000_000_000
        if lo < -lim || hi > lim { return false }
        let p0: i64 = lo *% lo
        let p1: i64 = hi *% hi
        out[0] = (lo <= 0 && hi >= 0) ? 0 : ((p0 < p1 ? p0 : p1) as u64)
        out[1] = (p0 > p1 ? p0 : p1) as u64
        out[2] = flags & 4
        true
    }

    /// Evaluates even-square `e * e` (and non-overflowing `e *% e`) with exact `>= 0` non-negativity.
    pub static fun evalSquareInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhsN: u32, rhsN: u32, lOk: bool, _ lv: Span<u64>, out: inout Span<u64>
    ) -> bool {
        if (op != 54 && op != 59) || !lOk || !SpecMathAlg.sameAstExpr(src, tokens, ast, a: lhsN, b: rhsN, depth: 0) { return false }
        if (lv[2] & 3) == 0 { return SpecMathAlg.squareFinite(lo: lv[0] as i64, hi: lv[1] as i64, flags: lv[2], &out) }
        if op != 54 { return false }
        out[0] = 0
        out[1] = 0
        out[2] = 2
        true
    }

    private static fun evalModPositive(lOk: bool, _ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>) -> bool {
        let mHi = rv[1] as i64
        if lOk && (lv[2] & 1) == 0 && (lv[0] as i64) >= 0 {
            let boundHi: i64 = ((lv[2] & 2) == 0 && (lv[1] as i64) < mHi -% 1) ? (lv[1] as i64) : (mHi -% 1)
            let exactMod: bool = (rv[0] == rv[1]) && ((lv[2] & 2) != 0 || ((lv[0] as i64) == 0 && (lv[1] as i64) >= mHi -% 1))
            out[0] = 0
            out[1] = boundHi as u64
            out[2] = exactMod ? 0 : 4
            return true
        }
        out[0] = (0 -% (mHi -% 1)) as u64
        out[1] = (mHi -% 1) as u64
        out[2] = 4
        true
    }

    private static fun evalNonNegBitAnd(_ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>) -> bool {
        if (lv[2] & 1) != 0 || (lv[0] as i64) < 0 || (rv[2] & 1) != 0 || (rv[0] as i64) < 0 { return false }
        let hasHiL: bool = (lv[2] & 2) == 0
        let hasHiR: bool = (rv[2] & 2) == 0
        if !hasHiL && !hasHiR { return false }
        let hiVal: i64 = (hasHiL && hasHiR) ? ((lv[1] as i64) < (rv[1] as i64) ? (lv[1] as i64) : (rv[1] as i64)) : (hasHiL ? (lv[1] as i64) : (rv[1] as i64))
        out[0] = 0
        out[1] = hiVal as u64
        out[2] = 4
        true
    }

    /// Evaluates exact modulo `x % m` (`[0, m - 1]` for `x >= 0`, `[-(m - 1), m - 1]` for signed `x`) & non-negative `x & y`.
    pub static fun evalBitOrModInterval(op: u32, lOk: bool, rOk: bool, _ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>) -> bool {
        if op == 56 && rOk && (rv[2] & 3) == 0 && (rv[0] as i64) >= 1 { return SpecMathAlg.evalModPositive(lOk: lOk, lv, rv, &out) }
        op == 65 && lOk && rOk && SpecMathAlg.evalNonNegBitAnd(lv, rv, &out)
    }

    /// Evaluates unary `-x` (`op == 53`) cleanly, handling finite & one-sided intervals without `i64.min` UB.
    pub static fun evalUnaryNeg(_ sv: Span<u64>, out: inout Span<u64>) -> bool {
        let lo = sv[0] as i64
        let hi = sv[1] as i64
        let ub: u64 = sv[2] & 3
        let iMin: i64 = -9_223_372_036_854_775_807 -% 1
        if (ub & 1) == 0 && lo == iMin { return false }
        out[0] = (ub & 2) != 0 ? 0 : ((0 -% hi) as u64)
        out[1] = (ub & 1) != 0 ? 0 : ((0 -% lo) as u64)
        out[2] = (((ub & 1) << 1) | ((ub & 2) >> 1)) | (sv[2] & 4)
        true
    }

    private static fun intTypeInfo(_ src: Span<u8>, tk: u64, out: inout Span<u64>) -> bool {
        if AstArena.tokenMatches(src, tk, b"u8") { out[0] = 0
            out[1] = 255
            out[2] = 1 << 8
            return true }
        if AstArena.tokenMatches(src, tk, b"u16") { out[0] = 0
            out[1] = 65_535
            out[2] = 2 << 8
            return true }
        if AstArena.tokenMatches(src, tk, b"u32") { out[0] = 0
            out[1] = 4_294_967_295
            out[2] = 3 << 8
            return true }
        if AstArena.tokenMatches(src, tk, b"u64") || AstArena.tokenMatches(src, tk, b"usize") { out[0] = 0
            out[1] = 0
            out[2] = 2 | (4 << 8)
            return true }
        if AstArena.tokenMatches(src, tk, b"i8") { out[0] = (-128 as i64) as u64
            out[1] = 127
            out[2] = 5 << 8
            return true }
        if AstArena.tokenMatches(src, tk, b"i16") { out[0] = (-32_768 as i64) as u64
            out[1] = 32_767
            out[2] = 6 << 8
            return true }
        if AstArena.tokenMatches(src, tk, b"i32") { out[0] = (-2_147_483_648 as i64) as u64
            out[1] = 2_147_483_647
            out[2] = 7 << 8
            return true }
        if AstArena.tokenMatches(src, tk, b"i64") || AstArena.tokenMatches(src, tk, b"isize") { out[0] = 0
            out[1] = 0
            out[2] = 3 | (8 << 8)
            return true }
        false
    }

    /// Evaluates widening and narrowing integer casts (`u8 as u64`, `i32 as i64`, etc.) with exact bounds.
    pub static fun evalIntCastInterval(_ src: Span<u8>, dstTok: u64, _ sv: Span<u64>, out: inout Span<u64>) -> bool {
        if (sv[2] & 3) != 0 { return false }
        var dt = Span<u64>(stack: 4)
        if !SpecMathAlg.intTypeInfo(src, dstTok, &dt) { return false }
        let dLo = dt[0] as i64
        let dHi = dt[1] as i64
        let dUb: u64 = dt[2] & 3
        let sTy: u64 = (sv[2] >> 8) & 15
        let keepTy: u64 = sTy != 0 ? (dt[2] & 0x0F00) : 0
        let sLo = sv[0] as i64
        let sHi = sv[1] as i64
        if sTy == 3 && sLo == 0 && sHi == 4_294_967_295 && keepTy == (4 << 8) { return false }
        let loFits: bool = (dUb & 1) != 0 || sLo >= dLo
        let hiFits: bool = (dUb & 2) != 0 || sHi <= dHi
        if loFits && hiFits {
            out[0] = sv[0]
            out[1] = sv[1]
            out[2] = (sv[2] & 4) | keepTy
            return true
        }
        out[0] = dt[0]
        out[1] = dt[1]
        out[2] = dUb | (sv[2] & 4) | keepTy
        true
    }

    /// Narrows `k` to the convex hull `[min(v1, v2), max(v1, v2)]`, marking bit `4` (inexact) if `v1` and `v2` have a gap.
    pub static fun narrowEqDisjHull(env: inout Span<u64>, k: u32, v1: i64, v2: i64) {
        let lo: i64 = v1 < v2 ? v1 : v2
        let hi: i64 = v1 > v2 ? v1 : v2
        SpecEnv.narrowVar(&env, k: k, nLo: lo, nHi: hi, nUb: 0)
        if hi > lo +% 1 {
            let sb: usize = SpecEnv.findVar(env, k: k)
            if sb != 0xFFFF_FFFF && sb +% 3 < env.count { env[sb +% 3] |= 4 }
        }
    }

    /// Exact interval return merge preserving one-sided lower/upper bounds (`[lo, +inf)`, `(-inf, hi]`) and convex-hull gaps.
    pub static fun mergeRetExact(out: inout Span<u64>, hasIn: bool, _ tmp: Span<u64>) -> bool {
        if !hasIn { out[0] = tmp[0]
            out[1] = tmp[1]
            out[2] = tmp[2]
            return true }
        if (out[2] & 3) != 0 || (tmp[2] & 3) != 0 {
            let ub: u64 = (out[2] | tmp[2]) & 3
            if (ub & 1) == 0 && (tmp[0] as i64) < (out[0] as i64) { out[0] = tmp[0] }
            if (ub & 2) == 0 && (tmp[1] as i64) > (out[1] as i64) { out[1] = tmp[1] }
            out[2] = out[2] | tmp[2]
            return true
        }
        let gap: bool = ((tmp[1] as i64) < (out[0] as i64) -% 1) || ((out[1] as i64) < (tmp[0] as i64) -% 1)
        let prevGap: u64 = out[2] & 0x8_0000
        let res: bool = SpecEnv.mergeRet(&out, hasIn: true, tmp)
        out[2] |= prevGap | (tmp[2] & 0x8_0000) | (gap ? 0x8_0000 : 0)
        res
    }

    /// Returns `true` iff a one-sided interval (`ub == 2`: `[lo, +inf)`, `ub == 1`: `(-inf, hi]`) proves `op c`.
    pub static fun isOneSidedProven(op: u32, _ lv: Span<u64>, c: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        let ub: u64 = lv[2] & 3
        if ub == 2 { return (op == 51 && (lv[0] as i64) >= c) || ((op == 46 || op == 49) && (lv[0] as i64) > c) }
        ub == 1 && ((op == 50 && (lv[1] as i64) <= c) || ((op == 45 || op == 49) && (lv[1] as i64) < c))
    }

    private static fun isOneSidedDiffProved(dUb: u64, op: u32, dLo: i64, dHi: i64) -> bool {
        ((dUb & 2) == 0 && ((op == 50 && dHi <= 0) || ((op == 45 || op == 49) && dHi < 0)))
            || ((dUb & 1) == 0 && ((op == 51 && dLo >= 0) || ((op == 46 || op == 49) && dLo > 0)))
    }

    private static fun isOneSidedDiffRefuted(dUb: u64, op: u32, dLo: i64, dHi: i64) -> bool {
        ((dUb & 2) == 0 && (op == 46 || op == 51 || op == 48 || (op == 45 && dHi >= 0)))
            || ((dUb & 1) == 0 && (op == 45 || op == 50 || op == 48 || (op == 46 && dLo <= 0)))
    }

    private static fun decideTwoVarDiff(dUb: u64, op: u32, dLo: i64, dHi: i64, inexact: bool, strict: bool, rep: inout Span<u32>) -> u32 {
        if dUb == 0 {
            if RupIntervalCert.certifyBound(op: op, xLo: dLo, xHi: dHi, c: 0) { if rep.count >= 4 { rep[3] +%= 1 }
                return 1 }
            return (strict || !inexact) ? 2 : 0
        }
        if SpecMathAlg.isOneSidedDiffProved(dUb: dUb, op: op, dLo: dLo, dHi: dHi) {
            if rep.count >= 4 { rep[3] +%= 1 }
            return 1
        }
        (SpecMathAlg.isOneSidedDiffRefuted(dUb: dUb, op: op, dLo: dLo, dHi: dHi) || strict) ? 2 : 0
    }

    private static fun typeLoBound(_ ty: u64, lim: i64) -> i64 { ty == 5 ? -128 : (ty == 6 ? -32_768 : (ty == 7 ? -2_147_483_648 : (ty == 8 ? (0 -% lim) : 0))) }
    private static fun typeHiBound(_ ty: u64, lim: i64) -> i64 { ty == 1 ? 255 : (ty == 2 ? 65_535 : (ty == 3 ? 4_294_967_295 : (ty == 5 ? 127 : (ty == 6 ? 32_767 : (ty == 7 ? 2_147_483_647 : lim))))) }

    private static fun finishGuardedWrap(op: u32, ty: u64, resLo: i64, resHi: i64, inexact: u64, lim: i64, out: inout Span<u64>) -> bool {
        let tMin: i64 = SpecMathAlg.typeLoBound(ty, lim: lim)
        let tMax: i64 = SpecMathAlg.typeHiBound(ty, lim: lim)
        if resLo >= tMin && resHi <= tMax { out[0] = resLo as u64
            out[1] = resHi as u64
            out[2] = inexact | (ty << 8)
            return true }
        if op == 58 && ty >= 5 && ty <= 7 { out[0] = tMin as u64
            out[1] = tMax as u64
            out[2] = ty << 8
            return true }
        false
    }

    /// Evaluates guarded non-wrapping `+%` (`57`) / `-%` (`58`) with exact intervals inside the operand type's bounds.
    pub static fun evalGuardedWrapAddSub(op: u32, _ lv: Span<u64>, _ rv: Span<u64>, inexact: u64, out: inout Span<u64>) -> bool {
        if (op != 57 && op != 58) || (lv[2] & 3) != 0 || (rv[2] & 3) != 0 { return false }
        let lTy: u64 = (lv[2] >> 8) & 15
        let ty: u64 = lTy != 0 ? lTy : ((rv[2] >> 8) & 15)
        let lim: i64 = 1_000_000_000_000_000_000
        let aLo = lv[0] as i64
        let aHi = lv[1] as i64
        let bLo = rv[0] as i64
        let bHi = rv[1] as i64
        if ty < 1 || ty > 8 || !SpecEnv.inSafeRange(aLo, aHi, lim) || !SpecEnv.inSafeRange(bLo, bHi, lim) { return false }
        let resLo: i64 = op == 57 ? (aLo +% bLo) : (aLo -% bHi)
        let resHi: i64 = op == 57 ? (aHi +% bHi) : (aHi -% bLo)
        SpecMathAlg.finishGuardedWrap(op: op, ty: ty, resLo: resLo, resHi: resHi, inexact: inexact, lim: lim, &out)
    }

    /// Copies an interval triple `[lo, hi, flags]` from `srcV` into `out` and returns `true`.
    pub static fun copyInterval(_ srcV: Span<u64>, out: inout Span<u64>) -> bool { out[0] = srcV[0]
        out[1] = srcV[1]
        out[2] = srcV[2]
        true }

    private static fun joinOneSidedTernary(_ tv: Span<u64>, _ ev: Span<u64>, ub: u64, tyBits: u64, propSignedWrap: bool, out: inout Span<u64>) -> bool {
        if ub == 3 { if propSignedWrap { out[0] = 0
                out[1] = 0
                out[2] = 3
                return true }
            return false }
        let inex: u64 = (tv[2] | ev[2]) & 4
        if ub == 2 { let t0 = tv[0] as i64
            let e0 = ev[0] as i64
            out[0] = (t0 < e0 ? t0 : e0) as u64
            out[1] = 0
            out[2] = 2 | tyBits | inex
            return true }
        let t1 = tv[1] as i64
        let e1 = ev[1] as i64
        out[0] = 0
        out[1] = (t1 > e1 ? t1 : e1) as u64
        out[2] = 1 | tyBits | inex
        true
    }

    /// Joins narrowed ternary arm intervals `tv` and `ev`, preserving type-width tags and one-sided bounds.
    pub static fun joinTernaryArms(_ tv: Span<u64>, _ ev: Span<u64>, isIdentCond: bool, isSimpleExactCond: bool, propSignedWrap: bool, out: inout Span<u64>) -> bool {
        let tTy: u64 = tv[2] & 0x0F00
        let tyBits: u64 = tTy != 0 ? tTy : (ev[2] & 0x0F00)
        let ub: u64 = (tv[2] | ev[2]) & 3
        if ub != 0 { return SpecMathAlg.joinOneSidedTernary(tv, ev, ub: ub, tyBits: tyBits, propSignedWrap: propSignedWrap, &out) }
        let t0 = tv[0] as i64
        let e0 = ev[0] as i64
        let t1 = tv[1] as i64
        let e1 = ev[1] as i64
        out[0] = (t0 < e0 ? t0 : e0) as u64
        out[1] = (t1 > e1 ? t1 : e1) as u64
        let lim: i64 = 9_223_372_036_854_775_806
        let contiguous: bool = t1 <= lim && e1 <= lim && t0 <= e1 +% 1 && e0 <= t1 +% 1
        out[2] = ((isIdentCond || (isSimpleExactCond && contiguous)) ? ((tv[2] | ev[2]) & 4) : 4) | tyBits
        true
    }

    /// Checks a 2-variable relational `ensures` (`lhs - rhs op 0`) using canonical `diff(baseA, baseB)` in `env`.
    /// Returns `0` = not applicable, `1` = PROVED (`rep[3] +%= 1`), `2` = REFUTED.
    pub static fun checkTwoVarAffine(
        _ env: Span<u64>, op: u32, baseA: u32, lOffLo: i64, lOffHi: i64, baseB: u32, rOffLo: i64, rOffHi: i64, strict: bool, rep: inout Span<u32>
    ) -> u32 {
        var dv = Span<u64>(stack: 4)
        if !SpecMathAlg.queryDiff(env, a: baseA, b: baseB, &dv) { return 0 }
        let dUb: u64 = dv[2] & 3
        let dLo: i64 = (dUb & 1) != 0 ? 0 : ((dv[0] as i64) +% lOffLo -% rOffHi)
        let dHi: i64 = (dUb & 2) != 0 ? 0 : ((dv[1] as i64) +% lOffHi -% rOffLo)
        SpecMathAlg.decideTwoVarDiff(dUb: dUb, op: op, dLo: dLo, dHi: dHi, inexact: (dv[2] & 4) != 0, strict: strict, &rep)
    }
}

test "SpecMathAlg proves 2-var diffs, exact squares, modulo bounds, and widening casts" {
    var env = Span<u64>(stack: 64)
    SpecMathAlg.narrowDiff(&env, a: 100, b: 200, lo: 0, hi: 0, ub: 1) // a - b <= 0
    var rep = Span<u32>(stack: 8)
    // a + 5 <= b + 5 -> PROVED (1); a + 5 >= b + 5 -> REFUTED (2)!
    expect(SpecMathAlg.checkTwoVarAffine(env, op: 50, baseA: 100, lOffLo: 5, lOffHi: 5, baseB: 200, rOffLo: 5, rOffHi: 5, strict: false, &rep) == 1 && rep[3] == 1)
    expect(SpecMathAlg.checkTwoVarAffine(env, op: 51, baseA: 100, lOffLo: 5, lOffHi: 5, baseB: 200, rOffLo: 5, rOffHi: 5, strict: false, &rep) == 2)
    // Unbounded u64 % 97 -> exact [0, 96]
    var lv = Span<u64>(stack: 4)
    var rv = Span<u64>(stack: 4)
    var out = Span<u64>(stack: 4)
    lv[0] = 0
    lv[1] = 0
    lv[2] = 2
    rv[0] = 97
    rv[1] = 97
    rv[2] = 0
    expect(SpecMathAlg.evalBitOrModInterval(op: 56, lOk: true, rOk: true, lv, rv, &out) && (out[0] as i64) == 0 && (out[1] as i64) == 96 && out[2] == 0)
}
