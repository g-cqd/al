/// `al` RC11 / ARMv8 execution-graph relation & axiom checker (`std/formal/weak_memory_axioms.al`).
///
/// Checks no-thin-air (`po ∪ rf` acyclic), happens-before (`hb = (po ∪ sw)+`), per-location
/// coherence (`CoWW`/`CoWR`/`CoRW`/`CoRR`), RMW atomicity, and RC11 `seq_cst` acyclicity.
///
/// ```al
/// expect(WeakMemoryAxioms.hasAcquire(1) && WeakMemoryAxioms.hasRelease(2))
/// var arr: Span<u32> = [0, 1, 2]
/// expect(WeakMemoryAxioms.nextPermutation(&arr, len: 3) && arr[1] == 2 && arr[2] == 1)
/// ```
proven mod al.std.formal.weak_memory_axioms

/// Axiomatic RC11 / ARMv8 consistency predicate helpers for [[WeakMemoryChecker]].
pub struct WeakMemoryAxioms: Sendable {
    /// Returns `true` iff ordering `ord` has acquire semantics (`acquire`, `acqRel`, `seqCst`, `armLdapr`).
    pub static fun hasAcquire(_ ord: u32) -> bool { ord == 1 || ord == 3 || ord == 4 || ord == 5 }
    /// Returns `true` iff ordering `ord` has release semantics (`release`, `acqRel`, `seqCst`).
    pub static fun hasRelease(_ ord: u32) -> bool { ord == 2 || ord == 3 || ord == 4 }
    /// Returns `true` iff event kind reads memory (`load` or `rmw`).
    pub static fun isRead(_ kind: u32) -> bool { kind == 0 || kind == 3 }
    /// Returns `true` iff event kind writes memory (`store` or `rmw`).
    pub static fun isWrite(_ kind: u32) -> bool { kind == 1 || kind == 3 }
    /// Returns `true` iff event `idx` has `seq_cst` ordering (`4`).
    pub static fun isScEvent(_ ev: Span<u32>, idx: usize) -> bool { ev[idx *% 6 +% 3] == 4 }

    /// Computes Floyd-Warshall transitive closure in place; returns `true` iff `mat[n * n]` is acyclic.
    pub static fun closureAcyclic(mat: inout Span<u8>, n: usize) -> bool {
        for k in 0..n {
            let kRow: usize = k *% n
            for i in 0..n {
                if mat[i *% n +% k] == 0 {
                    continue
                }
                let iRow: usize = i *% n
                for j in 0..n {
                    if mat[kRow +% j] != 0 {
                        mat[iRow +% j] = 1
                    }
                }
            }
        }
        for i in 0..n {
            if mat[i *% n +% i] != 0 {
                return false
            }
        }
        true
    }

    private static fun hasAdjacentFence(
        _ ev: Span<u32>,
        n: usize,
        idx: usize,
        before: bool,
        wantRelease: bool
    ) -> bool {
        let tid: u32 = ev[idx *% 6]
        if tid == 0xFFFF_FFFF {
            return false
        }
        for j in 0..n {
            if ev[j *% 6] != tid || ev[j *% 6 +% 1] != 2 {
                continue
            }
            let ord: u32 = ev[j *% 6 +% 3]
            let okOrd: bool = wantRelease ? WeakMemoryAxioms.hasRelease(ord) : WeakMemoryAxioms.hasAcquire(ord)
            if okOrd && ((before && j < idx) || (!before && j > idx)) {
                return true
            }
        }
        false
    }

    private static fun addPoEdges(_ ev: Span<u32>, n: usize, poRf: inout Span<u8>, hb: inout Span<u8>) {
        let nn: usize = n *% n
        for k in 0..nn {
            poRf[k] = 0
            hb[k] = 0
        }
        for i in 0..n {
            let ti: u32 = ev[i *% 6]
            for j in 0..n {
                let tj: u32 = ev[j *% 6]
                if (ti == 0xFFFF_FFFF && tj != 0xFFFF_FFFF) || (ti != 0xFFFF_FFFF && ti == tj && i < j) {
                    poRf[i *% n +% j] = 1
                    hb[i *% n +% j] = 1
                }
            }
        }
    }

    private static fun addSyncFromSource(
        _ ev: Span<u32>,
        n: usize,
        src: usize,
        r: usize,
        hb: inout Span<u8>
    ) {
        if WeakMemoryAxioms.hasAcquire(ev[r *% 6 +% 3]) {
            hb[src *% n +% r] = 1
        }
        let tr: u32 = ev[r *% 6]
        if tr == 0xFFFF_FFFF {
            return
        }
        for f in (r +% 1)..n {
            if ev[f *% 6] == tr && ev[f *% 6 +% 1] == 2 && WeakMemoryAxioms.hasAcquire(ev[f *% 6 +% 3]) {
                hb[src *% n +% f] = 1
            }
        }
    }

