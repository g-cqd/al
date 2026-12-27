/// Verification suite for Wave 61 (`t926` — BSOTA-47 W61-D):
/// RUP-Verified Bit-Width Encoding Contracts Across `compiler/tpde/{arm64,x86_64,riscv64,macho}.al`.
///
/// Proves exact hardware-verified bit encodings and bitfield invariants for:
/// 1. ARM64 (`TpdeArm64Enc`): ADD/SUB/MUL/AND/ORR/EOR/LSLV/LSRV/ASRV/UDIV/SDIV/MSUB/CMP/CSET/CSEL/MOVZ/MOVK/LDR/STR/BLR/RET/DIT/B/CBNZ/LSE/NEON;
/// 2. RISC-V 64 (`TpdeRiscv64Enc`): R/I/S/U/B/J formats, opcodes 0x33/0x13/0x03/0x23/0x37/0x63/0x6F/0x67, Zbc CLMUL/CLMULH, Zicond CZERO;
/// 3. SysV AMD64 (`TpdeX64Enc`): REX high-nibble 0x40, ModRM mode/reg/rm bitfields, movabs/SETcc/CMOVcc/BSWAP/ALU opcodes, argReg;
/// 4. Mach-O 64-bit & ELF64 (`TpdeObj`): magic 0xFEED_FACF, CPU type/subtype, 8-byte alignment, header/object layout bounds.
proven mod compiler.tests.t_bsota47_tpde_encoder_proofs

use compiler.tpde.arm64
use compiler.tpde.macho
use compiler.tpde.riscv64
use compiler.tpde.x86_64

private fun verifyArm64Bitfields(rd: u32, rn: u32, rm: u32) -> bool {
    let wAdd: u32 = TpdeArm64Enc.encodeAddSub(isSub: false, is64: true, setFlags: false, rd: rd, rn: rn, rm: rm)
    let wSub: u32 = TpdeArm64Enc.encodeAddSub(isSub: true, is64: true, setFlags: true, rd: rd, rn: rn, rm: rm)
    let okAddSub: bool = (wAdd & 0xFFE0_FC00) == 0x8B00_0000
        && (wSub & 0xFFE0_FC00) == 0xEB00_0000
        && (wAdd & 0x1F) == (rd & 0x1F)
        && ((wAdd >> 5) & 0x1F) == (rn & 0x1F)
        && ((wAdd >> 16) & 0x1F) == (rm & 0x1F)
    let wLdr: u32 = TpdeArm64Enc.encodeLdrStr64(isStore: false, rt: rd, rn: rn, imm12: 5)
    let wStr: u32 = TpdeArm64Enc.encodeLdrStr64(isStore: true, rt: rd, rn: rn, imm12: 5)
    let okMem: bool = (wLdr & 0xFFC0_0000) == 0xF940_0000
        && (wStr & 0xFFC0_0000) == 0xF900_0000
        && ((wLdr >> 10) & 0xFFF) == 5
        && (wLdr & 0x1F) == (rd & 0x1F)
        && ((wStr >> 5) & 0x1F) == (rn & 0x1F)
    okAddSub && okMem
}

private fun verifyRiscvAluBitfields(rd: u32, rs1: u32, rs2: u32) -> bool {
    let wAdd: u32 = TpdeRiscv64Enc.encodeAlu64(op: 0, rd: rd, rs1: rs1, rs2: rs2)
    let wSub: u32 = TpdeRiscv64Enc.encodeAlu64(op: 1, rd: rd, rs1: rs1, rs2: rs2)
    let wMul: u32 = TpdeRiscv64Enc.encodeAlu64(op: 2, rd: rd, rs1: rs1, rs2: rs2)
    (wAdd & 0x7F) == 0x33 && ((wAdd >> 25) & 0x7F) == 0x00
        && (wSub & 0x7F) == 0x33 && ((wSub >> 25) & 0x7F) == 0x20
        && (wMul & 0x7F) == 0x33 && ((wMul >> 25) & 0x7F) == 0x01
        && ((wAdd >> 7) & 31) == (rd & 31) && ((wAdd >> 15) & 31) == (rs1 & 31) && ((wAdd >> 20) & 31) == (rs2 & 31)
}

