/// ARM64 Instruction Decoder and Register/Stack/NEON Taint Propagator (`proven`).
///
/// Decodes raw 32-bit little-endian AArch64 opcodes without external disassembly and tracks
/// taint across general-purpose registers, NEON vectors, condition flags (`NZCV`), and
/// `[SP]` / `[X29]` frame-pointer spill slots for `PostRaCtCert` (`al cert-ct v2`).
///
/// Handles:
/// - Conditional & indirect branches (`CBZ`/`CBNZ`/`TBZ`/`TBNZ`/`B.cond`/`BR`/`BLR`/`BRAA*`/`BLRAA*`)
/// - Variable-latency divisions (`UDIV`/`SDIV`)
/// - Register-offset, base+imm, pair, pre/post-index, and atomic/LSE loads & stores (`LDAR`/`STLR`/`LDADD`/`CAS`)
/// - 32/64-bit GPR and 64/128-bit NEON spills to `[SP]` and `[X29]` (`STR`/`STUR`/`STP`)
/// - ARM64 PAC (`PACIASP`/`AUTIASP`/`RETAA`/`RETAB`/`BTI`) & `__stack_chk_guard` safe decoding
/// - Exact ARM64 branch-target decoding (`B`, `B.cond`, `CBZ`/`CBNZ`, `TBZ`/`TBNZ`, `BL`) for CFG fixpoints
proven mod compiler.verify.post_ra_ct_insn

/// Pure AArch64 opcode classifier and single-instruction taint/violation evaluator.
pub struct PostRaCtInsn {
    /// Violation bit for secret-dependent conditional or indirect branches.
    pub static fun maskSecretBranch() -> u32
    spec { effects no_alloc, no_recursion } { 1 }

    /// Violation bit for secret-dependent variable-latency division (`UDIV`/`SDIV`).
    pub static fun maskSecretDiv() -> u32
    spec { effects no_alloc, no_recursion } { 2 }

    /// Violation bit for unsplit secret GPR or NEON stack/frame spills (`STR`/`STUR`/`STP`).
    pub static fun maskSecretDmpSpill() -> u32
    spec { effects no_alloc, no_recursion } { 4 }

    /// Violation bit for secret-indexed or secret-base memory access.
    pub static fun maskSecretMemIndex() -> u32
    spec { effects no_alloc, no_recursion } { 32 }

    private static fun regBit(_ reg: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        reg < 31 ? ((1 as u32) << reg) : 0
    }

    private static fun isRegTainted(_ gprMask: u32, _ reg: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        reg < 31 && (gprMask & ((1 as u32) << reg)) != 0
    }

    private static fun isVecTainted(_ vecMask: u32, _ reg: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        reg < 32 && (vecMask & ((1 as u32) << reg)) != 0
    }

    private static fun isSpOrFp(_ rn: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        rn == 31 || rn == 29
    }

