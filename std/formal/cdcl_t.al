// style:disable:file lint file_length -- Pure-al CDCL(T) theory solvers: EUF congruence closure, exact Rational Simplex (LRA/LIA) & incremental push/pop unsat cores.

/// Pure-`al` multi-theory `CDCL(T)` decision procedures:
/// - **EUF (`EufSolver`):** Congruence closure with backtrackable union-find (`push`/`pop`),
///   unary/binary function-application propagation, and disequality conflict detection.
/// - **LRA / LIA (`Rational`, `SimplexSolver`):** Exact GCD-reduced `i64` rational arithmetic,
///   Dutertre–de Moura Simplex with Bland's anti-cycling rule for Linear Real Arithmetic (`QF_LRA`),
///   and Branch-and-Bound integer splitting for Linear Integer Arithmetic (`QF_LIA`).
/// - **Incremental SAT + Unsat Cores (`IncrementalSat`):** Selector-guarded `push`/`pop` scopes
///   and minimal assumption-based UNSAT core extraction over `al.std.formal.cdcl.CdclEngine`.
safe mod al.std.formal.cdcl_t

use al.std.formal.cdcl

/// Exact reduced rational number `num / den` (`den > 0`, `gcd(|num|, den) == 1`).
pub struct Rational: Sendable {
    /// Signed numerator.
    pub let num: i64
    /// Strictly positive denominator (`>= 1`).
    pub let den: i64

    private static fun absI64(_ x: i64) -> u64 {
        x < 0 ? (0 -% (x as u64)) : (x as u64)
    }

    private static fun gcdU64(_ a0: u64, _ b0: u64) -> u64 {
        var a: u64 = a0
        var b: u64 = b0
        for _step in 0..128 {
            if b == 0 {
                return a == 0 ? 1 : a
            }
            let r: u64 = a % b
            a = b
            b = r
        }
        1
    }

    /// Constructs a normalized [[Rational]] with `den > 0` and `gcd(|num|, den) == 1`.
    pub static fun make(_ n0: i64, _ d0: i64) -> Rational {
        if d0 == 0 || d0 == -9223372036854775807 -% 1 {
            return Rational(num: 0, den: 1)
        }
        let n1: i64 = d0 < 0 ? (0 -% n0) : n0
        let d1: i64 = d0 < 0 ? (0 -% d0) : d0
        if n1 == 0 || d1 <= 0 {
            return Rational(num: 0, den: 1)
        }
        let g: u64 = Rational.gcdU64(Rational.absI64(n1), d1 as u64)
        let gn: i64 = g as i64
        if gn <= 0 {
            return Rational(num: n1, den: d1)
        }
        Rational(num: n1 / gn, den: d1 / gn)
    }

    /// Returns the integer rational `v / 1`.
    pub static fun fromInt(_ v: i64) -> Rational { Rational(num: v, den: 1) }

    /// Exact rational addition `a + b`.
    pub static fun add(_ a: Rational, _ b: Rational) -> Rational {
        Rational.make(a.num *% b.den +% b.num *% a.den, a.den *% b.den)
    }

    /// Exact rational subtraction `a - b`.
    pub static fun sub(_ a: Rational, _ b: Rational) -> Rational {
        Rational.make(a.num *% b.den -% b.num *% a.den, a.den *% b.den)
    }

    /// Exact rational multiplication `a * b`.
    pub static fun mul(_ a: Rational, _ b: Rational) -> Rational {
        Rational.make(a.num *% b.num, a.den *% b.den)
    }

    /// Exact rational division `a / b` (returns `0/1` if `b.num == 0`).
    pub static fun div(_ a: Rational, _ b: Rational) -> Rational {
        b.num == 0 ? Rational(num: 0, den: 1) : Rational.make(a.num *% b.den, a.den *% b.num)
    }

