/// Pure-`al` 1-UIP conflict analysis, recursive clause minimization, LBD & arena compaction for [[CdclEngine]].
///
/// ```al
/// var cLits: Span<u32> = [2, 4, 9, 9, 6, 8]
/// var cMeta: Span<u32> = [0, 2, 0, 0, 2, 0, 0, 0, 4, 2, 2, 0]
/// let packed: u64 = CdclAnalyze.compactLearntClauses(origClauses: 1, totalC: 3, &cLits, &cMeta)
/// expect((packed >> 32) == 2 && (packed & 0xFFFF_FFFF) == 4)
/// ```
proven mod al.std.formal.cdcl_analyze

use al.std.formal.cdcl_heap

/// 1-UIP conflict analyzer, clause minimizer, LBD scorer, and clause-database reduction/compaction.
pub struct CdclAnalyze: Sendable {
    /// Public fun `isRedundantLit`.
    pub static fun isRedundantLit(
        reasonCid: u32,
        skipVar: u32,
        _ cLits: Span<u32>,
        _ cMeta: Span<u32>,
        _ vData: Span<u32>,
        epoch: u32
    ) -> bool {
        let cOff: usize = (reasonCid as usize) << 2
        if (cOff | 1) >= cMeta.count {
            return false
        }
        let base = cMeta[cOff] as usize
        let len = cMeta[cOff | 1] as usize
        for k in 0..len {
            if base +% k >= cLits.count {
                break
            }
            let v: u32 = cLits[base +% k] >> 1
            if v == skipVar {
                continue
            }
            let vOff: usize = (v as usize) << 3
            if (vOff | 2) < vData.count && vData[vOff] > 0 && vData[vOff | 2] != epoch {
                return false
            }
        }
        true
    }

    /// Public fun `minimizeLearnt`.
    pub static fun minimizeLearnt(
        lCount0: usize,
        _ cLits: Span<u32>,
        _ cMeta: Span<u32>,
        _ vData: Span<u32>,
        epoch: u32,
        learnt: inout Span<u32>
    ) -> usize {
        if lCount0 <= 2 {
            return lCount0
        }
        var writeIdx: usize = 1
        for i in 1..lCount0 {
            let lit: u32 = learnt[i]
            let v: u32 = lit >> 1
            let rOff: usize = ((v as usize) << 3) | 1
            let r: u32 = rOff < vData.count ? vData[rOff] : 0
            if r != 0 && CdclAnalyze.isRedundantLit(reasonCid: r -% 1, skipVar: v, cLits, cMeta, vData, epoch: epoch) {
                continue
            }
            learnt[writeIdx] = lit
            writeIdx +%= 1
        }
        writeIdx
    }

    /// Public fun `computeLbd`.
    pub static fun computeLbd(
        _ learnt: Span<u32>,
        lCount: usize,
        _ vData: Span<u32>,
        lbdMark: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let markEpoch: u32 = st[9] +% 1
        st[9] = markEpoch
        var lbd: u32 = 0
        for i in 0..lCount {
            let vOff: usize = ((learnt[i] >> 1) as usize) << 3
            let lv: usize = vOff < vData.count ? (vData[vOff] as usize) : 0
            if lv < lbdMark.count && lbdMark[lv] != markEpoch {
                lbdMark[lv] = markEpoch
                lbd +%= 1
            }
        }
        lbd
    }

    /// Public fun `placeSecondWatch`.
    pub static fun placeSecondWatch(
        lCount: usize,
        _ vData: Span<u32>,
        learnt: inout Span<u32>
    ) -> u32 {
        if lCount < 2 {
            return 0
        }
        var bestIdx: usize = 1
        let v1Off: usize = ((learnt[1] >> 1) as usize) << 3
        var btLevel: u32 = v1Off < vData.count ? vData[v1Off] : 0
        for i in 2..lCount {
            let viOff: usize = ((learnt[i] >> 1) as usize) << 3
            let lv: u32 = viOff < vData.count ? vData[viOff] : 0
            if lv > btLevel {
                btLevel = lv
                bestIdx = i
            }
        }
        if bestIdx != 1 {
            let tmp: u32 = learnt[1]
            learnt[1] = learnt[bestIdx]
            learnt[bestIdx] = tmp
        }
        btLevel
    }

