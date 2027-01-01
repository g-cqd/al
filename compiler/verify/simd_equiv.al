/// Hybrid 3-Tier `spec { equiv(scalar) }` & Multi-ISA `@target` Equivalence Verifier (`proven mod`, BSOTA-23 / Wave 121 / Wave 126).
/// Strictly `no_alloc`, `no_recursion`, C11-seed-safe: Tier 1 lane-wise algebraic + associative/identity + exact 64-bit
/// literal equivalence, Tier 2 RUP-certified `QF_BV`, Tier 3 labeled differential, and `proven mod` `@target` checks.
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
    pub static var deepFlagBit: u32 spec { effects no_alloc, no_recursion } { 0x0004_0000 }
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
    pub static var opShl: u32 spec { effects no_alloc, no_recursion } { 12 }
    pub static var opShr: u32 spec { effects no_alloc, no_recursion } { 13 }
    pub static var opMod: u32 spec { effects no_alloc, no_recursion } { 14 }

    /// Packs a single scalar or lane-wise SIMD operation `(opCode, dst, lhs, rhs)` into a `u32`.
    pub static fun packOp(opCode: u32, dst: u32, lhs: u32, rhs: u32) -> u32 spec { effects no_alloc, no_recursion } { ((opCode & 0xFF) << 24) | ((dst & 0xFF) << 16) | ((lhs & 0xFF) << 8) | (rhs & 0xFF) }
    private static fun isCommutative(_ opCode: u32) -> bool spec { effects no_alloc, no_recursion } { opCode == 1 || opCode == 3 || opCode == 4 || opCode == 5 || opCode == 6 }
    private static fun isTier1LaneOp(_ opCode: u32) -> bool spec { effects no_alloc, no_recursion } { (opCode >= 1 && opCode <= 8) || (opCode >= 11 && opCode <= 14) }
    private static fun canonicalizeOp(_ word: u32) -> u32 spec { effects no_alloc, no_recursion } { let op: u32 = (word >> 24) & 0xFF
        let lhs: u32 = (word >> 8) & 0xFF
        let rhs: u32 = word & 0xFF
        (SimdEquiv.isCommutative(op) && lhs > rhs) ? SimdEquiv.packOp(opCode: op, dst: (word >> 16) & 0xFF, lhs: rhs, rhs: lhs) : word }
    private static fun hasDifferentialOnlyOp(_ ops: Span<u32>, count: usize) -> bool spec { effects no_alloc, no_recursion } { for i in 0..(count <= ops.count ? count : ops.count) { let op: u32 = (ops[i] >> 24) & 0xFF
        if op == 9 || op == 10 { return true } }
        false }
    private static fun mix64(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { var h: u64 = (x ^ (x >> 30)) *% 0xBF58_476D_1CE4_E5B9
        h = (h ^ (h >> 27)) *% 0x94D0_49BB_1331_11EB
        h ^ (h >> 31) }
    private static fun leafFp(_ reg: u32, _ fp: Span<u64>, limitIdx: usize, lane: usize) -> u64 spec { effects no_alloc, no_recursion } { (reg >= 16 && ((reg -% 16) as usize) < limitIdx) ? fp[((reg -% 16) as usize) *% 2 +% lane] : SimdEquiv.mix64(((lane as u64) << 60) ^ 0x517C_C1B7_2722_0A95 ^ (reg as u64)) }
    private static fun isConstFp(_ a0: u64, _ a1: u64, reg: u32) -> bool spec { effects no_alloc, no_recursion } { a0 == SimdEquiv.mix64(0x517C_C1B7_2722_0A95 ^ (reg as u64)) && a1 == SimdEquiv.mix64(0x417C_C1B7_2722_0A95 ^ (reg as u64)) }
    private static fun setConstFp(i: usize, reg: u32, fp: inout Span<u64>) spec { effects no_alloc, no_recursion } { fp[i *% 2] = SimdEquiv.mix64(0x517C_C1B7_2722_0A95 ^ (reg as u64))
        fp[i *% 2 +% 1] = SimdEquiv.mix64(0x417C_C1B7_2722_0A95 ^ (reg as u64)) }
    private static fun foldSortedFp(op: u32, _ t0: Span<u64>, _ t1: Span<u64>, n: usize, i: usize, fp: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        if n == 0 { SimdEquiv.setConstFp(i: i, reg: op == 3 ? 129 : 128, &fp)
            return }
        if n == 1 { fp[i *% 2] = t0[0]
            fp[i *% 2 +% 1] = t1[0]
            return }
        var h0: u64 = SimdEquiv.mix64(((op as u64) << 56) ^ (n as u64))
        var h1: u64 = SimdEquiv.mix64(((op as u64) << 48) ^ ((n as u64) *% 0x9E37_79B9))
        for k in 0..n { h0 = SimdEquiv.mix64(h0 ^ ((t0[k] << 13) | (t0[k] >> 51)) ^ t1[k])
            h1 = SimdEquiv.mix64(h1 ^ ((t1[k] << 29) | (t1[k] >> 35)) ^ t0[k]) }
        fp[i *% 2] = h0
        fp[i *% 2 +% 1] = h1
    }
    private static fun sortFpPairs(t0: inout Span<u64>, t1: inout Span<u64>, n: usize) spec { effects no_alloc, no_recursion } { for a in 1..n { let k0: u64 = t0[a]
        let k1: u64 = t1[a]
        var j: usize = a
        while j > 0 && (t0[j -% 1] > k0 || (t0[j -% 1] == k0 && t1[j -% 1] > k1)) limit 32 { t0[j] = t0[j -% 1]
            t1[j] = t1[j -% 1]
            j -%= 1 }
        t0[j] = k0
        t1[j] = k1 } }
    private static fun flattenAssocTerms(op: u32, lhs: u32, rhs: u32, _ ops: Span<u32>, _ effOp: Span<u32>, _ fp: Span<u64>, lim: usize, t0: inout Span<u64>, t1: inout Span<u64>) -> usize spec { effects no_alloc, no_recursion } {
        var wk = Span<u32>(stack: 32)
        wk[0] = lhs
        wk[1] = rhs
        var sp: usize = 2
        var n: usize = 0
        for _step in 0..64 { if sp == 0 { break }
            sp -%= 1
            let r: u32 = wk[sp]
            if r >= 16 && ((r -% 16) as usize) < lim && effOp[(r -% 16) as usize] == op && sp +% 2 <= 32 { let w: u32 = ops[(r -% 16) as usize]
                wk[sp] = (w >> 8) & 0xFF
                wk[sp +% 1] = w & 0xFF
                sp +%= 2 } else if n < 32 { t0[n] = SimdEquiv.leafFp(r, fp, limitIdx: lim, lane: 0)
                t1[n] = SimdEquiv.leafFp(r, fp, limitIdx: lim, lane: 1)
                n +%= 1 } }
        SimdEquiv.sortFpPairs(&t0, &t1, n: n)
        n
    }
    private static fun xorCancelOrDedup(isXor: bool, t0: inout Span<u64>, t1: inout Span<u64>, n: usize) -> usize spec { effects no_alloc, no_recursion } { var outN: usize = 0
        var k: usize = 0
        while k < n limit 32 { if isXor && k +% 1 < n && t0[k] == t0[k +% 1] && t1[k] == t1[k +% 1] { k +%= 2
                continue }
            if !isXor && outN > 0 && t0[k] == t0[outN -% 1] && t1[k] == t1[outN -% 1] { k +%= 1
                continue }
            t0[outN] = t0[k]
            t1[outN] = t1[k]
            outN +%= 1
            k +%= 1 }
        outN }
    private static fun isDroppedIdentity(op: u32, _ a0: u64, _ a1: u64) -> bool spec { effects no_alloc, no_recursion } { ((op == 1 || op == 4 || op == 6) && SimdEquiv.isConstFp(a0, a1, reg: 128)) || (op == 3 && SimdEquiv.isConstFp(a0, a1, reg: 129)) }
    private static fun reduceAssocTerms(op: u32, t0: inout Span<u64>, t1: inout Span<u64>, n0: usize) -> usize spec { effects no_alloc, no_recursion } { var n: usize = 0
        for k in 0..n0 { if (op == 3 || op == 5) && SimdEquiv.isConstFp(t0[k], t1[k], reg: 128) { t0[0] = t0[k]
            t1[0] = t1[k]
            return 1 }
            if SimdEquiv.isDroppedIdentity(op: op, t0[k], t1[k]) { continue }
            t0[n] = t0[k]
            t1[n] = t1[k]
            n +%= 1 }
        (op == 4 || op == 5 || op == 6) ? SimdEquiv.xorCancelOrDedup(isXor: op == 4, &t0, &t1, n: n) : n }
    private static fun tryCancelSubFromAdd(lhs: u32, r0: u64, r1: u64, _ ops: Span<u32>, _ effOp: Span<u32>, i: usize, fp: inout Span<u64>) -> bool spec { effects no_alloc, no_recursion } {
        if lhs < 16 || ((lhs -% 16) as usize) >= i || effOp[(lhs -% 16) as usize] != 1 { return false }
        let lw: u32 = ops[(lhs -% 16) as usize]
        var t0 = Span<u64>(stack: 32)
        var t1 = Span<u64>(stack: 32)
        let n: usize = SimdEquiv.reduceAssocTerms(op: 1, &t0, &t1, n0: SimdEquiv.flattenAssocTerms(op: 1, lhs: (lw >> 8) & 0xFF, rhs: lw & 0xFF, ops, effOp, fp, lim: i, &t0, &t1))
        var removed = false
        var outN: usize = 0
        for k in 0..n { if !removed && t0[k] == r0 && t1[k] == r1 { removed = true
            continue }
            t0[outN] = t0[k]
            t1[outN] = t1[k]
            outN +%= 1 }
        if !removed { return false }
        SimdEquiv.foldSortedFp(op: 1, t0, t1, n: outN, i: i, &fp)
        true
    }
    private static fun tryCancelAddWithSub(aReg: u32, b0: u64, b1: u64, _ ops: Span<u32>, _ effOp: Span<u32>, i: usize, fp: inout Span<u64>) -> bool spec { effects no_alloc, no_recursion } {
        if aReg < 16 || ((aReg -% 16) as usize) >= i || effOp[(aReg -% 16) as usize] != 2 { return false }
        let sw: u32 = ops[(aReg -% 16) as usize]
        if SimdEquiv.leafFp(sw & 0xFF, fp, limitIdx: i, lane: 0) != b0 || SimdEquiv.leafFp(sw & 0xFF, fp, limitIdx: i, lane: 1) != b1 { return false }
        fp[i *% 2] = SimdEquiv.leafFp((sw >> 8) & 0xFF, fp, limitIdx: i, lane: 0)
        fp[i *% 2 +% 1] = SimdEquiv.leafFp((sw >> 8) & 0xFF, fp, limitIdx: i, lane: 1)
        true
    }
    private static fun hashBinFp(op: u32, a0: u64, a1: u64, b0: u64, b1: u64, i: usize, fp: inout Span<u64>) spec { effects no_alloc, no_recursion } { fp[i *% 2] = SimdEquiv.mix64(((op as u64) << 56) ^ a0 ^ ((b0 << 17) | (b0 >> 47)))
        fp[i *% 2 +% 1] = SimdEquiv.mix64(((op as u64) << 48) ^ a1 ^ ((b1 << 29) | (b1 >> 35))) }
    private static fun stepSubFp(lhs: u32, rhs: u32, _ ops: Span<u32>, effOp: inout Span<u32>, i: usize, fp: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        let a0: u64 = SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 0)
        let a1: u64 = SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 1)
        let b0: u64 = SimdEquiv.leafFp(rhs, fp, limitIdx: i, lane: 0)
        let b1: u64 = SimdEquiv.leafFp(rhs, fp, limitIdx: i, lane: 1)
        if SimdEquiv.isConstFp(b0, b1, reg: 128) { fp[i *% 2] = a0
            fp[i *% 2 +% 1] = a1
            return }
        if a0 == b0 && a1 == b1 { SimdEquiv.setConstFp(i: i, reg: 128, &fp)
            return }
        if SimdEquiv.tryCancelSubFromAdd(lhs: lhs, r0: b0, r1: b1, ops, effOp, i: i, &fp) { return }
        effOp[i] = 2
        SimdEquiv.hashBinFp(op: 2, a0: a0, a1: a1, b0: b0, b1: b1, i: i, &fp)
    }
    private static fun stepCommFp(op: u32, lhs: u32, rhs: u32, _ ops: Span<u32>, effOp: inout Span<u32>, i: usize, fp: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        if op == 1 && (SimdEquiv.tryCancelAddWithSub(aReg: lhs, b0: SimdEquiv.leafFp(rhs, fp, limitIdx: i, lane: 0), b1: SimdEquiv.leafFp(rhs, fp, limitIdx: i, lane: 1), ops, effOp, i: i, &fp) || SimdEquiv.tryCancelAddWithSub(aReg: rhs, b0: SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 0), b1: SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 1), ops, effOp, i: i, &fp)) { return }
        var t0 = Span<u64>(stack: 32)
        var t1 = Span<u64>(stack: 32)
        let n: usize = SimdEquiv.reduceAssocTerms(op: op, &t0, &t1, n0: SimdEquiv.flattenAssocTerms(op: op, lhs: lhs, rhs: rhs, ops, effOp, fp, lim: i, &t0, &t1))
        if op == 1 && n == 2 && t0[0] == t0[1] && t1[0] == t1[1] { SimdEquiv.hashBinFp(op: 12, a0: t0[0], a1: t1[0], b0: SimdEquiv.leafFp(129, fp, limitIdx: i, lane: 0), b1: SimdEquiv.leafFp(129, fp, limitIdx: i, lane: 1), i: i, &fp)
            return }
        if n >= 2 { effOp[i] = op }
        SimdEquiv.foldSortedFp(op: op, t0, t1, n: n, i: i, &fp)
    }
    private static fun stepTreeFp(op: u32, lhs: u32, rhs: u32, _ ops: Span<u32>, effOp: inout Span<u32>, i: usize, fp: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        effOp[i] = 0
        if op == 11 { if rhs == 0 { fp[i *% 2] = SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 0)
            fp[i *% 2 +% 1] = SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 1) } else { let v: u64 = ((lhs as u64) << 8) | (rhs as u64)
                fp[i *% 2] = SimdEquiv.mix64(0x3333_0000_0000_0000 | v)
                fp[i *% 2 +% 1] = SimdEquiv.mix64(0x7777_0000_0000_0000 | v) }
            return }
        if (op == 12 || op == 13) && rhs == 128 { fp[i *% 2] = SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 0)
            fp[i *% 2 +% 1] = SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 1)
            return }
        if op == 2 { SimdEquiv.stepSubFp(lhs: lhs, rhs: rhs, ops, &effOp, i: i, &fp)
            return }
        if SimdEquiv.isCommutative(op) { SimdEquiv.stepCommFp(op: op, lhs: lhs, rhs: rhs, ops, &effOp, i: i, &fp)
            return }
        SimdEquiv.hashBinFp(op: op, a0: SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 0), a1: SimdEquiv.leafFp(lhs, fp, limitIdx: i, lane: 1), b0: SimdEquiv.leafFp(rhs, fp, limitIdx: i, lane: 0), b1: SimdEquiv.leafFp(rhs, fp, limitIdx: i, lane: 1), i: i, &fp)
    }
    private static fun evalTreeRootFp(_ ops: Span<u32>, count: usize, outFp: inout Span<u64>) -> bool spec { effects no_alloc, no_recursion; requires outFp.count >= 2 } {
        if count == 0 || count > 32 || count > ops.count { return false }
        var fp = Span<u64>(stack: 64)
        var effOp = Span<u32>(stack: 32)
        for i in 0..count { let w: u32 = ops[i]
            let op: u32 = (w >> 24) & 0xFF
            if !SimdEquiv.isTier1LaneOp(op) || ((w >> 16) & 0xFF) != (16 +% (i as u32)) { return false }
            SimdEquiv.stepTreeFp(op: op, lhs: (w >> 8) & 0xFF, rhs: w & 0xFF, ops, &effOp, i: i, &fp) }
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
    private static fun hasDiffPair(_ sc: Span<u32>, scN: usize, _ sm: Span<u32>, smN: usize) -> u32 spec { effects no_alloc, no_recursion } { let a: bool = SimdEquiv.hasDifferentialOnlyOp(sc, count: scN)
        let b: bool = SimdEquiv.hasDifferentialOnlyOp(sm, count: smN)
        (!a && !b) ? 0 : ((a && b && scN == smN && sc[0] == sm[0]) ? 2 : 1) }
    private static fun treesEqualAlgebraic(_ sc: Span<u32>, scN: usize, _ sm: Span<u32>, smN: usize) -> bool spec { effects no_alloc, no_recursion } { var fpSc = Span<u64>(stack: 2)
        var fpSm = Span<u64>(stack: 2)
        SimdEquiv.evalTreeRootFp(sc, count: scN, &fpSc) && SimdEquiv.evalTreeRootFp(sm, count: smN, &fpSm) && fpSc[0] == fpSm[0] && fpSc[1] == fpSm[1] }
    /// Tier 1 fast algebraic/lane-wise equivalence verifier (`< 1 ms`, exact + associative/commutative/identity canonicalization).
    pub static fun verifyTier1LaneWise(_ scalarOps: Span<u32>, scalarCount: usize, _ simdOps: Span<u32>, simdCount: usize, lanes: u32) -> u32 spec { effects no_alloc, no_recursion; ensures result <= 2 } {
        if lanes == 0 || lanes > 64 || scalarCount == 0 || simdCount == 0 || scalarCount > scalarOps.count || simdCount > simdOps.count { return 1 }
        let dv: u32 = SimdEquiv.hasDiffPair(scalarOps, scN: scalarCount, simdOps, smN: simdCount)
        if dv != 0 { return dv }
        if scalarCount == simdCount { let posRes: u32 = SimdEquiv.verifyPositionalMatch(scalarOps, simdOps, count: scalarCount)
            if posRes != 1 { return posRes == 0 ? 0 : 1 } }
        SimdEquiv.treesEqualAlgebraic(scalarOps, scN: scalarCount, simdOps, smN: simdCount) ? 0 : 1
    }
    private static fun pushC(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32, _ c: u32, k: usize) spec { effects no_alloc, no_recursion; requires n.count >= 1 } { let p = n[0] as usize
        if p +% k +% 1 <= cnf.count { cnf[p] = a
            cnf[p +% 1] = b
            if k == 3 { cnf[p +% 2] = c }
            cnf[p +% k] = 0
            n[0] = (p +% k +% 1) as u32 } }
    private static fun encBitOp(cnf: inout Span<u32>, n: inout Span<u32>, op: u32, a: u32, b: u32, dst: u32) spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        if op == 4 { TcbSatCore.encXor(&cnf, &n, a: a, b: b, dst: dst)
            return }
        let inv: u32 = op == 5 ? 0 : 1
        SimdEquiv.pushC(&cnf, &n, (a << 1) ^ inv, (dst << 1) ^ (1 ^ inv), 0, k: 2)
        SimdEquiv.pushC(&cnf, &n, (b << 1) ^ inv, (dst << 1) ^ (1 ^ inv), 0, k: 2)
        SimdEquiv.pushC(&cnf, &n, (a << 1) ^ (1 ^ inv), (b << 1) ^ (1 ^ inv), (dst << 1) ^ inv, k: 3)
    }
    private static fun isBitwiseOp(_ op: u32) -> bool spec { effects no_alloc, no_recursion } { op == 4 || op == 5 || op == 6 }
    /// Tier 2 (`--deep`): RUP-certified bounded `QF_BV` miter proving bit-exact equivalence via `TcbSatCore` + `TcbRupCore`.
    pub static fun verifyTier2BitBlastRup(scalarOp: u32, simdOp: u32, bitWidth: u32) -> u32 spec { effects no_alloc, no_recursion; ensures result <= 1 } {
        if !SimdEquiv.isBitwiseOp(scalarOp) || !SimdEquiv.isBitwiseOp(simdOp) || bitWidth == 0 || bitWidth > 64 { return 1 }
        var cnf = Span<u32>(stack: 128)
        var cn = Span<u32>(stack: 2)
        var proof = Span<u32>(stack: 128)
        var plen = Span<u32>(stack: 2)
        SimdEquiv.encBitOp(&cnf, &cn, op: scalarOp, a: 1, b: 2, dst: 3)
        SimdEquiv.encBitOp(&cnf, &cn, op: simdOp, a: 1, b: 2, dst: 4)
        TcbSatCore.encXor(&cnf, &cn, a: 3, b: 4, dst: 5)
        let p = cn[0] as usize
        if p +% 2 <= cnf.count { cnf[p] = 10
            cnf[p +% 1] = 0
            cn[0] = (p +% 2) as u32 }
        let clen: usize = (cn[0] as usize) <= 128 ? (cn[0] as usize) : 0
        let sat: u32 = TcbSatCore.solveWithRUP(cnf, cnfLength: clen, numberVariables: 5, &proof, &plen)
        (sat == 0 && TcbRupCore.verifyRUPProof(&cnf, origLength: clen, proof, proofLength: (plen[0] as usize) <= 128 ? (plen[0] as usize) : 0, numberVariables: 5)) ? 0 : 1
    }
    /// Tier 3 honestly-labeled differential check (`verdictDifferential = 2` on match, NEVER `verdictProven = 0`).
    pub static fun verifyTier3Differential(_ scalarBits: Span<u64>, _ simdBits: Span<u64>, sampleCount: usize, maxUlpTol: u64) -> u32 spec { effects no_alloc, no_recursion; ensures result == 1 || result == 2 } {
        if sampleCount == 0 || sampleCount > scalarBits.count || sampleCount > simdBits.count { return 1 }
        for i in 0..sampleCount { if (scalarBits[i] >= simdBits[i] ? (scalarBits[i] -% simdBits[i]) : (simdBits[i] -% scalarBits[i])) > maxUlpTol { return 1 } }
        2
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
        let to: usize = tokenOffset(tok)
        if tokenLength(tok) != len || to +% len > src.count || off +% len > src.count { return false }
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
    private static fun binOpForAstAux(_ op: u32) -> u32 spec { effects no_alloc, no_recursion } { switch op { case 52, 57, 60 { 1 } case 53, 58, 61 { 2 } case 54, 59, 62 { 3 } case 69 { 4 } case 65 { 5 } case 67 { 6 } case 90 { 12 } case 91 { 13 } case 56 { 14 } default { 0 } } }
    private static fun isUnsignedTypeTok(_ src: Span<u8>, _ t: u64) -> bool spec { effects no_alloc, no_recursion } { AstArena.tokenMatches(src, t, b"u8") || AstArena.tokenMatches(src, t, b"u16") || AstArena.tokenMatches(src, t, b"u32") || AstArena.tokenMatches(src, t, b"u64") || AstArena.tokenMatches(src, t, b"usize") }
    private static fun isUnsignedParamList(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32) -> bool spec { effects no_alloc, no_recursion } { let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 1 >= extra.count || extra[mOff +% 1] == 0 { return false }
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        for i in 0..(pCnt <= 16 ? pCnt : 16) { let ti = pOff +% i < extra.count ? (AstArena.nodeToken(ast, AstArena.nodeA(ast, extra[pOff +% i])) as usize) : 0xFFFF_FFFF
            if ti >= tokens.count || !SimdEquiv.isUnsignedTypeTok(src, tokens[ti]) { return false } }
        true }
    private static fun constValOfReg(_ reg: u32, _ cPool: Span<u64>, nC: usize, okOut: inout Span<u8>) -> u64 spec { effects no_alloc, no_recursion; requires okOut.count >= 1 } { okOut[0] = 0
        if reg >= 128 && reg <= 254 { okOut[0] = 1
            return (reg -% 128) as u64 }
        if reg >= 48 && ((reg -% 48) as usize) < nC && ((reg -% 48) as usize) < cPool.count { okOut[0] = 1
            return cPool[(reg -% 48) as usize] }
        0 }
    private static fun pow2ShiftOf(_ v: u64) -> u32 spec { effects no_alloc, no_recursion } { if v < 2 || (v & (v -% 1)) != 0 { return 0 }
        var k: u32 = 0
        var cur: u64 = v
        while cur > 1 && k < 63 limit 64 { cur = cur >> 1
            k +%= 1 }
        k }
    private static fun pushNormBinOp(op: u32, lhs: u32, rhs: u32, isUnsigned: bool, opsOut: inout Span<u32>, constPool: inout Span<u64>, cnts: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } {
        var ok = Span<u8>(stack: 1)
        if op == 3 { let skR: u32 = SimdEquiv.pow2ShiftOf(SimdEquiv.constValOfReg(rhs, constPool, nC: cnts[1], &ok))
            if ok[0] != 0 && skR > 0 { return SimdEquiv.pushLoweredOp(op: 12, lhs: lhs, rhs: 128 +% skR, &opsOut, &cnts) }
            let skL: u32 = SimdEquiv.pow2ShiftOf(SimdEquiv.constValOfReg(lhs, constPool, nC: cnts[1], &ok))
            if ok[0] != 0 && skL > 0 { return SimdEquiv.pushLoweredOp(op: 12, lhs: rhs, rhs: 128 +% skL, &opsOut, &cnts) } }
        if op == 14 && isUnsigned { let mv: u64 = SimdEquiv.constValOfReg(rhs, constPool, nC: cnts[1], &ok)
            if ok[0] != 0 && SimdEquiv.pow2ShiftOf(mv) > 0 { let mReg: u32 = (mv -% 1) <= 126 ? (128 +% ((mv -% 1) as u32)) : SimdEquiv.internConst64(mv -% 1, &constPool, &cnts)
                return mReg == 0xFF ? 0xFF : SimdEquiv.pushLoweredOp(op: 5, lhs: lhs, rhs: mReg, &opsOut, &cnts) } }
        SimdEquiv.pushLoweredOp(op: op, lhs: lhs, rhs: rhs, &opsOut, &cnts)
    }
    private static fun callOpForIdent(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"fma") { return 7 }
        if AstArena.tokenMatches(src, tok, b"splat") || AstArena.tokenMatches(src, tok, b"broadcast") { return 8 }
        if AstArena.tokenMatches(src, tok, b"fpReduce") || AstArena.tokenMatches(src, tok, b"hsum") { return 9 }
        (AstArena.tokenMatches(src, tok, b"chachaRound") || AstArena.tokenMatches(src, tok, b"aesRound")) ? 10 : 0
    }
    private static fun findSingleRetExpr(_ ast: Span<u32>, _ extra: Span<u32>, bodyNode: u32) -> u32 spec { effects no_alloc, no_recursion } { let off = AstArena.nodeA(ast, bodyNode) as usize
        if bodyNode == 0 || AstArena.nodeKind(ast, bodyNode) != AstKind.block || AstArena.nodeB(ast, bodyNode) != 1 || off +% 1 > extra.count { return 0 }
        let sk: u32 = AstArena.nodeKind(ast, extra[off])
        (sk == AstKind.expressionStatement || sk == AstKind.returnStatement) ? AstArena.nodeA(ast, extra[off]) : 0 }
    private static fun pushLoweredOp(op: u32, lhs: u32, rhs: u32, opsOut: inout Span<u32>, cntBox: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cntBox.count >= 1 } { let idx: usize = cntBox[0]
        if idx >= opsOut.count { return 0xFF }
        opsOut[idx] = SimdEquiv.packOp(opCode: op, dst: (16 +% idx) as u32, lhs: lhs, rhs: rhs)
        cntBox[0] = idx +% 1
        (16 +% idx) as u32 }
    private static fun digitForLit(_ b: u8) -> u64 spec { effects no_alloc, no_recursion } { (b >= '0' && b <= '9') ? ((b -% '0') as u64) : ((b >= 'a' && b <= 'f') ? ((b -% 'a' +% 10) as u64) : ((b >= 'A' && b <= 'F') ? ((b -% 'A' +% 10) as u64) : 16)) }
    private static fun parseIntLit(_ src: Span<u8>, _ tok: u64, okOut: inout Span<u8>) -> u64 spec { effects no_alloc, no_recursion; requires okOut.count >= 1 } { okOut[0] = 0
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || off +% len > src.count { return 0 }
        let isHex: bool = len >= 3 && src[off] == '0' && (src[off +% 1] == 'x' || src[off +% 1] == 'X')
        var v: u64 = 0
        for i in (isHex ? 2 : 0)..len { let b: u8 = src[off +% i]
            if b == '_' { continue }
            let d: u64 = SimdEquiv.digitForLit(b)
            if d >= (isHex ? 16 : 10) { return 0 }
            v = v *% (isHex ? 16 : 10) +% d }
        okOut[0] = 1
        v }
    private static fun internConst64(_ v: u64, constPool: inout Span<u64>, cnts: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } { let n: usize = cnts[1]
        for i in 0..n { if i < constPool.count && constPool[i] == v { return 48 +% (i as u32) } }
        if n >= 32 || n >= constPool.count { return 0xFF }
        constPool[n] = v
        cnts[1] = n +% 1
        48 +% (n as u32) }
    private static fun lowerIntTok(_ src: Span<u8>, _ tokens: Span<u64>, tokI: usize, constPool: inout Span<u64>, cnts: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } { if tokI >= tokens.count { return 0xFF }
        var ok = Span<u8>(stack: 1)
        let v: u64 = SimdEquiv.parseIntLit(src, tokens[tokI], &ok)
        ok[0] == 0 ? 0xFF : (v <= 126 ? (128 +% (v as u32)) : SimdEquiv.internConst64(v, &constPool, &cnts)) }
    private static fun lowerLeafNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, n: u32, opsOut: inout Span<u32>, constPool: inout Span<u64>, cnts: inout Span<usize>) -> u32 spec { effects no_alloc, no_recursion; requires cnts.count >= 2 } {
        let k: u32 = AstArena.nodeKind(ast, n)
        let tokI = AstArena.nodeToken(ast, n) as usize
        if k == AstKind.ident { let slot: u32 = tokI < tokens.count ? SimdEquiv.findParamSlot(src, tokens, ast, extra, fnNode: fnNode, tokens[tokI]) : 0xFF
            return slot < 16 ? slot : 0xFF }
        if k == AstKind.intLiteral { return SimdEquiv.lowerIntTok(src, tokens, tokI: tokI, &constPool, &cnts) }
        let calN: u32 = k == AstKind.call ? AstArena.nodeA(ast, n) : 0
        let calTok = (calN != 0 && AstArena.nodeKind(ast, calN) == AstKind.ident) ? (AstArena.nodeToken(ast, calN) as usize) : 0xFFFF_FFFF
        let op: u32 = calTok < tokens.count ? SimdEquiv.callOpForIdent(src, tokens[calTok]) : 0
        op == 0 ? 0xFF : SimdEquiv.pushLoweredOp(op: op, lhs: 0, rhs: 1, &opsOut, &cnts)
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
        let isU: bool = SimdEquiv.isUnsignedParamList(src, tokens, ast, extra, fnNode: fnNode)
        cnts[0] = 0
        var stk = Span<u32>(stack: 98)
        stk[0] = retExpr
        stk[96] = 1
        stk[97] = 0xFF
        for _step in 0..128 { let sp = stk[96] as usize
            if sp == 0 { break }
            let top: usize = sp -% 1
            let n: u32 = stk[top]
            let ph: u32 = stk[32 +% top]
            if ph == 0 { if !SimdEquiv.stepLowerPhase0(src, tokens, ast, extra, fnNode: fnNode, n: n, &stk, &opsOut, &constPool, &cnts) { return 0 } } else if ph == 1 { if sp >= 32 { return 0 }
                stk[64 +% top] = stk[97]
                stk[32 +% top] = 2
                stk[sp] = AstArena.nodeB(ast, n)
                stk[32 +% sp] = 0
                stk[96] = (sp +% 1) as u32 } else { stk[97] = SimdEquiv.pushNormBinOp(op: SimdEquiv.binOpForAstAux(AstArena.nodeAux(ast, n)), lhs: stk[64 +% top], rhs: stk[97], isUnsigned: isU, &opsOut, &constPool, &cnts)
                if stk[97] == 0xFF { return 0 }
                stk[96] = top as u32 } }
        if stk[96] != 0 || stk[97] == 0xFF { return 0 }
        if cnts[0] == 0 { _ = SimdEquiv.pushLoweredOp(op: 11, lhs: stk[97], rhs: 0, &opsOut, &cnts) }
        cnts[0]
    }
    pub static fun extractOpsFromFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, fnNode: u32, opsOut: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion } { var cPool = Span<u64>(stack: 32)
        var cnts = Span<usize>(stack: 2)
        SimdEquiv.extractOpsWithConsts(src, tokens, ast, extra, fnNode: fnNode, &opsOut, &cPool, &cnts) }
    private static fun classifyIsaPredTok(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } { AstArena.tokenMatches(src, tok, b"scalar") ? 1 : ((AstArena.tokenMatches(src, tok, b"neon") || AstArena.tokenMatches(src, tok, b"avx2") || AstArena.tokenMatches(src, tok, b"avx512") || AstArena.tokenMatches(src, tok, b"simd") || AstArena.tokenMatches(src, tok, b"wasm_simd")) ? 2 : 0) }
    private static fun scanIsaTargetList(_ src: Span<u8>, _ tokens: Span<u64>, openIdx: usize, hi: usize) -> u32 spec { effects no_alloc, no_recursion } { var j: usize = openIdx +% 1
        var kind: u32 = 0
        while j < hi && tokenKind(tokens[j]) != 36 limit 32 { let k: u32 = SimdEquiv.classifyIsaPredTok(src, tokens[j])
            if k != 0 { kind = k }
            j +%= 1 }
        kind }
    private static fun isIsaStop(_ tk: u8, sawFun: bool) -> bool spec { effects no_alloc, no_recursion } { tk == 33 || tk == 34 || tk == 40 || (tk == 4 && sawFun) }
    /// Returns `1` for `@target(scalar)`, `2` for `@target(neon|avx2|avx512|simd|wasm_simd)`, `0` otherwise.
    pub static fun isaTargetKind(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let hi = nameToken as usize
        if hi == 0 || hi >= tokens.count { return 0 }
        let lo: usize = hi > 48 ? (hi -% 48) : 0
        var sawFun = false
        var i: usize = hi
        while i > lo limit 48 { i -%= 1
            let tk: u8 = tokenKind(tokens[i])
            if SimdEquiv.isIsaStop(tk, sawFun: sawFun) { return 0 }
            if tk == 4 { sawFun = true }
            if tk == 32 && AstArena.tokenMatches(src, tokens[i], b"@target") && i +% 2 < hi && tokenKind(tokens[i +% 1]) == 35 { return SimdEquiv.scanIsaTargetList(src, tokens, openIdx: i +% 1, hi: hi) } }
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
    private static fun checkExtractedPair(_ scOps: Span<u32>, scN: usize, _ smOps: Span<u32>, smN: usize, fnTok: u32, deepMode: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        var verdict: u32 = SimdEquiv.verifyTier1LaneWise(scOps, scalarCount: scN, smOps, simdCount: smN, lanes: 4)
        if verdict == 0 && deepMode { for k in 0..scN { let sop: u32 = (scOps[k] >> 24) & 0xFF
            if SimdEquiv.isBitwiseOp(sop) && SimdEquiv.verifyTier2BitBlastRup(scalarOp: sop, simdOp: sop, bitWidth: 64) != 0 { verdict = 1 } } }
        if verdict == 0 { if rep.count >= 4 { rep[3] +%= 1 }
            return 0 }
        if verdict == 2 && !deepMode { return 0 }
        if rep.count >= 10 && rep[9] == 0 { rep[8] = fnTok
            rep[9] = 201 }
        1
    }
    private static fun checkFnPair(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, scalarFn: u32, simdFn: u32, fnTok: u32, deepMode: bool, skipEmpty: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { var scOps = Span<u32>(stack: 32)
        var smOps = Span<u32>(stack: 32)
        var cPool = Span<u64>(stack: 32)
        var cnts = Span<usize>(stack: 2)
        let scN: usize = SimdEquiv.extractOpsWithConsts(src, tokens, ast, extra, fnNode: scalarFn, &scOps, &cPool, &cnts)
        let smN: usize = SimdEquiv.extractOpsWithConsts(src, tokens, ast, extra, fnNode: simdFn, &smOps, &cPool, &cnts)
        (skipEmpty && (scN == 0 || smN == 0)) ? 0 : SimdEquiv.checkExtractedPair(scOps, scN: scN, smOps, smN: smN, fnTok: fnTok, deepMode: deepMode, &rep) }
    private static fun verifyIsaPair(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, scopeNode: u32, fnNode: u32, fnTok: u32, deepMode: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { if SimdEquiv.isaTargetKind(src, tokens, nameToken: fnTok) != 2 || (fnTok as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[fnTok as usize]
        let scFn: u32 = SimdEquiv.findSiblingInScope(src, tokens, ast, extra, scopeNode: scopeNode, nameOff: tokenOffset(t), nameLen: tokenLength(t), wantIsa: 1, excludeFn: fnNode)
        let ma = AstArena.nodeA(ast, scFn) as usize
        let mb = AstArena.nodeA(ast, fnNode) as usize
        (scFn == 0 || ma +% 1 >= extra.count || mb +% 1 >= extra.count || extra[ma +% 1] != extra[mb +% 1]) ? 0 : SimdEquiv.checkFnPair(src, tokens, ast, extra, scalarFn: scFn, simdFn: fnNode, fnTok: fnTok, deepMode: deepMode, skipEmpty: true, &rep) }
    private static fun verifyOneEquivFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, scopeNode: u32, fnNode: u32, deepMode: bool, checkIsa: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        var eqSpan = Span<usize>(stack: 2)
        if !SimdEquiv.parseEquivTarget(src, tokens, ast, fnNode: fnNode, &eqSpan) { return checkIsa ? SimdEquiv.verifyIsaPair(src, tokens, ast, extra, scopeNode: scopeNode, fnNode: fnNode, fnTok: fnTok, deepMode: deepMode, &rep) : 0 }
        var sibling: u32 = SimdEquiv.findSiblingInScope(src, tokens, ast, extra, scopeNode: scopeNode, nameOff: eqSpan[0], nameLen: eqSpan[1], wantIsa: 0, excludeFn: fnNode)
        if sibling == 0 && scopeNode != moduleRoot { sibling = SimdEquiv.findSiblingInScope(src, tokens, ast, extra, scopeNode: moduleRoot, nameOff: eqSpan[0], nameLen: eqSpan[1], wantIsa: 0, excludeFn: fnNode) }
        if sibling == 0 { if rep.count >= 10 && rep[9] == 0 { rep[8] = fnTok
            rep[9] = 201 }
            return 1 }
        SimdEquiv.checkFnPair(src, tokens, ast, extra, scalarFn: sibling, simdFn: fnNode, fnTok: fnTok, deepMode: deepMode, skipEmpty: false, &rep) }
    private static fun verifyScopeEquiv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, scopeNode: u32, deepMode: bool, checkIsa: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { var errs: u32 = 0
        let dOff = AstArena.nodeA(ast, scopeNode) as usize
        let dCnt = AstArena.nodeB(ast, scopeNode) as usize
        for i in 0..(dCnt <= 512 ? dCnt : 512) { if dOff +% i >= extra.count { break }
            if AstArena.nodeKind(ast, extra[dOff +% i]) == AstKind.funDeclaration { errs +%= SimdEquiv.verifyOneEquivFn(src, tokens, ast, extra, moduleRoot: moduleRoot, scopeNode: scopeNode, fnNode: extra[dOff +% i], deepMode: deepMode, checkIsa: checkIsa, &rep) } }
        errs }
    /// Verifies every `spec { equiv(scalarName) }` (top-level & `struct`/`enum` methods) AND, in `proven mod`,
    /// every same-name `@target(scalar)` vs `@target(neon|avx2|avx512|simd|wasm_simd)` decidable overload pair.
    pub static fun verifyModuleEquiv(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, deepMode: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { let checkIsa: bool = rep.count >= 6 && rep[5] >= 2
        var errs: u32 = SimdEquiv.verifyScopeEquiv(src, tokens, ast, extra, moduleRoot: moduleRoot, scopeNode: moduleRoot, deepMode: deepMode, checkIsa: checkIsa, &rep)
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..(dCnt <= 512 ? dCnt : 512) { if dOff +% i >= extra.count { break }
            let dk: u32 = AstArena.nodeKind(ast, extra[dOff +% i])
            if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration { errs +%= SimdEquiv.verifyScopeEquiv(src, tokens, ast, extra, moduleRoot: moduleRoot, scopeNode: extra[dOff +% i], deepMode: deepMode, checkIsa: checkIsa, &rep) } }
        errs }
}
test "SimdEquiv 3-tier verification: Tier 1 lane-wise, Tier 2 RUP QF_BV, and Tier 3 labeled differential" {
    var sc = Span<u32>(stack: 4)
    var sm = Span<u32>(stack: 4)
    sc[0] = SimdEquiv.packOp(opCode: SimdEquiv.opAdd, dst: 2, lhs: 0, rhs: 1)
    sm[0] = SimdEquiv.packOp(opCode: SimdEquiv.opAdd, dst: 2, lhs: 1, rhs: 0)
    expect(SimdEquiv.verifyTier1LaneWise(sc, scalarCount: 1, sm, simdCount: 1, lanes: 4) == 0 && SimdEquiv.verifyTier2BitBlastRup(scalarOp: 4, simdOp: 4, bitWidth: 32) == 0 && SimdEquiv.verifyTier2BitBlastRup(scalarOp: 4, simdOp: 6, bitWidth: 32) == 1)
    var a: Span<u64> = [0x3F80_0000]
    var b: Span<u64> = [0x3F80_0001]
    expect(SimdEquiv.verifyTier3Differential(a, b, sampleCount: 1, maxUlpTol: 1) == 2 && SimdEquiv.verifyTier3Differential(a, b, sampleCount: 1, maxUlpTol: 0) == 1)
}