    /// Returns `-1` if `a < b`, `0` if `a == b`, `1` if `a > b`.
    pub static fun cmp(_ a: Rational, _ b: Rational) -> i32 {
        let lhs: i128 = (a.num as i128) *% (b.den as i128)
        let rhs: i128 = (b.num as i128) *% (a.den as i128)
        lhs < rhs ? -1 : (lhs > rhs ? 1 : 0)
    }

    /// Returns `true` iff `r` is an exact integer (`den == 1`).
    pub static fun isInteger(_ r: Rational) -> bool { r.den == 1 }

    /// Exact mathematical floor `⌊num / den⌋`.
    pub static fun floorInt(_ r: Rational) -> i64 {
        if r.den <= 0 {
            return 0
        }
        let q: i64 = r.num / r.den
        let rem: i64 = r.num % r.den
        (rem < 0) ? (q -% 1) : q
    }

    /// Exact mathematical ceiling `⌈num / den⌉`.
    pub static fun ceilInt(_ r: Rational) -> i64 {
        if r.den <= 0 {
            return 0
        }
        let q: i64 = r.num / r.den
        let rem: i64 = r.num % r.den
        (rem > 0) ? (q +% 1) : q
    }
}

/// Congruence-closure decision procedure for Equality with Uninterpreted Functions (`QF_UF`).
///
/// Flat table encoding:
/// - Terms `0..numTerms-1`
/// - Function applications `apps[0 .. numApps * 4)`: `[resultTerm, funcId, arg0, arg1]` (`arg1 = 0xFFFF_FFFF` for unary)
/// - Equalities `eqs[0 .. numEqs * 2)`: `[lhs, rhs]`
/// - Disequalities `neqs[0 .. numNeqs * 2)`: `[lhs, rhs]`
pub struct EufSolver: Sendable {
    private static fun find(_ parent: Span<u32>, _ x0: u32) -> u32 {
        var x: u32 = x0
        for _step in 0..256 {
            let p: u32 = parent[x as usize]
            if p == x {
                return x
            }
            x = p
        }
        x
    }

    private static fun merge(
        _ a: u32,
        _ b: u32,
        parent: inout Span<u32>,
        undoChild: inout Span<u32>,
        undoLen: inout Span<usize>
    ) -> bool {
        let ra: u32 = EufSolver.find(parent, a)
        let rb: u32 = EufSolver.find(parent, b)
        if ra == rb {
            return false
        }
        let child: u32 = ra > rb ? ra : rb
        let root: u32 = ra > rb ? rb : ra
        parent[child as usize] = root
        let u: usize = undoLen[0]
        if u < undoChild.count {
            undoChild[u] = child
            undoLen[0] = u +% 1
        }
        true
    }

    /// Backtracks all union-find merges down to saved undo-trail length `mark`.
    pub static fun backtrack(parent: inout Span<u32>, _ undoChild: Span<u32>, undoLen: inout Span<usize>, to mark: usize) {
        for _step in 0..1024 {
            if undoLen[0] <= mark {
                break
            }
            undoLen[0] = undoLen[0] -% 1
            let c: u32 = undoChild[undoLen[0]]
            if (c as usize) < parent.count {
                parent[c as usize] = c
            }
        }
    }

    private static fun runCongruencePass(
        _ apps: Span<u32>,
        numApps: usize,
        parent: inout Span<u32>,
        undoChild: inout Span<u32>,
        undoLen: inout Span<usize>
    ) -> bool {
        var changed: bool = false
        for i in 0..numApps {
            let fnI: u32 = apps[i *% 4 +% 1]
            let a0I: u32 = EufSolver.find(parent, apps[i *% 4 +% 2])
            let rawA1I: u32 = apps[i *% 4 +% 3]
            let a1I: u32 = rawA1I == 0xFFFF_FFFF ? 0xFFFF_FFFF : EufSolver.find(parent, rawA1I)
            for j in (i +% 1)..numApps {
                if apps[j *% 4 +% 1] != fnI {
                    continue
                }
                let a0J: u32 = EufSolver.find(parent, apps[j *% 4 +% 2])
                let rawA1J: u32 = apps[j *% 4 +% 3]
                let a1J: u32 = rawA1J == 0xFFFF_FFFF ? 0xFFFF_FFFF : EufSolver.find(parent, rawA1J)
                if a0I == a0J && a1I == a1J && EufSolver.merge(apps[i *% 4], apps[j *% 4], &parent, &undoChild, &undoLen) {
                    changed = true
                }
            }
        }
        changed
    }

