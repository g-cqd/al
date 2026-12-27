/// `al.std.formal.llvm_ir_lift` — `al` LLVM IR SSA Basic-Block Lifter & Alive2-Style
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
use al.std.text.ascii_num

/// `al` LLVM IR SSA parser & `QF_BV` SMT-LIB2 translation validator (`proven`).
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
        while p < end && (LlvmIrLift.isWS(src[p]) || src[p] == ',') invariant p >= pos && p <= end limit (end -% p) +% 1 {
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
        while p < end && !LlvmIrLift.isWS(src[p]) && src[p] != ',' && src[p] != '\n' invariant p >= pos && p <= end limit (end -% p) +% 1 {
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

    private static fun mapArithOp(_ src: Span<u8>, start s: usize, end e: usize) -> u8
    spec { effects no_alloc, no_recursion; requires s <= e && e <= src.count } {
        if LlvmIrLift.eqLit(src, start: s, end: e, "add") { return 1 }
        if LlvmIrLift.eqLit(src, start: s, end: e, "sub") { return 2 }
        if LlvmIrLift.eqLit(src, start: s, end: e, "mul") { return 3 }
        if LlvmIrLift.eqLit(src, start: s, end: e, "udiv") { return 4 }
        LlvmIrLift.eqLit(src, start: s, end: e, "urem") ? 5 : 0
    }

    private static fun mapBitOp(_ src: Span<u8>, start s: usize, end e: usize) -> u8
    spec { effects no_alloc, no_recursion; requires s <= e && e <= src.count } {
        if LlvmIrLift.eqLit(src, start: s, end: e, "and") { return 6 }
        if LlvmIrLift.eqLit(src, start: s, end: e, "or") { return 7 }
        if LlvmIrLift.eqLit(src, start: s, end: e, "xor") { return 8 }
        if LlvmIrLift.eqLit(src, start: s, end: e, "shl") { return 9 }
        LlvmIrLift.eqLit(src, start: s, end: e, "lshr") ? 10 : 0
    }

    private static fun mapBinOp(_ src: Span<u8>, start s: usize, end e: usize) -> u8
    spec { effects no_alloc, no_recursion; requires s <= e && e <= src.count } {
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

    /// Emits an LLVM SSA operand (`%p0`, `%t1`, or signed integer constant `-1`/`57`) into SMT-LIB2,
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
        if s < e && src[s] == '-' {
            let pi: ParsedI64 = AsciiNum.parseI64Checked(src, start: s, end: e)
            if !pi.valid {
                st[1] = 1
                return
            }
            let mask: u64 = bits >= 64 ? 0xFFFF_FFFF_FFFF_FFFF : (((1 as u64) << (bits as u64)) -% 1)
            SmtBuf.putBvConst(&out, &st, val: (pi.value as u64) & mask, bits: bits)
            return
        }
        let pu: ParsedU64 = AsciiNum.parseU64Checked(src, start: s, end: e)
        if !pu.valid {
            st[1] = 1
            return
        }
        SmtBuf.putBvConst(&out, &st, val: pu.value, bits: bits)
    }

    private static fun flagBit(_ src: Span<u8>, start p: usize, end te: usize) -> u32
    spec { effects no_alloc, no_recursion; requires p <= te && te <= src.count } {
        if LlvmIrLift.eqLit(src, start: p, end: te, "nuw") { return 1 }
        if LlvmIrLift.eqLit(src, start: p, end: te, "nsw") { return 2 }
        if LlvmIrLift.eqLit(src, start: p, end: te, "exact") { return 4 }
        LlvmIrLift.eqLit(src, start: p, end: te, "disjoint") ? 8 : 0
    }

    /// Parses optional LLVM poison flags (`nuw`=1, `nsw`=2, `exact`=4, `disjoint`=8) and validates `iN == bits`.
    private static fun parseFlagsAndType(
        _ src: Span<u8>,
        from pos: usize,
        end: usize,
        bits: u32,
        outFlags: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= end && end <= src.count && end <= 1_000_000 && outFlags.count >= 2
        ensures result >= pos && result <= end
    } {
        outFlags[0] = 0
        outFlags[1] = 0
        var p: usize = pos
        for _ in 0..4 invariant p >= pos && p <= end {
            p = LlvmIrLift.skipSep(src, from: p, end: end)
            let te: usize = LlvmIrLift.scanTok(src, from: p, end: end)
            let fb: u32 = LlvmIrLift.flagBit(src, start: p, end: te)
            if fb != 0 {
                outFlags[0] |= fb
                p = te
                continue
            }
            if te > p +% 1 && src[p] == 'i' {
                let w: ParsedU64 = AsciiNum.parseU64Checked(src, start: p +% 1, end: te)
                if !w.valid || w.value != (bits as u64) {
                    outFlags[1] = 1
                }
                p = te
                continue
            }
            return p
        }
        LlvmIrLift.skipSep(src, from: p, end: end)
    }

    private static fun putZextOp(
        out: inout Span<u8>,
        st: inout Span<usize>,
        _ src: Span<u8>,
        s: usize,
        e: usize,
        bits: u32
    ) {
        SmtBuf.putSlice(&out, &st, "((_ zero_extend ", start: 0, len: 16)
        SmtBuf.putU64(&out, &st, bits as u64)
        SmtBuf.putSlice(&out, &st, ") ", start: 0, len: 2)
        LlvmIrLift.putOperand(&out, &st, src, start: s, end: e, tag: 't', bits: bits)
        SmtBuf.putB(&out, &st, ')')
    }

    /// Emits Alive2 `nuw` unsigned-overflow poison obligation `t_p<k>` for target `add`/`sub`/`mul`.
    private static fun emitTargetNuwPoison(
        _ src: Span<u8>,
        _ spans: Span<usize>,
        opCode: u8,
        bits: u32,
        out: inout Span<u8>,
        st: inout Span<usize>
    ) -> bool {
        if st.count < 3 || opCode < 1 || opCode > 3 || (opCode == 3 && bits > 32) {
            return false
        }
        let pid: usize = st[2]
        st[2] = pid +% 1
        SmtBuf.putSlice(&out, &st, "(declare-const t_p", start: 0, len: 18)
        SmtBuf.putU64(&out, &st, pid as u64)
        SmtBuf.putSlice(&out, &st, " Bool)\n(assert (= t_p", start: 0, len: 21)
        SmtBuf.putU64(&out, &st, pid as u64)
        if opCode != 3 {
            let b: usize = opCode == 1 ? 0 : 2
            SmtBuf.putSlice(&out, &st, " (bvult ", start: 0, len: 8)
            LlvmIrLift.putOperand(&out, &st, src, start: spans[b], end: spans[b +% 1], tag: 't', bits: bits)
            SmtBuf.putB(&out, &st, ' ')
            LlvmIrLift.putOperand(&out, &st, src, start: spans[b +% 2], end: spans[b +% 3], tag: 't', bits: bits)
            SmtBuf.putSlice(&out, &st, ")))\n", start: 0, len: 4)
            return true
        }
        SmtBuf.putSlice(&out, &st, " (not (= (bvmul ", start: 0, len: 16)
        LlvmIrLift.putZextOp(&out, &st, src, s: spans[2], e: spans[3], bits: bits)
        SmtBuf.putB(&out, &st, ' ')
        LlvmIrLift.putZextOp(&out, &st, src, s: spans[4], e: spans[5], bits: bits)
        SmtBuf.putSlice(&out, &st, ") ", start: 0, len: 2)
        LlvmIrLift.putZextOp(&out, &st, src, s: spans[0], e: spans[1], bits: bits)
        SmtBuf.putSlice(&out, &st, "))))\n", start: 0, len: 5)
        true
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

    private static fun checkTargetFlags(
        _ src: Span<u8>,
        _ sp: Span<usize>,
        opCode: u8,
        tag: u8,
        flags: u32,
        bits: u32,
        out: inout Span<u8>,
        st: inout Span<usize>
    ) -> bool {
        if tag != 't' || flags == 0 {
            return true
        }
        if (flags & 14) != 0 {
            return false
        }
        LlvmIrLift.emitTargetNuwPoison(src, sp, opCode: opCode, bits: bits, &out, &st)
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
        var flags: Span<u32> = [0, 0]
        let aS: usize = LlvmIrLift.parseFlagsAndType(src, from: opE, end: lineEnd, bits: bits, &flags)
        let aE: usize = LlvmIrLift.scanTok(src, from: aS, end: lineEnd)
        let bS: usize = LlvmIrLift.skipSep(src, from: aE, end: lineEnd)
        let bE: usize = LlvmIrLift.scanTok(src, from: bS, end: lineEnd)
        if flags[1] != 0 || aE <= aS || bE <= bS || aE -% aS > 64 || bE -% bS > 64 {
            return false
        }
        var sp: Span<usize> = [dS, dE, aS, aE, bS, bE]
        LlvmIrLift.emitBinSmt(src, sp, opCode: opCode, tag: tag, bits: bits, &out, &st)
        LlvmIrLift.checkTargetFlags(src, sp, opCode: opCode, tag: tag, flags: flags[0], bits: bits, &out, &st)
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
        var flags: Span<u32> = [0, 0]
        let vS: usize = LlvmIrLift.parseFlagsAndType(ir, from: afterRet, end: nl, bits: bits, &flags)
        let vE: usize = LlvmIrLift.scanTok(ir, from: vS, end: nl)
        if flags[1] != 0 || vE <= vS || vE -% vS > 64 {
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
            while nl < irLen && ir[nl] != '\n' invariant nl >= pos && nl <= irLen limit (irLen -% nl) +% 1 {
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

    private static fun emitRefinementGoal(out: inout Span<u8>, st: inout Span<usize>) {
        if st[2] == 0 {
            SmtBuf.putSlice(&out, &st, "(assert (not (= s_ret t_ret)))\n(check-sat)\n", start: 0, len: 43)
            return
        }
        SmtBuf.putSlice(&out, &st, "(assert (or (not (= s_ret t_ret))", start: 0, len: 33)
        for k in 0..st[2] {
            SmtBuf.putSlice(&out, &st, " t_p", start: 0, len: 4)
            SmtBuf.putU64(&out, &st, k as u64)
        }
        SmtBuf.putSlice(&out, &st, "))\n(check-sat)\n", start: 0, len: 15)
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
        var st: Span<usize> = [0, 0, 0]
        if preLen > precondSmt.count || preLen > 4096 || srcLen > srcIr.count || tgtLen > tgtIr.count || srcLen > 1_000_000 || tgtLen > 1_000_000 {
            return TvVerdict.unknown
        }
        SmtBuf.putHeader2Params(&smt, &st, bits: bits, precondSmt, preLen: preLen)
        let okS: bool = LlvmIrLift.liftBody(srcIr, irLen: srcLen, tag: 's', bits: bits, &smt, &st)
        let okT: bool = LlvmIrLift.liftBody(tgtIr, irLen: tgtLen, tag: 't', bits: bits, &smt, &st)
        if !okS || !okT || st[1] != 0 {
            return TvVerdict.unknown
        }
        LlvmIrLift.emitRefinementGoal(&smt, &st)
        if st[1] != 0 || st[0] > smt.count {
            return TvVerdict.unknown
        }
        LlvmTv.checkRefinement(smt[0..st[0]], maxConflicts: 100_000, &outCounterexample, &outStats)
    }
}

suite "al.std.formal.llvm_ir_lift — al Real LLVM IR Lifting & RUP Translation Validation (C2)" {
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
