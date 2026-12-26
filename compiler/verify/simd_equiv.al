/// Hybrid 3-Tier `spec { equiv(scalar) }` SIMD/Scalar Equivalence Verifier (`proven mod`, BSOTA-23 `t830`).
///
/// Strictly `no_alloc`, `no_recursion`, and C11-seed-safe:
/// - **Tier 1 (Algebraic / Lane-Wise, `< 1 ms`):** Proves bit-exact equivalence for lane-wise SIMD
///   pipelines (`add`, `sub`, `mul`, `xor`, `and`, `or`, `fma`, `broadcast`) against their scalar
///   sibling, including commutativity normalization (`add`/`mul`/`xor`/`and`/`or`).
/// - **Tier 2 (Bounded `QF_BV` Bit-Blasting + RUP Certificate):** Encodes lane miter `simd ^ scalar == 1`
///   into CNF, solves via `TcbSatCore.solveWithRUP`, and independently verifies UNSAT via `TcbRupCore.verifyRUPProof`.
/// - **Tier 3 (Honest Labeled Differential Tier):** For non-associative FP reductions (`opFpReduce`) and
///   multi-round crypto (`opCryptoRound`), validates concrete outputs within explicit `ulpTol` and returns
///   `verdictDifferential = 2` (NEVER falsely badging differential checks as `verdictProven = 0`!).
proven mod compiler.verify.simd_equiv

use compiler.ast.arena
use compiler.lexer.token
use compiler.tcb.rup_core
use compiler.tcb.sat_core

/// 3-tier SIMD-to-scalar equivalence engine (`SimdEquiv`).
pub struct SimdEquiv {
    // Equivalence verdicts (honest separation between proven vs differential!)
    pub static var verdictProven: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var verdictRefuted: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var verdictDifferential: u32 spec { effects no_alloc, no_recursion } { 2 }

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

    /// Packs a single scalar or lane-wise SIMD operation `(opCode, dst, lhs, rhs)` into a `u32`.
    pub static fun packOp(opCode: u32, dst: u32, lhs: u32, rhs: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        ((opCode & 0xFF) << 24) | ((dst & 0xFF) << 16) | ((lhs & 0xFF) << 8) | (rhs & 0xFF)
    }

    private static fun isCommutative(_ opCode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        opCode == SimdEquiv.opAdd || opCode == SimdEquiv.opMul
            || opCode == SimdEquiv.opXor || opCode == SimdEquiv.opAnd || opCode == SimdEquiv.opOr
    }

    private static fun isTier1LaneOp(_ opCode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        opCode >= SimdEquiv.opAdd && opCode <= SimdEquiv.opBroadcast
    }

    private static fun canonicalizeOp(_ word: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let op: u32 = (word >> 24) & 0xFF
        let dst: u32 = (word >> 16) & 0xFF
        let lhs: u32 = (word >> 8) & 0xFF
        let rhs: u32 = word & 0xFF
        if SimdEquiv.isCommutative(op) && lhs > rhs {
            return SimdEquiv.packOp(opCode: op, dst: dst, lhs: rhs, rhs: lhs)
        }
        word
    }

    private static fun hasDifferentialOnlyOp(_ ops: Span<u32>, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let lim: usize = count <= ops.count ? count : ops.count
        for i in 0..lim {
            let op: u32 = (ops[i] >> 24) & 0xFF
            if op == SimdEquiv.opFpReduce || op == SimdEquiv.opCryptoRound { return true }
        }
        false
    }

