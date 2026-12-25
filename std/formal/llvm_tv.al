/// `al.std.formal.llvm_tv` — `al` Alive2-style **Bit-Exact RUP-Certified LLVM IR
/// Translation Validator** (`proven`).
///
/// Proves semantic refinement (`Target <= Source`: whenever `Source` is non-poison, `Target` is
/// non-poison and produces the identical bit-vector result for EVERY possible input in `2^W`)
/// using `al`'s own `al` `QF_BV` SMT solver (`SmtSolver` + `CdclEngine` + independent
/// `RupChecker` UNSAT certificate verification — zero external Z3/C++/Python dependencies).
///
/// Certifies real `al` PCO & Theory-Opt lowering rewrites with mathematical certainty:
/// - `W8` Narrow-Domain Barrett `[0, 80] / 9  ==>  (x * 57) >> 9` (`0` `udiv`)
/// - `W15` (`T4c`) Power-of-Two Invariant `x % cap  ==>  x & (cap - 1)`
/// - `W16` (`T2a`) Galois Bounded Modulo `x < 2*m ==> x % m  ==  (x >= m ? x - m : x)`
/// - `W17` (`U5`) 2-Adic Hensel Odd Divisibility `x % d == 0  <==>  (x * d^{-1}) <= uMax / d`
/// - `W1` `add nuw` Poison-Refinement Checking (rejects unsound `nuw` with concrete counterexample)
/// - `Z3` Dietz Overflow-Free Midpoint `floor((a + b) / 2)  ==  (a & b) + ((a ^ b) >> 1)`
///
/// ```al
/// var model = Span<u64>(stack: 8)
/// var stats = Span<u32>(stack: 4)
/// let q: Span<u8> = b"(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (not (= (bvadd x (_ bv0 8)) x)))\n(check-sat)\n"
/// expect(LlvmTv.checkRefinement(q, maxConflicts: 10_000, &model, &stats) == TvVerdict.certified)
/// ```
proven mod al.std.formal.llvm_tv

use al.std.formal.smt_buf
use al.std.formal.smt_solver

/// Translation Validation verdict returned by `LlvmTv.checkRefinement`.
pub struct TvVerdict: Sendable {
    /// Refinement PROVEN & independently RUP-certified (`0`).
    pub static let certified: u32 = 0
    /// Unsound transform REFUTED with a concrete counterexample (`1`).
    pub static let refuted: u32 = 1
    /// Solver budget exceeded or malformed SMT query (`2`).
    pub static let unknown: u32 = 2
    /// RUP proof checker rejected an invalid UNSAT proof (`3`).
    pub static let rupFailed: u32 = 3
}

/// `al` RUP-certified Alive2-style LLVM Translation Validator (`proven`).
pub struct LlvmTv: Sendable {
    /// Runs `SmtSolver.checkScript(smt2Query, certifyRup: true)` on a bit-vector refinement negation query:
    ///   `assert (and precond (or tgt_poison (not (= src tgt))))`
    /// Returns `TvVerdict.certified` (`0`) ONLY if `CdclEngine` proves UNSAT AND `RupChecker`
    /// independently verifies the RUP UNSAT proof certificate.
    /// Returns `TvVerdict.refuted` (`1`) with concrete counterexample values in `outCounterexample`
    /// whenever the rewrite is unsound for ANY bit-vector input.
    pub static fun checkRefinement(
        _ smt2Query: Span<u8>,
        maxConflicts: u32,
        outCounterexample: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        SmtSolver.checkScript(
            smt2Query,
            srcLen: smt2Query.count,
            maxConflicts: maxConflicts,
            certifyRup: true,
            &outCounterexample,
            &outStats
        )
    }

