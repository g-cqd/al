mod al.bootstrap.emit.llvm_ir

/// Self-hosted SoA SSA-IR (`SsaIR`) -> portable LLVM IR (`.ll`) emitter in pure `al`.
///
/// Lowers a register-independent `SsaIR` instruction stream directly into textual LLVM IR
/// (`define i64 @al_ir_entry() nounwind { ... }`), closing the pure-`al` 3-backend pipeline:
/// `SsaIR` -> `al_ir_emit_arm64` (ARM64) | `al_ir_emit_wasm` (WASM) | `al_ir_emit_llvm` (LLVM IR).
pub struct SelfHostLLVM {
    /// Returns `true` when `op` is a binary arithmetic/bitwise SSA opcode (`2..7`).
    pub fun is_binary_op(_ op: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (op >= 2 && op <= 7)
    } {
        op >= 2 && op <= 7
    }

    private fun emit_byte(mut out: Span<u8>, at pos: usize, _ b: u8) -> usize {
        if pos < out.len { out[pos] = b }
        pos + 1
    }

    private fun emit_u32_dec(mut out: Span<u8>, at pos: usize, _ value: u32) -> usize {
        if value == 0 { return SelfHostLLVM.emit_byte(mut out, at: pos, 48) }
        var p: usize = pos
        var div: u32 = 1_000_000_000
        var started: bool = false
        for div > 0 limit 10 {
            let digit: u32 = (value / div) % 10
            if digit != 0 || started {
                p = SelfHostLLVM.emit_byte(mut out, at: p, (48 + digit) as u8)
                started = true
            }
            div = div / 10
        }
        p
    }

    private fun emit_reg(mut out: Span<u8>, at pos: usize, _ r: u32) -> usize {
        var p: usize = SelfHostLLVM.emit_byte(mut out, at: pos, 37) // '%'
        p = SelfHostLLVM.emit_byte(mut out, at: p, 118)             // 'v'
        SelfHostLLVM.emit_u32_dec(mut out, at: p, r)
    }

    private fun emit_i64_sp(mut out: Span<u8>, at pos: usize) -> usize {
        var p: usize = SelfHostLLVM.emit_byte(mut out, at: pos, 105) // 'i'
        p = SelfHostLLVM.emit_byte(mut out, at: p, 54)               // '6'
        p = SelfHostLLVM.emit_byte(mut out, at: p, 52)               // '4'
        SelfHostLLVM.emit_byte(mut out, at: p, 32)                   // ' '
    }

