/// Claim fixture (Independent Proof TCB): `RupChecker` and `LratChecker` MUST reject forged empty clauses,
/// satisfiable-CNF refutation attempts, and incomplete LRAT clause-ID hint chains.
proven mod fixtures.verify.claims.forged_rup_lrat_proofs

use al.std.formal.lrat
use al.std.formal.rup

test "RupChecker and LratChecker reject forged, satisfiable-CNF and bad-hint proofs" {
    var cnf1: Span<u32> = [2, 0, 4, 0, 0, 0, 0, 0]
    let forgedEmpty: Span<u32> = [0]
    let forgedNeg: Span<u32> = [3, 0, 0]
    expect(!RupChecker.verifyUnsat(&cnf1, origCnfLen: 4, proof: forgedEmpty, proofLen: 1, numVars: 2))
    expect(!RupChecker.verifyUnsat(&cnf1, origCnfLen: 4, proof: forgedNeg, proofLen: 3, numVars: 2))

    var cnf2: Span<u32> = [2, 0, 3, 0, 0, 0]
    var offsets: Span<u32> = [0, 0, 0, 0]
    let badHint: Span<u32> = [3, 0, 1, 0]
    expect(!LratChecker.verifyUnsat(&cnf2, origCnfLen: 4, &offsets, badHint, proofLen: 4, numVars: 1))
}
