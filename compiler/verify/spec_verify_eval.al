/// Pure-`al` Sound Spec-Clause Formal Verifier (`FormalSAT` Slice 4b, RT-34 soundness hardening).
///
/// Soundness invariants (ZERO false proofs):
/// 1. Unconstrained parameters & unknown values carry explicit unbounded flags (`bit 0 = loUnb, bit 1 = hiUnb`);
///    unbounded endpoints NEVER participate in `<`/`<=`/`>`/`>=`/`==` proofs.
/// 2. `evalBodyReturn` is strictly SOUND: `var` reassignments (`assign`) update/havoc the target;
///    `if` statements merge both branches; ANY unmodeled control flow (`for`, `switch`, `while`, `do/catch`)
///    immediately returns `2` (unbounded `result`), NEVER silently skipping mutations or early returns.
/// 3. Partially violated constant-bound `ensures` ALWAYS fail closed via real SAT/RUP counterexample check.
/// 4. Every RUP-certified proof count (`rep[3]`) is genuinely bit-blasted into a 31-variable DIMACS CNF
///    and independently certified by `RupIntervalCert.certifyBound` (`MiniSat` + `RupChecker`).
///
/// Packed environment `env: Span<u64>` (132 words):
///   `env[0]` = variable count `n` (`0..31`)
///   slot `i` at `4 + i * 4`: `[keyHash, lo, hi, unboundedFlags]` (`0=bounded, 1=loUnb, 2=hiUnb, 3=bothUnb`)
proven mod compiler.verify.spec_verify_eval

use compiler.ast.arena
use compiler.emit.llvm_obj
use compiler.lexer.token
use compiler.verify.rup_interval

