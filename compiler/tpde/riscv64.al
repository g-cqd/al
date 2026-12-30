/// C11-Seed-Safe Pure-`al` Single-Pass RISC-V 64 (`RV64GC + Zbb`) Machine-Code Encoder (`compiler/tpde/riscv64.al`, `t708`).
///
/// Zero `al.std.*` imports (`W0207`-clean), zero heap allocations (`no_alloc`, `no_recursion`),
/// zero `pub static let`, zero `Span = [...]` literals. Encodings verified against LLVM 23 `llvm-mc`/`llvm-objdump`.
proven mod compiler.tpde.riscv64

use compiler.tpde.arm64

/// Pure-`al` single-pass RV64GC + Zbb encoder & flat-IR lowerer for `compiler/tpde/`.
pub struct TpdeRiscv64Enc {
    private static fun push(_ word: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p >= code.count { return false }
        code[p] = word
        pos[0] = p +% 1
        true
    }

    /// Encodes a 32-bit RV64 R-type instruction (`funct7<<25 | rs2<<20 | rs1<<15 | funct3<<12 | rd<<7 | opcode`).
    pub static fun encR(funct7: u32, rs2: u32, rs1: u32, funct3: u32, rd: u32, opcode: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result & 0x7F) == (opcode & 0x7F) && ((result >> 7) & 31) == (rd & 31)
        ensures ((result >> 12) & 7) == (funct3 & 7) && ((result >> 15) & 31) == (rs1 & 31)
        ensures ((result >> 20) & 31) == (rs2 & 31) && ((result >> 25) & 0x7F) == (funct7 & 0x7F)
    } {
        ((funct7 & 0x7F) << 25) +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% ((funct3 & 7) << 12) +% ((rd & 31) << 7) +% (opcode & 0x7F)
    }

    /// Encodes a 32-bit RV64 I-type instruction (`imm12<<20 | rs1<<15 | funct3<<12 | rd<<7 | opcode`).
    pub static fun encI(imm12: u32, rs1: u32, funct3: u32, rd: u32, opcode: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result & 0x7F) == (opcode & 0x7F) && ((result >> 7) & 31) == (rd & 31)
        ensures ((result >> 12) & 7) == (funct3 & 7) && ((result >> 15) & 31) == (rs1 & 31)
    } {
        ((imm12 & 0xFFF) << 20) +% ((rs1 & 31) << 15) +% ((funct3 & 7) << 12) +% ((rd & 31) << 7) +% (opcode & 0x7F)
    }

    /// Encodes a 32-bit RV64 S-type store instruction (`imm[11:5]<<25 | rs2<<20 | rs1<<15 | funct3<<12 | imm[4:0]<<7 | opcode`).
    pub static fun encS(imm12: u32, rs2: u32, rs1: u32, funct3: u32, opcode: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result & 0x7F) == (opcode & 0x7F) && ((result >> 12) & 7) == (funct3 & 7)
        ensures ((result >> 15) & 31) == (rs1 & 31) && ((result >> 20) & 31) == (rs2 & 31)
    } {
        (((imm12 >> 5) & 0x7F) << 25) +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% ((funct3 & 7) << 12) +% ((imm12 & 31) << 7) +% (opcode & 0x7F)
    }

    /// Encodes a 32-bit RV64 U-type instruction (`imm20<<12 | rd<<7 | opcode`).
    pub static fun encU(imm20: u32, rd: u32, opcode: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures (result & 0x7F) == (opcode & 0x7F) && ((result >> 7) & 31) == (rd & 31)
    } {
        ((imm20 & 0xF_FFFF) << 12) +% ((rd & 31) << 7) +% (opcode & 0x7F)
    }

    /// Encodes a 32-bit RV64 B-type branch instruction (`opcode = 0x63`).
    pub static fun encB(offBytes: i64, rs2: u32, rs1: u32, funct3: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x63 && (result & 0x7F) == 0x63
        ensures ((result >> 12) & 7) == (funct3 & 7) && ((result >> 15) & 31) == (rs1 & 31) && ((result >> 20) & 31) == (rs2 & 31)
    } {
        let u = offBytes as u32
        (((u >> 12) & 1) << 31) +% (((u >> 5) & 0x3F) << 25) +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% ((funct3 & 7) << 12) +% (((u >> 1) & 0xF) << 8) +% (((u >> 11) & 1) << 7) +% 0x63
    }

    /// Encodes a 32-bit RV64 J-type jump instruction (`JAL`, `opcode = 0x6F`).
    pub static fun encJ(offBytes: i64, rd: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x6F && (result & 0x7F) == 0x6F && ((result >> 7) & 31) == (rd & 31)
    } {
        let u = offBytes as u32
        (((u >> 20) & 1) << 31) +% (((u >> 1) & 0x3FF) << 21) +% (((u >> 11) & 1) << 20) +% (((u >> 12) & 0xFF) << 12) +% ((rd & 31) << 7) +% 0x6F
    }

    /// Encodes RV64I `LD rd, imm12(rs1)` (`opcode = 0x03`, `funct3 = 3`) and `SD rs2, imm12(rs1)` (`opcode = 0x23`, `funct3 = 3`).
    pub static fun encodeLoad64(rd: u32, rs1: u32, imm12: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x3003 && result <= 0xFFFF_BF83
        ensures (result & 0x7F) == 0x03 && ((result >> 12) & 7) == 3
    } {
        ((imm12 & 0xFFF) << 20) +% ((rs1 & 31) << 15) +% 0x3000 +% ((rd & 31) << 7) +% 0x03
    }

    pub static fun encodeStore64(rs2: u32, rs1: u32, imm12: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x3023 && result <= 0xFFFF_BFA3
        ensures (result & 0x7F) == 0x23 && ((result >> 12) & 7) == 3
    } {
        (((imm12 >> 5) & 0x7F) << 25) +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% 0x3000 +% ((imm12 & 31) << 7) +% 0x23
    }

    /// Encodes RV64I `ADDI rd, rs1, imm12` (`opcode = 0x13`, `funct3 = 0`).
    pub static fun encodeAddi(rd: u32, rs1: u32, imm12: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x13 && result <= 0xFFFF_8F93
        ensures (result & 0x7F) == 0x13 && ((result >> 12) & 7) == 0
    } {
        ((imm12 & 0xFFF) << 20) +% ((rs1 & 31) << 15) +% ((rd & 31) << 7) +% 0x13
    }

    /// Encodes RV64 Zbc `CLMUL`/`CLMULH` (`funct7 = 0x05`) and Zicond `CZERO.EQZ`/`CZERO.NEZ` (`funct7 = 0x07`) with `opcode = 0x33`.
    pub static fun encodeClmul(rd: u32, rs1: u32, rs2: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result >= 0x0A00_1033 && result <= 0x0BFF_9FB3 && (result & 0x7F) == 0x33 } {
        0x0A00_1033 +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% ((rd & 31) << 7)
    }

    pub static fun encodeClmulh(rd: u32, rs1: u32, rs2: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result >= 0x0A00_3033 && result <= 0x0BFF_BFB3 && (result & 0x7F) == 0x33 } {
        0x0A00_3033 +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% ((rd & 31) << 7)
    }

    pub static fun encodeCzeroEqz(rd: u32, rs1: u32, rs2: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result >= 0x0E00_5033 && result <= 0x0FFF_DFB3 && (result & 0x7F) == 0x33 } {
        0x0E00_5033 +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% ((rd & 31) << 7)
    }

    pub static fun encodeCzeroNez(rd: u32, rs1: u32, rs2: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result >= 0x0E00_7033 && result <= 0x0FFF_FFB3 && (result & 0x7F) == 0x33 } {
        0x0E00_7033 +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% ((rd & 31) << 7)
    }

    /// Encodes RV64I `RET` (`JALR x0, 0(x1)` = `0x0000_8067`, `opcode = 0x67`).
    pub static fun encodeRet() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 0x0000_8067 && (result & 0x7F) == 0x67 } {
        0x0000_8067
    }

    /// Encodes RV64IM R-type ALU word (`opcode = 0x33`, exact `funct7`/`funct3` band per `op`).
    pub static fun encodeAlu64(op: u32, rd: u32, rs1: u32, rs2: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x33 && result <= 0x41FF_FFB3 && (result & 0x7F) == 0x33
        ensures ((result >> 7) & 31) == (rd & 31) && ((result >> 15) & 31) == (rs1 & 31) && ((result >> 20) & 31) == (rs2 & 31)
    } {
        let f7: u32 = (op == 1 || op == 12) ? 0x20 : ((op >= 2 && op <= 6) ? 0x01 : 0x00)
        let f3: u32 = switch op {
            case 0, 1, 2 { 0 }
            case 3, 9 { 4 }
            case 4, 11, 12 { 5 }
            case 5, 8 { 6 }
            case 6, 7 { 7 }
            case 10 { 1 }
            case 13 { 2 }
            default { 3 }
        }
        (f7 << 25) +% ((rs2 & 31) << 20) +% ((rs1 & 31) << 15) +% (f3 << 12) +% ((rd & 31) << 7) +% 0x33
    }

    /// Emits `LUI rd, imm20` (`rd = sext(imm20 << 12)`).
    pub static fun emitLui(rd: u32, imm20: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeRiscv64Enc.push(TpdeRiscv64Enc.encU(imm20: imm20, rd: rd, opcode: 0x37), &code, &pos)
    }

    /// Emits `ADDI rd, rs1, imm12`.
    pub static fun emitAddi(rd: u32, rs1: u32, imm12: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeRiscv64Enc.push(TpdeRiscv64Enc.encodeAddi(rd: rd, rs1: rs1, imm12: imm12), &code, &pos)
    }

    /// Emits `ORI rd, rs1, imm12` or `SLLI rd, rs1, shamt`.
    private static fun emitShiftOrImm(isShift: bool, rd: u32, rs1: u32, imm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let w: u32 = isShift
            ? TpdeRiscv64Enc.encI(imm12: imm & 63, rs1: rs1, funct3: 1, rd: rd, opcode: 0x13)
            : TpdeRiscv64Enc.encI(imm12: imm & 0x7FF, rs1: rs1, funct3: 6, rd: rd, opcode: 0x13)
        TpdeRiscv64Enc.push(w, &code, &pos)
    }

    /// Emits `MV rd, rs1` (`ADDI rd, rs1, 0`, no-op when `rd == rs1`).
    pub static fun emitMovReg(rd: u32, rs1: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if (rd & 31) == (rs1 & 31) { return true }
        TpdeRiscv64Enc.emitAddi(rd: rd, rs1: rs1, imm12: 0, &code, &pos)
    }

    private static fun emitImm32(rd: u32, val32: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let lo: u32 = val32 & 0xFFF
        let hi: u32 = ((val32 +% 0x800) >> 12) & 0xF_FFFF
        if hi == 0 && (lo & 0x800) == 0 {
            return TpdeRiscv64Enc.emitAddi(rd: rd, rs1: 0, imm12: lo, &code, &pos)
        }
        TpdeRiscv64Enc.emitLui(rd: rd, imm20: hi, &code, &pos)
            && (lo == 0 || TpdeRiscv64Enc.emitAddi(rd: rd, rs1: rd, imm12: lo, &code, &pos))
    }

    /// Emits exact 64-bit immediate materialization into `rd` via `LUI`+`ADDI` (and `SLLI`+`ORI` for upper 32 bits).
    pub static fun emitMovImm64(rd: u32, _ val: u64, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let hi32 = (val >> 32) as u32
        let lo32 = (val & 0xFFFF_FFFF) as u32
        let signExtOk: bool = (hi32 == 0 && (lo32 & 0x8000_0000) == 0) || (hi32 == 0xFFFF_FFFF && (lo32 & 0x8000_0000) != 0)
        if signExtOk { return TpdeRiscv64Enc.emitImm32(rd: rd, val32: lo32, &code, &pos) }
        TpdeRiscv64Enc.emitImm32(rd: rd, val32: hi32, &code, &pos)
            && TpdeRiscv64Enc.emitShiftOrImm(isShift: true, rd: rd, rs1: rd, imm: 11, &code, &pos)
            && TpdeRiscv64Enc.emitShiftOrImm(isShift: false, rd: rd, rs1: rd, imm: (lo32 >> 21) & 0x7FF, &code, &pos)
            && TpdeRiscv64Enc.emitShiftOrImm(isShift: true, rd: rd, rs1: rd, imm: 11, &code, &pos)
            && TpdeRiscv64Enc.emitShiftOrImm(isShift: false, rd: rd, rs1: rd, imm: (lo32 >> 10) & 0x7FF, &code, &pos)
            && TpdeRiscv64Enc.emitShiftOrImm(isShift: true, rd: rd, rs1: rd, imm: 10, &code, &pos)
            && TpdeRiscv64Enc.emitShiftOrImm(isShift: false, rd: rd, rs1: rd, imm: lo32 & 0x3FF, &code, &pos)
    }

    /// Emits RV64IM ALU op (`0`=ADD, `1`=SUB, `2`=MUL, `3`=DIV, `4`=DIVU, `5`=REM, `6`=REMU, `7`=AND, `8`=OR, `9`=XOR, `10`=SLL, `11`=SRL, `12`=SRA, `13`=SLT, `14`=SLTU).
    pub static fun emitAlu64(op: u32, rd: u32, rs1: u32, rs2: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeRiscv64Enc.push(TpdeRiscv64Enc.encodeAlu64(op: op, rd: rd, rs1: rs1, rs2: rs2), &code, &pos)
    }

    /// Emits RV64 Zbb bit-manipulation op (`0`=ROL, `1`=ROR, `2`=REV8, `3`=CPOP, `4`=CLZ, `5`=CTZ).
    pub static fun emitZbb64(op: u32, rd: u32, rs1: u32, rs2: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == 0 || op == 1 {
            return TpdeRiscv64Enc.push(TpdeRiscv64Enc.encR(funct7: 0x30, rs2: rs2, rs1: rs1, funct3: op == 0 ? 1 : 5, rd: rd, opcode: 0x33), &code, &pos)
        }
        let imm12: u32 = op == 2 ? 0x6B8 : (op == 3 ? 0x602 : (op == 4 ? 0x600 : 0x601))
        let f3: u32 = op == 2 ? 5 : 1
        TpdeRiscv64Enc.push(TpdeRiscv64Enc.encI(imm12: imm12, rs1: rs1, funct3: f3, rd: rd, opcode: 0x13), &code, &pos)
    }

    /// Emits RV64 Zbc carryless multiply (`CLMUL`/`CLMULH`) and Zicond (`CZERO.EQZ`/`CZERO.NEZ`) (`t716`).
    pub static fun emitClmul(rd: u32, rs1: u32, rs2: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { TpdeRiscv64Enc.push(TpdeRiscv64Enc.encodeClmul(rd: rd, rs1: rs1, rs2: rs2), &code, &pos) }

    pub static fun emitClmulh(rd: u32, rs1: u32, rs2: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { TpdeRiscv64Enc.push(TpdeRiscv64Enc.encodeClmulh(rd: rd, rs1: rs1, rs2: rs2), &code, &pos) }

    pub static fun emitCzeroEqz(rd: u32, rs1: u32, rs2: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { TpdeRiscv64Enc.push(TpdeRiscv64Enc.encodeCzeroEqz(rd: rd, rs1: rs1, rs2: rs2), &code, &pos) }

    pub static fun emitCzeroNez(rd: u32, rs1: u32, rs2: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } { TpdeRiscv64Enc.push(TpdeRiscv64Enc.encodeCzeroNez(rd: rd, rs1: rs1, rs2: rs2), &code, &pos) }

    /// Emits `JAL x0, 0` placeholder and records its word index in `patchIdx[0]`.
    pub static fun emitJalPlaceholder(code: inout Span<u32>, pos: inout Span<usize>, patchIdx: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchIdx.count >= 1 } {
        patchIdx[0] = pos[0]
        TpdeRiscv64Enc.push(TpdeRiscv64Enc.encJ(offBytes: 0, rd: 0), &code, &pos)
    }

    /// Emits `BNE rs1, rs2, 0` placeholder and records its word index in `patchIdx[0]`.
    pub static fun emitBnePlaceholder(rs1: u32, rs2: u32, code: inout Span<u32>, pos: inout Span<usize>, patchIdx: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchIdx.count >= 1 } {
        patchIdx[0] = pos[0]
        TpdeRiscv64Enc.push(TpdeRiscv64Enc.encB(offBytes: 0, rs2: rs2, rs1: rs1, funct3: 1), &code, &pos)
    }

    /// Patches a `JAL x0, offset` placeholder at `branchIdx` to jump to `targetIdx`.
    pub static fun patchJal(branchIdx: usize, targetIdx: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if branchIdx >= code.count { return false }
        let offBytes: i64 = ((targetIdx as i64) -% (branchIdx as i64)) *% 4
        code[branchIdx] = TpdeRiscv64Enc.encJ(offBytes: offBytes, rd: 0)
        true
    }

    /// Patches a `BNE rs1, rs2, offset` placeholder at `branchIdx` to jump to `targetIdx`.
    pub static fun patchBne(branchIdx: usize, targetIdx: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if branchIdx >= code.count { return false }
        let orig: u32 = code[branchIdx]
        let rs1: u32 = (orig >> 15) & 31
        let rs2: u32 = (orig >> 20) & 31
        let offBytes: i64 = ((targetIdx as i64) -% (branchIdx as i64)) *% 4
        code[branchIdx] = TpdeRiscv64Enc.encB(offBytes: offBytes, rs2: rs2, rs1: rs1, funct3: 1)
        true
    }

    /// Emits `RET` (`JALR x0, 0(x1)` = `0x0000_8067`).
    pub static fun emitRet(code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeRiscv64Enc.push(TpdeRiscv64Enc.encodeRet(), &code, &pos)
    }

    private static fun allocReg(freeMask: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 } {
        let m: u32 = freeMask[0]
        for r in 0..32 {
            let bit: u32 = (1 as u32) << (r as u32)
            if (m & bit) != 0 {
                freeMask[0] = m ^ bit
                return r as u32
            }
        }
        0xFF
    }

    private static fun matOp(vreg: u32, scratch: u32, _ regMap: Span<u8>, code: inout Span<u32>, pos: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if (vreg & 0xC000) == 0xC000 {
            return TpdeRiscv64Enc.emitMovImm64(rd: scratch, (vreg & 0x3FFF) as u64, &code, &pos) ? scratch : 0xFF
        }
        if (vreg & 0xC000) == 0x8000 {
            let pi: u32 = vreg & 0x3FFF
            return pi < 8 ? (10 +% pi) : 0xFF
        }
        (vreg < 1024 && (vreg as usize) < regMap.count) ? (regMap[vreg as usize] as u32) : 0xFF
    }

    private static fun emitEqNeBool(isEq: bool, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !TpdeRiscv64Enc.emitAlu64(op: 9, rd: rd, rs1: rn, rs2: rm, &code, &pos) { return false }
        isEq
            ? TpdeRiscv64Enc.push(TpdeRiscv64Enc.encI(imm12: 1, rs1: rd, funct3: 3, rd: rd, opcode: 0x13), &code, &pos)
            : TpdeRiscv64Enc.emitAlu64(op: 14, rd: rd, rs1: 0, rs2: rd, &code, &pos)
    }

    private static fun cmpSwapBit(_ opCode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        opCode == 18 || opCode == 19 || opCode == 51 || opCode == 52
    }

    private static fun cmpInvertBit(_ opCode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        opCode == 18 || opCode == 20 || opCode == 51 || opCode == 53
    }

    private static fun emitCmpBool(opCode: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if opCode == 15 || opCode == 16 { return TpdeRiscv64Enc.emitEqNeBool(isEq: opCode == 15, rd: rd, rn: rn, rm: rm, &code, &pos) }
        let swap: bool = TpdeRiscv64Enc.cmpSwapBit(opCode)
        if !TpdeRiscv64Enc.emitAlu64(op: opCode >= 50 ? 13 : 14, rd: rd, rs1: swap ? rm : rn, rs2: swap ? rn : rm, &code, &pos) { return false }
        TpdeRiscv64Enc.cmpInvertBit(opCode)
            ? TpdeRiscv64Enc.push(TpdeRiscv64Enc.encI(imm12: 1, rs1: rd, funct3: 4, rd: rd, opcode: 0x13), &code, &pos)
            : true
    }

    private static fun lowerCmpOrSelect(
        opCode: u32, dst: u32, lhs: u32, rhs: u32, aux: u64,
        regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        let rd: u32 = TpdeRiscv64Enc.allocReg(&freeMask)
        if rd == 0xFF || (dst as usize) >= regMap.count { return false }
        regMap[dst as usize] = rd as u8
        if opCode == 23 {
            let cR: u32 = TpdeRiscv64Enc.matOp(lhs, scratch: 5, regMap, &code, &pos)
            let tR: u32 = TpdeRiscv64Enc.matOp(rhs, scratch: 6, regMap, &code, &pos)
            let fR: u32 = TpdeRiscv64Enc.matOp((aux & 0xFFFF) as u32, scratch: 7, regMap, &code, &pos)
            if cR == 0xFF || tR == 0xFF || fR == 0xFF { return false }
            var pBr = Span<usize>(stack: 1)
            return TpdeRiscv64Enc.emitMovReg(rd: rd, rs1: tR, &code, &pos)
                && TpdeRiscv64Enc.emitBnePlaceholder(rs1: cR, rs2: 0, &code, &pos, &pBr)
                && TpdeRiscv64Enc.emitMovReg(rd: rd, rs1: fR, &code, &pos)
                && TpdeRiscv64Enc.patchBne(branchIdx: pBr[0], targetIdx: pos[0], &code)
        }
        let rn: u32 = TpdeRiscv64Enc.matOp(lhs, scratch: 5, regMap, &code, &pos)
        let rm: u32 = TpdeRiscv64Enc.matOp(rhs, scratch: 6, regMap, &code, &pos)
        rn != 0xFF && rm != 0xFF && TpdeRiscv64Enc.emitCmpBool(opCode: opCode, rd: rd, rn: rn, rm: rm, &code, &pos)
    }

    private static fun mapArithOp(_ op: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result <= 12 } {
        switch op {
            case 5 { 0 }
            case 6 { 1 }
            case 7 { 2 }
            case 8 { 4 }
            case 9 { 6 }
            case 10 { 7 }
            case 11 { 8 }
            case 12 { 9 }
            case 13 { 10 }
            case 14 { 11 }
            case 47 { 3 }
            case 48 { 5 }
            default { 12 }
        }
    }

    private static fun lowerRet(opCode: u32, lhs: u32, _ regMap: Span<u8>, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if opCode == 31 {
            let rv: u32 = TpdeRiscv64Enc.matOp(lhs, scratch: 10, regMap, &code, &pos)
            return rv != 0xFF && TpdeRiscv64Enc.emitMovReg(rd: 10, rs1: rv, &code, &pos) && TpdeRiscv64Enc.emitRet(&code, &pos)
        }
        TpdeRiscv64Enc.emitMovImm64(rd: 10, 0, &code, &pos) && TpdeRiscv64Enc.emitRet(&code, &pos)
    }

    private static fun lowerSimple(
        opCode: u32, dst: u32, lhs: u32, aux: u64,
        regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        if opCode == 0 { return true }
        if opCode == 33 {
            let pReg: u32 = 10 +% ((aux & 7) as u32)
            if (dst as usize) >= regMap.count { return false }
            regMap[dst as usize] = pReg as u8
            freeMask[0] = freeMask[0] & (~((1 as u32) << pReg))
            return true
        }
        if opCode == 31 || opCode == 32 || opCode == 39 { return TpdeRiscv64Enc.lowerRet(opCode: opCode, lhs: lhs, regMap, &code, &pos) }
        let rd: u32 = TpdeRiscv64Enc.allocReg(&freeMask)
        if rd == 0xFF || (dst as usize) >= regMap.count { return false }
        regMap[dst as usize] = rd as u8
        if opCode == 1 { return TpdeRiscv64Enc.emitMovImm64(rd: rd, aux, &code, &pos) }
        let rn: u32 = TpdeRiscv64Enc.matOp(lhs, scratch: 5, regMap, &code, &pos)
        rn != 0xFF && TpdeRiscv64Enc.emitMovReg(rd: rd, rs1: rn, &code, &pos)
    }

    private static fun isSimpleOp(_ op: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        op == 0 || op == 1 || op == 21 || op == 22 || op == 54 || op == 31 || op == 32 || op == 33 || op == 39
    }

    private static fun isArithOp(_ op: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (op >= 5 && op <= 14) || op == 47 || op == 48 || op == 49
    }

    private static fun lowerOneInst(
        w0: u64, aux: u64, regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        let op = (w0 & 0xFF) as u32
        let dst = ((w0 >> 16) & 0xFFFF) as u32
        let lhs = ((w0 >> 32) & 0xFFFF) as u32
        let rhs = ((w0 >> 48) & 0xFFFF) as u32
        if TpdeRiscv64Enc.isSimpleOp(op) { return TpdeRiscv64Enc.lowerSimple(opCode: op, dst: dst, lhs: lhs, aux: aux, &regMap, &freeMask, &code, &pos) }
        if (op >= 15 && op <= 20) || (op >= 50 && op <= 53) || op == 23 {
            return TpdeRiscv64Enc.lowerCmpOrSelect(opCode: op, dst: dst, lhs: lhs, rhs: rhs, aux: aux, &regMap, &freeMask, &code, &pos)
        }
        if !TpdeRiscv64Enc.isArithOp(op) { return false }
        let rn: u32 = TpdeRiscv64Enc.matOp(lhs, scratch: 5, regMap, &code, &pos)
        let rm: u32 = TpdeRiscv64Enc.matOp(rhs, scratch: 6, regMap, &code, &pos)
        let rd: u32 = TpdeRiscv64Enc.allocReg(&freeMask)
        if rn == 0xFF || rm == 0xFF || rd == 0xFF || (dst as usize) >= regMap.count { return false }
        regMap[dst as usize] = rd as u8
        TpdeRiscv64Enc.emitAlu64(op: TpdeRiscv64Enc.mapArithOp(op), rd: rd, rs1: rn, rs2: rm, &code, &pos)
    }

    /// Lowers flat `LlvmBuilder` SSA IR directly into RV64GC machine-code words (`code[0..result)`).
    pub static fun lowerFlatIrWithParams(_ ir: Span<u64>, instCount: usize, paramCount: u32, code: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion } {
        if instCount == 0 || instCount *% 2 > ir.count || paramCount > 8 { return 0 }
        var regMap = Span<u8>(stack: 1024)
        var lastUse = Span<u32>(stack: 1024)
        for i in 0..1024 { regMap[i] = 0xFF }
        TpdeArm64Enc.buildLastUse1024(ir, instCount: instCount, &lastUse)
        var freeMask = Span<u32>(stack: 1)
        // Caller-saved pool: t3..t6 (x28..x31) + a0..a7 (x10..x17), reserving t0..t2 (x5..x7) for scratch
        let pMask: u32 = paramCount == 0 ? 0 : ((((1 as u32) << paramCount) -% 1) << 10)
        freeMask[0] = 0xF003_FC00 & (~pMask)
        let origFree: u32 = freeMask[0]
        var pos = Span<usize>(stack: 1)
        for i in 0..instCount {
            let w0: u64 = ir[i *% 2]
            let aux: u64 = ir[i *% 2 +% 1]
            if !TpdeRiscv64Enc.lowerOneInst(w0: w0, aux: aux, &regMap, &freeMask, &code, &pos) { return 0 }
            TpdeArm64Enc.reclaimDead1024(w0, aux, step: (i +% 1) as u32, origFree: origFree, maxReg: 32, regMap, lastUse, &freeMask)
        }
        pos[0]
    }
}

test "TpdeRiscv64Enc emits LLVM-verified RV64GC + Zbb + Zbc + Zicond ALU, LUI/ADDI, CLMUL/CLMULH, CZERO, BNE/JAL & RET" {
    var code = Span<u32>(stack: 32)
    var pos = Span<usize>(stack: 1)
    expect(TpdeRiscv64Enc.emitAlu64(op: 0, rd: 10, rs1: 11, rs2: 12, &code, &pos) && code[0] == 0x00C5_8533)
    expect(TpdeRiscv64Enc.emitAlu64(op: 2, rd: 10, rs1: 11, rs2: 12, &code, &pos) && code[1] == 0x02C5_8533)
    expect(TpdeRiscv64Enc.emitLui(rd: 10, imm20: 0x12345, &code, &pos) && code[2] == 0x1234_5537)
    expect(TpdeRiscv64Enc.emitAddi(rd: 10, rs1: 10, imm12: 0x678, &code, &pos) && code[3] == 0x6785_0513)
    expect(TpdeRiscv64Enc.emitZbb64(op: 0, rd: 10, rs1: 11, rs2: 12, &code, &pos) && code[4] == 0x60C5_9533)
    expect(TpdeRiscv64Enc.emitZbb64(op: 1, rd: 10, rs1: 11, rs2: 12, &code, &pos) && code[5] == 0x60C5_D533)
    expect(TpdeRiscv64Enc.emitZbb64(op: 2, rd: 10, rs1: 11, rs2: 0, &code, &pos) && code[6] == 0x6B85_D513)
    expect(TpdeRiscv64Enc.emitZbb64(op: 3, rd: 10, rs1: 11, rs2: 0, &code, &pos) && code[7] == 0x6025_9513)
    expect(TpdeRiscv64Enc.emitClmul(rd: 10, rs1: 11, rs2: 12, &code, &pos) && code[8] == 0x0AC5_9533)
    expect(TpdeRiscv64Enc.emitClmulh(rd: 10, rs1: 11, rs2: 12, &code, &pos) && code[9] == 0x0AC5_B533)
    expect(TpdeRiscv64Enc.emitCzeroEqz(rd: 10, rs1: 11, rs2: 12, &code, &pos) && code[10] == 0x0EC5_D533)
    expect(TpdeRiscv64Enc.emitCzeroNez(rd: 10, rs1: 11, rs2: 12, &code, &pos) && code[11] == 0x0EC5_F533)
    var pBne = Span<usize>(stack: 1)
    var pJal = Span<usize>(stack: 1)
    expect(TpdeRiscv64Enc.emitBnePlaceholder(rs1: 10, rs2: 0, &code, &pos, &pBne))
    expect(TpdeRiscv64Enc.emitJalPlaceholder(&code, &pos, &pJal))
    expect(TpdeRiscv64Enc.emitRet(&code, &pos))
    expect(TpdeRiscv64Enc.patchBne(branchIdx: pBne[0], targetIdx: pos[0] -% 1, &code))
    expect(TpdeRiscv64Enc.patchJal(branchIdx: pJal[0], targetIdx: pos[0] -% 1, &code))
    expect(code[pos[0] -% 1] == 0x0000_8067)
}
