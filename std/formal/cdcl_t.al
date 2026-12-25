/// `al` Branch-and-Bound Linear Integer Arithmetic (`QF_LIA`) solver over [[SimplexLra]].
///
/// ```al
/// let matA: Span<i64> = [2, -2]
/// let rhsB: Span<i64> = [1, -1]
/// let lo: Span<i64> = [0]
/// let hi: Span<i64> = [10]
/// var numOut: Span<i64> = [0]
/// var denOut: Span<i64> = [1]
/// expect(SimplexSolver.checkLra(numVars: 1, numCons: 2, matA, rhsB, lo, hi, &numOut, &denOut) == 1)
/// ```
proven mod al.std.formal.cdcl_t

use al.std.formal.euf
use al.std.formal.simplex_lra
use al.std.formal.verdict

/// Exact Rational Simplex (`QF_LRA`) and Branch-and-Bound (`QF_LIA`) decision procedure.
pub struct SimplexSolver: Sendable {
    /// Checks `QF_LRA` feasibility of `A * x <= b` with `lo[j] <= x[j] <= hi[j]` (`nVars <= 12`, `nRows <= 12`).
    pub static fun checkLra(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        outNum: inout Span<i64>,
        outDen: inout Span<i64>
    ) -> bool {
        SimplexLra.checkLra(nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal, &outNum, &outDen)
    }

    private static fun findFractionalVar(nVars: usize, _ outDen: Span<i64>) -> usize {
        for j in 0..nVars {
            if outDen[j] != 1 {
                return j
            }
        }
        0xFFFF_FFFF
    }

    private static fun pushBox(
        nVars: usize,
        _ loSrc: Span<i64>,
        _ hiSrc: Span<i64>,
        frac: usize,
        newBound: i64,
        isUpper: bool,
        sp: usize,
        stackLo: inout Span<i64>,
        stackHi: inout Span<i64>
    ) -> usize {
        if sp >= 64 {
            return sp
        }
        for j in 0..nVars {
            stackLo[sp *% 12 +% j] = (!isUpper && j == frac) ? newBound : loSrc[j]
            stackHi[sp *% 12 +% j] = (isUpper && j == frac) ? newBound : hiSrc[j]
        }
        sp +% 1
    }

    private static fun copyIntOut(nVars: usize, _ numBuf: Span<i64>, outInt: inout Span<i64>) {
        for j in 0..nVars {
            if j < outInt.count {
                outInt[j] = numBuf[j]
            }
        }
    }

    private static fun popBox(
        nVars: usize,
        sp: usize,
        _ stackLo: Span<i64>,
        _ stackHi: Span<i64>,
        curLo: inout Span<i64>,
        curHi: inout Span<i64>
    ) {
        for j in 0..nVars {
            curLo[j] = stackLo[sp *% 12 +% j]
            curHi[j] = stackHi[sp *% 12 +% j]
        }
    }

    private static fun pushBranches(
        nVars: usize,
        _ curLo: Span<i64>,
        _ curHi: Span<i64>,
        frac: usize,
        _ r: Rational,
        sp: inout Span<usize>,
        stackLo: inout Span<i64>,
        stackHi: inout Span<i64>
    ) -> bool {
        let fl: i64 = Rational.floorInt(r)
        let cl: i64 = Rational.ceilInt(r)
        if fl >= curLo[frac] {
            if sp[0] >= 64 {
                return false
            }
            sp[0] = SimplexSolver.pushBox(
                nVars: nVars, curLo, curHi, frac: frac, newBound: fl, isUpper: true, sp: sp[0], &stackLo, &stackHi
            )
        }
        if cl <= curHi[frac] {
            if sp[0] >= 64 {
                return false
            }
            sp[0] = SimplexSolver.pushBox(
                nVars: nVars, curLo, curHi, frac: frac, newBound: cl, isUpper: false, sp: sp[0], &stackLo, &stackHi
            )
        }
        true
    }

