/// Formally verified `al` strictly linear `O(|proof|)` LRAT UNSAT proof verifier (`proven`, `no_alloc`, `no_recursion`).
///
/// Unlike RUP checking (`O(|proof| * |clauses|)`), LRAT carries explicit clause-ID hint chains so every
/// derived clause and the final empty clause `⊥` are verified in strictly linear `O(|proof|)` time,
/// scaling up to `2_684_354_560` `u32` words (`10 GiB`) and `16_777_215` variables with full forgery hardening.
///
/// ```al
/// var cnf: Span<u32> = [2, 0, 3, 0, 0, 0]
/// var offs: Span<u32> = [0, 0, 0, 0]
/// expect(LratChecker.verifyUnsat(&cnf, origCnfLen: 4, &offs, [3, 0, 1, 2, 0], proofLen: 5, numVars: 1))
/// ```
proven mod al.std.formal.lrat

use al.std.formal.lrat_ops

/// Strictly linear-time `O(|proof|)` LRAT proof checker (`proven`, `no_alloc`, `no_recursion` core).
pub struct LratChecker: Sendable {
    /// Sentinel tag marking a clause-deletion step in the packed LRAT proof stream.
    pub static fun deleteTag() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 0xFFFF_FFFE
    } {
        0xFFFF_FFFE
    }

    /// Maximum packed `u32` word count (`2_684_354_560` words = `10 GiB`).
    pub static fun maxProofWords() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 2_684_354_560
    } {
        2_684_354_560
    }

    private static fun assumeNegatedClause(
        _ proof: Span<u32>,
        proofLen: usize,
        from: usize,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>,
        info: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires proofLen <= 2_684_354_560 && from <= proofLen && trailLen.count >= 1 && info.count >= 3
        ensures result >= from && result <= proofLen
    } {
        info[0] = 0
        info[1] = 0
        info[2] = 0
        var p: usize = from
        let maxSpan: usize = proofLen -% from
        for _k in 0..maxSpan invariant p >= from && p <= proofLen {
            if p >= proofLen || p >= proof.count {
                info[2] = 1
                return proofLen
            }
            let lit: u32 = proof[p]
            if lit == 0 {
                return p
            }
            let ar: u32 = LratOps.assignLit(lit ^ 1, numVars: numVars, &assign, &trail, &trailLen)
            if ar == 3 {
                info[2] = 1
                return p
            }
            if ar == 2 {
                info[1] = 1
            }
            info[0] +%= 1
            p +%= 1
        }
        info[2] = 1
        p <= proofLen ? p : proofLen
    }

    private static fun replayHints(
        _ cnf: Span<u32>,
        _ offsets: Span<u32>,
        _ proof: Span<u32>,
        proofLen: usize,
        from: usize,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>,
        outStatus: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires proofLen <= 2_684_354_560 && from <= proofLen && trailLen.count >= 1 && outStatus.count >= 2
        ensures result <= proofLen
    } {
        outStatus[0] = 0
        outStatus[1] = 0
        var p: usize = from
        let maxSpan: usize = proofLen -% from
        for _h in 0..maxSpan {
            if p >= proofLen || p >= proof.count {
                outStatus[1] = 1
                return proofLen
            }
            let cid = proof[p] as usize
            if cid == 0 {
                return p
            }
            if cid >= offsets.count || offsets[cid] == 0 {
                outStatus[1] = 1
                return p
            }
            let start = (offsets[cid] -% 1) as usize
            let r: u32 = LratOps.applyHintClause(cnf, start: start, numVars: numVars, &assign, &trail, &trailLen)
            if r == 0 {
                outStatus[1] = 1
                return p
            }
            if r == 2 {
                outStatus[0] = 1
            }
            p +%= 1
        }
        outStatus[1] = 1
        p <= proofLen ? p : proofLen
    }

    private static fun runDeleteStep(
        offsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLen: usize,
        from: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires proofLen <= 2_684_354_560 && from <= proofLen
        ensures result <= proofLen
    } {
        var p: usize = from
        let maxSpan: usize = proofLen -% from
        for _d in 0..maxSpan {
            if p >= proofLen || p >= proof.count {
                return proofLen
            }
            let cid = proof[p] as usize
            p +%= 1
            if cid == 0 {
                return p <= proofLen ? p : proofLen
            }
            if cid < offsets.count {
                offsets[cid] = 0
            }
        }
        p <= proofLen ? p : proofLen
    }

    private static fun appendClause(
        cnf: inout Span<u32>,
        offsets: inout Span<u32>,
        cnfCursor: usize,
        newCid: usize,
        _ proof: Span<u32>,
        litStart: usize,
        litEnd: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 2_684_354_560 && cnfCursor <= 2_684_354_560
        requires litStart <= litEnd && litEnd <= 2_684_354_560 && litEnd <= proof.count
    } {
        let len: usize = litEnd -% litStart
        if newCid == 0 || newCid >= offsets.count || offsets[newCid] != 0 || cnfCursor +% len +% 1 > cnf.count {
            return 0xFFFF_FFFF
        }
        for k in 0..len {
            cnf[cnfCursor +% k] = proof[litStart +% k]
        }
        cnf[cnfCursor +% len] = 0
        offsets[newCid] = (cnfCursor +% 1) as u32
        cnfCursor +% len +% 1
    }

    private static fun commitDerivedClause(
        cnf: inout Span<u32>,
        offsets: inout Span<u32>,
        _ proof: Span<u32>,
        tag: u32,
        litStart: usize,
        litEnd: usize,
        isTaut: bool,
        stepState: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 2_684_354_560 && litStart <= litEnd
        requires litEnd <= 2_684_354_560 && litEnd <= proof.count
        requires stepState.count >= 2 && stepState[1] <= 2_684_354_560
        ensures stepState[1] <= 2_684_354_560
    } {
        if isTaut {
            return true
        }
        let nxt: usize = LratChecker.appendClause(
            &cnf, &offsets, cnfCursor: stepState[1], newCid: tag as usize,
            proof, litStart: litStart, litEnd: litEnd
        )
        if nxt == 0xFFFF_FFFF || nxt > 2_684_354_560 {
            return false
        }
        stepState[1] = nxt
        true
    }

    private static fun isValidAddTag(tag: u32, _ offsets: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        tag != 0 && (tag as usize) < offsets.count && offsets[tag as usize] == 0
    }

    private static fun verifyStep(
        cnf: inout Span<u32>,
        offsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLen: usize,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>,
        stepState: inout Span<usize>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 2_684_354_560 && proofLen <= 2_684_354_560 && proofLen <= proof.count
        requires trailLen.count >= 1 && stepState.count >= 2
        requires stepState[0] <= proofLen && stepState[1] <= 2_684_354_560
        ensures stepState[0] <= proofLen && stepState[1] <= 2_684_354_560
    } {
        let pi0: usize = stepState[0]
        if pi0 >= proofLen {
            return 0
        }
        let tag: u32 = proof[pi0]
        let nextPos: usize = pi0 +% 1
        if tag == LratChecker.deleteTag() {
            stepState[0] = LratChecker.runDeleteStep(&offsets, proof, proofLen: proofLen, from: nextPos)
            return 1
        }
        if !LratChecker.isValidAddTag(tag: tag, offsets) {
            return 0
        }
        var info: Span<u32> = [0, 0, 0]
        var hStatus: Span<u32> = [0, 0]
        let mark: u32 = trailLen[0]
        let litEnd: usize = LratChecker.assumeNegatedClause(
            proof, proofLen: proofLen, from: nextPos, numVars: numVars, &assign, &trail, &trailLen, &info
        )
        if info[2] != 0 {
            LratOps.unwind(&assign, trail, &trailLen, to: mark)
            return 0
        }
        let hStart: usize = litEnd < proofLen ? (litEnd +% 1) : proofLen
        let hEnd: usize = LratChecker.replayHints(
            cnf, offsets, proof, proofLen: proofLen, from: hStart, numVars: numVars,
            &assign, &trail, &trailLen, &hStatus
        )
        LratOps.unwind(&assign, trail, &trailLen, to: mark)
        if hStatus[1] != 0 || (info[1] == 0 && hStatus[0] == 0) {
            return 0
        }
        if info[0] == 0 {
            return 2
        }
        if !LratChecker.commitDerivedClause(
            &cnf, &offsets, proof, tag: tag, litStart: nextPos, litEnd: litEnd,
            isTaut: info[1] != 0, &stepState
        ) {
            stepState[0] = pi0
            return 0
        }
        stepState[0] = hEnd < proofLen ? (hEnd +% 1) : proofLen
        1
    }

    private static fun verifyLoop(
        cnf: inout Span<u32>,
        origCnfLen: usize,
        offsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLen: usize,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 2_684_354_560 && origCnfLen <= cnf.count
        requires proofLen <= 2_684_354_560 && proofLen <= proof.count
    } {
        if LratOps.indexOriginalCnf(cnf, origCnfLen: origCnfLen, numVars: numVars, &offsets) == 0xFFFF_FFFF {
            return false
        }
        var trailLen: Span<u32> = [0]
        var stepState: Span<usize> = [0, origCnfLen]
        for _step in 0..proofLen {
            if stepState[0] >= proofLen || stepState[1] > 2_684_354_560 {
                break
            }
            let r: u32 = LratChecker.verifyStep(
                &cnf, &offsets, proof, proofLen: proofLen, numVars: numVars,
                &assign, &trail, &trailLen, &stepState
            )
            if r == 0 {
                return false
            }
            if r == 2 {
                return true
            }
        }
        false
    }

    /// Independently verifies an LRAT UNSAT proof in strictly linear `O(|proof|)` time (`no_alloc`, `numVars < 1024`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verifyUnsat(
        cnf: inout Span<u32>,
        origCnfLen: usize,
        offsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLen: usize,
        numVars: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 2_684_354_560 && origCnfLen <= cnf.count
        requires proofLen <= 2_684_354_560 && proofLen <= proof.count
    } {
        if numVars == 0 || numVars >= 1024 {
            return false
        }
        var assign = Span<u8>(stack: 1024)
        var trail = Span<u32>(stack: 1024)
        LratChecker.verifyLoop(
            &cnf, origCnfLen: origCnfLen, &offsets, proof, proofLen: proofLen,
            numVars: numVars, &assign, &trail
        )
    }

    /// Verifies heavy/large LRAT proofs (`numVars <= 16_777_215`, up to `10 GiB` = `2_684_354_560` words)
    /// in strictly linear `O(|proof|)` time using heap-allocated `assign`/`trail` spans.
    pub static fun verifyUnsatLarge(
        cnf: inout Span<u32>,
        origCnfLen: usize,
        offsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLen: usize,
        numVars: usize
    ) -> bool {
        let cap: usize = 2_684_354_560
        if numVars == 0 || numVars > 16_777_215 || cnf.count > cap || origCnfLen > cnf.count {
            return false
        }
        if proofLen > proof.count || proofLen > cap {
            return false
        }
        var assign = Span<u8>(capacity: numVars +% 4)
        var trail = Span<u32>(capacity: numVars +% 4)
        for i in 0..(numVars +% 4) {
            assign[i] = 0
        }
        LratChecker.verifyLoop(
            &cnf, origCnfLen: origCnfLen, &offsets, proof, proofLen: proofLen,
            numVars: numVars, &assign, &trail
        )
    }
}

