/// Real Typed Block-Parameter SSA `SemIR v2` Control-Flow Lowerer (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Lowers `if`/`else`, `guard`, `forRange`, `forCondition` (`while`), `break`, `continue`, and
/// `opBlockParam` + flat `edgeArgs[]` merges into 16-byte `SemInstBuf` basic blocks with single-terminator
/// `opCondBr(cond, packCondTargets(thenBlk, elseBlk))`, parallel `originToks[]`, and fail-closed overflow.
proven mod compiler.semir.lower_cfg

use compiler.semir.inst
use compiler.semir.lower_expr
use compiler.semir.types

/// AST control-flow node kinds matching `compiler.ast.arena.AstKind`.
pub struct SemCfgKind {
    pub static fun ifStmt() -> u32 spec { effects no_alloc, no_recursion } { 14 }
    pub static fun switchStmt() -> u32 spec { effects no_alloc, no_recursion } { 15 }
    pub static fun forRange() -> u32 spec { effects no_alloc, no_recursion } { 17 }
    pub static fun forCond() -> u32 spec { effects no_alloc, no_recursion } { 18 }
    pub static fun breakStmt() -> u32 spec { effects no_alloc, no_recursion } { 20 }
    pub static fun continueStmt() -> u32 spec { effects no_alloc, no_recursion } { 21 }
}

/// Non-recursive block-parameter SSA `SemIR v2` lowerer with parallel `originToks[]` & `edgeArgs[]`.
///
/// `cfgState` layout (`Span<u32>` of length `>= 5`):
/// - `cfgState[0]` = `blockCount` (number of allocated CFG blocks)
/// - `cfgState[1]` = `curBlock` (currently open basic block ID)
/// - `cfgState[2]` = `loopHdrBlk` (`0xFFFF_FFFF` if outside loop; target of `continue`)
/// - `cfgState[3]` = `loopExitBlk` (`0xFFFF_FFFF` if outside loop; target of `break`)
/// - `cfgState[4]` = `edgeCount` (cursor into `edgeArgs[]`)
pub struct SemCfgLower {
    private static fun markOv(overflow: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        if overflow.count >= 1 { overflow[0] = 1 }
    }

    private static fun stampOrigins(
        originToks: inout Span<u32>, overflow: inout Span<u32>, fromIdx: u32, toIdx: u32, tok: u32
    )
    spec { effects no_alloc, no_recursion } {
        let lo = fromIdx as usize
        let hi = toIdx as usize
        if hi > originToks.count { SemCfgLower.markOv(&overflow) }
        var i: usize = lo
        while i < hi && i < originToks.count limit 4096 {
            originToks[i] = tok
            i +%= 1
        }
    }

    private static fun pushEdgeArg1(
        edgeArgs: inout Span<u32>, cfgState: inout Span<u32>, val0: u32, overflow: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires cfgState.count >= 5 } {
        var ec = Span<u32>(stack: 1)
        ec[0] = cfgState[4]
        let sl: u32 = SemInstBuf.appendEdgeArg1(&edgeArgs, &ec, val0: val0, &overflow)
        cfgState[4] = ec[0]
        sl
    }

    private static fun pushEdgeArgs(
        edgeArgs: inout Span<u32>, cfgState: inout Span<u32>, _ vals: Span<u32>, count: usize, overflow: inout Span<u32>
    ) -> u32
    spec { effects no_alloc, no_recursion; requires cfgState.count >= 5 && count < 4_096 && vals.count <= 2_000_000 } {
        var ec = Span<u32>(stack: 1)
        ec[0] = cfgState[4]
        let sl: u32 = SemInstBuf.appendEdgeArgs(&edgeArgs, &ec, vals, count: count, &overflow)
        cfgState[4] = ec[0]
        sl
    }

    /// Allocates a new basic block ID in `cfgState[0]`, failing closed if `blocks` is full.
    pub static fun allocBlock(_ blocks: Span<u64>, cfgState: inout Span<u32>, overflow: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires cfgState.count >= 4 } {
        let id: u32 = cfgState[0]
        if (id as usize) >= blocks.count {
            SemCfgLower.markOv(&overflow)
            return 0xFFFF_FFFF
        }
        cfgState[0] = id +% 1
        id
    }