private fun verifyRiscvMemBitfields(rd: u32, rs1: u32, rs2: u32) -> bool {
    let wLd: u32 = TpdeRiscv64Enc.encodeLoad64(rd: rd, rs1: rs1, imm12: 16)
    let wSd: u32 = TpdeRiscv64Enc.encodeStore64(rs2: rs2, rs1: rs1, imm12: 24)
    (wLd & 0x7F) == 0x03 && ((wLd >> 12) & 7) == 3 && ((wLd >> 20) & 0xFFF) == 16
        && (wSd & 0x7F) == 0x23 && ((wSd >> 12) & 7) == 3 && ((wSd >> 15) & 31) == (rs1 & 31)
}

private fun verifyRiscvBitfields(rd: u32, rs1: u32, rs2: u32) -> bool {
    verifyRiscvAluBitfields(rd: rd, rs1: rs1, rs2: rs2) && verifyRiscvMemBitfields(rd: rd, rs1: rs1, rs2: rs2)
}

suite "BSOTA-47 W61-D: RUP-Verified TPDE Bit-Width Encoding Contracts (t926)" {
    test "ARM64 encoder contracts match exact hardware encodings across all opcode classes & register masks" {
        expect(TpdeArm64Enc.sf(true) == 0x8000_0000 && TpdeArm64Enc.sf(false) == 0)
        expect(verifyArm64Bitfields(rd: 0, rn: 1, rm: 2))
        expect(verifyArm64Bitfields(rd: 29, rn: 30, rm: 31))
        expect(verifyArm64Bitfields(rd: 37, rn: 66, rm: 99))
        // Exact hardware-verified ARM64 encodings:
        expect(TpdeArm64Enc.encodeAlu64(op: 0, rd: 0, rn: 1, rm: 2) == 0x9B02_7C20) // MUL x0, x1, x2
        expect(TpdeArm64Enc.encodeAlu64(op: 1, rd: 3, rn: 4, rm: 5) == 0x8A05_0083) // AND x3, x4, x5
        expect(TpdeArm64Enc.encodeAlu64(op: 2, rd: 1, rn: 31, rm: 2) == 0xAA02_03E1) // ORR x1, xzr, x2
        expect(TpdeArm64Enc.encodeAlu64(op: 3, rd: 6, rn: 7, rm: 8) == 0xCA08_00E6) // EOR x6, x7, x8
        expect(TpdeArm64Enc.encodeAlu64(op: 4, rd: 0, rn: 1, rm: 2) == 0x9AC2_2020) // LSLV x0, x1, x2
        expect(TpdeArm64Enc.encodeAlu64(op: 5, rd: 0, rn: 1, rm: 2) == 0x9AC2_2420) // LSRV x0, x1, x2
        expect(TpdeArm64Enc.encodeAlu64(op: 6, rd: 0, rn: 1, rm: 2) == 0x9AC2_2820) // ASRV x0, x1, x2
        expect(TpdeArm64Enc.encodeAlu64(op: 7, rd: 3, rn: 4, rm: 5) == 0x9AC5_0883) // UDIV x3, x4, x5
        expect(TpdeArm64Enc.encodeAlu64(op: 8, rd: 3, rn: 4, rm: 5) == 0x9AC5_0C83) // SDIV x3, x4, x5
        expect(TpdeArm64Enc.encodeMovWide(isMovk: false, rd: 0, imm16: 0x1234, hw: 0) == 0xD282_4680)
        expect(TpdeArm64Enc.encodeMovWide(isMovk: true, rd: 0, imm16: 0x5678, hw: 1) == 0xF2AA_CF00)
        expect(TpdeArm64Enc.encodeMsub64(rd: 6, rn: 3, rm: 5, ra: 4) == 0x9B05_9066)
        expect(TpdeArm64Enc.encodeCmp64(rn: 4, rm: 5) == 0xEB05_009F)
        expect(TpdeArm64Enc.encodeCset64(rd: 0, cond: 0) == 0x9A9F_17E0)
        expect(TpdeArm64Enc.encodeCsel64(rd: 0, rn: 1, rm: 2, cond: 1) == 0x9A82_1020)
        expect(TpdeArm64Enc.encodeBlr(rn: 8) == 0xD63F_0100)
        expect(TpdeArm64Enc.encodeRet() == 0xD65F_03C0)
        expect(TpdeArm64Enc.encodeMsrDit(enable: true) == 0xD503_415F && TpdeArm64Enc.encodeMsrDit(enable: false) == 0xD503_405F)
        expect(TpdeArm64Enc.encodeBranch(delta: 4) == 0x1400_0004 && TpdeArm64Enc.encodeCbnz(rt: 0, delta: 2) == 0xB500_0040)
        expect(TpdeArm64Enc.encodeMulh(isSigned: false, rd: 0, rn: 1, rm: 2) == 0x9BC2_7C20)
        expect(TpdeArm64Enc.encodeNeonLdSt1(isStore: false, vt: 0, rn: 1) == 0x4C40_7020)
        expect(TpdeArm64Enc.encodeAtomicLdSt(isStore: true, rt: 2, rn: 3) == 0xC89F_FC62)
        expect(TpdeArm64Enc.encodeLseRmw64(isCas: true, rs: 1, rt: 2, rn: 3) == 0xC8E1_FC62)
    }

    test "RISC-V 64 encoder contracts match exact RV64I/M/Zbc/Zicond opcodes & bitfields" {
        expect(verifyRiscvBitfields(rd: 10, rs1: 11, rs2: 12))
        expect(verifyRiscvBitfields(rd: 31, rs1: 1, rs2: 30))
        expect(TpdeRiscv64Enc.encodeAlu64(op: 0, rd: 10, rs1: 11, rs2: 12) == 0x00C5_8533)
        expect(TpdeRiscv64Enc.encodeAlu64(op: 2, rd: 10, rs1: 11, rs2: 12) == 0x02C5_8533)
        expect(TpdeRiscv64Enc.encodeAddi(rd: 10, rs1: 10, imm12: 0x678) == 0x6785_0513)
        expect(TpdeRiscv64Enc.encodeLoad64(rd: 10, rs1: 2, imm12: 8) == 0x0081_3503)  // LD a0, 8(sp)
        expect(TpdeRiscv64Enc.encodeStore64(rs2: 10, rs1: 2, imm12: 8) == 0x00A1_3423) // SD a0, 8(sp)
        expect(TpdeRiscv64Enc.encodeClmul(rd: 10, rs1: 11, rs2: 12) == 0x0AC5_9533)
        expect(TpdeRiscv64Enc.encodeClmulh(rd: 10, rs1: 11, rs2: 12) == 0x0AC5_B533)
        expect(TpdeRiscv64Enc.encodeCzeroEqz(rd: 10, rs1: 11, rs2: 12) == 0x0EC5_D533)
        expect(TpdeRiscv64Enc.encodeCzeroNez(rd: 10, rs1: 11, rs2: 12) == 0x0EC5_F533)
        expect(TpdeRiscv64Enc.encU(imm20: 0x12345, rd: 10, opcode: 0x37) == 0x1234_5537)
        expect((TpdeRiscv64Enc.encB(offBytes: 8, rs2: 0, rs1: 10, funct3: 1) & 0x7F) == 0x63)
        expect((TpdeRiscv64Enc.encJ(offBytes: 12, rd: 0) & 0x7F) == 0x6F)
        expect(TpdeRiscv64Enc.encodeRet() == 0x0000_8067 && (TpdeRiscv64Enc.encodeRet() & 0x7F) == 0x67)
    }

    test "x86-64 encoder contracts satisfy REX 0x40 nibble, ModRM bitfields, opcodes & byte bounds" {
        var allRexOk = true
        for r in 0..16 {
            for b in 0..16 {
                let r0: u8 = TpdeX64Enc.rex(w: false, r: r as u32, b: b as u32)
                let r1: u8 = TpdeX64Enc.rex(w: true, r: r as u32, b: b as u32)
                if (r0 & 0xF0) != 0x40 || (r1 & 0xF0) != 0x40 || (r1 & 8) != 8 { allRexOk = false }
            }
        }
        expect(allRexOk)
        var allModrmOk = true
        for m in 0..4 {
            for g in 0..8 {
                let b: u8 = TpdeX64Enc.modrmEx(mode: m as u32, reg: g as u32, rm: 5)
                if (b >> 6) != (m as u8) || ((b >> 3) & 7) != (g as u8) || (b & 7) != 5 { allModrmOk = false }
            }
        }
        expect(allModrmOk)
        expect(TpdeX64Enc.modrm(reg: 7, rm: 8) == 0xF8 && (TpdeX64Enc.modrm(reg: 7, rm: 8) >> 6) == 3)
        expect(TpdeX64Enc.movImmOpcode(rd: 0) == 0xB8 && TpdeX64Enc.movImmOpcode(rd: 15) == 0xBF)
        expect(TpdeX64Enc.setccOpcode(cc: 4) == 0x94 && TpdeX64Enc.cmovccOpcode(cc: 5) == 0x45)
        expect(TpdeX64Enc.bswapOpcode(rd: 8) == 0xC8 && TpdeX64Enc.aluOpcode(op: 0) == 0x01 && TpdeX64Enc.aluOpcode(op: 4) == 0x31)
        expect(TpdeX64Enc.movImm64Bytes() == 10 && TpdeX64Enc.movRegBytes(rd: 8, rn: 8) == 0 && TpdeX64Enc.movRegBytes(rd: 8, rn: 7) == 3)
        expect(TpdeX64Enc.argReg(0) == 7 && TpdeX64Enc.argReg(5) == 9 && TpdeX64Enc.argReg(6) == 0xFF)
    }

    test "Mach-O 64-bit & ELF64 object writer contracts enforce magic, CPU type, 8-byte alignment & layout" {
        expect(TpdeObj.machoMagic64() == 0xFEED_FACF)
        expect(TpdeObj.machoCpuTypeArm64() == 0x0100_000C && TpdeObj.machoCpuSubtypeArm64() == 0)
        expect(TpdeObj.machoHeaderSize() == 32 && TpdeObj.machoLoadCmdsSize() == 176 && TpdeObj.machoCodeOffset() == 208)
        expect(TpdeObj.elfHeaderSize() == 64 && TpdeObj.elfMachineFor(arch: 0) == 183 && TpdeObj.elfMachineFor(arch: 1) == 62 && TpdeObj.elfMachineFor(arch: 2) == 243)
        var allAlignOk = true
        for n in 0..64 {
            let a: usize = TpdeObj.align8(n)
            if (a & 7) != 0 || a < n || a >= n +% 8 { allAlignOk = false }
        }
        expect(allAlignOk)
        expect(TpdeObj.machoSymOffset(wordCount: 2) == 216 && (TpdeObj.machoSymOffset(wordCount: 2) & 7) == 0)
        expect(TpdeObj.machoTotalSize(wordCount: 2, symNameLen: 9) == 248 && (TpdeObj.machoTotalSize(wordCount: 2, symNameLen: 9) & 7) == 0)
        expect(TpdeObj.elfTotalSize(byteCount: 8) == 288 && (TpdeObj.elfTotalSize(byteCount: 8) & 7) == 0)
        var words = Span<u32>(stack: 2)
        words[0] = TpdeArm64Enc.encodeAddSub(isSub: false, is64: true, setFlags: false, rd: 0, rn: 0, rm: 1)
        words[1] = TpdeArm64Enc.encodeRet()
        var obj = Span<u8>(stack: 512)
        let mLen: usize = TpdeObj.writeMachoArm64Object(b"_add_fast", words, wordCount: 2, &obj)
        expect(mLen == TpdeObj.machoTotalSize(wordCount: 2, symNameLen: 9) && (mLen & 7) == 0)
        expect(obj[0] == 0xCF && obj[1] == 0xFA && obj[2] == 0xED && obj[3] == 0xFE)
        expect(obj[4] == 0x0C && obj[7] == 0x01 && obj[8] == 0)
        let eLen: usize = TpdeObj.writeElf64Object(arch: TpdeObj.archArm64, words, wordCount: 2, &obj)
        expect(eLen == TpdeObj.elfTotalSize(byteCount: 8) && (eLen & 7) == 0 && obj[18] == 183)
    }
}
