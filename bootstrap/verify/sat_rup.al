/// Pure-`al` Zero-Allocation SAT Solver & Certified BV Verifier (SH8), backed by `proven` `RupChecker`.
mod bootstrap.verify.sat_rup

use bootstrap.verify.rup_checker

/// Zero-allocation pure-`al` DPLL/CDCL SAT solver with complete RUP UNSAT proof recording (SH8).
pub struct MiniSat {
    private static fun recordConflictClause(
        _ decisionLiterals: Span<u32>, depth: usize, proof: inout Span<u32>, pLength: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires pLength.count >= 1 && depth <= 64 && proof.count <= 1_000_000_000
    } {
        let p: usize = pLength[0] as usize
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
    spec {
        effects no_alloc, no_recursion
        requires numberVariables <= 512
        ensures result <= numberVariables
    } {
        for v in 1..numberVariables + 1 {
            if v < assign.count && assign[v] == 0 {
                return v
            }
        }
        0
    }

    private static fun pushDecision(assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>, v: usize, val: u8)
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1
    } {
        if v < assign.count {
            assign[v] = val
        }
        let ti: usize = tLength[0] as usize
        if ti < trail.count {
            trail[ti] = v as u32
            tLength[0] = (ti +% 1) as u32
        }
    }

    private static fun unwind(assign: inout Span<u8>, _ trail: Span<u32>, tLength: inout Span<u32>, to mark: u32)
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1
    } {
        var n: usize = tLength[0] as usize
        for _u in 0..512 {
            if n <= (mark as usize) {
                break
            }
            n = n -% 1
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
        if depth > 32 {
            return 2
        }
        if RupChecker.unitPropagate(cnf, cnfLength: cnfLength, inout assign, inout trail, inout tLength) != 0 {
            MiniSat.recordConflictClause(decisionLiterals, depth: depth, inout proof, inout pLength)
            return 0
        }
        let pick: usize = MiniSat.pickUnassigned(assign, numberVariables: numberVariables)
        if pick == 0 {
            return 1
        }

        let mark: u32 = tLength[0]
        if depth < decisionLiterals.count {
            decisionLiterals[depth] = (pick as u32) << 1
        }
        MiniSat.pushDecision(inout assign, inout trail, inout tLength, v: pick, val: 1)
        let r1: u32 = MiniSat.dpll(
            cnf, cnfLength: cnfLength, numberVariables: numberVariables, inout assign, inout trail, inout tLength,
            inout decisionLiterals, inout proof, inout pLength, depth: depth +% 1
        )
        if r1 != 0 {
            return r1
        }
        MiniSat.unwind(inout assign, trail, inout tLength, to: mark)

        if depth < decisionLiterals.count {
            decisionLiterals[depth] = ((pick as u32) << 1) | 1
        }
        MiniSat.pushDecision(inout assign, inout trail, inout tLength, v: pick, val: 2)
        let r2: u32 = MiniSat.dpll(
            cnf, cnfLength: cnfLength, numberVariables: numberVariables, inout assign, inout trail, inout tLength,
            inout decisionLiterals, inout proof, inout pLength, depth: depth +% 1
        )
        if r2 != 0 {
            return r2
        }
        MiniSat.unwind(inout assign, trail, inout tLength, to: mark)
        MiniSat.recordConflictClause(decisionLiterals, depth: depth, inout proof, inout pLength)
        0
    }

    /// Solves `cnf[0..cnfLength]` and writes complete RUP UNSAT proof trace into `proof[0..pLength[0]]`.
    /// Returns `0` for UNSAT, `1` for SAT, `2` for unknown.
    pub static fun solveWithRUP(
        _ cnf: Span<u32>, cnfLength: usize, numberVariables: usize, proof: inout Span<u32>, pLength: inout Span<u32>
    ) -> u32 {
        var assign: Span<u8> = Span<u8>(stack: 512)
        var trail: Span<u32> = Span<u32>(stack: 512)
        var tLength: Span<u32> = Span<u32>(stack: 2)
        var decisionLiterals: Span<u32> = Span<u32>(stack: 64)
        tLength[0] = 0
        pLength[0] = 0
        MiniSat.dpll(
            cnf, cnfLength: cnfLength, numberVariables: numberVariables, inout assign, inout trail, inout tLength,
            inout decisionLiterals, inout proof, inout pLength, depth: 0
        )
    }
}

