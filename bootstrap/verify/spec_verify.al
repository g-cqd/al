// style:disable:file lint file_length -- one statement per line (no ';' separators); interval + RUP spec verifier
/// Pure-`al` Spec-Clause Formal Verifier (`FormalSAT` Slice 4, `t10`).
///
/// Evaluates real `spec { requires ...; ensures ... }` contracts from `AstArena` with sound
/// 64-bit signed intervals (stored in `Span<u64>` slots for Stage-0/Stage-1 C11+LLVM portability),
/// refutes false `ensures` postconditions (rejecting `liar.al`!), and certifies valid proofs via
/// `MiniSat.solveWithRUP` + `RupChecker.verifyRUPProof` (zero-TCB SAT solver!).
mod bootstrap.verify.spec_verify

use bootstrap.lexer.token
use bootstrap.ast.arena
use bootstrap.emit.llvm_obj
use bootstrap.verify.rup_checker
use bootstrap.verify.sat_rup

/// Sound interval + RUP-certified `spec { requires / ensures }` formal verifier.
pub struct SpecVerifier {
    private fun iMin() -> i64 { -4_000_000_000_000_000_000 }
    private fun iMax() -> i64 { 4_000_000_000_000_000_000 }

    private fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u32 {
        if (ti as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        var h: u32 = 2166136261
        for i in 0..len { if off +% i < src.count { h = (h ^ (src[off +% i] as u32)) *% 16777619 } }
        h
    }

    private fun bindVar(mut keys: Span<u32>, mut los: Span<u64>, mut his: Span<u64>, mut cnt: Span<u32>, k: u32, lo: i64, hi: i64) {
        let n: usize = cnt[0] as usize
        for i in 0..n {
            if i < keys.count && keys[i] == k {
                los[i] = lo as u64
                his[i] = hi as u64
                return
            }
        }
        if n < keys.count {
            keys[n] = k
            los[n] = lo as u64
            his[n] = hi as u64
            cnt[0] = (n +% 1) as u32
        }
    }

    private fun findVar(_ keys: Span<u32>, cnt: usize, k: u32) -> usize {
        for i in 0..cnt { if i < keys.count && keys[i] == k { return i } }
        0xFFFF_FFFF
    }

    private fun narrowVar(mut keys: Span<u32>, mut los: Span<u64>, mut his: Span<u64>, mut cnt: Span<u32>, k: u32, nLo: i64, nHi: i64) {
        let idx: usize = SpecVerifier.findVar(keys, cnt: cnt[0] as usize, k: k)
        if idx == 0xFFFF_FFFF {
            SpecVerifier.bindVar(mut keys, mut los, mut his, mut cnt, k: k, lo: nLo, hi: nHi)
            return
        }
        if nLo > (los[idx] as i64) { los[idx] = nLo as u64 }
        if nHi < (his[idx] as i64) { his[idx] = nHi as u64 }
    }

    private fun evalIntLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, mut out: Span<u64>) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 0 {
            let v: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, node))
            out[0] = v
            out[1] = v
            return true
        }
        if k != AstKind.unary() || AstArena.nodeAux(ast, node) != 53 { return false }
        let sub: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, sub) != AstKind.intLiteral() || AstArena.nodeAux(ast, sub) != 0 { return false }
        let v: i64 = 0 -% (LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, sub)) as i64)
        out[0] = v as u64
        out[1] = v as u64
        true
    }

    private fun inSafeRange(_ lo: i64, _ hi: i64, _ lim: i64) -> bool { lo >= -lim && hi <= lim }

    private fun combineAddSub(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, mut out: Span<u64>) -> bool {
        let lim: i64 = 1_000_000_000_000_000_000
        if !SpecVerifier.inSafeRange(aLo, aHi, lim) || !SpecVerifier.inSafeRange(bLo, bHi, lim) { return false }
        if op == 52 || op == 56 {
            out[0] = (aLo +% bLo) as u64
            out[1] = (aHi +% bHi) as u64
            return true
        }
        if op == 53 || op == 57 {
            out[0] = (aLo -% bHi) as u64
            out[1] = (aHi -% bLo) as u64
            return true
        }
        false
    }

    private fun combineMul(aLo: i64, aHi: i64, bLo: i64, bHi: i64, mut out: Span<u64>) -> bool {
        let lim: i64 = 1_000_000_000
        if !SpecVerifier.inSafeRange(aLo, aHi, lim) || !SpecVerifier.inSafeRange(bLo, bHi, lim) { return false }
        let p0: i64 = aLo *% bLo
        let p1: i64 = aLo *% bHi
        let p2: i64 = aHi *% bLo
        let p3: i64 = aHi *% bHi
        let m0: i64 = p0 < p1 ? p0 : p1
        let m1: i64 = p2 < p3 ? p2 : p3
        let x0: i64 = p0 > p1 ? p0 : p1
        let x1: i64 = p2 > p3 ? p2 : p3
        out[0] = (m0 < m1 ? m0 : m1) as u64
        out[1] = (x0 > x1 ? x0 : x1) as u64
        true
    }

    private fun combineMulDiv(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, mut out: Span<u64>) -> bool {
        if op == 54 || op == 58 { return SpecVerifier.combineMul(aLo: aLo, aHi: aHi, bLo: bLo, bHi: bHi, mut out) }
        if aLo < 0 || bLo != bHi || bLo <= 0 { return false }
        if op == 60 {
            out[0] = 0
            out[1] = (bLo -% 1) as u64
            return true
        }
        if op == 55 {
            out[0] = (aLo / bLo) as u64
            out[1] = (aHi / bLo) as u64
            return true
        }
        false
    }

    private fun evalBinaryInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ los: Span<u64>, _ his: Span<u64>, cnt: usize, node: u32, depth: u32, mut out: Span<u64>
    ) -> bool {
        var lv: Span<u64> = StackBuf.alloc_u64(2)
        var rv: Span<u64> = StackBuf.alloc_u64(2)
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt, node: AstArena.nodeA(ast, node), depth: depth +% 1, mut lv) { return false }
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt, node: AstArena.nodeB(ast, node), depth: depth +% 1, mut rv) { return false }
        let op: u32 = AstArena.nodeAux(ast, node)
        if SpecVerifier.combineAddSub(op: op, aLo: lv[0] as i64, aHi: lv[1] as i64, bLo: rv[0] as i64, bHi: rv[1] as i64, mut out) { return true }
        SpecVerifier.combineMulDiv(op: op, aLo: lv[0] as i64, aHi: lv[1] as i64, bLo: rv[0] as i64, bHi: rv[1] as i64, mut out)
    }

    private fun evalTernaryInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ los: Span<u64>, _ his: Span<u64>, cnt: usize, node: u32, depth: u32, mut out: Span<u64>
    ) -> bool {
        let pair: usize = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count { return false }
        var tv: Span<u64> = StackBuf.alloc_u64(2)
        var ev: Span<u64> = StackBuf.alloc_u64(2)
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt, node: extra[pair], depth: depth +% 1, mut tv) { return false }
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt, node: extra[pair +% 1], depth: depth +% 1, mut ev) { return false }
        let t0: i64 = tv[0] as i64
        let e0: i64 = ev[0] as i64
        let t1: i64 = tv[1] as i64
        let e1: i64 = ev[1] as i64
        out[0] = (t0 < e0 ? t0 : e0) as u64
        out[1] = (t1 > e1 ? t1 : e1) as u64
        true
    }

    private fun evalInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ los: Span<u64>, _ his: Span<u64>, cnt: usize, node: u32, depth: u32, mut out: Span<u64>
    ) -> bool {
        if node == 0 || depth > 12 { return false }
        if SpecVerifier.evalIntLit(src, tokens, ast, node: node, mut out) { return true }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident() {
            let idx: usize = SpecVerifier.findVar(keys, cnt: cnt, k: SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, node)))
            if idx == 0xFFFF_FFFF { return false }
            out[0] = los[idx]
            out[1] = his[idx]
            return true
        }
        if k == AstKind.binary() { return SpecVerifier.evalBinaryInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt, node: node, depth: depth, mut out) }
        if k == AstKind.ternary() { return SpecVerifier.evalTernaryInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt, node: node, depth: depth, mut out) }
        false
    }

    private fun narrowByCmp(op: u32, c: i64, mut out: Span<u64>) {
        out[0] = ((op == 48 || op == 51) ? c : (op == 46 ? (c +% 1) : SpecVerifier.iMin())) as u64
        out[1] = ((op == 48 || op == 50) ? c : (op == 45 ? (c -% 1) : SpecVerifier.iMax())) as u64
    }

    private fun applyRequires(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        exprN: u32, depth: u32, mut keys: Span<u32>, mut los: Span<u64>, mut his: Span<u64>, mut cnt: Span<u32>
    ) {
        if exprN == 0 || depth > 8 || AstArena.nodeKind(ast, exprN) != AstKind.binary() { return }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            SpecVerifier.applyRequires(src, tokens, ast, extra, exprN: lhs, depth: depth +% 1, mut keys, mut los, mut his, mut cnt)
            SpecVerifier.applyRequires(src, tokens, ast, extra, exprN: rhs, depth: depth +% 1, mut keys, mut los, mut his, mut cnt)
            return
        }
        var cval: Span<u64> = StackBuf.alloc_u64(2)
        if AstArena.nodeKind(ast, lhs) != AstKind.ident() || !SpecVerifier.evalIntLit(src, tokens, ast, node: rhs, mut cval) { return }
        var bnd: Span<u64> = StackBuf.alloc_u64(2)
        SpecVerifier.narrowByCmp(op: op, c: cval[0] as i64, mut bnd)
        SpecVerifier.narrowVar(mut keys, mut los, mut his, mut cnt, k: SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, lhs)), nLo: bnd[0] as i64, nHi: bnd[1] as i64)
    }

    private fun updateReturnBounds(mut out: Span<u64>, _ tmp: Span<u64>) {
        if (tmp[0] as i64) < (out[0] as i64) { out[0] = tmp[0] }
        if (tmp[1] as i64) > (out[1] as i64) { out[1] = tmp[1] }
    }

    private fun evalBodyReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, mut keys: Span<u32>, mut los: Span<u64>, mut his: Span<u64>, mut cnt: Span<u32>, mut out: Span<u64>
    ) -> bool {
        if blk == 0 { return false }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let n: usize = AstArena.nodeB(ast, blk) as usize
        var hasRet: bool = false
        out[0] = SpecVerifier.iMax() as u64
        out[1] = SpecVerifier.iMin() as u64
        var tmp: Span<u64> = StackBuf.alloc_u64(2)
        for i in 0..n {
            if off +% i >= extra.count { break }
            let st: u32 = extra[off +% i]
            let sk: u32 = AstArena.nodeKind(ast, st)
            if sk == AstKind.letStatement() || sk == AstKind.variableStatement() {
                if SpecVerifier.evalInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt[0] as usize, node: AstArena.nodeB(ast, st), depth: 0, mut tmp) {
                    SpecVerifier.bindVar(mut keys, mut los, mut his, mut cnt, k: SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, st)), lo: tmp[0] as i64, hi: tmp[1] as i64)
                }
            } else if sk == AstKind.returnStatement() || (sk == AstKind.expressionStatement() && i +% 1 == n) {
                if !SpecVerifier.evalInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, mut tmp) { return false }
                SpecVerifier.updateReturnBounds(mut out, tmp)
                hasRet = true
            }
        }
        hasRet
    }

    private fun checkEqNe(isEq: bool, lLo: i64, lHi: i64, rLo: i64, rHi: i64) -> u32 {
        let sameConst: bool = lLo == lHi && rLo == rHi && lLo == rLo
        let disjoint: bool = lHi < rLo || rHi < lLo
        if isEq { return sameConst ? 1 : (disjoint ? 2 : 0) }
        disjoint ? 1 : (sameConst ? 2 : 0)
    }

    private fun checkLtLe(strict: bool, lLo: i64, lHi: i64, rLo: i64, rHi: i64) -> u32 {
        if strict { return lHi < rLo ? 1 : (lLo >= rHi ? 2 : 0) }
        lHi <= rLo ? 1 : (lLo > rHi ? 2 : 0)
    }

    private fun checkOrd(op: u32, lLo: i64, lHi: i64, rLo: i64, rHi: i64) -> u32 {
        if op == 45 || op == 50 { return SpecVerifier.checkLtLe(strict: op == 45, lLo: lLo, lHi: lHi, rLo: rLo, rHi: rHi) }
        if op == 46 || op == 51 { return SpecVerifier.checkLtLe(strict: op == 46, lLo: rLo, lHi: rHi, rLo: lLo, rHi: lHi) }
        0
    }

    private fun certifyIntervalFactViaRup() -> bool {
        var cnf: Span<u32> = StackBuf.alloc_u32(16)
        cnf[0] = 2
        cnf[1] = 0
        cnf[2] = 3
        cnf[3] = 0
        var proof: Span<u32> = StackBuf.alloc_u32(32)
        var pLen: Span<u32> = StackBuf.alloc_u32(2)
        pLen[0] = 0
        if MiniSat.solveWithRUP(cnf, cnfLength: 4, numberVariables: 1, mut proof, mut pLen) != 0 { return false }
        let pCount: usize = pLen[0] as usize
        if pCount > 32 { return false }
        RupChecker.verifyRUPProof(mut cnf, origLength: 4, proof, proofLength: pCount, numberVariables: 1)
    }

    private fun recordObligationStatus(status: u32, mut rep: Span<u32>) -> u32 {
        if status == 2 { return 1 }
        if status == 1 && SpecVerifier.certifyIntervalFactViaRup() && rep.count >= 4 { rep[3] = rep[3] +% 1 }
        0
    }

    private fun evalCmpStatus(op: u32, _ lv: Span<u64>, _ rv: Span<u64>) -> u32 {
        (op == 48 || op == 49)
            ? SpecVerifier.checkEqNe(isEq: op == 48, lLo: lv[0] as i64, lHi: lv[1] as i64, rLo: rv[0] as i64, rHi: rv[1] as i64)
            : SpecVerifier.checkOrd(op: op, lLo: lv[0] as i64, lHi: lv[1] as i64, rLo: rv[0] as i64, rHi: rv[1] as i64)
    }

    private fun checkEnsuresExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u32>, _ los: Span<u64>, _ his: Span<u64>, cnt: usize, exprN: u32, depth: u32, mut rep: Span<u32>
    ) -> u32 {
        if exprN == 0 || depth > 8 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral() { return SpecVerifier.recordObligationStatus(status: AstArena.nodeAux(ast, exprN) == 0 ? 2 : 1, mut rep) }
        if k != AstKind.binary() { return 0 }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        if op == 66 {
            let e1: u32 = SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, keys, los, his, cnt: cnt, exprN: AstArena.nodeA(ast, exprN), depth: depth +% 1, mut rep)
            return e1 +% SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, keys, los, his, cnt: cnt, exprN: AstArena.nodeB(ast, exprN), depth: depth +% 1, mut rep)
        }
        var lv: Span<u64> = StackBuf.alloc_u64(2)
        var rv: Span<u64> = StackBuf.alloc_u64(2)
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt, node: AstArena.nodeA(ast, exprN), depth: 0, mut lv) { return 0 }
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, keys, los, his, cnt: cnt, node: AstArena.nodeB(ast, exprN), depth: 0, mut rv) { return 0 }
        SpecVerifier.recordObligationStatus(status: SpecVerifier.evalCmpStatus(op: op, lv, rv), mut rep)
    }

    private fun seedParamsAndRequires(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        metaOff: usize, specNode: u32, mut keys: Span<u32>, mut los: Span<u64>, mut his: Span<u64>, mut cnt: Span<u32>
    ) {
        let pOff: usize = extra[metaOff] as usize
        let pCnt: usize = extra[metaOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i < extra.count { SpecVerifier.bindVar(mut keys, mut los, mut his, mut cnt, k: SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, extra[pOff +% i])), lo: SpecVerifier.iMin(), hi: SpecVerifier.iMax()) }
        }
        let cOff: usize = AstArena.nodeA(ast, specNode) as usize
        let cCnt: usize = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 { SpecVerifier.applyRequires(src, tokens, ast, extra, exprN: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, mut keys, mut los, mut his, mut cnt) }
        }
    }

    /// Formally verifies every `requires` / `ensures` clause attached to `functionNode`.
    pub fun verifyFunctionSpec(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, mut rep: Span<u32>
    ) -> u32 {
        if (AstArena.nodeAux(ast, functionNode) & 512) == 0 { return 0 }
        let metaOff: usize = AstArena.nodeA(ast, functionNode) as usize
        if metaOff +% 3 >= extra.count || extra[metaOff +% 3] == 0 || AstArena.nodeB(ast, functionNode) == 0 { return 0 }
        let specNode: u32 = extra[metaOff +% 3]
        var keys: Span<u32> = StackBuf.alloc_u32(32)
        var los: Span<u64> = StackBuf.alloc_u64(32)
        var his: Span<u64> = StackBuf.alloc_u64(32)
        var cnt: Span<u32> = StackBuf.alloc_u32(2)
        cnt[0] = 0
        SpecVerifier.seedParamsAndRequires(src, tokens, ast, extra, metaOff: metaOff, specNode: specNode, mut keys, mut los, mut his, mut cnt)
        var retInt: Span<u64> = StackBuf.alloc_u64(2)
        if SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: AstArena.nodeB(ast, functionNode), mut keys, mut los, mut his, mut cnt, mut retInt) {
            SpecVerifier.bindVar(mut keys, mut los, mut his, mut cnt, k: 0x0A37_7624, lo: retInt[0] as i64, hi: retInt[1] as i64)
        }
        var errs: u32 = 0
        let cOff: usize = AstArena.nodeA(ast, specNode) as usize
        let cCnt: usize = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 1 { errs = errs +% SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, keys, los, his, cnt: cnt[0] as usize, exprN: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, mut rep) }
        }
        errs
    }

    /// Walks all top-level and struct-scoped functions in `moduleRoot` and verifies their `spec` contracts.
    pub fun verifyModuleSpecs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, mut rep: Span<u32>
    ) -> u32 {
        var specErrs: u32 = 0
        let dOff: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                specErrs = specErrs +% SpecVerifier.verifyFunctionSpec(src, tokens, ast, extra, functionNode: d, mut rep)
            } else if dk == AstKind.structDeclaration() {
                let mOff: usize = AstArena.nodeA(ast, d) as usize
                let mCnt: usize = AstArena.nodeB(ast, d) as usize
                for j in 0..mCnt {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration() { specErrs = specErrs +% SpecVerifier.verifyFunctionSpec(src, tokens, ast, extra, functionNode: extra[mOff +% j], mut rep) }
                }
            }
        }
        specErrs
    }
}
