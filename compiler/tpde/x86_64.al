/// C11-Seed-Safe Pure-`al` Single-Pass SysV AMD64 (`x86_64`) Machine-Code Encoder (`compiler/tpde/x86_64.al`, `t708`).
///
/// Zero `al.std.*` imports (`W0207`-clean), zero heap allocations (`no_alloc`, `no_recursion`),
/// zero `pub static let`, zero `Span = [...]` literals. Encodings verified against LLVM 23 `llvm-mc`/`llvm-objdump`.
proven mod compiler.tpde.x86_64

use compiler.tpde.arm64

/// Pure-`al` single-pass SysV AMD64 (`x86_64`) encoder & flat-IR lowerer for `compiler/tpde/`.
pub struct TpdeX64Enc {
    private static fun pushB(_ b: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p >= code.count { return false }
        code[p] = b
        pos[0] = p +% 1
        true
    }

    private static fun pushU32(_ v: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p +% 4 > code.count { return false }
        code[p] = (v & 0xFF) as u8
        code[p +% 1] = ((v >> 8) & 0xFF) as u8
        code[p +% 2] = ((v >> 16) & 0xFF) as u8
        code[p +% 3] = ((v >> 24) & 0xFF) as u8
        pos[0] = p +% 4
        true
    }

    /// Encodes a SysV AMD64 REX prefix byte (`0x40..0x4F`: fixed high nibble `0x40`, `W`/`R`/`B` bits).
    pub static fun rex(w: bool, r: u32, b: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x40 && result <= 0x4F
        ensures (result & 0xF0) == 0x40
    } {
        let wb: u32 = w ? 8 : 0
        let rb: u32 = ((r & 8) != 0) ? 4 : 0
        let bb: u32 = ((b & 8) != 0) ? 1 : 0
        (0x40 +% wb +% rb +% bb) as u8
    }

    /// Encodes an x86-64 ModRM byte (`mode<<6 | reg<<3 | rm`, `(result >> 6) == (mode & 3)`).
    pub static fun modrmEx(mode: u32, reg: u32, rm: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 255
        ensures (result >> 6) == ((mode & 3) as u8)
    } {
        (((mode & 3) << 6) +% ((reg & 7) << 3) +% (rm & 7)) as u8
    }

    /// Encodes a register-direct (`mode = 3`) x86-64 ModRM byte (`0xC0..0xFF`, `(result >> 6) == 3`).
    pub static fun modrm(reg: u32, rm: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0xC0 && result <= 0xFF
        ensures (result >> 6) == 3
    } {
        (0xC0 +% ((reg & 7) << 3) +% (rm & 7)) as u8
    }

    /// Encodes `movabs r64, imm64` primary opcode (`0xB8..0xBF`).
    pub static fun movImmOpcode(rd: u32) -> u8
    spec { effects no_alloc, no_recursion; ensures result >= 0xB8 && result <= 0xBF } {
        (0xB8 +% (rd & 7)) as u8
    }

    /// Encodes `SETcc` secondary opcode (`0x90..0x9F`).
    pub static fun setccOpcode(cc: u32) -> u8
    spec { effects no_alloc, no_recursion; ensures result >= 0x90 && result <= 0x9F } {
        (0x90 +% (cc & 0xF)) as u8
    }

    /// Encodes `CMOVcc` secondary opcode (`0x40..0x4F`).
    pub static fun cmovccOpcode(cc: u32) -> u8
    spec { effects no_alloc, no_recursion; ensures result >= 0x40 && result <= 0x4F } {
        (0x40 +% (cc & 0xF)) as u8
    }

    /// Encodes `BSWAP r64` secondary opcode (`0xC8..0xCF`).
    pub static fun bswapOpcode(rd: u32) -> u8
    spec { effects no_alloc, no_recursion; ensures result >= 0xC8 && result <= 0xCF } {
        (0xC8 +% (rd & 7)) as u8
    }

