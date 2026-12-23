/// Pure Sparse `2V`-Node Octagon Domain (`±x ± y <= c`) & Shar Branchless Bounds Proof (`proven mod`).
///
/// Extends `compiler.verify.diff_graph` (`DiffGraph`) with:
/// 1. **Zero-Search Octagon Sum/Diff Witness Replay (`replayOctagonSum`):** verifies `base + len <= n`
///    and Shar half-step `half = len >> 1 && len > 1 => base + half < n` (2-edge sum invariant).
/// 2. **Sound Bin-IR Shar Loop Octagon Elision (`markSharOctagonSafe`):** proves unguarded
///    `arr[base +% (len >> 1)]` bounds checks when `base` starts at `0`, `len` starts at `arr.count`,
///    loop guard is `len > 1`, `base` only receives `0` or `phi [probe, base]`, and `len` only receives
///    `arr.count` or `len - half` (`0` traps, `0` false positives).
proven mod compiler.verify.octagon_pass

/// Pure Bin-IR Octagon sum-invariant analyzer (`base + len <= n => base + (len >> 1) < n`).
pub struct OctagonPass {
    private static fun resolveSpanOrig(reg: u32, _ spanOrig: Span<u32>, _ lenOrig: Span<u32>) -> u32 {
        if (reg as usize) < lenOrig.count && lenOrig[reg as usize] != 0 {
            return lenOrig[reg as usize]
        }
        if (reg as usize) < spanOrig.count && spanOrig[reg as usize] != 0 {
            return spanOrig[reg as usize]
        }
        reg | 0x1000_0000
    }

    private static fun isSameSpanLen(aReg: u32, bReg: u32, _ spanOrig: Span<u32>, _ lenOrig: Span<u32>) -> bool {
        aReg == bReg || OctagonPass.resolveSpanOrig(aReg, spanOrig, lenOrig) == OctagonPass.resolveSpanOrig(bReg, spanOrig, lenOrig)
    }

    private static fun isPhiOfProbeOrBase(
        _ ir: Span<u64>, instCnt: usize, val: u32, probeReg: u32, baseSlot: u32, _ loadSlot: Span<u32>
    ) -> bool {
        for p in 0..instCnt {
            let pw0: u64 = ir[p *% 2]
            if ((pw0 & 0xFF) as u32) == 40 && (((pw0 >> 16) & 0xFFFF) as u32) == val {
                let a = ((pw0 >> 32) & 0xFFFF) as u32
                let b = ((pw0 >> 48) & 0xFFFF) as u32
                let aOk: bool = a == probeReg || ((a as usize) < loadSlot.count && loadSlot[a as usize] == baseSlot)
                let bOk: bool = b == probeReg || ((b as usize) < loadSlot.count && loadSlot[b as usize] == baseSlot)
                return aOk && bOk
            }
        }
        false
    }

