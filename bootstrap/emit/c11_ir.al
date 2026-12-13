/// Pure-`al` multi-function C11 bootstrap backend (`SelfHostC11` / `al_ir_emit_c11`, Track 2 B4).
///
/// Compiles a packed multi-function `SsaIR` stream (`FN_BEGIN`, `PARAM`, `CONST`, arithmetic/bitwise,
/// comparisons, `SELECT`, `CALL`, `RET`) into `-std=c11 -Wall -Wextra -Werror`-clean C11 source code
/// (`int64_t al_fn_0(...)`, `int64_t al_fn_1(...)`, ...) for zero-Swift Stage-1 bootstrapping and
/// Wheeler Diverse Double-Compiling (DDC) cross-checks against the LLVM backend.
mod bootstrap.emit.c11_ir

use bootstrap.ir.ssa_ir

/// Pure-`al` C11 code generator operating over packed `SsaIR` streams.
pub struct SelfHostC11 {
    private fun emitByte(mut out: Span<u8>, at pos: usize, _ b: u8) -> usize {
        if pos < out.count {
            out[pos] = b
            return pos + 1
        }
        pos
    }

    private fun emitASCII(mut out: Span<u8>, at pos: usize, _ word: u64, len n: usize) -> usize {
        var p: usize = pos
        for i in 0..n {
            p = SelfHostC11.emitByte(mut out, at: p, ((word >> ((i * 8) as u64)) & 0xFF) as u8)
        }
        p
    }

    private fun emitU32Decision(mut out: Span<u8>, at pos: usize, _ v: u32) -> usize {
        if v == 0 { return SelfHostC11.emitByte(mut out, at: pos, 48) }
        var p: usize = pos
        var started: bool = false
        var div: u32 = 1_000_000
        for div > 0 limit 8 {
            let d: u32 = (v / div) % 10
            if d > 0 || started {
                p = SelfHostC11.emitByte(mut out, at: p, (48 + d) as u8)
                started = true
            }
            div = div / 10
        }
        p
    }

    private fun emitVirtualRegister(mut out: Span<u8>, at pos: usize, _ id: u32) -> usize {
        let p: usize = SelfHostC11.emitByte(mut out, at: pos, 118) // 'v'
        SelfHostC11.emitU32Decision(mut out, at: p, id)
    }

    private fun emitI64Declaration(mut out: Span<u8>, at pos: usize, _ d: u32) -> usize {
        // "  int64_t vD = "
        var p: usize = SelfHostC11.emitASCII(mut out, at: pos, 0x3436746E692020, len: 7)   // "  int64"
        p = SelfHostC11.emitASCII(mut out, at: p, 0x20745F, len: 3)                        // "_t "
        p = SelfHostC11.emitVirtualRegister(mut out, at: p, d)
        SelfHostC11.emitASCII(mut out, at: p, 0x203D20, len: 3)                            // " = "
    }

    private fun emitBinaryOpcode(mut out: Span<u8>, at pos: usize, _ op: u8) -> usize {
        switch op {
            case 2  { SelfHostC11.emitASCII(mut out, at: pos, 0x202B20, len: 3) }          // " + "
            case 3  { SelfHostC11.emitASCII(mut out, at: pos, 0x202D20, len: 3) }          // " - "
            case 4  { SelfHostC11.emitASCII(mut out, at: pos, 0x202A20, len: 3) }          // " * "
            case 5  { SelfHostC11.emitASCII(mut out, at: pos, 0x205E20, len: 3) }          // " ^ "
            case 6  { SelfHostC11.emitASCII(mut out, at: pos, 0x202620, len: 3) }          // " & "
            case 7  { SelfHostC11.emitASCII(mut out, at: pos, 0x207C20, len: 3) }          // " | "
            case 10 { SelfHostC11.emitASCII(mut out, at: pos, 0x203D3D20, len: 4) }        // " == "
            case 11 { SelfHostC11.emitASCII(mut out, at: pos, 0x203C20, len: 3) }          // " < "
            case 12 { SelfHostC11.emitASCII(mut out, at: pos, 0x203E20, len: 3) }          // " > "
            case 14 { SelfHostC11.emitASCII(mut out, at: pos, 0x203D2120, len: 4) }        // " != "
            default { SelfHostC11.emitASCII(mut out, at: pos, 0x203D3C20, len: 4) }        // " <= "
        }
    }

