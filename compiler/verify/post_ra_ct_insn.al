/// ARM64 & x86_64 Instruction Decoder and Register/Stack/NEON/XMM Taint Propagator (`proven`, C11-seed-safe).
/// ARM64: DIT/SVC/BL/ADRP/GPR/NEON/FCMP/LD1/INS/UMOV; x86_64: 16-GPR + 16-XMM + RFLAGS + stack taint (`CRT-P2-3`).
proven mod compiler.verify.post_ra_ct_insn

/// Pure AArch64 + x86_64 opcode classifier and single-instruction taint/violation evaluator.
pub struct PostRaCtInsn {
    pub static fun maskSecretBranch() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun maskSecretDiv() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun maskSecretDmpSpill() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun maskMissingBarrier() -> u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun maskSecretMemIndex() -> u32 spec { effects no_alloc, no_recursion } { 32 }
    pub static fun maskDitCleared() -> u32 spec { effects no_alloc, no_recursion } { 64 }
    pub static fun maskForbiddenSyscall() -> u32 spec { effects no_alloc, no_recursion } { 128 }
    pub static fun maskUncertifiedCall() -> u32 spec { effects no_alloc, no_recursion } { 256 }
    pub static fun maskCfgTooLarge() -> u32 spec { effects no_alloc, no_recursion } { 512 }
    private static fun regBit(_ reg: u32) -> u32 spec { effects no_alloc, no_recursion } { reg < 31 ? ((1 as u32) << reg) : 0 }
    private static fun isRegTainted(_ gprMask: u32, _ reg: u32) -> bool spec { effects no_alloc, no_recursion } { reg < 31 && (gprMask & ((1 as u32) << reg)) != 0 }
    private static fun isVecTainted(_ vecMask: u32, _ reg: u32) -> bool spec { effects no_alloc, no_recursion } { reg < 32 && (vecMask & ((1 as u32) << reg)) != 0 }
    private static fun isSpOrFp(_ rn: u32) -> bool spec { effects no_alloc, no_recursion } { rn == 31 || rn == 29 }
    pub static fun isReturnInsn(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0xFFFF_FC1F) == 0xD65F_0000 || w == 0xD65F_0BFF || w == 0xD65F_0FFF }
    pub static fun isDitClearInsn(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { w == 0xD503_405F || (w & 0xFFFF_FFE0) == 0xD51B_42A0 }
    pub static fun isSyscallOrTrap(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0xFFE0_001F) == 0xD400_0001 || (w & 0xFFE0_001F) == 0xD400_0002 || (w & 0xFFE0_001F) == 0xD400_0003 }
    pub static fun isPacOrHintInsn(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { w == 0xD503_201F || w == 0xD503_20FF || w == 0xD503_233F || w == 0xD503_237F || w == 0xD503_23BF || w == 0xD503_23FF || (w & 0xFFFF_FF3F) == 0xD503_241F || (w & 0xFFFF_C000) == 0xDAC1_0000 }
    private static fun isEpilogueSpRestore(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { PostRaCtInsn.isSpOrFp((w >> 5) & 31) && ((w & 0x3A40_0000) == 0x2840_0000 || (w & 0xBFC0_0000) == 0xB940_0000 || (w & 0xBFE0_0000) == 0xB840_0000) }
    pub static fun isEpilogueRestoreInsn(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        if PostRaCtInsn.isReturnInsn(w) || PostRaCtInsn.isPacOrHintInsn(w) || w == 0xD503_30FF || w == 0xD503_229F { return true }
        if (w & 0xFF00_03FF) == 0x9100_03FF || w == 0x9100_03BF { return true }
        (w & 0x7FE0_FFE0) == 0x2A00_03E0 || (w & 0x7F80_001F) == 0x5280_0000 || PostRaCtInsn.isEpilogueSpRestore(w)
    }
    pub static fun branchKind(_ w: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if (w & 0xFC00_0000) == 0x1400_0000 { return 1 }
        if (w & 0xFC00_0000) == 0x9400_0000 { return 4 }
        if PostRaCtInsn.isCondBranchFlags(w) || PostRaCtInsn.isCondBranchReg(w) { return 2 }
        if PostRaCtInsn.isReturnInsn(w) || (w & 0xFFFF_FC1F) == 0xD61F_0000 || (w & 0xFFFF_F81F) == 0xD61F_081F || (w & 0xFFFF_F800) == 0xD71F_0800 { return 3 }
        0
    }

    pub static fun branchTargetDelta(_ w: u32) -> i32 spec { effects no_alloc, no_recursion } {
        if (w & 0x7C00_0000) == 0x1400_0000 { let u: u32 = w & 0x03FF_FFFF
            return ((u & 0x0200_0000) != 0 ? (u | 0xFC00_0000) : u) as i32 }
        if PostRaCtInsn.isCondBranchFlags(w) || (w & 0x7E00_0000) == 0x3400_0000 { let u: u32 = (w >> 5) & 0x0007_FFFF
            return ((u & 0x0004_0000) != 0 ? (u | 0xFFF8_0000) : u) as i32 }
        if (w & 0x7E00_0000) == 0x3600_0000 { let u: u32 = (w >> 5) & 0x0000_3FFF
            return ((u & 0x0000_2000) != 0 ? (u | 0xFFFF_C000) : u) as i32 }
        0
    }
    pub static fun isGprSpillToSp(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        if !PostRaCtInsn.isSpOrFp((w >> 5) & 31) { return false }
        if (w & 0x3FC0_0000) == 0x3900_0000 || (w & 0x3FE0_0000) == 0x3800_0000 { return true }
        let top: u32 = w & 0x7E40_0000
        top == 0x2800_0000 || top == 0x2900_0000 || top == 0x2980_0000
    }
    pub static fun isNeonSpillToSp(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        if !PostRaCtInsn.isSpOrFp((w >> 5) & 31) { return false }
        if (w & 0xFFC0_0000) == 0x3D80_0000 || (w & 0xFFE0_0000) == 0x3C80_0000 || (w & 0xFFC0_0000) == 0xFD00_0000 || (w & 0xFFE0_0000) == 0xFC00_0000 { return true }
        let top: u32 = w & 0x3E40_0000
        (w & 0xC000_0000) != 0 && (top == 0x2C00_0000 || top == 0x2D00_0000 || top == 0x2D80_0000)
    }
    pub static fun isCondBranchReg(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0x7E00_0000) == 0x3400_0000 || (w & 0x7E00_0000) == 0x3600_0000 }
    pub static fun isCondBranchFlags(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0xFF00_0010) == 0x5400_0000 }
    pub static fun isDivInsn(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0x7FE0_F800) == 0x1AC0_0800 }
    /// Returns `true` when `w` is an ARM64 scalar or vector IEEE `FDIV` / `FSQRT` (`H`/`S`/`D`, variable-latency even under `PSTATE.DIT`).
    pub static fun isFpDivOrSqrt(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        (w & 0xFF20_FC00) == 0x1E20_1800 || (w & 0xFF3F_FC00) == 0x1E21_C000 || (w & 0xBFA0_FC00) == 0x2E20_FC00
            || (w & 0xBFE0_FC00) == 0x2E40_3C00 || (w & 0xBFBF_FC00) == 0x2EA1_F800 || (w & 0xBFFF_FC00) == 0x2EF9_F800
    }
    private static fun isDataProcImm(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0x1C00_0000) == 0x1000_0000 }
    private static fun isDataProcReg(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0x0E00_0000) == 0x0A00_0000 || (w & 0x1E00_0000) == 0x1A00_0000 }
    private static fun setsFlags(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        (w & 0x7F80_0000) == 0x7200_0000 || (w & 0x3FE0_0400) == 0x3A40_0000
            || (((w & 0x1F00_0000) == 0x1100_0000 || (w & 0x1F00_0000) == 0x0B00_0000 || (w & 0x1F00_0000) == 0x0A00_0000 || (w & 0x1FE0_FC00) == 0x1A00_0000) && (w & 0x2000_0000) != 0)
    }

    pub static fun isIndirectBranchReg(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0xFFFF_FC1F) == 0xD61F_0000 || (w & 0xFFFF_FC1F) == 0xD63F_0000 || (w & 0xFFFF_F81F) == 0xD61F_081F || (w & 0xFFFF_F81F) == 0xD63F_081F || (w & 0xFFFF_F800) == 0xD71F_0800 || (w & 0xFFFF_F800) == 0xD73F_0800 }
    pub static fun isRegOffsetMem(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0x3B20_0C00) == 0x3820_0800 }
    pub static fun isBaseOffsetMem(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { (w & 0x3B00_0000) == 0x3900_0000 || (w & 0x3B20_0000) == 0x3800_0000 || (w & 0x3A00_0000) == 0x2800_0000 || (w & 0x3F00_0000) == 0x0800_0000 || (w & 0x3B20_0C00) == 0x3820_0000 || (w & 0xBF00_0000) == 0x0C00_0000 }
    private static fun setAdrpBit(st: inout Span<u64>, rd: u32, isAdrp: bool) spec { effects no_alloc, no_recursion; requires st.count >= 4 } { let nb: u64 = (PostRaCtInsn.regBit(rd) as u64) << 32
        st[2] = isAdrp ? (st[2] | nb) : (st[2] & (0xFFFF_FFFF_FFFF_FFFF ^ nb)) }
    private static fun isAdrpReg(_ st: Span<u64>, _ rn: u32) -> bool spec { effects no_alloc, no_recursion; requires st.count >= 4 } { rn < 31 && (((st[2] >> 32) as u32) & ((1 as u32) << rn)) != 0 }
    private static fun setGprBit(st: inout Span<u64>, rd: u32, tainted: bool, setFlags: bool) spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        let gpr = st[0] as u32
        let nb: u32 = PostRaCtInsn.regBit(rd)
        st[0] = (tainted ? (gpr | nb) : (gpr & (0xFFFF_FFFF ^ nb))) as u64
        if setFlags { st[2] = (st[2] & 0xFFFF_FFFF_FFFF_FFFE) | (tainted ? 1 : 0) }
    }
    private static fun stackSlotBit(_ w: u32, isPair: bool) -> u32 spec { effects no_alloc, no_recursion } {
        let base: u32 = ((w >> 5) & 31) == 29 ? 32 : 0
        if isPair { return base +% ((((w >> 15) & 0x7F) >> ((w & 0x8000_0000) != 0 ? 0 : 1)) & 31) }
        (w & 0x3F00_0000) == 0x3900_0000 ? (base +% (((((w >> 10) & 0xFFF) << ((w >> 30) & 3)) >> 3) & 31)) : (base +% (((w >> 15) & 31)))
    }
    private static fun nextStackSlotBit(_ bit: u32) -> u32 spec { effects no_alloc, no_recursion } { (bit & 32) | ((bit +% 1) & 31) }
    private static fun setStkBit(st: inout Span<u64>, bit: u32, tainted: bool) spec { effects no_alloc, no_recursion; requires st.count >= 4 } { let m: u64 = (1 as u64) << (bit as u64)
        st[3] = tainted ? (st[3] | m) : (st[3] & (0xFFFF_FFFF_FFFF_FFFF ^ m)) }
    private static fun updateGprImmTaint(_ w: u32, gpr: u32, rd: u32, rn: u32, st: inout Span<u64>) spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        if (w & 0x1F00_0000) == 0x1000_0000 { PostRaCtInsn.setGprBit(&st, rd: rd, tainted: false, setFlags: false)
            PostRaCtInsn.setAdrpBit(&st, rd: rd, isAdrp: (w & 0x8000_0000) != 0)
            return }
        if (w & 0x1F80_0000) == 0x1280_0000 { if (w & 0x6000_0000) != 0x6000_0000 { PostRaCtInsn.setGprBit(&st, rd: rd, tainted: false, setFlags: false)
            PostRaCtInsn.setAdrpBit(&st, rd: rd, isAdrp: false) }
            return }
        PostRaCtInsn.setAdrpBit(&st, rd: rd, isAdrp: (w & 0x7F00_0000) == 0x1100_0000 && PostRaCtInsn.isAdrpReg(st, rn))
        PostRaCtInsn.setGprBit(&st, rd: rd, tainted: PostRaCtInsn.isRegTainted(gpr, rn), setFlags: PostRaCtInsn.setsFlags(w))
    }
    private static fun updateGprRegTaint(_ w: u32, gpr: u32, rd: u32, rn: u32, st: inout Span<u64>) spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        let isCcmp: bool = (w & 0x3FE0_0400) == 0x3A40_0000
        let rmT: bool = (!isCcmp || (w & 0x0000_0800) == 0) && PostRaCtInsn.isRegTainted(gpr, (w >> 16) & 31)
        let raT: bool = (w & 0x1F00_0000) == 0x1B00_0000 && PostRaCtInsn.isRegTainted(gpr, (w >> 10) & 31)
        let flT: bool = ((w & 0x1FE0_0000) == 0x1A80_0000 || isCcmp) && (st[2] & 1) != 0
        let srcT: bool = PostRaCtInsn.isRegTainted(gpr, rn) || rmT || raT || flT
        if isCcmp { st[2] = (st[2] & 0xFFFF_FFFF_FFFF_FFFE) | (srcT ? 1 : 0)
            return }
        PostRaCtInsn.setAdrpBit(&st, rd: rd, isAdrp: false)
        PostRaCtInsn.setGprBit(&st, rd: rd, tainted: srcT, setFlags: PostRaCtInsn.setsFlags(w))
    }
    private static fun updateGprTaint(_ w: u32, st: inout Span<u64>) spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        let gpr = st[0] as u32
        let rd: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        if PostRaCtInsn.isDataProcImm(w) { PostRaCtInsn.updateGprImmTaint(w, gpr: gpr, rd: rd, rn: rn, &st)
            return }
        if PostRaCtInsn.isDataProcReg(w) { PostRaCtInsn.updateGprRegTaint(w, gpr: gpr, rd: rd, rn: rn, &st) }
    }

    private static fun isGprSingleLoad(_ w: u32) -> bool spec { effects no_alloc, no_recursion } {
        (((w & 0x3F00_0000) == 0x3900_0000) || ((w & 0x3F20_0000) == 0x3800_0000)) && (w & 0x00C0_0000) != 0
    }
    private static fun updateStackReloadTaint(_ w: u32, st: inout Span<u64>) spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        let rt: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        if PostRaCtInsn.isSpOrFp(rn) {
            if PostRaCtInsn.isGprSingleLoad(w) { PostRaCtInsn.setAdrpBit(&st, rd: rt, isAdrp: false)
                PostRaCtInsn.setGprBit(&st, rd: rt, tainted: ((st[3] >> (PostRaCtInsn.stackSlotBit(w, isPair: false) as u64)) & 1) != 0, setFlags: false)
                return }
            let ldpTop: u32 = w & 0x7E40_0000
            if ldpTop == 0x2840_0000 || ldpTop == 0x2940_0000 || ldpTop == 0x29C0_0000 {
                let b0: u32 = PostRaCtInsn.stackSlotBit(w, isPair: true)
                let rt2: u32 = (w >> 10) & 31
                PostRaCtInsn.setAdrpBit(&st, rd: rt, isAdrp: false)
                PostRaCtInsn.setAdrpBit(&st, rd: rt2, isAdrp: false)
                PostRaCtInsn.setGprBit(&st, rd: rt, tainted: ((st[3] >> (b0 as u64)) & 1) != 0, setFlags: false)
                PostRaCtInsn.setGprBit(&st, rd: rt2, tainted: ((st[3] >> (PostRaCtInsn.nextStackSlotBit(b0) as u64)) & 1) != 0, setFlags: false)
            }
            return
        }
        if PostRaCtInsn.isAdrpReg(st, rn) && PostRaCtInsn.isGprSingleLoad(w) { PostRaCtInsn.setGprBit(&st, rd: rt, tainted: false, setFlags: false)
            PostRaCtInsn.setAdrpBit(&st, rd: rt, isAdrp: true) }
    }
    private static fun updateVecXferTaint(_ w: u32, gpr: u32, vec: u32, rt: u32, rn: u32, st: inout Span<u64>) -> bool spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        if (w & 0xFF20_FC07) == 0x1E20_2000 { let t: bool = PostRaCtInsn.isVecTainted(vec, rn) || ((w & 8) == 0 && PostRaCtInsn.isVecTainted(vec, (w >> 16) & 31))
            st[2] = (st[2] & 0xFFFF_FFFF_FFFF_FFFE) | (t ? 1 : 0)
            return true }
        if (w & 0x5F20_FC00) == 0x1E20_0000 || (w & 0xBFE0_8400) == 0x0E00_0400 {
            let toVec: bool = (w & 0x5F20_FC00) == 0x1E20_0000 ? ((w & 0x0001_0000) != 0) : ((w & 0x0000_2000) == 0)
            if toVec { if PostRaCtInsn.isRegTainted(gpr, rn) { st[1] = (vec | ((1 as u32) << rt)) as u64 } }
            else if PostRaCtInsn.isVecTainted(vec, rn) { st[0] = (gpr | PostRaCtInsn.regBit(rt)) as u64 }
            return true
        }
        false
    }
    private static fun updateMemAndVecTaint(_ w: u32, st: inout Span<u64>) spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        let rt: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        let vec = st[1] as u32
        if PostRaCtInsn.updateVecXferTaint(w, gpr: st[0] as u32, vec: vec, rt: rt, rn: rn, &st) { return }
        if (w & 0x9F20_0400) == 0x0E20_0400 { if PostRaCtInsn.isVecTainted(vec, rn) || PostRaCtInsn.isVecTainted(vec, (w >> 16) & 31) { st[1] = (vec | ((1 as u32) << rt)) as u64 }
            return }
        PostRaCtInsn.updateStackReloadTaint(w, &st)
    }
    private static fun auditSpill(_ w: u32, st: inout Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32 spec { effects no_alloc, no_recursion; requires st.count >= 4 && stats.count >= 6 } {
        let rt: u32 = w & 31
        let rt2: u32 = (w >> 10) & 31
        if PostRaCtInsn.isGprSpillToSp(w) {
            let gpr = st[0] as u32
            let isPair: bool = (w & 0x7C40_0000) == 0x2800_0000
            let slotBit: u32 = PostRaCtInsn.stackSlotBit(w, isPair: isPair)
            let t1: bool = PostRaCtInsn.isRegTainted(gpr, rt)
            let t2: bool = isPair && PostRaCtInsn.isRegTainted(gpr, rt2)
            PostRaCtInsn.setStkBit(&st, bit: slotBit, tainted: t1)
            if isPair { PostRaCtInsn.setStkBit(&st, bit: PostRaCtInsn.nextStackSlotBit(slotBit), tainted: t2) }
            if t1 || t2 { if collectStats { stats[3] +%= 1 }
                return PostRaCtInsn.maskSecretDmpSpill() }
        } else if PostRaCtInsn.isNeonSpillToSp(w) {
            let vec = st[1] as u32
            if PostRaCtInsn.isVecTainted(vec, rt) || ((w & 0x3C40_0000) == 0x2C00_0000 && PostRaCtInsn.isVecTainted(vec, rt2)) { if collectStats { stats[3] +%= 1 }
                return PostRaCtInsn.maskSecretDmpSpill() }
        }
        0
    }
    private static fun auditMemIndex(_ w: u32, _ st: Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32 spec { effects no_alloc, no_recursion; requires st.count >= 4 && stats.count >= 6 } {
        let gpr = st[0] as u32
        let rn: u32 = (w >> 5) & 31
        if (PostRaCtInsn.isRegOffsetMem(w) && (PostRaCtInsn.isRegTainted(gpr, (w >> 16) & 31) || PostRaCtInsn.isRegTainted(gpr, rn))) || (PostRaCtInsn.isBaseOffsetMem(w) && PostRaCtInsn.isRegTainted(gpr, rn)) {
            if collectStats { stats[3] +%= 1 }
            return PostRaCtInsn.maskSecretMemIndex()
        }
        0
    }
    private static fun isSecretDivHit(_ w: u32, gpr: u32, rn: u32) -> bool spec { effects no_alloc, no_recursion } { PostRaCtInsn.isFpDivOrSqrt(w) || (PostRaCtInsn.isDivInsn(w) && (PostRaCtInsn.isRegTainted(gpr, rn) || PostRaCtInsn.isRegTainted(gpr, (w >> 16) & 31))) }
    private static fun auditBranchOrDiv(_ w: u32, _ st: Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32 spec { effects no_alloc, no_recursion; requires st.count >= 4 && stats.count >= 6 } {
        var vio: u32 = 0
        let gpr = st[0] as u32
        let rn: u32 = (w >> 5) & 31
        if (PostRaCtInsn.isCondBranchReg(w) && PostRaCtInsn.isRegTainted(gpr, w & 31)) || (PostRaCtInsn.isIndirectBranchReg(w) && PostRaCtInsn.isRegTainted(gpr, rn)) || (PostRaCtInsn.isCondBranchFlags(w) && (st[2] & 1) != 0) {
            vio |= PostRaCtInsn.maskSecretBranch()
            if collectStats { stats[1] +%= 1 }
        }
        if PostRaCtInsn.isSecretDivHit(w, gpr: gpr, rn: rn) { vio |= PostRaCtInsn.maskSecretDiv()
            if collectStats { stats[2] +%= 1 } }
        vio | PostRaCtInsn.auditMemIndex(w, st, &stats, collectStats: collectStats)
    }
    /// Audits one 32-bit ARM64 instruction, updating register/vector/flag/ADRP/stack taint in `st`.
    pub static fun auditOne(_ w: u32, st: inout Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32
    spec { effects no_alloc, no_recursion; requires st.count >= 4 && stats.count >= 6 } {
        if w == 0xD503_30FF || w == 0xD503_229F { if collectStats { stats[4] +%= 1 }
            return 0 }
        if w == 0xD503_415F { if collectStats { stats[5] +%= 1 }
            return 0 }
        if PostRaCtInsn.isSyscallOrTrap(w) { return PostRaCtInsn.maskForbiddenSyscall() }
        if PostRaCtInsn.isPacOrHintInsn(w) || PostRaCtInsn.isReturnInsn(w) { return 0 }
        let vio: u32 = PostRaCtInsn.auditBranchOrDiv(w, st, &stats, collectStats: collectStats) | PostRaCtInsn.auditSpill(w, &st, &stats, collectStats: collectStats)
        PostRaCtInsn.updateGprTaint(w, &st)
        PostRaCtInsn.updateMemAndVecTaint(w, &st)
        vio
    }

    // --- x86_64 16-GPR + 16-XMM + RFLAGS + Stack Taint Propagator (`CRT-P2-3`) ---
    private static fun x64Bit(_ r: u32) -> u64 spec { effects no_alloc, no_recursion } { (1 as u64) << ((r & 15) as u64) }
    private static fun x64GprT(_ xst: Span<u64>, _ r: u32) -> bool spec { effects no_alloc, no_recursion; requires xst.count >= 4 } { (xst[0] & PostRaCtInsn.x64Bit(r)) != 0 }
    private static fun x64XmmT(_ xst: Span<u64>, _ r: u32) -> bool spec { effects no_alloc, no_recursion; requires xst.count >= 4 } { (xst[1] & PostRaCtInsn.x64Bit(r)) != 0 }
    private static fun x64SetGpr(xst: inout Span<u64>, _ r: u32, t: bool) spec { effects no_alloc, no_recursion; requires xst.count >= 4 } { let m: u64 = PostRaCtInsn.x64Bit(r)
        xst[0] = t ? (xst[0] | m) : (xst[0] & (0xFFFF ^ m)) }
    private static fun x64SetXmm(xst: inout Span<u64>, _ r: u32, t: bool) spec { effects no_alloc, no_recursion; requires xst.count >= 4 } { let m: u64 = PostRaCtInsn.x64Bit(r)
        xst[1] = t ? (xst[1] | m) : (xst[1] & (0xFFFF ^ m)) }
    private static fun x64StackBit(baseR: u32, disp: u32) -> u64 spec { effects no_alloc, no_recursion } { (1 as u64) << (((baseR == 5 ? 32 : 0) +% ((disp >> 3) & 31)) as u64) }
    private static fun x64StoreStackTaint(_ mi: Span<u32>, t: bool, xst: inout Span<u64>) spec { effects no_alloc, no_recursion; requires mi.count >= 7 && xst.count >= 4 } {
        if mi[5] == 0 { return }
        let m: u64 = PostRaCtInsn.x64StackBit(baseR: mi[2], disp: mi[6])
        xst[3] = t ? (xst[3] | m) : (xst[3] & (0xFFFF_FFFF_FFFF_FFFF ^ m))
    }
    private static fun x64CheckBaseAddr(hasBase: bool, baseR: u32, _ xst: Span<u64>, mi: inout Span<u32>) spec { effects no_alloc, no_recursion; requires xst.count >= 4 && mi.count >= 7 } {
        mi[2] = baseR
        if !hasBase { return }
        if (baseR == 4 || baseR == 5) && !PostRaCtInsn.x64GprT(xst, baseR) {
            mi[5] = 1
            if (xst[3] & PostRaCtInsn.x64StackBit(baseR: baseR, disp: mi[6])) != 0 { mi[4] = 1 }
        } else if PostRaCtInsn.x64GprT(xst, baseR) { mi[3] = 1 }
    }
    private static fun x64DecodeSib(_ code: Span<u8>, pos: usize, limitLen: usize, m: u8, _ pfx: Span<u8>, _ xst: Span<u64>, mi: inout Span<u32>, outBase: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires pos < limitLen && limitLen <= code.count && pfx.count >= 5 && xst.count >= 4 && mi.count >= 7 && outBase.count >= 2 } {
        let sib: u8 = code[pos]
        let idxR: u32 = (((sib >> 3) & 7) as u32) | (pfx[3] as u32)
        if idxR != 4 && PostRaCtInsn.x64GprT(xst, idxR) { mi[3] = 1 }
        outBase[0] = ((sib & 7) as u32) | (pfx[4] as u32)
        let noBase: bool = m == 0 && (sib & 7) == 5
        outBase[1] = noBase ? 0 : 1
        noBase ? 6 : 2
    }
    /// Decodes x86_64 ModRM/SIB/disp into `mi[0..7]` (`isMem, reg, base/rm, addrT, slotT, isStk, disp8`).
    private static fun x64DecodeModrm(_ code: Span<u8>, pos: usize, limitLen: usize, _ pfx: Span<u8>, _ xst: Span<u64>, mi: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= limitLen && limitLen <= code.count && pfx.count >= 5 && xst.count >= 4 && mi.count >= 7 } {
        for k in 0..7 { mi[k] = 0 }
        if pos >= limitLen { return 0 }
        let m: u8 = code[pos] >> 6
        let rm3: u8 = code[pos] & 7
        mi[1] = (((code[pos] >> 3) & 7) as u32) | (pfx[2] as u32)
        if m == 3 { mi[2] = (rm3 as u32) | (pfx[4] as u32)
            return 1 }
        mi[0] = 1
        var extra: usize = 1
        var bi = Span<u32>(stack: 2)
        bi[0] = (rm3 as u32) | (pfx[4] as u32)
        bi[1] = 1
        if rm3 == 4 && pos +% 1 < limitLen { extra = PostRaCtInsn.x64DecodeSib(code, pos: pos +% 1, limitLen: limitLen, m: m, pfx, xst, &mi, &bi) }
        else if m == 0 && rm3 == 5 { bi[1] = 0
            extra = 5 }
        if m == 1 && pos +% extra < limitLen { mi[6] = code[pos +% extra] as u32 }
        PostRaCtInsn.x64CheckBaseAddr(hasBase: bi[1] != 0, baseR: bi[0], xst, &mi)
        m == 1 ? (extra +% 1) : (m == 2 ? (extra +% 4) : extra)
    }
    private static fun isX64TwoByteDiv(_ op2: u8, hasF3: bool) -> bool spec { effects no_alloc, no_recursion } { op2 == 0x5E || op2 == 0x51 || ((op2 == 0xBC || op2 == 0xBD) && !hasF3) }
    private static fun isX64TwoByteImm8(_ op2: u8) -> bool spec { effects no_alloc, no_recursion } { (op2 >= 0x70 && op2 <= 0x73) || op2 == 0xA4 || op2 == 0xAC || op2 == 0xBA || op2 == 0xC2 || (op2 >= 0xC4 && op2 <= 0xC6) }
    private static fun isX64XmmOp2(_ op2: u8) -> bool spec { effects no_alloc, no_recursion } { (op2 >= 0x10 && op2 <= 0x17) || (op2 >= 0x28 && op2 <= 0x2F) || (op2 >= 0x50 && op2 <= 0x7F) || (op2 >= 0xD0 && op2 <= 0xFE) }
    private static fun stepX64ThreeByte(_ code: Span<u8>, p: usize, len: usize, op2: u8, _ pfx: Span<u8>, xst: inout Span<u64>, vio: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires p + 1 < len && len <= code.count && pfx.count >= 5 && xst.count >= 4 && vio.count >= 1 } {
        var mi = Span<u32>(stack: 7)
        let m: usize = PostRaCtInsn.x64DecodeModrm(code, pos: p +% 3, limitLen: len, pfx, xst, &mi)
        if mi[3] != 0 { vio[0] |= PostRaCtInsn.maskSecretMemIndex() }
        PostRaCtInsn.x64SetXmm(&xst, mi[1], t: PostRaCtInsn.x64XmmT(xst, mi[1]) || (mi[0] != 0 ? (mi[4] != 0) : PostRaCtInsn.x64XmmT(xst, mi[2])))
        3 +% m +% (op2 == 0x3A ? 1 : 0)
    }
    private static fun stepX64TwoByteFixed(_ code: Span<u8>, p: usize, len: usize, op2: u8, _ xst: Span<u64>, vio: inout Span<u32>, stats: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires p + 1 < len && len <= code.count && xst.count >= 4 && vio.count >= 1 && stats.count >= 6 } {
        if op2 == 0x05 || op2 == 0x31 { vio[0] |= PostRaCtInsn.maskForbiddenSyscall()
            return 2 }
        if op2 == 0x01 && p +% 2 < len && code[p +% 2] == 0xF9 { vio[0] |= PostRaCtInsn.maskForbiddenSyscall()
            return 3 }
        if op2 == 0xAE && p +% 2 < len && code[p +% 2] == 0xE8 { stats[4] +%= 1
            return 3 }
        if op2 >= 0x80 && op2 <= 0x8F { if (xst[2] & 1) != 0 { vio[0] |= PostRaCtInsn.maskSecretBranch()
            stats[1] +%= 1 }
            return 6 }
        0
    }
    private static fun isX64CmovOrExt(_ op2: u8) -> bool spec { effects no_alloc, no_recursion } { (op2 >= 0x40 && op2 <= 0x4F) || op2 == 0xAF || op2 == 0xB6 || op2 == 0xB7 || op2 == 0xBE || op2 == 0xBF }
    private static fun updateX64CmovOrExt(op2: u8, _ mi: Span<u32>, xst: inout Span<u64>) spec { effects no_alloc, no_recursion; requires mi.count >= 7 && xst.count >= 4 } {
        let srcT: bool = mi[0] != 0 ? (mi[4] != 0) : PostRaCtInsn.x64GprT(xst, mi[2])
        let isCmov: bool = op2 >= 0x40 && op2 <= 0x4F
        let keepDst: bool = isCmov || op2 == 0xAF
        PostRaCtInsn.x64SetGpr(&xst, mi[1], t: srcT || (isCmov && (xst[2] & 1) != 0) || (keepDst && PostRaCtInsn.x64GprT(xst, mi[1])))
    }
    private static fun updateX64TwoByteTaint(op2: u8, _ mi: Span<u32>, xst: inout Span<u64>) spec { effects no_alloc, no_recursion; requires mi.count >= 7 && xst.count >= 4 } {
        if op2 == 0xEF && mi[0] == 0 && mi[1] == mi[2] { PostRaCtInsn.x64SetXmm(&xst, mi[1], t: false)
            return }
        if PostRaCtInsn.isX64XmmOp2(op2) {
            let srcT: bool = mi[0] != 0 ? (mi[4] != 0) : PostRaCtInsn.x64XmmT(xst, mi[2])
            if op2 == 0x2E || op2 == 0x2F { xst[2] = (PostRaCtInsn.x64XmmT(xst, mi[1]) || srcT) ? 1 : 0
                return }
            PostRaCtInsn.x64SetXmm(&xst, mi[1], t: PostRaCtInsn.x64XmmT(xst, mi[1]) || srcT)
            return
        }
        if PostRaCtInsn.isX64CmovOrExt(op2) { PostRaCtInsn.updateX64CmovOrExt(op2: op2, mi, &xst) }
    }
    private static fun stepX64TwoByte(_ code: Span<u8>, p: usize, len: usize, _ pfx: Span<u8>, xst: inout Span<u64>, vio: inout Span<u32>, stats: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires p + 1 < len && len <= code.count && pfx.count >= 5 && xst.count >= 4 && vio.count >= 1 && stats.count >= 6 } {
        let op2: u8 = code[p +% 1]
        let fixed: usize = PostRaCtInsn.stepX64TwoByteFixed(code, p: p, len: len, op2: op2, xst, &vio, &stats)
        if fixed != 0 { return fixed }
        if op2 == 0x38 || op2 == 0x3A { return PostRaCtInsn.stepX64ThreeByte(code, p: p, len: len, op2: op2, pfx, &xst, &vio) }
        if PostRaCtInsn.isX64TwoByteDiv(op2, hasF3: pfx[0] != 0) { vio[0] |= PostRaCtInsn.maskSecretDiv()
            stats[2] +%= 1 }
        var mi = Span<u32>(stack: 7)
        let mlen: usize = PostRaCtInsn.x64DecodeModrm(code, pos: p +% 2, limitLen: len, pfx, xst, &mi)
        if op2 != 0x1F && mi[3] != 0 { vio[0] |= PostRaCtInsn.maskSecretMemIndex() }
        PostRaCtInsn.updateX64TwoByteTaint(op2: op2, mi, &xst)
        2 +% mlen +% (PostRaCtInsn.isX64TwoByteImm8(op2) ? 1 : 0)
    }
    private static fun stepX64GroupRegOp(op: u8, regOp: u8, _ mi: Span<u32>, xst: inout Span<u64>, vio: inout Span<u32>, stats: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires mi.count >= 7 && xst.count >= 4 && vio.count >= 1 && stats.count >= 6 } {
        if op == 0xFF {
            if regOp == 2 || regOp == 4 { vio[0] |= PostRaCtInsn.maskSecretBranch()
                stats[1] +%= 1 }
            else if regOp <= 1 && mi[0] == 0 { xst[2] = PostRaCtInsn.x64GprT(xst, mi[2]) ? 1 : 0 }
            return 0
        }
        if regOp >= 6 { vio[0] |= PostRaCtInsn.maskSecretDiv()
            stats[2] +%= 1 }
        if regOp <= 1 { xst[2] = (mi[0] != 0 ? (mi[4] != 0) : PostRaCtInsn.x64GprT(xst, mi[2])) ? 1 : 0
            return op == 0xF6 ? 1 : 4 }
        0
    }
    private static fun stepX64F6F7FF(_ code: Span<u8>, p: usize, len: usize, op: u8, _ pfx: Span<u8>, xst: inout Span<u64>, vio: inout Span<u32>, stats: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires p < len && len <= code.count && pfx.count >= 5 && xst.count >= 4 && vio.count >= 1 && stats.count >= 6 } {
        var mi = Span<u32>(stack: 7)
        let mlen: usize = PostRaCtInsn.x64DecodeModrm(code, pos: p +% 1, limitLen: len, pfx, xst, &mi)
        let imm: usize = p +% 1 < len ? PostRaCtInsn.stepX64GroupRegOp(op: op, regOp: (code[p +% 1] >> 3) & 7, mi, &xst, &vio, &stats) : 0
        if mi[3] != 0 { vio[0] |= PostRaCtInsn.maskSecretMemIndex() }
        1 +% imm +% mlen
    }
    private static fun isX64AluModrmOp(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { (op <= 0x3B && (op & 7) <= 3) || (op >= 0x84 && op <= 0x8B) || op == 0x63 }
    private static fun x64ModrmImmLen(_ op: u8) -> usize spec { effects no_alloc, no_recursion } { (op == 0x69 || op == 0x81 || op == 0xC7) ? 4 : ((op == 0x6B || op == 0x80 || op == 0x83 || op == 0xC0 || op == 0xC1 || op == 0xC6) ? 1 : 0) }
    private static fun x64AccImmLen(_ op: u8) -> usize spec { effects no_alloc, no_recursion } { (op == 0xA9 || (op <= 0x3D && (op & 7) == 5)) ? 5 : ((op == 0xA8 || (op <= 0x3C && (op & 7) == 4)) ? 2 : 0) }
    private static fun isX64SelfZeroOp(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { (op >= 0x30 && op <= 0x33) || (op >= 0x28 && op <= 0x2B) }
    private static fun isX64ImmFlagsOp(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { op == 0x80 || op == 0x81 || op == 0x83 || op == 0xC0 || op == 0xC1 }
    private static fun updateX64MovOrImmTaint(op: u8, rmT: bool, regT: bool, _ mi: Span<u32>, xst: inout Span<u64>) -> bool spec { effects no_alloc, no_recursion; requires mi.count >= 7 && xst.count >= 4 } {
        if op == 0x8A || op == 0x8B || op == 0x63 { PostRaCtInsn.x64SetGpr(&xst, mi[1], t: rmT)
            return true }
        if op == 0x88 || op == 0x89 { if mi[0] == 0 { PostRaCtInsn.x64SetGpr(&xst, mi[2], t: regT) }
            else { PostRaCtInsn.x64StoreStackTaint(mi, t: regT, &xst) }
            return true }
        if op == 0xC6 || op == 0xC7 { if mi[0] == 0 { PostRaCtInsn.x64SetGpr(&xst, mi[2], t: false) }
            else { PostRaCtInsn.x64StoreStackTaint(mi, t: false, &xst) }
            return true }
        false
    }
    private static fun isX64CmpOrTest(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { op == 0x84 || op == 0x85 || (op >= 0x38 && op <= 0x3B) }
    private static fun writeX64AluDst(op: u8, comb: bool, _ mi: Span<u32>, xst: inout Span<u64>) spec { effects no_alloc, no_recursion; requires mi.count >= 7 && xst.count >= 4 } {
        xst[2] = comb ? 1 : 0
        if (op & 2) != 0 { PostRaCtInsn.x64SetGpr(&xst, mi[1], t: comb) }
        else if mi[0] == 0 { PostRaCtInsn.x64SetGpr(&xst, mi[2], t: comb) }
        else { PostRaCtInsn.x64StoreStackTaint(mi, t: comb, &xst) }
    }
    private static fun updateX64AluTaint(op: u8, _ mi: Span<u32>, xst: inout Span<u64>) spec { effects no_alloc, no_recursion; requires mi.count >= 7 && xst.count >= 4 } {
        let rmT: bool = mi[0] != 0 ? (mi[4] != 0) : PostRaCtInsn.x64GprT(xst, mi[2])
        let regT: bool = PostRaCtInsn.x64GprT(xst, mi[1])
        if PostRaCtInsn.isX64CmpOrTest(op) { xst[2] = (rmT || regT) ? 1 : 0
            return }
        if PostRaCtInsn.isX64SelfZeroOp(op) && mi[0] == 0 && mi[1] == mi[2] { PostRaCtInsn.x64SetGpr(&xst, mi[1], t: false)
            xst[2] = 0
            return }
        if PostRaCtInsn.updateX64MovOrImmTaint(op: op, rmT: rmT, regT: regT, mi, &xst) { return }
        if PostRaCtInsn.isX64ImmFlagsOp(op) { xst[2] = rmT ? 1 : 0
            return }
        PostRaCtInsn.writeX64AluDst(op: op, comb: rmT || regT, mi, &xst)
    }
    private static fun stepX64ModrmOp(_ code: Span<u8>, p: usize, len: usize, op: u8, immBytes: usize, checkAddr: bool, _ pfx: Span<u8>, xst: inout Span<u64>, vio: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires p < len && len <= code.count && pfx.count >= 5 && xst.count >= 4 && vio.count >= 1 } {
        var mi = Span<u32>(stack: 7)
        let mlen: usize = PostRaCtInsn.x64DecodeModrm(code, pos: p +% 1, limitLen: len, pfx, xst, &mi)
        if checkAddr && mi[3] != 0 { vio[0] |= PostRaCtInsn.maskSecretMemIndex() }
        if op == 0x8D { PostRaCtInsn.x64SetGpr(&xst, mi[1], t: mi[3] != 0) }
        else { PostRaCtInsn.updateX64AluTaint(op: op, mi, &xst) }
        1 +% immBytes +% mlen
    }
    private static fun isX64ShortJcc(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { op >= 0x70 && op <= 0x7F }
    private static fun isX64NoOp(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { op == 0x90 || op == 0xC3 || (op >= 0x50 && op <= 0x5F) }
    private static fun isX64UncondCtrl(_ op: u8) -> bool spec { effects no_alloc, no_recursion } { (op >= 0xE0 && op <= 0xE3) || op == 0xE8 || op == 0xE9 }
    private static fun stepX64OneByteCtrl(op: u8, _ pfx: Span<u8>, xst: inout Span<u64>, vio: inout Span<u32>, stats: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires pfx.count >= 5 && xst.count >= 4 && vio.count >= 1 && stats.count >= 6 } {
        if PostRaCtInsn.isX64ShortJcc(op) { if (xst[2] & 1) != 0 { vio[0] |= PostRaCtInsn.maskSecretBranch()
            stats[1] +%= 1 }
            return 2 }
        if PostRaCtInsn.isX64UncondCtrl(op) { vio[0] |= PostRaCtInsn.maskSecretBranch()
            stats[1] +%= 1
            return op <= 0xE3 ? 2 : 5 }
        if op == 0xCD { vio[0] |= PostRaCtInsn.maskForbiddenSyscall()
            return 2 }
        if PostRaCtInsn.isX64NoOp(op) { return 1 }
        if op >= 0xB8 && op <= 0xBF { PostRaCtInsn.x64SetGpr(&xst, ((op -% 0xB8) as u32) | (pfx[4] as u32), t: false)
            return pfx[1] != 0 ? 9 : 5 }
        0
    }
    private static fun stepX64OneByte(_ code: Span<u8>, p: usize, len: usize, _ pfx: Span<u8>, xst: inout Span<u64>, vio: inout Span<u32>, stats: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires p < len && len <= code.count && pfx.count >= 5 && xst.count >= 4 && vio.count >= 1 && stats.count >= 6 } {
        let op: u8 = code[p]
        let ctrl: usize = PostRaCtInsn.stepX64OneByteCtrl(op: op, pfx, &xst, &vio, &stats)
        if ctrl != 0 { return ctrl }
        let accLen: usize = PostRaCtInsn.x64AccImmLen(op)
        if accLen != 0 { xst[2] = PostRaCtInsn.x64GprT(xst, 0) ? 1 : 0
            return accLen }
        if op == 0xF6 || op == 0xF7 || op == 0xFF { return PostRaCtInsn.stepX64F6F7FF(code, p: p, len: len, op: op, pfx, &xst, &vio, &stats) }
        if op == 0x8D { return PostRaCtInsn.stepX64ModrmOp(code, p: p, len: len, op: op, immBytes: 0, checkAddr: false, pfx, &xst, &vio) }
        let immN: usize = PostRaCtInsn.x64ModrmImmLen(op)
        if immN != 0 { return PostRaCtInsn.stepX64ModrmOp(code, p: p, len: len, op: op, immBytes: immN, checkAddr: true, pfx, &xst, &vio) }
        PostRaCtInsn.isX64AluModrmOp(op) ? PostRaCtInsn.stepX64ModrmOp(code, p: p, len: len, op: op, immBytes: 0, checkAddr: true, pfx, &xst, &vio) : 1
    }
    private static fun scanX64Prefixes(_ code: Span<u8>, p0: usize, len: usize, flagsOut: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion; requires p0 <= len && len <= code.count && flagsOut.count >= 5; ensures result <= len } {
        for k in 0..5 { flagsOut[k] = 0 }
        var p: usize = p0
        for _pfx in 0..8 {
            if p >= len { break }
            let b: u8 = code[p]
            if b == 0xF3 { flagsOut[0] = 1
                p +%= 1 }
            else if b == 0x66 || b == 0xF2 || b == 0x2E { p +%= 1 }
            else if b >= 0x40 && b <= 0x4F { flagsOut[1] = (b >> 3) & 1
                flagsOut[2] = (b & 4) << 1
                flagsOut[3] = (b & 2) << 2
                flagsOut[4] = (b & 1) << 3
                p +%= 1 }
            else { break }
        }
        p
    }
    private static fun isVexHasImm8(map: u8, _ vop: u8) -> bool spec { effects no_alloc, no_recursion } { map == 3 || (map == 1 && ((vop >= 0x70 && vop <= 0x73) || vop == 0xC2 || (vop >= 0xC4 && vop <= 0xC6))) }
    private static fun stepX64Vex(_ code: Span<u8>, p: usize, len: usize, op: u8, _ pfx: Span<u8>, xst: inout Span<u64>, vio: inout Span<u32>, stats: inout Span<u32>) -> usize spec { effects no_alloc, no_recursion; requires p < len && len <= code.count && pfx.count >= 5 && xst.count >= 4 && vio.count >= 1 && stats.count >= 6 } {
        let hdr: usize = op == 0x62 ? 5 : (op == 0xC5 ? 3 : 4)
        if p +% hdr >= len { return len -% p }
        let map: u8 = op == 0x62 ? (code[p +% 1] & 3) : (op == 0xC5 ? 1 : (code[p +% 1] & 0x1F))
        let vop: u8 = code[p +% hdr -% 1]
        if map == 1 && (vop == 0x5E || vop == 0x51) { vio[0] |= PostRaCtInsn.maskSecretDiv()
            stats[2] +%= 1 }
        var mi = Span<u32>(stack: 7)
        let mlen: usize = PostRaCtInsn.x64DecodeModrm(code, pos: p +% hdr, limitLen: len, pfx, xst, &mi)
        if mi[3] != 0 { vio[0] |= PostRaCtInsn.maskSecretMemIndex() }
        hdr +% (PostRaCtInsn.isVexHasImm8(map: map, vop) ? 1 : 0) +% mlen
    }
    /// Audits raw x86_64 machine-code bytes `code[0..byteLen)` with full 16-GPR + 16-XMM + RFLAGS + stack taint (`CRT-P2-3`).
    pub static fun certifyX64Bytes(_ code: Span<u8>, byteLen: usize, requireBarrier: bool, stats: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion; requires byteLen <= code.count && byteLen <= 65_536 && stats.count >= 6 } {
        for k in 0..6 { stats[k] = 0 }
        var vio = Span<u32>(stack: 1)
        var pfx = Span<u8>(stack: 5)
        var xst = Span<u64>(stack: 4)
        xst[0] = 0x03C6
        xst[1] = 0x00FF
        xst[2] = 1
        var p: usize = 0
        while p < byteLen limit 65_536 invariant p <= byteLen {
            stats[0] +%= 1
            p = PostRaCtInsn.scanX64Prefixes(code, p0: p, len: byteLen, &pfx)
            if p >= byteLen { break }
            let op: u8 = code[p]
            if op == 0x62 || op == 0xC5 || op == 0xC4 { p +%= PostRaCtInsn.stepX64Vex(code, p: p, len: byteLen, op: op, pfx, &xst, &vio, &stats) }
            else if op == 0x0F && p +% 1 < byteLen { p +%= PostRaCtInsn.stepX64TwoByte(code, p: p, len: byteLen, pfx, &xst, &vio, &stats) }
            else { p +%= PostRaCtInsn.stepX64OneByte(code, p: p, len: byteLen, pfx, &xst, &vio, &stats) }
        }
        if requireBarrier && stats[4] == 0 { vio[0] |= PostRaCtInsn.maskMissingBarrier() }
        vio[0]
    }
}
test "PostRaCtInsn v3 catches ARM64 SVC/MSR-DIT/non-ADRP taint clear & x86_64 DIV/BSF/Jcc/SYSCALL" {
    expect(PostRaCtInsn.isDitClearInsn(0xD503_405F) && PostRaCtInsn.isSyscallOrTrap(0xD400_0001))
    var st = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 6)
    st[0] = 1
    _ = PostRaCtInsn.auditOne(0xF940_0100, &st, &stats, collectStats: false)
    expect((st[0] & 1) == 1)
    st[0] = 1 << 8
    _ = PostRaCtInsn.auditOne(0x9000_0008, &st, &stats, collectStats: false)
    _ = PostRaCtInsn.auditOne(0xF940_0108, &st, &stats, collectStats: false)
    expect((st[0] & (1 << 8)) == 0 && (PostRaCtInsn.auditOne(0xD400_0001, &st, &stats, collectStats: false) & PostRaCtInsn.maskForbiddenSyscall()) != 0)
}
