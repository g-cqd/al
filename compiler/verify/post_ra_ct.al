/// Standalone `O(N)` Post-RA ARM64 Mach-O and ELF64 Machine-Code Constant-Time Certifier (`proven`).
///
/// Extracts executable `.text` / `__TEXT,__text` sections directly from Mach-O 64-bit (`0xFEEDFACF`)
/// or ELF64 (`\x7fELF`) binaries and delegates per-instruction decoding and taint propagation to
/// `PostRaCtInsn` (`compiler.verify.post_ra_ct_insn`).
///
/// Violation mask bits:
/// - `1`: `SECRET_BRANCH` (`CBZ`/`CBNZ`/`TBZ`/`TBNZ` on tainted GPR or `B.cond` on tainted `NZCV`)
/// - `2`: `SECRET_VAR_LATENCY` (`UDIV`/`SDIV` with any tainted operand)
/// - `4`: `SECRET_DMP_SPILL` (unsplit 64-bit GPR or 128-bit NEON spill to `[SP]`)
/// - `8`: `MISSING_BARRIER` (neither Blade `SB` nor `CSDB` present)
/// - `16`: `MISSING_DIT` (neither `MSR DIT, #1` nor DIT runtime `BL` present)
/// - `32`: `SECRET_MEM_INDEX` (register-offset load/store `[Xn, Xm]` indexed by a tainted register)
proven mod compiler.verify.post_ra_ct

use compiler.verify.post_ra_ct_insn

/// Mach-O 64-bit and ELF64 ARM64 binary/word constant-time certifier.
pub struct PostRaCtCert {
    /// Violation mask for secret-dependent branches.
    pub static fun maskSecretBranch() -> u32
    spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskSecretBranch() }

    /// Violation mask for secret-dependent divisions.
    pub static fun maskSecretDiv() -> u32
    spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskSecretDiv() }

    /// Violation mask for secret GPR or NEON stack spills.
    pub static fun maskSecretDmpSpill() -> u32
    spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskSecretDmpSpill() }

    /// Violation mask for missing speculation barrier (`SB` or `CSDB`).
    pub static fun maskMissingBarrier() -> u32
    spec { effects no_alloc, no_recursion } { 8 }

    /// Violation mask for missing ARMv8.4 DIT prologue.
    pub static fun maskMissingDit() -> u32
    spec { effects no_alloc, no_recursion } { 16 }

    /// Violation mask for secret-indexed memory access.
    pub static fun maskSecretMemIndex() -> u32
    spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskSecretMemIndex() }

    /// Reads a little-endian `u32` from `buf[off..off + 4]`.
    pub static fun readU32LE(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off <= 500_000_000 && off + 4 <= buf.count
    } {
        (buf[off] as u32)
        | ((buf[off + 1] as u32) << 8)
        | ((buf[off + 2] as u32) << 16)
        | ((buf[off + 3] as u32) << 24)
    }

    /// Reads a little-endian `u64` from `buf[off..off + 8]`.
    pub static fun readU64LE(_ buf: Span<u8>, at off: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires off <= 500_000_000 && off + 8 <= buf.count
    } {
        (PostRaCtCert.readU32LE(buf, at: off) as u64)
        | ((PostRaCtCert.readU32LE(buf, at: off + 4) as u64) << 32)
    }

    private static fun resetTaintState(st: inout Span<u64>, secretGprMask: u32, secretVecMask: u32)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 4
    } {
        st[0] = secretGprMask as u64
        st[1] = secretVecMask as u64
        st[2] = 0
        st[3] = 0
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
        for k in 0..6 {
            stats[k] = 0
        }
        stats[0] = wordCount as u32
        var st = Span<u64>(stack: 4)
        PostRaCtCert.resetTaintState(&st, secretGprMask: secretGprMask, secretVecMask: secretVecMask)
        var mask: u32 = 0
        for pass in 0..2 {
            let collect: bool = pass == 1
            for i in 0..wordCount {
                let w: u32 = code[i]
                mask |= PostRaCtInsn.auditOne(w, &st, &stats, collectStats: collect)
                if w == 0xD65F_03C0 {
                    PostRaCtCert.resetTaintState(&st, secretGprMask: secretGprMask, secretVecMask: secretVecMask)
                }
            }
        }
        if requireBarrier && stats[4] == 0 {
            mask |= PostRaCtCert.maskMissingBarrier()
        }
        if requireDit && stats[5] == 0 {
            mask |= PostRaCtCert.maskMissingDit()
        }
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
        if segEnd - segOff < 72 {
            return false
        }
        let nsects = PostRaCtCert.readU32LE(bin, at: segOff + 64) as usize
        let slim: usize = nsects <= 64 ? nsects : 64
        var sOff: usize = segOff + 72
        for _s in 0..slim {
            if sOff + 80 > segEnd {
                break
            }
            if PostRaCtCert.isTextSectName(bin, at: sOff) {
                let sz = PostRaCtCert.readU64LE(bin, at: sOff + 40) as usize
                let foff = PostRaCtCert.readU32LE(bin, at: sOff + 48) as usize
                if foff <= bin.count && sz <= bin.count - foff {
                    outSpan[0] = foff
                    outSpan[1] = sz
                    return true
                }
            }
            sOff += 80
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
            if off + 8 > bin.count {
                return false
            }
            let cmd: u32 = PostRaCtCert.readU32LE(bin, at: off)
            let cmdsize = PostRaCtCert.readU32LE(bin, at: off + 4) as usize
            if cmdsize < 8 || off + cmdsize > bin.count {
                return false
            }
            if cmd == 0x19 && PostRaCtCert.scanMachOSegment(bin, segOff: off, segEnd: off + cmdsize, &outSpan) {
                return true
            }
            off += cmdsize
        }
        false
    }

    private static fun checkElf64Section(_ bin: Span<u8>, cur: usize, outSpan: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires bin.count <= 200_000_000 && cur <= bin.count && outSpan.count >= 2
    } {
        if bin.count - cur < 64 {
            return false
        }
        let shType: u32 = PostRaCtCert.readU32LE(bin, at: cur + 4)
        let shFlags: u64 = PostRaCtCert.readU64LE(bin, at: cur + 8)
        if shType != 1 || (shFlags & 4) == 0 {
            return false
        }
        let foff = PostRaCtCert.readU64LE(bin, at: cur + 24) as usize
        let sz = PostRaCtCert.readU64LE(bin, at: cur + 32) as usize
        if foff > bin.count || sz > bin.count - foff {
            return false
        }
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
        if shentsize < 64 || shoff >= bin.count {
            return false
        }
        let lim: usize = shnum <= 256 ? shnum : 256
        for i in 0..lim {
            let cur: usize = shoff +% (i *% shentsize)
            if cur >= bin.count {
                break
            }
            if PostRaCtCert.checkElf64Section(bin, cur: cur, &outSpan) {
                return true
            }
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
                    mask |= PostRaCtInsn.auditOne(w, &st, &stats, collectStats: collect)
                    if w == 0xD65F_03C0 {
                        PostRaCtCert.resetTaintState(&st, secretGprMask: secretGprMask, secretVecMask: secretVecMask)
                    }
                }
            }
        }
        mask
    }

    /// Certifies a Mach-O 64-bit or ELF64 ARM64 object buffer in `O(N)` time with zero heap allocation.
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
        for k in 0..6 {
            stats[k] = 0
        }
        stats[0] = lim as u32
        var st = Span<u64>(stack: 4)
        PostRaCtCert.resetTaintState(&st, secretGprMask: secretGprMask, secretVecMask: secretVecMask)
        var mask: u32 = PostRaCtCert.certifyBinRange(bin, foff: sec[0], lim: lim, secretGprMask: secretGprMask, secretVecMask: secretVecMask, &st, &stats)
        if requireBarrier && stats[4] == 0 {
            mask |= PostRaCtCert.maskMissingBarrier()
        }
        if requireDit && stats[5] == 0 {
            mask |= PostRaCtCert.maskMissingDit()
        }
        mask
    }
}

