/// Trusted Computing Base (TCB) exact integer/rational Farkas infeasibility certificate verifier (`proven mod`).
///
/// Independently verifies that a linear inequality system `A * x <= b ∧ lo <= x <= hi` has NO real (and hence
/// no integer) solution via a non-negative dual multiplier vector `y[0..nRows) >= 0`:
///   - Computes exact column combinations `c_j = ∑_r y_r * A[r, j]` using overflow-checked `CheckedI64`.
///   - Computes exact upper bound `rhs = ∑_r y_r * b[r]` and box lower bound
///     `lhsMin = ∑_j (c_j >= 0 ? c_j * lo[j] : c_j * hi[j])`.
///   - Certifies infeasibility (`ProofVerdict.proven()`) iff `rhs < lhsMin` with ZERO arithmetic overflow.
///
/// ```al
/// // System: x <= 3, -x <= -5 (x >= 5), box [0, 10]; Farkas dual y = [1, 1] gives 0 <= -2 < 0!
/// let v: ProofVerdict = FarkasKernel.verifyInfeasible(
///     nVars: 1, nRows: 2, [1, -1], [3, -5], [0], [10], dualY: [1, 1]
/// )
/// expect(v.isProven)
/// ```
proven mod al.std.formal.farkas

use al.std.core.ops
use al.std.formal.checked_math
use al.std.formal.verdict

/// Structured witness summary produced by [[FarkasKernel.evaluateDual]].
pub struct FarkasCheck: Equatable, Hashable, Sendable {
    /// Dual upper bound `∑_r y_r * b_r` when `verdict` is not `.unknown`.
    pub let dualRhs: i64
    /// Minimum achievable value of `∑_j c_j * x_j` over `[lo, hi]`.
    pub let boxMinLhs: i64
    /// 3-state fail-closed verdict (`proven` = contradiction `dualRhs < boxMinLhs`, `refuted` = invalid dual, `unknown` = overflow/bad input).
    pub let verdict: ProofVerdict
}

/// Pure, zero-search, zero-allocation Farkas dual certificate checker (`proven`, `@budget(0, 0)`).
pub struct FarkasKernel: Sendable {
    private static fun hasValidShapes(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        _ dualY: Span<i64>
    ) -> bool {
        if nVars == 0 || nVars > 64 || nRows > 64 {
            return false
        }
        if nRows *% nVars > matA.count || nRows > rhsB.count || nRows > dualY.count {
            return false
        }
        nVars <= loVal.count && nVars <= hiVal.count
    }

    private static fun checkDualNonNegative(nRows: usize, _ dualY: Span<i64>) -> bool {
        for r in 0..nRows {
            if dualY[r] < 0 {
                return false
            }
        }
        true
    }

    private static fun computeDualRhs(nRows: usize, _ rhsB: Span<i64>, _ dualY: Span<i64>) -> CheckedI64 {
        var acc: i64 = 0
        for r in 0..nRows {
            let yr: i64 = dualY[r]
            if yr == 0 {
                continue
            }
            let p: CheckedI64 = CheckedI64.mul(yr, rhsB[r])
            if !p.valid {
                return CheckedI64(value: 0, valid: false)
            }
            let s: CheckedI64 = CheckedI64.add(acc, p.value)
            if !s.valid {
                return CheckedI64(value: 0, valid: false)
            }
            acc = s.value
        }
        CheckedI64(value: acc, valid: true)
    }

    private static fun computeColCoeff(
        col: usize,
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ dualY: Span<i64>
    ) -> CheckedI64 {
        var cj: i64 = 0
        for r in 0..nRows {
            let yr: i64 = dualY[r]
            if yr == 0 {
                continue
            }
            let p: CheckedI64 = CheckedI64.mul(yr, matA[r *% nVars +% col])
            if !p.valid {
                return CheckedI64(value: 0, valid: false)
            }
            let s: CheckedI64 = CheckedI64.add(cj, p.value)
            if !s.valid {
                return CheckedI64(value: 0, valid: false)
            }
            cj = s.value
        }
        CheckedI64(value: cj, valid: true)
    }

    private static fun computeBoxMinLhs(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        _ dualY: Span<i64>
    ) -> CheckedI64 {
        var lhsMin: i64 = 0
        for j in 0..nVars {
            let cj: CheckedI64 = FarkasKernel.computeColCoeff(col: j, nVars: nVars, nRows: nRows, matA, dualY)
            if !cj.valid {
                return CheckedI64(value: 0, valid: false)
            }
            if cj.value == 0 {
                continue
            }
            let bound: i64 = cj.value > 0 ? loVal[j] : hiVal[j]
            let contrib: CheckedI64 = CheckedI64.mul(cj.value, bound)
            if !contrib.valid {
                return CheckedI64(value: 0, valid: false)
            }
            let next: CheckedI64 = CheckedI64.add(lhsMin, contrib.value)
            if !next.valid {
                return CheckedI64(value: 0, valid: false)
            }
            lhsMin = next.value
        }
        CheckedI64(value: lhsMin, valid: true)
    }

