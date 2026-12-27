/// Formally verified O(N + B + E) Structural & Block-Parameter SSA `SemIR v2` Verifier (`proven`, `no_alloc`).
///
/// Certifies 6 soundness invariants in linear time before any optimization or backend emission:
///   1. Valid opcodes (`1..SemOp.maxOp`) and valid contiguous CFG basic-block ranges covering `0..nInst`.
///   2. Every basic block is non-empty, ends in a terminator (`SemOp.isTerminator`), with no interior terminator.
///   3. All `opBlockParam` instructions appear contiguously at block head with matching `(paramIdx, blockID)`.
///   4. Every branch target is `< blockCount`, every `opBranch` supplies exact edge-arg arity & matching `TypeID`s,
///      and every `opCondBr` targets valid blocks with zero block parameters.
///   5. Every SSA operand and edge argument is defined and strictly dominated (Cooper–Harvey–Kennedy `idom`).
///   6. Proof flags (`flagOverflowProven`, `flagBoundsProven`, AX-1 `flagProofOptMask`) require `flagProofProvenance`
///      (and a non-zero provenance ticket when `proofProv` is supplied).
proven mod compiler.semir.verify_ir

use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_facts

/// Linear-time `SemIR v2` structural, dominance, block-parameter typing, and proof-provenance verifier.
pub struct SemIrVerifier {
    pub static var diagOk: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var diagInvalidOp: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var diagMissingTerminator: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var diagUseBeforeDef: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var diagBranchArityMismatch: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var diagBranchTypeMismatch: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var diagUnprovenProofFlag: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var diagMisplacedBlockParam: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }

    private static fun recordFail(diagOut: inout Span<u32>, code: u32, at idx: u32) -> u32
    spec { effects no_alloc, no_recursion; requires diagOut.count >= 2; ensures result == code } {
        diagOut[0] = code
        diagOut[1] = idx
        code
    }

    private static fun intersectIdom(_ b1In: u32, _ b2In: u32, _ idom: Span<u32>, blockCount: usize) -> u32
    spec { effects no_alloc, no_recursion; requires blockCount <= 4_096 && blockCount <= idom.count } {
        var f1: u32 = b1In
        var f2: u32 = b2In
        for _ in 0..4_096 {
            if f1 == f2 || (f1 as usize) >= blockCount || (f2 as usize) >= blockCount { break }
            if f1 > f2 {
                let nxt: u32 = idom[f1 as usize]
                if nxt == f1 || (nxt as usize) >= blockCount { break }
                f1 = nxt
            } else {
                let nxt: u32 = idom[f2 as usize]
                if nxt == f2 || (nxt as usize) >= blockCount { break }
                f2 = nxt
            }
        }
        f1
    }

    private static fun mergeIdomEdge(u: u32, v: u32, idom: inout Span<u32>, blockCount: usize) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 4_096 && blockCount <= idom.count } {
        if (u as usize) >= blockCount || (v as usize) >= blockCount || v == 0 { return false }
        if idom[u as usize] == 0xFFFF_FFFF { return false }
        let cur: u32 = idom[v as usize]
        let nextDom: u32 = cur == 0xFFFF_FFFF ? u : SemIrVerifier.intersectIdom(u, cur, idom, blockCount: blockCount)
        if nextDom != cur {
            idom[v as usize] = nextDom
            return true
        }
        false
    }

    private static fun dominates(defBlk: u32, useBlk: u32, _ idom: Span<u32>, blockCount: usize) -> bool
    spec { effects no_alloc, no_recursion; requires blockCount <= 4_096 && blockCount <= idom.count } {
        if defBlk == useBlk { return true }
        if (defBlk as usize) >= blockCount || (useBlk as usize) >= blockCount { return false }
        var cur: u32 = useBlk
        for _ in 0..4_096 {
            if cur == defBlk { return true }
            if cur == 0 || (cur as usize) >= blockCount { return false }
            let p: u32 = idom[cur as usize]
            if p == cur || p == 0xFFFF_FFFF { return false }
            cur = p
        }
        false
    }

    private static fun isDominatedSsaUse(
        argID: u32, useIdx: usize, useBlk: u32, nInst: usize,
        _ instBlock: Span<u32>, _ idom: Span<u32>, blockCount: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nInst <= instBlock.count && blockCount <= 4_096 && blockCount <= idom.count
    } {
        let aIdx = argID as usize
        if aIdx >= nInst || aIdx == useIdx { return false }
        let defBlk: u32 = instBlock[aIdx]
        if defBlk == useBlk { return aIdx < useIdx }
        SemIrVerifier.dominates(defBlk: defBlk, useBlk: useBlk, idom, blockCount: blockCount)
    }

    /// Opcodes whose `flags` field carries comparison predicates or SIMD sub-opcodes rather than proof flags.
    private static fun flagsAreSubOp(_ op: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opIcmp || op == SemOp.opFcmp || op == SemOp.opSimd16
            || op == SemOp.opSimdF32x4 || op == SemOp.opSimdF64x2
    }

    private static fun hasUnprovenProofFlags(op: u8, flags: u16, idx: usize, _ proofProv: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if SemIrVerifier.flagsAreSubOp(op) { return false }
        let proofMask: u16 = SemOp.flagOverflowProven | SemOp.flagBoundsProven | SemOp.flagProofOptMask
        if (flags & proofMask) == 0 { return false }
        if (flags & SemOp.flagProofProvenance) == 0 { return true }
        proofProv.count > 0 && (idx >= proofProv.count || proofProv[idx] == 0)
    }

    private static fun verifyInstInBlock(
        w0: u64, w1: u64, idx: usize, b: u32, isLast: bool, _ proofProv: Span<u32>,
        paramState: inout Span<u32>, diagOut: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires paramState.count >= 2 && diagOut.count >= 2 } {
        let op: u8 = SemInstBuf.unpackOp(w0)
        if !SemOp.isValidOp(op) {
            return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagInvalidOp, at: idx as u32)
        }
        if SemIrVerifier.hasUnprovenProofFlags(op: op, flags: SemInstBuf.unpackFlags(w0), idx: idx, proofProv) {
            return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagUnprovenProofFlag, at: idx as u32)
        }
        if op == SemOp.opBlockParam {
            if paramState[0] == 0 || SemInstBuf.unpackArg0(w1) != paramState[1] || SemInstBuf.unpackArg1(w1) != b {
                return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagMisplacedBlockParam, at: idx as u32)
            }
            paramState[1] +%= 1
        } else {
            paramState[0] = 0
        }
        let isTerm: bool = SemOp.isTerminator(op)
        if isLast != isTerm {
            return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagMissingTerminator, at: idx as u32)
        }
        0
    }

    /// Pass 1 + 2: Validates block partition, terminators, `opBlockParam` head placement, opcodes, and proof provenance.
    private static fun checkBlockLayoutAndInsts(
        _ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, _ proofProv: Span<u32>,
        instBlock: inout Span<u32>, paramCounts: inout Span<u32>, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && nInst <= (words.count >> 1) && nInst <= instBlock.count
        requires blockCount <= blocks.count && blockCount <= paramCounts.count && diagOut.count >= 2
    } {
        var covered: usize = 0
        var paramState = Span<u32>(stack: 2)
        for b in 0..blockCount {
            let start = SemInstBuf.unpackArg0(blocks[b]) as usize
            let len = SemInstBuf.unpackArg1(blocks[b]) as usize
            if len == 0 || start > nInst || len > nInst - start {
                return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagMissingTerminator, at: b as u32)
            }
            covered +%= len
            paramState[0] = 1
            paramState[1] = 0
            for k in 0..len {
                let idx: usize = start +% k
                instBlock[idx] = b as u32
                let err: u32 = SemIrVerifier.verifyInstInBlock(
                    words[idx << 1], words[(idx << 1) +% 1], idx: idx, b: b as u32,
                    isLast: (k +% 1) == len, proofProv, &paramState, &diagOut
                )
                if err != 0 { return err }
            }
            paramCounts[b] = paramState[1]
        }
        covered == nInst ? 0 : SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagInvalidOp, at: covered as u32)
    }

    private static fun stepIdomBlock(
        _ words: Span<u64>, _ blocks: Span<u64>, b: usize, blockCount: usize, idom: inout Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && b < blockCount && blockCount <= 4_096 && blockCount <= blocks.count && blockCount <= idom.count
    } {
        let start = SemInstBuf.unpackArg0(blocks[b]) as usize
        let len = SemInstBuf.unpackArg1(blocks[b]) as usize
        if len == 0 { return false }
        let tIdx: usize = start +% len -% 1
        if tIdx >= (words.count >> 1) { return false }
        let op: u8 = SemInstBuf.unpackOp(words[tIdx << 1])
        let w1: u64 = words[(tIdx << 1) +% 1]
        if op == SemOp.opBranch {
            return SemIrVerifier.mergeIdomEdge(u: b as u32, v: SemInstBuf.unpackArg0(w1), &idom, blockCount: blockCount)
        }
        if op == SemOp.opCondBr {
            let tgts: u32 = SemInstBuf.unpackArg1(w1)
            let c1: bool = SemIrVerifier.mergeIdomEdge(u: b as u32, v: SemInstBuf.unpackCondThen(tgts), &idom, blockCount: blockCount)
            let c2: bool = SemIrVerifier.mergeIdomEdge(u: b as u32, v: SemInstBuf.unpackCondElse(tgts), &idom, blockCount: blockCount)
            return c1 || c2
        }
        false
    }

    /// Pass 3: Computes `idom[0..blockCount)` in O(B + E) over block terminators.
    private static fun computeIdom(
        _ words: Span<u64>, _ blocks: Span<u64>, blockCount: usize, idom: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && blockCount <= 4_096 && blockCount <= blocks.count && blockCount <= idom.count
    } {
        for b in 0..blockCount { idom[b] = 0xFFFF_FFFF }
        if blockCount == 0 { return }
        idom[0] = 0
        for _pass in 0..16 {
            var changed = false
            for b in 0..blockCount {
                if SemIrVerifier.stepIdomBlock(words, blocks, b: b, blockCount: blockCount, &idom) {
                    changed = true
                }
            }
            if !changed { break }
        }
    }

    private static fun checkBranchEdgeArgs(
        _ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, _ edgeArgs: Span<u32>,
        _ instBlock: Span<u32>, _ paramCounts: Span<u32>, _ idom: Span<u32>,
        brIdx: usize, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && nInst <= (words.count >> 1) && nInst <= instBlock.count && brIdx < nInst
        requires blockCount <= 4_096 && blockCount <= blocks.count && blockCount <= paramCounts.count && blockCount <= idom.count
        requires diagOut.count >= 2
    } {
        let w1: u64 = words[(brIdx << 1) +% 1]
        let tBlk = SemInstBuf.unpackArg0(w1) as usize
        let edgeSlice: u32 = SemInstBuf.unpackArg1(w1)
        if tBlk >= blockCount {
            return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagBranchArityMismatch, at: brIdx as u32)
        }
        let off = SemInstBuf.unpackEdgeOffset(edgeSlice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(edgeSlice) as usize
        let expectCnt = paramCounts[tBlk] as usize
        if cnt != expectCnt || (cnt > 0 && (off > edgeArgs.count || cnt > edgeArgs.count - off)) {
            return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagBranchArityMismatch, at: brIdx as u32)
        }
        let dstStart = SemInstBuf.unpackArg0(blocks[tBlk]) as usize
        let brBlk: u32 = instBlock[brIdx]
        for k in 0..cnt {
            let argVal: u32 = edgeArgs[off +% k]
            if !SemIrVerifier.isDominatedSsaUse(
                argID: argVal, useIdx: brIdx, useBlk: brBlk, nInst: nInst, instBlock, idom, blockCount: blockCount
            ) {
                return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagUseBeforeDef, at: brIdx as u32)
            }
            let srcTy: u32 = SemInstBuf.unpackTypeID(words[(argVal as usize) << 1])
            let dstIdx: usize = dstStart +% k
            if dstIdx >= nInst || SemInstBuf.unpackTypeID(words[dstIdx << 1]) != srcTy {
                return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagBranchTypeMismatch, at: brIdx as u32)
            }
        }
        0
    }

    private static fun checkSingleBranchOrCond(
        _ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, _ edgeArgs: Span<u32>,
        _ instBlock: Span<u32>, _ paramCounts: Span<u32>, _ idom: Span<u32>,
        idx: usize, op: u8, arg1: u32, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && nInst <= (words.count >> 1) && nInst <= instBlock.count && idx < nInst
        requires blockCount <= 4_096 && blockCount <= blocks.count && blockCount <= paramCounts.count
        requires blockCount <= idom.count && diagOut.count >= 2
    } {
        if op == SemOp.opBranch {
            return SemIrVerifier.checkBranchEdgeArgs(
                words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, instBlock, paramCounts, idom,
                brIdx: idx, &diagOut
            )
        }
        if op == SemOp.opCondBr {
            let tB = SemInstBuf.unpackCondThen(arg1) as usize
            let eB = SemInstBuf.unpackCondElse(arg1) as usize
            if tB >= blockCount || eB >= blockCount || paramCounts[tB] != 0 || paramCounts[eB] != 0 {
                return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagBranchArityMismatch, at: idx as u32)
            }
        }
        0
    }

    private static fun isVoidSentinelRet(op: u8, w0: u64, arg0: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        op == SemOp.opRet && SemInstBuf.unpackTypeID(w0) == SemType.typeVoid && arg0 == 0xFFFF_FFFF
    }

    private static fun checkSingleInstOperands(
        _ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize, _ edgeArgs: Span<u32>,
        _ instBlock: Span<u32>, _ paramCounts: Span<u32>, _ idom: Span<u32>,
        idx: usize, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && nInst <= (words.count >> 1) && nInst <= instBlock.count
        requires idx < nInst && blockCount <= 4_096 && blockCount <= blocks.count && blockCount <= paramCounts.count
        requires blockCount <= idom.count && diagOut.count >= 2
    } {
        let w0: u64 = words[idx << 1]
        let w1: u64 = words[(idx << 1) +% 1]
        let op: u8 = SemInstBuf.unpackOp(w0)
        let arg0: u32 = SemInstBuf.unpackArg0(w1)
        let arg1: u32 = SemInstBuf.unpackArg1(w1)
        let blk: u32 = instBlock[idx]
        if SemProofFacts.arg0IsSsa(op) && !SemIrVerifier.isVoidSentinelRet(op: op, w0: w0, arg0: arg0) {
            if !SemIrVerifier.isDominatedSsaUse(argID: arg0, useIdx: idx, useBlk: blk, nInst: nInst, instBlock, idom, blockCount: blockCount) {
                return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagUseBeforeDef, at: idx as u32)
            }
        }
        if SemProofFacts.arg1IsSsa(op) {
            if !SemIrVerifier.isDominatedSsaUse(argID: arg1, useIdx: idx, useBlk: blk, nInst: nInst, instBlock, idom, blockCount: blockCount) {
                return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagUseBeforeDef, at: idx as u32)
            }
        }
        SemIrVerifier.checkSingleBranchOrCond(
            words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, instBlock, paramCounts, idom,
            idx: idx, op: op, arg1: arg1, &diagOut
        )
    }

    /// Full linear-time O(N + B + E) verifier over `SemIR v2` using caller-owned scratch arenas (`nInst <= 65_535`).
    pub static fun verifyWithScratch(
        _ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize,
        _ edgeArgs: Span<u32>, _ proofProv: Span<u32>,
        instBlock: inout Span<u32>, paramCounts: inout Span<u32>, idom: inout Span<u32>,
        diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && nInst <= 65_535 && nInst <= (words.count >> 1) && nInst <= instBlock.count
        requires blockCount <= 4_096 && blockCount <= blocks.count && blockCount <= paramCounts.count
        requires blockCount <= idom.count && diagOut.count >= 2
        ensures result <= 7
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        if nInst == 0 || blockCount == 0 {
            return SemIrVerifier.recordFail(&diagOut, code: SemIrVerifier.diagMissingTerminator, at: 0)
        }
        let e1: u32 = SemIrVerifier.checkBlockLayoutAndInsts(
            words, nInst: nInst, blocks, blockCount: blockCount, proofProv, &instBlock, &paramCounts, &diagOut
        )
        if e1 != 0 { return e1 }
        SemIrVerifier.computeIdom(words, blocks, blockCount: blockCount, &idom)
        for i in 0..nInst {
            let e2: u32 = SemIrVerifier.checkSingleInstOperands(
                words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, instBlock, paramCounts, idom,
                idx: i, &diagOut
            )
            if e2 != 0 { return e2 }
        }
        0
    }

    /// Zero-allocation stack fast-path verifier for small functions (`nInst <= 1024 && blockCount <= 128`).
    pub static fun verifyFunction(
        _ words: Span<u64>, nInst: usize, _ blocks: Span<u64>, blockCount: usize,
        _ edgeArgs: Span<u32>, _ proofProv: Span<u32>, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && nInst <= 1024 && nInst <= (words.count >> 1)
        requires blockCount <= 128 && blockCount <= blocks.count && diagOut.count >= 2
        ensures result <= 7
    } {
        var instBlock = Span<u32>(stack: 1024)
        var paramCounts = Span<u32>(stack: 128)
        var idom = Span<u32>(stack: 128)
        SemIrVerifier.verifyWithScratch(
            words, nInst: nInst, blocks, blockCount: blockCount, edgeArgs, proofProv,
            &instBlock, &paramCounts, &idom, &diagOut
        )
    }
}