    /// Tier 1 fast algebraic/lane-wise equivalence verifier (`< 1 ms`, exact lane-by-lane correspondence).
    /// Returns `verdictProven` (`0`), `verdictRefuted` (`1`), or `verdictDifferential` (`2`) if ops require Tier 3.
    pub static fun verifyTier1LaneWise(
        _ scalarOps: Span<u32>, scalarCount: usize,
        _ simdOps: Span<u32>, simdCount: usize,
        lanes: u32
    ) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 2 } {
        if lanes == 0 || lanes > 64 || scalarCount == 0 || scalarCount > scalarOps.count || simdCount > simdOps.count {
            return SimdEquiv.verdictRefuted
        }
        if SimdEquiv.hasDifferentialOnlyOp(scalarOps, count: scalarCount)
            || SimdEquiv.hasDifferentialOnlyOp(simdOps, count: simdCount) {
            return SimdEquiv.verdictDifferential
        }
        if scalarCount != simdCount { return SimdEquiv.verdictRefuted }
        for i in 0..scalarCount {
            let sc: u32 = SimdEquiv.canonicalizeOp(scalarOps[i])
            let sm: u32 = SimdEquiv.canonicalizeOp(simdOps[i])
            let op: u32 = (sc >> 24) & 0xFF
            if !SimdEquiv.isTier1LaneOp(op) || sc != sm {
                return SimdEquiv.verdictRefuted
            }
        }
        SimdEquiv.verdictProven
    }

    private static fun pushC2(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p = n[0] as usize
        if p +% 3 <= cnf.count {
            cnf[p] = a
            cnf[p +% 1] = b
            cnf[p +% 2] = 0
            n[0] = (p +% 3) as u32
        }
    }

    private static fun pushC3(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32, _ c: u32)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        let p = n[0] as usize
        if p +% 4 <= cnf.count {
            cnf[p] = a
            cnf[p +% 1] = b
            cnf[p +% 2] = c
            cnf[p +% 3] = 0
            n[0] = (p +% 4) as u32
        }
    }

    private static fun encBitOp(cnf: inout Span<u32>, n: inout Span<u32>, op: u32, a: u32, b: u32, dst: u32)
    spec { effects no_alloc, no_recursion; requires n.count >= 1 } {
        if op == SimdEquiv.opXor {
            TcbSatCore.encXor(&cnf, &n, a: a, b: b, dst: dst)
            return
        }
        let pa: u32 = a << 1
        let na: u32 = pa | 1
        let pb: u32 = b << 1
        let nb: u32 = pb | 1
        let po: u32 = dst << 1
        let no: u32 = po | 1
        if op == SimdEquiv.opAnd {
            SimdEquiv.pushC2(&cnf, &n, pa, no)
            SimdEquiv.pushC2(&cnf, &n, pb, no)
            SimdEquiv.pushC3(&cnf, &n, na, nb, po)
        } else {
            SimdEquiv.pushC2(&cnf, &n, na, po)
            SimdEquiv.pushC2(&cnf, &n, nb, po)
            SimdEquiv.pushC3(&cnf, &n, pa, pb, no)
        }
    }

    private static fun isBitwiseOp(_ op: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SimdEquiv.opXor || op == SimdEquiv.opAnd || op == SimdEquiv.opOr
    }

    /// Tier 2 (`--deep`): RUP-certified bounded `QF_BV` miter proving bit-exact equivalence between
    /// `scalarOp` and `simdOp` (`opXor`/`opAnd`/`opOr`) across `bitWidth` bits via `TcbSatCore` + `TcbRupCore`.
    /// Returns `verdictProven` (`0`) iff UNSAT is independently RUP-certified, else `verdictRefuted` (`1`).
    pub static fun verifyTier2BitBlastRup(scalarOp: u32, simdOp: u32, bitWidth: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 1 } {
        if !SimdEquiv.isBitwiseOp(scalarOp) || !SimdEquiv.isBitwiseOp(simdOp) || bitWidth == 0 || bitWidth > 64 {
            return SimdEquiv.verdictRefuted
        }
        var cnf = Span<u32>(stack: 128)
        var cn = Span<u32>(stack: 2)
        var proof = Span<u32>(stack: 128)
        var plen = Span<u32>(stack: 2)
        // Variables: 1=a, 2=b, 3=scalarOut, 4=simdOut, 5=miter(3 ^ 4), assert var 5 == true (lit 10)
        cn[0] = 0
        SimdEquiv.encBitOp(&cnf, &cn, op: scalarOp, a: 1, b: 2, dst: 3)
        SimdEquiv.encBitOp(&cnf, &cn, op: simdOp, a: 1, b: 2, dst: 4)
        TcbSatCore.encXor(&cnf, &cn, a: 3, b: 4, dst: 5)
        let p = cn[0] as usize
        if p +% 2 <= cnf.count {
            cnf[p] = 10
            cnf[p +% 1] = 0
            cn[0] = (p +% 2) as u32
        }
        let clen: usize = (cn[0] as usize) <= 128 ? (cn[0] as usize) : 0
        let sat: u32 = TcbSatCore.solveWithRUP(cnf, cnfLength: clen, numberVariables: 5, &proof, &plen)
        let prlen: usize = (plen[0] as usize) <= 128 ? (plen[0] as usize) : 0
        if sat != 0 { return SimdEquiv.verdictRefuted }
        TcbRupCore.verifyRUPProof(&cnf, origLength: clen, proof, proofLength: prlen, numberVariables: 5)
            ? SimdEquiv.verdictProven : SimdEquiv.verdictRefuted
    }

    private static fun absDiffU64(_ a: u64, _ b: u64) -> u64
    spec { effects no_alloc, no_recursion } { a >= b ? (a -% b) : (b -% a) }

    /// Tier 3 honestly-labeled differential equivalence check for non-associative FP reductions and
    /// multi-round crypto kernels: compares `scalarBits[0..sampleCount)` vs `simdBits[0..sampleCount)`
    /// within `maxUlpTol` ULP distance. NEVER returns `verdictProven` (`0`) — returns `verdictDifferential` (`2`)
    /// when all samples match within tolerance, or `verdictRefuted` (`1`) on any violation!
    pub static fun verifyTier3Differential(
        _ scalarBits: Span<u64>, _ simdBits: Span<u64>, sampleCount: usize, maxUlpTol: u64
    ) -> u32
    spec { effects no_alloc, no_recursion; ensures result == 1 || result == 2 } {
        if sampleCount == 0 || sampleCount > scalarBits.count || sampleCount > simdBits.count {
            return SimdEquiv.verdictRefuted
        }
        for i in 0..sampleCount {
            if SimdEquiv.absDiffU64(scalarBits[i], simdBits[i]) > maxUlpTol {
                return SimdEquiv.verdictRefuted
            }
        }
        SimdEquiv.verdictDifferential
    }

    /// Scans `fnNode`'s `spec { ... }` header for `equiv(scalarName)`, writing `(offset, length)` of
    /// `scalarName` into `outSpan[0..2]` and returning `true` iff found.
    pub static fun parseEquivTarget(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, outSpan: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires outSpan.count >= 2 } {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if fnTok >= tokens.count || bodyNode == 0 { return false }
        let bodyTok = AstArena.nodeToken(ast, bodyNode) as usize
        if bodyTok >= tokens.count || bodyTok <= fnTok { return false }
        for ti in fnTok..bodyTok {
            if ti +% 3 >= bodyTok { break }
            if AstArena.tokenMatches(src, tokens[ti], b"equiv")
                && tokenKind(tokens[ti +% 1]) == 35
                && tokenKind(tokens[ti +% 2]) == 25
                && tokenKind(tokens[ti +% 3]) == 36 {
                outSpan[0] = tokenOffset(tokens[ti +% 2])
                outSpan[1] = tokenLength(tokens[ti +% 2])
                return true
            }
        }
        false
    }
}