    private fun emit_eq_sp(mut out: Span<u8>, at pos: usize) -> usize {
        var p: usize = SelfHostLLVM.emit_byte(mut out, at: pos, 32)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 61)
        SelfHostLLVM.emit_byte(mut out, at: p, 32)
    }

    private fun emit_op_name(mut out: Span<u8>, at pos: usize, _ op: u8) -> usize {
        var p: usize = pos
        if op == 2 {
            // "add "
            p = SelfHostLLVM.emit_byte(mut out, at: p, 97); p = SelfHostLLVM.emit_byte(mut out, at: p, 100)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 100); return SelfHostLLVM.emit_byte(mut out, at: p, 32)
        }
        if op == 3 {
            // "sub "
            p = SelfHostLLVM.emit_byte(mut out, at: p, 115); p = SelfHostLLVM.emit_byte(mut out, at: p, 117)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 98); return SelfHostLLVM.emit_byte(mut out, at: p, 32)
        }
        if op == 4 {
            // "mul "
            p = SelfHostLLVM.emit_byte(mut out, at: p, 109); p = SelfHostLLVM.emit_byte(mut out, at: p, 117)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 108); return SelfHostLLVM.emit_byte(mut out, at: p, 32)
        }
        if op == 5 {
            // "xor "
            p = SelfHostLLVM.emit_byte(mut out, at: p, 120); p = SelfHostLLVM.emit_byte(mut out, at: p, 111)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 114); return SelfHostLLVM.emit_byte(mut out, at: p, 32)
        }
        if op == 6 {
            // "and "
            p = SelfHostLLVM.emit_byte(mut out, at: p, 97); p = SelfHostLLVM.emit_byte(mut out, at: p, 110)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 100); return SelfHostLLVM.emit_byte(mut out, at: p, 32)
        }
        // "or "
        p = SelfHostLLVM.emit_byte(mut out, at: p, 111); p = SelfHostLLVM.emit_byte(mut out, at: p, 114)
        SelfHostLLVM.emit_byte(mut out, at: p, 32)
    }

    private fun emit_header(mut out: Span<u8>) -> usize {
        // "define i64 @al_ir_entry() nounwind {\nentry:\n" (44 bytes)
        var p: usize = 0
        p = SelfHostLLVM.emit_byte(mut out, at: p, 100); p = SelfHostLLVM.emit_byte(mut out, at: p, 101)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 102); p = SelfHostLLVM.emit_byte(mut out, at: p, 105)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 110); p = SelfHostLLVM.emit_byte(mut out, at: p, 101)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 32);  p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 64);  p = SelfHostLLVM.emit_byte(mut out, at: p, 97)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 108); p = SelfHostLLVM.emit_byte(mut out, at: p, 95)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 105); p = SelfHostLLVM.emit_byte(mut out, at: p, 114)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 95);  p = SelfHostLLVM.emit_byte(mut out, at: p, 101)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 110); p = SelfHostLLVM.emit_byte(mut out, at: p, 116)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 114); p = SelfHostLLVM.emit_byte(mut out, at: p, 121)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 40);  p = SelfHostLLVM.emit_byte(mut out, at: p, 41)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 32);  p = SelfHostLLVM.emit_byte(mut out, at: p, 123)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 10)
        // "entry:\n"
        p = SelfHostLLVM.emit_byte(mut out, at: p, 101); p = SelfHostLLVM.emit_byte(mut out, at: p, 110)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 116); p = SelfHostLLVM.emit_byte(mut out, at: p, 114)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 121); p = SelfHostLLVM.emit_byte(mut out, at: p, 58)
        SelfHostLLVM.emit_byte(mut out, at: p, 10)
    }

    private fun emit_inst(_ w: u64, mut out: Span<u8>, at pos: usize) -> usize {
        let op: u8 = SsaIR.op(w)
        let d: u32 = SsaIR.dst(w)
        let l: u32 = SsaIR.lhs(w)
        let r: u32 = SsaIR.rhs(w)
        var p: usize = SelfHostLLVM.emit_byte(mut out, at: pos, 32)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 32)
        if op == 1 {
            // "  %vD = add i64 0, IMM\n"
            p = SelfHostLLVM.emit_reg(mut out, at: p, d)
            p = SelfHostLLVM.emit_eq_sp(mut out, at: p)
            p = SelfHostLLVM.emit_op_name(mut out, at: p, 2)
            p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 48); p = SelfHostLLVM.emit_byte(mut out, at: p, 44)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 32)
            p = SelfHostLLVM.emit_u32_dec(mut out, at: p, SsaIR.imm20(w))
            return SelfHostLLVM.emit_byte(mut out, at: p, 10)
        }
        if SelfHostLLVM.is_binary_op(op) {
            p = SelfHostLLVM.emit_reg(mut out, at: p, d)
            p = SelfHostLLVM.emit_eq_sp(mut out, at: p)
            p = SelfHostLLVM.emit_op_name(mut out, at: p, op)
            p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
            p = SelfHostLLVM.emit_reg(mut out, at: p, l)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 44); p = SelfHostLLVM.emit_byte(mut out, at: p, 32)
            p = SelfHostLLVM.emit_reg(mut out, at: p, r)
            return SelfHostLLVM.emit_byte(mut out, at: p, 10)
        }
        if op == 8 {
            // "  %vD = add i64 %vL, 0\n"
            p = SelfHostLLVM.emit_reg(mut out, at: p, d)
            p = SelfHostLLVM.emit_eq_sp(mut out, at: p)
            p = SelfHostLLVM.emit_op_name(mut out, at: p, 2)
            p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
            p = SelfHostLLVM.emit_reg(mut out, at: p, l)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 44); p = SelfHostLLVM.emit_byte(mut out, at: p, 32)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 48)
            return SelfHostLLVM.emit_byte(mut out, at: p, 10)
        }
        if op == 9 {
            // "  ret i64 %vL\n"
            p = SelfHostLLVM.emit_byte(mut out, at: p, 114); p = SelfHostLLVM.emit_byte(mut out, at: p, 101)
            p = SelfHostLLVM.emit_byte(mut out, at: p, 116); p = SelfHostLLVM.emit_byte(mut out, at: p, 32)
            p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
            p = SelfHostLLVM.emit_reg(mut out, at: p, l)
            return SelfHostLLVM.emit_byte(mut out, at: p, 10)
        }
        pos
    }

    /// Lowers `insts[0..count)` into complete valid LLVM IR text in `out`; returns byte count.
    pub fun emit_llvm_ir(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
        if out.len < 64 { return 0 }
        var p: usize = SelfHostLLVM.emit_header(mut out)
        let hi: usize = count <= insts.len ? count : insts.len
        for i in 0..hi {
            p = SelfHostLLVM.emit_inst(insts[i], mut out, at: p)
        }
        p = SelfHostLLVM.emit_byte(mut out, at: p, 125) // '}'
        SelfHostLLVM.emit_byte(mut out, at: p, 10)
    }
}

/// Top-level C-ABI bootstrap entry point: lower `SsaIR` stream into portable LLVM IR text.
pub fun al_ir_emit_llvm(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
    SelfHostLLVM.emit_llvm_ir(insts, count: count, mut out)
}
