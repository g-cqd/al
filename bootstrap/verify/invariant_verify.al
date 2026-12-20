// style:disable:file lint file_length -- multiline formatted
/// Pure-`al` Self-Hosted Type Representation `invariant { ... }` Verifier (AX-2, RT-AX-2P1 hardened).
mod bootstrap.verify.invariant_verify

use bootstrap.ast.arena
use bootstrap.verify.invariant_env
use bootstrap.verify.invariant_eval
use bootstrap.verify.invariant_pred
use bootstrap.verify.invariant_scan

/// Self-hosted verifier for `struct`, `actor`, and `extend` `invariant { ... }` blocks (AX-2).
pub struct InvariantVerifier {
    private static fun checkEarlyExitWithDefers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, _ mEnv: Span<u64>, _ mutatedFields: Span<u32>, _ defers: Span<u32>, deferCnt: usize, mutated: bool, rep: inout Span<u32>
    ) -> u32 {
        var exitEnv: Span<u64> = Span<u64>(stack: 132)
        var exitMut: Span<u32> = Span<u32>(stack: 35)
        for w in 0..132 {
            exitEnv[w] = mEnv[w]
        }
        for w in 0..35 {
            exitMut[w] = mutatedFields[w]
        }
        let dm: bool = InvariantScan.applyDefersLifo(src, tokens, ast, extra, defers, deferCnt: deferCnt, inout exitEnv, inout exitMut)
        (mutated || dm) ? InvariantPred.checkAllInvariants(src, tokens, ast, extra, structNode: structNode, exitEnv, exitMut, inout rep) : 0
    }

    private static fun handleInitCtorStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st: u32, nameHash: u32, _ fHashes: Span<u32>, fCnt: usize, mEnv: inout Span<u64>
    ) -> bool {
        let sk: u32 = AstArena.nodeKind(ast, st)
        var callN: u32 = 0
        if sk == AstKind.expressionStatement() || sk == AstKind.returnStatement() {
            callN = AstArena.nodeA(ast, st)
        }
        else if sk == AstKind.letStatement() || sk == AstKind.variableStatement() {
            callN = AstArena.nodeB(ast, st)
        }
        if callN == 0 || AstArena.nodeKind(ast, callN) != AstKind.call() {
            return false
        }
        let callee: u32 = AstArena.nodeA(ast, callN)
        if AstArena.nodeKind(ast, callee) != AstKind.ident() {
            return false
        }
        let tok: u32 = AstArena.nodeToken(ast, callee)
        let isCtor: bool = InvariantEnv.hashTok(src, tokens, tok) == nameHash
            || ((tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x666C6553, len: 4))
        if !isCtor {
            return false
        }
        var snap: Span<u64> = Span<u64>(stack: 132)
        for w in 0..132 {
            snap[w] = mEnv[w]
        }
        InvariantScan.bindCtorArgs(src, tokens, ast, extra, callN: callN, fHashes, fCnt: fCnt, snap, inout mEnv)
        true
    }

    private static fun stepMethodStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, st: u32, _ fHashes: Span<u32>, fCnt: usize, mEnv: inout Span<u64>, mutatedFields: inout Span<u32>, defers: inout Span<u32>, rep: inout Span<u32>
    ) -> u32 {
        if AstArena.nodeKind(ast, st) == AstKind.deferStatement() {
            let dCnt: usize = defers[16] as usize
            if dCnt >= 16 {
                return 1
            }
            defers[dCnt] = st
            defers[16] = (dCnt +% 1) as u32
            return 0
        }
        let nameHash: u32 = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, structNode))
        if mutatedFields[33] != 0 && InvariantVerifier.handleInitCtorStmt(src, tokens, ast, extra, st: st, nameHash: nameHash, fHashes, fCnt: fCnt, inout mEnv) {
            mutatedFields[34] = 1
            return 0
        }
        if InvariantScan.applyOneStmt(src, tokens, ast, extra, st: st, inout mEnv, inout mutatedFields) {
            mutatedFields[34] = 1
        }
        if InvariantScan.hasEarlyExit(ast, extra, node: st, depth: 0) {
            return InvariantVerifier.checkEarlyExitWithDefers(src, tokens, ast, extra, structNode: structNode, mEnv, mutatedFields, defers, deferCnt: defers[16] as usize, mutated: mutatedFields[34] != 0, inout rep)
        }
        0
    }

    private static fun initMethodState(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, fnNode: u32, _ baseEnv: Span<u64>, mEnv: inout Span<u64>, mutatedFields: inout Span<u32>
    ) {
        let isInit: bool = (AstArena.nodeAux(ast, fnNode) & 16) != 0
        if isInit { mEnv[0] = 0 } else {
            for w in 0..132 {
                mEnv[w] = baseEnv[w]
            }
        }
        mEnv[1] = structNode as u64
        mEnv[2] = fnNode as u64
        mEnv[3] = 0
        InvariantEval.seedUnsignedParams(src, tokens, ast, extra, fnNode: fnNode, inout mEnv)
        InvariantEval.applyFnRequires(src, tokens, ast, extra, fnNode: fnNode, inout mEnv)
        for w in 0..35 {
            mutatedFields[w] = 0
        }
        mutatedFields[33] = isInit ? 1 : 0
        mutatedFields[34] = isInit ? 1 : 0
    }

    private static fun verifyMethodInvariants(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, fnNode: u32, _ fHashes: Span<u32>, fCnt: usize, _ baseEnv: Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        var mEnv: Span<u64> = Span<u64>(stack: 132)
        var mutatedFields: Span<u32> = Span<u32>(stack: 35)
        InvariantVerifier.initMethodState(src, tokens, ast, extra, structNode: structNode, fnNode: fnNode, baseEnv, inout mEnv, inout mutatedFields)
        let blk: u32 = AstArena.nodeB(ast, fnNode)
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return mutatedFields[33]
        }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let n: usize = AstArena.nodeB(ast, blk) as usize
        var defers: Span<u32> = Span<u32>(stack: 17)
        defers[16] = 0
        var errs: u32 = 0
        for i in 0..n {
            if off +% i >= extra.count {
                break
            }
            errs = errs +% InvariantVerifier.stepMethodStmt(src, tokens, ast, extra, structNode: structNode, st: extra[off +% i], fHashes, fCnt: fCnt, inout mEnv, inout mutatedFields, inout defers, inout rep)
        }
        if InvariantScan.applyDefersLifo(src, tokens, ast, extra, defers, deferCnt: defers[16] as usize, inout mEnv, inout mutatedFields) {
            mutatedFields[34] = 1
        }
        mutatedFields[34] != 0 ? (errs +% InvariantPred.checkAllInvariants(src, tokens, ast, extra, structNode: structNode, mEnv, mutatedFields, inout rep)) : errs
    }

    private static fun initCtorEnv(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        structNode: u32, enclosingFn: u32, ctxEnv: inout Span<u64>, cEnv: inout Span<u64>
    ) {
        ctxEnv[0] = 0
        ctxEnv[1] = structNode as u64
        ctxEnv[2] = enclosingFn as u64
        ctxEnv[3] = 0
        if enclosingFn != 0 {
            InvariantEval.seedUnsignedParams(src, tokens, ast, extra, fnNode: enclosingFn, inout ctxEnv)
            InvariantEval.applyFnRequires(src, tokens, ast, extra, fnNode: enclosingFn, inout ctxEnv)
        }
        cEnv[0] = 0
        cEnv[1] = structNode as u64
        cEnv[2] = enclosingFn as u64
        cEnv[3] = 0
    }

    private static fun checkOneCtorCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        callN: u32, structNode: u32, enclosingFn: u32, rep: inout Span<u32>
    ) -> u32 {
        let mOff: usize = AstArena.nodeA(ast, structNode) as usize
        let mCnt: usize = AstArena.nodeB(ast, structNode) as usize
        var fHashes: Span<u32> = Span<u32>(stack: 32)
        var fCnt: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.fieldDeclaration() && fCnt < 32 {
                fHashes[fCnt] = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, m))
                fCnt = fCnt +% 1
            } else if mk == AstKind.funDeclaration() && (AstArena.nodeAux(ast, m) & 16) != 0
                && InvariantEnv.initMatchesCall(src, tokens, ast, extra, initNode: m, callN: callN)
            { return 0 }
        }
        var ctxEnv: Span<u64> = Span<u64>(stack: 132)
        var cEnv: Span<u64> = Span<u64>(stack: 132)
        InvariantVerifier.initCtorEnv(src, tokens, ast, extra, structNode: structNode, enclosingFn: enclosingFn, inout ctxEnv, inout cEnv)
        var initMut: Span<u32> = Span<u32>(stack: 35)
        for w in 0..35 {
            initMut[w] = 0
        }
        initMut[33] = 1
        InvariantScan.bindCtorArgs(src, tokens, ast, extra, callN: callN, fHashes, fCnt: fCnt, ctxEnv, inout cEnv)
        InvariantPred.checkAllInvariants(src, tokens, ast, extra, structNode: structNode, cEnv, initMut, inout rep)
    }

    private static fun scanCompositeCtorCalls(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, k: u32, depth: u32, _ targetCtx: Span<u32>, rep: inout Span<u32>
    ) -> u32 {
        if k == AstKind.binary() || k == AstKind.doCatchStatement() || k == AstKind.index() {
            return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, targetCtx, inout rep)
            +% InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth, targetCtx, inout rep)
        }
        if k == AstKind.ternary() || k == AstKind.switchStatement() {
            let n: usize = k == AstKind.ternary() ? 2 : (AstArena.nodeAux(ast, node) as usize)
            return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, targetCtx, inout rep)
            +% InvariantVerifier.scanRangeCtorCalls(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: n, depth: depth, targetCtx, inout rep)
        }
        if InvariantEnv.isCtorRhsKind(k) {
            return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth, targetCtx, inout rep)
        }
        if InvariantEnv.isCtorUnaryKind(k) {
            return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, targetCtx, inout rep)
        }
        0
    }

    private static fun scanNodeCtorCalls(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, depth: u32, _ targetCtx: Span<u32>, rep: inout Span<u32>
    ) -> u32 {
        if node == 0 || depth > 14 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.call() {
            let callee: u32 = AstArena.nodeA(ast, node)
            let isTgt: bool = AstArena.nodeKind(ast, callee) == AstKind.ident() && InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, callee)) == targetCtx[0]
            let e0: u32 = isTgt ? InvariantVerifier.checkOneCtorCall(src, tokens, ast, extra, callN: node, structNode: targetCtx[1], enclosingFn: targetCtx[2], inout rep) : 0
            return e0 +% InvariantVerifier.scanRangeCtorCalls(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1, targetCtx, inout rep)
        }
        if k == AstKind.block() {
            return InvariantVerifier.scanRangeCtorCalls(src, tokens, ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, depth: depth +% 1, targetCtx, inout rep)
        }
        if k == AstKind.ifStatement() {
            return InvariantVerifier.scanRangeCtorCalls(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth +% 1, targetCtx, inout rep)
        }
        InvariantVerifier.scanCompositeCtorCalls(src, tokens, ast, extra, node: node, k: k, depth: depth +% 1, targetCtx, inout rep)
    }

    private static fun scanRangeCtorCalls(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        off: usize, n: usize, depth: u32, _ targetCtx: Span<u32>, rep: inout Span<u32>
    ) -> u32 {
        var errs: u32 = 0
        for i in 0..n {
            if off +% i < extra.count {
                errs = errs +% InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: extra[off +% i], depth: depth, targetCtx, inout rep)
            }
        }
        errs
    }

    private static fun checkDeclMethodsAndCtors(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        decl: u32, structNode: u32, _ fHashes: Span<u32>, fCnt: usize, _ baseEnv: Span<u64>, rep: inout Span<u32>
    ) -> u32 {
        let nameHash: u32 = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, structNode))
        var tCtx: Span<u32> = Span<u32>(stack: 4)
        tCtx[0] = nameHash
        tCtx[1] = structNode
        let dk: u32 = AstArena.nodeKind(ast, decl)
        if dk == AstKind.funDeclaration() || dk == AstKind.testDeclaration() {
            tCtx[2] = dk == AstKind.funDeclaration() ? decl : 0
            return InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeB(ast, decl), depth: 0, tCtx, inout rep)
        }
        if dk != AstKind.structDeclaration() {
            return 0
        }
        let dmOff: usize = AstArena.nodeA(ast, decl) as usize
        let dmCnt: usize = AstArena.nodeB(ast, decl) as usize
        let sameOwner: bool = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, decl)) == nameHash
        var errs: u32 = 0
        for j in 0..dmCnt {
            if dmOff +% j >= extra.count {
                break
            }
            let dm: u32 = extra[dmOff +% j]
            if AstArena.nodeKind(ast, dm) == AstKind.funDeclaration() {
                if sameOwner && InvariantEnv.isMutSelfOrInit(ast, extra, fnNode: dm) {
                    errs = errs +% InvariantVerifier.verifyMethodInvariants(src, tokens, ast, extra, structNode: structNode, fnNode: dm, fHashes, fCnt: fCnt, baseEnv, inout rep)
                }
                if !(sameOwner && (AstArena.nodeAux(ast, dm) & 16) != 0) {
                    tCtx[2] = dm
                    errs = errs +% InvariantVerifier.scanNodeCtorCalls(src, tokens, ast, extra, node: AstArena.nodeB(ast, dm), depth: 0, tCtx, inout rep)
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
        var baseEnv: Span<u64> = Span<u64>(stack: 132)
        baseEnv[0] = 0
        for i in 0..32 {
            refFlags[i] = 0
        }
        for j in 0..mCnt {
            if mOff +% j >= extra.count {
                break
            }
            let m: u32 = extra[mOff +% j]
            let mk: u32 = AstArena.nodeKind(ast, m)
            if mk == AstKind.fieldDeclaration() && fCnt < 32 {
                fHashes[fCnt] = InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, m))
                fAux[fCnt] = AstArena.nodeAux(ast, m)
                if InvariantEval.isUnsignedType(src, tokens, ast, typeNode: AstArena.nodeA(ast, m)) {
                    InvariantEnv.narrowField(inout baseEnv, k: fHashes[fCnt], nLo: 0, nHi: 0, nUb: 2)
                }
                fCnt = fCnt +% 1
            } else if mk == AstKind.invariantDeclaration() {
                hasInv = true
            }
        }
        if !hasInv {
            return 0
        }
        var errs: u32 = InvariantPred.collectPreds(src, tokens, ast, extra, mOff: mOff, mCnt: mCnt, fHashes, fCnt: fCnt, inout refFlags, inout baseEnv)
        errs = errs +% InvariantEnv.checkEncapAndSat(fAux, refFlags, fCnt: fCnt, baseEnv)
        if errs != 0 {
            return errs
        }
        let dOff: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i < extra.count {
                errs = errs +% InvariantVerifier.checkDeclMethodsAndCtors(src, tokens, ast, extra, decl: extra[dOff +% i], structNode: structNode, fHashes, fCnt: fCnt, baseEnv, inout rep)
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
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.structDeclaration() {
                errs = errs +% InvariantVerifier.verifyStructAndExtensions(src, tokens, ast, extra, moduleRoot: moduleRoot, structNode: d, inout rep)
            }
        }
        errs
    }
}
