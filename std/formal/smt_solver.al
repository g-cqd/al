/// `al` `QF_ABV` + `EUF` SMT-LIB2 solver backed by `CdclEngine` & independent `RupChecker` certification.
///
/// ```al
/// let s: Span<u8> = b"(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (not (= x x)))\n(check-sat)\n"
/// var model = Span<u64>(stack: 8)
/// var stats: Span<u32> = [0, 0]
/// expect(SmtSolver.checkScript(s, srcLen: s.count, maxConflicts: 10_000, certifyRup: true, &model, &stats) == 0)
/// ```
proven mod al.std.formal.smt_solver

use al.std.formal.cdcl
use al.std.formal.rup
use al.std.formal.smt_blast
use al.std.formal.smt_blast_dag
use al.std.formal.smt_blast_ops
use al.std.formal.smt_parser
use al.std.formal.smt_workspace

/// `al` `QF_ABV` + `EUF` SMT-LIB2 solver with optional RUP UNSAT certification and concrete model extraction.
pub struct SmtSolver: Sendable {
    private static fun solveBlastedCnfInto(
        _ cnf: Span<u32>,
        _ syms: Span<u32>,
        symCount: usize,
        _ work: Span<u32>,
        _ bitPool: Span<u32>,
        _ bs: Span<u32>,
        maxConflicts: u32,
        certifyRup: bool,
        rupBuf: inout Span<u32>,
        outModelVals: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        let numVars = bs[0] as usize
        let cnfLen = bs[1] as usize
        var satVals = Span<u8>(capacity: numVars +% 4)
        var rupLen: Span<usize> = [0]
        let r: u32 = CdclEngine.solveWithRup(cnf, cnfLen: cnfLen, numVars: numVars, maxConflicts: maxConflicts, &satVals, &rupBuf, &rupLen)
        if outStats.count >= 4 {
            outStats[0] = numVars as u32
            outStats[1] = rupLen[0] as u32
            outStats[2] = symCount as u32
            outStats[3] = cnfLen as u32
        } else if outStats.count >= 2 {
            outStats[0] = numVars as u32
            outStats[1] = rupLen[0] as u32
        }
        if r == 1 {
            SmtBlastOps.extractModel(syms, symCount: symCount, work, symBitsBase: bs[7] as usize, bitPool, satVals, &outModelVals)
            return 1
        }
        if r == 0 && certifyRup {
            return RupChecker.verifyUnsat(cnf, cnfLen: cnfLen, rupBuf, rupLen: rupLen[0], numVars: numVars) ? 0 : 3
        }
        r
    }

    private static fun solveBlastedCnf(
        _ cnf: Span<u32>,
        _ syms: Span<u32>,
        symCount: usize,
        _ work: Span<u32>,
        _ bitPool: Span<u32>,
        _ bs: Span<u32>,
        maxConflicts: u32,
        certifyRup: bool,
        outModelVals: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        var rupBuf = Span<u32>(capacity: certifyRup ? 524_288 : 16)
        SmtSolver.solveBlastedCnfInto(
            cnf, syms, symCount: symCount, work, bitPool, bs,
            maxConflicts: maxConflicts, certifyRup: certifyRup, &rupBuf, &outModelVals, &outStats
        )
    }