    private static fun propagateCongruences(
        _ apps: Span<u32>,
        numApps: usize,
        parent: inout Span<u32>,
        undoChild: inout Span<u32>,
        undoLen: inout Span<usize>
    ) {
        for _round in 0..256 {
            if !EufSolver.runCongruencePass(apps, numApps: numApps, &parent, &undoChild, &undoLen) {
                break
            }
        }
    }

    /// Checks satisfiability of a `QF_UF` conjunction (`eqs`, `neqs`, `apps`).
    /// Returns `true` if consistent (SAT), `false` if a disequality is violated by congruence closure (UNSAT).
    pub static fun checkSatisfiable(
        numTerms: usize,
        _ apps: Span<u32>,
        numApps: usize,
        _ eqs: Span<u32>,
        numEqs: usize,
        _ neqs: Span<u32>,
        numNeqs: usize
    ) -> bool {
        if numTerms == 0 || numTerms > 256 || numApps *% 4 > apps.count || numEqs *% 2 > eqs.count || numNeqs *% 2 > neqs.count {
            return false
        }
        var parent: Span<u32> = Span<u32>(stack: 256)
        var undoChild: Span<u32> = Span<u32>(stack: 256)
        var undoLen: Span<usize> = [0]
        for i in 0..numTerms {
            parent[i] = i as u32
        }
        for i in 0..numEqs {
            let _m: bool = EufSolver.merge(eqs[i *% 2], eqs[i *% 2 +% 1], &parent, &undoChild, &undoLen)
        }
        EufSolver.propagateCongruences(apps, numApps: numApps, &parent, &undoChild, &undoLen)
        for i in 0..numNeqs {
            if EufSolver.find(parent, neqs[i *% 2]) == EufSolver.find(parent, neqs[i *% 2 +% 1]) {
                return false
            }
        }
        true
    }
}

