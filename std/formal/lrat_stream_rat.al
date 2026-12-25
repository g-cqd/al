/// Arena compaction, `10 GiB` growth, and RAT (`-r`) resolution-witness checker for [[LratStreamChecker]].
///
/// ```al
/// var arena: Span<u32> = [2, 4, 0, 3, 5, 0, 2, 0]
/// var offs: Span<usize> = [0, 1, 0, 7]
/// expect(LratStreamRat.compactArena(&arena, &offs, maxCid: 3) == 5 && offs[3] == 4)
/// ```
proven mod al.std.formal.lrat_stream_rat

use al.std.formal.lrat_ops
use al.std.formal.lrat_stream_io

/// Dynamic `10 GiB` clause arena manager and Resolution Asymmetric Tautology (`RAT`) verifier.
pub struct LratStreamRat: Sendable {
    private static fun isMonotonicOffsets(_ offsets: Span<usize>, maxCid: usize) -> bool {
        var prev: usize = 0
        for cid in 1..(maxCid +% 1) {
            if cid >= offsets.count || offsets[cid] == 0 {
                continue
            }
            if offsets[cid] < prev {
                return false
            }
            prev = offsets[cid]
        }
        true
    }

    private static fun copyClause(_ src: Span<u32>, from oldStart: usize, dst: inout Span<u32>, at writePos0: usize) -> usize {
        var wp: usize = writePos0
        var p: usize = oldStart
        let rem: usize = src.count -% oldStart
        for _k in 0..rem {
            let lit: u32 = src[p]
            dst[wp] = lit
            wp +%= 1
            p +%= 1
            if lit == 0 {
                break
            }
        }
        wp
    }

    /// Compacts live clauses in `arena`, reclaiming space from deleted clauses safely even if CIDs are out of order.
    pub static fun compactArena(
        arena: inout Span<u32>,
        offsets: inout Span<usize>,
        maxCid: usize
    ) -> usize {
        if LratStreamRat.isMonotonicOffsets(offsets, maxCid: maxCid) {
            var writePos: usize = 0
            for cid in 1..(maxCid +% 1) {
                if cid >= offsets.count || offsets[cid] == 0 {
                    continue
                }
                let oldStart: usize = offsets[cid] -% 1
                offsets[cid] = writePos +% 1
                writePos = LratStreamRat.copyClause(arena, from: oldStart, &arena, at: writePos)
            }
            return writePos
        }
        var tmp = Span<u32>(capacity: arena.count)
        var writePos: usize = 0
        for cid in 1..(maxCid +% 1) {
            if cid >= offsets.count || offsets[cid] == 0 {
                continue
            }
            let oldStart: usize = offsets[cid] -% 1
            offsets[cid] = writePos +% 1
            writePos = LratStreamRat.copyClause(arena, from: oldStart, &tmp, at: writePos)
        }
        for i in 0..writePos {
            arena[i] = tmp[i]
        }
        writePos
    }

    /// Allocates a larger `Span<u8>` of capacity `newCap`, zero-filling newly grown slots.
    pub static fun growU8(_ src: Span<u8>, newCap: usize) -> Span<u8> {
        var dst = Span<u8>(capacity: newCap)
        for i in 0..src.count {
            dst[i] = src[i]
        }
        for i in src.count..newCap {
            dst[i] = 0
        }
        dst
    }

    /// Allocates a larger `Span<u32>` of capacity `newCap` and copies `src[0..used)`.
    pub static fun growU32(_ src: Span<u32>, used: usize, newCap: usize) -> Span<u32> {
        var dst = Span<u32>(capacity: newCap)
        let n: usize = used < src.count ? used : src.count
        for i in 0..n {
            dst[i] = src[i]
        }
        for i in n..newCap {
            dst[i] = 0
        }
        dst
    }

    /// Allocates a larger `Span<usize>` of capacity `newCap` and copies `src[0..src.count)`.
    pub static fun growUsize(_ src: Span<usize>, newCap: usize) -> Span<usize> {
        var dst = Span<usize>(capacity: newCap)
        for i in 0..src.count {
            dst[i] = src[i]
        }
        for i in src.count..newCap {
            dst[i] = 0
        }
        dst
    }