    /// Substitutes a top-level bitvector/bool alias `(= var rhs)` directly into `work[symBitsBase + sid]`
    /// BEFORE blasting, eliminating `64` redundant Tseitin equality gates (`256` clauses) per `let`/`SSA` variable.
    private static fun tryRegisterAlias(
        _ nodes: Span<u32>,
        id: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> bool {
        if SmtBlastOps.nodeKind(nodes, id) != 9 {
            return false
        }
        let lhs: u32 = SmtBlastOps.nodeA(nodes, id)
        let rhs: u32 = SmtBlastOps.nodeB(nodes, id)
        var varNode: u32 = 0xFFFF_FFFF
        var valNode: u32 = 0xFFFF_FFFF
        if SmtBlastOps.nodeKind(nodes, lhs) == 3 {
            varNode = lhs
            valNode = rhs
        } else if SmtBlastOps.nodeKind(nodes, rhs) == 3 {
            varNode = rhs
            valNode = lhs
        } else {
            return false
        }
        let sid = SmtBlastOps.nodeA(nodes, varNode) as usize
        let slot: usize = (bs[7] as usize) +% sid
        if slot >= work.count || work[slot] != 0xFFFF_FFFF {
            return false
        }
        let aSort: u32 = SmtBlastOps.nodeSort(nodes, varNode)
        if aSort >= 0x10000 {
            work[slot] = valNode
            return true
        }
        // Only alias if valNode does not transitively reference `varNode` (all SSA definitions & constant preconditions are acyclic).
        let rhsOff: usize = SmtBlastDag.blastNode(nodes, id: valNode, &work, &bitPool, &cnf, &bs, depth: 0)
        if bs[3] == 0 && work[slot] == 0xFFFF_FFFF {
            work[slot] = rhsOff as u32
            return true
        }
        false
    }

    private static fun assertNegatedRoot(
        _ nodes: Span<u32>,
        inner: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>,
        depth: u32
    ) -> bool {
        let ik: u32 = SmtBlastOps.nodeKind(nodes, inner)
        if ik == 8 {
            SmtSolver.assertRoot(nodes, id: SmtBlastOps.nodeA(nodes, inner), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let bOff: usize = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeB(nodes, inner), &work, &bitPool, &cnf, &bs, depth: 0)
            if bs[3] == 0 {
                SmtBlast.addClause1(bitPool[bOff] ^ 1, &cnf, &bs)
            }
            return true
        }
        if ik == 6 {
            let aOff: usize = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeA(nodes, inner), &work, &bitPool, &cnf, &bs, depth: 0)
            let bOff: usize = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeB(nodes, inner), &work, &bitPool, &cnf, &bs, depth: 0)
            if bs[3] == 0 {
                SmtBlast.addClause1(bitPool[aOff] ^ 1, &cnf, &bs)
                SmtBlast.addClause1(bitPool[bOff] ^ 1, &cnf, &bs)
            }
            return true
        }
        false
    }

    /// Splits a top-level conjunction `(and A B)` into separate unit assertions so `CdclEngine`
    /// gets unit clauses directly and avoids deep Tseitin conjunction trees.
    private static fun assertRoot(
        _ nodes: Span<u32>,
        id: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>,
        depth: u32
    ) {
        if bs[3] != 0 {
            return
        }
        if depth > 64 {
            bs[3] = 1
            return
        }
        let kind: u32 = SmtBlastOps.nodeKind(nodes, id)
        if kind == 5 {
            SmtSolver.assertRoot(nodes, id: SmtBlastOps.nodeA(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            SmtSolver.assertRoot(nodes, id: SmtBlastOps.nodeB(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            return
        }
        if kind == 4 && SmtSolver.assertNegatedRoot(nodes, inner: SmtBlastOps.nodeA(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth) {
            return
        }
        if SmtSolver.tryRegisterAlias(nodes, id: id, &work, &bitPool, &cnf, &bs) {
            return
        }
        let rootOff: usize = SmtBlastDag.blastNode(nodes, id: id, &work, &bitPool, &cnf, &bs, depth: 0)
        if bs[3] == 0 {
            SmtBlast.addClause1(bitPool[rootOff], &cnf, &bs)
        }
    }

    private static fun blastAndSolveInto(
        _ nodes: Span<u32>,
        _ argsPool: Span<u32>,
        _ syms: Span<u32>,
        _ asserts: Span<u32>,
        _ pSt: Span<u32>,
        maxConflicts: u32,
        certifyRup: bool,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        rupBuf: inout Span<u32>,
        outModelVals: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        let nodeCount = pSt[0] as usize
        let symCount = pSt[1] as usize
        let assertCount = pSt[2] as usize
        let argsCount = pSt[3] as usize
        let memoBase: usize = 0
        let symBitsBase: usize = nodeCount +% 4
        let arrBase: usize = symBitsBase +% symCount +% 4
        let ufBase: usize = arrBase +% 2048
        let argsBase: usize = ufBase +% 2048
        var work = Span<u32>(capacity: argsBase +% argsCount +% 16)
        for i in 0..arrBase {
            work[i] = 0xFFFF_FFFF
        }
        for i in 0..argsCount {
            work[argsBase +% i] = argsPool[i]
        }
        var bs: Span<u32> = [1, 0, 0, 0, 0, 0, memoBase as u32, symBitsBase as u32, arrBase as u32, ufBase as u32, argsBase as u32]
        SmtBlast.addClause1(2, &cnf, &bs)
        for i in 0..assertCount {
            SmtSolver.assertRoot(nodes, id: asserts[i], &work, &bitPool, &cnf, &bs, depth: 0)
            if bs[3] != 0 {
                return 2
            }
        }
        SmtBlastOps.emitArrayAckermann(work, bitPool, &cnf, &bs)
        SmtBlastOps.emitUfAckermann(nodes, work, bitPool, &cnf, &bs)
        if bs[3] != 0 {
            return 2
        }
        SmtSolver.solveBlastedCnfInto(
            cnf, syms, symCount: symCount, work, bitPool, bs,
            maxConflicts: maxConflicts, certifyRup: certifyRup, &rupBuf, &outModelVals, &outStats
        )
    }

    private static fun blastAndSolve(
        _ nodes: Span<u32>,
        _ argsPool: Span<u32>,
        _ syms: Span<u32>,
        _ asserts: Span<u32>,
        _ pSt: Span<u32>,
        maxConflicts: u32,
        certifyRup: bool,
        outModelVals: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        var bitPool = Span<u32>(heap: 524_288)
        var cnf = Span<u32>(heap: 2_097_152)
        var rupBuf = Span<u32>(capacity: certifyRup ? 524_288 : 16)
        SmtSolver.blastAndSolveInto(
            nodes, argsPool, syms, asserts, pSt,
            maxConflicts: maxConflicts, certifyRup: certifyRup, &bitPool, &cnf, &rupBuf, &outModelVals, &outStats
        )
    }

    private static fun copySymMeta(_ syms: Span<u32>, symCount: usize, outSymMeta: inout Span<u32>) {
        for i in 0..symCount {
            let sBase: usize = i *% 4
            let dBase: usize = i *% 3
            if dBase +% 3 > outSymMeta.count || sBase +% 3 >= syms.count {
                break
            }
            outSymMeta[dBase] = syms[sBase]
            outSymMeta[dBase +% 1] = syms[sBase +% 1]
            outSymMeta[dBase +% 2] = syms[sBase +% 2]
        }
    }

    /// Parses and solves an SMT-LIB2 `QF_ABV` + `EUF` script `src[0..srcLen)`, also returning symbol metadata
    /// `(off, len, sort)` triples in `outSymMeta` for concrete counterexample formatting.
    pub static fun checkScriptWithMeta(
        _ src: Span<u8>,
        srcLen: usize,
        maxConflicts: u32,
        certifyRup: bool,
        outModelVals: inout Span<u64>,
        outSymMeta: inout Span<u32>,
        outStats: inout Span<u32>
    ) -> u32 {
        var syms = Span<u32>(capacity: 4096)
        var symVal = Span<u32>(capacity: 1024)
        var nodes = Span<u32>(heap: 65_536)
        var argsPool = Span<u32>(heap: 8192)
        var asserts = Span<u32>(capacity: 2048)
        var pSt: Span<u32> = [0, 0, 0, 0, 0]
        if !SmtParser.parseScript(src, srcLen: srcLen, &syms, &symVal, &nodes, &argsPool, &asserts, &pSt) {
            return 2
        }
        SmtSolver.copySymMeta(syms, symCount: pSt[1] as usize, &outSymMeta)
        SmtSolver.blastAndSolve(nodes, argsPool, syms, asserts, pSt, maxConflicts: maxConflicts, certifyRup: certifyRup, &outModelVals, &outStats)
    }

    /// Batch zero-reallocation solver entry point reusing caller-owned large slabs (`bitPool`, `cnf`, `rupBuf` = `12 MiB`)
    /// across queries, eliminating >90% of per-query `calloc`/`munmap` churn and zero-page faults.
    pub static fun checkScriptWithSlabs(
        _ src: Span<u8>,
        srcLen: usize,
        maxConflicts: u32,
        certifyRup: bool,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        rupBuf: inout Span<u32>,
        outModelVals: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        if !SmtWorkspace.hasMinCapacities(
            cnfCap: cnf.count, bitPoolCap: bitPool.count, rupCap: rupBuf.count, certifyRup: certifyRup
        ) {
            return 2
        }
        var syms = Span<u32>(capacity: 4096)
        var symVal = Span<u32>(capacity: 1024)
        var nodes = Span<u32>(heap: 65_536)
        var argsPool = Span<u32>(heap: 8192)
        var asserts = Span<u32>(capacity: 2048)
        var pSt: Span<u32> = [0, 0, 0, 0, 0]
        if !SmtParser.parseScript(
            src, srcLen: srcLen, &syms, &symVal, &nodes, &argsPool, &asserts, &pSt
        ) {
            return 2
        }
        SmtSolver.blastAndSolveInto(
            nodes, argsPool, syms, asserts, pSt,
            maxConflicts: maxConflicts, certifyRup: certifyRup,
            &bitPool, &cnf, &rupBuf, &outModelVals, &outStats
        )
    }

    /// Parses and solves an SMT-LIB2 `QF_ABV` + `EUF` script `src[0..srcLen)`.
    /// Returns: `0` = `UNSAT` (and RUP-certified when `certifyRup == true`), `1` = `SAT` (model written to `outModelVals`),
    /// `2` = `UNKNOWN` / parse error / budget exceeded, `3` = `RUP_FAILED`.
    pub static fun checkScript(
        _ src: Span<u8>,
        srcLen: usize,
        maxConflicts: u32,
        certifyRup: bool,
        outModelVals: inout Span<u64>,
        outStats: inout Span<u32>
    ) -> u32 {
        var dummyMeta = Span<u32>(stack: 4)
        SmtSolver.checkScriptWithMeta(src, srcLen: srcLen, maxConflicts: maxConflicts, certifyRup: certifyRup, &outModelVals, &dummyMeta, &outStats)
    }
}

/// Top-level C-ABI bootstrap entry point (`al_smt_check_certified`) for Stage-0 `AlVerify` & `AlAuditKernel`:
/// solves an SMT-LIB2 `QF_ABV` + `EUF` script with optional independent RUP UNSAT certification.
/// Returns: `0` = UNSAT (RUP-verified when `certifyRup != 0`), `1` = SAT, `2` = UNKNOWN/ERROR, `3` = RUP_FAILED.
@export("al_smt_check_certified")
pub fun smtCheckCertifiedExport(
    _ src: Span<u8>,
    srcLen: usize,
    maxConflicts: u32,
    certifyRup: u32,
    outModelVals: inout Span<u64>,
    outSymMeta: inout Span<u32>,
    outStats: inout Span<u32>
) -> u32 {
    SmtSolver.checkScriptWithMeta(
        src,
        srcLen: srcLen,
        maxConflicts: maxConflicts,
        certifyRup: certifyRup != 0,
        &outModelVals,
        &outSymMeta,
        &outStats
    )
}

suite "std.formal.smt_solver — al QF_ABV + EUF + RUP-Certified SMT-LIB2 Solver" {
    test "proves QF_BV arithmetic identity UNSAT with independent RUP certificate" {
        let script: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 16))\n(declare-const y (_ BitVec 16))\n(assert (not (= (bvadd x y) (bvadd y x))))\n(check-sat)\n"
        var model = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r: u32 = SmtSolver.checkScript(script, srcLen: script.count, maxConflicts: 100_000, certifyRup: true, &model, &stats)
        expect(r == 0)
        expect(stats[1] > 0)
    }

    test "finds concrete SAT counterexample model for QF_BV inequality" {
        let script: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (= (bvadd x (_ bv5 8)) (_ bv12 8)))\n(check-sat)\n"
        var model = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r: u32 = SmtSolver.checkScript(script, srcLen: script.count, maxConflicts: 100_000, certifyRup: false, &model, &stats)
        expect(r == 1)
        expect(model[0] == 7)
    }

    test "proves QF_ABV select-over-store and EUF congruence UNSAT with RUP certification" {
        let abv: Span<u8> = "(set-logic QF_ABV)\n(declare-const a (Array (_ BitVec 8) (_ BitVec 8)))\n(declare-const i (_ BitVec 8))\n(declare-const j (_ BitVec 8))\n(declare-const v (_ BitVec 8))\n(assert (distinct i j))\n(assert (not (= (select (store (store a i v) j (_ bv9 8)) i) v)))\n(check-sat)\n"
        let euf: Span<u8> = "(set-logic QF_BV)\n(declare-fun f ((_ BitVec 8)) (_ BitVec 8))\n(declare-const x (_ BitVec 8))\n(declare-const y (_ BitVec 8))\n(assert (= x y))\n(assert (not (= (f x) (f y))))\n(check-sat)\n"
        var model = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r1: u32 = SmtSolver.checkScript(abv, srcLen: abv.count, maxConflicts: 100_000, certifyRup: true, &model, &stats)
        let r2: u32 = SmtSolver.checkScript(euf, srcLen: euf.count, maxConflicts: 100_000, certifyRup: true, &model, &stats)
        expect(r1 == 0)
        expect(r2 == 0)
    }

    test "proves unsigned division identity x = (x/3)*3 + (x%3) UNSAT with RUP certification" {
        let divScript: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (bvugt x (_ bv0 8)))\n(assert (not (= (bvadd (bvmul (bvudiv x (_ bv3 8)) (_ bv3 8)) (bvurem x (_ bv3 8))) x)))\n(check-sat)\n"
        var model = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r: u32 = SmtSolver.checkScript(divScript, srcLen: divScript.count, maxConflicts: 100_000, certifyRup: true, &model, &stats)
        expect(r == 0)
    }

    test "proves ((as const (Array ...)) 0) constant array read-over-write and C-ABI al_smt_check_certified" {
        let script: Span<u8> = "(set-logic QF_ABV)\n(declare-const i (_ BitVec 8))\n(assert (not (= (select (store ((as const (Array (_ BitVec 8) (_ BitVec 8))) (_ bv0 8)) (_ bv3 8) (_ bv42 8)) (_ bv5 8)) (_ bv0 8))))\n(check-sat)\n"
        var model = Span<u64>(stack: 8)
        var symMeta = Span<u32>(stack: 24)
        var stats: Span<u32> = [0, 0, 0, 0]
        let r: u32 = smtCheckCertifiedExport(script, srcLen: script.count, maxConflicts: 100_000, certifyRup: 1, &model, &symMeta, &stats)
        expect(r == 0)
        expect(stats[2] == 1)
    }
}
