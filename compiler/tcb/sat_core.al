/// C11-Seed-Safe Shared Formal TCB: Zero-Allocation DPLL/RUP SAT Solver & BV Encoder (`proven mod`).
///
/// Strictly C11-seed-safe (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`).
/// Every UNSAT result is independently checked by `TcbRupCore.verifyRUPProof`.
proven mod compiler.tcb.sat_core

use compiler.tcb.rup_core
use compiler.tcb.verdict

/// Zero-allocation DPLL SAT solver with complete RUP proof recording and Tseitin XOR encoder (`TcbSatCore`).
pub struct TcbSatCore {
    private static fun recordConflictClause(
        _ decisionLiterals: Span<u32>, depth: usize, proof: inout Span<u32>, pLength: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires pLength.count >= 1 && depth <= 256 && proof.count <= 1_000_000_000
    } {
        let p = pLength[0] as usize
        if p > proof.count || depth + 1 > proof.count - p {
            return
        }
        for i in 0..depth {
            if i < decisionLiterals.count {
                proof[p + i] = decisionLiterals[i] ^ 1
            }
        }
        proof[p + depth] = 0
        pLength[0] = (p + depth + 1) as u32
    }

    private static fun pickUnassigned(_ assign: Span<u8>, numberVariables: usize) -> usize
    spec { effects no_alloc, no_recursion; requires numberVariables <= 512; ensures result <= numberVariables } {
        for v in 1..numberVariables + 1 {
            if v < assign.count && assign[v] == 0 {
                return v
            }
        }
        0
    }

    private static fun pushDecision(assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>, v: usize, val: u8)
    spec { effects no_alloc, no_recursion; requires tLength.count >= 1 } {
        if v < assign.count { assign[v] = val }
        let ti = tLength[0] as usize
        if ti < trail.count {
            trail[ti] = v as u32
            tLength[0] = (ti +% 1) as u32
        }
    }

    private static fun unwind(assign: inout Span<u8>, _ trail: Span<u32>, tLength: inout Span<u32>, to mark: u32)
    spec { effects no_alloc, no_recursion; requires tLength.count >= 1 } {
        var n = tLength[0] as usize
        for _u in 0..512 {
            if n <= (mark as usize) { break }
            n -%= 1
            if n < trail.count && (trail[n] as usize) < assign.count {
                assign[trail[n] as usize] = 0
            }
        }
        tLength[0] = mark
    }

    private static fun dpll(
        _ cnf: Span<u32>, cnfLength: usize, numberVariables: usize,
        assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>,
        decisionLiterals: inout Span<u32>, proof: inout Span<u32>, pLength: inout Span<u32>, depth: usize
    ) -> u32 {
        if depth > 256 { return TcbVerdict.unknown }
        if TcbRupCore.unitPropagate(cnf, cnfLength: cnfLength, &assign, &trail, &tLength) != 0 {
            TcbSatCore.recordConflictClause(decisionLiterals, depth: depth, &proof, &pLength)
            return TcbVerdict.proven
        }
        let pick: usize = TcbSatCore.pickUnassigned(assign, numberVariables: numberVariables)
        if pick == 0 { return TcbVerdict.refuted }
        if depth >= 256 || depth >= decisionLiterals.count { return TcbVerdict.unknown }

        let mark: u32 = tLength[0]
        decisionLiterals[depth] = (pick as u32) << 1
        TcbSatCore.pushDecision(&assign, &trail, &tLength, v: pick, val: 1)
        let r1: u32 = TcbSatCore.dpll(
            cnf, cnfLength: cnfLength, numberVariables: numberVariables, &assign, &trail, &tLength,
            &decisionLiterals, &proof, &pLength, depth: depth +% 1
        )
        if r1 != 0 { return r1 }
        TcbSatCore.unwind(&assign, trail, &tLength, to: mark)

        decisionLiterals[depth] = ((pick as u32) << 1) | 1
        TcbSatCore.pushDecision(&assign, &trail, &tLength, v: pick, val: 2)
        let r2: u32 = TcbSatCore.dpll(
            cnf, cnfLength: cnfLength, numberVariables: numberVariables, &assign, &trail, &tLength,
            &decisionLiterals, &proof, &pLength, depth: depth +% 1
        )
        if r2 != 0 { return r2 }
        TcbSatCore.unwind(&assign, trail, &tLength, to: mark)
        TcbSatCore.recordConflictClause(decisionLiterals, depth: depth, &proof, &pLength)
        TcbVerdict.proven
    }

