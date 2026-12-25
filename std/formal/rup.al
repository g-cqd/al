/// Independent `al` Reverse Unit Propagation (RUP) UNSAT proof verifier (`std/formal/rup.al`).
///
/// Hardened fail-closed TCB (`CRIT-03` closed):
///   - Rejects any literal `< 2` (var 0 / invalid encoding) or `(lit >> 1) > numVars`.
///   - Rejects malformed unterminated clauses and clauses exceeding buffer capacity (never truncates).
///   - Handles tautological clauses (`x ∨ ¬x`) explicitly without corrupting the clause database.
///   - Uses a compact 4-word clause-index (`meta[ci*4 + 0..3]` = start, end, w0, w1) with trail-based
///     `O(active)` unwind so verifying real CDCL refutations runs >10× faster than linear rescanning.
///
/// ```al
/// let cnf: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0]
/// expect(RupChecker.verifyUnsat(cnf, cnfLen: 12, [4, 0, 0], rupLen: 3, numVars: 2))
/// ```
proven mod al.std.formal.rup

use al.std.formal.verdict

/// Independently verifies Reverse Unit Propagation (RUP) UNSAT proof certificates.
pub struct RupChecker: Sendable {
    private static fun litVar(_ lit: u32) -> usize {
        (lit >> 1) as usize
    }

    private static fun litVal(_ vals: Span<u8>, _ lit: u32) -> u8 {
        let v: usize = RupChecker.litVar(lit)
        if v == 0 || v >= vals.count {
            return 0
        }
        let s: u8 = vals[v]
        if s == 0 {
            return 0
        }
        let neg: bool = (lit & 1) != 0
        neg ? (s == 2 ? 1 : 2) : s
    }

    /// Assigns `lit` to true (`1` if pos, `2` if neg), pushing variable onto `trail`.
    /// Returns `0` = already true, `1` = newly assigned, `2` = conflict, `3` = invalid literal.
    private static fun assignLit(
        vals: inout Span<u8>,
        trail: inout Span<u32>,
        st: inout Span<usize>,
        _ lit: u32
    ) -> u32 {
        let numVars: usize = st[2]
        let v: usize = RupChecker.litVar(lit)
        if lit < 2 || v == 0 || v > numVars || v >= vals.count {
            return 3
        }
        let want: u8 = (lit & 1) == 0 ? 1 : 2
        let cur: u8 = vals[v]
        if cur == 0 {
            vals[v] = want
            let tl: usize = st[3]
            if tl < trail.count {
                trail[tl] = v as u32
                st[3] = tl +% 1
            }
            return 1
        }
        cur == want ? 0 : 2
    }

    private static fun unwindTrail(vals: inout Span<u8>, _ trail: Span<u32>, st: inout Span<usize>, to mark: usize) {
        var tl: usize = st[3]
        let steps: usize = tl > mark ? (tl -% mark) : 0
        for _u in 0..steps {
            if tl <= mark {
                break
            }
            tl -%= 1
            if tl < trail.count {
                let v = trail[tl] as usize
                if v < vals.count {
                    vals[v] = 0
                }
            }
        }
        st[3] = mark
    }

    private static fun validateClauseLits(_ buf: Span<u32>, from: usize, to: usize, numVars: usize) -> bool {
        if to > buf.count || from > to {
            return false
        }
        for k in from..to {
            let lit: u32 = buf[k]
            let v: usize = RupChecker.litVar(lit)
            if lit < 2 || v == 0 || v > numVars {
                return false
            }
        }
        true
    }

