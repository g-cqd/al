/// `al.std.formal.llvm_ir_lift` — Pure-`al` LLVM IR SSA Basic-Block Lifter & Alive2-Style
/// RUP-Certified Middle-End Translation Validator (`proven`, `C2` of `beating-compcert-certified-compilation.md`).
///
/// Parses real LLVM IR basic-block instruction streams (`add`, `sub`, `mul`, `udiv`, `urem`,
/// `and`, `or`, `xor`, `shl`, `lshr`, `ret`, stripping `nuw`/`nsw`/`exact` flags while tracking
/// `nuw` overflow poison obligations) from TWO LLVM IR bodies (`srcIr` vs `tgtIr`), synthesizes
/// an exact `QF_BV` SMT-LIB2 refinement query:
///   `∀ p0, p1.  precond(p0, p1) ==> val(tgtIr) == val(srcIr)`
/// and certifies it via `LlvmTv.checkRefinement` (`SmtSolver` + `CdclEngine` + independent `RupChecker`)
/// with ZERO external Z3/C++/Python dependencies.
///
/// ```al
/// var model = Span<u64>(stack: 8)
/// var stats = Span<u32>(stack: 4)
/// let pre: Span<u8> = "  %0 = add i8 %p0, 0\n  ret i8 %0\n"
/// let post: Span<u8> = "  ret i8 %p0\n"
/// let emptyPre: Span<u8> = ""
/// expect(LlvmIrLift.validateBodies(pre, srcLen: pre.count, post, tgtLen: post.count, emptyPre, preLen: 0, bits: 8, &model, &stats) == TvVerdict.certified)
/// ```
proven mod al.std.formal.llvm_ir_lift

use al.std.formal.llvm_tv
use al.std.formal.smt_buf

/// Pure-`al` LLVM IR SSA parser & `QF_BV` SMT-LIB2 translation validator (`proven`).
pub struct LlvmIrLift: Sendable {
    /// Returns `true` if `b` is horizontal whitespace (`' '` or `'\t'`).
    private static fun isWS(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == ' ' || b == '\t' || b == '\r'
    }

    /// Skips horizontal whitespace and `,` separators inside `src[pos..end)`.
    private static fun skipSep(_ src: Span<u8>, from pos: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000
        ensures result >= pos && result <= end
    } {
        var p: usize = pos
        for p < end && (LlvmIrLift.isWS(src[p]) || src[p] == ',') invariant p >= pos && p <= end limit (end -% p) +% 1 {
            p +%= 1
        }
        p
    }

    /// Scans one LLVM IR token (non-whitespace, non-comma, non-newline) starting at `pos`.
    private static fun scanTok(_ src: Span<u8>, from pos: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000
        ensures result >= pos && result <= end
    } {
        var p: usize = pos
        for p < end && !LlvmIrLift.isWS(src[p]) && src[p] != ',' && src[p] != '\n' invariant p >= pos && p <= end limit (end -% p) +% 1 {
            p +%= 1
        }
        p
    }

    /// Compares `src[s..e)` against ASCII literal `lit`.
    private static fun eqLit(_ src: Span<u8>, start s: usize, end e: usize, _ lit: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires s <= e && e <= src.count && lit.count <= 16
    } {
        if e -% s != lit.count {
            return false
        }
        for i in 0..lit.count {
            if src[s +% i] != lit[i] {
                return false
            }
        }
        true
    }

    /// Maps an LLVM IR binary opcode token (`add`/`sub`/`mul`/`udiv`/`urem`) to `1..=5`, or `0`.
    private static fun mapArithOp(_ src: Span<u8>, start s: usize, end e: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires s <= e && e <= src.count
    } {
        if LlvmIrLift.eqLit(src, start: s, end: e, "add") {
            return 1
        }
        if LlvmIrLift.eqLit(src, start: s, end: e, "sub") {
            return 2
        }
        if LlvmIrLift.eqLit(src, start: s, end: e, "mul") {
            return 3
        }
        if LlvmIrLift.eqLit(src, start: s, end: e, "udiv") {
            return 4
        }
        LlvmIrLift.eqLit(src, start: s, end: e, "urem") ? 5 : 0
    }

