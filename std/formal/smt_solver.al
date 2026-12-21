// style:disable:file lint file_length -- multiline formatted pure-al QF_ABV + EUF + RUP SMT solver
/// Complete pure-`al` `QF_ABV` + `EUF` + RUP-Certified SMT-LIB2 Solver (`al.std.formal.smt_solver`).
///
/// Architecture:
///   1. Parses arbitrary SMT-LIB2 scripts via `SmtParser` (`std/formal/smt_parser.al`).
///   2. Bit-blasts the DAG with memoization via `SmtBlast` (`std/formal/smt_blast.al`):
///      - `QF_BV`: arbitrary 1..130-bit ops (`bvadd`/`bvsub`/`bvmul`/`bvudiv`/`bvurem`/`bvsdiv`/
///        `bvsrem`/`bvshl`/`bvlshr`/`bvashr`/`bvult`..`bvsge`/`concat`/`extract`/`zero_extend`/
///        `sign_extend`/`ite`/`=`/`distinct`).
///      - `QF_ABV`: recursive read-over-write `select(store(a, i, v), j) = ite(i == j, v, select(a, j))`,
///        `select(ite(c, a1, a2), j) = ite(c, select(a1, j), select(a2, j))`, and Ackermann functional
///        consistency for base-array reads.
///      - `EUF`: Ackermann functional consistency for uninterpreted function applications (`declare-fun`).
///   3. Solves CNF via 2WL CDCL (`CdclEngine.solveWithRup`), optionally certifies UNSAT via independent
///      fail-closed `RupChecker.verifyUnsat`, and extracts concrete `u64` counterexample models when SAT.
safe mod al.std.formal.smt_solver

use al.std.formal.cdcl
use al.std.formal.rup
use al.std.formal.smt_blast
use al.std.formal.smt_parser