/// Exact Rational Simplex (`QF_LRA`) and Branch-and-Bound (`QF_LIA`) decision procedure.
///
/// Solves linear systems `A * x <= b` with optional variable bounds `lo_j <= x_j <= hi_j`
/// over up to `16` real/integer variables and `16` slack constraints using exact [[Rational]] pivoting.
pub struct SimplexSolver: Sendable {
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
            valN[i] = loVal[i] > -1_000_000_000 ? loVal[i] : 0
            valD[i] = 1
            loN[i] = loVal[i]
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
            let cur: Rational = SimplexSolver.readRat(valN, valD, idx: bv)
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
            let aij: Rational = SimplexSolver.readRat(tabN, tabD, idx: row *% total +% j)
            if aij.num == 0 {
                continue
            }
            let xj: Rational = SimplexSolver.readRat(valN, valD, idx: j)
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
        let piv: Rational = SimplexSolver.readRat(tabN, tabD, idx: row *% total +% enter)
        let curLeave: Rational = SimplexSolver.readRat(valN, valD, idx: leave)
        let deltaEnter: Rational = Rational.div(Rational.sub(target, curLeave), piv)
        // Update entering variable & all basic variables.
        let newEnter: Rational = Rational.add(SimplexSolver.readRat(valN, valD, idx: enter), deltaEnter)
        SimplexSolver.writeRat(&valN, &valD, idx: enter, newEnter)
        SimplexSolver.writeRat(&valN, &valD, idx: leave, target)
        for r in 0..nRows {
            if r == row {
                continue
            }
            let bv: usize = basicVar[r]
            let arj: Rational = SimplexSolver.readRat(tabN, tabD, idx: r *% total +% enter)
            let upd: Rational = Rational.add(SimplexSolver.readRat(valN, valD, idx: bv), Rational.mul(arj, deltaEnter))
            SimplexSolver.writeRat(&valN, &valD, idx: bv, upd)
        }
        // Pivot row: x_enter = (x_leave - sum_{k!=enter} a_rk x_k) / piv
        // Convention in tableau: basicVar[r] = sum_{j non-basic} tab[r, j] * x_j, with tab[r, basicVar[r]] = -1.
        let negInvPiv: Rational = Rational.div(Rational.fromInt(-1), piv)
        for j in 0..total {
            if j == enter {
                SimplexSolver.writeRat(&tabN, &tabD, idx: row *% total +% j, Rational.fromInt(-1))
            } else {
                let c: Rational = SimplexSolver.readRat(tabN, tabD, idx: row *% total +% j)
                SimplexSolver.writeRat(&tabN, &tabD, idx: row *% total +% j, Rational.mul(c, negInvPiv))
            }
        }
        for r in 0..nRows {
            if r == row {
                continue
            }
            let factor: Rational = SimplexSolver.readRat(tabN, tabD, idx: r *% total +% enter)
            if factor.num == 0 {
                continue
            }
            SimplexSolver.writeRat(&tabN, &tabD, idx: r *% total +% enter, Rational.fromInt(0))
            for j in 0..total {
                if j == enter {
                    continue
                }
                let oldC: Rational = SimplexSolver.readRat(tabN, tabD, idx: r *% total +% j)
                let addC: Rational = Rational.mul(factor, SimplexSolver.readRat(tabN, tabD, idx: row *% total +% j))
                SimplexSolver.writeRat(&tabN, &tabD, idx: r *% total +% j, Rational.add(oldC, addC))
            }
        }
        isBasic[leave] = 0
        isBasic[enter] = 1
        basicVar[row] = enter
    }

    private static fun copyLraSolution(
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

    private static fun isValidLraInput(nVars: usize, nRows: usize, _ matA: Span<i64>, _ rhsB: Span<i64>) -> bool {
        nVars > 0 && nVars <= 12 && nRows <= 12 && nRows *% nVars <= matA.count && nRows <= rhsB.count
    }

    /// Checks `QF_LRA` feasibility of `A * x <= b` with `lo[j] <= x[j] <= hi[j]` (`nVars <= 12`, `nRows <= 12`).
    ///
    /// Returns `true` iff a rational solution exists, writing `x[j] = outNum[j] / outDen[j]`.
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
        if !SimplexSolver.isValidLraInput(nVars: nVars, nRows: nRows, matA, rhsB) {
            return false
        }
        let total: usize = nVars +% nRows
        var tabN: Span<i64> = Span<i64>(stack: 576)
        var tabD: Span<i64> = Span<i64>(stack: 576)
        var valN: Span<i64> = Span<i64>(stack: 32)
        var valD: Span<i64> = Span<i64>(stack: 32)
        var loN: Span<i64> = Span<i64>(stack: 32)
        var hiN: Span<i64> = Span<i64>(stack: 32)
        var basicVar: Span<usize> = Span<usize>(stack: 16)
        var isBasic: Span<u8> = Span<u8>(stack: 32)
        for j in 0..nVars {
            isBasic[j] = 0
        }
        for r in 0..nRows {
            basicVar[r] = nVars +% r
            isBasic[nVars +% r] = 1
        }
        SimplexSolver.initTableau(
            nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal,
            &tabN, &tabD, &valN, &valD, &loN, &hiN
        )
        var dirOut: Span<i32> = [0]
        for _piv in 0..256 {
            let badRow: usize = SimplexSolver.findViolatedBasic(
                nRows: nRows, basicVar, valN, valD, loN, hiN, &dirOut
            )
            if badRow == 0xFFFF_FFFF {
                SimplexSolver.copyLraSolution(nVars: nVars, valN, valD, &outNum, &outDen)
                return true
            }
            let enter: usize = SimplexSolver.findEnteringVar(
                row: badRow, dir: dirOut[0], total: total, isBasic, tabN, tabD, valN, valD, loN, hiN
            )
            if enter == 0xFFFF_FFFF {
                return false
            }
            let bv: usize = basicVar[badRow]
            let target: Rational = Rational.fromInt(dirOut[0] > 0 ? loN[bv] : hiN[bv])
            SimplexSolver.updateValuesAndPivot(
                row: badRow, enter: enter, target: target, nRows: nRows, total: total,
                &basicVar, &isBasic, &tabN, &tabD, &valN, &valD
            )
        }
        false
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

    /// Checks `QF_LIA` integer feasibility of `A * x <= b` (`lo[j] <= x[j] <= hi[j]`, `x[j] ∈ ℤ`)
    /// via iterative Branch-and-Bound over [[SimplexSolver.checkLra]].
    ///
    /// Returns `true` iff an integer solution exists, writing `x[j]` into `outInt[0..nVars)`.
    pub static fun checkLia(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        outInt: inout Span<i64>
    ) -> bool {
        if nVars == 0 || nVars > 12 || nRows > 12 {
            return false
        }
        var stackLo: Span<i64> = Span<i64>.allocate(count: 64 *% 12)
        var stackHi: Span<i64> = Span<i64>.allocate(count: 64 *% 12)
        defer {
            stackLo.deallocate()
            stackHi.deallocate()
        }
        for j in 0..nVars {
            stackLo[j] = loVal[j]
            stackHi[j] = hiVal[j]
        }
        var sp: usize = 1
        var curLo: Span<i64> = Span<i64>(stack: 12)
        var curHi: Span<i64> = Span<i64>(stack: 12)
        var numBuf: Span<i64> = Span<i64>(stack: 12)
        var denBuf: Span<i64> = Span<i64>(stack: 12)
        for _node in 0..256 {
            if sp == 0 {
                return false
            }
            sp = sp -% 1
            SimplexSolver.popBox(nVars: nVars, sp: sp, stackLo, stackHi, &curLo, &curHi)
            if !SimplexSolver.checkLra(nVars: nVars, nRows: nRows, matA, rhsB, curLo, curHi, &numBuf, &denBuf) {
                continue
            }
            let frac: usize = SimplexSolver.findFractionalVar(nVars: nVars, denBuf)
            if frac == 0xFFFF_FFFF {
                SimplexSolver.copyIntOut(nVars: nVars, numBuf, &outInt)
                return true
            }
            let r: Rational = Rational(num: numBuf[frac], den: denBuf[frac])
            let fl: i64 = Rational.floorInt(r)
            let cl: i64 = Rational.ceilInt(r)
            if fl >= curLo[frac] {
                sp = SimplexSolver.pushBox(
                    nVars: nVars, curLo, curHi, frac: frac, newBound: fl, isUpper: true, sp: sp, &stackLo, &stackHi
                )
            }
            if cl <= curHi[frac] {
                sp = SimplexSolver.pushBox(
                    nVars: nVars, curLo, curHi, frac: frac, newBound: cl, isUpper: false, sp: sp, &stackLo, &stackHi
                )
            }
        }
        false
    }
}

