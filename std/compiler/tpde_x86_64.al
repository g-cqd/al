/// `al.std.compiler.tpde_x86_64` — `al` full-intrinsic single-pass x86-64 System V TPDE encoder
/// (`proven`, `no_alloc`, `no_recursion`), parity with `tpde_arm64.al` (`t564`):
/// - Scalar ALU & control flow: checked `ADD`/`SUB` + `JNO +2; UD2` overflow traps (`AL-SEC-28`),
///   width-exact `SAR`/`SHR`, forward `JMP rel32` patching, `RET`, SysV caller-saved GPR & `xmm/ymm` allocators.
/// - VEX2/VEX3 AVX2/SSSE3 128/256-bit SIMD: `VPADDD`, `VPXOR`, `VPOR`, `VPAND`, `VPSHUFB`, `VPMOVMSKB`, `VMOVDQU`.
/// - Crypto & Bit-Manipulation: `VPCLMULQDQ`, `VAESENC`, `VAESENCLAST`, BMI2 (`MULX`, `SHRX`, `SHLX`, `RORX`),
///   `TZCNT`, `LZCNT`, `POPCNT`.
/// - Concurrency & Constant-Time Barriers: `LOCK XADD`, `LOCK CMPXCHG`, `LFENCE`, `CMOVcc` branchless select.
///
/// ```al
/// var code = Span<u8>(stack: 16)
/// var pos = Span<usize>(stack: 1)
/// TpdeX86_64.emitRet(&code, &pos) && pos[0] == 1 && code[0] == 0xC3
/// ```
proven mod al.std.compiler.tpde_x86_64

/// `al` single-pass x86-64 System V instruction encoder (`proven`, `no_alloc`, `no_recursion`).
pub struct TpdeX86_64: Sendable {
    /// System V AMD64 caller-saved integer register mask (`rax=0, rcx=1, rdx=2, rsi=6, rdi=7, r8..r11=8..11`).
    pub static fun sysvCallerSavedMask() -> u32
    spec { effects no_alloc, no_recursion } { 0x0FC7 }

    private static fun putB(_ b: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p >= code.count { return false }
        code[p] = b
        pos[0] = p +% 1
        true
    }

    private static fun putU32LE(_ val: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.putB((val & 0xFF) as u8, &code, &pos)
            && TpdeX86_64.putB(((val >> 8) & 0xFF) as u8, &code, &pos)
            && TpdeX86_64.putB(((val >> 16) & 0xFF) as u8, &code, &pos)
            && TpdeX86_64.putB(((val >> 24) & 0xFF) as u8, &code, &pos)
    }

    private static fun rexByte(is64: bool, reg: u8, rm: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let w: u8 = is64 ? 0x08 : 0x00
        let r: u8 = (reg & 8) != 0 ? 0x04 : 0x00
        let b: u8 = (rm & 8) != 0 ? 0x01 : 0x00
        0x40 | w | r | b
    }

    private static fun modRmReg(reg: u8, rm: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        0xC0 | ((reg & 7) << 3) | (rm & 7)
    }

    /// Emits `[base]` memory ModRM (+ SIB `0x24` for `rsp`/`r12`, or `disp8=0` for `rbp`/`r13`).
    private static fun emitModRmMem(reg: u8, base: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let r: u8 = (reg & 7) << 3
        let b: u8 = base & 7
        if b == 4 {
            return TpdeX86_64.putB(r | 4, &code, &pos) && TpdeX86_64.putB(0x24, &code, &pos)
        }
        if b == 5 {
            return TpdeX86_64.putB(0x40 | r | 5, &code, &pos) && TpdeX86_64.putB(0x00, &code, &pos)
        }
        TpdeX86_64.putB(r | b, &code, &pos)
    }

    /// Emits canonical 2-byte VEX (`0xC5`) when `map==1 && !w && (rm&8)==0`, else 3-byte VEX (`0xC4`).
    private static fun emitVexPrefix(
        map: u8, w: bool, l: bool, pp: u8, reg: u8, vvvv: u8, rm: u8,
        code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let invR: u8 = (reg & 8) == 0 ? 0x80 : 0x00
        let invB: u8 = (rm & 8) == 0 ? 0x20 : 0x00
        let invV: u8 = ((~vvvv) & 0x0F) << 3
        let lBit: u8 = l ? 0x04 : 0x00
        let tail: u8 = invV | lBit | (pp & 3)
        if map == 1 && !w && (rm & 8) == 0 {
            return TpdeX86_64.putB(0xC5, &code, &pos) && TpdeX86_64.putB(invR | tail, &code, &pos)
        }
        let b1: u8 = invR | 0x40 | invB | (map & 0x1F)
        let b2: u8 = (w ? 0x80 : 0x00) | tail
        TpdeX86_64.putB(0xC4, &code, &pos) && TpdeX86_64.putB(b1, &code, &pos) && TpdeX86_64.putB(b2, &code, &pos)
    }

