/// Pure-`al` Self-Hosted Type Representation `invariant { ... }` Predicate Checker (AX-2).
proven mod compiler.verify.invariant_pred

use compiler.ast.arena
use compiler.verify.invariant_env
use compiler.verify.invariant_eval
use compiler.verify.invariant_rel
use compiler.verify.invariant_scan
use compiler.verify.rup_interval

/// Collects and verifies individual `invariant { ... }` predicates against field/method environments.
pub struct InvariantPred {
    private static fun applyBinaryPred(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, env: inout Span<u64>, edges: inout Span<u32>
    ) -> u32 {
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            return InvariantPred.applyPredBound(src, tokens, ast, exprN: lhs, depth: depth +% 1, &env, &edges)
            +% InvariantPred.applyPredBound(src, tokens, ast, exprN: rhs, depth: depth +% 1, &env, &edges)
        }
        let fhL: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        let fhR: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: rhs)
        if fhL != 0 && fhR != 0 {
            return InvariantEnv.recordFieldRel(&edges, fhL: fhL, fhR: fhR, op: op)
        }
        var tmp = Span<u64>(stack: 2)
        let fh: u32 = InvariantEnv.extractFieldConstCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, &tmp)
        fh != 0 ? InvariantEnv.narrowByOp(&env, fh: fh, op: tmp[1] as u32, c: tmp[0] as i64) : 0
    }

    /// Applies one invariant predicate expression `exprN` to seed `env` and relational `edges`.
    pub static fun applyPredBound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, env: inout Span<u64>, edges: inout Span<u32>
    ) -> u32 {
        if exprN == 0 || depth > 12 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral() {
            return AstArena.nodeAux(ast, exprN) == 0 ? 1 : 0
        }
        if k == AstKind.unary() {
            let sub: u32 = AstArena.nodeA(ast, exprN)
            return (AstArena.nodeKind(ast, sub) == AstKind.boolLiteral() && AstArena.nodeAux(ast, sub) == 1) ? 1 : 0
        }
        k == AstKind.binary() ? InvariantPred.applyBinaryPred(src, tokens, ast, exprN: exprN, depth: depth, &env, &edges) : 0
    }

    private static fun verifyConstPred(fh: u32, op: u32, c: i64, _ env: Span<u64>, rep: inout Span<u32>) -> u32 {
        let b: usize = InvariantEnv.findField(env, k: fh)
        if b == 0xFFFF_FFFF || b +% 3 >= env.count {
            return 1
        }
        let lo = env[b +% 1] as i64
        let hi = env[b +% 2] as i64
        let ub: u64 = env[b +% 3]
        if !InvariantEnv.isBoundProven(lo: lo, hi: hi, ub: ub, op: op, c: c) {
            return 1
        }
        if (ub & 3) == 0 && RupIntervalCert.certifyBound(op: op, xLo: lo, xHi: hi, c: c) && rep.count >= 4 {
            rep[3] = rep[3] +% 1
        }
        0
    }

    private static fun isFieldPairProven(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, op: u32, fhL: u32, fhR: u32, _ env: Span<u64>
    ) -> bool {
        if op == 50 && (env[3] == (((fhR as u64) << 32) | (fhL as u64)) || InvariantRel.isStepRelPreserved(src, tokens, ast, extra, fnNode: env[2] as u32, fhL: fhL, fhR: fhR, env)) {
            return true
        }
        let b1: usize = InvariantEnv.findField(env, k: fhL)
        let b2: usize = InvariantEnv.findField(env, k: fhR)
        if b1 == 0xFFFF_FFFF || b2 == 0xFFFF_FFFF {
            return false
        }
        InvariantEnv.isRelBoundProven(env, b1: b1, b2: b2, op: op) || (op == 50 && InvariantRel.isZeroLeNonNeg(env, b1: b1, b2: b2))
    }

    private static fun verifyRelOrConstPred(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        op: u32, lhs: u32, rhs: u32, _ env: Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        var tmp = Span<u64>(stack: 2)
        let fh: u32 = InvariantEnv.extractFieldConstCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, &tmp)
        if fh != 0 {
            return InvariantPred.verifyConstPred(fh: fh, op: tmp[1] as u32, c: tmp[0] as i64, env, &rep)
        }
        let fhL: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        let fhR: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: rhs)
        if fhL != 0 && fhR != 0 && InvariantPred.isFieldPairProven(src, tokens, ast, extra, op: op, fhL: fhL, fhR: fhR, env) {
            return 0
        }
        if op == 48 && InvariantRel.isBitwiseEqZeroProven(src, tokens, ast, extra, lhs: lhs, rhs: rhs, env) {
            return 0
        }
        if InvariantRel.verifyLinearDiffEq(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, env) {
            return 0
        }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: lhs, env, &lv, depth: 0)
        InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: rhs, env, &rv, depth: 0)
        ((rv[2] & 3) == 0 && rv[0] == rv[1] && InvariantEnv.isBoundProven(lo: lv[0] as i64, hi: lv[1] as i64, ub: lv[2], op: op, c: rv[0] as i64)) ? 0 : 1
    }

    private static fun verifyPredAgainstEnv(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        exprN: u32, depth: u32, _ env: Span<u64>, _ mutatedFields: Span<u32>, rep: inout Span<u32>
    ) -> u32 {
        if exprN == 0 || depth > 12 {
            return 1
        }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral() {
            return AstArena.nodeAux(ast, exprN) == 1 ? 0 : 1
        }
        if k != AstKind.binary() {
            return 1
        }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            return InvariantPred.verifyPredAgainstEnv(src, tokens, ast, extra, exprN: lhs, depth: depth +% 1, env, mutatedFields, &rep)
            +% InvariantPred.verifyPredAgainstEnv(src, tokens, ast, extra, exprN: rhs, depth: depth +% 1, env, mutatedFields, &rep)
        }
        if mutatedFields.count > 33 && mutatedFields[33] == 0 && !InvariantScan.predMentionsMutated(src, tokens, ast, extra, node: exprN, depth: 0, mutatedFields) {
            return 0
        }
        InvariantPred.verifyRelOrConstPred(src, tokens, ast, extra, op: op, lhs: lhs, rhs: rhs, env, &rep)
    }

    /// Checks every `invariant { ... }` predicate of `structNode` against `mEnv` and `mutatedFields`.
    pub static fun checkAllInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, _ mEnv: Span<u64>, _ mutatedFields: Span<u32>, rep: inout Span<u32>
    ) -> u32 {
        let mOff = AstArena.nodeA(ast, structNode) as usize
        let mCnt = AstArena.nodeB(ast, structNode) as usize
        var errs: u32 = 0
        for j2 in 0..mCnt {
            if mOff +% j2 >= extra.count {
                break
            }
            let invM: u32 = extra[mOff +% j2]
            if AstArena.nodeKind(ast, invM) == AstKind.invariantDeclaration() {
                let pOff = AstArena.nodeA(ast, invM) as usize
                let pCnt = AstArena.nodeB(ast, invM) as usize
                for k in 0..pCnt {
                    if pOff +% k < extra.count {
                        errs = errs +% InvariantPred.verifyPredAgainstEnv(src, tokens, ast, extra, exprN: extra[pOff +% k], depth: 0, mEnv, mutatedFields, &rep)
                    }
                }
            }
        }
        errs
    }

    /// Collects invariant predicates of `structNode`, marking referenced fields (`refFlags`) and seeding `baseEnv`.
    pub static fun collectPreds(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, _ fHashes: Span<u32>, fCnt: usize, refFlags: inout Span<u32>, baseEnv: inout Span<u64>
    ) -> u32 {
        var edges = Span<u32>(stack: 52)
        edges[0] = 0
        var errs: u32 = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.invariantDeclaration() {
                let pOff = AstArena.nodeA(ast, m) as usize
                let pCnt = AstArena.nodeB(ast, m) as usize
                for k in 0..pCnt {
                    if pOff +% k < extra.count {
                        let pr: u32 = extra[pOff +% k]
                        InvariantScan.scanFields(src, tokens, ast, extra, node: pr, depth: 0, fHashes, fCnt: fCnt, &refFlags)
                        errs = errs +% InvariantPred.applyPredBound(src, tokens, ast, exprN: pr, depth: 0, &baseEnv, &edges)
                    }
                }
            }
        }
        errs
    }
}

test "InvariantPred collects empty member list with zero errors" {
    let src: Span<u8> = "x"
    var toks = Span<u64>(stack: 2)
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 4)
    var fHashes = Span<u32>(stack: 4)
    var refFlags = Span<u32>(stack: 4)
    var baseEnv = Span<u64>(stack: 16)
    expect(InvariantPred.collectPreds(src, toks, ast, extra, mOff: 0, mCnt: 0, fHashes, fCnt: 0, &refFlags, &baseEnv) == 0)
}
