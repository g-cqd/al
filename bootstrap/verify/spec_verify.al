// style:disable:file lint file_length -- one statement per line (no ';' separators); sound interval + real RUP spec verifier
/// Pure-`al` Sound Spec-Clause Formal Verifier (`FormalSAT` Slice 4b, RT-34 soundness hardening).
///
/// Soundness invariants (ZERO false proofs!):
/// 1. Unconstrained parameters & unknown values carry explicit unbounded flags (`bit 0 = loUnb, bit 1 = hiUnb`);
///    unbounded endpoints NEVER participate in `<`/`<=`/`>`/`>=`/`==` proofs!
/// 2. `evalBodyReturn` is strictly SOUND: `var` reassignments (`assign`) update/havoc the target;
///    `if` statements merge both branches; ANY unmodeled control flow (`for`, `switch`, `while`, `do/catch`)
///    immediately returns `2` (unbounded `result`), NEVER silently skipping mutations or early returns!
/// 3. Partially violated constant-bound `ensures` ALWAYS fail closed via real SAT/RUP counterexample check.
/// 4. Every RUP-certified proof count (`rep[3]`) is genuinely bit-blasted into a 31-variable DIMACS CNF
///    and independently certified by `RupIntervalCert.certifyBound` (`MiniSat` + `RupChecker`)!
///
/// Packed environment `env: Span<u64>` (132 words):
///   `env[0]` = variable count `n` (`0..31`)
///   slot `i` at `4 + i * 4`: `[keyHash, lo, hi, unboundedFlags]` (`0=bounded, 1=loUnb, 2=hiUnb, 3=bothUnb`)
mod bootstrap.verify.spec_verify

use bootstrap.ast.arena
use bootstrap.emit.llvm_obj
use bootstrap.lexer.token
use bootstrap.verify.rup_interval

