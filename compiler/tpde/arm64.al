/// C11-Seed-Safe Pure-`al` Single-Pass ARM64 Machine-Code Encoder (`compiler/tpde/arm64.al`, `t623`).
///
/// Zero `al.std.*` imports (`W0207`-clean), zero heap allocations (`no_alloc`, `no_recursion`),
/// zero `pub static let`, zero `Span = [...]` literals. All instruction encodings are hardware-verified
/// against Apple `clang -arch arm64 -march=armv8.5-a+crypto+lse` + `llvm-objdump`.
proven mod compiler.tpde.arm64

/// Pure-`al` single-pass ARM64 machine-code encoder for zero-LLVM `--fast` & `MAP_JIT` execution.
pub struct TpdeArm64Enc {
    private static fun push(_ word: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p >= code.count { return false }
        code[p] = word
        pos[0] = p +% 1
        true
    }

    private static fun sf(_ is64: bool) -> u32
    spec { effects no_alloc, no_recursion } {
        is64 ? 0x8000_0000 : 0x0000_0000
    }

    private static fun enc3(_ base: u32, rd: u32, rn: u32, rm: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        base | ((rm & 31) << 16) | ((rn & 31) << 5) | (rd & 31)
    }

    private static fun enc2(_ base: u32, rd: u32, rn: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        base | ((rn & 31) << 5) | (rd & 31)
    }

    /// Emits `MOVZ`/`MOVK` sequence loading a full 64-bit immediate `val` into `xd`.
    pub static fun emitMovImm64(rd: u32, _ val: u64, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let w0 = (val & 0xFFFF) as u32
        if !TpdeArm64Enc.push(0xD280_0000 | (w0 << 5) | (rd & 31), &code, &pos) { return false }
        let w1 = ((val >> 16) & 0xFFFF) as u32
        if w1 != 0 && !TpdeArm64Enc.push(0xF2A0_0000 | (w1 << 5) | (rd & 31), &code, &pos) { return false }
        let w2 = ((val >> 32) & 0xFFFF) as u32
        if w2 != 0 && !TpdeArm64Enc.push(0xF2C0_0000 | (w2 << 5) | (rd & 31), &code, &pos) { return false }
        let w3 = ((val >> 48) & 0xFFFF) as u32
        if w3 != 0 && !TpdeArm64Enc.push(0xF2E0_0000 | (w3 << 5) | (rd & 31), &code, &pos) { return false }
        true
    }

    /// Emits `MOV xd, xn` (`ORR xd, xzr, xn`).
    pub static fun emitMovReg(rd: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if (rd & 31) == (rn & 31) { return true }
        TpdeArm64Enc.push(TpdeArm64Enc.enc3(0xAA00_0000, rd: rd, rn: 31, rm: rn), &code, &pos)
    }

    /// Emits `ADD`/`SUB` (register) with optional `ADDS/SUBS + B.VC +8; BRK #1` overflow trap.
    pub static fun emitAddSub(
        isSub: bool, is64: bool, provenNoOverflow: bool, rd: u32, rn: u32, rm: u32,
        code: inout Span<u32>, pos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = TpdeArm64Enc.sf(is64) | (isSub ? 0x4B00_0000 : 0x0B00_0000) | (provenNoOverflow ? 0 : 0x2000_0000)
        if !TpdeArm64Enc.push(TpdeArm64Enc.enc3(base, rd: rd, rn: rn, rm: rm), &code, &pos) { return false }
        if provenNoOverflow { return true }
        TpdeArm64Enc.push(0x5400_0047, &code, &pos) && TpdeArm64Enc.push(0xD420_0020, &code, &pos)
    }

