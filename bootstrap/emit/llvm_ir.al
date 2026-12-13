mod al.bootstrap.emit.llvm_ir

/// Self-hosted SoA SSA-IR (`SsaIR`) -> portable LLVM IR (`.ll`) emitter in pure `al`.
///
/// Lowers a register-independent `SsaIR` instruction stream directly into textual LLVM IR
/// (`define i64 @al_ir_entry() nounwind { ... }`), closing the pure-`al` 3-backend pipeline:
/// `SsaIR` -> `al_ir_emit_arm64` (ARM64) | `al_ir_emit_wasm` (WASM) | `al_ir_emit_llvm` (LLVM IR).
pub struct SelfHostLLVM {
    /// Returns `true` when `op` is a binary arithmetic/bitwise SSA opcode (`2..7`).
    pub fun isBinaryOpcode(_ op: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (op >= 2 && op <= 7)
    } {
        op >= 2 && op <= 7
    }

    /// Returns `true` when `op` is a comparison SSA opcode (`10..12`, `14..15`).
    pub fun isCmpOpcode(_ op: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == ((op >= 10 && op <= 12) || op == 14 || op == 15)
    } {
        (op >= 10 && op <= 12) || op == 14 || op == 15
    }

    private fun emitByte(mut out: Span<u8>, at pos: usize, _ b: u8) -> usize {
        if pos < out.count { out[pos] = b }
        pos + 1
    }

    private fun emitU32Decision(mut out: Span<u8>, at pos: usize, _ value: u32) -> usize {
        if value == 0 { return SelfHostLLVM.emitByte(mut out, at: pos, 48) }
        var p: usize = pos
        var div: u32 = 1_000_000_000
        var started: bool = false
        for div > 0 limit 10 {
            let digit: u32 = (value / div) % 10
            if digit != 0 || started {
                p = SelfHostLLVM.emitByte(mut out, at: p, (48 + digit) as u8)
                started = true
            }
            div = div / 10
        }
        p
    }

    private fun emitRegister(mut out: Span<u8>, at pos: usize, _ r: u32) -> usize {
        var p: usize = SelfHostLLVM.emitByte(mut out, at: pos, 37) // '%'
        p = SelfHostLLVM.emitByte(mut out, at: p, 118)             // 'v'
        SelfHostLLVM.emitU32Decision(mut out, at: p, r)
    }

    private fun emitI64Sp(mut out: Span<u8>, at pos: usize) -> usize {
        var p: usize = SelfHostLLVM.emitByte(mut out, at: pos, 105) // 'i'
        p = SelfHostLLVM.emitByte(mut out, at: p, 54)               // '6'
        p = SelfHostLLVM.emitByte(mut out, at: p, 52)               // '4'
        SelfHostLLVM.emitByte(mut out, at: p, 32)                   // ' '
    }

    private fun emitEqualsSp(mut out: Span<u8>, at pos: usize) -> usize {
        var p: usize = SelfHostLLVM.emitByte(mut out, at: pos, 32)
        p = SelfHostLLVM.emitByte(mut out, at: p, 61)
        SelfHostLLVM.emitByte(mut out, at: p, 32)
    }

    private fun emitOpcodeName(mut out: Span<u8>, at pos: usize, _ op: u8) -> usize {
        var p: usize = pos
        if op == 2 {
            // "add "
            p = SelfHostLLVM.emitByte(mut out, at: p, 97); p = SelfHostLLVM.emitByte(mut out, at: p, 100)
            p = SelfHostLLVM.emitByte(mut out, at: p, 100); return SelfHostLLVM.emitByte(mut out, at: p, 32)
        }
        if op == 3 {
            // "sub "
            p = SelfHostLLVM.emitByte(mut out, at: p, 115); p = SelfHostLLVM.emitByte(mut out, at: p, 117)
            p = SelfHostLLVM.emitByte(mut out, at: p, 98); return SelfHostLLVM.emitByte(mut out, at: p, 32)
        }
        if op == 4 {
            // "mul "
            p = SelfHostLLVM.emitByte(mut out, at: p, 109); p = SelfHostLLVM.emitByte(mut out, at: p, 117)
            p = SelfHostLLVM.emitByte(mut out, at: p, 108); return SelfHostLLVM.emitByte(mut out, at: p, 32)
        }
        if op == 5 {
            // "xor "
            p = SelfHostLLVM.emitByte(mut out, at: p, 120); p = SelfHostLLVM.emitByte(mut out, at: p, 111)
            p = SelfHostLLVM.emitByte(mut out, at: p, 114); return SelfHostLLVM.emitByte(mut out, at: p, 32)
        }
        if op == 6 {
            // "and "
            p = SelfHostLLVM.emitByte(mut out, at: p, 97); p = SelfHostLLVM.emitByte(mut out, at: p, 110)
            p = SelfHostLLVM.emitByte(mut out, at: p, 100); return SelfHostLLVM.emitByte(mut out, at: p, 32)
        }
        // "or "
        p = SelfHostLLVM.emitByte(mut out, at: p, 111); p = SelfHostLLVM.emitByte(mut out, at: p, 114)
        SelfHostLLVM.emitByte(mut out, at: p, 32)
    }

