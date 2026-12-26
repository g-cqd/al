/// Trusted Computing Base (TCB) Zero-Trust SAT / Linear-Constraint Model Evaluator (`proven mod`, `no_alloc`).
///
/// Implements the ADR Pillar 1 self-checking SAT postcondition: independently evaluates any candidate
/// assignment returned by an untrusted solver (`CdclEngine`, `SimplexLra`, `DiffGraph`, `SmtSolver`)
/// directly against the original input constraints using overflow-checked `CheckedI64` arithmetic.
///
/// Any dropped clause, arithmetic wrap, or contradictory box bound is caught deterministically here
/// and downgraded to `ProofVerdict.unknown(.internalCheckFailed)` instead of leaking a bogus `SAT`.
///
/// ```al
/// // CNF: (x1 | x2) & (!x1 | x2), model: x1=false(2), x2=true(1)
/// let cnf: Span<u32> = [2, 4, 0, 3, 4, 0]
/// let model: Span<u8> = [0, 2, 1]
/// expect(ModelEvalKernel.verifyCnfModel(cnf, cnfLen: 6, numVars: 2, model).isProven)
/// ```
proven mod al.std.formal.model_eval

use al.std.core.ops
use al.std.formal.checked_math
use al.std.formal.lrat_ops
use al.std.formal.verdict

/// Zero-search, zero-allocation independent model evaluator for CNF, `DiffGraph`, and rational `LRA` (`@budget(0, 0)`).
pub struct ModelEvalKernel: Sendable {
    private static fun litSatisfied(_ lit: u32, numVars: usize, _ model: Span<u8>) -> i32
    spec { effects no_alloc, no_recursion } {
        if !LratOps.isValidLit(lit, numVars: numVars) {
            return -1
        }
        let v = (lit >> 1) as usize
        if v >= model.count || (model[v] != 1 && model[v] != 2) {
            return -1
        }
        LratOps.litValue(model, lit) == 1 ? 1 : 0
    }

    /// Verifies that `model[1..=numVars]` (`1` = true, `2` = false) satisfies EVERY clause in `cnf[0..cnfLen)`.
    /// Rejects malformed/unterminated clauses, empty clauses, invalid literals, and unassigned variables.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verifyCnfModel(
        _ cnf: Span<u32>,
        cnfLen: usize,
        numVars: usize,
        _ model: Span<u8>
    ) -> ProofVerdict
    spec { effects no_alloc, no_recursion } {
        if numVars == 0 || cnfLen > cnf.count || numVars +% 1 > model.count {
            return ProofVerdict.unknown(.invalidInput)
        }
        var inClause = false
        var clauseSat = false
        for i in 0..cnfLen {
            let lit: u32 = cnf[i]
            if lit == 0 {
                if !inClause || !clauseSat {
                    return ProofVerdict.refuted()
                }
                inClause = false
                clauseSat = false
            } else {
                inClause = true
                let sat: i32 = ModelEvalKernel.litSatisfied(lit, numVars: numVars, model)
                if sat < 0 {
                    return ProofVerdict.unknown(.invalidInput)
                }
                if sat == 1 {
                    clauseSat = true
                }
            }
        }
        if inClause {
            return ProofVerdict.unknown(.invalidInput)
        }
        ProofVerdict.proven()
    }

    private static fun checkLraRow(
        row: usize,
        nVars: usize,
        _ matA: Span<i64>,
        rhsB: i64,
        _ solNum: Span<i64>,
        _ solDen: Span<i64>
    ) -> ProofVerdict
    spec { effects no_alloc, no_recursion } {
        var accNum: i64 = 0
        var accDen: i64 = 1
        for j in 0..nVars {
            let aij: i64 = matA[row *% nVars +% j]
            if aij == 0 {
                continue
            }
            let d: i64 = solDen[j]
            if d <= 0 {
                return ProofVerdict.unknown(.invalidInput)
            }
            let prod: CheckedI64 = CheckedI64.mul(aij, solNum[j])
            let term1: CheckedI64 = CheckedI64.mul(accNum, d)
            let term2: CheckedI64 = CheckedI64.mul(prod.value, accDen)
            let nextNum: CheckedI64 = CheckedI64.add(term1.value, term2.value)
            let nextDen: CheckedI64 = CheckedI64.mul(accDen, d)
            if !prod.valid || !term1.valid || !term2.valid || !nextNum.valid || !nextDen.valid || nextDen.value <= 0 {
                return ProofVerdict.unknown(.arithmeticOverflow)
            }
            accNum = nextNum.value
            accDen = nextDen.value
        }
        let cmp: i32 = CheckedI64.cmpSignedPosProducts(accNum, 1, rhsB, accDen)
        cmp <= 0 ? ProofVerdict.proven() : ProofVerdict.refuted()
    }

    private static fun checkLraBox(
        nVars: usize,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        _ solNum: Span<i64>,
        _ solDen: Span<i64>
    ) -> ProofVerdict
    spec { effects no_alloc, no_recursion } {
        for j in 0..nVars {
            let d: i64 = solDen[j]
            if d <= 0 {
                return ProofVerdict.unknown(.invalidInput)
            }
            if loVal[j] > hiVal[j] {
                return ProofVerdict.refuted()
            }
            let cmpLo: i32 = CheckedI64.cmpSignedPosProducts(solNum[j], 1, loVal[j], d)
            let cmpHi: i32 = CheckedI64.cmpSignedPosProducts(solNum[j], 1, hiVal[j], d)
            if cmpLo < 0 || cmpHi > 0 {
                return ProofVerdict.refuted()
            }
        }
        ProofVerdict.proven()
    }

    private static fun hasValidLraShapes(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        _ solNum: Span<i64>,
        _ solDen: Span<i64>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if nVars == 0 || nVars > 64 || nRows > 64 {
            return false
        }
        if nRows *% nVars > matA.count || nRows > rhsB.count {
            return false
        }
        nVars <= loVal.count && nVars <= hiVal.count && nVars <= solNum.count && nVars <= solDen.count
    }

    /// Independently verifies that rational point `x_j = solNum[j] / solDen[j]` (`solDen[j] > 0`)
    /// satisfies EVERY inequality `A * x <= b` and EVERY box bound `lo[j] <= x_j <= hi[j]`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verifyRationalLraModel(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        _ solNum: Span<i64>,
        _ solDen: Span<i64>
    ) -> ProofVerdict
    spec { effects no_alloc, no_recursion } {
        if !ModelEvalKernel.hasValidLraShapes(
            nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal, solNum, solDen
        ) {
            return ProofVerdict.unknown(.invalidInput)
        }
        let boxV: ProofVerdict = ModelEvalKernel.checkLraBox(nVars: nVars, loVal, hiVal, solNum, solDen)
        if !boxV.isProven {
            return boxV
        }
        for r in 0..nRows {
            let rv: ProofVerdict = ModelEvalKernel.checkLraRow(
                row: r, nVars: nVars, matA, rhsB: rhsB[r], solNum, solDen
            )
            if !rv.isProven {
                return rv
            }
        }
        ProofVerdict.proven()
    }

    private static fun hasValidDiffShapes(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ model: Span<i64>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        numNodes > 0 && numNodes <= 256 && edgeCount <= src.count && edgeCount <= dst.count
            && edgeCount <= wt.count && model.count >= numNodes
    }

    /// Independently verifies that `model[0..numNodes)` satisfies every difference constraint `x_dst - x_src <= wt`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verifyDiffModel(
        numNodes: usize,
        edgeCount: usize,
        _ src: Span<u32>,
        _ dst: Span<u32>,
        _ wt: Span<i64>,
        _ model: Span<i64>
    ) -> ProofVerdict
    spec { effects no_alloc, no_recursion } {
        if !ModelEvalKernel.hasValidDiffShapes(
            numNodes: numNodes, edgeCount: edgeCount, src, dst, wt, model
        ) {
            return ProofVerdict.unknown(.invalidInput)
        }
        for e in 0..edgeCount {
            let u = src[e] as usize
            let v = dst[e] as usize
            if u >= numNodes || v >= numNodes {
                return ProofVerdict.unknown(.invalidInput)
            }
            let rhs: CheckedI64 = CheckedI64.add(model[u], wt[e])
            if rhs.valid {
                if model[v] > rhs.value {
                    return ProofVerdict.refuted()
                }
            } else if wt[e] < 0 {
                return ProofVerdict.refuted()
            }
        }
        ProofVerdict.proven()
    }
}

