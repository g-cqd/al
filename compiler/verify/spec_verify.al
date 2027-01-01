/// `al` Sound Spec-Clause Formal Verifier (`FormalSAT` Slice 4b + RUP implication proofs).
/// Packed `env: Span<u64>` (516 words): `env[0]` = count (`0..128`), slot `i` at `4+i*4`: `[keyHash, lo, hi, ub]`.
proven mod compiler.verify.spec_verify

use compiler.ast.arena
use compiler.emit.llvm_obj
use compiler.lexer.token
use compiler.semir.audit_ast
use compiler.verify.checker_soundness
use compiler.verify.ergo_soundness
use compiler.verify.lemma_dag
use compiler.verify.rup_interval
use compiler.verify.spec_math_alg
use compiler.verify.spec_rel_diff
use compiler.verify.spec_safety
use compiler.verify.spec_safety_ext
use compiler.verify.spec_verify_eval

/// Sound interval + real bit-blasted RUP-certified `spec { requires / ensures }` verifier.
pub struct SpecVerifier {
    private static fun evalLetStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>) -> u32 {
        let initN: u32 = AstArena.nodeB(ast, st)
        if SpecEval.exprContainsAwait(src, tokens, ast, extra, node: initN, depth: 0) { SpecEval.havocSelfFields(&env) }
        var tmp = Span<u64>(stack: 4)
        let ok: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: initN, depth: 0, &tmp)
            || SpecVerifier.evalInlineCalleeReturn(src, tokens, ast, extra, moduleRoot: env[3] as u32, callNode: initN, env, depth: 0, &tmp)
        let pushed: bool = SpecEval.pushVar(&env, k: SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, st)), lo: ok ? (tmp[0] as i64) : 0, hi: ok ? (tmp[1] as i64) : 0, ub: ok ? (tmp[2] as u32) : 7)
        pushed ? 0 : 2
    }
    private static fun evalCompoundAssign(env: inout Span<u64>, k: u32, binOp: u32, rOk: bool, _ rhsV: Span<u64>) {
        let curB: usize = SpecEval.findVar(env, k: k)
        if binOp == 0 || !rOk || curB == 0xFFFF_FFFF || (env[curB +% 3] & 3) != 0 || (rhsV[2] & 3) != 0 { SpecEval.bindVar(&env, k: k, lo: 0, hi: 0, ub: 7)
            return }
        var resV = Span<u64>(stack: 4)
        let cOk: bool = (binOp == 54 || binOp == 59) ? SpecEval.combineMul(isWrap: binOp == 59, aLo: env[curB +% 1] as i64, aHi: env[curB +% 2] as i64, bLo: rhsV[0] as i64, bHi: rhsV[1] as i64, &resV) : SpecEval.combineAddSub(op: binOp, aLo: env[curB +% 1] as i64, aHi: env[curB +% 2] as i64, bLo: rhsV[0] as i64, bHi: rhsV[1] as i64, &resV)
        SpecEval.bindVar(&env, k: k, lo: cOk ? (resV[0] as i64) : 0, hi: cOk ? (resV[1] as i64) : 0, ub: cOk ? (((env[curB +% 3] | rhsV[2]) & 4) as u32) : 7)
    }
    private static fun evalAssignStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>) -> u32 {
        let rhsN: u32 = AstArena.nodeB(ast, st)
        if SpecEval.exprContainsAwait(src, tokens, ast, extra, node: rhsN, depth: 0) { SpecEval.havocSelfFields(&env) }
        let lhsN: u32 = AstArena.nodeA(ast, st)
        if AstArena.nodeKind(ast, lhsN) == AstKind.index { return 0 }
        SpecMathAlg.havocAllDiffs(&env)
        var isSelf = Span<u8>(stack: 1)
        let k: u32 = SpecEval.varOrSelfKey(src, tokens, ast, node: lhsN, &isSelf)
        guard k != 0 else { return 2 }
        var rhsV = Span<u64>(stack: 4)
        let aop: u32 = AstArena.nodeAux(ast, st)
        let rOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhsN, depth: 0, &rhsV) || SpecVerifier.evalInlineCalleeReturn(src, tokens, ast, extra, moduleRoot: env[3] as u32, callNode: rhsN, env, depth: 0, &rhsV)
        let selfFlag: u32 = isSelf[0] != 0 ? 0x1_0000 : 0
        if aop == 47 { SpecEval.bindVar(&env, k: k, lo: rOk ? (rhsV[0] as i64) : 0, hi: rOk ? (rhsV[1] as i64) : 0, ub: (rOk ? ((rhsV[2] as u32) & 0xFFFF) : 7) | selfFlag)
            return 0 }
        SpecVerifier.evalCompoundAssign(&env, k: k, binOp: SpecSafety.compoundBinOp(aop), rOk: rOk, rhsV)
        if selfFlag != 0 { let sb: usize = SpecEval.findVar(env, k: k)
            if sb != 0xFFFF_FFFF && sb +% 3 < env.count { env[sb +% 3] = (env[sb +% 3] | 0x1_0000) & (~(0x2_0000 as u64)) } }
        0
    }
    private static fun blockAlwaysReturns(_ ast: Span<u32>, _ extra: Span<u32>, blk: u32) -> bool {
        if blk == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, blk)
        if k == AstKind.returnStatement || k == AstKind.throwStatement { return true }
        let off = AstArena.nodeA(ast, blk) as usize
        if k == AstKind.block { for i in 0..(AstArena.nodeB(ast, blk) as usize) { if off +% i < extra.count && (AstArena.nodeKind(ast, extra[off +% i]) == AstKind.returnStatement || AstArena.nodeKind(ast, extra[off +% i]) == AstKind.throwStatement) { return true } } }
        false
    }
    private static fun joinIfEnvs(mustT: bool, mustE: bool, _ envT: Span<u64>, _ envE: Span<u64>, env: inout Span<u64>) {
        if mustE && !mustT { SpecEval.copyEnv(envT, &env) } else if mustT && !mustE { SpecEval.copyEnv(envE, &env) } else { SpecEval.joinEnvs(&env, envT, envE) }
    }
    private static fun condAlwaysTrueInEnv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, condN: u32) -> bool {
        if condN == 0 || AstArena.nodeKind(ast, condN) != AstKind.binary { return false }
        var norm = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: AstArena.nodeAux(ast, condN), lhsN: AstArena.nodeA(ast, condN), rhsN: AstArena.nodeB(ast, condN), &norm) { return false }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[0], depth: 0, &lv) || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[1], depth: 0, &rv) { return false }
        (lv[2] & 3) == 0 && (rv[2] & 3) == 0 && RupIntervalCert.certifyBound(op: norm[2], xLo: lv[0] as i64, xHi: lv[1] as i64, c: rv[0] as i64)
    }
    private static fun refineIfBranchEnvs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, st: u32, envT: inout Span<u64>, envE: inout Span<u64>) {
        let condN: u32 = AstArena.nodeA(ast, st)
        if condN == 0 || AstArena.nodeAux(ast, st) != 0 { return }
        if AstArena.nodeKind(ast, condN) == AstKind.unary && AstArena.nodeAux(ast, condN) == 71 { let sub: u32 = AstArena.nodeA(ast, condN)
            SpecEval.applyRequires(src, tokens, ast, exprN: sub, depth: 0, &envE)
            let _nt: bool = SpecSafetyExt.applyNegatedCond(src, tokens, ast, condN: sub, &envT) }
        else { SpecEval.applyRequires(src, tokens, ast, exprN: condN, depth: 0, &envT)
            let _ne: bool = SpecSafetyExt.applyNegatedCond(src, tokens, ast, condN: condN, &envE) }
    }
    private static fun evalIfStmtReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, depth: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool) -> u32 {
        let pair = AstArena.nodeB(ast, st) as usize
        guard pair +% 1 < extra.count else { return 2 }
        var envT = Span<u64>(stack: 516)
        var envE = Span<u64>(stack: 516)
        SpecEval.copyEnv(env, &envT)
        SpecEval.copyEnv(env, &envE)
        SpecVerifier.refineIfBranchEnvs(src, tokens, ast, st: st, &envT, &envE)
        let condAlwaysT: bool = AstArena.nodeAux(ast, st) == 0 && SpecVerifier.condAlwaysTrueInEnv(src, tokens, ast, extra, env, condN: AstArena.nodeA(ast, st))
        var tmp = Span<u64>(stack: 4)
        var hasR: bool = hasIn
        var got: u32 = 0
        let thenBlk: u32 = extra[pair]
        let elseBlk: u32 = extra[pair +% 1]
        let rcT: u32 = thenBlk != 0 ? SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: thenBlk, depth: depth +% 1, &envT, &tmp) : 0
        guard rcT != 2 else { return 2 }
        if rcT == 1 { hasR = SpecEval.mergeRet(&out, hasIn: hasR, tmp)
            got = 1 }
        let rcE: u32 = (!condAlwaysT && elseBlk != 0) ? SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: elseBlk, depth: depth +% 1, &envE, &tmp) : 0
        guard rcE != 2 else { return 2 }
        if rcE == 1 { let _m: bool = SpecEval.mergeRet(&out, hasIn: hasR, tmp)
            got = 1 }
        let mustT: bool = rcT == 1 && SpecVerifier.blockAlwaysReturns(ast, extra, blk: thenBlk)
        let mustE: bool = condAlwaysT || (rcE == 1 && SpecVerifier.blockAlwaysReturns(ast, extra, blk: elseBlk))
        SpecVerifier.joinIfEnvs(mustT: mustT, mustE: mustE, envT, envE, &env)
        (condAlwaysT && mustT) ? 3 : got
    }
    private static fun evalUnmodeledSwitch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, sw: u32, ubFlag: u32, env: inout Span<u64>, depth: u32) {
        let aOff = AstArena.nodeB(ast, sw) as usize
        for i in 0..(AstArena.nodeAux(ast, sw) as usize) { if aOff +% i < extra.count { SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: AstArena.nodeB(ast, extra[aOff +% i]), ubFlag: ubFlag, &env, depth: depth +% 1) } }
    }
    private static fun evalUnmodeledCompound(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, bk: u32, blk: u32, ubFlag: u32, env: inout Span<u64>, depth: u32) {
        if bk == AstKind.ifStatement { if ErgoSoundness.checkGuardedUnitIncr(src, tokens, ast, extra, ifNode: blk, &env) { return }
            let pair = AstArena.nodeB(ast, blk) as usize
            if pair +% 1 < extra.count { SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: extra[pair], ubFlag: ubFlag, &env, depth: depth +% 1)
                SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: extra[pair +% 1], ubFlag: ubFlag, &env, depth: depth +% 1) }
            return }
        if bk == AstKind.switchStatement { SpecVerifier.evalUnmodeledSwitch(src, tokens, ast, extra, sw: blk, ubFlag: ubFlag, &env, depth: depth)
            return }
        if bk == AstKind.doCatchStatement { SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: AstArena.nodeA(ast, blk), ubFlag: ubFlag, &env, depth: depth +% 1)
            SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: AstArena.nodeB(ast, blk), ubFlag: ubFlag, &env, depth: depth +% 1)
            return }
        if bk == AstKind.forRange || bk == AstKind.forCondition { SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: AstArena.nodeB(ast, blk), ubFlag: ubFlag, &env, depth: depth +% 1) }
    }
    private static fun narrowLoopMaskLet(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, letNode: u32, env: inout Span<u64>) {
        let rhsN: u32 = AstArena.nodeB(ast, letNode)
        if rhsN == 0 || AstArena.nodeKind(ast, rhsN) != AstKind.castExpression { return }
        let inner: u32 = AstArena.nodeA(ast, rhsN)
        if inner == 0 || AstArena.nodeKind(ast, inner) != AstKind.binary || AstArena.nodeAux(ast, inner) != 65 { return }
        var mv = Span<u64>(stack: 4)
        if SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, inner), depth: 0, &mv) && mv[2] == 0 && (mv[0] as i64) >= 0 && (mv[0] as i64) <= 0x7FFF_FFFF { SpecEval.bindVar(&env, k: SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, letNode)), lo: 0, hi: mv[0] as i64, ub: 0) }
    }
    private static fun isLoopInvRhs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhsN: u32, rhsN: u32) -> bool {
        let rk: u32 = AstArena.nodeKind(ast, rhsN)
        if rk == AstKind.intLiteral || rk == AstKind.boolLiteral { return true }
        if rk == AstKind.ident { return AstArena.nodeKind(ast, lhsN) != AstKind.ident || SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, lhsN)) != SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, rhsN)) }
        rk == AstKind.binary && AstArena.nodeAux(ast, rhsN) == 65 && AstArena.nodeKind(ast, AstArena.nodeB(ast, rhsN)) == AstKind.intLiteral
    }
    private static fun evalLoopAssignStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, ubFlag: u32, env: inout Span<u64>) {
        let lhs: u32 = AstArena.nodeA(ast, st)
        if AstArena.nodeAux(ast, st) == 47 && SpecVerifier.isLoopInvRhs(src, tokens, ast, lhsN: lhs, rhsN: AstArena.nodeB(ast, st)) { ErgoSoundness.joinLoopAssign(src, tokens, ast, extra, st: st, ubFlag: ubFlag, &env) }
        else if AstArena.nodeKind(ast, lhs) == AstKind.ident { SpecEval.bindVar(&env, k: SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)), lo: 0, hi: 0, ub: ubFlag) }
    }
    private static fun evalUnmodeledLoopBody(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, ubFlag: u32, env: inout Span<u64>, depth: u32) {
        if blk == 0 || depth > 32 { return }
        let bk: u32 = AstArena.nodeKind(ast, blk)
        if bk == AstKind.letStatement || bk == AstKind.variableStatement { if AstArena.nodeAux(ast, blk) == 0 { let _r: u32 = SpecVerifier.evalLetStmt(src, tokens, ast, extra, st: blk, &env)
                SpecVerifier.narrowLoopMaskLet(src, tokens, ast, extra, letNode: blk, &env) }
            return }
        if bk == AstKind.assignStatement { SpecMathAlg.havocAllDiffs(&env)
            SpecVerifier.evalLoopAssignStmt(src, tokens, ast, extra, st: blk, ubFlag: ubFlag, &env)
            return }
        if bk != AstKind.block { SpecVerifier.evalUnmodeledCompound(src, tokens, ast, extra, bk: bk, blk: blk, ubFlag: ubFlag, &env, depth: depth)
            return }
        let off = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) { if off +% i < extra.count { SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: extra[off +% i], ubFlag: ubFlag, &env, depth: depth +% 1) } }
    }
    private static fun evalWhileStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>) -> u32 {
        let body: u32 = AstArena.nodeB(ast, st)
        let condN: u32 = AstArena.nodeA(ast, st)
        let wTok: u32 = AstArena.nodeToken(ast, st)
        let bTok: u32 = AstArena.nodeToken(ast, body)
        var preEnv = Span<u64>(stack: 516)
        SpecEval.copyEnv(env, &preEnv)
        let rhsH: u32 = (condN != 0 && AstArena.nodeKind(ast, AstArena.nodeB(ast, condN)) == AstKind.ident) ? SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, AstArena.nodeB(ast, condN))) : 0
        let trustedInv: bool = CheckerSoundness.whileHeaderHasInvariant(src, tokens, whileTok: wTok, bodyTok: bTok) && SemAstAudit.whileInvIsPreserved(src, tokens, ast, condN: condN, whileTok: wTok, bodyTok: bTok, rhsHash: rhsH, preEnv)
        SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: body, ubFlag: trustedInv ? 7 : 3, &env, depth: 0)
        SpecSafetyExt.applyWhileExitBounds(src, tokens, ast, condN: condN, whileTok: wTok, bodyTok: bTok, trustedInv: trustedInv, preEnv, &env)
        0
    }
    private static fun evalForRangeStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, depth: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool) -> u32 {
        let pair = AstArena.nodeA(ast, st) as usize
        let hasInv: bool = (AstArena.nodeAux(ast, st) & 2) != 0 && pair +% 2 < extra.count
        if hasInv && SpecSafety.checkLoopInvOnEntry(src, tokens, ast, extra, env, invExpr: extra[pair +% 2]) != 0 { env[2] = 1
            return 2 }
        var rInfo = Span<u64>(stack: 2)
        if !SpecSafety.extractSmallRange(src, tokens, ast, extra, env, st: st, &rInfo) { SpecVerifier.evalUnmodeledLoopBody(src, tokens, ast, extra, blk: AstArena.nodeB(ast, st), ubFlag: hasInv ? 7 : 3, &env, depth: 0)
            if hasInv { SpecEval.applyRequires(src, tokens, ast, exprN: extra[pair +% 2], depth: 0, &env) }
            return 0 }
        let loI = rInfo[0] as i64
        let varK: u32 = SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, st))
        var hasR: bool = hasIn
        var got: u32 = 0
        var tmp = Span<u64>(stack: 4)
        for t in 0..(rInfo[1] as usize) { let curV: i64 = loI +% (t as i64)
            SpecEval.bindVar(&env, k: varK, lo: curV, hi: curV, ub: 0)
            let rc: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: AstArena.nodeB(ast, st), depth: depth +% 1, &env, &tmp)
            if rc == 2 { return 2 }
            if rc == 1 { hasR = SpecEval.mergeRet(&out, hasIn: hasR, tmp)
                got = 1 } }
        got
    }
    private static fun evalSwitchStmtReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, depth: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool) -> u32 {
        let aOff = AstArena.nodeB(ast, st) as usize
        let aCnt = AstArena.nodeAux(ast, st) as usize
        if aCnt == 0 || aOff +% aCnt > extra.count { return 2 }
        var hasR: bool = hasIn
        var got: u32 = 0
        var tmp = Span<u64>(stack: 4)
        var joinedEnv = Span<u64>(stack: 516)
        var hasJoined = false
        let scrut: u32 = AstArena.nodeA(ast, st)
        for i in 0..aCnt {
            let arm: u32 = extra[aOff +% i]
            let armBlk: u32 = AstArena.nodeB(ast, arm)
            var armEnv = Span<u64>(stack: 516)
            SpecEval.copyEnv(env, &armEnv)
            ErgoSoundness.refineSwitchArmEnv(src, tokens, ast, extra, scrut: scrut, arm: arm, &armEnv)
            let rc: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: armBlk, depth: depth +% 1, &armEnv, &tmp)
            if rc == 2 { return 2 }
            if rc == 1 { hasR = SpecEval.mergeRet(&out, hasIn: hasR, tmp)
                got = 1 }
            if !(rc == 1 && SpecVerifier.blockAlwaysReturns(ast, extra, blk: armBlk)) {
                if !hasJoined { SpecEval.copyEnv(armEnv, &joinedEnv)
                    hasJoined = true } else { var prevJ = Span<u64>(stack: 516)
                    SpecEval.copyEnv(joinedEnv, &prevJ)
                    SpecEval.joinEnvs(&joinedEnv, prevJ, armEnv) }
            }
        }
        if hasJoined { var prevE = Span<u64>(stack: 516)
            SpecEval.copyEnv(env, &prevE)
            SpecEval.joinEnvs(&env, prevE, joinedEnv) }
        got
    }
    private static fun evalInlineCalleeReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, callNode: u32, _ callerEnv: Span<u64>, depth: u32, out: inout Span<u64>) -> bool {
        if depth > 6 { return false }
        var cEnv = Span<u64>(stack: 516)
        let fnBody: u32 = SpecSafety.prepareInlineCalleeEnv(src, tokens, ast, extra, moduleRoot: moduleRoot, callNode: callNode, callerEnv, &cEnv)
        fnBody != 0 && SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: fnBody, depth: depth +% 1, &cEnv, &out) == 1
    }
    private static fun isTernaryApprox(_ ast: Span<u32>, condN: u32, tLive: bool, eLive: bool, hasIn: bool, narrowed: bool) -> bool { hasIn || (tLive && eLive && AstArena.nodeKind(ast, condN) == AstKind.binary && !narrowed) }
    private static fun evalReturnTernary(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, exprN: u32, _ env: Span<u64>, out: inout Span<u64>, hasIn: bool) -> u32 {
        let pair = AstArena.nodeB(ast, exprN) as usize
        guard pair +% 1 < extra.count else { return 2 }
        let condN: u32 = AstArena.nodeA(ast, exprN)
        var envT = Span<u64>(stack: 516)
        var envE = Span<u64>(stack: 516)
        SpecEval.copyEnv(env, &envT)
        SpecEval.copyEnv(env, &envE)
        SpecEval.applyRequires(src, tokens, ast, exprN: condN, depth: 0, &envT)
        let narrowed: bool = SpecSafetyExt.applyNegatedCond(src, tokens, ast, condN: condN, &envE)
        let tLive: bool = !SpecEval.hasEmptyInterval(envT)
        let eLive: bool = !SpecEval.hasEmptyInterval(envE)
        if tLive && SpecVerifier.evalReturnExpr(src, tokens, ast, extra, exprN: extra[pair], &envT, &out, hasIn: hasIn) == 2 { return 2 }
        if eLive && SpecVerifier.evalReturnExpr(src, tokens, ast, extra, exprN: extra[pair +% 1], &envE, &out, hasIn: hasIn || tLive) == 2 { return 2 }
        if SpecVerifier.isTernaryApprox(ast, condN: condN, tLive: tLive, eLive: eLive, hasIn: hasIn, narrowed: narrowed) { out[2] |= 4 }
        (tLive || eLive) ? 1 : 0
    }
    private static fun evalReturnExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, exprN: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool) -> u32 {
        if AstArena.nodeKind(ast, exprN) == AstKind.ternary { return SpecVerifier.evalReturnTernary(src, tokens, ast, extra, exprN: exprN, env, &out, hasIn: hasIn) }
        if AstArena.nodeKind(ast, exprN) == AstKind.ident { env[1] = SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, exprN)) as u64 }
        var tmp = Span<u64>(stack: 4)
        let ok: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: exprN, depth: 0, &tmp) || SpecVerifier.evalInlineCalleeReturn(src, tokens, ast, extra, moduleRoot: env[3] as u32, callNode: exprN, env, depth: 0, &tmp)
        if !ok { return 2 }
        let _m: bool = SpecEval.mergeRet(&out, hasIn: hasIn, tmp)
        1
    }
    private static fun evalExprStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, exprN: u32, isLast: bool, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool) -> u32 {
        if SpecEval.exprContainsAwait(src, tokens, ast, extra, node: exprN, depth: 0) { SpecEval.havocSelfFields(&env)
            if !isLast { return 0 } }
        if !isLast { return AstArena.nodeKind(ast, exprN) == AstKind.call ? 0 : 2 }
        SpecVerifier.evalReturnExpr(src, tokens, ast, extra, exprN: exprN, &env, &out, hasIn: hasIn)
    }
    /// Soundly evaluates one statement; returns `0` = no return, `1` = merged return into `out`, `2` = unmodeled control flow (sound bailout).
    private static fun evalStmtReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, isLast: bool, depth: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool) -> u32 {
        switch AstArena.nodeKind(ast, st) {
            case 11, 12 { SpecVerifier.evalLetStmt(src, tokens, ast, extra, st: st, &env) }
            case 13 { SpecVerifier.evalAssignStmt(src, tokens, ast, extra, st: st, &env) }
            case 14 { depth < 16 ? SpecVerifier.evalIfStmtReturn(src, tokens, ast, extra, st: st, depth: depth, &env, &out, hasIn: hasIn) : 2 }
            case 15 { depth < 16 ? SpecVerifier.evalSwitchStmtReturn(src, tokens, ast, extra, st: st, depth: depth, &env, &out, hasIn: hasIn) : 2 }
            case 17 { depth < 12 ? SpecVerifier.evalForRangeStmt(src, tokens, ast, extra, st: st, depth: depth, &env, &out, hasIn: hasIn) : 2 }
            case 18 { SpecVerifier.evalWhileStmt(src, tokens, ast, extra, st: st, &env) }
            case 19 { let rv: u32 = AstArena.nodeA(ast, st)
                if SpecEval.exprContainsAwait(src, tokens, ast, extra, node: rv, depth: 0) { SpecEval.havocSelfFields(&env) }
                SpecVerifier.evalReturnExpr(src, tokens, ast, extra, exprN: rv, &env, &out, hasIn: hasIn) }
            case 22 { SpecVerifier.evalExprStmt(src, tokens, ast, extra, exprN: AstArena.nodeA(ast, st), isLast: isLast, &env, &out, hasIn: hasIn) }
            default { 2 }
        }
    }
    private static fun evalBodyReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, depth: u32, env: inout Span<u64>, out: inout Span<u64>) -> u32 {
        if blk == 0 { return 0 }
        let savedN: u64 = env[0]
        let off = AstArena.nodeA(ast, blk) as usize
        let n = AstArena.nodeB(ast, blk) as usize
        var hasRet = false
        for k in 0..3 { out[k] = 0 }
        for i in 0..n {
            if off +% i >= extra.count { break }
            let rc: u32 = SpecVerifier.evalStmtReturn(src, tokens, ast, extra, st: extra[off +% i], isLast: i +% 1 == n, depth: depth, &env, &out, hasIn: hasRet)
            if rc == 2 { env[0] = savedN
                return 2 }
            if rc == 1 || rc == 3 { hasRet = true }
            if rc == 3 { break }
        }
        env[0] = savedN
        hasRet ? 1 : 0
    }
    private static fun isResultIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool { AstArena.nodeKind(ast, node) == AstKind.ident && SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, node)) == 0x0A37_7624 }
    private static fun isStrictSpecs(_ rep: Span<u32>) -> bool { rep.count >= 11 && (rep[10] & 0x0010_0000) != 0 }
    private static fun decideUnprovedBound(op: u32, _ lv: Span<u64>, c: i64, strict: bool) -> u32 {
        if strict || (lv[2] & 4) == 0 { return 1 }
        let negOp: u32 = SpecEval.negateCmpOp(op)
        (negOp != 0 && RupIntervalCert.certifyBound(op: negOp, xLo: lv[0] as i64, xHi: lv[1] as i64, c: c)) ? 1 : 0
    }
    private static fun checkRelationalEnsures(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, op: u32, lhsN: u32, rhsN: u32, rep: inout Span<u32>) -> u32 {
        let strict: bool = SpecVerifier.isStrictSpecs(rep)
        let affRc: u32 = SpecRelDiff.checkAffineRelational(src, tokens, ast, env, op: op, lhsN: lhsN, rhsN: rhsN, strict: strict, &rep)
        if affRc != 0 { return affRc == 1 ? 0 : 1 }
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: lhsN, depth: 0, &lv) || !SpecEval.evalInterval(src, tokens, ast, extra, env, node: rhsN, depth: 0, &rv) || (lv[2] & 3) != 0 || (rv[2] & 3) != 0 { return strict ? 1 : 0 }
        if SpecSafetyExt.isRelationalLiar(src, tokens, ast, env, op: op, lhsN: lhsN, rhsN: rhsN, lv, rv) { return 1 }
        SpecRelDiff.certifyRelInterval(op: op, lLo: lv[0] as i64, lHi: lv[1] as i64, rLo: rv[0] as i64, rHi: rv[1] as i64, strict: strict, &rep)
    }
    private static fun checkUnboundedResultBound(effOp: u32, isRes: bool, _ lv: Span<u64>, c: i64, strict: bool, rep: inout Span<u32>) -> u32 {
        if SpecMathAlg.isOneSidedProven(op: effOp, lv, c: c) { if rep.count >= 4 { rep[3] +%= 1 }
            return 0 }
        if strict || (effOp == 48 && isRes && ((lv[2] & 4) == 0 || (lv[2] & 0x4_0000) == 0)) { return 1 }
        ((lv[2] & 4) == 0 && isRes) ? SpecEnv.checkUnboundedRefutation(op: effOp, ub: lv[2], c: c) : 0
    }
    private static fun checkOneBoundEnsures(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, op: u32, lhsN: u32, rhsN: u32, rep: inout Span<u32>) -> u32 {
        let strict: bool = SpecVerifier.isStrictSpecs(rep)
        var norm = Span<u32>(stack: 4)
        if !SpecEval.normalizeConstBound(ast, op: op, lhsN: lhsN, rhsN: rhsN, &norm) { return SpecVerifier.checkRelationalEnsures(src, tokens, ast, extra, env, op: op, lhsN: lhsN, rhsN: rhsN, &rep) }
        let effLhs: u32 = norm[0]
        let effOp: u32 = norm[2]
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        let lOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: effLhs, depth: 0, &lv)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: norm[1], depth: 0, &rv) || (rv[2] & 3) != 0 { return strict ? 1 : 0 }
        let isRes: bool = SpecVerifier.isResultIdent(src, tokens, ast, node: effLhs)
        if !lOk { return strict ? 1 : 0 }
        if (lv[2] & 0x2_0000) != 0 { return 1 }
        if (lv[2] & 3) != 0 { return SpecVerifier.checkUnboundedResultBound(effOp: effOp, isRes: isRes, lv, c: rv[0] as i64, strict: strict, &rep) }
        if RupIntervalCert.certifyBound(op: effOp, xLo: lv[0] as i64, xHi: lv[1] as i64, c: rv[0] as i64) { if rep.count >= 4 { rep[3] +%= 1 }
            return 0 }
        SpecVerifier.decideUnprovedBound(op: effOp, lv, c: rv[0] as i64, strict: strict)
    }
    private static fun evalBranchEnsures(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ preEnv: Span<u64>, bodyNode: u32, concN: u32, depth: u32, rep: inout Span<u32>) -> u32 {
        guard !SpecEval.hasEmptyInterval(preEnv) else { return 0 }
        var envB = Span<u64>(stack: 516)
        SpecEval.copyEnv(preEnv, &envB)
        var retB = Span<u64>(stack: 4)
        if SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: bodyNode, depth: 0, &envB, &retB) == 1 { SpecEval.bindVar(&envB, k: 0x0A37_7624, lo: retB[0] as i64, hi: retB[1] as i64, ub: ((retB[2] as u32) | 0x4_0000)) }
        SpecRelDiff.bindReturnAffine(src, tokens, ast, extra, preEnv, bodyNode: bodyNode, &envB)
        SpecEval.snapshotOldVars(preEnv, &envB)
        let nestedPre: bool = AstArena.nodeKind(ast, concN) == AstKind.ternary || (AstArena.nodeKind(ast, concN) == AstKind.binary && AstArena.nodeAux(ast, concN) == 74)
        SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, nestedPre ? preEnv : envB, bodyNode: bodyNode, exprN: concN, depth: depth +% 1, &rep)
    }
    private static fun checkImplicationEnsures(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ baseEnv: Span<u64>, bodyNode: u32, hypN: u32, concN: u32, depth: u32, rep: inout Span<u32>) -> u32 {
        if depth < 8 && AstArena.nodeKind(ast, hypN) == AstKind.binary && AstArena.nodeAux(ast, hypN) == 68 { return SpecVerifier.checkImplicationEnsures(src, tokens, ast, extra, baseEnv, bodyNode: bodyNode, hypN: AstArena.nodeA(ast, hypN), concN: concN, depth: depth +% 1, &rep) +% SpecVerifier.checkImplicationEnsures(src, tokens, ast, extra, baseEnv, bodyNode: bodyNode, hypN: AstArena.nodeB(ast, hypN), concN: concN, depth: depth +% 1, &rep) }
        var preImp = Span<u64>(stack: 516)
        SpecEval.copyEnv(baseEnv, &preImp)
        SpecEval.applyRequires(src, tokens, ast, exprN: hypN, depth: 0, &preImp)
        SpecVerifier.evalBranchEnsures(src, tokens, ast, extra, preImp, bodyNode: bodyNode, concN: concN, depth: depth, &rep)
    }
    private static fun checkTernaryEnsures(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ baseEnv: Span<u64>, bodyNode: u32, exprN: u32, depth: u32, rep: inout Span<u32>) -> u32 {
        let pair = AstArena.nodeB(ast, exprN) as usize
        if bodyNode == 0 || pair +% 1 >= extra.count { return 0 }
        let condN: u32 = AstArena.nodeA(ast, exprN)
        let tErr: u32 = SpecVerifier.checkImplicationEnsures(src, tokens, ast, extra, baseEnv, bodyNode: bodyNode, hypN: condN, concN: extra[pair], depth: depth, &rep)
        var preE = Span<u64>(stack: 516)
        SpecEval.copyEnv(baseEnv, &preE)
        let _n: bool = SpecSafetyExt.applyNegatedCond(src, tokens, ast, condN: condN, &preE)
        tErr +% SpecVerifier.evalBranchEnsures(src, tokens, ast, extra, preE, bodyNode: bodyNode, concN: extra[pair +% 1], depth: depth, &rep)
    }
    private static fun checkNegatedEnsures(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, exprN: u32, rep: inout Span<u32>) -> u32 {
        let sub: u32 = AstArena.nodeA(ast, exprN)
        let negOp: u32 = AstArena.nodeKind(ast, sub) == AstKind.binary ? SpecEval.negateCmpOp(AstArena.nodeAux(ast, sub)) : 0
        negOp != 0 ? SpecVerifier.checkOneBoundEnsures(src, tokens, ast, extra, env, op: negOp, lhsN: AstArena.nodeA(ast, sub), rhsN: AstArena.nodeB(ast, sub), &rep) : 0
    }
    private static fun checkBinaryEnsures(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, bodyNode: u32, exprN: u32, depth: u32, rep: inout Span<u32>) -> u32 {
        let op: u32 = AstArena.nodeAux(ast, exprN)
        if op == 66 { return SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, env, bodyNode: bodyNode, exprN: AstArena.nodeA(ast, exprN), depth: depth +% 1, &rep) +% SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, env, bodyNode: bodyNode, exprN: AstArena.nodeB(ast, exprN), depth: depth +% 1, &rep) }
        if op == 68 { return SpecRelDiff.checkDisjunctionEnsures(src, tokens, ast, extra, env, a: AstArena.nodeA(ast, exprN), b: AstArena.nodeB(ast, exprN), depth: depth +% 1, strict: SpecVerifier.isStrictSpecs(rep), &rep) }
        if op == 74 && bodyNode != 0 { return SpecVerifier.checkImplicationEnsures(src, tokens, ast, extra, env, bodyNode: bodyNode, hypN: AstArena.nodeA(ast, exprN), concN: AstArena.nodeB(ast, exprN), depth: depth, &rep) }
        SpecVerifier.checkOneBoundEnsures(src, tokens, ast, extra, env, op: op, lhsN: AstArena.nodeA(ast, exprN), rhsN: AstArena.nodeB(ast, exprN), &rep)
    }
    private static fun checkEnsuresExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, bodyNode: u32, exprN: u32, depth: u32, rep: inout Span<u32>) -> u32 {
        guard exprN != 0 && depth <= 32 else { return 0 }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral { return AstArena.nodeAux(ast, exprN) == 0 ? 1 : 0 }
        if k == AstKind.ternary { return SpecVerifier.checkTernaryEnsures(src, tokens, ast, extra, env, bodyNode: bodyNode, exprN: exprN, depth: depth, &rep) }
        if k == AstKind.unary && AstArena.nodeAux(ast, exprN) == 71 { return SpecVerifier.checkNegatedEnsures(src, tokens, ast, extra, env, exprN: exprN, &rep) }
        k == AstKind.binary ? SpecVerifier.checkBinaryEnsures(src, tokens, ast, extra, env, bodyNode: bodyNode, exprN: exprN, depth: depth, &rep) : (SpecVerifier.isStrictSpecs(rep) ? 1 : 0)
    }
    private static fun checkSpecEnsuresList(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ baseEnv: Span<u64>, _ env: Span<u64>, bodyNode: u32, specNode: u32, rep: inout Span<u32>) -> u32 {
        var errs: u32 = 0
        let cOff = AstArena.nodeA(ast, specNode) as usize
        for i in 0..(AstArena.nodeB(ast, specNode) as usize) {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 1 { let ex: u32 = AstArena.nodeA(ast, extra[cOff +% i])
                let useBase: bool = AstArena.nodeKind(ast, ex) == AstKind.ternary || (AstArena.nodeKind(ast, ex) == AstKind.binary && AstArena.nodeAux(ast, ex) == 74)
                errs +%= SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, useBase ? baseEnv : env, bodyNode: bodyNode, exprN: ex, depth: 0, &rep) }
        }
        errs
    }
    private static fun checkBodySafetyFast(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, safetyRoot: u32, bodyNode: u32, _ env: Span<u64>, specNode: u32) -> u32 {
        let fl: u32 = SpecSafetyExt.scanBodySafetyFlags(src, tokens, bodyTok: AstArena.nodeToken(ast, bodyNode))
        var errs: u32 = 0
        if (fl & 1) != 0 { var spanCaps = Span<u64>(stack: 516)
            spanCaps[0] = 0
            errs +%= SpecSafety.checkStaticSpanOob(src, tokens, ast, extra, blk: bodyNode, &spanCaps, depth: 0) }
        if (fl & 2) != 0 { errs +%= SpecSafetyExt.checkBlockSlicesAndAliases(src, tokens, ast, extra, bodyNode: bodyNode) }
        if safetyRoot != 0 { errs +%= SpecSafety.checkCallSiteRequiresEnv(src, tokens, ast, extra, moduleRoot: safetyRoot, env, node: bodyNode, depth: 0) }
        errs +% SpecSafety.checkMultiStmtBodySafety(src, tokens, ast, extra, bodyNode: bodyNode, env, specNode: specNode)
    }
    private static fun isReqClauseFalse(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, ex: u32, depth: u32) -> bool {
        if ex == 0 || depth > 16 { return false }
        let k: u32 = AstArena.nodeKind(ast, ex)
        if k == AstKind.boolLiteral { return AstArena.nodeAux(ast, ex) == 0 }
        if k == AstKind.binary && AstArena.nodeAux(ast, ex) == 66 { return SpecVerifier.isReqClauseFalse(src, tokens, ast, extra, env, ex: AstArena.nodeA(ast, ex), depth: depth +% 1) || SpecVerifier.isReqClauseFalse(src, tokens, ast, extra, env, ex: AstArena.nodeB(ast, ex), depth: depth +% 1) }
        k == AstKind.binary && SpecSafetyExt.evalConstBoolPred(src, tokens, ast, extra, env, node: ex, depth: 0) != 0
    }
    /// Returns `true` iff `specNode`'s `requires` clauses are contradictory / unsatisfiable on `baseEnv` (`VRF-T07`).
    pub static fun isSpecVacuous(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ baseEnv: Span<u64>, specNode: u32) -> bool {
        if SpecEval.hasEmptyInterval(baseEnv) { return true }
        if specNode == 0 { return false }
        let cOff = AstArena.nodeA(ast, specNode) as usize
        for i in 0..(AstArena.nodeB(ast, specNode) as usize) { if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 && SpecVerifier.isReqClauseFalse(src, tokens, ast, extra, baseEnv, ex: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0) { return true } }
        false
    }
    /// Directly checks whether `functionNode` has contradictory / vacuous `requires` preconditions (`VRF-T07`).
    pub static fun checkVacuousRequires(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32) -> bool {
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        if (AstArena.nodeAux(ast, functionNode) & 512) == 0 || metaOff +% 3 >= extra.count || extra[metaOff +% 3] == 0 { return false }
        var baseEnv = Span<u64>(stack: 516)
        baseEnv[0] = 0
        SpecSafety.seedParamsAndRequires(src, tokens, ast, extra, metaOff: metaOff, specNode: extra[metaOff +% 3], &baseEnv)
        SpecVerifier.isSpecVacuous(src, tokens, ast, extra, baseEnv, specNode: extra[metaOff +% 3])
    }
    private static fun recordVacuousSpec(_ ast: Span<u32>, functionNode: u32, rep: inout Span<u32>) -> u32 {
        if rep.count >= 12 { rep[11] |= 0x0001_0000 }
        if rep.count >= 10 && rep[9] == 0 { rep[8] = AstArena.nodeToken(ast, functionNode)
            rep[9] = 201 }
        1
    }
    private static fun verifyFnSpecCore(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, safetyRoot: u32, fileHasInv: bool, functionNode: u32, rep: inout Span<u32>) -> u32 {
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, functionNode)
        guard metaOff +% 2 < extra.count && bodyNode != 0 else { return 0 }
        let specNode: u32 = ((AstArena.nodeAux(ast, functionNode) & 512) != 0 && metaOff +% 3 < extra.count) ? extra[metaOff +% 3] : 0
        var baseEnv = Span<u64>(stack: 516)
        baseEnv[0] = 0
        baseEnv[3] = moduleRoot as u64
        SpecSafety.seedParamsAndRequires(src, tokens, ast, extra, metaOff: metaOff, specNode: specNode, &baseEnv)
        if specNode != 0 && SpecVerifier.isSpecVacuous(src, tokens, ast, extra, baseEnv, specNode: specNode) { return SpecVerifier.recordVacuousSpec(ast, functionNode: functionNode, &rep) }
        if specNode == 0 && !fileHasInv { return SpecVerifier.checkBodySafetyFast(src, tokens, ast, extra, safetyRoot: safetyRoot, bodyNode: bodyNode, baseEnv, specNode: 0) }
        var env = Span<u64>(stack: 516)
        SpecEval.copyEnv(baseEnv, &env)
        var retInt = Span<u64>(stack: 4)
        let evalRc: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: bodyNode, depth: 0, &env, &retInt)
        let errs: u32 = (env[2] != 0 ? 1 : 0) +% SpecVerifier.checkBodySafetyFast(src, tokens, ast, extra, safetyRoot: safetyRoot, bodyNode: bodyNode, baseEnv, specNode: specNode)
        if specNode == 0 { return errs }
        if evalRc == 1 { SpecEval.bindVar(&env, k: 0x0A37_7624, lo: retInt[0] as i64, hi: retInt[1] as i64, ub: retInt[2] as u32) }
        SpecRelDiff.bindReturnAffine(src, tokens, ast, extra, baseEnv, bodyNode: bodyNode, &env)
        SpecEval.snapshotOldVars(baseEnv, &env)
        errs +% SpecVerifier.checkSpecEnsuresList(src, tokens, ast, extra, baseEnv, env, bodyNode: bodyNode, specNode: specNode, &rep)
    }
    /// Bit in `rep[10]` enabling `--strict-specs` (fail-closed on any unproved overlapping or unmodeled `ensures`).
    pub static fun strictFlagBit() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x0010_0000 } { 0x0010_0000 }
    /// Verifies `moduleRoot` with `--strict-specs` enabled (every `ensures` must be formally proved, never skipped).
    pub static fun verifyModuleStrict(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, rep: inout Span<u32>) -> u32 {
        if rep.count >= 11 { rep[10] |= SpecVerifier.strictFlagBit() }
        SpecVerifier.verifyModuleSpecs(src, tokens, ast, extra, moduleRoot: moduleRoot, &rep)
    }
    pub static fun verifyFunctionSpecWithRoot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, functionNode: u32, rep: inout Span<u32>) -> u32 { SpecVerifier.verifyFnSpecCore(src, tokens, ast, extra, moduleRoot: moduleRoot, safetyRoot: moduleRoot, fileHasInv: true, functionNode: functionNode, &rep) }
    pub static fun verifyFunctionSpec(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, rep: inout Span<u32>) -> u32 { SpecVerifier.verifyFunctionSpecWithRoot(src, tokens, ast, extra, moduleRoot: 0, functionNode: functionNode, &rep) }
    private static fun hasAnySpec(_ ast: Span<u32>, _ extra: Span<u32>, dOff: usize, dCnt: usize) -> bool {
        for i in 0..dCnt { if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration && (AstArena.nodeAux(ast, d) & 512) != 0 { return true }
            if dk == AstKind.structDeclaration { let mOff = AstArena.nodeA(ast, d) as usize
                for j in 0..(AstArena.nodeB(ast, d) as usize) { if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration && (AstArena.nodeAux(ast, extra[mOff +% j]) & 512) != 0 { return true } } } }
        false
    }
    /// Walks all top-level and struct-scoped functions in `moduleRoot` and verifies their `spec` contracts and acyclic `lemma` DAG.
    pub static fun verifyModuleSpecs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, rep: inout Span<u32>) -> u32 {
        let modFlags: u32 = rep.count >= 12 ? rep[11] : 0xFFFF_FFFF
        var specErrs: u32 = (modFlags & 0x0200) != 0 ? LemmaDag.checkModuleAcyclic(src, tokens, ast, extra, moduleRoot: moduleRoot) : 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        let safetyRoot: u32 = SpecVerifier.hasAnySpec(ast, extra, dOff: dOff, dCnt: dCnt) ? moduleRoot : 0
        let fileHasInv: bool = (modFlags & 0x0008) != 0
        for i in 0..dCnt { if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration { specErrs +%= SpecVerifier.verifyFnSpecCore(src, tokens, ast, extra, moduleRoot: moduleRoot, safetyRoot: safetyRoot, fileHasInv: fileHasInv, functionNode: d, &rep) }
            else if dk == AstKind.structDeclaration { let mOff = AstArena.nodeA(ast, d) as usize
                for j in 0..(AstArena.nodeB(ast, d) as usize) { if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration { specErrs +%= SpecVerifier.verifyFnSpecCore(src, tokens, ast, extra, moduleRoot: moduleRoot, safetyRoot: safetyRoot, fileHasInv: fileHasInv, functionNode: extra[mOff +% j], &rep) } } } }
        specErrs
    }
}
