/// `al` GenMC / TruSt stateless axiomatic model checker for RC11 and ARMv8 weak-memory programs.
///
/// Uses `al.std.formal.weak_memory_axioms.WeakMemoryAxioms` to check every `(rf, co)` execution graph
/// for no-thin-air, happens-before, per-location coherence, RMW atomicity, and RC11 `seq_cst` acyclicity.
///
/// ```al
/// expect(WeakMemoryChecker.ordRelaxed() == 0 && WeakMemoryChecker.ordAcquire() == 1 && WeakMemoryChecker.ordRelease() == 2)
/// ```
proven mod al.std.formal.weak_memory

use al.std.formal.weak_memory_axioms

/// Stateless axiomatic RC11 / ARMv8 weak-memory execution-graph explorer.
pub struct WeakMemoryChecker: Sendable {
    /// Ordering constants (`0`=rlx, `1`=acq, `2`=rel, `3`=acqRel, `4`=sc, `5`=armLdapr) & kinds (`0..3`).
    pub static fun ordRelaxed() -> u32 { 0 }
    /// Acquire ordering (`1`).
    pub static fun ordAcquire() -> u32 { 1 }
    /// Release ordering (`2`).
    pub static fun ordRelease() -> u32 { 2 }
    /// SeqCst ordering (`4`).
    pub static fun ordSeqCst() -> u32 { 4 }
    /// ARMv8.3 `ldapr` RCpc acquire (`5`).
    pub static fun ordArmLdapr() -> u32 { 5 }

