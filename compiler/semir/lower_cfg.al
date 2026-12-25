/// Real CFG+SSA `AL-MIR` Control-Flow Lowerer (`proven mod`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Lowers `if`/`else`, `guard`, `forRange`, `forCondition` (`while`), `break`, `continue`, and `opPhi`
/// SSA merge nodes into 16-byte `SemInstBuf` basic blocks with parallel `originToks[]` tracking and
/// dynamic slab capacity (`> 128`, fail-closed `overflow[0] = 1` on any buffer saturation).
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

/// Non-recursive CFG+SSA `AL-MIR` lowerer with parallel `originToks[]` and fail-closed overflow.
///
/// `cfgState` layout (`Span<u32>` of length `>= 4`):
/// - `cfgState[0]` = `blockCount` (number of allocated CFG blocks)
/// - `cfgState[1]` = `curBlock` (currently open basic block ID)
/// - `cfgState[2]` = `loopHdrBlk` (`0xFFFF_FFFF` if outside loop; target of `continue`)
/// - `cfgState[3]` = `loopExitBlk` (`0xFFFF_FFFF` if outside loop; target of `break`)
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
        if hi > originToks.count {
            SemCfgLower.markOv(&overflow)
        }
        var i: usize = lo
        for i < hi && i < originToks.count limit 4096 {
            originToks[i] = tok
            i +%= 1
        }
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
        let op: u8 = lk == SemLowerKind.index() ? SemOp.opStoreSpan() : SemOp.opStoreField()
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
                &words, &instCount, &originToks, &overflow, op: sk == SemLowerKind.throwStmt() ? SemOp.opThrow() : SemOp.opRet(),
                qualifiers: SemInstBuf.unpackQualifiers(w0), flags: 0, typeID: SemInstBuf.unpackTypeID(w0), arg0: rv, arg1: 0, originTok: tok
            )
        }
        if sk == SemCfgKind.breakStmt() || sk == SemCfgKind.continueStmt() {
            return SemInstBuf.appendWithOrigin(
                &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
                typeID: SemType.typeVoid(), arg0: sk == SemCfgKind.breakStmt() ? cfgState[3] : cfgState[2], arg1: 0, originTok: tok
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

    private static fun emitPhiMerges(
        _ preVals: Span<u32>, _ thenVals: Span<u32>, _ elseVals: Span<u32>, nTrack: usize,
        locals: inout Span<u32>, words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>, tok: u32
    )
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && instCount.count >= 1 } {
        for i in 0..nTrack {
            let tv: u32 = thenVals[i]
            let ev: u32 = elseVals[i]
            if tv != ev || (tv != preVals[i] && ev != preVals[i]) {
                let w0: u64 = SemInstBuf.readWord0(words, id: tv)
                let phi: u32 = SemInstBuf.appendWithOrigin(
                    &words, &instCount, &originToks, &overflow, op: SemOp.opPhi(),
                    qualifiers: SemInstBuf.unpackQualifiers(w0), flags: 0,
                    typeID: SemInstBuf.unpackTypeID(w0), arg0: tv, arg1: ev, originTok: tok
                )
                if (i << 1) +% 1 < locals.count { locals[(i << 1) +% 1] = phi }
            }
        }
    }

    private static fun snapshotLocals(_ locals: Span<u32>, nTrack: usize, outVals: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..nTrack {
            let off: usize = (i << 1) +% 1
            if i < outVals.count && off < locals.count { outVals[i] = locals[off] }
        }
    }

    private static fun restoreLocals(locals: inout Span<u32>, nTrack: usize, _ vals: Span<u32>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..nTrack {
            let off: usize = (i << 1) +% 1
            if i < vals.count && off < locals.count { locals[off] = vals[i] }
        }
    }

    /// Lowers `if cond { thenBlk } else { elseBlk }` (including `guard` early-exit) with `opCondBranch` + `opPhi`.
    pub static fun lowerIfStmt(
        _ ast: Span<u32>, _ extra: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires cfgState.count >= 4 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let tok: u32 = SemExprLower.readTok(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        let nTrack: usize = curLoc <= 32 ? curLoc : 32
        var preVals = Span<u32>(stack: 32)
        var thenVals = Span<u32>(stack: 32)
        var elseVals = Span<u32>(stack: 32)
        SemCfgLower.snapshotLocals(locals, nTrack: nTrack, &preVals)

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
        let _cb: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opCondBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: condV, arg1: thenBlk, originTok: tok
        )
        let _fb: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: elseBlk, arg1: 0, originTok: tok
        )

        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: thenBlk, instCount, &overflow)
        let _tv: u32 = SemCfgLower.lowerSimpleBlock(ast, extra, blkNode: thenBlkNode, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
        SemCfgLower.snapshotLocals(locals, nTrack: nTrack, &thenVals)
        let _tb: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: mergeBlk, arg1: 0, originTok: tok
        )

        SemCfgLower.restoreLocals(&locals, nTrack: nTrack, preVals)
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: elseBlk, instCount, &overflow)
        let _ev: u32 = SemCfgLower.lowerSimpleBlock(ast, extra, blkNode: elseBlkNode, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
        SemCfgLower.snapshotLocals(locals, nTrack: nTrack, &elseVals)
        let _eb: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: mergeBlk, arg1: 0, originTok: tok
        )

        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: mergeBlk, instCount, &overflow)
        SemCfgLower.emitPhiMerges(preVals, thenVals, elseVals, nTrack: nTrack, &locals, &words, &instCount, &originToks, &overflow, tok: tok)
        mergeBlk
    }

    /// Lowers `for i in start..end { body }` into header `opPhi` + `opIcmp(lt)` + `opCondBranch` + body + backedge.
    pub static fun lowerForRange(
        _ ast: Span<u32>, _ extra: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires cfgState.count >= 4 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let tok: u32 = SemExprLower.readTok(ast, sid)
        let hdrOff = SemExprLower.readA(ast, sid) as usize
        let bodyBlkNode: u32 = SemExprLower.readB(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        let startExpr: u32 = hdrOff < extra.count ? extra[hdrOff] : 0
        let endExpr: u32 = hdrOff +% 1 < extra.count ? extra[hdrOff +% 1] : 0
        let initV: u32 = SemCfgLower.lowerExprWithOrigin(ast, exprNode: startExpr, locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok)
        let endV: u32 = SemCfgLower.lowerExprWithOrigin(ast, exprNode: endExpr, locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok)

        let hdrBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let bodyBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let exitBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let _toHdr: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: hdrBlk, arg1: 0, originTok: tok
        )

        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: hdrBlk, instCount, &overflow)
        let phiI: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opPhi(), qualifiers: 0, flags: 0,
            typeID: SemType.typeU64(), arg0: initV, arg1: initV, originTok: tok
        )
        SemCfgLower.updateOrBindLocal(&locals, &localCountOut, key: tok, ssaID: phiI)
        let cmpID: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opIcmp(), qualifiers: 0, flags: SemOp.icmpLt(),
            typeID: SemType.typeBool(), arg0: phiI, arg1: endV, originTok: tok
        )
        let _cbr: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opCondBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: cmpID, arg1: bodyBlk, originTok: tok
        )
        let _ebr: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: exitBlk, arg1: 0, originTok: tok
        )

        let savedHdr: u32 = cfgState[2]
        let savedExit: u32 = cfgState[3]
        cfgState[2] = hdrBlk
        cfgState[3] = exitBlk
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: bodyBlk, instCount, &overflow)
        let _bv: u32 = SemCfgLower.lowerSimpleBlock(ast, extra, blkNode: bodyBlkNode, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
        let oneC: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opConst(), qualifiers: 0, flags: 0,
            typeID: SemType.typeU64(), arg0: 1, arg1: 0, originTok: tok
        )
        let nextI: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0,
            typeID: SemType.typeU64(), arg0: phiI, arg1: oneC, originTok: tok
        )
        let _patched: bool = SemInstBuf.patchArgs(&words, id: phiI, arg0: initV, arg1: nextI)
        let _back: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: hdrBlk, arg1: 0, originTok: tok
        )

        cfgState[2] = savedHdr
        cfgState[3] = savedExit
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: exitBlk, instCount, &overflow)
        phiI
    }

    /// Lowers `for cond { body }` (`while`) into header + condition branch + body (`break`/`continue`) + backedge.
    pub static fun lowerForCond(
        _ ast: Span<u32>, _ extra: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires cfgState.count >= 4 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let tok: u32 = SemExprLower.readTok(ast, sid)
        let condExpr: u32 = SemExprLower.readA(ast, sid)
        let bodyBlkNode: u32 = SemExprLower.readB(ast, sid)
        let curLoc: usize = (localCountOut[0] as usize) <= 256 ? (localCountOut[0] as usize) : 256
        let hdrBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let bodyBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let exitBlk: u32 = SemCfgLower.allocBlock(blocks, &cfgState, &overflow)
        let _toHdr: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: hdrBlk, arg1: 0, originTok: tok
        )

        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: hdrBlk, instCount, &overflow)
        let condV: u32 = SemCfgLower.lowerExprWithOrigin(
            ast, exprNode: condExpr, locals, localCount: curLoc, &words, &instCount, &originToks, &overflow, tok: tok
        )
        let _cbr: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opCondBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: condV, arg1: bodyBlk, originTok: tok
        )
        let _ebr: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: exitBlk, arg1: 0, originTok: tok
        )

        let savedHdr: u32 = cfgState[2]
        let savedExit: u32 = cfgState[3]
        cfgState[2] = hdrBlk
        cfgState[3] = exitBlk
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: bodyBlk, instCount, &overflow)
        let _bv: u32 = SemCfgLower.lowerSimpleBlock(ast, extra, blkNode: bodyBlkNode, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
        let _back: u32 = SemInstBuf.appendWithOrigin(
            &words, &instCount, &originToks, &overflow, op: SemOp.opBranch(), qualifiers: 0, flags: 0,
            typeID: SemType.typeVoid(), arg0: hdrBlk, arg1: 0, originTok: tok
        )

        cfgState[2] = savedHdr
        cfgState[3] = savedExit
        SemCfgLower.switchToBlock(&blocks, &cfgState, nextBlk: exitBlk, instCount, &overflow)
        hdrBlk
    }

    /// Dispatches one top-level or nested statement into CFG+SSA `AL-MIR` (`if`/`else`, `guard`, `forRange`,
    /// `forCondition`/`while`, `break`, `continue`, `let`/`var`/`assign`/`return`/`throw`/`expr`).
    pub static fun lowerCfgStmt(
        _ ast: Span<u32>, _ extra: Span<u32>, sid: u32,
        locals: inout Span<u32>, localCountOut: inout Span<u32>,
        blocks: inout Span<u64>, cfgState: inout Span<u32>,
        words: inout Span<u64>, instCount: inout Span<u32>,
        originToks: inout Span<u32>, overflow: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires ast.count <= 2_000_000 && extra.count <= 2_000_000
        requires locals.count <= 2_000_000 && localCountOut.count >= 1
        requires cfgState.count >= 4 && words.count <= 2_000_000 && instCount.count >= 1
    } {
        let sk: u32 = SemExprLower.readKind(ast, sid)
        if sk == SemCfgKind.ifStmt() {
            return SemCfgLower.lowerIfStmt(ast, extra, sid: sid, &locals, &localCountOut, &blocks, &cfgState, &words, &instCount, &originToks, &overflow)
        }
        if sk == SemCfgKind.forRange() {
            return SemCfgLower.lowerForRange(ast, extra, sid: sid, &locals, &localCountOut, &blocks, &cfgState, &words, &instCount, &originToks, &overflow)
        }
        if sk == SemCfgKind.forCond() {
            return SemCfgLower.lowerForCond(ast, extra, sid: sid, &locals, &localCountOut, &blocks, &cfgState, &words, &instCount, &originToks, &overflow)
        }
        SemCfgLower.lowerFlatStmt(ast, sid: sid, &locals, &localCountOut, &cfgState, &words, &instCount, &originToks, &overflow)
    }
}
