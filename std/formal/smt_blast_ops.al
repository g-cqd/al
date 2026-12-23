/// Pure-`al` SMT-LIB2 Boolean/bitvector blasters, Ackermannization & model extractor (`std/formal/smt_blast_ops.al`).
///
/// ```al
/// let satVals: Span<u8> = [0, 1, 2, 1]
/// expect(SmtBlastOps.evalBitValue(satVals, 2) && !SmtBlastOps.evalBitValue(satVals, 3))
/// ```
proven mod al.std.formal.smt_blast_ops

use al.std.formal.smt_blast

/// Bit-blasting primitives, Ackermannization congruence axioms, and SAT model extraction for [[SmtSolver]].
pub struct SmtBlastOps: Sendable {
    /// Public fun `nodeKind`.
    pub static fun nodeKind(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6] }
    /// Public fun `nodeSort`.
    pub static fun nodeSort(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 1] }
    /// Public fun `nodeA`.
    pub static fun nodeA(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 2] }
    /// Public fun `nodeB`.
    pub static fun nodeB(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 3] }
    /// Public fun `nodeC`.
    pub static fun nodeC(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 4] }
    /// Public fun `nodeD`.
    pub static fun nodeD(_ nodes: Span<u32>, _ id: u32) -> u32 { nodes[(id as usize) *% 6 +% 5] }

    /// Public fun `ensureSymBits`.
    pub static fun ensureSymBits(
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

    /// Public fun `blastConst`.
    pub static fun blastConst(
        _ nodes: Span<u32>,
        id: u32,
        bitPool: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let k: u32 = SmtBlastOps.nodeKind(nodes, id)
        let sort: u32 = SmtBlastOps.nodeSort(nodes, id)
        if k == 1 {
            let off: usize = SmtBlast.allocBits(width: 1, &bs)
            if off < bitPool.count {
                bitPool[off] = SmtBlastOps.nodeA(nodes, id) != 0 ? 2 : 3
            }
            return off
        }
        let w = sort as usize
        let off: usize = SmtBlast.allocBits(width: w, &bs)
        if off +% w > bitPool.count {
            bs[3] = 1
            return 0
        }
        let lo: u32 = SmtBlastOps.nodeA(nodes, id)
        let hi: u32 = SmtBlastOps.nodeB(nodes, id)
        for i in 0..w {
            let bit: u32 = i < 32
            ? ((lo >> (i as u32)) & 1)
            : (i < 64 ? ((hi >> ((i -% 32) as u32)) & 1) : 0)
            bitPool[off +% i] = bit != 0 ? 2 : 3
        }
        off
    }

    /// Public fun `blastBoolOp`.
    pub static fun blastBoolOp(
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

    /// Public fun `blastBvBitwise`.
    pub static fun blastBvBitwise(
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
            if kind == 12 {
                bitPool[out +% i] = a ^ 1
            }
            else if kind == 14 {
                bitPool[out +% i] = SmtBlast.gateAnd(a, bitPool[bOff +% i], &cnf, &bs)
            }
            else if kind == 15 {
                bitPool[out +% i] = SmtBlast.gateOr(a, bitPool[bOff +% i], &cnf, &bs)
            }
            else {
                bitPool[out +% i] = SmtBlast.gateXor(a, bitPool[bOff +% i], &cnf, &bs)
            }
        }
        out
    }

    /// Public fun `blastBvCmp`.
    pub static fun blastBvCmp(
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

    /// Public fun `blastBvArith`.
    pub static fun blastBvArith(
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

    /// Public fun `blastBvStruct`.
    pub static fun blastBvStruct(
        kind: u32,
        _ nodes: Span<u32>,
        id: u32,
        aOff: usize,
        bOff: usize,
        bitPool: inout Span<u32>,
        bs: inout Span<u32>
    ) -> usize {
        let outW = SmtBlastOps.nodeSort(nodes, id) as usize
        let out: usize = SmtBlast.allocBits(width: outW, &bs)
        if out +% outW > bitPool.count {
            bs[3] = 1
            return 0
        }
        if kind == 35 {
            let wb = SmtBlastOps.nodeSort(nodes, SmtBlastOps.nodeB(nodes, id)) as usize
            let wa = SmtBlastOps.nodeSort(nodes, SmtBlastOps.nodeA(nodes, id)) as usize
            for i in 0..wb {
                bitPool[out +% i] = bitPool[bOff +% i]
            }
            for i in 0..wa {
                bitPool[out +% wb +% i] = bitPool[aOff +% i]
            }
            return out
        }
        if kind == 36 {
            let lo = SmtBlastOps.nodeD(nodes, id) as usize
            for i in 0..outW {
                bitPool[out +% i] = bitPool[aOff +% lo +% i]
            }
            return out
        }
        let aw = SmtBlastOps.nodeSort(nodes, SmtBlastOps.nodeA(nodes, id)) as usize
        let fill: u32 = (kind == 38 && aw > 0) ? bitPool[aOff +% aw -% 1] : 3
        for i in 0..outW {
            bitPool[out +% i] = i < aw ? bitPool[aOff +% i] : fill
        }
        out
    }

    /// Public fun `bitsAreDistinctConst`.
    pub static fun bitsAreDistinctConst(_ bitPool: Span<u32>, aOff: usize, bOff: usize, w: usize) -> bool {
        for i in 0..w {
            let a: u32 = bitPool[aOff +% i]
            let b: u32 = bitPool[bOff +% i]
            if (a == 2 && b == 3) || (a == 3 && b == 2) {
                return true
            }
        }
        false
    }

    /// Public fun `emitArrayAckermann`.
    pub static fun emitArrayAckermann(
        _ work: Span<u32>,
        _ bitPool: Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) {
        let rc = bs[4] as usize
        let rBase = bs[8] as usize
        for i in 0..rc {
            for j in (i +% 1)..rc {
                let bi: usize = rBase +% (i *% 5)
                let bj: usize = rBase +% (j *% 5)
                if work[bi] == work[bj] && work[bi +% 2] == work[bj +% 2] {
                    let aOff = work[bi +% 1] as usize
                    let bOff = work[bj +% 1] as usize
                    let idxW = work[bi +% 2] as usize
                    if SmtBlastOps.bitsAreDistinctConst(bitPool, aOff: aOff, bOff: bOff, w: idxW) {
                        continue
                    }
                    let idxEq: u32 = SmtBlast.bvEq(bitPool, aOff: aOff, bOff: bOff, w: idxW, &cnf, &bs)
                    let valEq: u32 = SmtBlast.bvEq(bitPool, aOff: work[bi +% 3] as usize, bOff: work[bj +% 3] as usize, w: work[bi +% 4] as usize, &cnf, &bs)
                    SmtBlast.addClause2(idxEq ^ 1, valEq, &cnf, &bs)
                }
            }
        }
    }

    /// Public fun `emitUfAckermann`.
    pub static fun emitUfAckermann(
        _ nodes: Span<u32>,
        _ work: Span<u32>,
        _ bitPool: Span<u32>,
        cnf: inout Span<u32>,
        bs: inout Span<u32>
    ) {
        let uc = bs[5] as usize
        let uBase = bs[9] as usize
        let mBase = bs[6] as usize
        let aBase = bs[10] as usize
        for i in 0..uc {
            for j in (i +% 1)..uc {
                let bi: usize = uBase +% (i *% 4)
                let bj: usize = uBase +% (j *% 4)
                let ni: u32 = work[bi]
                let nj: u32 = work[bj]
                let argc = SmtBlastOps.nodeC(nodes, ni) as usize
                if work[bi +% 3] == work[bj +% 3] && argc == (SmtBlastOps.nodeC(nodes, nj) as usize) {
                    var allEq: u32 = 2
                    let si: usize = aBase +% (SmtBlastOps.nodeB(nodes, ni) as usize)
                    let sj: usize = aBase +% (SmtBlastOps.nodeB(nodes, nj) as usize)
                    for k in 0..argc {
                        let ai: u32 = work[si +% k]
                        let aj: u32 = work[sj +% k]
                        let aw: u32 = SmtBlastOps.nodeSort(nodes, ai)
                        let eq: u32 = SmtBlast.bvEq(bitPool, aOff: work[mBase +% (ai as usize)] as usize, bOff: work[mBase +% (aj as usize)] as usize, w: aw == 0 ? 1 : (aw as usize), &cnf, &bs)
                        allEq = SmtBlast.gateAnd(allEq, eq, &cnf, &bs)
                    }
                    let valEq: u32 = SmtBlast.bvEq(bitPool, aOff: work[bi +% 1] as usize, bOff: work[bj +% 1] as usize, w: work[bi +% 2] as usize, &cnf, &bs)
                    SmtBlast.addClause2(allEq ^ 1, valEq, &cnf, &bs)
                }
            }
        }
    }

    /// Public fun `evalBitValue`.
    pub static fun evalBitValue(_ satVals: Span<u8>, _ lit: u32) -> bool {
        let v = (lit >> 1) as usize
        v < satVals.count && satVals[v] == ((lit & 1) == 0 ? 1 : 2)
    }

    /// Public fun `extractModel`.
    pub static fun extractModel(
        _ syms: Span<u32>,
        symCount: usize,
        _ work: Span<u32>,
        symBitsBase: usize,
        _ bitPool: Span<u32>,
        _ satVals: Span<u8>,
        outModelVals: inout Span<u64>
    ) {
        for sid in 0..symCount {
            if sid >= outModelVals.count {
                break
            }
            let off: u32 = work[symBitsBase +% sid]
            let sort: u32 = syms[sid *% 4 +% 2]
            if off == 0xFFFF_FFFF || sort >= 0x10000 {
                outModelVals[sid] = 0
                continue
            }
            let w: usize = sort == 0 ? 1 : (sort > 64 ? 64 : (sort as usize))
            var val: u64 = 0
            for i in 0..w {
                if SmtBlastOps.evalBitValue(satVals, bitPool[(off as usize) +% i]) {
                    val = val | (1 << (i as u64))
                }
            }
            outModelVals[sid] = val
        }
    }
}

suite "SmtBlastOps Model Extraction & Literal Evaluation" {
    test "evalBitValue and extractModel decode SAT assignments into 64-bit bitvector values" {
        // satVals: var 1 = TRUE(1), var 2 = FALSE(2), var 3 = TRUE(1)
        let satVals: Span<u8> = [0, 1, 2, 1]
        expect(SmtBlastOps.evalBitValue(satVals, 2)) // +v1
        expect(!SmtBlastOps.evalBitValue(satVals, 3)) // -v1
        expect(!SmtBlastOps.evalBitValue(satVals, 4)) // +v2
        expect(SmtBlastOps.evalBitValue(satVals, 5)) // -v2

        // 1 symbol of width 3 with bitPool [2 (+v1=1), 4 (+v2=0), 6 (+v3=1)] -> 0b101 = 5
        let syms: Span<u32> = [0, 1, 3, 0]
        let work: Span<u32> = [0]
        let bitPool: Span<u32> = [2, 4, 6]
        var outVals = Span<u64>(stack: 2)
        SmtBlastOps.extractModel(syms, symCount: 1, work, symBitsBase: 0, bitPool, satVals, &outVals)
        expect(outVals[0] == 5)
    }
}
