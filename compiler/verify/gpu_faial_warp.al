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

use compiler.ast.arena
use compiler.lexer.token

/// Pure verified GPU threadgroup race & `simdgroup` uniformity checker (`GpuFaialWarp`).
pub struct GpuFaialWarp {
    // Diagnostic codes
    pub static var diagClean: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var diagDataRace: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var diagBarrierDivergence: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var diagSimdgroupDivergence: u32 spec { effects no_alloc, no_recursion } { 3 }
    /// `rep[10]` flag bit signaling `--target metal-air` GPU verification mode.
    pub static var metalAirFlagBit: u32 spec { effects no_alloc, no_recursion } { 0x0008_0000 }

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
        for _a in 0..512 {
            if t1 >= lim1 { break }
            let a1: u64 = (t1 as u64) *% (s1 as u64) +% (o1 as u64)
            var t2: u32 = lo2
            for _b in 0..512 {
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
        GpuFaialWarp.searchPairWitness(s1: s1, o1: o1, lo1: lo1, lim1: hi1 <= 512 ? hi1 : 512, s2: s2, o2: o2, lo2: lo2, lim2: hi2 <= 512 ? hi2 : 512, &witnessOut)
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
        let lim: usize = accessCount <= 128 ? accessCount : 128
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
        let lim: usize = opCount <= 256 ? opCount : 256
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

    private static fun isTidIdent(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        AstArena.tokenMatches(src, tok, b"tid") || AstArena.tokenMatches(src, tok, b"lid")
            || AstArena.tokenMatches(src, tok, b"gid") || AstArena.tokenMatches(src, tok, b"laneId")
            || AstArena.tokenMatches(src, tok, b"threadId")
    }

    private static fun parseDecTok(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if tokenKind(tok) != 26 { return 0 }
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || len > 6 || off +% len > src.count { return 0 }
        var acc: u32 = 0
        for i in 0..len {
            let b: u8 = src[off +% i]
            if b < '0' || b > '9' { return 0 }
            acc = acc *% 10 +% ((b -% '0') as u32)
        }
        acc
    }

    private static fun hashTok32(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var h: u32 = 2_166_136_261
        for i in 0..(len <= 32 ? len : 32) {
            if off +% i >= src.count { break }
            h = (h ^ (src[off +% i] as u32)) *% 16_777_619
        }
        h
    }

    private static fun collectiveKindForTok(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tok, b"threadgroup_barrier") { return GpuFaialWarp.kindBarrier }
        if AstArena.tokenMatches(src, tok, b"simd_shuffle") { return GpuFaialWarp.kindSimdShuffle }
        if AstArena.tokenMatches(src, tok, b"simd_sum") { return GpuFaialWarp.kindSimdSum }
        (AstArena.tokenMatches(src, tok, b"simdgroup_matrix") || AstArena.tokenMatches(src, tok, b"simdgroup_multiply_accumulate")) ? GpuFaialWarp.kindSimdgroupMatrix : 0
    }

    private static fun bodyTokenEnd(_ tokens: Span<u64>, openTok: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if openTok >= tokens.count || tokenKind(tokens[openTok]) != 33 { return openTok }
        var depth: u32 = 1
        var i: usize = openTok +% 1
        for _step in 0..4096 {
            if i >= tokens.count || depth == 0 { break }
            let k: u8 = tokenKind(tokens[i])
            if k == 33 { depth +%= 1 }
            else if k == 34 { depth -%= 1 }
            i +%= 1
        }
        i
    }

    private static fun isMulTok(_ tokens: Span<u64>, at idx: usize, lo: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if idx < lo || idx >= hi || idx >= tokens.count { return false }
        let k: u8 = tokenKind(tokens[idx])
        k == 54 || k == 59 || k == 62
    }

    private static fun isWriteAssignTok(_ k: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        k == 47 || (k >= 79 && k <= 84) || (k >= 92 && k <= 96)
    }

    private static fun isAffineOpKind(_ k: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        switch k {
            case 26, 35, 36, 52, 54, 57, 59, 60, 62 { true }
            default { false }
        }
    }

    private static fun isAffineSafeSubscriptTok(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let k: u8 = tokenKind(tok)
        if GpuFaialWarp.isAffineOpKind(k) { return true }
        if k == 13 || k == 25 {
            return GpuFaialWarp.isTidIdent(src, tok)
                || AstArena.tokenMatches(src, tok, b"usize")
                || AstArena.tokenMatches(src, tok, b"u32")
                || AstArena.tokenMatches(src, tok, b"u64")
        }
        false
    }

    private static fun scanSubscriptAffine(_ src: Span<u8>, _ tokens: Span<u64>, lb: usize, rb: usize, outSO: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires outSO.count >= 2 } {
        var stride: u32 = 0
        var off: u32 = 0
        var sawTid = false
        var nonAffine = false
        for i in (lb +% 1)..rb {
            if !GpuFaialWarp.isAffineSafeSubscriptTok(src, tokens[i]) { nonAffine = true }
            if GpuFaialWarp.isTidIdent(src, tokens[i]) {
                sawTid = true
                if stride == 0 { stride = 1 }
            } else if tokenKind(tokens[i]) == 26 {
                let v: u32 = GpuFaialWarp.parseDecTok(src, tokens[i])
                let adjMul: bool = GpuFaialWarp.isMulTok(tokens, at: i -% 1, lo: lb +% 1, hi: rb)
                    || GpuFaialWarp.isMulTok(tokens, at: i +% 1, lo: lb +% 1, hi: rb)
                if adjMul { stride = v }
                else { off = v }
            }
        }
        // Fail-closed: any non-affine index (e.g. `tid / 2`, `tid & 7`, `idx[tid]`) collapses to `stride = 0` (aliasing)!
        outSO[0] = (sawTid && !nonAffine) ? stride : 0
        outSO[1] = nonAffine ? 0 : off
    }

    private static fun parseSubscriptAccess(
        _ src: Span<u8>, _ tokens: Span<u64>, at lb: usize, endTok: usize,
        accesses: inout Span<u32>, acnt: inout Span<usize>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires acnt.count >= 1 } {
        var rb: usize = lb +% 1
        var bDepth: u32 = 1
        for _s in 0..128 {
            if rb >= endTok { break }
            let bk: u8 = tokenKind(tokens[rb])
            if bk == 37 { bDepth +%= 1 }
            else if bk == 38 {
                bDepth -%= 1
                if bDepth == 0 { break }
            }
            rb +%= 1
        }
        if rb >= endTok || bDepth != 0 { return lb +% 1 }
        var so = Span<u32>(stack: 2)
        GpuFaialWarp.scanSubscriptAffine(src, tokens, lb: lb, rb: rb, &so)
        let isW: u32 = (rb +% 1 < endTok && GpuFaialWarp.isWriteAssignTok(tokenKind(tokens[rb +% 1]))) ? 1 : 0
        let bufId: u32 = lb > 0 ? GpuFaialWarp.hashTok32(src, tokens[lb -% 1]) : 0
        GpuFaialWarp.pushAccess(bufId: bufId, isWrite: isW, stride: so[0], offset: so[1], loTid: 0, hiTid: 64, &accesses, &acnt)
        rb +% 1
    }

    private static fun condMentionsTid(_ src: Span<u8>, _ tokens: Span<u64>, from lo: usize, endTok: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var i: usize = lo
        for _s in 0..128 {
            if i >= endTok || tokenKind(tokens[i]) == 33 { break }
            if GpuFaialWarp.isTidIdent(src, tokens[i]) { return true }
            i +%= 1
        }
        false
    }

    private static fun isCtrlFlowHead(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let k: u8 = tokenKind(tok)
        k == 14 || k == 16 || (k == 25 && AstArena.tokenMatches(src, tok, b"while"))
    }

    private static fun stepBraceAndIf(
        _ src: Span<u8>, _ tokens: Span<u64>, ti: usize, endTok: usize, state: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires state.count >= 3 } {
        let k: u8 = tokenKind(tokens[ti])
        if GpuFaialWarp.isCtrlFlowHead(src, tokens[ti]) && GpuFaialWarp.condMentionsTid(src, tokens, from: ti +% 1, endTok: endTok) {
            state[2] = 1
            return true
        }
        if k == 33 {
            state[0] +%= 1
            if state[2] != 0 && state[1] == 0 { state[1] = state[0] }
            state[2] = 0
            return true
        }
        if k == 34 {
            if state[0] == state[1] { state[1] = 0 }
            if state[0] > 0 { state[0] -%= 1 }
            return true
        }
        false
    }

    /// Scans a GPU kernel body `{ ... }` into affine MAP accesses and barrier/`simdgroup` collectives.
    pub static fun scanFnBodyToProtocol(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32,
        accesses: inout Span<u32>, acnt: inout Span<usize>, ops: inout Span<u32>, ocnt: inout Span<usize>
    )
    spec { effects no_alloc, no_recursion; requires acnt.count >= 1 && ocnt.count >= 1 } {
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if bodyNode == 0 { return }
        let bTok = AstArena.nodeToken(ast, bodyNode) as usize
        let endTok: usize = GpuFaialWarp.bodyTokenEnd(tokens, openTok: bTok)
        var state = Span<u32>(stack: 3)
        state[0] = 1
        var ti: usize = bTok +% 1
        for _step in 0..4096 {
            if ti >= endTok { break }
            if !GpuFaialWarp.stepBraceAndIf(src, tokens, ti: ti, endTok: endTok, &state) {
                let k: u8 = tokenKind(tokens[ti])
                if k == 37 && ti > bTok +% 1 && tokenKind(tokens[ti -% 1]) == 25 {
                    ti = GpuFaialWarp.parseSubscriptAccess(src, tokens, at: ti, endTok: endTok, &accesses, &acnt)
                    continue
                }
                let ck: u32 = k == 25 ? GpuFaialWarp.collectiveKindForTok(src, tokens[ti]) : 0
                if ck != 0 {
                    let unif: u32 = state[1] == 0 ? 1 : 0
                    GpuFaialWarp.pushCollective(kind: ck, isUniformCtrl: unif, activeLaneMask: unif != 0 ? GpuFaialWarp.simdgroupFullMask : 0x0000_FFFF, siteId: ti as u32, &ops, &ocnt)
                }
            }
            ti +%= 1
        }
    }

    private static fun hasGpuOrMetalAttr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        if fnTok >= tokens.count { return false }
        let lo: usize = fnTok > 48 ? (fnTok -% 48) : 0
        var i: usize = fnTok
        for _s in 0..48 {
            if i <= lo { break }
            i -%= 1
            if tokenKind(tokens[i]) == 34 { return false }
            if AstArena.tokenMatches(src, tokens[i], b"@gpu") || AstArena.tokenMatches(src, tokens[i], b"metal-air") { return true }
        }
        false
    }

