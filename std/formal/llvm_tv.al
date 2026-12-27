/// `al.std.formal.llvm_tv` — `al` Alive2-style **Bit-Exact RUP-Certified LLVM IR
/// Translation Validator** (`proven`).
///
/// Proves semantic refinement (`Target <= Source`: whenever `Source` is non-poison, `Target` is
/// non-poison and produces the identical bit-vector result for EVERY possible input in `2^W`)
/// using `al`'s own `QF_BV` SMT solver (`SmtSolver` + `CdclEngine` + independent `RupChecker`
/// UNSAT certificate verification — zero external Z3/C++/Python dependencies).
///
/// **Fail-Closed Policy (`R4-P0-1` / `FV-C1`):**
/// - Narrow 8-bit `0..255` brute-force down-sampling for wider (`16`/`32`/`64`-bit) transforms is
///   **strictly banned** (`checkRefinementStrict` rejects mismatched `(_ BitVec W)` with `W < targetBits`).
/// - Whenever a symbolic `QF_BV` proof cannot be discharged within budget or hits an unmodeled construct,
///   `LlvmTv` returns fail-closed `TvVerdict.unknown` — NEVER falling back to concrete sampling.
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

/// Translation Validation verdict returned by `LlvmTv.checkRefinement` / `checkRefinementStrict`.
pub struct TvVerdict: Sendable {
    /// Refinement PROVEN & independently RUP-certified (`0`).
    pub static let certified: u32 = 0
    /// Unsound transform REFUTED with a concrete counterexample (`1`).
    pub static let refuted: u32 = 1
    /// Solver budget exceeded, down-sampling rejected, or malformed SMT query (`2`, fail-closed).
    pub static let unknown: u32 = 2
    /// RUP proof checker rejected an invalid UNSAT proof (`3`).
    pub static let rupFailed: u32 = 3
}

/// `al` RUP-certified Alive2-style LLVM Translation Validator (`proven`, fail-closed, zero sampling).
pub struct LlvmTv: Sendable {
    private static fun matchAt(_ s: Span<u8>, at pos: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if pos > s.count || pat.count > s.count -% pos {
            return false
        }
        for j in 0..pat.count {
            if s[pos +% j] != pat[j] {
                return false
            }
        }
        true
    }

    private static fun parseSmallWidth(_ s: Span<u8>, from pos: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        var i: usize = pos
        var val: u32 = 0
        var digits: u32 = 0
        while i < s.count && digits < 4 limit 4 {
            let b: u8 = s[i]
            if b < '0' || b > '9' { break }
            val = val *% 10 +% ((b -% '0') as u32)
            digits +%= 1
            i +%= 1
        }
        digits > 0 ? val : 0
    }

    /// Returns `true` iff `smt2Query` declares any `(_ BitVec W)` narrower than `targetBits`
    /// (catches illegal 8-bit `0..255` down-sampling of 16/32/64-bit LLVM IR queries).
    pub static fun queryHasNarrowDownsample(_ smt2Query: Span<u8>, targetBits: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let tag: Span<u8> = b"(_ BitVec "
        if targetBits <= 8 || smt2Query.count < tag.count {
            return false
        }
        let lim: usize = smt2Query.count -% tag.count
        for i in 0..(lim +% 1) {
            if LlvmTv.matchAt(smt2Query, at: i, tag) {
                let w: u32 = LlvmTv.parseSmallWidth(smt2Query, from: i +% tag.count)
                if w > 0 && w < targetBits {
                    return true
                }
            }
        }
        false
    }

    /// Enforces fail-closed verdict discipline: never upgrades `unknown`/`rupFailed` via sampling.
    pub static fun normalizeFailClosed(_ rawVerdict: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 3 } {
        if rawVerdict == TvVerdict.certified || rawVerdict == TvVerdict.refuted || rawVerdict == TvVerdict.rupFailed {
            return rawVerdict
        }
        TvVerdict.unknown
    }

    /// Runs `SmtSolver.checkScript(smt2Query, certifyRup: true)` on a bit-vector refinement negation query:
    ///   `assert (and precond (or tgt_poison (not (= src tgt))))`
    /// Returns `TvVerdict.certified` (`0`) ONLY if `CdclEngine` proves UNSAT AND `RupChecker`
    /// independently verifies the RUP UNSAT proof certificate.
    pub static fun checkRefinement(
        _ smt2Query: Span<u8>,
        maxConflicts: u32,
        outCounterexample: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        if smt2Query.count == 0 || maxConflicts == 0 {
            return TvVerdict.unknown
        }
        let v: u32 = SmtSolver.checkScript(
            smt2Query,
            srcLen: smt2Query.count,
            maxConflicts: maxConflicts,
            certifyRup: true,
            &outCounterexample,
            &outStats
        )
        LlvmTv.normalizeFailClosed(v)
    }

