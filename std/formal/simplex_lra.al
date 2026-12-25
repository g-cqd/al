/// `al` exact Rational Simplex (`QF_LRA`) tableau solver (`std/formal/simplex_lra.al`).
///
/// Enforces exact checked rational arithmetic (`CheckedI64`), explicit unbounded-below slack flags (`hasLo`),
/// contradictory-box detection (`lo[j] > hi[j]`), post-solve model self-checking, and 3-state fail-closed
/// [[ProofVerdict]] (`proven` = UNSAT, `refuted` = verified SAT model, `unknown` = budget or overflow).
///
/// ```al
/// var num = Span<i64>(stack: 4)
/// var den = Span<i64>(stack: 4)
/// expect(SimplexLra.checkLra(nVars: 2, nRows: 2, [1, 1, -1, 0], [10, -2], [0, 0], [10, 10], &num, &den))
/// ```
proven mod al.std.formal.simplex_lra

use al.std.formal.checked_math
use al.std.formal.euf
use al.std.formal.verdict

/// Dutertre–de Moura Exact Rational Simplex decision procedure for `QF_LRA`.
pub struct SimplexLra: Sendable {
    private static fun readRat(_ nums: Span<i64>, _ dens: Span<i64>, idx: usize) -> Rational {
        Rational(num: nums[idx], den: dens[idx])
    }

    private static fun writeRat(nums: inout Span<i64>, dens: inout Span<i64>, idx: usize, _ r: Rational) {
        nums[idx] = r.num
        dens[idx] = r.den
    }

    private static fun initTableau(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        tabN: inout Span<i64>,
        tabD: inout Span<i64>,
        valN: inout Span<i64>,
        valD: inout Span<i64>,
        loN: inout Span<i64>,
        hiN: inout Span<i64>
    ) -> bool {
        let total: usize = nVars +% nRows
        for i in 0..nVars {
            let lv: i64 = loVal[i]
            let hv: i64 = hiVal[i]
            valN[i] = (lv <= 0 && hv >= 0) ? 0 : lv
            valD[i] = 1
            loN[i] = lv
            hiN[i] = hv
        }
        for r in 0..nRows {
            let slack: usize = nVars +% r
            var sum: i64 = 0
            for j in 0..nVars {
                let aij: i64 = matA[r *% nVars +% j]
                tabN[r *% total +% j] = aij
                tabD[r *% total +% j] = 1
                let prod: CheckedI64 = CheckedI64.mul(aij, valN[j])
                if !prod.valid {
                    return false
                }
                let next: CheckedI64 = CheckedI64.add(sum, prod.value)
                if !next.valid {
                    return false
                }
                sum = next.value
            }
            for s in 0..nRows {
                tabN[r *% total +% nVars +% s] = (s == r) ? -1 : 0
                tabD[r *% total +% nVars +% s] = 1
            }
            valN[slack] = sum
            valD[slack] = 1
            loN[slack] = 0
            hiN[slack] = rhsB[r]
        }
        true
    }

    private static fun findViolatedBasic(
        nVars: usize,
        nRows: usize,
        _ basicVar: Span<usize>,
        _ valN: Span<i64>,
        _ valD: Span<i64>,
        _ loN: Span<i64>,
        _ hiN: Span<i64>,
        outDir: inout Span<i32>
    ) -> usize {
        for r in 0..nRows {
            let bv: usize = basicVar[r]
            let cur: Rational = SimplexLra.readRat(valN, valD, idx: bv)
            if bv < nVars && Rational.cmp(cur, Rational.fromInt(loN[bv])) < 0 {
                outDir[0] = 1
                return r
            }
            if Rational.cmp(cur, Rational.fromInt(hiN[bv])) > 0 {
                outDir[0] = -1
                return r
            }
        }
        outDir[0] = 0
        0xFFFF_FFFF
    }