    /// Emits 64-bit ALU op (`op`: `0`=MUL, `1`=AND, `2`=ORR, `3`=EOR, `4`=LSLV, `5`=LSRV, `6`=ASRV, `7`=UDIV, `8`=SDIV).
    pub static fun emitAlu64(op: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = switch op {
            case 0 { 0x9B00_7C00 }
            case 1 { 0x8A00_0000 }
            case 2 { 0xAA00_0000 }
            case 3 { 0xCA00_0000 }
            case 4 { 0x9AC0_2000 }
            case 5 { 0x9AC0_2400 }
            case 6 { 0x9AC0_2800 }
            case 7 { 0x9AC0_0800 }
            default { 0x9AC0_0C00 }
        }
        TpdeArm64Enc.push(TpdeArm64Enc.enc3(base, rd: rd, rn: rn, rm: rm), &code, &pos)
    }

    /// Emits `MSUB rd, rn, rm, ra` (`rd = ra - rn * rm`) for unsigned/signed remainder.
    pub static fun emitMsub64(rd: u32, rn: u32, rm: u32, ra: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let w: u32 = 0x9B00_8000 | ((rm & 31) << 16) | ((ra & 31) << 10) | ((rn & 31) << 5) | (rd & 31)
        TpdeArm64Enc.push(w, &code, &pos)
    }

    /// Emits `CMP xn, xm` (`SUBS xzr, xn, xm`).
    pub static fun emitCmp64(rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.enc3(0xEB00_0000, rd: 31, rn: rn, rm: rm), &code, &pos)
    }

    /// Emits `CSET xd, cond` (`CSINC xd, xzr, xzr, invert(cond)`):
    /// `cond`: `0`=EQ, `1`=NE, `2`=CS/HS, `3`=CC/LO, `8`=HI, `9`=LS, `10`=GE, `11`=LT, `12`=GT, `13`=LE.
    pub static fun emitCset64(rd: u32, cond: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let invCond: u32 = (cond & 0xF) ^ 1
        let w: u32 = 0x9A9F_07E0 | (invCond << 12) | (rd & 31)
        TpdeArm64Enc.push(w, &code, &pos)
    }

    /// Emits `CSEL xd, xn, xm, cond` (`cond` = ARM64 condition code, e.g. `1` = NE).
    pub static fun emitCsel64(rd: u32, rn: u32, rm: u32, cond: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let w: u32 = 0x9A80_0000 | ((rm & 31) << 16) | ((cond & 0xF) << 12) | ((rn & 31) << 5) | (rd & 31)
        TpdeArm64Enc.push(w, &code, &pos)
    }

    /// Emits `UMULH` (`!isSigned`) or `SMULH` (`isSigned`).
    pub static fun emitMulh(isSigned: bool, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.enc3(isSigned ? 0x9B40_7C00 : 0x9BC0_7C00, rd: rd, rn: rn, rm: rm), &code, &pos)
    }

    /// Emits 128-bit NEON load/store (`LD1`/`ST1`) and vector op (`ADD.16B`/`EOR.16B`/`TBL`/`PMULL`/`PMULL2`).
    pub static fun emitNeonLdSt1(isStore: bool, vt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.enc2(isStore ? 0x4C00_7000 : 0x4C40_7000, rd: vt, rn: rn), &code, &pos)
    }

    pub static fun emitNeonOp(op: u32, vd: u32, vn: u32, vm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = op == 0 ? 0x4E20_8400 : (op == 1 ? 0x6E20_1C00 : (op == 2 ? 0x4E00_0000 : (op == 3 ? 0x0EE0_E000 : 0x4EE0_E000)))
        TpdeArm64Enc.push(TpdeArm64Enc.enc3(base, rd: vd, rn: vn, rm: vm), &code, &pos)
    }

    /// Emits ARMv8.1 LSE atomics (`LDAR`/`STLR`, `LDADDAL`/`CASAL`) and ARMv8.4 `MSR DIT` + `SB`.
    pub static fun emitAtomicLdSt(isStore: bool, rt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.enc2(isStore ? 0xC89F_FC00 : 0xC8DF_FC00, rd: rt, rn: rn), &code, &pos)
    }

    pub static fun emitLseRmw64(isCas: bool, rs: u32, rt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.enc3(isCas ? 0xC8E0_FC00 : 0xF8E0_0000, rd: rt, rn: rn, rm: rs), &code, &pos)
    }

    pub static fun emitMsrDit(enable: bool, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(enable ? 0xD503_415F : 0xD503_405F, &code, &pos)
    }

    /// Emits `B #0` placeholder, `CBNZ xReg, #0` placeholder, and `RET` (`0xD65F_03C0`).
    pub static fun emitBranchPlaceholder(code: inout Span<u32>, pos: inout Span<usize>, patchIdx: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchIdx.count >= 1 } {
        patchIdx[0] = pos[0]
        TpdeArm64Enc.push(0x1400_0000, &code, &pos)
    }

    pub static fun emitCbnzPlaceholder(rt: u32, code: inout Span<u32>, pos: inout Span<usize>, patchIdx: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchIdx.count >= 1 } {
        patchIdx[0] = pos[0]
        TpdeArm64Enc.push(0xB500_0000 | (rt & 31), &code, &pos)
    }

    pub static fun patchBranch(branchIdx: usize, targetIdx: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if branchIdx >= code.count { return false }
        let delta: i64 = (targetIdx as i64) -% (branchIdx as i64)
        code[branchIdx] = 0x1400_0000 | ((delta as u32) & 0x03FF_FFFF)
        true
    }

    pub static fun patchCbnz(branchIdx: usize, targetIdx: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if branchIdx >= code.count { return false }
        let delta: i64 = (targetIdx as i64) -% (branchIdx as i64)
        let rt: u32 = code[branchIdx] & 31
        code[branchIdx] = 0xB500_0000 | (((delta as u32) & 0x7FFFF) << 5) | rt
        true
    }

    pub static fun emitRet(code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(0xD65F_03C0, &code, &pos)
    }
}

