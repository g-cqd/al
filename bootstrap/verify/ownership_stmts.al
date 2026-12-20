// style:disable:file lint file_length -- ownership statement walker including LIFO defer, switch bindings & guard let
/// Statement walker of the pure-`al` ownership checker (Family 1 Slice P2c): bindings, assignments, branches, loops.
mod bootstrap.verify.ownership_stmts

use bootstrap.abi.wire
use bootstrap.ast.arena
use bootstrap.parser.cursor
use bootstrap.verify.ownership
use bootstrap.verify.ownership_env
use bootstrap.verify.ownership_linear

/// Binds parameters and walks statements for `OwnershipCheck`.
pub struct OwnershipStmts {
    /// Binds the parameters of `functionNode`: `mut` / `inout`, `mutating` `self` and owned (`consuming`, aux bit
    /// `Wire.paramOwnedFlag`) parameters are mutable; by-value parameters and a borrowing `self` are not.
    pub static fun bindParams(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, functionNode: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>
    ) {
        let mOff: usize = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 >= extra.count {
            return
        }
        let pOff: usize = extra[mOff] as usize
        for i in 0..(extra[mOff +% 1] as usize) {
            if pOff +% i >= extra.count {
                return
            }
            let pn: u32 = extra[pOff +% i]
            let aux: u32 = AstArena.nodeAux(ast, pn)
            let mode: u32 = aux & 3
            let isMutable: bool = mode == Wire.paramModeInout() || mode == Wire.paramModeMutatingSelf() || (aux & Wire.paramOwnedFlag()) != 0
            let owner: u32 = mode >= 2 ? state[3] : OwnershipEnv.ownerToken(ast, typeNode: AstArena.nodeA(ast, pn), initNode: 0)
            let f: u32 = (isMutable ? OwnershipEnv.mutableFlag() : 0) | OwnershipEnv.spanFlagFor(src, tokens, typeToken: owner)
            OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, pn), flags: f | OwnershipStmts.linearParamFlags(src, tokens, syms, aux: aux, owner: owner, state), owner: owner, inout names, inout flags, inout owners, inout state)
        }
    }

    /// A linear parameter is owned when passed `consuming` / `move` (it must be consumed) and borrowed otherwise (it must
    /// not be). A receiver's linear obligations are Stage-0's field rules, not tracked here.
    private static fun linearParamFlags(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, aux: u32, owner: u32, _ state: Span<u32>) -> u32 {
        if (aux & 3) >= 2 {
            return 0
        }
        let lin: u32 = OwnershipLinear.linearFlagFor(src, tokens, syms, owner: owner, state)
        if lin == 0 {
            return 0
        }
        (aux & Wire.paramOwnedFlag()) != 0 ? lin : (lin | OwnershipLinear.borrowedFlag())
    }

    /// The function body's final expression is its return value: a linear binding named there is moved out.
    private static fun moveTailValue(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ last: u32, _ names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>) {
        if AstArena.nodeKind(ast, last) != AstKind.expressionStatement() {
            return
        }
        OwnershipLinear.moveIfLinear(src, tokens, ast, node: AstArena.nodeA(ast, last), names, inout flags, inout state)
    }

    private static fun runActiveDefersOnExit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        let dCnt: usize = state.count > 5 ? (state[5] as usize) : 0
        var i: usize = dCnt
        for i > 0 limit 16 {
            i = i -% 1
            if 6 +% i < state.count {
                OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, state[6 +% i], inout names, inout flags, inout owners, inout state, depth: depth +% 1)
            }
        }
    }

    private static fun pushDefer(_ ast: Span<u32>, stmtNode: u32, state: inout Span<u32>) {
        if state.count <= 5 {
            return
        }
        let dCnt: usize = state[5] as usize
        if 6 +% dCnt < state.count {
            state[6 +% dCnt] = AstArena.nodeA(ast, stmtNode)
            state[5] = (dCnt +% 1) as u32
        }
    }

    private static fun runDeferredRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        fromDepth: usize,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        if state.count <= 5 {
            return
        }
        var cur: usize = state[5] as usize
        for cur > fromDepth limit 16 {
            cur = cur -% 1
            state[5] = cur as u32
            if 6 +% cur < state.count {
                OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, state[6 +% cur], inout names, inout flags, inout owners, inout state, depth: depth +% 1)
            }
        }
    }

    private static fun finalizeBlockScope(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, saved: u32, names: Span<u64>, flags: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let count: usize = AstArena.nodeB(ast, blk) as usize
        if depth == 0 && count > 0 && off +% count <= extra.count {
            OwnershipStmts.moveTailValue(src, tokens, ast, extra[off +% count -% 1], names, inout flags, inout state)
        }
        if !OwnershipStmts.blockExits(ast, extra, blk) {
            OwnershipLinear.reportLeaks(src, tokens, from: saved as usize, to: state[0] as usize, flags, inout state)
        }
        state[0] = saved
    }

    /// Walks a block in its own scope, running `defer` bodies in LIFO order at block exit (and on early return/throw).
    pub static fun walkBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ blk: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        if blk == 0 || depth > 32 {
            return
        }
        if AstArena.nodeKind(ast, blk) != AstKind.block() {
            OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, blk, inout names, inout flags, inout owners, inout state, depth: depth, isTail: false)
            return
        }
        let saved: u32 = state[0]
        let savedDefers: usize = state.count > 5 ? (state[5] as usize) : 0
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let count: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..count {
            if off +% i >= extra.count {
                break
            }
            let stmtNode: u32 = extra[off +% i]
            if AstArena.nodeKind(ast, stmtNode) == AstKind.deferStatement() {
                OwnershipStmts.pushDefer(ast, stmtNode: stmtNode, inout state)
                continue
            }
            OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, stmtNode, inout names, inout flags, inout owners, inout state, depth: depth, isTail: depth == 0 && i +% 1 == count)
        }
        if !OwnershipStmts.blockExits(ast, extra, blk) {
            OwnershipStmts.runDeferredRange(src, tokens, ast, extra, syms, fromDepth: savedDefers, inout names, inout flags, inout owners, inout state, depth: depth)
        } else if state.count > 5 {
            state[5] = savedDefers as u32
        }
        OwnershipStmts.finalizeBlockScope(src, tokens, ast, extra, blk: blk, saved: saved, names, inout flags, inout state, depth: depth)
    }

    private static fun walkBinding(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        let initNode: u32 = AstArena.nodeB(ast, s)
        if AstArena.nodeAux(ast, s) != 0 {
            OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, initNode, inout names, inout flags, inout owners, inout state, depth: depth +% 1, isTail: false)
        } else {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, initNode, names, inout flags, owners, inout state, depth: 0)
        }
        if AstArena.nodeAux(ast, s) == 0 {
            OwnershipLinear.moveIfLinear(src, tokens, ast, node: initNode, names, inout flags, inout state)
        }
        OwnershipLinear.rejectShadowing(src, tokens, tok: AstArena.nodeToken(ast, s), names, flags, inout state)
        let isVar: bool = AstArena.nodeKind(ast, s) == AstKind.variableStatement()
        let owner: u32 = OwnershipEnv.ownerToken(ast, typeNode: AstArena.nodeA(ast, s), initNode: initNode)
        let f: u32 = (isVar ? OwnershipEnv.mutableFlag() : 0) | OwnershipEnv.spanFlagFor(src, tokens, typeToken: owner) | OwnershipLinear.linearFlagFor(src, tokens, syms, owner: owner, state)
        OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, s), flags: f, owner: owner, inout names, inout flags, inout owners, inout state)
    }

    private static fun walkDecomp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>
    ) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, inout flags, owners, inout state, depth: 0)
        let aux: u32 = AstArena.nodeAux(ast, s)
        let count: usize = ((aux & 0xFF) +% ((aux >> 8) & 1)) as usize
        let isVar: bool = ((aux >> 9) & 1) != 0
        let off: usize = AstArena.nodeB(ast, s) as usize
        for i in 0..count {
            if off +% i < extra.count {
                OwnershipEnv.push(src, tokens, tok: extra[off +% i], flags: isVar ? OwnershipEnv.mutableFlag() : 0, owner: 0xFFFF_FFFF, inout names, inout flags, inout owners, inout state)
            }
        }
    }

    /// Returns `true` iff block (or statement) `blk` unconditionally leaves the enclosing scope.
    private static fun blockExits(_ ast: Span<u32>, _ extra: Span<u32>, _ blk: u32) -> bool {
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return false
        }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) {
            if off +% i >= extra.count {
                return false
            }
            let st: u32 = extra[off +% i]
            let k: u32 = AstArena.nodeKind(ast, st)
            if k == AstKind.returnStatement() || k == AstKind.throwStatement() || k == AstKind.breakStatement() || k == AstKind.continueStatement() {
                return true
            }
            if k == AstKind.doCatchStatement() && OwnershipStmts.blockExits(ast, extra, AstArena.nodeA(ast, st)) && OwnershipStmts.blockExits(ast, extra, AstArena.nodeB(ast, st)) {
                return true
            }
        }
        false
    }

    /// Walks branch `blk` from `base`: a branch that leaves the scope contributes nothing after it.
    private static fun walkBranch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ blk: u32, _ base: Span<u32>,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) -> bool {
        let n: usize = state[0] as usize
        OwnershipEnv.restore(inout flags, count: n, base)
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, blk, inout names, inout flags, inout owners, inout state, depth: depth +% 1)
        let exits: bool = OwnershipStmts.blockExits(ast, extra, blk)
        if exits {
            OwnershipEnv.restore(inout flags, count: n, base)
        }
        exits
    }

    /// Walks `if` / `else`: the branches see the same incoming state; a consume on either one holds after the `if`.
    private static fun walkIf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, inout flags, owners, inout state, depth: 0)
        let pair: usize = AstArena.nodeB(ast, s) as usize
        if pair +% 1 >= extra.count {
            return
        }
        let n: usize = state[0] as usize
        let ifAux: u32 = AstArena.nodeAux(ast, s)
        if ifAux == 2 {
            var gBase: Span<u32> = Span<u32>(stack: 256)
            OwnershipEnv.snapshot(flags, count: n, inout gBase)
            let _eExits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, extra[pair +% 1], gBase, inout names, inout flags, inout owners, inout state, depth: depth)
            OwnershipEnv.restore(inout flags, count: n, gBase)
            OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, s), flags: 0, owner: 0xFFFF_FFFF, inout names, inout flags, inout owners, inout state)
            return
        }
        var base: Span<u32> = Span<u32>(stack: 256)
        var thenFlags: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, inout base)
        let savedCnt: u32 = state[0]
        if ifAux == 1 {
            OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, s), flags: 0, owner: 0xFFFF_FFFF, inout names, inout flags, inout owners, inout state)
        }
        let thenExits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, extra[pair], base, inout names, inout flags, inout owners, inout state, depth: depth)
        state[0] = savedCnt
        OwnershipEnv.snapshot(flags, count: n, inout thenFlags)
        let elseExits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, extra[pair +% 1], base, inout names, inout flags, inout owners, inout state, depth: depth)
        if !thenExits && !elseExits {
            OwnershipLinear.reportBranchMismatch(src, tokens, count: n, thenFlags, flags, inout state)
        }
        if elseExits {
            OwnershipEnv.restore(inout flags, count: n, thenFlags)
        }
        OwnershipEnv.mergeConsumed(inout flags, count: n, thenFlags)
    }

    private static fun pushArmPatternBindings(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, arm: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>
    ) {
        let pOff: usize = AstArena.nodeA(ast, arm) as usize
        let pCnt: usize = AstArena.nodeAux(ast, arm) as usize
        for j in 0..pCnt {
            if pOff +% j >= extra.count {
                break
            }
            let pat: u32 = extra[pOff +% j]
            if AstArena.nodeKind(ast, pat) != AstKind.call() {
                continue
            }
            let aOff: usize = AstArena.nodeB(ast, pat) as usize
            let aCnt: usize = AstArena.nodeAux(ast, pat) as usize
            for k in 0..aCnt {
                if aOff +% k >= extra.count {
                    break
                }
                var arg: u32 = extra[aOff +% k]
                if AstArena.nodeKind(ast, arg) == AstKind.callArgument() {
                    arg = AstArena.nodeA(ast, arg)
                }
                if AstArena.nodeKind(ast, arg) == AstKind.ident() {
                    OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, arg), flags: 0, owner: 0xFFFF_FFFF, inout names, inout flags, inout owners, inout state)
                }
            }
        }
    }

    private static fun walkBranchAndMerge(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        arm: u32, _ base: Span<u32>,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) -> bool {
        let savedN: u32 = state[0]
        OwnershipStmts.pushArmPatternBindings(src, tokens, ast, extra, arm: arm, inout names, inout flags, inout owners, inout state)
        let exits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, AstArena.nodeB(ast, arm), base, inout names, inout flags, inout owners, inout state, depth: depth)
        state[0] = savedN
        exits
    }
    private static fun walkSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, inout flags, owners, inout state, depth: 0)
        let n: usize = state[0] as usize
        var base: Span<u32> = Span<u32>(stack: 256)
        var merged: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, inout base)
        OwnershipEnv.snapshot(flags, count: n, inout merged)
        var first: Span<u32> = Span<u32>(stack: 256)
        var seen: bool = false
        let off: usize = AstArena.nodeB(ast, s) as usize
        for i in 0..(AstArena.nodeAux(ast, s) as usize) {
            if off +% i >= extra.count {
                break
            }
            let arm: u32 = extra[off +% i]
            let savedN: u32 = state[0]
            OwnershipStmts.pushArmPatternBindings(src, tokens, ast, extra, arm: arm, inout names, inout flags, inout owners, inout state)
            let exits: bool = OwnershipStmts.walkBranch(src, tokens, ast, extra, syms, AstArena.nodeB(ast, arm), base, inout names, inout flags, inout owners, inout state, depth: depth)
            state[0] = savedN
            if exits {
                continue
            }
            if seen { OwnershipLinear.reportBranchMismatch(src, tokens, count: n, first, flags, inout state) } else {
                OwnershipEnv.snapshot(flags, count: n, inout first)
            }
            seen = true
            OwnershipEnv.mergeConsumed(inout merged, count: n, flags)
        }
        OwnershipEnv.restore(inout flags, count: n, merged)
    }

    /// Walks a loop body (optionally binding the loop variable `ivar`): consuming an outer binding inside it is an error.
    private static fun walkLoop(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, body: u32, ivar: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        let n: usize = state[0] as usize
        let prevLoopFloor: u32 = state[4]
        state[4] = n as u32
        var before: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, inout before)
        if ivar != 0xFFFF_FFFF {
            OwnershipEnv.push(src, tokens, tok: ivar, flags: 0, owner: 0xFFFF_FFFF, inout names, inout flags, inout owners, inout state)
        }
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, body, inout names, inout flags, inout owners, inout state, depth: depth +% 1)
        state[4] = prevLoopFloor
        state[0] = n as u32
        if OwnershipEnv.consumedSince(flags, count: n, before) {
            OwnershipEnv.failAt(src, tokens, tok: ivar != 0xFFFF_FFFF ? ivar : AstArena.nodeToken(ast, body), code: OwnershipEnv.codeLoopConsume(), inout state)
        }
    }

    private static fun walkRangeLoop(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.forRange() {
            let off: usize = AstArena.nodeA(ast, s) as usize
            for i in 0..2 {
                if off +% i < extra.count {
                    OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, extra[off +% i], names, inout flags, owners, inout state, depth: 0)
                }
            }
        } else {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, inout flags, owners, inout state, depth: 0)
        }
        let ivar: u32 = k == AstKind.forCondition() ? 0xFFFF_FFFF : AstArena.nodeToken(ast, s)
        OwnershipStmts.walkLoop(src, tokens, ast, extra, syms, body: AstArena.nodeB(ast, s), ivar: ivar, inout names, inout flags, inout owners, inout state, depth: depth)
    }

    private static fun walkDoCatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32
    ) {
        let saved: u32 = state[0]
        var beforeDo: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: saved as usize, inout beforeDo)
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), inout names, inout flags, inout owners, inout state, depth: depth +% 1)
        var afterDo: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: saved as usize, inout afterDo)
        // `catch` executes when `do` threw before reaching its trailing return/defers — restore pre-`do` outer state!
        OwnershipEnv.restore(inout flags, count: saved as usize, beforeDo)
        let errorTokenPlusOne: u32 = AstArena.nodeToken(ast, s)
        if errorTokenPlusOne != 0 {
            OwnershipEnv.push(src, tokens, tok: errorTokenPlusOne -% 1, flags: 0, owner: 0xFFFF_FFFF, inout names, inout flags, inout owners, inout state)
        }
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, AstArena.nodeB(ast, s), inout names, inout flags, inout owners, inout state, depth: depth +% 1)
        state[0] = saved
        if OwnershipStmts.blockExits(ast, extra, AstArena.nodeB(ast, s)) {
            OwnershipEnv.restore(inout flags, count: saved as usize, afterDo)
        }
    }

    /// Walks one statement.
    pub static fun walkStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32, isTail: bool
    ) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.letStatement() || k == AstKind.variableStatement() {
            OwnershipStmts.walkBinding(src, tokens, ast, extra, syms, s, inout names, inout flags, inout owners, inout state, depth: depth)
        } else if k == AstKind.assignStatement() {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeB(ast, s), names, inout flags, owners, inout state, depth: 0)
            OwnershipCheck.writePlace(src, tokens, ast, extra, syms, lhs: AstArena.nodeA(ast, s), reinit: AstArena.nodeAux(ast, s) == 47, names, inout flags, owners, inout state)
        } else if k == AstKind.ifStatement() {
            OwnershipStmts.walkIf(src, tokens, ast, extra, syms, s, inout names, inout flags, inout owners, inout state, depth: depth)
        } else if k == AstKind.switchStatement() {
            OwnershipStmts.walkSwitch(src, tokens, ast, extra, syms, s, inout names, inout flags, inout owners, inout state, depth: depth)
        } else if k == AstKind.forRange() || k == AstKind.forIn() || k == AstKind.forCondition() {
            OwnershipStmts.walkRangeLoop(src, tokens, ast, extra, syms, s, inout names, inout flags, inout owners, inout state, depth: depth)
        } else {
            OwnershipStmts.walkOtherStmt(src, tokens, ast, extra, syms, s, inout names, inout flags, inout owners, inout state, depth: depth, isTail: isTail)
        }
    }

    private static fun walkOtherStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        names: inout Span<u64>, flags: inout Span<u32>, owners: inout Span<u32>, state: inout Span<u32>, depth: u32, isTail: bool
    ) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.returnStatement() || k == AstKind.throwStatement() {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, inout flags, owners, inout state, depth: 0)
            OwnershipLinear.moveIfLinear(src, tokens, ast, node: AstArena.nodeA(ast, s), names, inout flags, inout state)
            OwnershipStmts.runActiveDefersOnExit(src, tokens, ast, extra, syms, names, inout flags, inout owners, inout state, depth: depth)
            OwnershipLinear.reportLeaks(src, tokens, from: 0, to: state[0] as usize, flags, inout state)
        } else if k == AstKind.breakStatement() || k == AstKind.continueStatement() {
            OwnershipLinear.reportLeaks(src, tokens, from: state[4] as usize, to: state[0] as usize, flags, inout state)
        } else if k == AstKind.decompStatement() {
            OwnershipStmts.walkDecomp(src, tokens, ast, extra, syms, s, inout names, inout flags, inout owners, inout state)
        } else if k == AstKind.doCatchStatement() {
            OwnershipStmts.walkDoCatch(src, tokens, ast, extra, syms, s, inout names, inout flags, inout owners, inout state, depth: depth)
        } else if k == AstKind.deferStatement() || k == AstKind.block() {
            OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, k == AstKind.block() ? s : AstArena.nodeA(ast, s), inout names, inout flags, inout owners, inout state, depth: depth +% 1)
        } else {
            let exprNode: u32 = AstArena.nodeA(ast, s)
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, exprNode, names, inout flags, owners, inout state, depth: 0)
            if !isTail {
                OwnershipLinear.rejectDiscardedLinearExpr(src, tokens, ast, syms, exprNode: exprNode, inout state)
            }
        }
    }

    /// Checks one function (`functionNode`) whose enclosing type token is `ownerToken`; returns the error count.
    pub static fun checkFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symbolCount: u32, functionNode: u32, ownerToken: u32
    ) -> u32 {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body == 0 {
            return 0
        }
        var names: Span<u64> = Span<u64>(stack: 256)
        var flags: Span<u32> = Span<u32>(stack: 256)
        var owners: Span<u32> = Span<u32>(stack: 256)
        var state: Span<u32> = Span<u32>(stack: 24)
        state[0] = 0
        state[1] = 0
        state[2] = symbolCount
        state[3] = ownerToken
        state[4] = 0
        state[5] = 0
        OwnershipStmts.bindParams(src, tokens, ast, extra, syms, functionNode: functionNode, inout names, inout flags, inout owners, inout state)
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, body, inout names, inout flags, inout owners, inout state, depth: 0)
        if !OwnershipStmts.blockExits(ast, extra, body) {
            OwnershipLinear.reportLeaks(src, tokens, from: 0, to: state[0] as usize, flags, inout state)
        }
        state[1]
    }
}
