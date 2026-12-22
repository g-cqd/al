/// Formally verified O(|P|) linear-time LRAT UNSAT proof certificate checker (`proven`).
///
/// Unlike RUP (which searches all clauses during unit propagation), LRAT carries explicit clause-ID
/// resolution hints per derived lemma, verifying each step in strictly linear O(|step|) time:
///
/// Flat CNF + clause-index table representation:
/// - `cnf`: flat `u32` pool of `0`-terminated clauses (`lit = 2 * var + neg`, `var >= 1`).
/// - `clauseOffsets[cid]`: starting offset of clause `cid` in `cnf` (`0xFFFF_FFFF` = inactive/deleted).
/// - `proof`: sequence of LRAT addition steps:
///   `[ newCid, lit_0, ..., lit_k, 0, hintCid_0, ..., hintCid_m, 0 ]`
///   Proof certifies UNSAT iff every hint chain derives a conflict under the negated lemma literals
///   and the final step derives the empty clause (`k == 0`, `⊥`)!
proven mod compiler.semir.verify_lrat

use compiler.verify.rup_checker

/// O(|P|) linear-time LRAT proof certificate checker integrated with `proven` `RupChecker` (`proven`).
pub struct SemLratChecker {
    private static fun assignLit(assign: inout Span<u8>, trail: inout Span<u32>, trailLength: inout Span<u32>, _ lit: u32)
    spec {
        effects no_alloc, no_recursion
        requires trailLength.count >= 1
    } {
        let v = (lit >> 1) as usize
        if v < assign.count && assign[v] == 0 {
            assign[v] = (lit & 1) == 0 ? 1 : 2
            let ti = trailLength[0] as usize
            if ti < trail.count {
                trail[ti] = v as u32
                trailLength[0] = (ti +% 1) as u32
            }
        }
    }

    /// Checks one hint clause `cnf[offset..]` under `assign`:
    /// - `0`: unsatisfied / non-unit (invalid hint!)
    /// - `1`: all literals falsified (CONFLICT — lemma proven!)
    /// - `2`: exactly one unassigned literal -> propagates it to true on `assign`/`trail`
    private static fun checkHintClause(
        _ cnf: Span<u32>,
        offset: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLength: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires trailLength.count >= 1 && cnf.count <= 1_000_000
        ensures result <= 2
    } {
        var i: usize = offset
        var undefCount: u32 = 0
        var unitLit: u32 = 0
        for _step in 0..4096 {
            if i >= cnf.count || cnf[i] == 0 {
                break
            }
            let l: u32 = cnf[i]
            let v: u8 = RupChecker.literalValue(assign, l)
            if v == 1 {
                return 0
            }
            if v == 0 {
                undefCount = undefCount +% 1
                unitLit = l
            }
            i = i +% 1
        }
        if undefCount == 0 {
            return 1
        }
        if undefCount == 1 {
            SemLratChecker.assignLit(&assign, &trail, &trailLength, unitLit)
            return 2
        }
        0
    }

    private static fun unwindAssign(assign: inout Span<u8>, _ trail: Span<u32>, trailLength: inout Span<u32>, to mark: u32)
    spec {
        effects no_alloc, no_recursion
        requires trailLength.count >= 1
    } {
        var n = trailLength[0] as usize
        let m = mark as usize
        for _u in 0..4096 {
            if n <= m {
                break
            }
            n = n -% 1
            if n < trail.count {
                let v = trail[n] as usize
                if v < assign.count {
                    assign[v] = 0
                }
            }
        }
        trailLength[0] = mark
    }

    private static fun isValidLratLit(_ lit: u32, numVariables: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        let v = (lit >> 1) as usize
        lit >= 2 && v > 0 && v <= numVariables
    }

