/// `al.std.formal.smt_buf` — Zero-allocation SMT-LIB2 `QF_BV` byte-buffer emitter (`proven`,
/// `no_alloc`, `no_recursion`) shared by `LlvmIrLift` (`C2`) and `Arm64Lift` (`C4`).
///
/// ```al
/// var out = Span<u8>(stack: 16)
/// var st: Span<usize> = [0, 0]
/// SmtBuf.putU64(&out, &st, 42)
/// expect(st[0] == 2 && out[0] == '4' && out[1] == '2')
/// ```
proven mod al.std.formal.smt_buf

/// Zero-allocation byte-buffer emitter for SMT-LIB2 query synthesis (`st[0] = pos, st[1] = overflow`).
pub struct SmtBuf: Sendable {
    /// Appends one byte into `out`.
    pub static fun putB(out: inout Span<u8>, st: inout Span<usize>, _ b: u8)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        if st[1] != 0 || st[0] >= out.count {
            st[1] = 1
            return
        }
        let p: usize = st[0]
        out[p] = b
        st[0] = p +% 1
    }

    /// Appends `src[start..start+len)` into `out`.
    pub static fun putSlice(out: inout Span<u8>, st: inout Span<usize>, _ src: Span<u8>, start: usize, len: usize)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2 && start +% len <= src.count && len <= 65_536
    } {
        for i in 0..len {
            SmtBuf.putB(&out, &st, src[start +% i])
        }
    }

    /// Appends decimal unsigned integer `val` into `out`.
    pub static fun putU64(out: inout Span<u8>, st: inout Span<usize>, _ val: u64)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        if val == 0 {
            SmtBuf.putB(&out, &st, '0')
            return
        }
        var digs = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = val
        for _ in 0..20 invariant n <= 20 {
            if v == 0 {
                break
            }
            digs[n] = ('0' as u8) +% ((v % 10) as u8)
            n +%= 1
            v = v / 10
        }
        for i in 0..n {
            SmtBuf.putB(&out, &st, digs[n -% 1 -% i])
        }
    }

    /// Emits `(_ bv<val> <bits>)` into `out`.
    pub static fun putBvConst(out: inout Span<u8>, st: inout Span<usize>, val: u64, bits: u32)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        SmtBuf.putSlice(&out, &st, "(_ bv", start: 0, len: 5)
        SmtBuf.putU64(&out, &st, val)
        SmtBuf.putB(&out, &st, ' ')
        SmtBuf.putU64(&out, &st, bits as u64)
        SmtBuf.putB(&out, &st, ')')
    }

    /// Emits standard `QF_BV` header declaring `p0`, `p1` of width `bits` plus optional precondition.
    pub static fun putHeader2Params(
        out: inout Span<u8>,
        st: inout Span<usize>,
        bits: u32,
        _ precondSmt: Span<u8>,
        preLen: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2 && preLen <= precondSmt.count && preLen <= 4096
    } {
        SmtBuf.putSlice(&out, &st, "(set-logic QF_BV)\n(declare-const p0 (_ BitVec ", start: 0, len: 46)
        SmtBuf.putU64(&out, &st, bits as u64)
        SmtBuf.putSlice(&out, &st, "))\n(declare-const p1 (_ BitVec ", start: 0, len: 31)
        SmtBuf.putU64(&out, &st, bits as u64)
        SmtBuf.putSlice(&out, &st, "))\n", start: 0, len: 3)
        if preLen > 0 {
            SmtBuf.putSlice(&out, &st, precondSmt, start: 0, len: preLen)
            SmtBuf.putB(&out, &st, '\n')
        }
    }
}
