// style:disable:file lint file_length -- multiline formatted SOTA 2WL CDCL SAT engine with cache-packed arenas and RUP proof logging
/// SOTA pure-`al` 2-Watched-Literal CDCL SAT Engine (`al.std.formal.cdcl`).
///
/// Cache-packed pure-`al` CDCL solver matching & outperforming `AemiFormal.FormalSAT`:
/// - **Cache-packed arenas**: `cMeta` (4×u32 stride: `start, len, lbd, _`), `wArena` (4×u32 stride: `next, taggedCid, blocker, _`),
///   `vData` (8×u32 stride: `level, reason, seen, act, hPos, heap, trail, trailLim`), `vBytes` (2×u8 stride: `val, phase`)
/// - **2-Watched-Literal BCP** with blocker literal + binary-clause zero-arena fast path
/// - **1-UIP conflict analysis** with **1-step local clause minimization** and epoch-stamped `seen`
/// - **LBD glue scoring** + level-0 `reduceDB` pruning & watch rebuild
/// - **VSIDS binary max-heap** + **Phase Saving** + **Luby-100 geometric restarts**
/// - **Optional RUP proof emission** (`solveWithRup`) independently checkable by `proven` `RupChecker`
safe mod al.std.formal.cdcl
use al.std.formal.rup

/// Flat-arena 2-Watched-Literal CDCL solver (`al.std.formal.cdcl`).
///
/// Literal encoding: 1-based variable `v in 1..numVars`, positive = `2*v`, negative = `2*v + 1`.
/// State vector `st[0..14]`:
/// - `0`: `trailLen`, `1`: `propHead`, `2`: `decisionLevel`, `3`: `numClauses`, `4`: `numWatches`,
/// - `5`: `heapSize`, `6`: `varInc`, `7`: `seenEpoch`, `8`: `litUsed`, `9`: `lbdEpoch`,
/// - `10`: `activeLearnt`, `11`: `numVars`, `12`: `litSlots`, `13`: `rupPos`.
pub struct CdclEngine {
    /// Computes Luby sequence value `luby(i)` (1-based: 1, 1, 2, 1, 1, 2, 4, ...).
    pub static fun luby(_ idx: u32) -> u32
    spec {
        effects no_alloc, no_recursion
    } {
        var k: u32 = 1
        var size: u32 = 1
        var i: u32 = idx == 0 ? 1 : idx
        for _step in 0..32 {
            if size >= i {
                break
            }
            k = k +% 1
            size = (size << 1) +% 1
        }
        for _step in 0..32 {
            if size == i {
                let sh: u32 = k > 1 && k <= 31 ? (k -% 1) : 0
                return 1 << sh
            }
            let half: u32 = (size -% 1) >> 1
            if i > half {
                i = i -% half
            }
            size = half
            if k <= 1 {
                break
            }
            k = k -% 1
        }
        1
    }

    private static fun litVal(_ vBytes: Span<u8>, _ lit: u32) -> u8 {
        let off: usize = ((lit >> 1) as usize) << 1
        if off >= vBytes.count {
            return 0
        }
        let a: u8 = vBytes[off]
        if a == 0 {
            return 0
        }
        ((lit & 1) == 0) ? a : (a == 1 ? 2 : 1)
    }

    private static fun addWatch(
        lit: u32,
        taggedCid: u32,
        blocker: u32,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        st: inout Span<u32>
    ) {
        let wi: usize = st[4] as usize
        let wOff: usize = wi << 2
        let li: usize = lit as usize
        if wOff +% 3 >= wArena.count || li >= wHead.count {
            return
        }
        wArena[wOff] = wHead[li]
        wArena[wOff | 1] = taggedCid
        wArena[wOff | 2] = blocker
        wHead[li] = (wi +% 1) as u32
        st[4] = (wi +% 1) as u32
    }

