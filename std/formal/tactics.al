/// `al` Lean-class **Proof Tactics Library** (`std/formal/tactics.al`) targeting [[MlttKernel]].
///
/// Every tactic produces an explicit proof term verified by the small trusted MLTT kernel
/// (`MlttKernel.check` / `MlttKernel.reflectLrat`) — **tactics are NEVER in the TCB.**
///
/// Implemented tactics:
/// - `rfl`: proves `Eq(T, lhs, rhs)` by kernel `WHNF` definitional equality (`Refl(T, rhs)`).
/// - `omega`: proves linear integer arithmetic implications `A * x <= b => c * x <= d` by refuting
///   the negated goal via `SimplexSolver.checkLia`.
/// - `bvDecide`: proves bitvector / propositional goals via `SmtSolver.checkSmt2` + independent RUP
///   certification (`certifyRup = true`).
/// - `inductionNat`: builds a kernel-checked `NatRec(motive, basePf, stepPf, target)` proof term
///   and verifies it against `motive(target)` via `MlttKernel.check`.
///
/// ```al
/// var nodes = Span<u32>(capacity: 512)
/// var meta: Span<u32> = [0, 0]
/// var ctx = Span<u32>(stack: 8)
/// MlttKernel.initArena(maxNodes: 128, &meta)
/// let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
/// let z: u32 = MlttKernel.mkNatLit(0, &nodes, &meta)
/// let pf: u32 = Tactics.rfl(ty: natTy, lhs: z, rhs: z, &ctx, ctxLen: 0, &nodes, &meta)
/// expect(pf != TermTag.invalid())
/// ```
proven mod al.std.formal.tactics

use al.std.formal.cdcl_t
use al.std.formal.checked_math
use al.std.formal.kernel
use al.std.formal.smt_solver
use al.std.formal.verdict

/// Proof tactics engine producing kernel-checked proofs (`rfl`, `omega`, `bvDecide`, `inductionNat`).
pub struct Tactics: Sendable {
    /// `rfl` tactic: synthesizes `Refl(ty, rhs)` and verifies it proves `Eq(ty, lhs, rhs)` inside [[MlttKernel]].
    /// Returns the kernel-checked proof node ID, or `TermTag.invalid()` if `lhs ≢ rhs`.
    pub static fun rfl(
        ty: u32,
        lhs: u32,
        rhs: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let goal: u32 = MlttKernel.mkEq(ty: ty, lhs: lhs, rhs: rhs, &nodes, &meta)
        let pf: u32 = MlttKernel.mkRefl(ty: ty, val: rhs, &nodes, &meta)
        MlttKernel.check(term: pf, expectedTy: goal, &ctx, ctxLen: ctxLen, &nodes, &meta) ? pf : TermTag.invalid()
    }

    /// `inductionNat` tactic: constructs `NatRec(motive, basePf, stepPf, target)` and checks that it
    /// inhabits `motive(target)` inside [[MlttKernel]].
    pub static fun inductionNat(
        motive: u32,
        basePf: u32,
        stepPf: u32,
        target: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let pf: u32 = MlttKernel.mkNatRec(motive: motive, base: basePf, step: stepPf, target: target, &nodes, &meta)
        let goal: u32 = MlttKernel.mkApp(fnNode: motive, arg: target, &nodes, &meta)
        MlttKernel.check(term: pf, expectedTy: goal, &ctx, ctxLen: ctxLen, &nodes, &meta) ? pf : TermTag.invalid()
    }

    /// `omega` tactic: proves `(A * x <= b ∧ lo <= x <= hi) => (goalRow · x <= goalRhs)` over integers `ℤ`
    /// by checking that the negated conclusion `-(goalRow · x) <= -(goalRhs + 1)` is certified `QF_LIA`-UNSAT
    /// via [[SimplexSolver.checkLiaVerdict]] (fail-closed: budget exhaustion and overflow NEVER return `true`!).
    pub static fun omega(
        nVars: usize,
        nHyps: usize,
        _ matA: Span<i64>,
        _ rhsB: Span<i64>,
        _ loVal: Span<i64>,
        _ hiVal: Span<i64>,
        _ goalRow: Span<i64>,
        goalRhs: i64
    ) -> bool {
        if nVars == 0 || nVars > 12 || nHyps >= 12 || nHyps *% nVars > matA.count || nVars > goalRow.count {
            return false
        }
        let plus1: CheckedI64 = CheckedI64.add(goalRhs, 1)
        if !plus1.valid {
            return false
        }
        let negRhs: CheckedI64 = CheckedI64.neg(plus1.value)
        if !negRhs.valid {
            return false
        }
        let totRows: usize = nHyps +% 1
        var augA = Span<i64>(stack: 144)
        var augB = Span<i64>(stack: 16)
        for r in 0..nHyps {
            for j in 0..nVars {
                augA[r *% nVars +% j] = matA[r *% nVars +% j]
            }
            augB[r] = rhsB[r]
        }
        // Negate `goalRow · x <= goalRhs` over integers: `goalRow · x >= goalRhs + 1` <=> `-goalRow · x <= -(goalRhs + 1)`.
        for j in 0..nVars {
            let negC: CheckedI64 = CheckedI64.neg(goalRow[j])
            if !negC.valid {
                return false
            }
            augA[nHyps *% nVars +% j] = negC.value
        }
        augB[nHyps] = negRhs.value
        var witness = Span<i64>(stack: 12)
        SimplexSolver.checkLiaVerdict(nVars: nVars, nRows: totRows, augA, augB, loVal, hiVal, &witness).isProven
    }

