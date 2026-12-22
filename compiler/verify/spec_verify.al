/// Pure-`al` Sound Spec-Clause Formal Verifier (`FormalSAT` Slice 4b + RUP implication proofs).
/// Packed `env: Span<u64>` (132 words): `env[0]` = count (`0..31`), slot `i` at `4+i*4`: `[keyHash, lo, hi, ub]`.
proven mod compiler.verify.spec_verify

use compiler.ast.arena
use compiler.emit.llvm_obj
use compiler.lexer.token
use compiler.verify.rup_interval
use compiler.verify.spec_verify_eval

/// Sound interval + real bit-blasted RUP-certified `spec { requires / ensures }` verifier.
pub struct SpecVerifier {
    private static fun mergeRet(out: inout Span<u64>, hasIn: bool, _ tmp: Span<u64>) -> bool {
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
        if (tmp[0] as i64) < (out[0] as i64) { out[0] = tmp[0] }
        if (tmp[1] as i64) > (out[1] as i64) { out[1] = tmp[1] }
        out[2] |= tmp[2] & 4
        true
    }

    private static fun evalLetStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>) -> u32 {
        var tmp = Span<u64>(stack: 4)
        let ok: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, st), depth: 0, &tmp)
        let pushed: bool = SpecEval.pushVar(&env, k: SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, st)), lo: ok ? (tmp[0] as i64) : 0, hi: ok ? (tmp[1] as i64) : 0, ub: ok ? (tmp[2] as u32) : 7)
        pushed ? 0 : 2
    }

    private static fun compoundBinOp(_ aop: u32) -> u32 {
        switch aop {
            case 79 { 52 }
            case 80 { 53 }
            case 81 { 54 }
            case 92 { 57 }
            case 93 { 58 }
            case 94 { 59 }
            default { 0 }
        }
    }

    private static fun evalCompoundAssign(env: inout Span<u64>, k: u32, binOp: u32, rOk: bool, _ rhsV: Span<u64>) {
        let curB: usize = SpecEval.findVar(env, k: k)
        if binOp == 0 || !rOk || curB == 0xFFFF_FFFF || (env[curB +% 3] & 3) != 0 || (rhsV[2] & 3) != 0 {
            SpecEval.bindVar(&env, k: k, lo: 0, hi: 0, ub: 7)
            return
        }
        var resV = Span<u64>(stack: 4)
        let cOk: bool = (binOp == 54 || binOp == 59)
        ? SpecEval.combineMul(isWrap: binOp == 59, aLo: env[curB +% 1] as i64, aHi: env[curB +% 2] as i64, bLo: rhsV[0] as i64, bHi: rhsV[1] as i64, &resV)
        : SpecEval.combineAddSub(op: binOp, aLo: env[curB +% 1] as i64, aHi: env[curB +% 2] as i64, bLo: rhsV[0] as i64, bHi: rhsV[1] as i64, &resV)
        if cOk { SpecEval.bindVar(&env, k: k, lo: resV[0] as i64, hi: resV[1] as i64, ub: ((env[curB +% 3] | rhsV[2]) & 4) as u32) }
        else { SpecEval.bindVar(&env, k: k, lo: 0, hi: 0, ub: 7) }
    }

    private static fun evalAssignStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>) -> u32 {
        let lhs: u32 = AstArena.nodeA(ast, st)
        guard AstArena.nodeKind(ast, lhs) == AstKind.ident() else { return 2 }
        var rhsV = Span<u64>(stack: 4)
        let k: u32 = SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, lhs))
        let aop: u32 = AstArena.nodeAux(ast, st)
        let rOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, st), depth: 0, &rhsV)
        if aop == 47 {
            SpecEval.bindVar(&env, k: k, lo: rOk ? (rhsV[0] as i64) : 0, hi: rOk ? (rhsV[1] as i64) : 0, ub: rOk ? (rhsV[2] as u32) : 7)
            return 0
        }
        SpecVerifier.evalCompoundAssign(&env, k: k, binOp: SpecVerifier.compoundBinOp(aop), rOk: rOk, rhsV)
        0
    }

    private static fun copyEnv(_ srcEnv: Span<u64>, dstEnv: inout Span<u64>) {
        let n: usize = srcEnv.count < dstEnv.count ? srcEnv.count : dstEnv.count
        for i in 0..n {
            dstEnv[i] = srcEnv[i]
        }
    }

    private static fun joinSlot(env: inout Span<u64>, b: usize, _ altEnv: Span<u64>, k: u32) {
        let ab: usize = SpecEval.findVar(altEnv, k: k)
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

    private static fun joinEnvs(env: inout Span<u64>, _ envT: Span<u64>, _ envE: Span<u64>) {
        SpecVerifier.copyEnv(envT, &env)
        let n = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count {
                SpecVerifier.joinSlot(&env, b: b, envE, k: env[b] as u32)
            }
        }
    }

    private static fun evalIfStmtReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st: u32, depth: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool
    ) -> u32 {
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count {
            return 2
        }
        var envT = Span<u64>(stack: 132)
        var envE = Span<u64>(stack: 132)
        SpecVerifier.copyEnv(env, &envT)
        SpecVerifier.copyEnv(env, &envE)
        var tmp = Span<u64>(stack: 4)
        var hasR: bool = hasIn
        var got: u32 = 0
        let rcT: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: extra[pair], depth: depth +% 1, &envT, &tmp)
        if rcT == 2 {
            return 2
        }
        if rcT == 1 {
            hasR = SpecVerifier.mergeRet(&out, hasIn: hasR, tmp)
            got = 1
        }
        if extra[pair +% 1] != 0 {
            let rcE: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: extra[pair +% 1], depth: depth +% 1, &envE, &tmp)
            if rcE == 2 {
                return 2
            }
            if rcE == 1 {
                let _m: bool = SpecVerifier.mergeRet(&out, hasIn: hasR, tmp)
                got = 1
            }
        }
        SpecVerifier.joinEnvs(&env, envT, envE)
        got
    }

    private static fun extractSmallRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, st: u32, out: inout Span<u64>
    ) -> bool {
        let pair = AstArena.nodeA(ast, st) as usize
        if pair +% 1 >= extra.count {
            return false
        }
        var loV = Span<u64>(stack: 4)
        var hiV = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair], depth: 0, &loV) {
            return false
        }
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair +% 1], depth: 0, &hiV) {
            return false
        }
        if loV[2] != 0 || hiV[2] != 0 || loV[0] != loV[1] || hiV[0] != hiV[1] {
            return false
        }
        let loI = loV[0] as i64
        let hiI: i64 = (hiV[0] as i64) +% (AstArena.nodeAux(ast, st) == 1 ? 1 : 0)
        if hiI < loI || (hiI -% loI) > 16 {
            return false
        }
        out[0] = loI as u64
        out[1] = (hiI -% loI) as u64
        true
    }

    private static fun evalForRangeStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st: u32, depth: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool
    ) -> u32 {
        var rInfo = Span<u64>(stack: 2)
        if !SpecVerifier.extractSmallRange(src, tokens, ast, extra, env, st: st, &rInfo) {
            return 2
        }
        let loI = rInfo[0] as i64
        let trips = rInfo[1] as usize
        let varK: u32 = SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, st))
        var hasR: bool = hasIn
        var got: u32 = 0
        var tmp = Span<u64>(stack: 4)
        for t in 0..trips {
            let curV: i64 = loI +% (t as i64)
            SpecEval.bindVar(&env, k: varK, lo: curV, hi: curV, ub: 0)
            let rc: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: AstArena.nodeB(ast, st), depth: depth +% 1, &env, &tmp)
            if rc == 2 {
                return 2
            }
            if rc == 1 {
                hasR = SpecVerifier.mergeRet(&out, hasIn: hasR, tmp)
                got = 1
            }
        }
        got
    }

    /// Soundly evaluates one statement; returns `0` = no return, `1` = merged return into `out`, `2` = unmodeled control flow (sound bailout!).
    private static fun evalStmtReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st: u32, isLast: bool, depth: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool
    ) -> u32 {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.letStatement() || sk == AstKind.variableStatement() {
            return SpecVerifier.evalLetStmt(src, tokens, ast, extra, st: st, &env)
        }
        if sk == AstKind.assignStatement() {
            return SpecVerifier.evalAssignStmt(src, tokens, ast, extra, st: st, &env)
        }
        if sk == AstKind.ifStatement() && depth < 6 {
            return SpecVerifier.evalIfStmtReturn(src, tokens, ast, extra, st: st, depth: depth, &env, &out, hasIn: hasIn)
        }
        if sk == AstKind.forRange() && depth < 4 {
            return SpecVerifier.evalForRangeStmt(src, tokens, ast, extra, st: st, depth: depth, &env, &out, hasIn: hasIn)
        }
        if sk == AstKind.returnStatement() || (sk == AstKind.expressionStatement() && isLast) {
            var tmp = Span<u64>(stack: 4)
            if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, st), depth: 0, &tmp) {
                return 2
            }
            let _m: bool = SpecVerifier.mergeRet(&out, hasIn: hasIn, tmp)
            return 1
        }
        2
    }

    private static fun evalBodyReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, depth: u32, env: inout Span<u64>, out: inout Span<u64>
    ) -> u32 {
        if blk == 0 {
            return 0
        }
        let savedN: u64 = env[0]
        let off = AstArena.nodeA(ast, blk) as usize
        let n = AstArena.nodeB(ast, blk) as usize
        var hasRet = false
        out[0] = 0
        out[1] = 0
        out[2] = 0
        for i in 0..n {
            if off +% i >= extra.count {
                break
            }
            let rc: u32 = SpecVerifier.evalStmtReturn(src, tokens, ast, extra, st: extra[off +% i], isLast: i +% 1 == n, depth: depth, &env, &out, hasIn: hasRet)
            if rc == 2 {
                env[0] = savedN
                return 2
            }
            if rc == 1 {
                hasRet = true
            }
        }
        env[0] = savedN
        hasRet ? 1 : 0
    }

    private static fun isConstNode(_ ast: Span<u32>, node: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 0 {
            return true
        }
        k == AstKind.unary() && AstArena.nodeAux(ast, node) == 53 && AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) == AstKind.intLiteral() && AstArena.nodeAux(ast, AstArena.nodeA(ast, node)) == 0
    }

    private static fun negateCmpOp(_ op: u32) -> u32 {
        switch op {
            case 45 { 51 } // !(a < b)  <=> a >= b
            case 50 { 46 } // !(a <= b) <=> a > b
            case 46 { 50 } // !(a > b)  <=> a <= b
            case 51 { 45 } // !(a >= b) <=> a < b
            case 48 { 49 } // !(a == b) <=> a != b
            case 49 { 48 } // !(a != b) <=> a == b
            default { 0 }
        }
    }

    private static fun isResultIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool {
        AstArena.nodeKind(ast, node) == AstKind.ident() && SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, node)) == 0x0A37_7624
    }

    private static fun checkUnboundedRefutation(op: u32, ub: u64) -> u32 {
        // If LHS is genuinely unbounded above (`ub & 2`), `< c`, `<= c`, `== c`, `!= c` are provably violated!
        if (ub & 2) != 0 && (op == 45 || op == 50 || op == 48 || op == 49) {
            return 1
        }
        // If LHS is genuinely unbounded below (`ub & 1`), `> c`, `>= c`, `== c`, `!= c` are provably violated!
        if (ub & 1) != 0 && (op == 46 || op == 51 || op == 48 || op == 49) {
            return 1
        }
        0
    }

    private static fun decideUnprovedBound(op: u32, _ lv: Span<u64>, c: i64) -> u32 {
        if (lv[2] & 4) == 0 {
            return 1
        }
        let negOp: u32 = SpecVerifier.negateCmpOp(op)
        if negOp != 0 && RupIntervalCert.certifyBound(op: negOp, xLo: lv[0] as i64, xHi: lv[1] as i64, c: c) {
            return 1
        }
        0
    }

    private static fun normalizeConstBound(_ ast: Span<u32>, op: u32, lhsN: u32, rhsN: u32, norm: inout Span<u32>) -> bool {
        if SpecVerifier.isConstNode(ast, node: rhsN) {
            norm[0] = lhsN
            norm[1] = rhsN
            norm[2] = op
            return true
        }
        if SpecVerifier.isConstNode(ast, node: lhsN) {
            norm[0] = rhsN
            norm[1] = lhsN
            norm[2] = SpecEval.flipCmpOp(op)
            return true
        }
        false
    }

    private static fun checkOneBoundEnsures(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>,
        op: u32, lhsN: u32, rhsN: u32, rep: inout Span<u32>
    ) -> u32 {
        var norm = Span<u32>(stack: 4)
        if !SpecVerifier.normalizeConstBound(ast, op: op, lhsN: lhsN, rhsN: rhsN, &norm) {
            return 0
        }
        let effLhs: u32 = norm[0]
        let effRhs: u32 = norm[1]
        let effOp: u32 = norm[2]
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        let lOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: effLhs, depth: 0, &lv)
        let rOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: effRhs, depth: 0, &rv)
        if !lOk || !rOk || (rv[2] & 3) != 0 {
            return 0
        }
        if (lv[2] & 3) != 0 {
            if (lv[2] & 4) == 0 && SpecVerifier.isResultIdent(src, tokens, ast, node: effLhs) {
                return SpecVerifier.checkUnboundedRefutation(op: effOp, ub: lv[2])
            }
            return 0
        }
        if RupIntervalCert.certifyBound(op: effOp, xLo: lv[0] as i64, xHi: lv[1] as i64, c: rv[0] as i64) {
            if rep.count >= 4 {
                rep[3] +%= 1
            }
            return 0
        }
        SpecVerifier.decideUnprovedBound(op: effOp, lv, c: rv[0] as i64)
    }

    private static fun hasEmptyInterval(_ env: Span<u64>) -> bool {
        let n = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && (env[b +% 3] & 3) == 0 && (env[b +% 1] as i64) > (env[b +% 2] as i64) { return true }
        }
        false
    }

    private static fun checkImplicationEnsures(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ baseEnv: Span<u64>, bodyNode: u32, hypN: u32, concN: u32, depth: u32, rep: inout Span<u32>
    ) -> u32 {
        var envImp = Span<u64>(stack: 132)
        for w in 0..132 { envImp[w] = baseEnv[w] }
        SpecEval.applyRequires(src, tokens, ast, exprN: hypN, depth: 0, &envImp)
        guard !SpecVerifier.hasEmptyInterval(envImp) else { return 0 }
        var retImp = Span<u64>(stack: 4)
        if SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: bodyNode, depth: 0, &envImp, &retImp) == 1 {
            SpecEval.bindVar(&envImp, k: 0x0A37_7624, lo: retImp[0] as i64, hi: retImp[1] as i64, ub: retImp[2] as u32)
        }
        SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, envImp, bodyNode: bodyNode, exprN: concN, depth: depth +% 1, &rep)
    }

    private static fun checkEnsuresExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>,
        bodyNode: u32, exprN: u32, depth: u32, rep: inout Span<u32>
    ) -> u32 {
        guard exprN != 0 && depth <= 8 else { return 0 }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral() {
            if AstArena.nodeAux(ast, exprN) == 0 { return 1 }
            if RupIntervalCert.certifyBound(op: 48, xLo: 1, xHi: 1, c: 1) && rep.count >= 4 { rep[3] +%= 1 }
            return 0
        }
        guard k == AstKind.binary() else { return 0 }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        if op == 66 {
            let e1: u32 = SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, env, bodyNode: bodyNode, exprN: AstArena.nodeA(ast, exprN), depth: depth +% 1, &rep)
            return e1 +% SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, env, bodyNode: bodyNode, exprN: AstArena.nodeB(ast, exprN), depth: depth +% 1, &rep)
        }
        if op == 74 && bodyNode != 0 {
            return SpecVerifier.checkImplicationEnsures(src, tokens, ast, extra, env, bodyNode: bodyNode, hypN: AstArena.nodeA(ast, exprN), concN: AstArena.nodeB(ast, exprN), depth: depth, &rep)
        }
        SpecVerifier.checkOneBoundEnsures(src, tokens, ast, extra, env, op: op, lhsN: AstArena.nodeA(ast, exprN), rhsN: AstArena.nodeB(ast, exprN), &rep)
    }

    private static fun seedParamsAndRequires(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, metaOff: usize, specNode: u32, env: inout Span<u64>) {
        let pOff = extra[metaOff] as usize
        let pCnt = extra[metaOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i < extra.count { SpecEval.seedTypedParam(src, tokens, ast, paramNode: extra[pOff +% i], &env) }
        }
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 {
                SpecEval.applyRequires(src, tokens, ast, exprN: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, &env)
            }
        }
    }

    /// Formally verifies every `requires` / `ensures` clause attached to `functionNode`.
    pub static fun verifyFunctionSpec(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, rep: inout Span<u32>
    ) -> u32 {
        guard (AstArena.nodeAux(ast, functionNode) & 512) != 0 else { return 0 }
        let metaOff = AstArena.nodeA(ast, functionNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, functionNode)
        guard metaOff +% 3 < extra.count && extra[metaOff +% 3] != 0 && bodyNode != 0 else { return 0 }
        let specNode: u32 = extra[metaOff +% 3]
        var baseEnv = Span<u64>(stack: 132)
        baseEnv[0] = 0
        SpecVerifier.seedParamsAndRequires(src, tokens, ast, extra, metaOff: metaOff, specNode: specNode, &baseEnv)
        var env = Span<u64>(stack: 132)
        for w in 0..132 { env[w] = baseEnv[w] }
        var retInt = Span<u64>(stack: 4)
        if SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: bodyNode, depth: 0, &env, &retInt) == 1 {
            SpecEval.bindVar(&env, k: 0x0A37_7624, lo: retInt[0] as i64, hi: retInt[1] as i64, ub: retInt[2] as u32)
        }
        var errs: u32 = 0
        let cOff = AstArena.nodeA(ast, specNode) as usize
        let cCnt = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 1 {
                let ex: u32 = AstArena.nodeA(ast, extra[cOff +% i])
                let useBase: bool = AstArena.nodeKind(ast, ex) == AstKind.binary() && AstArena.nodeAux(ast, ex) == 74
                errs +%= SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, useBase ? baseEnv : env, bodyNode: bodyNode, exprN: ex, depth: 0, &rep)
            }
        }
        errs
    }

    /// Walks all top-level and struct-scoped functions in `moduleRoot` and verifies their `spec` contracts.
    pub static fun verifyModuleSpecs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, rep: inout Span<u32>
    ) -> u32 {
        var specErrs: u32 = 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                specErrs +%= SpecVerifier.verifyFunctionSpec(src, tokens, ast, extra, functionNode: d, &rep)
            } else if dk == AstKind.structDeclaration() {
                let mOff = AstArena.nodeA(ast, d) as usize
                let mCnt = AstArena.nodeB(ast, d) as usize
                for j in 0..mCnt {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration() {
                        specErrs +%= SpecVerifier.verifyFunctionSpec(src, tokens, ast, extra, functionNode: extra[mOff +% j], &rep)
                    }
                }
            }
        }
        specErrs
    }
}