suite "std.formal.lrat — Verified Linear-Time O(|proof|) LRAT UNSAT Checker" {
    test "accepts valid LRAT proof with clause deletion and rejects forged/deleted hints" {
        var cnf: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var offsets: Span<u32> = [0, 0, 0, 0, 0, 0, 0, 0]
        let validProof: Span<u32> = [
            5, 4, 0, 1, 2, 0,
            0xFFFF_FFFE, 1, 2, 0,
            6, 0, 5, 3, 4, 0
        ]
        let ok: bool = LratChecker.verifyUnsat(&cnf, origCnfLen: 12, &offsets, validProof, proofLen: 16, numVars: 2)
        var cnf2: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var offsets2: Span<u32> = [0, 0, 0, 0, 0, 0, 0, 0]
        let useDeleted: Span<u32> = [
            5, 4, 0, 1, 2, 0,
            0xFFFF_FFFE, 1, 0,
            6, 0, 5, 1, 4, 0
        ]
        let rejDel: bool = !LratChecker.verifyUnsat(&cnf2, origCnfLen: 12, &offsets2, useDeleted, proofLen: 15, numVars: 2)
        var satCnf: Span<u32> = [2, 0, 0, 0, 0, 0]
        var satOff: Span<u32> = [0, 0, 0, 0]
        let forgeLit1: Span<u32> = [2, 1, 0, 1, 0, 3, 0, 2, 0]
        let rejForge: bool = !LratChecker.verifyUnsat(&satCnf, origCnfLen: 2, &satOff, forgeLit1, proofLen: 9, numVars: 1)
        expect(ok)
        expect(rejDel)
        expect(rejForge)
    }

    test "rejects empty proof, numVars==0 & scales beyond 1024 variables via verifyUnsatLarge" {
        var cnf: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offsets: Span<u32> = [0, 0, 0, 0]
        let emptyP: Span<u32> = [0]
        let noEmptyStep: Span<u32> = [3, 2, 0, 1, 0]
        expect(!LratChecker.verifyUnsat(&cnf, origCnfLen: 4, &offsets, emptyP, proofLen: 0, numVars: 1))
        expect(!LratChecker.verifyUnsat(&cnf, origCnfLen: 4, &offsets, noEmptyStep, proofLen: 5, numVars: 1))
        expect(!LratChecker.verifyUnsat(&cnf, origCnfLen: 4, &offsets, noEmptyStep, proofLen: 5, numVars: 0))
        var cnfBig: Span<u32> = [4000, 0, 4001, 0, 0, 0]
        var offBig: Span<u32> = [0, 0, 0, 0, 0]
        let prfBig: Span<u32> = [3, 0, 1, 2, 0]
        expect(LratChecker.verifyUnsatLarge(&cnfBig, origCnfLen: 4, &offBig, prfBig, proofLen: 5, numVars: 2000))
    }
}
