/// BSOTA-47 Wave 61-A: `SemIR v2` Typed Block-Parameter SSA, Dynamic Arena (>128 insts),
/// O(N) `SemIrVerifier` (Valid + 6 Malformed Mutants), Wave-63 Opcodes & Direct `SemCfgLower` Tests (`proven`).
proven mod compiler.tests.t_bsota47_semir_v2_block_params

use compiler.semir.inst
use compiler.semir.lower_ast
use compiler.semir.lower_cfg
use compiler.semir.pipeline
use compiler.semir.types
use compiler.semir.verify_ir
use compiler.semir.verify_octagon

/// Builds a valid 4-way diamond merging 4 arms into one block with 2 typed block parameters `(u64, bool)`.
private fun buildFourWayDiamond(
    words: inout Span<u64>, cnt: inout Span<u32>,
    blocks: inout Span<u64>, edgeArgs: inout Span<u32>, ec: inout Span<u32>, ov: inout Span<u32>
) -> usize
spec { effects no_alloc, no_recursion; requires cnt.count >= 1 && ec.count >= 1 && ov.count >= 1 && words.count <= 2_000_000 } {
    cnt[0] = 0
    ec[0] = 0
    ov[0] = 0
    // Blk 0: cond0, cond1 -> opCondBr(1, 2)
    let _b0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt)
    let c0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeBool, arg0: 0, arg1: 0)
    let c1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeBool, arg0: 1, arg1: 0)
    let _j0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: c0, arg1: SemInstBuf.packCondTargets(thenBlk: 1, elseBlk: 2))
    let _e0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, cnt)

    // Blk 1 -> opCondBr(3, 4); Blk 2 -> opCondBr(5, 6)
    let _b1: bool = SemInstBuf.beginBlock(&blocks, blockID: 1, cnt)
    let _j1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: c1, arg1: SemInstBuf.packCondTargets(thenBlk: 3, elseBlk: 4))
    let _e1: bool = SemInstBuf.endBlock(&blocks, blockID: 1, cnt)

    let _b2: bool = SemInstBuf.beginBlock(&blocks, blockID: 2, cnt)
    let _j2: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: c1, arg1: SemInstBuf.packCondTargets(thenBlk: 5, elseBlk: 6))
    let _e2: bool = SemInstBuf.endBlock(&blocks, blockID: 2, cnt)

    // Arms 3, 4, 5, 6 each pass 2 typed args (u64, bool) to merge block 7!
    var pair = Span<u32>(stack: 2)
    for arm in 0..4 {
        let blkID: usize = 3 +% arm
        let _ba: bool = SemInstBuf.beginBlock(&blocks, blockID: blkID, cnt)
        let v: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: ((arm +% 1) *% 10) as u32, arg1: 0)
        let flg: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeBool, arg0: (arm & 1) as u32, arg1: 0)
        pair[0] = v
        pair[1] = flg
        let sl: u32 = SemInstBuf.appendEdgeArgs(&edgeArgs, &ec, pair, count: 2, &ov)
        let _br: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 7, arg1: sl)
        let _ea: bool = SemInstBuf.endBlock(&blocks, blockID: blkID, cnt)
    }

    // Merge Blk 7: bp0(u64), bp1(bool) -> ret(bp0)
    let _b7: bool = SemInstBuf.beginBlock(&blocks, blockID: 7, cnt)
    let bp0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 7)
    let _bp1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeBool, arg0: 1, arg1: 7)
    let _ret: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: bp0, arg1: 0)
    let _e7: bool = SemInstBuf.endBlock(&blocks, blockID: 7, cnt)
    8
}