    private fun emitHeader(mut out: Span<u8>) -> usize {
        // "define i64 @al_ir_entry() nounwind {\nentry:\n" (44 bytes)
        var p: usize = 0
        p = SelfHostLLVM.emitByte(mut out, at: p, 100); p = SelfHostLLVM.emitByte(mut out, at: p, 101)
        p = SelfHostLLVM.emitByte(mut out, at: p, 102); p = SelfHostLLVM.emitByte(mut out, at: p, 105)
        p = SelfHostLLVM.emitByte(mut out, at: p, 110); p = SelfHostLLVM.emitByte(mut out, at: p, 101)
        p = SelfHostLLVM.emitByte(mut out, at: p, 32);  p = SelfHostLLVM.emitI64Sp(mut out, at: p)
        p = SelfHostLLVM.emitByte(mut out, at: p, 64);  p = SelfHostLLVM.emitByte(mut out, at: p, 97)
        p = SelfHostLLVM.emitByte(mut out, at: p, 108); p = SelfHostLLVM.emitByte(mut out, at: p, 95)
        p = SelfHostLLVM.emitByte(mut out, at: p, 105); p = SelfHostLLVM.emitByte(mut out, at: p, 114)
        p = SelfHostLLVM.emitByte(mut out, at: p, 95);  p = SelfHostLLVM.emitByte(mut out, at: p, 101)
        p = SelfHostLLVM.emitByte(mut out, at: p, 110); p = SelfHostLLVM.emitByte(mut out, at: p, 116)
        p = SelfHostLLVM.emitByte(mut out, at: p, 114); p = SelfHostLLVM.emitByte(mut out, at: p, 121)
        p = SelfHostLLVM.emitByte(mut out, at: p, 40);  p = SelfHostLLVM.emitByte(mut out, at: p, 41)
        p = SelfHostLLVM.emitByte(mut out, at: p, 32);  p = SelfHostLLVM.emitByte(mut out, at: p, 123)
        p = SelfHostLLVM.emitByte(mut out, at: p, 10)
        // "entry:\n"
        p = SelfHostLLVM.emitByte(mut out, at: p, 101); p = SelfHostLLVM.emitByte(mut out, at: p, 110)
        p = SelfHostLLVM.emitByte(mut out, at: p, 116); p = SelfHostLLVM.emitByte(mut out, at: p, 114)
        p = SelfHostLLVM.emitByte(mut out, at: p, 121); p = SelfHostLLVM.emitByte(mut out, at: p, 58)
        SelfHostLLVM.emitByte(mut out, at: p, 10)
    }

    private fun emitASCII(mut out: Span<u8>, at pos: usize, _ word: u64, len n: usize) -> usize {
        var p: usize = pos
        for i in 0..n {
            p = SelfHostLLVM.emitByte(mut out, at: p, ((word >> ((i * 8) as u64)) & 0xFF) as u8)
        }
        p
    }

    private fun emitCmpPred(mut out: Span<u8>, at pos: usize, _ op: u8) -> usize {
        if op == 10 { return SelfHostLLVM.emitASCII(mut out, at: pos, 0x207165, len: 3) }      // "eq "
        if op == 11 { return SelfHostLLVM.emitASCII(mut out, at: pos, 0x20746C73, len: 4) }    // "slt "
        if op == 12 { return SelfHostLLVM.emitASCII(mut out, at: pos, 0x20746773, len: 4) }    // "sgt "
        if op == 14 { return SelfHostLLVM.emitASCII(mut out, at: pos, 0x20656E, len: 3) }      // "ne "
        SelfHostLLVM.emitASCII(mut out, at: pos, 0x20656C73, len: 4)                           // "sle "
    }

