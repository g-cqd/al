/// C11-Seed-Safe Pure-`al` Single-Pass ARM64 Machine-Code Encoder (`compiler/tpde/arm64.al`, `t623`).
///
/// Zero `al.std.*` imports (`W0207`-clean), zero heap allocations (`no_alloc`, `no_recursion`),
/// zero `pub static let`, zero `Span = [...]` literals. All instruction encodings are hardware-verified
/// against Apple `clang -arch arm64 -march=armv8.5-a+crypto+lse` + `llvm-objdump` and RUP-certified
/// with exact 32-bit opcode-class and register-bitfield `ensures` postconditions (`t926`).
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

    /// Encodes the ARM64 64-bit `sf` top bit (`0x8000_0000` when `is64`, `0` otherwise).
    pub static fun sf(_ is64: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result <= 0x8000_0000
    } {
        if is64 { return 0x8000_0000 }
        0x0000_0000
    }

    /// Encodes a 3-register ARM64 instruction word (`base + rm<<16 + rn<<5 + rd` over disjoint bitfields).
    pub static fun enc3(_ base: u32, rd: u32, rn: u32, rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires (base & 0x001F_03FF) == 0 && base <= 0xFFE0_FC00
        ensures result >= base && result <= base +% 0x001F_03FF
        ensures (result & 0x1F) == (rd & 0x1F)
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
        ensures ((result >> 16) & 0x1F) == (rm & 0x1F)
    } {
        base +% ((rm & 31) << 16) +% ((rn & 31) << 5) +% (rd & 31)
    }

    /// Encodes a 2-register ARM64 instruction word (`base + rn<<5 + rd` over disjoint bitfields).
    pub static fun enc2(_ base: u32, rd: u32, rn: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires (base & 0x03FF) == 0 && base <= 0xFFFF_FC00
        ensures result >= base && result <= base +% 0x03FF
        ensures (result & 0x1F) == (rd & 0x1F)
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
    } {
        base +% ((rn & 31) << 5) +% (rd & 31)
    }

    /// Encodes `MOVZ`/`MOVK xd, #imm16, LSL #(hw * 16)` (`hw` in `0..=3`).
    pub static fun encodeMovWide(isMovk: bool, rd: u32, imm16: u32, hw: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires hw <= 3
        ensures result >= 0xD280_0000 && result <= 0xF2FF_FFFF
        ensures (result & 0x1F) == (rd & 0x1F)
        ensures ((result >> 5) & 0xFFFF) == (imm16 & 0xFFFF)
        ensures ((result >> 21) & 3) == hw
        ensures (result & 0xFF80_0000) == (isMovk ? 0xF280_0000 : 0xD280_0000)
    } {
        let base: u32 = isMovk ? 0xF280_0000 : 0xD280_0000
        base +% ((hw & 3) << 21) +% ((imm16 & 0xFFFF) << 5) +% (rd & 31)
    }

    /// Encodes `ADD`/`ADDS`/`SUB`/`SUBS` (shifted register) with exact opcode, `sf`, `sub`, and `S` flags.
    pub static fun encodeAddSub(isSub: bool, is64: bool, setFlags: bool, rd: u32, rn: u32, rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x0B00_0000 && result <= 0xEB1F_03FF
        ensures (result & 0x1F) == (rd & 0x1F)
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
        ensures ((result >> 16) & 0x1F) == (rm & 0x1F)
        ensures ((result >> 24) & 0x1F) == 0x0B
    } {
        let base: u32 = (is64 ? 0x8000_0000 : 0) +% (isSub ? 0x4B00_0000 : 0x0B00_0000) +% (setFlags ? 0x2000_0000 : 0)
        base +% ((rm & 31) << 16) +% ((rn & 31) << 5) +% (rd & 31)
    }

    /// Encodes 64-bit ALU op (`0`=MUL, `1`=AND, `2`=ORR, `3`=EOR, `4`=LSLV, `5`=LSRV, `6`=ASRV, `7`=UDIV, `8`=SDIV).
    pub static fun encodeAlu64(op: u32, rd: u32, rn: u32, rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x8A00_0000 && result <= 0xCA1F_03FF
        ensures (result & 0x1F) == (rd & 0x1F)
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
        ensures ((result >> 16) & 0x1F) == (rm & 0x1F)
        ensures op == 0 ==> (result >= 0x9B00_7C00 && result <= 0x9B1F_7FFF)
        ensures op == 1 ==> (result >= 0x8A00_0000 && result <= 0x8A1F_03FF)
        ensures op == 2 ==> (result >= 0xAA00_0000 && result <= 0xAA1F_03FF)
        ensures op == 3 ==> (result >= 0xCA00_0000 && result <= 0xCA1F_03FF)
        ensures op == 4 ==> (result >= 0x9AC0_2000 && result <= 0x9ADF_23FF)
        ensures op == 5 ==> (result >= 0x9AC0_2400 && result <= 0x9ADF_27FF)
        ensures op == 6 ==> (result >= 0x9AC0_2800 && result <= 0x9ADF_2BFF)
        ensures op == 7 ==> (result >= 0x9AC0_0800 && result <= 0x9ADF_0BFF)
    } {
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
        base +% ((rm & 31) << 16) +% ((rn & 31) << 5) +% (rd & 31)
    }

    /// Encodes `MSUB xd, xn, xm, xa` (`0x9B00_8000`).
    pub static fun encodeMsub64(rd: u32, rn: u32, rm: u32, ra: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x9B00_8000 && result <= 0x9B1F_FFFF
        ensures (result & 0x1F) == (rd & 0x1F)
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
        ensures ((result >> 10) & 0x1F) == (ra & 0x1F)
        ensures ((result >> 16) & 0x1F) == (rm & 0x1F)
    } {
        0x9B00_8000 +% ((rm & 31) << 16) +% ((ra & 31) << 10) +% ((rn & 31) << 5) +% (rd & 31)
    }

    /// Encodes `CMP xn, xm` (`SUBS xzr, xn, xm`, `0xEB00_001F`).
    pub static fun encodeCmp64(rn: u32, rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0xEB00_001F && result <= 0xEB1F_03FF
        ensures (result & 0x1F) == 31
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
        ensures ((result >> 16) & 0x1F) == (rm & 0x1F)
    } {
        0xEB00_001F +% ((rm & 31) << 16) +% ((rn & 31) << 5)
    }

    /// Encodes `CSET xd, cond` (`CSINC xd, xzr, xzr, invert(cond)`).
    pub static fun encodeCset64(rd: u32, cond: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x9A9F_07E0 && result <= 0x9A9F_F7FF
        ensures (result & 0x1F) == (rd & 0x1F)
        ensures ((result >> 12) & 0xF) == ((cond & 0xF) ^ 1)
    } {
        let invCond: u32 = ((cond & 0xF) ^ 1) & 0xF
        0x9A9F_07E0 +% (invCond << 12) +% (rd & 31)
    }

    /// Encodes `CSEL xd, xn, xm, cond` (`0x9A80_0000`).
    pub static fun encodeCsel64(rd: u32, rn: u32, rm: u32, cond: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x9A80_0000 && result <= 0x9A9F_F3FF
        ensures (result & 0x1F) == (rd & 0x1F)
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
        ensures ((result >> 12) & 0xF) == (cond & 0xF)
        ensures ((result >> 16) & 0x1F) == (rm & 0x1F)
    } {
        0x9A80_0000 +% ((rm & 31) << 16) +% ((cond & 0xF) << 12) +% ((rn & 31) << 5) +% (rd & 31)
    }

    /// Encodes 64-bit unsigned-offset `LDR`/`STR xt, [xn, #(imm12 * 8)]`.
    pub static fun encodeLdrStr64(isStore: bool, rt: u32, rn: u32, imm12: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0xF900_0000 && result <= 0xF97F_FFFF
        ensures (result & 0x1F) == (rt & 0x1F)
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
        ensures ((result >> 10) & 0xFFF) == (imm12 & 0xFFF)
    } {
        (isStore ? 0xF900_0000 : 0xF940_0000) +% ((imm12 & 0xFFF) << 10) +% ((rn & 31) << 5) +% (rt & 31)
    }

    /// Encodes `BLR xn` (`0xD63F_0000`).
    pub static fun encodeBlr(rn: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0xD63F_0000 && result <= 0xD63F_03E0
        ensures ((result >> 5) & 0x1F) == (rn & 0x1F)
        ensures (result & 0xFFFF_FC1F) == 0xD63F_0000
    } {
        0xD63F_0000 +% ((rn & 31) << 5)
    }

    /// Encodes `RET` (`0xD65F_03C0`).
    pub static fun encodeRet() -> u32
    spec { effects no_alloc, no_recursion; ensures result == 0xD65F_03C0 } {
        0xD65F_03C0
    }

    /// Encodes ARMv8.4 `MSR DIT, #1/#0` (`0xD503_415F` / `0xD503_405F`).
    pub static fun encodeMsrDit(enable: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0xD503_405F && result <= 0xD503_415F
        ensures (result & 0xFFFF_FEFF) == 0xD503_405F
    } {
        enable ? 0xD503_415F : 0xD503_405F
    }

    /// Encodes `B #delta` (`0x1400_0000 | imm26`).
    pub static fun encodeBranch(delta: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x1400_0000 && result <= 0x17FF_FFFF
        ensures (result & 0xFC00_0000) == 0x1400_0000
        ensures (result & 0x03FF_FFFF) == (delta & 0x03FF_FFFF)
    } {
        0x1400_0000 +% (delta & 0x03FF_FFFF)
    }

    /// Encodes `CBNZ xt, #delta` (`0xB500_0000 | imm19<<5 | rt`).
    pub static fun encodeCbnz(rt: u32, delta: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0xB500_0000 && result <= 0xB5FF_FFFF
        ensures (result & 0xFF00_0000) == 0xB500_0000
        ensures (result & 0x1F) == (rt & 0x1F)
    } {
        0xB500_0000 +% ((delta & 0x7_FFFF) << 5) +% (rt & 31)
    }

    /// Emits `MOVZ`/`MOVK` sequence loading a full 64-bit immediate `val` into `xd`.
    pub static fun emitMovImm64(rd: u32, _ val: u64, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let w0 = (val & 0xFFFF) as u32
        if !TpdeArm64Enc.push(TpdeArm64Enc.encodeMovWide(isMovk: false, rd: rd, imm16: w0, hw: 0), &code, &pos) { return false }
        let w1 = ((val >> 16) & 0xFFFF) as u32
        if w1 != 0 && !TpdeArm64Enc.push(TpdeArm64Enc.encodeMovWide(isMovk: true, rd: rd, imm16: w1, hw: 1), &code, &pos) { return false }
        let w2 = ((val >> 32) & 0xFFFF) as u32
        if w2 != 0 && !TpdeArm64Enc.push(TpdeArm64Enc.encodeMovWide(isMovk: true, rd: rd, imm16: w2, hw: 2), &code, &pos) { return false }
        let w3 = ((val >> 48) & 0xFFFF) as u32
        if w3 != 0 && !TpdeArm64Enc.push(TpdeArm64Enc.encodeMovWide(isMovk: true, rd: rd, imm16: w3, hw: 3), &code, &pos) { return false }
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
        let w: u32 = TpdeArm64Enc.encodeAddSub(isSub: isSub, is64: is64, setFlags: !provenNoOverflow, rd: rd, rn: rn, rm: rm)
        if !TpdeArm64Enc.push(w, &code, &pos) { return false }
        if provenNoOverflow { return true }
        TpdeArm64Enc.push(0x5400_0047, &code, &pos) && TpdeArm64Enc.push(0xD420_0020, &code, &pos)
    }

    /// Emits 64-bit ALU op (`op`: `0`=MUL, `1`=AND, `2`=ORR, `3`=EOR, `4`=LSLV, `5`=LSRV, `6`=ASRV, `7`=UDIV, `8`=SDIV).
    pub static fun emitAlu64(op: u32, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeAlu64(op: op, rd: rd, rn: rn, rm: rm), &code, &pos)
    }

    /// Emits `MSUB rd, rn, rm, ra` (`rd = ra - rn * rm`) for unsigned/signed remainder.
    pub static fun emitMsub64(rd: u32, rn: u32, rm: u32, ra: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeMsub64(rd: rd, rn: rn, rm: rm, ra: ra), &code, &pos)
    }

    /// Emits `CMP xn, xm` (`SUBS xzr, xn, xm`).
    pub static fun emitCmp64(rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeCmp64(rn: rn, rm: rm), &code, &pos)
    }

    /// Emits `CSET xd, cond` (`CSINC xd, xzr, xzr, invert(cond)`):
    /// `cond`: `0`=EQ, `1`=NE, `2`=CS/HS, `3`=CC/LO, `8`=HI, `9`=LS, `10`=GE, `11`=LT, `12`=GT, `13`=LE.
    pub static fun emitCset64(rd: u32, cond: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeCset64(rd: rd, cond: cond), &code, &pos)
    }

    /// Emits `CSEL xd, xn, xm, cond` (`cond` = ARM64 condition code, e.g. `1` = NE).
    pub static fun emitCsel64(rd: u32, rn: u32, rm: u32, cond: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeCsel64(rd: rd, rn: rn, rm: rm, cond: cond), &code, &pos)
    }

    /// Encodes `UMULH` (`!isSigned`, `0x9BC0_7C00`) or `SMULH` (`isSigned`, `0x9B40_7C00`).
    pub static fun encodeMulh(isSigned: bool, rd: u32, rn: u32, rm: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x9B40_7C00 && result <= 0x9BDF_7FFF
        ensures (result & 0x1F) == (rd & 0x1F) && ((result >> 5) & 0x1F) == (rn & 0x1F) && ((result >> 16) & 0x1F) == (rm & 0x1F)
    } {
        (isSigned ? 0x9B40_7C00 : 0x9BC0_7C00) +% ((rm & 31) << 16) +% ((rn & 31) << 5) +% (rd & 31)
    }

    /// Encodes 128-bit NEON `LD1` (`0x4C40_7000`) / `ST1` (`0x4C00_7000`).
    pub static fun encodeNeonLdSt1(isStore: bool, vt: u32, rn: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0x4C00_7000 && result <= 0x4C40_73FF
        ensures (result & 0x1F) == (vt & 0x1F) && ((result >> 5) & 0x1F) == (rn & 0x1F)
    } {
        (isStore ? 0x4C00_7000 : 0x4C40_7000) +% ((rn & 31) << 5) +% (vt & 31)
    }

    /// Encodes ARMv8.1 `LDAR` (`0xC8DF_FC00`) / `STLR` (`0xC89F_FC00`).
    pub static fun encodeAtomicLdSt(isStore: bool, rt: u32, rn: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0xC89F_FC00 && result <= 0xC8DF_FFFF
        ensures (result & 0x1F) == (rt & 0x1F) && ((result >> 5) & 0x1F) == (rn & 0x1F)
    } {
        (isStore ? 0xC89F_FC00 : 0xC8DF_FC00) +% ((rn & 31) << 5) +% (rt & 31)
    }

    /// Encodes ARMv8.1 LSE `CASAL` (`0xC8E0_FC00`) / `LDADDAL` (`0xF8E0_0000`).
    pub static fun encodeLseRmw64(isCas: bool, rs: u32, rt: u32, rn: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 0xC8E0_FC00 && result <= 0xF8FF_03FF
        ensures (result & 0x1F) == (rt & 0x1F) && ((result >> 5) & 0x1F) == (rn & 0x1F) && ((result >> 16) & 0x1F) == (rs & 0x1F)
    } {
        (isCas ? 0xC8E0_FC00 : 0xF8E0_0000) +% ((rs & 31) << 16) +% ((rn & 31) << 5) +% (rt & 31)
    }

    /// Emits `UMULH` (`!isSigned`) or `SMULH` (`isSigned`).
    pub static fun emitMulh(isSigned: bool, rd: u32, rn: u32, rm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeMulh(isSigned: isSigned, rd: rd, rn: rn, rm: rm), &code, &pos)
    }

    /// Emits 128-bit NEON load/store (`LD1`/`ST1`) and vector op (`ADD.16B`/`EOR.16B`/`TBL`/`PMULL`/`PMULL2`).
    pub static fun emitNeonLdSt1(isStore: bool, vt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeNeonLdSt1(isStore: isStore, vt: vt, rn: rn), &code, &pos)
    }

    pub static fun emitNeonOp(op: u32, vd: u32, vn: u32, vm: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let base: u32 = op == 0 ? 0x4E20_8400 : (op == 1 ? 0x6E20_1C00 : (op == 2 ? 0x4E00_0000 : (op == 3 ? 0x0EE0_E000 : 0x4EE0_E000)))
        TpdeArm64Enc.push(TpdeArm64Enc.enc3(base, rd: vd, rn: vn, rm: vm), &code, &pos)
    }

    /// Emits ARMv8.1 LSE atomics (`LDAR`/`STLR`, `LDADDAL`/`CASAL`) and ARMv8.4 `MSR DIT` + `SB`.
    pub static fun emitAtomicLdSt(isStore: bool, rt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeAtomicLdSt(isStore: isStore, rt: rt, rn: rn), &code, &pos)
    }

    pub static fun emitLseRmw64(isCas: bool, rs: u32, rt: u32, rn: u32, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeLseRmw64(isCas: isCas, rs: rs, rt: rt, rn: rn), &code, &pos)
    }

    pub static fun emitMsrDit(enable: bool, code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeMsrDit(enable: enable), &code, &pos)
    }

    /// Emits `B #0` placeholder, `CBNZ xReg, #0` placeholder, and `RET` (`0xD65F_03C0`).
    pub static fun emitBranchPlaceholder(code: inout Span<u32>, pos: inout Span<usize>, patchIdx: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchIdx.count >= 1 } {
        patchIdx[0] = pos[0]
        TpdeArm64Enc.push(TpdeArm64Enc.encodeBranch(delta: 0), &code, &pos)
    }

    pub static fun emitCbnzPlaceholder(rt: u32, code: inout Span<u32>, pos: inout Span<usize>, patchIdx: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 && patchIdx.count >= 1 } {
        patchIdx[0] = pos[0]
        TpdeArm64Enc.push(TpdeArm64Enc.encodeCbnz(rt: rt, delta: 0), &code, &pos)
    }

    pub static fun patchBranch(branchIdx: usize, targetIdx: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if branchIdx >= code.count { return false }
        let delta: i64 = (targetIdx as i64) -% (branchIdx as i64)
        code[branchIdx] = TpdeArm64Enc.encodeBranch(delta: delta as u32)
        true
    }

    pub static fun patchCbnz(branchIdx: usize, targetIdx: usize, code: inout Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if branchIdx >= code.count { return false }
        let delta: i64 = (targetIdx as i64) -% (branchIdx as i64)
        let rt: u32 = code[branchIdx] & 31
        code[branchIdx] = TpdeArm64Enc.encodeCbnz(rt: rt, delta: delta as u32)
        true
    }

    pub static fun emitRet(code: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        TpdeArm64Enc.push(TpdeArm64Enc.encodeRet(), &code, &pos)
    }

    private static fun hasReads(_ op: u32) -> bool
    spec { effects no_alloc, no_recursion } { op != 0 && op != 1 && op != 32 && op != 33 && op != 39 }

    private static fun hasRhsRead(_ op: u32) -> bool
    spec { effects no_alloc, no_recursion } { op != 21 && op != 22 && op != 54 && op != 31 }

    /// Computes 1-based last-use instruction index for vregs `0..1023` in flat `LlvmBuilder` IR.
    pub static fun buildLastUse1024(_ ir: Span<u64>, instCount: usize, lastUse: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires lastUse.count >= 1024 } {
        for i in 0..instCount {
            if i *% 2 +% 1 >= ir.count { break }
            let w0: u64 = ir[i *% 2]
            let op = (w0 & 0xFF) as u32
            if !TpdeArm64Enc.hasReads(op) { continue }
            let step = (i +% 1) as u32
            let lhs = ((w0 >> 32) & 0xFFFF) as u32
            let rhs = ((w0 >> 48) & 0xFFFF) as u32
            if lhs < 1024 { lastUse[lhs as usize] = step }
            if TpdeArm64Enc.hasRhsRead(op) && rhs < 1024 { lastUse[rhs as usize] = step }
            if op == 23 && (ir[i *% 2 +% 1] & 0xFFFF) < 1024 { lastUse[(ir[i *% 2 +% 1] & 0xFFFF) as usize] = step }
        }
    }

    private static fun reclaimOneReg(v: u32, step: u32, origFree: u32, maxReg: u8, _ regMap: Span<u8>, _ lastUse: Span<u32>, freeMask: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires maxReg <= 32 && regMap.count >= 1024 && lastUse.count >= 1024 && freeMask.count >= 1 } {
        if v < 1024 && lastUse[v as usize] == step && regMap[v as usize] < maxReg {
            freeMask[0] |= origFree & ((1 as u32) << (regMap[v as usize] as u32))
        }
    }

    /// Reclaims physical registers for operands whose last use is `step`, masked by `origFree`.
    pub static fun reclaimDead1024(_ w0: u64, _ aux: u64, step: u32, origFree: u32, maxReg: u8, _ regMap: Span<u8>, _ lastUse: Span<u32>, freeMask: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires maxReg <= 32 && regMap.count >= 1024 && lastUse.count >= 1024 && freeMask.count >= 1 } {
        let op = (w0 & 0xFF) as u32
        if !TpdeArm64Enc.hasReads(op) { return }
        TpdeArm64Enc.reclaimOneReg(v: ((w0 >> 32) & 0xFFFF) as u32, step: step, origFree: origFree, maxReg: maxReg, regMap, lastUse, &freeMask)
        if TpdeArm64Enc.hasRhsRead(op) { TpdeArm64Enc.reclaimOneReg(v: ((w0 >> 48) & 0xFFFF) as u32, step: step, origFree: origFree, maxReg: maxReg, regMap, lastUse, &freeMask) }
        if op == 23 { TpdeArm64Enc.reclaimOneReg(v: (aux & 0xFFFF) as u32, step: step, origFree: origFree, maxReg: maxReg, regMap, lastUse, &freeMask) }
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