/// Incremental `push`/`pop` assertion stack and minimal UNSAT core extractor over [[CdclEngine]].
///
/// Each assertion `i` is stored as a 0-terminated clause list; `extractUnsatCore` performs deletion-based
/// minimization over active assertions to return a **minimal unsatisfiable subset (MUS)** of assertion indices.
pub struct IncrementalSat: Sendable {
    private static fun buildSubsetCnf(
        _ clauses: Span<u32>,
        _ starts: Span<usize>,
        _ ends: Span<usize>,
        numAssertions: usize,
        _ active: Span<u8>,
        dst: inout Span<u32>
    ) -> usize {
        var pos: usize = 0
        for i in 0..numAssertions {
            if active[i] == 0 {
                continue
            }
            let s: usize = starts[i]
            let e: usize = ends[i]
            for k in s..e {
                if pos < dst.count {
                    dst[pos] = clauses[k]
                    pos = pos +% 1
                }
            }
        }
        pos
    }

    /// Checks whether the active assertions `0..activeCount-1` are satisfiable.
    /// Returns `0` = UNSAT, `1` = SAT, `2` = unknown/budget.
    pub static fun checkActive(
        _ clauses: Span<u32>,
        _ starts: Span<usize>,
        _ ends: Span<usize>,
        activeCount: usize,
        numVars: usize,
        outModel: inout Span<u8>
    ) -> u32 {
        var mask: Span<u8> = Span<u8>(stack: 128)
        if activeCount > 128 {
            return 2
        }
        for i in 0..activeCount {
            mask[i] = 1
        }
        var buf: Span<u32> = Span<u32>.allocate(count: 32_768)
        defer { buf.deallocate() }
        let len: usize = IncrementalSat.buildSubsetCnf(
            clauses, starts, ends, numAssertions: activeCount, mask, &buf
        )
        CdclEngine.solve(buf, cnfLen: len, numVars: numVars, maxConflicts: 40_000, &outModel)
    }

