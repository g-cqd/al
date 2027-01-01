/// Standalone Post-RA ARM64 & x86_64 Mach-O/ELF64 Machine-Code Constant-Time Certifier (`al cert-ct v4`, `proven`, C11-seed-safe).
/// Raises ARM64 CFG cap to `16,384` words, preserves nested `MRS/MSR DIT` restores, and decodes x86_64 CT.
proven mod compiler.verify.post_ra_ct

use compiler.verify.post_ra_ct_insn

/// Mach-O 64-bit and ELF64 ARM64 & x86_64 machine-code constant-time certifier (`proven`, zero heap).
pub struct PostRaCtCert {
    pub static fun maskSecretBranch() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskSecretBranch() }
    pub static fun maskSecretDiv() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskSecretDiv() }
    pub static fun maskSecretDmpSpill() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskSecretDmpSpill() }
    pub static fun maskMissingBarrier() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskMissingBarrier() }
    pub static fun maskMissingDit() -> u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static fun maskSecretMemIndex() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskSecretMemIndex() }
    pub static fun maskDitCleared() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskDitCleared() }
    pub static fun maskForbiddenSyscall() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskForbiddenSyscall() }
    pub static fun maskUncertifiedCall() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskUncertifiedCall() }
    pub static fun maskCfgTooLarge() -> u32 spec { effects no_alloc, no_recursion } { PostRaCtInsn.maskCfgTooLarge() }

    pub static fun readU32LE(_ buf: Span<u8>, at off: usize) -> u32 spec { effects no_alloc, no_recursion; requires off <= 500_000_000 && off + 4 <= buf.count } {
        (buf[off] as u32) | ((buf[off + 1] as u32) << 8) | ((buf[off + 2] as u32) << 16) | ((buf[off + 3] as u32) << 24)
    }
    pub static fun readU64LE(_ buf: Span<u8>, at off: usize) -> u64 spec { effects no_alloc, no_recursion; requires off <= 500_000_000 && off + 8 <= buf.count } {
        (PostRaCtCert.readU32LE(buf, at: off) as u64) | ((PostRaCtCert.readU32LE(buf, at: off + 4) as u64) << 32)
    }
    private static fun joinState(dst: usize, _ st: Span<u64>, inGpr: inout Span<u32>, inVec: inout Span<u32>, inFlag: inout Span<u64>, inStk: inout Span<u64>, reached: inout Span<u8>) -> bool spec { effects no_alloc, no_recursion; requires st.count >= 4 && dst < inGpr.count && dst < inVec.count && dst < inFlag.count && dst < inStk.count && dst < reached.count } {
        let g: u32 = inGpr[dst] | (st[0] as u32)
        let v: u32 = inVec[dst] | (st[1] as u32)
        let flBit: u64 = (inFlag[dst] & 1) | (st[2] & 1)
        let adrpM: u64 = reached[dst] == 0 ? (st[2] & 0xFFFF_FFFF_0000_0000) : (inFlag[dst] & st[2] & 0xFFFF_FFFF_0000_0000)
        let f: u64 = flBit | adrpM
        let s: u64 = inStk[dst] | st[3]
        let changed: bool = reached[dst] == 0 || g != inGpr[dst] || v != inVec[dst] || f != inFlag[dst] || s != inStk[dst]
        inGpr[dst] = g
        inVec[dst] = v
        inFlag[dst] = f
        inStk[dst] = s
        reached[dst] = 1
        changed
    }

    private static fun propagateEdge(
        i: usize, fnLen: usize, w: u32, _ st: Span<u64>,
        inGpr: inout Span<u32>, inVec: inout Span<u32>,
        inFlag: inout Span<u64>, inStk: inout Span<u64>, reached: inout Span<u8>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires fnLen <= 16_384 && i < fnLen && st.count >= 4
        requires inGpr.count >= fnLen && inVec.count >= fnLen
        requires inFlag.count >= fnLen && inStk.count >= fnLen && reached.count >= fnLen
    } {
        let bk: u32 = PostRaCtInsn.branchKind(w)
        var changed = false
        if bk == 1 || bk == 2 {
            let tgt: i64 = (i as i64) +% (PostRaCtInsn.branchTargetDelta(w) as i64)
            if tgt >= 0 && (tgt as usize) < fnLen
                && PostRaCtCert.joinState(tgt as usize, st, &inGpr, &inVec, &inFlag, &inStk, &reached) { changed = true }
        }
        if (bk == 0 || bk == 2 || bk == 4) && i +% 1 < fnLen
            && PostRaCtCert.joinState(i +% 1, st, &inGpr, &inVec, &inFlag, &inStk, &reached) { changed = true }
        changed
    }

    /// Returns `true` iff `MSR DIT, #0`/`MSR DIT, Xn` at `pos` is followed solely by pure epilogue restores ending at `RET*` (<= 32 insns).
    private static fun isEpilogueDitClear(_ words: Span<u32>, fnStart: usize, fnLen: usize, pos: usize) -> bool
    spec { effects no_alloc, no_recursion; requires fnStart <= words.count && fnLen <= words.count - fnStart && pos < fnLen } {
        let rem: usize = fnLen -% (pos +% 1)
        let lim: usize = rem <= 32 ? rem : 32
        for k in 0..lim {
            let w: u32 = words[fnStart +% pos +% 1 +% k]
            if PostRaCtInsn.isReturnInsn(w) { return true }
            if !PostRaCtInsn.isEpilogueRestoreInsn(w) { return false }
        }
        false
    }

    /// Returns `true` iff `MSR s3_3_c4_c2_5, Xn` at `pos` restores a register saved by `MRS Xn, DIT` AFTER an earlier `MSR DIT, #1` (nested CT no-op restore, BSOTA-44B F-02).
    private static fun isNestedDitRestore(_ words: Span<u32>, fnStart: usize, pos: usize, w: u32) -> bool
    spec { effects no_alloc, no_recursion; requires fnStart <= words.count && pos < words.count - fnStart } {
        if (w & 0xFFFF_FFE0) != 0xD51B_42A0 { return false }
        let mrsTarget: u32 = 0xD53B_42A0 | (w & 31)
        var sawMrs = false
        var j: usize = pos
        while j > 0 limit 16_384 {
            j -%= 1
            let pw: u32 = words[fnStart +% j]
            if pw == 0xD503_405F { return false }
            if !sawMrs { if pw == mrsTarget { sawMrs = true } }
            else if pw == 0xD503_415F { return true }
        }
        false
    }

    private static fun runCfgIter(
        _ words: Span<u32>, fnStart: usize, fnLen: usize,
        inGpr: inout Span<u32>, inVec: inout Span<u32>, inFlag: inout Span<u64>,
        inStk: inout Span<u64>, reached: inout Span<u8>, stats: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires fnStart <= words.count && fnLen <= words.count - fnStart && fnLen <= 16_384 && stats.count >= 6
        requires inGpr.count >= fnLen && inVec.count >= fnLen && inFlag.count >= fnLen && inStk.count >= fnLen && reached.count >= fnLen
    } {
        var st = Span<u64>(stack: 4)
        var changed = false
        for i in 0..fnLen {
            if reached[i] == 0 { continue }
            st[0] = inGpr[i] as u64
            st[1] = inVec[i] as u64
            st[2] = inFlag[i]
            st[3] = inStk[i]
            let w: u32 = words[fnStart +% i]
            let _v: u32 = PostRaCtInsn.auditOne(w, &st, &stats, collectStats: false)
            if PostRaCtCert.propagateEdge(i, fnLen: fnLen, w: w, st, &inGpr, &inVec, &inFlag, &inStk, &reached) { changed = true }
        }
        changed
    }

    private static fun isForbiddenMidDitClear(_ words: Span<u32>, fnStart: usize, fnLen: usize, pos: usize, w: u32) -> bool
    spec { effects no_alloc, no_recursion; requires fnStart <= words.count && fnLen <= words.count - fnStart && pos < fnLen } {
        PostRaCtInsn.isDitClearInsn(w)
            && !PostRaCtCert.isEpilogueDitClear(words, fnStart: fnStart, fnLen: fnLen, pos: pos)
            && !PostRaCtCert.isNestedDitRestore(words, fnStart: fnStart, pos: pos, w: w)
    }

    private static fun isCallBlocked(_ w: u32, absWordIdx: usize, secLen: usize, forbidCalls: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if PostRaCtInsn.branchKind(w) != 4 { return false }
        if forbidCalls { return true }
        let delta = PostRaCtInsn.branchTargetDelta(w) as i64
        if delta == 0 { return true }
        let tgt: i64 = (absWordIdx as i64) +% delta
        tgt < 0 || (tgt as usize) >= secLen
    }

    private static fun certifyFuncCfg(
        _ words: Span<u32>, fnStart: usize, fnLen: usize, fnSecOff: usize, secLen: usize,
        secretGprMask: u32, secretVecMask: u32, forbidCalls: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires fnStart <= words.count && fnLen <= words.count - fnStart && fnLen <= 262_144 && stats.count >= 6 } {
        if fnLen == 0 { return 0 }
        if fnLen > 16_384 { return PostRaCtInsn.maskCfgTooLarge() }
        var inGpr = Span<u32>(stack: 16_384)
        var inVec = Span<u32>(stack: 16_384)
        var inFlag = Span<u64>(stack: 16_384)
        var inStk = Span<u64>(stack: 16_384)
        var reached = Span<u8>(stack: 16_384)
        for i in 0..fnLen { inGpr[i] = 0
            inVec[i] = 0
            inFlag[i] = 0
            inStk[i] = 0
            reached[i] = 0 }
        inGpr[0] = secretGprMask
        inVec[0] = secretVecMask
        inStk[0] = secretGprMask != 0 ? 0xFFFF_FFFF_FFFF_FFFF : 0
        reached[0] = 1
        for _iter in 0..96 {
            if !PostRaCtCert.runCfgIter(words, fnStart: fnStart, fnLen: fnLen, &inGpr, &inVec, &inFlag, &inStk, &reached, &stats) { break }
        }
        var st = Span<u64>(stack: 4)
        var mask: u32 = 0
        for i in 0..fnLen {
            if reached[i] == 0 { continue }
            st[0] = inGpr[i] as u64
            st[1] = inVec[i] as u64
            st[2] = inFlag[i]
            st[3] = inStk[i]
            let w: u32 = words[fnStart +% i]
            if PostRaCtCert.isForbiddenMidDitClear(words, fnStart: fnStart, fnLen: fnLen, pos: i, w: w) { mask |= PostRaCtInsn.maskDitCleared() }
            if PostRaCtCert.isCallBlocked(w, absWordIdx: fnSecOff +% i, secLen: secLen, forbidCalls: forbidCalls) { mask |= PostRaCtInsn.maskUncertifiedCall() }
            mask |= PostRaCtInsn.auditOne(w, &st, &stats, collectStats: true)
        }
        mask
    }

    private static fun isZeroMovX0(_ w: u32) -> bool spec { effects no_alloc, no_recursion } { w == 0xD280_0000 || w == 0x5280_0000 || w == 0xAA1F_03E0 || w == 0x2A1F_03E0 }
    /// Returns `true` iff `words[fnStart..fnStart+fnLen)` is pure `NOP` padding or a constant-zero stub (`mov x0, #0`/`mov x0, xzr; ret`).
    private static fun isTrivialConstStub(_ words: Span<u32>, fnStart: usize, fnLen: usize) -> bool
    spec { effects no_alloc, no_recursion; requires fnStart <= words.count && fnLen <= words.count - fnStart && fnLen <= 16_384 } {
        var sawZero: bool = false
        for i in 0..fnLen {
            let w: u32 = words[fnStart +% i]
            if w == 0xD503_201F || w == 0 || w == 0xD503_30FF || w == 0xD503_229F || PostRaCtInsn.isReturnInsn(w) { continue }
            if PostRaCtCert.isZeroMovX0(w) && !sawZero { sawZero = true
                continue }
            return false
        }
        true
    }
    private static fun certifyOneArm64Fn(
        _ words: Span<u32>, fnStart: usize, fnLen: usize, fnSecOff: usize, secLen: usize,
        secretGprMask: u32, secretVecMask: u32, requireBarrier: bool, requireDit: bool, forbidCalls: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires fnStart <= words.count && fnLen <= words.count - fnStart && fnLen <= 262_144 && stats.count >= 6 } {
        let prevBar: u32 = stats[4]
        let prevDit: u32 = stats[5]
        var m: u32 = PostRaCtCert.certifyFuncCfg(words, fnStart: fnStart, fnLen: fnLen, fnSecOff: fnSecOff, secLen: secLen, secretGprMask: secretGprMask, secretVecMask: secretVecMask, forbidCalls: forbidCalls, &stats)
        if fnLen <= 16_384 && !PostRaCtCert.isTrivialConstStub(words, fnStart: fnStart, fnLen: fnLen) {
            if requireBarrier && stats[4] == prevBar { m |= PostRaCtCert.maskMissingBarrier() }
            if requireDit && stats[5] == prevDit { m |= PostRaCtCert.maskMissingDit() }
        }
        m
    }
    private static fun certifyArm64Core(
        _ code: Span<u32>, wordCount: usize, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, forbidCalls: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion
           requires wordCount <= code.count && wordCount <= 262_144 && stats.count >= 6 } {
        for k in 0..6 { stats[k] = 0 }
        stats[0] = wordCount as u32
        var mask: u32 = 0
        var fnStart: usize = 0
        for i in 0..wordCount {
            if PostRaCtInsn.isReturnInsn(code[i]) || i +% 1 == wordCount {
                mask |= PostRaCtCert.certifyOneArm64Fn(code, fnStart: fnStart, fnLen: (i +% 1) -% fnStart, fnSecOff: fnStart, secLen: wordCount, secretGprMask: secretGprMask, secretVecMask: secretVecMask, requireBarrier: requireBarrier, requireDit: requireDit, forbidCalls: forbidCalls, &stats)
                fnStart = i +% 1
            }
        }
        if requireBarrier && stats[4] == 0 { mask |= PostRaCtCert.maskMissingBarrier() }
        if requireDit && stats[5] == 0 { mask |= PostRaCtCert.maskMissingDit() }
        mask
    }

    /// Certifies raw ARM64 32-bit machine code `code[0..wordCount)` with 16,384-word CFG worklist taint fixpoint (`<= 96` iters).
    pub static fun certifyArm64Words(
        _ code: Span<u32>, wordCount: usize, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires wordCount <= code.count && wordCount <= 262_144 && stats.count >= 6 } {
        PostRaCtCert.certifyArm64Core(code, wordCount: wordCount, secretGprMask: secretGprMask, secretVecMask: secretVecMask, requireBarrier: requireBarrier, requireDit: requireDit, forbidCalls: false, &stats)
    }

    /// Strict ARM64 asm/symbol CT certifier: additionally rejects ANY uncertified `BL` call (`maskUncertifiedCall`).
    pub static fun certifyArm64WordsStrict(
        _ code: Span<u32>, wordCount: usize, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires wordCount <= code.count && wordCount <= 262_144 && stats.count >= 6 } {
        PostRaCtCert.certifyArm64Core(code, wordCount: wordCount, secretGprMask: secretGprMask, secretVecMask: secretVecMask, requireBarrier: requireBarrier, requireDit: requireDit, forbidCalls: true, &stats)
    }

    /// Certifies raw x86_64 machine-code bytes `code[0..byteLen)` (`DIV`/`IDIV`, bare `BSF`/`BSR`, `Jcc`/`JMP`/`CALL`, `SYSCALL`, SIB, `LFENCE`).
    pub static fun certifyX64Bytes(_ code: Span<u8>, byteLen: usize, requireBarrier: bool, stats: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires byteLen <= code.count && byteLen <= 65_536 && stats.count >= 6 } {
        PostRaCtInsn.certifyX64Bytes(code, byteLen: byteLen, requireBarrier: requireBarrier, &stats)
    }

    private static fun isTextSectName(_ bin: Span<u8>, at sOff: usize) -> bool
    spec { effects no_alloc, no_recursion; requires sOff <= 200_000_000 && sOff + 6 <= bin.count } {
        PostRaCtCert.readU32LE(bin, at: sOff) == 0x6574_5F5F && bin[sOff + 4] == 'x' && bin[sOff + 5] == 't'
    }

    private static fun scanMachOSegment(_ bin: Span<u8>, segOff: usize, segEnd: usize, outSpan: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && segOff <= segEnd && segEnd <= bin.count && outSpan.count >= 2 } {
        if segEnd - segOff < 72 { return false }
        let nsects = PostRaCtCert.readU32LE(bin, at: segOff + 64) as usize
        let slim: usize = nsects <= 256 ? nsects : 256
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
            sOff += 80
        }
        false
    }

    pub static fun extractMachOText(_ bin: Span<u8>, outSpan: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && outSpan.count >= 2 } {
        if bin.count < 32 || PostRaCtCert.readU32LE(bin, at: 0) != 0xFEED_FACF { return false }
        let ncmds = PostRaCtCert.readU32LE(bin, at: 16) as usize
        let lim: usize = ncmds <= 512 ? ncmds : 512
        var off: usize = 32
        for _i in 0..lim {
            if off + 8 > bin.count { return false }
            let cmd: u32 = PostRaCtCert.readU32LE(bin, at: off)
            let cmdsize = PostRaCtCert.readU32LE(bin, at: off + 4) as usize
            if cmdsize < 8 || off + cmdsize > bin.count { return false }
            if cmd == 0x19 && PostRaCtCert.scanMachOSegment(bin, segOff: off, segEnd: off + cmdsize, &outSpan) { return true }
            off += cmdsize
        }
        false
    }

    private static fun symNameMatches(_ bin: Span<u8>, strAt: usize, _ symName: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && symName.count <= 1024 } {
        if strAt >= bin.count { return false }
        let start: usize = bin[strAt] == '_' ? (strAt +% 1) : strAt
        if start +% symName.count >= bin.count { return false }
        for k in 0..symName.count { if bin[start +% k] != symName[k] { return false } }
        bin[start +% symName.count] == 0
    }

    private static fun findMachOSymtab(_ bin: Span<u8>, outTab: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && outTab.count >= 3 } {
        if bin.count < 32 || PostRaCtCert.readU32LE(bin, at: 0) != 0xFEED_FACF { return false }
        let ncmds = PostRaCtCert.readU32LE(bin, at: 16) as usize
        let lim: usize = ncmds <= 512 ? ncmds : 512
        var off: usize = 32
        for _i in 0..lim {
            if off + 24 > bin.count { return false }
            let cmd: u32 = PostRaCtCert.readU32LE(bin, at: off)
            let cmdsize = PostRaCtCert.readU32LE(bin, at: off + 4) as usize
            if cmdsize < 8 || off + cmdsize > bin.count { return false }
            if cmd == 0x02 && cmdsize >= 24 {
                outTab[0] = PostRaCtCert.readU32LE(bin, at: off + 8) as usize
                outTab[1] = PostRaCtCert.readU32LE(bin, at: off + 12) as usize
                outTab[2] = PostRaCtCert.readU32LE(bin, at: off + 16) as usize
                return true
            }
            off += cmdsize
        }
        false
    }

    private static fun findSymVal(_ bin: Span<u8>, _ tab: Span<usize>, textSize: usize, _ symName: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && tab.count >= 3 && symName.count <= 1024 } {
        let nsyms: usize = tab[1] <= 65_536 ? tab[1] : 65_536
        for i in 0..nsyms {
            let eOff: usize = tab[0] +% (i *% 16)
            if eOff + 16 > bin.count { break }
            if (bin[eOff + 4] & 0x0E) == 0x0E && bin[eOff + 5] == 1 {
                let strx = PostRaCtCert.readU32LE(bin, at: eOff) as usize
                if PostRaCtCert.symNameMatches(bin, strAt: tab[2] +% strx, symName) {
                    let val = PostRaCtCert.readU64LE(bin, at: eOff + 8) as usize
                    if val < textSize { return val }
                }
            }
        }
        0xFFFF_FFFF_FFFF_FFFF
    }

    /// IDX-C2 Bypass #4 fix: skips non-`N_EXT` and local `L*`/`.` labels so `.s` loop labels never truncate symbol range!
    private static fun findNextSymVal(_ bin: Span<u8>, _ tab: Span<usize>, targetOff: usize, textSize: usize) -> usize
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && tab.count >= 3 } {
        let nsyms: usize = tab[1] <= 65_536 ? tab[1] : 65_536
        var nextOff: usize = textSize
        for i in 0..nsyms {
            let eOff: usize = tab[0] +% (i *% 16)
            if eOff + 16 > bin.count { break }
            let nType: u8 = bin[eOff + 4]
            if (nType & 0xE0) == 0 && (nType & 0x0F) == 0x0F && bin[eOff + 5] == 1 {
                let strAt: usize = tab[2] +% (PostRaCtCert.readU32LE(bin, at: eOff) as usize)
                let firstCh: u8 = strAt < bin.count ? bin[strAt] : 0
                if firstCh != 'L' && firstCh != '.' {
                    let val = PostRaCtCert.readU64LE(bin, at: eOff + 8) as usize
                    if val > targetOff && val < nextOff { nextOff = val }
                }
            }
        }
        nextOff
    }

    pub static fun extractMachOSymbolRange(_ bin: Span<u8>, _ symName: Span<u8>, outSpan: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && symName.count <= 1024 && outSpan.count >= 2 } {
        var textSec = Span<usize>(stack: 2)
        var tab = Span<usize>(stack: 3)
        if !PostRaCtCert.extractMachOText(bin, &textSec) || !PostRaCtCert.findMachOSymtab(bin, &tab) { return false }
        let targetOff: usize = PostRaCtCert.findSymVal(bin, tab, textSize: textSec[1], symName)
        if targetOff == 0xFFFF_FFFF_FFFF_FFFF { return false }
        let nextOff: usize = PostRaCtCert.findNextSymVal(bin, tab, targetOff: targetOff, textSize: textSec[1])
        outSpan[0] = textSec[0] +% targetOff
        outSpan[1] = nextOff -% targetOff
        true
    }

    private static fun checkElf64Section(_ bin: Span<u8>, cur: usize, outSpan: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && cur <= bin.count && outSpan.count >= 2 } {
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

    pub static fun extractElf64Text(_ bin: Span<u8>, outSpan: inout Span<usize>) -> bool spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && outSpan.count >= 2 } {
        if bin.count < 64 || PostRaCtCert.readU32LE(bin, at: 0) != 0x464C_457F || bin[4] != 2 { return false }
        let shoff = PostRaCtCert.readU64LE(bin, at: 40) as usize
        let shentsize = (PostRaCtCert.readU32LE(bin, at: 58) & 0xFFFF) as usize
        let shnum = (PostRaCtCert.readU32LE(bin, at: 60) & 0xFFFF) as usize
        if shentsize < 64 || shoff >= bin.count { return false }
        let lim: usize = shnum <= 1024 ? shnum : 1024
        for i in 0..lim {
            let cur: usize = shoff +% (i *% shentsize)
            if cur >= bin.count { break }
            if PostRaCtCert.checkElf64Section(bin, cur: cur, &outSpan) { return true }
        }
        false
    }
    /// Returns `true` iff `bin` is an x86_64 Mach-O (`cputype == 0x0100_0007`) or x86_64 ELF64 (`e_machine == 62`).
    pub static fun isX64Binary(_ bin: Span<u8>) -> bool spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 } {
        if bin.count >= 20 && PostRaCtCert.readU32LE(bin, at: 0) == 0xFEED_FACF { return PostRaCtCert.readU32LE(bin, at: 4) == 0x0100_0007 }
        bin.count >= 20 && PostRaCtCert.readU32LE(bin, at: 0) == 0x464C_457F && (PostRaCtCert.readU32LE(bin, at: 18) & 0xFFFF) == 62
    }
    private static fun flushArm64Fn(_ fnBuf: Span<u32>, fnCount: usize, fnSecOff: usize, secLen: usize, secretGprMask: u32, secretVecMask: u32, requireBarrier: bool, requireDit: bool, stats: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion; requires fnBuf.count >= 16_384 && stats.count >= 6 } {
        fnCount > 16_384 ? PostRaCtInsn.maskCfgTooLarge() : PostRaCtCert.certifyOneArm64Fn(fnBuf, fnStart: 0, fnLen: fnCount, fnSecOff: fnSecOff, secLen: secLen, secretGprMask: secretGprMask, secretVecMask: secretVecMask, requireBarrier: requireBarrier, requireDit: requireDit, forbidCalls: false, &stats)
    }

    private static fun certifyArm64BinSlice(
        _ bin: Span<u8>, foff: usize, byteSize: usize, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && stats.count >= 6 } {
        let lim: usize = (byteSize >> 2) <= 262_144 ? (byteSize >> 2) : 262_144
        for k in 0..6 { stats[k] = 0 }
        stats[0] = lim as u32
        var mask: u32 = 0
        var fnBuf = Span<u32>(stack: 16_384)
        var fnCount: usize = 0
        for idx in 0..lim {
            let at: usize = foff +% (idx *% 4)
            let w: u32 = at + 4 <= bin.count ? PostRaCtCert.readU32LE(bin, at: at) : 0xD503_201F
            if fnCount < 16_384 { fnBuf[fnCount] = w }
            fnCount +%= 1
            if PostRaCtInsn.isReturnInsn(w) || idx +% 1 == lim {
                mask |= PostRaCtCert.flushArm64Fn(fnBuf, fnCount: fnCount, fnSecOff: (idx +% 1) -% fnCount, secLen: lim, secretGprMask: secretGprMask, secretVecMask: secretVecMask, requireBarrier: requireBarrier, requireDit: requireDit, &stats)
                fnCount = 0
            }
        }
        if requireBarrier && stats[4] == 0 { mask |= PostRaCtCert.maskMissingBarrier() }
        if requireDit && stats[5] == 0 { mask |= PostRaCtCert.maskMissingDit() }
        mask
    }

    private static fun certifyBinSlice(
        _ bin: Span<u8>, foff: usize, byteSize: usize, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && stats.count >= 6 } {
        if PostRaCtCert.isX64Binary(bin) {
            if foff > bin.count || byteSize > bin.count - foff { return 0x8000_0000 }
            let xLim: usize = byteSize <= 65_536 ? byteSize : 65_536
            return PostRaCtInsn.certifyX64Bytes(bin[foff..(foff +% xLim)], byteLen: xLim, requireBarrier: requireBarrier, &stats)
        }
        PostRaCtCert.certifyArm64BinSlice(bin, foff: foff, byteSize: byteSize, secretGprMask: secretGprMask, secretVecMask: secretVecMask, requireBarrier: requireBarrier, requireDit: requireDit, &stats)
    }

    pub static fun certifySymbol(
        _ bin: Span<u8>, _ symName: Span<u8>, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && symName.count <= 1024 && stats.count >= 6 } {
        var sec = Span<usize>(stack: 2)
        PostRaCtCert.extractMachOSymbolRange(bin, symName, &sec)
            ? PostRaCtCert.certifyBinSlice(bin, foff: sec[0], byteSize: sec[1], secretGprMask: secretGprMask, secretVecMask: secretVecMask, requireBarrier: requireBarrier, requireDit: requireDit, &stats)
            : 0x8000_0000
    }

    pub static fun certifyBinary(
        _ bin: Span<u8>, secretGprMask: u32, secretVecMask: u32,
        requireBarrier: bool, requireDit: bool, stats: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires bin.count <= 200_000_000 && stats.count >= 6 } {
        var sec = Span<usize>(stack: 2)
        (PostRaCtCert.extractMachOText(bin, &sec) || PostRaCtCert.extractElf64Text(bin, &sec))
            ? PostRaCtCert.certifyBinSlice(bin, foff: sec[0], byteSize: sec[1], secretGprMask: secretGprMask, secretVecMask: secretVecMask, requireBarrier: requireBarrier, requireDit: requireDit, &stats)
            : 0x8000_0000
    }
}

test "PostRaCtCert v3 closes mid-fn DIT clear and certifies clean PAC+DIT+SB" {
    var stats = Span<u32>(stack: 6)
    var clean = Span<u32>(stack: 8)
    clean[0] = 0xD503_233F
    clean[1] = 0xD503_415F
    clean[2] = 0xCA01_0002
    clean[3] = 0x9A81_0040
    clean[4] = 0xD503_30FF
    clean[5] = 0xD503_405F
    clean[6] = 0xD503_23BF
    clean[7] = 0xD65F_0BFF
    expect(PostRaCtCert.certifyArm64Words(clean, wordCount: 8, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) == 0)

    var ditBypass = Span<u32>(stack: 5)
    ditBypass[0] = 0xD503_415F
    ditBypass[1] = 0xD503_405F
    ditBypass[2] = 0xCA01_0002
    ditBypass[3] = 0xD503_30FF
    ditBypass[4] = 0xD65F_03C0
    expect((PostRaCtCert.certifyArm64Words(ditBypass, wordCount: 5, secretGprMask: 3, secretVecMask: 0, requireBarrier: true, requireDit: true, &stats) & PostRaCtCert.maskDitCleared()) != 0)
}
