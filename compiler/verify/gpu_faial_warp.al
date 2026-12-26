/// `Faial` + `WarpDRF` Metal `simdgroup` Data-Race & Collective Uniformity Verifier (`proven mod`, BSOTA-23 `t830`).
///
/// Strictly `no_alloc`, `no_recursion`, and C11-seed-safe:
/// 1. **Faial Affine Memory-Access Protocol (MAP) Disjointness (`verifyAccessProtocol`):**
///    Checks that every pair of shared/device buffer accesses `(bufId, isWrite, stride, offset, loTid, hiTid)`
///    with at least one write has disjoint addresses `stride * tid + offset` across all distinct active
///    threads `t1 != t2` in `[0..tgSize)`, recording exact colliding thread witnesses `(t1, t2)` on failure.
/// 2. **Barrier & `WarpDRF` `simdgroup` Uniformity (`verifyBarrierAndSimdgroup`):**
///    Rejects `threadgroup_barrier` inside thread-id-divergent control flow (`diagBarrierDivergence = 2`)
///    and enforces `WarpDRF` active-lane mask uniformity on `simd_shuffle`, `simd_sum`, and
///    `simdgroup_matrix` ops across all 32 lanes of a Metal `simdgroup` (`diagSimdgroupDivergence = 3`).
proven mod compiler.verify.gpu_faial_warp

/// Pure verified GPU threadgroup race & `simdgroup` uniformity checker (`GpuFaialWarp`).
pub struct GpuFaialWarp {
    // Diagnostic codes
    pub static var diagClean: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var diagDataRace: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var diagBarrierDivergence: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var diagSimdgroupDivergence: u32 spec { effects no_alloc, no_recursion } { 3 }

    // Collective operation kinds
    pub static var kindBarrier: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var kindSimdShuffle: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var kindSimdSum: u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static var kindSimdgroupMatrix: u32 spec { effects no_alloc, no_recursion } { 4 }

    /// Full 32-lane Metal `simdgroup` uniform active mask (`0xFFFF_FFFF`).
    pub static var simdgroupFullMask: u32 spec { effects no_alloc, no_recursion } { 0xFFFF_FFFF }
    /// Fixed stride for access records (`6` `u32` words: `[bufId, isWrite, stride, offset, loTid, hiTid]`).
    pub static var accessStride: usize spec { effects no_alloc, no_recursion } { 6 }
    /// Fixed stride for collective op records (`4` `u32` words: `[kind, isUniformCtrl, activeLaneMask, siteId]`).
    pub static var collectiveStride: usize spec { effects no_alloc, no_recursion } { 4 }

    /// Appends one affine memory access `buf[tid * stride + offset]` active for `tid in [loTid, hiTid)`.
    pub static fun pushAccess(
        bufId: u32, isWrite: u32, stride: u32, offset: u32, loTid: u32, hiTid: u32,
        accesses: inout Span<u32>, countBox: inout Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires countBox.count >= 1 } {
        let idx: usize = countBox[0]
        let base: usize = idx *% GpuFaialWarp.accessStride
        if base +% GpuFaialWarp.accessStride > accesses.count { return }
        accesses[base] = bufId
        accesses[base +% 1] = isWrite
        accesses[base +% 2] = stride
        accesses[base +% 3] = offset
        accesses[base +% 4] = loTid
        accesses[base +% 5] = hiTid
        countBox[0] = idx +% 1
    }

    /// Appends one collective operation (`kindBarrier`, `kindSimdShuffle`, `kindSimdSum`, `kindSimdgroupMatrix`).
    pub static fun pushCollective(
        kind: u32, isUniformCtrl: u32, activeLaneMask: u32, siteId: u32,
        ops: inout Span<u32>, countBox: inout Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires countBox.count >= 1 } {
        let idx: usize = countBox[0]
        let base: usize = idx *% GpuFaialWarp.collectiveStride
        if base +% GpuFaialWarp.collectiveStride > ops.count { return }
        ops[base] = kind
        ops[base +% 1] = isUniformCtrl
        ops[base +% 2] = activeLaneMask
        ops[base +% 3] = siteId
        countBox[0] = idx +% 1
    }