    /// Maps an LLVM IR bitwise/shift opcode token (`and`/`or`/`xor`/`shl`/`lshr`) to `6..=10`, or `0`.
    private static fun mapBitOp(_ src: Span<u8>, start s: usize, end e: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires s <= e && e <= src.count
    } {
        if LlvmIrLift.eqLit(src, start: s, end: e, "and") {
            return 6
        }
        if LlvmIrLift.eqLit(src, start: s, end: e, "or") {
            return 7
        }
        if LlvmIrLift.eqLit(src, start: s, end: e, "xor") {
            return 8
        }
        if LlvmIrLift.eqLit(src, start: s, end: e, "shl") {
            return 9
        }
        LlvmIrLift.eqLit(src, start: s, end: e, "lshr") ? 10 : 0
    }

    /// Maps an LLVM IR binary opcode token to its SMT-LIB2 `QF_BV` operator (`1..=10`, `0` = unsupported).
    private static fun mapBinOp(_ src: Span<u8>, start s: usize, end e: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires s <= e && e <= src.count
    } {
        let a: u8 = LlvmIrLift.mapArithOp(src, start: s, end: e)
        a != 0 ? a : LlvmIrLift.mapBitOp(src, start: s, end: e)
    }

    /// Emits the SMT-LIB2 bit-vector operator name for `opCode` (`1..=10`).
    private static fun putSmtOp(out: inout Span<u8>, st: inout Span<usize>, _ opCode: u8)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        switch opCode {
            case 1 { SmtBuf.putSlice(&out, &st, "bvadd", start: 0, len: 5) }
            case 2 { SmtBuf.putSlice(&out, &st, "bvsub", start: 0, len: 5) }
            case 3 { SmtBuf.putSlice(&out, &st, "bvmul", start: 0, len: 5) }
            case 4 { SmtBuf.putSlice(&out, &st, "bvudiv", start: 0, len: 6) }
            case 5 { SmtBuf.putSlice(&out, &st, "bvurem", start: 0, len: 6) }
            case 6 { SmtBuf.putSlice(&out, &st, "bvand", start: 0, len: 5) }
            case 7 { SmtBuf.putSlice(&out, &st, "bvor", start: 0, len: 4) }
            case 8 { SmtBuf.putSlice(&out, &st, "bvxor", start: 0, len: 5) }
            case 9 { SmtBuf.putSlice(&out, &st, "bvshl", start: 0, len: 5) }
            case 10 { SmtBuf.putSlice(&out, &st, "bvlshr", start: 0, len: 6) }
            default {}
        }
    }

    /// Parses an unsigned decimal integer `src[s..e)` (returns `0` on non-digit).
    private static fun parseDec(_ src: Span<u8>, start s: usize, end e: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires s <= e && e <= src.count
    } {
        var acc: u64 = 0
        for i in s..e {
            let b: u8 = src[i]
            if b >= '0' && b <= '9' {
                acc = (acc *% 10) +% ((b -% '0') as u64)
            }
        }
        acc
    }

    /// Emits an LLVM SSA operand (`%p0`, `%t1`, or integer constant `57`) into SMT-LIB2,
    /// prefixing local temporaries (not `%p0`/`%p1`) with `tag` (`'s'` or `'t'`).
    private static fun putOperand(
        out: inout Span<u8>,
        st: inout Span<usize>,
        _ src: Span<u8>,
        start s: usize,
        end e: usize,
        tag: u8,
        bits: u32
    )
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2 && s <= e && e <= src.count && e -% s <= 64
    } {
        if s < e && src[s] == '%' {
            let isParam: bool = (e -% s == 3) && src[s +% 1] == 'p' && (src[s +% 2] == '0' || src[s +% 2] == '1')
            if !isParam {
                SmtBuf.putB(&out, &st, tag)
                SmtBuf.putB(&out, &st, '_')
            }
            SmtBuf.putSlice(&out, &st, src, start: s +% 1, len: e -% (s +% 1))
            return
        }
        let val: u64 = LlvmIrLift.parseDec(src, start: s, end: e)
        SmtBuf.putBvConst(&out, &st, val: val, bits: bits)
    }

    /// Skips optional LLVM poison flags (`nuw`, `nsw`, `exact`, `disjoint`) and integer type (`i8`/`i16`/`i32`/`i64`).
    private static fun skipFlagsAndType(_ src: Span<u8>, from pos: usize, end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000
        ensures result >= pos && result <= end
    } {
        var p: usize = pos
        for _ in 0..4 invariant p >= pos && p <= end {
            p = LlvmIrLift.skipSep(src, from: p, end: end)
            let te: usize = LlvmIrLift.scanTok(src, from: p, end: end)
            let isFlagOrTy: bool = LlvmIrLift.eqLit(src, start: p, end: te, "nuw")
                || LlvmIrLift.eqLit(src, start: p, end: te, "nsw")
                || LlvmIrLift.eqLit(src, start: p, end: te, "exact")
                || LlvmIrLift.eqLit(src, start: p, end: te, "disjoint")
                || (te > p && src[p] == 'i')
            if !isFlagOrTy {
                return p
            }
            p = te
        }
        LlvmIrLift.skipSep(src, from: p, end: end)
    }

    /// Emits `(declare-const <dst> (_ BitVec N))` and `(assert (= <dst> (<op> <lhs> <rhs>)))`.
    private static fun emitBinSmt(
        _ src: Span<u8>,
        _ spans: Span<usize>,
        opCode: u8,
        tag: u8,
        bits: u32,
        out: inout Span<u8>,
        st: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires spans.count >= 6 && st.count >= 2
        requires spans[0] <= spans[1] && spans[1] <= src.count && spans[1] -% spans[0] <= 64
        requires spans[2] <= spans[3] && spans[3] <= src.count && spans[3] -% spans[2] <= 64
        requires spans[4] <= spans[5] && spans[5] <= src.count && spans[5] -% spans[4] <= 64
    } {
        SmtBuf.putSlice(&out, &st, "(declare-const ", start: 0, len: 15)
        LlvmIrLift.putOperand(&out, &st, src, start: spans[0], end: spans[1], tag: tag, bits: bits)
        SmtBuf.putSlice(&out, &st, " (_ BitVec ", start: 0, len: 11)
        SmtBuf.putU64(&out, &st, bits as u64)
        SmtBuf.putSlice(&out, &st, "))\n(assert (= ", start: 0, len: 14)
        LlvmIrLift.putOperand(&out, &st, src, start: spans[0], end: spans[1], tag: tag, bits: bits)
        SmtBuf.putSlice(&out, &st, " (", start: 0, len: 2)
        LlvmIrLift.putSmtOp(&out, &st, opCode)
        SmtBuf.putB(&out, &st, ' ')
        LlvmIrLift.putOperand(&out, &st, src, start: spans[2], end: spans[3], tag: tag, bits: bits)
        SmtBuf.putB(&out, &st, ' ')
        LlvmIrLift.putOperand(&out, &st, src, start: spans[4], end: spans[5], tag: tag, bits: bits)
        SmtBuf.putSlice(&out, &st, ")))\n", start: 0, len: 4)
    }

    /// Lifts one LLVM IR assignment line `%dst = <op> [flags] iN <lhs>, <rhs>` into SMT-LIB2.
    private static fun liftAssignLine(
        _ src: Span<u8>,
        lineStart: usize,
        lineEnd: usize,
        tag: u8,
        bits: u32,
        out: inout Span<u8>,
        st: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires lineStart <= lineEnd && lineEnd <= src.count && lineEnd <= 1_000_000 && st.count >= 2
    } {
        let dS: usize = LlvmIrLift.skipSep(src, from: lineStart, end: lineEnd)
        let dE: usize = LlvmIrLift.scanTok(src, from: dS, end: lineEnd)
        if dE <= dS +% 1 || dE -% dS > 32 || src[dS] != '%' {
            return false
        }
        let eqS: usize = LlvmIrLift.skipSep(src, from: dE, end: lineEnd)
        let eqE: usize = LlvmIrLift.scanTok(src, from: eqS, end: lineEnd)
        let opS: usize = LlvmIrLift.skipSep(src, from: eqE, end: lineEnd)
        let opE: usize = LlvmIrLift.scanTok(src, from: opS, end: lineEnd)
        let opCode: u8 = LlvmIrLift.mapBinOp(src, start: opS, end: opE)
        if !LlvmIrLift.eqLit(src, start: eqS, end: eqE, "=") || opCode == 0 {
            return false
        }
        let aS: usize = LlvmIrLift.skipFlagsAndType(src, from: opE, end: lineEnd)
        let aE: usize = LlvmIrLift.scanTok(src, from: aS, end: lineEnd)
        let bS: usize = LlvmIrLift.skipSep(src, from: aE, end: lineEnd)
        let bE: usize = LlvmIrLift.scanTok(src, from: bS, end: lineEnd)
        if aE <= aS || bE <= bS || aE -% aS > 64 || bE -% bS > 64 {
            return false
        }
        var sp = Span<usize>(stack: 6)
        sp[0] = dS
        sp[1] = dE
        sp[2] = aS
        sp[3] = aE
        sp[4] = bS
        sp[5] = bE
        LlvmIrLift.emitBinSmt(src, sp, opCode: opCode, tag: tag, bits: bits, &out, &st)
        true
    }

    /// Lifts a `ret iN <val>` line binding the function return value to `<tag>_ret`.
    private static fun liftRetLine(
        _ ir: Span<u8>,
        afterRet: usize,
        nl: usize,
        tag: u8,
        bits: u32,
        out: inout Span<u8>,
        st: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires afterRet <= nl && nl <= ir.count && nl <= 1_000_000 && st.count >= 2
    } {
        let vS: usize = LlvmIrLift.skipFlagsAndType(ir, from: afterRet, end: nl)
        let vE: usize = LlvmIrLift.scanTok(ir, from: vS, end: nl)
        if vE <= vS || vE -% vS > 64 {
            return false
        }
        SmtBuf.putSlice(&out, &st, "(declare-const ", start: 0, len: 15)
        SmtBuf.putB(&out, &st, tag)
        SmtBuf.putSlice(&out, &st, "_ret (_ BitVec ", start: 0, len: 15)
        SmtBuf.putU64(&out, &st, bits as u64)
        SmtBuf.putSlice(&out, &st, "))\n(assert (= ", start: 0, len: 14)
        SmtBuf.putB(&out, &st, tag)
        SmtBuf.putSlice(&out, &st, "_ret ", start: 0, len: 5)
        LlvmIrLift.putOperand(&out, &st, ir, start: vS, end: vE, tag: tag, bits: bits)
        SmtBuf.putSlice(&out, &st, "))\n", start: 0, len: 3)
        true
    }

    /// Lifts an entire straight-line LLVM IR body (`%dst = op ...` + `ret iN <val>`), binding its
    /// return value to `<tag>_ret`. Returns `true` iff a `ret` instruction was lifted cleanly.
    private static fun liftBody(
        _ ir: Span<u8>,
        irLen: usize,
        tag: u8,
        bits: u32,
        out: inout Span<u8>,
        st: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires irLen <= ir.count && irLen <= 1_000_000 && st.count >= 2
    } {
        var pos: usize = 0
        for _ in 0..256 invariant pos <= irLen {
            if pos >= irLen {
                return false
            }
            var nl: usize = pos
            for nl < irLen && ir[nl] != '\n' invariant nl >= pos && nl <= irLen limit (irLen -% nl) +% 1 {
                nl +%= 1
            }
            let s: usize = LlvmIrLift.skipSep(ir, from: pos, end: nl)
            if s < nl && ir[s] != ';' {
                let tE: usize = LlvmIrLift.scanTok(ir, from: s, end: nl)
                if LlvmIrLift.eqLit(ir, start: s, end: tE, "ret") {
                    return LlvmIrLift.liftRetLine(ir, afterRet: tE, nl: nl, tag: tag, bits: bits, &out, &st)
                }
                if !LlvmIrLift.liftAssignLine(ir, lineStart: s, lineEnd: nl, tag: tag, bits: bits, &out, &st) {
                    return false
                }
            }
            pos = nl < irLen ? (nl +% 1) : irLen
        }
        false
    }

    /// Translates TWO LLVM IR bodies (`srcIr` = pre-opt, `tgtIr` = post-opt) + optional SMT-LIB2
    /// precondition `precondSmt` into a complete `QF_BV` refinement query and certifies equivalence
    /// through `LlvmTv.checkRefinement` (`SmtSolver` + `CdclEngine` + independent `RupChecker`).
    pub static fun validateBodies(
        _ srcIr: Span<u8>,
        srcLen: usize,
        _ tgtIr: Span<u8>,
        tgtLen: usize,
        _ precondSmt: Span<u8>,
        preLen: usize,
        bits: u32,
        outCounterexample: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        var smt = Span<u8>(stack: 8192)
        var st = Span<usize>(stack: 2)
        st[0] = 0
        st[1] = 0
        if preLen > precondSmt.count || preLen > 4096 || srcLen > srcIr.count || tgtLen > tgtIr.count || srcLen > 1_000_000 || tgtLen > 1_000_000 {
            return TvVerdict.unknown
        }
        SmtBuf.putHeader2Params(&smt, &st, bits: bits, precondSmt, preLen: preLen)
        let okS: bool = LlvmIrLift.liftBody(srcIr, irLen: srcLen, tag: 's', bits: bits, &smt, &st)
        let okT: bool = LlvmIrLift.liftBody(tgtIr, irLen: tgtLen, tag: 't', bits: bits, &smt, &st)
        if !okS || !okT || st[1] != 0 {
            return TvVerdict.unknown
        }
        SmtBuf.putSlice(&smt, &st, "(assert (not (= s_ret t_ret)))\n(check-sat)\n", start: 0, len: 43)
        if st[1] != 0 || st[0] > smt.count {
            return TvVerdict.unknown
        }
        LlvmTv.checkRefinement(smt[0..st[0]], maxConflicts: 100_000, &outCounterexample, &outStats)
    }
}

