/// `al` low-level literal/trail propagation helpers for [[LratChecker]] (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// var offs = Span<u32>(stack: 8)
/// expect(LratOps.indexOriginalCnf([2, 4, 0, 3, 5, 0], origCnfLen: 6, numVars: 2, &offs) == 2)
/// expect(offs[1] == 1 && offs[2] == 4)
/// ```
proven mod al.std.formal.lrat_ops

/// Verified literal validation, trail assignment/unwinding, and single-clause unit propagation for LRAT.
pub struct LratOps: Sendable {
    /// Returns `true` iff `lit` encodes a valid non-zero literal (`var in 1..numVars`).
    pub static fun isValidLit(_ lit: u32, numVars: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let v = (lit >> 1) as usize
        lit >= 2 && v >= 1 && v <= numVars
    }

    /// Evaluates `lit` under partial assignment `assign` (`0` = unassigned, `1` = true, `2` = false).
    pub static fun litValue(_ assign: Span<u8>, _ lit: u32) -> u8
    spec { effects no_alloc, no_recursion } {
        let v = (lit >> 1) as usize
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
    pub static fun assignLit(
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
        if !LratOps.isValidLit(lit, numVars: numVars) {
            return 3
        }
        let v = (lit >> 1) as usize
        if v >= assign.count {
            return 3
        }
        let cur: u8 = LratOps.litValue(assign, lit)
        if cur == 1 {
            return 0
        }
        if cur == 2 {
            return 2
        }
        let tl = trailLen[0] as usize
        if tl >= trail.count {
            return 3
        }
        assign[v] = (lit & 1) == 0 ? 1 : 2
        trail[tl] = v as u32
        trailLen[0] = (tl +% 1) as u32
        1
    }

    /// Unwinds the assignment trail back to saved marker `to`.
    pub static fun unwind(
        assign: inout Span<u8>,
        _ trail: Span<u32>,
        trailLen: inout Span<u32>,
        to: u32
    )
    spec {
        effects no_alloc, no_recursion
        requires trailLen.count >= 1
    } {
        let cur = trailLen[0] as usize
        let target = to as usize
        if cur <= target {
            return
        }
        let steps: usize = cur -% target
        for k in 0..steps {
            let idx: usize = cur -% 1 -% k
            if idx < trail.count {
                let v = trail[idx] as usize
                if v < assign.count {
                    assign[v] = 0
                }
            }
        }
        trailLen[0] = to
    }

    /// Evaluates one hinted clause at `cnf[start..)` under `assign`.
    /// Returns `0` = invalid/not-unit, `1` = propagated unit, `2` = conflict (derived empty).
    pub static fun applyHintClause(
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
        if start >= cnf.count {
            return 0
        }
        var unassignedCnt: u32 = 0
        var unitLit: u32 = 0
        var pos: usize = start
        let maxScan: usize = cnf.count -% start
        for _l in 0..maxScan {
            let lit: u32 = cnf[pos]
            pos +%= 1
            if lit == 0 {
                break
            }
            let lv: u8 = LratOps.litValue(assign, lit)
            if lv == 1 {
                return 0
            }
            if lv == 0 {
                unassignedCnt +%= 1
                unitLit = lit
                if unassignedCnt > 1 {
                    return 0
                }
            }
        }
        if unassignedCnt == 0 {
            return 2
        }
        let ar: u32 = LratOps.assignLit(unitLit, numVars: numVars, &assign, &trail, &trailLen)
        ar == 1 ? 1 : (ar == 2 ? 2 : 0)
    }

    /// Indexes 0-terminated original clauses `cnf[0..origCnfLen)` into `offsets[1..numOrigClauses]`.
    /// Supports up to `2_684_354_560` `u32` words (`10 GiB`). Returns clause count or `0xFFFF_FFFF`.
    pub static fun indexOriginalCnf(
        _ cnf: Span<u32>,
        origCnfLen: usize,
        numVars: usize,
        offsets: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires origCnfLen <= 2_684_354_560 && origCnfLen <= cnf.count
    } {
        for z in 0..offsets.count {
            offsets[z] = 0
        }
        var cid: usize = 0
        var pos: usize = 0
        for _cl in 0..origCnfLen {
            if pos >= origCnfLen {
                return cid
            }
            cid +%= 1
            if cid >= offsets.count {
                return 0xFFFF_FFFF
            }
            offsets[cid] = (pos +% 1) as u32
            var foundEnd = false
            let rem: usize = origCnfLen -% pos
            for _l in 0..rem {
                let lit: u32 = cnf[pos]
                pos +%= 1
                if lit == 0 {
                    foundEnd = true
                    break
                }
                if !LratOps.isValidLit(lit, numVars: numVars) {
                    return 0xFFFF_FFFF
                }
            }
            if !foundEnd {
                return 0xFFFF_FFFF
            }
        }
        pos >= origCnfLen ? cid : 0xFFFF_FFFF
    }
}

suite "LratOps CNF Indexing & Unit Propagation" {
    test "indexOriginalCnf indexes valid 0-terminated clauses and rejects out-of-range literals" {
        let cnf: Span<u32> = [2, 4, 0, 3, 5, 0] // (x1 | x2) & (!x1 | !x2)
        var offsets = Span<u32>(stack: 8)
        let count: usize = LratOps.indexOriginalCnf(cnf, origCnfLen: 6, numVars: 2, &offsets)
        expect(count == 2)
        expect(offsets[1] == 1 && offsets[2] == 4)

        let badCnf: Span<u32> = [99, 0] // var out of range for numVars=2
        expect(LratOps.indexOriginalCnf(badCnf, origCnfLen: 2, numVars: 2, &offsets) == 0xFFFF_FFFF)
    }
}