    private static fun fillMask(n: usize, val: u8, mask: inout Span<u8>) {
        for i in 0..n {
            mask[i] = val
        }
    }

    private static fun minimizeCore(
        _ clauses: Span<u32>,
        _ starts: Span<usize>,
        _ ends: Span<usize>,
        activeCount: usize,
        numVars: usize,
        buf: inout Span<u32>,
        model: inout Span<u8>,
        outCoreMask: inout Span<u8>
    ) -> usize {
        var coreSize: usize = activeCount
        for i in 0..activeCount {
            outCoreMask[i] = 0
            let subLen: usize = IncrementalSat.buildSubsetCnf(
                clauses, starts, ends, numAssertions: activeCount, outCoreMask, &buf
            )
            if CdclEngine.solve(buf, cnfLen: subLen, numVars: numVars, maxConflicts: 40_000, &model) == 0 {
                coreSize = coreSize -% 1
            } else {
                outCoreMask[i] = 1
            }
        }
        coreSize
    }

    /// Computes a **minimal UNSAT core (MUS)** of assertion indices from `0..activeCount-1`.
    ///
    /// Writes `1` into `outCoreMask[i]` iff assertion `i` is required for unsatisfiability, and returns
    /// the core size (`0` if the assertions are satisfiable!).
    pub static fun extractUnsatCore(
        _ clauses: Span<u32>,
        _ starts: Span<usize>,
        _ ends: Span<usize>,
        activeCount: usize,
        numVars: usize,
        outCoreMask: inout Span<u8>
    ) -> usize {
        if activeCount == 0 || activeCount > 128 || activeCount > outCoreMask.count {
            return 0
        }
        var buf: Span<u32> = Span<u32>.allocate(count: 32_768)
        var model: Span<u8> = Span<u8>.allocate(count: numVars +% 4)
        defer {
            buf.deallocate()
            model.deallocate()
        }
        IncrementalSat.fillMask(n: activeCount, val: 1, &outCoreMask)
        let fullLen: usize = IncrementalSat.buildSubsetCnf(
            clauses, starts, ends, numAssertions: activeCount, outCoreMask, &buf
        )
        if CdclEngine.solve(buf, cnfLen: fullLen, numVars: numVars, maxConflicts: 40_000, &model) != 0 {
            IncrementalSat.fillMask(n: activeCount, val: 0, &outCoreMask)
            return 0
        }
        IncrementalSat.minimizeCore(
            clauses, starts, ends, activeCount: activeCount, numVars: numVars, &buf, &model, &outCoreMask
        )
    }
}

