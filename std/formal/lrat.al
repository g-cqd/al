// style:disable:file lint file_length -- Proven O(|proof|) LRAT UNSAT verifier with clause deletion and CRIT-03/06 forgery hardening.

/// Formally verified pure-`al` strictly linear `O(|proof|)` LRAT UNSAT proof verifier (`proven`, `no_alloc`, `no_recursion`).
///
/// Unlike RUP checking (`O(|proof| * |clauses|)`), LRAT carries explicit clause-ID hint chains so every
/// derived clause and the final empty clause `⊥` are verified in strictly linear `O(|proof|)` time,
/// with support for clause deletion steps (`0xFFFF_FFFE`) and full `CRIT-03`/`CRIT-06` forgery hardening.
proven mod al.std.formal.lrat

/// Strictly linear-time `O(|proof|)` LRAT proof checker (`proven`, `no_alloc`, `no_recursion`).
///
/// Encoding conventions:
/// - Literals: `lit = (var << 1) | neg` with `1 <= var <= numVars` (so `lit >= 2` and `(lit >> 1) <= numVars`).
/// - Original clauses: stored 0-terminated in `cnf[0..origCnfLen)` with 1-based clause IDs `1..numOrigClauses`,
///   and `clauseOffsets[cid]` storing the 1-based start index `pos + 1` in `cnf` (`0` = absent/deleted).
/// - LRAT addition step: `[newCid, lit_1, ..., lit_k, 0, hint_1, ..., hint_m, 0]`.
/// - LRAT deletion step: `[0xFFFF_FFFE, delCid_1, ..., delCid_d, 0]`.
pub struct LratChecker: Sendable {
    /// Sentinel tag marking a clause-deletion step in the packed LRAT proof stream.
    pub static fun deleteTag() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 0xFFFF_FFFE
    } {
        0xFFFF_FFFE
    }

    private static fun isValidLit(_ lit: u32, numVars: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let v: usize = (lit >> 1) as usize
        lit >= 2 && v >= 1 && v <= numVars
    }

    private static fun litValue(_ assign: Span<u8>, _ lit: u32) -> u8
    spec { effects no_alloc, no_recursion } {
        let v: usize = (lit >> 1) as usize
        if v >= assign.count {
            return 0
        }
        let val: u8 = assign[v]
        if val == 0 {
            return 0
        }
        let isNeg: bool = (lit & 1) != 0
        let truth: bool = (val == 1 && !isNeg) || (val == 2 && isNeg)
        truth ? 1 : 2
    }

    /// Assigns `lit` true. Returns `0` = already true, `1` = newly assigned, `2` = conflict, `3` = invalid.
    private static fun assignLit(
        _ lit: u32,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires trailLen.count >= 1
    } {
        if !LratChecker.isValidLit(lit, numVars: numVars) {
            return 3
        }
        let v: usize = (lit >> 1) as usize
        if v >= assign.count {
            return 3
        }
        let cur: u8 = LratChecker.litValue(assign, lit)
        if cur == 1 {
            return 0
        }
        if cur == 2 {
            return 2
        }
        let tl: usize = trailLen[0] as usize
        if tl >= trail.count {
            return 3
        }
        assign[v] = (lit & 1) == 0 ? 1 : 2
        trail[tl] = v as u32
        trailLen[0] = (tl +% 1) as u32
        1
    }

    private static fun unwind(
        assign: inout Span<u8>,
        _ trail: Span<u32>,
        trailLen: inout Span<u32>,
        to: u32
    )
    spec {
        effects no_alloc, no_recursion
        requires trailLen.count >= 1
    } {
        let cur: usize = trailLen[0] as usize
        let target: usize = to as usize
        if cur <= target {
            return
        }
        let steps: usize = cur -% target
        for k in 0..steps {
            let idx: usize = cur -% 1 -% k
            if idx < trail.count {
                let v: usize = trail[idx] as usize
                if v < assign.count {
                    assign[v] = 0
                }
            }
        }
        trailLen[0] = to
    }

    /// Evaluates one hinted clause at `cnf[start..)` under `assign`.
    /// Returns `0` = invalid/not-unit, `1` = propagated unit, `2` = conflict (derived empty!).
    private static fun applyHintClause(
        _ cnf: Span<u32>,
        start: usize,
        numVars: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLen: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires trailLen.count >= 1
    } {
        var unassignedCnt: u32 = 0
        var unitLit: u32 = 0
        var pos: usize = start
        for _l in 0..4096 {
            if pos >= cnf.count {
                return 0
            }
            let lit: u32 = cnf[pos]
            pos = pos +% 1
            if lit == 0 {
                break
            }
            let lv: u8 = LratChecker.litValue(assign, lit)
            if lv == 1 {
                return 0
            }
            if lv == 0 {
                unassignedCnt = unassignedCnt +% 1
                unitLit = lit
                if unassignedCnt > 1 {
                    return 0
                }
            }
        }
        if unassignedCnt == 0 {
            return 2
        }
        let ar: u32 = LratChecker.assignLit(unitLit, numVars: numVars, &assign, &trail, &trailLen)
        ar == 1 ? 1 : (ar == 2 ? 2 : 0)
    }

    /// Assumes the negation of the derived clause's literals `proof[from..end)` (0-terminated).
    /// Sets `info = [litCount, isTautology, isInvalid]` and returns the index of the terminating `0`.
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
            let ar: u32 = LratChecker.assignLit(lit ^ 1, numVars: numVars, &assign, &trail, &trailLen)
            if ar == 3 {
                info[2] = 1
                return p
            }
            if ar == 2 {
                info[1] = 1
            }
            info[0] = info[0] +% 1
            p = p +% 1
        }
        info[2] = 1
        p <= proofLen ? p : proofLen
    }

    /// Replays hint clause IDs `proof[from..)` (0-terminated).
    /// Sets `outStatus[0] = 1` iff conflict reached; `outStatus[1] = 1` iff invalid hint encountered.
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
            let cid: usize = proof[p] as usize
            if cid == 0 {
                return p
            }
            if cid >= offsets.count || offsets[cid] == 0 {
                outStatus[1] = 1
                return p
            }
            let start: usize = (offsets[cid] -% 1) as usize
            let r: u32 = LratChecker.applyHintClause(cnf, start: start, numVars: numVars, &assign, &trail, &trailLen)
            if r == 0 {
                outStatus[1] = 1
                return p
            }
            if r == 2 {
                outStatus[0] = 1
            }
            p = p +% 1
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
            let cid: usize = proof[p] as usize
            p = p +% 1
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

    /// Indexes 0-terminated original clauses `cnf[0..origCnfLen)` into `offsets[1..numOrigClauses]`.
    /// Returns the number of indexed original clauses, or `0xFFFF_FFFF` on malformed input.
    pub static fun indexOriginalCnf(
        _ cnf: Span<u32>,
        origCnfLen: usize,
        numVars: usize,
        offsets: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires origCnfLen <= 1_000_000 && origCnfLen <= cnf.count
    } {
        var cid: usize = 0
        var pos: usize = 0
        for _cl in 0..origCnfLen {
            if pos >= origCnfLen {
                return cid
            }
            cid = cid +% 1
            if cid >= offsets.count {
                return 0xFFFF_FFFF
            }
            offsets[cid] = (pos +% 1) as u32
            var foundEnd: bool = false
            for _l in 0..4096 {
                if pos >= origCnfLen {
                    return 0xFFFF_FFFF
                }
                let lit: u32 = cnf[pos]
                pos = pos +% 1
                if lit == 0 {
                    foundEnd = true
                    break
                }
                if !LratChecker.isValidLit(lit, numVars: numVars) {
                    return 0xFFFF_FFFF
                }
            }
            if !foundEnd {
                return 0xFFFF_FFFF
            }
        }
        pos >= origCnfLen ? cid : 0xFFFF_FFFF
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
            LratChecker.unwind(&assign, trail, &trailLen, to: mark)
            return 0
        }
        let hStart: usize = litEnd < proofLen ? (litEnd +% 1) : proofLen
        let hEnd: usize = LratChecker.replayHints(
            cnf, offsets, proof, proofLen: proofLen, from: hStart, numVars: numVars,
            &assign, &trail, &trailLen, &hStatus
        )
        LratChecker.unwind(&assign, trail, &trailLen, to: mark)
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
    /// Fail-closed: rejects invalid literals (`< 2` or `> numVars`), deleted/missing hint IDs,
    /// non-unit hint clauses, tautology truncation, and capacity overflows.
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
        if LratChecker.indexOriginalCnf(cnf, origCnfLen: origCnfLen, numVars: numVars, &offsets) == 0xFFFF_FFFF {
            return false
        }
        var assign: Span<u8> = Span<u8>(stack: 1024)
        var trail: Span<u32> = Span<u32>(stack: 1024)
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
        // Original CNF: (x1|x2), (!x1|x2), (x1|!x2), (!x1|!x2)  [x1=2/3, x2=4/5]
        var cnf: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var offsets: Span<u32> = [0, 0, 0, 0, 0, 0, 0, 0]
        // Proof:
        //   cid 5: [4, 0] via hints [1, 2, 0]  (assuming !x2 makes c1->x1, c2->conflict)
        //   delete cid 1, 2: [0xFFFF_FFFE, 1, 2, 0]
        //   cid 6: [0] via hints [5, 3, 4, 0]  (c5->x2, c3->x1, c4->conflict!)
        let validProof: Span<u32> = [
            5, 4, 0, 1, 2, 0,
            0xFFFF_FFFE, 1, 2, 0,
            6, 0, 5, 3, 4, 0
        ]
        let ok: bool = LratChecker.verifyUnsat(&cnf, origCnfLen: 12, &offsets, validProof, proofLen: 16, numVars: 2)
        // Forged proof tries to reuse deleted cid 1 in step 6 -> MUST BE REJECTED!
        var cnf2: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        var offsets2: Span<u32> = [0, 0, 0, 0, 0, 0, 0, 0]
        let useDeleted: Span<u32> = [
            5, 4, 0, 1, 2, 0,
            0xFFFF_FFFE, 1, 0,
            6, 0, 5, 1, 4, 0
        ]
        let rejDel: bool = !LratChecker.verifyUnsat(&cnf2, origCnfLen: 12, &offsets2, useDeleted, proofLen: 15, numVars: 2)
        // Forged literal `1` on SAT formula -> MUST BE REJECTED!
        var satCnf: Span<u32> = [2, 0, 0, 0, 0, 0]
        var satOff: Span<u32> = [0, 0, 0, 0]
        let forgeLit1: Span<u32> = [2, 1, 0, 1, 0, 3, 0, 2, 0]
        let rejForge: bool = !LratChecker.verifyUnsat(&satCnf, origCnfLen: 2, &satOff, forgeLit1, proofLen: 9, numVars: 1)
        ok && rejDel && rejForge
    }
}
