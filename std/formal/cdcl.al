/// `al` SOTA 2-Watched-Literal CDCL SAT engine with 1-UIP, VSIDS, LBD `reduceDB`, phase saving,
/// Luby restarts, and optional RUP UNSAT proof recording.
///
/// ```al
/// expect(CdclEngine.luby(1) == 1 && CdclEngine.luby(3) == 2 && CdclEngine.luby(7) == 4)
/// let cnf: Span<u32> = [2, 0, 3, 0]
/// var model = Span<u8>(stack: 8)
/// expect(CdclEngine.solve(cnf, cnfLen: 4, numVars: 1, maxConflicts: 100, &model) == 0)
/// ```
proven mod al.std.formal.cdcl

use al.std.formal.cdcl_analyze
use al.std.formal.cdcl_bcp
use al.std.formal.cdcl_heap
use al.std.formal.model_eval
use al.std.formal.rup
use al.std.formal.verdict

/// SOTA 2-Watched-Literal CDCL SAT engine (`solve`, `solveWithRup`, `luby`).
pub struct CdclEngine: Sendable {
    /// Reluctant-doubling Luby restart sequence (1-based: 1, 1, 2, 1, 1, 2, 4, ...).
    pub static fun luby(_ idx: u32) -> u32 { CdclHeap.luby(idx) }

    /// Reads one 0-terminated clause into `cLits[startPos..]` (`out[0]=nextPos, out[1]=len, out[2]=ok`).
    private static fun readClauseIntoLits(
        _ cnf: Span<u32>,
        cnfLen: usize,
        pos0: usize,
        startPos: usize,
        cLits: inout Span<u32>,
        out: inout Span<usize>
    ) {
        var pos: usize = pos0
        var len: usize = 0
        var sawZero = false
        var overflow = false
        for _l in 0..4096 {
            if pos >= cnfLen {
                break
            }
            let lit: u32 = cnf[pos]
            pos +%= 1
            if lit == 0 {
                sawZero = true
                break
            }
            if startPos +% len < cLits.count {
                cLits[startPos +% len] = lit
                len +%= 1
            } else {
                overflow = true
            }
        }
        out[0] = pos
        out[1] = len
        out[2] = (!overflow && sawZero) ? 1 : 0
    }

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
        var clOut = Span<usize>(stack: 3)
        for _cl in 0..1_048_576 {
            if pos >= cnfLen {
                break
            }
            let startPos = st[8] as usize
            CdclEngine.readClauseIntoLits(cnf, cnfLen: cnfLen, pos0: pos, startPos: startPos, &cLits, &clOut)
            pos = clOut[0]
            let len: usize = clOut[1]
            if clOut[2] == 0 {
                return 2
            }
            if len == 0 {
                return 0
            }
            if len == 1 {
                if !CdclHeap.enqueue(cLits[startPos], reasonCid: 0, &vBytes, &vData, &st) {
                    return 0
                }
            } else {
                let cid = st[3] as usize
                let cOff: usize = cid << 2
                if (cOff | 1) >= cMeta.count {
                    return 2
                }
                cMeta[cOff] = startPos as u32
                cMeta[cOff | 1] = len as u32
                st[3] = (cid +% 1) as u32
                st[8] = (startPos +% len) as u32
                let tagged: u32 = ((cid as u32) << 1) | (len == 2 ? 1 : 0)
                CdclHeap.addWatch(lit: cLits[startPos], taggedCid: tagged, blocker: cLits[startPos +% 1], &wHead, &wArena, &st)
                CdclHeap.addWatch(lit: cLits[startPos +% 1], taggedCid: tagged, blocker: cLits[startPos], &wHead, &wArena, &st)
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
            if !CdclHeap.enqueue(learnt[0], reasonCid: 0, &vBytes, &vData, &st) {
                CdclHeap.appendRup(learnt, cLen: 0, &outRup, &st)
                return 0
            }
            return 3
        }
        let newCid: u32 = CdclAnalyze.addLearntClause(learnt, lCount: lCount, lbd: lbd, &cLits, &cMeta, &wHead, &wArena, &st)
        if newCid == 0xFFFF_FFFF {
            // Arena full: restart to level 0, compact clause database, and retry once.
            CdclBcp.backtrackTo(targetLevel: 0, &vBytes, &vData, &st)
            CdclAnalyze.reduceDatabase(origClauses: origClauses, &cLits, &cMeta, &wHead, &wArena, &st)
            let retryCid: u32 = CdclAnalyze.addLearntClause(learnt, lCount: lCount, lbd: lbd, &cLits, &cMeta, &wHead, &wArena, &st)
            if retryCid == 0xFFFF_FFFF {
                return 2
            }
            st[10] +%= 1
            return 3
        }
        st[10] +%= 1
        let _ok: bool = CdclHeap.enqueue(learnt[0], reasonCid: newCid +% 1, &vBytes, &vData, &st)
        3
    }