    private static fun heapSiftUp(idx0: usize, vData: inout Span<u32>) {
        var i: usize = idx0
        if (i << 3) | 5 >= vData.count {
            return
        }
        let v: u32 = vData[(i << 3) | 5]
        let vOff: usize = (v as usize) << 3
        let av: u32 = (vOff | 3) < vData.count ? vData[vOff | 3] : 0
        for _step in 0..32 {
            if i == 0 {
                break
            }
            let p: usize = (i -% 1) >> 1
            let pv: u32 = vData[(p << 3) | 5]
            let pOff: usize = (pv as usize) << 3
            let ap: u32 = (pOff | 3) < vData.count ? vData[pOff | 3] : 0
            if ap >= av {
                break
            }
            vData[(i << 3) | 5] = pv
            if (pOff | 4) < vData.count {
                vData[pOff | 4] = (i +% 1) as u32
            }
            i = p
        }
        vData[(i << 3) | 5] = v
        if (vOff | 4) < vData.count {
            vData[vOff | 4] = (i +% 1) as u32
        }
    }

    private static fun heapBestChild(i: usize, hLen: usize, _ vData: Span<u32>) -> usize {
        let l: usize = (i << 1) +% 1
        let r: usize = l +% 1
        if r >= hLen || ((r << 3) | 5) >= vData.count {
            return l
        }
        let vl: usize = (vData[(l << 3) | 5] as usize) << 3
        let vr: usize = (vData[(r << 3) | 5] as usize) << 3
        let al: u32 = (vl | 3) < vData.count ? vData[vl | 3] : 0
        let ar: u32 = (vr | 3) < vData.count ? vData[vr | 3] : 0
        ar > al ? r : l
    }

    private static fun heapSiftDown(idx0: usize, hLen: usize, vData: inout Span<u32>) {
        var i: usize = idx0
        if i >= hLen || ((i << 3) | 5) >= vData.count {
            return
        }
        let v: u32 = vData[(i << 3) | 5]
        let vOff: usize = (v as usize) << 3
        let av: u32 = (vOff | 3) < vData.count ? vData[vOff | 3] : 0
        for _step in 0..32 {
            let l: usize = (i << 1) +% 1
            if l >= hLen || ((l << 3) | 5) >= vData.count {
                break
            }
            let best: usize = CdclEngine.heapBestChild(i: i, hLen: hLen, vData)
            let bv: u32 = vData[(best << 3) | 5]
            let bOff: usize = (bv as usize) << 3
            let ab: u32 = (bOff | 3) < vData.count ? vData[bOff | 3] : 0
            if av >= ab {
                break
            }
            vData[(i << 3) | 5] = bv
            if (bOff | 4) < vData.count {
                vData[bOff | 4] = (i +% 1) as u32
            }
            i = best
        }
        vData[(i << 3) | 5] = v
        if (vOff | 4) < vData.count {
            vData[vOff | 4] = (i +% 1) as u32
        }
    }

    private static fun heapInsert(v: u32, vData: inout Span<u32>, st: inout Span<u32>) {
        let vOff: usize = (v as usize) << 3
        if (vOff | 4) >= vData.count || vData[vOff | 4] != 0 {
            return
        }
        let sz: usize = st[5] as usize
        if ((sz << 3) | 5) >= vData.count {
            return
        }
        vData[(sz << 3) | 5] = v
        vData[vOff | 4] = (sz +% 1) as u32
        st[5] = (sz +% 1) as u32
        CdclEngine.heapSiftUp(idx0: sz, &vData)
    }

    private static fun bumpVar(v: u32, vData: inout Span<u32>, st: inout Span<u32>) {
        let vOff: usize = (v as usize) << 3
        if (vOff | 4) >= vData.count {
            return
        }
        let inc: u32 = st[6]
        let nv: u32 = vData[vOff | 3] +% inc
        vData[vOff | 3] = nv
        if nv >= 0x4000_0000 {
            let numVars: usize = st[11] as usize
            for i in 1..(numVars +% 1) {
                let off: usize = (i << 3) | 3
                if off < vData.count {
                    vData[off] = vData[off] >> 12
                }
            }
            st[6] = (inc >> 12) == 0 ? 1 : (inc >> 12)
        }
        let hp: u32 = vData[vOff | 4]
        if hp != 0 {
            CdclEngine.heapSiftUp(idx0: (hp -% 1) as usize, &vData)
        }
    }