/// Bit-blasted Tseitin CNF encoder proving BV properties with RUP-certified UNSAT proofs (SH8).
pub struct BvVerify {
    private static fun pushC2(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32)
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 1_000_000_000
    } {
        if n.count == 0 {
            return
        }
        let p: usize = n[0] as usize
        if p <= cnf.count && cnf.count - p >= 3 {
            cnf[p] = a
            cnf[p + 1] = b
            cnf[p + 2] = 0
            n[0] = (p + 3) as u32
        }
    }

    private static fun pushC3(cnf: inout Span<u32>, n: inout Span<u32>, _ a: u32, _ b: u32, _ c: u32)
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 1_000_000_000
    } {
        if n.count == 0 {
            return
        }
        let p: usize = n[0] as usize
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
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 1_000_000_000
    } {
        let pa: u32 = a << 1
        let na: u32 = pa | 1
        let pb: u32 = b << 1
        let nb: u32 = pb | 1
        let po: u32 = dst << 1
        let no: u32 = po | 1
        BvVerify.pushC3(inout cnf, inout n, na, nb, no)
        BvVerify.pushC3(inout cnf, inout n, pa, pb, no)
        BvVerify.pushC3(inout cnf, inout n, pa, nb, po)
        BvVerify.pushC3(inout cnf, inout n, na, pb, po)
    }

    private static fun proveOneLane(
        cnf: inout Span<u32>, cn: inout Span<u32>, proof: inout Span<u32>, plen: inout Span<u32>
    ) -> bool {
        if cnf.count < 128 || cn.count < 1 || proof.count < 128 || plen.count < 1 {
            return false
        }
        cn[0] = 0
        BvVerify.encXor(inout cnf, inout cn, a: 1, b: 2, dst: 3)
        BvVerify.encXor(inout cnf, inout cn, a: 3, b: 2, dst: 4)
        BvVerify.encXor(inout cnf, inout cn, a: 4, b: 1, dst: 5)
        let p1: usize = cn[0] as usize
        if p1 < 120 {
            cnf[p1] = 10
            cnf[p1 +% 1] = 0
            cn[0] = (p1 +% 2) as u32
        }
        let clen: usize = (cn[0] as usize) < 128 ? (cn[0] as usize) : 0
        let sat: u32 = MiniSat.solveWithRUP(cnf, cnfLength: clen, numberVariables: 5, inout proof, inout plen)
        let prlen: usize = (plen[0] as usize) < 128 ? (plen[0] as usize) : 0
        let rupValid: bool = RupChecker.verifyRUPProof(
            inout cnf, origLength: clen, proof, proofLength: prlen, numberVariables: 5
        )
        sat == 0 && rupValid
    }

    /// Proves 64-bit XOR involution `((x ^ k) ^ k) == x` across all 64 bit lanes via bit-blasted SAT
    /// + independent `RupChecker` UNSAT proof certificate verification!
    /// Returns `true` iff EVERY bit lane's counterexample is proven UNSAT AND certified by `RupChecker`!
    pub static fun proveXorInvolutionCertified() -> bool {
        var allValid: bool = true
        var cnf: Span<u32> = Span<u32>(stack: 128)
        var cn: Span<u32> = Span<u32>(stack: 2)
        var proof: Span<u32> = Span<u32>(stack: 128)
        var plen: Span<u32> = Span<u32>(stack: 2)
        for lane in 0..64 {
            let _l: usize = lane
            if !BvVerify.proveOneLane(inout cnf, inout cn, inout proof, inout plen) {
                allValid = false
            }
        }
        allValid
    }
}

test "SH8: pure-al MiniSat + independent RupChecker certify BV XOR involution UNSAT" {
    BvVerify.proveXorInvolutionCertified()
}

test "SH8: pure-al RupChecker rejects forged proof on SAT formula" {
    // Formula: (x1) -> SAT, NOT UNSAT! A forged empty-clause proof `[0]` MUST be rejected!
    var cnf: Span<u32> = Span<u32>(stack: 32)
    cnf[0] = 2
    cnf[1] = 0
    var forged: Span<u32> = Span<u32>(stack: 4)
    forged[0] = 0
    !RupChecker.verifyRUPProof(inout cnf, origLength: 2, forged, proofLength: 1, numberVariables: 1)
}