    /// Solves `cnf[0..cnfLength)` and writes a complete RUP UNSAT proof trace into `proof[0..pLength[0])`.
    /// Returns `0` (`proven`/UNSAT), `1` (`refuted`/SAT), or `2` (`unknown`).
    pub static fun solveWithRUP(
        _ cnf: Span<u32>, cnfLength: usize, numberVariables: usize, proof: inout Span<u32>, pLength: inout Span<u32>
    ) -> u32 {
        var assign = Span<u8>(stack: 512)
        var trail = Span<u32>(stack: 512)
        var tLength = Span<u32>(stack: 2)
        var decisionLiterals = Span<u32>(stack: 256)
        tLength[0] = 0
        pLength[0] = 0
        TcbSatCore.dpll(
            cnf, cnfLength: cnfLength, numberVariables: numberVariables, &assign, &trail, &tLength,
            &decisionLiterals, &proof, &pLength, depth: 0
        )
    }

    private static fun pushC3(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32, _ c: u32)
    spec { effects no_alloc, no_recursion; requires cnf.count <= 1_000_000_000 } {
        if n.count == 0 { return }
        let p = n[0] as usize
        if p <= cnf.count && cnf.count - p >= 4 {
            cnf[p] = a
            cnf[p + 1] = b
            cnf[p + 2] = c
            cnf[p + 3] = 0
            n[0] = (p + 4) as u32
        }
    }

    /// Encodes `dst <-> (a ^ b)` in 4 Tseitin clauses.
    pub static fun encXor(cnf: inout Span<u32>, n: inout Span<u32>, a: u32, b: u32, dst: u32)
    spec { effects no_alloc, no_recursion; requires cnf.count <= 1_000_000_000 } {
        let pa: u32 = a << 1
        let na: u32 = pa | 1
        let pb: u32 = b << 1
        let nb: u32 = pb | 1
        let po: u32 = dst << 1
        let no: u32 = po | 1
        TcbSatCore.pushC3(&cnf, &n, na, nb, no)
        TcbSatCore.pushC3(&cnf, &n, pa, pb, no)
        TcbSatCore.pushC3(&cnf, &n, pa, nb, po)
        TcbSatCore.pushC3(&cnf, &n, na, pb, po)
    }

    private static fun proveOneLane(
        cnf: inout Span<u32>, cn: inout Span<u32>, proof: inout Span<u32>, plen: inout Span<u32>
    ) -> bool {
        if cnf.count < 128 || cn.count < 1 || proof.count < 128 || plen.count < 1 { return false }
        cn[0] = 0
        TcbSatCore.encXor(&cnf, &cn, a: 1, b: 2, dst: 3)
        TcbSatCore.encXor(&cnf, &cn, a: 3, b: 2, dst: 4)
        TcbSatCore.encXor(&cnf, &cn, a: 4, b: 1, dst: 5)
        let p1 = cn[0] as usize
        if p1 < 120 {
            cnf[p1] = 10
            cnf[p1 +% 1] = 0
            cn[0] = (p1 +% 2) as u32
        }
        let clen: usize = (cn[0] as usize) < 128 ? (cn[0] as usize) : 0
        let sat: u32 = TcbSatCore.solveWithRUP(cnf, cnfLength: clen, numberVariables: 5, &proof, &plen)
        let prlen: usize = (plen[0] as usize) < 128 ? (plen[0] as usize) : 0
        sat == 0 && TcbRupCore.verifyRUPProof(&cnf, origLength: clen, proof, proofLength: prlen, numberVariables: 5)
    }

    /// Proves 64-bit XOR involution `((x ^ k) ^ k) == x` across all 64 lanes with independent RUP certification.
    pub static fun proveXorInvolutionCertified() -> bool {
        var allValid = true
        var cnf = Span<u32>(stack: 128)
        var cn = Span<u32>(stack: 2)
        var proof = Span<u32>(stack: 128)
        var plen = Span<u32>(stack: 2)
        for _lane in 0..64 {
            if !TcbSatCore.proveOneLane(&cnf, &cn, &proof, &plen) {
                allValid = false
            }
        }
        allValid
    }
}

test "TcbSatCore certifies 64-bit BV XOR involution via TcbRupCore" {
    expect(TcbSatCore.proveXorInvolutionCertified())
}
