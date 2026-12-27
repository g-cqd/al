/// `al` Statement Control-Flow & Error-Handling IR Scaffolding (`proven`).
///
/// Extracted from `LlvmAstAssign` (`compiler.emit.llvm_ast_assign`) to isolate `do`/`catch`,
/// `throw`, `require`, `if`, `for`, `switch`, and `try`-defer IR scaffolding from assignment
/// and local-binding lowering.
proven mod compiler.emit.llvm_stmt_cf

use compiler.ast.arena
use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.lexer.token
use compiler.verify.target_facts

/// Control-flow and error-handling IR scaffolding helpers for `LlvmAstStmt`.
pub struct LlvmStmtCf {
    /// Clears the runtime error flag and binds the optional `catch err` variable (scalar or object error).
    pub static fun bindCatchError(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, dcNode: u32, _ saved: Span<u32>,
        lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        LlvmObjOps.clearError(&ir, &bst)
        let isObjErr: bool = bst.count >= 184 && bst[181] != 0
        let errOwner: u32 = bst.count >= 184 ? bst[182] : 0xFFFF_FFFF
        if bst.count >= 184 && saved.count >= 4 {
            bst[181] = saved[2]
            bst[182] = saved[3]
        }
        let etok: u32 = AstArena.nodeToken(ast, dcNode)
        let eTok0: u32 = etok -% 1
        let eIdx = eTok0 as usize
        if etok != 0 && !(eIdx < tokens.count && AstArena.tokenIsWord(src, tokens[eIdx], 0x5F, len: 1)) {
            if AstArena.nodeAux(ast, dcNode) == 0 {
                LlvmAstHelpers.checkReservedTarget(src, tokens, tok: etok -% 1, &bst)
            }
            if isObjErr {
                LlvmObjOps.lvarBindSSAOwner(src, tokens, etok -% 1, LlvmObjOps.loadErrorObj(&ir, &bst), ownerToken: errOwner, &lvars, &bst)
            }
            else if errOwner != 0xFFFF_FFFF {
                LlvmObjOps.lvarBindSSAOwner(src, tokens, etok -% 1, LlvmObjOps.loadError(&ir, &bst), ownerToken: errOwner, &lvars, &bst)
            }
            else {
                LlvmExprLower.lvarBindSSA(src, tokens, etok -% 1, LlvmObjOps.loadError(&ir, &bst), &lvars, &bst)
            }
        }
    }

    /// Binds `catch e { ... }` fallback arm variable (`arm.tok` is a user identifier, not `default`/`catch`/`if`).
    pub static fun bindCatchDefaultArm(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, arm: u32, scrut: LlvmVal, scrutOwner: u32,
        lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        let bt: u32 = AstArena.nodeToken(ast, arm)
        if (bt as usize) >= tokens.count || tokenKind(tokens[bt as usize]) != 25 { return }
        let t: u64 = tokens[bt as usize]
        if AstArena.tokenIsWord(src, t, 0x6863746163, len: 5) || AstArena.tokenIsWord(src, t, 0x5F, len: 1) { return }
        LlvmObjOps.lvarBindSSAOwner(src, tokens, bt, scrut, ownerToken: scrutOwner, &lvars, &bst)
    }

    /// Loop-label binding table stored in `bst[49]` (`slot 0`), `bst[185..187]` (`slots 1..3`), `bst[247..249]` (`slots 4..6`):
    /// maps loop stack depth `d` (`0..6`) to its 1-based label token (`0` = unlabeled).
    private static fun labelSlotIndex(depth: usize) -> usize {
        if depth == 0 { return 49 }
        depth <= 3 ? (184 +% depth) : (243 +% depth)
    }

    /// Sets or clears the 1-based label token for the active loop at stack depth `d = bst[7] - 1`.
    pub static fun setActiveLoopLabel(lblTokPlus1: u32, bst: inout Span<u32>) {
        if bst.count < 250 || bst[7] == 0 { return }
        let d = (bst[7] -% 1) as usize
        if d < 7 { bst[LlvmStmtCf.labelSlotIndex(depth: d)] = lblTokPlus1 }
    }