    private static fun switchToBlock(
        blocks: inout Span<u64>, cfgState: inout Span<u32>, nextBlk: u32,
        _ instCount: Span<u32>, overflow: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires cfgState.count >= 4 && instCount.count >= 1 } {
        let cur: u32 = cfgState[1]
        if (cur as usize) < blocks.count {
            let _e: bool = SemInstBuf.endBlock(&blocks, blockID: cur as usize, instCount)
        }
        if nextBlk == 0xFFFF_FFFF || (nextBlk as usize) >= blocks.count {
            SemCfgLower.markOv(&overflow)
            return
        }
        cfgState[1] = nextBlk
        let _b: bool = SemInstBuf.beginBlock(&blocks, blockID: nextBlk as usize, instCount)
    }

    private static fun lowerExprWithOrigin(
        _ ast: Span<u32>, exprNode: u32, _ locals: Span<u32>, localCount: usize,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>, tok: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000
        requires words.count <= 2_000_000 && instCount.count >= 1 && localCount <= 256
    } {
        let before: u32 = instCount[0]
        let v: u32 = SemExprLower.lowerIterative(ast, rootNode: exprNode, locals, localCount: localCount, &words, &instCount)
        if v == 0xFFFF_FFFF { SemCfgLower.markOv(&overflow) }
        SemCfgLower.stampOrigins(&originToks, &overflow, fromIdx: before, toIdx: instCount[0], tok: tok)
        v
    }

    private static fun updateOrBindLocal(
        locals: inout Span<u32>, localCountOut: inout Span<u32>, key: u32, ssaID: u32
    )
    spec { effects no_alloc, no_recursion; requires locals.count <= 2_000_000 && localCountOut.count >= 1 } {
        let cnt: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        for i in 0..cnt {
            let off: usize = i << 1
            if off +% 1 < locals.count && locals[off] == key {
                locals[off +% 1] = ssaID
                return
            }
        }
        let _ok: bool = SemExprLower.bindLocal(&locals, &localCountOut, key: key, ssaID: ssaID)
    }

