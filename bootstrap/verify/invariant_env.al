/// Self-hosted field-interval environment & bound predicates for AX-2 `invariant { ... }` verification.
mod bootstrap.verify.invariant_env

use bootstrap.lexer.token
use bootstrap.ast.arena
use bootstrap.emit.llvm_obj

/// Flat stack-allocated field-interval environment `[count, ..., k, lo, hi, ub]` for `InvariantVerifier`.
pub struct InvariantEnv {
    pub fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u32 {
        if (ti as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        var h: u32 = 2166136261
        for i in 0..len { if off +% i < src.count { h = (h ^ (src[off +% i] as u32)) *% 16777619 } }
        h
    }

    pub fun selfFieldHash(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> u32 {
        if AstArena.nodeKind(ast, node) != AstKind.member() { return 0 }
        let base: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, base) != AstKind.ident() { return 0 }
        let ti: usize = AstArena.nodeToken(ast, base) as usize
        if ti >= tokens.count || !AstArena.tokenIsWord(src, tokens[ti], 0x666C6573, len: 4) { return 0 }
        InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node))
    }

    pub fun evalIntLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, mut out: Span<u64>) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 0 {
            let v: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, node))
            if v > 0x7FFF_FFFF_FFFF_FFFF { return false }
            out[0] = v
            return true
        }
        if k != AstKind.unary() || AstArena.nodeAux(ast, node) != 53 { return false }
        let sub: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, sub) != AstKind.intLiteral() { return false }
        let raw: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, sub))
        if raw > 0x7FFF_FFFF_FFFF_FFFF { return false }
        out[0] = (0 -% (raw as i64)) as u64
        true
    }

    pub fun flipCmp(_ op: u32) -> u32 {
        switch op {
            case 45 { 46 }
            case 46 { 45 }
            case 50 { 51 }
            case 51 { 50 }
            default { op }
        }
    }

    pub fun findField(_ env: Span<u64>, k: u32) -> usize {
        let n: usize = env[0] as usize
        let ku: u64 = k as u64
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && env[b] == ku { return b }
        }
        0xFFFF_FFFF
    }

    pub fun bindField(mut env: Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) {
        let b: usize = InvariantEnv.findField(env, k: k)
        if b != 0xFFFF_FFFF && b +% 3 < env.count {
            env[b +% 1] = lo as u64
            env[b +% 2] = hi as u64
            env[b +% 3] = ub as u64
            return
        }
        let n: usize = env[0] as usize
        let nb: usize = 4 +% (n *% 4)
        if n < 32 && nb +% 3 < env.count {
            env[nb] = k as u64
            env[nb +% 1] = lo as u64
            env[nb +% 2] = hi as u64
            env[nb +% 3] = ub as u64
            env[0] = (n +% 1) as u64
        }
    }

    pub fun narrowField(mut env: Span<u64>, k: u32, nLo: i64, nHi: i64, nUb: u32) {
        let b: usize = InvariantEnv.findField(env, k: k)
        if b == 0xFFFF_FFFF {
            InvariantEnv.bindField(mut env, k: k, lo: nLo, hi: nHi, ub: nUb)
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

    pub fun narrowByOp(mut env: Span<u64>, fh: u32, op: u32, c: i64) {
        switch op {
            case 48 { InvariantEnv.narrowField(mut env, k: fh, nLo: c, nHi: c, nUb: 0) }
            case 51 { InvariantEnv.narrowField(mut env, k: fh, nLo: c, nHi: 0, nUb: 2) }
            case 46 { InvariantEnv.narrowField(mut env, k: fh, nLo: c +% 1, nHi: 0, nUb: 2) }
            case 50 { InvariantEnv.narrowField(mut env, k: fh, nLo: 0, nHi: c, nUb: 1) }
            case 45 { InvariantEnv.narrowField(mut env, k: fh, nLo: 0, nHi: c -% 1, nUb: 1) }
            default {}
        }
    }

    pub fun extractFieldConstCmp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, mut out: Span<u64>
    ) -> u32 {
        let fhL: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        if fhL != 0 && InvariantEnv.evalIntLit(src, tokens, ast, node: rhs, mut out) {
            out[1] = op as u64
            return fhL
        }
        let fhR: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: rhs)
        if fhR != 0 && InvariantEnv.evalIntLit(src, tokens, ast, node: lhs, mut out) {
            out[1] = InvariantEnv.flipCmp(op) as u64
            return fhR
        }
        0
    }

    pub fun isBoundProven(lo: i64, hi: i64, ub: u64, op: u32, c: i64) -> bool {
        if op == 48 { return (ub & 3) == 0 && lo == c && hi == c }
        if (ub & 1) == 0 && (op == 51 ? lo >= c : (op == 46 && lo > c)) { return true }
        (ub & 2) == 0 && (op == 50 ? hi <= c : (op == 45 && hi < c))
    }
}