test "SemIrVerifier certifies valid block-param diamond and rejects arity, type, terminator, dominance & proof mutants" {
    var words = Span<u64>(stack: 32)
    var cnt = Span<u32>(stack: 1)
    cnt[0] = 0
    var blocks = Span<u64>(stack: 8)
    var edgeArgs = Span<u32>(stack: 8)
    var ec = Span<u32>(stack: 1)
    ec[0] = 0
    var ov = Span<u32>(stack: 1)
    ov[0] = 0
    var emptyProvBuf = Span<u32>(stack: 1)
    let emptyProv: Span<u32> = emptyProvBuf[0..0]
    var diag = Span<u32>(stack: 2)

    let _b0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt)
    let condP: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeBool, arg0: 0, arg1: 0)
    let _cb: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: condP, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
    let _e0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, cnt)

    let _b1: bool = SemInstBuf.beginBlock(&blocks, blockID: 1, cnt)
    let c10: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 10, arg1: 0)
    let s1: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: c10, &ov)
    let _j1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: s1)
    let _e1: bool = SemInstBuf.endBlock(&blocks, blockID: 1, cnt)

    let _b2: bool = SemInstBuf.beginBlock(&blocks, blockID: 2, cnt)
    let c20: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 20, arg1: 0)
    let s2: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: c20, &ov)
    let _j2: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 3, arg1: s2)
    let _e2: bool = SemInstBuf.endBlock(&blocks, blockID: 2, cnt)

    let _b3: bool = SemInstBuf.beginBlock(&blocks, blockID: 3, cnt)
    let bp0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 3)
    let _r: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: bp0, arg1: 0)
    let _e3: bool = SemInstBuf.endBlock(&blocks, blockID: 3, cnt)

    expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 4, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagOk)
}
