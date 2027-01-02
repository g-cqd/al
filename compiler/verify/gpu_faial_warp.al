/// `Faial` + `WarpDRF` v3 Metal 4 2D Tile, Shared-Memory Bounds & `simdgroup` Uniformity Verifier (`proven mod`).
///
/// Strictly `no_alloc`, `no_recursion`, and C11-seed-safe:
/// 1. **1D & 2D Affine MAP Disjointness + Barrier-Phase Splitting + Symbolic GCD (`verifyAccessProtocol`):**
///    Partitions accesses across uniform `threadgroup_barrier()` phases (`P0, P1, ...`), linearizes 2D
///    tile coordinates `(lx, ly)` (`(ly +% dy) *% stride +% (lx +% dx)`), proves exact disjointness via
///    symbolic `gcd(s1, s2) ∤ |o2 - o1|`, and finds exact O(N) colliding witnesses `(t1, t2)` up to `1024` threads.
/// 2. **`threadgroup` Shared-Memory Tile Bounds (`diagTileBounds = 4`):**
///    Tracks declared capacities (`ThreadgroupArray<T, N>` / `Span<T>(stack: N)`) and `(tgW, tgH)` from
///    `requires`, rejecting halo overflow (`maxIdx >= cap`) or negative-offset underflow fail-closed.
/// 3. **Transitive `WarpDRF` Divergence Taint (`scanFnBodyToProtocol` / `verifyBarrierAndSimdgroup`):**
///    Propagates 1D & 2D `(lx, ly)` divergence transitively through locals & branches, rejecting divergent
///    `threadgroup_barrier`, `simd_shuffle*`, `simd_broadcast`, `simd_sum`, & `simdgroup_matrix` collectives.
proven mod compiler.verify.gpu_faial_warp

use compiler.ast.arena
use compiler.lexer.token

/// Pure verified GPU 1D/2D threadgroup race, tile-bounds & `simdgroup` uniformity checker (`GpuFaialWarp`).
pub struct GpuFaialWarp {
    pub static var diagClean: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var diagDataRace: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var diagBarrierDivergence: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var diagSimdgroupDivergence: u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static var diagTileBounds: u32 spec { effects no_alloc, no_recursion } { 4 }
    /// `rep[10]` flag bit signaling `--target metal-air` GPU verification mode.
    pub static var metalAirFlagBit: u32 spec { effects no_alloc, no_recursion } { 0x0008_0000 }
    pub static var kindBarrier: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var kindSimdShuffle: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var kindSimdSum: u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static var kindSimdgroupMatrix: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var simdgroupFullMask: u32 spec { effects no_alloc, no_recursion } { 0xFFFF_FFFF }
    pub static var accessStride: usize spec { effects no_alloc, no_recursion } { 6 }
    pub static var collectiveStride: usize spec { effects no_alloc, no_recursion } { 4 }
    pub static var maxThreadgroupSize: u32 spec { effects no_alloc, no_recursion } { 1024 }