    private static fun lowerFlatAssign(
        _ ast: Span<u32>, sid: u32, tok: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>, curLoc: usize,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000 && localCountOut.count >= 1
        requires words.count <= 2_000_000 && instCount.count >= 1 && curLoc <= 256
    } {
        let lhs: u32 = SemExprLower.readA(ast, sid)
        let rhs: u32 = SemCfgLower.lowerExprWithOrigin(
            ast, exprNode: SemExprLower.readB(ast, sid), locals, localCount: curLoc,
            &words, &instCount, &originToks, &overflow, tok: tok
        )
        if rhs == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let lKey: u32 = SemExprLower.readTok(ast, lhs)
        let lk: u32 = SemExprLower.readKind(ast, lhs)
        if lk != SemLowerKind.index() { SemCfgLower.updateOrBindLocal(&locals, &localCountOut, key: lKey, ssaID: rhs) }
        let op: u8 = lk == SemLowerKind.index() ? SemOp.opStoreSpan : SemOp.opStoreField
        let arg0: u32 = lk == SemLowerKind.index()
            ? SemCfgLower.lowerExprWithOrigin(ast, exprNode: SemExprLower.readB(ast, lhs), locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok)
            : lKey
        let w0: u64 = SemInstBuf.readWord0(words, id: rhs)
        SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: op, qualifiers: 0, flags: 0,
            typeID: SemInstBuf.unpackTypeID(w0), arg0: arg0, arg1: rhs, originTok: tok
        )
    }

    private static fun lowerFlatExitOrJump(
        _ ast: Span<u32>, sid: u32, sk: u32, tok: u32,
        _ locals: Span<u32>, curLoc: usize, _ cfgState: Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000 && curLoc <= 256
        requires cfgState.count >= 4 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        if sk == SemLowerKind.returnStmt() || sk == SemLowerKind.throwStmt() {
            let expr: u32 = SemExprLower.readA(ast, sid)
            let rv: u32 = expr != 0 ? SemCfgLower.lowerExprWithOrigin(ast, exprNode: expr, locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok) : 0
            let w0: u64 = SemInstBuf.readWord0(words, id: rv)
            return SemInstBuf.appendWithOrigin(
                &words, &instCount, &originToks, &overflow, op: sk == SemLowerKind.throwStmt() ? SemOp.opThrow : SemOp.opRet,
                qualifiers: SemInstBuf.unpackQualifiers(w0), flags: 0, typeID: SemInstBuf.unpackTypeID(w0), arg0: rv, arg1: 0, originTok: tok
            )
        }
        if sk == SemCfgKind.breakStmt() || sk == SemCfgKind.continueStmt() {
            return SemInstBuf.appendWithOrigin(
                &words, &instCount, &originToks, &overflow, op: SemOp.opBranch, qualifiers: 0, flags: 0,
                typeID: SemType.typeVoid, arg0: sk == SemCfgKind.breakStmt() ? cfgState[3] : cfgState[2], arg1: 0, originTok: tok
            )
        }
        0xFFFF_FFFF
    }

    private static fun lowerFlatStmt(
        _ ast: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && locals.count <= 2_000_000 && localCountOut.count >= 1
        requires cfgState.count >= 4 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let sk: u32 = SemExprLower.readKind(ast, sid)
        let tok: u32 = SemExprLower.readTok(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        if sk == SemLowerKind.letStmt() || sk == SemLowerKind.varStmt() {
            let v: u32 = SemCfgLower.lowerExprWithOrigin(ast, exprNode: SemExprLower.readB(ast, sid), locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok)
            SemCfgLower.updateOrBindLocal(&locals, &localCountOut, key: tok, ssaID: v)
            return v
        }
        if sk == SemLowerKind.assignStmt() {
            return SemCfgLower.lowerFlatAssign(ast, sid: sid, tok: tok, &locals, &localCountOut, curLoc: curLoc, &words, &instCount, &originToks, &overflow)
        }
        if sk == SemLowerKind.exprStmt() {
            return SemCfgLower.lowerExprWithOrigin(ast, exprNode: SemExprLower.readA(ast, sid), locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok)
        }
        SemCfgLower.lowerFlatExitOrJump(ast, sid: sid, sk: sk, tok: tok, locals, curLoc: curLoc, cfgState, &words, &instCount, &originToks, &overflow)
    }

    private static fun lowerSimpleBlock(
        _ ast: Span<u32>, _ extra: Span<u32>, blkNode: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires cfgState.count >= 4 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        if blkNode == 0 { return 0xFFFF_FFFF }
        let off = SemExprLower.readA(ast, blkNode) as usize
        let cnt = SemExprLower.readB(ast, blkNode) as usize
        var lastVal: u32 = 0xFFFF_FFFF
        for i in 0..cnt {
            if off +% i >= extra.count || overflow[0] != 0 { break }
            let v: u32 = SemCfgLower.lowerFlatStmt(
                ast, sid: extra[off +% i], &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow
            )
            if v != 0xFFFF_FFFF { lastVal = v }
        }
        lastVal
    }

    /// Emits `opBlockParam` definitions at `mergeBlk` and patches both incoming `opBranch` edge-arg slices.
    private static fun emitBlockParamMerges(
        _ valsBuf: Span<u32>, nTrack: usize, _ mergeInfo: Span<u32>,
        locals: inout Span<u32>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        edgeArgs: inout Span<u32>, originToks: inout Span<u32>, overflow: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires valsBuf.count >= 96 && mergeInfo.count >= 4 && cfgState.count >= 5
        requires words.count <= 2_000_000 && instCount.count >= 1 && nTrack <= 32
    } {
        let mergeBlk: u32 = mergeInfo[0]
        let thenBrID: u32 = mergeInfo[1]
        let elseBrID: u32 = mergeInfo[2]
        let tok: u32 = mergeInfo[3]
        var tArgs = Span<u32>(stack: 32)
        var eArgs = Span<u32>(stack: 32)
        var pCnt: usize = 0
        for i in 0..nTrack {
            let pv: u32 = valsBuf[i]
            let tv: u32 = valsBuf[32 +% i]
            let ev: u32 = valsBuf[64 +% i]
            if tv != ev || (tv != pv && ev != pv) {
                let w0: u64 = SemInstBuf.readWord0(words, id: tv)
                let bp: u32 = SemInstBuf.appendWithOrigin(
                    &words, &instCount, &originToks, &overflow, op: SemOp.opBlockParam,
                    qualifiers: SemInstBuf.unpackQualifiers(w0), flags: 0,
                    typeID: SemInstBuf.unpackTypeID(w0), arg0: pCnt as u32, arg1: mergeBlk, originTok: tok
                )
                tArgs[pCnt] = tv
                eArgs[pCnt] = ev
                pCnt +%= 1
                if (i << 1) +% 1 < locals.count { locals[(i << 1) +% 1] = bp }
            }
        }
        if pCnt > 0 {
            let tSl: u32 = SemCfgLower.pushEdgeArgs(&edgeArgs, &cfgState, tArgs, count: pCnt, &overflow)
            let eSl: u32 = SemCfgLower.pushEdgeArgs(&edgeArgs, &cfgState, eArgs, count: pCnt, &overflow)
            let _pt: bool = SemInstBuf.patchArgs(&words, id: thenBrID, arg0: mergeBlk, arg1: tSl)
            let _pe: bool = SemInstBuf.patchArgs(&words, id: elseBrID, arg0: mergeBlk, arg1: eSl)
        }
    }

    private static fun snapshotLocalsAt(_ locals: Span<u32>, nTrack: usize, outVals: inout Span<u32>, dstOff: usize)
    spec { effects no_alloc, no_recursion } {
        for i in 0..nTrack {
            let off: usize = (i << 1) +% 1
            if dstOff +% i < outVals.count && off < locals.count { outVals[dstOff +% i] = locals[off] }
        }
    }

    private static fun restoreLocals(locals: inout Span<u32>, nTrack: usize, _ vals: Span<u32>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..nTrack {
            let off: usize = (i << 1) +% 1
            if i < vals.count && off < locals.count { locals[off] = vals[i] }
        }
    }

    /// Lowers `if cond { thenBlk } else { elseBlk }` with single-terminator `opCondBr` + `opBlockParam` merges.
    pub static fun lowerIfStmt(
        _ ast: Span<u32>, _ extra: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        edgeArgs: inout Span<u32>, originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires cfgState.count >= 5 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let tok: u32 = SemExprLower.readTok(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        let nTrack: usize = curLoc <= 32 ? curLoc : 32
        var valsBuf = Span<u32>(stack: 96)
        SemCfgLower.snapshotLocalsAt(locals, nTrack: nTrack, &valsBuf, dstOff: 0)

        let condV: u32 = SemCfgLower.lowerExprWithOrigin(
            ast, exprNode: SemExprLower.readA(ast, sid), locals, localCount: curLoc,
            &words, &instCount, &originToks, &overflow, tok: tok
        )
        let pair = SemExprLower.readB(ast, sid) as usize
        let thenBlkNode: u32 = pair < extra.count ? extra[pair] : 0
        let elseBlkNode: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0

        let thenBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let elseBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let mergeBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let condTgts: u32 = (thenBlk < 65_536 && elseBlk < 65_536) ? SemInstBuf.packCondTargets(thenBlk: thenBlk, elseBlk: elseBlk) : 0
        let _cb: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: condV, arg1: condTgts, originTok: tok)

        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: thenBlk, instCount, &overflow)
        let _tv: u32 = SemCfgLower.lowerSimpleBlock(ast, extra, blkNode: thenBlkNode, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
        SemCfgLower.snapshotLocalsAt(locals, nTrack: nTrack, &valsBuf, dstOff: 32)
        let thenBrID: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: mergeBlk, arg1: 0, originTok: tok)

        SemCfgLower.restoreLocals(&locals, nTrack: nTrack, valsBuf)
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: elseBlk, instCount, &overflow)
        let _ev: u32 = SemCfgLower.lowerSimpleBlock(ast, extra, blkNode: elseBlkNode, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
        SemCfgLower.snapshotLocalsAt(locals, nTrack: nTrack, &valsBuf, dstOff: 64)
        let elseBrID: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: mergeBlk, arg1: 0, originTok: tok)

        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: mergeBlk, instCount, &overflow)
        var mergeInfo = Span<u32>(stack: 4)
        mergeInfo[0] = mergeBlk
        mergeInfo[1] = thenBrID
        mergeInfo[2] = elseBrID
        mergeInfo[3] = tok
        SemCfgLower.emitBlockParamMerges(valsBuf, nTrack: nTrack, mergeInfo, &locals, &cfgState, &words, &instCount, &edgeArgs, &originToks, &overflow)
        mergeBlk
    }

    /// Lowers `for i in start..end { body }` into header `opBlockParam` + `opIcmp(lt)` + `opCondBr` + backedge.
    pub static fun lowerForRange(
        _ ast: Span<u32>, _ extra: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        edgeArgs: inout Span<u32>, originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000 && locals.count <= 2_000_000
        requires localCountOut.count >= 1 && cfgState.count >= 5 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let tok: u32 = SemExprLower.readTok(ast, sid)
        let hdrOff = SemExprLower.readA(ast, sid) as usize
        let bodyBlkNode: u32 = SemExprLower.readB(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        let initV: u32 = SemCfgLower.lowerExprWithOrigin(ast, exprNode: hdrOff < extra.count ? extra[hdrOff] : 0, locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok)
        let endV: u32 = SemCfgLower.lowerExprWithOrigin(ast, exprNode: hdrOff +% 1 < extra.count ? extra[hdrOff +% 1] : 0, locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok)

        let hdrBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let bodyBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let exitBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let initSlice: u32 = SemCfgLower.pushEdgeArg1(&edgeArgs, &cfgState, val0: initV, &overflow)
        let _toHdr: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: hdrBlk, arg1: initSlice, originTok: tok)

        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: hdrBlk, instCount, &overflow)
        let bpI: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opBlockParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: hdrBlk, originTok: tok)
        SemCfgLower.updateOrBindLocal(&locals, &localCountOut, key: tok, ssaID: bpI)
        let cmpID: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opIcmp, qualifiers: 0, flags: SemOp.icmpLt, typeID: SemType.typeBool, arg0: bpI, arg1: endV, originTok: tok)
        let loopTgts: u32 = (bodyBlk < 65_536 && exitBlk < 65_536) ? SemInstBuf.packCondTargets(thenBlk: bodyBlk, elseBlk: exitBlk) : 0
        let _cbr: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: cmpID, arg1: loopTgts, originTok: tok)

        let savedHdr: u32 = cfgState[2]
        let savedExit: u32 = cfgState[3]
        cfgState[2] = hdrBlk
        cfgState[3] = exitBlk
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: bodyBlk, instCount, &overflow)
        let _bv: u32 = SemCfgLower.lowerSimpleBlock(ast, extra, blkNode: bodyBlkNode, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
        let oneC: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0, originTok: tok)
        let nextI: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: bpI, arg1: oneC, originTok: tok)
        let backSlice: u32 = SemCfgLower.pushEdgeArg1(&edgeArgs, &cfgState, val0: nextI, &overflow)
        let _back: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: hdrBlk, arg1: backSlice, originTok: tok)

        cfgState[2] = savedHdr
        cfgState[3] = savedExit
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: exitBlk, instCount, &overflow)
        bpI
    }

    /// Lowers `for cond { body }` (`while`) into header + single-terminator `opCondBr` + body + backedge.
    pub static fun lowerForCond(
        _ ast: Span<u32>, _ extra: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000 && locals.count <= 2_000_000
        requires localCountOut.count >= 1 && cfgState.count >= 4 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let tok: u32 = SemExprLower.readTok(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        let hdrBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let bodyBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let exitBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let _toHdr: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: hdrBlk, arg1: 0, originTok: tok)

        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: hdrBlk, instCount, &overflow)
        let condV: u32 = SemCfgLower.lowerExprWithOrigin(ast, exprNode: SemExprLower.readA(ast, sid), locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok)
        let whileTgts: u32 = (bodyBlk < 65_536 && exitBlk < 65_536) ? SemInstBuf.packCondTargets(thenBlk: bodyBlk, elseBlk: exitBlk) : 0
        let _cbr: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opCondBr, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: condV, arg1: whileTgts, originTok: tok)

        let savedHdr: u32 = cfgState[2]
        let savedExit: u32 = cfgState[3]
        cfgState[2] = hdrBlk
        cfgState[3] = exitBlk
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: bodyBlk, instCount, &overflow)
        let _bv: u32 = SemCfgLower.lowerSimpleBlock(ast, extra, blkNode: SemExprLower.readB(ast, sid), &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
        let _back: u32 = SemInstBuf.appendWithOrigin(&words, &instCount, &originToks, &overflow, op: SemOp.opBranch, qualifiers: 0, flags: 0, typeID: SemType.typeVoid, arg0: hdrBlk, arg1: 0, originTok: tok)

        cfgState[2] = savedHdr
        cfgState[3] = savedExit
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: exitBlk, instCount, &overflow)
        hdrBlk
    }

    /// Dispatches one top-level or nested statement into block-parameter SSA `SemIR v2`.
    pub static fun lowerCfgStmt(
        _ ast: Span<u32>, _ extra: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        edgeArgs: inout Span<u32>, originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires cfgState.count >= 5 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let sk: u32 = SemExprLower.readKind(ast, sid)
        if sk == SemCfgKind.ifStmt() {
            return SemCfgLower.lowerIfStmt(ast, extra, sid: sid, &locals, &localCountOut, &blocks, &cfgState, &words, &instCount, &edgeArgs, &originToks, &overflow)
        }
        if sk == SemCfgKind.forRange() {
            return SemCfgLower.lowerForRange(ast, extra, sid: sid, &locals, &localCountOut, &blocks, &cfgState, &words, &instCount, &edgeArgs, &originToks, &overflow)
        }
        if sk == SemCfgKind.forCond() {
            return SemCfgLower.lowerForCond(ast, extra, sid: sid, &locals, &localCountOut, &blocks, &cfgState, &words, &instCount, &originToks, &overflow)
        }
        SemCfgLower.lowerFlatStmt(ast, sid: sid, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
    }
}
