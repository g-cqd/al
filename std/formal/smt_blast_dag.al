/// `al` recursive DAG bit-blaster (array select/store, UF calls & compound expressions).
///
/// ```al
/// expect(!SmtBlastDag.hasSecondOperand(4) && SmtBlastDag.hasSecondOperand(17))
/// ```
proven mod al.std.formal.smt_blast_dag

use al.std.formal.smt_blast
use al.std.formal.smt_blast_ops

/// Recursive DAG bit-blasting engine shared by [[SmtSolver]].
pub struct SmtBlastDag: Sendable {
    /// Public fun `recordBaseArrayRead`.
    pub static fun recordBaseArrayRead(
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
        for i in 0..elemW {
            bitPool[resOff +% i] = SmtBlast.freshVar(&bs)
        }
        let rIdx = bs[4] as usize
        let base: usize = (bs[8] as usize) +% (rIdx *% 5)
        if base +% 5 > work.count {
            bs[3] = 1
            return 0
        }
        work[base] = arrSymId
        work[base +% 1] = idxOff as u32
        work[base +% 2] = idxW as u32
        work[base +% 3] = resOff as u32
        work[base +% 4] = elemW as u32
        bs[4] = (rIdx +% 1) as u32
        resOff
    }

    /// Recursively eliminates `select(store(arr, wIdx, wVal), rIdx)` and `select(ite(c, a1, a2), rIdx)`.
    pub static fun blastSelect(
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
        let ak: u32 = SmtBlastOps.nodeKind(nodes, arrNode)
        if ak == 3 {
            let aliasSlot: usize = (bs[7] as usize) +% (SmtBlastOps.nodeA(nodes, arrNode) as usize)
            if aliasSlot < work.count && work[aliasSlot] != 0xFFFF_FFFF {
                return SmtBlastDag.blastSelect(nodes, arrNode: work[aliasSlot], idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            }
        }
        if ak == 42 {
            return SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeA(nodes, arrNode), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        }
        let arrSort: u32 = SmtBlastOps.nodeSort(nodes, arrNode)
        let idxW = ((arrSort >> 8) & 0xFF) as usize
        let elemW = (arrSort & 0xFF) as usize
        if ak == 40 {
            let wIdxOff: usize = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeB(nodes, arrNode), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let wValOff: usize = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeC(nodes, arrNode), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let sameIdx: u32 = SmtBlast.bvEq(bitPool, aOff: wIdxOff, bOff: idxOff, w: idxW, &cnf, &bs)
            if sameIdx == 2 {
                return wValOff
            }
            let prevOff: usize = SmtBlastDag.blastSelect(nodes, arrNode: SmtBlastOps.nodeA(nodes, arrNode), idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            return SmtBlast.bvIte(&bitPool, cond: sameIdx, tOff: wValOff, eOff: prevOff, w: elemW, &cnf, &bs)
        }
        if ak == 11 {
            let cOff: usize = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeA(nodes, arrNode), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let tOff: usize = SmtBlastDag.blastSelect(nodes, arrNode: SmtBlastOps.nodeB(nodes, arrNode), idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            let eOff: usize = SmtBlastDag.blastSelect(nodes, arrNode: SmtBlastOps.nodeC(nodes, arrNode), idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            return SmtBlast.bvIte(&bitPool, cond: bitPool[cOff], tOff: tOff, eOff: eOff, w: elemW, &cnf, &bs)
        }
        SmtBlastDag.recordBaseArrayRead(arrSymId: SmtBlastOps.nodeA(nodes, arrNode), idxOff: idxOff, idxW: idxW, elemW: elemW, &work, &bitPool, &bs)
    }

    /// Public fun `blastUfNode`.
    pub static fun blastUfNode(
        _ nodes: Span<u32>,
        id: u32,
        work: inout Span<u32>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>,
        depth: u32
    ) -> usize {
        let argBase: usize = (bs[10] as usize) +% (SmtBlastOps.nodeB(nodes, id) as usize)
        let argc = SmtBlastOps.nodeC(nodes, id) as usize
        for i in 0..argc {
            let argNode: u32 = work[argBase +% i]
            let _a: usize = SmtBlastDag.blastNode(nodes, id: argNode, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        }
        let retSort: u32 = SmtBlastOps.nodeSort(nodes, id)
        let w: usize = retSort == 0 ? 1 : (retSort as usize)
        let resOff: usize = SmtBlast.allocBits(width: w, &bs)
        if resOff +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        for i in 0..w {
            bitPool[resOff +% i] = SmtBlast.freshVar(&bs)
        }
        let uIdx = bs[5] as usize
        let base: usize = (bs[9] as usize) +% (uIdx *% 4)
        if base +% 4 > work.count {
            bs[3] = 1
            return 0
        }
        work[base] = id
        work[base +% 1] = resOff as u32
        work[base +% 2] = w as u32
        work[base +% 3] = SmtBlastOps.nodeA(nodes, id)
        bs[5] = (uIdx +% 1) as u32
        resOff
    }

    /// Public fun `isBitwiseKind`.
    pub static fun isBitwiseKind(_ k: u32) -> bool {
        k == 12 || k == 14 || k == 15 || k == 16
    }

    /// Public fun `blastCompound`.
    pub static fun blastCompound(
        _ nodes: Span<u32>,
        id: u32,
        _ ops: Span<usize>,
        bitPool: inout Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let kind: u32 = SmtBlastOps.nodeKind(nodes, id)
        let sort: u32 = SmtBlastOps.nodeSort(nodes, id)
        if kind == 11 && sort > 0 && sort < 0x10000 {
            return SmtBlast.bvIte(&bitPool, cond: bitPool[ops[0]], tOff: ops[1], eOff: ops[2], w: sort as usize, &cnf, &bs)
        }
        if kind <= 11 {
            let aSort: u32 = SmtBlastOps.nodeSort(nodes, SmtBlastOps.nodeA(nodes, id))
            return SmtBlastOps.blastBoolOp(kind: kind, ops, aSort: aSort, &bitPool, &cnf, &bs)
        }
        if SmtBlastDag.isBitwiseKind(kind) {
            return SmtBlastOps.blastBvBitwise(kind: kind, aOff: ops[0], bOff: ops[1], w: sort as usize, &bitPool, &cnf, &bs)
        }
        if kind <= 26 {
            return SmtBlastOps.blastBvArith(kind: kind, aOff: ops[0], bOff: ops[1], w: sort as usize, &bitPool, &cnf, &bs)
        }
        if kind <= 34 {
            let aw = SmtBlastOps.nodeSort(nodes, SmtBlastOps.nodeA(nodes, id)) as usize
            return SmtBlastOps.blastBvCmp(kind: kind, aOff: ops[0], bOff: ops[1], w: aw, &bitPool, &cnf, &bs)
        }
        SmtBlastOps.blastBvStruct(kind: kind, nodes, id: id, aOff: ops[0], bOff: ops[1], &bitPool, &bs)
    }

    /// Public fun `hasSecondOperand`.
    pub static fun hasSecondOperand(_ kind: u32) -> bool {
        kind != 4 && kind != 12 && kind != 13 && kind != 36 && kind != 37 && kind != 38
    }

    /// Public fun `blastOperatorNode`.
    pub static fun blastOperatorNode(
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
        ops[0] = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeA(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        if SmtBlastDag.hasSecondOperand(kind) {
            ops[1] = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeB(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        }
        if kind == 11 {
            ops[2] = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeC(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        }
        SmtBlastDag.blastCompound(nodes, id: id, ops, &bitPool, &cnf, &bs)
    }

    /// Public fun `blastNode`.
    pub static fun blastNode(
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
        let kind: u32 = SmtBlastOps.nodeKind(nodes, id)
        var resOff: usize = 0
        if kind == 1 || kind == 2 {
            resOff = SmtBlastOps.blastConst(nodes, id: id, &bitPool, &bs)
        } else if kind == 3 {
            resOff = SmtBlastOps.ensureSymBits(sid: SmtBlastOps.nodeA(nodes, id), sort: SmtBlastOps.nodeSort(nodes, id), &work, &bitPool, &bs)
        } else if kind == 39 {
            let idxOff: usize = SmtBlastDag.blastNode(nodes, id: SmtBlastOps.nodeB(nodes, id), &work, &bitPool, &cnf, &bs, depth: depth +% 1)
            resOff = SmtBlastDag.blastSelect(nodes, arrNode: SmtBlastOps.nodeA(nodes, id), idxOff: idxOff, &work, &bitPool, &cnf, &bs, depth: depth +% 1)
        } else if kind == 41 {
            resOff = SmtBlastDag.blastUfNode(nodes, id: id, &work, &bitPool, &cnf, &bs, depth: depth)
        } else {
            resOff = SmtBlastDag.blastOperatorNode(nodes, id: id, kind: kind, &work, &bitPool, &cnf, &bs, depth: depth)
        }
        work[memoSlot] = resOff as u32
        resOff
    }
}

suite "SmtBlastDag Memoized Bit-Blasting & Arity Classification" {
    test "hasSecondOperand distinguishes unary vs binary SMT operators" {
        expect(!SmtBlastDag.hasSecondOperand(4))
        expect(!SmtBlastDag.hasSecondOperand(12))
        expect(!SmtBlastDag.hasSecondOperand(13))
        expect(SmtBlastDag.hasSecondOperand(17))
        expect(SmtBlastDag.hasSecondOperand(27))
    }
}