suite "al.std.formal.model_eval — TCB Zero-Trust SAT / LRA / DiffGraph Model Evaluator" {
    test "validates genuine CNF/LRA/Diff models and rejects bogus assignments, bad boxes, and overflows" {
        // 1. CNF model verification: (x1 | x2) & (!x1 | x2)
        let cnf: Span<u32> = [2, 4, 0, 3, 4, 0]
        let okM: Span<u8> = [0, 2, 1]
        let badM: Span<u8> = [0, 1, 2]
        let unterm: Span<u32> = [2, 4]
        expect(ModelEvalKernel.verifyCnfModel(cnf, cnfLen: 6, numVars: 2, okM).isProven)
        expect(ModelEvalKernel.verifyCnfModel(cnf, cnfLen: 6, numVars: 2, badM).isRefuted)
        expect(ModelEvalKernel.verifyCnfModel(unterm, cnfLen: 2, numVars: 2, okM).isUnknown)

        // 2. Rational LRA model: 2*x <= 3 over [1, 2] satisfied by x = 3/2, violated by x = 2/1 or inverted box [3, 1]
        expect(ModelEvalKernel.verifyRationalLraModel(nVars: 1, nRows: 1, [2], [3], [1], [2], [3], [2]).isProven)
        expect(ModelEvalKernel.verifyRationalLraModel(nVars: 1, nRows: 1, [2], [3], [1], [2], [2], [1]).isRefuted)
        expect(ModelEvalKernel.verifyRationalLraModel(nVars: 1, nRows: 1, [2], [3], [3], [1], [3], [2]).isRefuted)

        // 3. DiffGraph model: x1 - x0 <= -1 satisfied by [5, 4], violated by [5, 5]
        expect(ModelEvalKernel.verifyDiffModel(numNodes: 2, edgeCount: 1, [0], [1], [-1], [5, 4]).isProven)
        expect(ModelEvalKernel.verifyDiffModel(numNodes: 2, edgeCount: 1, [0], [1], [-1], [5, 5]).isRefuted)
    }
}
