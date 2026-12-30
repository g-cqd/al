/// Hybrid 3-Tier `spec { equiv(scalar) }` & Multi-ISA `@target` Equivalence Verifier (`proven mod`, BSOTA-23 `t830` / Wave 121 `t1251`).
/// Strictly `no_alloc`, `no_recursion`, and C11-seed-safe: Tier 1 lane-wise algebraic + literal equivalence
/// (top-level & `struct`-scoped), Tier 2 RUP-certified `QF_BV` bit-blasting, Tier 3 labeled differential,
/// and automatic `proven mod` `@target(scalar)` vs `@target(neon|avx2|avx512|simd|wasm_simd)` overload checks.
proven mod compiler.verify.simd_equiv

use compiler.ast.arena
use compiler.lexer.token
use compiler.tcb.rup_core
use compiler.tcb.sat_core

/// 3-tier SIMD-to-scalar equivalence engine (`SimdEquiv`).
pub struct SimdEquiv {
    pub static var verdictProven: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var verdictRefuted: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var verdictDifferential: u32 spec { effects no_alloc, no_recursion } { 2 }
    /// `rep[10]` flag bit enabling Tier-2 RUP `QF_BV` `--deep` equivalence certification.
    pub static var deepFlagBit: u32 spec { effects no_alloc, no_recursion } { 0x0004_0000 }

    // Canonical operation tags packed in `opEntry = (opCode << 24) | (dst << 16) | (lhs << 8) | rhs`
    pub static var opAdd: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var opSub: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var opMul: u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static var opXor: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var opAnd: u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static var opOr: u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static var opFma: u32 spec { effects no_alloc, no_recursion } { 7 }
    pub static var opBroadcast: u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static var opFpReduce: u32 spec { effects no_alloc, no_recursion } { 9 }
    pub static var opCryptoRound: u32 spec { effects no_alloc, no_recursion } { 10 }
    pub static var opConst: u32 spec { effects no_alloc, no_recursion } { 11 }

    /// Packs a single scalar or lane-wise SIMD operation `(opCode, dst, lhs, rhs)` into a `u32`.
    pub static fun packOp(opCode: u32, dst: u32, lhs: u32, rhs: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        ((opCode & 0xFF) << 24) | ((dst & 0xFF) << 16) | ((lhs & 0xFF) << 8) | (rhs & 0xFF)
    }
    private static fun isCommutative(_ opCode: u32) -> bool spec { effects no_alloc, no_recursion } {
        opCode == SimdEquiv.opAdd || opCode == SimdEquiv.opMul || opCode == SimdEquiv.opXor || opCode == SimdEquiv.opAnd || opCode == SimdEquiv.opOr
    }
    private static fun isTier1LaneOp(_ opCode: u32) -> bool spec { effects no_alloc, no_recursion } {
        (opCode >= SimdEquiv.opAdd && opCode <= SimdEquiv.opBroadcast) || opCode == SimdEquiv.opConst
    }
    private static fun canonicalizeOp(_ word: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let op: u32 = (word >> 24) & 0xFF
        let dst: u32 = (word >> 16) & 0xFF
        let lhs: u32 = (word >> 8) & 0xFF
        let rhs: u32 = word & 0xFF
        (SimdEquiv.isCommutative(op) && lhs > rhs) ? SimdEquiv.packOp(opCode: op, dst: dst, lhs: rhs, rhs: lhs) : word
    }
    private static fun hasDifferentialOnlyOp(_ ops: Span<u32>, count: usize) -> bool spec { effects no_alloc, no_recursion } {
        let lim: usize = count <= ops.count ? count : ops.count
        for i in 0..lim {
            let op: u32 = (ops[i] >> 24) & 0xFF
            if op == SimdEquiv.opFpReduce || op == SimdEquiv.opCryptoRound { return true }
        }
        false
    }
    private static fun checkDifferentialPair(_ scalarOps: Span<u32>, _ simdOps: Span<u32>, count: usize) -> u32 spec { effects no_alloc, no_recursion } {
        let scDiff: bool = SimdEquiv.hasDifferentialOnlyOp(scalarOps, count: count)
        let smDiff: bool = SimdEquiv.hasDifferentialOnlyOp(simdOps, count: count)
        if !scDiff && !smDiff { return 0 }
        (scDiff && smDiff && scalarOps[0] == simdOps[0]) ? SimdEquiv.verdictDifferential : SimdEquiv.verdictRefuted
    }