    private static fun findEnteringVar(
        row: usize,
        dir: i32,
        nVars: usize,
        total: usize,
        _ isBasic: Span<u8>,
        _ tabN: Span<i64>,
        _ tabD: Span<i64>,
        _ valN: Span<i64>,
        _ valD: Span<i64>,
        _ loN: Span<i64>,
        _ hiN: Span<i64>
    ) -> usize {
        for j in 0..total {
            if isBasic[j] != 0 {
                continue
            }
            let aij: Rational = SimplexLra.readRat(tabN, tabD, idx: row *% total +% j)
            if aij.num == 0 {
                continue
            }
            let xj: Rational = SimplexLra.readRat(valN, valD, idx: j)
            let wantInc: bool = (dir > 0 && aij.num > 0) || (dir < 0 && aij.num < 0)
            if wantInc && Rational.cmp(xj, Rational.fromInt(hiN[j])) < 0 {
                return j
            }
            if !wantInc && (j >= nVars || Rational.cmp(xj, Rational.fromInt(loN[j])) > 0) {
                return j
            }
        }
        0xFFFF_FFFF
    }

    private static fun scalePivotRow(
        row: usize,
        enter: usize,
        negInvPiv: Rational,
        total: usize,
        tabN: inout Span<i64>,
        tabD: inout Span<i64>
    ) -> bool {
        for j in 0..total {
            if j == enter {
                SimplexLra.writeRat(&tabN, &tabD, idx: row *% total +% j, Rational.fromInt(-1))
            } else {
                let c: Rational = SimplexLra.readRat(tabN, tabD, idx: row *% total +% j)
                let scaled: Rational = Rational.mulChecked(c, negInvPiv)
                if !scaled.isValid {
                    return false
                }
                SimplexLra.writeRat(&tabN, &tabD, idx: row *% total +% j, scaled)
            }
        }
        true
    }

    private static fun eliminateOtherRows(
        row: usize,
        enter: usize,
        nRows: usize,
        total: usize,
        tabN: inout Span<i64>,
        tabD: inout Span<i64>
    ) -> bool {
        for r in 0..nRows {
            if r == row {
                continue
            }
            let factor: Rational = SimplexLra.readRat(tabN, tabD, idx: r *% total +% enter)
            if factor.num == 0 {
                continue
            }
            SimplexLra.writeRat(&tabN, &tabD, idx: r *% total +% enter, Rational.fromInt(0))
            for j in 0..total {
                if j == enter {
                    continue
                }
                let oldC: Rational = SimplexLra.readRat(tabN, tabD, idx: r *% total +% j)
                let addC: Rational = Rational.mulChecked(factor, SimplexLra.readRat(tabN, tabD, idx: row *% total +% j))
                let sumC: Rational = Rational.addChecked(oldC, addC)
                if !addC.isValid || !sumC.isValid {
                    return false
                }
                SimplexLra.writeRat(&tabN, &tabD, idx: r *% total +% j, sumC)
            }
        }
        true
    }

    private static fun updateValuesAndPivot(
        row: usize,
        enter: usize,
        target: Rational,
        nRows: usize,
        total: usize,
        basicVar: inout Span<usize>,
        isBasic: inout Span<u8>,
        tabN: inout Span<i64>,
        tabD: inout Span<i64>,
        valN: inout Span<i64>,
        valD: inout Span<i64>
    ) -> bool {
        let leave: usize = basicVar[row]
        let piv: Rational = SimplexLra.readRat(tabN, tabD, idx: row *% total +% enter)
        let curLeave: Rational = SimplexLra.readRat(valN, valD, idx: leave)
        let deltaEnter: Rational = Rational.divChecked(Rational.subChecked(target, curLeave), piv)
        let newEnter: Rational = Rational.addChecked(SimplexLra.readRat(valN, valD, idx: enter), deltaEnter)
        let negInvPiv: Rational = Rational.divChecked(Rational.fromInt(-1), piv)
        if !deltaEnter.isValid || !newEnter.isValid || !negInvPiv.isValid {
            return false
        }
        SimplexLra.writeRat(&valN, &valD, idx: enter, newEnter)
        SimplexLra.writeRat(&valN, &valD, idx: leave, target)
        for r in 0..nRows {
            if r == row {
                continue
            }
            let bv: usize = basicVar[r]
            let arj: Rational = SimplexLra.readRat(tabN, tabD, idx: r *% total +% enter)
            let upd: Rational = Rational.addChecked(SimplexLra.readRat(valN, valD, idx: bv), Rational.mulChecked(arj, deltaEnter))
            if !upd.isValid {
                return false
            }
            SimplexLra.writeRat(&valN, &valD, idx: bv, upd)
        }
        if !SimplexLra.scalePivotRow(row: row, enter: enter, negInvPiv: negInvPiv, total: total, &tabN, &tabD) {
            return false
        }
        if !SimplexLra.eliminateOtherRows(row: row, enter: enter, nRows: nRows, total: total, &tabN, &tabD) {
            return false
        }
        isBasic[leave] = 0
        isBasic[enter] = 1
        basicVar[row] = enter
        true
    }

