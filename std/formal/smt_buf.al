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

use al.std.core.byte_writer

/// Zero-allocation byte-buffer emitter for SMT-LIB2 query synthesis (`st[0] = pos, st[1] = overflow`),
/// backed by canonical [[CheckedByteWriter]].
pub struct SmtBuf: Sendable {
    /// Appends one byte into `out`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun putB(out: inout Span<u8>, st: inout Span<usize>, _ b: u8)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        var w = CheckedByteWriter.at(st[0], poisoned: st[1] != 0)
        let _ok: bool = w.putByte(&out, b)
        st[0] = w.len
        st[1] = w.poisoned ? 1 : 0
    }

    /// Appends `src[start..start+len)` into `out`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun putSlice(out: inout Span<u8>, st: inout Span<usize>, _ src: Span<u8>, start: usize, len: usize)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2 && start +% len <= src.count && len <= 65_536
    } {
        var w = CheckedByteWriter.at(st[0], poisoned: st[1] != 0)
        let _ok: bool = w.putRange(&out, src, start: start, count: len)
        st[0] = w.len
        st[1] = w.poisoned ? 1 : 0
    }

    /// Appends decimal unsigned integer `val` into `out`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun putU64(out: inout Span<u8>, st: inout Span<usize>, _ val: u64)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        var w = CheckedByteWriter.at(st[0], poisoned: st[1] != 0)
        let _ok: bool = w.putU64(&out, val)
        st[0] = w.len
        st[1] = w.poisoned ? 1 : 0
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

suite "al.std.formal.smt_buf — Zero-Alloc SMT-LIB2 Buffer Emitter" {
    test "emits QF_BV headers, constants, and latches sticky overflow cleanly" {
        var out = Span<u8>(stack: 128)
        var st: Span<usize> = [0, 0]
        SmtBuf.putHeader2Params(&out, &st, bits: 8, b"(assert true)", preLen: 13)
        SmtBuf.putBvConst(&out, &st, val: 255, bits: 8)
        // 46 + 1 + 31 + 1 + 3 + 13 + 1 + 11 = 107 bytes ("(_ bv255 8)" is 11 bytes)
        expect(st[1] == 0 && st[0] == 107 && out[0] == '(' && out[st[0] -% 1] == ')')

        var tiny = Span<u8>(stack: 4)
        var tst: Span<usize> = [0, 0]
        SmtBuf.putBvConst(&tiny, &tst, val: 42, bits: 8)
        expect(tst[1] == 1 && tst[0] <= 4)
    }
}