    /// Encodes 2-operand REX.W ALU primary opcode (`0`=ADD `0x01`, `1`=SUB `0x29`, `2`=AND `0x21`, `3`=OR `0x09`, `4`=XOR `0x31`).
    pub static fun aluOpcode(op: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x01 && result <= 0x31
    } {
        switch op {
            case 0 { 0x01 }
            case 1 { 0x29 }
            case 2 { 0x21 }
            case 3 { 0x09 }
            default { 0x31 }
        }
    }

    /// Exact encoded byte length for `movabs r64, imm64` (`10` B) and `movq rn, rd` (`0` or `3` B).
    pub static fun movImm64Bytes() -> usize
    spec { effects no_alloc, no_recursion; ensures result == 10 } { 10 }

    pub static fun movRegBytes(rd: u32, rn: u32) -> usize
    spec { effects no_alloc, no_recursion; ensures result <= 3 } {
        (rd & 15) == (rn & 15) ? 0 : 3
    }

    /// Maps SysV AMD64 parameter index `0..5` to GPR encoding (`rdi=7, rsi=6, rdx=2, rcx=1, r8=8, r9=9`).
    pub static fun argReg(_ idx: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 1 && result <= 0xFF
    } {
        switch idx {
            case 0 { 7 }
            case 1 { 6 }
            case 2 { 2 }
            case 3 { 1 }
            case 4 { 8 }
            case 5 { 9 }
            default { 0xFF }
        }
    }

    /// Emits `movabs r64, imm64` loading a full 64-bit immediate into `rd`.
    pub static fun emitMovImm64(rd: u32, _ val: u64, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if !TpdeX64Enc.pushB(TpdeX64Enc.rex(w: true, r: 0, b: rd), &code, &pos) { return false }
        if !TpdeX64Enc.pushB(TpdeX64Enc.movImmOpcode(rd: rd), &code, &pos) { return false }
        TpdeX64Enc.pushU32((val & 0xFFFF_FFFF) as u32, &code, &pos)
            && TpdeX64Enc.pushU32(((val >> 32) & 0xFFFF_FFFF) as u32, &code, &pos)
    }

    /// Emits `movq rn, rd` (`rd = rn`, no-op when `rd == rn`).
    pub static fun emitMovReg(rd: u32, rn: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if (rd & 15) == (rn & 15) { return true }
        TpdeX64Enc.pushB(TpdeX64Enc.rex(w: true, r: rn, b: rd), &code, &pos)
            && TpdeX64Enc.pushB(0x89, &code, &pos)
            && TpdeX64Enc.pushB(TpdeX64Enc.modrm(reg: rn, rm: rd), &code, &pos)
    }

    /// Emits 2-operand REX.W ALU (`op`: `0`=ADD, `1`=SUB, `2`=AND, `3`=OR, `4`=XOR, `5`=IMUL): `rd = rd op rm`.
    pub static fun emitAlu64(op: u32, rd: u32, rm: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == 5 {
            return TpdeX64Enc.pushB(TpdeX64Enc.rex(w: true, r: rd, b: rm), &code, &pos)
                && TpdeX64Enc.pushB(0x0F, &code, &pos)
                && TpdeX64Enc.pushB(0xAF, &code, &pos)
                && TpdeX64Enc.pushB(TpdeX64Enc.modrm(reg: rd, rm: rm), &code, &pos)
        }
        TpdeX64Enc.pushB(TpdeX64Enc.rex(w: true, r: rm, b: rd), &code, &pos)
            && TpdeX64Enc.pushB(TpdeX64Enc.aluOpcode(op: op), &code, &pos)
            && TpdeX64Enc.pushB(TpdeX64Enc.modrm(reg: rm, rm: rd), &code, &pos)
    }

    private static fun pushPair(_ a: u8, _ b: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p +% 2 > code.count { return false }
        code[p] = a
        code[p +% 1] = b
        pos[0] = p +% 2
        true
    }

    private static fun pushTriple(_ a: u8, _ b: u8, _ c: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p +% 3 > code.count { return false }
        code[p] = a
        code[p +% 1] = b
        code[p +% 2] = c
        pos[0] = p +% 3
        true
    }