    /// Emits `ADD dst, src` (`0x01`) or `SUB dst, src` (`0x29`) with optional `JNO +2; UD2` overflow trap (`AL-SEC-28`).
    pub static fun emitAddSub(
        isSub: bool, is64: bool, provenNoOverflow: bool, dst: u8, src: u8,
        code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let rex: u8 = TpdeX86_64.rexByte(is64: is64, reg: src, rm: dst)
        if rex != 0x40 && !TpdeX86_64.putB(rex, &code, &pos) { return false }
        let op: u8 = isSub ? 0x29 : 0x01
        if !TpdeX86_64.putB(op, &code, &pos) || !TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: src, rm: dst), &code, &pos) {
            return false
        }
        if provenNoOverflow { return true }
        TpdeX86_64.putB(0x71, &code, &pos) && TpdeX86_64.putB(0x02, &code, &pos)
            && TpdeX86_64.putB(0x0F, &code, &pos) && TpdeX86_64.putB(0x0B, &code, &pos)
    }

    /// Emits width-exact shift right by `cl`: `SAR dst, cl` (`/7`) for signed or `SHR dst, cl` (`/5`) for unsigned.
    pub static fun emitShrByCl(isSigned: bool, is64: bool, dst: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let rex: u8 = TpdeX86_64.rexByte(is64: is64, reg: 0, rm: dst)
        if rex != 0x40 && !TpdeX86_64.putB(rex, &code, &pos) { return false }
        TpdeX86_64.putB(0xD3, &code, &pos) && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: isSigned ? 7 : 5, rm: dst), &code, &pos)
    }

    /// Emits 128/256-bit VEX AVX2/SSSE3 vector op (`op`: `0`=VPADDD, `1`=VPXOR, `2`=VPOR, `3`=VPAND, `4`=VPSHUFB).
    pub static fun emitAvx2Alu(
        op: u32, is256: bool, dst: u8, src1: u8, src2: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let map: u8 = op == 4 ? 2 : 1
        let opc: u8 = op == 0 ? 0xFE : (op == 1 ? 0xEF : (op == 2 ? 0xEB : (op == 3 ? 0xDB : 0x00)))
        TpdeX86_64.emitVexPrefix(map: map, w: false, l: is256, pp: 1, reg: dst, vvvv: src1, rm: src2, &code, &pos)
            && TpdeX86_64.putB(opc, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: dst, rm: src2), &code, &pos)
    }

    /// Emits `VPMOVMSKB dstGpr32, xmm/ymm` (`128`-bit when `!is256`, `256`-bit when `is256`).
    pub static fun emitVpmovmskb(
        is256: bool, dstGpr: u8, srcVec: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.emitVexPrefix(map: 1, w: false, l: is256, pp: 1, reg: dstGpr, vvvv: 0, rm: srcVec, &code, &pos)
            && TpdeX86_64.putB(0xD7, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: dstGpr, rm: srcVec), &code, &pos)
    }

    /// Emits unaligned 128/256-bit vector load/store `VMOVDQU vec, [baseGpr]` / `VMOVDQU [baseGpr], vec`.
    pub static fun emitVmovdqu(
        isStore: bool, is256: bool, vec: u8, baseGpr: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.emitVexPrefix(map: 1, w: false, l: is256, pp: 2, reg: vec, vvvv: 0, rm: baseGpr, &code, &pos)
            && TpdeX86_64.putB(isStore ? 0x7F : 0x6F, &code, &pos)
            && TpdeX86_64.emitModRmMem(reg: vec, base: baseGpr, &code, &pos)
    }

    /// Emits 128-bit carryless multiply `VPCLMULQDQ xmmDst, xmmSrc1, xmmSrc2, imm8`.
    pub static fun emitVpclmulqdq(
        dst: u8, src1: u8, src2: u8, imm8: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.emitVexPrefix(map: 3, w: false, l: false, pp: 1, reg: dst, vvvv: src1, rm: src2, &code, &pos)
            && TpdeX86_64.putB(0x44, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: dst, rm: src2), &code, &pos)
            && TpdeX86_64.putB(imm8, &code, &pos)
    }

    /// Emits AES round `VAESENC` (`!isLast`) or final round `VAESENCLAST` (`isLast`) on `xmm0..15`.
    pub static fun emitVaesenc(
        isLast: bool, dst: u8, src1: u8, src2: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.emitVexPrefix(map: 2, w: false, l: false, pp: 1, reg: dst, vvvv: src1, rm: src2, &code, &pos)
            && TpdeX86_64.putB(isLast ? 0xDD : 0xDC, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: dst, rm: src2), &code, &pos)
    }

    /// Emits 64-bit BMI2 register op: `op=0`: `MULX dst(hi), src1(lo), src2`, `op=1`: `SHRX dst, src1, src2`, `op=2`: `SHLX dst, src1, src2`.
    pub static fun emitBmi2(
        op: u32, dst: u8, src1: u8, src2: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let isMulx: bool = op == 0
        let pp: u8 = op == 2 ? 1 : 3
        let opc: u8 = isMulx ? 0xF6 : 0xF7
        let vvvv: u8 = isMulx ? src1 : src2
        let rm: u8 = isMulx ? src2 : src1
        TpdeX86_64.emitVexPrefix(map: 2, w: true, l: false, pp: pp, reg: dst, vvvv: vvvv, rm: rm, &code, &pos)
            && TpdeX86_64.putB(opc, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: dst, rm: rm), &code, &pos)
    }

    /// Emits 64-bit BMI2 non-flag rotate right `RORX dst, src, imm8`.
    pub static fun emitRorx64(
        dst: u8, src: u8, imm8: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.emitVexPrefix(map: 3, w: true, l: false, pp: 3, reg: dst, vvvv: 0, rm: src, &code, &pos)
            && TpdeX86_64.putB(0xF0, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: dst, rm: src), &code, &pos)
            && TpdeX86_64.putB(imm8, &code, &pos)
    }

    /// Emits 64-bit bit-counting ops (`op`: `0`=TZCNT, `1`=LZCNT, `2`=POPCNT).
    pub static fun emitBitCount64(
        op: u32, dst: u8, src: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let opc: u8 = op == 0 ? 0xBC : (op == 1 ? 0xBD : 0xB8)
        TpdeX86_64.putB(0xF3, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.rexByte(is64: true, reg: dst, rm: src), &code, &pos)
            && TpdeX86_64.putB(0x0F, &code, &pos)
            && TpdeX86_64.putB(opc, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: dst, rm: src), &code, &pos)
    }

    /// Emits 64-bit atomic `LOCK XADD [baseGpr], srcGpr` (`!isCmpxchg`) or `LOCK CMPXCHG [baseGpr], srcGpr` (`isCmpxchg`).
    pub static fun emitLockRmw64(
        isCmpxchg: bool, baseGpr: u8, srcGpr: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.putB(0xF0, &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.rexByte(is64: true, reg: srcGpr, rm: baseGpr), &code, &pos)
            && TpdeX86_64.putB(0x0F, &code, &pos)
            && TpdeX86_64.putB(isCmpxchg ? 0xB1 : 0xC1, &code, &pos)
            && TpdeX86_64.emitModRmMem(reg: srcGpr, base: baseGpr, &code, &pos)
    }

    /// Emits speculation/load barrier `LFENCE` (`0F AE E8`).
    pub static fun emitLfence(code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.putB(0x0F, &code, &pos) && TpdeX86_64.putB(0xAE, &code, &pos) && TpdeX86_64.putB(0xE8, &code, &pos)
    }

    /// Emits 64-bit branchless constant-time select `CMOVcc dst, src` (`cond`: `0x4`=E, `0x5`=NE, `0x2`=B, `0xC`=L, etc.).
    pub static fun emitCmov64(
        cond: u8, dst: u8, src: u8, code: inout Span<u8>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.putB(TpdeX86_64.rexByte(is64: true, reg: dst, rm: src), &code, &pos)
            && TpdeX86_64.putB(0x0F, &code, &pos)
            && TpdeX86_64.putB(0x40 | (cond & 0x0F), &code, &pos)
            && TpdeX86_64.putB(TpdeX86_64.modRmReg(reg: dst, rm: src), &code, &pos)
    }

    /// Emits near `RET` (`0xC3`).
    pub static fun emitRet(code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeX86_64.putB(0xC3, &code, &pos)
    }

    /// Emits a 5-byte `JMP rel32` placeholder (`0xE9 00 00 00 00`) and stores the `rel32` offset in `patchPos[0]`.
    pub static fun emitJmpPlaceholder(code: inout Span<u8>, pos: inout Span<usize>, patchPos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchPos.count >= 1 } {
        if !TpdeX86_64.putB(0xE9, &code, &pos) { return false }
        patchPos[0] = pos[0]
        TpdeX86_64.putU32LE(0, &code, &pos)
    }

    /// Patches a previously emitted `JMP rel32` displacement at `dispOffset` to target `targetOffset`.
    pub static fun patchJmp(dispOffset: usize, targetOffset: usize, code: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if dispOffset +% 4 > code.count { return false }
        let nextIP = (dispOffset +% 4) as i64
        let rel = ((targetOffset as i64) -% nextIP) as u32
        code[dispOffset] = (rel & 0xFF) as u8
        code[dispOffset +% 1] = ((rel >> 8) & 0xFF) as u8
        code[dispOffset +% 2] = ((rel >> 16) & 0xFF) as u8
        code[dispOffset +% 3] = ((rel >> 24) & 0xFF) as u8
        true
    }

    /// Allocates the lowest available System V caller-saved GPR from `freeMask[0]` (`0xFF` if exhausted).
    pub static fun allocReg(freeMask: inout Span<u32>) -> u8
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 } {
        let m: u32 = freeMask[0] & TpdeX86_64.sysvCallerSavedMask()
        if m == 0 { return 0xFF }
        for r in 0..16 {
            let bit: u32 = (1 as u32) << (r as u32)
            if (m & bit) != 0 {
                freeMask[0] = freeMask[0] ^ bit
                return r as u8
            }
        }
        0xFF
    }

    /// Returns GPR `reg` back to `freeMask[0]` if it is a System V caller-saved register.
    pub static fun freeReg(_ reg: u8, freeMask: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires freeMask.count >= 1 } {
        if reg < 16 {
            let bit: u32 = (1 as u32) << (reg as u32)
            if (TpdeX86_64.sysvCallerSavedMask() & bit) != 0 { freeMask[0] = freeMask[0] | bit }
        }
    }

    /// Allocates the lowest available `xmm0..15` / `ymm0..15` vector register from `vecFreeMask[0]` (`0xFF` if none).
    pub static fun allocVecReg(vecFreeMask: inout Span<u32>) -> u8
    spec { effects no_alloc, no_recursion; requires vecFreeMask.count >= 1 } {
        let m: u32 = vecFreeMask[0] & 0xFFFF
        if m == 0 { return 0xFF }
        for v in 0..16 {
            let bit: u32 = (1 as u32) << (v as u32)
            if (m & bit) != 0 {
                vecFreeMask[0] = vecFreeMask[0] ^ bit
                return v as u8
            }
        }
        0xFF
    }

    /// Recycles `xmm/ymm` vector register `vreg` (`0..15`) into `vecFreeMask[0]`.
    pub static fun freeVecReg(_ vreg: u8, vecFreeMask: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires vecFreeMask.count >= 1 } {
        if vreg < 16 { vecFreeMask[0] = vecFreeMask[0] | ((1 as u32) << (vreg as u32)) }
    }
}