    /// Certifies an Alive2-style `nuw` flag attachment `add x y  ==>  add nuw x y` under precondition
    /// `x <= xMax && y <= yMax` at 8-bit width (exact bit-vector poison semantics: `nuw` is sound iff
    /// `x + y >= x` in unsigned 8-bit arithmetic for EVERY `(x, y)` satisfying `x <= xMax && y <= yMax`).
    pub static fun verifyNuwAdd8(
        xMax: u8,
        yMax: u8,
        outCounterexample: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        var q = Span<u8>(stack: 512)
        var st: Span<usize> = [0, 0]
        let p1: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(declare-const y (_ BitVec 8))\n(assert (bvule x (_ bv"
        let p2: Span<u8> = " 8)))\n(assert (bvule y (_ bv"
        let p3: Span<u8> = " 8)))\n(assert (bvult (bvadd x y) x))\n(check-sat)\n"
        SmtBuf.putSlice(&q, &st, p1, start: 0, len: p1.count)
        SmtBuf.putU64(&q, &st, xMax as u64)
        SmtBuf.putSlice(&q, &st, p2, start: 0, len: p2.count)
        SmtBuf.putU64(&q, &st, yMax as u64)
        SmtBuf.putSlice(&q, &st, p3, start: 0, len: p3.count)
        if st[1] != 0 || st[0] > q.count {
            return TvVerdict.unknown
        }
        LlvmTv.checkRefinement(q[0..st[0]], maxConflicts: 20_000, &outCounterexample, &outStats)
    }
}

suite "al.std.formal.llvm_tv — al Alive2-Style RUP-Certified LLVM Translation Validation" {
    test "RUP-certifies W8 Barrett [0,80]/9, W15 Pow2 mod, W16 Galois mod, W17 Hensel & Z3 Dietz" {
        var model = Span<u64>(stack: 8)
        var stats = Span<u32>(stack: 4)

        // 1. W8 (PCO-7) Narrow-Domain Barrett: forall x:bv16. x <= 80 ==> (x * 57) >> 9 == x / 9
        let qW8: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 16))\n(assert (bvule x (_ bv80 16)))\n(assert (not (= (bvlshr (bvmul x (_ bv57 16)) (_ bv9 16)) (bvudiv x (_ bv9 16)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinement(qW8, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)
        expect(stats[1] > 0)

        // 2. W15 (T4c) Power-of-Two Invariant: forall x,cap:bv8. cap >= 1 /\ (cap & (cap-1)) == 0 ==> x % cap == x & (cap-1)
        let qW15: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(declare-const c (_ BitVec 8))\n(assert (bvuge c (_ bv1 8)))\n(assert (= (bvand c (bvsub c (_ bv1 8))) (_ bv0 8)))\n(assert (not (= (bvurem x c) (bvand x (bvsub c (_ bv1 8))))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinement(qW15, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)

        // 3. W16 (T2a) Galois Bounded Modulo: forall x,m:bv8. m >= 1 /\ m <= 127 /\ x < 2*m ==> x % m == (x >= m ? x - m : x)
        let qW16: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(declare-const m (_ BitVec 8))\n(assert (bvuge m (_ bv1 8)))\n(assert (bvule m (_ bv127 8)))\n(assert (bvult x (bvshl m (_ bv1 8))))\n(assert (not (= (bvurem x m) (ite (bvuge x m) (bvsub x m) x))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinement(qW16, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)

        // 4. W17 (U5) 2-Adic Hensel Odd Divisibility for d=7 in bv8: 7 * 183 === 1 (mod 256), bound = 255/7 = 36
        let qW17: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (not (= (= (bvurem x (_ bv7 8)) (_ bv0 8)) (bvule (bvmul x (_ bv183 8)) (_ bv36 8)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinement(qW17, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)

        // 5. Z3 Dietz Overflow-Free Midpoint: forall a,b:bv8. (a & b) + ((a ^ b) >> 1) == exact floor((a + b) / 2) in bv16
        let qZ3: Span<u8> = "(set-logic QF_BV)\n(declare-const a (_ BitVec 16))\n(declare-const b (_ BitVec 16))\n(assert (bvule a (_ bv255 16)))\n(assert (bvule b (_ bv255 16)))\n(assert (not (= (bvadd (bvand a b) (bvlshr (bvxor a b) (_ bv1 16))) (bvlshr (bvadd a b) (_ bv1 16)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinement(qZ3, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)
    }

    test "REFUTES unsound optimizations with concrete counterexamples (bad Barrett [0,512]/9 & unsound nuw)" {
        var model = Span<u64>(stack: 8)
        var stats = Span<u32>(stack: 4)

        // 1. Unsound Barrett (57, 9) claimed on [0, 512]: MUST REFUTE (x = 512 breaks: (512*57)>>9 = 57 != 56).
        let badW8: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 16))\n(assert (bvule x (_ bv512 16)))\n(assert (not (= (bvlshr (bvmul x (_ bv57 16)) (_ bv9 16)) (bvudiv x (_ bv9 16)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinement(badW8, maxConflicts: 100_000, &model, &stats) == TvVerdict.refuted)
        expect(model[0] == 512)

        // 2. Unsound W15 without power-of-two precondition: MUST REFUTE with concrete non-pow2 counterexample.
        let badW15: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(declare-const c (_ BitVec 8))\n(assert (bvuge c (_ bv1 8)))\n(assert (not (= (bvurem x c) (bvand x (bvsub c (_ bv1 8))))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinement(badW15, maxConflicts: 100_000, &model, &stats) == TvVerdict.refuted)

        // 3. Sound vs Unsound `add nuw` refinement check.
        expect(LlvmTv.verifyNuwAdd8(xMax: 100, yMax: 100, &model, &stats) == TvVerdict.certified)
        expect(LlvmTv.verifyNuwAdd8(xMax: 200, yMax: 200, &model, &stats) == TvVerdict.refuted)
    }
}