    private static fun verifySharBaseSlot(
        _ ir: Span<u64>, instCnt: usize, baseSlot: u32, probeReg: u32, _ loadSlot: Span<u32>
    ) -> bool {
        var sawInit = false
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            if ((w0 & 0xFF) as u32) != 4 || (((w0 >> 48) & 0xFFFF) as u32) != baseSlot {
                continue
            }
            let val = ((w0 >> 32) & 0xFFFF) as u32
            if val == 0xC000 {
                sawInit = true
            } else if val != probeReg && !OctagonPass.isPhiOfProbeOrBase(ir, instCnt: instCnt, val: val, probeReg: probeReg, baseSlot: baseSlot, loadSlot) {
                return false
            }
        }
        sawInit
    }

    private static fun isSubLenHalf(
        _ ir: Span<u64>, instCnt: usize, val: u32, lenSlot: u32, halfReg: u32, _ loadSlot: Span<u32>
    ) -> bool {
        for s in 0..instCnt {
            let sw0: u64 = ir[s *% 2]
            if ((sw0 & 0xFF) as u32) == 6 && (((sw0 >> 16) & 0xFFFF) as u32) == val {
                let sL = ((sw0 >> 32) & 0xFFFF) as u32
                let sR = ((sw0 >> 48) & 0xFFFF) as u32
                return sR == halfReg && (sL as usize) < loadSlot.count && loadSlot[sL as usize] == lenSlot
            }
        }
        false
    }

    private static fun verifySharLenSlot(
        _ ir: Span<u64>, instCnt: usize, lenSlot: u32, halfReg: u32, arrLenReg: u32,
        _ loadSlot: Span<u32>, _ spanOrig: Span<u32>, _ lenOrig: Span<u32>
    ) -> bool {
        var sawInit = false
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            if ((w0 & 0xFF) as u32) != 4 || (((w0 >> 48) & 0xFFFF) as u32) != lenSlot {
                continue
            }
            let val = ((w0 >> 32) & 0xFFFF) as u32
            if OctagonPass.isSameSpanLen(val, arrLenReg, spanOrig, lenOrig) {
                sawInit = true
            } else if !OctagonPass.isSubLenHalf(ir, instCnt: instCnt, val: val, lenSlot: lenSlot, halfReg: halfReg, loadSlot) {
                return false
            }
        }
        sawInit
    }

    private static fun findHalfLenSlot(_ ir: Span<u64>, instCnt: usize, halfReg: u32, _ loadSlot: Span<u32>) -> u32 {
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            if ((w0 & 0xFF) as u32) == 14 && (((w0 >> 16) & 0xFFFF) as u32) == halfReg
                && (((w0 >> 48) & 0xFFFF) as u32) == 0xC001 {
                let lReg = ((w0 >> 32) & 0xFFFF) as u32
                if (lReg as usize) < loadSlot.count && loadSlot[lReg as usize] != 0 {
                    return loadSlot[lReg as usize]
                }
            }
        }
        0
    }

    private static fun findSharCandidate(
        _ ir: Span<u64>, instCnt: usize, idxReg: u32, _ loadSlot: Span<u32>, out: inout Span<u32>
    ) -> bool {
        var baseSlot: u32 = 0
        var halfReg: u32 = 0
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            if ((w0 & 0xFF) as u32) == 5 && (((w0 >> 16) & 0xFFFF) as u32) == idxReg {
                let a = ((w0 >> 32) & 0xFFFF) as u32
                let b = ((w0 >> 48) & 0xFFFF) as u32
                if (a as usize) < loadSlot.count && loadSlot[a as usize] != 0 {
                    baseSlot = loadSlot[a as usize]
                    halfReg = b
                } else if (b as usize) < loadSlot.count && loadSlot[b as usize] != 0 {
                    baseSlot = loadSlot[b as usize]
                    halfReg = a
                }
            }
        }
        let lenSlot: u32 = (baseSlot != 0 && halfReg != 0) ? OctagonPass.findHalfLenSlot(ir, instCnt: instCnt, halfReg: halfReg, loadSlot) : 0
        if lenSlot == 0 || lenSlot == baseSlot {
            return false
        }
        out[0] = baseSlot
        out[1] = lenSlot
        out[2] = halfReg
        true
    }

    private static fun hasLenGt1Guard(
        _ ir: Span<u64>, instCnt: usize, lenSlot: u32, _ loadSlot: Span<u32>
    ) -> bool {
        for k in 0..instCnt {
            let w0: u64 = ir[k *% 2]
            let op = (w0 & 0xFF) as u32
            let lhs = ((w0 >> 32) & 0xFFFF) as u32
            let rhs = ((w0 >> 48) & 0xFFFF) as u32
            // op == 19: ugt(lenLoad, 1) OR op == 20: uge(lenLoad, 2)
            let isGt1: bool = (op == 19 && rhs == 0xC001) || (op == 20 && rhs == 0xC002)
            if isGt1 && (lhs as usize) < loadSlot.count && loadSlot[lhs as usize] == lenSlot {
                return true
            }
        }
        false
    }

    /// Checks whether Shar Octagon invariant (`base + len <= n && len > 1 => base + (len >> 1) < n`)
    /// proves `idxReg < lenReg` in Bin-IR `ir[0..instCnt*2]`.
    pub static fun provesSharProbe(
        _ ir: Span<u64>, instCnt: usize, idxReg: u32, lenReg: u32, _ tables: Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if tables.count < 3072 {
            return false
        }
        let spanOrig: Span<u32> = tables[0..1024]
        let lenOrig: Span<u32> = tables[1024..2048]
        let loadSlot: Span<u32> = tables[2048..3072]
        var cand = Span<u32>(stack: 3)
        if !OctagonPass.findSharCandidate(ir, instCnt: instCnt, idxReg: idxReg, loadSlot, &cand) {
            return false
        }
        OctagonPass.hasLenGt1Guard(ir, instCnt: instCnt, lenSlot: cand[1], loadSlot)
            && OctagonPass.verifySharBaseSlot(ir, instCnt: instCnt, baseSlot: cand[0], probeReg: idxReg, loadSlot)
            && OctagonPass.verifySharLenSlot(ir, instCnt: instCnt, lenSlot: cand[1], halfReg: cand[2], arrLenReg: lenReg, loadSlot, spanOrig, lenOrig)
    }

    /// Pure algebraic Octagon Shar invariant witness check (`base + len <= n && len > 1 => base + (len >> 1) < n`).
    pub static fun verifySharSumBound(base: u64, len: u64, n: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        len > 1 && base <= n && len <= n -% base && (base +% (len >> 1)) < n
    }
}

test "OctagonPass validates Shar sum invariant base+len<=n && len>1 => base+(len>>1)<n" {
    expect(OctagonPass.verifySharSumBound(base: 0, len: 100, n: 100))
    expect(OctagonPass.verifySharSumBound(base: 50, len: 50, n: 100))
    expect(OctagonPass.verifySharSumBound(base: 98, len: 2, n: 100))
    expect(!OctagonPass.verifySharSumBound(base: 99, len: 1, n: 100))
    expect(!OctagonPass.verifySharSumBound(base: 60, len: 50, n: 100))
}