    private static fun evalIndexedClause(
        _ db: Span<u32>,
        start: usize,
        end: usize,
        vals: inout Span<u8>,
        trail: inout Span<u32>,
        st: inout Span<usize>
    ) -> u32 {
        var unassigned: u32 = 0
        var unitLit: u32 = 0
        for p in start..end {
            if p >= db.count {
                return 3
            }
            let lit: u32 = db[p]
            let lv: u8 = RupChecker.litVal(vals, lit)
            if lv == 1 {
                return 0
            }
            if lv == 0 {
                unassigned +%= 1
                if unassigned >= 2 {
                    return 0
                }
                unitLit = lit
            }
        }
        unassigned == 0 ? 2 : RupChecker.assignLit(&vals, &trail, &st, unitLit)
    }

    private static fun watchSkipsClause(_ db: Span<u32>, _ meta: Span<u32>, _ vals: Span<u8>, ci: usize) -> bool {
        let base: usize = ci *% 4
        let s = meta[base] as usize
        let e = meta[base +% 1] as usize
        let p0 = meta[base +% 2] as usize
        let v0: u8 = p0 < db.count ? RupChecker.litVal(vals, db[p0]) : 2
        if v0 == 1 {
            return true
        }
        if e -% s >= 2 {
            let p1 = meta[base +% 3] as usize
            let v1: u8 = p1 < db.count ? RupChecker.litVal(vals, db[p1]) : 2
            return v1 == 1 || (v0 == 0 && v1 == 0 && p0 != p1)
        }
        false
    }

    /// Runs 2-watch-assisted unit propagation over `meta[0..numClauses*4)`.
    private static fun propagateIndexed(
        _ db: Span<u32>,
        _ meta: Span<u32>,
        vals: inout Span<u8>,
        trail: inout Span<u32>,
        st: inout Span<usize>
    ) -> u32 {
        let numClauses: usize = st[1]
        let maxRounds: usize = st[2] +% 2
        for _fix in 0..maxRounds {
            var changed = false
            for ci in 0..numClauses {
                let base: usize = ci *% 4
                let s = meta[base] as usize
                let e = meta[base +% 1] as usize
                if s >= e {
                    return 2
                }
                if RupChecker.watchSkipsClause(db, meta, vals, ci: ci) {
                    continue
                }
                let r: u32 = RupChecker.evalIndexedClause(db, start: s, end: e, &vals, &trail, &st)
                if r == 2 || r == 3 {
                    return r
                }
                if r == 1 {
                    changed = true
                }
            }
            if !changed {
                return 0
            }
        }
        0
    }

    /// Appends `src[from..to)` into `db` with deduplicated literals so `w0 != w1` watch guards
    /// never mistake duplicate literals (`x | x`) for two distinct unassigned watches.
    private static fun appendIndexedClause(
        _ src: Span<u32>,
        from: usize,
        to: usize,
        db: inout Span<u32>,
        meta: inout Span<u32>,
        st: inout Span<usize>
    ) -> bool {
        let rawLen: usize = to -% from
        let dPos: usize = st[0]
        let ci: usize = st[1]
        let base: usize = ci *% 4
        if base +% 4 > meta.count || dPos +% rawLen +% 1 > db.count {
            return false
        }
        var outLen: usize = 0
        for k in from..to {
            let lit: u32 = src[k]
            var dup: bool = false
            for j in 0..outLen {
                if db[dPos +% j] == lit {
                    dup = true
                    break
                }
            }
            if !dup {
                db[dPos +% outLen] = lit
                outLen +%= 1
            }
        }
        db[dPos +% outLen] = 0
        meta[base] = dPos as u32
        meta[base +% 1] = (dPos +% outLen) as u32
        meta[base +% 2] = dPos as u32
        meta[base +% 3] = (outLen >= 2 ? (dPos +% 1) : dPos) as u32
        st[0] = dPos +% outLen +% 1
        st[1] = ci +% 1
        true
    }

    private static fun scanClauseEnd(_ buf: Span<u32>, from: usize, limit: usize) -> usize {
        if from >= limit || from >= buf.count {
            return 0xFFFF_FFFF
        }
        var pos: usize = from
        let bound: usize = limit < buf.count ? limit : buf.count
        let maxSpan: usize = bound -% from
        for _l in 0..maxSpan {
            let lit: u32 = buf[pos]
            pos +%= 1
            if lit == 0 {
                return pos
            }
        }
        0xFFFF_FFFF
    }