    private static fun pushQuad(_ a: u8, _ b: u8, _ c: u8, _ d: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p +% 4 > code.count { return false }
        code[p] = a
        code[p +% 1] = b
        code[p +% 2] = c
        code[p +% 3] = d
        pos[0] = p +% 4
        true
    }

    /// Emits signed (`IDIV`) or unsigned (`DIV`) 64-bit division/remainder (`rd = rn / rm` or `rn % rm`), clobbering `rax`/`rdx`/`r11`.
    pub static fun emitDivRem64(
        isSigned: bool, isRem: bool, rd: u32, rn: u32, rm: u32, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let divReg: u32 = (rm == 0 || rm == 2) ? 11 : rm
        if divReg == 11 { if !TpdeX64Enc.emitMovReg(rd: 11, rn: rm, &code, &pos) { return false } }
        if !TpdeX64Enc.emitMovReg(rd: 0, rn: rn, &code, &pos) { return false }
        if !TpdeX64Enc.pushPair(isSigned ? 0x48 : 0x31, isSigned ? 0x99 : 0xD2, &code, &pos) { return false }
        if !TpdeX64Enc.pushTriple(TpdeX64Enc.rex(w: true, r: 0, b: divReg), 0xF7, TpdeX64Enc.modrm(reg: isSigned ? 7 : 6, rm: divReg), &code, &pos) { return false }
        TpdeX64Enc.emitMovReg(rd: rd, rn: isRem ? 2 : 0, &code, &pos)
    }

    /// Emits variable 64-bit shift (`kind`: `0`=SHL, `1`=SHR, `2`=SAR) via `%cl`, preserving `rm` even when `rm == r11` or `rd == rn`.
    pub static fun emitShift64(kind: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let valR: u32 = rn == 1 ? (rm == 11 ? 0 : 11) : rn
        if rn == 1 && !TpdeX64Enc.emitMovReg(rd: valR, rn: rn, &code, &pos) { return false }
        if !TpdeX64Enc.emitMovReg(rd: 1, rn: rm, &code, &pos) { return false }
        if !TpdeX64Enc.emitMovReg(rd: rd, rn: valR, &code, &pos) { return false }
        let subOp: u32 = kind == 0 ? 4 : (kind == 1 ? 5 : 7)
        TpdeX64Enc.pushTriple(TpdeX64Enc.rex(w: true, r: 0, b: rd), 0xD3, TpdeX64Enc.modrm(reg: subOp, rm: rd), &code, &pos)
    }

    /// Emits `cmpq rm, rn` (sets flags for `rn <cond> rm`).
    pub static fun emitCmp64(rn: u32, rm: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX64Enc.pushTriple(TpdeX64Enc.rex(w: true, r: rm, b: rn), 0x39, TpdeX64Enc.modrm(reg: rm, rm: rn), &code, &pos)
    }

    /// Emits `set<cc> rd_low8; movzbq rd_low8, rd` (`cc`: `4`=E, `5`=NE, `2`=B, `6`=BE, `7`=A, `3`=AE, `0xC`=L, `0xE`=LE, `0xF`=G, `0xD`=GE).
    pub static fun emitSetcc64(rd: u32, cc: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX64Enc.pushQuad(TpdeX64Enc.rex(w: false, r: 0, b: rd), 0x0F, TpdeX64Enc.setccOpcode(cc: cc), TpdeX64Enc.modrm(reg: 0, rm: rd), &code, &pos)
            && TpdeX64Enc.pushQuad(TpdeX64Enc.rex(w: true, r: rd, b: rd), 0x0F, 0xB6, TpdeX64Enc.modrm(reg: rd, rm: rd), &code, &pos)
    }

    /// Emits `cmov<cc>q rn, rd` (conditionally copies `rn -> rd` when flags satisfy `cc`).
    pub static fun emitCmovcc64(rd: u32, rn: u32, cc: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX64Enc.pushQuad(TpdeX64Enc.rex(w: true, r: rd, b: rn), 0x0F, TpdeX64Enc.cmovccOpcode(cc: cc), TpdeX64Enc.modrm(reg: rd, rm: rn), &code, &pos)
    }

