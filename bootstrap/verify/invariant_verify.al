/// Pure-`al` Self-Hosted Type Representation `invariant { ... }` Verifier (AX-2).
///
/// Enforces Axiomatic Programming invariants on `struct` & `actor` declarations:
/// - **R1 (Satisfiability):** Rejects contradictory (`self.x < 5 && self.x > 10`) & irreflexive (`self.x < self.x`) invariants.
/// - **R3 (Encapsulation):** Rejects `pub var` fields referenced inside `invariant { ... }`.
/// - **R4 (Preservation):** Verifies `mut self` methods and `init` preserve invariant bounds (fail-closed on
///   violated bounds or unmodeled/nested mutations of invariant fields), certifying proven bounds via `RupIntervalCert`.
mod bootstrap.verify.invariant_verify

use bootstrap.ast.arena
use bootstrap.verify.invariant_env
use bootstrap.verify.rup_interval

/// Self-hosted verifier for `struct` and `actor` `invariant { ... }` blocks (AX-2).
pub struct InvariantVerifier {
    private fun markField(mut flags: Span<u32>, _ fHashes: Span<u32>, fCnt: usize, h: u32) {
        for i in 0..fCnt {
            if i < fHashes.count && i < flags.count && fHashes[i] == h { flags[i] = 1 }
        }
    }

