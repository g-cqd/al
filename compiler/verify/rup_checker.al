/// Formally verified `al` independent RUP UNSAT proof certificate checker facade (`proven mod`).
///
/// Delegates 100% of verification math to the single shared C11-seed-safe TCB kernel `compiler.tcb.rup_core`.
proven mod compiler.verify.rup_checker

use compiler.tcb.rup_core

/// Independent `al` Reverse Unit Propagation (RUP) UNSAT proof certificate checker (`TcbRupCore` facade).
pub struct RupChecker {
    /// Returns the negated literal (`lit ^ 1`).
    pub static fun neg(_ lit: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lit >= 2 && lit < 1_000_000
        ensures (result ^ 1) == lit
    } {
        TcbRupCore.neg(lit)
    }

    /// Evaluates literal under assignment `assign[var]` (`0=unassigned`, `1=true`, `2=false`).
    pub static fun literalValue(_ assign: Span<u8>, _ lit: u32) -> u8
    spec { effects no_alloc, no_recursion; ensures result <= 2 } {
        TcbRupCore.literalValue(assign, lit)
    }

    /// Runs unit propagation across `cnf[0..cnfLength)` until fixed point or conflict (`1` = conflict, `0` = ok).
    pub static fun unitPropagate(
        _ cnf: Span<u32>, cnfLength: usize, assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1 && cnfLength <= 1_000_000_000
        ensures result <= 1
    } {
        TcbRupCore.unitPropagate(cnf, cnfLength: cnfLength, &assign, &trail, &tLength)
    }

    /// Independently checks a RUP UNSAT proof trace `proof[0..proofLength)` against `cnf[0..origLength)`.
    pub static fun verifyRUPProof(
        cnf: inout Span<u32>, origLength: usize, _ proof: Span<u32>, proofLength: usize, numberVariables: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires origLength <= 1_000_000_000 && proofLength <= 1_000_000_000 && cnf.count <= 1_000_000_000
    } {
        TcbRupCore.verifyRUPProof(&cnf, origLength: origLength, proof, proofLength: proofLength, numberVariables: numberVariables)
    }
}

test "RupChecker facade certifies valid RUP UNSAT empty-clause derivation and rejects satisfiable CNF" {
    var cnf = Span<u32>(stack: 8)
    cnf[0] = 2
    cnf[1] = 0
    cnf[2] = 3
    cnf[3] = 0
    var proof = Span<u32>(stack: 4)
    proof[0] = 0
    expect(RupChecker.verifyRUPProof(&cnf, origLength: 4, proof, proofLength: 1, numberVariables: 2))
    var satCnf = Span<u32>(stack: 4)
    satCnf[0] = 2
    satCnf[1] = 0
    expect(!RupChecker.verifyRUPProof(&satCnf, origLength: 2, proof, proofLength: 1, numberVariables: 2))
}