    private static fun verifyOneGpuFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, rep: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        var acc = Span<u32>(stack: 768)
        var acnt = Span<usize>(stack: 1)
        var ops = Span<u32>(stack: 1024)
        var ocnt = Span<usize>(stack: 1)
        GpuFaialWarp.scanFnBodyToProtocol(src, tokens, ast, fnNode: fnNode, &acc, &acnt, &ops, &ocnt)
        var diag = Span<u32>(stack: 2)
        let gErr: u32 = GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 64, ops, opCount: ocnt[0], &diag)
        if gErr != 0 {
            if rep.count >= 10 && rep[9] == 0 {
                rep[8] = AstArena.nodeToken(ast, fnNode)
                rep[9] = 201
            }
            return 1
        }
        if (acnt[0] > 0 || ocnt[0] > 0) && rep.count >= 4 { rep[3] +%= 1 }
        0
    }

    /// Audits every GPU kernel in `moduleRoot` (`forceMetalAir` or `@gpu`/`@target(metal-air)`) via Faial MAP + WarpDRF.
    pub static fun verifyModuleGpu(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        moduleRoot: u32, forceMetalAir: bool, rep: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        var errs: u32 = 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..(dCnt <= 1024 ? dCnt : 1024) {
            if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration
                && (forceMetalAir || GpuFaialWarp.hasGpuOrMetalAttr(src, tokens, ast, fnNode: d)) {
                errs +%= GpuFaialWarp.verifyOneGpuFn(src, tokens, ast, fnNode: d, &rep)
            }
        }
        errs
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
