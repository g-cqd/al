/// Pure-`al` Self-Hosted Type Representation `invariant { ... }` Verifier (AX-2, RT-AX-2P1 hardened).
///
/// Enforces Axiomatic Programming invariants on `struct`, `actor`, and `extend` declarations:
/// - **R1 (Satisfiability):** Rejects contradictory (`self.x < 5 && self.x > 10`), `> i64.max`/`< i64.min`,
///   irreflexive (`self.x < self.x`), and `invariant { false }`.
/// - **R3 (Encapsulation):** Rejects `pub var` fields referenced anywhere inside `invariant { ... }`.
/// - **R4 (Preservation):** Verifies `init`, `mut self` methods (including `extend S`), LIFO `defer` ordering,
///   early exits, `self = ...`, `mut self.x` call args, field-vs-field predicates (failing closed on unmodeled
///   predicates), AND memberwise `S(...)` construction sites across the module!
mod bootstrap.verify.invariant_verify

use bootstrap.ast.arena
use bootstrap.verify.invariant_env
use bootstrap.verify.invariant_scan
use bootstrap.verify.rup_interval

/// Self-hosted verifier for `struct`, `actor`, and `extend` `invariant { ... }` blocks (AX-2).
pub struct InvariantVerifier {
    private static fun applyBinaryPred(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, env: inout Span<u64>, edges: inout Span<u32>
    ) -> u32 {
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            return InvariantVerifier.applyPredBound(src, tokens, ast, exprN: lhs, depth: depth +% 1, inout env, inout edges)
                +% InvariantVerifier.applyPredBound(src, tokens, ast, exprN: rhs, depth: depth +% 1, inout env, inout edges)
        }
        let fhL: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        let fhR: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: rhs)
        if fhL != 0 && fhR != 0 { return InvariantEnv.recordFieldRel(inout edges, fhL: fhL, fhR: fhR, op: op) }
        var tmp: Span<u64> = Span<u64>(stack: 2)
        let fh: u32 = InvariantEnv.extractFieldConstCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, inout tmp)
        fh != 0 ? InvariantEnv.narrowByOp(inout env, fh: fh, op: tmp[1] as u32, c: tmp[0] as i64) : 0
    }

    private static fun applyPredBound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, env: inout Span<u64>, edges: inout Span<u32>
    ) -> u32 {
        if exprN == 0 || depth > 12 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral() { return AstArena.nodeAux(ast, exprN) == 0 ? 1 : 0 }
        if k == AstKind.unary() {
            let sub: u32 = AstArena.nodeA(ast, exprN)
            return (AstArena.nodeKind(ast, sub) == AstKind.boolLiteral() && AstArena.nodeAux(ast, sub) == 1) ? 1 : 0
        }
        k == AstKind.binary() ? InvariantVerifier.applyBinaryPred(src, tokens, ast, exprN: exprN, depth: depth, inout env, inout edges) : 0
    }

    private static fun verifyConstPred(fh: u32, op: u32, c: i64, _ env: Span<u64>, rep: inout Span<u32>) -> u32 {
        let b: usize = InvariantEnv.findField(env, k: fh)
        if b == 0xFFFF_FFFF || b +% 3 >= env.count { return 1 }
        let lo: i64 = env[b +% 1] as i64
        let hi: i64 = env[b +% 2] as i64
        let ub: u64 = env[b +% 3]
        if !InvariantEnv.isBoundProven(lo: lo, hi: hi, ub: ub, op: op, c: c) { return 1 }
        if (ub & 3) == 0 && RupIntervalCert.certifyBound(op: op, xLo: lo, xHi: hi, c: c) && rep.count >= 4 { rep[3] = rep[3] +% 1 }
        0
    }

    private static fun verifyRelOrConstPred(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, _ env: Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        var tmp: Span<u64> = Span<u64>(stack: 2)
        let fh: u32 = InvariantEnv.extractFieldConstCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, inout tmp)
        if fh != 0 { return InvariantVerifier.verifyConstPred(fh: fh, op: tmp[1] as u32, c: tmp[0] as i64, env, inout rep) }
        let fhL: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        let fhR: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: rhs)
        if fhL != 0 && fhR != 0 {
            let b1: usize = InvariantEnv.findField(env, k: fhL)
            let b2: usize = InvariantEnv.findField(env, k: fhR)
            if b1 != 0xFFFF_FFFF && b2 != 0xFFFF_FFFF && InvariantEnv.isRelBoundProven(env, b1: b1, b2: b2, op: op) { return 0 }
        }
        1
    }

    private static fun verifyPredAgainstEnv(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, _ env: Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        if exprN == 0 || depth > 12 { return 1 }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral() { return AstArena.nodeAux(ast, exprN) == 1 ? 0 : 1 }
        if k != AstKind.binary() { return 1 }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            return InvariantVerifier.verifyPredAgainstEnv(src, tokens, ast, exprN: lhs, depth: depth +% 1, env, inout rep)
                +% InvariantVerifier.verifyPredAgainstEnv(src, tokens, ast, exprN: rhs, depth: depth +% 1, env, inout rep)
        }
        InvariantVerifier.verifyRelOrConstPred(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, env, inout rep)
    }

    private static fun checkAllInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, _ mEnv: Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        var errs: u32 = 0
        for j2 in 0..mCnt {
            if mOff +% j2 >= extra.count { break }
            let invM: u32 = extra[mOff +% j2]
            if AstArena.nodeKind(ast, invM) == AstKind.invariantDeclaration() {
                let pOff: usize = AstArena.nodeA(ast, invM) as usize
                let pCnt: usize = AstArena.nodeB(ast, invM) as usize
                for k in 0..pCnt {
                    if pOff +% k < extra.count { errs = errs +% InvariantVerifier.verifyPredAgainstEnv(src, tokens, ast, exprN: extra[pOff +% k], depth: 0, mEnv, inout rep) }
                }
            }
        }
        errs
    }

    private static fun checkEarlyExitWithDefers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, _ mEnv: Span<u64>, _ defers: Span<u32>, deferCnt: usize, mutated: bool, rep: inout Span<u32>
    ) -> u32 {
        var exitEnv: Span<u64> = Span<u64>(stack: 132)
        for w in 0..132 { exitEnv[w] = mEnv[w] }
        let dm: bool = InvariantScan.applyDefersLifo(src, tokens, ast, extra, defers, deferCnt: deferCnt, inout exitEnv)
        (mutated || dm) ? InvariantVerifier.checkAllInvariants(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, exitEnv, inout rep) : 0
    }

    private static fun initMethodEnv(isInit: bool, _ baseEnv: Span<u64>, mEnv: inout Span<u64>) {
        if isInit {
            mEnv[0] = 0
            return
        }
        for w in 0..132 { mEnv[w] = baseEnv[w] }
    }

    private static fun verifyMethodInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, fnNode: u32, _ baseEnv: Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        let isInit: bool = (AstArena.nodeAux(ast, fnNode) & 16) != 0
        var mEnv: Span<u64> = Span<u64>(stack: 132)
        InvariantVerifier.initMethodEnv(isInit: isInit, baseEnv, inout mEnv)
        let blk: u32 = AstArena.nodeB(ast, fnNode)
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block() { return isInit ? 1 : 0 }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let n: usize = AstArena.nodeB(ast, blk) as usize
        var defers: Span<u32> = Span<u32>(stack: 16)
        var deferCnt: usize = 0
        var mutated: bool = isInit
        var errs: u32 = 0
        for i in 0..n {
            if off +% i >= extra.count { break }
            let st: u32 = extra[off +% i]
            if AstArena.nodeKind(ast, st) == AstKind.deferStatement() {
                if deferCnt < 16 {
                    defers[deferCnt] = st
                    deferCnt = deferCnt +% 1
                } else {
                    errs = errs +% 1
                }
            } else {
                if InvariantScan.applyOneStmt(src, tokens, ast, extra, st: st, inout mEnv) { mutated = true }
                if InvariantScan.hasEarlyExit(ast, extra, node: st, depth: 0) {
                    errs = errs +% InvariantVerifier.checkEarlyExitWithDefers(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, mEnv, defers, deferCnt: deferCnt, mutated: mutated, inout rep)
                }
            }
        }
        if InvariantScan.applyDefersLifo(src, tokens, ast, extra, defers, deferCnt: deferCnt, inout mEnv) { mutated = true }
        mutated ? (errs +% InvariantVerifier.checkAllInvariants(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, mEnv, inout rep)) : errs
    }

    private static fun checkOneCtorCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        callN: u32, structNode: u32, rep: inout Span<u32>
    ) -> u32 {
        let mOff: usize = AstArena.nodeA(ast, structNode) as usize
        let mCnt: usize = AstArena.nodeB(ast, structNode) as usize
        var fHashes: Span<u32> = Span<u32>(stack: 32)
        var fCnt: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.fieldDeclaration() && fCnt < 32 {
                fHashes[fCnt] = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, m))
                fCnt = fCnt +% 1
            } else if mk == AstKind.funDeclaration() && (AstArena.nodeAux(ast, m) & 16) != 0
                && InvariantEnv.initMatchesCall(src, tokens, ast, extra, initNode: m, callN: callN)
            { return 0 }
        }
        var cEnv: Span<u64> = Span<u64>(stack: 132)
        cEnv[0] = 0
        InvariantScan.bindCtorArgs(src, tokens, ast, extra, callN: callN, fHashes, fCnt: fCnt, inout cEnv)
        InvariantVerifier.checkAllInvariants(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, cEnv, inout rep)
    }

    private static fun scanChildCtorCalls(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, k: u32, depth: u32, targetHash: u32, structNode: u32, rep: inout Span<u32>
    ) -> u32 {
        if k == AstKind.binary() || k == AstKind.doCatchStatement() || k == AstKind.index() {
            return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, targetHash: targetHash, structNode: structNode, inout rep)
                +% InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth, targetHash: targetHash, structNode: structNode, inout rep)
        }
        if k == AstKind.ternary() || k == AstKind.switchStatement() {
            let n: usize = k == AstKind.ternary() ? 2 : (AstArena.nodeAux(ast, node) as usize)
            return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, targetHash: targetHash, structNode: structNode, inout rep)
                +% InvariantVerifier.scanRangeCtorCalls(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: n, depth: depth, targetHash: targetHash, structNode: structNode, inout rep)
        }
        if InvariantEnv.isCtorRhsKind(k) { return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth, targetHash: targetHash, structNode: structNode, inout rep) }
        if InvariantEnv.isCtorUnaryKind(k) { return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, targetHash: targetHash, structNode: structNode, inout rep) }
        0
    }

    private static fun scanNodeCtorCalls(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, depth: u32, targetHash: u32, structNode: u32, rep: inout Span<u32>
    ) -> u32 {
        if node == 0 || depth > 14 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.call() {
            let callee: u32 = AstArena.nodeA(ast, node)
            let isTgt: bool = AstArena.nodeKind(ast, callee) == AstKind.ident() && InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, callee)) == targetHash
            let e0: u32 = isTgt ? InvariantVerifier.checkOneCtorCall(src, tokens, ast, extra, callN: node, structNode: structNode, inout rep) : 0
            return e0 +% InvariantVerifier.scanRangeCtorCalls(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1, targetHash: targetHash, structNode: structNode, inout rep)
        }
        if k == AstKind.block() { return InvariantVerifier.scanRangeCtorCalls(src, tokens, ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, depth: depth +% 1, targetHash: targetHash, structNode: structNode, inout rep) }
        if k == AstKind.ifStatement() { return InvariantVerifier.scanRangeCtorCalls(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth +% 1, targetHash: targetHash, structNode: structNode, inout rep) }
        InvariantVerifier.scanChildCtorCalls(src, tokens, ast, extra, node: node, k: k, depth: depth +% 1, targetHash: targetHash, structNode: structNode, inout rep)
    }

    private static fun scanRangeCtorCalls(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        off: usize, n: usize, depth: u32, targetHash: u32, structNode: u32, rep: inout Span<u32>
    ) -> u32 {
        var errs: u32 = 0
        for i in 0..n {
            if off +% i < extra.count { errs = errs +% InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: extra[off +% i], depth: depth, targetHash: targetHash, structNode: structNode, inout rep) }
        }
        errs
    }

    private static fun checkDeclMethodsAndCtors(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        decl: u32, nameHash: u32, structNode: u32, _ baseEnv: Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        let dk: u32 = AstArena.nodeKind(ast, decl)
        if dk == AstKind.funDeclaration() || dk == AstKind.testDeclaration() {
            return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeB(ast, decl), depth: 0, targetHash: nameHash, structNode: structNode, inout rep)
        }
        if dk != AstKind.structDeclaration() { return 0 }
        let mOff: usize = AstArena.nodeA(ast, structNode) as usize
        let mCnt: usize = AstArena.nodeB(ast, structNode) as usize
        let dmOff: usize = AstArena.nodeA(ast, decl) as usize
        let dmCnt: usize = AstArena.nodeB(ast, decl) as usize
        let sameOwner: bool = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, decl)) == nameHash
        var errs: u32 = 0
        for j in 0..dmCnt {
            if dmOff +% j >= extra.count { break }
            let dm: u32 = extra[dmOff +% j]
            if AstArena.nodeKind(ast, dm) == AstKind.funDeclaration() {
                if sameOwner && InvariantEnv.isMutSelfOrInit(ast, extra, fnNode: dm) {
                    errs = errs +% InvariantVerifier.verifyMethodInvariants(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, fnNode: dm, baseEnv, inout rep)
                }
                errs = errs +% InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeB(ast, dm), depth: 0, targetHash: nameHash, structNode: structNode, inout rep)
            }
        }
        errs
    }

    private static fun collectPreds(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mOff: usize, mCnt: usize, _ fHashes: Span<u32>, fCnt: usize, refFlags: inout Span<u32>, baseEnv: inout Span<u64>
    ) -> u32 {
        var edges: Span<u32> = Span<u32>(stack: 52)
        edges[0] = 0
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
                    InvariantScan.scanFields(src, tokens, ast, extra, node: pr, depth: 0, fHashes, fCnt: fCnt, inout refFlags)
                    errs = errs +% InvariantVerifier.applyPredBound(src, tokens, ast, exprN: pr, depth: 0, inout baseEnv, inout edges)
                }
            }
        }
        errs
    }

    private static fun verifyStructAndExtensions(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, structNode: u32, rep: inout Span<u32>
    ) -> u32 {
        let mOff: usize = AstArena.nodeA(ast, structNode) as usize
        let mCnt: usize = AstArena.nodeB(ast, structNode) as usize
        var fHashes: Span<u32> = Span<u32>(stack: 32)
        var fAux: Span<u32> = Span<u32>(stack: 32)
        var refFlags: Span<u32> = Span<u32>(stack: 32)
        var fCnt: usize = 0
        var hasInv: bool = false
        for i in 0..32 { refFlags[i] = 0 }
        for j in 0..mCnt {
            if mOff +% j >= extra.count { break }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.fieldDeclaration() && fCnt < 32 {
                fHashes[fCnt] = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, m))
                fAux[fCnt] = AstArena.nodeAux(ast, m)
                fCnt = fCnt +% 1
            } else if mk == AstKind.invariantDeclaration() { hasInv = true }
        }
        if !hasInv { return 0 }
        var baseEnv: Span<u64> = Span<u64>(stack: 132)
        baseEnv[0] = 0
        var errs: u32 = InvariantVerifier.collectPreds(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, fHashes, fCnt: fCnt, inout refFlags, inout baseEnv)
        errs = errs +% InvariantEnv.checkEncapAndSat(fAux, refFlags, fCnt: fCnt, baseEnv)
        if errs != 0 { return errs }
        let nameHash: u32 = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, structNode))
        let dOff: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i < extra.count {
                errs = errs +% InvariantVerifier.checkDeclMethodsAndCtors(src, tokens, ast, extra, decl: extra[dOff +% i], nameHash: nameHash, structNode: structNode, baseEnv, inout rep)
            }
        }
        errs
    }

    /// Verifies all `struct`, `actor`, `extend`, and memberwise construction invariants across `moduleRoot`.
    pub static fun verifyModuleInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, rep: inout Span<u32>
    ) -> u32 {
        let dOff: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, moduleRoot) as usize
        var errs: u32 = 0
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration() {
                errs = errs +% InvariantVerifier.verifyStructAndExtensions(src, tokens, ast, extra, moduleRoot: moduleRoot, structNode: d, inout rep)
            }
        }
        errs
    }
}