    private static fun decideNext(
        vBytes: inout Span<u8>,
        vData: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let nextV: u32 = CdclHeap.pickDecisionVar(vBytes, &vData, &st)
        if nextV == 0 {
            return 1
        }
        let curLvl = st[2] as usize
        if ((curLvl << 3) | 7) >= vData.count {
            return 2
        }
        vData[(curLvl << 3) | 7] = st[0]
        st[2] = (curLvl +% 1) as u32
        let negBit: u32 = vBytes[((nextV as usize) << 1) | 1] == 1 ? 0 : 1
        let _ok: bool = CdclHeap.enqueue((nextV << 1) | negBit, reasonCid: 0, &vBytes, &vData, &st)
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
        var nextRestart: u32 = CdclHeap.luby(1) *% 100
        var learntLimit: u32 = 1500
        let loopCap: usize = (maxConflicts as usize) *% 16 +% 4096
        for _iter in 0..loopCap {
            let confl: u32 = CdclBcp.propagate(&cLits, cMeta, &wHead, &wArena, &vBytes, &vData, &st)
            if confl == 0xFFFF_FFFF {
                let d: u32 = CdclEngine.decideNext(&vBytes, &vData, &st)
                if d != 3 {
                    return d
                }
                continue
            }
            if st[2] == 0 {
                CdclHeap.appendRup(learnt, cLen: 0, &outRup, &st)
                return 0
            }
            conflicts +%= 1
            if conflicts >= maxConflicts {
                return 2
            }
            let packed: u64 = CdclAnalyze.analyze1UIP(conflictCid: confl, cLits, cMeta, &vData, &learnt, &st)
            let btLevel = (packed >> 32) as u32
            let lCount = (packed & 0xFFFF_FFFF) as usize
            let lbd: u32 = CdclAnalyze.computeLbd(learnt, lCount: lCount, vData, &lbdMark, &st)
            CdclHeap.appendRup(learnt, cLen: lCount, &outRup, &st)
            CdclBcp.backtrackTo(targetLevel: btLevel, &vBytes, &vData, &st)
            let applied: u32 = CdclEngine.applyLearntClause(origClauses: origClauses, lCount: lCount, lbd: lbd, learnt, &cLits, &cMeta, &wHead, &wArena, &vBytes, &vData, &outRup, &st)
            if applied != 3 {
                return applied
            }
            if conflicts >= nextRestart {
                restartCount +%= 1
                nextRestart = conflicts +% (CdclHeap.luby(restartCount) *% 100)
                CdclBcp.backtrackTo(targetLevel: 0, &vBytes, &vData, &st)
                if st[10] >= learntLimit {
                    CdclAnalyze.reduceDatabase(origClauses: origClauses, &cLits, &cMeta, &wHead, &wArena, &st)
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

    private static fun finalizeSatModel(
        _ cnf: Span<u32>,
        cnfLen: usize,
        numVars: usize,
        _ vBytes: Span<u8>,
        outValues: inout Span<u8>
    ) -> u32 {
        for v in 1..(numVars +% 1) {
            outValues[v] = vBytes[v << 1]
        }
        ModelEvalKernel.verifyCnfModel(cnf, cnfLen: cnfLen, numVars: numVars, outValues).isProven ? 1 : 2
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
        var cLits = Span<u32>(capacity: litsCap)
        var cMeta = Span<u32>(capacity: metaCap)
        var wHead = Span<u32>(capacity: litSlots)
        var wArena = Span<u32>(capacity: watchCap)
        var vBytes = Span<u8>(capacity: (numVars +% 2) << 1)
        var vData = Span<u32>(capacity: (numVars +% 2) << 3)
        var learnt = Span<u32>(capacity: numVars +% 2)
        var lbdMark = Span<u32>(capacity: numVars +% 2)
        var st: Span<u32> = [0, 0, 0, 0, 0, 0, 16, 1, 0, 1, 0, numVars as u32, litSlots as u32, 0, 0, 0]
        for i in 0..(numVars +% 1) {
            vBytes[i << 1] = 0
            vBytes[(i << 1) | 1] = 2
            vData[(i << 3) | 3] = 16
        }
        for v in 1..(numVars +% 1) {
            CdclHeap.heapInsert(v: v as u32, &vData, &st)
        }
        let loaded: u32 = CdclEngine.loadCnf(cnf, cnfLen: cnfLen, &cLits, &cMeta, &wHead, &wArena, &vBytes, &vData, &st)
        if loaded != 1 {
            if loaded == 0 {
                CdclHeap.appendRup(learnt, cLen: 0, &outRup, &st)
            }
            if outRupLen.count > 0 {
                outRupLen[0] = st[13] as usize
            }
            return loaded
        }
        let res: u32 = CdclEngine.runSearchLoop(origClauses: st[3] as usize, maxConflicts: maxConflicts, &cLits, &cMeta, &wHead, &wArena, &vBytes, &vData, &learnt, &lbdMark, &outRup, &st)
        if outRupLen.count > 0 {
            outRupLen[0] = st[13] as usize
        }
        if res == 1 {
            return CdclEngine.finalizeSatModel(cnf, cnfLen: cnfLen, numVars: numVars, vBytes, &outValues)
        }
        res
    }

    /// Sealed 3-state certified SAT/UNSAT wrapper (`ProofVerdict.proven` iff UNSAT is independently
    /// RUP-verified by [[RupChecker]]; `ProofVerdict.refuted` iff SAT model passes [[ModelEvalKernel]]).
    pub static fun solveCertified(
        _ cnf: Span<u32>,
        cnfLen: usize,
        numVars: usize,
        maxConflicts: u32,
        outValues: inout Span<u8>,
        outRup: inout Span<u32>,
        outRupLen: inout Span<usize>
    ) -> ProofVerdict {
        let rc: u32 = CdclEngine.solveWithRup(
            cnf, cnfLen: cnfLen, numVars: numVars, maxConflicts: maxConflicts, &outValues, &outRup, &outRupLen
        )
        if rc == 1 {
            return ProofVerdict.refuted()
        }
        if rc == 0 {
            let rupLen: usize = outRupLen.count > 0 ? outRupLen[0] : 0
            return RupChecker.verifyUnsat(cnf, cnfLen: cnfLen, outRup, rupLen: rupLen, numVars: numVars)
                ? ProofVerdict.proven()
                : ProofVerdict.unknown(.selfCheckFailed)
        }
        ProofVerdict.unknown(.budgetExhausted)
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
        var noRup = Span<u32>(stack: 2)
        var noLen = Span<usize>(stack: 2)
        CdclEngine.solveWithRup(cnf, cnfLen: cnfLen, numVars: numVars, maxConflicts: maxConflicts, &outValues, &noRup, &noLen)
    }
}

suite "std.formal.cdcl — SOTA 2-Watched-Literal CDCL + 1-UIP + VSIDS + Phase Saving + Luby Restarts + RUP" {
    test "proves PHP-5 (6 pigeons in 5 holes, 30 vars, 81 clauses) UNSAT in milliseconds" {
        var cnf = Span<u32>(stack: 512)
        var pos: usize = 0
        for p in 0..6 {
            for h in 0..5 {
                let v = ((p *% 5) +% h +% 1) as u32
                cnf[pos] = v << 1
                pos +%= 1
            }
            cnf[pos] = 0
            pos +%= 1
        }
        for h in 0..5 {
            for p1 in 0..6 {
                for p2 in (p1 +% 1)..6 {
                    let v1 = ((p1 *% 5) +% h +% 1) as u32
                    let v2 = ((p2 *% 5) +% h +% 1) as u32
                    cnf[pos] = (v1 << 1) | 1
                    cnf[pos +% 1] = (v2 << 1) | 1
                    cnf[pos +% 2] = 0
                    pos +%= 3
                }
            }
        }
        var vals = Span<u8>(stack: 64)
        let r: u32 = CdclEngine.solve(cnf, cnfLen: pos, numVars: 30, maxConflicts: 20_000, &vals)
        expect(r == 0)
    }

    test "emits RUP proof for PHP-4 (5 pigeons in 4 holes) independently verified by proven RupChecker" {
        var cnf = Span<u32>(stack: 512)
        var pos: usize = 0
        for p in 0..5 {
            for h in 0..4 {
                let v = ((p *% 4) +% h +% 1) as u32
                cnf[pos] = v << 1
                pos +%= 1
            }
            cnf[pos] = 0
            pos +%= 1
        }
        for h in 0..4 {
            for p1 in 0..5 {
                for p2 in (p1 +% 1)..5 {
                    let v1 = ((p1 *% 4) +% h +% 1) as u32
                    let v2 = ((p2 *% 4) +% h +% 1) as u32
                    cnf[pos] = (v1 << 1) | 1
                    cnf[pos +% 1] = (v2 << 1) | 1
                    cnf[pos +% 2] = 0
                    pos +%= 3
                }
            }
        }
        var vals = Span<u8>(stack: 64)
        var rup = Span<u32>(stack: 2048)
        var rupLen: Span<usize> = [0]
        let r: u32 = CdclEngine.solveWithRup(cnf, cnfLen: pos, numVars: 20, maxConflicts: 20_000, &vals, &rup, &rupLen)
        let verified: bool = RupChecker.verifyUnsat(cnf, cnfLen: pos, rup, rupLen: rupLen[0], numVars: 20)
        expect(r == 0)
        expect(rupLen[0] > 0)
        expect(verified)
    }
}