    /// Strict fail-closed translation validation: bans 8-bit `0..255` down-sampling (`W < targetBits`)
    /// and returns `TvVerdict.unknown` whenever the full-width symbolic `QF_BV` proof cannot be discharged.
    pub static fun checkRefinementStrict(
        _ smt2Query: Span<u8>,
        targetBits: u32,
        maxConflicts: u32,
        outCounterexample: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        if targetBits == 0 || targetBits > 64 || smt2Query.count == 0 || maxConflicts == 0 {
            return TvVerdict.unknown
        }
        if LlvmTv.queryHasNarrowDownsample(smt2Query, targetBits: targetBits) {
            return TvVerdict.unknown
        }
        LlvmTv.checkRefinement(smt2Query, maxConflicts: maxConflicts, &outCounterexample, &outStats)
    }

    /// Certifies Alive2-style `add nuw` refinement at exact width `bits` (`8`, `16`, `32`, or `64`)
    /// under precondition `x <= xMax && y <= yMax` (fail-closed `TvVerdict.unknown` on unsupported widths).
    pub static fun verifyNuwAdd(
        bits: u32,
        xMax: u64,
        yMax: u64,
        outCounterexample: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        if bits != 8 && bits != 16 && bits != 32 && bits != 64 {
            return TvVerdict.unknown
        }
        var q = Span<u8>(stack: 512)
        var st = Span<usize>(stack: 2)
        st[0] = 0
        st[1] = 0
        let h1: Span<u8> = b"(set-logic QF_BV)\n(declare-const x (_ BitVec "
        let h2: Span<u8> = b"))\n(declare-const y (_ BitVec "
        let h3: Span<u8> = b"))\n(assert (bvule x (_ bv"
        let h4: Span<u8> = b")))\n(assert (bvule y (_ bv"
        let h5: Span<u8> = b")))\n(assert (bvult (bvadd x y) x))\n(check-sat)\n"
        SmtBuf.putSlice(&q, &st, h1, start: 0, len: h1.count)
        SmtBuf.putU64(&q, &st, bits as u64)
        SmtBuf.putSlice(&q, &st, h2, start: 0, len: h2.count)
        SmtBuf.putU64(&q, &st, bits as u64)
        SmtBuf.putSlice(&q, &st, h3, start: 0, len: h3.count)
        SmtBuf.putU64(&q, &st, xMax)
        SmtBuf.putB(&q, &st, ' ')
        SmtBuf.putU64(&q, &st, bits as u64)
        SmtBuf.putSlice(&q, &st, h4, start: 0, len: h4.count)
        SmtBuf.putU64(&q, &st, yMax)
        SmtBuf.putB(&q, &st, ' ')
        SmtBuf.putU64(&q, &st, bits as u64)
        SmtBuf.putSlice(&q, &st, h5, start: 0, len: h5.count)
        if st[1] != 0 || st[0] > q.count {
            return TvVerdict.unknown
        }
        LlvmTv.checkRefinementStrict(q[0..st[0]], targetBits: bits, maxConflicts: 20_000, &outCounterexample, &outStats)
    }

    /// Certifies an Alive2-style `nuw` flag attachment `add x y ==> add nuw x y` at exact 8-bit width.
    pub static fun verifyNuwAdd8(
        xMax: u8,
        yMax: u8,
        outCounterexample: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        LlvmTv.verifyNuwAdd(bits: 8, xMax: xMax as u64, yMax: yMax as u64, &outCounterexample, &outStats)
    }
}

