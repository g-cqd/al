/// C11-Seed-Safe Shared Formal TCB: Independent RUP UNSAT Proof Checker (`proven mod`).
///
/// Literal encoding: variable `v >= 1`, positive lit = `2*v`, negative lit = `2*v + 1`, `0` = clause terminator.
/// Strictly C11-seed-safe (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`, `no_alloc`, `no_recursion`).
proven mod compiler.tcb.rup_core

/// Independent Reverse Unit Propagation (RUP) UNSAT proof certificate checker (`TcbRupCore`).
pub struct TcbRupCore {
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
    pub static fun literalValue(_ assign: Span<u8>, _ lit: u32) -> u8
    spec { effects no_alloc, no_recursion; ensures result <= 2 } {
        let v = (lit >> 1) as usize
        if v >= assign.count {
            return 0
        }
        let a: u8 = assign[v]
        if a == 0 {
            return 0
        }
        if (lit & 1) != 0 {
            return a == 1 ? 2 : 1
        }
        a <= 2 ? a : 0
    }

    /// Assigns literal `lit` to true in `assign` and records `v` on `trail`.
    /// Fail-closed: returns `false` if `v` exceeds `assign` or pushing onto `trail` would overflow!
    private static fun setLiteralTrue(assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>, _ lit: u32) -> bool
    spec { effects no_alloc, no_recursion; requires tLength.count >= 1 } {
        let v = (lit >> 1) as usize
        if v == 0 || v >= assign.count { return false }
        if assign[v] != 0 { return true }
        let ti = tLength[0] as usize
        if ti >= trail.count { return false }
        assign[v] = (lit & 1) == 0 ? 1 : 2
        trail[ti] = v as u32
        tLength[0] = (ti +% 1) as u32
        true
    }

    private static fun finishPropagateClause(
        sat: bool, undefCount: u32, unitLiteral: u32,
        assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires tLength.count >= 1; ensures result <= 3 } {
        if sat { return 0 }
        if undefCount == 0 { return 1 }
        if undefCount == 1 {
            return TcbRupCore.setLiteralTrue(&assign, &trail, &tLength, unitLiteral) ? 2 : 3
        }
        0
    }

    private static fun propagateClause(
        _ cnf: Span<u32>, cnfLength: usize, pos: usize, assign: inout Span<u8>,
        trail: inout Span<u32>, tLength: inout Span<u32>, nextPosition: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1 && nextPosition.count >= 1 && cnfLength <= 1_000_000_000
        ensures result <= 3
    } {
        var i: usize = pos
        var sat = false
        var undefCount: u32 = 0
        var unitLiteral: u32 = 0
        for _lit in 0..cnfLength {
            if i >= cnfLength || i >= cnf.count || cnf[i] == 0 { break }
            let l: u32 = cnf[i]
            if l < 2 || ((l >> 1) as usize) >= assign.count { return 3 }
            let v: u8 = TcbRupCore.literalValue(assign, l)
            if v == 1 { sat = true }
            else if v == 0 {
                undefCount +%= 1
                unitLiteral = l
            }
            i +%= 1
        }
        if i >= cnfLength || i >= cnf.count || cnf[i] != 0 { return 3 }
        nextPosition[0] = (i +% 1) as u32
        TcbRupCore.finishPropagateClause(sat: sat, undefCount: undefCount, unitLiteral: unitLiteral, &assign, &trail, &tLength)
    }

    /// Runs unit propagation across `cnf[0..cnfLength)` until fixed point (`0`), conflict (`1`),
    /// or fail-closed capacity/malformed-clause/pass-limit overflow (`2`).
    pub static fun unitPropagate(
        _ cnf: Span<u32>, cnfLength: usize, assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires tLength.count >= 1 && cnfLength <= 1_000_000_000
        ensures result <= 2
    } {
        if cnfLength > cnf.count { return 2 }
        var nextPosition = Span<u32>(stack: 2)
        var changed = true
        for _pass in 0..4096 {
            if !changed { break }
            changed = false
            var i: usize = 0
            for _cl in 0..cnfLength {
                if i >= cnfLength { break }
                let r: u32 = TcbRupCore.propagateClause(cnf, cnfLength: cnfLength, pos: i, &assign, &trail, &tLength, &nextPosition)
                if r == 3 { return 2 }
                i = nextPosition[0] as usize
                if r == 1 { return 1 }
                if r == 2 { changed = true }
            }
        }
        changed ? 2 : 0
    }