    private static fun addSyncEdgesForRf(
        _ ev: Span<u32>,
        n: usize,
        _ rf: Span<u32>,
        w0: usize,
        r: usize,
        hb: inout Span<u8>
    ) {
        // Walk C11/RC11 release sequence through RMW chains (`w_rel -rf-> rmw_rlx* -rf-> r`).
        var w: usize = w0
        for _step in 0..16 {
            if WeakMemoryAxioms.hasRelease(ev[w *% 6 +% 3]) {
                WeakMemoryAxioms.addSyncFromSource(ev, n: n, src: w, r: r, &hb)
            }
            let tw: u32 = ev[w *% 6]
            if tw != 0xFFFF_FFFF {
                for f in 0..w {
                    if ev[f *% 6] == tw && ev[f *% 6 +% 1] == 2 && WeakMemoryAxioms.hasRelease(ev[f *% 6 +% 3]) {
                        WeakMemoryAxioms.addSyncFromSource(ev, n: n, src: f, r: r, &hb)
                    }
                }
            }
            if ev[w *% 6 +% 1] != 3 {
                break
            }
            let prev = rf[w] as usize
            if prev >= n || prev == w {
                break
            }
            w = prev
        }
    }

    /// Builds `po ∪ rf` and `hb = (po ∪ sw)+`; returns `false` on thin-air or `hb` cycle.
    pub static fun buildPoRfAndHb(
        _ ev: Span<u32>,
        n: usize,
        _ rf: Span<u32>,
        poRf: inout Span<u8>,
        hb: inout Span<u8>
    ) -> bool {
        WeakMemoryAxioms.addPoEdges(ev, n: n, &poRf, &hb)
        for r in 0..n {
            if !WeakMemoryAxioms.isRead(ev[r *% 6 +% 1]) {
                continue
            }
            let w = rf[r] as usize
            if w >= n {
                return false
            }
            poRf[w *% n +% r] = 1
            WeakMemoryAxioms.addSyncEdgesForRf(ev, n: n, rf, w0: w, r: r, &hb)
        }
        WeakMemoryAxioms.closureAcyclic(&poRf, n: n) && WeakMemoryAxioms.closureAcyclic(&hb, n: n)
    }

    private static fun checkCoWW(
        _ ev: Span<u32>,
        n: usize,
        _ coRank: Span<u32>,
        _ hb: Span<u8>,
        coMat: inout Span<u8>
    ) -> bool {
        for w1 in 0..n {
            if !WeakMemoryAxioms.isWrite(ev[w1 *% 6 +% 1]) {
                continue
            }
            let loc: u32 = ev[w1 *% 6 +% 2]
            let r1: u32 = coRank[w1]
            for w2 in 0..n {
                if w1 == w2 || !WeakMemoryAxioms.isWrite(ev[w2 *% 6 +% 1]) || ev[w2 *% 6 +% 2] != loc {
                    continue
                }
                if r1 < coRank[w2] {
                    coMat[w1 *% n +% w2] = 1
                    if hb[w2 *% n +% w1] != 0 {
                        return false
                    }
                }
            }
        }
        true
    }

    private static fun checkCoRR(
        _ ev: Span<u32>,
        n: usize,
        r: usize,
        loc: u32,
        rwRank: u32,
        _ rf: Span<u32>,
        _ coRank: Span<u32>,
        _ hb: Span<u8>
    ) -> bool {
        for r2 in 0..n {
            if r2 != r && WeakMemoryAxioms.isRead(ev[r2 *% 6 +% 1]) && ev[r2 *% 6 +% 2] == loc && hb[r *% n +% r2] != 0 {
                if coRank[rf[r2] as usize] < rwRank {
                    return false
                }
            }
        }
        true
    }

    private static fun checkReadCoherence(
        _ ev: Span<u32>,
        n: usize,
        r: usize,
        _ rf: Span<u32>,
        _ coRank: Span<u32>,
        _ hb: Span<u8>,
        frMat: inout Span<u8>
    ) -> bool {
        let loc: u32 = ev[r *% 6 +% 2]
        let rwRank: u32 = coRank[rf[r] as usize]
        if ev[r *% 6 +% 1] == 3 && coRank[r] != rwRank +% 1 {
            return false
        }
        for w2 in 0..n {
            if !WeakMemoryAxioms.isWrite(ev[w2 *% 6 +% 1]) || ev[w2 *% 6 +% 2] != loc {
                continue
            }
            let w2Rank: u32 = coRank[w2]
            if (hb[w2 *% n +% r] != 0 && w2Rank > rwRank) || (hb[r *% n +% w2] != 0 && w2Rank <= rwRank) {
                return false
            }
            if w2Rank > rwRank {
                frMat[r *% n +% w2] = 1
            }
        }
        WeakMemoryAxioms.checkCoRR(ev, n: n, r: r, loc: loc, rwRank: rwRank, rf, coRank, hb)
    }