test "SimdEquiv 3-tier verification: Tier 1 lane-wise, Tier 2 RUP QF_BV, and Tier 3 labeled differential" {
    var sc = Span<u32>(stack: 4)
    var sm = Span<u32>(stack: 4)
    sc[0] = SimdEquiv.packOp(opCode: SimdEquiv.opAdd, dst: 2, lhs: 0, rhs: 1)
    sm[0] = SimdEquiv.packOp(opCode: SimdEquiv.opAdd, dst: 2, lhs: 1, rhs: 0)
    expect(SimdEquiv.verifyTier1LaneWise(sc, scalarCount: 1, sm, simdCount: 1, lanes: 4) == SimdEquiv.verdictProven)
    expect(SimdEquiv.verifyTier2BitBlastRup(scalarOp: SimdEquiv.opXor, simdOp: SimdEquiv.opXor, bitWidth: 32) == SimdEquiv.verdictProven)
    expect(SimdEquiv.verifyTier2BitBlastRup(scalarOp: SimdEquiv.opXor, simdOp: SimdEquiv.opOr, bitWidth: 32) == SimdEquiv.verdictRefuted)
    var a = Span<u64>(stack: 2)
    var b = Span<u64>(stack: 2)
    a[0] = 0x3F80_0000
    b[0] = 0x3F80_0001
    expect(SimdEquiv.verifyTier3Differential(a, b, sampleCount: 1, maxUlpTol: 1) == SimdEquiv.verdictDifferential)
    expect(SimdEquiv.verifyTier3Differential(a, b, sampleCount: 1, maxUlpTol: 0) == SimdEquiv.verdictRefuted)
}