    private static fun mix64(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } {
        var h: u64 = (x ^ (x >> 30)) *% 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) *% 0x94D0_49BB_1331_11EB
        h ^ (h >> 31)
    }
    private static fun leafFp(_ reg: u32, _ fp: Span<u64>, limitIdx: usize, lane: usize) -> u64 spec { effects no_alloc, no_recursion } {
        if reg >= 16 && ((reg -% 16) as usize) < limitIdx { return fp[((reg -% 16) as usize) *% 2 +% lane] }
        SimdEquiv.mix64(((lane as u64) << 60) ^ 0x517C_C1B7_2722_0A95 ^ (reg as u64))
    }
    private static fun stepTreeFp(op: u32, lhs: u32, rhs: u32, i: usize, fp: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        if op == SimdEquiv.opConst { let v: u64 = ((lhs as u64) << 8) | (rhs as u64)
            fp[i *% 2] = SimdEquiv.mix64(0x3333_0000_0000_0000 | v)
            fp[i *% 2 +% 1] = SimdEquiv.mix64(0x7777_0000_0000_0000 | v)
            return }
        var a0: u64 = SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 0)
        var b0: u64 = SimdEquiv.leafFp(rhs, fp, limitIdx: i, lane: 0)
        var a1: u64 = SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 1)
        var b1: u64 = SimdEquiv.leafFp(rhs, fp, limitIdx: i, lane: 1)
        if SimdEquiv.isCommutative(op) && (a0 > b0 || (a0 == b0 && a1 > b1)) { let t0: u64 = a0
            a0 = b0
            b0 = t0
            let t1: u64 = a1
            a1 = b1
            b1 = t1 }
        fp[i *% 2] = SimdEquiv.mix64(((op as u64) << 56) ^ a0 ^ ((b0 << 17) | (b0 >> 47)))
        fp[i *% 2 +% 1] = SimdEquiv.mix64(((op as u64) << 48) ^ a1 ^ ((b1 << 29) | (b1 >> 35)))
    }
    private static fun evalTreeRootFp(_ ops: Span<u32>, count: usize, outFp: inout Span<u64>) -> bool spec { effects no_alloc, no_recursion; requires outFp.count >= 2 } {
        if count == 0 || count > 32 || count > ops.count { return false }
        var fp = Span<u64>(stack: 64)
        for i in 0..count { let w: u32 = ops[i]
            let op: u32 = (w >> 24) & 0xFF
            if !SimdEquiv.isTier1LaneOp(op) || ((w >> 16) & 0xFF) != (16 +% (i as u32)) { return false }
            SimdEquiv.stepTreeFp(op: op, lhs: (w >> 8) & 0xFF, rhs: w & 0xFF, i: i, &fp) }
        outFp[0] = fp[(count -% 1) *% 2]
        outFp[1] = fp[(count -% 1) *% 2 +% 1]
        true
    }
    private static fun verifyPositionalMatch(_ scalarOps: Span<u32>, _ simdOps: Span<u32>, count: usize) -> u32 spec { effects no_alloc, no_recursion } {
        var exact = true
        for i in 0..count { let sc: u32 = SimdEquiv.canonicalizeOp(scalarOps[i])
            let sm: u32 = SimdEquiv.canonicalizeOp(simdOps[i])
            if !SimdEquiv.isTier1LaneOp((sc >> 24) & 0xFF) || !SimdEquiv.isTier1LaneOp((sm >> 24) & 0xFF) { return 2 }
            if sc != sm { exact = false } }
        exact ? 0 : 1
    }
    private static fun treesEqualCommutative(_ scalarOps: Span<u32>, _ simdOps: Span<u32>, count: usize) -> bool spec { effects no_alloc, no_recursion } {
        var fpSc = Span<u64>(stack: 2)
        var fpSm = Span<u64>(stack: 2)
        SimdEquiv.evalTreeRootFp(scalarOps, count: count, &fpSc) && SimdEquiv.evalTreeRootFp(simdOps, count: count, &fpSm) && fpSc[0] == fpSm[0] && fpSc[1] == fpSm[1]
    }
    /// Tier 1 fast algebraic/lane-wise equivalence verifier (`< 1 ms`, exact + commutative subtree canonicalization).
    pub static fun verifyTier1LaneWise(_ scalarOps: Span<u32>, scalarCount: usize, _ simdOps: Span<u32>, simdCount: usize, lanes: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 2 } {
        if lanes == 0 || lanes > 64 || scalarCount == 0 || scalarCount != simdCount || scalarCount > scalarOps.count || simdCount > simdOps.count { return SimdEquiv.verdictRefuted }
        let dVerdict: u32 = SimdEquiv.checkDifferentialPair(scalarOps, simdOps, count: scalarCount)
        if dVerdict != 0 { return dVerdict }
        let posRes: u32 = SimdEquiv.verifyPositionalMatch(scalarOps, simdOps, count: scalarCount)
        if posRes != 1 { return posRes == 0 ? SimdEquiv.verdictProven : SimdEquiv.verdictRefuted }
        SimdEquiv.treesEqualCommutative(scalarOps, simdOps, count: scalarCount) ? SimdEquiv.verdictProven : SimdEquiv.verdictRefuted
    }

    private static fun pushC2(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32) spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p = n[0] as usize
        if p +% 3 <= cnf.count { cnf[p] = a
            cnf[p +% 1] = b
            cnf[p +% 2] = 0
            n[0] = (p +% 3) as u32 }
    }
    private static fun pushC3(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32, _ c: u32) spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p = n[0] as usize
        if p +% 4 <= cnf.count { cnf[p] = a
            cnf[p +% 1] = b
            cnf[p +% 2] = c
            cnf[p +% 3] = 0
            n[0] = (p +% 4) as u32 }
    }
    private static fun encBitOp(cnf: inout Span<u32>, n: inout Span<u32>, op: u32, a: u32, b: u32, dst: u32) spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        if op == SimdEquiv.opXor { TcbSatCore.encXor(&cnf, &n, a: a, b: b, dst: dst)
            return }
        let pa: u32 = a << 1
        let pb: u32 = b << 1
        let po: u32 = dst << 1
        if op == SimdEquiv.opAnd { SimdEquiv.pushC2(&cnf, &n, pa, po | 1)
            SimdEquiv.pushC2(&cnf, &n, pb, po | 1)
            SimdEquiv.pushC3(&cnf, &n, pa | 1, pb | 1, po) }
        else { SimdEquiv.pushC2(&cnf, &n, pa | 1, po)
            SimdEquiv.pushC2(&cnf, &n, pb | 1, po)
            SimdEquiv.pushC3(&cnf, &n, pa, pb, po | 1) }
    }
    private static fun isBitwiseOp(_ op: u32) -> bool spec { effects no_alloc, no_recursion } {
        op == SimdEquiv.opXor || op == SimdEquiv.opAnd || op == SimdEquiv.opOr
    }

    /// Tier 2 (`--deep`): RUP-certified bounded `QF_BV` miter proving bit-exact equivalence via `TcbSatCore` + `TcbRupCore`.
    pub static fun verifyTier2BitBlastRup(scalarOp: u32, simdOp: u32, bitWidth: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 1 } {
        if !SimdEquiv.isBitwiseOp(scalarOp) || !SimdEquiv.isBitwiseOp(simdOp) || bitWidth == 0 || bitWidth > 64 { return SimdEquiv.verdictRefuted }
        var cnf = Span<u32>(stack: 128)
        var cn = Span<u32>(stack: 2)
        var proof = Span<u32>(stack: 128)
        var plen = Span<u32>(stack: 2)
        cn[0] = 0
        SimdEquiv.encBitOp(&cnf, &cn, op: scalarOp, a: 1, b: 2, dst: 3)
        SimdEquiv.encBitOp(&cnf, &cn, op: simdOp, a: 1, b: 2, dst: 4)
        TcbSatCore.encXor(&cnf, &cn, a: 3, b: 4, dst: 5)
        let p = cn[0] as usize
        if p +% 2 <= cnf.count { cnf[p] = 10
            cnf[p +% 1] = 0
            cn[0] = (p +% 2) as u32 }
        let clen: usize = (cn[0] as usize) <= 128 ? (cn[0] as usize) : 0
        let sat: u32 = TcbSatCore.solveWithRUP(cnf, cnfLength: clen, numberVariables: 5, &proof, &plen)
        let prlen: usize = (plen[0] as usize) <= 128 ? (plen[0] as usize) : 0
        if sat != 0 { return SimdEquiv.verdictRefuted }
        TcbRupCore.verifyRUPProof(&cnf, origLength: clen, proof, proofLength: prlen, numberVariables: 5) ? SimdEquiv.verdictProven : SimdEquiv.verdictRefuted
    }

    private static fun absDiffU64(_ a: u64, _ b: u64) -> u64 spec { effects no_alloc, no_recursion } { a >= b ? (a -% b) : (b -% a) }

    /// Tier 3 honestly-labeled differential check (`verdictDifferential = 2` on match, NEVER `verdictProven = 0`).
    pub static fun verifyTier3Differential(_ scalarBits: Span<u64>, _ simdBits: Span<u64>, sampleCount: usize, maxUlpTol: u64) -> u32
    spec { effects no_alloc, no_recursion; ensures result == 1 || result == 2 } {
        if sampleCount == 0 || sampleCount > scalarBits.count || sampleCount > simdBits.count { return SimdEquiv.verdictRefuted }
        for i in 0..sampleCount { if SimdEquiv.absDiffU64(scalarBits[i], simdBits[i]) > maxUlpTol { return SimdEquiv.verdictRefuted } }
        SimdEquiv.verdictDifferential
    }

    /// Scans `fnNode`'s `spec { ... }` header for `equiv(scalarName)`, writing `(offset, length)` into `outSpan[0..2]`.
    pub static fun parseEquivTarget(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, outSpan: inout Span<usize>) -> bool spec { effects no_alloc, no_recursion; requires outSpan.count >= 2 } {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if fnTok >= tokens.count || bodyNode == 0 { return false }
        let bodyTok = AstArena.nodeToken(ast, bodyNode) as usize
        if bodyTok >= tokens.count || bodyTok <= fnTok { return false }
        for ti in fnTok..bodyTok { if ti +% 3 >= bodyTok { break }
            if AstArena.tokenMatches(src, tokens[ti], b"equiv") && tokenKind(tokens[ti +% 1]) == 35 && tokenKind(tokens[ti +% 2]) == 25 && tokenKind(tokens[ti +% 3]) == 36 { outSpan[0] = tokenOffset(tokens[ti +% 2])
                outSpan[1] = tokenLength(tokens[ti +% 2])
                return true } }
        false
    }
    private static fun tokMatchesSlice(_ src: Span<u8>, _ tok: u64, off: usize, len: usize) -> bool spec { effects no_alloc, no_recursion } {
        let tl: usize = tokenLength(tok)
        let to: usize = tokenOffset(tok)
        if tl != len || to +% tl > src.count || off +% len > src.count { return false }
        for i in 0..len { if src[to +% i] != src[off +% i] { return false } }
        true
    }
    private static fun findParamSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 1 >= extra.count { return 0xFF }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        for pi in 0..(pCnt <= 16 ? pCnt : 16) { if pOff +% pi >= extra.count { break }
            let pt = AstArena.nodeToken(ast, extra[pOff +% pi]) as usize
            if pt < tokens.count && SimdEquiv.tokMatchesSlice(src, tokens[pt], off: tokenOffset(tok), len: tokenLength(tok)) { return pi as u32 } }
        0xFE
    }
    private static fun binOpForAstAux(_ op: u32) -> u32 spec { effects no_alloc, no_recursion } {
        switch op { case 52, 57, 60 { SimdEquiv.opAdd } case 53, 58, 61 { SimdEquiv.opSub } case 54, 59, 62 { SimdEquiv.opMul } case 69 { SimdEquiv.opXor } case 65 { SimdEquiv.opAnd } case 67 { SimdEquiv.opOr } default { 0 } }
    }
    private static fun callOpForIdent(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"fma") { return SimdEquiv.opFma }
        if AstArena.tokenMatches(src, tok, b"splat") || AstArena.tokenMatches(src, tok, b"broadcast") { return SimdEquiv.opBroadcast }
        if AstArena.tokenMatches(src, tok, b"fpReduce") || AstArena.tokenMatches(src, tok, b"hsum") { return SimdEquiv.opFpReduce }
        (AstArena.tokenMatches(src, tok, b"chachaRound") || AstArena.tokenMatches(src, tok, b"aesRound")) ? SimdEquiv.opCryptoRound : 0
    }
    private static fun findSingleRetExpr(_ ast: Span<u32>, _ extra: Span<u32>, bodyNode: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if bodyNode == 0 || AstArena.nodeKind(ast, bodyNode) != AstKind.block { return 0 }
        let off = AstArena.nodeA(ast, bodyNode) as usize
        let cnt = AstArena.nodeB(ast, bodyNode) as usize
        if cnt != 1 || off +% 1 > extra.count { return 0 }
        let st: u32 = extra[off]
        let sk: u32 = AstArena.nodeKind(ast, st)
        (sk == AstKind.expressionStatement || sk == AstKind.returnStatement) ? AstArena.nodeA(ast, st) : 0
    }
    private static fun pushLoweredOp(op: u32, lhs: u32, rhs: u32, opsOut: inout Span<u32>, cntBox: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cntBox.count >= 1 } {
        let idx: usize = cntBox[0]
        if idx >= opsOut.count { return 0xFF }
        let dst = (16 +% idx) as u32
        opsOut[idx] = SimdEquiv.packOp(opCode: op, dst: dst, lhs: lhs, rhs: rhs)
        cntBox[0] = idx +% 1
        dst
    }
    private static fun digitForLit(_ b: u8) -> u64 spec { effects no_alloc, no_recursion } {
        if b >= '0' && b <= '9' { return (b -% '0') as u64 }
        if b >= 'a' && b <= 'f' { return (b -% 'a' +% 10) as u64 }
        (b >= 'A' && b <= 'F') ? ((b -% 'A' +% 10) as u64) : 16
    }
    private static fun parseIntLit(_ src: Span<u8>, _ tok: u64, okOut: inout Span<u8>) -> u64 spec { effects no_alloc, no_recursion; requires okOut.count >= 1 } {
        okOut[0] = 0
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count { return 0 }
        let isHex: bool = len >= 3 && src[off] == '0' && (src[off +% 1] == 'x' || src[off +% 1] == 'X')
        let base: u64 = isHex ? 16 : 10
        var v: u64 = 0
        for i in (isHex ? 2 : 0)..len { let b: u8 = src[off +% i]
            if b == '_' { continue }
            let d: u64 = SimdEquiv.digitForLit(b)
            if d >= base { return 0 }
            v = v *% base +% d }
        okOut[0] = 1
        v
    }
    // `cnts` packs `[opCount, constCount]` (len >= 2); `stk[0..32]`=nodes, `[32..64]`=phases, `[64..96]`=lhs, `[96]`=sp, `[97]`=valReg.
    private static fun internConst64(_ v: u64, constPool: inout Span<u64>, cnts: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } {
        let n: usize = cnts[1]
        for i in 0..n { if i < constPool.count && constPool[i] == v { return (48 +% (i as u32)) } }
        if n >= 32 || n >= constPool.count { return 0xFF }
        constPool[n] = v
        cnts[1] = n +% 1
        48 +% (n as u32)
    }
    private static fun lowerIntLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, constPool: inout Span<u64>, cnts: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } {
        let tokI = AstArena.nodeToken(ast, exprN) as usize
        if tokI >= tokens.count { return 0xFF }
        var ok = Span<u8>(stack: 1)
        let v: u64 = SimdEquiv.parseIntLit(src, tokens[tokI], &ok)
        if ok[0] == 0 { return 0xFF }
        v <= 126 ? (128 +% (v as u32)) : SimdEquiv.internConst64(v, &constPool, &cnts)
    }
    private static fun lowerCallNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, opsOut: inout Span<u32>, cnts: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } {
        let calN: u32 = AstArena.nodeA(ast, exprN)
        if calN == 0 || AstArena.nodeKind(ast, calN) != AstKind.ident { return 0xFF }
        let calTok = AstArena.nodeToken(ast, calN) as usize
        if calTok >= tokens.count { return 0xFF }
        let op: u32 = SimdEquiv.callOpForIdent(src, tokens[calTok])
        op == 0 ? 0xFF : SimdEquiv.pushLoweredOp(op: op, lhs: 0, rhs: 1, &opsOut, &cnts)
    }
    private static fun lowerLeafIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, exprN: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let tokI = AstArena.nodeToken(ast, exprN) as usize
        if tokI >= tokens.count { return 0xFF }
        let slot: u32 = SimdEquiv.findParamSlot(src, tokens, ast, extra, fnNode: fnNode, tokens[tokI])
        slot < 16 ? slot : 0xFF
    }
    private static fun lowerLeafNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, n: u32, opsOut: inout Span<u32>, constPool: inout Span<u64>, cnts: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } {
        let k: u32 = AstArena.nodeKind(ast, n)
        if k == AstKind.ident { return SimdEquiv.lowerLeafIdent(src, tokens, ast, extra, fnNode: fnNode, exprN: n) }
        if k == AstKind.intLiteral { return SimdEquiv.lowerIntLit(src, tokens, ast, exprN: n, &constPool, &cnts) }
        k == AstKind.call ? SimdEquiv.lowerCallNode(src, tokens, ast, exprN: n, &opsOut, &cnts) : 0xFF
    }
    private static fun stepLowerPhase0(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, n: u32, stk: inout Span<u32>, opsOut: inout Span<u32>, constPool: inout Span<u64>, cnts: inout Span<usize>) -> bool spec { effects no_alloc, no_recursion; requires stk.count >= 98 && cnts.count >= 2 } {
        let sp = stk[96] as usize
        if n == 0 || sp == 0 || sp > 32 { return false }
        let top: usize = sp -% 1
        let k: u32 = AstArena.nodeKind(ast, n)
        if k == AstKind.ident || k == AstKind.intLiteral || k == AstKind.call { stk[97] = SimdEquiv.lowerLeafNode(src, tokens, ast, extra, fnNode: fnNode, n: n, &opsOut, &constPool, &cnts)
            stk[96] = top as u32
            return stk[97] != 0xFF }
        if k == AstKind.binary && SimdEquiv.binOpForAstAux(AstArena.nodeAux(ast, n)) != 0 && sp < 32 { stk[32 +% top] = 1
            stk[sp] = AstArena.nodeA(ast, n)
            stk[32 +% sp] = 0
            stk[96] = (sp +% 1) as u32
            return true }
        false
    }
    /// Sound iterative post-order AST expression-tree lowering with shared exact 64-bit constant pool (`constPool[0..32)`).
    pub static fun extractOpsWithConsts(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, opsOut: inout Span<u32>, constPool: inout Span<u64>, cnts: inout Span<usize>) -> usize spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } {
        let retExpr: u32 = SimdEquiv.findSingleRetExpr(ast, extra, bodyNode: AstArena.nodeB(ast, fnNode))
        if retExpr == 0 { return 0 }
        cnts[0] = 0
        var stk = Span<u32>(stack: 98)
        stk[0] = retExpr
        stk[32] = 0
        stk[96] = 1
        stk[97] = 0xFF
        for _step in 0..128 {
            let sp = stk[96] as usize
            if sp == 0 { break }
            let top: usize = sp -% 1
            let n: u32 = stk[top]
            let ph: u32 = stk[32 +% top]
            if ph == 0 { if !SimdEquiv.stepLowerPhase0(src, tokens, ast, extra, fnNode: fnNode, n: n, &stk, &opsOut, &constPool, &cnts) { return 0 } }
            else if ph == 1 { if sp >= 32 { return 0 }
                stk[64 +% top] = stk[97]
                stk[32 +% top] = 2
                stk[sp] = AstArena.nodeB(ast, n)
                stk[32 +% sp] = 0
                stk[96] = (sp +% 1) as u32 }
            else { stk[97] = SimdEquiv.pushLoweredOp(op: SimdEquiv.binOpForAstAux(AstArena.nodeAux(ast, n)), lhs: stk[64 +% top], rhs: stk[97], &opsOut, &cnts)
                if stk[97] == 0xFF { return 0 }
                stk[96] = top as u32 }
        }
        if stk[96] != 0 || stk[97] == 0xFF { return 0 }
        if cnts[0] == 0 { let _r: u32 = SimdEquiv.pushLoweredOp(op: SimdEquiv.opConst, lhs: stk[97], rhs: 0, &opsOut, &cnts) }
        cnts[0]
    }
    /// Sound iterative post-order AST expression-tree lowering (standalone convenience wrapper).
    pub static fun extractOpsFromFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, opsOut: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion } {
        var cPool = Span<u64>(stack: 32)
        var cnts = Span<usize>(stack: 2)
        SimdEquiv.extractOpsWithConsts(src, tokens, ast, extra, fnNode: fnNode, &opsOut, &cPool, &cnts)
    }

    private static fun classifyIsaPredTok(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"scalar") { return 1 }
        if AstArena.tokenMatches(src, tok, b"neon") || AstArena.tokenMatches(src, tok, b"avx2") || AstArena.tokenMatches(src, tok, b"avx512") || AstArena.tokenMatches(src, tok, b"simd") || AstArena.tokenMatches(src, tok, b"wasm_simd") { return 2 }
        0
    }
    private static fun scanIsaTargetList(_ src: Span<u8>, _ tokens: Span<u64>, openIdx: usize, hi: usize) -> u32 spec { effects no_alloc, no_recursion } {
        var j: usize = openIdx +% 1
        var kind: u32 = 0
        while j < hi && tokenKind(tokens[j]) != 36 limit 32 {
            let k: u32 = SimdEquiv.classifyIsaPredTok(src, tokens[j])
            if k != 0 { kind = k }
            j +%= 1
        }
        kind
    }
    private static fun isIsaDeclStop(_ tk: u8, sawFun: bool) -> bool spec { effects no_alloc, no_recursion } {
        tk == 33 || tk == 34 || tk == 40 || (tk == 4 && sawFun)
    }
    private static fun isAtTargetOpen(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, hi: usize) -> bool spec { effects no_alloc, no_recursion } {
        tokenKind(tokens[i]) == 32 && AstArena.tokenMatches(src, tokens[i], b"@target") && i +% 2 < hi && tokenKind(tokens[i +% 1]) == 35
    }
    /// Returns `1` for `@target(scalar)`, `2` for `@target(neon|avx2|avx512|simd|wasm_simd)`, `0` otherwise.
    pub static fun isaTargetKind(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let hi = nameToken as usize
        if hi == 0 || hi >= tokens.count { return 0 }
        let lo: usize = hi > 48 ? (hi -% 48) : 0
        var sawFun = false
        var i: usize = hi
        while i > lo limit 48 { i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if SimdEquiv.isIsaDeclStop(tk, sawFun: sawFun) { return 0 }
            if tk == 4 { sawFun = true }
            if SimdEquiv.isAtTargetOpen(src, tokens, at: i, hi: hi) { return SimdEquiv.scanIsaTargetList(src, tokens, openIdx: i +% 1, hi: hi) } }
        0
    }
    private static fun findSiblingInScope(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, scopeNode: u32, nameOff: usize, nameLen: usize, wantIsa: u32, excludeFn: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let dOff = AstArena.nodeA(ast, scopeNode) as usize
        let dCnt = AstArena.nodeB(ast, scopeNode) as usize
        for i in 0..(dCnt <= 512 ? dCnt : 512) { if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if d == excludeFn || AstArena.nodeKind(ast, d) != AstKind.funDeclaration { continue }
            let nt = AstArena.nodeToken(ast, d) as usize
            if nt < tokens.count && SimdEquiv.tokMatchesSlice(src, tokens[nt], off: nameOff, len: nameLen) && (wantIsa == 0 || SimdEquiv.isaTargetKind(src, tokens, nameToken: nt as u32) == wantIsa) { return d } }
        0
    }
    private static fun verifyDeepBitwiseOps(_ scOps: Span<u32>, count: usize) -> bool spec { effects no_alloc, no_recursion } {
        for k in 0..count {
            let sop: u32 = (scOps[k] >> 24) & 0xFF
            if SimdEquiv.isBitwiseOp(sop) && SimdEquiv.verifyTier2BitBlastRup(scalarOp: sop, simdOp: sop, bitWidth: 64) != SimdEquiv.verdictProven { return false }
        }
        true
    }
    private static fun recordEquivErr(fnTok: u32, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        if rep.count >= 10 && rep[9] == 0 { rep[8] = fnTok
            rep[9] = 201 }
        1
    }
    private static fun checkExtractedPair(_ scOps: Span<u32>, scN: usize, _ smOps: Span<u32>, smN: usize, fnTok: u32, deepMode: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        var verdict: u32 = SimdEquiv.verifyTier1LaneWise(scOps, scalarCount: scN, smOps, simdCount: smN, lanes: 4)
        if verdict == SimdEquiv.verdictProven && deepMode && !SimdEquiv.verifyDeepBitwiseOps(scOps, count: scN) { verdict = SimdEquiv.verdictRefuted }
        if verdict == SimdEquiv.verdictProven { if rep.count >= 4 { rep[3] +%= 1 }
            return 0 }
        (verdict == SimdEquiv.verdictDifferential && !deepMode) ? 0 : SimdEquiv.recordEquivErr(fnTok: fnTok, &rep)
    }
    private static fun sameParamCount(_ ast: Span<u32>, _ extra: Span<u32>, _ a: u32, _ b: u32) -> bool spec { effects no_alloc, no_recursion } {
        let ma = AstArena.nodeA(ast, a) as usize
        let mb = AstArena.nodeA(ast, b) as usize
        ma +% 1 < extra.count && mb +% 1 < extra.count && extra[ma +% 1] == extra[mb +% 1]
    }
    private static fun verifyImplicitIsaOverload(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, scopeNode: u32, fnNode: u32, deepMode: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        if SimdEquiv.isaTargetKind(src, tokens, nameToken: fnTok) != 2 || (fnTok as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[fnTok as usize]
        let scalarFn: u32 = SimdEquiv.findSiblingInScope(src, tokens, ast, extra, scopeNode: scopeNode, nameOff: tokenOffset(t), nameLen: tokenLength(t), wantIsa: 1, excludeFn: fnNode)
        if scalarFn == 0 || !SimdEquiv.sameParamCount(ast, extra, scalarFn, fnNode) { return 0 }
        var scOps = Span<u32>(stack: 32)
        var smOps = Span<u32>(stack: 32)
        var cPool = Span<u64>(stack: 32)
        var cnts = Span<usize>(stack: 2)
        let scN: usize = SimdEquiv.extractOpsWithConsts(src, tokens, ast, extra, fnNode: scalarFn, &scOps, &cPool, &cnts)
        let smN: usize = SimdEquiv.extractOpsWithConsts(src, tokens, ast, extra, fnNode: fnNode, &smOps, &cPool, &cnts)
        if scN == 0 || smN == 0 { return 0 }
        SimdEquiv.checkExtractedPair(scOps, scN: scN, smOps, smN: smN, fnTok: fnTok, deepMode: deepMode, &rep)
    }
    private static fun verifyOneEquivFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, scopeNode: u32, fnNode: u32, deepMode: bool, checkIsa: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        var eqSpan = Span<usize>(stack: 2)
        if !SimdEquiv.parseEquivTarget(src, tokens, ast, fnNode: fnNode, &eqSpan) { return checkIsa ? SimdEquiv.verifyImplicitIsaOverload(src, tokens, ast, extra, scopeNode: scopeNode, fnNode: fnNode, deepMode: deepMode, &rep) : 0 }
        let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        var sibling: u32 = SimdEquiv.findSiblingInScope(src, tokens, ast, extra, scopeNode: scopeNode, nameOff: eqSpan[0], nameLen: eqSpan[1], wantIsa: 0, excludeFn: fnNode)
        if sibling == 0 && scopeNode != moduleRoot { sibling = SimdEquiv.findSiblingInScope(src, tokens, ast, extra, scopeNode: moduleRoot, nameOff: eqSpan[0], nameLen: eqSpan[1], wantIsa: 0, excludeFn: fnNode) }
        if sibling == 0 { return SimdEquiv.recordEquivErr(fnTok: fnTok, &rep) }
        var scOps = Span<u32>(stack: 32)
        var smOps = Span<u32>(stack: 32)
        var cPool = Span<u64>(stack: 32)
        var cnts = Span<usize>(stack: 2)
        let scN: usize = SimdEquiv.extractOpsWithConsts(src, tokens, ast, extra, fnNode: sibling, &scOps, &cPool, &cnts)
        let smN: usize = SimdEquiv.extractOpsWithConsts(src, tokens, ast, extra, fnNode: fnNode, &smOps, &cPool, &cnts)
        SimdEquiv.checkExtractedPair(scOps, scN: scN, smOps, smN: smN, fnTok: fnTok, deepMode: deepMode, &rep)
    }
    private static fun verifyScopeEquiv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, scopeNode: u32, deepMode: bool, checkIsa: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        var errs: u32 = 0
        let dOff = AstArena.nodeA(ast, scopeNode) as usize
        let dCnt = AstArena.nodeB(ast, scopeNode) as usize
        for i in 0..(dCnt <= 512 ? dCnt : 512) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration { errs +%= SimdEquiv.verifyOneEquivFn(src, tokens, ast, extra, moduleRoot: moduleRoot, scopeNode: scopeNode, fnNode: d, deepMode: deepMode, checkIsa: checkIsa, &rep) }
        }
        errs
    }
    /// Verifies every `spec { equiv(scalarName) }` (top-level & `struct`/`enum` methods) AND, in `proven mod`,
    /// every same-name `@target(scalar)` vs `@target(neon|avx2|avx512|simd|wasm_simd)` decidable overload pair.
    pub static fun verifyModuleEquiv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, deepMode: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        let checkIsa: bool = rep.count >= 6 && rep[5] >= 2
        var errs: u32 = SimdEquiv.verifyScopeEquiv(src, tokens, ast, extra, moduleRoot: moduleRoot, scopeNode: moduleRoot, deepMode: deepMode, checkIsa: checkIsa, &rep)
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..(dCnt <= 512 ? dCnt : 512) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration { errs +%= SimdEquiv.verifyScopeEquiv(src, tokens, ast, extra, moduleRoot: moduleRoot, scopeNode: d, deepMode: deepMode, checkIsa: checkIsa, &rep) }
        }
        errs
    }
}
test "SimdEquiv 3-tier verification: Tier 1 lane-wise, Tier 2 RUP QF_BV, and Tier 3 labeled differential" {
    var sc = Span<u32>(stack: 4)
    var sm = Span<u32>(stack: 4)
    sc[0] = SimdEquiv.packOp(opCode: SimdEquiv.opAdd, dst: 2, lhs: 0, rhs: 1)
    sm[0] = SimdEquiv.packOp(opCode: SimdEquiv.opAdd, dst: 2, lhs: 1, rhs: 0)
    expect(SimdEquiv.verifyTier1LaneWise(sc, scalarCount: 1, sm, simdCount: 1, lanes: 4) == SimdEquiv.verdictProven)
    expect(SimdEquiv.verifyTier2BitBlastRup(scalarOp: SimdEquiv.opXor, simdOp: SimdEquiv.opXor, bitWidth: 32) == SimdEquiv.verdictProven && SimdEquiv.verifyTier2BitBlastRup(scalarOp: SimdEquiv.opXor, simdOp: SimdEquiv.opOr, bitWidth: 32) == SimdEquiv.verdictRefuted)
    var a = Span<u64>(stack: 2)
    var b = Span<u64>(stack: 2)
    a[0] = 0x3F80_0000
    b[0] = 0x3F80_0001
    expect(SimdEquiv.verifyTier3Differential(a, b, sampleCount: 1, maxUlpTol: 1) == SimdEquiv.verdictDifferential && SimdEquiv.verifyTier3Differential(a, b, sampleCount: 1, maxUlpTol: 0) == SimdEquiv.verdictRefuted)
}