test "PostRaCtCert certifies clean CT-6+DIT+SB ARM64 code and rejects branch, div, DMP GPR/NEON spills, and missing SB" {
    var stats = Span<u32>(stack: 6)
    let clean: Span<u32> = [0xD503_415F, 0xCA01_0002, 0x9A81_0040, 0xD503_30FF, 0xD503_405F, 0xD65F_03C0]
    expect(PostRaCtCert.certifyArm64Words(clean, wordCount: 6, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) == 0)
    expect(stats[4] == 1 && stats[5] == 1)

    let leakyBr: Span<u32> = [0xD503_415F, 0xCA01_0002, 0x3600_0042, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(leakyBr, wordCount: 4, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    let noSb: Span<u32> = [0xD503_415F, 0xCA01_0002, 0xD65F_03C0]
    expect((PostRaCtCert.certifyArm64Words(noSb, wordCount: 3, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskMissingBarrier()) != 0)

    let gprSpill: Span<u32> = [0xD503_415F, 0xF900_07E0, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(gprSpill, wordCount: 3, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretDmpSpill()) != 0)
    let neonSpill: Span<u32> = [0xD503_415F, 0xAD00_07E0, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(neonSpill, wordCount: 3, secretGprMask: 0, secretVecMask: 1, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretDmpSpill()) != 0)

    let divBad: Span<u32> = [0xD503_415F, 0x9AC1_0800, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(divBad, wordCount: 3, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretDiv()) != 0)

    let tstBr: Span<u32> = [0xD503_415F, 0xF240_001F, 0x5400_0040, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(tstBr, wordCount: 4, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretBranch()) != 0)

    let sboxLd: Span<u32> = [0xD503_415F, 0x3860_6862, 0xD503_30FF]
    expect((PostRaCtCert.certifyArm64Words(sboxLd, wordCount: 3, secretGprMask: 1, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskSecretMemIndex()) != 0)
}
