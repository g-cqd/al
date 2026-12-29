/// Statement walker of the `al` ownership checker (Family 1 Slice P2c): bindings, assignments, branches, loops.
proven mod compiler.verify.ownership_stmts

use compiler.abi.wire
use compiler.ast.arena
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.checker_soundness
use compiler.verify.ergo_soundness
use compiler.verify.ownership
use compiler.verify.ownership_env
use compiler.verify.ownership_linear
use compiler.verify.ownership_stack

/// Binds parameters and walks statements for `OwnershipCheck`.
pub struct OwnershipStmts {
    /// Binds parameters (`inout`, `mutating self`, and `consuming` owned parameters are mutable).
    pub static fun bindParams(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, functionNode: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>) {
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 >= extra.count { return }
        let pOff = extra[mOff] as usize
        for i in 0..(extra[mOff +% 1] as usize) {
            if pOff +% i >= extra.count { return }
            let pn: u32 = extra[pOff +% i]
            let aux: u32 = AstArena.nodeAux(ast, pn)
            let mode: u32 = aux & 3
            let isMut: bool = mode == Wire.paramModeInout || mode == Wire.paramModeMutatingSelf || (aux & Wire.paramOwnedFlag) != 0
            let owner: u32 = mode >= 2 ? state[3] : OwnershipEnv.ownerToken(ast, typeNode: AstArena.nodeA(ast, pn), initNode: 0)
            let f: u32 = (isMut ? OwnershipEnv.mutableFlag : 0) | OwnershipEnv.spanFlagFor(src, tokens, typeToken: owner) | OwnershipStmts.linearParamFlags(src, tokens, syms, aux: aux, owner: owner, state)
            OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, pn), flags: f, owner: owner, &names, &flags, &owners, &state)
        }
    }
    private static fun linearParamFlags(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, aux: u32, owner: u32, _ state: Span<u32>) -> u32 {
        if (aux & 3) >= 2 { return 0 }
        let lin: u32 = OwnershipLinear.linearFlagFor(src, tokens, syms, owner: owner, state)
        if lin == 0 { return 0 }
        (aux & Wire.paramOwnedFlag) != 0 ? lin : (lin | OwnershipLinear.borrowedFlag())
    }
    private static fun moveTailValue(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ last: u32, _ names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>) {
        if AstArena.nodeKind(ast, last) != AstKind.expressionStatement || AstArena.nodeAux(ast, last) != 0 { return }
        OwnershipLinear.moveIfLinear(src, tokens, ast, node: AstArena.nodeA(ast, last), names, &flags, &state)
    }
    private static fun runActiveDefersOnExit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, isError: bool, fromDepth: usize, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        var i: usize = state.count > 5 ? (state[5] as usize) : 0
        while i > fromDepth limit 128 {
            i -%= 1
            if 6 +% i < state.count && (isError || (state[6 +% i] & 0x8000_0000) == 0) {
                let savedN: u32 = state[0]
                if isError && 22 +% i < state.count && state[22 +% i] != 0 { OwnershipEnv.push(src, tokens, tok: state[22 +% i], flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) }
                OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, state[6 +% i] & 0x7FFF_FFFF, &names, &flags, &owners, &state, depth: depth +% 1)
                state[0] = savedN
            }
        }
    }
    private static fun callHasThrowTry(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, expr: u32, depth: u32) -> bool {
        if OwnershipStmts.exprHasThrowTry(src, tokens, ast, extra, expr: AstArena.nodeA(ast, expr), depth: depth +% 1) { return true }
        let aOff = AstArena.nodeB(ast, expr) as usize
        for i in 0..(AstArena.nodeAux(ast, expr) as usize) {
            if aOff +% i >= extra.count { break }
            let aw: u32 = extra[aOff +% i]
            let ae: u32 = AstArena.nodeKind(ast, aw) == AstKind.callArgument ? AstArena.nodeA(ast, aw) : aw
            if OwnershipStmts.exprHasThrowTry(src, tokens, ast, extra, expr: ae, depth: depth +% 1) { return true }
        }
        false
    }
    private static fun exprHasThrowTry(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, expr: u32, depth: u32) -> bool {
        if expr == 0 || depth > 64 { return false }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.unary && AstArena.nodeAux(ast, expr) == 98 { return false }
        if k == AstKind.tryExpression {
            let tt = AstArena.nodeToken(ast, expr) as usize
            return (tt < tokens.count && AstArena.tokenMatches(src, tokens[tt], b"try")) || OwnershipStmts.exprHasThrowTry(src, tokens, ast, extra, expr: AstArena.nodeA(ast, expr), depth: depth +% 1)
        }
        if k == AstKind.call { return OwnershipStmts.callHasThrowTry(src, tokens, ast, extra, expr: expr, depth: depth) }
        OwnershipStmts.exprHasThrowTry(src, tokens, ast, extra, expr: AstArena.nodeA(ast, expr), depth: depth +% 1) || OwnershipStmts.exprHasThrowTry(src, tokens, ast, extra, expr: AstArena.nodeB(ast, expr), depth: depth +% 1)
    }
    private static fun checkTryUnwind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, expr: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        if !OwnershipStmts.exprHasThrowTry(src, tokens, ast, extra, expr: expr, depth: 0) { return }
        let doFloor: usize = state.count > 40 ? (state[40] as usize) : 0
        let saved = state[0] as usize
        var anyLin = false
        for i in doFloor..saved { if i < flags.count && OwnershipLinear.isOwnedLive(flags[i]) { anyLin = true } }
        if !anyLin { return }
        var snap = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: saved, &snap)
        let savedDef: u32 = state.count > 5 ? state[5] : 0
        let savedErr: u32 = state[1]
        OwnershipStmts.runActiveDefersOnExit(src, tokens, ast, extra, syms, isError: true, fromDepth: state.count > 41 ? (state[41] as usize) : 0, &names, &flags, &owners, &state, depth: depth +% 1)
        state[1] = savedErr
        OwnershipLinear.reportLeaks(src, tokens, from: doFloor, to: saved, flags, &state)
        OwnershipEnv.restore(&flags, count: saved, snap)
        state[0] = saved as u32
        if state.count > 5 { state[5] = savedDef }
    }
    private static fun pushDefer(_ ast: Span<u32>, stmtNode: u32, state: inout Span<u32>) {
        let dCnt = state.count > 5 ? (state[5] as usize) : 99
        if 6 +% dCnt >= state.count { return }
        state[6 +% dCnt] = (AstArena.nodeA(ast, stmtNode) & 0x7FFF_FFFF) | (AstArena.nodeAux(ast, stmtNode) != 0 ? 0x8000_0000 : 0)
        state[22 +% dCnt < state.count ? (22 +% dCnt) : 21] = AstArena.nodeB(ast, stmtNode)
        state[5] = (dCnt +% 1) as u32
    }
    private static fun runDeferredRange(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, fromDepth: usize, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        if state.count <= 5 { return }
        var cur = state[5] as usize
        while cur > fromDepth limit 128 {
            cur -%= 1
            state[5] = cur as u32
            if 6 +% cur < state.count && (state[6 +% cur] & 0x8000_0000) == 0 { OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, state[6 +% cur], &names, &flags, &owners, &state, depth: depth +% 1) }
        }
    }
    private static fun finalizeBlockScope(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, blk: u32, saved: u32, names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        let off = AstArena.nodeA(ast, blk) as usize
        let count = AstArena.nodeB(ast, blk) as usize
        if depth == 0 && count > 0 && off +% count <= extra.count {
            let tailStmt: u32 = extra[off +% count -% 1]
            if AstArena.nodeKind(ast, tailStmt) == AstKind.expressionStatement && AstArena.nodeAux(ast, tailStmt) == 0 {
                OwnershipLinear.rejectStackEscape(src, tokens, ast, extra, expr: AstArena.nodeA(ast, tailStmt), names, flags, &state)
                ErgoSoundness.rejectEscapingCapture(src, tokens, ast, extra, expr: AstArena.nodeA(ast, tailStmt), names, flags, &state)
            }
            OwnershipStmts.moveTailValue(src, tokens, ast, tailStmt, names, &flags, &state)
        }
        if !OwnershipStmts.blockExits(ast, extra, blk) { OwnershipLinear.reportLeaks(src, tokens, from: saved as usize, to: state[0] as usize, flags, &state) }
        state[0] = saved
    }
    /// Walks a block in its own scope, running `defer` bodies in LIFO order at block exit (and on early return/throw).
    pub static fun walkBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ blk: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        if blk == 0 || depth > 128 { return }
        if AstArena.nodeKind(ast, blk) != AstKind.block { OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, blk, &names, &flags, &owners, &state, depth: depth, isTail: false)
            return }
        let saved: u32 = state[0]
        let savedDefers: usize = state.count > 5 ? (state[5] as usize) : 0
        let off = AstArena.nodeA(ast, blk) as usize
        let count = AstArena.nodeB(ast, blk) as usize
        for i in 0..count {
            if off +% i >= extra.count { break }
            let stmtNode: u32 = extra[off +% i]
            if AstArena.nodeKind(ast, stmtNode) == AstKind.deferStatement {
                OwnershipLinear.rejectDeferReturn(src, tokens, ast, extra, blk: AstArena.nodeA(ast, stmtNode), depth: 0, &state)
                OwnershipStmts.pushDefer(ast, stmtNode: stmtNode, &state)
                continue
            }
            OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, stmtNode, &names, &flags, &owners, &state, depth: depth, isTail: depth == 0 && i +% 1 == count)
        }
        if !OwnershipStmts.blockExits(ast, extra, blk) { OwnershipStmts.runDeferredRange(src, tokens, ast, extra, syms, fromDepth: savedDefers, &names, &flags, &owners, &state, depth: depth) }
        else if state.count > 5 { state[5] = savedDefers as u32 }
        OwnershipStmts.finalizeBlockScope(src, tokens, ast, extra, blk: blk, saved: saved, names, &flags, &state, depth: depth)
    }
    private static fun initLinearOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, initNode: u32, _ names: Span<u64>, _ flags: Span<u32>, _ owners: Span<u32>, _ state: Span<u32>, owner: u32, outLin: inout Span<u32>) -> u32 {
        outLin[0] = 0
        if owner != 0xFFFF_FFFF || initNode == 0 || AstArena.nodeKind(ast, initNode) != AstKind.ident { return owner }
        let idx: u32 = OwnershipEnv.find(src, tokens, tok: AstArena.nodeToken(ast, initNode), names, state)
        if idx == OwnershipEnv.notFound || (idx as usize) >= flags.count || (idx as usize) >= owners.count { return owner }
        let sf: u32 = flags[idx as usize]
        if (sf & OwnershipLinear.linearFlag()) != 0 { outLin[0] = OwnershipLinear.linearFlag() | (sf & OwnershipLinear.autoReleaseFlag())
            return owners[idx as usize] }
        owner
    }
    private static fun walkBinding(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        let initNode: u32 = AstArena.nodeB(ast, s)
        let tyN: u32 = AstArena.nodeA(ast, s)
        var propLin = Span<u32>(stack: 1)
        let rawOwner: u32 = OwnershipEnv.ownerToken(ast, typeNode: tyN, initNode: initNode)
        let owner: u32 = OwnershipStmts.initLinearOwner(src, tokens, ast, initNode: initNode, names, flags, owners, state, owner: rawOwner, &propLin)
        if AstArena.nodeAux(ast, s) != 0 { OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, initNode, &names, &flags, &owners, &state, depth: depth +% 1, isTail: true) }
        else { OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, initNode, names, &flags, owners, &state, depth: 0)
            ErgoSoundness.rejectMutatingCaptureExpr(src, tokens, ast, extra, expr: initNode, names, flags, &state, depth: 0)
            OwnershipLinear.moveIfLinear(src, tokens, ast, node: initNode, names, &flags, &state)
            OwnershipStmts.checkTryUnwind(src, tokens, ast, extra, syms, expr: initNode, &names, &flags, &owners, &state, depth: depth) }
        let bTok: u32 = AstArena.nodeToken(ast, s)
        OwnershipLinear.rejectShadowing(src, tokens, tok: bTok, names, flags, &state)
        let isVar: bool = AstArena.nodeKind(ast, s) == AstKind.variableStatement
        let spanF: u32 = OwnershipEnv.spanFlagFor(src, tokens, typeToken: owner)
        if isVar && spanF != 0 { OwnershipStack.rejectImmutableSpanAlias(src, tokens, ast, extra, bindTok: bTok, initNode: initNode, names, flags, &state) }
        let linF: u32 = propLin[0] != 0 ? propLin[0] : OwnershipLinear.linearFlagFor(src, tokens, syms, owner: owner, state)
        ErgoSoundness.rejectLinearInTryOpt(src, tokens, ast, extra, syms, expr: initNode, linF: linF, &state, depth: 0)
        if (linF & OwnershipLinear.linearFlag()) != 0 && (linF & OwnershipLinear.autoReleaseFlag()) == 0 && (bTok as usize) < tokens.count && AstArena.tokenMatches(src, tokens[bTok as usize], b"_") { OwnershipEnv.failAt(src, tokens, tok: bTok, code: OwnershipEnv.codeLinearLeak, &state)
            return }
        OwnershipEnv.push(src, tokens, tok: bTok, flags: (isVar ? OwnershipEnv.mutableFlag : 0) | (OwnershipStack.isStackBackedExpr(src, tokens, ast, extra, expr: initNode, names, flags, state) ? OwnershipEnv.stackLocalFlag : 0) | ErgoSoundness.capturingClosureFlag(src, tokens, ast, initNode: initNode, names, flags, nCnt: state[0] as usize) | spanF | linF, owner: owner, &names, &flags, &owners, &state)
    }
    private static fun walkDecomp(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, &flags, owners, &state, depth: 0)
        let aux: u32 = AstArena.nodeAux(ast, s)
        let off = AstArena.nodeB(ast, s) as usize
        for i in 0..(((aux & 0xFF) +% ((aux >> 8) & 1)) as usize) {
            if off +% i < extra.count { OwnershipEnv.push(src, tokens, tok: extra[off +% i], flags: ((aux >> 9) & 1) != 0 ? OwnershipEnv.mutableFlag : 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) }
        }
    }
    private static fun blockExits(_ ast: Span<u32>, _ extra: Span<u32>, _ blk: u32) -> bool {
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block { return false }
        let off = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) {
            if off +% i >= extra.count { return false }
            let st: u32 = extra[off +% i]
            let k: u32 = AstArena.nodeKind(ast, st)
            if k == AstKind.returnStatement || k == AstKind.throwStatement || k == AstKind.breakStatement || k == AstKind.continueStatement { return true }
            if k == AstKind.doCatchStatement && OwnershipStmts.blockExits(ast, extra, AstArena.nodeA(ast, st)) && OwnershipStmts.blockExits(ast, extra, AstArena.nodeB(ast, st)) { return true }
        }
        false
    }
    private static fun walkBranch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ blk: u32, _ base: Span<u32>, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) -> bool {
        let baseLen = (state[0] as usize) <= base.count ? (state[0] as usize) : base.count
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, blk, &names, &flags, &owners, &state, depth: depth +% 1)
        let exits: bool = OwnershipStmts.blockExits(ast, extra, blk)
        if exits { OwnershipEnv.restore(&flags, count: baseLen, base) }
        exits
    }
    private static fun walkIf(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        let condExpr: u32 = AstArena.nodeA(ast, s)
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, condExpr, names, &flags, owners, &state, depth: 0)
        ErgoSoundness.rejectLinearInTryOpt(src, tokens, ast, extra, syms, expr: condExpr, linF: 0, &state, depth: 0)
        OwnershipStmts.checkTryUnwind(src, tokens, ast, extra, syms, expr: condExpr, &names, &flags, &owners, &state, depth: depth)
        let pair = AstArena.nodeB(ast, s) as usize
        if pair +% 1 >= extra.count { return }
        let n = state[0] as usize
        let ifAux: u32 = AstArena.nodeAux(ast, s)
        if ifAux == 2 {
            var gBase = Span<u32>(stack: 256)
            OwnershipEnv.snapshot(flags, count: n, &gBase)
            let _eExits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, extra[pair +% 1], gBase, &names, &flags, &owners, &state, depth: depth)
            OwnershipEnv.restore(&flags, count: n, gBase)
            OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, s), flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state)
            return
        }
        var base = Span<u32>(stack: 256)
        var thenFlags = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, &base)
        let savedCnt: u32 = state[0]
        if ifAux == 1 { OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, s), flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) }
        else { let icTok: u32 = ErgoSoundness.ifCaseBindTok(src, tokens, ast, ifStmt: s, thenBlk: extra[pair])
            if icTok != 0xFFFF_FFFF { OwnershipEnv.push(src, tokens, tok: icTok, flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) } }
        OwnershipEnv.restore(&flags, count: n, base)
        let thenExits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, extra[pair], base, &names, &flags, &owners, &state, depth: depth)
        state[0] = savedCnt
        OwnershipEnv.snapshot(flags, count: n, &thenFlags)
        OwnershipEnv.restore(&flags, count: n, base)
        let elseExits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, extra[pair +% 1], base, &names, &flags, &owners, &state, depth: depth)
        if !thenExits && !elseExits { OwnershipLinear.reportBranchMismatch(src, tokens, count: n, thenFlags, flags, &state) }
        if elseExits { OwnershipEnv.restore(&flags, count: n, thenFlags) }
        OwnershipEnv.mergeConsumed(&flags, count: n, thenFlags)
    }
    private static fun pushArmPatternBindings(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, arm: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>) {
        let pOff = AstArena.nodeA(ast, arm) as usize
        for j in 0..((AstArena.nodeAux(ast, arm) & 0xFF) as usize) {
            if pOff +% j >= extra.count { break }
            let pat: u32 = extra[pOff +% j]
            if AstArena.nodeKind(ast, pat) != AstKind.call { continue }
            let aOff = AstArena.nodeB(ast, pat) as usize
            let patLin: u32 = ErgoSoundness.casePatLinearFlag(src, tokens, ast, syms, symCount: state[2], patCall: pat)
            for k in 0..(AstArena.nodeAux(ast, pat) as usize) {
                if aOff +% k >= extra.count { break }
                var arg: u32 = extra[aOff +% k]
                if AstArena.nodeKind(ast, arg) == AstKind.callArgument { arg = AstArena.nodeA(ast, arg) }
                if AstArena.nodeKind(ast, arg) == AstKind.ident || AstArena.nodeKind(ast, arg) == AstKind.letStatement { OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, arg), flags: patLin, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) }
            }
        }
    }
    private static fun walkSwitch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        let subjExpr: u32 = AstArena.nodeA(ast, s)
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, subjExpr, names, &flags, owners, &state, depth: 0)
        OwnershipStmts.checkTryUnwind(src, tokens, ast, extra, syms, expr: subjExpr, &names, &flags, &owners, &state, depth: depth)
        let n = state[0] as usize
        var base = Span<u32>(stack: 256)
        var merged = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, &base)
        OwnershipEnv.snapshot(flags, count: n, &merged)
        var first = Span<u32>(stack: 256)
        var seen = false
        let off = AstArena.nodeB(ast, s) as usize
        for i in 0..(AstArena.nodeAux(ast, s) as usize) {
            if off +% i >= extra.count { break }
            let arm: u32 = extra[off +% i]
            let savedN: u32 = state[0]
            OwnershipEnv.restore(&flags, count: n, base)
            OwnershipStmts.pushArmPatternBindings(src, tokens, ast, extra, syms, arm: arm, &names, &flags, &owners, &state)
            let exits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, AstArena.nodeB(ast, arm), base, &names, &flags, &owners, &state, depth: depth)
            if !exits { OwnershipLinear.reportLeaks(src, tokens, from: savedN as usize, to: state[0] as usize, flags, &state) }
            state[0] = savedN
            if exits { continue }
            if seen { OwnershipLinear.reportBranchMismatch(src, tokens, count: n, first, flags, &state) }
            else { OwnershipEnv.snapshot(flags, count: n, &first) }
            seen = true
            OwnershipEnv.mergeConsumed(&merged, count: n, flags)
        }
        OwnershipEnv.restore(&flags, count: n, merged)
    }
    private static fun walkLoop(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, loopNode: u32, ivar: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        let body: u32 = AstArena.nodeB(ast, loopNode)
        let n = state[0] as usize
        let prevLoopFloor: u32 = state[4]
        state[4] = n as u32
        ErgoSoundness.pushLoopScope(src, tokens, ast, loopNode: loopNode, bindFloor: n as u32, &state)
        var before = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, &before)
        if ivar != 0xFFFF_FFFF { OwnershipEnv.push(src, tokens, tok: ivar, flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) }
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, body, &names, &flags, &owners, &state, depth: depth +% 1)
        ErgoSoundness.popLoopScope(&state)
        state[4] = prevLoopFloor
        state[0] = n as u32
        if OwnershipEnv.consumedSince(flags, count: n, before) { OwnershipEnv.failAt(src, tokens, tok: ivar != 0xFFFF_FFFF ? ivar : AstArena.nodeToken(ast, body), code: OwnershipEnv.codeLoopConsume, &state) }
    }
    private static fun walkRangeLoop(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.forRange {
            let off = AstArena.nodeA(ast, s) as usize
            for i in 0..2 { if off +% i < extra.count { OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, extra[off +% i], names, &flags, owners, &state, depth: 0) } }
        } else { OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, &flags, owners, &state, depth: 0) }
        OwnershipStmts.walkLoop(src, tokens, ast, extra, syms, loopNode: s, ivar: k == AstKind.forCondition ? 0xFFFF_FFFF : AstArena.nodeToken(ast, s), &names, &flags, &owners, &state, depth: depth)
    }
    private static fun walkDoCatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        let saved: u32 = state[0]
        let prevDoFloor: u32 = state.count > 40 ? state[40] : 0
        let prevDefFloor: u32 = state.count > 41 ? state[41] : 0
        var beforeDo = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: saved as usize, &beforeDo)
        if state.count > 41 { state[40] = saved
            state[41] = state[5] }
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), &names, &flags, &owners, &state, depth: depth +% 1)
        if state.count > 41 { state[40] = prevDoFloor
            state[41] = prevDefFloor }
        var afterDo = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: saved as usize, &afterDo)
        OwnershipEnv.restore(&flags, count: saved as usize, beforeDo)
        let errorTokenPlusOne: u32 = AstArena.nodeToken(ast, s)
        if errorTokenPlusOne != 0 { OwnershipEnv.push(src, tokens, tok: errorTokenPlusOne -% 1, flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) }
        else { let cpTok: u32 = ErgoSoundness.catchPatternBindTok(src, tokens, ast, catchBlk: AstArena.nodeB(ast, s))
            if cpTok != 0xFFFF_FFFF { OwnershipEnv.push(src, tokens, tok: cpTok, flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) } }
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, AstArena.nodeB(ast, s), &names, &flags, &owners, &state, depth: depth +% 1)
        state[0] = saved
        if OwnershipStmts.blockExits(ast, extra, AstArena.nodeB(ast, s)) { OwnershipEnv.restore(&flags, count: saved as usize, afterDo) }
    }
    /// Walks one statement.
    pub static fun walkStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32, isTail: bool) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.letStatement || k == AstKind.variableStatement { OwnershipStmts.walkBinding(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth) }
        else if k == AstKind.assignStatement {
            let rhsExpr: u32 = AstArena.nodeB(ast, s)
            let lhsExpr: u32 = AstArena.nodeA(ast, s)
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, rhsExpr, names, &flags, owners, &state, depth: 0)
            OwnershipStmts.checkTryUnwind(src, tokens, ast, extra, syms, expr: rhsExpr, &names, &flags, &owners, &state, depth: depth)
            OwnershipCheck.writePlace(src, tokens, ast, extra, syms, lhs: lhsExpr, reinit: AstArena.nodeAux(ast, s) == 47, names, &flags, owners, &state)
            if AstArena.nodeAux(ast, s) == 47 { OwnershipStack.propagateAssignStackFlag(src, tokens, ast, extra, lhsExpr: lhsExpr, rhsExpr: rhsExpr, names, &flags, &state) }
        } else if k == AstKind.ifStatement { OwnershipStmts.walkIf(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth) }
        else if k == AstKind.switchStatement { OwnershipStmts.walkSwitch(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth) }
        else if k == AstKind.forRange || k == AstKind.forIn || k == AstKind.forCondition { OwnershipStmts.walkRangeLoop(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth) }
        else { OwnershipStmts.walkOtherStmt(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth, isTail: isTail) }
    }
    private static fun checkYieldAliases(_ src: Span<u8>, _ tokens: Span<u64>, _ flags: Span<u32>, b: usize, rTok: u32, state: inout Span<u32>) {
        let om: u64 = OwnershipEnv.getOrigin(flags, idx: b)
        if (om & 1) == 0 { OwnershipEnv.failAt(src, tokens, tok: rTok, code: OwnershipEnv.codeExclusive, &state)
            return }
        for j in 1..(state[0] as usize) {
            if j != b && (flags[j] & (OwnershipEnv.spanFlag | OwnershipEnv.aliasFlag)) != 0 && (OwnershipEnv.getOrigin(flags, idx: j) & om) != 0 { OwnershipEnv.failAt(src, tokens, tok: rTok, code: OwnershipEnv.codeExclusive, &state)
                return }
        }
    }
    /// Enforces addressor `yield` / `yield &` rules: forbidden in loops, secret IFC preservation, mutable place rooted in writable `self`, and zero overlapping `originMask` aliases.
    private static fun checkYieldStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ s: u32, _ names: Span<u64>, _ flags: Span<u32>, state: inout Span<u32>) {
        if CheckerSoundness.isSecretYieldStrip(src, tokens, ast, yieldStmt: s, ownerTok: state[3]) { OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, s), code: OwnershipEnv.codeImmutable, &state)
            return }
        if state[4] > 0 { OwnershipEnv.failAt(src, tokens, tok: AstArena.nodeToken(ast, s), code: OwnershipEnv.codeExclusive, &state)
            return }
        if AstArena.nodeAux(ast, s) != 3 { return }
        let root: u32 = OwnershipEnv.placeRoot(ast, AstArena.nodeA(ast, s))
        let rTok: u32 = root != 0 ? AstArena.nodeToken(ast, root) : AstArena.nodeToken(ast, s)
        let b: u32 = root != 0 ? OwnershipEnv.find(src, tokens, tok: rTok, names, state) : OwnershipEnv.notFound
        if b == OwnershipEnv.notFound || !OwnershipEnv.isWritable(flags[b as usize]) { OwnershipEnv.failAt(src, tokens, tok: rTok, code: OwnershipEnv.codeImmutable, &state)
            return }
        OwnershipStmts.checkYieldAliases(src, tokens, flags, b: b as usize, rTok: rTok, &state)
    }
    private static fun walkReturnOrThrow(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        let isRet: bool = AstArena.nodeKind(ast, s) == AstKind.returnStatement
        let exprN: u32 = AstArena.nodeA(ast, s)
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, exprN, names, &flags, owners, &state, depth: 0)
        OwnershipStmts.checkTryUnwind(src, tokens, ast, extra, syms, expr: exprN, &names, &flags, &owners, &state, depth: depth)
        if isRet {
            if AstArena.nodeAux(ast, s) >= 2 { OwnershipStmts.checkYieldStmt(src, tokens, ast, s, names, flags, &state) }
            OwnershipLinear.rejectStackEscape(src, tokens, ast, extra, expr: exprN, names, flags, &state)
            ErgoSoundness.rejectEscapingCapture(src, tokens, ast, extra, expr: exprN, names, flags, &state)
        }
        OwnershipLinear.moveIfLinear(src, tokens, ast, node: exprN, names, &flags, &state)
        OwnershipStmts.runActiveDefersOnExit(src, tokens, ast, extra, syms, isError: !isRet, fromDepth: 0, &names, &flags, &owners, &state, depth: depth)
        OwnershipLinear.reportLeaks(src, tokens, from: 0, to: state[0] as usize, flags, &state)
    }
    private static fun walkBreakOrContinue(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32) {
        var floors = Span<u32>(stack: 2)
        ErgoSoundness.resolveBreakFloors(src, tokens, ast, stmtNode: s, state, &floors)
        let saved = state[0] as usize
        let savedDef: u32 = state.count > 5 ? state[5] : 0
        var snap = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: saved, &snap)
        OwnershipStmts.runActiveDefersOnExit(src, tokens, ast, extra, syms, isError: false, fromDepth: floors[1] as usize, &names, &flags, &owners, &state, depth: depth +% 1)
        OwnershipLinear.reportLeaks(src, tokens, from: floors[0] as usize, to: saved, flags, &state)
        OwnershipEnv.restore(&flags, count: saved, snap)
        state[0] = saved as u32
        if state.count > 5 { state[5] = savedDef }
    }
    private static fun checkDiscardIdentLinear(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprNode: u32, _ names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>) {
        if AstArena.nodeKind(ast, exprNode) != AstKind.ident { return }
        let tok: u32 = AstArena.nodeToken(ast, exprNode)
        let idx: u32 = OwnershipEnv.find(src, tokens, tok: tok, names, state)
        if idx == OwnershipEnv.notFound || (idx as usize) >= flags.count || (flags[idx as usize] & OwnershipLinear.linearFlag()) == 0 { return }
        if (flags[idx as usize] & OwnershipLinear.autoReleaseFlag()) == 0 { OwnershipEnv.failAt(src, tokens, tok: tok, code: OwnershipEnv.codeLinearLeak, &state) }
        else { OwnershipLinear.consume(src, tokens, b: idx, tok: tok, &flags, &state) }
    }
    private static fun walkExprOrBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32, isTail: bool) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.deferStatement || k == AstKind.block {
            let isLbl: bool = k == AstKind.block && AstArena.nodeAux(ast, s) == 4
            if isLbl { ErgoSoundness.pushLabeledWrapper(src, tokens, lblTok: AstArena.nodeToken(ast, s), bindFloor: state[0], &state) }
            OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, k == AstKind.block ? s : AstArena.nodeA(ast, s), &names, &flags, &owners, &state, depth: depth +% 1)
            if isLbl { ErgoSoundness.popLoopScope(&state) }
            return
        }
        let exprNode: u32 = AstArena.nodeA(ast, s)
        let isDiscard: bool = k == AstKind.expressionStatement && AstArena.nodeAux(ast, s) != 0
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, exprNode, names, &flags, owners, &state, depth: 0)
        ErgoSoundness.rejectMutatingCaptureExpr(src, tokens, ast, extra, expr: exprNode, names, flags, &state, depth: 0)
        ErgoSoundness.rejectLinearInTryOpt(src, tokens, ast, extra, syms, expr: exprNode, linF: 0, &state, depth: 0)
        OwnershipStmts.checkTryUnwind(src, tokens, ast, extra, syms, expr: exprNode, &names, &flags, &owners, &state, depth: depth)
        if !isTail || isDiscard { OwnershipLinear.rejectDiscardedLinearExpr(src, tokens, ast, syms, exprNode: exprNode, &state) }
        if isDiscard { OwnershipStmts.checkDiscardIdentLinear(src, tokens, ast, exprNode: exprNode, names, &flags, &state) }
    }
    private static fun walkOtherStmt(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32, names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32, isTail: bool) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.returnStatement || k == AstKind.throwStatement { OwnershipStmts.walkReturnOrThrow(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth) }
        else if k == AstKind.breakStatement || k == AstKind.continueStatement { OwnershipStmts.walkBreakOrContinue(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth) }
        else if k == AstKind.decompStatement { OwnershipStmts.walkDecomp(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state) }
        else if k == AstKind.doCatchStatement { OwnershipStmts.walkDoCatch(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth) }
        else { OwnershipStmts.walkExprOrBlock(src, tokens, ast, extra, syms, s, &names, &flags, &owners, &state, depth: depth, isTail: isTail) }
    }
    private static fun findUnboundInCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, expr: u32, _ names: Span<u64>, _ state: Span<u32>, depth: u32) -> u32 {
        let ct: u32 = OwnershipStmts.findUnboundInExpr(src, tokens, ast, extra, syms, expr: AstArena.nodeA(ast, expr), names, state, depth: depth +% 1)
        if ct != 0xFFFF_FFFF { return ct }
        let aOff = AstArena.nodeB(ast, expr) as usize
        for i in 0..(AstArena.nodeAux(ast, expr) as usize) {
            if aOff +% i >= extra.count { break }
            let aw: u32 = extra[aOff +% i]
            let r: u32 = OwnershipStmts.findUnboundInExpr(src, tokens, ast, extra, syms, expr: AstArena.nodeKind(ast, aw) == AstKind.callArgument ? AstArena.nodeA(ast, aw) : aw, names, state, depth: depth +% 1)
            if r != 0xFFFF_FFFF { return r }
        }
        0xFFFF_FFFF
    }
    private static fun findUnboundInExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, expr: u32, _ names: Span<u64>, _ state: Span<u32>, depth: u32) -> u32 {
        if expr == 0 || depth > 64 { return 0xFFFF_FFFF }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.ident {
            let tok: u32 = AstArena.nodeToken(ast, expr)
            let b0: u8 = (tok as usize) < tokens.count && tokenOffset(tokens[tok as usize]) < src.count ? src[tokenOffset(tokens[tok as usize])] : 0
            return (b0 >= 97 && b0 <= 122 && OwnershipEnv.find(src, tokens, tok: tok, names, state) == OwnershipEnv.notFound && SemaTable.lookup(syms, symbolCount: state[2], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: tok)) == 0xFFFF_FFFF) ? tok : 0xFFFF_FFFF
        }
        if k == AstKind.call { return OwnershipStmts.findUnboundInCall(src, tokens, ast, extra, syms, expr: expr, names, state, depth: depth) }
        let ra: u32 = OwnershipStmts.findUnboundInExpr(src, tokens, ast, extra, syms, expr: AstArena.nodeA(ast, expr), names, state, depth: depth +% 1)
        ra != 0xFFFF_FFFF ? ra : OwnershipStmts.findUnboundInExpr(src, tokens, ast, extra, syms, expr: AstArena.nodeB(ast, expr), names, state, depth: depth +% 1)
    }
    private static fun findUnboundInBlock(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, blk: u32, _ names: Span<u64>, _ state: Span<u32>) -> u32 {
        if blk == 0 { return 0xFFFF_FFFF }
        if AstArena.nodeKind(ast, blk) != AstKind.block { return OwnershipStmts.findUnboundInExpr(src, tokens, ast, extra, syms, expr: AstArena.nodeA(ast, blk), names, state, depth: 0) }
        let off = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) {
            if off +% i >= extra.count { break }
            let st: u32 = extra[off +% i]
            let sk: u32 = AstArena.nodeKind(ast, st)
            let hit: u32 = OwnershipStmts.findUnboundInExpr(src, tokens, ast, extra, syms, expr: (sk == AstKind.letStatement || sk == AstKind.variableStatement || sk == AstKind.assignStatement) ? AstArena.nodeB(ast, st) : AstArena.nodeA(ast, st), names, state, depth: 0)
            if hit != 0xFFFF_FFFF { return hit }
        }
        0xFFFF_FFFF
    }
    private static fun checkCallableCore(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, node: u32, ownerToken: u32, isTest: bool, rep: inout Span<u32>) -> u32 {
        let body: u32 = AstArena.nodeB(ast, node)
        if body == 0 { return 0 }
        var names = Span<u64>(stack: 256)
        var flags = Span<u32>(stack: 256)
        var owners = Span<u32>(stack: 256)
        var state = Span<u32>(stack: 64)
        state[2] = symbolCount
        state[3] = ownerToken
        if isTest {
            let paramFor: u32 = AstArena.nodeA(ast, node)
            if paramFor != 0 { OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, paramFor), flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &state) }
        } else { OwnershipStmts.bindParams(src, tokens, ast, extra, syms, functionNode: node, &names, &flags, &owners, &state) }
        let savedN: u32 = state[0]
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, body, &names, &flags, &owners, &state, depth: 0)
        if !OwnershipStmts.blockExits(ast, extra, body) { OwnershipLinear.reportLeaks(src, tokens, from: 0, to: state[0] as usize, flags, &state) }
        if state[1] > 0 && rep.count >= 10 && rep[9] == 0 { state[0] = savedN
            let ubTok: u32 = OwnershipStmts.findUnboundInBlock(src, tokens, ast, extra, syms, blk: body, names, state)
            rep[8] = ubTok != 0xFFFF_FFFF ? ubTok : AstArena.nodeToken(ast, node)
            rep[9] = ubTok != 0xFFFF_FFFF ? 301 : 102 }
        state[1]
    }
    pub static fun checkFunctionWithRep(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, functionNode: u32, ownerToken: u32, rep: inout Span<u32>) -> u32 { OwnershipStmts.checkCallableCore(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: functionNode, ownerToken: ownerToken, isTest: false, &rep) }
    pub static fun checkCallable(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, node: u32, ownerToken: u32, isTest: bool) -> u32 {
        var dummy = Span<u32>(stack: 1)
        OwnershipStmts.checkCallableCore(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: node, ownerToken: ownerToken, isTest: isTest, &dummy)
    }
    pub static fun checkFunction(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, functionNode: u32, ownerToken: u32) -> u32 { OwnershipStmts.checkCallable(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: functionNode, ownerToken: ownerToken, isTest: false) }
    pub static fun checkTest(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symbolCount: u32, testNode: u32) -> u32 { OwnershipStmts.checkCallable(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: testNode, ownerToken: 0xFFFF_FFFF, isTest: true) }
}
