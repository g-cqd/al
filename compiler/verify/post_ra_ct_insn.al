/// ARM64 Instruction Decoder and Register/Stack/NEON Taint Propagator (`proven`).
///
/// Decodes raw 32-bit little-endian AArch64 opcodes without external disassembly and tracks
/// taint across general-purpose registers, NEON vectors, condition flags (`NZCV`), and
/// stack spill slots for the post-RA constant-time certifier (`PostRaCtCert`).
proven mod compiler.verify.post_ra_ct_insn

/// Pure AArch64 opcode classifier and single-instruction taint/violation evaluator.
pub struct PostRaCtInsn {
    /// Violation bit for secret-dependent conditional branches (`CBZ`/`CBNZ`/`TBZ`/`TBNZ`/`B.cond`).
    pub static fun maskSecretBranch() -> u32
    spec { effects no_alloc, no_recursion } { 1 }

    /// Violation bit for secret-dependent variable-latency division (`UDIV`/`SDIV`).
    pub static fun maskSecretDiv() -> u32
    spec { effects no_alloc, no_recursion } { 2 }

    /// Violation bit for unsplit secret GPR or 128-bit NEON stack spills (`STR`/`STP`).
    pub static fun maskSecretDmpSpill() -> u32
    spec { effects no_alloc, no_recursion } { 4 }

    /// Violation bit for secret-indexed register-offset memory loads or stores (`[Xn, Xm]`).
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

    /// Returns `true` when `w` encodes a 64-bit GPR spill (`STR`/`STP Xt, [SP, ...]`).
    pub static fun isGprSpillToSp(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if (w & 0xFFC0_03E0) == 0xF900_03E0 {
            return true
        }
        let top: u32 = w & 0xFE40_03E0
        (w & 0x8000_0000) != 0 && (top == 0xA800_03E0 || top == 0xA900_03E0 || top == 0xA980_03E0)
    }

    /// Returns `true` when `w` encodes a 128-bit NEON spill (`STR`/`STP Qt, [SP, ...]`).
    pub static fun isNeonSpillToSp(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if (w & 0xFFC0_03E0) == 0x3D80_03E0 {
            return true
        }
        let top: u32 = w & 0xFE40_03E0
        (w & 0xC440_0000) == 0x8400_0000 && (top == 0xAC00_03E0 || top == 0xAD00_03E0 || top == 0xAD80_03E0)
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

    /// Returns `true` when `w` is a variable-latency division (`UDIV`/`SDIV`).
    pub static fun isDivInsn(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0x7FE0_FC00) == 0x1AC0_0800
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
        // Covers ADDS/SUBS imm/reg, ANDS reg, and ANDS imm (TST Xn, #imm).
        (w & 0x7F80_0000) == 0x7200_0000
            || (((w & 0x1F00_0000) == 0x1100_0000 || (w & 0x1F20_0000) == 0x0B00_0000 || (w & 0x1F00_0000) == 0x0A00_0000)
            && (w & 0x2000_0000) != 0)
    }

    /// Returns `true` when `w` is an indirect branch or call (`BR`/`BLR Xn`).
    pub static fun isIndirectBranchReg(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0xFFFF_FC1F) == 0xD61F_0000 || (w & 0xFFFF_FC1F) == 0xD63F_0000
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

    private static fun updateGprTaint(_ w: u32, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let gpr = st[0] as u32
        let rd: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        if PostRaCtInsn.isDataProcImm(w) {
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
            return
        }
        if PostRaCtInsn.isDataProcReg(w) {
            let rm: u32 = (w >> 16) & 31
            let ra: u32 = (w >> 10) & 31
            let srcT: bool = PostRaCtInsn.isRegTainted(gpr, rn) || PostRaCtInsn.isRegTainted(gpr, rm)
                || ((w & 0x1F00_0000) == 0x1B00_0000 && PostRaCtInsn.isRegTainted(gpr, ra))
                || ((w & 0x1FE0_0000) == 0x1A80_0000 && st[2] != 0)
            PostRaCtInsn.setGprBit(&st, rd: rd, tainted: srcT, setFlags: PostRaCtInsn.setsFlags(w))
        }
    }

    private static fun updateStackReloadTaint(_ w: u32, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let rt: u32 = w & 31
        if (w & 0xFFC0_03E0) == 0xF940_03E0 {
            let sT: bool = ((st[3] >> (((w >> 10) & 63) as u64)) & 1) != 0
            PostRaCtInsn.setGprBit(&st, rd: rt, tainted: sT, setFlags: false)
            return
        }
        let ldpTop: u32 = w & 0xFE40_03E0
        if (w & 0x8000_0000) != 0 && (ldpTop == 0xA840_03E0 || ldpTop == 0xA940_03E0 || ldpTop == 0xA9C0_03E0) {
            let sT: bool = ((st[3] >> (((w >> 10) & 63) as u64)) & 1) != 0
            PostRaCtInsn.setGprBit(&st, rd: rt, tainted: sT, setFlags: false)
            PostRaCtInsn.setGprBit(&st, rd: (w >> 10) & 31, tainted: sT, setFlags: false)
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
            let isPair: bool = (w & 0xFFC0_03E0) != 0xF900_03E0
            if PostRaCtInsn.isRegTainted(gpr, rt) || (isPair && PostRaCtInsn.isRegTainted(gpr, rt2)) {
                if collectStats {
                    stats[3] +%= 1
                }
                let slotBit: u32 = isPair ? ((w >> 15) & 63) : ((w >> 10) & 63)
                st[3] |= (1 as u64) << (slotBit as u64)
                return PostRaCtInsn.maskSecretDmpSpill()
            }
        } else if PostRaCtInsn.isNeonSpillToSp(w) {
            let vec = st[1] as u32
            let isPair: bool = (w & 0xFFC0_03E0) != 0x3D80_03E0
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
            let rn: u32 = (w >> 5) & 31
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
        let vio: u32 = PostRaCtInsn.auditBranchOrDiv(w, st, &stats, collectStats: collectStats)
        | PostRaCtInsn.auditSpill(w, &st, &stats, collectStats: collectStats)
        PostRaCtInsn.updateGprTaint(w, &st)
        PostRaCtInsn.updateMemAndVecTaint(w, &st)
        vio
    }
}

test "PostRaCtInsn classifies ARM64 branches, divisions, register-offset & tainted-base loads, and stack spills accurately" {
    expect(PostRaCtInsn.isCondBranchReg(0x3600_0042) && !PostRaCtInsn.isCondBranchReg(0xD503_30FF))
    expect(PostRaCtInsn.isCondBranchFlags(0x5400_0040) && PostRaCtInsn.isDivInsn(0x9AC1_0800))
    expect(PostRaCtInsn.isGprSpillToSp(0xF900_07E0) && PostRaCtInsn.isNeonSpillToSp(0xAD00_07E0))
    expect(PostRaCtInsn.isRegOffsetMem(0x3860_6862) && !PostRaCtInsn.isRegOffsetMem(0xCA01_0002))
    expect(PostRaCtInsn.isBaseOffsetMem(0x3940_0108))
    var st = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 6)
    st[0] = 1 << 8
    expect((PostRaCtInsn.auditOne(0x3940_0108, &st, &stats, collectStats: true) & PostRaCtInsn.maskSecretMemIndex()) != 0)
    // Stack load [sp, #0] (`rn == 31`) must NOT false-positive.
    st[0] = 0xFFFF_FFFF
    expect((PostRaCtInsn.auditOne(0xF940_03E0, &st, &stats, collectStats: false) & PostRaCtInsn.maskSecretMemIndex()) == 0)
}
