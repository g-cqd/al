/// Pure-`al` 2-Watched-Literal Boolean Constraint Propagation (BCP) and backtracking for [[CdclEngine]].
///
/// ```al
/// var vBytes = Span<u8>(stack: 16)
/// var vData = Span<u32>(stack: 64)
/// var st = Span<u32>(stack: 16)
/// vBytes[2] = 1
/// vData[6] = 2
/// vData[7] = 0
/// st[0] = 1
/// st[1] = 1
/// st[2] = 1
/// CdclBcp.backtrackTo(targetLevel: 0, &vBytes, &vData, &st)
/// expect(st[0] == 0 && st[1] == 0 && st[2] == 0 && vBytes[2] == 0)
/// ```
proven mod al.std.formal.cdcl_bcp

use al.std.formal.cdcl_heap

/// 2WL watcher-list propagation (`propagate`) and non-chronological backtracking (`backtrackTo`).
pub struct CdclBcp: Sendable {
    /// Public fun `reattachWatches`.
    pub static fun reattachWatches(
        curW0: u32,
        flIdx: usize,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>
    ) {
        var curW: u32 = curW0
        for _rem in 0..262_144 {
            if curW == 0 {
                break
            }
            let wOff: usize = ((curW -% 1) as usize) << 2
            if wOff >= wArena.count {
                break
            }
            let nxt: u32 = wArena[wOff]
            wArena[wOff] = wHead[flIdx]
            wHead[flIdx] = curW
            curW = nxt
        }
    }

    /// Public fun `findReplacementWatch`.
    pub static fun findReplacementWatch(
        base: usize,
        len: usize,
        falseLit: u32,
        curW: u32,
        cLits: inout Span<u32>,
        _ vBytes: Span<u8>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>
    ) -> bool {
        let first: u32 = cLits[base]
        let wOff: usize = ((curW -% 1) as usize) << 2
        for k in 2..len {
            let cand: u32 = cLits[base +% k]
            if CdclHeap.litVal(vBytes, cand) != 2 {
                cLits[base +% 1] = cand
                cLits[base +% k] = falseLit
                let ci2 = cand as usize
                if ci2 < wHead.count && (wOff | 2) < wArena.count {
                    wArena[wOff | 2] = first
                    wArena[wOff] = wHead[ci2]
                    wHead[ci2] = curW
                }
                return true
            }
        }
        false
    }

    /// Public fun `inspectClauseWatch`.
    pub static fun inspectClauseWatch(
        curW: u32,
        flIdx: usize,
        falseLit: u32,
        cLits: inout Span<u32>,
        _ cMeta: Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let wOff: usize = ((curW -% 1) as usize) << 2
        let tagged: u32 = wArena[wOff | 1]
        let blocker: u32 = wArena[wOff | 2]
        let cid: u32 = tagged >> 1
        let bv: u8 = CdclHeap.litVal(vBytes, blocker)
        if bv == 1 {
            wArena[wOff] = wHead[flIdx]
            wHead[flIdx] = curW
            return 0xFFFF_FFFF
        }
        if (tagged & 1) != 0 {
            wArena[wOff] = wHead[flIdx]
            wHead[flIdx] = curW
            if bv == 2 {
                return cid
            }
            let _ok: bool = CdclHeap.enqueue(blocker, reasonCid: cid +% 1, &vBytes, &vData, &st)
            return 0xFFFF_FFFF
        }
        let cOff: usize = (cid as usize) << 2
        if (cOff | 1) >= cMeta.count {
            return 0xFFFF_FFFF
        }
        let base = cMeta[cOff] as usize
        let len = cMeta[cOff | 1] as usize
        if len < 2 || base +% len > cLits.count {
            return 0xFFFF_FFFF
        }
        if cLits[base] == falseLit {
            cLits[base] = cLits[base +% 1]
            cLits[base +% 1] = falseLit
        }
        let first: u32 = cLits[base]
        if CdclHeap.litVal(vBytes, first) == 1 {
            wArena[wOff | 2] = first
            wArena[wOff] = wHead[flIdx]
            wHead[flIdx] = curW
            return 0xFFFF_FFFF
        }
        if CdclBcp.findReplacementWatch(base: base, len: len, falseLit: falseLit, curW: curW, &cLits, vBytes, &wHead, &wArena) {
            return 0xFFFF_FFFF
        }
        wArena[wOff | 2] = first
        wArena[wOff] = wHead[flIdx]
        wHead[flIdx] = curW
        if CdclHeap.litVal(vBytes, first) == 2 {
            return cid
        }
        let _ok2: bool = CdclHeap.enqueue(first, reasonCid: cid +% 1, &vBytes, &vData, &st)
        0xFFFF_FFFF
    }