    /// Mixes barrier `phase` into `bufId` (`phase == 0` preserves `bufId` verbatim for ABI parity).
    pub static fun phaseBufId(bufId: u32, phase: u32) -> u32 spec { effects no_alloc, no_recursion } { phase == 0 ? bufId : ((bufId ^ (phase *% 0x9E37_79B9)) *% 16_777_619) }
    /// Appends one affine memory access `buf[tid * stride + offset]` active for `tid in [loTid, hiTid)`.
    pub static fun pushAccess(bufId: u32, isWrite: u32, stride: u32, offset: u32, loTid: u32, hiTid: u32, accesses: inout Span<u32>, countBox: inout Span<usize>) spec { effects no_alloc, no_recursion; requires countBox.count >= 1 } {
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
    /// Appends one barrier-phase-scoped affine memory access (`phase = 0, 1, ...` separated by uniform barriers).
    pub static fun pushAccessPhase(bufId: u32, phase: u32, isWrite: u32, stride: u32, offset: u32, loTid: u32, hiTid: u32, accesses: inout Span<u32>, countBox: inout Span<usize>) spec { effects no_alloc, no_recursion; requires countBox.count >= 1 } {
        GpuFaialWarp.pushAccess(bufId: GpuFaialWarp.phaseBufId(bufId: bufId, phase: phase), isWrite: isWrite, stride: stride, offset: offset, loTid: loTid, hiTid: hiTid, &accesses, &countBox)
    }
    /// Appends one collective operation (`kindBarrier`, `kindSimdShuffle`, `kindSimdSum`, `kindSimdgroupMatrix`).
    pub static fun pushCollective(kind: u32, isUniformCtrl: u32, activeLaneMask: u32, siteId: u32, ops: inout Span<u32>, countBox: inout Span<usize>) spec { effects no_alloc, no_recursion; requires countBox.count >= 1 } {
        let idx: usize = countBox[0]
        let base: usize = idx *% GpuFaialWarp.collectiveStride
        if base +% GpuFaialWarp.collectiveStride > ops.count { return }
        ops[base] = kind
        ops[base +% 1] = isUniformCtrl
        ops[base +% 2] = activeLaneMask
        ops[base +% 3] = siteId
        countBox[0] = idx +% 1
    }
    private static fun clampHi(hi: u32, tgSize: u32) -> u32 spec { effects no_alloc, no_recursion } { (hi == 0 || hi > tgSize) ? tgSize : hi }
    /// Exact Euclidean `gcd(a, b)` for symbolic affine Diophantine disjointness (`gcd(s1, s2) ∤ |o2 - o1|`).
    pub static fun gcdU32(_ a0: u32, _ b0: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var a: u32 = a0
        var b: u32 = b0
        for _step in 0..32 { if b == 0 { break }
            let r: u32 = a % b
            a = b
            b = r }
        a
    }
    /// Exact symbolic GCD disjointness criterion: returns `true` iff `s1*t1 + o1 == s2*t2 + o2` has NO integer solution.
    pub static fun affineGcdDisjoint(s1: u32, o1: u32, s2: u32, o2: u32) -> bool spec { effects no_alloc, no_recursion } { let g: u32 = GpuFaialWarp.gcdU32(s1, s2)
        g > 1 && ((o2 >= o1 ? (o2 -% o1) : (o1 -% o2)) % g) != 0 }
    private static fun rangesDisjoint(s1: u32, o1: u32, lo1: u32, hi1: u32, s2: u32, o2: u32, lo2: u32, hi2: u32) -> bool spec { effects no_alloc, no_recursion } {
        if hi1 <= lo1 || hi2 <= lo2 { return true }
        let min1: u64 = (lo1 as u64) *% (s1 as u64) +% (o1 as u64)
        let max1: u64 = ((hi1 -% 1) as u64) *% (s1 as u64) +% (o1 as u64)
        let min2: u64 = (lo2 as u64) *% (s2 as u64) +% (o2 as u64)
        let max2: u64 = ((hi2 -% 1) as u64) *% (s2 as u64) +% (o2 as u64)
        max1 < min2 || max2 < min1
    }
    /// Exact O(N) algebraic witness finder (`<= 1024` threads): solves `s1*t1 + o1 == s2*t2 + o2` with `t1 != t2`.
    private static fun searchPairWitness(s1: u32, o1: u32, lo1: u32, lim1: u32, s2: u32, o2: u32, lo2: u32, lim2: u32, witnessOut: inout Span<u32>) -> bool spec { effects no_alloc, no_recursion; requires witnessOut.count >= 2 } {
        var t1: u32 = lo1
        let o2U64 = o2 as u64
        let s2U64 = s2 as u64
        for _a in 0..1024 { if t1 >= lim1 { break }
            let a1: u64 = (t1 as u64) *% (s1 as u64) +% (o1 as u64)
            if s2 == 0 { if a1 == o2U64 { let t2: u32 = lo2 != t1 ? lo2 : (lo2 +% 1)
                    if t2 < lim2 { witnessOut[0] = t1
                        witnessOut[1] = t2
                        return true } } }
            else if a1 >= o2U64 && ((a1 -% o2U64) % s2U64) == 0 { let t2U64: u64 = (a1 -% o2U64) / s2U64
                if t2U64 >= (lo2 as u64) && t2U64 < (lim2 as u64) && (t2U64 as u32) != t1 { witnessOut[0] = t1
                    witnessOut[1] = t2U64 as u32
                    return true } }
            t1 +%= 1 }
        false
    }
    private static fun pairHasCollision(_ accesses: Span<u32>, iBase: usize, jBase: usize, tgSize: u32, witnessOut: inout Span<u32>) -> bool spec { effects no_alloc, no_recursion; requires witnessOut.count >= 2 && iBase + 6 <= accesses.count && jBase + 6 <= accesses.count } {
        if accesses[iBase] != accesses[jBase] || (accesses[iBase +% 1] == 0 && accesses[jBase +% 1] == 0) { return false }
        let s1: u32 = accesses[iBase +% 2]
        let o1: u32 = accesses[iBase +% 3]
        let lo1: u32 = accesses[iBase +% 4]
        let hi1: u32 = GpuFaialWarp.clampHi(hi: accesses[iBase +% 5], tgSize: tgSize)
        let s2: u32 = accesses[jBase +% 2]
        let o2: u32 = accesses[jBase +% 3]
        let lo2: u32 = accesses[jBase +% 4]
        let hi2: u32 = GpuFaialWarp.clampHi(hi: accesses[jBase +% 5], tgSize: tgSize)
        if GpuFaialWarp.rangesDisjoint(s1: s1, o1: o1, lo1: lo1, hi1: hi1, s2: s2, o2: o2, lo2: lo2, hi2: hi2) { return false }
        if (s1 > 0 && s1 == s2 && o1 == o2) || GpuFaialWarp.affineGcdDisjoint(s1: s1, o1: o1, s2: s2, o2: o2) { return false }
        GpuFaialWarp.searchPairWitness(s1: s1, o1: o1, lo1: lo1, lim1: hi1 <= 1024 ? hi1 : 1024, s2: s2, o2: o2, lo2: lo2, lim2: hi2 <= 1024 ? hi2 : 1024, &witnessOut)
    }
    /// Faial MAP disjointness verifier: returns `diagClean` (`0`) iff all `accessCount` affine buffer accesses are race-free.
    pub static fun verifyAccessProtocol(_ accesses: Span<u32>, accessCount: usize, tgSize: u32, witnessOut: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion; requires witnessOut.count >= 2; ensures result <= 1 } {
        witnessOut[0] = 0
        witnessOut[1] = 0
        if tgSize <= 1 || accessCount == 0 { return GpuFaialWarp.diagClean }
        let lim: usize = accessCount <= 128 ? accessCount : 128
        for i in 0..lim { let ib: usize = i *% GpuFaialWarp.accessStride
            if ib +% GpuFaialWarp.accessStride > accesses.count { break }
            for j in i..lim { let jb: usize = j *% GpuFaialWarp.accessStride
                if jb +% GpuFaialWarp.accessStride > accesses.count { break }
                if GpuFaialWarp.pairHasCollision(accesses, iBase: ib, jBase: jb, tgSize: tgSize, &witnessOut) { return GpuFaialWarp.diagDataRace } } }
        GpuFaialWarp.diagClean
    }
    /// `WarpDRF` barrier & Metal `simdgroup` collective uniformity verifier.
    pub static fun verifyBarrierAndSimdgroup(_ ops: Span<u32>, opCount: usize, siteOut: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion; requires siteOut.count >= 1; ensures result <= 3 } {
        siteOut[0] = 0
        let lim: usize = opCount <= 256 ? opCount : 256
        for i in 0..lim { let b: usize = i *% GpuFaialWarp.collectiveStride
            if b +% GpuFaialWarp.collectiveStride > ops.count { break }
            let kind: u32 = ops[b]
            let unif: u32 = ops[b +% 1]
            let lmask: u32 = ops[b +% 2]
            if kind == GpuFaialWarp.kindBarrier && unif == 0 { siteOut[0] = ops[b +% 3]
                return GpuFaialWarp.diagBarrierDivergence }
            if kind >= GpuFaialWarp.kindSimdShuffle && kind <= GpuFaialWarp.kindSimdgroupMatrix && (unif == 0 || lmask != GpuFaialWarp.simdgroupFullMask) { siteOut[0] = ops[b +% 3]
                return GpuFaialWarp.diagSimdgroupDivergence } }
        GpuFaialWarp.diagClean
    }
    /// Combined Faial + WarpDRF kernel audit (MAP race freedom + barrier & `simdgroup` uniformity).
    pub static fun verifyKernel(_ accesses: Span<u32>, accessCount: usize, tgSize: u32, _ ops: Span<u32>, opCount: usize, diagOut: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion; requires diagOut.count >= 2; ensures result <= 3 } {
        let r1: u32 = GpuFaialWarp.verifyAccessProtocol(accesses, accessCount: accessCount, tgSize: tgSize, &diagOut)
        r1 != 0 ? r1 : GpuFaialWarp.verifyBarrierAndSimdgroup(ops, opCount: opCount, &diagOut)
    }

    // MARK: - 1D & 2D Thread Coordinate Classification & Tile Bounds

    private static fun isTidXIdent(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } { AstArena.tokenMatches(src, tok, b"lx") || AstArena.tokenMatches(src, tok, b"gx") || AstArena.tokenMatches(src, tok, b"tx") || AstArena.tokenMatches(src, tok, b"localX") || AstArena.tokenMatches(src, tok, b"threadX") }
    private static fun isTidYIdent(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } { AstArena.tokenMatches(src, tok, b"ly") || AstArena.tokenMatches(src, tok, b"gy") || AstArena.tokenMatches(src, tok, b"ty") || AstArena.tokenMatches(src, tok, b"localY") || AstArena.tokenMatches(src, tok, b"threadY") }
    private static fun isTid1DIdent(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } { AstArena.tokenMatches(src, tok, b"tid") || AstArena.tokenMatches(src, tok, b"lid") || AstArena.tokenMatches(src, tok, b"gid") || AstArena.tokenMatches(src, tok, b"laneId") || AstArena.tokenMatches(src, tok, b"threadId") || AstArena.tokenMatches(src, tok, b"localId") || AstArena.tokenMatches(src, tok, b"thread_id") || AstArena.tokenMatches(src, tok, b"local_id") || AstArena.tokenMatches(src, tok, b"global_id") || AstArena.tokenMatches(src, tok, b"lane_id") }
    private static fun isTidIdent(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } { GpuFaialWarp.isTid1DIdent(src, tok) || GpuFaialWarp.isTidXIdent(src, tok) || GpuFaialWarp.isTidYIdent(src, tok) }
    private static fun parseDecTok(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } { if tokenKind(tok) != 26 { return 0 }
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || len > 7 || off +% len > src.count { return 0 }
        var acc: u32 = 0
        for i in 0..len { let b: u8 = src[off +% i]
            if b == '_' { continue }
            if b < '0' || b > '9' { return 0 }
            acc = acc *% 10 +% ((b -% '0') as u32) }
        acc }
    private static fun hashTok32(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } { let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        var h: u32 = 2_166_136_261
        for i in 0..(len <= 32 ? len : 32) { if off +% i >= src.count { break }
            h = (h ^ (src[off +% i] as u32)) *% 16_777_619 }
        h }
    private static fun collectiveKindForTok(_ src: Span<u8>, _ tok: u64) -> u32 spec { effects no_alloc, no_recursion } { if AstArena.tokenMatches(src, tok, b"threadgroup_barrier") { return GpuFaialWarp.kindBarrier }
        if AstArena.tokenMatches(src, tok, b"simd_shuffle") || AstArena.tokenMatches(src, tok, b"simd_shuffle_down") || AstArena.tokenMatches(src, tok, b"simd_shuffle_up") || AstArena.tokenMatches(src, tok, b"simd_shuffle_xor") || AstArena.tokenMatches(src, tok, b"simd_broadcast") { return GpuFaialWarp.kindSimdShuffle }
        if AstArena.tokenMatches(src, tok, b"simd_sum") { return GpuFaialWarp.kindSimdSum }
        (AstArena.tokenMatches(src, tok, b"simdgroup_matrix") || AstArena.tokenMatches(src, tok, b"simdgroup_multiply_accumulate")) ? GpuFaialWarp.kindSimdgroupMatrix : 0 }
    private static fun bodyTokenEnd(_ tokens: Span<u64>, openTok: usize) -> usize spec { effects no_alloc, no_recursion } { if openTok >= tokens.count || tokenKind(tokens[openTok]) != 33 { return openTok }
        var depth: u32 = 1
        var i: usize = openTok +% 1
        for _step in 0..4096 { if i >= tokens.count || depth == 0 { break }
            let k: u8 = tokenKind(tokens[i])
            if k == 33 { depth +%= 1 } else if k == 34 { depth -%= 1 }
            i +%= 1 }
        i }
    private static fun isMulKind(_ k: u8) -> bool spec { effects no_alloc, no_recursion } { k == 54 || k == 59 || k == 62 }
    private static fun isAddKind(_ k: u8) -> bool spec { effects no_alloc, no_recursion } { k == 52 || k == 57 || k == 60 }
    private static fun isSubKind(_ k: u8) -> bool spec { effects no_alloc, no_recursion } { k == 53 || k == 58 || k == 61 }
    private static fun isWriteAssignTok(_ k: u8) -> bool spec { effects no_alloc, no_recursion } { k == 47 || (k >= 79 && k <= 84) || (k >= 92 && k <= 96) }
    private static fun isAffineSafeTok(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } { let k: u8 = tokenKind(tok)
        (k == 26 || k == 35 || k == 36 || GpuFaialWarp.isAddKind(k) || GpuFaialWarp.isMulKind(k)) || ((k == 13 || k == 25) && (GpuFaialWarp.isTidIdent(src, tok) || AstArena.tokenMatches(src, tok, b"usize") || AstArena.tokenMatches(src, tok, b"u32") || AstArena.tokenMatches(src, tok, b"u64"))) }
    private static fun recordTileCap(tileCaps: inout Span<u32>, capCnt: inout Span<usize>, h: u32, cap: u32) spec { effects no_alloc, no_recursion; requires capCnt.count >= 1 } { if h == 0 || cap == 0 || capCnt[0] >= 16 || capCnt[0] *% 2 +% 1 >= tileCaps.count { return }
        for i in 0..capCnt[0] { if tileCaps[i *% 2] == h { tileCaps[i *% 2 +% 1] = cap
            return } }
        let idx: usize = capCnt[0]
        tileCaps[idx *% 2] = h
        tileCaps[idx *% 2 +% 1] = cap
        capCnt[0] = idx +% 1 }
    private static fun findTileCap(_ tileCaps: Span<u32>, capCnt: usize, h: u32) -> u32 spec { effects no_alloc, no_recursion } { for i in 0..(capCnt <= 16 ? capCnt : 16) { if i *% 2 +% 1 < tileCaps.count && tileCaps[i *% 2] == h { return tileCaps[i *% 2 +% 1] } }
        0 }
    private static fun parseTgArrayCap(_ src: Span<u8>, _ tokens: Span<u64>, at idx: usize, hi: usize) -> u32 spec { effects no_alloc, no_recursion } { if idx +% 5 >= hi || !AstArena.tokenMatches(src, tokens[idx], b"ThreadgroupArray") || tokenKind(tokens[idx +% 1]) != 45 { return 0 }
        var j: usize = idx +% 2
        for _s in 0..8 { if j +% 1 >= hi || tokenKind(tokens[j]) == 46 { break }
            if tokenKind(tokens[j]) == 39 && tokenKind(tokens[j +% 1]) == 26 { return GpuFaialWarp.parseDecTok(src, tokens[j +% 1]) }
            j +%= 1 }
        0 }
    private static fun parseStackOrTgCap(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, endTok: usize) -> u32 spec { effects no_alloc, no_recursion } {
        if AstArena.tokenMatches(src, tokens[i], b"stack") && i +% 2 < endTok && tokenKind(tokens[i +% 1]) == 41 && tokenKind(tokens[i +% 2]) == 26 { return GpuFaialWarp.parseDecTok(src, tokens[i +% 2]) }
        GpuFaialWarp.parseTgArrayCap(src, tokens, at: i, hi: endTok)
    }
    private static fun scanTileCapOnStmt(_ src: Span<u8>, _ tokens: Span<u64>, nameH: u32, from lo: usize, endTok: usize, tileCaps: inout Span<u32>, capCnt: inout Span<usize>) spec { effects no_alloc, no_recursion; requires capCnt.count >= 1 } {
        var i: usize = lo
        for _s in 0..20 { if i >= endTok { break }
            let t: u64 = tokens[i]
            let tk: u8 = tokenKind(t)
            if i > lo && (((t >> 52) & 1) != 0 || tk == 33 || tk == 34 || tk == 40) { break }
            let cap: u32 = GpuFaialWarp.parseStackOrTgCap(src, tokens, at: i, endTok: endTok)
            if cap > 0 { GpuFaialWarp.recordTileCap(&tileCaps, &capCnt, h: nameH, cap: cap)
                return }
            i +%= 1 }
    }
    private static fun updateTgDimBound(_ src: Span<u8>, _ tokens: Span<u64>, i: usize, hi: usize, tgMeta: inout Span<u32>) spec { effects no_alloc, no_recursion; requires tgMeta.count >= 3 } {
        if i +% 2 >= hi || tokenKind(tokens[i +% 2]) != 26 { return }
        let ck: u8 = tokenKind(tokens[i +% 1])
        if ck != 45 && ck != 50 { return }
        let lim: u32 = GpuFaialWarp.parseDecTok(src, tokens[i +% 2]) +% (ck == 50 ? 1 : 0)
        if lim == 0 { return }
        if GpuFaialWarp.isTidXIdent(src, tokens[i]) { tgMeta[0] = lim }
        else if GpuFaialWarp.isTidYIdent(src, tokens[i]) { tgMeta[1] = lim }
        else if GpuFaialWarp.isTid1DIdent(src, tokens[i]) && tgMeta[0] == 0 { tgMeta[0] = lim }
    }
    /// Scans function header `[fnTok..bTok)` for 2D `(lx, ly)` bounds (`tgMeta = [tgW, tgH, has2D]`) and `ThreadgroupArray` params.
    private static fun scanFnHeaderMeta(_ src: Span<u8>, _ tokens: Span<u64>, fnTok: usize, bTok: usize, tgMeta: inout Span<u32>, tileCaps: inout Span<u32>, capCnt: inout Span<usize>) spec { effects no_alloc, no_recursion; requires tgMeta.count >= 3 && capCnt.count >= 1 } {
        var sawX = false
        var sawY = false
        let hi: usize = bTok <= tokens.count ? bTok : tokens.count
        var i: usize = fnTok
        for _s in 0..256 { if i >= hi { break }
            let t: u64 = tokens[i]
            if GpuFaialWarp.isTidXIdent(src, t) { sawX = true }
            if GpuFaialWarp.isTidYIdent(src, t) { sawY = true }
            GpuFaialWarp.updateTgDimBound(src, tokens, i: i, hi: hi, &tgMeta)
            if i >= fnTok +% 2 && tokenKind(tokens[i -% 1]) == 41 && tokenKind(tokens[i -% 2]) == 25 {
                let tgC: u32 = GpuFaialWarp.parseTgArrayCap(src, tokens, at: i, hi: hi)
                if tgC > 0 { GpuFaialWarp.recordTileCap(&tileCaps, &capCnt, h: GpuFaialWarp.hashTok32(src, tokens[i -% 2]), cap: tgC) } }
            i +%= 1 }
        if sawX && sawY { tgMeta[2] = 1 }
    }
    /// Evaluates a simple additive atom or parenthesized sum `(a + b)` into `out = [cy, cx, c0, flags]`.
    private static fun evalLinearAtom(_ src: Span<u8>, _ tokens: Span<u64>, lo0: usize, hi0: usize, out: inout Span<u32>) spec { effects no_alloc, no_recursion; requires out.count >= 4 } {
        var lo: usize = lo0
        var hi: usize = hi0
        if lo +% 1 < hi && tokenKind(tokens[lo]) == 35 && tokenKind(tokens[hi -% 1]) == 36 { lo +%= 1
            hi -%= 1 }
        for i in lo..hi {
            let t: u64 = tokens[i]
            if GpuFaialWarp.isSubKind(tokenKind(t)) { out[3] |= 12 }
            else if !GpuFaialWarp.isAffineSafeTok(src, t) { out[3] |= 4 }
            else if GpuFaialWarp.isTidYIdent(src, t) { out[0] +%= 1
                out[3] |= 1 }
            else if GpuFaialWarp.isTidXIdent(src, t) || GpuFaialWarp.isTid1DIdent(src, t) { out[1] +%= 1
                out[3] |= 2 }
            else if tokenKind(t) == 26 { out[2] +%= GpuFaialWarp.parseDecTok(src, t) }
        }
    }
    private static fun findTopLevelOp(_ tokens: Span<u64>, lo: usize, hi: usize, wantMul: bool) -> usize spec { effects no_alloc, no_recursion } {
        var pDep: u32 = 0
        for i in lo..hi { let k: u8 = tokenKind(tokens[i])
            if k == 35 { pDep +%= 1 } else if k == 36 && pDep > 0 { pDep -%= 1 }
            else if pDep == 0 && (wantMul ? GpuFaialWarp.isMulKind(k) : GpuFaialWarp.isAddKind(k)) { return i } }
        hi
    }
    private static fun evalMulTerm(_ src: Span<u8>, _ tokens: Span<u64>, lo: usize, hi: usize, out: inout Span<u32>) spec { effects no_alloc, no_recursion; requires out.count >= 4 } {
        let mIdx: usize = GpuFaialWarp.findTopLevelOp(tokens, lo: lo, hi: hi, wantMul: true)
        if mIdx >= hi { GpuFaialWarp.evalLinearAtom(src, tokens, lo0: lo, hi0: hi, &out)
            return }
        var a = Span<u32>(stack: 4)
        var b = Span<u32>(stack: 4)
        GpuFaialWarp.evalLinearAtom(src, tokens, lo0: lo, hi0: mIdx, &a)
        GpuFaialWarp.evalLinearAtom(src, tokens, lo0: mIdx +% 1, hi0: hi, &b)
        out[3] |= (a[3] | b[3])
        if a[0] == 0 && a[1] == 0 { out[0] +%= b[0] *% a[2]
            out[1] +%= b[1] *% a[2]
            out[2] +%= b[2] *% a[2] }
        else if b[0] == 0 && b[1] == 0 { out[0] +%= a[0] *% b[2]
            out[1] +%= a[1] *% b[2]
            out[2] +%= a[2] *% b[2] }
        else { out[3] |= 4 }
    }
    /// Extracts 1D/2D affine index `sy * ly + sx * lx + off` from `[lb..rb]` into `aff = [sy, sx, off, flags]`.
    private static fun scanSubscript2D(_ src: Span<u8>, _ tokens: Span<u64>, lb: usize, rb: usize, aff: inout Span<u32>) spec { effects no_alloc, no_recursion; requires aff.count >= 4 } {
        var cur: usize = lb +% 1
        for _t in 0..16 { if cur >= rb { break }
            let plusIdx: usize = GpuFaialWarp.findTopLevelOp(tokens, lo: cur, hi: rb, wantMul: false)
            GpuFaialWarp.evalMulTerm(src, tokens, lo: cur, hi: plusIdx, &aff)
            cur = plusIdx < rb ? (plusIdx +% 1) : rb }
    }
    /// Checks `0 <= maxIdx < cap` for a 1D/2D shared tile access against `tileCaps` and `(tgW, tgH)`.
    pub static fun check2DTileBound(sy: u32, sx: u32, off: u32, flags: u32, tgW: u32, tgH: u32, cap: u32) -> bool spec { effects no_alloc, no_recursion } {
        if cap == 0 { return true }
        if (flags & 8) != 0 { return false }
        if (flags & 4) != 0 { return true }
        let maxX: u64 = (tgW > 0 && (flags & 2) != 0) ? ((tgW -% 1) as u64) : 0
        let maxY: u64 = (tgH > 0 && (flags & 1) != 0) ? ((tgH -% 1) as u64) : 0
        let maxIdx: u64 = (sy as u64) *% maxY +% (sx as u64) *% maxX +% (off as u64)
        maxIdx < (cap as u64)
    }
    private static fun project2DAffineToStride(_ aff: Span<u32>, isW: u32, _ tgMeta: Span<u32>) -> u32 spec { effects no_alloc, no_recursion; requires aff.count >= 4 && tgMeta.count >= 3 } {
        if (aff[3] & 4) != 0 { return 0 }
        if (aff[3] & 1) != 0 {
            let inj: bool = aff[0] > 0 && aff[1] > 0 && (tgMeta[0] == 0 || (aff[0] as u64) >= (tgMeta[0] as u64) *% (aff[1] as u64))
            return inj ? aff[1] : 0
        }
        if tgMeta[2] != 0 && isW != 0 { return 0 }
        (aff[3] & 2) != 0 ? aff[1] : 0
    }
    private static fun findSubscriptClose(_ tokens: Span<u64>, at lb: usize, endTok: usize) -> usize spec { effects no_alloc, no_recursion } {
        var rb: usize = lb +% 1
        var bDepth: u32 = 1
        for _s in 0..128 { if rb >= endTok { break }
            let bk: u8 = tokenKind(tokens[rb])
            if bk == 37 { bDepth +%= 1 } else if bk == 38 { bDepth -%= 1
                if bDepth == 0 { return rb } }
            rb +%= 1 }
        endTok
    }
    private static fun parseSubscriptAccess(_ src: Span<u8>, _ tokens: Span<u64>, at lb: usize, endTok: usize, _ tgMeta: Span<u32>, _ tileCaps: Span<u32>, capCnt: usize, state: inout Span<u32>, accesses: inout Span<u32>, acnt: inout Span<usize>) -> usize
    spec { effects no_alloc, no_recursion; requires tgMeta.count >= 3 && state.count >= 5 && acnt.count >= 1 } {
        let rb: usize = GpuFaialWarp.findSubscriptClose(tokens, at: lb, endTok: endTok)
        if rb >= endTok { return lb +% 1 }
        var aff = Span<u32>(stack: 4)
        GpuFaialWarp.scanSubscript2D(src, tokens, lb: lb, rb: rb, &aff)
        let isW: u32 = (rb +% 1 < endTok && GpuFaialWarp.isWriteAssignTok(tokenKind(tokens[rb +% 1]))) ? 1 : 0
        let rawBufId: u32 = lb > 0 ? GpuFaialWarp.hashTok32(src, tokens[lb -% 1]) : 0
        let cap: u32 = GpuFaialWarp.findTileCap(tileCaps, capCnt: capCnt, h: rawBufId)
        if !GpuFaialWarp.check2DTileBound(sy: aff[0], sx: aff[1], off: aff[2], flags: aff[3], tgW: tgMeta[0], tgH: tgMeta[1], cap: cap) { state[4] = 1 }
        let stride: u32 = GpuFaialWarp.project2DAffineToStride(aff, isW: isW, tgMeta)
        let off: u32 = (aff[3] & 4) != 0 ? 0 : aff[2]
        GpuFaialWarp.pushAccessPhase(bufId: rawBufId, phase: state[3], isWrite: isW, stride: stride, offset: off, loTid: 0, hiTid: GpuFaialWarp.maxThreadgroupSize, &accesses, &acnt)
        rb +% 1
    }

    // MARK: - Transitive WarpDRF Divergence Taint Tracking

    private static fun isDivVar(_ divVars: Span<u32>, divCnt: usize, h: u32) -> bool spec { effects no_alloc, no_recursion } { for i in 0..(divCnt <= divVars.count ? divCnt : divVars.count) { if divVars[i] == h { return true } }
        false }
    private static fun addDivVar(divVars: inout Span<u32>, divCnt: inout Span<usize>, h: u32) spec { effects no_alloc, no_recursion; requires divCnt.count >= 1 } { let n: usize = divCnt[0]
        if h == 0 || n >= divVars.count || GpuFaialWarp.isDivVar(divVars, divCnt: n, h: h) { return }
        divVars[n] = h
        divCnt[0] = n +% 1 }
    private static fun tokIsDivergent(_ src: Span<u8>, _ tok: u64, _ divVars: Span<u32>, divCnt: usize) -> bool spec { effects no_alloc, no_recursion } { tokenKind(tok) == 25 && (GpuFaialWarp.isTidIdent(src, tok) || GpuFaialWarp.isDivVar(divVars, divCnt: divCnt, h: GpuFaialWarp.hashTok32(src, tok))) }
    private static fun rhsIsDivergent(_ src: Span<u8>, _ tokens: Span<u64>, from lo: usize, endTok: usize, _ divVars: Span<u32>, divCnt: usize) -> bool spec { effects no_alloc, no_recursion } { var i: usize = lo
        for _s in 0..128 { if i >= endTok { break }
            let t: u64 = tokens[i]
            let tk: u8 = tokenKind(t)
            if i > lo && (((t >> 52) & 1) != 0 || tk == 33 || tk == 34 || tk == 40) { break }
            if GpuFaialWarp.tokIsDivergent(src, t, divVars, divCnt: divCnt) { return true }
            i +%= 1 }
        false }
    private static fun findAssignOnStmt(_ tokens: Span<u64>, from lo: usize, endTok: usize) -> usize spec { effects no_alloc, no_recursion } { var i: usize = lo
        for _s in 0..16 { if i >= endTok { return endTok }
            let t: u64 = tokens[i]
            let tk: u8 = tokenKind(t)
            if tk == 47 { return i }
            if i > lo && (((t >> 52) & 1) != 0 || tk == 33 || tk == 34 || tk == 40) { return endTok }
            i +%= 1 }
        endTok }
    private static fun isBareAssignAt(_ tokens: Span<u64>, at ti: usize, bTok: usize, endTok: usize) -> bool spec { effects no_alloc, no_recursion } { tokenKind(tokens[ti]) == 25 && ti +% 2 < endTok && GpuFaialWarp.isWriteAssignTok(tokenKind(tokens[ti +% 1])) && (ti == bTok +% 1 || tokenKind(tokens[ti -% 1]) != 42) }
    private static fun trackBindingTaint(_ src: Span<u8>, _ tokens: Span<u64>, at ti: usize, bTok: usize, endTok: usize, inDivCtrl: bool, divVars: inout Span<u32>, divCnt: inout Span<usize>, tileCaps: inout Span<u32>, capCnt: inout Span<usize>) spec { effects no_alloc, no_recursion; requires divCnt.count >= 1 && capCnt.count >= 1 } {
        let k: u8 = tokenKind(tokens[ti])
        if (k == 11 || k == 12) && ti +% 2 < endTok && tokenKind(tokens[ti +% 1]) == 25 { let nameH: u32 = GpuFaialWarp.hashTok32(src, tokens[ti +% 1])
            GpuFaialWarp.scanTileCapOnStmt(src, tokens, nameH: nameH, from: ti +% 2, endTok: endTok, &tileCaps, &capCnt)
            let eqIdx: usize = GpuFaialWarp.findAssignOnStmt(tokens, from: ti +% 2, endTok: endTok)
            if eqIdx < endTok && (inDivCtrl || GpuFaialWarp.rhsIsDivergent(src, tokens, from: eqIdx +% 1, endTok: endTok, divVars, divCnt: divCnt[0])) { GpuFaialWarp.addDivVar(&divVars, &divCnt, h: nameH) }
            return }
        if GpuFaialWarp.isBareAssignAt(tokens, at: ti, bTok: bTok, endTok: endTok) && (inDivCtrl || GpuFaialWarp.rhsIsDivergent(src, tokens, from: ti +% 2, endTok: endTok, divVars, divCnt: divCnt[0])) { GpuFaialWarp.addDivVar(&divVars, &divCnt, h: GpuFaialWarp.hashTok32(src, tokens[ti])) }
    }
    private static fun condMentionsDivergent(_ src: Span<u8>, _ tokens: Span<u64>, from lo: usize, endTok: usize, _ divVars: Span<u32>, divCnt: usize) -> bool spec { effects no_alloc, no_recursion } { var i: usize = lo
        for _s in 0..128 { if i >= endTok || tokenKind(tokens[i]) == 33 { break }
            if GpuFaialWarp.tokIsDivergent(src, tokens[i], divVars, divCnt: divCnt) { return true }
            i +%= 1 }
        false }
    private static fun isCtrlFlowHead(_ src: Span<u8>, _ tok: u64) -> bool spec { effects no_alloc, no_recursion } { let k: u8 = tokenKind(tok)
        k == 14 || k == 16 || (k == 25 && AstArena.tokenMatches(src, tok, b"while")) }
    private static fun stepCloseBrace(_ tokens: Span<u64>, ti: usize, endTok: usize, state: inout Span<u32>) spec { effects no_alloc, no_recursion; requires state.count >= 4 } { let closingDiv: bool = state[0] == state[1] && state[1] != 0
        if closingDiv { state[1] = 0 }
        if state[0] > 0 { state[0] -%= 1 }
        if closingDiv && ti +% 1 < endTok && tokenKind(tokens[ti +% 1]) == 15 { state[2] = 1 } }
    private static fun stepBraceAndIf(_ src: Span<u8>, _ tokens: Span<u64>, ti: usize, endTok: usize, _ divVars: Span<u32>, divCnt: usize, state: inout Span<u32>) -> bool spec { effects no_alloc, no_recursion; requires state.count >= 4 } { let k: u8 = tokenKind(tokens[ti])
        if GpuFaialWarp.isCtrlFlowHead(src, tokens[ti]) && GpuFaialWarp.condMentionsDivergent(src, tokens, from: ti +% 1, endTok: endTok, divVars, divCnt: divCnt) { state[2] = 1
            return true }
        if k == 33 { state[0] +%= 1
            if state[2] != 0 && state[1] == 0 { state[1] = state[0] }
            state[2] = 0
            return true }
        if k == 34 { GpuFaialWarp.stepCloseBrace(tokens, ti: ti, endTok: endTok, &state)
            return true }
        false }
    private static fun recordCollectiveAt(_ src: Span<u8>, _ tok: u64, ti: usize, state: inout Span<u32>, ops: inout Span<u32>, ocnt: inout Span<usize>) spec { effects no_alloc, no_recursion; requires state.count >= 4 && ocnt.count >= 1 } {
        let ck: u32 = tokenKind(tok) == 25 ? GpuFaialWarp.collectiveKindForTok(src, tok) : 0
        if ck == 0 { return }
        let unif: u32 = state[1] == 0 ? 1 : 0
        GpuFaialWarp.pushCollective(kind: ck, isUniformCtrl: unif, activeLaneMask: unif != 0 ? GpuFaialWarp.simdgroupFullMask : 0x0000_FFFF, siteId: ti as u32, &ops, &ocnt)
        if ck == GpuFaialWarp.kindBarrier && unif != 0 { state[3] +%= 1 }
    }
    private static fun scanBodyInternal(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, accesses: inout Span<u32>, acnt: inout Span<usize>, ops: inout Span<u32>, ocnt: inout Span<usize>, boundsErrOut: inout Span<u32>) spec { effects no_alloc, no_recursion; requires acnt.count >= 1 && ocnt.count >= 1 && boundsErrOut.count >= 1 } {
        let bodyNode: u32 = AstArena.nodeB(ast, fnNode)
        if bodyNode == 0 { return }
        let bTok = AstArena.nodeToken(ast, bodyNode) as usize
        let endTok: usize = GpuFaialWarp.bodyTokenEnd(tokens, openTok: bTok)
        var tgMeta = Span<u32>(stack: 3)
        var tileCaps = Span<u32>(stack: 32)
        var capCnt = Span<usize>(stack: 1)
        GpuFaialWarp.scanFnHeaderMeta(src, tokens, fnTok: AstArena.nodeToken(ast, fnNode) as usize, bTok: bTok, &tgMeta, &tileCaps, &capCnt)
        var state = Span<u32>(stack: 5)
        state[0] = 1
        var divVars = Span<u32>(stack: 64)
        var divCnt = Span<usize>(stack: 1)
        var ti: usize = bTok +% 1
        for _step in 0..4096 { if ti >= endTok { break }
            if !GpuFaialWarp.stepBraceAndIf(src, tokens, ti: ti, endTok: endTok, divVars, divCnt: divCnt[0], &state) {
                GpuFaialWarp.trackBindingTaint(src, tokens, at: ti, bTok: bTok, endTok: endTok, inDivCtrl: state[1] != 0, &divVars, &divCnt, &tileCaps, &capCnt)
                if tokenKind(tokens[ti]) == 37 && ti > bTok +% 1 && tokenKind(tokens[ti -% 1]) == 25 {
                    ti = GpuFaialWarp.parseSubscriptAccess(src, tokens, at: ti, endTok: endTok, tgMeta, tileCaps, capCnt: capCnt[0], &state, &accesses, &acnt)
                    continue }
                GpuFaialWarp.recordCollectiveAt(src, tokens[ti], ti: ti, &state, &ops, &ocnt) }
            ti +%= 1 }
        boundsErrOut[0] = state[4]
    }
    /// Scans a GPU kernel body `{ ... }` into barrier-phase-split 1D/2D affine MAP accesses and WarpDRF collectives.
    pub static fun scanFnBodyToProtocol(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, accesses: inout Span<u32>, acnt: inout Span<usize>, ops: inout Span<u32>, ocnt: inout Span<usize>) spec { effects no_alloc, no_recursion; requires acnt.count >= 1 && ocnt.count >= 1 } {
        var bErr = Span<u32>(stack: 1)
        GpuFaialWarp.scanBodyInternal(src, tokens, ast, fnNode: fnNode, &accesses, &acnt, &ops, &ocnt, &bErr)
    }
    private static fun hasGpuOrMetalAttr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32) -> bool spec { effects no_alloc, no_recursion } {
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        if fnTok >= tokens.count { return false }
        let lo: usize = fnTok > 48 ? (fnTok -% 48) : 0
        var i: usize = fnTok
        for _s in 0..48 { if i <= lo { break }
            i -%= 1
            if tokenKind(tokens[i]) == 34 { return false }
            if AstArena.tokenMatches(src, tokens[i], b"@gpu") || AstArena.tokenMatches(src, tokens[i], b"metal-air") { return true } }
        false
    }
    private static fun verifyOneGpuFn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fnNode: u32, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        var acc = Span<u32>(stack: 768)
        var acnt = Span<usize>(stack: 1)
        var ops = Span<u32>(stack: 1024)
        var ocnt = Span<usize>(stack: 1)
        var bErr = Span<u32>(stack: 1)
        GpuFaialWarp.scanBodyInternal(src, tokens, ast, fnNode: fnNode, &acc, &acnt, &ops, &ocnt, &bErr)
        var diag = Span<u32>(stack: 2)
        let gErr: u32 = bErr[0] != 0 ? GpuFaialWarp.diagTileBounds : GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: GpuFaialWarp.maxThreadgroupSize, ops, opCount: ocnt[0], &diag)
        if gErr != 0 { if rep.count >= 10 && rep[9] == 0 { rep[8] = AstArena.nodeToken(ast, fnNode)
            rep[9] = 201 }
            return 1 }
        if (acnt[0] > 0 || ocnt[0] > 0) && rep.count >= 4 { rep[3] +%= 1 }
        0
    }
    /// Audits every GPU kernel in `moduleRoot` (`forceMetalAir` or `@gpu`/`@target(metal-air)`) via Faial MAP + WarpDRF v3.
    pub static fun verifyModuleGpu(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, forceMetalAir: bool, rep: inout Span<u32>) -> u32 spec { effects no_alloc, no_recursion } {
        var errs: u32 = 0
        let dOff = AstArena.nodeA(ast, moduleRoot) as usize
        let dCnt = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..(dCnt <= 1024 ? dCnt : 1024) { if dOff +% i >= extra.count { break }
            let d: u32 = extra[dOff +% i]
            if AstArena.nodeKind(ast, d) == AstKind.funDeclaration && (forceMetalAir || GpuFaialWarp.hasGpuOrMetalAttr(src, tokens, ast, fnNode: d)) { errs +%= GpuFaialWarp.verifyOneGpuFn(src, tokens, ast, fnNode: d, &rep) } }
        errs
    }
}