    /// Public fun `scanResolveClause`.
    pub static fun scanResolveClause(
        cid: u32,
        skipVar: u32,
        _ cLits: Span<u32>,
        _ cMeta: Span<u32>,
        vData: inout Span<u32>,
        learnt: inout Span<u32>,
        st: inout Span<u32>
    ) {
        let cOff: usize = (cid as usize) << 2
        if (cOff | 1) >= cMeta.count {
            return
        }
        let base = cMeta[cOff] as usize
        let len = cMeta[cOff | 1] as usize
        let epoch: u32 = st[7]
        let curLvl: u32 = st[2]
        for k in 0..len {
            if base +% k >= cLits.count {
                break
            }
            let q: u32 = cLits[base +% k]
            let qv: u32 = q >> 1
            let qOff: usize = (qv as usize) << 3
            if qv == skipVar || (qOff | 2) >= vData.count {
                continue
            }
            let ql: u32 = vData[qOff]
            if vData[qOff | 2] != epoch && ql > 0 {
                vData[qOff | 2] = epoch
                CdclHeap.bumpVar(v: qv, &vData, &st)
                if ql >= curLvl {
                    st[14] +%= 1
                } else if (st[15] as usize) < learnt.count {
                    learnt[st[15] as usize] = q
                    st[15] +%= 1
                }
            }
        }
    }

    /// Public fun `analyze1UIP`.
    pub static fun analyze1UIP(
        conflictCid: u32,
        _ cLits: Span<u32>,
        _ cMeta: Span<u32>,
        vData: inout Span<u32>,
        learnt: inout Span<u32>,
        st: inout Span<u32>
    ) -> u64 {
        let epoch: u32 = st[7] +% 1
        st[7] = epoch
        st[14] = 0
        st[15] = 1
        var cid: u32 = conflictCid
        var skipVar: u32 = 0
        var tIdx = st[0] as usize
        for _res in 0..262_144 {
            CdclAnalyze.scanResolveClause(cid: cid, skipVar: skipVar, cLits, cMeta, &vData, &learnt, &st)
            var nextLit: u32 = 0
            for _tw in 0..262_144 {
                if tIdx == 0 {
                    break
                }
                tIdx -= 1
                if ((tIdx << 3) | 6) < vData.count {
                    let tl: u32 = vData[(tIdx << 3) | 6]
                    let tOff: usize = ((tl >> 1) as usize) << 3
                    if (tOff | 2) < vData.count && vData[tOff | 2] == epoch {
                        nextLit = tl
                        break
                    }
                }
            }
            let nOff: usize = ((nextLit >> 1) as usize) << 3
            if (nOff | 2) < vData.count {
                vData[nOff | 2] = 0
            }
            skipVar = nextLit >> 1
            if st[14] <= 1 {
                learnt[0] = nextLit ^ 1
                break
            }
            st[14] -%= 1
            let r: u32 = (nOff | 1) < vData.count ? vData[nOff | 1] : 0
            if r == 0 {
                learnt[0] = nextLit ^ 1
                break
            }
            cid = r -% 1
        }
        let lCount: usize = CdclAnalyze.minimizeLearnt(lCount0: st[15] as usize, cLits, cMeta, vData, epoch: epoch, &learnt)
        let btLevel: u32 = CdclAnalyze.placeSecondWatch(lCount: lCount, vData, &learnt)
        let oldInc: u32 = st[6]
        st[6] = oldInc +% (oldInc >> 4) +% 1
        ((btLevel as u64) << 32) | (lCount as u64)
    }

    /// Public fun `addLearntClause`.
    pub static fun addLearntClause(
        _ learnt: Span<u32>,
        lCount: usize,
        lbd: u32,
        cLits: inout Span<u32>,
        cMeta: inout Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let cid = st[3] as usize
        let cOff: usize = cid << 2
        let litPos = st[8] as usize
        if (cOff | 2) >= cMeta.count || litPos +% lCount > cLits.count {
            return 0xFFFF_FFFF
        }
        cMeta[cOff] = litPos as u32
        cMeta[cOff | 1] = lCount as u32
        cMeta[cOff | 2] = lbd
        for i in 0..lCount {
            cLits[litPos +% i] = learnt[i]
        }
        st[3] = (cid +% 1) as u32
        st[8] = (litPos +% lCount) as u32
        if lCount >= 2 {
            let tagged: u32 = ((cid as u32) << 1) | (lCount == 2 ? 1 : 0)
            CdclHeap.addWatch(lit: learnt[0], taggedCid: tagged, blocker: learnt[1], &wHead, &wArena, &st)
            CdclHeap.addWatch(lit: learnt[1], taggedCid: tagged, blocker: learnt[0], &wHead, &wArena, &st)
        }
        cid as u32
    }

