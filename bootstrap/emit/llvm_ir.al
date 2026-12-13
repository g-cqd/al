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

    /// Returns `true` when `op` is a comparison SSA opcode (`10..12`, `14..15`).
    pub fun is_cmp_op(_ op: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == ((op >= 10 && op <= 12) || op == 14 || op == 15)
    } {
        (op >= 10 && op <= 12) || op == 14 || op == 15
    }

    private fun emit_byte(mut out: Span<u8>, at pos: usize, _ b: u8) -> usize {
        if pos < out.count { out[pos] = b }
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

    private fun emit_ascii(mut out: Span<u8>, at pos: usize, _ word: u64, len n: usize) -> usize {
        var p: usize = pos
        for i in 0..n {
            p = SelfHostLLVM.emit_byte(mut out, at: p, ((word >> ((i * 8) as u64)) & 0xFF) as u8)
        }
        p
    }

    private fun emit_cmp_pred(mut out: Span<u8>, at pos: usize, _ op: u8) -> usize {
        if op == 10 { return SelfHostLLVM.emit_ascii(mut out, at: pos, 0x207165, len: 3) }      // "eq "
        if op == 11 { return SelfHostLLVM.emit_ascii(mut out, at: pos, 0x20746C73, len: 4) }    // "slt "
        if op == 12 { return SelfHostLLVM.emit_ascii(mut out, at: pos, 0x20746773, len: 4) }    // "sgt "
        if op == 14 { return SelfHostLLVM.emit_ascii(mut out, at: pos, 0x20656E, len: 3) }      // "ne "
        SelfHostLLVM.emit_ascii(mut out, at: pos, 0x20656C73, len: 4)                           // "sle "
    }

    private fun emit_cmp_inst(_ op: u8, _ d: u32, _ l: u32, _ r: u32, mut out: Span<u8>, at pos: usize) -> usize {
        // "  %cD = icmp <pred> i64 %vL, %vR\n  %vD = zext i1 %cD to i64\n"
        var p: usize = SelfHostLLVM.emit_ascii(mut out, at: pos, 0x6325, len: 2)                // "%c"
        p = SelfHostLLVM.emit_u32_dec(mut out, at: p, d)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x20706D6369203D20, len: 8)                 // " = icmp "
        p = SelfHostLLVM.emit_cmp_pred(mut out, at: p, op)
        p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
        p = SelfHostLLVM.emit_reg(mut out, at: p, l)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x202C, len: 2)                             // ", "
        p = SelfHostLLVM.emit_reg(mut out, at: p, r)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x20200A, len: 3)                           // "\n  "
        p = SelfHostLLVM.emit_reg(mut out, at: p, d)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x207478657A203D20, len: 8)                 // " = zext "
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x6325203169, len: 5)                       // "i1 %c"
        p = SelfHostLLVM.emit_u32_dec(mut out, at: p, d)
        SelfHostLLVM.emit_ascii(mut out, at: p, 0x0A343669206F7420, len: 8)                     // " to i64\n"
    }

    private fun emit_select_inst(_ d: u32, _ c: u32, _ l: u32, _ r: u32, mut out: Span<u8>, at pos: usize) -> usize {
        // "  %cD = icmp ne i64 %vC, 0\n  %vD = select i1 %cD, i64 %vL, i64 %vR\n"
        var p: usize = SelfHostLLVM.emit_ascii(mut out, at: pos, 0x6325, len: 2)                // "%c"
        p = SelfHostLLVM.emit_u32_dec(mut out, at: p, d)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x20706D6369203D20, len: 8)                 // " = icmp "
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x2034366920656E, len: 7)                   // "ne i64 "
        p = SelfHostLLVM.emit_reg(mut out, at: p, c)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x20200A30202C, len: 6)                     // ", 0\n  "
        p = SelfHostLLVM.emit_reg(mut out, at: p, d)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x63656C6573203D20, len: 8)                 // " = selec"
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x63252031692074, len: 7)                   // "t i1 %c"
        p = SelfHostLLVM.emit_u32_dec(mut out, at: p, d)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x20343669202C, len: 6)                     // ", i64 "
        p = SelfHostLLVM.emit_reg(mut out, at: p, l)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x20343669202C, len: 6)                     // ", i64 "
        p = SelfHostLLVM.emit_reg(mut out, at: p, r)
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
        if SelfHostLLVM.is_cmp_op(op) {
            return SelfHostLLVM.emit_cmp_inst(op, d, l, r, mut out, at: p)
        }
        if op == 13 {
            return SelfHostLLVM.emit_select_inst(d, SsaIR.imm20(w), l, r, mut out, at: p)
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

    private fun emit_fn_header(mut out: Span<u8>, at pos: usize, fn_id: u32, argc: u32) -> usize {
        // "define i64 @al_fn_N(i64 %p0, i64 %p1) {\nentry:\n"
        var p: usize = SelfHostLLVM.emit_ascii(mut out, at: pos, 0x20656E69666564, len: 7)      // "define "
        p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x5F6E665F6C6140, len: 7)                   // "@al_fn_"
        p = SelfHostLLVM.emit_u32_dec(mut out, at: p, fn_id)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 40)
        for k in 0..(argc as usize) {
            if k > 0 { p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x202C, len: 2) }
            p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
            p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x7025, len: 2)                         // "%p"
            p = SelfHostLLVM.emit_u32_dec(mut out, at: p, k as u32)
        }
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x0A7B2029, len: 4)                         // ") {\n"
        SelfHostLLVM.emit_ascii(mut out, at: p, 0x0A3A7972746E65, len: 7)                       // "entry:\n"
    }

    private fun emit_param_or_call(_ w: u64, mut out: Span<u8>, at pos: usize) -> usize {
        let op: u8 = SsaIR.op(w)
        let d: u32 = SsaIR.dst(w)
        let l: u32 = SsaIR.lhs(w)
        if op == 17 {
            var p: usize = SelfHostLLVM.emit_reg(mut out, at: pos, d)
            p = SelfHostLLVM.emit_eq_sp(mut out, at: p)
            p = SelfHostLLVM.emit_op_name(mut out, at: p, 2)
            p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
            p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x7025, len: 2)
            p = SelfHostLLVM.emit_u32_dec(mut out, at: p, l)
            return SelfHostLLVM.emit_ascii(mut out, at: p, 0x0A30202C, len: 4)                  // ", 0\n"
        }
        let imm: u32 = SsaIR.imm20(w)
        let cid: u32 = imm & 0xFFFF
        let argc: u32 = (imm >> 16) & 0xF
        var p: usize = SelfHostLLVM.emit_reg(mut out, at: pos, d)
        p = SelfHostLLVM.emit_eq_sp(mut out, at: p)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x206C6C6163, len: 5)                       // "call "
        p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
        p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x5F6E665F6C6140, len: 7)                   // "@al_fn_"
        p = SelfHostLLVM.emit_u32_dec(mut out, at: p, cid)
        p = SelfHostLLVM.emit_byte(mut out, at: p, 40)
        if argc >= 1 {
            p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
            p = SelfHostLLVM.emit_reg(mut out, at: p, l)
        }
        if argc >= 2 {
            p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x202C, len: 2)
            p = SelfHostLLVM.emit_i64_sp(mut out, at: p)
            p = SelfHostLLVM.emit_reg(mut out, at: p, SsaIR.rhs(w))
        }
        SelfHostLLVM.emit_ascii(mut out, at: p, 0x0A29, len: 2)                                 // ")\n"
    }

    /// Lowers a multi-function `SsaIR` stream (`FN_BEGIN`/`PARAM`/`CALL`) into valid LLVM IR text.
    pub fun emit_llvm_module(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
        if out.count < 64 { return 0 }
        let hi: usize = count <= insts.count ? count : insts.count
        var p: usize = 0
        var in_fn: bool = false
        for i in 0..hi {
            let w: u64 = insts[i]
            let op: u8 = SsaIR.op(w)
            if op == 16 {
                if in_fn { p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x0A7D, len: 2) }
                p = SelfHostLLVM.emit_fn_header(mut out, at: p, fn_id: SsaIR.dst(w), argc: SsaIR.lhs(w))
                in_fn = true
            } else if op == 17 || op == 18 {
                p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x2020, len: 2)
                p = SelfHostLLVM.emit_param_or_call(w, mut out, at: p)
            } else {
                p = SelfHostLLVM.emit_inst(w, mut out, at: p)
            }
        }
        if in_fn { p = SelfHostLLVM.emit_ascii(mut out, at: p, 0x0A7D, len: 2) }
        p
    }

    /// Lowers `insts[0..count)` into complete valid LLVM IR text in `out`; returns byte count.
    pub fun emit_llvm_ir(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
        if out.count < 64 { return 0 }
        var p: usize = SelfHostLLVM.emit_header(mut out)
        let hi: usize = count <= insts.count ? count : insts.count
        for i in 0..hi {
            p = SelfHostLLVM.emit_inst(insts[i], mut out, at: p)
        }
        p = SelfHostLLVM.emit_byte(mut out, at: p, 125) // '}'
        SelfHostLLVM.emit_byte(mut out, at: p, 10)
    }
}

/// Top-level C-ABI bootstrap entry point: lower multi-function `SsaIR` into LLVM IR text.
pub fun al_ir_emit_llvm_module(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
    SelfHostLLVM.emit_llvm_module(insts, count: count, mut out)
}

/// Top-level C-ABI bootstrap entry point: lower `SsaIR` stream into portable LLVM IR text.
pub fun al_ir_emit_llvm(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
    SelfHostLLVM.emit_llvm_ir(insts, count: count, mut out)
}
