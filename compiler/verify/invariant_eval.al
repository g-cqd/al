/// Sound expression interval & spec-precondition evaluator for self-hosted AX-2 `invariant { ... }` proofs.
proven mod compiler.verify.invariant_eval

use compiler.ast.arena
use compiler.lexer.token
use compiler.verify.invariant_env

/// Sound interval evaluation of literals, locals, fields, ternary clamps, linear arithmetic, and spec preconditions.
pub struct InvariantEval {
    /// Returns `true` iff `typeNode` names an unsigned integer type (`u8`/`u16`/`u32`/`u64`/`usize`).
    pub static fun isUnsignedType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> bool {
        if typeNode == 0 || AstArena.nodeKind(ast, typeNode) != AstKind.typeReference() {
            return false
        }
        let ti = AstArena.nodeToken(ast, typeNode) as usize
        if ti >= tokens.count {
            return false
        }
        let t: u64 = tokens[ti]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        off < src.count && src[off] == 117 && len >= 2 && len <= 5
    }

    /// Seeds unsigned parameters (`u8`/`u16`/`u32`/`u64`/`usize`) with their sound lower bound `>= 0`.
    pub static fun seedUnsignedParams(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, env: inout Span<u64>
    ) {
        let metaOff = AstArena.nodeA(ast, fnNode) as usize
        if metaOff +% 1 >= extra.count {
            return
        }
        let pOff = extra[metaOff] as usize
        let pCnt = extra[metaOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i >= extra.count {
                break
            }
            let pn: u32 = extra[pOff +% i]
            if InvariantEval.isUnsignedType(src, tokens, ast, typeNode: AstArena.nodeA(ast, pn)) {
                let lk: u32 = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, pn)) ^ 0xA5A5_5A5A
                InvariantEnv.narrowField(&env, k: lk, nLo: 0, nHi: 0, nUb: 2)
            }
        }
    }

    /// Seeds `env` with `spec { requires ... }` predicates attached to `fnNode` (if any).
    pub static fun applyFnRequires(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, env: inout Span<u64>
    ) {
        if (AstArena.nodeAux(ast, fnNode) & 512) == 0 {
            return
        }
        let metaOff = AstArena.nodeA(ast, fnNode) as usize
        if metaOff +% 3 >= extra.count || extra[metaOff +% 3] == 0 {
            return
        }
        let specNode: u32 = extra[metaOff +% 3]
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 {
                InvariantEval.applyCondToEnv(src, tokens, ast, cond: AstArena.nodeA(ast, extra[cOff +% i]), negate: false, &env, depth: 0)
            }
        }
    }

    /// Public wrapper for narrowing `env` under a branch condition (`negate == false` or `true`).
    pub static fun applyGuardCond(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cond: u32, negate: bool, env: inout Span<u64>
    ) {
        InvariantEval.applyCondToEnv(src, tokens, ast, cond: cond, negate: negate, &env, depth: 0)
    }

    /// Applies `!cond` after a pure early-return guard (`if cond { return ... }`).
    pub static fun applyGuardNegation(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cond: u32, env: inout Span<u64>
    ) {
        InvariantEval.applyCondToEnv(src, tokens, ast, cond: cond, negate: true, &env, depth: 0)
        if AstArena.nodeKind(ast, cond) != AstKind.binary() || AstArena.nodeAux(ast, cond) != 46 {
            return
        }
        let rhs: u32 = AstArena.nodeB(ast, cond)
        if AstArena.nodeKind(ast, rhs) != AstKind.binary() || AstArena.nodeAux(ast, rhs) != 53 {
            return
        }
        let fhA: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, rhs))
        let fhB: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeB(ast, rhs))
        if fhA != 0 && fhB != 0 {
            env[3] = ((fhA as u64) << 32) | (fhB as u64)
        }
    }

    /// Sound interval join of two branch environments `tEnv` and `eEnv` into `env`.
    pub static fun joinEnvs(env: inout Span<u64>, _ tEnv: Span<u64>, _ eEnv: Span<u64>) {
        let tn = tEnv[0] as usize
        for i in 0..tn {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 >= tEnv.count {
                break
            }
            let k = tEnv[b] as u32
            let eb: usize = InvariantEnv.findField(eEnv, k: k)
            if eb != 0xFFFF_FFFF && eb +% 3 < eEnv.count {
                let tLo = tEnv[b +% 1] as i64
                let tHi = tEnv[b +% 2] as i64
                let eLo = eEnv[eb +% 1] as i64
                let eHi = eEnv[eb +% 2] as i64
                InvariantEnv.bindField(&env, k: k, lo: tLo < eLo ? tLo : eLo, hi: tHi > eHi ? tHi : eHi, ub: (tEnv[b +% 3] | eEnv[eb +% 3]) as u32)
            } else {
                InvariantEnv.bindField(&env, k: k, lo: 0, hi: 0, ub: 3)
            }
        }
    }

    private static fun invertCmp(_ op: u32) -> u32 {
        switch op {
            case 45 { 51 }
            case 50 { 46 }
            case 46 { 50 }
            case 51 { 45 }
            case 48 { 49 }
            case 49 { 48 }
            default { 0 }
        }
    }

    private static fun applyNotEqualZeroGuard(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cond: u32, negate: bool, env: inout Span<u64>
    ) -> bool {
        let op: u32 = AstArena.nodeAux(ast, cond)
        let isNeqZero: bool = (op == 48 && negate) || (op == 49 && !negate)
        if !isNeqZero {
            return false
        }
        var lit = Span<u64>(stack: 2)
        if !InvariantEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, cond), &lit) || lit[0] != 0 {
            return false
        }
        let lhs: u32 = AstArena.nodeA(ast, cond)
        let key: u32 = AstArena.nodeKind(ast, lhs) == AstKind.ident()
        ? (InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)) ^ 0xA5A5_5A5A)
        : InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        let b: usize = key != 0 ? InvariantEnv.findField(env, k: key) : 0xFFFF_FFFF
        if b != 0xFFFF_FFFF && (env[b +% 3] & 1) == 0 && (env[b +% 1] as i64) >= 0 {
            InvariantEnv.narrowField(&env, k: key, nLo: 1, nHi: 0, nUb: 2)
            return true
        }
        false
    }

    private static fun narrowFieldRel(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fh: u32, rhs: u32, effOp: u32, env: inout Span<u64>
    ) {
        let fhR: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: rhs)
        if fh == 0 || fhR == 0 || (effOp != 45 && effOp != 50) {
            return
        }
        let bR: usize = InvariantEnv.findField(env, k: fhR)
        if bR != 0xFFFF_FFFF && (env[bR +% 3] & 2) == 0 {
            let hiR = env[bR +% 2] as i64
            InvariantEnv.narrowField(&env, k: fh, nLo: 0, nHi: effOp == 45 ? hiR -% 1 : hiR, nUb: 1)
        }
    }

    private static fun applyLiteralGuard(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, rhs: u32, effOp: u32, env: inout Span<u64>
    ) -> bool {
        var lit = Span<u64>(stack: 2)
        if !InvariantEnv.evalIntLit(src, tokens, ast, node: rhs, &lit) {
            return false
        }
        if AstArena.nodeKind(ast, lhs) == AstKind.ident() {
            let _e: u32 = InvariantEnv.narrowByOp(&env, fh: InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)) ^ 0xA5A5_5A5A, op: effOp, c: lit[0] as i64)
            return true
        }
        let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        if fh != 0 {
            let _e: u32 = InvariantEnv.narrowByOp(&env, fh: fh, op: effOp, c: lit[0] as i64)
            return true
        }
        false
    }

    private static fun applyBinaryCond(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cond: u32, negate: bool, env: inout Span<u64>, depth: u32
    ) {
        let op: u32 = AstArena.nodeAux(ast, cond)
        let lhs: u32 = AstArena.nodeA(ast, cond)
        let rhs: u32 = AstArena.nodeB(ast, cond)
        if (op == 66 && !negate) || (op == 68 && negate) {
            InvariantEval.applyCondToEnv(src, tokens, ast, cond: lhs, negate: negate, &env, depth: depth +% 1)
            InvariantEval.applyCondToEnv(src, tokens, ast, cond: rhs, negate: negate, &env, depth: depth +% 1)
            return
        }
        if InvariantEval.applyNotEqualZeroGuard(src, tokens, ast, cond: cond, negate: negate, &env) {
            return
        }
        let effOp: u32 = negate ? InvariantEval.invertCmp(op) : op
        guard effOp != 0 else {
            return
        }
        if InvariantEval.applyLiteralGuard(src, tokens, ast, lhs: lhs, rhs: rhs, effOp: effOp, &env) {
            return
        }
        InvariantEval.narrowFieldRel(src, tokens, ast, fh: InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs), rhs: rhs, effOp: effOp, &env)
    }

    private static fun applyCondToEnv(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cond: u32, negate: bool, env: inout Span<u64>, depth: u32
    ) {
        guard cond != 0 && depth <= 6 else {
            return
        }
        let ck: u32 = AstArena.nodeKind(ast, cond)
        if ck == AstKind.unary() && AstArena.nodeAux(ast, cond) == 71 {
            InvariantEval.applyCondToEnv(src, tokens, ast, cond: AstArena.nodeA(ast, cond), negate: !negate, &env, depth: depth +% 1)
            return
        }
        if ck == AstKind.binary() {
            InvariantEval.applyBinaryCond(src, tokens, ast, cond: cond, negate: negate, &env, depth: depth)
        }
    }

    private static fun loadEnvSlot(_ env: Span<u64>, k: u32, out: inout Span<u64>) {
        let b: usize = InvariantEnv.findField(env, k: k)
        if b != 0xFFFF_FFFF && b +% 3 < env.count {
            out[0] = env[b +% 1]
            out[1] = env[b +% 2]
            out[2] = env[b +% 3]
        }
    }

    /// Evaluates an expression `node` into a sound interval `[lo, hi, ub]` using `env`.
    pub static fun evalBoundExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, _ env: Span<u64>, out: inout Span<u64>, depth: u32
    ) {
        out[0] = 0
        out[1] = 0
        out[2] = 3
        if node == 0 || depth > 10 {
            return
        }
        var lit = Span<u64>(stack: 2)
        if InvariantEnv.evalIntLit(src, tokens, ast, node: node, &lit) {
            out[0] = lit[0]
            out[1] = lit[0]
            out[2] = 0
            return
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident() {
            InvariantEval.loadEnvSlot(env, k: InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node)) ^ 0xA5A5_5A5A, &out)
            return
        }
        if k == AstKind.member() {
            let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: node)
            if fh != 0 {
                InvariantEval.loadEnvSlot(env, k: fh, &out)
            }
            return
        }
        InvariantEval.evalCompositeBound(src, tokens, ast, extra, node: node, k: k, env, &out, depth: depth)
    }

    private static fun evalCompositeBound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, k: u32, _ env: Span<u64>, out: inout Span<u64>, depth: u32
    ) {
        if k == AstKind.castExpression() {
            InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), env, &out, depth: depth +% 1)
        } else if k == AstKind.ternary() {
            InvariantEval.evalTernaryBound(src, tokens, ast, extra, node: node, env, &out, depth: depth)
        } else if k == AstKind.call() {
            InvariantEval.evalCalleeEnsuresBound(src, tokens, ast, extra, callN: node, env, &out)
        } else if k == AstKind.binary() {
            InvariantEval.evalBinaryBound(src, tokens, ast, extra, node: node, env, &out, depth: depth)
        }
    }

    private static fun evalTernaryBound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, _ env: Span<u64>, out: inout Span<u64>, depth: u32
    ) {
        let pair = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count {
            return
        }
        let cond: u32 = AstArena.nodeA(ast, node)
        var tEnv = Span<u64>(stack: 132)
        var eEnv = Span<u64>(stack: 132)
        for w in 0..132 {
            tEnv[w] = env[w]
            eEnv[w] = env[w]
        }
        InvariantEval.applyCondToEnv(src, tokens, ast, cond: cond, negate: false, &tEnv, depth: 0)
        InvariantEval.applyCondToEnv(src, tokens, ast, cond: cond, negate: true, &eEnv, depth: 0)
        var tv = Span<u64>(stack: 4)
        var ev = Span<u64>(stack: 4)
        InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: extra[pair], tEnv, &tv, depth: depth +% 1)
        InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: extra[pair +% 1], eEnv, &ev, depth: depth +% 1)
        let tLo = tv[0] as i64
        let tHi = tv[1] as i64
        let eLo = ev[0] as i64
        let eHi = ev[1] as i64
        out[0] = (tLo < eLo ? tLo : eLo) as u64
        out[1] = (tHi > eHi ? tHi : eHi) as u64
        out[2] = tv[2] | ev[2]
    }

    private static fun readEnsuresResult(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, specNode: u32, out: inout Span<u64>
    ) {
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        var tmpEnv = Span<u64>(stack: 132)
        tmpEnv[0] = 0
        for ci in 0..cCnt {
            if cOff +% ci < extra.count && AstArena.nodeAux(ast, extra[cOff +% ci]) == 1 {
                InvariantEval.applyCondToEnv(src, tokens, ast, cond: AstArena.nodeA(ast, extra[cOff +% ci]), negate: false, &tmpEnv, depth: 0)
            }
        }
        InvariantEval.loadEnvSlot(tmpEnv, k: 0x0A37_7624 ^ 0xA5A5_5A5A, &out)
    }

    private static fun evalCalleeEnsuresBound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        callN: u32, _ env: Span<u64>, out: inout Span<u64>
    ) {
        let structNode = env[1] as u32
        if structNode == 0 {
            return
        }
        let callee: u32 = AstArena.nodeA(ast, callN)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        if ck != AstKind.member() && ck != AstKind.ident() {
            return
        }
        let fnHash: u32 = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, callee))
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration()
                && InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, m)) == fnHash
                && (AstArena.nodeAux(ast, m) & 512) != 0
            {
                let metaOff = AstArena.nodeA(ast, m) as usize
                if metaOff +% 3 < extra.count && extra[metaOff +% 3] != 0 {
                    InvariantEval.readEnsuresResult(src, tokens, ast, extra, specNode: extra[metaOff +% 3], &out)
                }
                return
            }
        }
    }

    private static fun inLinearRange(_ v: i64) -> bool {
        let lim: i64 = 1_000_000_000_000_000
        v >= -lim && v <= lim
    }

    private static fun evalBinaryBound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, _ env: Span<u64>, out: inout Span<u64>, depth: u32
    ) {
        let op: u32 = AstArena.nodeAux(ast, node)
        let isAdd: bool = op == 52 || op == 57
        let isSub: bool = op == 53 || op == 58
        if !isAdd && !isSub {
            return
        }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), env, &lv, depth: depth +% 1)
        InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), env, &rv, depth: depth +% 1)
        if (lv[2] | rv[2]) != 0 {
            return
        }
        let aLo = lv[0] as i64
        let aHi = lv[1] as i64
        let bLo = rv[0] as i64
        let bHi = rv[1] as i64
        if !InvariantEval.inLinearRange(aLo) || !InvariantEval.inLinearRange(aHi) || !InvariantEval.inLinearRange(bLo) || !InvariantEval.inLinearRange(bHi) {
            return
        }
        out[0] = (isAdd ? (aLo +% bLo) : (aLo -% bHi)) as u64
        out[1] = (isAdd ? (aHi +% bHi) : (aHi -% bLo)) as u64
        out[2] = 0
    }
}

test "InvariantEval computes exact linear interval sums and differences on integer literals" {
    let src: Span<u8> = "10 3"
    var toks = Span<u64>(stack: 2)
    toks[0] = ((26 as u64) << 56) | ((2 as u64) << 32) | 0
    toks[1] = ((26 as u64) << 56) | ((1 as u64) << 32) | 3
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 4)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let n10: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 0, a: 0, b: 0)
    let n3: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 1, a: 0, b: 0)
    let addN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary(), aux: 52, tok: 0, a: n10, b: n3)
    let subN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary(), aux: 53, tok: 0, a: n10, b: n3)
    var env = Span<u64>(stack: 8)
    var out = Span<u64>(stack: 4)
    InvariantEval.evalBoundExpr(src, toks, ast, extra, node: addN, env, &out, depth: 0)
    expect(out[2] == 0 && (out[0] as i64) == 13 && (out[1] as i64) == 13)
    InvariantEval.evalBoundExpr(src, toks, ast, extra, node: subN, env, &out, depth: 0)
    expect(out[2] == 0 && (out[0] as i64) == 7 && (out[1] as i64) == 7)
}