    /// Finishes RUP/RAT validation for a derived clause after `replayInitialHints` produced `hRes = [conflict, negStart]`.
    pub static fun finishStepValidation(
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        _ arena: Span<u32>,
        _ offsets: Span<usize>,
        ratMark: inout Span<u32>,
        meta: inout Span<usize>,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>,
        _ hRes: Span<usize>
    ) -> bool
    spec { effects io.stdio } {
        let isTaut: bool = meta[7] != 0
        let litLen: usize = meta[4]
        if hRes[1] != 0 {
            if isTaut || litLen == 0 {
                return false
            }
            meta[2] = meta[2] +% 1
            meta[5] = hRes[1]
            return LratStreamRat.verifyRatBlocks(
                &buf, &ioSt, arena, offsets, &ratMark, &meta, &assign, &trail, &trailLen
            )
        }
        if isTaut || hRes[0] != 0 {
            return true
        }
        if litLen == 0 {
            return false
        }
        meta[2] = meta[2] +% 1
        LratStreamRat.verifyRatCompleteness(
            arena, offsets, ratMark, ratGen: meta[2] as u32, maxCid: meta[1],
            negPivot: meta[6] as u32, assign
        )
    }

    /// Computes the next clause-ID table capacity needed for `cid`, or `0` if above `268_435_456`.
    pub static fun nextCidCap(curCap: usize, cid: usize) -> usize {
        if cid > 268_435_456 {
            return 0
        }
        var nc: usize = curCap *% 2
        if nc <= cid {
            nc = cid +% 65_536
        }
        nc
    }

    /// Compacts `arena` if `meta[0] + need > arena.count`, growing up to `10 GiB` when compaction isn't enough.
    /// Sets `meta[4] = 0` on overflow (fail-closed) or `1` on success, returning the active `arena`.
    pub static fun ensureArenaSpace(
        arenaIn: inout Span<u32>,
        offsets: inout Span<usize>,
        meta: inout Span<usize>,
        need: usize
    ) -> Span<u32> {
        var arena: Span<u32> = arenaIn
        meta[4] = 1
        if meta[0] +% need <= arena.count {
            return arena
        }
        meta[0] = LratStreamRat.compactArena(&arena, &offsets, maxCid: meta[1])
        if meta[0] +% need <= arena.count {
            return arena
        }
        let na: usize = LratStreamRat.nextArenaCap(curCap: arena.count, target: meta[0] +% need)
        if na == 0 {
            meta[4] = 0
            return arena
        }
        LratStreamRat.growU32(arena, used: meta[0], newCap: na)
    }

    /// Computes the next arena capacity needed for `target` words (up to `10 GiB` = `2_684_354_560` words), or `0`.
    pub static fun nextArenaCap(curCap: usize, target: usize) -> usize {
        let capMax: usize = 2_684_354_560
        if target > capMax {
            return 0
        }
        var newCap: usize = curCap *% 2
        if newCap < target {
            newCap = target +% 65_536
        }
        newCap > capMax ? capMax : newCap
    }

    /// Assumes negated literals of `arena[start..)` except `skipLit`.
    /// Returns `0` = missing `skipLit`/invalid, `1` = assumed cleanly, `2` = already blocked (conflict).
    private static fun assumeRatClause(
        _ arena: Span<u32>,
        start: usize,
        skipLit: u32,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>
    ) -> u32 {
        var foundSkip: bool = false
        var blocked: bool = false
        var p: usize = start
        let rem: usize = arena.count -% start
        for _k in 0..rem {
            let lit: u32 = arena[p]
            p +%= 1
            if lit == 0 {
                break
            }
            if lit == skipLit {
                foundSkip = true
                continue
            }
            let ar: u32 = LratOps.assignLit(lit ^ 1, numVars: numVars, &assign, &trail, &trailLen)
            if ar == 3 {
                return 0
            }
            if ar == 2 {
                blocked = true
            }
        }
        if !foundSkip {
            return 0
        }
        blocked ? 2 : 1
    }

    /// Verifies that every unmarked active clause containing `negPivot` is already blocked under `assign`.
    pub static fun verifyRatCompleteness(
        _ arena: Span<u32>,
        _ offsets: Span<usize>,
        _ ratMark: Span<u32>,
        ratGen: u32,
        maxCid: usize,
        negPivot: u32,
        _ assign: Span<u8>
    ) -> bool {
        for cid in 1..(maxCid +% 1) {
            if cid >= offsets.count || offsets[cid] == 0 || ratMark[cid] == ratGen {
                continue
            }
            let start: usize = offsets[cid] -% 1
            var hasNegPivot: bool = false
            var isBlocked: bool = false
            var p: usize = start
            let rem: usize = arena.count -% start
            for _k in 0..rem {
                let lit: u32 = arena[p]
                p +%= 1
                if lit == 0 {
                    break
                }
                if lit == negPivot {
                    hasNegPivot = true
                } else if LratOps.litValue(assign, lit) == 1 {
                    isBlocked = true
                }
            }
            if hasNegPivot && !isBlocked {
                return false
            }
        }
        true
    }