test "TpdeArm64Enc emits hardware-verified MOVZ/MOVK, ALU, UDIV/MSUB, CMP/CSET/CSEL, CBNZ, NEON, LSE & RET" {
    var code = Span<u32>(stack: 32)
    var pos = Span<usize>(stack: 1)
    expect(TpdeArm64Enc.emitMovImm64(rd: 0, 0xDEF0_9ABC_5678_1234, &code, &pos))
    expect(code[0] == 0xD282_4680 && code[1] == 0xF2AA_CF00 && code[2] == 0xF2D3_5780 && code[3] == 0xF2FB_DE00)
    expect(TpdeArm64Enc.emitMovReg(rd: 1, rn: 2, &code, &pos) && code[4] == 0xAA02_03E1)
    expect(TpdeArm64Enc.emitAlu64(op: 7, rd: 3, rn: 4, rm: 5, &code, &pos) && code[5] == 0x9AC5_0883)
    expect(TpdeArm64Enc.emitMsub64(rd: 6, rn: 3, rm: 5, ra: 4, &code, &pos) && code[6] == 0x9B05_9066)
    expect(TpdeArm64Enc.emitCmp64(rn: 4, rm: 5, &code, &pos) && code[7] == 0xEB05_009F)
    expect(TpdeArm64Enc.emitCset64(rd: 0, cond: 0, &code, &pos) && code[8] == 0x9A9F_17E0)
    expect(TpdeArm64Enc.emitCsel64(rd: 0, rn: 1, rm: 2, cond: 1, &code, &pos) && code[9] == 0x9A82_1020)
    var pIdx = Span<usize>(stack: 1)
    expect(TpdeArm64Enc.emitCbnzPlaceholder(rt: 0, &code, &pos, &pIdx))
    expect(TpdeArm64Enc.emitMsrDit(enable: true, &code, &pos) && TpdeArm64Enc.emitRet(&code, &pos))
    expect(TpdeArm64Enc.patchCbnz(branchIdx: pIdx[0], targetIdx: pos[0] -% 1, &code))
    expect(code[10] == 0xB500_0040 && code[11] == 0xD503_415F && code[12] == 0xD65F_03C0)
}