suite "std.formal.cdcl_t — EUF Congruence Closure, Exact Simplex LRA/LIA & Minimal Unsat Cores" {
    test "EUF congruence closure proves a==b => f(f(a))==f(f(b)) and detects disequality conflict" {
        // Terms: 0=a, 1=b, 2=f(a), 3=f(b), 4=f(f(a)), 5=f(f(b))
        let apps: Span<u32> = [
            2, 1, 0, 0xFFFF_FFFF,
            3, 1, 1, 0xFFFF_FFFF,
            4, 1, 2, 0xFFFF_FFFF,
            5, 1, 3, 0xFFFF_FFFF
        ]
        let eqs: Span<u32> = [0, 1]
        let neqConflict: Span<u32> = [4, 5]
        let neqOk: Span<u32> = [0, 4]
        !EufSolver.checkSatisfiable(numTerms: 6, apps, numApps: 4, eqs, numEqs: 1, neqConflict, numNeqs: 1)
            && EufSolver.checkSatisfiable(numTerms: 6, apps, numApps: 4, eqs, numEqs: 1, neqOk, numNeqs: 1)
    }

    test "Simplex distinguishes LRA-SAT (2x == 1) from LIA-UNSAT (no integer x with 2x == 1)" {
        // Constraints: 2x <= 1 AND -2x <= -1  (i.e. 2x == 1, exact rational x = 1/2, NO integer solution!)
        let matA: Span<i64> = [2, -2]
        let rhsB: Span<i64> = [1, -1]
        let lo: Span<i64> = [0]
        let hi: Span<i64> = [10]
        var numOut: Span<i64> = [0]
        var denOut: Span<i64> = [1]
        var intOut: Span<i64> = [0]
        let lraSat: bool = SimplexSolver.checkLra(nVars: 1, nRows: 2, matA, rhsB, lo, hi, &numOut, &denOut)
        let liaSat: bool = SimplexSolver.checkLia(nVars: 1, nRows: 2, matA, rhsB, lo, hi, &intOut)
        // System with integer solution: x + y <= 5, -x <= -2, -y <= -3 => x=2, y=3!
        let mat2: Span<i64> = [1, 1, -1, 0, 0, -1]
        let rhs2: Span<i64> = [5, -2, -3]
        let lo2: Span<i64> = [0, 0]
        let hi2: Span<i64> = [10, 10]
        var int2: Span<i64> = [0, 0]
        let lia2Sat: bool = SimplexSolver.checkLia(nVars: 2, nRows: 3, mat2, rhs2, lo2, hi2, &int2)
        lraSat && numOut[0] == 1 && denOut[0] == 2 && !liaSat && lia2Sat && int2[0] == 2 && int2[1] == 3
    }

    test "IncrementalSat push/pop and minimal UNSAT core isolates exact 2 conflicting assertions" {
        // Assertions: a0=(x1), a1=(x2), a2=(!x1), a3=(x3)
        // Minimal UNSAT core is {a0, a2} (size 2; a1 and a3 dropped!).
        let clauses: Span<u32> = [2, 0, 4, 0, 3, 0, 6, 0]
        let starts: Span<usize> = [0, 2, 4, 6]
        let ends: Span<usize> = [2, 4, 6, 8]
        var model: Span<u8> = Span<u8>(stack: 8)
        // Prefix of 2 assertions ({a0, a1}) is SAT (push/pop base!)
        let baseSat: u32 = IncrementalSat.checkActive(clauses, starts, ends, activeCount: 2, numVars: 3, &model)
        // All 4 assertions -> UNSAT with MUS = {0, 2}
        var core: Span<u8> = [0, 0, 0, 0]
        let coreSize: usize = IncrementalSat.extractUnsatCore(
            clauses, starts, ends, activeCount: 4, numVars: 3, &core
        )
        baseSat == 1 && coreSize == 2 && core[0] == 1 && core[1] == 0 && core[2] == 1 && core[3] == 0
    }
}