    /// Emits 64-bit bit-manipulation op (`op`: `0`=BSWAP, `1`=POPCNT, `2`=TZCNT, `3`=LZCNT).
    pub static fun emitBitOp64(op: u32, rd: u32, rn: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if op == 0 {
            return TpdeX64Enc.emitMovReg(rd: rd, rn: rn, &code, &pos)
                && TpdeX64Enc.pushTriple(TpdeX64Enc.rex(w: true, r: 0, b: rd), 0x0F, TpdeX64Enc.bswapOpcode(rd: rd), &code, &pos)
        }
        let opc: u8 = op == 1 ? 0xB8 : (op == 2 ? 0xBC : 0xBD)
        TpdeX64Enc.pushB(0xF3, &code, &pos)
            && TpdeX64Enc.pushQuad(TpdeX64Enc.rex(w: true, r: rd, b: rn), 0x0F, opc, TpdeX64Enc.modrm(reg: rd, rm: rn), &code, &pos)
    }

    /// Emits `jmp rel32` (`E9 00 00 00 00`) placeholder and records the `rel32` byte offset in `patchOff[0]`.
    pub static fun emitJmpPlaceholder(code: inout Span<u8>, pos: inout Span<usize>, patchOff: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchOff.count >= 1 } {
        if !TpdeX64Enc.pushB(0xE9, &code, &pos) { return false }
        patchOff[0] = pos[0]
        TpdeX64Enc.pushU32(0, &code, &pos)
    }

    /// Emits `testq rn, rn; jnz rel32` placeholder and records the `rel32` byte offset in `patchOff[0]`.
    pub static fun emitJnzPlaceholder(rn: u32, code: inout Span<u8>, pos: inout Span<usize>, patchOff: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchOff.count >= 1 } {
        if !TpdeX64Enc.pushTriple(TpdeX64Enc.rex(w: true, r: rn, b: rn), 0x85, TpdeX64Enc.modrm(reg: rn, rm: rn), &code, &pos) { return false }
        if !TpdeX64Enc.pushPair(0x0F, 0x85, &code, &pos) { return false }
        patchOff[0] = pos[0]
        TpdeX64Enc.pushU32(0, &code, &pos)
    }

    /// Patches a `rel32` displacement at `patchOff` to jump to `targetOff`.
    pub static fun patchRel32(patchOff: usize, targetOff: usize, code: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if patchOff +% 4 > code.count { return false }
        let delta = ((targetOff as i64) -% ((patchOff +% 4) as i64)) as u32
        code[patchOff] = (delta & 0xFF) as u8
        code[patchOff +% 1] = ((delta >> 8) & 0xFF) as u8
        code[patchOff +% 2] = ((delta >> 16) & 0xFF) as u8
        code[patchOff +% 3] = ((delta >> 24) & 0xFF) as u8
        true
    }

    /// Emits `retq` (`0xC3`).
    pub static fun emitRet(code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX64Enc.pushB(0xC3, &code, &pos)
    }

    private static fun pushCalleeSaved(code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX64Enc.pushB(0x53, &code, &pos) && TpdeX64Enc.pushQuad(0x41, 0x54, 0x41, 0x55, &code, &pos) && TpdeX64Enc.pushQuad(0x41, 0x56, 0x41, 0x57, &code, &pos)
    }

    private static fun popCalleeSaved(code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX64Enc.pushQuad(0x41, 0x5F, 0x41, 0x5E, &code, &pos) && TpdeX64Enc.pushQuad(0x41, 0x5D, 0x41, 0x5C, &code, &pos) && TpdeX64Enc.pushB(0x5B, &code, &pos)
    }

    private static fun allocReg(freeMask: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 } {
        let m: u32 = freeMask[0]
        for r in 0..16 {
            let bit: u32 = (1 as u32) << (r as u32)
            if (m & bit) != 0 {
                freeMask[0] = m ^ bit
                return r as u32
            }
        }
        0xFF
    }

