/// Exact TLA+ recurrence liveness (`□◇P`) checker with Weak Fairness (`WF`) and Strong Fairness (`SF`).
///
/// Uses iterative Tarjan SCC (`al.std.formal.liveness_scc.LivenessScc`) plus Emerson-Lei strong-fairness
/// sub-SCC pruning so fair bad sub-cycles inside maximal SCCs are always detected accurately.
///
/// ```al
/// let rp: Span<u32> = [0, 2, 3]
/// let ci: Span<u32> = [0, 1, 0]
/// let wfEn: Span<u8> = [1, 0]
/// let wfTk: Span<u8> = [0, 1, 0]
/// var wit: Span<u32> = [0]
/// expect(LivenessChecker.checkFairRecurrence(stateCount: 2, rp, ci, [1, 0], [0, 1], useWf: true, wfEn, wfTk, useSf: false, wfEn, wfTk, &wit) == 0)
/// ```
proven mod al.std.formal.liveness

use al.std.formal.liveness_scc

/// Exact TLA+ liveness (`□◇P`) checker under Weak Fairness (`WF`) and Strong Fairness (`SF`) constraints.
pub struct LivenessChecker: Sendable {
    private static fun sccHasEdge(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ sccId: Span<u32>,
        targetScc: u32
    ) -> bool {
        for u in 0..stateCount {
            if sccId[u] != targetScc {
                continue
            }
            let s0 = rowPtr[u] as usize
            let s1 = rowPtr[u +% 1] as usize
            if s0 > s1 || s1 > colIdx.count {
                continue
            }
            for e in s0..s1 {
                let v = colIdx[e] as usize
                if v < stateCount && sccId[v] == targetScc {
                    return true
                }
            }
        }
        false
    }

    private static fun sccHasTakenEdge(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ sccId: Span<u32>,
        targetScc: u32,
        _ takenEdge: Span<u8>
    ) -> bool {
        for u in 0..stateCount {
            if sccId[u] != targetScc {
                continue
            }
            let s0 = rowPtr[u] as usize
            let s1 = rowPtr[u +% 1] as usize
            if s0 > s1 || s1 > colIdx.count {
                continue
            }
            for e in s0..s1 {
                let v = colIdx[e] as usize
                if v < stateCount && sccId[v] == targetScc && e < takenEdge.count && takenEdge[e] != 0 {
                    return true
                }
            }
        }
        false
    }

    private static fun sccSatisfiesFairness(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ sccId: Span<u32>,
        targetScc: u32,
        isStrong: bool,
        _ enabled: Span<u8>,
        _ takenEdge: Span<u8>
    ) -> bool {
        if LivenessChecker.sccHasTakenEdge(
            stateCount: stateCount, rowPtr, colIdx, sccId, targetScc: targetScc, takenEdge
        ) {
            return true
        }
        var allEnabled = true
        var anyEnabled = false
        for u in 0..stateCount {
            if sccId[u] != targetScc {
                continue
            }
            let en: bool = u < enabled.count && enabled[u] != 0
            anyEnabled = anyEnabled || en
            allEnabled = allEnabled && en
        }
        isStrong ? !anyEnabled : !allEnabled
    }

    private static fun pruneSccStates(
        stateCount: usize,
        _ sccId: Span<u32>,
        targetScc: u32,
        onlyIfEnabled: bool,
        _ sfEnabled: Span<u8>,
        active: inout Span<u8>
    ) -> bool {
        var pruned = false
        for s in 0..stateCount {
            if sccId[s] != targetScc {
                continue
            }
            if !onlyIfEnabled || (s < sfEnabled.count && sfEnabled[s] != 0) {
                active[s] = 0
                pruned = true
            }
        }
        pruned
    }

    private static fun firstSccState(stateCount: usize, _ sccId: Span<u32>, targetScc: u32) -> u32 {
        for s in 0..stateCount {
            if sccId[s] == targetScc {
                return s as u32
            }
        }
        0
    }

    private static fun runFairSccRound(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ sccId: Span<u32>,
        numSccs: u32,
        fairFlags: u32,
        _ wfEnabled: Span<u8>,
        _ wfTakenEdge: Span<u8>,
        _ sfEnabled: Span<u8>,
        _ sfTakenEdge: Span<u8>,
        active: inout Span<u8>,
        outWitness: inout Span<u32>
    ) -> u32 {
        var prunedAny = false
        for sidIdx in 1..((numSccs as usize) +% 1) {
            let sid = sidIdx as u32
            if !LivenessChecker.sccHasEdge(stateCount: stateCount, rowPtr, colIdx, sccId, targetScc: sid) {
                continue
            }
            let wfOk: bool = (fairFlags & 1) == 0 || LivenessChecker.sccSatisfiesFairness(
                stateCount: stateCount, rowPtr, colIdx, sccId, targetScc: sid,
                isStrong: false, wfEnabled, wfTakenEdge
            )
            let sfOk: bool = (fairFlags & 2) == 0 || LivenessChecker.sccSatisfiesFairness(
                stateCount: stateCount, rowPtr, colIdx, sccId, targetScc: sid,
                isStrong: true, sfEnabled, sfTakenEdge
            )
            if wfOk && sfOk {
                if outWitness.count > 0 {
                    outWitness[0] = LivenessChecker.firstSccState(stateCount: stateCount, sccId, targetScc: sid)
                }
                return 1
            }
            let didPrune: bool = LivenessChecker.pruneSccStates(
                stateCount: stateCount, sccId, targetScc: sid, onlyIfEnabled: !sfOk, sfEnabled, &active
            )
            prunedAny = prunedAny || didPrune
        }
        prunedAny ? 2 : 0
    }

