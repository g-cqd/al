// style:disable:file lint file_length -- Pure-al GenMC/TruSt axiomatic RC11 & ARMv8 weak-memory model checker with built-in litmus suite.

/// Pure-`al` GenMC / TruSt stateless axiomatic model checker for RC11 and ARMv8 weak-memory programs.
///
/// Explores all consistent execution graphs `(po, rf, co, fr, hb)` over multi-threaded `load`, `store`,
/// `fence`, and atomic `rmw` events, checking:
/// 1. **No-Thin-Air:** `po ∪ rf` acyclic (eliminates out-of-thin-air values such as `LB` `(1, 1)`).
/// 2. **Synchronizes-With & Happens-Before:** `release`/`acquire` pairs, release/acquire fences, and
///    happens-before `hb = (po ∪ sw)+` acyclicity.
/// 3. **Per-Location Coherence:** `CoWW`, `CoWR`, `CoRW`, `CoRR`, plus **RMW Atomicity**
///    (`¬∃ w': rf(rmw) <co w' <co rmw`).
/// 4. **RC11 `seq_cst` & ARMv8 RCsc/RCpc:** `(hb|_sc ∪ co|_sc ∪ fr|_sc)+` acyclicity across `seq_cst`
///    events and `F_sc` fences (distinguishing ARMv8.4 `stlr`/`ldar` RCsc from `ldapr` RCpc).
safe mod al.std.formal.weak_memory

/// Stateless axiomatic RC11 / ARMv8 weak-memory execution-graph explorer.
///
/// Flat event encoding (`6` `u32` words per event in `events[0 .. numEvents * 6)`):
/// - `[0]`: `tid` (`0..15`, thread index in program order)
/// - `[1]`: `kind` (`0` = load, `1` = store, `2` = fence, `3` = rmw)
/// - `[2]`: `loc` (`0..15`, shared location ID; ignored for `fence`)
/// - `[3]`: `ord` (`0` = relaxed, `1` = acquire, `2` = release, `3` = acqRel, `4` = seqCst, `5` = armLdapr RCpc)
/// - `[4]`: `val` (store/rmw write value)
/// - `[5]`: `reg` (destination register index `0..15` for load/rmw)
pub struct WeakMemoryChecker: Sendable {
    /// Ordering constant: `relaxed` (`0`).
    pub static fun ordRelaxed() -> u32 { 0 }
    /// Ordering constant: `acquire` (`1`).
    pub static fun ordAcquire() -> u32 { 1 }
    /// Ordering constant: `release` (`2`).
    pub static fun ordRelease() -> u32 { 2 }
    /// Ordering constant: `acqRel` (`3`).
    pub static fun ordAcqRel() -> u32 { 3 }
    /// Ordering constant: `seqCst` (`4`).
    pub static fun ordSeqCst() -> u32 { 4 }
    /// Ordering constant: ARMv8.3 `ldapr` RCpc acquire (`5` — acquires without SC ordering against `stlr`).
    pub static fun ordArmLdapr() -> u32 { 5 }

    /// Event kind: atomic load (`0`).
    pub static fun kindLoad() -> u32 { 0 }
    /// Event kind: atomic store (`1`).
    pub static fun kindStore() -> u32 { 1 }
    /// Event kind: memory fence (`2`).
    pub static fun kindFence() -> u32 { 2 }
    /// Event kind: atomic read-modify-write / CAS (`3`).
    pub static fun kindRmw() -> u32 { 3 }

    private static fun hasAcquire(_ ord: u32) -> bool { ord == 1 || ord == 3 || ord == 4 || ord == 5 }
    private static fun hasRelease(_ ord: u32) -> bool { ord == 2 || ord == 3 || ord == 4 }
    private static fun isRead(_ kind: u32) -> bool { kind == 0 || kind == 3 }
    private static fun isWrite(_ kind: u32) -> bool { kind == 1 || kind == 3 }
    private static fun isScEvent(_ ev: Span<u32>, idx: usize) -> bool { ev[idx *% 6 +% 3] == 4 }