suite "al.std.compiler.tpde_x86_64 — Full-Intrinsic x86-64 TPDE Encoder (AVX2, AES/PCLMUL, BMI2, LOCK, CT)" {
    test "emits llvm-objdump verified AVX2, VPMOVMSKB, VMOVDQU (incl rbp/r12/r13), Crypto, BMI2, BitCnt, LOCK & CT bytes" {
        var c = Span<u8>(stack: 256)
        var p = Span<usize>(stack: 1)
        // AVX2 128/256-bit: VPADDD, VPXOR, VPOR, VPAND, VPSHUFB, VPMOVMSKB, VMOVDQU (incl r12 SIB & r13 disp8)
        expect(TpdeX86_64.emitAvx2Alu(op: 0, is256: false, dst: 0, src1: 1, src2: 2, &c, &p))
        expect(TpdeX86_64.emitAvx2Alu(op: 0, is256: true, dst: 9, src1: 10, src2: 11, &c, &p))
        expect(TpdeX86_64.emitAvx2Alu(op: 4, is256: true, dst: 8, src1: 9, src2: 10, &c, &p))
        expect(TpdeX86_64.emitVpmovmskb(is256: true, dstGpr: 8, srcVec: 11, &c, &p))
        expect(TpdeX86_64.emitVmovdqu(isStore: false, is256: true, vec: 5, baseGpr: 12, &c, &p))
        expect(TpdeX86_64.emitVmovdqu(isStore: false, is256: true, vec: 6, baseGpr: 13, &c, &p))
        // Bit-exact match against `clang -target x86_64-linux-gnu -march=x86-64-v3 -mpclmul -maes` + `llvm-objdump`!
        expect(c[0] == 0xC5 && c[1] == 0xF1 && c[2] == 0xFE && c[3] == 0xC2)
        expect(c[4] == 0xC4 && c[5] == 0x41 && c[6] == 0x2D && c[7] == 0xFE && c[8] == 0xCB)
        expect(c[9] == 0xC4 && c[10] == 0x42 && c[11] == 0x35 && c[12] == 0x00 && c[13] == 0xC2)
        expect(c[14] == 0xC4 && c[15] == 0x41 && c[16] == 0x7D && c[17] == 0xD7 && c[18] == 0xC3)
        expect(c[19] == 0xC4 && c[20] == 0xC1 && c[21] == 0x7E && c[22] == 0x6F && c[23] == 0x2C && c[24] == 0x24)
        expect(c[25] == 0xC4 && c[26] == 0xC1 && c[27] == 0x7E && c[28] == 0x6F && c[29] == 0x75 && c[30] == 0x00)

        // Crypto (VPCLMULQDQ, VAESENC, VAESENCLAST) + BMI2 (MULX, SHRX, SHLX, RORX) + TZCNT/LZCNT/POPCNT
        p[0] = 0
        expect(TpdeX86_64.emitVpclmulqdq(dst: 8, src1: 9, src2: 10, imm8: 0x11, &c, &p))
        expect(TpdeX86_64.emitVaesenc(isLast: false, dst: 11, src1: 12, src2: 13, &c, &p))
        expect(TpdeX86_64.emitVaesenc(isLast: true, dst: 14, src1: 15, src2: 0, &c, &p))
        expect(TpdeX86_64.emitBmi2(op: 0, dst: 8, src1: 9, src2: 10, &c, &p))
        expect(TpdeX86_64.emitBmi2(op: 1, dst: 8, src1: 9, src2: 10, &c, &p))
        expect(TpdeX86_64.emitBmi2(op: 2, dst: 11, src1: 12, src2: 13, &c, &p))
        expect(TpdeX86_64.emitRorx64(dst: 14, src: 15, imm8: 19, &c, &p))
        expect(TpdeX86_64.emitBitCount64(op: 0, dst: 8, src: 9, &c, &p))
        expect(TpdeX86_64.emitBitCount64(op: 1, dst: 10, src: 11, &c, &p))
        expect(TpdeX86_64.emitBitCount64(op: 2, dst: 12, src: 13, &c, &p))
        expect(c[0] == 0xC4 && c[1] == 0x43 && c[2] == 0x31 && c[3] == 0x44 && c[4] == 0xC2 && c[5] == 0x11)
        expect(c[6] == 0xC4 && c[7] == 0x42 && c[8] == 0x19 && c[9] == 0xDC && c[10] == 0xDD)
        expect(c[11] == 0xC4 && c[12] == 0x62 && c[13] == 0x01 && c[14] == 0xDD && c[15] == 0xF0)
        expect(c[16] == 0xC4 && c[17] == 0x42 && c[18] == 0xB3 && c[19] == 0xF6 && c[20] == 0xC2)
        expect(c[21] == 0xC4 && c[22] == 0x42 && c[23] == 0xAB && c[24] == 0xF7 && c[25] == 0xC1)
        expect(c[26] == 0xC4 && c[27] == 0x42 && c[28] == 0x91 && c[29] == 0xF7 && c[30] == 0xDC)
        expect(c[31] == 0xC4 && c[32] == 0x43 && c[33] == 0xFB && c[34] == 0xF0 && c[35] == 0xF7 && c[36] == 0x13)
        expect(c[37] == 0xF3 && c[38] == 0x4D && c[39] == 0x0F && c[40] == 0xBC && c[41] == 0xC1)
        expect(c[42] == 0xF3 && c[43] == 0x4D && c[44] == 0x0F && c[45] == 0xBD && c[46] == 0xD3)
        expect(c[47] == 0xF3 && c[48] == 0x4D && c[49] == 0x0F && c[50] == 0xB8 && c[51] == 0xE5)

        // Concurrency & CT: LOCK XADD [r12], r10; LOCK CMPXCHG [r9], r10; LFENCE; CMOVNE r8, r9
        p[0] = 0
        expect(TpdeX86_64.emitLockRmw64(isCmpxchg: false, baseGpr: 12, srcGpr: 10, &c, &p))
        expect(TpdeX86_64.emitLockRmw64(isCmpxchg: true, baseGpr: 9, srcGpr: 10, &c, &p))
        expect(TpdeX86_64.emitLfence(&c, &p))
        expect(TpdeX86_64.emitCmov64(cond: 0x05, dst: 8, src: 9, &c, &p))
        expect(c[0] == 0xF0 && c[1] == 0x4D && c[2] == 0x0F && c[3] == 0xC1 && c[4] == 0x14 && c[5] == 0x24)
        expect(c[6] == 0xF0 && c[7] == 0x4D && c[8] == 0x0F && c[9] == 0xB1 && c[10] == 0x11)
        expect(c[11] == 0x0F && c[12] == 0xAE && c[13] == 0xE8)
        expect(c[14] == 0x4D && c[15] == 0x0F && c[16] == 0x45 && c[17] == 0xC1)

        // xmm/ymm 16-reg allocator
        var vm = Span<u32>(stack: 1)
        vm[0] = 0xFFFF
        let v0: u8 = TpdeX86_64.allocVecReg(&vm)
        let v1: u8 = TpdeX86_64.allocVecReg(&vm)
        TpdeX86_64.freeVecReg(v0, &vm)
        expect(v0 == 0 && v1 == 1 && TpdeX86_64.allocVecReg(&vm) == 0)
    }

    test "encodes checked ADD+JNO+UD2, SAR vs SHR, JMP rel32 patching, RET & SysV GPR allocator" {
        var code = Span<u8>(stack: 64)
        var pos = Span<usize>(stack: 1)
        var patch = Span<usize>(stack: 1)
        expect(TpdeX86_64.emitAddSub(isSub: false, is64: true, provenNoOverflow: false, dst: 0, src: 7, &code, &pos))
        expect(pos[0] == 7 && code[0] == 0x48 && code[1] == 0x01 && code[2] == 0xF8)
        expect(code[3] == 0x71 && code[4] == 0x02 && code[5] == 0x0F && code[6] == 0x0B)
        expect(TpdeX86_64.emitShrByCl(isSigned: true, is64: true, dst: 0, &code, &pos))
        expect(code[7] == 0x48 && code[8] == 0xD3 && code[9] == 0xF8)
        expect(TpdeX86_64.emitShrByCl(isSigned: false, is64: true, dst: 0, &code, &pos))
        expect(code[10] == 0x48 && code[11] == 0xD3 && code[12] == 0xE8)
        expect(TpdeX86_64.emitJmpPlaceholder(&code, &pos, &patch))
        let retOff: usize = pos[0]
        expect(TpdeX86_64.emitRet(&code, &pos))
        expect(TpdeX86_64.patchJmp(dispOffset: patch[0], targetOffset: retOff, &code) && code[retOff] == 0xC3)
        var freeMask = Span<u32>(stack: 1)
        freeMask[0] = TpdeX86_64.sysvCallerSavedMask()
        let r0: u8 = TpdeX86_64.allocReg(&freeMask)
        let r1: u8 = TpdeX86_64.allocReg(&freeMask)
        let r2: u8 = TpdeX86_64.allocReg(&freeMask)
        let r3: u8 = TpdeX86_64.allocReg(&freeMask)
        expect(r0 == 0 && r1 == 1 && r2 == 2 && r3 == 6)
        TpdeX86_64.freeReg(r1, &freeMask)
        expect(TpdeX86_64.allocReg(&freeMask) == 1)
    }
}
