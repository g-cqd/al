/// Formally verified pure-`al` strictly linear `O(|proof|)` LRAT UNSAT proof verifier (`proven`, `no_alloc`, `no_recursion`).
///
/// Unlike RUP checking (`O(|proof| * |clauses|)`), LRAT carries explicit clause-ID hint chains so every
/// derived clause and the final empty clause `⊥` are verified in strictly linear `O(|proof|)` time,
/// with support for clause deletion steps (`0xFFFF_FFFE`) and full `CRIT-03`/`CRIT-06` forgery hardening.
proven mod al.std.formal.lrat

use al.std.formal.lrat_ops

/// Strictly linear-time `O(|proof|)` LRAT proof checker (`proven`, `no_alloc`, `no_recursion`).
pub struct LratChecker: Sendable {
    /// Sentinel tag marking a clause-deletion step in the packed LRAT proof stream.
    pub static fun deleteTag() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 0xFFFF_FFFE
    } {
        0xFFFF_FFFE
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
        requires proofLen <= 1_000_000 && from <= proofLen && trailLen.count >= 1 && info.count >= 3
        ensures result >= from && result <= proofLen
    } {
        info[0] = 0
        info[1] = 0
        info[2] = 0
        var p: usize = from
        for _k in 0..4096 invariant p >= from && p <= proofLen {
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
        requires proofLen <= 1_000_000 && trailLen.count >= 1 && outStatus.count >= 2
        ensures result <= proofLen
    } {
        outStatus[0] = 0
        outStatus[1] = 0
        var p: usize = from
        for _h in 0..4096 {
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
        requires proofLen <= 1_000_000
        ensures result <= proofLen
    } {
        var p: usize = from
        for _d in 0..4096 {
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
        requires cnf.count <= 1_000_000 && cnfCursor <= 1_000_000
        requires litStart <= litEnd && litEnd <= 1_000_000 && litEnd <= proof.count
    } {
        let len: usize = litEnd -% litStart
        if newCid == 0 || newCid >= offsets.count || cnfCursor +% len +% 1 > cnf.count {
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
        requires cnf.count <= 1_000_000 && litStart <= litEnd && litEnd <= 1_000_000 && litEnd <= proof.count
        requires stepState.count >= 2 && stepState[1] <= 1_000_000
        ensures stepState[1] <= 1_000_000
    } {
        if isTaut {
            return true
        }
        let nxt: usize = LratChecker.appendClause(
            &cnf, &offsets, cnfCursor: stepState[1], newCid: tag as usize,
            proof, litStart: litStart, litEnd: litEnd
        )
        if nxt == 0xFFFF_FFFF || nxt > 1_000_000 {
            return false
        }
        stepState[1] = nxt
        true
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
        requires cnf.count <= 1_000_000 && proofLen <= 1_000_000 && proofLen <= proof.count
        requires trailLen.count >= 1 && stepState.count >= 2 && stepState[0] <= proofLen && stepState[1] <= 1_000_000
        ensures stepState[0] <= proofLen && stepState[1] <= 1_000_000
    } {
        let pi0: usize = stepState[0]
        if pi0 >= proofLen {
            return 0
        }
        let tag: u32 = proof[pi0]
        if tag == LratChecker.deleteTag() {
            stepState[0] = LratChecker.runDeleteStep(&offsets, proof, proofLen: proofLen, from: pi0 +% 1)
            return 1
        }
        var info: Span<u32> = [0, 0, 0]
        var hStatus: Span<u32> = [0, 0]
        let litStart: usize = pi0 +% 1
        let mark: u32 = trailLen[0]
        let litEnd: usize = LratChecker.assumeNegatedClause(
            proof, proofLen: proofLen, from: litStart, numVars: numVars, &assign, &trail, &trailLen, &info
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
            &cnf, &offsets, proof, tag: tag, litStart: litStart, litEnd: litEnd,
            isTaut: info[1] != 0, &stepState
        ) {
            stepState[0] = pi0
            return 0
        }
        stepState[0] = hEnd < proofLen ? (hEnd +% 1) : proofLen
        1
    }

    /// Independently verifies an LRAT UNSAT proof in strictly linear `O(|proof|)` time.
    ///
    /// Returns `true` iff every step's explicit hint chain is valid and derives the empty clause `⊥`.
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
        requires cnf.count <= 1_000_000 && origCnfLen <= cnf.count && proofLen <= 1_000_000 && proofLen <= proof.count
    } {
        if numVars == 0 || numVars >= 1024 {
            return false
        }
        if LratOps.indexOriginalCnf(cnf, origCnfLen: origCnfLen, numVars: numVars, &offsets) == 0xFFFF_FFFF {
            return false
        }
        var assign = Span<u8>(stack: 1024)
        var trail = Span<u32>(stack: 1024)
        var trailLen: Span<u32> = [0]
        var stepState: Span<usize> = [0, origCnfLen]
        for _step in 0..proofLen {
            if stepState[0] >= proofLen || stepState[1] > 1_000_000 {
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

    test "rejects empty proof, numVars==0 & proof without empty-clause derivation fail-closed" {
        var cnf: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offsets: Span<u32> = [0, 0, 0, 0]
        let emptyProof: Span<u32> = [0]
        expect(!LratChecker.verifyUnsat(&cnf, origCnfLen: 4, &offsets, emptyProof, proofLen: 0, numVars: 1))
        expect(!LratChecker.verifyUnsat(&cnf, origCnfLen: 4, &offsets, emptyProof, proofLen: 1, numVars: 0))

        // Proof derives a non-empty clause (3: lit 2) without ever deriving the empty clause []
        let incomplete: Span<u32> = [3, 2, 0, 1, 0]
        expect(!LratChecker.verifyUnsat(&cnf, origCnfLen: 4, &offsets, incomplete, proofLen: 5, numVars: 1))
    }
}