    /// 3-state fail-closed `QF_LIA` feasibility check (`proven` = UNSAT, `refuted` = integer SAT, `unknown` = budget/overflow).
    pub static fun checkLiaVerdict(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        outInt: inout Span<i64>
    ) -> ProofVerdict {
        if nVars == 0 || nVars > 12 || nRows > 12 {
            return ProofVerdict.unknown(.invalidInput)
        }
        var stackLo = Span<i64>(capacity: 64 *% 12)
        var stackHi = Span<i64>(capacity: 64 *% 12)
        for j in 0..nVars {
            stackLo[j] = loVal[j]
            stackHi[j] = hiVal[j]
        }
        var sp: Span<usize> = [1]
        var curLo = Span<i64>(stack: 12)
        var curHi = Span<i64>(stack: 12)
        var numBuf = Span<i64>(stack: 12)
        var denBuf = Span<i64>(stack: 12)
        for _node in 0..256 {
            if sp[0] == 0 {
                return ProofVerdict.proven()
            }
            sp[0] -%= 1
            SimplexSolver.popBox(nVars: nVars, sp: sp[0], stackLo, stackHi, &curLo, &curHi)
            let lv: ProofVerdict = SimplexLra.checkLraVerdict(
                nVars: nVars, nRows: nRows, matA, rhsB, curLo, curHi, &numBuf, &denBuf
            )
            if lv.isProven {
                continue
            }
            if lv.isUnknown {
                return lv
            }
            let frac: usize = SimplexSolver.findFractionalVar(nVars: nVars, denBuf)
            if frac == 0xFFFF_FFFF {
                SimplexSolver.copyIntOut(nVars: nVars, numBuf, &outInt)
                return ProofVerdict.refuted()
            }
            let r = Rational(num: numBuf[frac], den: denBuf[frac])
            if !SimplexSolver.pushBranches(nVars: nVars, curLo, curHi, frac: frac, r, &sp, &stackLo, &stackHi) {
                return ProofVerdict.unknown(.capacityOverflow)
            }
        }
        ProofVerdict.unknown(.budgetExhausted)
    }

    /// Checks `QF_LIA` integer feasibility of `A * x <= b` (`true` iff integer-SAT model found).
    pub static fun checkLia(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        outInt: inout Span<i64>
    ) -> bool {
        SimplexSolver.checkLiaVerdict(nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal, &outInt).isRefuted
    }
}

suite "std.formal.cdcl_t — Exact Rational Simplex LRA & Branch-and-Bound LIA" {
    test "Simplex distinguishes LRA-SAT (2x == 1) from LIA-UNSAT (no integer x with 2x == 1)" {
        let matA: Span<i64> = [2, -2]
        let rhsB: Span<i64> = [1, -1]
        let lo: Span<i64> = [0]
        let hi: Span<i64> = [10]
        var numOut: Span<i64> = [0]
        var denOut: Span<i64> = [1]
        var intOut: Span<i64> = [0]
        let lraSat: bool = SimplexSolver.checkLra(nVars: 1, nRows: 2, matA, rhsB, lo, hi, &numOut, &denOut)
        let liaSat: bool = SimplexSolver.checkLia(nVars: 1, nRows: 2, matA, rhsB, lo, hi, &intOut)
        let mat2: Span<i64> = [1, 1, -1, 0, 0, -1]
        let rhs2: Span<i64> = [5, -2, -3]
        let lo2: Span<i64> = [0, 0]
        let hi2: Span<i64> = [10, 10]
        var int2: Span<i64> = [0, 0]
        let lia2Sat: bool = SimplexSolver.checkLia(nVars: 2, nRows: 3, mat2, rhs2, lo2, hi2, &int2)
        expect(lraSat)
        expect(numOut[0] == 1)
        expect(denOut[0] == 2)
        expect(!liaSat)
        expect(lia2Sat)
        expect(int2[0] == 2)
        expect(int2[1] == 3)
    }
}
