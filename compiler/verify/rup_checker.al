/// Formally verified pure-`al` independent RUP UNSAT proof certificate checker (SH8 TCB).
/// Literal encoding: variable `v >= 1`, positive lit = `2*v`, negative lit = `2*v + 1`, `0` = clause terminator.
proven mod compiler.verify.rup_checker

/// Independent pure-`al` Reverse Unit Propagation (RUP) UNSAT proof certificate checker (SH8).
pub struct RupChecker {
    /// Returns the negated literal (`lit ^ 1`).
    pub static fun neg(_ lit: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires lit >= 2 && lit < 1_000_000
        ensures (result ^ 1) == lit
    } {
        lit ^ 1
    }

    /// Evaluates literal under assignment `assign[var]` (`0=unassigned`, `1=true`, `2=false`).
    /// Returns `1` if true, `2` if false, `0` if unassigned.
    pub static fun literalValue(_ assign: Span<u8>, _ lit: u32) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 2
    } {
        let v = (lit >> 1) as usize
        if v >= assign.count {
            return 0
        }
        let a: u8 = assign[v]
        if a == 0 {
            return 0
        }
        let isNeg: bool = (lit & 1) != 0
        if isNeg {
            return a == 1 ? 2 : 1
        }
        a <= 2 ? a : 0
    }

    /// Assigns literal `lit` to true in `assign` and records `v` on `trail`.
    private static fun setLiteralTrue(assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>, _ lit: u32)
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1
    } {
        let v = (lit >> 1) as usize
        if v < assign.count && assign[v] == 0 {
            assign[v] = (lit & 1) == 0 ? 1 : 2
            let ti = tLength[0] as usize
            if ti < trail.count {
                trail[ti] = v as u32
                tLength[0] = (ti +% 1) as u32
            }
        }
    }

    /// Scans one clause starting at `cnf[pos]`, returning `0` (ok), `1` (conflict), or `2` (propagated unit);
    /// writes the next clause start offset into `nextPosition[0]`.
    private static fun propagateClause(
        _ cnf: Span<u32>, cnfLength: usize, pos: usize, assign: inout Span<u8>,
        trail: inout Span<u32>, tLength: inout Span<u32>, nextPosition: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1 && nextPosition.count >= 1 && cnfLength <= 1_000_000_000
        ensures result <= 2
    } {
        var i: usize = pos
        var sat = false
        var undefCount: u32 = 0
        var unitLiteral: u32 = 0
        for _lit in 0..cnfLength {
            if i >= cnfLength || i >= cnf.count || cnf[i] == 0 {
                break
            }
            let l: u32 = cnf[i]
            let v: u8 = RupChecker.literalValue(assign, l)
            if v == 1 {
                sat = true
            }
            else if v == 0 {
                undefCount +%= 1
                unitLiteral = l
            }
            i +%= 1
        }
        nextPosition[0] = (i +% 1) as u32
        if sat {
            return 0
        }
        if undefCount == 0 {
            return 1
        }
        if undefCount == 1 {
            RupChecker.setLiteralTrue(&assign, &trail, &tLength, unitLiteral)
            return 2
        }
        0
    }

    /// Runs unit propagation across `cnf[0..cnfLength]` until fixed point or conflict (`1` = conflict, `0` = ok).
    pub static fun unitPropagate(
        _ cnf: Span<u32>, cnfLength: usize, assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1 && cnfLength <= 1_000_000_000
        ensures result <= 1
    } {
        var nextPosition = Span<u32>(stack: 2)
        var changed = true
        for _pass in 0..4096 {
            if !changed {
                break
            }
            changed = false
            var i: usize = 0
            for _cl in 0..cnfLength {
                if i >= cnfLength {
                    break
                }
                let r: u32 = RupChecker.propagateClause(cnf, cnfLength: cnfLength, pos: i, &assign, &trail, &tLength, &nextPosition)
                i = nextPosition[0] as usize
                if r == 1 {
                    return 1
                }
                if r == 2 {
                    changed = true
                }
            }
        }
        0
    }

    private static fun unwindTrail(assign: inout Span<u8>, _ trail: Span<u32>, tLength: inout Span<u32>, to mark: u32)
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1
    } {
        var n = tLength[0] as usize
        let m = mark as usize
        for _u in 0..4096 {
            if n <= m {
                break
            }
            n -%= 1
            if n < trail.count {
                let v = trail[n] as usize
                if v < assign.count {
                    assign[v] = 0
                }
            }
        }
        tLength[0] = mark
    }

    private static fun skipToClauseEnd(_ proof: Span<u32>, proofLength: usize, from start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires proofLength <= 1_000_000_000 && start <= proofLength
        ensures result >= start && result <= proofLength
    } {
        var pi: usize = start
        for _sk in 0..proofLength invariant pi >= start && pi <= proofLength {
            if pi >= proofLength || pi >= proof.count || proof[pi] == 0 {
                return pi
            }
            pi = pi + 1
        }
        pi
    }

    private static fun isValidProofLit(_ lit: u32, numberVariables: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        let v = (lit >> 1) as usize
        lit >= 2 && v > 0 && v <= numberVariables
    }

    private static fun stepConflictCode(
        invalid: bool,
        terminated: bool,
        trivial: bool,
        _ cnf: Span<u32>,
        currentCNFLength: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        tLength: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires currentCNFLength <= 1_000_000_000 && tLength.count >= 1
    } {
        if invalid || !terminated {
            return 0
        }
        trivial ? 2 : RupChecker.unitPropagate(cnf, cnfLength: currentCNFLength, &assign, &trail, &tLength)
    }

    private static fun verifyStep(
        cnf: inout Span<u32>,
        currentCNFLength: usize,
        _ proof: Span<u32>,
        proofLength: usize,
        start: usize,
        numberVariables: usize,
        assign: inout Span<u8>,
        trail: inout Span<u32>,
        tLength: inout Span<u32>,
        res: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires currentCNFLength <= 1_000_000_000 && proofLength <= 1_000_000_000
        requires start <= proofLength && tLength.count >= 1 && res.count >= 2
        ensures result >= start && result <= proofLength
    } {
        let mark: u32 = tLength[0]
        var pi: usize = start
        var literalCount: usize = 0
        var trivial = false
        var invalid = false
        for _l in 0..proofLength invariant pi >= start && pi <= proofLength {
            if pi >= proofLength || pi >= proof.count || proof[pi] == 0 {
                break
            }
            let lit: u32 = proof[pi]
            if !RupChecker.isValidProofLit(lit, numberVariables: numberVariables) {
                invalid = true
                break
            }
            let nl: u32 = lit ^ 1
            if RupChecker.literalValue(assign, nl) == 2 {
                trivial = true
                pi = RupChecker.skipToClauseEnd(proof, proofLength: proofLength, from: pi)
                break
            }
            RupChecker.setLiteralTrue(&assign, &trail, &tLength, nl)
            literalCount +%= 1
            pi = pi + 1
        }
        let terminated: bool = pi < proofLength && pi < proof.count && proof[pi] == 0
        let conflict: u32 = RupChecker.stepConflictCode(
            invalid: invalid,
            terminated: terminated,
            trivial: trivial,
            cnf,
            currentCNFLength: currentCNFLength,
            &assign,
            &trail,
            &tLength
        )
        RupChecker.unwindTrail(&assign, trail, &tLength, to: mark)
        res[0] = conflict
        res[1] = literalCount as u32
        pi >= start && pi <= proofLength ? pi : proofLength
    }

    /// Appends `proof[start..end)` + trailing `0` into `cnf`, returning `0xFFFF_FFFF` (fail-closed) on capacity overflow.
    private static fun appendLemma(
        cnf: inout Span<u32>, currentCNFLength: usize, _ proof: Span<u32>, start: usize, end: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires currentCNFLength <= 1_000_000_000 && cnf.count <= 1_000_000_000 && start <= end
        ensures result <= 1_000_000_000 || result == 0xFFFF_FFFF
    } {
        let len: usize = end -% start
        if end > proof.count || len > 1_000_000_000 || currentCNFLength +% len +% 1 > cnf.count {
            return 0xFFFF_FFFF
        }
        var cur: usize = currentCNFLength
        for k in start..end invariant cur <= 1_000_000_000 && cur <= cnf.count {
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

    /// Independently checks a RUP UNSAT proof trace `proof[0..proofLength]` against `cnf[0..origLength]`.
    /// Proof succeeds (`true`) iff every step is unit-propagation-conflicting and derives empty clause `⊥`!
    pub static fun verifyRUPProof(
        cnf: inout Span<u32>, origLength: usize, _ proof: Span<u32>, proofLength: usize, numberVariables: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires origLength <= 1_000_000_000 && proofLength <= 1_000_000_000 && cnf.count <= 1_000_000_000
    } {
        var assign = Span<u8>(stack: 512)
        var trail = Span<u32>(stack: 512)
        var tLength = Span<u32>(stack: 2)
        var stepResult = Span<u32>(stack: 2)
        tLength[0] = 0
        if numberVariables == 0 || numberVariables >= 512 {
            return false
        }
        var currentCNFLength: usize = origLength
        var pi: usize = 0
        for _step in 0..proofLength invariant currentCNFLength <= 1_000_000_000 && pi <= proofLength {
            if pi >= proofLength {
                break
            }
            let stepStart: usize = pi
            pi = RupChecker.verifyStep(
                &cnf, currentCNFLength: currentCNFLength, proof, proofLength: proofLength, start: stepStart,
                numberVariables: numberVariables, &assign, &trail, &tLength, &stepResult
            )
            if stepResult[0] == 0 {
                return false
            }
            if stepResult[1] == 0 {
                return true
            }
            if stepResult[0] == 1 {
                let nextLen: usize = RupChecker.appendLemma(
                    &cnf, currentCNFLength: currentCNFLength, proof, start: stepStart, end: pi
                )
                if nextLen == 0xFFFF_FFFF {
                    return false
                }
                currentCNFLength = nextLen
            }
            if pi < proofLength {
                pi = pi + 1
            }
            else {
                break
            }
        }
        false
    }
}

test "RupChecker certifies valid RUP UNSAT empty-clause derivation and rejects satisfiable CNF" {
    var cnf: Span<u32> = [2, 0, 3, 0, 0, 0, 0, 0]
    let proof: Span<u32> = [0]
    expect(RupChecker.verifyRUPProof(&cnf, origLength: 4, proof, proofLength: 1, numberVariables: 2))
    var satCnf: Span<u32> = [2, 0, 0, 0]
    expect(!RupChecker.verifyRUPProof(&satCnf, origLength: 2, proof, proofLength: 1, numberVariables: 2))
}