suite "al.std.formal.llvm_tv — al Alive2-Style RUP-Certified LLVM Translation Validation" {
    test "RUP-certifies W8 Barrett [0,80]/9, W15 Pow2 mod, W16 Galois mod, W17 Hensel & Z3 Dietz" {
        var model = Span<u64>(stack: 8)
        var stats = Span<u32>(stack: 4)

        let qW8: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 16))\n(assert (bvule x (_ bv80 16)))\n(assert (not (= (bvlshr (bvmul x (_ bv57 16)) (_ bv9 16)) (bvudiv x (_ bv9 16)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinementStrict(qW8, targetBits: 16, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)
        expect(stats[1] > 0)

        let qW15: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(declare-const c (_ BitVec 8))\n(assert (bvuge c (_ bv1 8)))\n(assert (= (bvand c (bvsub c (_ bv1 8))) (_ bv0 8)))\n(assert (not (= (bvurem x c) (bvand x (bvsub c (_ bv1 8))))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinementStrict(qW15, targetBits: 8, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)

        let qW16: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(declare-const m (_ BitVec 8))\n(assert (bvuge m (_ bv1 8)))\n(assert (bvule m (_ bv127 8)))\n(assert (bvult x (bvshl m (_ bv1 8))))\n(assert (not (= (bvurem x m) (ite (bvuge x m) (bvsub x m) x))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinementStrict(qW16, targetBits: 8, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)

        let qW17: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (not (= (= (bvurem x (_ bv7 8)) (_ bv0 8)) (bvule (bvmul x (_ bv183 8)) (_ bv36 8)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinementStrict(qW17, targetBits: 8, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)

        let qZ3: Span<u8> = "(set-logic QF_BV)\n(declare-const a (_ BitVec 16))\n(declare-const b (_ BitVec 16))\n(assert (bvule a (_ bv255 16)))\n(assert (bvule b (_ bv255 16)))\n(assert (not (= (bvadd (bvand a b) (bvlshr (bvxor a b) (_ bv1 16))) (bvlshr (bvadd a b) (_ bv1 16)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinementStrict(qZ3, targetBits: 16, maxConflicts: 100_000, &model, &stats) == TvVerdict.certified)
    }

    test "REFUTES unsound optimizations and bans 8-bit down-sampling fail-closed (TvVerdict.unknown)" {
        var model = Span<u64>(stack: 8)
        var stats = Span<u32>(stack: 4)

        let badW8: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 16))\n(assert (bvule x (_ bv512 16)))\n(assert (not (= (bvlshr (bvmul x (_ bv57 16)) (_ bv9 16)) (bvudiv x (_ bv9 16)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinementStrict(badW8, targetBits: 16, maxConflicts: 100_000, &model, &stats) == TvVerdict.refuted)
        expect(model[0] == 512)

        let badW15: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(declare-const c (_ BitVec 8))\n(assert (bvuge c (_ bv1 8)))\n(assert (not (= (bvurem x c) (bvand x (bvsub c (_ bv1 8))))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinementStrict(badW15, targetBits: 8, maxConflicts: 100_000, &model, &stats) == TvVerdict.refuted)

        // R4-P0-1 regression: 8-bit down-sampled query for a 64-bit target MUST return fail-closed unknown!
        let downsampled8: Span<u8> = "(set-logic QF_BV)\n(declare-const a (_ BitVec 8))\n(assert (not (= (bvadd a (_ bv0 8)) (bvand a (_ bv255 8)))))\n(check-sat)\n"
        expect(LlvmTv.queryHasNarrowDownsample(downsampled8, targetBits: 64))
        expect(LlvmTv.checkRefinementStrict(downsampled8, targetBits: 64, maxConflicts: 10_000, &model, &stats) == TvVerdict.unknown)

        // True 16-bit check on `add a, 0` vs `and a, 255` MUST REFUTE with counterexample >= 256!
        let wide16: Span<u8> = "(set-logic QF_BV)\n(declare-const a (_ BitVec 16))\n(assert (not (= (bvadd a (_ bv0 16)) (bvand a (_ bv255 16)))))\n(check-sat)\n"
        expect(LlvmTv.checkRefinementStrict(wide16, targetBits: 16, maxConflicts: 20_000, &model, &stats) == TvVerdict.refuted)
        expect(model[0] >= 256)

        // Sound vs unsound `add nuw` at 8-bit & 16-bit + unsupported width -> fail-closed unknown
        expect(LlvmTv.verifyNuwAdd8(xMax: 100, yMax: 100, &model, &stats) == TvVerdict.certified)
        expect(LlvmTv.verifyNuwAdd8(xMax: 200, yMax: 200, &model, &stats) == TvVerdict.refuted)
        expect(LlvmTv.verifyNuwAdd(bits: 16, xMax: 30_000, yMax: 30_000, &model, &stats) == TvVerdict.certified)
        expect(LlvmTv.verifyNuwAdd(bits: 16, xMax: 40_000, yMax: 40_000, &model, &stats) == TvVerdict.refuted)
        expect(LlvmTv.verifyNuwAdd(bits: 12, xMax: 10, yMax: 10, &model, &stats) == TvVerdict.unknown)
    }
}
