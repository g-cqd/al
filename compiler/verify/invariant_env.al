/// Self-hosted field-interval environment and constant/relational bound predicates for AX-2 (RT-AX-2P1).
proven mod compiler.verify.invariant_env

use compiler.ast.arena
use compiler.emit.llvm_obj
use compiler.lexer.token

/// Flat stack-allocated field-interval environment `[count, ..., k, lo, hi, ub]` for `InvariantVerifier`.
pub struct InvariantEnv {
    pub static fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u32 {
        if (ti as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[ti as usize]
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

    pub static fun isSelfIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti = AstArena.nodeToken(ast, node) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x666C6573, len: 4)
    }

    pub static fun selfFieldHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> u32 {
        if AstArena.nodeKind(ast, node) != AstKind.member() {
            return 0
        }
        if !InvariantEnv.isSelfIdent(src, tokens, ast, node: AstArena.nodeA(ast, node)) {
            return 0
        }
        InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node))
    }

    pub static fun evalIntLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, out: inout Span<u64>) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 0 {
            let v: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, node))
            if v > 0x7FFF_FFFF_FFFF_FFFF {
                return false
            }
            out[0] = v
            return true
        }
        if k != AstKind.unary() || AstArena.nodeAux(ast, node) != 53 {
            return false
        }
        let sub: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, sub) != AstKind.intLiteral() {
            return false
        }
        let raw: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, sub))
        if raw > 0x7FFF_FFFF_FFFF_FFFF {
            return false
        }
        out[0] = (0 -% (raw as i64)) as u64
        true
    }

    pub static fun flipCmp(_ op: u32) -> u32 {
        switch op {
            case 45 { 46 }
            case 46 { 45 }
            case 50 { 51 }
            case 51 { 50 }
            default { op }
        }
    }

    pub static fun findField(_ env: Span<u64>, k: u32) -> usize {
        let n = env[0] as usize
        let ku = k as u64
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && env[b] == ku {
                return b
            }
        }
        0xFFFF_FFFF
    }

    pub static fun bindField(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) {
        let b: usize = InvariantEnv.findField(env, k: k)
        if b != 0xFFFF_FFFF && b +% 3 < env.count {
            env[b +% 1] = lo as u64
            env[b +% 2] = hi as u64
            env[b +% 3] = ub as u64
            return
        }
        let n = env[0] as usize
        let nb: usize = 4 +% (n *% 4)
        if n < 32 && nb +% 3 < env.count {
            env[nb] = k as u64
            env[nb +% 1] = lo as u64
            env[nb +% 2] = hi as u64
            env[nb +% 3] = ub as u64
            env[0] = (n +% 1) as u64
        }
    }

    /// Havocs every field currently present in `env` (used for whole `self = ...` or `mut self` escape).
    pub static fun havocAllFields(env: inout Span<u64>) {
        let n = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count {
                env[b +% 3] = 3
            }
        }
    }

    pub static fun narrowField(env: inout Span<u64>, k: u32, nLo: i64, nHi: i64, nUb: u32) {
        let b: usize = InvariantEnv.findField(env, k: k)
        if b == 0xFFFF_FFFF {
            InvariantEnv.bindField(&env, k: k, lo: nLo, hi: nHi, ub: nUb)
            return
        }
        if (nUb & 1) == 0 && ((env[b +% 3] & 1) != 0 || nLo > (env[b +% 1] as i64)) {
            env[b +% 1] = nLo as u64
            env[b +% 3] = env[b +% 3] & 2
        }
        if (nUb & 2) == 0 && ((env[b +% 3] & 2) != 0 || nHi < (env[b +% 2] as i64)) {
            env[b +% 2] = nHi as u64
            env[b +% 3] = env[b +% 3] & 1
        }
    }

    /// Narrows `fh` by `self.fh op c`; returns `1` on impossible `> i64.max` or `< i64.min` (RT-AX-2P1 CRITICAL-5).
    pub static fun narrowByOp(env: inout Span<u64>, fh: u32, op: u32, c: i64) -> u32 {
        let i64Max = 0x7FFF_FFFF_FFFF_FFFF as i64
        let i64Min = (0x8000_0000_0000_0000 as u64) as i64
        if (op == 46 && c == i64Max) || (op == 45 && c == i64Min) {
            return 1
        }
        switch op {
            case 48 { InvariantEnv.narrowField(&env, k: fh, nLo: c, nHi: c, nUb: 0) }
            case 51 { InvariantEnv.narrowField(&env, k: fh, nLo: c, nHi: 0, nUb: 2) }
            case 46 { InvariantEnv.narrowField(&env, k: fh, nLo: c +% 1, nHi: 0, nUb: 2) }
            case 50 { InvariantEnv.narrowField(&env, k: fh, nLo: 0, nHi: c, nUb: 1) }
            case 45 { InvariantEnv.narrowField(&env, k: fh, nLo: 0, nHi: c -% 1, nUb: 1) }
            default {}
        }
        0
    }

    pub static fun extractFieldConstCmp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, out: inout Span<u64>
    ) -> u32 {
        let fhL: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        if fhL != 0 && InvariantEnv.evalIntLit(src, tokens, ast, node: rhs, &out) {
            out[1] = op as u64
            return fhL
        }
        let fhR: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: rhs)
        if fhR != 0 && InvariantEnv.evalIntLit(src, tokens, ast, node: lhs, &out) {
            out[1] = InvariantEnv.flipCmp(op) as u64
            return fhR
        }
        0
    }

    private static fun checkLoOrHi(lo: i64, hi: i64, ub: u64, op: u32, c: i64) -> bool {
        if (ub & 1) == 0 && (op == 51 ? lo >= c : (op == 46 && lo > c)) {
            return true
        }
        (ub & 2) == 0 && (op == 50 ? hi <= c : (op == 45 && hi < c))
    }

    pub static fun isBoundProven(lo: i64, hi: i64, ub: u64, op: u32, c: i64) -> bool {
        if op == 48 {
            return (ub & 3) == 0 && lo == c && hi == c
        }
        if op == 49 {
            return InvariantEnv.checkLoOrHi(lo: lo, hi: hi, ub: ub, op: 45, c: c) || InvariantEnv.checkLoOrHi(lo: lo, hi: hi, ub: ub, op: 46, c: c)
        }
        InvariantEnv.checkLoOrHi(lo: lo, hi: hi, ub: ub, op: op, c: c)
    }

    private static fun relLtOrGt(lo1: i64, hi1: i64, u1: u64, lo2: i64, hi2: i64, u2: u64, op: u32) -> bool {
        if (u1 & 2) == 0 && (u2 & 1) == 0 && (op == 45 ? hi1 < lo2 : (op == 50 && hi1 <= lo2)) {
            return true
        }
        (u1 & 1) == 0 && (u2 & 2) == 0 && (op == 46 ? lo1 > hi2 : (op == 51 && lo1 >= hi2))
    }

    /// Sound interval check for field-vs-field comparisons `self.f1 op self.f2` (RT-AX-2P1 CRITICAL-2).
    pub static fun isRelBoundProven(_ env: Span<u64>, b1: usize, b2: usize, op: u32) -> bool {
        if b1 +% 3 >= env.count || b2 +% 3 >= env.count {
            return false
        }
        let lo1 = env[b1 +% 1] as i64
        let hi1 = env[b1 +% 2] as i64
        let u1: u64 = env[b1 +% 3]
        let lo2 = env[b2 +% 1] as i64
        let hi2 = env[b2 +% 2] as i64
        let u2: u64 = env[b2 +% 3]
        if op == 48 {
            return (u1 & 3) == 0 && (u2 & 3) == 0 && lo1 == hi1 && lo2 == hi2 && lo1 == lo2
        }
        if op == 49 {
            return InvariantEnv.relLtOrGt(lo1: lo1, hi1: hi1, u1: u1, lo2: lo2, hi2: hi2, u2: u2, op: 45) || InvariantEnv.relLtOrGt(lo1: lo1, hi1: hi1, u1: u1, lo2: lo2, hi2: hi2, u2: u2, op: 46)
        }
        InvariantEnv.relLtOrGt(lo1: lo1, hi1: hi1, u1: u1, lo2: lo2, hi2: hi2, u2: u2, op: op)
    }

    pub static fun isLoopOrCase(_ k: u32) -> bool {
        k == AstKind.caseArm() || k == AstKind.forRange() || k == AstKind.forCondition() || k == AstKind.forIn()
    }

    pub static fun isMutSelfOrInit(_ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> bool {
        if (AstArena.nodeAux(ast, fnNode) & 16) != 0 {
            return true
        }
        let meta = AstArena.nodeA(ast, fnNode) as usize
        if meta +% 1 >= extra.count || extra[meta +% 1] == 0 {
            return false
        }
        let pOff = extra[meta] as usize
        pOff < extra.count && (AstArena.nodeAux(ast, extra[pOff]) & 3) == 3
    }

    pub static fun checkEncapAndSat(_ fAux: Span<u32>, _ refFlags: Span<u32>, fCnt: usize, _ env: Span<u64>) -> u32 {
        var errs: u32 = 0
        for i in 0..fCnt {
            if refFlags[i] != 0 && (fAux[i] & 3) == 3 {
                errs = errs +% 1
            }
        }
        let nEnv = env[0] as usize
        for i in 0..nEnv {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && (env[b +% 3] & 3) == 0 && (env[b +% 1] as i64) > (env[b +% 2] as i64) {
                errs = errs +% 1
            }
        }
        errs
    }

    /// Records a directed relational inequality `loH < hiH` (`strict == 1`) or `loH <= hiH` (`strict == 0`)
    /// into `edges` (`[count, lo, hi, strict, ...]`) and returns `1` on a strict cycle (`a < b && b <= a`) (RT-AX-2P1-v2 M-2).
    pub static fun recordRelEdge(edges: inout Span<u32>, loH: u32, hiH: u32, strict: u32) -> u32 {
        if loH == hiH {
            return strict
        }
        let n = edges[0] as usize
        for i in 0..n {
            let b: usize = 1 +% (i *% 3)
            if b +% 2 < edges.count && edges[b] == hiH && edges[b +% 1] == loH && (strict != 0 || edges[b +% 2] != 0) {
                return 1
            }
        }
        let nb: usize = 1 +% (n *% 3)
        if n < 16 && nb +% 2 < edges.count {
            edges[nb] = loH
            edges[nb +% 1] = hiH
            edges[nb +% 2] = strict
            edges[0] = (n +% 1) as u32
        }
        0
    }

    /// Returns `true` iff `initNode` matches `callN`'s exact argument count & labeled argument names (RT-AX-2P1-v2 H-1).
    pub static fun initMatchesCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, initNode: u32, callN: u32
    ) -> bool {
        let meta = AstArena.nodeA(ast, initNode) as usize
        if meta +% 1 >= extra.count {
            return false
        }
        let pOff = extra[meta] as usize
        let pCnt = extra[meta +% 1] as usize
        let aOff = AstArena.nodeB(ast, callN) as usize
        let aCnt = AstArena.nodeAux(ast, callN) as usize
        if pCnt != aCnt {
            return false
        }
        for i in 0..aCnt {
            if aOff +% i >= extra.count || pOff +% i >= extra.count {
                return false
            }
            let lblTok: u32 = AstArena.nodeToken(ast, extra[aOff +% i])
            if lblTok != 0 {
                let pHash: u32 = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, extra[pOff +% i]))
                if InvariantEnv.hashTok(src, tokens, lblTok -% 1) != pHash {
                    return false
                }
            }
        }
        true
    }

    pub static fun recordFieldRel(edges: inout Span<u32>, fhL: u32, fhR: u32, op: u32) -> u32 {
        if op == 45 || op == 50 {
            return InvariantEnv.recordRelEdge(&edges, loH: fhL, hiH: fhR, strict: op == 45 ? 1 : 0)
        }
        if op == 46 || op == 51 {
            return InvariantEnv.recordRelEdge(&edges, loH: fhR, hiH: fhL, strict: op == 46 ? 1 : 0)
        }
        (op == 49 && fhL == fhR) ? 1 : 0
    }

    pub static fun isCtorUnaryKind(_ k: u32) -> bool {
        k == AstKind.expressionStatement() || k == AstKind.returnStatement() || k == AstKind.deferStatement()
            || k == AstKind.callArgument() || k == AstKind.unary() || k == AstKind.castExpression()
    }

    pub static fun isCtorRhsKind(_ k: u32) -> bool {
        k == AstKind.letStatement() || k == AstKind.variableStatement()
            || k == AstKind.assignStatement() || InvariantEnv.isLoopOrCase(k)
    }
}

test "InvariantEnv records relational edges and classifies constructor statement kinds" {
    var edges = Span<u32>(stack: 32)
    edges[0] = 0
    expect(InvariantEnv.recordFieldRel(&edges, fhL: 10, fhR: 20, op: 45) == 0 && edges[0] == 1)
    expect(InvariantEnv.recordFieldRel(&edges, fhL: 10, fhR: 10, op: 49) == 1)
    expect(InvariantEnv.isCtorUnaryKind(AstKind.returnStatement()) && !InvariantEnv.isCtorUnaryKind(AstKind.letStatement()))
    expect(InvariantEnv.isCtorRhsKind(AstKind.letStatement()) && InvariantEnv.isCtorRhsKind(AstKind.assignStatement()))
}