    /// Public fun `propagate`.
    pub static fun propagate(
        cLits: inout Span<u32>,
        _ cMeta: Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        for _p in 0..262_144 {
            let head = st[1] as usize
            if head >= (st[0] as usize) || ((head << 3) | 6) >= vData.count {
                return 0xFFFF_FFFF
            }
            let p: u32 = vData[(head << 3) | 6]
            st[1] = (head +% 1) as u32
            let falseLit: u32 = p ^ 1
            let flIdx = falseLit as usize
            if flIdx >= wHead.count {
                continue
            }
            var curW: u32 = wHead[flIdx]
            wHead[flIdx] = 0
            for _w in 0..262_144 {
                if curW == 0 {
                    break
                }
                let wOff: usize = ((curW -% 1) as usize) << 2
                if (wOff | 2) >= wArena.count {
                    break
                }
                let nextW: u32 = wArena[wOff]
                let confl: u32 = CdclBcp.inspectClauseWatch(curW: curW, flIdx: flIdx, falseLit: falseLit, &cLits, cMeta, &wHead, &wArena, &vBytes, &vData, &st)
                curW = nextW
                if confl != 0xFFFF_FFFF {
                    CdclBcp.reattachWatches(curW0: curW, flIdx: flIdx, &wHead, &wArena)
                    st[1] = st[0]
                    return confl
                }
            }
        }
        0xFFFF_FFFF
    }

    /// Public fun `backtrackTo`.
    pub static fun backtrackTo(
        targetLevel: u32,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) {
        if st[2] <= targetLevel {
            return
        }
        let limOff: usize = ((targetLevel as usize) << 3) | 7
        let targetTrail: usize = limOff < vData.count ? (vData[limOff] as usize) : 0
        var tLen = st[0] as usize
        for _u in 0..262_144 {
            if tLen <= targetTrail || tLen == 0 {
                break
            }
            tLen -= 1
            if ((tLen << 3) | 6) < vData.count {
                let v: u32 = vData[(tLen << 3) | 6] >> 1
                let bOff: usize = (v as usize) << 1
                if bOff < vBytes.count {
                    vBytes[bOff] = 0
                }
                let rOff: usize = ((v as usize) << 3) | 1
                if rOff < vData.count {
                    vData[rOff] = 0
                }
                CdclHeap.heapInsert(v: v, &vData, &st)
            }
        }
        st[0] = tLen as u32
        st[1] = tLen as u32
        st[2] = targetLevel
    }
}

suite "CdclBcp Trail Backtracking" {
    test "backtrackTo unassigns variables above targetLevel and resets trail cursors" {
        var vBytes = Span<u8>(stack: 16)
        var vData = Span<u32>(stack: 64)
        var st = Span<u32>(stack: 16)
        // Assign var 1 at level 1 (trail slot 0), decision limit at level 0 = 0
        vBytes[2] = 1
        vData[6] = 2 // lit +v1 at trail index 0
        vData[7] = 0 // lim[0] = 0
        st[0] = 1
        st[1] = 1
        st[2] = 1
        CdclBcp.backtrackTo(targetLevel: 0, &vBytes, &vData, &st)
        expect(st[0] == 0 && st[1] == 0 && st[2] == 0 && vBytes[2] == 0)
    }
}
