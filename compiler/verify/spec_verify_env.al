/// Pure-`al` Spec Interval Environment & Arithmetic Operators (`proven`).
///
/// Extracted from `SpecEval` (`compiler.verify.spec_verify_eval`) so variable-environment
/// bookkeeping, interval joins, and safe checked/wrapping/shift arithmetic stay cleanly
/// separated from AST expression evaluation and `requires` narrowing.
proven mod compiler.verify.spec_verify_env

use compiler.ast.arena
use compiler.emit.llvm_obj
use compiler.lexer.token

/// Flat variable-interval environment and arithmetic combinators for `SpecVerifier`.
pub struct SpecEnv {
    /// Computes a 32-bit FNV-1a key for token `tokIdx`.
    pub static fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, _ tokIdx: u32) -> u32 {
        let ti = tokIdx as usize
        if ti >= tokens.count {
            return tokIdx
        }
        let t: u64 = tokens[ti]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        var h: u32 = 2166136261
        for i in 0..len {
            if off +% i < src.count {
                h = (h ^ (src[off +% i] as u32)) *% 16777619
            }
        }
        h
    }

    /// Looks up key `k` in `env` (`[0]=count`, entries at `4 + 4*i`), returning its slot offset or `0xFFFF_FFFF`.
    pub static fun findVar(_ env: Span<u64>, k: u32) -> usize {
        if env.count < 4 {
            return 0xFFFF_FFFF
        }
        var i = env[0] as usize
        for i > 0 limit 32 {
            i -%= 1
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && (env[b] as u32) == k {
                return b
            }
        }
        0xFFFF_FFFF
    }

    /// Binds or updates variable `k` with interval `[lo, hi]` and unbounded/inexact flags `ub`.
    pub static fun bindVar(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) {
        let ex: usize = SpecEnv.findVar(env, k: k)
        if ex != 0xFFFF_FFFF {
            env[ex +% 1] = lo as u64
            env[ex +% 2] = hi as u64
            env[ex +% 3] = ub as u64
            return
        }
        let n = env[0] as usize
        let b: usize = 4 +% (n *% 4)
        if n < 32 && b +% 3 < env.count {
            env[b] = k as u64
            env[b +% 1] = lo as u64
            env[b +% 2] = hi as u64
            env[b +% 3] = ub as u64
            env[0] = (n +% 1) as u64
        }
    }

    /// Pushes a new scoped binding for `k` onto `env`, returning `false` if full.
    pub static fun pushVar(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) -> bool {
        let n = env[0] as usize
        let b: usize = 4 +% (n *% 4)
        if n >= 32 || b +% 3 >= env.count {
            return false
        }
        env[b] = k as u64
        env[b +% 1] = lo as u64
        env[b +% 2] = hi as u64
        env[b +% 3] = ub as u64
        env[0] = (n +% 1) as u64
        true
    }

    /// Copies `srcEnv` into `dstEnv`.
    pub static fun copyEnv(_ srcEnv: Span<u64>, dstEnv: inout Span<u64>) {
        let n: usize = srcEnv.count < dstEnv.count ? srcEnv.count : dstEnv.count
        for i in 0..n {
            dstEnv[i] = srcEnv[i]
        }
    }

    private static fun joinSlot(env: inout Span<u64>, b: usize, _ altEnv: Span<u64>, k: u32) {
        let ab: usize = SpecEnv.findVar(altEnv, k: k)
        if ab == 0xFFFF_FFFF {
            env[b +% 3] = 7
            return
        }
        let u: u64 = env[b +% 3] | altEnv[ab +% 3]
        if (u & 3) != 0 {
            env[b +% 3] = u
            return
        }
        let aLo = env[b +% 1] as i64
        let aHi = env[b +% 2] as i64
        let bLo = altEnv[ab +% 1] as i64
        let bHi = altEnv[ab +% 2] as i64
        env[b +% 1] = (aLo < bLo ? aLo : bLo) as u64
        env[b +% 2] = (aHi > bHi ? aHi : bHi) as u64
        env[b +% 3] = u
    }

    /// Joins two branch environments `envT` and `envE` soundly into `env`.
    pub static fun joinEnvs(env: inout Span<u64>, _ envT: Span<u64>, _ envE: Span<u64>) {
        SpecEnv.copyEnv(envT, &env)
        let n = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count {
                SpecEnv.joinSlot(&env, b: b, envE, k: env[b] as u32)
            }
        }
    }

    /// Returns `true` iff any bounded variable in `env` has an empty (`lo > hi`) interval.
    pub static fun hasEmptyInterval(_ env: Span<u64>) -> bool {
        let n = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && (env[b +% 3] & 3) == 0 && (env[b +% 1] as i64) > (env[b +% 2] as i64) {
                return true
            }
        }
        false
    }

    /// Merges one branch return interval `tmp` into `out`; returns `true`.
    pub static fun mergeRet(out: inout Span<u64>, hasIn: bool, _ tmp: Span<u64>) -> bool {
        if (tmp[2] & 3) != 0 {
            out[2] |= tmp[2]
            return true
        }
        if !hasIn {
            out[0] = tmp[0]
            out[1] = tmp[1]
            out[2] = tmp[2]
            return true
        }
        if (tmp[0] as i64) < (out[0] as i64) {
            out[0] = tmp[0]
        }
        if (tmp[1] as i64) > (out[1] as i64) {
            out[1] = tmp[1]
        }
        out[2] |= tmp[2] & 4
        true
    }

    /// Intersects variable `k` with `[nLo, nHi]` according to `nUb` (preserving type-width bits `8..11`).
    pub static fun narrowVar(env: inout Span<u64>, k: u32, nLo: i64, nHi: i64, nUb: u32) {
        let b: usize = SpecEnv.findVar(env, k: k)
        if b == 0xFFFF_FFFF {
            SpecEnv.bindVar(&env, k: k, lo: nLo, hi: nHi, ub: nUb)
            return
        }
        let tyBits: u64 = env[b +% 3] & 0x0F00
        if (nUb & 1) == 0 && ((env[b +% 3] & 1) != 0 || nLo > (env[b +% 1] as i64)) {
            env[b +% 1] = nLo as u64
            env[b +% 3] = (env[b +% 3] & 2) | tyBits
        }
        if (nUb & 2) == 0 && ((env[b +% 3] & 2) != 0 || nHi < (env[b +% 2] as i64)) {
            env[b +% 2] = nHi as u64
            env[b +% 3] = (env[b +% 3] & 1) | tyBits
        }
    }

    /// Evaluates an integer literal or negated integer literal node into `out[0..2]`.
    pub static fun evalIntLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, out: inout Span<u64>) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 0 {
            let v: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, node))
            if v > 0x7FFF_FFFF_FFFF_FFFF {
                return false
            }
            out[0] = v
            out[1] = v
            out[2] = 0
            return true
        }
        if k != AstKind.unary() || AstArena.nodeAux(ast, node) != 53 {
            return false
        }
        let sub: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, sub) != AstKind.intLiteral() || AstArena.nodeAux(ast, sub) != 0 {
            return false
        }
        let raw: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, sub))
        if raw > 0x7FFF_FFFF_FFFF_FFFF {
            return false
        }
        let v: i64 = 0 -% (raw as i64)
        out[0] = v as u64
        out[1] = v as u64
        out[2] = 0
        true
    }

    /// Returns `true` iff `[lo, hi]` lies inside `[-lim, lim]`.
    pub static fun inSafeRange(_ lo: i64, _ hi: i64, _ lim: i64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lim >= 0
    } {
        lo >= -lim && hi <= lim
    }

    /// Combines interval bounds for `+`, `-`, `+%`, `-%`.
    pub static fun combineAddSub(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let lim: i64 = 1_000_000_000_000_000_000
        if !SpecEnv.inSafeRange(aLo, aHi, lim) || !SpecEnv.inSafeRange(bLo, bHi, lim) {
            return false
        }
        if op == 52 || op == 57 {
            out[0] = (aLo +% bLo) as u64
            out[1] = (aHi +% bHi) as u64
            out[2] = 0
            return true
        }
        if op == 58 && aLo >= 0 && aLo < bHi {
            // Unsigned wrapping subtraction `a -% b` with `0 <= a < b` wraps past 0 to `u64.max - (b - a - 1)`.
            out[0] = 0
            out[1] = 0
            out[2] = 2
            return true
        }
        if op == 53 || op == 58 {
            out[0] = (aLo -% bHi) as u64
            out[1] = (aHi -% bLo) as u64
            out[2] = 0
            return true
        }
        false
    }

    /// Combines interval bounds for `*` and `*%`.
    pub static fun combineMul(isWrap: bool, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let _w: bool = isWrap
        let lim: i64 = 1_000_000_000
        if !SpecEnv.inSafeRange(aLo, aHi, lim) || !SpecEnv.inSafeRange(bLo, bHi, lim) {
            return false
        }
        let p0: i64 = aLo *% bLo
        let p1: i64 = aLo *% bHi
        let p2: i64 = aHi *% bLo
        let p3: i64 = aHi *% bHi
        let m0: i64 = p0 < p1 ? p0 : p1
        let m1: i64 = p2 < p3 ? p2 : p3
        let x0: i64 = p0 > p1 ? p0 : p1
        let x1: i64 = p2 > p3 ? p2 : p3
        out[0] = (m0 < m1 ? m0 : m1) as u64
        out[1] = (x0 > x1 ? x0 : x1) as u64
        out[2] = 0
        true
    }

    private static fun combineShiftLeft(aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let lim: i64 = 1_000_000_000
        if aLo < 0 || aHi > lim || bLo != bHi || bLo < 0 || bLo > 30 {
            return false
        }
        out[0] = (aLo << bLo) as u64
        out[1] = (aHi << bLo) as u64
        out[2] = 0
        true
    }

    private static fun isWrapU8Add(_ lv: Span<u64>, _ rv: Span<u64>) -> bool {
        ((lv[2] >> 8) & 15) == 1 && (lv[2] & 3) == 0 && (rv[2] & 3) == 0 && ((lv[1] as i64) +% (rv[1] as i64)) > 255
    }

    private static fun isWrap64Add(_ lv: Span<u64>, _ rv: Span<u64>) -> bool {
        let ty: u64 = (lv[2] >> 8) & 15
        (ty == 4 || ty == 8) && (lv[2] & 2) != 0 && (rv[2] & 3) == 0 && (rv[1] as i64) >= 1
    }

    /// Checks whether a wrapping `+%` / `-%` expression can wrap around its operand's concrete type width.
    private static fun narrowUnsignedWrap(op: u32, ty: u64, aHi: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let maxV: i64 = ty == 1 ? 255 : (ty == 2 ? 65_535 : 4_294_967_295)
        let wraps: bool = op == 57 ? (aHi +% bHi > maxV) : (aHi > 0 && bHi > 0 && (aHi > maxV / bHi || aHi *% bHi > maxV))
        if !wraps {
            return false
        }
        out[0] = 0
        out[1] = maxV as u64
        out[2] = ty << 8
        true
    }

    private static fun narrowSignedWrap(op: u32, ty: u64, aHi: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let maxV: i64 = ty == 5 ? 127 : (ty == 6 ? 32_767 : 2_147_483_647)
        let minV: i64 = ty == 5 ? -128 : (ty == 6 ? -32_768 : -2_147_483_648)
        let wraps: bool = op == 57 ? (aHi +% bHi > maxV) : (aHi > 0 && bHi > 0 && aHi *% bHi > maxV)
        if !wraps {
            return false
        }
        out[0] = minV as u64
        out[1] = maxV as u64
        out[2] = ty << 8
        true
    }

    private static fun evalNarrowWrapRange(op: u32, _ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>) -> bool {
        if (op != 57 && op != 59) || (lv[2] & 3) != 0 || (rv[2] & 3) != 0 {
            return false
        }
        let lt: u64 = (lv[2] >> 8) & 15
        let ty: u64 = lt != 0 ? lt : ((rv[2] >> 8) & 15)
        if ty >= 1 && ty <= 3 {
            return SpecEnv.narrowUnsignedWrap(op: op, ty: ty, aHi: lv[1] as i64, bHi: rv[1] as i64, &out)
        }
        (ty >= 5 && ty <= 7) ? SpecEnv.narrowSignedWrap(op: op, ty: ty, aHi: lv[1] as i64, bHi: rv[1] as i64, &out) : false
    }

    /// Handles `+%` / `-%` / `*%` wraparound and narrow integer (`u8/u16/u32/i8/i16/i32`) wrap widening.
    pub static fun evalWrapOverflow(op: u32, _ lv: Span<u64>, _ rv: Span<u64>, out: inout Span<u64>) -> bool {
        if op == 57 && SpecEnv.isWrapU8Add(lv, rv) {
            out[0] = 0
            out[1] = 255
            out[2] = 0
            return true
        }
        if SpecEnv.evalNarrowWrapRange(op: op, lv, rv, &out) {
            return true
        }
        if op == 57 && SpecEnv.isWrap64Add(lv, rv) {
            out[0] = 0
            out[1] = 0
            out[2] = ((lv[2] >> 8) & 15) == 8 ? 3 : 18
            return true
        }
        if op == 58 && (lv[2] & 3) == 0 && (lv[0] as i64) == 0 && (lv[1] as i64) == 0 && (rv[2] & 1) != 0 {
            out[0] = 0
            out[1] = 0
            out[2] = 3
            return true
        }
        false
    }

    private static fun isWrapZeroRefuted(op: u32, c: i64) -> bool {
        (op == 51 && c > 0) || (op == 46 && c >= 0) || (op == 48 && c > 0)
    }

    private static fun isUnboundedBelowRefuted(_ op: u32) -> bool {
        op == 46 || op == 51 || op == 48 || op == 49
    }

    private static fun isUnboundedAboveRefuted(_ op: u32) -> bool {
        op == 45 || op == 50 || op == 48 || op == 49
    }

    /// Refutes an unbounded LHS interval when `op` requires a finite upper or lower bound,
    /// OR when an unsigned wrapping `+%` wrapped past `u64.max` to `0` (`ub & 16`) and `op` claims `>= c` (`c > 0`).
    pub static fun checkUnboundedRefutation(op: u32, ub: u64, c: i64) -> u32 {
        if (ub & 16) != 0 && SpecEnv.isWrapZeroRefuted(op: op, c: c) {
            return 1
        }
        if (ub & 2) != 0 && SpecEnv.isUnboundedAboveRefuted(op) {
            return 1
        }
        ((ub & 1) != 0 && SpecEnv.isUnboundedBelowRefuted(op)) ? 1 : 0
    }

    /// Combines interval bounds for `*`, `*%`, `/`, `%`, and `<<` by a small constant shift.
    pub static fun combineMulDivShift(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        if op == 54 || op == 59 {
            return SpecEnv.combineMul(isWrap: op == 59, aLo: aLo, aHi: aHi, bLo: bLo, bHi: bHi, &out)
        }
        if op == 90 {
            return SpecEnv.combineShiftLeft(aLo: aLo, aHi: aHi, bLo: bLo, bHi: bHi, &out)
        }
        if aLo < 0 || bLo != bHi || bLo <= 0 {
            return false
        }
        if op == 56 {
            out[0] = 0
            out[1] = (bLo -% 1) as u64
            out[2] = 0
            return true
        }
        if op == 55 {
            out[0] = (aLo / bLo) as u64
            out[1] = (aHi / bLo) as u64
            out[2] = 0
            return true
        }
        false
    }
}

test "SpecEnv binds, narrows, joins, and combines shift-left intervals cleanly" {
    var env = Span<u64>(stack: 32)
    SpecEnv.bindVar(&env, k: 7, lo: 0, hi: 255, ub: 0)
    SpecEnv.narrowVar(&env, k: 7, nLo: 4, nHi: 15, nUb: 0)
    let b: usize = SpecEnv.findVar(env, k: 7)
    expect(b != 0xFFFF_FFFF && (env[b +% 1] as i64) == 4 && (env[b +% 2] as i64) == 15)
    var out = Span<u64>(stack: 4)
    expect(SpecEnv.combineMulDivShift(op: 90, aLo: 0, aHi: 15, bLo: 2, bHi: 2, &out))
    expect((out[0] as i64) == 0 && (out[1] as i64) == 60)
}