suite "BSOTA-47 W61-A — SemIR v2 Block-Param SSA, Dynamic Arena & O(N) SemIrVerifier" {
    test "4-way diamond & counted loop with typed block parameters certify cleanly under SemIrVerifier & Octagon" {
        var words = Span<u64>(stack: 64)
        var cnt = Span<u32>(stack: 1)
        var blocks = Span<u64>(stack: 16)
        var edgeArgs = Span<u32>(stack: 32)
        var ec = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        var diag = Span<u32>(stack: 2)
        var stats = Span<u32>(stack: 8)
        let nBlks: usize = buildFourWayDiamond(&words, &cnt, &blocks, &edgeArgs, &ec, &ov)
        expect(ov[0] == 0 && nBlks == 8 && ec[0] == 8)
        let errs: usize = SemPipeline.runOnWordsV2(
            &words, nInst: cnt[0] as usize, blocks, blockCount: nBlks, edgeArgs,
            retQual: 0, nameHash: 0x4701, &stats, &diag
        )
        expect(errs == 0 && diag[0] == SemIrVerifier.diagOk)

        // Counted loop with block param: preheader(0) -> hdr(1, bpI) -> body(2) -> hdr(1) / exit(3)
        cnt[0] = 0
        ec[0] = 0
        let _lb0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt)
        let zeroC: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let nLim: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let initSl: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: zeroC, &ov)
        let _toHdr: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: initSl)
        let _le0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, cnt)

        let _lb1: bool = SemInstBuf.beginBlock(&blocks, blockID: 1, cnt)
        let bpI: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 1)
        let cmp: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: bpI, arg1: nLim)
        let _cbr: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: cmp, arg1: SemInstBuf.packCondTargets(thenBlk: 2, elseBlk: 3))
        let _le1: bool = SemInstBuf.endBlock(&blocks, blockID: 1, cnt)

        let _lb2: bool = SemInstBuf.beginBlock(&blocks, blockID: 2, cnt)
        let loadI: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opLoadSpan, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: nLim, arg1: bpI)
        let oneC: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
        let nextI: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: bpI, arg1: oneC)
        let backSl: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: nextI, &ov)
        let _back: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: backSl)
        let _le2: bool = SemInstBuf.endBlock(&blocks, blockID: 2, cnt)

        let _lb3: bool = SemInstBuf.beginBlock(&blocks, blockID: 3, cnt)
        let _lret: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: bpI, arg1: 0)
        let _le3: bool = SemInstBuf.endBlock(&blocks, blockID: 3, cnt)

        expect(SemOctagonPass.promoteLoopBoundsWithEdges(&words, nInst: cnt[0] as usize, edgeArgs, maxN: 2048) == 2)
        expect((SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: loadI)) & SemOp.flagProofProvenance) != 0)
        var emptyProvBuf = Span<u32>(stack: 1)
        let emptyProv: Span<u32> = emptyProvBuf[0..0]
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 4, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagOk)
    }

    test "520-instruction dynamic-arena function lowers, verifies, and optimizes with zero leaks" {
        var words = Span<u64>.allocate(count: 1_200)
        defer { words.deallocate() }
        var cnt = Span<u32>(stack: 1)
        cnt[0] = 0
        var blocks = Span<u64>(stack: 4)
        var edgeArgs = Span<u32>(stack: 4)
        var stats = Span<u32>(stack: 8)
        var diag = Span<u32>(stack: 2)

        let _b0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt)
        let baseC: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0)
        var acc: u32 = baseC
        // 260 pairs of (const 2, addChecked(acc, 2)) = 520 + 2 = 522 instructions (> 128 old cap!)
        for _ in 0..260 {
            let twoC: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 2, arg1: 0)
            acc = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: acc, arg1: twoC)
        }
        let _r: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: acc, arg1: 0)
        let _e0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, cnt)
        expect(cnt[0] == 522)

        let errs: usize = SemPipeline.runOnWordsV2(
            &words, nInst: cnt[0] as usize, blocks, blockCount: 1, edgeArgs,
            retQual: 0, nameHash: 0x5220, &stats, &diag
        )
        expect(errs == 0 && diag[0] == SemIrVerifier.diagOk)
        // All 260 constant-bounded additions MUST be proven overflow-free with provenance!
        expect(stats[1] == 260 && stats[2] == 0 && stats[3] > 0)
        // Verify provenance bit stamped on promoted inst #260 (acc)
        let lastFlags: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: acc))
        expect((lastFlags & SemOp.flagOverflowProven) != 0 && (lastFlags & SemOp.flagProofProvenance) != 0)
        var emptyProvBuf = Span<u32>(stack: 1)
        let emptyProv: Span<u32> = emptyProvBuf[0..0]
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagOk)
    }

    test "SemIrVerifier rejects all 6 malformed mutants: arity, type, terminator, dominance, provenance & misplaced param" {
        var words = Span<u64>(stack: 64)
        var cnt = Span<u32>(stack: 1)
        var blocks = Span<u64>(stack: 16)
        var edgeArgs = Span<u32>(stack: 32)
        var ec = Span<u32>(stack: 1)
        var ov = Span<u32>(stack: 1)
        var emptyProvBuf = Span<u32>(stack: 1)
        let emptyProv: Span<u32> = emptyProvBuf[0..0]
        var diag = Span<u32>(stack: 2)

        // Mutant 1: Bad branch arity (arm 3 passes 1 arg instead of 2 to merge block 7)
        let nBlks: usize = buildFourWayDiamond(&words, &cnt, &blocks, &edgeArgs, &ec, &ov)
        let arm3Br: u32 = SemInstBuf.unpackArg0(blocks[3]) +% 2
        let _m1: bool = SemInstBuf.patchArgs(&words, id: arm3Br, arg0: 7, arg1: SemInstBuf.packEdgeSlice(offset: 0, count: 1))
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: nBlks, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagBranchArityMismatch)

        // Mutant 2: Branch edge-arg TypeID mismatch (pass u64 where merge block expects bool)
        let _nb2: usize = buildFourWayDiamond(&words, &cnt, &blocks, &edgeArgs, &ec, &ov)
        edgeArgs[1] = edgeArgs[0]
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 8, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagBranchTypeMismatch)

        // Mutant 3: Missing terminator (overwrite block 7 ret with opConst)
        let _nb3: usize = buildFourWayDiamond(&words, &cnt, &blocks, &edgeArgs, &ec, &ov)
        let lastIdx: usize = (cnt[0] as usize) -% 1
        words[lastIdx << 1] = SemInstBuf.packWord0(op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 8, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagMissingTerminator)

        // Mutant 4: Undominated cross-arm SSA use (merge block 7 directly returns arm-3 value bypassing opBlockParam!)
        let _nb4: usize = buildFourWayDiamond(&words, &cnt, &blocks, &edgeArgs, &ec, &ov)
        let arm3Val: u32 = SemInstBuf.unpackArg0(blocks[3])
        let _m4: bool = SemInstBuf.patchArgs(&words, id: cnt[0] -% 1, arg0: arm3Val, arg1: 0)
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 8, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagUseBeforeDef)

        // Mutant 5: Unproven proof flag (flagOverflowProven forged WITHOUT flagProofProvenance!)
        cnt[0] = 0
        let _mb0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt)
        let a: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let badAdd: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven, typeID: SemType.typeU64, arg0: a, arg1: a)
        let _mr: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: badAdd, arg1: 0)
        let _me0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, cnt)
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagUnprovenProofFlag)

        // Mutant 6: Misplaced opBlockParam after non-param instruction in block 0
        cnt[0] = 0
        let _pb0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt)
        let _pc: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 7, arg1: 0)
        let badBp: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
        let _pr: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: badBp, arg1: 0)
        let _pe0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, cnt)
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagMisplacedBlockParam)
    }

    test "SemCfgLower directly lowers if/else, forRange, and forCond into verifier-certified SemIR v2" {
        var ast = Span<u32>(stack: 128)
        var extra = Span<u32>(stack: 64)
        // Node 1: intLit(1), Node 2: intLit(10), Node 3: intLit(20), Node 4: ident(tok=5)
        ast[4] = 30
        ast[5] = 1
        ast[8] = 30
        ast[9] = 10
        ast[12] = 30
        ast[13] = 20
        ast[16] = 34
        ast[17] = 5
        // Node 5: let x(tok=5) = 10; Node 6: x = 20; Node 7: x = 1
        ast[20] = 11
        ast[21] = 5
        ast[23] = 2
        ast[24] = 13
        ast[25] = 5
        ast[26] = 4
        ast[27] = 3
        ast[28] = 13
        ast[29] = 5
        ast[30] = 4
        ast[31] = 1
        // Node 8: thenBlk [Node 6] at extra[0]; Node 9: elseBlk [Node 7] at extra[1]
        extra[0] = 6
        extra[1] = 7
        ast[32] = 10
        ast[34] = 0
        ast[35] = 1
        ast[36] = 10
        ast[38] = 1
        ast[39] = 1
        // extra[2..4) = [thenBlk=8, elseBlk=9]; Node 10: ifStmt(cond=Node 1, pairOff=2)
        extra[2] = 8
        extra[3] = 9
        ast[40] = SemCfgKind.ifStmt()
        ast[41] = 88
        ast[42] = 1
        ast[43] = 2
        // Node 11: return x (Node 4)
        ast[44] = 19
        ast[45] = 89
        ast[46] = 4
        // Node 12: outer block [Node 5, Node 10, Node 11] at extra[4..7)
        extra[4] = 5
        extra[5] = 10
        extra[6] = 11
        ast[48] = 10
        ast[50] = 4
        ast[51] = 3

        var locals = Span<u32>(stack: 32)
        var lcnt = Span<u32>(stack: 1)
        lcnt[0] = 0
        var blocks = Span<u64>(stack: 16)
        var words = Span<u64>(stack: 128)
        var icnt = Span<u32>(stack: 1)
        icnt[0] = 0
        var edgeArgs = Span<u32>(stack: 32)
        var ecnt = Span<u32>(stack: 1)
        ecnt[0] = 0
        var origins = Span<u32>(stack: 64)
        var ov = Span<u32>(stack: 1)
        ov[0] = 0
        let nBlks: u32 = SemAstLower.lowerBlockCfgV2(
            ast, extra, blockNode: 12, &locals, &lcnt, &blocks, &words, &icnt, &edgeArgs, &ecnt, &origins, &ov
        )
        expect(ov[0] == 0 && nBlks == 4 && ecnt[0] == 2)
        var emptyProvBuf = Span<u32>(stack: 1)
        let emptyProv: Span<u32> = emptyProvBuf[0..0]
        var diag = Span<u32>(stack: 2)
        expect(SemIrVerifier.verifyFunction(words, nInst: icnt[0] as usize, blocks, blockCount: nBlks as usize, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagOk)

        // Direct exercise of SemCfgLower.lowerForCond (while loop)
        ast[52] = SemCfgKind.forCond()
        ast[53] = 90
        ast[54] = 1
        ast[55] = 8
        var cfgState = Span<u32>(stack: 4)
        cfgState[0] = 1
        cfgState[1] = 0
        cfgState[2] = 0xFFFF_FFFF
        cfgState[3] = 0xFFFF_FFFF
        icnt[0] = 0
        lcnt[0] = 0
        ov[0] = 0
        let _wb0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, icnt)
        let hdrBlk: u32 = SemCfgLower.lowerForCond(
            ast, extra, sid: 13, &locals, &lcnt, &blocks, &cfgState, &words, &icnt, &origins, &ov
        )
        let _exitRet: u32 = SemInstBuf.appendWithOrigin(
            &words, &icnt, &origins, &ov, op: SemOp.opRet, qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid, arg0: 0xFFFF_FFFF, arg1: 0, originTok: 91
        )
        let _weLast: bool = SemInstBuf.endBlock(&blocks, blockID: cfgState[1] as usize, icnt)
        expect(ov[0] == 0 && hdrBlk == 1 && cfgState[0] == 4)
        expect(SemIrVerifier.verifyFunction(words, nInst: icnt[0] as usize, blocks, blockCount: cfgState[0] as usize, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagOk)
    }

    test "Wave-63 FP, stack-slot, indirect-call, SIMD FP, and trap opcodes certify under SemIrVerifier" {
        var words = Span<u64>(stack: 32)
        var cnt = Span<u32>(stack: 1)
        cnt[0] = 0
        var blocks = Span<u64>(stack: 4)
        var edgeArgs = Span<u32>(stack: 4)
        var emptyProvBuf = Span<u32>(stack: 1)
        let emptyProv: Span<u32> = emptyProvBuf[0..0]
        var diag = Span<u32>(stack: 2)

        let _b0: bool = SemInstBuf.beginBlock(&blocks, blockID: 0, cnt)
        let x: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 0, arg1: 0)
        let y: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: 1, arg1: 0)
        let fSum: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opFadd, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: x, arg1: y)
        let fDif: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opFsub, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fSum, arg1: y)
        let fPrd: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opFmul, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fDif, arg1: x)
        let fQuo: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opFdiv, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: fPrd, arg1: y)
        let _fCmp: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opFcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: fQuo, arg1: x)
        let slot: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSlotAlloc, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 16, arg1: 4)
        let _st: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSlotStore, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: slot, arg1: fQuo)
        let ld: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSlotLoad, qualifiers: 0, flags: 0, typeID: SemType.typeF64, arg0: slot, arg1: 0)
        let _ci: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opCallIndirect, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: slot, arg1: 0)
        let _s4: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSimdF32x4, qualifiers: 0, flags: 1, typeID: SemType.typeF32, arg0: x, arg1: y)
        let _s2: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSimdF64x2, qualifiers: 0, flags: 1, typeID: SemType.typeF64, arg0: ld, arg1: y)
        let _tr: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opTrap, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: 1, arg1: 0)
        let _e0: bool = SemInstBuf.endBlock(&blocks, blockID: 0, cnt)

        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, emptyProv, &diag) == SemIrVerifier.diagOk)
    }
}