    /// Returns `true` when `w` is a function return (`RET`, `RETAA`, `RETAB`).
    pub static fun isReturnInsn(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0xFFFF_FC1F) == 0xD65F_0000 || w == 0xD65F_0BFF || w == 0xD65F_0FFF
    }

    /// Returns `true` when `w` is a safe ARM64 PAC/BTI/NOP prologue or epilogue hint.
    pub static fun isPacOrHintInsn(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        w == 0xD503_201F || w == 0xD503_20FF
            || w == 0xD503_233F || w == 0xD503_237F
            || w == 0xD503_23BF || w == 0xD503_23FF
            || (w & 0xFFFF_FF3F) == 0xD503_241F
            || (w & 0xFFFF_C000) == 0xDAC1_0000
    }

    /// Classifies control-flow transfer: `0` = fallthrough, `1` = uncond `B`, `2` = cond branch, `3` = terminator (`RET`/`BR`), `4` = `BL`.
    pub static fun branchKind(_ w: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (w & 0xFC00_0000) == 0x1400_0000 {
            return 1
        }
        if (w & 0xFC00_0000) == 0x9400_0000 {
            return 4
        }
        if PostRaCtInsn.isCondBranchFlags(w) || PostRaCtInsn.isCondBranchReg(w) {
            return 2
        }
        if PostRaCtInsn.isReturnInsn(w) || (w & 0xFFFF_FC1F) == 0xD61F_0000
            || (w & 0xFFFF_F81F) == 0xD61F_081F || (w & 0xFFFF_F800) == 0xD71F_0800
        {
            return 3
        }
        0
    }

    /// Returns the signed word-offset delta of an ARM64 `B`/`BL`/`B.cond`/`CBZ`/`CBNZ`/`TBZ`/`TBNZ`.
    pub static fun branchTargetDelta(_ w: u32) -> i32
    spec { effects no_alloc, no_recursion } {
        if (w & 0x7C00_0000) == 0x1400_0000 {
            let u: u32 = w & 0x03FF_FFFF
            return ((u & 0x0200_0000) != 0 ? (u | 0xFC00_0000) : u) as i32
        }
        if PostRaCtInsn.isCondBranchFlags(w) || (w & 0x7E00_0000) == 0x3400_0000 {
            let u: u32 = (w >> 5) & 0x0007_FFFF
            return ((u & 0x0004_0000) != 0 ? (u | 0xFFF8_0000) : u) as i32
        }
        if (w & 0x7E00_0000) == 0x3600_0000 {
            let u: u32 = (w >> 5) & 0x0000_3FFF
            return ((u & 0x0000_2000) != 0 ? (u | 0xFFFF_C000) : u) as i32
        }
        0
    }

    /// Returns `true` when `w` encodes a 32/64-bit GPR spill (`STR`/`STUR`/`STP`) to `[SP]` or `[X29]`.
    pub static fun isGprSpillToSp(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let rn: u32 = (w >> 5) & 31
        if !PostRaCtInsn.isSpOrFp(rn) {
            return false
        }
        if (w & 0xBFC0_0000) == 0xB900_0000 || (w & 0xBFE0_0000) == 0xB800_0000 {
            return true
        }
        let top: u32 = w & 0x7E40_0000
        top == 0x2800_0000 || top == 0x2900_0000 || top == 0x2980_0000
    }

    /// Returns `true` when `w` encodes a 64/128-bit NEON spill (`STR`/`STUR`/`STP`) to `[SP]` or `[X29]`.
    pub static fun isNeonSpillToSp(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let rn: u32 = (w >> 5) & 31
        if !PostRaCtInsn.isSpOrFp(rn) {
            return false
        }
        if (w & 0xFFC0_0000) == 0x3D80_0000 || (w & 0xFFE0_0000) == 0x3C80_0000
            || (w & 0xFFC0_0000) == 0xFD00_0000 || (w & 0xFFE0_0000) == 0xFC00_0000
        {
            return true
        }
        let top: u32 = w & 0x3E40_0000
        (w & 0xC000_0000) != 0 && (top == 0x2C00_0000 || top == 0x2D00_0000 || top == 0x2D80_0000)
    }

    /// Returns `true` when `w` is a register-tested conditional branch (`CBZ`/`CBNZ`/`TBZ`/`TBNZ`).
    pub static fun isCondBranchReg(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let m: u32 = w & 0x7E00_0000
        m == 0x3400_0000 || m == 0x3600_0000
    }

    /// Returns `true` when `w` is a flag-tested conditional branch (`B.cond`).
    pub static fun isCondBranchFlags(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0xFF00_0010) == 0x5400_0000
    }

    /// Returns `true` when `w` is a variable-latency division (`UDIV` `0x0800` or `SDIV` `0x0C00`).
    pub static fun isDivInsn(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0x7FE0_F800) == 0x1AC0_0800
    }

    private static fun isDataProcImm(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0x1C00_0000) == 0x1000_0000
    }

    private static fun isDataProcReg(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0x0E00_0000) == 0x0A00_0000 || (w & 0x1E00_0000) == 0x1A00_0000
    }

    private static fun setsFlags(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        // Covers ANDS imm (TST), ADDS/SUBS imm/shifted/extended, ANDS reg, ADCS/SBCS, and CCMP/CCMN.
        (w & 0x7F80_0000) == 0x7200_0000
            || (w & 0x3FE0_0400) == 0x3A40_0000
            || (((w & 0x1F00_0000) == 0x1100_0000 || (w & 0x1F00_0000) == 0x0B00_0000
                || (w & 0x1F00_0000) == 0x0A00_0000 || (w & 0x1FE0_FC00) == 0x1A00_0000)
            && (w & 0x2000_0000) != 0)
    }

    /// Returns `true` when `w` is an indirect branch or call (`BR`/`BLR`/`BRAA*`/`BLRAA*`).
    pub static fun isIndirectBranchReg(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0xFFFF_FC1F) == 0xD61F_0000 || (w & 0xFFFF_FC1F) == 0xD63F_0000
            || (w & 0xFFFF_F81F) == 0xD61F_081F || (w & 0xFFFF_F81F) == 0xD63F_081F
            || (w & 0xFFFF_F800) == 0xD71F_0800 || (w & 0xFFFF_F800) == 0xD73F_0800
    }

    /// Returns `true` when `w` encodes a register-offset load or store (`[Xn, Xm]`).
    pub static fun isRegOffsetMem(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0x3B20_0C00) == 0x3820_0800
    }

    /// Returns `true` when `w` encodes a base+immediate or atomic/exclusive load/store (`[Xn, #imm]`, `LDUR`/`STUR`, `LDP`/`STP`, `LDAR`/`STLR`/`LDAXR`/`LDADD`/`CAS`).
    pub static fun isBaseOffsetMem(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0x3B00_0000) == 0x3900_0000
            || (w & 0x3B20_0000) == 0x3800_0000
            || (w & 0x3A00_0000) == 0x2800_0000
            || (w & 0x3F00_0000) == 0x0800_0000
            || (w & 0x3B20_0C00) == 0x3820_0000
    }

    private static fun setGprBit(st: inout Span<u64>, rd: u32, tainted: bool, setFlags: bool)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let gpr = st[0] as u32
        let nb: u32 = PostRaCtInsn.regBit(rd)
        st[0] = (tainted ? (gpr | nb) : (gpr & (0xFFFF_FFFF ^ nb))) as u64
        if setFlags {
            st[2] = tainted ? 1 : 0
        }
    }

    private static fun stackSlotBit(_ w: u32, isPair: bool) -> u32
    spec { effects no_alloc, no_recursion } {
        let rn: u32 = (w >> 5) & 31
        let baseOff: u32 = rn == 29 ? 32 : 0
        let idx: u32 = isPair ? ((w >> 15) & 31) : (((w & 0x3B00_0000) == 0x3900_0000 ? (w >> 10) : (w >> 12)) & 31)
        baseOff +% idx
    }

    private static fun updateGprImmTaint(_ w: u32, gpr: u32, rd: u32, rn: u32, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        if (w & 0x1F00_0000) == 0x1000_0000 {
            PostRaCtInsn.setGprBit(&st, rd: rd, tainted: false, setFlags: false)
            return
        }
        if (w & 0x1F80_0000) == 0x1280_0000 {
            if (w & 0x6000_0000) != 0x6000_0000 {
                PostRaCtInsn.setGprBit(&st, rd: rd, tainted: false, setFlags: false)
            }
            return
        }
        PostRaCtInsn.setGprBit(&st, rd: rd, tainted: PostRaCtInsn.isRegTainted(gpr, rn), setFlags: PostRaCtInsn.setsFlags(w))
    }

    private static fun updateGprRegTaint(_ w: u32, gpr: u32, rd: u32, rn: u32, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let rm: u32 = (w >> 16) & 31
        let ra: u32 = (w >> 10) & 31
        let isCcmp: bool = (w & 0x3FE0_0400) == 0x3A40_0000
        let rmT: bool = (!isCcmp || (w & 0x0000_0800) == 0) && PostRaCtInsn.isRegTainted(gpr, rm)
        let raT: bool = (w & 0x1F00_0000) == 0x1B00_0000 && PostRaCtInsn.isRegTainted(gpr, ra)
        let flT: bool = ((w & 0x1FE0_0000) == 0x1A80_0000 || isCcmp) && st[2] != 0
        let srcT: bool = PostRaCtInsn.isRegTainted(gpr, rn) || rmT || raT || flT
        if isCcmp {
            st[2] = srcT ? 1 : 0
            return
        }
        PostRaCtInsn.setGprBit(&st, rd: rd, tainted: srcT, setFlags: PostRaCtInsn.setsFlags(w))
    }

    private static fun updateGprTaint(_ w: u32, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let gpr = st[0] as u32
        let rd: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        if PostRaCtInsn.isDataProcImm(w) {
            PostRaCtInsn.updateGprImmTaint(w, gpr: gpr, rd: rd, rn: rn, &st)
            return
        }
        if PostRaCtInsn.isDataProcReg(w) {
            PostRaCtInsn.updateGprRegTaint(w, gpr: gpr, rd: rd, rn: rn, &st)
        }
    }

    private static fun updateStackReloadTaint(_ w: u32, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let rt: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        let gpr = st[0] as u32
        if PostRaCtInsn.isSpOrFp(rn) {
            if (w & 0xBFC0_0000) == 0xB940_0000 || (w & 0xBFE0_0000) == 0xB840_0000 {
                let sT: bool = ((st[3] >> (PostRaCtInsn.stackSlotBit(w, isPair: false) as u64)) & 1) != 0
                PostRaCtInsn.setGprBit(&st, rd: rt, tainted: sT, setFlags: false)
                return
            }
            let ldpTop: u32 = w & 0x7E40_0000
            if ldpTop == 0x2840_0000 || ldpTop == 0x2940_0000 || ldpTop == 0x29C0_0000 {
                let sT: bool = ((st[3] >> (PostRaCtInsn.stackSlotBit(w, isPair: true) as u64)) & 1) != 0
                PostRaCtInsn.setGprBit(&st, rd: rt, tainted: sT, setFlags: false)
                PostRaCtInsn.setGprBit(&st, rd: (w >> 10) & 31, tainted: sT, setFlags: false)
            }
            return
        }
        // Public global loads (e.g. `___stack_chk_guard` via untainted `ADRP` base `rn >= 8`) clear stale dest taint.
        if rn >= 8 && !PostRaCtInsn.isRegTainted(gpr, rn)
            && ((w & 0xBFC0_0000) == 0xB940_0000 || (w & 0xBFE0_0000) == 0xB840_0000)
        {
            PostRaCtInsn.setGprBit(&st, rd: rt, tainted: false, setFlags: false)
        }
    }

    private static fun updateMemAndVecTaint(_ w: u32, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let gpr = st[0] as u32
        let vec = st[1] as u32
        let rt: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        if (w & 0x5F20_FC00) == 0x1E20_0000 || (w & 0xBFE0_FC00) == 0x0E00_0C00 {
            let fromGpr: bool = (w & 0x0001_0000) != 0 || (w & 0xBFE0_FC00) == 0x0E00_0C00
            if fromGpr {
                if PostRaCtInsn.isRegTainted(gpr, rn) {
                    st[1] = (vec | ((1 as u32) << rt)) as u64
                }
            } else if PostRaCtInsn.isVecTainted(vec, rn) {
                st[0] = (gpr | PostRaCtInsn.regBit(rt)) as u64
            }
            return
        }
        if (w & 0x9F20_0400) == 0x0E20_0400 {
            let rm: u32 = (w >> 16) & 31
            if PostRaCtInsn.isVecTainted(vec, rn) || PostRaCtInsn.isVecTainted(vec, rm) {
                st[1] = (vec | ((1 as u32) << rt)) as u64
            }
            return
        }
        PostRaCtInsn.updateStackReloadTaint(w, &st)
    }

    private static fun auditSpill(_ w: u32, st: inout Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4 && stats.count >= 6
    } {
        let rt: u32 = w & 31
        let rt2: u32 = (w >> 10) & 31
        if PostRaCtInsn.isGprSpillToSp(w) {
            let gpr = st[0] as u32
            let isPair: bool = (w & 0x7C40_0000) == 0x2800_0000
            let slotBit: u32 = PostRaCtInsn.stackSlotBit(w, isPair: isPair)
            if PostRaCtInsn.isRegTainted(gpr, rt) || (isPair && PostRaCtInsn.isRegTainted(gpr, rt2)) {
                if collectStats {
                    stats[3] +%= 1
                }
                st[3] |= (1 as u64) << (slotBit as u64)
                return PostRaCtInsn.maskSecretDmpSpill()
            }
            // Untainted store to stack/FP slot (e.g. `___stack_chk_guard` canary store) clears that slot's taint.
            st[3] &= (0xFFFF_FFFF_FFFF_FFFF ^ ((1 as u64) << (slotBit as u64)))
        } else if PostRaCtInsn.isNeonSpillToSp(w) {
            let vec = st[1] as u32
            let isPair: bool = (w & 0x3C40_0000) == 0x2C00_0000
            if PostRaCtInsn.isVecTainted(vec, rt) || (isPair && PostRaCtInsn.isVecTainted(vec, rt2)) {
                if collectStats {
                    stats[3] +%= 1
                }
                return PostRaCtInsn.maskSecretDmpSpill()
            }
        }
        0
    }

    private static fun auditMemIndex(_ w: u32, _ st: Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4 && stats.count >= 6
    } {
        let gpr = st[0] as u32
        let rn: u32 = (w >> 5) & 31
        let regOffHit: bool = PostRaCtInsn.isRegOffsetMem(w) && (PostRaCtInsn.isRegTainted(gpr, (w >> 16) & 31) || PostRaCtInsn.isRegTainted(gpr, rn))
        let baseOffHit: bool = PostRaCtInsn.isBaseOffsetMem(w) && PostRaCtInsn.isRegTainted(gpr, rn)
        if regOffHit || baseOffHit {
            if collectStats {
                stats[3] +%= 1
            }
            return PostRaCtInsn.maskSecretMemIndex()
        }
        0
    }

    private static fun auditBranchOrDiv(_ w: u32, _ st: Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4 && stats.count >= 6
    } {
        var vio: u32 = 0
        let gpr = st[0] as u32
        let rt: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        if (PostRaCtInsn.isCondBranchReg(w) && PostRaCtInsn.isRegTainted(gpr, rt))
            || (PostRaCtInsn.isIndirectBranchReg(w) && PostRaCtInsn.isRegTainted(gpr, rn))
            || (PostRaCtInsn.isCondBranchFlags(w) && st[2] != 0)
        {
            vio |= PostRaCtInsn.maskSecretBranch()
            if collectStats {
                stats[1] +%= 1
            }
        }
        if PostRaCtInsn.isDivInsn(w) {
            let rm: u32 = (w >> 16) & 31
            if PostRaCtInsn.isRegTainted(gpr, rn) || PostRaCtInsn.isRegTainted(gpr, rm) {
                vio |= PostRaCtInsn.maskSecretDiv()
                if collectStats {
                    stats[2] +%= 1
                }
            }
        }
        vio | PostRaCtInsn.auditMemIndex(w, st, &stats, collectStats: collectStats)
    }

    /// Audits one 32-bit ARM64 instruction, updating register/vector/flag/stack taint in `st` and returning its violation mask.
    pub static fun auditOne(_ w: u32, st: inout Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4 && stats.count >= 6
    } {
        if w == 0xD503_30FF || w == 0xD503_229F {
            if collectStats {
                stats[4] +%= 1
            }
            return 0
        }
        if w == 0xD503_415F {
            if collectStats {
                stats[5] +%= 1
            }
            return 0
        }
        if PostRaCtInsn.isPacOrHintInsn(w) || PostRaCtInsn.isReturnInsn(w) {
            return 0
        }
        let vio: u32 = PostRaCtInsn.auditBranchOrDiv(w, st, &stats, collectStats: collectStats)
        | PostRaCtInsn.auditSpill(w, &st, &stats, collectStats: collectStats)
        PostRaCtInsn.updateGprTaint(w, &st)
        PostRaCtInsn.updateMemAndVecTaint(w, &st)
        vio
    }
}