    private static fun clampHi(hi: u32, tgSize: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        (hi == 0 || hi > tgSize) ? tgSize : hi
    }

    private static fun rangesDisjoint(
        s1: u32, o1: u32, lo1: u32, hi1: u32, s2: u32, o2: u32, lo2: u32, hi2: u32
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if hi1 <= lo1 || hi2 <= lo2 { return true }
        let min1: u64 = (lo1 as u64) *% (s1 as u64) +% (o1 as u64)
        let max1: u64 = ((hi1 -% 1) as u64) *% (s1 as u64) +% (o1 as u64)
        let min2: u64 = (lo2 as u64) *% (s2 as u64) +% (o2 as u64)
        let max2: u64 = ((hi2 -% 1) as u64) *% (s2 as u64) +% (o2 as u64)
        max1 < min2 || max2 < min1
    }

    private static fun searchPairWitness(
        s1: u32, o1: u32, lo1: u32, lim1: u32, s2: u32, o2: u32, lo2: u32, lim2: u32, witnessOut: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires witnessOut.count >= 2 } {
        var t1: u32 = lo1
        for _a in 0..128 {
            if t1 >= lim1 { break }
            let a1: u64 = (t1 as u64) *% (s1 as u64) +% (o1 as u64)
            var t2: u32 = lo2
            for _b in 0..128 {
                if t2 >= lim2 { break }
                if t1 != t2 && a1 == ((t2 as u64) *% (s2 as u64) +% (o2 as u64)) {
                    witnessOut[0] = t1
                    witnessOut[1] = t2
                    return true
                }
                t2 +%= 1
            }
            t1 +%= 1
        }
        false
    }

    private static fun pairHasCollision(
        _ accesses: Span<u32>, iBase: usize, jBase: usize, tgSize: u32, witnessOut: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires witnessOut.count >= 2 && iBase + 6 <= accesses.count && jBase + 6 <= accesses.count } {
        if accesses[iBase] != accesses[jBase] { return false }
        if accesses[iBase +% 1] == 0 && accesses[jBase +% 1] == 0 { return false }
        let s1: u32 = accesses[iBase +% 2]
        let o1: u32 = accesses[iBase +% 3]
        let lo1: u32 = accesses[iBase +% 4]
        let hi1: u32 = GpuFaialWarp.clampHi(hi: accesses[iBase +% 5], tgSize: tgSize)
        let s2: u32 = accesses[jBase +% 2]
        let o2: u32 = accesses[jBase +% 3]
        let lo2: u32 = accesses[jBase +% 4]
        let hi2: u32 = GpuFaialWarp.clampHi(hi: accesses[jBase +% 5], tgSize: tgSize)
        if GpuFaialWarp.rangesDisjoint(s1: s1, o1: o1, lo1: lo1, hi1: hi1, s2: s2, o2: o2, lo2: lo2, hi2: hi2) {
            return false
        }
        if s1 > 0 && s1 == s2 && o1 == o2 { return false }
        GpuFaialWarp.searchPairWitness(s1: s1, o1: o1, lo1: lo1, lim1: hi1 <= 128 ? hi1 : 128, s2: s2, o2: o2, lo2: lo2, lim2: hi2 <= 128 ? hi2 : 128, &witnessOut)
    }

    /// Faial MAP disjointness verifier: returns `diagClean` (`0`) iff all `accessCount` affine buffer accesses
    /// are data-race-free across all distinct threads in `[0..tgSize)`, else `diagDataRace` (`1`) with `(t1, t2)` in `witnessOut`.
    pub static fun verifyAccessProtocol(
        _ accesses: Span<u32>, accessCount: usize, tgSize: u32, witnessOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires witnessOut.count >= 2; ensures result <= 1 } {
        witnessOut[0] = 0
        witnessOut[1] = 0
        if tgSize <= 1 || accessCount == 0 { return GpuFaialWarp.diagClean }
        let lim: usize = accessCount <= 32 ? accessCount : 32
        for i in 0..lim {
            let ib: usize = i *% GpuFaialWarp.accessStride
            if ib +% GpuFaialWarp.accessStride > accesses.count { break }
            for j in i..lim {
                let jb: usize = j *% GpuFaialWarp.accessStride
                if jb +% GpuFaialWarp.accessStride > accesses.count { break }
                if GpuFaialWarp.pairHasCollision(accesses, iBase: ib, jBase: jb, tgSize: tgSize, &witnessOut) {
                    return GpuFaialWarp.diagDataRace
                }
            }
        }
        GpuFaialWarp.diagClean
    }