    private fun scanFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, depth: u32,
        _ fHashes: Span<u32>, fCnt: usize, mut refFlags: Span<u32>
    ) {
        if node == 0 || depth > 16 { return }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.member() {
            let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: node)
            if fh != 0 { InvariantVerifier.markField(mut refFlags, fHashes, fCnt: fCnt, h: fh) }
            InvariantVerifier.scanFields(src, tokens, ast, node: AstArena.nodeA(ast, node), depth: depth +% 1, fHashes, fCnt: fCnt, mut refFlags)
        } else if k == AstKind.ident() {
            InvariantVerifier.markField(mut refFlags, fHashes, fCnt: fCnt, h: InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node)))
        } else if k == AstKind.binary() {
            InvariantVerifier.scanFields(src, tokens, ast, node: AstArena.nodeA(ast, node), depth: depth +% 1, fHashes, fCnt: fCnt, mut refFlags)
            InvariantVerifier.scanFields(src, tokens, ast, node: AstArena.nodeB(ast, node), depth: depth +% 1, fHashes, fCnt: fCnt, mut refFlags)
        } else if k == AstKind.unary() {
            InvariantVerifier.scanFields(src, tokens, ast, node: AstArena.nodeA(ast, node), depth: depth +% 1, fHashes, fCnt: fCnt, mut refFlags)
        }
    }

    private fun applyPredBound(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, mut env: Span<u64>) -> u32 {
        if exprN == 0 || depth > 12 || AstArena.nodeKind(ast, exprN) != AstKind.binary() { return 0 }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            return InvariantVerifier.applyPredBound(src, tokens, ast, exprN: lhs, depth: depth +% 1, mut env)
                +% InvariantVerifier.applyPredBound(src, tokens, ast, exprN: rhs, depth: depth +% 1, mut env)
        }
        let fhL: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        if fhL != 0 && fhL == InvariantEnv.selfFieldHash(src, tokens, ast, node: rhs) && (op == 45 || op == 46 || op == 49) {
            return 1
        }
        var tmp: Span<u64> = Span<u64>(stack: 2)
        let fh: u32 = InvariantEnv.extractFieldConstCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, mut tmp)
        if fh != 0 { InvariantEnv.narrowByOp(mut env, fh: fh, op: tmp[1] as u32, c: tmp[0] as i64) }
        0
    }

    private fun verifyPredAgainstEnv(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, _ env: Span<u64>, mut rep: Span<u32>
    ) -> u32 {
        if exprN == 0 || depth > 12 || AstArena.nodeKind(ast, exprN) != AstKind.binary() { return 0 }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            return InvariantVerifier.verifyPredAgainstEnv(src, tokens, ast, exprN: lhs, depth: depth +% 1, env, mut rep)
                +% InvariantVerifier.verifyPredAgainstEnv(src, tokens, ast, exprN: rhs, depth: depth +% 1, env, mut rep)
        }
        var tmp: Span<u64> = Span<u64>(stack: 2)
        let fh: u32 = InvariantEnv.extractFieldConstCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, mut tmp)
        if fh == 0 { return 0 }
        let b: usize = InvariantEnv.findField(env, k: fh)
        if b == 0xFFFF_FFFF || b +% 3 >= env.count { return 1 }
        let lo: i64 = env[b +% 1] as i64
        let hi: i64 = env[b +% 2] as i64
        let ub: u64 = env[b +% 3]
        if !InvariantEnv.isBoundProven(lo: lo, hi: hi, ub: ub, op: tmp[1] as u32, c: tmp[0] as i64) { return 1 }
        if (ub & 3) == 0 && RupIntervalCert.certifyBound(op: tmp[1] as u32, xLo: lo, xHi: hi, c: tmp[0] as i64) && rep.count >= 4 {
            rep[3] = rep[3] +% 1
        }
        0
    }

    private fun isLoopOrCase(_ k: u32) -> bool {
        k == AstKind.caseArm() || k == AstKind.forRange() || k == AstKind.forCondition() || k == AstKind.forIn()
    }

    private fun havocSubBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32, mut env: Span<u64>
    ) -> bool {
        if node == 0 || depth > 12 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.assignStatement() {
            let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, node))
            if fh == 0 { return false }
            InvariantEnv.bindField(mut env, k: fh, lo: 0, hi: 0, ub: 3)
            return true
        }
        if k == AstKind.block() { return InvariantVerifier.havocBlockRange(src, tokens, ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, depth: depth +% 1, mut env) }
        if k == AstKind.ifStatement() { return InvariantVerifier.havocBlockRange(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth +% 1, mut env) }
        if k == AstKind.switchStatement() { return InvariantVerifier.havocBlockRange(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1, mut env) }
        if InvariantVerifier.isLoopOrCase(k) { return InvariantVerifier.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1, mut env) }
        if k == AstKind.doCatchStatement() {
            let m1: bool = InvariantVerifier.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1, mut env)
            return InvariantVerifier.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1, mut env) || m1
        }
        k == AstKind.deferStatement() && InvariantVerifier.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1, mut env)
    }

    private fun havocBlockRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, off: usize, n: usize, depth: u32, mut env: Span<u64>
    ) -> bool {
        var m: bool = false
        for i in 0..n {
            if off +% i < extra.count && InvariantVerifier.havocSubBlock(src, tokens, ast, extra, node: extra[off +% i], depth: depth, mut env) { m = true }
        }
        m
    }

    private fun hasEarlyExit(_ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32) -> bool {
        if node == 0 || depth > 10 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.returnStatement() || k == AstKind.throwStatement() { return true }
        if k == AstKind.block() { return InvariantVerifier.rangeHasEarlyExit(ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, depth: depth +% 1) }
        if k == AstKind.ifStatement() { return InvariantVerifier.rangeHasEarlyExit(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth +% 1) }
        if k == AstKind.switchStatement() { return InvariantVerifier.rangeHasEarlyExit(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1) }
        if InvariantVerifier.isLoopOrCase(k) { return InvariantVerifier.hasEarlyExit(ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1) }
        k == AstKind.doCatchStatement() && (InvariantVerifier.hasEarlyExit(ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1) || InvariantVerifier.hasEarlyExit(ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1))
    }

    private fun rangeHasEarlyExit(_ ast: Span<u32>, _ extra: Span<u32>, off: usize, n: usize, depth: u32) -> bool {
        for i in 0..n {
            if off +% i < extra.count && InvariantVerifier.hasEarlyExit(ast, extra, node: extra[off +% i], depth: depth) { return true }
        }
        false
    }

    private fun checkAllInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, _ mEnv: Span<u64>, mut rep: Span<u32>
    ) -> u32 {
        var errs: u32 = 0
        for j2 in 0..mCnt {
            if mOff +% j2 >= extra.count { break }
            let invM: u32 = extra[mOff +% j2]
            if AstArena.nodeKind(ast, invM) == AstKind.invariantDeclaration() {
                let pOff: usize = AstArena.nodeA(ast, invM) as usize
                let pCnt: usize = AstArena.nodeB(ast, invM) as usize
                for k in 0..pCnt {
                    if pOff +% k < extra.count {
                        errs = errs +% InvariantVerifier.verifyPredAgainstEnv(src, tokens, ast, exprN: extra[pOff +% k], depth: 0, mEnv, mut rep)
                    }
                }
            }
        }
        errs
    }

    private fun applyOneStmtAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, mut env: Span<u64>
    ) -> bool {
        if AstArena.nodeKind(ast, st) != AstKind.assignStatement() {
            return InvariantVerifier.havocSubBlock(src, tokens, ast, extra, node: st, depth: 0, mut env)
        }
        let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, st))
        if fh == 0 { return false }
        var cval: Span<u64> = Span<u64>(stack: 2)
        let okLit: bool = AstArena.nodeAux(ast, st) == 47 && InvariantEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, st), mut cval)
        InvariantEnv.bindField(mut env, k: fh, lo: okLit ? (cval[0] as i64) : 0, hi: okLit ? (cval[0] as i64) : 0, ub: okLit ? 0 : 3)
        true
    }

    private fun isMutSelfOrInit(_ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> bool {
        if (AstArena.nodeAux(ast, fnNode) & 16) != 0 { return true }
        let meta: usize = AstArena.nodeA(ast, fnNode) as usize
        if meta +% 1 >= extra.count || extra[meta +% 1] == 0 { return false }
        let pOff: usize = extra[meta] as usize
        pOff < extra.count && (AstArena.nodeAux(ast, extra[pOff]) & 3) == 3
    }

    private fun verifyMethodInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, fnNode: u32, _ baseEnv: Span<u64>, mut rep: Span<u32>
    ) -> u32 {
        let isInit: bool = (AstArena.nodeAux(ast, fnNode) & 16) != 0
        var mEnv: Span<u64> = Span<u64>(stack: 132)
        if isInit { mEnv[0] = 0 } else { for w in 0..132 { mEnv[w] = baseEnv[w] } }
        let blk: u32 = AstArena.nodeB(ast, fnNode)
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block() { return isInit ? 1 : 0 }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let n: usize = AstArena.nodeB(ast, blk) as usize
        var mutated: bool = isInit
        var errs: u32 = 0
        for i in 0..n {
            if off +% i >= extra.count { break }
            let st: u32 = extra[off +% i]
            if InvariantVerifier.applyOneStmtAssign(src, tokens, ast, extra, st: st, mut mEnv) { mutated = true }
            // Check invariant at any early return/throw after mutation so `self.x = 99; if f { return }; self.x = 0` fails!
            if mutated && InvariantVerifier.hasEarlyExit(ast, extra, node: st, depth: 0) {
                errs = errs +% InvariantVerifier.checkAllInvariants(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, mEnv, mut rep)
            }
        }
        if !mutated { return errs }
        errs +% InvariantVerifier.checkAllInvariants(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, mEnv, mut rep)
    }

    private fun collectInvariantPreds(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, _ fHashes: Span<u32>, fCnt: usize, mut refFlags: Span<u32>, mut baseEnv: Span<u64>
    ) -> u32 {
        var errs: u32 = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.invariantDeclaration() {
                let pOff: usize = AstArena.nodeA(ast, m) as usize
                let pCnt: usize = AstArena.nodeB(ast, m) as usize
                for k in 0..pCnt {
                    if pOff +% k >= extra.count { break }
                    let pr: u32 = extra[pOff +% k]
                    InvariantVerifier.scanFields(src, tokens, ast, node: pr, depth: 0, fHashes, fCnt: fCnt, mut refFlags)
                    errs = errs +% InvariantVerifier.applyPredBound(src, tokens, ast, exprN: pr, depth: 0, mut baseEnv)
                }
            }
        }
        errs
    }

    private fun collectStructFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, mut fHashes: Span<u32>, mut fAux: Span<u32>, mut outCounts: Span<u32>
    ) {
        var fCnt: usize = 0
        var hasInv: u32 = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.fieldDeclaration() && fCnt < 32 {
                fHashes[fCnt] = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, m))
                fAux[fCnt] = AstArena.nodeAux(ast, m)
                fCnt = fCnt +% 1
            } else if mk == AstKind.invariantDeclaration() { hasInv = 1 }
        }
        outCounts[0] = fCnt as u32
        outCounts[1] = hasInv
    }

    private fun checkEncapAndSat(_ fAux: Span<u32>, _ refFlags: Span<u32>, fCnt: usize, _ env: Span<u64>) -> u32 {
        var errs: u32 = 0
        for i in 0..fCnt {
            if refFlags[i] != 0 && (fAux[i] & 3) == 3 { errs = errs +% 1 }
        }
        let n: usize = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && (env[b +% 3] & 3) == 0 && (env[b +% 1] as i64) > (env[b +% 2] as i64) { errs = errs +% 1 }
        }
        errs
    }

    private fun verifyStructInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, structNode: u32, mut rep: Span<u32>
    ) -> u32 {
        let mOff: usize = AstArena.nodeA(ast, structNode) as usize
        let mCnt: usize = AstArena.nodeB(ast, structNode) as usize
        var fHashes: Span<u32> = Span<u32>(stack: 32)
        var fAux: Span<u32> = Span<u32>(stack: 32)
        var refFlags: Span<u32> = Span<u32>(stack: 32)
        var counts: Span<u32> = Span<u32>(stack: 2)
        for i in 0..32 { refFlags[i] = 0 }
        InvariantVerifier.collectStructFields(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, mut fHashes, mut fAux, mut counts)
        if counts[1] == 0 { return 0 }
        let fCnt: usize = counts[0] as usize
        var baseEnv: Span<u64> = Span<u64>(stack: 132)
        baseEnv[0] = 0
        var errs: u32 = InvariantVerifier.collectInvariantPreds(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, fHashes, fCnt: fCnt, mut refFlags, mut baseEnv)
        errs = errs +% InvariantVerifier.checkEncapAndSat(fAux, refFlags, fCnt: fCnt, baseEnv)
        if errs != 0 { return errs }
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration() && InvariantVerifier.isMutSelfOrInit(ast, extra, fnNode: m) {
                errs = errs +% InvariantVerifier.verifyMethodInvariants(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, fnNode: m, baseEnv, mut rep)
            }
        }
        errs
    }

    /// Verifies all `struct` & `actor` `invariant { ... }` blocks across `moduleRoot`.
    pub fun verifyModuleInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, mut rep: Span<u32>
    ) -> u32 {
        let dOff: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, moduleRoot) as usize
        var errs: u32 = 0
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration() {
                errs = errs +% InvariantVerifier.verifyStructInvariants(src, tokens, ast, extra, structNode: d, mut rep)
            }
        }
        errs
    }
}