    /// Resolves loop stack index (`0..6`) for `break`/`continue` (`lblTokPlus1 == 0` -> innermost; else matching label hash).
    pub static fun resolveBreakLoopIndex(_ src: Span<u8>, _ tokens: Span<u64>, lblTokPlus1: u32, _ bst: Span<u32>) -> usize {
        if bst.count < 24 || bst[7] == 0 { return 0xFFFF_FFFF }
        let depth = bst[7] as usize
        if lblTokPlus1 == 0 || bst.count < 250 { return depth -% 1 }
        let wantIdx = (lblTokPlus1 -% 1) as usize
        if wantIdx >= tokens.count { return depth -% 1 }
        let wantH: u64 = AstArena.tokenHash(src, tokens[wantIdx])
        var i: usize = depth
        while i > 0 limit 7 {
            i -%= 1
            let enc: u32 = bst[LlvmStmtCf.labelSlotIndex(depth: i)]
            if enc != 0 && ((enc -% 1) as usize) < tokens.count && AstArena.tokenHash(src, tokens[(enc -% 1) as usize]) == wantH {
                return i
            }
        }
        depth -% 1
    }

    /// Returns the saved defer/RAII depth (`bst[50 + loopIdx]`) for target loop stack index `loopIdx`.
    pub static fun loopDeferDepthAt(loopIdx: usize, _ bst: Span<u32>) -> u32 {
        (bst.count >= 64 && loopIdx < 7) ? bst[50 +% loopIdx] : 0
    }

    /// Emits a branch to the `endL` (`isBreak == true`) or `contL` (`isBreak == false`) of target loop `loopIdx`.
    pub static fun emitBranchToLoop(loopIdx: usize, isBreak: bool, ir: inout Span<u64>, bst: inout Span<u32>) {
        if bst.count < 24 || loopIdx >= 7 { return }
        let targetL: u32 = bst[8 +% (loopIdx *% 2) +% (isBreak ? 1 : 0)]
        LlvmBuilder.br(&ir, &bst, to: targetL)
    }

    /// Saves outer `catch` state and activates `lCatch` for a `do { ... } catch` region.
    pub static fun beginDoCatch(lCatch: u32, bst: inout Span<u32>, savedOut: inout Span<u32>) {
        savedOut[0] = bst.count >= 31 ? bst[30] : 0
        savedOut[1] = bst.count >= 64 ? bst[57] : 0
        if savedOut.count >= 4 && bst.count >= 184 {
            savedOut[2] = bst[181]
            savedOut[3] = bst[182]
            bst[181] = 0
            bst[182] = 0xFFFF_FFFF
        }
        if bst.count >= 31 {
            bst[30] = lCatch +% 1
        }
        if bst.count >= 64 {
            bst[57] = bst[32]
        }
    }

    /// Branches to `lDone` and restores outer `catch` state after the `do` body finishes.
    pub static fun endDoCatchTry(_ saved: Span<u32>, lDone: u32, ir: inout Span<u64>, bst: inout Span<u32>) {
        LlvmBuilder.br(&ir, &bst, to: lDone)
        if bst.count >= 31 {
            bst[30] = saved[0]
        }
        if bst.count >= 64 {
            bst[57] = saved[1]
        }
    }

    /// Evaluates the expression operand of a `throw` statement with expected error type pushed in `bst[21]`.
    pub static fun evalThrowVal(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let prevExp: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if bst.count >= 82 && bst[80] != 0xFFFF_FFFF {
            bst[21] = bst[80]
        }
        let ev: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
        if bst.count >= 22 {
            bst[21] = prevExp
        }
        ev
    }