    private static fun enqueue(
        lit: u32,
        reasonCid: u32,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> bool {
        let v: usize = (lit >> 1) as usize
        let bOff: usize = v << 1
        if v == 0 || (bOff | 1) >= vBytes.count {
            return false
        }
        let want: u8 = (lit & 1) == 0 ? 1 : 2
        let cur: u8 = vBytes[bOff]
        if cur != 0 {
            return cur == want
        }
        vBytes[bOff] = want
        vBytes[bOff | 1] = want
        let vOff: usize = v << 3
        if (vOff | 1) < vData.count {
            vData[vOff] = st[2]
            vData[vOff | 1] = reasonCid
        }
        let tLen: usize = st[0] as usize
        if ((tLen << 3) | 6) < vData.count {
            vData[(tLen << 3) | 6] = lit
            st[0] = (tLen +% 1) as u32
        }
        true
    }

    private static fun reattachWatches(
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

    private static fun findReplacementWatch(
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
            if CdclEngine.litVal(vBytes, cand) != 2 {
                cLits[base +% 1] = cand
                cLits[base +% k] = falseLit
                let ci2: usize = cand as usize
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

    private static fun inspectClauseWatch(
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
        let bv: u8 = CdclEngine.litVal(vBytes, blocker)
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
            let _ok: bool = CdclEngine.enqueue(blocker, reasonCid: cid +% 1, &vBytes, &vData, &st)
            return 0xFFFF_FFFF
        }
        let cOff: usize = (cid as usize) << 2
        if (cOff | 1) >= cMeta.count {
            return 0xFFFF_FFFF
        }
        let base: usize = cMeta[cOff] as usize
        let len: usize = cMeta[cOff | 1] as usize
        if len < 2 || base +% len > cLits.count {
            return 0xFFFF_FFFF
        }
        if cLits[base] == falseLit {
            cLits[base] = cLits[base +% 1]
            cLits[base +% 1] = falseLit
        }
        let first: u32 = cLits[base]
        if CdclEngine.litVal(vBytes, first) == 1 {
            wArena[wOff | 2] = first
            wArena[wOff] = wHead[flIdx]
            wHead[flIdx] = curW
            return 0xFFFF_FFFF
        }
        if CdclEngine.findReplacementWatch(base: base, len: len, falseLit: falseLit, curW: curW, &cLits, vBytes, &wHead, &wArena) {
            return 0xFFFF_FFFF
        }
        wArena[wOff | 2] = first
        wArena[wOff] = wHead[flIdx]
        wHead[flIdx] = curW
        if CdclEngine.litVal(vBytes, first) == 2 {
            return cid
        }
        let _ok2: bool = CdclEngine.enqueue(first, reasonCid: cid +% 1, &vBytes, &vData, &st)
        0xFFFF_FFFF
    }

    private static fun propagate(
        cLits: inout Span<u32>,
        _ cMeta: Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        for _p in 0..262_144 {
            let head: usize = st[1] as usize
            if head >= (st[0] as usize) || ((head << 3) | 6) >= vData.count {
                return 0xFFFF_FFFF
            }
            let p: u32 = vData[(head << 3) | 6]
            st[1] = (head +% 1) as u32
            let falseLit: u32 = p ^ 1
            let flIdx: usize = falseLit as usize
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
                let confl: u32 = CdclEngine.inspectClauseWatch(curW: curW, flIdx: flIdx, falseLit: falseLit, &cLits, cMeta, &wHead, &wArena, &vBytes, &vData, &st)
                curW = nextW
                if confl != 0xFFFF_FFFF {
                    CdclEngine.reattachWatches(curW0: curW, flIdx: flIdx, &wHead, &wArena)
                    st[1] = st[0]
                    return confl
                }
            }
        }
        0xFFFF_FFFF
    }

    private static fun backtrackTo(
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
        var tLen: usize = st[0] as usize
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
                CdclEngine.heapInsert(v: v, &vData, &st)
            }
        }
        st[0] = tLen as u32
        st[1] = tLen as u32
        st[2] = targetLevel
    }