/// Sound interval + real bit-blasted RUP-certified `spec { requires / ensures }` verifier.
pub struct SpecVerifier {
    private static fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u32 {
        if (ti as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[ti as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        var h: u32 = 2166136261
        for i in 0..len {
            if off +% i < src.count {
                h = (h ^ (src[off +% i] as u32)) *% 16777619
            }
        }
        h
    }

    private static fun pushVar(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) -> bool {
        let n: usize = env[0] as usize
        let b: usize = 4 +% (n *% 4)
        if n < 32 && b +% 3 < env.count {
            env[b] = k as u64
            env[b +% 1] = lo as u64
            env[b +% 2] = hi as u64
            env[b +% 3] = ub as u64
            env[0] = (n +% 1) as u64
            return true
        }
        false
    }

    private static fun bindVar(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) {
        let b: usize = SpecVerifier.findVar(env, k: k)
        if b != 0xFFFF_FFFF && b +% 3 < env.count {
            env[b +% 1] = lo as u64
            env[b +% 2] = hi as u64
            env[b +% 3] = ub as u64
            return
        }
        let _ok: bool = SpecVerifier.pushVar(inout env, k: k, lo: lo, hi: hi, ub: ub)
    }

    private static fun findVar(_ env: Span<u64>, k: u32) -> usize {
        var i: usize = env[0] as usize
        let ku: u64 = k as u64
        for i > 0 limit 32 {
            i = i -% 1
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && env[b] == ku {
                return b
            }
        }
        0xFFFF_FFFF
    }

    private static fun narrowVar(env: inout Span<u64>, k: u32, nLo: i64, nHi: i64, nUb: u32) {
        let b: usize = SpecVerifier.findVar(env, k: k)
        if b == 0xFFFF_FFFF {
            SpecVerifier.bindVar(inout env, k: k, lo: nLo, hi: nHi, ub: nUb)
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

    private static fun evalIntLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, out: inout Span<u64>) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() && AstArena.nodeAux(ast, node) == 0 {
            let v: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, node))
            if v > 0x7FFF_FFFF_FFFF_FFFF {
                return false
            }
            out[0] = v
            out[1] = v
            out[2] = 0
            return true
        }
        if k != AstKind.unary() || AstArena.nodeAux(ast, node) != 53 {
            return false
        }
        let sub: u32 = AstArena.nodeA(ast, node)
        if AstArena.nodeKind(ast, sub) != AstKind.intLiteral() || AstArena.nodeAux(ast, sub) != 0 {
            return false
        }
        let raw: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, sub))
        if raw > 0x7FFF_FFFF_FFFF_FFFF {
            return false
        }
        let v: i64 = 0 -% (raw as i64)
        out[0] = v as u64
        out[1] = v as u64
        out[2] = 0
        true
    }

    private static fun inSafeRange(_ lo: i64, _ hi: i64, _ lim: i64) -> bool {
        lo >= -lim && hi <= lim
    }

    private static fun isSafeWrapResult(lo: i64, hi: i64) -> bool { lo >= 0 && hi <= 127 }

    private static fun combineAddSub(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let lim: i64 = 1_000_000_000_000_000_000
        if !SpecVerifier.inSafeRange(aLo, aHi, lim) || !SpecVerifier.inSafeRange(bLo, bHi, lim) {
            return false
        }
        if op == 52 || op == 57 {
            let rLo: i64 = aLo +% bLo
            let rHi: i64 = aHi +% bHi
            if op == 57 && !SpecVerifier.isSafeWrapResult(lo: rLo, hi: rHi) {
                return false
            }
            out[0] = rLo as u64
            out[1] = rHi as u64
            out[2] = 0
            return true
        }
        if op == 53 || op == 58 {
            let rLo: i64 = aLo -% bHi
            let rHi: i64 = aHi -% bLo
            if op == 58 && !SpecVerifier.isSafeWrapResult(lo: rLo, hi: rHi) {
                return false
            }
            out[0] = rLo as u64
            out[1] = rHi as u64
            out[2] = 0
            return true
        }
        false
    }

    private static fun combineMul(isWrap: bool, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let lim: i64 = 1_000_000_000
        if !SpecVerifier.inSafeRange(aLo, aHi, lim) || !SpecVerifier.inSafeRange(bLo, bHi, lim) {
            return false
        }
        let p0: i64 = aLo *% bLo
        let p1: i64 = aLo *% bHi
        let p2: i64 = aHi *% bLo
        let p3: i64 = aHi *% bHi
        let m0: i64 = p0 < p1 ? p0 : p1
        let m1: i64 = p2 < p3 ? p2 : p3
        let x0: i64 = p0 > p1 ? p0 : p1
        let x1: i64 = p2 > p3 ? p2 : p3
        let rLo: i64 = m0 < m1 ? m0 : m1
        let rHi: i64 = x0 > x1 ? x0 : x1
        if isWrap && !SpecVerifier.isSafeWrapResult(lo: rLo, hi: rHi) {
            return false
        }
        out[0] = rLo as u64
        out[1] = rHi as u64
        out[2] = 0
        true
    }

    private static fun combineMulDiv(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        if op == 54 || op == 59 {
            return SpecVerifier.combineMul(isWrap: op == 59, aLo: aLo, aHi: aHi, bLo: bLo, bHi: bHi, inout out)
        }
        if aLo < 0 || bLo != bHi || bLo <= 0 {
            return false
        }
        if op == 56 {
            out[0] = 0
            out[1] = (bLo -% 1) as u64
            out[2] = 0
            return true
        }
        if op == 55 {
            out[0] = (aLo / bLo) as u64
            out[1] = (aHi / bLo) as u64
            out[2] = 0
            return true
        }
        false
    }

    private static fun isMaskConst(_ rv: Span<u64>) -> bool {
        rv[2] == 0 && (rv[0] as i64) == (rv[1] as i64) && (rv[0] as i64) >= 0 && (rv[0] as i64) <= 65_535
    }

    private static fun evalBinaryInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        var lv: Span<u64> = Span<u64>(stack: 4)
        var rv: Span<u64> = Span<u64>(stack: 4)
        let op: u32 = AstArena.nodeAux(ast, node)
        let lOk: bool = SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1, inout lv)
        let rOk: bool = SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, node), depth: depth +% 1, inout rv)
        if op == 65 && rOk && SpecVerifier.isMaskConst(rv) {
            out[0] = 0
            out[1] = rv[0]
            out[2] = 4
            return true
        }
        if !lOk || !rOk || lv[2] != 0 || rv[2] != 0 {
            return false
        }
        if SpecVerifier.combineAddSub(op: op, aLo: lv[0] as i64, aHi: lv[1] as i64, bLo: rv[0] as i64, bHi: rv[1] as i64, inout out) {
            return true
        }
        SpecVerifier.combineMulDiv(op: op, aLo: lv[0] as i64, aHi: lv[1] as i64, bLo: rv[0] as i64, bHi: rv[1] as i64, inout out)
    }

    private static fun evalTernaryInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        let pair: usize = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count {
            return false
        }
        var tv: Span<u64> = Span<u64>(stack: 4)
        var ev: Span<u64> = Span<u64>(stack: 4)
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: extra[pair], depth: depth +% 1, inout tv) {
            return false
        }
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: extra[pair +% 1], depth: depth +% 1, inout ev) {
            return false
        }
        if (tv[2] & 3) != 0 || (ev[2] & 3) != 0 {
            return false
        }
        let t0: i64 = tv[0] as i64
        let e0: i64 = ev[0] as i64
        let t1: i64 = tv[1] as i64
        let e1: i64 = ev[1] as i64
        out[0] = (t0 < e0 ? t0 : e0) as u64
        out[1] = (t1 > e1 ? t1 : e1) as u64
        // Bit 2 (`4`) marks over-approximated ternary merge (path condition not intersected into branches)
        out[2] = 4
        true
    }

    private static fun evalInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        if node == 0 || depth > 12 {
            return false
        }
        if SpecVerifier.evalIntLit(src, tokens, ast, node: node, inout out) {
            return true
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident() {
            let b: usize = SpecVerifier.findVar(env, k: SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, node)))
            if b == 0xFFFF_FFFF {
                return false
            }
            out[0] = env[b +% 1]
            out[1] = env[b +% 2]
            out[2] = env[b +% 3]
            return true
        }
        if k == AstKind.binary() {
            return SpecVerifier.evalBinaryInterval(src, tokens, ast, extra, env, node: node, depth: depth, inout out)
        }
        if k == AstKind.ternary() {
            return SpecVerifier.evalTernaryInterval(src, tokens, ast, extra, env, node: node, depth: depth, inout out)
        }
        false
    }

    private static fun flipCmpOp(_ op: u32) -> u32 {
        switch op {
            case 45 { 46 }
            case 46 { 45 }
            case 50 { 51 }
            case 51 { 50 }
            default { op }
        }
    }

    private static fun applyOneRequireCmp(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, env: inout Span<u64>) {
        var cval: Span<u64> = Span<u64>(stack: 4)
        var varN: u32 = 0
        var effOp: u32 = op
        if AstArena.nodeKind(ast, lhs) == AstKind.ident() && SpecVerifier.evalIntLit(src, tokens, ast, node: rhs, inout cval) {
            varN = lhs
        }
        else if AstArena.nodeKind(ast, rhs) == AstKind.ident() && SpecVerifier.evalIntLit(src, tokens, ast, node: lhs, inout cval) {
            varN = rhs
            effOp = SpecVerifier.flipCmpOp(op)
        }
        if varN == 0 {
            return
        }
        let c: i64 = cval[0] as i64
        let k: u32 = SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, varN))
        if effOp == 48 {
            SpecVerifier.narrowVar(inout env, k: k, nLo: c, nHi: c, nUb: 0)
        }
        else if effOp == 51 {
            SpecVerifier.narrowVar(inout env, k: k, nLo: c, nHi: 0, nUb: 2)
        }
        else if effOp == 46 {
            SpecVerifier.narrowVar(inout env, k: k, nLo: c +% 1, nHi: 0, nUb: 2)
        }
        else if effOp == 50 {
            SpecVerifier.narrowVar(inout env, k: k, nLo: 0, nHi: c, nUb: 1)
        }
        else if effOp == 45 {
            SpecVerifier.narrowVar(inout env, k: k, nLo: 0, nHi: c -% 1, nUb: 1)
        }
    }

    private static fun applyRequires(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, env: inout Span<u64>) {
        if exprN == 0 || depth > 8 || AstArena.nodeKind(ast, exprN) != AstKind.binary() {
            return
        }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            SpecVerifier.applyRequires(src, tokens, ast, exprN: lhs, depth: depth +% 1, inout env)
            SpecVerifier.applyRequires(src, tokens, ast, exprN: rhs, depth: depth +% 1, inout env)
            return
        }
        SpecVerifier.applyOneRequireCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, inout env)
    }

    private static fun mergeRet(out: inout Span<u64>, hasIn: bool, _ tmp: Span<u64>) -> bool {
        if (tmp[2] & 3) != 0 {
            out[2] = out[2] | tmp[2]
            return true
        }
        if !hasIn {
            out[0] = tmp[0]
            out[1] = tmp[1]
            out[2] = tmp[2]
            return true
        }
        if (tmp[0] as i64) < (out[0] as i64) {
            out[0] = tmp[0]
        }
        if (tmp[1] as i64) > (out[1] as i64) {
            out[1] = tmp[1]
        }
        out[2] = out[2] | (tmp[2] & 4)
        true
    }

    private static fun evalLetStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>) -> u32 {
        var tmp: Span<u64> = Span<u64>(stack: 4)
        let ok: bool = SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, st), depth: 0, inout tmp)
        // Push a fresh lexical binding; bail out soundly (`2`) if the 32-slot env overflows (RT-37 MEDIUM-1)!
        let pushed: bool = SpecVerifier.pushVar(inout env, k: SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, st)), lo: ok ? (tmp[0] as i64) : 0, hi: ok ? (tmp[1] as i64) : 0, ub: ok ? (tmp[2] as u32) : 7)
        pushed ? 0 : 2
    }

    private static fun compoundBinOp(_ aop: u32) -> u32 {
        if aop == 79 {
            return 52
        }
        if aop == 80 {
            return 53
        }
        aop == 81 ? 54 : 0
    }

    private static fun evalCompoundAssign(env: inout Span<u64>, k: u32, binOp: u32, rOk: bool, _ rhsV: Span<u64>) {
        let curB: usize = SpecVerifier.findVar(env, k: k)
        if binOp == 0 || !rOk || curB == 0xFFFF_FFFF || (env[curB +% 3] & 3) != 0 || (rhsV[2] & 3) != 0 {
            SpecVerifier.bindVar(inout env, k: k, lo: 0, hi: 0, ub: 7)
            return
        }
        var resV: Span<u64> = Span<u64>(stack: 4)
        let cOk: bool = binOp == 54
        ? SpecVerifier.combineMul(isWrap: false, aLo: env[curB +% 1] as i64, aHi: env[curB +% 2] as i64, bLo: rhsV[0] as i64, bHi: rhsV[1] as i64, inout resV)
        : SpecVerifier.combineAddSub(op: binOp, aLo: env[curB +% 1] as i64, aHi: env[curB +% 2] as i64, bLo: rhsV[0] as i64, bHi: rhsV[1] as i64, inout resV)
        if cOk {
            SpecVerifier.bindVar(inout env, k: k, lo: resV[0] as i64, hi: resV[1] as i64, ub: ((env[curB +% 3] | rhsV[2]) & 4) as u32)
        }
        else {
            SpecVerifier.bindVar(inout env, k: k, lo: 0, hi: 0, ub: 7)
        }
    }

    private static fun evalAssignStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>) -> u32 {
        let lhs: u32 = AstArena.nodeA(ast, st)
        if AstArena.nodeKind(ast, lhs) != AstKind.ident() {
            return 2
        }
        var rhsV: Span<u64> = Span<u64>(stack: 4)
        let k: u32 = SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, lhs))
        let aop: u32 = AstArena.nodeAux(ast, st)
        let rOk: bool = SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, st), depth: 0, inout rhsV)
        if aop == 47 {
            SpecVerifier.bindVar(inout env, k: k, lo: rOk ? (rhsV[0] as i64) : 0, hi: rOk ? (rhsV[1] as i64) : 0, ub: rOk ? (rhsV[2] as u32) : 7)
            return 0
        }
        SpecVerifier.evalCompoundAssign(inout env, k: k, binOp: SpecVerifier.compoundBinOp(aop), rOk: rOk, rhsV)
        0
    }

    private static fun copyEnv(_ srcEnv: Span<u64>, dstEnv: inout Span<u64>) {
        let n: usize = srcEnv.count < dstEnv.count ? srcEnv.count : dstEnv.count
        for i in 0..n {
            dstEnv[i] = srcEnv[i]
        }
    }

    private static fun joinSlot(env: inout Span<u64>, b: usize, _ altEnv: Span<u64>, k: u32) {
        let ab: usize = SpecVerifier.findVar(altEnv, k: k)
        if ab == 0xFFFF_FFFF {
            env[b +% 3] = 7
            return
        }
        let u: u64 = env[b +% 3] | altEnv[ab +% 3]
        if (u & 3) != 0 {
            env[b +% 3] = u
            return
        }
        let aLo: i64 = env[b +% 1] as i64
        let aHi: i64 = env[b +% 2] as i64
        let bLo: i64 = altEnv[ab +% 1] as i64
        let bHi: i64 = altEnv[ab +% 2] as i64
        env[b +% 1] = (aLo < bLo ? aLo : bLo) as u64
        env[b +% 2] = (aHi > bHi ? aHi : bHi) as u64
        env[b +% 3] = u
    }

    private static fun joinEnvs(env: inout Span<u64>, _ envT: Span<u64>, _ envE: Span<u64>) {
        SpecVerifier.copyEnv(envT, inout env)
        let n: usize = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count {
                SpecVerifier.joinSlot(inout env, b: b, envE, k: env[b] as u32)
            }
        }
    }

    private static fun evalIfStmtReturn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st: u32, depth: u32, env: inout Span<u64>, out: inout Span<u64>, hasIn: bool
    ) -> u32 {
        let pair: usize = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count {
            return 2
        }
        var envT: Span<u64> = Span<u64>(stack: 132)
        var envE: Span<u64> = Span<u64>(stack: 132)
        SpecVerifier.copyEnv(env, inout envT)
        SpecVerifier.copyEnv(env, inout envE)
        var tmp: Span<u64> = Span<u64>(stack: 4)
        var hasR: bool = hasIn
        var got: u32 = 0
        let rcT: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: extra[pair], depth: depth +% 1, inout envT, inout tmp)
        if rcT == 2 {
            return 2
        }
        if rcT == 1 {
            hasR = SpecVerifier.mergeRet(inout out, hasIn: hasR, tmp)
            got = 1
        }
        if extra[pair +% 1] != 0 {
            let rcE: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: extra[pair +% 1], depth: depth +% 1, inout envE, inout tmp)
            if rcE == 2 {
                return 2
            }
            if rcE == 1 {
                let _m: bool = SpecVerifier.mergeRet(inout out, hasIn: hasR, tmp)
                got = 1
            }
        }
        SpecVerifier.joinEnvs(inout env, envT, envE)
        got
    }

    private static fun extractSmallRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, st: u32, out: inout Span<u64>
    ) -> bool {
        let pair: usize = AstArena.nodeA(ast, st) as usize
        if pair +% 1 >= extra.count {
            return false
        }
        var loV: Span<u64> = Span<u64>(stack: 4)
        var hiV: Span<u64> = Span<u64>(stack: 4)
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: extra[pair], depth: 0, inout loV) {
            return false
        }
        if !SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: extra[pair +% 1], depth: 0, inout hiV) {
            return false
        }
        if loV[2] != 0 || hiV[2] != 0 || loV[0] != loV[1] || hiV[0] != hiV[1] {
            return false
        }
        let loI: i64 = loV[0] as i64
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
        var rInfo: Span<u64> = Span<u64>(stack: 2)
        if !SpecVerifier.extractSmallRange(src, tokens, ast, extra, env, st: st, inout rInfo) {
            return 2
        }
        let loI: i64 = rInfo[0] as i64
        let trips: usize = rInfo[1] as usize
        let varK: u32 = SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, st))
        var hasR: bool = hasIn
        var got: u32 = 0
        var tmp: Span<u64> = Span<u64>(stack: 4)
        for t in 0..trips {
            let curV: i64 = loI +% (t as i64)
            SpecVerifier.bindVar(inout env, k: varK, lo: curV, hi: curV, ub: 0)
            let rc: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: AstArena.nodeB(ast, st), depth: depth +% 1, inout env, inout tmp)
            if rc == 2 {
                return 2
            }
            if rc == 1 {
                hasR = SpecVerifier.mergeRet(inout out, hasIn: hasR, tmp)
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
            return SpecVerifier.evalLetStmt(src, tokens, ast, extra, st: st, inout env)
        }
        if sk == AstKind.assignStatement() {
            return SpecVerifier.evalAssignStmt(src, tokens, ast, extra, st: st, inout env)
        }
        if sk == AstKind.ifStatement() && depth < 6 {
            return SpecVerifier.evalIfStmtReturn(src, tokens, ast, extra, st: st, depth: depth, inout env, inout out, hasIn: hasIn)
        }
        if sk == AstKind.forRange() && depth < 4 {
            return SpecVerifier.evalForRangeStmt(src, tokens, ast, extra, st: st, depth: depth, inout env, inout out, hasIn: hasIn)
        }
        if sk == AstKind.returnStatement() || (sk == AstKind.expressionStatement() && isLast) {
            var tmp: Span<u64> = Span<u64>(stack: 4)
            if !SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, st), depth: 0, inout tmp) {
                return 2
            }
            let _m: bool = SpecVerifier.mergeRet(inout out, hasIn: hasIn, tmp)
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
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let n: usize = AstArena.nodeB(ast, blk) as usize
        var hasRet: bool = false
        out[0] = 0
        out[1] = 0
        out[2] = 0
        for i in 0..n {
            if off +% i >= extra.count {
                break
            }
            let rc: u32 = SpecVerifier.evalStmtReturn(src, tokens, ast, extra, st: extra[off +% i], isLast: i +% 1 == n, depth: depth, inout env, inout out, hasIn: hasRet)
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
        AstArena.nodeKind(ast, node) == AstKind.ident() && SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, node)) == 0x0A37_7624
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
            norm[2] = SpecVerifier.flipCmpOp(op)
            return true
        }
        false
    }

    private static fun checkOneBoundEnsures(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>,
        op: u32, lhsN: u32, rhsN: u32, rep: inout Span<u32>
    ) -> u32 {
        var norm: Span<u32> = Span<u32>(stack: 4)
        if !SpecVerifier.normalizeConstBound(ast, op: op, lhsN: lhsN, rhsN: rhsN, inout norm) {
            return 0
        }
        let effLhs: u32 = norm[0]
        let effRhs: u32 = norm[1]
        let effOp: u32 = norm[2]
        var lv: Span<u64> = Span<u64>(stack: 4)
        var rv: Span<u64> = Span<u64>(stack: 4)
        let lOk: bool = SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: effLhs, depth: 0, inout lv)
        let rOk: bool = SpecVerifier.evalInterval(src, tokens, ast, extra, env, node: effRhs, depth: 0, inout rv)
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
                rep[3] = rep[3] +% 1
            }
            return 0
        }
        SpecVerifier.decideUnprovedBound(op: effOp, lv, c: rv[0] as i64)
    }

    private static fun checkEnsuresExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, exprN: u32, depth: u32, rep: inout Span<u32>
    ) -> u32 {
        if exprN == 0 || depth > 8 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.boolLiteral() {
            if AstArena.nodeAux(ast, exprN) == 0 {
                return 1
            }
            if RupIntervalCert.certifyBound(op: 48, xLo: 1, xHi: 1, c: 1) && rep.count >= 4 {
                rep[3] = rep[3] +% 1
            }
            return 0
        }
        if k != AstKind.binary() {
            return 0
        }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        if op == 66 {
            let e1: u32 = SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, env, exprN: AstArena.nodeA(ast, exprN), depth: depth +% 1, inout rep)
            return e1 +% SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, env, exprN: AstArena.nodeB(ast, exprN), depth: depth +% 1, inout rep)
        }
        SpecVerifier.checkOneBoundEnsures(src, tokens, ast, extra, env, op: op, lhsN: AstArena.nodeA(ast, exprN), rhsN: AstArena.nodeB(ast, exprN), inout rep)
    }

    private static fun seedParamsAndRequires(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, metaOff: usize, specNode: u32, env: inout Span<u64>) {
        let pOff: usize = extra[metaOff] as usize
        let pCnt: usize = extra[metaOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i < extra.count {
                SpecVerifier.bindVar(inout env, k: SpecVerifier.hashTok(src, tokens, AstArena.nodeToken(ast, extra[pOff +% i])), lo: 0, hi: 0, ub: 3)
            }
        }
        let cOff: usize = AstArena.nodeA(ast, specNode) as usize
        let cCnt: usize = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 0 {
                SpecVerifier.applyRequires(src, tokens, ast, exprN: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, inout env)
            }
        }
    }

    /// Formally verifies every `requires` / `ensures` clause attached to `functionNode`.
    pub static fun verifyFunctionSpec(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, rep: inout Span<u32>
    ) -> u32 {
        if (AstArena.nodeAux(ast, functionNode) & 512) == 0 {
            return 0
        }
        let metaOff: usize = AstArena.nodeA(ast, functionNode) as usize
        if metaOff +% 3 >= extra.count || extra[metaOff +% 3] == 0 || AstArena.nodeB(ast, functionNode) == 0 {
            return 0
        }
        let specNode: u32 = extra[metaOff +% 3]
        var env: Span<u64> = Span<u64>(stack: 132)
        env[0] = 0
        SpecVerifier.seedParamsAndRequires(src, tokens, ast, extra, metaOff: metaOff, specNode: specNode, inout env)
        var retInt: Span<u64> = Span<u64>(stack: 4)
        let rrc: u32 = SpecVerifier.evalBodyReturn(src, tokens, ast, extra, blk: AstArena.nodeB(ast, functionNode), depth: 0, inout env, inout retInt)
        if rrc == 1 {
            SpecVerifier.bindVar(inout env, k: 0x0A37_7624, lo: retInt[0] as i64, hi: retInt[1] as i64, ub: retInt[2] as u32)
        }
        var errs: u32 = 0
        let cOff: usize = AstArena.nodeA(ast, specNode) as usize
        let cCnt: usize = AstArena.nodeB(ast, specNode) as usize
        for i in 0..cCnt {
            if cOff +% i < extra.count && AstArena.nodeAux(ast, extra[cOff +% i]) == 1 {
                errs = errs +% SpecVerifier.checkEnsuresExpr(src, tokens, ast, extra, env, exprN: AstArena.nodeA(ast, extra[cOff +% i]), depth: 0, inout rep)
            }
        }
        errs
    }

    /// Walks all top-level and struct-scoped functions in `moduleRoot` and verifies their `spec` contracts.
    pub static fun verifyModuleSpecs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, rep: inout Span<u32>
    ) -> u32 {
        var specErrs: u32 = 0
        let dOff: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                specErrs = specErrs +% SpecVerifier.verifyFunctionSpec(src, tokens, ast, extra, functionNode: d, inout rep)
            } else if dk == AstKind.structDeclaration() {
                let mOff: usize = AstArena.nodeA(ast, d) as usize
                let mCnt: usize = AstArena.nodeB(ast, d) as usize
                for j in 0..mCnt {
                    if mOff +% j < extra.count && AstArena.nodeKind(ast, extra[mOff +% j]) == AstKind.funDeclaration() {
                        specErrs = specErrs +% SpecVerifier.verifyFunctionSpec(src, tokens, ast, extra, functionNode: extra[mOff +% j], inout rep)
                    }
                }
            }
        }
        specErrs
    }
}