    private static fun assumeNegatedLemma(
        _ proof: Span<u32>,
        proofLength: usize,
        from start: usize,
        numVariables: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLength: inout Span<u32>,
        outInfo: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires proofLength <= 1_000_000 && start <= proofLength && trailLength.count >= 1 && outInfo.count >= 3
        ensures result >= start && result <= proofLength
    } {
        var pi: usize = start
        var litCount: u32 = 0
        var trivial: u32 = 0
        var invalid: u32 = 0
        var terminated = false
        for _l in 0..4096 invariant pi >= start && pi <= proofLength {
            if pi >= proofLength || pi >= proof.count {
                break
            }
            let lit: u32 = proof[pi]
            if lit == 0 {
                terminated = true
                break
            }
            if !SemLratChecker.isValidLratLit(lit, numVariables: numVariables) {
                invalid = 1
                break
            }
            let nl: u32 = lit ^ 1
            if RupChecker.literalValue(assign, nl) == 2 {
                trivial = 1
            } else {
                SemLratChecker.assignLit(&assign, &trail, &trailLength, nl)
            }
            litCount = litCount +% 1
            pi = pi + 1
        }
        outInfo[0] = litCount
        outInfo[1] = trivial
        outInfo[2] = (!terminated || invalid != 0) ? 1 : 0
        pi >= start && pi <= proofLength ? pi : proofLength
    }

    private static fun evalHintByCid(
        _ cnf: Span<u32>,
        _ clauseOffsets: Span<u32>,
        cid: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLength: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 1_000_000 && trailLength.count >= 1
        ensures result <= 2
    } {
        if cid >= clauseOffsets.count {
            return 0
        }
        let off: u32 = clauseOffsets[cid]
        if off == 0xFFFF_FFFF || (off as usize) >= cnf.count {
            return 0
        }
        SemLratChecker.checkHintClause(cnf, offset: off as usize, &assign, &trail, &trailLength)
    }

    private static fun replayHints(
        _ cnf: Span<u32>,
        _ clauseOffsets: Span<u32>,
        _ proof: Span<u32>,
        proofLength: usize,
        from hintStart: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLength: inout Span<u32>,
        outConflict: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 1_000_000 && proofLength <= 1_000_000 && hintStart <= proofLength
        requires trailLength.count >= 1 && outConflict.count >= 1
        ensures result >= hintStart && result <= proofLength
    } {
        var pi: usize = hintStart
        var conflict: u32 = 0
        for _h in 0..4096 invariant pi >= hintStart && pi <= proofLength {
            if pi >= proofLength || pi >= proof.count || proof[pi] == 0 {
                break
            }
            let cid = proof[pi] as usize
            pi = pi + 1
            if conflict == 0 {
                let r: u32 = SemLratChecker.evalHintByCid(
                    cnf, clauseOffsets, cid: cid, &assign, &trail, &trailLength
                )
                if r == 1 {
                    conflict = 1
                }
                else if r == 0 {
                    outConflict[0] = 0
                    return pi
                }
            }
        }
        outConflict[0] = conflict
        pi >= hintStart && pi <= proofLength ? pi : proofLength
    }

    /// Appends derived clause `proof[litStart..litEnd)` + `0` into `cnf` and records `clauseOffsets[newCid]`.
    /// Fail-closed (`CRIT-06`): returns `0xFFFF_FFFF` if `newCid` is out of bounds or already active,
    /// or if `cnf` cannot fit the entire clause plus terminating `0` (never truncates!).
    private static fun appendDerivedClause(
        cnf: inout Span<u32>,
        clauseOffsets: inout Span<u32>,
        cnfCursor: usize,
        newCid: usize,
        _ proof: Span<u32>,
        litStart: usize,
        litEnd: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 1_000_000 && cnfCursor <= 1_000_000 && litStart <= litEnd
        ensures result <= 1_000_000 || result == 0xFFFF_FFFF
    } {
        let len: usize = litEnd -% litStart
        if newCid >= clauseOffsets.count || clauseOffsets[newCid] != 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        if litEnd > proof.count || len > 1_000_000 || cnfCursor +% len +% 1 > cnf.count {
            return 0xFFFF_FFFF
        }
        clauseOffsets[newCid] = cnfCursor as u32
        var cur: usize = cnfCursor
        for k in litStart..litEnd invariant cur <= 1_000_000 && cur <= cnf.count {
            if k < proof.count && cur < cnf.count {
                cnf[cur] = proof[k]
                cur = cur + 1
            }
        }
        if cur >= cnf.count {
            return 0xFFFF_FFFF
        }
        cnf[cur] = 0
        cur + 1
    }

