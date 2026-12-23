/// Pure-`al` VSIDS binary max-heap, Luby sequence, trail enqueue & RUP recorder for [[CdclEngine]].
///
/// ```al
/// expect(CdclHeap.luby(1) == 1 && CdclHeap.luby(2) == 1 && CdclHeap.luby(3) == 2)
/// var outRup = Span<u32>(stack: 8)
/// var st = Span<u32>(stack: 16)
/// CdclHeap.appendRup([2, 5], cLen: 2, &outRup, &st)
/// expect(st[13] == 3 && outRup[0] == 2 && outRup[1] == 5 && outRup[2] == 0)
/// ```
proven mod al.std.formal.cdcl_heap

/// VSIDS decision heap, trail enqueueing, phase-saving picker, and RUP trace writer for 2WL CDCL.
pub struct CdclHeap: Sendable {
    /// Public fun `luby`.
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
            k +%= 1
            size = (size << 1) +% 1
        }
        for _step in 0..32 {
            if size == i {
                let sh: u32 = k > 1 && k <= 31 ? (k -% 1) : 0
                return 1 << sh
            }
            let half: u32 = (size -% 1) >> 1
            if i > half {
                i -%= half
            }
            size = half
            if k <= 1 {
                break
            }
            k -%= 1
        }
        1
    }

    /// Public fun `litVal`.
    pub static fun litVal(_ vBytes: Span<u8>, _ lit: u32) -> u8 {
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

    /// Public fun `addWatch`.
    pub static fun addWatch(
        lit: u32,
        taggedCid: u32,
        blocker: u32,
        wHead: inout Span<u32>,
        wArena: inout Span<u32>,
        st: inout Span<u32>
    ) {
        let wi = st[4] as usize
        let wOff: usize = wi << 2
        let li = lit as usize
        if wOff +% 3 >= wArena.count || li >= wHead.count {
            return
        }
        wArena[wOff] = wHead[li]
        wArena[wOff | 1] = taggedCid
        wArena[wOff | 2] = blocker
        wHead[li] = (wi +% 1) as u32
        st[4] = (wi +% 1) as u32
    }

    /// Public fun `heapSiftUp`.
    pub static fun heapSiftUp(idx0: usize, vData: inout Span<u32>) {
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

    /// Public fun `heapBestChild`.
    pub static fun heapBestChild(i: usize, hLen: usize, _ vData: Span<u32>) -> usize {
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

    /// Public fun `heapSiftDown`.
    pub static fun heapSiftDown(idx0: usize, hLen: usize, vData: inout Span<u32>) {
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
            let best: usize = CdclHeap.heapBestChild(i: i, hLen: hLen, vData)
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

    /// Public fun `heapInsert`.
    pub static fun heapInsert(v: u32, vData: inout Span<u32>, st: inout Span<u32>) {
        let vOff: usize = (v as usize) << 3
        if (vOff | 4) >= vData.count || vData[vOff | 4] != 0 {
            return
        }
        let sz = st[5] as usize
        if ((sz << 3) | 5) >= vData.count {
            return
        }
        vData[(sz << 3) | 5] = v
        vData[vOff | 4] = (sz +% 1) as u32
        st[5] = (sz +% 1) as u32
        CdclHeap.heapSiftUp(idx0: sz, &vData)
    }

    /// Public fun `bumpVar`.
    pub static fun bumpVar(v: u32, vData: inout Span<u32>, st: inout Span<u32>) {
        let vOff: usize = (v as usize) << 3
        if (vOff | 4) >= vData.count {
            return
        }
        let inc: u32 = st[6]
        let nv: u32 = vData[vOff | 3] +% inc
        vData[vOff | 3] = nv
        if nv >= 0x4000_0000 {
            let numVars = st[11] as usize
            for i in 1..(numVars +% 1) {
                let off: usize = (i << 3) | 3
                if off < vData.count {
                    vData[off] >>= 12
                }
            }
            st[6] = (inc >> 12) == 0 ? 1 : (inc >> 12)
        }
        let hp: u32 = vData[vOff | 4]
        if hp != 0 {
            CdclHeap.heapSiftUp(idx0: (hp -% 1) as usize, &vData)
        }
    }

    /// Public fun `enqueue`.
    pub static fun enqueue(
        lit: u32,
        reasonCid: u32,
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> bool {
        let v = (lit >> 1) as usize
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
        let tLen = st[0] as usize
        if ((tLen << 3) | 6) < vData.count {
            vData[(tLen << 3) | 6] = lit
            st[0] = (tLen +% 1) as u32
        }
        true
    }

    /// Public fun `pickDecisionVar`.
    pub static fun pickDecisionVar(
        _ vBytes: Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        for _pop in 0..262_144 {
            let sz = st[5] as usize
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
                CdclHeap.heapSiftDown(idx0: 0, hLen: newSz, &vData)
            }
            let bOff: usize = (top as usize) << 1
            if bOff < vBytes.count && vBytes[bOff] == 0 {
                return top
            }
        }
        0
    }

    /// Appends a learned clause to `outRup` if recording is enabled.
    @inline(never)
    pub static fun appendRup(
        _ clause: Span<u32>,
        cLen: usize,
        outRup: inout Span<u32>,
        st: inout Span<u32>
    ) {
        let p = st[13] as usize
        if outRup.count == 0 || p +% cLen +% 1 > outRup.count {
            return
        }
        for i in 0..cLen {
            outRup[p +% i] = clause[i]
        }
        outRup[p +% cLen] = 0
        st[13] = (p +% cLen +% 1) as u32
    }
}

suite "CdclHeap Trail Assignment & RUP Clause Recording" {
    test "appendRup serializes learned clauses with zero-terminator and advances cursor" {
        var clause: Span<u32> = [2, 5, 8]
        var outRup = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 16)
        CdclHeap.appendRup(clause, cLen: 3, &outRup, &st)
        expect(st[13] == 4)
        expect(outRup[0] == 2 && outRup[1] == 5 && outRup[2] == 8 && outRup[3] == 0)
    }
}