/// Public `QF_ABV` + `EUF` + RUP-Certified SMT-LIB2 solver.
pub struct SmtSolver: Sendable {
    private static fun nodeKind(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6] }
    private static fun nodeSort(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 1] }
    private static fun nodeA(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 2] }
    private static fun nodeB(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 3] }
    private static fun nodeC(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 4] }
    private static fun nodeD(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 5] }

    private static fun ensureSymBits(
        sid: u32,
        sort: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let slot: usize = (bs[7] as usize) +% (sid as usize)
        if slot < work.count && work[slot] != 0xFFFF_FFFF {
            return work[slot] as usize
        }
        let w: usize = sort == 0 ? 1 : (sort as usize)
        let off: usize = SmtBlast.allocBits(width: w, &bs)
        if off +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[off +% i] = SmtBlast.freshVar(&bs)
        }
        if slot < work.count {
            work[slot] = off as u32
        }
        off
    }

    private static fun blastConst(
        _ nodes: Span<u32>,
        id: u32,
        bitPool: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let k: u32 = SmtSolver.nodeKind(nodes, id)
        let sort: u32 = SmtSolver.nodeSort(nodes, id)
        if k == 1 {
            let off: usize = SmtBlast.allocBits(width: 1, &bs)
            if off < bitPool.count {
                bitPool[off] = SmtSolver.nodeA(nodes, id) != 0 ? 2 : 3
            }
            return off
        }
        let w: usize = sort as usize
        let off: usize = SmtBlast.allocBits(width: w, &bs)
        if off +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        let lo: u32 = SmtSolver.nodeA(nodes, id)
        let hi: u32 = SmtSolver.nodeB(nodes, id)
        for i in 0..w {
            let bit: u32 = i < 32
            ? ((lo >> (i as u32)) & 1)
            : (i < 64 ? ((hi >> ((i -% 32) as u32)) & 1) : 0)
            bitPool[off +% i] = bit != 0 ? 2 : 3
        }
        off
    }

    private static fun blastBoolOp(
        kind: u32,
        _ ops: Span<usize>,
        aSort: u32,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let aLit: u32 = bitPool[ops[0]]
        let bLit: u32 = bitPool[ops[1]]
        let w: usize = aSort == 0 ? 1 : (aSort as usize)
        var resLit: u32 = 3
        switch kind {
            case 4 { resLit = aLit ^ 1 }
            case 5 { resLit = SmtBlast.gateAnd(aLit, bLit, &cnf, &bs) }
            case 6 { resLit = SmtBlast.gateOr(aLit, bLit, &cnf, &bs) }
            case 7 { resLit = SmtBlast.gateXor(aLit, bLit, &cnf, &bs) }
            case 8 { resLit = SmtBlast.gateOr(aLit ^ 1, bLit, &cnf, &bs) }
            case 9 { resLit = SmtBlast.bvEq(bitPool, aOff: ops[0], bOff: ops[1], w: w, &cnf, &bs) }
            case 10 { resLit = SmtBlast.bvEq(bitPool, aOff: ops[0], bOff: ops[1], w: w, &cnf, &bs) ^ 1 }
            default { resLit = SmtBlast.gateIte(aLit, bLit, bitPool[ops[2]], &cnf, &bs) }
        }
        let out: usize = SmtBlast.allocBits(width: 1, &bs)
        if out < bitPool.count {
            bitPool[out] = resLit
        }
        out
    }

    private static fun blastBvBitwise(
        kind: u32,
        aOff: usize,
        bOff: usize,
        w: usize,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let out: usize = SmtBlast.allocBits(width: w, &bs)
        if out +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            let a: u32 = bitPool[aOff +% i]
            if kind == 12 { bitPool[out +% i] = a ^ 1 }
            else if kind == 14 { bitPool[out +% i] = SmtBlast.gateAnd(a, bitPool[bOff +% i], &cnf, &bs) }
            else if kind == 15 { bitPool[out +% i] = SmtBlast.gateOr(a, bitPool[bOff +% i], &cnf, &bs) }
            else { bitPool[out +% i] = SmtBlast.gateXor(a, bitPool[bOff +% i], &cnf, &bs) }
        }
        out
    }

    private static fun blastBvCmp(
        kind: u32,
        aOff: usize,
        bOff: usize,
        w: usize,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        var r: u32 = 3
        switch kind {
            case 27 { r = SmtBlast.bvUlt(bitPool, aOff: aOff, bOff: bOff, w: w, &cnf, &bs) }
            case 28 { r = SmtBlast.bvUlt(bitPool, aOff: bOff, bOff: aOff, w: w, &cnf, &bs) ^ 1 }
            case 29 { r = SmtBlast.bvUlt(bitPool, aOff: bOff, bOff: aOff, w: w, &cnf, &bs) }
            case 30 { r = SmtBlast.bvUlt(bitPool, aOff: aOff, bOff: bOff, w: w, &cnf, &bs) ^ 1 }
            case 31 { r = SmtBlast.bvSlt(bitPool, aOff: aOff, bOff: bOff, w: w, &cnf, &bs) }
            case 32 { r = SmtBlast.bvSlt(bitPool, aOff: bOff, bOff: aOff, w: w, &cnf, &bs) ^ 1 }
            case 33 { r = SmtBlast.bvSlt(bitPool, aOff: bOff, bOff: aOff, w: w, &cnf, &bs) }
            default { r = SmtBlast.bvSlt(bitPool, aOff: aOff, bOff: bOff, w: w, &cnf, &bs) ^ 1 }
        }
        let out: usize = SmtBlast.allocBits(width: 1, &bs)
        if out < bitPool.count {
            bitPool[out] = r
        }
        out
    }

    private static fun blastBvArith(
        kind: u32,
        aOff: usize,
        bOff: usize,
        w: usize,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        var cout: Span<u32> = [0]
        switch kind {
            case 13 { SmtBlast.bvNeg(&bitPool, aOff: aOff, w: w, &cnf, &bs) }
            case 17 { SmtBlast.bvAddWithCarry(&bitPool, aOff: aOff, bOff: bOff, w: w, carryIn: 3, &cout, &cnf, &bs) }
            case 18 { SmtBlast.bvSub(&bitPool, aOff: aOff, bOff: bOff, w: w, &cout, &cnf, &bs) }
            case 19 { SmtBlast.bvMul(&bitPool, aOff: aOff, bOff: bOff, w: w, &cnf, &bs) }
            case 20 { SmtBlast.bvUdivRem(&bitPool, aOff: aOff, bOff: bOff, w: w, wantRem: false, &cnf, &bs) }
            case 21 { SmtBlast.bvUdivRem(&bitPool, aOff: aOff, bOff: bOff, w: w, wantRem: true, &cnf, &bs) }
            case 22 { SmtBlast.bvSdivRem(&bitPool, aOff: aOff, bOff: bOff, w: w, wantRem: false, &cnf, &bs) }
            case 23 { SmtBlast.bvSdivRem(&bitPool, aOff: aOff, bOff: bOff, w: w, wantRem: true, &cnf, &bs) }
            default { SmtBlast.bvShift(&bitPool, aOff: aOff, bOff: bOff, w: w, dir: kind -% 24, &cnf, &bs) }
        }
    }

    private static fun blastBvStruct(
        kind: u32,
        _ nodes: Span<u32>,
        id: u32,
        aOff: usize,
        bOff: usize,
        bitPool: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let outW: usize = SmtSolver.nodeSort(nodes, id) as usize
        let out: usize = SmtBlast.allocBits(width: outW, &bs)
        if out +% outW > bitPool.count {
            bs[3] = 1
            return 0
        }
        if kind == 35 {
            let wb: usize = SmtSolver.nodeSort(nodes, SmtSolver.nodeB(nodes, id)) as usize
            let wa: usize = SmtSolver.nodeSort(nodes, SmtSolver.nodeA(nodes, id)) as usize
            for i in 0..wb { bitPool[out +% i] = bitPool[bOff +% i] }
            for i in 0..wa { bitPool[out +% wb +% i] = bitPool[aOff +% i] }
            return out
        }
        if kind == 36 {
            let lo: usize = SmtSolver.nodeD(nodes, id) as usize
            for i in 0..outW { bitPool[out +% i] = bitPool[aOff +% lo +% i] }
            return out
        }
        let aw: usize = SmtSolver.nodeSort(nodes, SmtSolver.nodeA(nodes, id)) as usize
        let fill: u32 = (kind == 38 && aw > 0) ? bitPool[aOff +% aw -% 1] : 3
        for i in 0..outW {
            bitPool[out +% i] = i < aw ? bitPool[aOff +% i] : fill
        }
        out
    }

    private static fun recordBaseArrayRead(
        arrSymId: u32,
        idxOff: usize,
        idxW: usize,
        elemW: usize,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let resOff: usize = SmtBlast.allocBits(width: elemW, &bs)
        if resOff +% elemW > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..elemW { bitPool[resOff +% i] = SmtBlast.freshVar(&bs) }
        let rIdx: usize = bs[4] as usize
        let base: usize = (bs[8] as usize) +% (rIdx *% 5)
        if base +% 5 <= work.count {
            work[base] = arrSymId
            work[base +% 1] = idxOff as u32
            work[base +% 2] = idxW as u32
            work[base +% 3] = resOff as u32
            work[base +% 4] = elemW as u32
            bs[4] = (rIdx +% 1) as u32
        }
        resOff
    }

    /// Recursively eliminates `select(store(arr, wIdx, wVal), rIdx)` and `select(ite(c, a1, a2), rIdx)`.
    private static fun blastSelect(
        _ nodes: Span<u32>,
        arrNode: u32,
        idxOff: usize,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>,
        depth: u32
    ) -> usize {
        if depth > 128 || bs[3] != 0 {
            bs[3] = 1
            return 0
        }
        let ak: u32 = SmtSolver.nodeKind(nodes, arrNode)
        if ak == 3 {
            let aliasSlot: usize = (bs[7] as usize) +% (SmtSolver.nodeA(nodes, arrNode) as usize)
            if aliasSlot < work.count && work[aliasSlot] != 0xFFFF_FFFF {
                return SmtSolver.blastSelect(nodes, arrNode: work[aliasSlot], idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            }
        }
        if ak == 42 {
            return SmtSolver.blastNode(nodes, id: SmtSolver.nodeA(nodes, arrNode), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        }
        let arrSort: u32 = SmtSolver.nodeSort(nodes, arrNode)
        let idxW: usize = ((arrSort >> 8) & 0xFF) as usize
        let elemW: usize = (arrSort & 0xFF) as usize
        if ak == 40 {
            let wIdxOff: usize = SmtSolver.blastNode(nodes, id: SmtSolver.nodeB(nodes, arrNode), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let wValOff: usize = SmtSolver.blastNode(nodes, id: SmtSolver.nodeC(nodes, arrNode), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let sameIdx: u32 = SmtBlast.bvEq(bitPool, aOff: wIdxOff, bOff: idxOff, w: idxW, &cnf, &bs)
            if sameIdx == 2 { return wValOff }
            let prevOff: usize = SmtSolver.blastSelect(nodes, arrNode: SmtSolver.nodeA(nodes, arrNode), idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            return SmtBlast.bvIte(&bitPool, cond: sameIdx, tOff: wValOff, eOff: prevOff, w: elemW, &cnf, &bs)
        }
        if ak == 11 {
            let cOff: usize = SmtSolver.blastNode(nodes, id: SmtSolver.nodeA(nodes, arrNode), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let tOff: usize = SmtSolver.blastSelect(nodes, arrNode: SmtSolver.nodeB(nodes, arrNode), idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let eOff: usize = SmtSolver.blastSelect(nodes, arrNode: SmtSolver.nodeC(nodes, arrNode), idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            return SmtBlast.bvIte(&bitPool, cond: bitPool[cOff], tOff: tOff, eOff: eOff, w: elemW, &cnf, &bs)
        }
        SmtSolver.recordBaseArrayRead(arrSymId: SmtSolver.nodeA(nodes, arrNode), idxOff: idxOff, idxW: idxW, elemW: elemW, &work, &bitPool, &bs)
    }

    private static fun blastUfNode(
        _ nodes: Span<u32>,
        id: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>,
        depth: u32
    ) -> usize {
        let argBase: usize = (bs[10] as usize) +% (SmtSolver.nodeB(nodes, id) as usize)
        let argc: usize = SmtSolver.nodeC(nodes, id) as usize
        for i in 0..argc {
            let argNode: u32 = work[argBase +% i]
            let _a: usize = SmtSolver.blastNode(nodes, id: argNode, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        }
        let retSort: u32 = SmtSolver.nodeSort(nodes, id)
        let w: usize = retSort == 0 ? 1 : (retSort as usize)
        let resOff: usize = SmtBlast.allocBits(width: w, &bs)
        if resOff +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w { bitPool[resOff +% i] = SmtBlast.freshVar(&bs) }
        let uIdx: usize = bs[5] as usize
        let base: usize = (bs[9] as usize) +% (uIdx *% 4)
        if base +% 4 <= work.count {
            work[base] = id
            work[base +% 1] = resOff as u32
            work[base +% 2] = w as u32
            work[base +% 3] = SmtSolver.nodeA(nodes, id)
            bs[5] = (uIdx +% 1) as u32
        }
        resOff
    }

    private static fun isBitwiseKind(_ k: u32) -> bool {
        k == 12 || k == 14 || k == 15 || k == 16
    }

    private static fun blastCompound(
        _ nodes: Span<u32>,
        id: u32,
        _ ops: Span<usize>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let kind: u32 = SmtSolver.nodeKind(nodes, id)
        let sort: u32 = SmtSolver.nodeSort(nodes, id)
        if kind == 11 && sort > 0 && sort < 0x10000 {
            return SmtBlast.bvIte(&bitPool, cond: bitPool[ops[0]], tOff: ops[1], eOff: ops[2], w: sort as usize, &cnf, &bs)
        }
        if kind <= 11 {
            let aSort: u32 = SmtSolver.nodeSort(nodes, SmtSolver.nodeA(nodes, id))
            return SmtSolver.blastBoolOp(kind: kind, ops, aSort: aSort, &bitPool, &cnf, &bs)
        }
        if SmtSolver.isBitwiseKind(kind) {
            return SmtSolver.blastBvBitwise(kind: kind, aOff: ops[0], bOff: ops[1], w: sort as usize, &bitPool, &cnf, &bs)
        }
        if kind <= 26 {
            return SmtSolver.blastBvArith(kind: kind, aOff: ops[0], bOff: ops[1], w: sort as usize, &bitPool, &cnf, &bs)
        }
        if kind <= 34 {
            let aw: usize = SmtSolver.nodeSort(nodes, SmtSolver.nodeA(nodes, id)) as usize
            return SmtSolver.blastBvCmp(kind: kind, aOff: ops[0], bOff: ops[1], w: aw, &bitPool, &cnf, &bs)
        }
        SmtSolver.blastBvStruct(kind: kind, nodes, id: id, aOff: ops[0], bOff: ops[1], &bitPool, &bs)
    }

    private static fun hasSecondOperand(_ kind: u32) -> bool {
        kind != 4 && kind != 12 && kind != 13 && kind != 36 && kind != 37 && kind != 38
    }

    private static fun blastOperatorNode(
        _ nodes: Span<u32>,
        id: u32,
        kind: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>,
        depth: u32
    ) -> usize {
        var ops: Span<usize> = [0, 0, 0]
        ops[0] = SmtSolver.blastNode(nodes, id: SmtSolver.nodeA(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        if SmtSolver.hasSecondOperand(kind) {
            ops[1] = SmtSolver.blastNode(nodes, id: SmtSolver.nodeB(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        }
        if kind == 11 {
            ops[2] = SmtSolver.blastNode(nodes, id: SmtSolver.nodeC(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        }
        SmtSolver.blastCompound(nodes, id: id, ops, &bitPool, &cnf, &bs)
    }

    private static fun blastNode(
        _ nodes: Span<u32>,
        id: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>,
        depth: u32
    ) -> usize {
        let memoSlot: usize = (bs[6] as usize) +% (id as usize)
        if bs[3] != 0 || depth > 256 || memoSlot >= work.count {
            bs[3] = 1
            return 0
        }
        if work[memoSlot] != 0xFFFF_FFFF {
            return work[memoSlot] as usize
        }
        let kind: u32 = SmtSolver.nodeKind(nodes, id)
        var resOff: usize = 0
        if kind == 1 || kind == 2 {
            resOff = SmtSolver.blastConst(nodes, id: id, &bitPool, &bs)
        } else if kind == 3 {
            resOff = SmtSolver.ensureSymBits(sid: SmtSolver.nodeA(nodes, id), sort: SmtSolver.nodeSort(nodes, id), &work, &bitPool, &bs)
        } else if kind == 39 {
            let idxOff: usize = SmtSolver.blastNode(nodes, id: SmtSolver.nodeB(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            resOff = SmtSolver.blastSelect(nodes, arrNode: SmtSolver.nodeA(nodes, id), idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        } else if kind == 41 {
            resOff = SmtSolver.blastUfNode(nodes, id: id, &work, &bitPool, &cnf, &bs, depth: depth)
        } else {
            resOff = SmtSolver.blastOperatorNode(nodes, id: id, kind: kind, &work, &bitPool, &cnf, &bs, depth: depth)
        }
        work[memoSlot] = resOff as u32
        resOff
    }

    private static fun bitsAreDistinctConst(_ bitPool: Span<u32>, aOff: usize, bOff: usize, w: usize) -> bool {
        for i in 0..w {
            let a: u32 = bitPool[aOff +% i]
            let b: u32 = bitPool[bOff +% i]
            if (a == 2 && b == 3) || (a == 3 && b == 2) {
                return true
            }
        }
        false
    }

    private static fun emitArrayAckermann(
        _ work: Span<u32>,
        _ bitPool: Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) {
        let rc: usize = bs[4] as usize
        let rBase: usize = bs[8] as usize
        for i in 0..rc {
            for j in (i +% 1)..rc {
                let bi: usize = rBase +% (i *% 5)
                let bj: usize = rBase +% (j *% 5)
                if work[bi] == work[bj] && work[bi +% 2] == work[bj +% 2] {
                    let aOff: usize = work[bi +% 1] as usize
                    let bOff: usize = work[bj +% 1] as usize
                    let idxW: usize = work[bi +% 2] as usize
                    if SmtSolver.bitsAreDistinctConst(bitPool, aOff: aOff, bOff: bOff, w: idxW) {
                        continue
                    }
                    let idxEq: u32 = SmtBlast.bvEq(bitPool, aOff: aOff, bOff: bOff, w: idxW, &cnf, &bs)
                    let valEq: u32 = SmtBlast.bvEq(bitPool, aOff: work[bi +% 3] as usize, bOff: work[bj +% 3] as usize, w: work[bi +% 4] as usize, &cnf, &bs)
                    SmtBlast.addClause2(idxEq ^ 1, valEq, &cnf, &bs)
                }
            }
        }
    }

    private static fun emitUfAckermann(
        _ nodes: Span<u32>,
        _ work: Span<u32>,
        _ bitPool: Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) {
        let uc: usize = bs[5] as usize
        let uBase: usize = bs[9] as usize
        let mBase: usize = bs[6] as usize
        let aBase: usize = bs[10] as usize
        for i in 0..uc {
            for j in (i +% 1)..uc {
                let bi: usize = uBase +% (i *% 4)
                let bj: usize = uBase +% (j *% 4)
                let ni: u32 = work[bi]
                let nj: u32 = work[bj]
                let argc: usize = SmtSolver.nodeC(nodes, ni) as usize
                if work[bi +% 3] == work[bj +% 3] && argc == (SmtSolver.nodeC(nodes, nj) as usize) {
                    var allEq: u32 = 2
                    let si: usize = aBase +% (SmtSolver.nodeB(nodes, ni) as usize)
                    let sj: usize = aBase +% (SmtSolver.nodeB(nodes, nj) as usize)
                    for k in 0..argc {
                        let ai: u32 = work[si +% k]
                        let aj: u32 = work[sj +% k]
                        let aw: u32 = SmtSolver.nodeSort(nodes, ai)
                        let eq: u32 = SmtBlast.bvEq(bitPool, aOff: work[mBase +% (ai as usize)] as usize, bOff: work[mBase +% (aj as usize)] as usize, w: aw == 0 ? 1 : (aw as usize), &cnf, &bs)
                        allEq = SmtBlast.gateAnd(allEq, eq, &cnf, &bs)
                    }
                    let valEq: u32 = SmtBlast.bvEq(bitPool, aOff: work[bi +% 1] as usize, bOff: work[bj +% 1] as usize, w: work[bi +% 2] as usize, &cnf, &bs)
                    SmtBlast.addClause2(allEq ^ 1, valEq, &cnf, &bs)
                }
            }
        }
    }

    private static fun evalBitValue(_ satVals: Span<u8>, _ lit: u32) -> bool {
        let v: usize = (lit >> 1) as usize
        v < satVals.count && satVals[v] == ((lit & 1) == 0 ? 1 : 2)
    }

    private static fun extractModel(
        _ syms: Span<u32>,
        symCount: usize,
        _ work: Span<u32>,
        symBitsBase: usize,
        _ bitPool: Span<u32>,
        _ satVals: Span<u8>,
        outModelVals: inout Span<u64>
    ) {
        for sid in 0..symCount {
            if sid >= outModelVals.count { break }
            let off: u32 = work[symBitsBase +% sid]
            let sort: u32 = syms[sid *% 4 +% 2]
            if off == 0xFFFF_FFFF || sort >= 0x10000 {
                outModelVals[sid] = 0
                continue
            }
            let w: usize = sort == 0 ? 1 : (sort > 64 ? 64 : (sort as usize))
            var val: u64 = 0
            for i in 0..w {
                if SmtSolver.evalBitValue(satVals, bitPool[(off as usize) +% i]) {
                    val = val | (1 << (i as u64))
                }
            }
            outModelVals[sid] = val
        }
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
        let numVars: usize = bs[0] as usize
        let cnfLen: usize = bs[1] as usize
        var satVals: Span<u8> = Span<u8>.allocate(count: numVars +% 4)
        var rupBuf: Span<u32> = Span<u32>.allocate(count: certifyRup ? 524_288 : 16)
        defer {
            satVals.deallocate()
            rupBuf.deallocate()
        }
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
            SmtSolver.extractModel(syms, symCount: symCount, work, symBitsBase: bs[7] as usize, bitPool, satVals, &outModelVals)
            return 1
        }
        if r == 0 && certifyRup {
            return RupChecker.verifyUnsat(cnf, cnfLen: cnfLen, rupBuf, rupLen: rupLen[0], numVars: numVars) ? 0 : 3
        }
        r
    }

    /// Substitutes a top-level bitvector/bool alias `(= var rhs)` directly into `work[symBitsBase + sid]`
    /// BEFORE blasting, eliminating `64` redundant Tseitin equality gates (`256` clauses) per `let`/`SSA` variable!
    private static fun tryRegisterAlias(
        _ nodes: Span<u32>,
        id: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> bool {
        if SmtSolver.nodeKind(nodes, id) != 9 {
            return false
        }
        let lhs: u32 = SmtSolver.nodeA(nodes, id)
        let rhs: u32 = SmtSolver.nodeB(nodes, id)
        var varNode: u32 = 0xFFFF_FFFF
        var valNode: u32 = 0xFFFF_FFFF
        if SmtSolver.nodeKind(nodes, lhs) == 3 {
            varNode = lhs
            valNode = rhs
        } else if SmtSolver.nodeKind(nodes, rhs) == 3 {
            varNode = rhs
            valNode = lhs
        } else {
            return false
        }
        let sid: usize = SmtSolver.nodeA(nodes, varNode) as usize
        let slot: usize = (bs[7] as usize) +% sid
        if slot >= work.count || work[slot] != 0xFFFF_FFFF {
            return false
        }
        let aSort: u32 = SmtSolver.nodeSort(nodes, varNode)
        if aSort >= 0x10000 {
            work[slot] = valNode
            return true
        }
        // Only alias if valNode does not transitively reference `varNode` (all SSA definitions & constant preconditions are acyclic!).
        let rhsOff: usize = SmtSolver.blastNode(nodes, id: valNode, &work, &bitPool, &cnf, &bs, depth: 0)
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
        let ik: u32 = SmtSolver.nodeKind(nodes, inner)
        if ik == 8 {
            SmtSolver.assertRoot(nodes, id: SmtSolver.nodeA(nodes, inner), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let bOff: usize = SmtSolver.blastNode(nodes, id: SmtSolver.nodeB(nodes, inner), &work, &bitPool, &cnf, &bs, depth: 0)
            if bs[3] == 0 {
                SmtBlast.addClause1(bitPool[bOff] ^ 1, &cnf, &bs)
            }
            return true
        }
        if ik == 6 {
            let aOff: usize = SmtSolver.blastNode(nodes, id: SmtSolver.nodeA(nodes, inner), &work, &bitPool, &cnf, &bs, depth: 0)
            let bOff: usize = SmtSolver.blastNode(nodes, id: SmtSolver.nodeB(nodes, inner), &work, &bitPool, &cnf, &bs, depth: 0)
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
        if bs[3] != 0 || depth > 64 {
            return
        }
        let kind: u32 = SmtSolver.nodeKind(nodes, id)
        if kind == 5 {
            SmtSolver.assertRoot(nodes, id: SmtSolver.nodeA(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            SmtSolver.assertRoot(nodes, id: SmtSolver.nodeB(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            return
        }
        if kind == 4 && SmtSolver.assertNegatedRoot(nodes, inner: SmtSolver.nodeA(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth) {
            return
        }
        if SmtSolver.tryRegisterAlias(nodes, id: id, &work, &bitPool, &cnf, &bs) {
            return
        }
        let rootOff: usize = SmtSolver.blastNode(nodes, id: id, &work, &bitPool, &cnf, &bs, depth: 0)
        if bs[3] == 0 {
            SmtBlast.addClause1(bitPool[rootOff], &cnf, &bs)
        }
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
        let nodeCount: usize = pSt[0] as usize
        let symCount: usize = pSt[1] as usize
        let assertCount: usize = pSt[2] as usize
        let argsCount: usize = pSt[3] as usize
        let memoBase: usize = 0
        let symBitsBase: usize = nodeCount +% 4
        let arrBase: usize = symBitsBase +% symCount +% 4
        let ufBase: usize = arrBase +% 2048
        let argsBase: usize = ufBase +% 2048
        var work: Span<u32> = Span<u32>.allocate(count: argsBase +% argsCount +% 16)
        var bitPool: Span<u32> = Span<u32>.allocate(count: 524_288)
        var cnf: Span<u32> = Span<u32>.allocate(count: 2_097_152)
        defer {
            work.deallocate()
            bitPool.deallocate()
            cnf.deallocate()
        }
        for i in 0..arrBase { work[i] = 0xFFFF_FFFF }
        for i in 0..argsCount { work[argsBase +% i] = argsPool[i] }
        var bs: Span<u32> = [1, 0, 0, 0, 0, 0, memoBase as u32, symBitsBase as u32, arrBase as u32, ufBase as u32, argsBase as u32]
        SmtBlast.addClause1(2, &cnf, &bs)
        for i in 0..assertCount {
            SmtSolver.assertRoot(nodes, id: asserts[i], &work, &bitPool, &cnf, &bs, depth: 0)
            if bs[3] != 0 { return 2 }
        }
        SmtSolver.emitArrayAckermann(work, bitPool, &cnf, &bs)
        SmtSolver.emitUfAckermann(nodes, work, bitPool, &cnf, &bs)
        if bs[3] != 0 { return 2 }
        SmtSolver.solveBlastedCnf(cnf, syms, symCount: symCount, work, bitPool, bs, maxConflicts: maxConflicts, certifyRup: certifyRup, &outModelVals, &outStats)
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
        var syms: Span<u32> = Span<u32>.allocate(count: 4096)
        var symVal: Span<u32> = Span<u32>.allocate(count: 1024)
        var nodes: Span<u32> = Span<u32>.allocate(count: 65_536)
        var argsPool: Span<u32> = Span<u32>.allocate(count: 8192)
        var asserts: Span<u32> = Span<u32>.allocate(count: 2048)
        defer {
            syms.deallocate()
            symVal.deallocate()
            nodes.deallocate()
            argsPool.deallocate()
            asserts.deallocate()
        }
        var pSt: Span<u32> = [0, 0, 0, 0, 0]
        if !SmtParser.parseScript(src, srcLen: srcLen, &syms, &symVal, &nodes, &argsPool, &asserts, &pSt) {
            return 2
        }
        SmtSolver.copySymMeta(syms, symCount: pSt[1] as usize, &outSymMeta)
        SmtSolver.blastAndSolve(nodes, argsPool, syms, asserts, pSt, maxConflicts: maxConflicts, certifyRup: certifyRup, &outModelVals, &outStats)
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
        var dummyMeta: Span<u32> = Span<u32>(stack: 4)
        SmtSolver.checkScriptWithMeta(src, srcLen: srcLen, maxConflicts: maxConflicts, certifyRup: certifyRup, &outModelVals, &dummyMeta, &outStats)
    }
}

/// Top-level C-ABI bootstrap entry point for Stage-0 `AlVerify` & `AlAuditKernel` (`CAlBootstrap`):
/// solves an SMT-LIB2 `QF_ABV` + `EUF` script with optional independent RUP UNSAT certification.
/// Returns: `0` = UNSAT (RUP-verified when `certifyRup != 0`), `1` = SAT, `2` = UNKNOWN/ERROR, `3` = RUP_FAILED.
pub fun al_smt_check_certified(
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

suite "std.formal.smt_solver — Pure-al QF_ABV + EUF + RUP-Certified SMT-LIB2 Solver" {
    test "proves QF_BV arithmetic identity UNSAT with independent RUP certificate" {
        let script: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 16))\n(declare-const y (_ BitVec 16))\n(assert (not (= (bvadd x y) (bvadd y x))))\n(check-sat)\n"
        var model: Span<u64> = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r: u32 = SmtSolver.checkScript(script, srcLen: script.count, maxConflicts: 100_000, certifyRup: true, &model, &stats)
        r == 0 && stats[1] > 0
    }

    test "finds concrete SAT counterexample model for QF_BV inequality" {
        let script: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (= (bvadd x (_ bv5 8)) (_ bv12 8)))\n(check-sat)\n"
        var model: Span<u64> = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r: u32 = SmtSolver.checkScript(script, srcLen: script.count, maxConflicts: 100_000, certifyRup: false, &model, &stats)
        r == 1 && model[0] == 7
    }

    test "proves QF_ABV select-over-store and EUF congruence UNSAT with RUP certification" {
        let abv: Span<u8> = "(set-logic QF_ABV)\n(declare-const a (Array (_ BitVec 8) (_ BitVec 8)))\n(declare-const i (_ BitVec 8))\n(declare-const j (_ BitVec 8))\n(declare-const v (_ BitVec 8))\n(assert (distinct i j))\n(assert (not (= (select (store (store a i v) j (_ bv9 8)) i) v)))\n(check-sat)\n"
        let euf: Span<u8> = "(set-logic QF_BV)\n(declare-fun f ((_ BitVec 8)) (_ BitVec 8))\n(declare-const x (_ BitVec 8))\n(declare-const y (_ BitVec 8))\n(assert (= x y))\n(assert (not (= (f x) (f y))))\n(check-sat)\n"
        var model: Span<u64> = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r1: u32 = SmtSolver.checkScript(abv, srcLen: abv.count, maxConflicts: 100_000, certifyRup: true, &model, &stats)
        let r2: u32 = SmtSolver.checkScript(euf, srcLen: euf.count, maxConflicts: 100_000, certifyRup: true, &model, &stats)
        r1 == 0 && r2 == 0
    }

    test "proves unsigned division identity x = (x/3)*3 + (x%3) UNSAT with RUP certification" {
        let divScript: Span<u8> = "(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (bvugt x (_ bv0 8)))\n(assert (not (= (bvadd (bvmul (bvudiv x (_ bv3 8)) (_ bv3 8)) (bvurem x (_ bv3 8))) x)))\n(check-sat)\n"
        var model: Span<u64> = Span<u64>(stack: 8)
        var stats: Span<u32> = [0, 0]
        let r: u32 = SmtSolver.checkScript(divScript, srcLen: divScript.count, maxConflicts: 100_000, certifyRup: true, &model, &stats)
        r == 0
    }

    test "proves ((as const (Array ...)) 0) constant array read-over-write and C-ABI al_smt_check_certified" {
        let script: Span<u8> = "(set-logic QF_ABV)\n(declare-const i (_ BitVec 8))\n(assert (not (= (select (store ((as const (Array (_ BitVec 8) (_ BitVec 8))) (_ bv0 8)) (_ bv3 8) (_ bv42 8)) (_ bv5 8)) (_ bv0 8))))\n(check-sat)\n"
        var model: Span<u64> = Span<u64>(stack: 8)
        var symMeta: Span<u32> = Span<u32>(stack: 24)
        var stats: Span<u32> = [0, 0, 0, 0]
        let r: u32 = al_smt_check_certified(script, srcLen: script.count, maxConflicts: 100_000, certifyRup: 1, &model, &symMeta, &stats)
        r == 0 && stats[2] == 1
    }
}