    private fun emitFunctionSignature(mut out: Span<u8>, at pos: usize, functionIdentifier: u32, argc: u32) -> usize {
        // "int64_t al_fn_N(int64_t p0, int64_t p1)" or "(void)"
        var p: usize = SelfHostC11.emitASCII(mut out, at: pos, 0x745F3436746E69, len: 7)   // "int64_t"
        p = SelfHostC11.emitASCII(mut out, at: p, 0x5F6E665F6C6120, len: 7)                // " al_fn_"
        p = SelfHostC11.emitU32Decision(mut out, at: p, functionIdentifier)
        p = SelfHostC11.emitByte(mut out, at: p, 40)                                       // '('
        if argc == 0 {
            p = SelfHostC11.emitASCII(mut out, at: p, 0x64696F76, len: 4)                  // "void"
        } else {
            for k in 0..(argc as usize) {
                if k > 0 { p = SelfHostC11.emitASCII(mut out, at: p, 0x202C, len: 2) }     // ", "
                p = SelfHostC11.emitASCII(mut out, at: p, 0x745F3436746E69, len: 7)        // "int64_t"
                p = SelfHostC11.emitASCII(mut out, at: p, 0x7020, len: 2)                  // " p"
                p = SelfHostC11.emitU32Decision(mut out, at: p, k as u32)
            }
        }
        SelfHostC11.emitByte(mut out, at: p, 41)                                           // ')'
    }

    private fun emitCallInstruction(_ w: u64, mut out: Span<u8>, at pos: usize) -> usize {
        let d: u32 = SsaIR.dst(w)
        let a0: u32 = SsaIR.lhs(w)
        let a1: u32 = SsaIR.rhs(w)
        let imm: u32 = SsaIR.imm20(w)
        let cid: u32 = imm & 0xFFFF
        let argc: u32 = (imm >> 16) & 0xF
        var p: usize = SelfHostC11.emitI64Declaration(mut out, at: pos, d)
        p = SelfHostC11.emitASCII(mut out, at: p, 0x5F6E665F6C61, len: 6)                  // "al_fn_"
        p = SelfHostC11.emitU32Decision(mut out, at: p, cid)
        p = SelfHostC11.emitByte(mut out, at: p, 40)
        if argc >= 1 { p = SelfHostC11.emitVirtualRegister(mut out, at: p, a0) }
        if argc >= 2 {
            p = SelfHostC11.emitASCII(mut out, at: p, 0x202C, len: 2)
            p = SelfHostC11.emitVirtualRegister(mut out, at: p, a1)
        }
        SelfHostC11.emitASCII(mut out, at: p, 0x0A3B29, len: 3)                            // ");\n"
    }

