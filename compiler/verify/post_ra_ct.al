/// Standalone `O(N)` Post-RA ARM64 Mach-O / ELF64 Machine-Code CT + Blade `sb` + DMP Certifier (`proven`).
///
/// Independently certifies compiled ARM64 machine code (zero SMT solver in the TCB, zero text disassembly!)
/// directly over raw 32-bit little-endian opcodes extracted from Mach-O 64-bit (`0xFEEDFACF`) or ELF64 (`\x7fELF`):
/// - Bit 0 (`1`): `SECRET_BRANCH` — `CBZ`/`CBNZ`/`TBZ`/`TBNZ` on tainted GPR or `B.cond` on tainted `NZCV`
/// - Bit 1 (`2`): `SECRET_VAR_LATENCY` — `UDIV`/`SDIV` with any tainted operand
/// - Bit 2 (`4`): `SECRET_DMP_SPILL` — unsplit 64-bit GPR (`STR/STP Xn, [SP]`) or 128-bit NEON (`STR/STP Qn, [SP]`) spill
/// - Bit 3 (`8`): `MISSING_BARRIER` — neither Blade `SB` (`0xD50330FF`) nor `CSDB` (`0xD503229F`) present
/// - Bit 4 (`16`): `MISSING_DIT` — neither `MSR DIT, #1` (`0xD503415F`) nor DIT runtime `BL` present
proven mod compiler.verify.post_ra_ct

/// Standalone post-RA ARM64 machine-code constant-time, speculative-barrier, and DMP-spill certifier.
pub struct PostRaCtCert {
    pub static fun maskSecretBranch() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun maskSecretDiv() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun maskSecretDmpSpill() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun maskMissingBarrier() -> u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun maskMissingDit() -> u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static fun maskSecretMemIndex() -> u32 spec { effects no_alloc, no_recursion } { 32 }

    /// Reads little-endian `u32` from `buf[off..off + 4]`.
    pub static fun readU32LE(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off <= 500_000_000 && off + 4 <= buf.count
    } { (buf[off] as u32) | ((buf[off + 1] as u32) << 8) | ((buf[off + 2] as u32) << 16) | ((buf[off + 3] as u32) << 24) }

    /// Reads little-endian `u64` from `buf[off..off + 8]`.
    pub static fun readU64LE(_ buf: Span<u8>, at off: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires off <= 500_000_000 && off + 8 <= buf.count
    } { (PostRaCtCert.readU32LE(buf, at: off) as u64) | ((PostRaCtCert.readU32LE(buf, at: off + 4) as u64) << 32) }

    private static fun regBit(_ reg: u32) -> u32 spec { effects no_alloc, no_recursion } { reg < 31 ? ((1 as u32) << reg) : 0 }
    private static fun isRegTainted(_ gprMask: u32, _ reg: u32) -> bool spec { effects no_alloc, no_recursion } { reg < 31 && (gprMask & ((1 as u32) << reg)) != 0 }
    private static fun isVecTainted(_ vecMask: u32, _ reg: u32) -> bool spec { effects no_alloc, no_recursion } { reg < 32 && (vecMask & ((1 as u32) << reg)) != 0 }

    private static fun isGprSpillToSp(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        // STR Xt, [SP, #imm] (64-bit unsigned offset)
        if (w & 0xFFC0_03E0) == 0xF900_03E0 { return true }
        // STP Xt1, Xt2, [SP, #imm] (64-bit signed offset / pre-index / post-index)
        let top: u32 = w & 0xFE40_03E0
        (w & 0x8000_0000) != 0 && (top == 0xA800_03E0 || top == 0xA900_03E0 || top == 0xA980_03E0)
    }

    private static fun isNeonSpillToSp(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        // STR Qt, [SP, #imm] (128-bit unsigned offset)
        if (w & 0xFFC0_03E0) == 0x3D80_03E0 { return true }
        // STP Qt1, Qt2, [SP, #imm] (128-bit SIMD pair: opc=10, V=1, L=0, Rn=31)
        let top: u32 = w & 0xFE40_03E0
        (w & 0xC440_0000) == 0x8400_0000 && (top == 0xAC00_03E0 || top == 0xAD00_03E0 || top == 0xAD80_03E0)
    }

    private static fun isCondBranchReg(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let m: u32 = w & 0x7E00_0000
        m == 0x3400_0000 || m == 0x3600_0000
    }

    private static fun isCondBranchFlags(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        (w & 0xFF00_0010) == 0x5400_0000
    }