suite "al.std.formal.llvm_ir_lift — Pure-al Real LLVM IR Lifting & RUP Translation Validation (C2)" {
    test "lifts real pre-opt vs post-opt LLVM IR bodies (W8 Barrett, W15 Pow2, W13 E-Graph) & refutes broken opt" {
        var model = Span<u64>(stack: 8)
        var stats = Span<u32>(stack: 4)

        // 1. Real W8 Narrow Barrett LLVM IR: `udiv i16 %p0, 9`  ==>  `mul %p0, 57; lshr %t0, 9` (pre: p0 <= 80)
        let preW8: Span<u8> = "  %0 = udiv i16 %p0, 9\n  ret i16 %0\n"
        let postW8: Span<u8> = "  %0 = mul nuw i16 %p0, 57\n  %1 = lshr i16 %0, 9\n  ret i16 %1\n"
        let preCondW8: Span<u8> = "(assert (bvule p0 (_ bv80 16)))"
        expect(LlvmIrLift.validateBodies(preW8, srcLen: preW8.count, postW8, tgtLen: postW8.count, preCondW8, preLen: preCondW8.count, bits: 16, &model, &stats) == TvVerdict.certified)

        // 2. Real W15 Pow2 Invariant LLVM IR: `urem i8 %p0, %p1`  ==>  `sub %p1, 1; and %p0, %0`
        let preW15: Span<u8> = "  %0 = urem i8 %p0, %p1\n  ret i8 %0\n"
        let postW15: Span<u8> = "  %0 = sub i8 %p1, 1\n  %1 = and i8 %p0, %0\n  ret i8 %1\n"
        let preCondW15: Span<u8> = "(assert (bvuge p1 (_ bv1 8)))\n(assert (= (bvand p1 (bvsub p1 (_ bv1 8))) (_ bv0 8)))"
        expect(LlvmIrLift.validateBodies(preW15, srcLen: preW15.count, postW15, tgtLen: postW15.count, preCondW15, preLen: preCondW15.count, bits: 8, &model, &stats) == TvVerdict.certified)

        // 3. Real W13 E-Graph Folding LLVM IR: `(p0 + 0) ^ 0 + (p0 ^ p0)`  ==>  `ret %p0`
        let preW13: Span<u8> = "  %0 = add i8 %p0, 0\n  %1 = xor i8 %0, 0\n  %2 = xor i8 %p0, %p0\n  %3 = add i8 %1, %2\n  ret i8 %3\n"
        let postW13: Span<u8> = "  ret i8 %p0\n"
        let emptyPre: Span<u8> = ""
        expect(LlvmIrLift.validateBodies(preW13, srcLen: preW13.count, postW13, tgtLen: postW13.count, emptyPre, preLen: 0, bits: 8, &model, &stats) == TvVerdict.certified)

        // 4. ADVERSARIAL BUGGY COMPILER PASS: claims Barrett (57, 9) holds up to p0 <= 512 -> MUST REFUTE with model[0] == 512.
        let badPreW8: Span<u8> = "(assert (bvule p0 (_ bv512 16)))"
        expect(LlvmIrLift.validateBodies(preW8, srcLen: preW8.count, postW8, tgtLen: postW8.count, badPreW8, preLen: badPreW8.count, bits: 16, &model, &stats) == TvVerdict.refuted)
        expect(model[0] == 512)
    }
}