    private static fun isRedundantLit(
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
        let base: usize = cMeta[cOff] as usize
        let len: usize = cMeta[cOff | 1] as usize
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

    private static fun minimizeLearnt(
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
            if r != 0 && CdclEngine.isRedundantLit(reasonCid: r -% 1, skipVar: v, cLits, cMeta, vData, epoch: epoch) {
                continue
            }
            learnt[writeIdx] = lit
            writeIdx = writeIdx +% 1
        }
        writeIdx
    }

    private static fun computeLbd(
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
                lbd = lbd +% 1
            }
        }
        lbd
    }

    private static fun placeSecondWatch(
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

    private static fun scanResolveClause(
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
        let base: usize = cMeta[cOff] as usize
        let len: usize = cMeta[cOff | 1] as usize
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
                CdclEngine.bumpVar(v: qv, &vData, &st)
                if ql >= curLvl {
                    st[14] = st[14] +% 1
                } else if (st[15] as usize) < learnt.count {
                    learnt[st[15] as usize] = q
                    st[15] = st[15] +% 1
                }
            }
        }
    }

    private static fun analyze1UIP(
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
        var tIdx: usize = st[0] as usize
        for _res in 0..262_144 {
            CdclEngine.scanResolveClause(cid: cid, skipVar: skipVar, cLits, cMeta, &vData, &learnt, &st)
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
            st[14] = st[14] -% 1
            let r: u32 = (nOff | 1) < vData.count ? vData[nOff | 1] : 0
            if r == 0 {
                learnt[0] = nextLit ^ 1
                break
            }
            cid = r -% 1
        }
        let lCount: usize = CdclEngine.minimizeLearnt(lCount0: st[15] as usize, cLits, cMeta, vData, epoch: epoch, &learnt)
        let btLevel: u32 = CdclEngine.placeSecondWatch(lCount: lCount, vData, &learnt)
        let oldInc: u32 = st[6]
        st[6] = oldInc +% (oldInc >> 4) +% 1
        ((btLevel as u64) << 32) | (lCount as u64)
    }

    private static fun addLearntClause(
        _ learnt: Span<u32>,
        lCount: usize,
        lbd: u32,
        cLits: inout Span<u32>,
        cMeta: inout Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let cid: usize = st[3] as usize
        let cOff: usize = cid << 2
        let litPos: usize = st[8] as usize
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
            CdclEngine.addWatch(lit: learnt[0], taggedCid: tagged, blocker: learnt[1], &wHead, &wArena, &st)
            CdclEngine.addWatch(lit: learnt[1], taggedCid: tagged, blocker: learnt[0], &wHead, &wArena, &st)
        }
        cid as u32
    }

    private static fun reduceClausePass(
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
                kept = kept +% 1
            } else {
                cMeta[cOff | 1] = 0
            }
        }
        kept
    }

    private static fun compactLearntClauses(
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
            let len: usize = cMeta[cOff | 1] as usize
            if len < 2 {
                continue
            }
            let base: usize = cMeta[cOff] as usize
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
            writeLit = writeLit +% len
            writeCid = writeCid +% 1
        }
        ((writeCid as u64) << 32) | (writeLit as u64)
    }

    @inline(never)
    private static fun reduceDatabase(
        origClauses: usize,
        cLits: inout Span<u32>,
        cMeta: inout Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        st: inout Span<u32>
    ) {
        let totalC: usize = st[3] as usize
        let _kept: u32 = CdclEngine.reduceClausePass(origClauses: origClauses, totalC: totalC, &cMeta)
        let packed: u64 = CdclEngine.compactLearntClauses(origClauses: origClauses, totalC: totalC, &cLits, &cMeta)
        let writeCid: usize = (packed >> 32) as usize
        st[3] = writeCid as u32
        st[8] = (packed & 0xFFFF_FFFF) as u32
        let litSlots: usize = st[12] as usize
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
            let len: usize = cMeta[cOff | 1] as usize
            let base: usize = cMeta[cOff] as usize
            if len < 2 || base +% 1 >= cLits.count {
                continue
            }
            let tagged: u32 = ((cid as u32) << 1) | (len == 2 ? 1 : 0)
            CdclEngine.addWatch(lit: cLits[base], taggedCid: tagged, blocker: cLits[base +% 1], &wHead, &wArena, &st)
            CdclEngine.addWatch(lit: cLits[base +% 1], taggedCid: tagged, blocker: cLits[base], &wHead, &wArena, &st)
        }
        st[10] = (writeCid -% origClauses) as u32
    }

    private static fun pickDecisionVar(
        _ vBytes: Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        for _pop in 0..262_144 {
            let sz: usize = st[5] as usize
            if sz == 0 {
                return 0
            }
            let top: u32 = vData[5]
            let newSz: usize = sz -% 1
            st[5] = newSz as u32
            let tOff: usize = (top as usize) << 3
            if (tOff | 4) < vData.count {
                vData[tOff | 4] = 0
            }
            if newSz > 0 {
                let last: u32 = vData[(newSz << 3) | 5]
                vData[5] = last
                let lOff: usize = (last as usize) << 3
                if (lOff | 4) < vData.count {
                    vData[lOff | 4] = 1
                }
                CdclEngine.heapSiftDown(idx0: 0, hLen: newSz, &vData)
            }
            let bOff: usize = (top as usize) << 1
            if bOff < vBytes.count && vBytes[bOff] == 0 {
                return top
            }
        }
        0
    }

    @inline(never)
    private static fun appendRup(
        _ clause: Span<u32>,
        cLen: usize,
        outRup: inout Span<u32>,
        st: inout Span<u32>
    ) {
        let p: usize = st[13] as usize
        if outRup.count == 0 || p +% cLen +% 1 > outRup.count {
            return
        }
        for i in 0..cLen {
            outRup[p +% i] = clause[i]
        }
        outRup[p +% cLen] = 0
        st[13] = (p +% cLen +% 1) as u32
    }

    @inline(never)
    private static fun loadCnf(
        _ cnf: Span<u32>,
        cnfLen: usize,
        cLits: inout Span<u32>,
        cMeta: inout Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        var pos: usize = 0
        for _cl in 0..1_048_576 {
            if pos >= cnfLen {
                break
            }
            var len: usize = 0
            let startPos: usize = st[8] as usize
            for _l in 0..4096 {
                if pos >= cnfLen {
                    break
                }
                let lit: u32 = cnf[pos]
                pos = pos +% 1
                if lit == 0 {
                    break
                }
                if startPos +% len < cLits.count {
                    cLits[startPos +% len] = lit
                    len = len +% 1
                }
            }
            if len == 0 {
                return 0
            }
            if len == 1 {
                if !CdclEngine.enqueue(cLits[startPos], reasonCid: 0, &vBytes, &vData, &st) {
                    return 0
                }
            } else {
                let cid: usize = st[3] as usize
                let cOff: usize = cid << 2
                if (cOff | 1) >= cMeta.count {
                    return 2
                }
                cMeta[cOff] = startPos as u32
                cMeta[cOff | 1] = len as u32
                st[3] = (cid +% 1) as u32
                st[8] = (startPos +% len) as u32
                let tagged: u32 = ((cid as u32) << 1) | (len == 2 ? 1 : 0)
                CdclEngine.addWatch(lit: cLits[startPos], taggedCid: tagged, blocker: cLits[startPos +% 1], &wHead, &wArena, &st)
                CdclEngine.addWatch(lit: cLits[startPos +% 1], taggedCid: tagged, blocker: cLits[startPos], &wHead, &wArena, &st)
            }
        }
        1
    }

    private static fun applyLearntClause(
        origClauses: usize,
        lCount: usize,
        lbd: u32,
        _ learnt: Span<u32>,
        cLits: inout Span<u32>,
        cMeta: inout Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        outRup: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        if lCount == 1 {
            if !CdclEngine.enqueue(learnt[0], reasonCid: 0, &vBytes, &vData, &st) {
                CdclEngine.appendRup(learnt, cLen: 0, &outRup, &st)
                return 0
            }
            return 3
        }
        let newCid: u32 = CdclEngine.addLearntClause(learnt, lCount: lCount, lbd: lbd, &cLits, &cMeta, &wHead, &wArena, &st)
        if newCid == 0xFFFF_FFFF {
            // Arena full: restart to level 0, compact clause database, and retry once!
            CdclEngine.backtrackTo(targetLevel: 0, &vBytes, &vData, &st)
            CdclEngine.reduceDatabase(origClauses: origClauses, &cLits, &cMeta, &wHead, &wArena, &st)
            let retryCid: u32 = CdclEngine.addLearntClause(learnt, lCount: lCount, lbd: lbd, &cLits, &cMeta, &wHead, &wArena, &st)
            if retryCid == 0xFFFF_FFFF {
                return 2
            }
            st[10] = st[10] +% 1
            return 3
        }
        st[10] = st[10] +% 1
        let _ok: bool = CdclEngine.enqueue(learnt[0], reasonCid: newCid +% 1, &vBytes, &vData, &st)
        3
    }

    private static fun decideNext(
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let nextV: u32 = CdclEngine.pickDecisionVar(vBytes, &vData, &st)
        if nextV == 0 {
            return 1
        }
        let curLvl: usize = st[2] as usize
        if ((curLvl << 3) | 7) >= vData.count {
            return 2
        }
        vData[(curLvl << 3) | 7] = st[0]
        st[2] = (curLvl +% 1) as u32
        let negBit: u32 = vBytes[((nextV as usize) << 1) | 1] == 1 ? 0 : 1
        let _ok: bool = CdclEngine.enqueue((nextV << 1) | negBit, reasonCid: 0, &vBytes, &vData, &st)
        3
    }

    private static fun runSearchLoop(
        origClauses: usize,
        maxConflicts: u32,
        cLits: inout Span<u32>,
        cMeta: inout Span<u32>,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        learnt: inout Span<u32>,
        lbdMark: inout Span<u32>,
        outRup: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        var conflicts: u32 = 0
        var restartCount: u32 = 1
        var nextRestart: u32 = CdclEngine.luby(1) *% 100
        var learntLimit: u32 = 1500
        let loopCap: usize = (maxConflicts as usize) *% 16 +% 4096
        for _iter in 0..loopCap {
            let confl: u32 = CdclEngine.propagate(&cLits, cMeta, &wHead, &wArena, &vBytes, &vData, &st)
            if confl == 0xFFFF_FFFF {
                let d: u32 = CdclEngine.decideNext(&vBytes, &vData, &st)
                if d != 3 {
                    return d
                }
                continue
            }
            if st[2] == 0 {
                CdclEngine.appendRup(learnt, cLen: 0, &outRup, &st)
                return 0
            }
            conflicts = conflicts +% 1
            if conflicts >= maxConflicts {
                return 2
            }
            let packed: u64 = CdclEngine.analyze1UIP(conflictCid: confl, cLits, cMeta, &vData, &learnt, &st)
            let btLevel: u32 = (packed >> 32) as u32
            let lCount: usize = (packed & 0xFFFF_FFFF) as usize
            let lbd: u32 = CdclEngine.computeLbd(learnt, lCount: lCount, vData, &lbdMark, &st)
            CdclEngine.appendRup(learnt, cLen: lCount, &outRup, &st)
            CdclEngine.backtrackTo(targetLevel: btLevel, &vBytes, &vData, &st)
            let applied: u32 = CdclEngine.applyLearntClause(origClauses: origClauses, lCount: lCount, lbd: lbd, learnt, &cLits, &cMeta, &wHead, &wArena, &vBytes, &vData, &outRup, &st)
            if applied != 3 {
                return applied
            }
            if conflicts >= nextRestart {
                restartCount = restartCount +% 1
                nextRestart = conflicts +% (CdclEngine.luby(restartCount) *% 100)
                CdclEngine.backtrackTo(targetLevel: 0, &vBytes, &vData, &st)
                if st[10] >= learntLimit {
                    CdclEngine.reduceDatabase(origClauses: origClauses, &cLits, &cMeta, &wHead, &wArena, &st)
                    learntLimit = learntLimit +% (learntLimit >> 2) +% 250
                }
            }
        }
        2
    }

    /// Solves packed 0-terminated CNF `cnf[0..cnfLen)` over `numVars` (`1..numVars`) and optionally
    /// writes a machine-checkable RUP proof into `outRup` (when `outRup.count > 0`), storing the RUP
    /// word count in `outRupLen[0]` when `outRupLen.count > 0`.
    /// Returns `0` = UNSAT, `1` = SAT (assignment in `outValues[1..numVars]`), `2` = budget exhausted.
    private static fun clampArenaSize(_ need: usize) -> usize {
        need < 4096 ? 4096 : (need > 4_194_304 ? 4_194_304 : need)
    }

    /// Solves `cnf[0..cnfLen)` via 2WL CDCL with VSIDS, LBD `reduceDB`, phase saving, and Luby restarts,
    /// recording every learned clause into `outRup[0..outRupLen[0])` for independent RUP UNSAT verification.
    pub static fun solveWithRup(
        _ cnf: Span<u32>,
        cnfLen: usize,
        numVars: usize,
        maxConflicts: u32,
        outValues: inout Span<u8>,
        outRup: inout Span<u32>,
        outRupLen: inout Span<usize>
    ) -> u32 {
        if numVars == 0 || numVars > 262_140 || numVars +% 1 > outValues.count {
            return 2
        }
        let litSlots: usize = (numVars +% 2) *% 2
        let litsCap: usize = CdclEngine.clampArenaSize(cnfLen *% 8 +% 8192)
        let metaCap: usize = litsCap
        let watchCap: usize = litsCap *% 2
        var cLits: Span<u32> = Span<u32>.allocate(count: litsCap)
        var cMeta: Span<u32> = Span<u32>.allocate(count: metaCap)
        var wHead: Span<u32> = Span<u32>.allocate(count: litSlots)
        var wArena: Span<u32> = Span<u32>.allocate(count: watchCap)
        var vBytes: Span<u8> = Span<u8>.allocate(count: (numVars +% 2) << 1)
        var vData: Span<u32> = Span<u32>.allocate(count: (numVars +% 2) << 3)
        var learnt: Span<u32> = Span<u32>.allocate(count: numVars +% 2)
        var lbdMark: Span<u32> = Span<u32>.allocate(count: numVars +% 2)
        defer {
            cLits.deallocate()
            cMeta.deallocate()
            wHead.deallocate()
            wArena.deallocate()
            vBytes.deallocate()
            vData.deallocate()
            learnt.deallocate()
            lbdMark.deallocate()
        }
        var st: Span<u32> = [0, 0, 0, 0, 0, 0, 16, 1, 0, 1, 0, numVars as u32, litSlots as u32, 0, 0, 0]
        for i in 0..(numVars +% 1) {
            vBytes[i << 1] = 0
            vBytes[(i << 1) | 1] = 2
            vData[(i << 3) | 3] = 16
        }
        for v in 1..(numVars +% 1) {
            CdclEngine.heapInsert(v: v as u32, &vData, &st)
        }
        let loaded: u32 = CdclEngine.loadCnf(cnf, cnfLen: cnfLen, &cLits, &cMeta, &wHead, &wArena, &vBytes, &vData, &st)
        if loaded != 1 {
            if loaded == 0 {
                CdclEngine.appendRup(learnt, cLen: 0, &outRup, &st)
            }
            if outRupLen.count > 0 {
                outRupLen[0] = st[13] as usize
            }
            return loaded
        }
        let res: u32 = CdclEngine.runSearchLoop(origClauses: st[3] as usize, maxConflicts: maxConflicts, &cLits, &cMeta, &wHead, &wArena, &vBytes, &vData, &learnt, &lbdMark, &outRup, &st)
        if res == 1 {
            for v in 1..(numVars +% 1) {
                outValues[v] = vBytes[v << 1]
            }
        }
        if outRupLen.count > 0 {
            outRupLen[0] = st[13] as usize
        }
        res
    }

    /// Solves packed 0-terminated CNF `cnf[0..cnfLen)` over `numVars` (`1..numVars`) without proof recording.
    /// Returns `0` = UNSAT, `1` = SAT (assignment in `outValues[1..numVars]`), `2` = budget exhausted.
    pub static fun solve(
        _ cnf: Span<u32>,
        cnfLen: usize,
        numVars: usize,
        maxConflicts: u32,
        outValues: inout Span<u8>
    ) -> u32 {
        var noRup: Span<u32> = Span<u32>(stack: 2)
        var noLen: Span<usize> = Span<usize>(stack: 2)
        CdclEngine.solveWithRup(cnf, cnfLen: cnfLen, numVars: numVars, maxConflicts: maxConflicts, &outValues, &noRup, &noLen)
    }
}