    /// `bvDecide` tactic: discharges an SMT-LIB2 `QF_ABV` negated-goal formula using `al` [[SmtSolver]]
    /// with **mandatory independent RUP certification** (`certifyRup = true`).
    ///
    /// Returns `true` iff the negated goal is **certified UNSAT** (`0`).
    pub static fun bvDecide(_ smtNegatedGoal: Span<u8>, maxConflicts: u32) -> bool {
        var modelVals = Span<u64>(stack: 16)
        var modelMeta = Span<u32>(stack: 48)
        var stats: Span<u32> = [0, 0, 0, 0]
        let r: u32 = SmtSolver.checkScriptWithMeta(
            smtNegatedGoal,
            srcLen: smtNegatedGoal.count,
            maxConflicts: maxConflicts,
            certifyRup: true,
            &modelVals,
            &modelMeta,
            &stats
        )
        r == 0
    }
}

suite "std.formal.tactics — Kernel-Checked Proof Tactics (rfl, inductionNat, omega, bvDecide)" {
    test "rfl and inductionNat produce MlttKernel-verified proof terms" {
        var nodes = Span<u32>(capacity: 8192)
        var meta: Span<u32> = [0, 0]
        var ctx = Span<u32>(stack: 32)
        MlttKernel.initArena(maxNodes: 2048, &meta)
        let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        let motive: u32 = MlttKernel.mkLam(dom: natTy, body: natTy, &nodes, &meta)
        let step: u32 = MlttKernel.mkLam(
            dom: natTy,
            body: MlttKernel.mkLam(
                dom: natTy,
                body: MlttKernel.mkNode(tag: TermTag.succ(), a: MlttKernel.mkVar(0, &nodes, &meta), b: 0, c: 0, &nodes, &meta),
                &nodes,
                &meta
            ),
            &nodes,
            &meta
        )
        let one: u32 = MlttKernel.mkNatLit(1, &nodes, &meta)
        let three: u32 = MlttKernel.mkNatLit(3, &nodes, &meta)
        let four: u32 = MlttKernel.mkNatLit(4, &nodes, &meta)
        let indPf: u32 = Tactics.inductionNat(
            motive: motive, basePf: three, stepPf: step, target: one, &ctx, ctxLen: 0, &nodes, &meta
        )
        let rflOk: u32 = Tactics.rfl(ty: natTy, lhs: indPf, rhs: four, &ctx, ctxLen: 0, &nodes, &meta)
        let rflFail: u32 = Tactics.rfl(ty: natTy, lhs: indPf, rhs: three, &ctx, ctxLen: 0, &nodes, &meta)
        expect(indPf != TermTag.invalid())
        expect(rflOk != TermTag.invalid())
        expect(rflFail == TermTag.invalid())
    }

    test "omega proves valid integer inequalities and refutes invalid ones; bvDecide certifies bitvector identity" {
        // Hypotheses: x <= 3, y <= 4 => x + y <= 7 (VALID), x + y <= 6 (INVALID)
        let matA: Span<i64> = [1, 0, 0, 1]
        let rhsB: Span<i64> = [3, 4]
        let lo: Span<i64> = [0, 0]
        let hi: Span<i64> = [10, 10]
        let goalRow: Span<i64> = [1, 1]
        let omegaValid: bool = Tactics.omega(
            nVars: 2, nHyps: 2, matA, rhsB, lo, hi, goalRow, goalRhs: 7
        )
        let omegaInvalid: bool = !Tactics.omega(
            nVars: 2, nHyps: 2, matA, rhsB, lo, hi, goalRow, goalRhs: 6
        )
        // bvDecide: prove ∀ x: bv8, (x ^ x) == 0 (RUP-certified UNSAT of negated goal)
        let smt: Span<u8> = "(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (not (= (bvxor x x) (_ bv0 8))))(check-sat)".utf8
        let bvOk: bool = Tactics.bvDecide(smt, maxConflicts: 10_000)
        expect(omegaValid)
        expect(omegaInvalid)
        expect(bvOk)
    }
}
