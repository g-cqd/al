/// `al` Slot-Expression Statement Lowering (`let x = do/catch`, `let x = switch`, `let`/`var` dispatch) (`proven`).
///
/// Extracted from `LlvmAstStmt` (`compiler.emit.llvm_ast_stmt`) as a dedicated top layer
/// (`llvm_stmt_slot` -> `llvm_ast_stmt` -> `llvm_ast_assign` + `llvm_stmt_cf`) keeping the module DAG acyclic.
proven mod compiler.emit.llvm_stmt_slot

use compiler.ast.arena
use compiler.emit.llvm_ast_assign
use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_ast_stmt
use compiler.emit.llvm_async
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_proto
use compiler.emit.llvm_raii
use compiler.emit.llvm_stmt_cf

/// Lowers slot-backed expression statements (`do/catch`, `switch`, and `let`/`var` dispatch).
pub struct LlvmStmtSlot {
    /// Lowers a `do { ... } catch` expression into `slot` (used by `let x = do/catch` and slot tails).
    pub static fun lowerDoCatchIntoSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, dcNode: u32, slot: LlvmVal, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let lCatch: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        var saved = Span<u32>(stack: 4)
        LlvmStmtCf.beginDoCatch(lCatch: lCatch, &bst, &saved)
        let savedTryLvars: u32 = bst[5]
        LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, AstArena.nodeA(ast, dcNode), slot: slot, targetTy: ty, &ir, &bst, &cpool)
        bst[5] = savedTryLvars
        LlvmStmtCf.endDoCatchTry(saved, lDone: lDone, &ir, &bst)
        LlvmBuilder.label(&ir, &bst, lCatch)
        LlvmStmtCf.bindCatchError(src, tokens, ast, dcNode: dcNode, saved, &lvars, &ir, &bst)
        LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, dcNode), slot: slot, targetTy: ty, &ir, &bst, &cpool)
        bst[5] = savedTryLvars
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
    }

    private static fun registerSlotRaii(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, slot: LlvmVal, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let otok: u32 = ty.id == 13 && AstArena.nodeA(ast, node) != 0 ? AstArena.nodeToken(ast, AstArena.nodeA(ast, node)) : 0xFFFF_FFFF
        var rInfo = Span<u32>(stack: 7)
        rInfo[0] = AstArena.nodeToken(ast, node)
        rInfo[1] = slot.reg
        rInfo[2] = ty.id
        rInfo[3] = 1
        rInfo[4] = otok
        rInfo[5] = AstArena.nodeB(ast, node)
        rInfo[6] = 0
        LlvmRaii.registerBinding(src, tokens, ast, extra, syms, lvars, rInfo, &ir, &bst)
    }

    /// Lowers `let x = do { ... } catch { ... }`.
    pub static fun lowerLetDoCatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, ty)
        LlvmStmtSlot.lowerDoCatchIntoSlot(src, tokens, ast, extra, syms, &lvars, dcNode: AstArena.nodeB(ast, node), slot: slot, ty: ty, &ir, &bst, &cpool)
        LlvmStmtCf.bindLetSlotResult(src, tokens, ast, node, slot: slot, ty: ty, &lvars, &bst)
        LlvmStmtSlot.registerSlotRaii(src, tokens, ast, extra, syms, lvars, node, slot: slot, ty: ty, &ir, &bst)
    }

    /// Lowers a runtime `switch` expression storing its matched arm into `slot`.
    pub static fun lowerRuntimeSwitchIntoSlot(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, swNode: u32, slot: LlvmVal, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        var meta = Span<u32>(stack: 4)
        let scrut: LlvmVal = LlvmStmtCf.evalSwitchScrut(src, tokens, ast, extra, syms, lvars, swNode: swNode, &ir, &bst, &cpool, &meta)
        for i in 0..(meta[1] as usize) {
            if (meta[0] as usize) +% i >= extra.count {
                break
            }
            let arm: u32 = extra[(meta[0] as usize) +% i]
            let pn = (AstArena.nodeAux(ast, arm) & 0xFF) as usize
            if pn == 0 {
                let savedDefArm: u32 = bst[5]
                LlvmStmtCf.bindCatchDefaultArm(src, tokens, ast, arm: arm, scrut: scrut, scrutOwner: meta[2], &lvars, &bst)
                LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, AstArena.nodeB(ast, arm), slot: slot, targetTy: ty, &ir, &bst, &cpool)
                bst[5] = savedDefArm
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

    /// Lowers `let x = switch ...`.
    pub static fun lowerLetSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let swNode: u32 = AstArena.nodeB(ast, node)
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, ty)
        var chosenOut = Span<u32>(stack: 1)
        if LlvmStmtCf.resolveTargetSwitchOrRuntime(src, tokens, ast, extra, swNode: swNode, &bst, &chosenOut) {
            if chosenOut[0] != 0 {
                LlvmAstStmt.lowerBlockIntoSlot(src, tokens, ast, extra, syms, &lvars, chosenOut[0], slot: slot, targetTy: ty, &ir, &bst, &cpool)
            }
        }
        else {
            LlvmStmtSlot.lowerRuntimeSwitchIntoSlot(src, tokens, ast, extra, syms, &lvars, swNode: swNode, slot: slot, ty: ty, &ir, &bst, &cpool)
        }
        LlvmStmtCf.bindLetSlotResult(src, tokens, ast, node, slot: slot, ty: ty, &lvars, &bst)
        LlvmStmtSlot.registerSlotRaii(src, tokens, ast, extra, syms, lvars, node, slot: slot, ty: ty, &ir, &bst)
    }

    /// Lowers `let` and `var` statements (`plain`, `do/catch`, `switch`, and `async let`).
    pub static fun lowerLet(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        LlvmAstHelpers.checkReservedTarget(src, tokens, tok: AstArena.nodeToken(ast, node), &bst)
        let typeN: u32 = AstArena.nodeA(ast, node)
        let curOwner: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        let declarationType: LlvmTy = typeN != 0 ? LlvmProto.resolveTypeOrSelf(src, tokens, ast, syms, symCount: bst[25], ownerToken: curOwner, typeNode: typeN) : LlvmTy.i64
        let laux: u32 = AstArena.nodeAux(ast, node)
        if laux == 1 {
            LlvmStmtSlot.lowerLetDoCatch(src, tokens, ast, extra, syms, &lvars, node, ty: declarationType, &ir, &bst, &cpool)
        }
        else if laux == 2 {
            LlvmStmtSlot.lowerLetSwitch(src, tokens, ast, extra, syms, &lvars, node, ty: declarationType, &ir, &bst, &cpool)
        }
        else if laux == 3 {
            LlvmAsync.lowerAsyncLet(src, tokens, ast, node, declarationType: declarationType, &lvars, &ir, &bst, &cpool)
        }
        else {
            LlvmAstAssign.lowerLetPlain(src, tokens, ast, extra, syms, &lvars, node, declarationType: declarationType, &ir, &bst, &cpool)
        }
    }
}

test "LlvmStmtSlot lowerDoCatchIntoSlot emits catch/done labels for empty blocks" {
    let src: Span<u8> = ""
    var tokens = Span<u64>(stack: 4)
    var ast = Span<u32>(stack: 32)
    var extra = Span<u32>(stack: 16)
    var syms = Span<u64>(stack: 16)
    var lvars = Span<u64>(stack: 16)
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 184)
    var cpool = Span<u32>(stack: 16)
    LlvmBuilder.initialize(&bst)
    let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
    LlvmStmtSlot.lowerDoCatchIntoSlot(src, tokens, ast, extra, syms, &lvars, dcNode: 0, slot: slot, ty: LlvmTy.i64, &ir, &bst, &cpool)
    expect(bst[0] >= 4 && bst[2] >= 2)
}