    private static fun unwindTrail(assign: inout Span<u8>, _ trail: Span<u32>, tLength: inout Span<u32>, to mark: u32) -> bool
    spec { effects no_alloc, no_recursion; requires tLength.count >= 1 } {
        var n = tLength[0] as usize
        let m = mark as usize
        if m > n || n > trail.count { return false }
        for _u in 0..4096 {
            if n <= m { break }
            n -%= 1
            let v = trail[n] as usize
            if v >= assign.count { return false }
            assign[v] = 0
        }
        tLength[0] = n as u32
        n == m
    }

    private static fun skipToClauseEnd(_ proof: Span<u32>, proofLength: usize, from start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires proofLength <= 1_000_000_000 && start <= proofLength
        ensures result >= start && result <= proofLength
    } {
        var pi: usize = start
        for _sk in 0..proofLength invariant pi >= start && pi <= proofLength {
            if pi >= proofLength || pi >= proof.count || proof[pi] == 0 { return pi }
            pi = pi + 1
        }
        pi
    }

    private static fun isValidProofLit(_ lit: u32, numberVariables: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let v = (lit >> 1) as usize
        lit >= 2 && v > 0 && v <= numberVariables
    }

    private static fun stepConflictCode(
        invalid: bool, terminated: bool, trivial: bool,
        _ cnf: Span<u32>, currentCNFLength: usize,
        assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires currentCNFLength <= 1_000_000_000 && tLength.count >= 1 } {
        if invalid || !terminated { return 0 }
        if trivial { return 2 }
        let prop: u32 = TcbRupCore.unitPropagate(cnf, cnfLength: currentCNFLength, &assign, &trail, &tLength)
        prop == 1 ? 1 : 0
    }

    /// Assumes negated literals of proof clause starting at `start`; returns end index and sets `st = [status(0=ok,1=trivial,2=invalid), literalCount]`.
    private static fun assumeNegatedStepClause(
        _ proof: Span<u32>, proofLength: usize, start: usize, numberVariables: usize,
        assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>, st: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires proofLength <= 1_000_000_000 && start <= proofLength && tLength.count >= 1 && st.count >= 2
        ensures result >= start && result <= proofLength
    } {
        var pi: usize = start
        var literalCount: usize = 0
        st[0] = 0
        for _l in 0..proofLength invariant pi >= start && pi <= proofLength {
            if pi >= proofLength || pi >= proof.count || proof[pi] == 0 { break }
            let lit: u32 = proof[pi]
            if !TcbRupCore.isValidProofLit(lit, numberVariables: numberVariables) {
                st[0] = 2
                break
            }
            let nl: u32 = lit ^ 1
            if TcbRupCore.literalValue(assign, nl) == 2 {
                st[0] = 1
                pi = TcbRupCore.skipToClauseEnd(proof, proofLength: proofLength, from: pi)
                break
            }
            if !TcbRupCore.setLiteralTrue(&assign, &trail, &tLength, nl) {
                st[0] = 2
                break
            }
            literalCount +%= 1
            pi = pi + 1
        }
        st[1] = literalCount as u32
        pi >= start && pi <= proofLength ? pi : proofLength
    }