    /// Emits either a local branch to an enclosing `catch` handler or a propagating function throw return.
    pub static fun finishThrow(ev: LlvmVal, catchTag: u32, ir: inout Span<u64>, bst: inout Span<u32>) {
        if catchTag != 0 {
            if ev.ty.id == 13 && bst.count >= 184 {
                bst[181] = 1
                if bst[80] != 0xFFFF_FFFF && bst[182] == 0xFFFF_FFFF {
                    bst[182] = bst[80]
                }
            }
            LlvmObjOps.storeError(&ir, &bst, ev)
            LlvmBuilder.br(&ir, &bst, to: catchTag -% 1)
            return
        }
        LlvmObjOps.emitThrow(&ir, &bst, ev, returnType: LlvmTy.fromIdentifier(bst[24]))
    }

    /// Emits a cold call to `__al_expect_fail(failLine)` on the failure path of `expect(...)` / `require(...)`.
    pub static fun emitExpectFailCall(failLine: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        if failLine == 0 { return }
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, failLine as u64).reg
        at[0] = LlvmTy.i32.id
        let _ef: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF9E, ar, at, argc: 1, returnType: LlvmTy.voidType)
    }

    /// Emits the condition check and failure-flag store for a `require(cond)` test assertion statement.
    pub static fun beginRequireBranch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, exprN: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> u32 {
        let argc = AstArena.nodeAux(ast, exprN) as usize
        let argOff = AstArena.nodeB(ast, exprN) as usize
        if argc == 0 || argOff >= extra.count {
            return 0xFFFF_FFFF
        }
        bst[76] = 1
        let condRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool)
        let condVal: LlvmVal = LlvmBuilder.coerce(&ir, &bst, condRaw, to: LlvmTy.i1)
        let lOk: u32 = LlvmBuilder.nextLabel(&bst)
        let lFail: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, condVal, thenL: lOk, elseL: lFail)
        LlvmBuilder.label(&ir, &bst, lFail)
        LlvmStmtCf.emitExpectFailCall(failLine: LlvmEmitErr.tokenLineNumber(src, tokens, tokIdx: AstArena.nodeToken(ast, AstArena.nodeA(ast, exprN))), &ir, &bst, &cpool)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1), into: LlvmVal(reg: bst[75], ty: LlvmTy.pointerType), ty: LlvmTy.i1)
        lOk
    }

    /// Binds a slot-backed `let` result (`let x = do/catch` or `let x = switch`) into `lvars`.
    pub static fun bindLetSlotResult(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32,
        slot: LlvmVal, ty: LlvmTy, lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        let otok: u32 = ty.id == 13 && AstArena.nodeA(ast, node) != 0 ? AstArena.nodeToken(ast, AstArena.nodeA(ast, node)) : 0xFFFF_FFFF
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, node), slot, ty, ownerToken: otok, &lvars, &bst)
    }

    /// Evaluates an `if` condition, emits the conditional branch, enters the `then` block, and outputs branch blocks/labels.
    pub static fun evalIfCondAndLabels(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>,
        outPair: inout Span<u32>, outLabels: inout Span<u32>
    ) {
        let cond: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), to: LlvmTy.i1)
        let pair = AstArena.nodeB(ast, node) as usize
        let tb: u32 = pair < extra.count ? extra[pair] : 0
        let eb: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let lt: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        let lend: u32 = eb != 0 ? LlvmBuilder.nextLabel(&bst) : le
        LlvmBuilder.conditionBranch(&ir, &bst, cond, thenL: lt, elseL: le)
        LlvmBuilder.label(&ir, &bst, lt)
        outPair[0] = tb
        outPair[1] = eb
        outLabels[0] = le
        outLabels[1] = lend
    }

    /// Drains queued `try`-defer cleanup stub labels from `bst[58..75]`.
    pub static fun drainTryDeferLabels(bst: inout Span<u32>, labels: inout Span<u32>, outMeta: inout Span<u32>, ir: inout Span<u64>) -> usize {
        if bst.count < 80 || bst[58] == 0 {
            return 0
        }
        let cnt = bst[58] as usize
        let lim: usize = cnt <= 16 ? cnt : 16
        for i in 0..lim {
            labels[i] = bst[59 +% i]
        }
        bst[58] = 0
        let wasTerm: u32 = bst[3]
        let lCont: u32 = wasTerm == 0 ? LlvmBuilder.nextLabel(&bst) : 0
        if wasTerm == 0 {
            LlvmBuilder.br(&ir, &bst, to: lCont)
        }
        outMeta[0] = wasTerm
        outMeta[1] = lCont
        outMeta[2] = bst[30]
        outMeta[3] = bst[30] != 0 ? bst[57] : 0
        lim
    }

    /// Resolves a compile-time `switch Target.<fact>` into a single arm block, returning `false` for runtime switches.
    pub static fun resolveTargetSwitchOrRuntime(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        swNode: u32, bst: inout Span<u32>, outChosen: inout Span<u32>
    ) -> bool {
        let tfk: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: AstArena.nodeA(ast, swNode))
        if tfk == 0 {
            return false
        }
        let chosen: u32 = TargetFactsEval.resolveTargetSwitch(src, tokens, ast, extra, fk: tfk, armOffset: AstArena.nodeB(ast, swNode) as usize, armN: AstArena.nodeAux(ast, swNode) as usize, targetCode: bst.count >= 80 ? bst[79] : 0)
        if chosen == 0 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.runtimeTargetFact(), tok: AstArena.nodeToken(ast, swNode))
        }
        outChosen[0] = chosen
        true
    }

    /// Emits the header, condition test, and loop-stack push for `for cond` / `while cond`.
    pub static fun beginForCond(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, outLabels: inout Span<u32>
    ) {
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let cond: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), to: LlvmTy.i1)
        LlvmBuilder.conditionBranch(&ir, &bst, cond, thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(&bst, contL: lc, endL: le)
        let lblTok: u32 = bst.count >= 256 ? bst[255] : 0
        if bst.count >= 256 { bst[255] = 0 }
        LlvmStmtCf.setActiveLoopLabel(lblTokPlus1: lblTok, &bst)
        LlvmBuilder.label(&ir, &bst, lb)
        outLabels[0] = lc
        outLabels[1] = le
    }

    /// Pops loop labels, clears active loop label slot, emits the back-edge branch, and binds exit label for `for cond`.
    pub static fun endForCond(_ labels: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) {
        LlvmStmtCf.setActiveLoopLabel(lblTokPlus1: 0, &bst)
        LlvmBuilder.popLoop(&bst)
        LlvmBuilder.br(&ir, &bst, to: labels[0])
        LlvmBuilder.label(&ir, &bst, labels[1])
    }

    /// Evaluates a `switch` scrutinee and fills `outMeta = [armOff, armCnt, scrutOwner, lEnd]`.
    pub static fun evalSwitchScrut(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, swNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, outMeta: inout Span<u32>
    ) -> LlvmVal {
        let scrutN: u32 = AstArena.nodeA(ast, swNode)
        outMeta[0] = AstArena.nodeB(ast, swNode)
        outMeta[1] = AstArena.nodeAux(ast, swNode)
        outMeta[2] = LlvmAstHelpers.resolveScrutOwner(src, tokens, ast, extra, syms, lvars, scrutN: scrutN, bst)
        outMeta[3] = LlvmBuilder.nextLabel(&bst)
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, scrutN, &ir, &bst, &cpool)
    }

    /// Emits the fork prologue for `expectTrap { ... }`, entering the child block and recording `[pidReg, lParent, lOk]` in `meta`.
    pub static fun beginExpectTrap(
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, meta: inout Span<u32>
    ) {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        let pid: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF9B, ar, at, argc: 0, returnType: LlvmTy.i32)
        let isChild: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, pid, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, 0))
        let lChild: u32 = LlvmBuilder.nextLabel(&bst)
        let lParent: u32 = LlvmBuilder.nextLabel(&bst)
        let lOk: u32 = LlvmBuilder.nextLabel(&bst)
        meta[0] = pid.reg
        meta[1] = lParent
        meta[2] = lOk
        LlvmBuilder.conditionBranch(&ir, &bst, isChild, thenL: lChild, elseL: lParent)
        LlvmBuilder.label(&ir, &bst, lChild)
    }

    /// Emits the child `_exit(0)` and parent `waitpid` trap check for `expectTrap { ... }`.
    pub static fun finishExpectTrap(
        _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        if bst[3] == 0 {
            let _ex: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF9C, ar, at, argc: 0, returnType: LlvmTy.voidType)
            LlvmBuilder.br(&ir, &bst, to: meta[2])
        }
        LlvmBuilder.label(&ir, &bst, meta[1])
        ar[0] = meta[0]
        at[0] = LlvmTy.i32.id
        let trapped: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF9D, ar, at, argc: 1, returnType: LlvmTy.i1)
        bst[76] = 1
        let lFail: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, trapped, thenL: meta[2], elseL: lFail)
        LlvmBuilder.label(&ir, &bst, lFail)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1), into: LlvmVal(reg: bst[75], ty: LlvmTy.pointerType), ty: LlvmTy.i1)
        LlvmBuilder.br(&ir, &bst, to: meta[2])
        LlvmBuilder.label(&ir, &bst, meta[2])
    }

    /// Binds an error-inspecting `defer { err in ... }` local variable when `isError` is true and slot `216+idx` is non-zero.
    pub static fun maybeBindDeferErr(
        _ src: Span<u8>, _ tokens: Span<u64>, isError: bool, idx: u32,
        lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        let errBindTok: u32 = (isError && bst.count >= 232) ? bst[216 +% (idx as usize)] : 0
        if errBindTok != 0 {
            let ev: LlvmVal = LlvmObjOps.loadError(&ir, &bst)
            LlvmObjOps.lvarBindSSAOwner(src, tokens, errBindTok, ev, ownerToken: bst[80], &lvars, &bst)
        }
    }

    /// Emits the terminator for a `try`-defer cleanup stub (branches to `catch` or returns error).
    pub static fun finishTryDeferStub(catchTag: u32, ir: inout Span<u64>, bst: inout Span<u32>) {
        if catchTag != 0 {
            LlvmBuilder.br(&ir, &bst, to: catchTag -% 1)
        } else if bst.count >= 211 && bst[210] != 0 {
            LlvmObjOps.emitRegThrowRet(&ir, &bst, LlvmObjOps.loadError(&ir, &bst))
        } else {
            LlvmBuilder.returnDefault(&ir, &bst, expected: LlvmTy.fromIdentifier(bst[24]))
        }
    }
    private static fun isDirectExitOrLoop(_ k: u32) -> bool {
        k == AstKind.breakStatement || k == AstKind.continueStatement
            || k == AstKind.returnStatement || k == AstKind.throwStatement
            || k == AstKind.forRange || k == AstKind.forIn || k == AstKind.forCondition
    }

    private static fun hasLoopExitInBlock(_ ast: Span<u32>, _ extra: Span<u32>, off: usize, cnt: usize, depth: usize) -> bool {
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            if LlvmStmtCf.hasLoopExitStmt(ast, extra, node: extra[off +% i], depth: depth +% 1) { return true }
        }
        false
    }

    private static fun hasLoopExitInSwitch(_ ast: Span<u32>, _ extra: Span<u32>, off: usize, cnt: usize, depth: usize) -> bool {
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            if LlvmStmtCf.hasLoopExitStmt(ast, extra, node: AstArena.nodeB(ast, extra[off +% i]), depth: depth +% 1) { return true }
        }
        false
    }

    private static fun hasLoopExitStmt(_ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: usize) -> bool {
        if node == 0 { return false }
        if depth >= 16 { return true }
        let k: u32 = AstArena.nodeKind(ast, node)
        if LlvmStmtCf.isDirectExitOrLoop(k) { return true }
        if k == AstKind.block { return LlvmStmtCf.hasLoopExitInBlock(ast, extra, off: AstArena.nodeA(ast, node) as usize, cnt: AstArena.nodeB(ast, node) as usize, depth: depth) }
        if k == AstKind.ifStatement {
            let pair = AstArena.nodeB(ast, node) as usize
            return pair +% 1 >= extra.count
                || LlvmStmtCf.hasLoopExitStmt(ast, extra, node: extra[pair], depth: depth +% 1)
                || LlvmStmtCf.hasLoopExitStmt(ast, extra, node: extra[pair +% 1], depth: depth +% 1)
        }
        if k == AstKind.switchStatement { return LlvmStmtCf.hasLoopExitInSwitch(ast, extra, off: AstArena.nodeB(ast, node) as usize, cnt: AstArena.nodeAux(ast, node) as usize, depth: depth) }
        if k == AstKind.doCatchStatement {
            return LlvmStmtCf.hasLoopExitStmt(ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
                || LlvmStmtCf.hasLoopExitStmt(ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1)
        }
        k == AstKind.deferStatement && LlvmStmtCf.hasLoopExitStmt(ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1)
    }

    private static fun hasUnrollBefore(_ src: Span<u8>, _ tokens: Span<u64>, ivTok: usize) -> bool {
        let loScan: usize = ivTok > 12 ? (ivTok -% 12) : 0
        var p: usize = ivTok
        while p > loScan limit 12 {
            p -%= 1
            let tk: u8 = tokenKind(tokens[p])
            if tk == 33 || tk == 34 || tk == 40 { return false }
            if tk == 32 && AstArena.tokenMatches(src, tokens[p], b"@unroll") { return true }
        }
        false
    }

    /// Checks whether a `for i in lo..hi` node has `@unroll` immediately before `for`, constant integer bounds
    /// (`tripCount <= 32`), and no `break`/`continue`/`return`/`throw` in its body. Writes `[lo, hiExcl]` into `outBounds`.
    pub static fun checkUnrollForRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, outBounds: inout Span<u64>
    ) -> bool {
        let ivTok = AstArena.nodeToken(ast, node) as usize
        if ivTok < 2 || ivTok >= tokens.count || !LlvmStmtCf.hasUnrollBefore(src, tokens, ivTok: ivTok) {
            return false
        }
        let pair = AstArena.nodeA(ast, node) as usize
        let loN: u32 = pair < extra.count ? extra[pair] : 0
        let hiN: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        if AstArena.nodeKind(ast, loN) != AstKind.intLiteral || AstArena.nodeKind(ast, hiN) != AstKind.intLiteral {
            return false
        }
        let loV: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, loN))
        let isIncl: bool = (AstArena.nodeAux(ast, node) & 1) != 0
        let hiV: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, hiN)) +% (isIncl ? 1 : 0)
        if hiV < loV || (hiV -% loV) > 32 || LlvmStmtCf.hasLoopExitStmt(ast, extra, node: AstArena.nodeB(ast, node), depth: 0) {
            return false
        }
        outBounds[0] = loV
        outBounds[1] = hiV
        true
    }
}

test "LlvmStmtCf beginDoCatch and endDoCatchTry save and restore catch/defer slots cleanly" {
    var ir = Span<u64>(stack: 16)
    var bst = Span<u32>(stack: 184)
    var saved = Span<u32>(stack: 4)
    bst[30] = 7
    bst[32] = 3
    bst[57] = 1
    bst[181] = 1
    bst[182] = 99
    LlvmStmtCf.beginDoCatch(lCatch: 4, &bst, &saved)
    expect(bst[30] == 5 && bst[57] == 3 && bst[181] == 0 && saved[0] == 7 && saved[1] == 1)
    LlvmStmtCf.endDoCatchTry(saved, lDone: 8, &ir, &bst)
    expect(bst[30] == 7 && bst[57] == 1)
}
