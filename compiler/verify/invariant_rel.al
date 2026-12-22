/// Sound bitwise-disjointness & relational step-guard checkers for self-hosted AX-2 `invariant { ... }` proofs.
proven mod compiler.verify.invariant_rel

use compiler.ast.arena
use compiler.verify.invariant_env
use compiler.verify.invariant_eval

/// Verifies bitwise `(x & mask) == 0`, disjoint bitmask preservation, and relational step invariants.
pub struct InvariantRel {
    /// Checks `self.fhL <= self.fhR` when `self.fhL` stepped by `+1` under `requires self.fhL < self.fhR`
    /// or `-1` under `requires self.fhL <= self.fhR` (recorded in `env[3]`).
    pub static fun isStepRelPreserved(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, fhL: u32, fhR: u32, _ env: Span<u64>
    ) -> bool {
        let tag: u64 = env[3]
        if tag == (((fhL as u64) << 32) | 1) {
            return InvariantRel.hasSameFieldRelGuard(src, tokens, ast, extra, fnNode: fnNode, fhL: fhL, fhR: fhR, op: 45)
        }
        if tag == (((fhL as u64) << 32) | 2) {
            return InvariantRel.hasSameFieldRelGuard(src, tokens, ast, extra, fnNode: fnNode, fhL: fhL, fhR: fhR, op: 50)
        }
        false
    }

