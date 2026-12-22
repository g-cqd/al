/// Strongly-Typed AST -> `LlvmBuilder` Statement, Module & Test Lowering (Zero Strings!) (SH12).
///
/// Lowers full functions, structs, `if`/`else if`/`else`, `switch`/`case`/`default`, `for i in lo..hi`,
/// `for cond`, `break`/`continue`, compound assigns, `return`, and inline `test` blocks strictly
/// into nominal `LlvmBuilder` SSA IR, then serializes via `LlvmRender`.
/// `bst[24]=ret_ty_id`, `bst[25]=sym_cnt`.
proven mod compiler.emit.llvm_ast_stmt

use compiler.emit.llvm_ast_assign
use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_async

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_expr_init
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_proto
use compiler.emit.llvm_raii
use compiler.emit.llvm_render
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Strongly-typed statement & module lowering engine (zero text generation during lowering!).
pub struct LlvmAstStmt {
    private static fun lowerIfOptional(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ifAux: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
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
            LlvmAstHelpers.bindOptPayload(src, tokens, ast, node, optReg: oReg[0], optTy: oTy[0], &lvars, &ir, &bst)
            return
        }
        let lt: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        let lend: u32 = eb != 0 ? LlvmBuilder.nextLabel(&bst) : le
        LlvmBuilder.conditionBranch(&ir, &bst, isSome, thenL: lt, elseL: le)
        LlvmBuilder.label(&ir, &bst, lt)
        let saved: u32 = bst[5]
        LlvmAstHelpers.bindOptPayload(src, tokens, ast, node, optReg: oReg[0], optTy: oTy[0], &lvars, &ir, &bst)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, tb, tailReturn: tailReturn, &ir, &bst, &cpool)
        bst[5] = saved
        LlvmBuilder.br(&ir, &bst, to: lend)
        if eb != 0 {
            LlvmBuilder.label(&ir, &bst, le)
            if AstArena.nodeKind(ast, eb) == AstKind.ifStatement() {
                LlvmAstStmt.lowerIf(src, tokens, ast, extra, syms, &lvars, eb, tailReturn: tailReturn, &ir, &bst, &cpool)
            } else {
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, eb, tailReturn: tailReturn, &ir, &bst, &cpool)
            }
            LlvmBuilder.br(&ir, &bst, to: lend)
        }
        LlvmBuilder.label(&ir, &bst, lend)
    }
    private static fun lowerIf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let ifAux: u32 = AstArena.nodeAux(ast, node)
        if ifAux != 0 {
            LlvmAstStmt.lowerIfOptional(src, tokens, ast, extra, syms, &lvars, node, ifAux: ifAux, tailReturn: tailReturn, &ir, &bst, &cpool)
            return
        }
        var pair = Span<u32>(stack: 2)
        var lbls = Span<u32>(stack: 2)
        LlvmAstAssign.evalIfCondAndLabels(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool, &pair, &lbls)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, pair[0], tailReturn: tailReturn, &ir, &bst, &cpool)
        LlvmBuilder.br(&ir, &bst, to: lbls[1])
        if pair[1] != 0 {
            LlvmBuilder.label(&ir, &bst, lbls[0])
            if AstArena.nodeKind(ast, pair[1]) == AstKind.ifStatement() {
                LlvmAstStmt.lowerIf(src, tokens, ast, extra, syms, &lvars, pair[1], tailReturn: tailReturn, &ir, &bst, &cpool)
            } else {
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, pair[1], tailReturn: tailReturn, &ir, &bst, &cpool)
            }
            LlvmBuilder.br(&ir, &bst, to: lbls[1])
        }
        LlvmBuilder.label(&ir, &bst, lbls[1])
    }

    private static fun lowerSwitch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        var chosenOut = Span<u32>(stack: 1)
        if LlvmAstAssign.resolveTargetSwitchOrRuntime(src, tokens, ast, extra, swNode: node, &bst, &chosenOut) {
            if chosenOut[0] != 0 {
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, chosenOut[0], tailReturn: tailReturn, &ir, &bst, &cpool)
            }
            return
        }
        var meta = Span<u32>(stack: 4)
        let scrut: LlvmVal = LlvmAstAssign.evalSwitchScrut(src, tokens, ast, extra, syms, lvars, swNode: node, &ir, &bst, &cpool, &meta)
        for i in 0..(meta[1] as usize) {
            if (meta[0] as usize) +% i >= extra.count { break }
            let arm: u32 = extra[(meta[0] as usize) +% i]
            let pn = AstArena.nodeAux(ast, arm) as usize
            if pn == 0 {
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, arm), tailReturn: tailReturn, &ir, &bst, &cpool)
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
    private static fun lowerForRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        var labels = Span<u32>(stack: 3)
        var regs = Span<u32>(stack: 3)
        LlvmAstHelpers.lowerForRangeInit(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool, &labels, &regs)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: false, &ir, &bst, &cpool)
        LlvmAstHelpers.lowerForRangeEnd(labels, regs, &ir, &bst)
    }
    private static fun lowerForCondition(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        var labels = Span<u32>(stack: 2)
        LlvmAstAssign.beginForCond(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool, &labels)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: false, &ir, &bst, &cpool)
        LlvmAstAssign.endForCond(labels, &ir, &bst)
    }

    private static fun lowerTailSlotStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, stN: u32, slot: LlvmVal, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let k: u32 = AstArena.nodeKind(ast, stN)
        if k == AstKind.expressionStatement() {
            let v: LlvmVal = LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: AstArena.nodeA(ast, stN), ty: targetTy, &ir, &bst, &cpool)
            LlvmBuilder.store(&ir, &bst, v, into: slot, ty: targetTy)
            LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
            return
        }
        if k == AstKind.switchStatement() {
            LlvmAstStmt.lowerRuntimeSwitchIntoSlot(src, tokens, ast, extra, syms, &lvars, swNode: stN, slot: slot, ty: targetTy, &ir, &bst, &cpool)
            return
        }
        if k == AstKind.doCatchStatement() {
            LlvmAstStmt.lowerDoCatchIntoSlot(src, tokens, ast, extra, syms, &lvars, dcNode: stN, slot: slot, ty: targetTy, &ir, &bst, &cpool)
            return
        }
        LlvmAstStmt.lowerStatement(src, tokens, ast, extra, syms, &lvars, stN, tailReturn: false, &ir, &bst, &cpool)
    }

    /// Lowers a block as an expression storing its final value into `slot` (used by `let x = do/catch`, `let x = switch`, and `async let` workers).
    pub static fun lowerBlockIntoSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, blk: u32, slot: LlvmVal, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if blk == 0 { return }
        let savedDefers: u32 = bst.count >= 33 ? bst[32] : 0
        let savedRaii: u32 = bst.count >= 184 ? bst[82] : 0
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let stN: u32 = extra[off +% i]
            if i +% 1 == cnt {
                LlvmAstStmt.lowerTailSlotStmt(src, tokens, ast, extra, syms, &lvars, stN: stN, slot: slot, targetTy: targetTy, &ir, &bst, &cpool)
            } else {
                LlvmAstStmt.lowerStatement(src, tokens, ast, extra, syms, &lvars, stN, tailReturn: false, &ir, &bst, &cpool)
            }
        }
        if bst[3] == 0 { LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: savedDefers, isError: false, &ir, &bst, &cpool) }
        LlvmRaii.restoreScope(savedDefers: savedDefers, savedRaii: savedRaii, &bst)
    }

    private static fun lowerDoCatchIntoSlot(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, dcNode: u32, slot: LlvmVal, ty: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let lCatch: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        var saved = Span<u32>(stack: 4)
        LlvmAstAssign.beginDoCatch(lCatch: lCatch, &bst, &saved)
        let savedTryLvars: u32 = bst[5]
        LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, AstArena.nodeA(ast, dcNode), slot: slot, targetTy: ty, &ir, &bst, &cpool)
        bst[5] = savedTryLvars
        LlvmAstAssign.endDoCatchTry(saved, lDone: lDone, &ir, &bst)
        LlvmBuilder.label(&ir, &bst, lCatch)
        LlvmAstAssign.bindCatchError(src, tokens, ast, dcNode: dcNode, saved, &lvars, &ir, &bst)
        LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, dcNode), slot: slot, targetTy: ty, &ir, &bst, &cpool)
        bst[5] = savedTryLvars
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
    }

    private static fun lowerLetDoCatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ty: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, ty)
        LlvmAstStmt.lowerDoCatchIntoSlot(src, tokens, ast, extra, syms, &lvars, dcNode: AstArena.nodeB(ast, node), slot: slot, ty: ty, &ir, &bst, &cpool)
        LlvmAstAssign.bindLetSlotResult(src, tokens, ast, node, slot: slot, ty: ty, &lvars, &bst)
    }
    private static fun lowerRuntimeSwitchIntoSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, swNode: u32, slot: LlvmVal, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        var meta = Span<u32>(stack: 4)
        let scrut: LlvmVal = LlvmAstAssign.evalSwitchScrut(src, tokens, ast, extra, syms, lvars, swNode: swNode, &ir, &bst, &cpool, &meta)
        for i in 0..(meta[1] as usize) {
            if (meta[0] as usize) +% i >= extra.count { break }
            let arm: u32 = extra[(meta[0] as usize) +% i]
            let pn = AstArena.nodeAux(ast, arm) as usize
            if pn == 0 {
                LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, arm), slot: slot, targetTy: ty, &ir, &bst, &cpool)
                LlvmBuilder.br(&ir, &bst, to: meta[3])
                break
            }
            let savedScope: u32 = bst[5]
            let lNext: u32 = LlvmAstHelpers.matchAndEnterSwitchArm(src, tokens, ast, extra, syms, &lvars, scrut: scrut, scrutOwner: meta[2], arm: arm, &ir, &bst, &cpool)
            LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, arm), slot: slot, targetTy: ty, &ir, &bst, &cpool)
            bst[5] = savedScope
            LlvmBuilder.br(&ir, &bst, to: meta[3])
            LlvmBuilder.label(&ir, &bst, lNext)
        }
        LlvmBuilder.br(&ir, &bst, to: meta[3])
        LlvmBuilder.label(&ir, &bst, meta[3])
    }

    private static fun lowerLetSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let swNode: u32 = AstArena.nodeB(ast, node)
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, ty)
        var chosenOut = Span<u32>(stack: 1)
        if LlvmAstAssign.resolveTargetSwitchOrRuntime(src, tokens, ast, extra, swNode: swNode, &bst, &chosenOut) {
            if chosenOut[0] != 0 {
                LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, chosenOut[0], slot: slot, targetTy: ty, &ir, &bst, &cpool)
            }
        } else {
            LlvmAstStmt.lowerRuntimeSwitchIntoSlot(src, tokens, ast, extra, syms, &lvars, swNode: swNode, slot: slot, ty: ty, &ir, &bst, &cpool)
        }
        LlvmAstAssign.bindLetSlotResult(src, tokens, ast, node, slot: slot, ty: ty, &lvars, &bst)
    }

    private static fun lowerLet(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        LlvmAstHelpers.checkReservedTarget(src, tokens, tok: AstArena.nodeToken(ast, node), &bst)
        let typeN: u32 = AstArena.nodeA(ast, node)
        let curOwner: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        let declarationType: LlvmTy = typeN != 0 ? LlvmProto.resolveTypeOrSelf(src, tokens, ast, syms, symCount: bst[25], ownerToken: curOwner, typeNode: typeN) : LlvmTy.i64()
        let laux: u32 = AstArena.nodeAux(ast, node)
        if laux == 1 {
            LlvmAstStmt.lowerLetDoCatch(src, tokens, ast, extra, syms, &lvars, node, ty: declarationType, &ir, &bst, &cpool)
        } else if laux == 2 {
            LlvmAstStmt.lowerLetSwitch(src, tokens, ast, extra, syms, &lvars, node, ty: declarationType, &ir, &bst, &cpool)
        } else if laux == 3 {
            LlvmAsync.lowerAsyncLet(src, tokens, ast, node, declarationType: declarationType, &lvars, &ir, &bst, &cpool)
        } else {
            LlvmAstAssign.lowerLetPlain(src, tokens, ast, extra, syms, &lvars, node, declarationType: declarationType, &ir, &bst, &cpool)
        }
    }
    private static fun lowerDoCatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let lCatch: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        var saved = Span<u32>(stack: 4)
        LlvmAstAssign.beginDoCatch(lCatch: lCatch, &bst, &saved)
        let savedTryLvars: u32 = bst[5]
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeA(ast, node), tailReturn: tailReturn, &ir, &bst, &cpool)
        bst[5] = savedTryLvars
        LlvmAstAssign.endDoCatchTry(saved, lDone: lDone, &ir, &bst)
        LlvmBuilder.label(&ir, &bst, lCatch)
        LlvmAstAssign.bindCatchError(src, tokens, ast, dcNode: node, saved, &lvars, &ir, &bst)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: tailReturn, &ir, &bst, &cpool)
        bst[5] = savedTryLvars
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
    }
    private static fun lowerForIn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        var labels = Span<u32>(stack: 3)
        var regs = Span<u32>(stack: 3)
        let _ok: bool = LlvmAstHelpers.lowerForInInit(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool, &labels, &regs)
        LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, node), tailReturn: false, &ir, &bst, &cpool)
        LlvmAstHelpers.lowerForRangeEnd(labels, regs, &ir, &bst)
    }
    private static fun runDefers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, fromDepth: u32, isError: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if bst.count < 80 { return }
        let savedTryCnt: u32 = bst[58]
        bst[58] = 0
        var idx: u32 = bst[32]
        for idx > fromDepth limit 16 {
            idx = idx -% 1
            let enc: u32 = bst[33 +% (idx as usize)]
            if (enc & LlvmRaii.raiiDeferBit()) != 0 {
                LlvmRaii.emitCleanup(idx: enc & 0xF, &ir, &bst, &cpool)
            } else if ((enc & 0x8000_0000) == 0) || isError {
                let savedDepth: u32 = bst[32]
                let savedDeferExit: u32 = bst[77]
                let lDeferDone: u32 = LlvmBuilder.nextLabel(&bst)
                bst[32] = idx
                bst[77] = lDeferDone +% 1
                LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, enc & 0x7FFF_FFFF, tailReturn: false, &ir, &bst, &cpool)
                if bst[3] == 0 { LlvmBuilder.br(&ir, &bst, to: lDeferDone) }
                LlvmBuilder.label(&ir, &bst, lDeferDone)
                bst[32] = savedDepth
                bst[77] = savedDeferExit
            }
        }
        bst[58] = savedTryCnt
    }

    private static fun emitOneTryDeferStub(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, lbl: u32, catchTag: u32, fromD: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        LlvmBuilder.label(&ir, &bst, lbl)
        LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: fromD, isError: true, &ir, &bst, &cpool)
        LlvmAstAssign.finishTryDeferStub(catchTag: catchTag, &ir, &bst)
    }

    private static fun flushTryDefers(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        var labels = Span<u32>(stack: 16)
        var meta = Span<u32>(stack: 4)
        let lim: usize = LlvmAstAssign.drainTryDeferLabels(&bst, &labels, &meta, &ir)
        if lim == 0 {
            return
        }
        for i in 0..lim {
            LlvmAstStmt.emitOneTryDeferStub(src, tokens, ast, extra, syms, &lvars, lbl: labels[i], catchTag: meta[2], fromD: meta[3], &ir, &bst, &cpool)
        }
        if meta[0] == 0 {
            LlvmBuilder.label(&ir, &bst, meta[1])
        } else {
            bst[3] = 1
        }
    }

    private static fun lowerThrowStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let ev: LlvmVal = LlvmAstAssign.evalThrowVal(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool)
        let catchTag: u32 = bst.count >= 31 ? bst[30] : 0
        let fromD: u32 = (catchTag != 0 && bst.count >= 64) ? bst[57] : 0
        LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: fromD, isError: true, &ir, &bst, &cpool)
        LlvmAstAssign.finishThrow(ev: ev, catchTag: catchTag, &ir, &bst)
    }

    private static fun lowerCtrlStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        switch AstArena.nodeKind(ast, node) {
            case 14 { LlvmAstStmt.lowerIf(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
            case 15 { LlvmAstStmt.lowerSwitch(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
            case 17 { LlvmAstStmt.lowerForRange(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 18 { LlvmAstStmt.lowerForCondition(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 23 { LlvmAstHelpers.pushDefer(ast, deferNode: node, &bst) }
            case 47 { LlvmAstStmt.lowerForIn(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 48 {
                let sn: u32 = AstArena.nodeA(ast, node)
                let sk: u32 = AstArena.nodeKind(ast, sn)
                let sp: LlvmVal = (sk == AstKind.structLiteral() || sk == AstKind.stringLiteral()) ? LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: sn, ty: sk == AstKind.stringLiteral() ? LlvmTy.spanU8() : LlvmTy.spanU64(), &ir, &bst, &cpool) : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sn, &ir, &bst, &cpool)
                LlvmObjRender.lowerDecompStatement(src, tokens, ast, extra, sp, node, &lvars, &ir, &bst)
            }
            case 20 {
                LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: LlvmBuilder.currentLoopDeferDepth(bst), isError: false, &ir, &bst, &cpool)
                LlvmBuilder.emitBreak(&ir, &bst)
            }
            case 21 {
                LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: LlvmBuilder.currentLoopDeferDepth(bst), isError: false, &ir, &bst, &cpool)
                LlvmBuilder.emitContinue(&ir, &bst)
            }
            case 10 { LlvmAstStmt.lowerBlock(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
            case 24 { LlvmAstStmt.lowerThrowStmt(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 25 { LlvmAstStmt.lowerDoCatch(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool) }
            default {}
        }
    }

    /// Initializes the per-test assertion failure slot (`bst[75]`) and seen-assertion flag (`bst[76]`).
    private static fun lowerReturn(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, rv: u32, returnType: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if rv == 0 {
            LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
            LlvmAstHelpers.emitCtAndReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType()), isVoidVal: true, expected: returnType, &ir, &bst, &cpool)
            return
        }
        LlvmRaii.disarmExpr(src, tokens, ast, exprNode: rv, &ir, &bst)
        let v: LlvmVal = LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: rv, ty: returnType, &ir, &bst, &cpool)
        LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
        LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
        LlvmAstHelpers.emitCtAndReturn(v, isVoidVal: false, expected: returnType, &ir, &bst, &cpool)
    }

    private static fun lowerRequireStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, exprN: u32, tailReturn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let lOk: u32 = LlvmAstAssign.beginRequireBranch(src, tokens, ast, extra, syms, lvars, exprN: exprN, &ir, &bst, &cpool)
        if lOk == 0xFFFF_FFFF {
            return
        }
        if bst[77] != 0 {
            LlvmBuilder.br(&ir, &bst, to: bst[77] -% 1)
        } else {
            LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
            LlvmBuilder.ret(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 0), expected: LlvmTy.i1())
        }
        LlvmBuilder.label(&ir, &bst, lOk)
        if tailReturn && bst[3] == 0 {
            LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
            LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
            LlvmAstHelpers.emitTestReturn(LlvmVal(reg: 0, ty: LlvmTy.voidType()), isVoidVal: true, expected: LlvmTy.i1(), &ir, &bst)
        }
    }

    /// Lowers one AST statement (exported for `LlvmBinEmit.lowerParamTest`).
    pub static fun lowerStatement(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, tailReturn: bool, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if bst[3] != 0 {
            return
        }
        let returnType = LlvmTy.fromIdentifier(bst[24])
        switch AstArena.nodeKind(ast, node) {
            case 11, 12 { LlvmAstStmt.lowerLet(src, tokens, ast, extra, syms, &lvars, node, &ir, &bst, &cpool) }
            case 13 { LlvmAstAssign.lowerAssign(src, tokens, ast, extra, syms, lvars, node, &ir, &bst, &cpool) }
            case 19 { LlvmAstStmt.lowerReturn(src, tokens, ast, extra, syms, &lvars, rv: AstArena.nodeA(ast, node), returnType: returnType, &ir, &bst, &cpool) }
            case 22 {
                let exprN: u32 = AstArena.nodeA(ast, node)
                if LlvmAstHelpers.isRequireAssertionCall(src, tokens, ast, syms, exprN: exprN, bst) {
                    LlvmAstStmt.lowerRequireStatement(src, tokens, ast, extra, syms, &lvars, exprN: exprN, tailReturn: tailReturn, &ir, &bst, &cpool)
                    return
                }
                if tailReturn { LlvmRaii.disarmExpr(src, tokens, ast, exprNode: exprN, &ir, &bst) }
                let v: LlvmVal = tailReturn
                ? LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: exprN, ty: returnType, &ir, &bst, &cpool)
                : LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, exprN, &ir, &bst, &cpool)
                if tailReturn && bst[3] == 0 {
                    LlvmAstStmt.flushTryDefers(src, tokens, ast, extra, syms, &lvars, &ir, &bst, &cpool)
                    LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: 0, isError: false, &ir, &bst, &cpool)
                    LlvmAstHelpers.emitCtAndReturn(v, isVoidVal: v.ty.id == 0, expected: returnType, &ir, &bst, &cpool)
                }
            }
            default {
                // Names bound by a control statement (loop variables, `catch` errors, branch locals) end with it, so
                // a shadowing declaration inside never replaces the outer binding (`let v` in an `if` / loop / arm).
                let scope: u32 = bst[5]
                LlvmAstStmt.lowerCtrlStatement(src, tokens, ast, extra, syms, &lvars, node, tailReturn: tailReturn, &ir, &bst, &cpool)
                let nk: u32 = AstArena.nodeKind(ast, node)
                let keepBindings: bool = nk == 48 || (nk == 14 && AstArena.nodeAux(ast, node) == 2)
                if !keepBindings {
                    bst[5] = scope
                }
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
            if off +% i < extra.count {
                LlvmAstStmt.lowerStatement(src, tokens, ast, extra, syms, &lvars, extra[off +% i], tailReturn: tailReturn && (i +% 1 == cnt), &ir, &bst, &cpool)
            }
        }
        if bst[3] == 0 { LlvmAstStmt.runDefers(src, tokens, ast, extra, syms, &lvars, fromDepth: savedDefers, isError: false, &ir, &bst, &cpool) }
        LlvmRaii.restoreScope(savedDefers: savedDefers, savedRaii: savedRaii, &bst)
    }
}