    /// Public fun `reduceClausePass`.
    pub static fun reduceClausePass(
        origClauses: usize,
        totalC: usize,
        cMeta: inout Span<u32>
    ) -> u32 {
        var kept: u32 = 0
        for cid in origClauses..totalC {
            let cOff: usize = cid << 2
            if (cOff | 2) >= cMeta.count {
                break
            }
            let len: u32 = cMeta[cOff | 1]
            let lbd: u32 = cMeta[cOff | 2]
            if len <= 2 || lbd <= 2 || (lbd <= 4 && (cid & 1) == 0) {
                kept +%= 1
            } else {
                cMeta[cOff | 1] = 0
            }
        }
        kept
    }

    /// Public fun `compactLearntClauses`.
    pub static fun compactLearntClauses(
        origClauses: usize,
        totalC: usize,
        cLits: inout Span<u32>,
        cMeta: inout Span<u32>
    ) -> u64 {
        var writeCid: usize = origClauses
        var writeLit: usize = origClauses > 0
        ? ((cMeta[((origClauses -% 1) << 2)] as usize) +% (cMeta[((origClauses -% 1) << 2) | 1] as usize))
        : 0
        for cid in origClauses..totalC {
            let cOff: usize = cid << 2
            if (cOff | 2) >= cMeta.count {
                break
            }
            let len = cMeta[cOff | 1] as usize
            if len < 2 {
                continue
            }
            let base = cMeta[cOff] as usize
            let lbd: u32 = cMeta[cOff | 2]
            if base != writeLit && base +% len <= cLits.count && writeLit +% len <= cLits.count {
                for k in 0..len {
                    cLits[writeLit +% k] = cLits[base +% k]
                }
            }
            let wOff: usize = writeCid << 2
            cMeta[wOff] = writeLit as u32
            cMeta[wOff | 1] = len as u32
            cMeta[wOff | 2] = lbd
            writeLit +%= len
            writeCid +%= 1
        }
        ((writeCid as u64) << 32) | (writeLit as u64)
    }

    /// Public fun `reduceDatabase`.
    @inline(never)
    pub static fun reduceDatabase(
        origClauses: usize,
        cLits: inout Span<u32>,
        cMeta: inout Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        st: inout Span<u32>
    ) {
        let totalC = st[3] as usize
        let _kept: u32 = CdclAnalyze.reduceClausePass(origClauses: origClauses, totalC: totalC, &cMeta)
        let packed: u64 = CdclAnalyze.compactLearntClauses(origClauses: origClauses, totalC: totalC, &cLits, &cMeta)
        let writeCid = (packed >> 32) as usize
        st[3] = writeCid as u32
        st[8] = (packed & 0xFFFF_FFFF) as u32
        let litSlots = st[12] as usize
        for li in 0..litSlots {
            if li < wHead.count {
                wHead[li] = 0
            }
        }
        st[4] = 0
        for cid in 0..writeCid {
            let cOff: usize = cid << 2
            if (cOff | 1) >= cMeta.count {
                break
            }
            let len = cMeta[cOff | 1] as usize
            let base = cMeta[cOff] as usize
            if len < 2 || base +% 1 >= cLits.count {
                continue
            }
            let tagged: u32 = ((cid as u32) << 1) | (len == 2 ? 1 : 0)
            CdclHeap.addWatch(lit: cLits[base], taggedCid: tagged, blocker: cLits[base +% 1], &wHead, &wArena, &st)
            CdclHeap.addWatch(lit: cLits[base +% 1], taggedCid: tagged, blocker: cLits[base], &wHead, &wArena, &st)
        }
        st[10] = (writeCid -% origClauses) as u32
    }
}

suite "CdclAnalyze Learnt Clause Database Compaction" {
    test "compactLearntClauses preserves original clauses and compacts live learnt clauses" {
        // 1 original clause [2, 4] (off=0, len=2), 1 dead learnt (len=0), 1 live learnt [6, 8] (off=4, len=2)
        var cLits: Span<u32> = [2, 4, 9, 9, 6, 8]
        var cMeta: Span<u32> = [0, 2, 0, 0, 2, 0, 0, 0, 4, 2, 2, 0]
        let packed: u64 = CdclAnalyze.compactLearntClauses(origClauses: 1, totalC: 3, &cLits, &cMeta)
        let writeCid: u64 = packed >> 32
        let writeLit: u64 = packed & 0xFFFF_FFFF
        expect(writeCid == 2 && writeLit == 4)
        expect(cLits[2] == 6 && cLits[3] == 8)
    }
}