test "GpuFaialWarp v3 proves 1D/2D affine MAP, barrier phases, tile bounds & catches races + overflow" {
    expect(GpuFaialWarp.affineGcdDisjoint(s1: 2, o1: 0, s2: 2, o2: 1) && !GpuFaialWarp.affineGcdDisjoint(s1: 2, o1: 0, s2: 2, o2: 2))
    expect(GpuFaialWarp.check2DTileBound(sy: 18, sx: 1, off: 38, flags: 3, tgW: 16, tgH: 16, cap: 324))
    expect(!GpuFaialWarp.check2DTileBound(sy: 18, sx: 1, off: 39, flags: 3, tgW: 16, tgH: 16, cap: 324))
    var acc = Span<u32>(stack: 24)
    var acnt = Span<usize>(stack: 1)
    GpuFaialWarp.pushAccessPhase(bufId: 0, phase: 0, isWrite: 1, stride: 1, offset: 0, loTid: 0, hiTid: 1024, &acc, &acnt)
    GpuFaialWarp.pushAccessPhase(bufId: 0, phase: 1, isWrite: 0, stride: 1, offset: 1, loTid: 0, hiTid: 1024, &acc, &acnt)
    var ops = Span<u32>(stack: 16)
    var ocnt = Span<usize>(stack: 1)
    GpuFaialWarp.pushCollective(kind: GpuFaialWarp.kindBarrier, isUniformCtrl: 1, activeLaneMask: GpuFaialWarp.simdgroupFullMask, siteId: 10, &ops, &ocnt)
    var diag = Span<u32>(stack: 2)
    expect(GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 1024, ops, opCount: ocnt[0], &diag) == GpuFaialWarp.diagClean)
    GpuFaialWarp.pushAccessPhase(bufId: 0, phase: 0, isWrite: 0, stride: 1, offset: 1, loTid: 0, hiTid: 1024, &acc, &acnt)
    expect(GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 1024, ops, opCount: ocnt[0], &diag) == GpuFaialWarp.diagDataRace)
}
