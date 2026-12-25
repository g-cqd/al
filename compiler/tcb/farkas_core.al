/// C11-Seed-Safe Shared Formal TCB: Zero-Search Farkas Linear Infeasibility Checker (`proven mod`).
///
/// Independently certifies that a linear system `A * x <= b` is infeasible given non-negative integer
/// Farkas multipliers `y[0..nRows)` such that `y^T * A == 0` and `y^T * b < 0`, with exact `TcbCheckedI64`
/// overflow checks (`0` search, `0` heap allocs, `0` recursion, `W0207`-clean).
proven mod compiler.tcb.farkas_core

use compiler.tcb.checked_math

/// Zero-search, zero-allocation Farkas dual certificate verifier (`TcbFarkasCore`).
pub struct TcbFarkasCore {
    private static fun checkColZero(
        _ coeffs: Span<i64>, _ weights: Span<i64>, nRows: usize, nVars: usize, col: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        var acc: i64 = 0
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        for r in 0..nRows {
            let idx: usize = r *% nVars +% col
            if idx >= coeffs.count { return false }
            let term: i64 = TcbCheckedI64.mul(weights[r], coeffs[idx], &ok)
            if ok[0] == 0 { return false }
            acc = TcbCheckedI64.add(acc, term, &ok)
            if ok[0] == 0 { return false }
        }
        acc == 0
    }

    private static fun isValidDims(_ coeffs: Span<i64>, _ rhs: Span<i64>, _ weights: Span<i64>, nRows: usize, nVars: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        nRows > 0 && nVars > 0 && nRows <= 4096 && nVars <= 4096
            && nRows <= rhs.count && nRows <= weights.count && nRows *% nVars <= coeffs.count
    }

    private static fun checkRhsNeg(_ rhs: Span<i64>, _ weights: Span<i64>, nRows: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var rhsSum: i64 = 0
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        for r in 0..nRows {
            if weights[r] < 0 { return false }
            let term: i64 = TcbCheckedI64.mul(weights[r], rhs[r], &ok)
            if ok[0] == 0 { return false }
            rhsSum = TcbCheckedI64.add(rhsSum, term, &ok)
            if ok[0] == 0 { return false }
        }
        rhsSum < 0
    }

    /// Certifies UNSAT of `A * x <= b` where `coeffs[r * nVars + c]` is `A[r, c]`, `rhs[r]` is `b[r]`,
    /// and `weights[r] >= 0` are integer Farkas multipliers proving `y^T * A == 0` and `y^T * b < 0`.
    pub static fun verifyFarkasInfeasible(
        _ coeffs: Span<i64>, _ rhs: Span<i64>, _ weights: Span<i64>, nRows: usize, nVars: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !TcbFarkasCore.isValidDims(coeffs, rhs, weights, nRows: nRows, nVars: nVars) { return false }
        if !TcbFarkasCore.checkRhsNeg(rhs, weights, nRows: nRows) { return false }
        for c in 0..nVars {
            if !TcbFarkasCore.checkColZero(coeffs, weights, nRows: nRows, nVars: nVars, col: c) {
                return false
            }
        }
        true
    }
}

test "TcbFarkasCore certifies linear UNSAT duals and rejects negative weights or nonzero columns" {
    // System: x <= 3 AND -x <= -5 (i.e. x >= 5). Multipliers y = [1, 1] -> 0*x <= -2 < 0.
    var coeffs = Span<i64>(stack: 2)
    coeffs[0] = 1
    coeffs[1] = -1
    var rhs = Span<i64>(stack: 2)
    rhs[0] = 3
    rhs[1] = -5
    var wOk = Span<i64>(stack: 2)
    wOk[0] = 1
    wOk[1] = 1
    expect(TcbFarkasCore.verifyFarkasInfeasible(coeffs, rhs, wOk, nRows: 2, nVars: 1))

    // Reject forged non-cancelling weights or negative weights
    var wBad = Span<i64>(stack: 2)
    wBad[0] = 1
    wBad[1] = 2
    expect(!TcbFarkasCore.verifyFarkasInfeasible(coeffs, rhs, wBad, nRows: 2, nVars: 1))
    wBad[0] = -1
    wBad[1] = 1
    expect(!TcbFarkasCore.verifyFarkasInfeasible(coeffs, rhs, wBad, nRows: 2, nVars: 1))
}
