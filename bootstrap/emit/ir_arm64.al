mod al.bootstrap.emit.ir_arm64

/// Self-hosted SoA SSA-IR (`SsaIR`) -> executable Apple Silicon AArch64 machine-code backend in pure `al`.
///
/// Lowers a register-allocated `SsaIR` instruction stream directly into 4-byte-aligned ARM64
/// instructions (`MOVZ`, `ADD`, `SUB`, `MUL`, `EOR`, `AND`, `ORR`, `MOV`, `RET`) ready for
/// live `MAP_JIT` execution or `SelfHostMachO` / `SelfHostElf64` object wrapping.
pub struct SsaArm64Backend {
    /// Encodes 64-bit `MOVZ Xd, #imm16` (`0xD2800000 | (imm16 << 5) | rd`).
    pub fun enc_movz64(_ rd: u32, _ imm16: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires rd < 32 && imm16 < 65536
        ensures  (result & 31) == rd
    } {
        0xD2800000 | ((imm16 & 0xFFFF) << 5) | (rd & 31)
    }

    /// Encodes 64-bit `ADD Xd, Xn, Xm` (`0x8B000000`).
    pub fun enc_add64(_ rd: u32, _ rn: u32, _ rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires rd < 32 && rn < 32 && rm < 32
        ensures  (result & 31) == rd
    } {
        0x8B000000 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31)
    }

    /// Encodes 64-bit `SUB Xd, Xn, Xm` (`0xCB000000`).
    pub fun enc_sub64(_ rd: u32, _ rn: u32, _ rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires rd < 32 && rn < 32 && rm < 32
        ensures  (result & 31) == rd
    } {
        0xCB000000 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31)
    }

    /// Encodes 64-bit `MUL Xd, Xn, Xm` (`0x9B007C00`).
    pub fun enc_mul64(_ rd: u32, _ rn: u32, _ rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires rd < 32 && rn < 32 && rm < 32
        ensures  (result & 31) == rd
    } {
        0x9B007C00 | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31)
    }

    /// Encodes 64-bit bitwise `EOR` (`0xCA000000`), `AND` (`0x8A000000`), or `ORR` (`0xAA000000`).
    pub fun enc_logic64(_ op: u8, _ rd: u32, _ rn: u32, _ rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires rd < 32 && rn < 32 && rm < 32
        ensures  (result & 31) == rd
    } {
        let base: u32 = op == 5 ? 0xCA000000 : (op == 6 ? 0x8A000000 : 0xAA000000)
        base | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31)
    }

    /// Encodes 64-bit `MOV Xd, Xm` (`ORR Xd, XZR, Xm`).
    pub fun enc_mov64(_ rd: u32, _ rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires rd < 32 && rm < 32
        ensures  (result & 31) == rd
    } {
        0xAA0003E0 | ((rm & 31) << 16) | (rd & 31)
    }

    private fun write_word(mut out: Span<u8>, at pos: usize, _ inst: u32) -> usize {
        if pos + 4 <= out.count {
            out[pos]     = (inst & 0xFF) as u8
            out[pos + 1] = ((inst >> 8) & 0xFF) as u8
            out[pos + 2] = ((inst >> 16) & 0xFF) as u8
            out[pos + 3] = ((inst >> 24) & 0xFF) as u8
        }
        pos + 4
    }

    private fun phys_of(_ vreg: u32, _ reg_map: Span<u32>) -> u32 {
        let idx: usize = vreg as usize
        if idx < reg_map.count && reg_map[idx] < 16 { return reg_map[idx] }
        vreg & 15
    }

    private fun emit_one(_ w: u64, _ reg_map: Span<u32>, mut out: Span<u8>, at pos: usize) -> usize {
        let op: u8 = SsaIR.op(w)
        let rd: u32 = SsaArm64Backend.phys_of(SsaIR.dst(w), reg_map)
        let rn: u32 = SsaArm64Backend.phys_of(SsaIR.lhs(w), reg_map)
        let rm: u32 = SsaArm64Backend.phys_of(SsaIR.rhs(w), reg_map)
        if op == 1 {
            return SsaArm64Backend.write_word(mut out, at: pos, SsaArm64Backend.enc_movz64(rd, SsaIR.imm20(w) & 0xFFFF))
        }
        if op == 2 { return SsaArm64Backend.write_word(mut out, at: pos, SsaArm64Backend.enc_add64(rd, rn, rm)) }
        if op == 3 { return SsaArm64Backend.write_word(mut out, at: pos, SsaArm64Backend.enc_sub64(rd, rn, rm)) }
        if op == 4 { return SsaArm64Backend.write_word(mut out, at: pos, SsaArm64Backend.enc_mul64(rd, rn, rm)) }
        if op >= 5 && op <= 7 {
            return SsaArm64Backend.write_word(mut out, at: pos, SsaArm64Backend.enc_logic64(op, rd, rn, rm))
        }
        if op == 8 { return SsaArm64Backend.write_word(mut out, at: pos, SsaArm64Backend.enc_mov64(rd, rn)) }
        if op == 9 {
            var p: usize = pos
            if rn != 0 { p = SsaArm64Backend.write_word(mut out, at: p, SsaArm64Backend.enc_mov64(0, rn)) }
            return SsaArm64Backend.write_word(mut out, at: p, 0xD65F03C0) // RET
        }
        pos
    }

    /// Lowers `insts[0..count)` using `reg_map` directly into executable ARM64 bytes in `out`.
    pub fun emit_arm64(
        _ insts: Span<u64>,
        count: usize,
        _ reg_map: Span<u32>,
        mut out: Span<u8>
    ) -> usize {
        let hi: usize = count <= insts.count ? count : insts.count
        var p: usize = 0
        for i in 0..hi {
            p = SsaArm64Backend.emit_one(insts[i], reg_map, mut out, at: p)
        }
        p
    }
}

/// Top-level C-ABI bootstrap entry point: lower register-allocated `SsaIR` directly to ARM64 machine code.
pub fun al_ir_emit_arm64(
    _ insts: Span<u64>,
    count: usize,
    _ reg_map: Span<u32>,
    mut out: Span<u8>
) -> usize {
    SsaArm64Backend.emit_arm64(insts, count: count, reg_map, mut out)
}