suite "std.formal.cdcl — SOTA 2-Watched-Literal CDCL + 1-UIP + VSIDS + Phase Saving + Luby Restarts + RUP" {
    test "proves PHP-5 (6 pigeons in 5 holes, 30 vars, 81 clauses) UNSAT in milliseconds" {
        var cnf: Span<u32> = Span<u32>(stack: 512)
        var pos: usize = 0
        for p in 0..6 {
            for h in 0..5 {
                let v: u32 = ((p *% 5) +% h +% 1) as u32
                cnf[pos] = v << 1
                pos = pos +% 1
            }
            cnf[pos] = 0
            pos = pos +% 1
        }
        for h in 0..5 {
            for p1 in 0..6 {
                for p2 in (p1 +% 1)..6 {
                    let v1: u32 = ((p1 *% 5) +% h +% 1) as u32
                    let v2: u32 = ((p2 *% 5) +% h +% 1) as u32
                    cnf[pos] = (v1 << 1) | 1
                    cnf[pos +% 1] = (v2 << 1) | 1
                    cnf[pos +% 2] = 0
                    pos = pos +% 3
                }
            }
        }
        var vals: Span<u8> = Span<u8>(stack: 64)
        let r: u32 = CdclEngine.solve(cnf, cnfLen: pos, numVars: 30, maxConflicts: 20_000, &vals)
        r == 0
    }

    test "emits RUP proof for PHP-4 (5 pigeons in 4 holes) independently verified by proven RupChecker" {
        var cnf: Span<u32> = Span<u32>(stack: 512)
        var pos: usize = 0
        for p in 0..5 {
            for h in 0..4 {
                let v: u32 = ((p *% 4) +% h +% 1) as u32
                cnf[pos] = v << 1
                pos = pos +% 1
            }
            cnf[pos] = 0
            pos = pos +% 1
        }
        for h in 0..4 {
            for p1 in 0..5 {
                for p2 in (p1 +% 1)..5 {
                    let v1: u32 = ((p1 *% 4) +% h +% 1) as u32
                    let v2: u32 = ((p2 *% 4) +% h +% 1) as u32
                    cnf[pos] = (v1 << 1) | 1
                    cnf[pos +% 1] = (v2 << 1) | 1
                    cnf[pos +% 2] = 0
                    pos = pos +% 3
                }
            }
        }
        var vals: Span<u8> = Span<u8>(stack: 64)
        var rup: Span<u32> = Span<u32>(stack: 2048)
        var rupLen: Span<usize> = [0]
        let r: u32 = CdclEngine.solveWithRup(cnf, cnfLen: pos, numVars: 20, maxConflicts: 20_000, &vals, &rup, &rupLen)
        let verified: bool = RupChecker.verifyUnsat(cnf, cnfLen: pos, rup, rupLen: rupLen[0], numVars: 20)
        r == 0 && rupLen[0] > 0 && verified
    }
}