    private static fun isDivInsn(_ w: u32) -> bool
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
        // ADDS/SUBS imm/reg, ANDS reg, ANDS imm (TST Xn, #imm = 0x7200_0000 / 0xF200_0000)
        (w & 0x7F80_0000) == 0x7200_0000
            || (((w & 0x1F00_0000) == 0x1100_0000 || (w & 0x1F20_0000) == 0x0B00_0000 || (w & 0x1F00_0000) == 0x0A00_0000)
            && (w & 0x2000_0000) != 0)
    }

    private static fun isRegOffsetMem(_ w: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        // LDR/LDRB/LDRH/STR/STRB/STRH Rt, [Xn, Xm] (register-offset memory access)
        (w & 0x3B20_0C00) == 0x3820_0800
    }

    private static fun setGprBit(st: inout Span<u64>, rd: u32, tainted: bool, setFlags: bool)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let gpr = st[0] as u32
        let nb: u32 = PostRaCtCert.regBit(rd)
        st[0] = (tainted ? (gpr | nb) : (gpr & (0xFFFF_FFFF ^ nb))) as u64
        if setFlags { st[2] = tainted ? 1 : 0 }
    }

    private static fun updateGprTaint(_ w: u32, st: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        let gpr = st[0] as u32
        let rd: u32 = w & 31
        let rn: u32 = (w >> 5) & 31
        if PostRaCtCert.isDataProcImm(w) {
            if (w & 0x1F80_0000) == 0x1280_0000 {
                if (w & 0x6000_0000) != 0x6000_0000 {
                    PostRaCtCert.setGprBit(&st, rd: rd, tainted: false, setFlags: false)
                }
                return
            }
            PostRaCtCert.setGprBit(&st, rd: rd, tainted: PostRaCtCert.isRegTainted(gpr, rn), setFlags: PostRaCtCert.setsFlags(w))
            return
        }
        if PostRaCtCert.isDataProcReg(w) {
            let rm: u32 = (w >> 16) & 31
            let ra: u32 = (w >> 10) & 31
            let srcT: bool = PostRaCtCert.isRegTainted(gpr, rn) || PostRaCtCert.isRegTainted(gpr, rm)
                || ((w & 0x1F00_0000) == 0x1B00_0000 && PostRaCtCert.isRegTainted(gpr, ra))
                || ((w & 0x1FE0_0000) == 0x1A80_0000 && st[2] != 0)
            PostRaCtCert.setGprBit(&st, rd: rd, tainted: srcT, setFlags: PostRaCtCert.setsFlags(w))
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
            PostRaCtCert.setGprBit(&st, rd: rt, tainted: sT, setFlags: false)
            return
        }
        let ldpTop: u32 = w & 0xFE40_03E0
        if (w & 0x8000_0000) != 0 && (ldpTop == 0xA840_03E0 || ldpTop == 0xA940_03E0 || ldpTop == 0xA9C0_03E0) {
            let sT: bool = ((st[3] >> (((w >> 10) & 63) as u64)) & 1) != 0
            PostRaCtCert.setGprBit(&st, rd: rt, tainted: sT, setFlags: false)
            PostRaCtCert.setGprBit(&st, rd: (w >> 10) & 31, tainted: sT, setFlags: false)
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
                if PostRaCtCert.isRegTainted(gpr, rn) { st[1] = (vec | ((1 as u32) << rt)) as u64 }
            } else if PostRaCtCert.isVecTainted(vec, rn) {
                st[0] = (gpr | PostRaCtCert.regBit(rt)) as u64
            }
            return
        }
        if (w & 0x9F20_0400) == 0x0E20_0400 {
            let rm: u32 = (w >> 16) & 31
            if PostRaCtCert.isVecTainted(vec, rn) || PostRaCtCert.isVecTainted(vec, rm) {
                st[1] = (vec | ((1 as u32) << rt)) as u64
            }
            return
        }
        PostRaCtCert.updateStackReloadTaint(w, &st)
    }

    private static fun auditSpill(_ w: u32, st: inout Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4 && stats.count >= 6
    } {
        let rt: u32 = w & 31
        let rt2: u32 = (w >> 10) & 31
        if PostRaCtCert.isGprSpillToSp(w) {
            let gpr = st[0] as u32
            let isPair: bool = (w & 0xFFC0_03E0) != 0xF900_03E0
            if PostRaCtCert.isRegTainted(gpr, rt) || (isPair && PostRaCtCert.isRegTainted(gpr, rt2)) {
                if collectStats { stats[3] = stats[3] +% 1 }
                st[3] = st[3] | ((1 as u64) << (((w >> 10) & 63) as u64))
                return PostRaCtCert.maskSecretDmpSpill()
            }
        } else if PostRaCtCert.isNeonSpillToSp(w) {
            let vec = st[1] as u32
            let isPair: bool = (w & 0xFFC0_03E0) != 0x3D80_03E0
            if PostRaCtCert.isVecTainted(vec, rt) || (isPair && PostRaCtCert.isVecTainted(vec, rt2)) {
                if collectStats { stats[3] = stats[3] +% 1 }
                return PostRaCtCert.maskSecretDmpSpill()
            }
        }
        0
    }

    private static fun auditMemIndex(_ w: u32, _ st: Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4 && stats.count >= 6
    } {
        if PostRaCtCert.isRegOffsetMem(w) && PostRaCtCert.isRegTainted(st[0] as u32, (w >> 16) & 31) {
            if collectStats { stats[3] = stats[3] +% 1 }
            return PostRaCtCert.maskSecretMemIndex()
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
        if (PostRaCtCert.isCondBranchReg(w) && PostRaCtCert.isRegTainted(gpr, rt))
            || (PostRaCtCert.isCondBranchFlags(w) && st[2] != 0)
        {
            vio = vio | PostRaCtCert.maskSecretBranch()
            if collectStats { stats[1] = stats[1] +% 1 }
        }
        if PostRaCtCert.isDivInsn(w) {
            let rn: u32 = (w >> 5) & 31
            let rm: u32 = (w >> 16) & 31
            if PostRaCtCert.isRegTainted(gpr, rn) || PostRaCtCert.isRegTainted(gpr, rm) {
                vio = vio | PostRaCtCert.maskSecretDiv()
                if collectStats { stats[2] = stats[2] +% 1 }
            }
        }
        vio | PostRaCtCert.auditMemIndex(w, st, &stats, collectStats: collectStats)
    }

    private static fun auditOneInsn(_ w: u32, st: inout Span<u64>, stats: inout Span<u32>, collectStats: bool) -> u32
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4 && stats.count >= 6
    } {
        if w == 0xD503_30FF || w == 0xD503_229F {
            if collectStats { stats[4] = stats[4] +% 1 }
            return 0
        }
        if w == 0xD503_415F || (w & 0xFC00_0000) == 0x9400_0000 {
            if collectStats { stats[5] = stats[5] +% 1 }
            return 0
        }
        let vio: u32 = PostRaCtCert.auditBranchOrDiv(w, st, &stats, collectStats: collectStats)
        | PostRaCtCert.auditSpill(w, &st, &stats, collectStats: collectStats)
        PostRaCtCert.updateGprTaint(w, &st)
        PostRaCtCert.updateMemAndVecTaint(w, &st)
        vio
    }

    /// Certifies raw ARM64 32-bit machine code `code[0..wordCount)` with initial secret register masks.
    /// Writes `[wordCount, branchVios, divVios, spillVios, barrierCount, ditCount]` into `stats[0..6)`.
    pub static fun certifyArm64Words(
        _ code: Span<u32>, wordCount: usize, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, stats: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires wordCount <= code.count && wordCount <= 1_000_000 && stats.count >= 6
    } {
        for k in 0..6 { stats[k] = 0 }
        stats[0] = wordCount as u32
        var st = Span<u64>(stack: 4)
        st[0] = secretGprMask as u64
        st[1] = secretVecMask as u64
        st[2] = 0
        st[3] = 0
        var mask: u32 = 0
        for pass in 0..2 {
            let collect: bool = pass == 1
            for i in 0..wordCount {
                let w: u32 = code[i]
                mask = mask | PostRaCtCert.auditOneInsn(w, &st, &stats, collectStats: collect)
                if w == 0xD65F_03C0 {
                    st[0] = secretGprMask as u64
                    st[1] = secretVecMask as u64
                    st[2] = 0
                    st[3] = 0
                }
            }
        }
        if requireBarrier && stats[4] == 0 { mask = mask | PostRaCtCert.maskMissingBarrier() }
        if requireDit && stats[5] == 0 { mask = mask | PostRaCtCert.maskMissingDit() }
        mask
    }

    private static fun isTextSectName(_ bin: Span<u8>, at sOff: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires sOff <= 200_000_000 && sOff + 6 <= bin.count
    } {
        PostRaCtCert.readU32LE(bin, at: sOff) == 0x6574_5F5F && bin[sOff + 4] == 'x' && bin[sOff + 5] == 't'
    }

    private static fun scanMachOSegment(_ bin: Span<u8>, segOff: usize, segEnd: usize, outSpan: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires bin.count <= 200_000_000 && segOff <= segEnd && segEnd <= bin.count && outSpan.count >= 2
    } {
        if segEnd - segOff < 72 { return false }
        let nsects = PostRaCtCert.readU32LE(bin, at: segOff + 64) as usize
        let slim: usize = nsects <= 64 ? nsects : 64
        var sOff: usize = segOff + 72
        for _s in 0..slim {
            if sOff + 80 > segEnd { break }
            if PostRaCtCert.isTextSectName(bin, at: sOff) {
                let sz = PostRaCtCert.readU64LE(bin, at: sOff + 40) as usize
                let foff = PostRaCtCert.readU32LE(bin, at: sOff + 48) as usize
                if foff <= bin.count && sz <= bin.count - foff {
                    outSpan[0] = foff
                    outSpan[1] = sz
                    return true
                }
            }
            sOff = sOff + 80
        }
        false
    }

    /// Extracts `(fileOff, byteSize)` of `__TEXT,__text` from a Mach-O 64-bit binary (`0xFEEDFACF`).
    pub static fun extractMachOText(_ bin: Span<u8>, outSpan: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires bin.count <= 200_000_000 && outSpan.count >= 2
    } {
        if bin.count < 32 || PostRaCtCert.readU32LE(bin, at: 0) != 0xFEED_FACF {
            return false
        }
        let ncmds = PostRaCtCert.readU32LE(bin, at: 16) as usize
        let lim: usize = ncmds <= 128 ? ncmds : 128
        var off: usize = 32
        for _i in 0..lim {
            if off + 8 > bin.count { return false }
            let cmd: u32 = PostRaCtCert.readU32LE(bin, at: off)
            let cmdsize = PostRaCtCert.readU32LE(bin, at: off + 4) as usize
            if cmdsize < 8 || off + cmdsize > bin.count { return false }
            if cmd == 0x19 && PostRaCtCert.scanMachOSegment(bin, segOff: off, segEnd: off + cmdsize, &outSpan) {
                return true
            }
            off = off + cmdsize
        }
        false
    }

    private static fun checkElf64Section(_ bin: Span<u8>, cur: usize, outSpan: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires bin.count <= 200_000_000 && cur <= bin.count && outSpan.count >= 2
    } {
        if bin.count - cur < 64 { return false }
        let shType: u32 = PostRaCtCert.readU32LE(bin, at: cur + 4)
        let shFlags: u64 = PostRaCtCert.readU64LE(bin, at: cur + 8)
        if shType != 1 || (shFlags & 4) == 0 { return false }
        let foff = PostRaCtCert.readU64LE(bin, at: cur + 24) as usize
        let sz = PostRaCtCert.readU64LE(bin, at: cur + 32) as usize
        if foff > bin.count || sz > bin.count - foff { return false }
        outSpan[0] = foff
        outSpan[1] = sz
        true
    }

    /// Extracts `(fileOff, byteSize)` of `.text` (`SHT_PROGBITS` + `SHF_EXECINSTR`) from an ELF64 binary.
    pub static fun extractElf64Text(_ bin: Span<u8>, outSpan: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires bin.count <= 200_000_000 && outSpan.count >= 2
    } {
        if bin.count < 64 || PostRaCtCert.readU32LE(bin, at: 0) != 0x464C_457F || bin[4] != 2 {
            return false
        }
        let shoff = PostRaCtCert.readU64LE(bin, at: 40) as usize
        let shentsize = (PostRaCtCert.readU32LE(bin, at: 58) & 0xFFFF) as usize
        let shnum = (PostRaCtCert.readU32LE(bin, at: 60) & 0xFFFF) as usize
        if shentsize < 64 || shoff >= bin.count { return false }
        let lim: usize = shnum <= 256 ? shnum : 256
        for i in 0..lim {
            let cur: usize = shoff +% (i *% shentsize)
            if cur >= bin.count { break }
            if PostRaCtCert.checkElf64Section(bin, cur: cur, &outSpan) { return true }
        }
        false
    }

    private static fun certifyBinRange(
        _ bin: Span<u8>, foff: usize, lim: usize, secretGprMask: u32, secretVecMask: u32,
        st: inout Span<u64>, stats: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires bin.count <= 200_000_000 && lim <= 65_536 && st.count >= 4 && stats.count >= 6
    } {
        var mask: u32 = 0
        for pass in 0..2 {
            let collect: bool = pass == 1
            for i in 0..lim {
                let at: usize = foff +% (i *% 4)
                if at + 4 <= bin.count {
                    let w: u32 = PostRaCtCert.readU32LE(bin, at: at)
                    mask = mask | PostRaCtCert.auditOneInsn(w, &st, &stats, collectStats: collect)
                    if w == 0xD65F_03C0 {
                        st[0] = secretGprMask as u64
                        st[1] = secretVecMask as u64
                        st[2] = 0
                        st[3] = 0
                    }
                }
            }
        }
        mask
    }

    /// Certifies a Mach-O 64-bit or ELF64 ARM64 binary/object buffer in `O(N)` time (zero allocation).
    pub static fun certifyBinary(
        _ bin: Span<u8>, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, stats: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires bin.count <= 200_000_000 && stats.count >= 6
    } {
        var sec = Span<usize>(stack: 2)
        if !PostRaCtCert.extractMachOText(bin, &sec) && !PostRaCtCert.extractElf64Text(bin, &sec) {
            return 0x8000_0000
        }
        let words: usize = sec[1] >> 2
        let lim: usize = words <= 65_536 ? words : 65_536
        for k in 0..6 { stats[k] = 0 }
        stats[0] = lim as u32
        var st = Span<u64>(stack: 4)
        st[0] = secretGprMask as u64
        st[1] = secretVecMask as u64
        st[2] = 0
        st[3] = 0
        var mask: u32 = PostRaCtCert.certifyBinRange(bin, foff: sec[0], lim: lim, secretGprMask: secretGprMask, secretVecMask: secretVecMask, &st, &stats)
        if requireBarrier && stats[4] == 0 { mask = mask | PostRaCtCert.maskMissingBarrier() }
        if requireDit && stats[5] == 0 { mask = mask | PostRaCtCert.maskMissingDit() }
        mask
    }
}