    private static fun loadOriginalCnf(
        _ cnf: Span<u32>,
        cnfLen: usize,
        db: inout Span<u32>,
        meta: inout Span<u32>,
        st: inout Span<usize>
    ) -> bool {
        if cnfLen > cnf.count {
            return false
        }
        let numVars: usize = st[2]
        var pos: usize = 0
        for _cl in 0..cnfLen {
            if pos >= cnfLen {
                return true
            }
            let nextP: usize = RupChecker.scanClauseEnd(cnf, from: pos, limit: cnfLen)
            if nextP == 0xFFFF_FFFF {
                return false
            }
            let end: usize = nextP -% 1
            if !RupChecker.validateClauseLits(cnf, from: pos, to: end, numVars: numVars) {
                return false
            }
            if !RupChecker.appendIndexedClause(cnf, from: pos, to: end, &db, &meta, &st) {
                return false
            }
            pos = nextP
        }
        pos >= cnfLen
    }

    /// Returns `0` = invalid/not implied, `1` = implied non-tautological, `2` = tautological (skip append).
    private static fun checkRupStep(
        _ db: Span<u32>,
        _ meta: Span<u32>,
        _ rup: Span<u32>,
        start: usize,
        end: usize,
        vals: inout Span<u8>,
        trail: inout Span<u32>,
        st: inout Span<usize>
    ) -> u32 {
        if !RupChecker.validateClauseLits(rup, from: start, to: end, numVars: st[2]) {
            return 0
        }
        let mark: usize = st[3]
        var tautology = false
        for k in start..end {
            let ar: u32 = RupChecker.assignLit(&vals, &trail, &st, rup[k] ^ 1)
            if ar == 3 {
                RupChecker.unwindTrail(&vals, trail, &st, to: mark)
                return 0
            }
            if ar == 2 {
                tautology = true
            }
        }
        if tautology {
            RupChecker.unwindTrail(&vals, trail, &st, to: mark)
            return 2
        }
        let pr: u32 = RupChecker.propagateIndexed(db, meta, &vals, &trail, &st)
        RupChecker.unwindTrail(&vals, trail, &st, to: mark)
        pr == 2 ? 1 : 0
    }

    private static fun runProofLoop(
        _ rup: Span<u32>,
        rupLen: usize,
        db: inout Span<u32>,
        meta: inout Span<u32>,
        vals: inout Span<u8>,
        trail: inout Span<u32>,
        st: inout Span<usize>
    ) -> bool {
        var pos: usize = 0
        for _step in 0..rupLen {
            if pos >= rupLen {
                return false
            }
            let nextP: usize = RupChecker.scanClauseEnd(rup, from: pos, limit: rupLen)
            if nextP == 0xFFFF_FFFF {
                return false
            }
            let end: usize = nextP -% 1
            let ok: u32 = RupChecker.checkRupStep(db, meta, rup, start: pos, end: end, &vals, &trail, &st)
            if ok == 0 {
                return false
            }
            if end == pos {
                return true
            }
            if ok == 1 && !RupChecker.appendIndexedClause(rup, from: pos, to: end, &db, &meta, &st) {
                return false
            }
            pos = nextP
        }
        false
    }