    private static fun closureAcyclic(mat: inout Span<u8>, n: usize) -> bool {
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
            let okOrd: bool = wantRelease ? WeakMemoryChecker.hasRelease(ord) : WeakMemoryChecker.hasAcquire(ord)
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

    private static fun buildPoRfAndHb(
        _ ev: Span<u32>,
        n: usize,
        _ rf: Span<u32>,
        poRf: inout Span<u8>,
        hb: inout Span<u8>
    ) -> bool {
        WeakMemoryChecker.addPoEdges(ev, n: n, &poRf, &hb)
        for r in 0..n {
            if !WeakMemoryChecker.isRead(ev[r *% 6 +% 1]) {
                continue
            }
            let w: usize = rf[r] as usize
            if w >= n {
                return false
            }
            poRf[w *% n +% r] = 1
            let wRel: bool = WeakMemoryChecker.hasRelease(ev[w *% 6 +% 3])
                || WeakMemoryChecker.hasAdjacentFence(ev, n: n, idx: w, before: true, wantRelease: true)
            let rAcq: bool = WeakMemoryChecker.hasAcquire(ev[r *% 6 +% 3])
                || WeakMemoryChecker.hasAdjacentFence(ev, n: n, idx: r, before: false, wantRelease: false)
            if wRel && rAcq {
                hb[w *% n +% r] = 1
            }
        }
        WeakMemoryChecker.closureAcyclic(&poRf, n: n) && WeakMemoryChecker.closureAcyclic(&hb, n: n)
    }

    private static fun checkCoWW(
        _ ev: Span<u32>,
        n: usize,
        _ coRank: Span<u32>,
        _ hb: Span<u8>,
        coMat: inout Span<u8>
    ) -> bool {
        for w1 in 0..n {
            if !WeakMemoryChecker.isWrite(ev[w1 *% 6 +% 1]) {
                continue
            }
            let loc: u32 = ev[w1 *% 6 +% 2]
            let r1: u32 = coRank[w1]
            for w2 in 0..n {
                if w1 == w2 || !WeakMemoryChecker.isWrite(ev[w2 *% 6 +% 1]) || ev[w2 *% 6 +% 2] != loc {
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
            if r2 != r && WeakMemoryChecker.isRead(ev[r2 *% 6 +% 1]) && ev[r2 *% 6 +% 2] == loc && hb[r *% n +% r2] != 0 {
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
            if !WeakMemoryChecker.isWrite(ev[w2 *% 6 +% 1]) || ev[w2 *% 6 +% 2] != loc {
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
        WeakMemoryChecker.checkCoRR(ev, n: n, r: r, loc: loc, rwRank: rwRank, rf, coRank, hb)
    }

    private static fun checkCoherenceAndFr(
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
        if !WeakMemoryChecker.checkCoWW(ev, n: n, coRank, hb, &coMat) {
            return false
        }
        for r in 0..n {
            if WeakMemoryChecker.isRead(ev[r *% 6 +% 1])
                && !WeakMemoryChecker.checkReadCoherence(ev, n: n, r: r, rf, coRank, hb, &frMat) {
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
            let scI: bool = WeakMemoryChecker.isScEvent(ev, idx: i)
            for j in 0..n {
                if i == j {
                    continue
                }
                let directSc: bool = scI && WeakMemoryChecker.isScEvent(ev, idx: j)
                    && (hb[i *% n +% j] != 0 || coMat[i *% n +% j] != 0 || frMat[i *% n +% j] != 0)
                if directSc || WeakMemoryChecker.hasScFenceBetween(ev, a: i, b: j) {
                    scMat[i *% n +% j] = 1
                }
            }
        }
    }

    private static fun checkSeqCstAcyclic(
        _ ev: Span<u32>,
        n: usize,
        _ hb: Span<u8>,
        _ coMat: Span<u8>,
        _ frMat: Span<u8>,
        scMat: inout Span<u8>
    ) -> bool {
        WeakMemoryChecker.addDirectScEdges(ev, n: n, hb, coMat, frMat, &scMat)
        for f1 in 0..n {
            if ev[f1 *% 6 +% 1] != 2 || ev[f1 *% 6 +% 3] != 4 {
                continue
            }
            for f2 in 0..n {
                if f1 != f2 && WeakMemoryChecker.isScEvent(ev, idx: f2) {
                    WeakMemoryChecker.liftFencePair(hb, coMat, frMat, n: n, f1: f1, f2: f2, &scMat)
                }
            }
        }
        WeakMemoryChecker.closureAcyclic(&scMat, n: n)
    }

    private static fun extractOutcomeRow(
        _ ev: Span<u32>,
        n: usize,
        _ rf: Span<u32>,
        numRegs: usize,
        cur: inout Span<u32>
    ) {
        for r in 0..numRegs {
            cur[r] = 0
        }
        for i in 0..n {
            if WeakMemoryChecker.isRead(ev[i *% 6 +% 1]) {
                let reg: usize = ev[i *% 6 +% 5] as usize
                let w: usize = rf[i] as usize
                if reg < numRegs && w < n {
                    cur[reg] = ev[w *% 6 +% 4]
                }
            }
        }
    }

    private static fun recordOutcome(
        _ ev: Span<u32>,
        n: usize,
        _ rf: Span<u32>,
        numRegs: usize,
        outOutcomes: inout Span<u32>,
        outStats: inout Span<u32>
    ) {
        if numRegs == 0 || numRegs > 16 {
            return
        }
        var cur: Span<u32> = Span<u32>(stack: 16)
        WeakMemoryChecker.extractOutcomeRow(ev, n: n, rf, numRegs: numRegs, &cur)
        let uniq: usize = outStats[1] as usize
        for u in 0..uniq {
            let base: usize = u *% numRegs
            var same: bool = true
            for r in 0..numRegs {
                if base +% r >= outOutcomes.count || outOutcomes[base +% r] != cur[r] {
                    same = false
                    break
                }
            }
            if same {
                return
            }
        }
        let dst: usize = uniq *% numRegs
        if dst +% numRegs <= outOutcomes.count {
            for r in 0..numRegs {
                outOutcomes[dst +% r] = cur[r]
            }
            outStats[1] = (uniq +% 1) as u32
        }
    }

    private static fun nextPermutation(arr: inout Span<u32>, len: usize) -> bool {
        if len <= 1 {
            return false
        }
        var i: usize = len -% 2
        var found: bool = false
        for _s in 0..16 {
            if arr[i] < arr[i +% 1] {
                found = true
                break
            }
            if i == 0 {
                break
            }
            i = i -% 1
        }
        if !found {
            return false
        }
        var j: usize = len -% 1
        for _s2 in 0..16 {
            if arr[j] > arr[i] {
                break
            }
            j = j -% 1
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
            lo = lo +% 1
            hi = hi -% 1
        }
        true
    }

    private static fun advanceCoOdometer(
        numLocs: usize,
        _ locCnt: Span<usize>,
        perms: inout Span<u32>
    ) -> bool {
        var slice: Span<u32> = Span<u32>(stack: 8)
        for loc in 0..numLocs {
            let cnt: usize = locCnt[loc]
            for k in 0..cnt {
                slice[k] = perms[loc *% 8 +% k]
            }
            if WeakMemoryChecker.nextPermutation(&slice, len: cnt) {
                for k in 0..cnt {
                    perms[loc *% 8 +% k] = slice[k]
                }
                return true
            }
            for k in 0..cnt {
                perms[loc *% 8 +% k] = k as u32
            }
        }
        false
    }

    private static fun collectWritesPerLoc(
        _ ev: Span<u32>,
        n: usize,
        numLocs: usize,
        locWrites: inout Span<u32>,
        locCnt: inout Span<usize>,
        perms: inout Span<u32>,
        coRank: inout Span<u32>
    ) {
        for loc in 0..numLocs {
            locCnt[loc] = 0
            coRank[loc] = 0
        }
        for i in numLocs..n {
            if WeakMemoryChecker.isWrite(ev[i *% 6 +% 1]) {
                let loc: usize = ev[i *% 6 +% 2] as usize
                if loc < numLocs && locCnt[loc] < 8 {
                    let c: usize = locCnt[loc]
                    locWrites[loc *% 8 +% c] = i as u32
                    perms[loc *% 8 +% c] = c as u32
                    locCnt[loc] = c +% 1
                }
            }
        }
    }

    private static fun enumerateCoForRf(
        _ ev: Span<u32>,
        n: usize,
        numLocs: usize,
        _ rf: Span<u32>,
        numRegs: usize,
        outOutcomes: inout Span<u32>,
        outStats: inout Span<u32>
    ) {
        var poRf: Span<u8> = Span<u8>(stack: 1024)
        var hb: Span<u8> = Span<u8>(stack: 1024)
        var coMat: Span<u8> = Span<u8>(stack: 1024)
        var frMat: Span<u8> = Span<u8>(stack: 1024)
        var scMat: Span<u8> = Span<u8>(stack: 1024)
        if !WeakMemoryChecker.buildPoRfAndHb(ev, n: n, rf, &poRf, &hb) {
            return
        }
        var locWrites: Span<u32> = Span<u32>(stack: 64)
        var locCnt: Span<usize> = Span<usize>(stack: 8)
        var perms: Span<u32> = Span<u32>(stack: 64)
        var coRank: Span<u32> = Span<u32>(stack: 64)
        WeakMemoryChecker.collectWritesPerLoc(ev, n: n, numLocs: numLocs, &locWrites, &locCnt, &perms, &coRank)
        for _step in 0..4096 {
            for loc in 0..numLocs {
                for pos in 0..locCnt[loc] {
                    let wIdx: usize = locWrites[loc *% 8 +% (perms[loc *% 8 +% pos] as usize)] as usize
                    coRank[wIdx] = (pos +% 1) as u32
                }
            }
            if WeakMemoryChecker.checkCoherenceAndFr(ev, n: n, rf, coRank, hb, &coMat, &frMat)
                && WeakMemoryChecker.checkSeqCstAcyclic(ev, n: n, hb, coMat, frMat, &scMat) {
                outStats[0] = outStats[0] +% 1
                WeakMemoryChecker.recordOutcome(ev, n: n, rf, numRegs: numRegs, &outOutcomes, &outStats)
            }
            if !WeakMemoryChecker.advanceCoOdometer(numLocs: numLocs, locCnt, &perms) {
                break
            }
        }
    }

    private static fun buildEventTable(
        _ events: Span<u32>,
        numEvents: usize,
        numLocs: usize,
        ev: inout Span<u32>
    ) {
        for loc in 0..numLocs {
            let o: usize = loc *% 6
            ev[o] = 0xFFFF_FFFF
            ev[o +% 1] = 1
            ev[o +% 2] = loc as u32
            ev[o +% 3] = 0
            ev[o +% 4] = 0
            ev[o +% 5] = 0
        }
        for i in 0..numEvents {
            let dst: usize = (numLocs +% i) *% 6
            let src: usize = i *% 6
            for f in 0..6 {
                ev[dst +% f] = events[src +% f]
            }
        }
    }

    private static fun collectReadsAndCands(
        _ ev: Span<u32>,
        n: usize,
        numLocs: usize,
        reads: inout Span<u32>,
        cands: inout Span<u32>,
        candCnt: inout Span<usize>
    ) -> usize {
        for loc in 0..numLocs {
            candCnt[loc] = 0
        }
        var readCnt: usize = 0
        for i in 0..n {
            if WeakMemoryChecker.isWrite(ev[i *% 6 +% 1]) {
                let loc: usize = ev[i *% 6 +% 2] as usize
                if loc < numLocs && candCnt[loc] < 16 {
                    cands[loc *% 16 +% candCnt[loc]] = i as u32
                    candCnt[loc] = candCnt[loc] +% 1
                }
            }
            if WeakMemoryChecker.isRead(ev[i *% 6 +% 1]) && readCnt < 32 {
                reads[readCnt] = i as u32
                readCnt = readCnt +% 1
            }
        }
        readCnt
    }

    private static fun advanceRfChoice(
        _ ev: Span<u32>,
        _ reads: Span<u32>,
        readCnt: usize,
        _ candCnt: Span<usize>,
        rfChoice: inout Span<usize>
    ) -> bool {
        for k in 0..readCnt {
            let loc: usize = ev[(reads[k] as usize) *% 6 +% 2] as usize
            if rfChoice[k] +% 1 < candCnt[loc] {
                rfChoice[k] = rfChoice[k] +% 1
                return true
            }
            rfChoice[k] = 0
        }
        false
    }

    private static fun isValidExploreInput(
        _ events: Span<u32>,
        numEvents: usize,
        numLocs: usize,
        numRegs: usize,
        _ outStats: Span<u32>
    ) -> bool {
        outStats.count >= 2 && numLocs > 0 && numLocs <= 8 && numRegs <= 16 && numEvents <= 24 && numEvents *% 6 <= events.count
    }

    /// Explores all consistent RC11 / ARMv8 execution graphs of `events[0 .. numEvents * 6)`.
    ///
    /// - `numLocs`: number of shared memory locations (`1..8`)
    /// - `numRegs`: number of observation registers (`1..16`)
    /// - `outOutcomes`: receives packed distinct outcomes (`outStats[1]` rows × `numRegs` `u32` values)
    /// - `outStats` (`count >= 2`): receives `[consistentExecutions, uniqueOutcomes]`
    /// Returns `0` on success, `1` on invalid input limits.
    pub static fun explore(
        _ events: Span<u32>,
        numEvents: usize,
        numLocs: usize,
        numRegs: usize,
        outOutcomes: inout Span<u32>,
        outStats: inout Span<u32>
    ) -> u32 {
        if !WeakMemoryChecker.isValidExploreInput(
            events, numEvents: numEvents, numLocs: numLocs, numRegs: numRegs, outStats
        ) {
            return 1
        }
        outStats[0] = 0
        outStats[1] = 0
        let n: usize = numLocs +% numEvents
        var ev: Span<u32> = Span<u32>(stack: 256)
        WeakMemoryChecker.buildEventTable(events, numEvents: numEvents, numLocs: numLocs, &ev)
        var reads: Span<u32> = Span<u32>(stack: 32)
        var cands: Span<u32> = Span<u32>(stack: 128)
        var candCnt: Span<usize> = Span<usize>(stack: 8)
        let readCnt: usize = WeakMemoryChecker.collectReadsAndCands(ev, n: n, numLocs: numLocs, &reads, &cands, &candCnt)
        var rf: Span<u32> = Span<u32>(stack: 64)
        var rfChoice: Span<usize> = Span<usize>(stack: 32)
        for r in 0..readCnt {
            rfChoice[r] = 0
        }
        for _rfStep in 0..65_536 {
            var selfRf: bool = false
            for k in 0..readCnt {
                let rIdx: usize = reads[k] as usize
                let loc: usize = ev[rIdx *% 6 +% 2] as usize
                let wIdx: u32 = cands[loc *% 16 +% rfChoice[k]]
                selfRf = selfRf || (wIdx as usize) == rIdx
                rf[rIdx] = wIdx
            }
            if !selfRf {
                WeakMemoryChecker.enumerateCoForRf(
                    ev, n: n, numLocs: numLocs, rf, numRegs: numRegs, &outOutcomes, &outStats
                )
            }
            if !WeakMemoryChecker.advanceRfChoice(ev, reads, readCnt: readCnt, candCnt, &rfChoice) {
                break
            }
        }
        0
    }

    /// Checks whether a specific 2-register outcome `(v0, v1)` is present in `outcomes[0 .. count * 2)`.
    pub static fun hasOutcome2(_ outcomes: Span<u32>, count: usize, _ v0: u32, _ v1: u32) -> bool {
        for i in 0..count {
            if i *% 2 +% 1 < outcomes.count && outcomes[i *% 2] == v0 && outcomes[i *% 2 +% 1] == v1 {
                return true
            }
        }
        false
    }
}

/// C-ABI / `CAlBootstrap` entry point delegating directly to [[WeakMemoryChecker.explore]].
pub fun al_weak_memory_explore(
    _ events: Span<u32>,
    numEvents: usize,
    numLocs: usize,
    numRegs: usize,
    outOutcomes: inout Span<u32>,
    outStats: inout Span<u32>
) -> u32 {
    WeakMemoryChecker.explore(
        events, numEvents: numEvents, numLocs: numLocs, numRegs: numRegs, &outOutcomes, &outStats
    )
}

suite "std.formal.weak_memory — RC11 & ARMv8 Axiomatic Weak-Memory Model Checker" {
    test "Store Buffering (SB): relaxed & ARMv8 stlr+ldapr allow (0,0), while seq_cst forbids (0,0)" {
        let sbRlx: Span<u32> = [
            0, 1, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0,
            1, 1, 1, 0, 1, 0, 1, 0, 0, 0, 0, 1
        ]
        let sbSc: Span<u32> = [
            0, 1, 0, 4, 1, 0, 0, 0, 1, 4, 0, 0,
            1, 1, 1, 4, 1, 0, 1, 0, 0, 4, 0, 1
        ]
        let sbRcpc: Span<u32> = [
            0, 1, 0, 4, 1, 0, 0, 0, 1, 5, 0, 0,
            1, 1, 1, 4, 1, 0, 1, 0, 0, 5, 0, 1
        ]
        var outRlx: Span<u32> = Span<u32>(stack: 32)
        var outSc: Span<u32> = Span<u32>(stack: 32)
        var outRcpc: Span<u32> = Span<u32>(stack: 32)
        var stRlx: Span<u32> = [0, 0]
        var stSc: Span<u32> = [0, 0]
        var stRcpc: Span<u32> = [0, 0]
        let _r1: u32 = WeakMemoryChecker.explore(sbRlx, numEvents: 4, numLocs: 2, numRegs: 2, &outRlx, &stRlx)
        let _r2: u32 = WeakMemoryChecker.explore(sbSc, numEvents: 4, numLocs: 2, numRegs: 2, &outSc, &stSc)
        let _r3: u32 = WeakMemoryChecker.explore(sbRcpc, numEvents: 4, numLocs: 2, numRegs: 2, &outRcpc, &stRcpc)
        WeakMemoryChecker.hasOutcome2(outRlx, count: stRlx[1] as usize, 0, 0)
            && WeakMemoryChecker.hasOutcome2(outRcpc, count: stRcpc[1] as usize, 0, 0)
            && !WeakMemoryChecker.hasOutcome2(outSc, count: stSc[1] as usize, 0, 0)
    }

    test "Message Passing (MP): relaxed allows stale (1,0), while release/acquire forbids (1,0)" {
        let mpRlx: Span<u32> = [
            0, 1, 0, 0, 1, 0, 0, 1, 1, 0, 1, 0,
            1, 0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 1
        ]
        let mpRa: Span<u32> = [
            0, 1, 0, 0, 1, 0, 0, 1, 1, 2, 1, 0,
            1, 0, 1, 1, 0, 0, 1, 0, 0, 0, 0, 1
        ]
        var outRlx: Span<u32> = Span<u32>(stack: 32)
        var outRa: Span<u32> = Span<u32>(stack: 32)
        var stRlx: Span<u32> = [0, 0]
        var stRa: Span<u32> = [0, 0]
        let _r1: u32 = WeakMemoryChecker.explore(mpRlx, numEvents: 4, numLocs: 2, numRegs: 2, &outRlx, &stRlx)
        let _r2: u32 = WeakMemoryChecker.explore(mpRa, numEvents: 4, numLocs: 2, numRegs: 2, &outRa, &stRa)
        WeakMemoryChecker.hasOutcome2(outRlx, count: stRlx[1] as usize, 1, 0)
            && !WeakMemoryChecker.hasOutcome2(outRa, count: stRa[1] as usize, 1, 0)
    }

    test "Load Buffering (LB) forbids thin-air (1,1) & RMW Atomicity forbids concurrent double-zero CAS" {
        let lb: Span<u32> = [
            0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 1, 0,
            1, 0, 1, 0, 0, 1, 1, 1, 0, 0, 1, 0
        ]
        let rmw: Span<u32> = [
            0, 3, 0, 0, 1, 0,
            1, 3, 0, 0, 2, 1
        ]
        var outLb: Span<u32> = Span<u32>(stack: 32)
        var outRmw: Span<u32> = Span<u32>(stack: 32)
        var stLb: Span<u32> = [0, 0]
        var stRmw: Span<u32> = [0, 0]
        let _r1: u32 = WeakMemoryChecker.explore(lb, numEvents: 4, numLocs: 2, numRegs: 2, &outLb, &stLb)
        let _r2: u32 = WeakMemoryChecker.explore(rmw, numEvents: 2, numLocs: 1, numRegs: 2, &outRmw, &stRmw)
        !WeakMemoryChecker.hasOutcome2(outLb, count: stLb[1] as usize, 1, 1)
            && !WeakMemoryChecker.hasOutcome2(outRmw, count: stRmw[1] as usize, 0, 0)
            && WeakMemoryChecker.hasOutcome2(outRmw, count: stRmw[1] as usize, 0, 1)
            && WeakMemoryChecker.hasOutcome2(outRmw, count: stRmw[1] as usize, 2, 0)
    }
}