    private fun emitBodyInstruction(_ w: u64, mut out: Span<u8>, at pos: usize) -> usize {
        let op: u8 = SsaIR.op(w)
        let d: u32 = SsaIR.dst(w)
        let l: u32 = SsaIR.lhs(w)
        let r: u32 = SsaIR.rhs(w)
        if op == 1 {
            var p: usize = SelfHostC11.emitI64Declaration(mut out, at: pos, d)
            p = SelfHostC11.emitU32Decision(mut out, at: p, SsaIR.imm20(w))
            return SelfHostC11.emitASCII(mut out, at: p, 0x0A3B, len: 2)                   // ";\n"
        }
        if op == 17 {
            var p: usize = SelfHostC11.emitI64Declaration(mut out, at: pos, d)
            p = SelfHostC11.emitByte(mut out, at: p, 112)                                  // 'p'
            p = SelfHostC11.emitU32Decision(mut out, at: p, l)
            return SelfHostC11.emitASCII(mut out, at: p, 0x0A3B, len: 2)
        }
        if op == 18 { return SelfHostC11.emitCallInstruction(w, mut out, at: pos) }
        if op == 8 {
            var p: usize = SelfHostC11.emitI64Declaration(mut out, at: pos, d)
            p = SelfHostC11.emitVirtualRegister(mut out, at: p, l)
            return SelfHostC11.emitASCII(mut out, at: p, 0x0A3B, len: 2)
        }
        if op == 13 {
            var p: usize = SelfHostC11.emitI64Declaration(mut out, at: pos, d)
            p = SelfHostC11.emitVirtualRegister(mut out, at: p, SsaIR.imm20(w))
            p = SelfHostC11.emitASCII(mut out, at: p, 0x203F20, len: 3)                    // " ? "
            p = SelfHostC11.emitVirtualRegister(mut out, at: p, l)
            p = SelfHostC11.emitASCII(mut out, at: p, 0x203A20, len: 3)                    // " : "
            p = SelfHostC11.emitVirtualRegister(mut out, at: p, r)
            return SelfHostC11.emitASCII(mut out, at: p, 0x0A3B, len: 2)
        }
        if op == 9 {
            var p: usize = SelfHostC11.emitASCII(mut out, at: pos, 0x72757465722020, len: 7) // "  retur"
            p = SelfHostC11.emitASCII(mut out, at: p, 0x206E, len: 2)                      // "n "
            p = SelfHostC11.emitVirtualRegister(mut out, at: p, l)
            return SelfHostC11.emitASCII(mut out, at: p, 0x0A3B, len: 2)
        }
        var p: usize = SelfHostC11.emitI64Declaration(mut out, at: pos, d)
        p = SelfHostC11.emitVirtualRegister(mut out, at: p, l)
        p = SelfHostC11.emitBinaryOpcode(mut out, at: p, op)
        p = SelfHostC11.emitVirtualRegister(mut out, at: p, r)
        SelfHostC11.emitASCII(mut out, at: p, 0x0A3B, len: 2)
    }

    /// Emits complete, warning-free C11 source for a multi-function `SsaIR` stream into `out`.
    pub fun emitC11(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
        if out.count < 64 { return 0 }
        let hi: usize = count <= insts.count ? count : insts.count
        // "#include <stdint.h>\n"
        var p: usize = SelfHostC11.emitASCII(mut out, at: 0, 0x64756C636E6923, len: 7)     // "#includ"
        p = SelfHostC11.emitASCII(mut out, at: p, 0x6474733C2065, len: 6)                  // "e <std"
        p = SelfHostC11.emitASCII(mut out, at: p, 0x0A3E682E746E69, len: 7)                // "int.h>\n"
        // Forward declarations for all FN_BEGIN (16) functions
        for i in 0..hi {
            if SsaIR.op(insts[i]) == 16 {
                p = SelfHostC11.emitFunctionSignature(mut out, at: p, functionIdentifier: SsaIR.dst(insts[i]), argc: SsaIR.lhs(insts[i]))
                p = SelfHostC11.emitASCII(mut out, at: p, 0x0A3B, len: 2)
            }
        }
        var inFunction: bool = false
        for i in 0..hi {
            let w: u64 = insts[i]
            if SsaIR.op(w) == 16 {
                if inFunction { p = SelfHostC11.emitASCII(mut out, at: p, 0x0A7D, len: 2) }     // "}\n"
                p = SelfHostC11.emitFunctionSignature(mut out, at: p, functionIdentifier: SsaIR.dst(w), argc: SsaIR.lhs(w))
                p = SelfHostC11.emitASCII(mut out, at: p, 0x0A7B20, len: 3)                // " {\n"
                inFunction = true
            } else {
                p = SelfHostC11.emitBodyInstruction(w, mut out, at: p)
            }
        }
        if inFunction { p = SelfHostC11.emitASCII(mut out, at: p, 0x0A7D, len: 2) }
        p
    }
}

/// Exported pure-`al` C-ABI multi-function C11 emitter entrypoint compiled into `CAlBootstrap`.
pub fun al_ir_emit_c11(_ insts: Span<u64>, count: usize, mut out: Span<u8>) -> usize {
    SelfHostC11.emitC11(insts, count: count, mut out)
}