    private fun emitCmpInstruction(_ op: u8, _ d: u32, _ l: u32, _ r: u32, mut out: Span<u8>, at pos: usize) -> usize {
        // "  %cD = icmp <pred> i64 %vL, %vR\n  %vD = zext i1 %cD to i64\n"
        var p: usize = SelfHostLLVM.emitASCII(mut out, at: pos, 0x6325, len: 2)                // "%c"
        p = SelfHostLLVM.emitU32Decision(mut out, at: p, d)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x20706D6369203D20, len: 8)                 // " = icmp "
        p = SelfHostLLVM.emitCmpPred(mut out, at: p, op)
        p = SelfHostLLVM.emitI64Sp(mut out, at: p)
        p = SelfHostLLVM.emitRegister(mut out, at: p, l)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x202C, len: 2)                             // ", "
        p = SelfHostLLVM.emitRegister(mut out, at: p, r)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x20200A, len: 3)                           // "\n  "
        p = SelfHostLLVM.emitRegister(mut out, at: p, d)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x207478657A203D20, len: 8)                 // " = zext "
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x6325203169, len: 5)                       // "i1 %c"
        p = SelfHostLLVM.emitU32Decision(mut out, at: p, d)
        SelfHostLLVM.emitASCII(mut out, at: p, 0x0A343669206F7420, len: 8)                     // " to i64\n"
    }

    private fun emitSelectInstruction(_ d: u32, _ c: u32, _ l: u32, _ r: u32, mut out: Span<u8>, at pos: usize) -> usize {
        // "  %cD = icmp ne i64 %vC, 0\n  %vD = select i1 %cD, i64 %vL, i64 %vR\n"
        var p: usize = SelfHostLLVM.emitASCII(mut out, at: pos, 0x6325, len: 2)                // "%c"
        p = SelfHostLLVM.emitU32Decision(mut out, at: p, d)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x20706D6369203D20, len: 8)                 // " = icmp "
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x2034366920656E, len: 7)                   // "ne i64 "
        p = SelfHostLLVM.emitRegister(mut out, at: p, c)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x20200A30202C, len: 6)                     // ", 0\n  "
        p = SelfHostLLVM.emitRegister(mut out, at: p, d)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x63656C6573203D20, len: 8)                 // " = selec"
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x63252031692074, len: 7)                   // "t i1 %c"
        p = SelfHostLLVM.emitU32Decision(mut out, at: p, d)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x20343669202C, len: 6)                     // ", i64 "
        p = SelfHostLLVM.emitRegister(mut out, at: p, l)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x20343669202C, len: 6)                     // ", i64 "
        p = SelfHostLLVM.emitRegister(mut out, at: p, r)
        SelfHostLLVM.emitByte(mut out, at: p, 10)
    }

    private fun emitInstruction(_ w: u64, mut out: Span<u8>, at pos: usize) -> usize {
        let op: u8 = SsaIR.op(w)
        let d: u32 = SsaIR.dst(w)
        let l: u32 = SsaIR.lhs(w)
        let r: u32 = SsaIR.rhs(w)
        var p: usize = SelfHostLLVM.emitByte(mut out, at: pos, 32)
        p = SelfHostLLVM.emitByte(mut out, at: p, 32)
        if op == 1 {
            // "  %vD = add i64 0, IMM\n"
            p = SelfHostLLVM.emitRegister(mut out, at: p, d)
            p = SelfHostLLVM.emitEqualsSp(mut out, at: p)
            p = SelfHostLLVM.emitOpcodeName(mut out, at: p, 2)
            p = SelfHostLLVM.emitI64Sp(mut out, at: p)
            p = SelfHostLLVM.emitByte(mut out, at: p, 48); p = SelfHostLLVM.emitByte(mut out, at: p, 44)
            p = SelfHostLLVM.emitByte(mut out, at: p, 32)
            p = SelfHostLLVM.emitU32Decision(mut out, at: p, SsaIR.imm20(w))
            return SelfHostLLVM.emitByte(mut out, at: p, 10)
        }
        if SelfHostLLVM.isBinaryOpcode(op) {
            p = SelfHostLLVM.emitRegister(mut out, at: p, d)
            p = SelfHostLLVM.emitEqualsSp(mut out, at: p)
            p = SelfHostLLVM.emitOpcodeName(mut out, at: p, op)
            p = SelfHostLLVM.emitI64Sp(mut out, at: p)
            p = SelfHostLLVM.emitRegister(mut out, at: p, l)
            p = SelfHostLLVM.emitByte(mut out, at: p, 44); p = SelfHostLLVM.emitByte(mut out, at: p, 32)
            p = SelfHostLLVM.emitRegister(mut out, at: p, r)
            return SelfHostLLVM.emitByte(mut out, at: p, 10)
        }
        if op == 8 {
            // "  %vD = add i64 %vL, 0\n"
            p = SelfHostLLVM.emitRegister(mut out, at: p, d)
            p = SelfHostLLVM.emitEqualsSp(mut out, at: p)
            p = SelfHostLLVM.emitOpcodeName(mut out, at: p, 2)
            p = SelfHostLLVM.emitI64Sp(mut out, at: p)
            p = SelfHostLLVM.emitRegister(mut out, at: p, l)
            p = SelfHostLLVM.emitByte(mut out, at: p, 44); p = SelfHostLLVM.emitByte(mut out, at: p, 32)
            p = SelfHostLLVM.emitByte(mut out, at: p, 48)
            return SelfHostLLVM.emitByte(mut out, at: p, 10)
        }
        if SelfHostLLVM.isCmpOpcode(op) {
            return SelfHostLLVM.emitCmpInstruction(op, d, l, r, mut out, at: p)
        }
        if op == 13 {
            return SelfHostLLVM.emitSelectInstruction(d, SsaIR.imm20(w), l, r, mut out, at: p)
        }
        if op == 9 {
            // "  ret i64 %vL\n"
            p = SelfHostLLVM.emitByte(mut out, at: p, 114); p = SelfHostLLVM.emitByte(mut out, at: p, 101)
            p = SelfHostLLVM.emitByte(mut out, at: p, 116); p = SelfHostLLVM.emitByte(mut out, at: p, 32)
            p = SelfHostLLVM.emitI64Sp(mut out, at: p)
            p = SelfHostLLVM.emitRegister(mut out, at: p, l)
            return SelfHostLLVM.emitByte(mut out, at: p, 10)
        }
        pos
    }

    private fun emitFunctionHeader(mut out: Span<u8>, at pos: usize, functionIdentifier: u32, argc: u32) -> usize {
        // "define i64 @al_fn_N(i64 %p0, i64 %p1) {\nentry:\n"
        var p: usize = SelfHostLLVM.emitASCII(mut out, at: pos, 0x20656E69666564, len: 7)      // "define "
        p = SelfHostLLVM.emitI64Sp(mut out, at: p)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x5F6E665F6C6140, len: 7)                   // "@al_fn_"
        p = SelfHostLLVM.emitU32Decision(mut out, at: p, functionIdentifier)
        p = SelfHostLLVM.emitByte(mut out, at: p, 40)
        for k in 0..(argc as usize) {
            if k > 0 { p = SelfHostLLVM.emitASCII(mut out, at: p, 0x202C, len: 2) }
            p = SelfHostLLVM.emitI64Sp(mut out, at: p)
            p = SelfHostLLVM.emitASCII(mut out, at: p, 0x7025, len: 2)                         // "%p"
            p = SelfHostLLVM.emitU32Decision(mut out, at: p, k as u32)
        }
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x0A7B2029, len: 4)                         // ") {\n"
        SelfHostLLVM.emitASCII(mut out, at: p, 0x0A3A7972746E65, len: 7)                       // "entry:\n"
    }

    private fun emitParameterOrCall(_ w: u64, mut out: Span<u8>, at pos: usize) -> usize {
        let op: u8 = SsaIR.op(w)
        let d: u32 = SsaIR.dst(w)
        let l: u32 = SsaIR.lhs(w)
        if op == 17 {
            var p: usize = SelfHostLLVM.emitRegister(mut out, at: pos, d)
            p = SelfHostLLVM.emitEqualsSp(mut out, at: p)
            p = SelfHostLLVM.emitOpcodeName(mut out, at: p, 2)
            p = SelfHostLLVM.emitI64Sp(mut out, at: p)
            p = SelfHostLLVM.emitASCII(mut out, at: p, 0x7025, len: 2)
            p = SelfHostLLVM.emitU32Decision(mut out, at: p, l)
            return SelfHostLLVM.emitASCII(mut out, at: p, 0x0A30202C, len: 4)                  // ", 0\n"
        }
        let imm: u32 = SsaIR.imm20(w)
        let cid: u32 = imm & 0xFFFF
        let argc: u32 = (imm >> 16) & 0xF
        var p: usize = SelfHostLLVM.emitRegister(mut out, at: pos, d)
        p = SelfHostLLVM.emitEqualsSp(mut out, at: p)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x206C6C6163, len: 5)                       // "call "
        p = SelfHostLLVM.emitI64Sp(mut out, at: p)
        p = SelfHostLLVM.emitASCII(mut out, at: p, 0x5F6E665F6C6140, len: 7)                   // "@al_fn_"
        p = SelfHostLLVM.emitU32Decision(mut out, at: p, cid)
        p = SelfHostLLVM.emitByte(mut out, at: p, 40)
        if argc >= 1 {
            p = SelfHostLLVM.emitI64Sp(mut out, at: p)
            p = SelfHostLLVM.emitRegister(mut out, at: p, l)
        }
        if argc >= 2 {
            p = SelfHostLLVM.emitASCII(mut out, at: p, 0x202C, len: 2)
            p = SelfHostLLVM.emitI64Sp(mut out, at: p)
            p = SelfHostLLVM.emitRegister(mut out, at: p, SsaIR.rhs(w))
        }
        SelfHostLLVM.emitASCII(mut out, at: p, 0x0A29, len: 2)                                 // ")\n"
    }

    /// Lowers a multi-function `SsaIR` stream (`FN_BEGIN`/`PARAM`/`CALL`) into valid LLVM IR text.
    pub fun emitLLVMModule(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
        if out.count < 64 { return 0 }
        let hi: usize = count <= insts.count ? count : insts.count
        var p: usize = 0
        var inFunction: bool = false
        for i in 0..hi {
            let w: u64 = insts[i]
            let op: u8 = SsaIR.op(w)
            if op == 16 {
                if inFunction { p = SelfHostLLVM.emitASCII(mut out, at: p, 0x0A7D, len: 2) }
                p = SelfHostLLVM.emitFunctionHeader(mut out, at: p, functionIdentifier: SsaIR.dst(w), argc: SsaIR.lhs(w))
                inFunction = true
            } else if op == 17 || op == 18 {
                p = SelfHostLLVM.emitASCII(mut out, at: p, 0x2020, len: 2)
                p = SelfHostLLVM.emitParameterOrCall(w, mut out, at: p)
            } else {
                p = SelfHostLLVM.emitInstruction(w, mut out, at: p)
            }
        }
        if inFunction { p = SelfHostLLVM.emitASCII(mut out, at: p, 0x0A7D, len: 2) }
        p
    }

    /// Lowers `insts[0..count)` into complete valid LLVM IR text in `out`; returns byte count.
    pub fun emitLLVMIR(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
        if out.count < 64 { return 0 }
        var p: usize = SelfHostLLVM.emitHeader(mut out)
        let hi: usize = count <= insts.count ? count : insts.count
        for i in 0..hi {
            p = SelfHostLLVM.emitInstruction(insts[i], mut out, at: p)
        }
        p = SelfHostLLVM.emitByte(mut out, at: p, 125) // '}'
        SelfHostLLVM.emitByte(mut out, at: p, 10)
    }
}

/// Top-level C-ABI bootstrap entry point: lower multi-function `SsaIR` into LLVM IR text.
pub fun al_ir_emit_llvm_module(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
    SelfHostLLVM.emitLLVMModule(insts, count: count, mut out)
}

/// Top-level C-ABI bootstrap entry point: lower `SsaIR` stream into portable LLVM IR text.
pub fun al_ir_emit_llvm(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
    SelfHostLLVM.emitLLVMIR(insts, count: count, mut out)
}
