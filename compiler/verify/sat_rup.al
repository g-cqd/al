/// `al` Zero-Allocation SAT Solver & Certified BV Verifier facade (`proven mod`),
/// delegating 100% of solving and RUP certification to `compiler.tcb.sat_core` + `compiler.tcb.rup_core`.
proven mod compiler.verify.sat_rup

use compiler.tcb.rup_core
use compiler.tcb.sat_core
use compiler.verify.rup_checker

/// Zero-allocation `al` DPLL SAT solver with complete RUP UNSAT proof recording (`TcbSatCore` facade).
pub struct MiniSat {
    /// Solves `cnf[0..cnfLength)` and writes complete RUP UNSAT proof trace into `proof[0..pLength[0])`.
    /// Returns `0` for UNSAT, `1` for SAT, `2` for unknown.
    pub static fun solveWithRUP(
        _ cnf: Span<u32>, cnfLength: usize, numberVariables: usize, proof: inout Span<u32>, pLength: inout Span<u32>
    ) -> u32 {
        TcbSatCore.solveWithRUP(cnf, cnfLength: cnfLength, numberVariables: numberVariables, &proof, &pLength)
    }
}

/// Bit-blasted Tseitin CNF encoder proving BV properties with RUP-certified UNSAT proofs (`TcbSatCore` facade).
pub struct BvVerify {
    /// Encodes `dst <-> (a ^ b)` in 4 Tseitin clauses.
    pub static fun encXor(cnf: inout Span<u32>, n: inout Span<u32>, a: u32, b: u32, dst: u32)
    spec { effects no_alloc, no_recursion; requires cnf.count <= 1_000_000_000 } {
        TcbSatCore.encXor(&cnf, &n, a: a, b: b, dst: dst)
    }

    /// Proves 64-bit XOR involution `((x ^ k) ^ k) == x` across all 64 bit lanes with independent RUP verification.
    pub static fun proveXorInvolutionCertified() -> bool {
        TcbSatCore.proveXorInvolutionCertified()
    }
}

test "SH8: al MiniSat + independent RupChecker certify BV XOR involution UNSAT" {
    expect(BvVerify.proveXorInvolutionCertified())
}

test "SH8: al RupChecker rejects forged proof on SAT formula" {
    var cnf = Span<u32>(stack: 32)
    cnf[0] = 2
    cnf[1] = 0
    var forged = Span<u32>(stack: 4)
    forged[0] = 0
    expect(!RupChecker.verifyRUPProof(&cnf, origLength: 2, forged, proofLength: 1, numberVariables: 1))
    expect(!TcbRupCore.verifyRUPProof(&cnf, origLength: 2, forged, proofLength: 1, numberVariables: 1))
}