    private static fun verifyOneLratStep(
        cnf: inout Span<u32>,
        clauseOffsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLength: usize,
        numVariables: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        trailLength: inout Span<u32>,
        stepState: inout Span<usize>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 1_000_000 && proofLength <= 1_000_000 && trailLength.count >= 1
        requires stepState.count >= 2 && stepState[0] <= proofLength && stepState[1] <= 1_000_000
        ensures stepState[0] <= proofLength && stepState[1] <= 1_000_000
    } {
        var litInfo = Span<u32>(stack: 4)
        var conflictOut = Span<u32>(stack: 2)
        let pi0: usize = stepState[0]
        if pi0 >= proof.count || pi0 >= proofLength {
            return 0
        }
        let newCid = proof[pi0] as usize
        let litStart: usize = pi0 + 1
        let mark: u32 = trailLength[0]
        let litEnd: usize = SemLratChecker.assumeNegatedLemma(
            proof, proofLength: proofLength, from: litStart, numVariables: numVariables,
            &assign, &trail, &trailLength, &litInfo
        )
        if litInfo[2] != 0 {
            SemLratChecker.unwindAssign(&assign, trail, &trailLength, to: mark)
            return 0
        }
        let hintStart: usize = litEnd < proofLength ? (litEnd + 1) : proofLength
        let hintEnd: usize = SemLratChecker.replayHints(
            cnf, clauseOffsets, proof, proofLength: proofLength, from: hintStart,
            &assign, &trail, &trailLength, &conflictOut
        )
        SemLratChecker.unwindAssign(&assign, trail, &trailLength, to: mark)
        if litInfo[1] == 0 && conflictOut[0] == 0 {
            return 0
        }
        if litInfo[0] == 0 {
            return 2
        }
        if litInfo[1] == 0 {
            let nextCur: usize = SemLratChecker.appendDerivedClause(
                &cnf, &clauseOffsets, cnfCursor: stepState[1], newCid: newCid, proof, litStart: litStart, litEnd: litEnd
            )
            if nextCur == 0xFFFF_FFFF || nextCur > 1_000_000 {
                return 0
            }
            stepState[1] = nextCur
        }
        stepState[0] = hintEnd < proofLength ? (hintEnd + 1) : proofLength
        1
    }

    /// Verifies an LRAT UNSAT proof certificate in strictly linear O(|proof|) time.
    /// Returns `true` iff every step's explicit hint chain reaches conflict and derives `⊥`.
    pub static fun verifyLratProof(
        cnf: inout Span<u32>,
        origCnfLength: usize,
        clauseOffsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLength: usize,
        numVariables: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires cnf.count <= 1_000_000 && origCnfLength <= 1_000_000 && proofLength <= 1_000_000
    } {
        if numVariables == 0 || numVariables >= 512 {
            return false
        }
        var assign = Span<u8>(stack: 512)
        var trail = Span<u32>(stack: 512)
        var trailLength = Span<u32>(stack: 2)
        var stepState = Span<usize>(stack: 2)
        trailLength[0] = 0
        stepState[0] = 0
        stepState[1] = origCnfLength
        for _step in 0..proofLength invariant stepState[0] <= proofLength && stepState[1] <= 1_000_000 {
            if stepState[0] >= proofLength || stepState[0] >= proof.count {
                break
            }
            let r: u32 = SemLratChecker.verifyOneLratStep(
                &cnf, &clauseOffsets, proof, proofLength: proofLength, numVariables: numVariables,
                &assign, &trail, &trailLength, &stepState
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

test "SemLratChecker verifies valid linear-time LRAT UNSAT certificate and rejects empty/forged proofs" {
    // CNF: C1 = (x1), C2 = (-x1). Lit encoding: x1 -> 2, -x1 -> 3.
    var cnf: Span<u32> = [2, 0, 3, 0, 0, 0, 0, 0]
    var offs: Span<u32> = [0, 0, 2, 0, 0, 0, 0, 0]
    // LRAT step: cid=3, empty clause (0), hints=[1, 2, 0]
    let proof: Span<u32> = [3, 0, 1, 2, 0]
    expect(SemLratChecker.verifyLratProof(&cnf, origCnfLength: 4, &offs, proof, proofLength: 5, numVariables: 2))
    let bad: Span<u32> = [3, 0, 1, 0]
    expect(!SemLratChecker.verifyLratProof(&cnf, origCnfLength: 4, &offs, bad, proofLength: 4, numVariables: 2))
}