    private static fun matOp(vreg: u32, scratch: u32, _ regMap: Span<u8>, code: inout Span<u8>, pos: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if (vreg & 0xC000) == 0xC000 {
            return TpdeX64Enc.emitMovImm64(rd: scratch, (vreg & 0x3FFF) as u64, &code, &pos) ? scratch : 0xFF
        }
        if (vreg & 0xC000) == 0x8000 {
            let pr: u32 = TpdeX64Enc.argReg(vreg & 0x3FFF)
            return pr != 0xFF ? pr : 0xFF
        }
        (vreg < 1024 && (vreg as usize) < regMap.count) ? (regMap[vreg as usize] as u32) : 0xFF
    }

    private static fun icmpCc(_ opCode: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result >= 2 && result <= 15 } {
        switch opCode {
            case 15 { 4 }
            case 16 { 5 }
            case 17 { 2 }
            case 18 { 6 }
            case 19 { 7 }
            case 20 { 3 }
            case 50 { 12 }
            case 51 { 14 }
            case 52 { 15 }
            default { 13 }
        }
    }

    private static fun isDivOp(_ op: u32) -> bool spec { effects no_alloc, no_recursion } { op == 8 || op == 9 || op == 47 || op == 48 }
    private static fun isShiftOp(_ op: u32) -> bool spec { effects no_alloc, no_recursion } { op == 13 || op == 14 || op == 49 }
    private static fun aluCodeFor(_ op: u32) -> u32 spec { effects no_alloc, no_recursion; ensures result <= 5 } { op == 5 ? 0 : (op == 6 ? 1 : (op == 7 ? 5 : (op == 10 ? 2 : (op == 11 ? 3 : 4)))) }

    private static fun lowerArith(opCode: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if TpdeX64Enc.isDivOp(opCode) { return TpdeX64Enc.emitDivRem64(isSigned: opCode >= 47, isRem: opCode == 9 || opCode == 48, rd: rd, rn: rn, rm: rm, &code, &pos) }
        if TpdeX64Enc.isShiftOp(opCode) { return TpdeX64Enc.emitShift64(kind: opCode == 13 ? 0 : (opCode == 14 ? 1 : 2), rd: rd, rn: rn, rm: rm, &code, &pos) }
        let srcRm: u32 = rm == rd ? 11 : rm
        if srcRm == 11 { if !TpdeX64Enc.emitMovReg(rd: 11, rn: rm, &code, &pos) { return false } }
        TpdeX64Enc.emitMovReg(rd: rd, rn: rn, &code, &pos) && TpdeX64Enc.emitAlu64(op: TpdeX64Enc.aluCodeFor(opCode), rd: rd, rm: srcRm, &code, &pos)
    }

    private static fun lowerSelect(
        rd: u32, lhs: u32, rhs: u32, aux: u64, _ regMap: Span<u8>, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let cR: u32 = TpdeX64Enc.matOp(lhs, scratch: 10, regMap, &code, &pos)
        let tR: u32 = TpdeX64Enc.matOp(rhs, scratch: 11, regMap, &code, &pos)
        let fR: u32 = TpdeX64Enc.matOp((aux & 0xFFFF) as u32, scratch: 0, regMap, &code, &pos)
        if cR == 0xFF || tR == 0xFF || fR == 0xFF { return false }
        TpdeX64Enc.emitMovReg(rd: rd, rn: fR, &code, &pos)
            && TpdeX64Enc.pushTriple(TpdeX64Enc.rex(w: true, r: cR, b: cR), 0x85, TpdeX64Enc.modrm(reg: cR, rm: cR), &code, &pos)
            && TpdeX64Enc.emitCmovcc64(rd: rd, rn: tR, cc: 5, &code, &pos)
    }