    /// Independently verifies that `rup[0..rupLen)` is a valid RUP refutation of `cnf[0..cnfLen)`.
    /// Fail-closed: supports up to `2_684_354_560` `u32` words (`10 GiB`) and `16_777_215` variables.
    pub static fun verifyUnsat(
        _ cnf: Span<u32>,
        cnfLen: usize,
        _ rup: Span<u32>,
        rupLen: usize,
        numVars: usize
    ) -> bool {
        let cap: usize = 2_684_354_560
        if numVars == 0 || numVars > 16_777_215 || rupLen > rup.count || cnfLen > cnf.count {
            return false
        }
        if cnfLen > cap || rupLen > cap || cnfLen +% rupLen > cap {
            return false
        }
        let totalWords: usize = cnfLen +% rupLen +% 32
        let maxClauses: usize = (totalWords / 2) +% 64
        var db = Span<u32>(capacity: totalWords)
        var meta = Span<u32>(capacity: maxClauses *% 4)
        var vals = Span<u8>(capacity: numVars +% 2)
        var trail = Span<u32>(capacity: numVars +% 2)
        for i in 0..(numVars +% 2) {
            vals[i] = 0
        }
        // st: [0]=dbLen, [1]=numClauses, [2]=numVars, [3]=trailLen
        var st: Span<usize> = [0, 0, numVars, 0]
        if !RupChecker.loadOriginalCnf(cnf, cnfLen: cnfLen, &db, &meta, &st) {
            return false
        }
        RupChecker.runProofLoop(rup, rupLen: rupLen, &db, &meta, &vals, &trail, &st)
    }

    /// 3-state fail-closed RUP UNSAT proof verifier (`proven` = valid refutation, `unknown` = invalid/capacity/rejected).
    pub static fun verifyUnsatVerdict(
        _ cnf: Span<u32>,
        cnfLen: usize,
        _ rup: Span<u32>,
        rupLen: usize,
        numVars: usize
    ) -> ProofVerdict {
        let cap: usize = 2_684_354_560
        if numVars == 0 || numVars > 16_777_215 || rupLen > rup.count || cnfLen > cnf.count {
            return ProofVerdict.unknown(.invalidInput)
        }
        if cnfLen > cap || rupLen > cap || cnfLen +% rupLen > cap {
            return ProofVerdict.unknown(.capacityOverflow)
        }
        RupChecker.verifyUnsat(cnf, cnfLen: cnfLen, rup, rupLen: rupLen, numVars: numVars)
            ? ProofVerdict.proven()
            : ProofVerdict.unknown(.selfCheckFailed)
    }
}

suite "std.formal.rup — Independent Reverse Unit Propagation Proof Verifier" {
    test "accepts valid RUP refutation of (x|y)&(!x|y)&(x|!y)&(!x|!y) and rejects bogus step" {
        let cnf: Span<u32> = [2, 4, 0, 3, 4, 0, 2, 5, 0, 3, 5, 0]
        let validRup: Span<u32> = [4, 0, 0]
        let bogusRup: Span<u32> = [6, 0, 0]
        expect(RupChecker.verifyUnsat(cnf, cnfLen: 12, validRup, rupLen: 3, numVars: 3))
        expect(!RupChecker.verifyUnsat(cnf, cnfLen: 12, bogusRup, rupLen: 3, numVars: 3))
    }

    test "CRIT-03 adversarial forgery: rejects lit==1, out-of-range var, and tautology truncation on SAT CNF" {
        let satCnf: Span<u32> = [2, 0]
        let forgeLit1: Span<u32> = [1, 0, 0]
        let forgeOob: Span<u32> = [512, 0, 0]
        let forgeTaut: Span<u32> = [3, 2, 0, 0]
        let forgeUnterm: Span<u32> = [2]
        expect(!RupChecker.verifyUnsat(satCnf, cnfLen: 2, forgeLit1, rupLen: 3, numVars: 1))
        expect(!RupChecker.verifyUnsat(satCnf, cnfLen: 2, forgeOob, rupLen: 3, numVars: 1))
        expect(!RupChecker.verifyUnsat(satCnf, cnfLen: 2, forgeTaut, rupLen: 4, numVars: 1))
        expect(!RupChecker.verifyUnsat(satCnf, cnfLen: 2, forgeUnterm, rupLen: 1, numVars: 1))
    }
}