    private static fun verifyStep(
        cnf: inout Span<u32>, currentCNFLength: usize, _ proof: Span<u32>, proofLength: usize,
        start: usize, numberVariables: usize,
        assign: inout Span<u8>, trail: inout Span<u32>, tLength: inout Span<u32>, res: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires currentCNFLength <= 1_000_000_000 && proofLength <= 1_000_000_000
        requires start <= proofLength && tLength.count >= 1 && res.count >= 2
        ensures result >= start && result <= proofLength
    } {
        let mark: u32 = tLength[0]
        var st = Span<u32>(stack: 2)
        let pi: usize = TcbRupCore.assumeNegatedStepClause(
            proof, proofLength: proofLength, start: start, numberVariables: numberVariables,
            &assign, &trail, &tLength, &st
        )
        let terminated: bool = pi < proofLength && pi < proof.count && proof[pi] == 0
        let conflict: u32 = TcbRupCore.stepConflictCode(
            invalid: st[0] == 2, terminated: terminated, trivial: st[0] == 1,
            cnf, currentCNFLength: currentCNFLength, &assign, &trail, &tLength
        )
        let unwound: bool = TcbRupCore.unwindTrail(&assign, trail, &tLength, to: mark)
        res[0] = unwound ? conflict : 0
        res[1] = st[1]
        pi
    }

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
        if cur >= cnf.count { return 0xFFFF_FFFF }
        cnf[cur] = 0
        cur + 1
    }

    /// Fail-closed check: validates input counts and verifies every literal in `cnf[0..origLength)` is in `1..numberVariables` and `0`-terminated.
    private static fun validateRupInputs(
        _ cnf: Span<u32>, origLength: usize, _ proof: Span<u32>, proofLength: usize, numberVariables: usize
    ) -> bool
    spec { effects no_alloc, no_recursion; requires origLength <= 1_000_000_000 } {
        if numberVariables == 0 || numberVariables >= 512 || proofLength == 0 || proofLength > proof.count { return false }
        if origLength > cnf.count || (origLength > 0 && cnf[origLength -% 1] != 0) { return false }
        for i in 0..origLength {
            let l: u32 = cnf[i]
            if l != 0 && !TcbRupCore.isValidProofLit(l, numberVariables: numberVariables) { return false }
        }
        true
    }

    /// Independently verifies a RUP UNSAT proof trace `proof[0..proofLength)` against `cnf[0..origLength)`.
    /// Fail-closed: returns `false` on any invalid literal, missing terminator, capacity overflow, or non-empty derivation.
    pub static fun verifyRUPProof(
        cnf: inout Span<u32>, origLength: usize, _ proof: Span<u32>, proofLength: usize, numberVariables: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires origLength <= 1_000_000_000 && proofLength <= 1_000_000_000 && cnf.count <= 1_000_000_000
    } {
        if !TcbRupCore.validateRupInputs(cnf, origLength: origLength, proof, proofLength: proofLength, numberVariables: numberVariables) {
            return false
        }
        var assign = Span<u8>(stack: 512)
        var trail = Span<u32>(stack: 512)
        var tLength = Span<u32>(stack: 2)
        var stepResult = Span<u32>(stack: 2)
        tLength[0] = 0
        var currentCNFLength: usize = origLength
        var pi: usize = 0
        for _step in 0..proofLength invariant currentCNFLength <= 1_000_000_000 && pi <= proofLength {
            if pi >= proofLength { break }
            let stepStart: usize = pi
            pi = TcbRupCore.verifyStep(
                &cnf, currentCNFLength: currentCNFLength, proof, proofLength: proofLength, start: stepStart,
                numberVariables: numberVariables, &assign, &trail, &tLength, &stepResult
            )
            if stepResult[0] == 0 { return false }
            if stepResult[1] == 0 { return true }
            if stepResult[0] == 1 {
                let nextLen: usize = TcbRupCore.appendLemma(&cnf, currentCNFLength: currentCNFLength, proof, start: stepStart, end: pi)
                if nextLen == 0xFFFF_FFFF { return false }
                currentCNFLength = nextLen
            }
            if pi < proofLength { pi = pi + 1 }
            else { break }
        }
        false
    }
}

test "TcbRupCore certifies valid RUP UNSAT empty-clause derivation and rejects forged SAT proofs" {
    var cnf = Span<u32>(stack: 8)
    cnf[0] = 2
    cnf[1] = 0
    cnf[2] = 3
    cnf[3] = 0
    var proof = Span<u32>(stack: 4)
    proof[0] = 0
    expect(TcbRupCore.verifyRUPProof(&cnf, origLength: 4, proof, proofLength: 1, numberVariables: 2))
    var satCnf = Span<u32>(stack: 4)
    satCnf[0] = 2
    satCnf[1] = 0
    expect(!TcbRupCore.verifyRUPProof(&satCnf, origLength: 2, proof, proofLength: 1, numberVariables: 2))
}