test "PostRaCtInsn decodes branches, PAC, FP spills, atomics, stack canary, and branch deltas" {
    expect(PostRaCtInsn.isCondBranchReg(0x3600_0042) && !PostRaCtInsn.isCondBranchReg(0xD503_30FF))
    expect(PostRaCtInsn.isCondBranchFlags(0x5400_0040) && PostRaCtInsn.isDivInsn(0x9AC1_0800) && PostRaCtInsn.isDivInsn(0x9AC1_0C00))
    expect(PostRaCtInsn.isGprSpillToSp(0xF900_07E0) && PostRaCtInsn.isGprSpillToSp(0xF81F_83A0))
    expect(PostRaCtInsn.isNeonSpillToSp(0xAD00_07E0) && PostRaCtInsn.isReturnInsn(0xD65F_0BFF))
    expect(PostRaCtInsn.isPacOrHintInsn(0xD503_233F) && PostRaCtInsn.isPacOrHintInsn(0xD503_23BF))
    expect(PostRaCtInsn.isIndirectBranchReg(0xD61F_0000) && PostRaCtInsn.isIndirectBranchReg(0xD63F_0000))
    expect(PostRaCtInsn.isRegOffsetMem(0x3860_6862) && PostRaCtInsn.isBaseOffsetMem(0x3940_0108))
    expect(PostRaCtInsn.branchKind(0x17FF_FFFF) == 1 && PostRaCtInsn.branchTargetDelta(0x17FF_FFFF) == -1)
    var st = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 6)
    st[0] = 1 << 8
    expect((PostRaCtInsn.auditOne(0x3940_0108, &st, &stats, collectStats: true) & PostRaCtInsn.maskSecretMemIndex()) != 0)
    // Frame-pointer spill `stur x0, [x29, #-8]` must trigger SECRET_DMP_SPILL (`4`), NOT false-positive on untainted X29.
    st[0] = 1
    expect((PostRaCtInsn.auditOne(0xF81F_83A0, &st, &stats, collectStats: true) & PostRaCtInsn.maskSecretDmpSpill()) != 0)
    // Stack load [sp, #0] (`rn == 31`) must NOT false-positive as SECRET_MEM_INDEX.
    st[0] = 0xFFFF_FFFF
    expect((PostRaCtInsn.auditOne(0xF940_03E0, &st, &stats, collectStats: false) & PostRaCtInsn.maskSecretMemIndex()) == 0)
}