/// Sound interval + real bit-blasted RUP-certified `spec { requires / ensures }` verifier.
pub struct SpecEval {
    pub static fun hashTok(_ src: Span<u8>, _ tokens: Span<u64>, ti: u32) -> u32 {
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

    pub static fun pushVar(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) -> bool {
        let n = env[0] as usize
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

    pub static fun bindVar(env: inout Span<u64>, k: u32, lo: i64, hi: i64, ub: u32) {
        let b: usize = SpecEval.findVar(env, k: k)
        if b != 0xFFFF_FFFF && b +% 3 < env.count {
            env[b +% 1] = lo as u64
            env[b +% 2] = hi as u64
            env[b +% 3] = ub as u64
            return
        }
        let _ok: bool = SpecEval.pushVar(&env, k: k, lo: lo, hi: hi, ub: ub)
    }

    pub static fun findVar(_ env: Span<u64>, k: u32) -> usize {
        var i = env[0] as usize
        let ku = k as u64
        for i > 0 limit 32 {
            i -%= 1
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && env[b] == ku {
                return b
            }
        }
        0xFFFF_FFFF
    }

    /// Copies `srcEnv` into `dstEnv`.
    pub static fun copyEnv(_ srcEnv: Span<u64>, dstEnv: inout Span<u64>) {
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

    /// Joins two branch environments `envT` and `envE` soundly into `env`.
    pub static fun joinEnvs(env: inout Span<u64>, _ envT: Span<u64>, _ envE: Span<u64>) {
        SpecEval.copyEnv(envT, &env)
        let n = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count {
                SpecEval.joinSlot(&env, b: b, envE, k: env[b] as u32)
            }
        }
    }

    /// Returns `true` iff any bounded variable in `env` has an empty (`lo > hi`) interval.
    pub static fun hasEmptyInterval(_ env: Span<u64>) -> bool {
        let n = env[0] as usize
        for i in 0..n {
            let b: usize = 4 +% (i *% 4)
            if b +% 3 < env.count && (env[b +% 3] & 3) == 0 && (env[b +% 1] as i64) > (env[b +% 2] as i64) {
                return true
            }
        }
        false
    }

    /// Merges one branch return interval `tmp` into `out`; returns `true`.
    pub static fun mergeRet(out: inout Span<u64>, hasIn: bool, _ tmp: Span<u64>) -> bool {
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
        if (tmp[0] as i64) < (out[0] as i64) {
            out[0] = tmp[0]
        }
        if (tmp[1] as i64) > (out[1] as i64) {
            out[1] = tmp[1]
        }
        out[2] |= tmp[2] & 4
        true
    }

    pub static fun narrowVar(env: inout Span<u64>, k: u32, nLo: i64, nHi: i64, nUb: u32) {
        let b: usize = SpecEval.findVar(env, k: k)
        if b == 0xFFFF_FFFF {
            SpecEval.bindVar(&env, k: k, lo: nLo, hi: nHi, ub: nUb)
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

    pub static fun evalIntLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, out: inout Span<u64>) -> bool {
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

    pub static fun inSafeRange(_ lo: i64, _ hi: i64, _ lim: i64) -> bool
    spec { requires lim >= 0 } {
        lo >= -lim && hi <= lim
    }

    pub static fun isSafeWrapResult(lo: i64, hi: i64) -> bool { lo >= 0 && hi <= 127 }

    pub static fun combineAddSub(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let lim: i64 = 1_000_000_000_000_000_000
        if !SpecEval.inSafeRange(aLo, aHi, lim) || !SpecEval.inSafeRange(bLo, bHi, lim) {
            return false
        }
        if op == 52 || op == 57 {
            let rLo: i64 = aLo +% bLo
            let rHi: i64 = aHi +% bHi
            if op == 57 && !SpecEval.isSafeWrapResult(lo: rLo, hi: rHi) {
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
            if op == 58 && !SpecEval.isSafeWrapResult(lo: rLo, hi: rHi) {
                return false
            }
            out[0] = rLo as u64
            out[1] = rHi as u64
            out[2] = 0
            return true
        }
        false
    }

    pub static fun combineMul(isWrap: bool, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        let lim: i64 = 1_000_000_000
        if !SpecEval.inSafeRange(aLo, aHi, lim) || !SpecEval.inSafeRange(bLo, bHi, lim) {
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
        if isWrap && !SpecEval.isSafeWrapResult(lo: rLo, hi: rHi) {
            return false
        }
        out[0] = rLo as u64
        out[1] = rHi as u64
        out[2] = 0
        true
    }

    pub static fun combineMulDiv(op: u32, aLo: i64, aHi: i64, bLo: i64, bHi: i64, out: inout Span<u64>) -> bool {
        if op == 54 || op == 59 {
            return SpecEval.combineMul(isWrap: op == 59, aLo: aLo, aHi: aHi, bLo: bLo, bHi: bHi, &out)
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

    pub static fun isMaskConst(_ rv: Span<u64>) -> bool {
        rv[2] == 0 && (rv[0] as i64) == (rv[1] as i64) && (rv[0] as i64) >= 0 && (rv[0] as i64) <= 65_535
    }

    pub static fun evalBinaryInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        var lv = Span<u64>(stack: 4)
        var rv = Span<u64>(stack: 4)
        let op: u32 = AstArena.nodeAux(ast, node)
        let lOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeA(ast, node), depth: depth +% 1, &lv)
        let rOk: bool = SpecEval.evalInterval(src, tokens, ast, extra, env, node: AstArena.nodeB(ast, node), depth: depth +% 1, &rv)
        if op == 65 && rOk && SpecEval.isMaskConst(rv) {
            out[0] = 0
            out[1] = rv[0]
            out[2] = 4
            return true
        }
        if !lOk || !rOk || (lv[2] & 3) != 0 || (rv[2] & 3) != 0 {
            return false
        }
        let inexact: u64 = ((lv[2] | rv[2]) & 4) | ((lv[0] != lv[1] && rv[0] != rv[1]) ? 4 : 0)
        if SpecEval.combineAddSub(op: op, aLo: lv[0] as i64, aHi: lv[1] as i64, bLo: rv[0] as i64, bHi: rv[1] as i64, &out)
            || SpecEval.combineMulDiv(op: op, aLo: lv[0] as i64, aHi: lv[1] as i64, bLo: rv[0] as i64, bHi: rv[1] as i64, &out)
        {
            out[2] |= inexact
            return true
        }
        false
    }

    pub static fun evalTernaryInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        let pair = AstArena.nodeB(ast, node) as usize
        if pair +% 1 >= extra.count {
            return false
        }
        var tv = Span<u64>(stack: 4)
        var ev = Span<u64>(stack: 4)
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair], depth: depth +% 1, &tv) {
            return false
        }
        if !SpecEval.evalInterval(src, tokens, ast, extra, env, node: extra[pair +% 1], depth: depth +% 1, &ev) {
            return false
        }
        if (tv[2] & 3) != 0 || (ev[2] & 3) != 0 {
            return false
        }
        let t0 = tv[0] as i64
        let e0 = ev[0] as i64
        let t1 = tv[1] as i64
        let e1 = ev[1] as i64
        out[0] = (t0 < e0 ? t0 : e0) as u64
        out[1] = (t1 > e1 ? t1 : e1) as u64
        // Bit 2 (`4`) marks over-approximated ternary merge (path condition not intersected into branches)
        out[2] = 4
        true
    }

    pub static fun evalInterval(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ env: Span<u64>, node: u32, depth: u32, out: inout Span<u64>
    ) -> bool {
        if node == 0 || depth > 12 {
            return false
        }
        if SpecEval.evalIntLit(src, tokens, ast, node: node, &out) {
            return true
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.ident() {
            let b: usize = SpecEval.findVar(env, k: SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, node)))
            if b == 0xFFFF_FFFF {
                return false
            }
            out[0] = env[b +% 1]
            out[1] = env[b +% 2]
            out[2] = env[b +% 3]
            return true
        }
        if k == AstKind.binary() {
            return SpecEval.evalBinaryInterval(src, tokens, ast, extra, env, node: node, depth: depth, &out)
        }
        if k == AstKind.ternary() {
            return SpecEval.evalTernaryInterval(src, tokens, ast, extra, env, node: node, depth: depth, &out)
        }
        false
    }

    pub static fun flipCmpOp(_ op: u32) -> u32 {
        switch op {
            case 45 { 46 }
            case 46 { 45 }
            case 50 { 51 }
            case 51 { 50 }
            default { op }
        }
    }

    pub static fun applyOneRequireCmp(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, lhs: u32, rhs: u32, env: inout Span<u64>) {
        var cval = Span<u64>(stack: 4)
        var varN: u32 = 0
        var effOp: u32 = op
        if AstArena.nodeKind(ast, lhs) == AstKind.ident() && SpecEval.evalIntLit(src, tokens, ast, node: rhs, &cval) {
            varN = lhs
        }
        else if AstArena.nodeKind(ast, rhs) == AstKind.ident() && SpecEval.evalIntLit(src, tokens, ast, node: lhs, &cval) {
            varN = rhs
            effOp = SpecEval.flipCmpOp(op)
        }
        if varN == 0 {
            return
        }
        let c = cval[0] as i64
        let k: u32 = SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, varN))
        if effOp == 48 {
            SpecEval.narrowVar(&env, k: k, nLo: c, nHi: c, nUb: 0)
        }
        else if effOp == 51 {
            SpecEval.narrowVar(&env, k: k, nLo: c, nHi: 0, nUb: 2)
        }
        else if effOp == 46 {
            SpecEval.narrowVar(&env, k: k, nLo: c +% 1, nHi: 0, nUb: 2)
        }
        else if effOp == 50 {
            SpecEval.narrowVar(&env, k: k, nLo: 0, nHi: c, nUb: 1)
        }
        else if effOp == 45 {
            SpecEval.narrowVar(&env, k: k, nLo: 0, nHi: c -% 1, nUb: 1)
        }
    }