    private static fun isValidInput(stateCount: usize, _ rowPtr: Span<u32>, _ goodMask: Span<u8>) -> bool {
        stateCount > 0 && stateCount <= 1_048_576 && stateCount < rowPtr.count && stateCount <= goodMask.count
    }

    /// Exact Emerson-Lei fair-SCC checker for TLA+ recurrence `□◇goodMask` under optional Weak Fairness
    /// (`WF`, `useWf`) and Strong Fairness (`SF`, `useSf`), scaling up to `1_048_576` states.
    ///
    /// Returns `0` = **PROVEN LIVE**, `1` = **FAIR LASSO COUNTEREXAMPLE FOUND** (witness in `outWitness[0]`).
    pub static fun checkFairRecurrence(
        stateCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ initMask: Span<u8>,
        _ goodMask: Span<u8>,
        useWf: bool,
        _ wfEnabled: Span<u8>,
        _ wfTakenEdge: Span<u8>,
        useSf: bool,
        _ sfEnabled: Span<u8>,
        _ sfTakenEdge: Span<u8>,
        outWitness: inout Span<u32>
    ) -> u32 {
        if !LivenessChecker.isValidInput(stateCount: stateCount, rowPtr, goodMask) {
            return 2
        }
        if outWitness.count > 0 {
            outWitness[0] = 0
        }
        var reach = Span<u8>(capacity: stateCount +% 2)
        var sccId = Span<u32>(capacity: stateCount +% 2)
        var active = Span<u8>(capacity: stateCount +% 2)
        LivenessScc.markReachable(stateCount: stateCount, rowPtr, colIdx, initMask, &reach)
        for s in 0..stateCount {
            active[s] = (reach[s] != 0 && goodMask[s] == 0) ? 1 : 0
        }
        let fairFlags: u32 = (useWf ? 1 : 0) | (useSf ? 2 : 0)
        let maxRounds: usize = stateCount +% 2
        for _round in 0..maxRounds {
            let numSccs: u32 = LivenessScc.computeActiveSccs(
                stateCount: stateCount, rowPtr, colIdx, active, &sccId
            )
            let res: u32 = LivenessChecker.runFairSccRound(
                stateCount: stateCount, rowPtr, colIdx, sccId, numSccs: numSccs,
                fairFlags: fairFlags, wfEnabled, wfTakenEdge, sfEnabled, sfTakenEdge,
                &active, &outWitness
            )
            if res != 2 {
                return res
            }
        }
        0
    }
}

suite "std.formal.liveness — TLA+ Emerson-Lei WF/SF Liveness Checker" {
    test "distinguishes unfair stuttering, WF, SF & Emerson-Lei sub-SCC pruning" {
        let rowPtr: Span<u32> = [0, 2, 4, 5]
        let colIdx: Span<u32> = [0, 1, 0, 2, 0]
        let initMask: Span<u8> = [1, 0, 0]
        let goodMask: Span<u8> = [0, 0, 1]
        let enterEn: Span<u8> = [0, 1, 0]
        let enterTk: Span<u8> = [0, 0, 0, 1, 0]
        let tryEn: Span<u8> = [1, 0, 0]
        let tryTk: Span<u8> = [0, 1, 0, 0, 0]
        let emptyMask: Span<u8> = [0, 0, 0, 0, 0]
        var wit: Span<u32> = [0]
        let rNone: u32 = LivenessChecker.checkFairRecurrence(
            stateCount: 3, rowPtr, colIdx, initMask, goodMask,
            useWf: false, emptyMask, emptyMask, useSf: false, emptyMask, emptyMask, &wit
        )
        let rWf: u32 = LivenessChecker.checkFairRecurrence(
            stateCount: 3, rowPtr, colIdx, initMask, goodMask,
            useWf: true, enterEn, enterTk, useSf: false, emptyMask, emptyMask, &wit
        )
        let rSf: u32 = LivenessChecker.checkFairRecurrence(
            stateCount: 3, rowPtr, colIdx, initMask, goodMask,
            useWf: true, tryEn, tryTk, useSf: true, enterEn, enterTk, &wit
        )
        let rSfOnly: u32 = LivenessChecker.checkFairRecurrence(
            stateCount: 3, rowPtr, colIdx, initMask, goodMask,
            useWf: false, emptyMask, emptyMask, useSf: true, enterEn, enterTk, &wit
        )
        expect(rNone == 1)
        expect(rWf == 1)
        expect(rSf == 0)
        expect(rSfOnly == 1)
        expect(wit[0] == 0)
    }
}