    private static fun extractOutcomeRow(_ ev: Span<u32>, n: usize, _ rf: Span<u32>, numRegs: usize, cur: inout Span<u32>) {
        for r in 0..numRegs {
            cur[r] = 0
        }
        for i in 0..n {
            if WeakMemoryAxioms.isRead(ev[i *% 6 +% 1]) {
                let reg = ev[i *% 6 +% 5] as usize
                let w = rf[i] as usize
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
        var cur = Span<u32>(stack: 16)
        WeakMemoryChecker.extractOutcomeRow(ev, n: n, rf, numRegs: numRegs, &cur)
        let uniq = outStats[1] as usize
        for u in 0..uniq {
            let base: usize = u *% numRegs
            var same = true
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

    private static fun advanceCoOdometer(numLocs: usize, _ locCnt: Span<usize>, perms: inout Span<u32>) -> bool {
        var slice = Span<u32>(stack: 8)
        for loc in 0..numLocs {
            let cnt: usize = locCnt[loc]
            for k in 0..cnt {
                slice[k] = perms[loc *% 8 +% k]
            }
            if WeakMemoryAxioms.nextPermutation(&slice, len: cnt) {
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
            if WeakMemoryAxioms.isWrite(ev[i *% 6 +% 1]) {
                let loc = ev[i *% 6 +% 2] as usize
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
        var poRf = Span<u8>(stack: 1024)
        var hb = Span<u8>(stack: 1024)
        var coMat = Span<u8>(stack: 1024)
        var frMat = Span<u8>(stack: 1024)
        var scMat = Span<u8>(stack: 1024)
        if !WeakMemoryAxioms.buildPoRfAndHb(ev, n: n, rf, &poRf, &hb) {
            return
        }
        var locWrites = Span<u32>(stack: 64)
        var locCnt = Span<usize>(stack: 8)
        var perms = Span<u32>(stack: 64)
        var coRank = Span<u32>(stack: 64)
        WeakMemoryChecker.collectWritesPerLoc(ev, n: n, numLocs: numLocs, &locWrites, &locCnt, &perms, &coRank)
        var coComplete = false
        for _step in 0..4096 {
            for loc in 0..numLocs {
                for pos in 0..locCnt[loc] {
                    let wIdx = locWrites[loc *% 8 +% (perms[loc *% 8 +% pos] as usize)] as usize
                    coRank[wIdx] = (pos +% 1) as u32
                }
            }
            if WeakMemoryAxioms.checkCoherenceAndFr(ev, n: n, rf, coRank, hb, &coMat, &frMat)
                && WeakMemoryAxioms.checkSeqCstAcyclic(ev, n: n, hb, coMat, frMat, &scMat) {
                outStats[0] +%= 1
                WeakMemoryChecker.recordOutcome(ev, n: n, rf, numRegs: numRegs, &outOutcomes, &outStats)
            }
            if !WeakMemoryChecker.advanceCoOdometer(numLocs: numLocs, locCnt, &perms) {
                coComplete = true
                break
            }
        }
        if !coComplete && outStats.count >= 3 {
            outStats[2] = 1
        }
    }

    private static fun buildEventTable(_ events: Span<u32>, numEvents: usize, numLocs: usize, ev: inout Span<u32>) {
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
            if WeakMemoryAxioms.isWrite(ev[i *% 6 +% 1]) {
                let loc = ev[i *% 6 +% 2] as usize
                if loc < numLocs && candCnt[loc] < 16 {
                    cands[loc *% 16 +% candCnt[loc]] = i as u32
                    candCnt[loc] +%= 1
                }
            }
            if WeakMemoryAxioms.isRead(ev[i *% 6 +% 1]) && readCnt < 32 {
                reads[readCnt] = i as u32
                readCnt +%= 1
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
            let loc = ev[(reads[k] as usize) *% 6 +% 2] as usize
            if rfChoice[k] +% 1 < candCnt[loc] {
                rfChoice[k] +%= 1
                return true
            }
            rfChoice[k] = 0
        }
        false
    }

    private static fun isValidInput(
        _ events: Span<u32>,
        numEvents: usize,
        numLocs: usize,
        numRegs: usize,
        _ outStats: Span<u32>
    ) -> bool {
        outStats.count >= 2 && numLocs > 0 && numLocs <= 8 && numRegs <= 16 && numEvents <= 24 && numEvents *% 6 <= events.count
    }

    private static fun finishExploreStatus(rfComplete: bool, outStats: inout Span<u32>) -> u32 {
        let coTrunc: bool = outStats.count >= 3 && outStats[2] != 0
        if !rfComplete || coTrunc {
            if outStats.count >= 3 {
                outStats[2] = 1
            }
            return 2
        }
        0
    }

    /// Explores all consistent RC11 / ARMv8 execution graphs of `events[0 .. numEvents * 6)`.
    /// Returns `0` = exhaustive complete, `1` = invalid input, `2` = exploration cap truncated.
    pub static fun explore(
        _ events: Span<u32>,
        numEvents: usize,
        numLocs: usize,
        numRegs: usize,
        outOutcomes: inout Span<u32>,
        outStats: inout Span<u32>
    ) -> u32 {
        if !WeakMemoryChecker.isValidInput(events, numEvents: numEvents, numLocs: numLocs, numRegs: numRegs, outStats) {
            return 1
        }
        outStats[0] = 0
        outStats[1] = 0
        if outStats.count >= 3 {
            outStats[2] = 0
        }
        let n: usize = numLocs +% numEvents
        var ev = Span<u32>(stack: 256)
        WeakMemoryChecker.buildEventTable(events, numEvents: numEvents, numLocs: numLocs, &ev)
        var reads = Span<u32>(stack: 32)
        var cands = Span<u32>(stack: 128)
        var candCnt = Span<usize>(stack: 8)
        let readCnt: usize = WeakMemoryChecker.collectReadsAndCands(ev, n: n, numLocs: numLocs, &reads, &cands, &candCnt)
        var rf = Span<u32>(stack: 64)
        var rfChoice = Span<usize>(stack: 32)
        for r in 0..readCnt {
            rfChoice[r] = 0
        }
        var rfComplete = false
        for _rfStep in 0..65_536 {
            var selfRf = false
            for k in 0..readCnt {
                let rIdx = reads[k] as usize
                let loc = ev[rIdx *% 6 +% 2] as usize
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
                rfComplete = true
                break
            }
        }
        WeakMemoryChecker.finishExploreStatus(rfComplete: rfComplete, &outStats)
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

/// C-ABI / `CAlBootstrap` entry point (`al_weak_memory_explore`) delegating directly to [[WeakMemoryChecker.explore]].
@export("al_weak_memory_explore")
pub fun weakMemoryExploreExport(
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
    test "SB (rlx/RCpc allow 0,0; SC forbids), MP (RA forbids 1,0), LB (no thin-air) & RMW atomicity" {
        let sbRlx: Span<u32> = [0, 1, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 1, 1, 0, 1, 0, 1, 0, 0, 0, 0, 1]
        let sbSc: Span<u32> = [0, 1, 0, 4, 1, 0, 0, 0, 1, 4, 0, 0, 1, 1, 1, 4, 1, 0, 1, 0, 0, 4, 0, 1]
        let sbRcpc: Span<u32> = [0, 1, 0, 4, 1, 0, 0, 0, 1, 5, 0, 0, 1, 1, 1, 4, 1, 0, 1, 0, 0, 5, 0, 1]
        let mpRa: Span<u32> = [0, 1, 0, 0, 1, 0, 0, 1, 1, 2, 1, 0, 1, 0, 1, 1, 0, 0, 1, 0, 0, 0, 0, 1]
        let lb: Span<u32> = [0, 0, 0, 0, 0, 0, 0, 1, 1, 0, 1, 0, 1, 0, 1, 0, 0, 1, 1, 1, 0, 0, 1, 0]
        let rmw: Span<u32> = [0, 3, 0, 0, 1, 0, 1, 3, 0, 0, 2, 1]
        var o1 = Span<u32>(stack: 32)
        var o2 = Span<u32>(stack: 32)
        var o3 = Span<u32>(stack: 32)
        var o4 = Span<u32>(stack: 32)
        var o5 = Span<u32>(stack: 32)
        var o6 = Span<u32>(stack: 32)
        var s1: Span<u32> = [0, 0]
        var s2: Span<u32> = [0, 0]
        var s3: Span<u32> = [0, 0]
        var s4: Span<u32> = [0, 0]
        var s5: Span<u32> = [0, 0]
        var s6: Span<u32> = [0, 0]
        let _r1: u32 = WeakMemoryChecker.explore(sbRlx, numEvents: 4, numLocs: 2, numRegs: 2, &o1, &s1)
        let _r2: u32 = WeakMemoryChecker.explore(sbSc, numEvents: 4, numLocs: 2, numRegs: 2, &o2, &s2)
        let _r3: u32 = WeakMemoryChecker.explore(sbRcpc, numEvents: 4, numLocs: 2, numRegs: 2, &o3, &s3)
        let _r4: u32 = WeakMemoryChecker.explore(mpRa, numEvents: 4, numLocs: 2, numRegs: 2, &o4, &s4)
        let _r5: u32 = WeakMemoryChecker.explore(lb, numEvents: 4, numLocs: 2, numRegs: 2, &o5, &s5)
        let _r6: u32 = WeakMemoryChecker.explore(rmw, numEvents: 2, numLocs: 1, numRegs: 2, &o6, &s6)
        expect(WeakMemoryChecker.hasOutcome2(o1, count: s1[1] as usize, 0, 0))
        expect(!WeakMemoryChecker.hasOutcome2(o2, count: s2[1] as usize, 0, 0))
        expect(WeakMemoryChecker.hasOutcome2(o3, count: s3[1] as usize, 0, 0))
        expect(!WeakMemoryChecker.hasOutcome2(o4, count: s4[1] as usize, 1, 0))
        expect(!WeakMemoryChecker.hasOutcome2(o5, count: s5[1] as usize, 1, 1))
        expect(!WeakMemoryChecker.hasOutcome2(o6, count: s6[1] as usize, 0, 0))
    }
}