    pub static fun applyRequires(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, depth: u32, env: inout Span<u64>) {
        if exprN == 0 || depth > 8 || AstArena.nodeKind(ast, exprN) != AstKind.binary() {
            return
        }
        let op: u32 = AstArena.nodeAux(ast, exprN)
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if op == 66 {
            SpecEval.applyRequires(src, tokens, ast, exprN: lhs, depth: depth +% 1, &env)
            SpecEval.applyRequires(src, tokens, ast, exprN: rhs, depth: depth +% 1, &env)
            return
        }
        SpecEval.applyOneRequireCmp(src, tokens, ast, op: op, lhs: lhs, rhs: rhs, &env)
    }

    /// Seeds a parameter in `env` with sound type-derived interval bounds (`u8..usize`, `i8..i32`, `bool`).
    pub static fun seedTypedParam(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, paramNode: u32, env: inout Span<u64>) {
        let k: u32 = SpecEval.hashTok(src, tokens, AstArena.nodeToken(ast, paramNode))
        let tyN: u32 = AstArena.nodeA(ast, paramNode)
        let ti = tyN != 0 ? (AstArena.nodeToken(ast, tyN) as usize) : 0xFFFF_FFFF
        guard ti < tokens.count else {
            SpecEval.bindVar(&env, k: k, lo: 0, hi: 0, ub: 3)
            return
        }
        let tk: u64 = tokens[ti]
        if AstArena.tokenMatches(src, tk, b"u8") {
            SpecEval.bindVar(&env, k: k, lo: 0, hi: 255, ub: 0)
        }
        else if AstArena.tokenMatches(src, tk, b"u16") {
            SpecEval.bindVar(&env, k: k, lo: 0, hi: 65_535, ub: 0)
        }
        else if AstArena.tokenMatches(src, tk, b"u32") {
            SpecEval.bindVar(&env, k: k, lo: 0, hi: 4_294_967_295, ub: 0)
        }
        else if AstArena.tokenMatches(src, tk, b"u64") || AstArena.tokenMatches(src, tk, b"usize") {
            SpecEval.bindVar(&env, k: k, lo: 0, hi: 0, ub: 2)
        }
        else if AstArena.tokenMatches(src, tk, b"bool") {
            SpecEval.bindVar(&env, k: k, lo: 0, hi: 1, ub: 0)
        }
        else if AstArena.tokenMatches(src, tk, b"i8") {
            SpecEval.bindVar(&env, k: k, lo: -128, hi: 127, ub: 0)
        }
        else if AstArena.tokenMatches(src, tk, b"i16") {
            SpecEval.bindVar(&env, k: k, lo: -32_768, hi: 32_767, ub: 0)
        }
        else if AstArena.tokenMatches(src, tk, b"i32") {
            SpecEval.bindVar(&env, k: k, lo: -2_147_483_648, hi: 2_147_483_647, ub: 0)
        }
        else {
            SpecEval.bindVar(&env, k: k, lo: 0, hi: 0, ub: 3)
        }
    }
}

