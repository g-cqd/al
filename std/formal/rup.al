/// Independent pure-`al` RUP (Reverse Unit Propagation) UNSAT proof checker (`al.std.formal.rup`).
///
/// Mirrors `AemiFormal.FormalSAT.RUPChecker`: independently validates UNSAT proof certificates
/// emitted by `CdclEngine.solveWithRup` using unit propagation over the accumulated clause database,
/// without trusting the CDCL solver's internal watch lists, conflict analyzer, or restarts.
safe mod al.std.formal.rup

/// Independent Reverse Unit Propagation (RUP) UNSAT proof verifier.
pub struct RupChecker {
    private static fun litVal(_ vals: Span<u8>, _ lit: u32) -> u8
    spec {
        effects no_alloc, no_recursion
    } {
        let v: usize = (lit >> 1) as usize
        if v == 0 || v >= vals.count {
            return 0
        }
        let a: u8 = vals[v]
        if a == 0 {
            return 0
        }
        ((lit & 1) == 0) ? a : (a == 1 ? 2 : 1)
    }

    private static fun assignLit(vals: inout Span<u8>, _ lit: u32) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        let v: usize = (lit >> 1) as usize
        if v == 0 || v >= vals.count {
            return false
        }
        let want: u8 = (lit & 1) == 0 ? 1 : 2
        let cur: u8 = vals[v]
        if cur != 0 {
            return cur == want
        }
        vals[v] = want
        true
    }

    /// Evaluates one clause starting at `pos0` and writes the end position into `nextPos[0]`.
    /// Returns `0` = satisfied/unresolved, `1` = propagated unit, `2` = conflict.
    private static fun propagateClause(
        _ db: Span<u32>,
        pos0: usize,
        dbLen: usize,
        vals: inout Span<u8>,
        nextPos: inout Span<usize>
    ) -> u32 {
        var pos: usize = pos0
        var sat: bool = false
        var unassignedCount: u32 = 0
        var unitLit: u32 = 0
        for _l in 0..1024 {
            if pos >= dbLen || pos >= db.count {
                break
            }
            let lit: u32 = db[pos]
            pos = pos +% 1
            if lit == 0 {
                break
            }
            let lv: u8 = RupChecker.litVal(vals, lit)
            if lv == 1 {
                sat = true
            } else if lv == 0 {
                unassignedCount = unassignedCount +% 1
                unitLit = lit
            }
        }
        nextPos[0] = pos
        if sat {
            return 0
        }
        if unassignedCount == 0 {
            return 2
        }
        if unassignedCount == 1 {
            return RupChecker.assignLit(&vals, unitLit) ? 1 : 2
        }
        0
    }

    /// Scans packed 0-terminated clause buffer `db[0..dbLen)` for one unit-propagation pass.
    /// Returns `0` = no progress, `1` = propagated at least one unit, `2` = conflict detected.
    private static fun propagatePass(_ db: Span<u32>, dbLen: usize, vals: inout Span<u8>) -> u32 {
        var changed: u32 = 0
        var nextPos: Span<usize> = [0]
        for _cl in 0..8192 {
            let pos: usize = nextPos[0]
            if pos >= dbLen || pos >= db.count {
                break
            }
            let r: u32 = RupChecker.propagateClause(db, pos0: pos, dbLen: dbLen, &vals, &nextPos)
            if r == 2 {
                return 2
            }
            if r == 1 {
                changed = 1
            }
        }
        changed
    }

    private static fun isRupImplied(
        _ db: Span<u32>,
        dbLen: usize,
        _ rup: Span<u32>,
        start: usize,
        end: usize,
        numVars: usize
    ) -> bool {
        var vals: Span<u8> = Span<u8>(stack: 256)
        let lim: usize = numVars +% 1 < vals.count ? (numVars +% 1) : vals.count
        for i in 0..lim {
            vals[i] = 0
        }
        // Negate every literal in the candidate RUP clause `rup[start..end)`.
        for k in start..end {
            if k >= rup.count {
                return false
            }
            let negLit: u32 = rup[k] ^ 1
            if !RupChecker.assignLit(&vals, negLit) {
                return true
            }
        }
        for _fix in 0..512 {
            let status: u32 = RupChecker.propagatePass(db, dbLen: dbLen, &vals)
            if status == 2 {
                return true
            }
            if status == 0 {
                return false
            }
        }
        false
    }

    private static fun copySlice(
        _ src: Span<u32>,
        from: usize,
        to: usize,
        dst: inout Span<u32>,
        dstPos: inout Span<usize>
    ) {
        var p: usize = dstPos[0]
        for i in from..to {
            if i >= src.count || p >= dst.count {
                break
            }
            dst[p] = src[i]
            p = p +% 1
        }
        dstPos[0] = p
    }

    private static fun findClauseEnd(_ buf: Span<u32>, from: usize, limit: usize) -> usize {
        var pos: usize = from
        for _l in 0..1024 {
            if pos >= limit || pos >= buf.count {
                break
            }
            let lit: u32 = buf[pos]
            pos = pos +% 1
            if lit == 0 {
                break
            }
        }
        pos
    }

    /// Independently verifies that `rup[0..rupLen)` is a valid RUP refutation of `cnf[0..cnfLen)`.
    /// Returns `true` iff every derived clause is RUP-implied by `cnf` plus earlier proof steps
    /// and the proof derives the empty clause (`0` at start of clause).
    pub static fun verifyUnsat(
        _ cnf: Span<u32>,
        cnfLen: usize,
        _ rup: Span<u32>,
        rupLen: usize,
        numVars: usize
    ) -> bool {
        if numVars == 0 || numVars >= 255 || cnfLen +% rupLen > 32_768 {
            return false
        }
        var db: Span<u32> = Span<u32>.allocate(count: cnfLen +% rupLen +% 16)
        defer {
            db.deallocate()
        }
        var dbLen: Span<usize> = [0]
        RupChecker.copySlice(cnf, from: 0, to: cnfLen, &db, &dbLen)
        var pos: usize = 0
        for _step in 0..4096 {
            if pos >= rupLen || pos >= rup.count {
                return false
            }
            let start: usize = pos
            pos = RupChecker.findClauseEnd(rup, from: start, limit: rupLen)
            let end: usize = pos > start ? (pos -% 1) : start
            if !RupChecker.isRupImplied(db, dbLen: dbLen[0], rup, start: start, end: end, numVars: numVars) {
                return false
            }
            if end == start {
                return true
            }
            RupChecker.copySlice(rup, from: start, to: pos, &db, &dbLen)
        }
        false
    }
}

suite "std.formal.rup — Independent Reverse Unit Propagation Proof Verifier" {
    test "accepts valid RUP refutation of (x|y)&(!x|y)&(x|!y)&(!x|!y) and rejects bogus step" {
        let cnf: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0]
        let validRup: Span<u32> = [4, 0, 0]
        let bogusRup: Span<u32> = [6, 0, 0]
        RupChecker.verifyUnsat(cnf, cnfLen: 12, validRup, rupLen: 3, numVars: 3)
            && !RupChecker.verifyUnsat(cnf, cnfLen: 12, bogusRup, rupLen: 3, numVars: 3)
    }
}