    private static fun verifyModel(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        _ valN: Span<i64>,
        _ valD: Span<i64>
    ) -> bool {
        for j in 0..nVars {
            let xj: Rational = SimplexLra.readRat(valN, valD, idx: j)
            if !xj.isValid || Rational.cmp(xj, Rational.fromInt(loVal[j])) < 0 || Rational.cmp(xj, Rational.fromInt(hiVal[j])) > 0 {
                return false
            }
        }
        for r in 0..nRows {
            var acc = Rational.fromInt(0)
            for j in 0..nVars {
                let term: Rational = Rational.mulChecked(Rational.fromInt(matA[r *% nVars +% j]), SimplexLra.readRat(valN, valD, idx: j))
                acc = Rational.addChecked(acc, term)
                if !term.isValid || !acc.isValid {
                    return false
                }
            }
            if Rational.cmp(acc, Rational.fromInt(rhsB[r])) > 0 {
                return false
            }
        }
        true
    }

    private static fun copySolution(
        nVars: usize,
        _ valN: Span<i64>,
        _ valD: Span<i64>,
        outNum: inout Span<i64>,
        outDen: inout Span<i64>
    ) {
        for j in 0..nVars {
            if j < outNum.count && j < outDen.count {
                outNum[j] = valN[j]
                outDen[j] = valD[j]
            }
        }
    }

    private static fun isValidInput(nVars: usize, nRows: usize, _ matA: Span<i64>, _ rhsB: Span<i64>, _ loVal: Span<i64>, _ hiVal: Span<i64>) -> bool {
        nVars > 0 && nVars <= 12 && nRows <= 12 && nRows *% nVars <= matA.count
            && nRows <= rhsB.count && nVars <= loVal.count && nVars <= hiVal.count
    }

    private static fun hasContradictoryBox(nVars: usize, _ loVal: Span<i64>, _ hiVal: Span<i64>) -> bool {
        for j in 0..nVars {
            if loVal[j] > hiVal[j] {
                return true
            }
        }
        false
    }

    private static fun initBasis(nVars: usize, nRows: usize, basicVar: inout Span<usize>, isBasic: inout Span<u8>) {
        for j in 0..nVars {
            isBasic[j] = 0
        }
        for r in 0..nRows {
            basicVar[r] = nVars +% r
            isBasic[nVars +% r] = 1
        }
    }