test "PostRaCtCert certifies clean CT-6+DIT+SB ARM64 code and rejects branch, div, DMP GPR/NEON spills, and missing SB" {
    var stats = Span<u32>(stack: 6)
    // 1. Clean CT-6 + MSR DIT,#1 + EOR + CSEL + SB + MSR DIT,#0 + RET
    let clean: Span<u32> = [0xD503_415F, 0xCA01_0002, 0x9A81_0040, 0xD503_30FF, 0xD503_405F, 0xD65F_03C0]
    expect(PostRaCtCert.certifyArm64Words(clean, wordCount: 6, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) == 0)
    expect(stats[4] == 1 && stats[5] == 1)

    // 2. Leaky TBZ branch on secret x2 (derived from x0 ^ x1)
    let leakyBr: Span<u32> = [0xD503_415F, 0xCA01_0002, 0x3600_0042, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(leakyBr, wordCount: 4, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 3. Missing Blade SB / CSDB speculation barrier
    let noSb: Span<u32> = [0xD503_415F, 0xCA01_0002, 0xD65F_03C0]
    expect((PostRaCtCert.certifyArm64Words(noSb, wordCount: 3, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskMissingBarrier()) != 0)

    // 4. Secret 64-bit GPR spill (STR X0, [SP, #8]) AND 128-bit NEON spill (STP Q0, Q1, [SP])
    let gprSpill: Span<u32> = [0xD503_415F, 0xF900_07E0, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(gprSpill, wordCount: 3, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretDmpSpill()) != 0)
    let neonSpill: Span<u32> = [0xD503_415F, 0xAD00_07E0, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(neonSpill, wordCount: 3, secretGprMask: 0, secretVecMask: 1, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretDmpSpill()) != 0)

    // 5. Variable-latency UDIV X0, X0, X1 on secret operand
    let divBad: Span<u32> = [0xD503_415F, 0x9AC1_0800, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(divBad, wordCount: 3, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    // 6. TST X0, #1 (ANDS imm 0xF240001F) -> B.EQ (0x54000040) secret flag branch!
    let tstBr: Span<u32> = [0xD503_415F, 0xF240_001F, 0x5400_0040, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(tstBr, wordCount: 4, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    // 7. Secret-indexed S-box load LDRB W2, [X3, X0] (0x38606862, Rm=X0 tainted) -> maskSecretMemIndex!
    let sboxLd: Span<u32> = [0xD503_415F, 0x3860_6862, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(sboxLd, wordCount: 3, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretMemIndex()) != 0)
}