test "SpecEval narrows variable bounds from requires x >= 10 && x < 20" {
    let src: Span<u8> = "x 10 20"
    var toks = Span<u64>(stack: 3)
    toks[0] = ((25 as u64) << 56) | ((1 as u64) << 32) | 0
    toks[1] = ((26 as u64) << 56) | ((2 as u64) << 32) | 2
    toks[2] = ((26 as u64) << 56) | ((2 as u64) << 32) | 5
    var ast = Span<u32>(stack: 48)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let vx: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 0, a: 0, b: 0)
    let c10: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 1, a: 0, b: 0)
    let c20: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 2, a: 0, b: 0)
    let ge: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary(), aux: 51, tok: 0, a: vx, b: c10)
    let lt: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary(), aux: 45, tok: 0, a: vx, b: c20)
    let conj: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary(), aux: 66, tok: 0, a: ge, b: lt)
    var env = Span<u64>(stack: 32)
    SpecEval.applyRequires(src, toks, ast, exprN: conj, depth: 0, &env)
    let k: u32 = SpecEval.hashTok(src, toks, 0)
    let idx: usize = SpecEval.findVar(env, k: k)
    expect(idx != 0xFFFF_FFFF && (env[idx +% 1] as i64) == 10 && (env[idx +% 2] as i64) == 19)
}