    /// Checks `CoWW`, `CoWR`, `CoRW`, `CoRR`, RMW atomicity, and populates `coMat` & `frMat`.
    pub static fun checkCoherenceAndFr(
        _ ev: Span<u32>,
        n: usize,
        _ rf: Span<u32>,
        _ coRank: Span<u32>,
        _ hb: Span<u8>,
        coMat: inout Span<u8>,
        frMat: inout Span<u8>
    ) -> bool {
        let nn: usize = n *% n
        for k in 0..nn {
            coMat[k] = 0
            frMat[k] = 0
        }
        if !WeakMemoryAxioms.checkCoWW(ev, n: n, coRank, hb, &coMat) {
            return false
        }
        for r in 0..n {
            if WeakMemoryAxioms.isRead(ev[r *% 6 +% 1])
                && !WeakMemoryAxioms.checkReadCoherence(ev, n: n, r: r, rf, coRank, hb, &frMat) {
                return false
            }
        }
        true
    }

    private static fun hasScFenceBetween(_ ev: Span<u32>, a: usize, b: usize) -> bool {
        let ta: u32 = ev[a *% 6]
        if ta == 0xFFFF_FFFF || ta != ev[b *% 6] || a >= b {
            return false
        }
        for f in (a +% 1)..b {
            if ev[f *% 6] == ta && ev[f *% 6 +% 1] == 2 && ev[f *% 6 +% 3] == 4 {
                return true
            }
        }
        false
    }

    private static fun liftFencePair(
        _ hb: Span<u8>,
        _ coMat: Span<u8>,
        _ frMat: Span<u8>,
        n: usize,
        f1: usize,
        f2: usize,
        scMat: inout Span<u8>
    ) {
        for a in 0..n {
            if hb[a *% n +% f1] == 0 {
                continue
            }
            for b in 0..n {
                if hb[f2 *% n +% b] != 0 && (coMat[a *% n +% b] != 0 || frMat[a *% n +% b] != 0) {
                    scMat[f1 *% n +% f2] = 1
                }
            }
        }
    }

    private static fun addDirectScEdges(
        _ ev: Span<u32>,
        n: usize,
        _ hb: Span<u8>,
        _ coMat: Span<u8>,
        _ frMat: Span<u8>,
        scMat: inout Span<u8>
    ) {
        let nn: usize = n *% n
        for k in 0..nn {
            scMat[k] = 0
        }
        for i in 0..n {
            let scI: bool = WeakMemoryAxioms.isScEvent(ev, idx: i)
            for j in 0..n {
                if i == j {
                    continue
                }
                let directSc: bool = scI && WeakMemoryAxioms.isScEvent(ev, idx: j)
                    && (hb[i *% n +% j] != 0 || coMat[i *% n +% j] != 0 || frMat[i *% n +% j] != 0)
                if directSc || WeakMemoryAxioms.hasScFenceBetween(ev, a: i, b: j) {
                    scMat[i *% n +% j] = 1
                }
            }
        }
    }

    /// Checks RC11 `seq_cst` & `F_sc` acyclicity (excluding ARMv8 `ldapr` RCpc loads).
    pub static fun checkSeqCstAcyclic(
        _ ev: Span<u32>,
        n: usize,
        _ hb: Span<u8>,
        _ coMat: Span<u8>,
        _ frMat: Span<u8>,
        scMat: inout Span<u8>
    ) -> bool {
        WeakMemoryAxioms.addDirectScEdges(ev, n: n, hb, coMat, frMat, &scMat)
        for f1 in 0..n {
            if ev[f1 *% 6 +% 1] != 2 || ev[f1 *% 6 +% 3] != 4 {
                continue
            }
            for f2 in 0..n {
                if f1 != f2 && WeakMemoryAxioms.isScEvent(ev, idx: f2) {
                    WeakMemoryAxioms.liftFencePair(hb, coMat, frMat, n: n, f1: f1, f2: f2, &scMat)
                }
            }
        }
        WeakMemoryAxioms.closureAcyclic(&scMat, n: n)
    }

    /// Lexicographic next permutation on `arr[0..len)`; returns `false` when descending.
    pub static fun nextPermutation(arr: inout Span<u32>, len: usize) -> bool {
        if len <= 1 {
            return false
        }
        var i: usize = len -% 2
        var found = false
        for _s in 0..16 {
            if arr[i] < arr[i +% 1] {
                found = true
                break
            }
            if i == 0 {
                break
            }
            i -%= 1
        }
        if !found {
            return false
        }
        var j: usize = len -% 1
        for _s2 in 0..16 {
            if arr[j] > arr[i] {
                break
            }
            j -%= 1
        }
        let tmp: u32 = arr[i]
        arr[i] = arr[j]
        arr[j] = tmp
        var lo: usize = i +% 1
        var hi: usize = len -% 1
        for _s3 in 0..16 {
            if lo >= hi {
                break
            }
            let t2: u32 = arr[lo]
            arr[lo] = arr[hi]
            arr[hi] = t2
            lo +%= 1
            hi -%= 1
        }
        true
    }
}

suite "WeakMemoryAxioms Permutation Enumeration & Acyclicity" {
    test "nextPermutation enumerates all 6 permutations of [0, 1, 2] in lexicographic order" {
        var arr: Span<u32> = [0, 1, 2]
        var count: u32 = 1
        for _ in 0..10 {
            if !WeakMemoryAxioms.nextPermutation(&arr, len: 3) {
                break
            }
            count +%= 1
        }
        expect(count == 6)
        expect(arr[0] == 2 && arr[1] == 1 && arr[2] == 0)
    }
}
