/// Strongly-Typed AST -> `LlvmBuilder` Statement, Module & Test Lowering (Zero Strings).
///
/// Lowers full functions, structs, `if`/`else if`/`else`, `switch`/`case`/`default`, `for i in lo..hi`,
/// `for cond`, `break`/`continue`, compound assigns, `return`, and inline `test` blocks strictly
/// into nominal `LlvmBuilder` SSA IR, then serializes via `LlvmRender`.
/// `bst[24]=ret_ty_id`, `bst[25]=sym_cnt`.
proven mod compiler.emit.llvm_ast_stmt

use compiler.emit.llvm_ast_assign
use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_async
use compiler.emit.llvm_stmt_cf

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_expr_emit2
use compiler.emit.llvm_expr_init
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_pco_monoid
use compiler.emit.llvm_proto
use compiler.emit.llvm_raii
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Strongly-typed statement & module lowering engine (zero text generation during lowering).
pub struct LlvmAstStmt {
    private static fun lowerIfOptional(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ifAux: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        var oReg = Span<u32>(stack: 1)
        var oTy = Span<u32>(stack: 1)
        let isSome: LlvmVal = LlvmAstHelpers.evalIfOptCond(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool, &oReg, &oTy)
        let pair = AstArena.nodeB(ast, node) as usize
        let tb: u32 = pair < extra.count ? extra[pair] : 0
        let eb: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        if ifAux == 2 {
            let lOk: u32 = LlvmBuilder.nextLabel(&bst)
            let lElse: u32 = LlvmBuilder.nextLabel(&bst)
            LlvmBuilder.conditionBranch(&ir, &bst, isSome, thenL: lOk, elseL: lElse)
            LlvmBuilder.label(&ir, &bst, lElse)
            LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, eb, tailReturn: false, &ir, &bst, &cpool)
            LlvmBuilder.br(&ir, &bst, to: lOk)
            LlvmBuilder.label(&ir, &bst, lOk)
            LlvmAstHelpers.bindOptPayload(src, tokens, ast, extra, syms, node, optReg: oReg[0], optTy: oTy[0], &lvars, &ir, &bst)
            return
        }
        let lt: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        let lend: u32 = eb != 0 ? LlvmBuilder.nextLabel(&bst) : le
        LlvmBuilder.conditionBranch(&ir, &bst, isSome, thenL: lt, elseL: le)
        LlvmBuilder.label(&ir, &bst, lt)
        let saved: u32 = bst[5]
        LlvmAstHelpers.bindOptPayload(src, tokens, ast, extra, syms, node, optReg: oReg[0], optTy: oTy[0], &lvars, &ir, &bst)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, tb, tailReturn: tailReturn, &ir, &bst, &cpool)
        bst[5] = saved
        LlvmBuilder.br(&ir, &bst, to: lend)
        if eb != 0 {
            LlvmBuilder.label(&ir, &bst, le)
            if AstArena.nodeKind(ast, eb) == AstKind.ifStatement { LlvmAstStmt.lowerIf(src, tokens, ast, extra, syms, &lvars, eb, tailReturn: tailReturn, &ir, &bst, &cpool) }
            else { LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, eb, tailReturn: tailReturn, &ir, &bst, &cpool) }
            LlvmBuilder.br(&ir, &bst, to: lend)
        }
        LlvmBuilder.label(&ir, &bst, lend)
    }
    private static fun lowerIf(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let ifAux: u32 = AstArena.nodeAux(ast, node)
        if ifAux != 0 { LlvmAstStmt.lowerIfOptional(src, tokens, ast, extra, syms, &lvars, node, ifAux: ifAux, tailReturn: tailReturn, &ir, &bst, &cpool)
            return }
        var pair = Span<u32>(stack: 2)
        var lbls = Span<u32>(stack: 2)
        LlvmStmtCf.evalIfCondAndLabels(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool, &pair, &lbls)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, pair[0], tailReturn: tailReturn, &ir, &bst, &cpool)
        LlvmBuilder.br(&ir, &bst, to: lbls[1])
        if pair[1] != 0 {
            LlvmBuilder.label(&ir, &bst, lbls[0])
            if AstArena.nodeKind(ast, pair[1]) == AstKind.ifStatement { LlvmAstStmt.lowerIf(src, tokens, ast, extra, syms, &lvars, pair[1], tailReturn: tailReturn, &ir, &bst, &cpool) }
            else { LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, pair[1], tailReturn: tailReturn, &ir, &bst, &cpool) }
            LlvmBuilder.br(&ir, &bst, to: lbls[1])
        }
        LlvmBuilder.label(&ir, &bst, lbls[1])
    }
    private static fun lowerSwitch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        var chosenOut = Span<u32>(stack: 1)
        if LlvmStmtCf.resolveTargetSwitchOrRuntime(src, tokens, ast, extra, swNode: node, &bst, &chosenOut) {
            if chosenOut[0] != 0 { LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, chosenOut[0], tailReturn: tailReturn, &ir, &bst, &cpool) }
            return
        }
        var meta = Span<u32>(stack: 4)
        let scrut: LlvmVal = LlvmStmtCf.evalSwitchScrut(src, tokens, ast, extra, syms, lvars, swNode: node, &ir, &bst, &cpool, &meta)
        for i in 0..(meta[1] as usize) {
            if (meta[0] as usize) +% i >= extra.count { break }
            let arm: u32 = extra[(meta[0] as usize) +% i]
            if (AstArena.nodeAux(ast, arm) & 0xFF) == 0 {
                let savedDefArm: u32 = bst[5]
                LlvmStmtCf.bindCatchDefaultArm(src, tokens, ast, arm: arm, scrut: scrut, scrutOwner: meta[2], &lvars, &bst)
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, arm), tailReturn: tailReturn, &ir, &bst, &cpool)
                bst[5] = savedDefArm
                LlvmBuilder.br(&ir, &bst, to: meta[3])
                break
            }
            let savedScope: u32 = bst[5]
            let lNext: u32 = LlvmAstHelpers.matchAndEnterSwitchArm(src, tokens, ast, extra, syms, &lvars, scrut: scrut, scrutOwner: meta[2], arm: arm, &ir, &bst, &cpool)
            LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, arm), tailReturn: tailReturn, &ir, &bst, &cpool)
            bst[5] = savedScope
            LlvmBuilder.br(&ir, &bst, to: meta[3])
            LlvmBuilder.label(&ir, &bst, lNext)
        }
        LlvmBuilder.br(&ir, &bst, to: meta[3])
        LlvmBuilder.label(&ir, &bst, meta[3])
    }
    private static fun stepMonoidLane(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ ctx: Span<u32>, offset: u64, laneReg: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let ivSlot = LlvmVal(reg: ctx[0], ty: LlvmTy.pointerType)
        let ivBase = LlvmVal(reg: ctx[1], ty: LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, offset == 0 ? ivBase : LlvmBuilder.binopNuw(&ir, &bst, ivBase, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, offset)), into: ivSlot, ty: LlvmTy.i64)
        let elem: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, ctx[3], &ir, &bst, &cpool), to: LlvmTy.i64)
        let laneSlot = LlvmVal(reg: laneReg, ty: LlvmTy.pointerType)
        LlvmBuilder.store(&ir, &bst, LlvmPcoMonoid.emitCall2(fnTok: ctx[2], LlvmBuilder.load(&ir, &bst, laneSlot, LlvmTy.i64), elem, &ir, &bst, &cpool), into: laneSlot, ty: LlvmTy.i64)
    }
    private static fun tryLowerForRange4Way(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> bool {
        var info = Span<u32>(stack: 4)
        if !LlvmPcoMonoid.matchAssociativeForLoop(src, tokens, ast, extra, node: node, isCtFn: bst.count >= 82 && bst[81] != 0, &info) { return false }
        let accFound: LlvmVal = LlvmExprLower.lvarFind(src, tokens, info[0], lvars, bst)
        if accFound.reg == 0xFFFF_FFFF || accFound.ty.id != 5 { return false }
        let accPtr = LlvmVal(reg: accFound.reg & 0xFFFF, ty: LlvmTy.pointerType)
        let hi: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, info[3], &ir, &bst, &cpool), to: LlvmTy.i64)
        let ivSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmExprLower.lvarBind(src, tokens, AstArena.nodeToken(ast, node), ivSlot, LlvmTy.i64, &lvars, &bst)
        var lanes = Span<u32>(stack: 4)
        var lm = Span<u32>(stack: 5)
        LlvmPcoMonoid.emitPrologue(ivSlot: ivSlot, hi: hi, accPtr: accPtr, &lanes, &lm, &ir, &bst)
        var ctx = Span<u32>(stack: 4)
        ctx[0] = ivSlot.reg
        ctx[1] = lm[3]
        ctx[2] = info[1]
        ctx[3] = info[2]
        for k in 0..4 { LlvmAstStmt.stepMonoidLane(src, tokens, ast, extra, syms, lvars, ctx, offset: k as u64, laneReg: lanes[k], &ir, &bst, &cpool) }
        LlvmBuilder.store(&ir, &bst, LlvmVal(reg: lm[4], ty: LlvmTy.i64), into: ivSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lm[0])
        LlvmBuilder.label(&ir, &bst, lm[2])
        var tm = Span<u32>(stack: 4)
        LlvmPcoMonoid.emitTreeMergeAndTailHead(ivSlot: ivSlot, hi: hi, accPtr: accPtr, lanes, fnTok: info[1], &tm, &ir, &bst, &cpool)
        ctx[1] = tm[3]
        LlvmAstStmt.stepMonoidLane(src, tokens, ast, extra, syms, lvars, ctx, offset: 0, laneReg: accPtr.reg, &ir, &bst, &cpool)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binopNuw(&ir, &bst, LlvmVal(reg: tm[3], ty: LlvmTy.i64), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)), into: ivSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: tm[0])
        LlvmBuilder.label(&ir, &bst, tm[2])
        true
    }

    private static fun lowerForRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let pendLbl: u32 = bst.count >= 256 ? bst[255] : 0
        var uBounds = Span<u64>(stack: 2)
        if pendLbl == 0 && LlvmStmtCf.checkUnrollForRange(src, tokens, ast, extra, node: node, &uBounds) {
            for k in 0..((uBounds[1] -% uBounds[0]) as usize) {
                LlvmExprLower.lvarBindSSA(src, tokens, AstArena.nodeToken(ast, node), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, uBounds[0] +% (k as u64)), &lvars, &bst)
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: false, &ir, &bst, &cpool)
            }
            return
        }
        if pendLbl == 0 && LlvmAstStmt.tryLowerForRange4Way(src, tokens, ast, extra, syms, &lvars, node: node, &ir, &bst, &cpool) { return }
        if bst.count >= 256 { bst[255] = 0 }
        var labels = Span<u32>(stack: 3)
        var regs = Span<u32>(stack: 3)
        LlvmAstHelpers.lowerForRangeInit(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool, &labels, &regs)
        LlvmStmtCf.setActiveLoopLabel(lblTokPlus1: pendLbl, &bst)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: false, &ir, &bst, &cpool)
        LlvmStmtCf.setActiveLoopLabel(lblTokPlus1: 0, &bst)
        LlvmAstHelpers.lowerForRangeEnd(labels, regs, &ir, &bst)
    }
    private static fun lowerForCondition(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        var labels = Span<u32>(stack: 2)
        LlvmStmtCf.beginForCond(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool, &labels)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: false, &ir, &bst, &cpool)
        LlvmStmtCf.endForCond(labels, &ir, &bst)
    }

    private static fun lowerTailSlotStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, stN: u32, slot: LlvmVal, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let k: u32 = AstArena.nodeKind(ast, stN)
        if k == AstKind.expressionStatement && AstArena.nodeAux(ast, stN) == 0 {
            let v: LlvmVal = LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: AstArena.nodeA(ast, stN), ty: targetTy, &ir, &bst, &cpool)
            LlvmBuilder.store(&ir, &bst, v, into: slot, ty: targetTy)
            LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
            return
        }
        if k == AstKind.switchStatement { LlvmStmtSlot.lowerRuntimeSwitchIntoSlot(src, tokens, ast, extra, syms, &lvars, swNode: stN, slot: slot, ty: targetTy, &ir, &bst, &cpool)
            return }
        if k == AstKind.doCatchStatement { LlvmStmtSlot.lowerDoCatchIntoSlot(src, tokens, ast, extra, syms, &lvars, dcNode: stN, slot: slot, ty: targetTy, &ir, &bst, &cpool)
            return }
        LlvmAstStmt.lowerStatement(src, tokens, ast, extra, syms, &lvars, stN, tailReturn: false, &ir, &bst, &cpool)
    }
    /// Lowers a block as an expression storing its final value into `slot`.
    pub static fun lowerBlockIntoSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, blk: u32, slot: LlvmVal, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if blk == 0 { return }
        let savedDefers: u32 = bst.count >= 33 ? bst[32] : 0
        let savedRaii: u32 = bst.count >= 184 ? bst[82] : 0
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let stN: u32 = extra[off +% i]
            if i +% 1 == cnt { LlvmAstStmt.lowerTailSlotStmt(src, tokens, ast, extra, syms, &lvars, stN: stN, slot: slot, targetTy: targetTy, &ir, &bst, &cpool) }
            else { LlvmAstStmt.lowerStatement(src, tokens, ast, extra, syms, &lvars, stN, tailReturn: false, &ir, &bst, &cpool) }
        }
        if bst[3] == 0 { LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: savedDefers, isError: false, &ir, &bst, &cpool) }
        LlvmRaii.restoreScope(savedDefers: savedDefers, savedRaii: savedRaii, &bst)
    }
    private static fun lowerDoCatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let lCatch: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        var saved = Span<u32>(stack: 4)
        LlvmStmtCf.beginDoCatch(lCatch: lCatch, &bst, &saved)
        let savedTryLvars: u32 = bst[5]
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeA(ast, node), tailReturn: tailReturn, &ir, &bst, &cpool)
        bst[5] = savedTryLvars
        LlvmStmtCf.endDoCatchTry(saved, lDone: lDone, &ir, &bst)
        LlvmBuilder.label(&ir, &bst, lCatch)
        LlvmStmtCf.bindCatchError(src, tokens, ast, dcNode: node, saved, &lvars, &ir, &bst)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: tailReturn, &ir, &bst, &cpool)
        bst[5] = savedTryLvars
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
    }
    private static fun lowerForIn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let pendLbl: u32 = bst.count >= 256 ? bst[255] : 0
        if bst.count >= 256 { bst[255] = 0 }
        var labels = Span<u32>(stack: 3)
        var regs = Span<u32>(stack: 3)
        let _ok: bool = LlvmAstHelpers.lowerForInInit(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool, &labels, &regs)
        LlvmStmtCf.setActiveLoopLabel(lblTokPlus1: pendLbl, &bst)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: false, &ir, &bst, &cpool)
        LlvmStmtCf.setActiveLoopLabel(lblTokPlus1: 0, &bst)
        LlvmAstHelpers.lowerForRangeEnd(labels, regs, &ir, &bst)
    }
    private static fun runDefers(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, fromDepth: u32, isError: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if bst.count < 80 { return }
        let savedTryCnt: u32 = bst[58]
        bst[58] = 0
        var idx: u32 = bst[32]
        while idx > fromDepth limit 64 {
            idx -%= 1
            let enc: u32 = bst[33 +% (idx as usize)]
            if (enc & LlvmRaii.raiiDeferBit()) != 0 { LlvmRaii.emitCleanup(idx: enc & 0xF, &ir, &bst, &cpool) }
            else if ((enc & 0x8000_0000) == 0) || isError {
                let savedDepth: u32 = bst[32]
                let savedDeferExit: u32 = bst[77]
                let lDeferDone: u32 = LlvmBuilder.nextLabel(&bst)
                bst[32] = idx
                bst[77] = lDeferDone +% 1
                let savedScopeD: u32 = bst[5]
                LlvmStmtCf.maybeBindDeferErr(src, tokens, isError: isError, idx: idx, &lvars, &ir, &bst)
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, enc & 0x7FFF_FFFF, tailReturn: false, &ir, &bst, &cpool)
                bst[5] = savedScopeD
                if bst[3] == 0 { LlvmBuilder.br(&ir, &bst, to: lDeferDone) }
                LlvmBuilder.label(&ir, &bst, lDeferDone)
                bst[32] = savedDepth
                bst[77] = savedDeferExit
            }
        }
        bst[58] = savedTryCnt
    }
    private static fun emitOneTryDeferStub(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, lbl: u32, catchTag: u32, fromD: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        LlvmBuilder.label(&ir, &bst, lbl)
        LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: fromD, isError: true, &ir, &bst, &cpool)
        LlvmStmtCf.finishTryDeferStub(catchTag: catchTag, &ir, &bst)
    }
    private static fun flushTryDefers(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        var labels = Span<u32>(stack: 256)
        var meta = Span<u32>(stack: 4)
        let lim: usize = LlvmStmtCf.drainTryDeferLabels(&bst, &labels, &meta, &ir)
        if lim == 0 { return }
        for i in 0..lim { LlvmAstStmt.emitOneTryDeferStub(src, tokens, ast, extra, syms, &lvars, lbl: labels[i], catchTag: meta[2], fromD: meta[3], &ir, &bst, &cpool) }
        if meta[0] == 0 { LlvmBuilder.label(&ir, &bst, meta[1]) } else { bst[3] = 1 }
    }
    private static fun lowerThrowStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let ev: LlvmVal = LlvmStmtCf.evalThrowVal(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool)
        let catchTag: u32 = bst.count >= 31 ? bst[30] : 0
        let fromD: u32 = (catchTag != 0 && bst.count >= 64) ? bst[57] : 0
        LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: fromD, isError: true, &ir, &bst, &cpool)
        LlvmStmtCf.finishThrow(ev: ev, catchTag: catchTag, &ir, &bst)
    }

    private static fun lowerCtrlStatement(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        switch AstArena.nodeKind(ast, node) {
            case 14 { LlvmAstStmt.lowerIf(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
            case 15 { LlvmAstStmt.lowerSwitch(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
            case 17 { LlvmAstStmt.lowerForRange(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 18 { LlvmAstStmt.lowerForCondition(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 23 {
                if AstArena.nodeAux(ast, node) == 2 {
                    var meta = Span<u32>(stack: 4)
                    LlvmStmtCf.beginExpectTrap(&ir, &bst, &cpool, &meta)
                    LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeA(ast, node), tailReturn: false, &ir, &bst, &cpool)
                    LlvmStmtCf.finishExpectTrap(meta, &ir, &bst, &cpool)
                } else { LlvmAstHelpers.pushDefer(ast, deferNode: node, &bst) }
            }
            case 47 { LlvmAstStmt.lowerForIn(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 48 {
                let sn: u32 = AstArena.nodeA(ast, node)
                let sk: u32 = AstArena.nodeKind(ast, sn)
                let sp: LlvmVal = (sk == AstKind.structLiteral || sk == AstKind.stringLiteral) ? LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: sn, ty: sk == AstKind.stringLiteral ? LlvmTy.spanU8 : LlvmTy.spanU64, &ir, &bst, &cpool) : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sn, &ir, &bst, &cpool)
                LlvmObjRender.lowerDecompStatement(src, tokens, ast, extra, sp, node, &lvars, &ir, &bst)
            }
            case 20, 21 {
                let isBrk: bool = AstArena.nodeKind(ast, node) == AstKind.breakStatement
                let targetIdx: usize = LlvmStmtCf.resolveBreakLoopIndex(src, tokens, lblTokPlus1: AstArena.nodeAux(ast, node), bst)
                LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: LlvmStmtCf.loopDeferDepthAt(loopIdx: targetIdx, bst), isError: false, &ir, &bst, &cpool)
                LlvmStmtCf.emitBranchToLoop(loopIdx: targetIdx, isBreak: isBrk, &ir, &bst)
            }
            case 10 {
                let isLabeled: bool = AstArena.nodeAux(ast, node) == 4 && AstArena.nodeB(ast, node) == 1
                if isLabeled && bst.count >= 256 { bst[255] = AstArena.nodeToken(ast, node) +% 1 }
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool)
                if isLabeled && bst.count >= 256 { bst[255] = 0 }
            }
            case 24 { LlvmAstStmt.lowerThrowStmt(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 25 { LlvmAstStmt.lowerDoCatch(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
            default {}
        }
    }
    private static fun lowerYieldPlacePtr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, placeN: u32, returnType: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let pk: u32 = AstArena.nodeKind(ast, placeN)
        if pk == AstKind.index {
            let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, placeN), &ir, &bst, &cpool)
            let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, placeN), &ir, &bst, &cpool)
            let ep: LlvmVal = LlvmTy.isTypedPtr(sp.ty) ? LlvmBuilder.ptrElementPointer(&ir, &bst, sp, ix) : LlvmBuilder.spanElementPointer(&ir, &bst, sp, ix)
            return LlvmVal(reg: ep.reg, ty: returnType)
        }
        if pk == AstKind.member { return LlvmExprEmit2.emitYieldFieldPtr(src, tokens, ast, syms, lvars, placeN: placeN, returnType: returnType, &ir, &bst) }
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, placeN, &ir, &bst, &cpool)
    }
    private static fun tryLowerYieldAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> bool {
        let lhs: u32 = AstArena.nodeA(ast, node)
        let lk: u32 = AstArena.nodeKind(ast, lhs)
        let isMem: bool = lk == AstKind.member && AstArena.nodeKind(ast, AstArena.nodeA(ast, lhs)) == AstKind.index
        if lk != AstKind.index && !isMem { return false }
        let idxN: u32 = isMem ? AstArena.nodeA(ast, lhs) : lhs
        var info = Span<u32>(stack: 2)
        var keyBox = Span<u64>(stack: 1)
        let sym: u32 = LlvmExprEmit2.lookupYieldAddrSym(src, tokens, ast, extra, syms, lvars, baseN: AstArena.nodeA(ast, idxN), bst, &info, &keyBox)
        if sym == 0xFFFF_FFFF { return false }
        let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, idxN), &ir, &bst, &cpool)
        let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, node), &ir, &bst, &cpool)
        let ep: LlvmVal = LlvmExprEmit2.callYieldAddr(syms, sym: sym, addrKey: keyBox[0], basePtrReg: info[0], idx: ix, &ir, &bst, &cpool)
        let ak: u32 = AstArena.nodeAux(ast, node)
        if isMem { LlvmExprEmit2.yieldMemberStore(src, tokens, ast, extra, syms, lvars, lhsNode: lhs, elemPtr: ep, ak: ak, v: v, &ir, &bst)
            return true }
        let elemTy: LlvmTy = LlvmExprEmit2.yieldElemTy(syms, sym: sym)
        let rhsV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: elemTy)
        LlvmBuilder.store(&ir, &bst, ak == 47 ? rhsV : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmBuilder.load(&ir, &bst, ep, elemTy), rhsV), into: ep, ty: elemTy)
        true
    }
    private static fun hasYieldInoutIndexArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, callN: u32, _ bst: Span<u32>) -> bool {
        let argOff = AstArena.nodeB(ast, callN) as usize
        let argc = AstArena.nodeAux(ast, callN) as usize
        var info = Span<u32>(stack: 2)
        var keyBox = Span<u64>(stack: 1)
        for i in 0..argc {
            if argOff +% i >= extra.count { break }
            let aw: u32 = extra[argOff +% i]
            let an: u32 = AstArena.nodeA(ast, aw)
            if (AstArena.nodeAux(ast, aw) & 1) != 0 && AstArena.nodeKind(ast, an) == AstKind.index && LlvmExprEmit2.lookupYieldAddrSym(src, tokens, ast, extra, syms, lvars, baseN: AstArena.nodeA(ast, an), bst, &info, &keyBox) != 0xFFFF_FFFF { return true }
        }
        false
    }
    private static fun tryLowerYieldInoutCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, exprN: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> bool {
        if AstArena.nodeKind(ast, exprN) != AstKind.call { return false }
        let callee: u32 = AstArena.nodeA(ast, exprN)
        if AstArena.nodeKind(ast, callee) != AstKind.ident || !LlvmAstStmt.hasYieldInoutIndexArg(src, tokens, ast, extra, syms, lvars, callN: exprN, bst) { return false }
        let nt: u32 = AstArena.nodeToken(ast, callee)
        let sym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: nt))
        if sym == 0xFFFF_FFFF { return false }
        let argOff = AstArena.nodeB(ast, exprN) as usize
        let argc = AstArena.nodeAux(ast, exprN) as usize
        var ar = Span<u32>(stack: 64)
        var at = Span<u32>(stack: 64)
        var info = Span<u32>(stack: 2)
        var keyBox = Span<u64>(stack: 1)
        for i in 0..argc {
            if i >= 64 || argOff +% i >= extra.count { break }
            let aw: u32 = extra[argOff +% i]
            let an: u32 = AstArena.nodeA(ast, aw)
            let ySym: u32 = ((AstArena.nodeAux(ast, aw) & 1) != 0 && AstArena.nodeKind(ast, an) == AstKind.index) ? LlvmExprEmit2.lookupYieldAddrSym(src, tokens, ast, extra, syms, lvars, baseN: AstArena.nodeA(ast, an), bst, &info, &keyBox) : 0xFFFF_FFFF
            let av: LlvmVal = ySym != 0xFFFF_FFFF
                ? LlvmExprEmit2.callYieldAddr(syms, sym: ySym, addrKey: keyBox[0], basePtrReg: info[0], idx: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, an), &ir, &bst, &cpool), &ir, &bst, &cpool)
                : LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, an, &ir, &bst, &cpool), to: LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, i)))
            ar[i] = av.reg
            at[i] = av.ty.id
        }
        let _r: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFFF, nameToken: nt, ar, at, argc: argc, returnType: LlvmTy.fromSema(SemaTable.symbolReturnType(syms, sym)))
        true
    }
    private static fun lowerReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, rv: u32, retAux: u32, returnType: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if rv == 0 { LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
            LlvmAstHelpers.emitCtAndReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType), isVoidVal: true, expected: returnType, &ir, &bst, &cpool)
            return }
        LlvmRaii.disarmExpr(src, tokens, ast, exprNode: rv, &ir, &bst)
        let v: LlvmVal = (retAux == 3 || (retAux == 2 && LlvmTy.isAnyPtr(returnType))) ? LlvmAstStmt.lowerYieldPlacePtr(src, tokens, ast, extra, syms, lvars, placeN: rv, returnType: returnType, &ir, &bst, &cpool) : LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: rv, ty: returnType, &ir, &bst, &cpool)
        LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
        LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
        LlvmAstHelpers.emitCtAndReturn(v, isVoidVal: false, expected: returnType, &ir, &bst, &cpool)
    }
    private static fun lowerRequireStatement(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, exprN: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let lOk: u32 = LlvmStmtCf.beginRequireBranch(src, tokens, ast, extra, syms, lvars, exprN: exprN, &ir, &bst, &cpool)
        if lOk == 0xFFFF_FFFF { return }
        if bst[77] != 0 { LlvmBuilder.br(&ir, &bst, to: bst[77] -% 1) }
        else { LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
            LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0), expected: LlvmTy.i1) }
        LlvmBuilder.label(&ir, &bst, lOk)
        if tailReturn && bst[3] == 0 {
            LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
            LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
            LlvmAstHelpers.emitTestReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType), isVoidVal: true, expected: LlvmTy.i1, &ir, &bst)
        }
    }
    private static fun lowerLetStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let preDefers: u32 = bst.count >= 33 ? bst[32] : 0
        LlvmStmtSlot.lowerLet(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool)
        let postDefers: u32 = bst.count >= 33 ? bst[32] : 0
        if bst.count >= 59 && bst[58] > 0 && postDefers > preDefers {
            bst[32] = preDefers
            LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
            bst[32] = postDefers
        }
    }
    private static fun registerDiscardRaii(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, tok: u32, exprN: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        let spanTag: u32 = LlvmRaii.takeSpanAlloc(&bst)
        if spanTag == 0 && v.ty.id != 13 { return }
        if v.ty.id == 13 && AstArena.nodeKind(ast, exprN) == AstKind.ident {
            let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, exprN), lvars, bst)
            let pfx: u64 = otok != 0xFFFF_FFFF && (otok as usize) < tokens.count ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok) : 0
            if LlvmRaii.releasableLinearKey(syms, symbolCount: bst[25], ownerPrefix: pfx) != 0 { LlvmRaii.disarmExpr(src, tokens, ast, exprNode: exprN, &ir, &bst) }
        }
        var rInfo = Span<u32>(stack: 7)
        rInfo[0] = tok
        rInfo[1] = v.reg
        rInfo[2] = v.ty.id
        rInfo[4] = 0xFFFF_FFFF
        rInfo[5] = exprN
        rInfo[6] = spanTag
        LlvmRaii.registerBinding(src, tokens, ast, extra, syms, lvars, rInfo, &ir, &bst)
    }
    private static fun lowerExprStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, stmtN: u32, tailReturn: bool, returnType: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let exprN: u32 = AstArena.nodeA(ast, stmtN)
        let isDiscard: bool = AstArena.nodeAux(ast, stmtN) != 0
        let effTail: bool = tailReturn && !isDiscard
        if !isDiscard && LlvmAstHelpers.isRequireAssertionCall(src, tokens, ast, syms, exprN: exprN, bst) { LlvmAstStmt.lowerRequireStatement(src, tokens, ast, extra, syms, &lvars, exprN: exprN, tailReturn: effTail, &ir, &bst, &cpool)
            return }
        if !effTail && LlvmAstStmt.tryLowerYieldInoutCall(src, tokens, ast, extra, syms, lvars, exprN: exprN, &ir, &bst, &cpool) { return }
        if effTail { LlvmRaii.disarmExpr(src, tokens, ast, exprNode: exprN, &ir, &bst) }
        let v: LlvmVal = effTail ? LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: exprN, ty: returnType, &ir, &bst, &cpool) : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, exprN, &ir, &bst, &cpool)
        if isDiscard { LlvmAstStmt.registerDiscardRaii(src, tokens, ast, extra, syms, lvars, tok: AstArena.nodeToken(ast, stmtN), exprN: exprN, v: v, &ir, &bst) }
        else if effTail && bst[3] == 0 {
            LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
            LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
            LlvmAstHelpers.emitCtAndReturn(v, isVoidVal: v.ty.id == 0, expected: returnType, &ir, &bst, &cpool)
        }
    }
    /// Lowers one AST statement (exported for `LlvmBinEmit.lowerParamTest`).
    pub static fun lowerStatement(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if bst[3] != 0 { return }
        let returnType = LlvmTy.fromIdentifier(bst[24])
        switch AstArena.nodeKind(ast, node) {
            case 11, 12 { LlvmAstStmt.lowerLetStmt(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 13 { if !LlvmAstStmt.tryLowerYieldAssign(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool) { LlvmAstAssign.lowerAssign(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool) } }
            case 19 { LlvmAstStmt.lowerReturn(src, tokens, ast, extra, syms, &lvars, rv: AstArena.nodeA(ast, node), retAux: AstArena.nodeAux(ast, node), returnType: returnType, &ir, &bst, &cpool) }
            case 22 { LlvmAstStmt.lowerExprStmt(src, tokens, ast, extra, syms, &lvars, stmtN: node, tailReturn: tailReturn, returnType: returnType, &ir, &bst, &cpool) }
            default {
                let scope: u32 = bst[5]
                LlvmAstStmt.lowerCtrlStatement(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool)
                let nk: u32 = AstArena.nodeKind(ast, node)
                if !(nk == 48 || (nk == 14 && AstArena.nodeAux(ast, node) == 2)) { bst[5] = scope }
            }
        }
        LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
    }

    pub static fun lowerBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, blk: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if blk == 0 { return }
        let savedDefers: u32 = bst.count >= 33 ? bst[32] : 0
        let savedRaii: u32 = bst.count >= 184 ? bst[82] : 0
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.count { LlvmAstStmt.lowerStatement(src, tokens, ast, extra, syms, &lvars, extra[off +% i], tailReturn: tailReturn && (i +% 1 == cnt), &ir, &bst, &cpool) }
        }
        if bst[3] == 0 { LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: savedDefers, isError: false, &ir, &bst, &cpool) }
        LlvmRaii.restoreScope(savedDefers: savedDefers, savedRaii: savedRaii, &bst)
    }
}