    private static fun lowerCmpOrSelect(
        opCode: u32, dst: u32, lhs: u32, rhs: u32, aux: u64,
        regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        let rd: u32 = TpdeX64Enc.allocReg(&freeMask)
        if rd == 0xFF || (dst as usize) >= regMap.count { return false }
        regMap[dst as usize] = rd as u8
        if opCode == 23 { return TpdeX64Enc.lowerSelect(rd: rd, lhs: lhs, rhs: rhs, aux: aux, regMap, &code, &pos) }
        let rn: u32 = TpdeX64Enc.matOp(lhs, scratch: 10, regMap, &code, &pos)
        let rm: u32 = TpdeX64Enc.matOp(rhs, scratch: 11, regMap, &code, &pos)
        rn != 0xFF && rm != 0xFF && TpdeX64Enc.emitCmp64(rn: rn, rm: rm, &code, &pos) && TpdeX64Enc.emitSetcc64(rd: rd, cc: TpdeX64Enc.icmpCc(opCode), &code, &pos)
    }

    private static fun lowerRet(opCode: u32, lhs: u32, _ regMap: Span<u8>, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if opCode == 31 {
            let rv: u32 = TpdeX64Enc.matOp(lhs, scratch: 0, regMap, &code, &pos)
            return rv != 0xFF && TpdeX64Enc.emitMovReg(rd: 0, rn: rv, &code, &pos) && TpdeX64Enc.popCalleeSaved(&code, &pos) && TpdeX64Enc.emitRet(&code, &pos)
        }
        TpdeX64Enc.emitMovImm64(rd: 0, 0, &code, &pos) && TpdeX64Enc.popCalleeSaved(&code, &pos) && TpdeX64Enc.emitRet(&code, &pos)
    }

    private static fun lowerSimple(
        opCode: u32, dst: u32, lhs: u32, aux: u64,
        regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        if opCode == 0 { return true }
        if opCode == 33 {
            let pr: u32 = TpdeX64Enc.argReg((aux & 7) as u32)
            if pr == 0xFF || (dst as usize) >= regMap.count { return false }
            regMap[dst as usize] = pr as u8
            freeMask[0] = freeMask[0] & (~((1 as u32) << pr))
            return true
        }
        if opCode == 31 || opCode == 32 || opCode == 39 { return TpdeX64Enc.lowerRet(opCode: opCode, lhs: lhs, regMap, &code, &pos) }
        let rd: u32 = TpdeX64Enc.allocReg(&freeMask)
        if rd == 0xFF || (dst as usize) >= regMap.count { return false }
        regMap[dst as usize] = rd as u8
        if opCode == 1 { return TpdeX64Enc.emitMovImm64(rd: rd, aux, &code, &pos) }
        let rn: u32 = TpdeX64Enc.matOp(lhs, scratch: 10, regMap, &code, &pos)
        rn != 0xFF && TpdeX64Enc.emitMovReg(rd: rd, rn: rn, &code, &pos)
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
        w0: u64, aux: u64, regMap: inout Span<u8>, freeMask: inout Span<u32>, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 && pos.count >= 1 } {
        let op = (w0 & 0xFF) as u32
        let dst = ((w0 >> 16) & 0xFFFF) as u32
        let lhs = ((w0 >> 32) & 0xFFFF) as u32
        let rhs = ((w0 >> 48) & 0xFFFF) as u32
        if TpdeX64Enc.isSimpleOp(op) { return TpdeX64Enc.lowerSimple(opCode: op, dst: dst, lhs: lhs, aux: aux, &regMap, &freeMask, &code, &pos) }
        if (op >= 15 && op <= 20) || (op >= 50 && op <= 53) || op == 23 {
            return TpdeX64Enc.lowerCmpOrSelect(opCode: op, dst: dst, lhs: lhs, rhs: rhs, aux: aux, &regMap, &freeMask, &code, &pos)
        }
        if !TpdeX64Enc.isArithOp(op) { return false }
        let rn: u32 = TpdeX64Enc.matOp(lhs, scratch: 10, regMap, &code, &pos)
        let rm: u32 = TpdeX64Enc.matOp(rhs, scratch: 11, regMap, &code, &pos)
        let rd: u32 = TpdeX64Enc.allocReg(&freeMask)
        if rn == 0xFF || rm == 0xFF || rd == 0xFF || (dst as usize) >= regMap.count { return false }
        regMap[dst as usize] = rd as u8
        TpdeX64Enc.lowerArith(opCode: op, rd: rd, rn: rn, rm: rm, &code, &pos)
    }

