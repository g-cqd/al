/// Pure-`al` exact Rational Simplex (`QF_LRA`) tableau solver (`std/formal/simplex_lra.al`).
///
/// ```al
/// var num = Span<i64>(stack: 4)
/// var den = Span<i64>(stack: 4)
/// expect(SimplexLra.checkLra(numVars: 2, numCons: 2, [1, 1, -1, 0], [10, -2], [0, 0], [10, 10], &num, &den) == 1)
/// ```
proven mod al.std.formal.simplex_lra

use al.std.formal.euf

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
    ) {
        let total: usize = nVars +% nRows
        for i in 0..nVars {
            let lv: i64 = loVal[i]
            valN[i] = lv > -1_000_000_000 ? lv : 0
            valD[i] = 1
            loN[i] = lv
            hiN[i] = hiVal[i]
        }
        for r in 0..nRows {
            let slack: usize = nVars +% r
            var sum: i64 = 0
            for j in 0..nVars {
                let aij: i64 = matA[r *% nVars +% j]
                tabN[r *% total +% j] = aij
                tabD[r *% total +% j] = 1
                sum = sum +% aij *% valN[j]
            }
            for s in 0..nRows {
                tabN[r *% total +% nVars +% s] = (s == r) ? -1 : 0
                tabD[r *% total +% nVars +% s] = 1
            }
            valN[slack] = sum
            valD[slack] = 1
            loN[slack] = -1_000_000_000_000
            hiN[slack] = rhsB[r]
        }
    }

    private static fun findViolatedBasic(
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
            if Rational.cmp(cur, Rational.fromInt(loN[bv])) < 0 {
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
            if !wantInc && Rational.cmp(xj, Rational.fromInt(loN[j])) > 0 {
                return j
            }
        }
        0xFFFF_FFFF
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
    ) {
        let leave: usize = basicVar[row]
        let piv: Rational = SimplexLra.readRat(tabN, tabD, idx: row *% total +% enter)
        let curLeave: Rational = SimplexLra.readRat(valN, valD, idx: leave)
        let deltaEnter = Rational.div(Rational.sub(target, curLeave), piv)
        let newEnter = Rational.add(SimplexLra.readRat(valN, valD, idx: enter), deltaEnter)
        SimplexLra.writeRat(&valN, &valD, idx: enter, newEnter)
        SimplexLra.writeRat(&valN, &valD, idx: leave, target)
        for r in 0..nRows {
            if r == row {
                continue
            }
            let bv: usize = basicVar[r]
            let arj: Rational = SimplexLra.readRat(tabN, tabD, idx: r *% total +% enter)
            let upd = Rational.add(SimplexLra.readRat(valN, valD, idx: bv), Rational.mul(arj, deltaEnter))
            SimplexLra.writeRat(&valN, &valD, idx: bv, upd)
        }
        let negInvPiv = Rational.div(Rational.fromInt(-1), piv)
        for j in 0..total {
            if j == enter {
                SimplexLra.writeRat(&tabN, &tabD, idx: row *% total +% j, Rational.fromInt(-1))
            } else {
                let c: Rational = SimplexLra.readRat(tabN, tabD, idx: row *% total +% j)
                SimplexLra.writeRat(&tabN, &tabD, idx: row *% total +% j, Rational.mul(c, negInvPiv))
            }
        }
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
                let addC = Rational.mul(factor, SimplexLra.readRat(tabN, tabD, idx: row *% total +% j))
                SimplexLra.writeRat(&tabN, &tabD, idx: r *% total +% j, Rational.add(oldC, addC))
            }
        }
        isBasic[leave] = 0
        isBasic[enter] = 1
        basicVar[row] = enter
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

    private static fun isValidInput(nVars: usize, nRows: usize, _ matA: Span<i64>, _ rhsB: Span<i64>) -> bool {
        nVars > 0 && nVars <= 12 && nRows <= 12 && nRows *% nVars <= matA.count && nRows <= rhsB.count
    }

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
        if !SimplexLra.isValidInput(nVars: nVars, nRows: nRows, matA, rhsB) {
            return false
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
        for j in 0..nVars {
            isBasic[j] = 0
        }
        for r in 0..nRows {
            basicVar[r] = nVars +% r
            isBasic[nVars +% r] = 1
        }
        SimplexLra.initTableau(
            nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal,
            &tabN, &tabD, &valN, &valD, &loN, &hiN
        )
        var dirOut: Span<i32> = [0]
        for _piv in 0..256 {
            let badRow: usize = SimplexLra.findViolatedBasic(
                nRows: nRows, basicVar, valN, valD, loN, hiN, &dirOut
            )
            if badRow == 0xFFFF_FFFF {
                SimplexLra.copySolution(nVars: nVars, valN, valD, &outNum, &outDen)
                return true
            }
            let enter: usize = SimplexLra.findEnteringVar(
                row: badRow, dir: dirOut[0], total: total, isBasic, tabN, tabD, valN, valD, loN, hiN
            )
            if enter == 0xFFFF_FFFF {
                return false
            }
            let bv: usize = basicVar[badRow]
            let dir: i32 = dirOut[0]
            let target = Rational.fromInt(dir > 0 ? loN[bv] : hiN[bv])
            SimplexLra.updateValuesAndPivot(
                row: badRow, enter: enter, target: target, nRows: nRows, total: total,
                &basicVar, &isBasic, &tabN, &tabD, &valN, &valD
            )
        }
        false
    }
}

suite "SimplexLra Exact Rational QF_LRA Feasibility" {
    test "solves feasible 2-variable linear system and detects infeasible contradictory bounds" {
        // System: x + y <= 10, -x <= -2 (x >= 2), bounds 0 <= x,y <= 10
        let matA: Span<i64> = [1, 1, -1, 0]
        let rhsB: Span<i64> = [10, -2]
        let lo: Span<i64> = [0, 0]
        let hi: Span<i64> = [10, 10]
        var num = Span<i64>(stack: 4)
        var den = Span<i64>(stack: 4)
        expect(SimplexLra.checkLra(nVars: 2, nRows: 2, matA, rhsB, lo, hi, &num, &den))
        expect(den[0] > 0 && num[0] >= 2 *% den[0])

        // Contradictory: x <= 1 while lo[x] = 5
        let badA: Span<i64> = [1]
        let badB: Span<i64> = [1]
        let badLo: Span<i64> = [5]
        let badHi: Span<i64> = [10]
        expect(!SimplexLra.checkLra(nVars: 1, nRows: 1, badA, badB, badLo, badHi, &num, &den))
    }
}