    /// 3-state fail-closed `QF_LRA` feasibility check (`proven` = UNSAT, `refuted` = model-verified SAT, `unknown` = budget/overflow).
    pub static fun checkLraVerdict(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        outNum: inout Span<i64>,
        outDen: inout Span<i64>
    ) -> ProofVerdict {
        if !SimplexLra.isValidInput(nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal) {
            return ProofVerdict.unknown(.invalidInput)
        }
        if SimplexLra.hasContradictoryBox(nVars: nVars, loVal, hiVal) {
            return ProofVerdict.proven()
        }
        let total: usize = nVars +% nRows
        var tabN = Span<i64>(stack: 576)
        var tabD = Span<i64>(stack: 576)
        var valN = Span<i64>(stack: 32)
        var valD = Span<i64>(stack: 32)
        var loN = Span<i64>(stack: 32)
        var hiN = Span<i64>(stack: 32)
        var basicVar = Span<usize>(stack: 16)
        var isBasic = Span<u8>(stack: 32)
        SimplexLra.initBasis(nVars: nVars, nRows: nRows, &basicVar, &isBasic)
        if !SimplexLra.initTableau(
            nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal,
            &tabN, &tabD, &valN, &valD, &loN, &hiN
        ) {
            return ProofVerdict.unknown(.arithmeticOverflow)
        }
        var dirOut: Span<i32> = [0]
        for _piv in 0..256 {
            let badRow: usize = SimplexLra.findViolatedBasic(
                nVars: nVars, nRows: nRows, basicVar, valN, valD, loN, hiN, &dirOut
            )
            if badRow == 0xFFFF_FFFF {
                if !SimplexLra.verifyModel(nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal, valN, valD) {
                    return ProofVerdict.unknown(.selfCheckFailed)
                }
                SimplexLra.copySolution(nVars: nVars, valN, valD, &outNum, &outDen)
                return ProofVerdict.refuted()
            }
            let enter: usize = SimplexLra.findEnteringVar(
                row: badRow, dir: dirOut[0], nVars: nVars, total: total, isBasic, tabN, tabD, valN, valD, loN, hiN
            )
            if enter == 0xFFFF_FFFF {
                return ProofVerdict.proven()
            }
            let bv: usize = basicVar[badRow]
            let target = Rational.fromInt(dirOut[0] > 0 ? loN[bv] : hiN[bv])
            if !SimplexLra.updateValuesAndPivot(
                row: badRow, enter: enter, target: target, nRows: nRows, total: total,
                &basicVar, &isBasic, &tabN, &tabD, &valN, &valD
            ) {
                return ProofVerdict.unknown(.arithmeticOverflow)
            }
        }
        ProofVerdict.unknown(.budgetExhausted)
    }

    /// Checks `QF_LRA` feasibility of `A * x <= b` with `lo[j] <= x[j] <= hi[j]` (`true` iff model-verified SAT).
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
        SimplexLra.checkLraVerdict(nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal, &outNum, &outDen).isRefuted
    }
}

suite "SimplexLra Exact Rational QF_LRA Feasibility" {
    test "solves feasible 2-variable linear system, rejects empty boxes, handles <-1e12 slacks & overflow fail-closed" {
        let matA: Span<i64> = [1, 1, -1, 0]
        let rhsB: Span<i64> = [10, -2]
        let lo: Span<i64> = [0, 0]
        let hi: Span<i64> = [10, 10]
        var num = Span<i64>(stack: 4)
        var den = Span<i64>(stack: 4)
        expect(SimplexLra.checkLra(nVars: 2, nRows: 2, matA, rhsB, lo, hi, &num, &den))
        expect(den[0] > 0 && num[0] >= 2 *% den[0])

        // Contradictory empty box lo > hi (nRows = 0) -> proven UNSAT (never SAT!)
        let emptyV: ProofVerdict = SimplexLra.checkLraVerdict(nVars: 1, nRows: 0, [0], [0], [10], [5], &num, &den)
        expect(emptyV.isProven)

        // Large negative slack < -1e12 stays feasible (no artificial -1e12 slack floor!)
        let negV: ProofVerdict = SimplexLra.checkLraVerdict(
            nVars: 1, nRows: 2, [1, 1], [-1_500_000_000_000, -1_500_000_000_000], [-2_000_000_000_000], [0], &num, &den
        )
        expect(negV.isRefuted)

        // 10^12 * 18_446_744 overflows i64 -> fails closed to unknown(.arithmeticOverflow) (never bogus SAT!)
        let ovfV: ProofVerdict = SimplexLra.checkLraVerdict(
            nVars: 1, nRows: 1, [1_000_000_000_000], [0], [18_446_744], [20_000_000], &num, &den
        )
        expect(ovfV.isUnknown && ovfV.reason == .arithmeticOverflow)
    }
}