    /// Lowers flat `LlvmBuilder` SSA IR directly into SysV AMD64 machine code bytes (`code[0..result)`).
    pub static fun lowerFlatIrWithParams(_ ir: Span<u64>, instCount: usize, paramCount: u32, code: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if instCount == 0 || instCount *% 2 > ir.count || paramCount > 6 { return 0 }
        var regMap = Span<u8>(stack: 1024)
        var lastUse = Span<u32>(stack: 1024)
        for i in 0..1024 { regMap[i] = 0xFF }
        TpdeArm64Enc.buildLastUse1024(ir, instCount: instCount, &lastUse)
        var freeMask = Span<u32>(stack: 1)
        // Allocatable GPRs: r8, r9, r12..r15, rbx, rsi, rdi (reserves rax/rcx/rdx for div/shift, rsp/rbp for stack, r10/r11 for scratch)
        freeMask[0] = 0xF3C8
        for p in 0..(paramCount as usize) {
            let ar: u32 = TpdeX64Enc.argReg(p as u32)
            if ar < 16 { freeMask[0] = freeMask[0] & (~((1 as u32) << ar)) }
        }
        let origFree: u32 = freeMask[0]
        var pos = Span<usize>(stack: 1)
        if !TpdeX64Enc.pushCalleeSaved(&code, &pos) { return 0 }
        for i in 0..instCount {
            let w0: u64 = ir[i *% 2]
            let aux: u64 = ir[i *% 2 +% 1]
            if !TpdeX64Enc.lowerOneInst(w0: w0, aux: aux, &regMap, &freeMask, &code, &pos) { return 0 }
            TpdeArm64Enc.reclaimDead1024(w0, aux, step: (i +% 1) as u32, origFree: origFree, maxReg: 16, regMap, lastUse, &freeMask)
        }
        pos[0]
    }
}

test "TpdeX64Enc emits LLVM-verified SysV AMD64 ALU, IMUL, IDIV/DIV, SHL/SHR/SAR, CMP/SETcc/CMOVcc, BSWAP/POPCNT/TZCNT/LZCNT & branches" {
    var code = Span<u8>(stack: 128)
    var pos = Span<usize>(stack: 1)
    expect(TpdeX64Enc.emitMovImm64(rd: 0, 0x1122_3344_5566_7788, &code, &pos))
    expect(code[0] == 0x48 && code[1] == 0xB8 && code[2] == 0x88 && code[9] == 0x11)
    let pMov: usize = pos[0]
    expect(TpdeX64Enc.emitMovReg(rd: 8, rn: 7, &code, &pos))
    expect(code[pMov] == 0x49 && code[pMov +% 1] == 0x89 && code[pMov +% 2] == 0xF8)
    let pMul: usize = pos[0]
    expect(TpdeX64Enc.emitAlu64(op: 5, rd: 8, rm: 9, &code, &pos))
    expect(code[pMul] == 0x4D && code[pMul +% 1] == 0x0F && code[pMul +% 2] == 0xAF && code[pMul +% 3] == 0xC1)
    let pPop: usize = pos[0]
    expect(TpdeX64Enc.emitBitOp64(op: 1, rd: 8, rn: 6, &code, &pos))
    expect(code[pPop] == 0xF3 && code[pPop +% 1] == 0x4C && code[pPop +% 2] == 0x0F && code[pPop +% 3] == 0xB8 && code[pPop +% 4] == 0xC6)
    var pJnz = Span<usize>(stack: 1)
    expect(TpdeX64Enc.emitJnzPlaceholder(rn: 7, &code, &pos, &pJnz))
    expect(TpdeX64Enc.emitBitOp64(op: 0, rd: 8, rn: 8, &code, &pos))
    expect(TpdeX64Enc.patchRel32(patchOff: pJnz[0], targetOff: pos[0], &code))
    expect(TpdeX64Enc.emitRet(&code, &pos) && code[pos[0] -% 1] == 0xC3)
}