    /// Evaluates a Farkas dual certificate `dualY[0..nRows) >= 0` against `A * x <= b ∧ lo <= x <= hi`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun evaluateDual(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        dualY: Span<i64>
    ) -> FarkasCheck
    spec { effects no_alloc, no_recursion } {
        if !FarkasKernel.hasValidShapes(nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal, dualY) {
            return FarkasCheck(dualRhs: 0, boxMinLhs: 0, verdict: ProofVerdict.unknown(.invalidInput))
        }
        for j in 0..nVars {
            if loVal[j] > hiVal[j] {
                return FarkasCheck(dualRhs: hiVal[j], boxMinLhs: loVal[j], verdict: ProofVerdict.proven())
            }
        }
        if !FarkasKernel.checkDualNonNegative(nRows: nRows, dualY) {
            return FarkasCheck(dualRhs: 0, boxMinLhs: 0, verdict: ProofVerdict.unknown(.invalidInput))
        }
        let rhs: CheckedI64 = FarkasKernel.computeDualRhs(nRows: nRows, rhsB, dualY)
        let lhs: CheckedI64 = FarkasKernel.computeBoxMinLhs(nVars: nVars, nRows: nRows, matA, loVal, hiVal, dualY)
        if !rhs.valid || !lhs.valid {
            return FarkasCheck(dualRhs: 0, boxMinLhs: 0, verdict: ProofVerdict.unknown(.arithmeticOverflow))
        }
        let v: ProofVerdict = rhs.value < lhs.value ? ProofVerdict.proven() : ProofVerdict.refuted()
        FarkasCheck(dualRhs: rhs.value, boxMinLhs: lhs.value, verdict: v)
    }

    /// Verifies that `dualY >= 0` certifies infeasibility of `A * x <= b ∧ lo <= x <= hi`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verifyInfeasible(
        nVars: usize,
        nRows: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        dualY: Span<i64>
    ) -> ProofVerdict
    spec { effects no_alloc, no_recursion } {
        FarkasKernel.evaluateDual(nVars: nVars, nRows: nRows, matA, rhsB, loVal, hiVal, dualY: dualY).verdict
    }
}

#assert(reflect.sizeOf(FarkasCheck) == 24)
#assert(reflect.alignOf(FarkasCheck) == 8)
#assert(reflect.hasField(FarkasCheck, "dualRhs"))
#assert(reflect.hasField(FarkasCheck, "boxMinLhs"))
#assert(reflect.hasField(FarkasCheck, "verdict"))
#assert(reflect.isValueType(FarkasCheck))
#assert(!reflect.isLinear(FarkasCheck))

suite "al.std.formal.farkas — TCB Exact Checked Farkas Dual Infeasibility Kernel" {
    test "accepts genuine Farkas duals, rejects negative/forged duals, and fails closed on overflow" {
        // 1. x + y <= 4, -x <= -3 (x >= 3), -y <= -3 (y >= 3) over [0, 10]^2; y = [1, 1, 1] -> 0 <= -2
        let ok: FarkasCheck = FarkasKernel.evaluateDual(
            nVars: 2, nRows: 3, [1, 1, -1, 0, 0, -1], [4, -3, -3], [0, 0], [10, 10], dualY: [1, 1, 1]
        )
        expect(ok.verdict.isProven && ok.dualRhs == -2 && ok.boxMinLhs == 0)

        // 2. Box-bound Farkas dual: 2*x <= 3 over [2, 10]; y = [1] -> 2*x <= 3 < 2*2 = 4!
        let boxOk: ProofVerdict = FarkasKernel.verifyInfeasible(
            nVars: 1, nRows: 1, [2], [3], [2], [10], dualY: [1]
        )
        expect(boxOk.isProven)

        // 3. Forged dual on FEASIBLE system x <= 5 over [0, 10] with y = [1] -> refuted (5 >= 0)
        let forged: ProofVerdict = FarkasKernel.verifyInfeasible(
            nVars: 1, nRows: 1, [1], [5], [0], [10], dualY: [1]
        )
        expect(forged.isRefuted)

        // 4. Negative multiplier y = [-1] MUST be rejected as invalidInput!
        let negY: ProofVerdict = FarkasKernel.verifyInfeasible(
            nVars: 1, nRows: 1, [1], [5], [0], [10], dualY: [-1]
        )
        expect(negY.isUnknown && negY.reason == .invalidInput)

        // 5. Overflowing dual product (10^12 * 18_446_744) MUST fail closed to arithmeticOverflow!
        let ovf: ProofVerdict = FarkasKernel.verifyInfeasible(
            nVars: 1, nRows: 1, [1_000_000_000_000], [0], [18_446_744], [20_000_000], dualY: [1]
        )
        expect(ovf.isUnknown && ovf.reason == .arithmeticOverflow)
    }
}