    private static fun hasSameFieldRelGuard(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fnNode: u32, fhL: u32, fhR: u32, op: u32
    ) -> bool {
        if fnNode == 0 || (AstArena.nodeAux(ast, fnNode) & 512) == 0 {
            return false
        }
        let metaOff = AstArena.nodeA(ast, fnNode) as usize
        if metaOff +% 3 >= extra.count || extra[metaOff +% 3] == 0 {
            return false
        }
        let specNode: u32 = extra[metaOff +% 3]
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0
                && InvariantRel.reqContainsFieldRel(src, tokens, ast, req: AstArena.nodeA(ast, extra[cOff +% i]), fhL: fhL, fhR: fhR, op: op, depth: 0)
            { return true }
        }
        false
    }

    private static fun reqContainsFieldRel(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, req: u32, fhL: u32, fhR: u32, op: u32, depth: u32
    ) -> bool {
        if req == 0 || depth > 6 || AstArena.nodeKind(ast, req) != AstKind.binary() {
            return false
        }
        let rop: u32 = AstArena.nodeAux(ast, req)
        if rop == 66 {
            return InvariantRel.reqContainsFieldRel(src, tokens, ast, req: AstArena.nodeA(ast, req), fhL: fhL, fhR: fhR, op: op, depth: depth +% 1)
                || InvariantRel.reqContainsFieldRel(src, tokens, ast, req: AstArena.nodeB(ast, req), fhL: fhL, fhR: fhR, op: op, depth: depth +% 1)
        }
        rop == op
            && InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, req)) == fhL
            && InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeB(ast, req)) == fhR
    }

    private static fun isConstBitAndZero(_ aV: Span<u64>, _ bV: Span<u64>) -> bool {
        if ((aV[2] & 3) == 0 && aV[0] == 0 && aV[1] == 0) || ((bV[2] & 3) == 0 && bV[0] == 0 && bV[1] == 0) {
            return true
        }
        (aV[2] & 3) == 0 && aV[0] == aV[1] && (bV[2] & 3) == 0 && bV[0] == bV[1] && (aV[0] & bV[0]) == 0
    }

    /// Evaluates `(expr & mask) == 0` when either operand is `0`, both are constants, or guaranteed by `spec { requires }`.
    pub static fun isBitwiseEqZeroProven(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        lhs: u32, rhs: u32, _ env: Span<u64>
    ) -> bool {
        var rLit = Span<u64>(stack: 2)
        if !InvariantEnv.evalIntLit(src, tokens, ast, node: rhs, &rLit) || rLit[0] != 0 {
            return false
        }
        if AstArena.nodeKind(ast, lhs) != AstKind.binary() || AstArena.nodeAux(ast, lhs) != 65 {
            return false
        }
        var aV = Span<u64>(stack: 4)
        var bV = Span<u64>(stack: 4)
        InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, lhs), env, &aV, depth: 0)
        InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: AstArena.nodeB(ast, lhs), env, &bV, depth: 0)
        if InvariantRel.isConstBitAndZero(aV, bV) {
            return true
        }
        let fnNode = env[2] as u32
        if fnNode != 0 && InvariantRel.isDisjointBitmaskPreserved(src, tokens, ast, extra, fnNode: fnNode, targetLhs: lhs) {
            return true
        }
        InvariantRel.fnRequiresMatchesPred(src, tokens, ast, extra, fnNode: fnNode, targetLhs: lhs)
    }

    private static fun isOrPairMatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, subA: u32, fhA: u32, fhB: u32) -> bool {
        if AstArena.nodeKind(ast, subA) != AstKind.binary() || AstArena.nodeAux(ast, subA) != 67 {
            return false
        }
        let rFhA: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, subA))
        let rFhB: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeB(ast, subA))
        (rFhA == fhA && rFhB == fhB) || (rFhA == fhB && rFhB == fhA)
    }

    private static fun reqMatchesDisjoint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, req: u32, fhA: u32, fhB: u32
    ) -> bool {
        if AstArena.nodeKind(ast, req) != AstKind.binary() {
            return false
        }
        let rop: u32 = AstArena.nodeAux(ast, req)
        if rop != 48 && rop != 49 {
            return false
        }
        let rLhs: u32 = AstArena.nodeA(ast, req)
        if AstArena.nodeKind(ast, rLhs) != AstKind.binary() || AstArena.nodeAux(ast, rLhs) != 65 {
            return false
        }
        let subA: u32 = AstArena.nodeA(ast, rLhs)
        if InvariantRel.isOrPairMatch(src, tokens, ast, subA: subA, fhA: fhA, fhB: fhB) {
            return true
        }
        let rFhSingle: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: subA)
        rFhSingle == fhA || rFhSingle == fhB
    }

    private static fun isDisjointBitmaskPreserved(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, targetLhs: u32
    ) -> bool {
        let fhA: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, targetLhs))
        let fhB: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeB(ast, targetLhs))
        if fhA == 0 || fhB == 0 || fhA == fhB || (AstArena.nodeAux(ast, fnNode) & 512) == 0 {
            return false
        }
        let metaOff = AstArena.nodeA(ast, fnNode) as usize
        if metaOff +% 3 >= extra.count || extra[metaOff +% 3] == 0 {
            return false
        }
        let specNode: u32 = extra[metaOff +% 3]
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0
                && InvariantRel.reqMatchesDisjoint(src, tokens, ast, req: AstArena.nodeA(ast, extra[cOff +% i]), fhA: fhA, fhB: fhB)
            { return true }
        }
        false
    }

    private static fun isMaskMatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, tRhs: u32, rRhs: u32
    ) -> bool {
        var tMask = Span<u64>(stack: 2)
        var rMask = Span<u64>(stack: 2)
        if InvariantEnv.evalIntLit(src, tokens, ast, node: tRhs, &tMask)
            && InvariantEnv.evalIntLit(src, tokens, ast, node: rRhs, &rMask)
        { return tMask[0] == rMask[0] }
        AstArena.nodeKind(ast, tRhs) == AstKind.binary()
            && AstArena.nodeKind(ast, rRhs) == AstKind.binary()
            && AstArena.nodeAux(ast, tRhs) == AstArena.nodeAux(ast, rRhs)
    }

    private static fun matchBitAndZeroLeaf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, req: u32, targetLhs: u32
    ) -> bool {
        var rLit = Span<u64>(stack: 2)
        if !InvariantEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, req), &rLit) || rLit[0] != 0 {
            return false
        }
        let rLhs: u32 = AstArena.nodeA(ast, req)
        if AstArena.nodeKind(ast, rLhs) != AstKind.binary() || AstArena.nodeAux(ast, rLhs) != 65 {
            return false
        }
        let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, targetLhs))
        let pNode: u32 = AstArena.nodeA(ast, rLhs)
        if fh == 0 || AstArena.nodeKind(ast, pNode) != AstKind.ident() {
            return false
        }
        if InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, pNode)) != fh {
            return false
        }
        InvariantRel.isMaskMatch(src, tokens, ast, tRhs: AstArena.nodeB(ast, targetLhs), rRhs: AstArena.nodeB(ast, rLhs))
    }

    private static fun exprMatchesRequireBitAndZero(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, req: u32, targetLhs: u32, depth: u32
    ) -> bool {
        if req == 0 || depth > 6 || AstArena.nodeKind(ast, req) != AstKind.binary() {
            return false
        }
        let op: u32 = AstArena.nodeAux(ast, req)
        if op == 66 {
            return InvariantRel.exprMatchesRequireBitAndZero(src, tokens, ast, req: AstArena.nodeA(ast, req), targetLhs: targetLhs, depth: depth +% 1)
                || InvariantRel.exprMatchesRequireBitAndZero(src, tokens, ast, req: AstArena.nodeB(ast, req), targetLhs: targetLhs, depth: depth +% 1)
        }
        op == 48 && InvariantRel.matchBitAndZeroLeaf(src, tokens, ast, req: req, targetLhs: targetLhs)
    }

    private static fun fnRequiresMatchesPred(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, targetLhs: u32
    ) -> bool {
        if fnNode == 0 || (AstArena.nodeAux(ast, fnNode) & 512) == 0 {
            return false
        }
        let metaOff = AstArena.nodeA(ast, fnNode) as usize
        if metaOff +% 3 >= extra.count || extra[metaOff +% 3] == 0 {
            return false
        }
        let specNode: u32 = extra[metaOff +% 3]
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0
                && InvariantRel.exprMatchesRequireBitAndZero(src, tokens, ast, req: AstArena.nodeA(ast, extra[cOff +% i]), targetLhs: targetLhs, depth: 0)
            { return true }
        }
        false
    }

    private static fun isExactShiftedByOne(_ env: Span<u64>, b1: usize, b2: usize) -> bool {
        (env[b1 +% 3] & 3) == 0 && (env[b2 +% 3] & 3) == 0
            && (env[b1 +% 1] as i64) == (env[b2 +% 1] as i64) -% 1
            && (env[b1 +% 2] as i64) == (env[b2 +% 2] as i64) -% 1
    }

    /// Checks `self.f <= self.g` when `self.f == 0` and `self.g >= 0` (e.g. `cursor = 0` with unsigned `capacity`).
    pub static fun isZeroLeNonNeg(_ env: Span<u64>, b1: usize, b2: usize) -> bool {
        (env[b1 +% 3] & 3) == 0 && (env[b1 +% 1] as i64) == 0 && (env[b1 +% 2] as i64) == 0
            && (env[b2 +% 3] & 1) == 0 && (env[b2 +% 1] as i64) >= 0
    }

    /// Checks `self.mask == self.capacity - 1` when `mask` and `capacity` hold exact shifted intervals.
    pub static fun verifyLinearDiffEq(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, _ env: Span<u64>
    ) -> bool {
        if op != 48 || AstArena.nodeKind(ast, rhs) != AstKind.binary() {
            return false
        }
        let rop: u32 = AstArena.nodeAux(ast, rhs)
        if rop != 53 && rop != 58 {
            return false
        }
        let fhL: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        let fhR: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, rhs))
        var oneLit = Span<u64>(stack: 2)
        if fhL == 0 || fhR == 0 || !InvariantEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, rhs), &oneLit) || oneLit[0] != 1 {
            return false
        }
        let b1: usize = InvariantEnv.findField(env, k: fhL)
        let b2: usize = InvariantEnv.findField(env, k: fhR)
        b1 != 0xFFFF_FFFF && b2 != 0xFFFF_FFFF && InvariantRel.isExactShiftedByOne(env, b1: b1, b2: b2)
    }
}

test "InvariantRel proves 0 <= nonNegativeField and rejects negative or non-zero lhs" {
    var env: Span<u64> = [1, 0, 0, 0, 2, 0, 100, 0, 0, 0, 0, 0]
    expect(InvariantRel.isZeroLeNonNeg(env, b1: 0, b2: 4))
    env[1] = 1
    expect(!InvariantRel.isZeroLeNonNeg(env, b1: 0, b2: 4))
}