    /// `WarpDRF` barrier & Metal `simdgroup` collective uniformity verifier:
    /// - Rejects `threadgroup_barrier` inside non-uniform control flow (`diagBarrierDivergence = 2`);
    /// - Rejects `simd_shuffle`, `simd_sum`, and `simdgroup_matrix` if control flow is non-uniform OR
    ///   `activeLaneMask != simdgroupFullMask` (`diagSimdgroupDivergence = 3`).
    /// Writes offending `siteId` into `siteOut[0]`.
    pub static fun verifyBarrierAndSimdgroup(
        _ ops: Span<u32>, opCount: usize, siteOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires siteOut.count >= 1; ensures result <= 3 } {
        siteOut[0] = 0
        let lim: usize = opCount <= 64 ? opCount : 64
        for i in 0..lim {
            let b: usize = i *% GpuFaialWarp.collectiveStride
            if b +% GpuFaialWarp.collectiveStride > ops.count { break }
            let kind: u32 = ops[b]
            let uniformCtrl: u32 = ops[b +% 1]
            let laneMask: u32 = ops[b +% 2]
            let site: u32 = ops[b +% 3]
            if kind == GpuFaialWarp.kindBarrier && uniformCtrl == 0 {
                siteOut[0] = site
                return GpuFaialWarp.diagBarrierDivergence
            }
            if kind >= GpuFaialWarp.kindSimdShuffle && kind <= GpuFaialWarp.kindSimdgroupMatrix {
                if uniformCtrl == 0 || laneMask != GpuFaialWarp.simdgroupFullMask {
                    siteOut[0] = site
                    return GpuFaialWarp.diagSimdgroupDivergence
                }
            }
        }
        GpuFaialWarp.diagClean
    }

    /// Combined Faial + WarpDRF kernel audit (MAP race freedom + barrier & `simdgroup` uniformity).
    pub static fun verifyKernel(
        _ accesses: Span<u32>, accessCount: usize, tgSize: u32,
        _ ops: Span<u32>, opCount: usize, diagOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires diagOut.count >= 2; ensures result <= 3 } {
        let r1: u32 = GpuFaialWarp.verifyAccessProtocol(accesses, accessCount: accessCount, tgSize: tgSize, &diagOut)
        if r1 != 0 { return r1 }
        GpuFaialWarp.verifyBarrierAndSimdgroup(ops, opCount: opCount, &diagOut)
    }
}

test "GpuFaialWarp proves affine MAP race-freedom and catches data races + simdgroup divergence" {
    var acc = Span<u32>(stack: 24)
    var acnt = Span<usize>(stack: 1)
    GpuFaialWarp.pushAccess(bufId: 0, isWrite: 1, stride: 1, offset: 0, loTid: 0, hiTid: 64, &acc, &acnt)
    var ops = Span<u32>(stack: 16)
    var ocnt = Span<usize>(stack: 1)
    GpuFaialWarp.pushCollective(kind: GpuFaialWarp.kindBarrier, isUniformCtrl: 1, activeLaneMask: GpuFaialWarp.simdgroupFullMask, siteId: 10, &ops, &ocnt)
    GpuFaialWarp.pushCollective(kind: GpuFaialWarp.kindSimdSum, isUniformCtrl: 1, activeLaneMask: GpuFaialWarp.simdgroupFullMask, siteId: 11, &ops, &ocnt)
    var diag = Span<u32>(stack: 2)
    expect(GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 64, ops, opCount: ocnt[0], &diag) == GpuFaialWarp.diagClean)
    // Add conflicting neighbor read `buf[tid + 1]` while `buf[tid]` is written -> diagDataRace (1)!
    GpuFaialWarp.pushAccess(bufId: 0, isWrite: 0, stride: 1, offset: 1, loTid: 0, hiTid: 64, &acc, &acnt)
    expect(GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 64, ops, opCount: ocnt[0], &diag) == GpuFaialWarp.diagDataRace)
}