    /// Replays positive sub-hints for one RAT block (`ioSt[5]` = fd, `meta[3]` = numVars, `meta[4]` = nextNeg).
    private static fun replayRatSubHints(
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        _ arena: Span<u32>,
        _ offsets: Span<usize>,
        meta: inout Span<usize>,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>,
        initConflict: bool
    ) -> bool
    spec { effects io.stdio } {
        let fd = ioSt[5] as i32
        let numVars: usize = meta[3]
        var conflict: bool = initConflict
        meta[4] = 0
        var tokVal = Span<i64>(stack: 1)
        for _h in 0..268_435_456 {
            if LratStreamIo.nextToken(fd: fd, &buf, &ioSt, &tokVal) != 1 {
                return false
            }
            let hv: i64 = tokVal[0]
            if hv == 0 {
                return conflict
            }
            if hv < 0 {
                meta[4] = (0 -% hv) as usize
                return conflict
            }
            let hcid = hv as usize
            if hcid >= offsets.count || offsets[hcid] == 0 {
                return false
            }
            let r: u32 = LratOps.applyHintClause(
                arena, start: offsets[hcid] -% 1, numVars: numVars, &assign, &trail, &trailLen
            )
            if r == 0 {
                return false
            }
            if r == 2 {
                conflict = true
            }
        }
        false
    }

    /// Replays all RAT negative-hint blocks (`ioSt[5]` = fd; `meta` = `[arenaLen, maxCid, ratGen, numVars, nextNeg, firstNeg, negPivot]`).
    pub static fun verifyRatBlocks(
        buf: inout Span<u8>,
        ioSt: inout Span<u64>,
        _ arena: Span<u32>,
        _ offsets: Span<usize>,
        ratMark: inout Span<u32>,
        meta: inout Span<usize>,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>
    ) -> bool
    spec { effects io.stdio } {
        let mark1: u32 = trailLen[0]
        let ratGen = meta[2] as u32
        let numVars: usize = meta[3]
        let negPivot = meta[6] as u32
        var curNegCid: usize = meta[5]
        for _blk in 0..268_435_456 {
            if curNegCid == 0 || curNegCid >= offsets.count || offsets[curNegCid] == 0 {
                return false
            }
            ratMark[curNegCid] = ratGen
            let ar: u32 = LratStreamRat.assumeRatClause(
                arena, start: offsets[curNegCid] -% 1, skipLit: negPivot, numVars: numVars, &assign, &trail, &trailLen
            )
            if ar == 0 {
                LratOps.unwind(&assign, trail, &trailLen, to: mark1)
                return false
            }
            let subOk: bool = LratStreamRat.replayRatSubHints(
                &buf, &ioSt, arena, offsets, &meta, &assign, &trail, &trailLen, initConflict: ar == 2
            )
            LratOps.unwind(&assign, trail, &trailLen, to: mark1)
            if !subOk {
                return false
            }
            if meta[4] == 0 {
                break
            }
            curNegCid = meta[4]
        }
        LratStreamRat.verifyRatCompleteness(
            arena, offsets, ratMark, ratGen: ratGen, maxCid: meta[1], negPivot: negPivot, assign
        )
    }
}

suite "std.formal.lrat_stream_rat — Arena Compaction & RAT Helper" {
    test "compactArena reclaims deleted clause slots without corrupting live clauses" {
        var arena: Span<u32> = [2, 4, 0, 3, 5, 0, 2, 0]
        var offsets: Span<usize> = [0, 1, 0, 7]
        let newLen: usize = LratStreamRat.compactArena(&arena, &offsets, maxCid: 3)
        expect(newLen == 5)
        expect(offsets[1] == 1 && offsets[2] == 0 && offsets[3] == 4)
        expect(arena[0] == 2 && arena[1] == 4 && arena[2] == 0 && arena[3] == 2 && arena[4] == 0)
    }
}
