/// Statement walker of the pure-`al` ownership checker (Family 1 Slice P2c): bindings, assignments, branches, loops.
mod bootstrap.verify.ownership_stmts

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.verify.ownership_env
use bootstrap.verify.ownership

/// Binds parameters and walks statements for `OwnershipCheck`.
pub struct OwnershipStmts {
    /// Binds the parameters of `functionNode`: `mut` / `inout`, `mutating` `self` and owned (`consuming`, aux bit
    /// `0x8000`) parameters are mutable; by-value parameters and a borrowing `self` are not.
    pub fun bindParams(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>
    ) {
        let mOff: usize = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 >= extra.count { return }
        let pOff: usize = extra[mOff] as usize
        for i in 0..(extra[mOff +% 1] as usize) {
            if pOff +% i >= extra.count { return }
            let pn: u32 = extra[pOff +% i]
            let aux: u32 = AstArena.nodeAux(ast, pn)
            let mode: u32 = aux & 3
            let isMutable: bool = mode == 1 || mode == 3 || (aux & 0x8000) != 0
            let owner: u32 = mode >= 2 ? state[3] : OwnershipEnv.ownerToken(ast, typeNode: AstArena.nodeA(ast, pn), initNode: 0)
            let f: u32 = (isMutable ? OwnershipEnv.mutableFlag() : 0) | OwnershipEnv.spanFlagFor(src, tokens, typeToken: owner)
            OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, pn), flags: f, owner: owner, mut names, mut flags, mut owners, mut state)
        }
    }

    /// Walks a block in its own scope.
    pub fun walkBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ blk: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        if blk == 0 || depth > 32 { return }
        if AstArena.nodeKind(ast, blk) != AstKind.block() {
            OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, blk, mut names, mut flags, mut owners, mut state, depth: depth)
            return
        }
        let saved: u32 = state[0]
        let off: usize = AstArena.nodeA(ast, blk) as usize
        for i in 0..(AstArena.nodeB(ast, blk) as usize) {
            if off +% i >= extra.count { break }
            OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, extra[off +% i], mut names, mut flags, mut owners, mut state, depth: depth)
        }
        state[0] = saved
    }

    private fun walkBinding(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        let initNode: u32 = AstArena.nodeB(ast, s)
        if AstArena.nodeAux(ast, s) != 0 {
            OwnershipStmts.walkStmt(src, tokens, ast, extra, syms, initNode, mut names, mut flags, mut owners, mut state, depth: depth +% 1)
        } else {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, initNode, names, mut flags, owners, mut state, depth: 0)
        }
        let isVar: bool = AstArena.nodeKind(ast, s) == AstKind.variableStatement()
        let owner: u32 = OwnershipEnv.ownerToken(ast, typeNode: AstArena.nodeA(ast, s), initNode: initNode)
        let f: u32 = (isVar ? OwnershipEnv.mutableFlag() : 0) | OwnershipEnv.spanFlagFor(src, tokens, typeToken: owner)
        OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, s), flags: f, owner: owner, mut names, mut flags, mut owners, mut state)
    }

    private fun walkDecomp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>
    ) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, mut flags, owners, mut state, depth: 0)
        let aux: u32 = AstArena.nodeAux(ast, s)
        let count: usize = ((aux & 0xFF) +% ((aux >> 8) & 1)) as usize
        let isVar: bool = ((aux >> 9) & 1) != 0
        let off: usize = AstArena.nodeB(ast, s) as usize
        for i in 0..count {
            if off +% i < extra.count {
                OwnershipEnv.push(src, tokens, tok: extra[off +% i], flags: isVar ? OwnershipEnv.mutableFlag() : 0, owner: 0xFFFF_FFFF, mut names, mut flags, mut owners, mut state)
            }
        }
    }

    /// Walks `if` / `else`: the branches see the same incoming state; a consume on either one holds after the `if`.
    private fun walkIf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, mut flags, owners, mut state, depth: 0)
        let pair: usize = AstArena.nodeB(ast, s) as usize
        if pair +% 1 >= extra.count { return }
        let n: usize = state[0] as usize
        var base: Span<u32> = Span<u32>(stack: 256)
        var thenFlags: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, mut base)
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, extra[pair], mut names, mut flags, mut owners, mut state, depth: depth +% 1)
        OwnershipEnv.snapshot(flags, count: n, mut thenFlags)
        OwnershipEnv.restore(mut flags, count: n, base)
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, extra[pair +% 1], mut names, mut flags, mut owners, mut state, depth: depth +% 1)
        OwnershipEnv.mergeConsumed(mut flags, count: n, thenFlags)
    }

    /// Walks `switch` arms as alternative paths from the same incoming state.
    private fun walkSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, mut flags, owners, mut state, depth: 0)
        let n: usize = state[0] as usize
        var base: Span<u32> = Span<u32>(stack: 256)
        var merged: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, mut base)
        OwnershipEnv.snapshot(flags, count: n, mut merged)
        let off: usize = AstArena.nodeB(ast, s) as usize
        for i in 0..(AstArena.nodeAux(ast, s) as usize) {
            if off +% i >= extra.count { break }
            OwnershipEnv.restore(mut flags, count: n, base)
            OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, AstArena.nodeB(ast, extra[off +% i]), mut names, mut flags, mut owners, mut state, depth: depth +% 1)
            OwnershipEnv.mergeConsumed(mut merged, count: n, flags)
        }
        OwnershipEnv.restore(mut flags, count: n, merged)
    }

    /// Walks a loop body (optionally binding the loop variable `ivar`): consuming an outer binding inside it is an error.
    private fun walkLoop(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, body: u32, ivar: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        let n: usize = state[0] as usize
        var before: Span<u32> = Span<u32>(stack: 256)
        OwnershipEnv.snapshot(flags, count: n, mut before)
        if ivar != 0xFFFF_FFFF { OwnershipEnv.push(src, tokens, tok: ivar, flags: 0, owner: 0xFFFF_FFFF, mut names, mut flags, mut owners, mut state) }
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, body, mut names, mut flags, mut owners, mut state, depth: depth +% 1)
        state[0] = n as u32
        if OwnershipEnv.consumedSince(flags, count: n, before) { OwnershipEnv.fail(mut state) }
    }

    private fun walkRangeLoop(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.forRange() {
            let off: usize = AstArena.nodeA(ast, s) as usize
            for i in 0..2 {
                if off +% i < extra.count { OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, extra[off +% i], names, mut flags, owners, mut state, depth: 0) }
            }
        } else {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, mut flags, owners, mut state, depth: 0)
        }
        let ivar: u32 = k == AstKind.forCondition() ? 0xFFFF_FFFF : AstArena.nodeToken(ast, s)
        OwnershipStmts.walkLoop(src, tokens, ast, extra, syms, body: AstArena.nodeB(ast, s), ivar: ivar, mut names, mut flags, mut owners, mut state, depth: depth)
    }

    private fun walkDoCatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), mut names, mut flags, mut owners, mut state, depth: depth +% 1)
        let saved: u32 = state[0]
        OwnershipEnv.push(src, tokens, tok: AstArena.nodeToken(ast, s), flags: 0, owner: 0xFFFF_FFFF, mut names, mut flags, mut owners, mut state)
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, AstArena.nodeB(ast, s), mut names, mut flags, mut owners, mut state, depth: depth +% 1)
        state[0] = saved
    }

    /// Walks one statement.
    pub fun walkStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.letStatement() || k == AstKind.variableStatement() {
            OwnershipStmts.walkBinding(src, tokens, ast, extra, syms, s, mut names, mut flags, mut owners, mut state, depth: depth)
        } else if k == AstKind.assignStatement() {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeB(ast, s), names, mut flags, owners, mut state, depth: 0)
            OwnershipCheck.writePlace(src, tokens, ast, extra, syms, lhs: AstArena.nodeA(ast, s), reinit: AstArena.nodeAux(ast, s) == 47, names, mut flags, owners, mut state)
        } else if k == AstKind.ifStatement() {
            OwnershipStmts.walkIf(src, tokens, ast, extra, syms, s, mut names, mut flags, mut owners, mut state, depth: depth)
        } else if k == AstKind.switchStatement() {
            OwnershipStmts.walkSwitch(src, tokens, ast, extra, syms, s, mut names, mut flags, mut owners, mut state, depth: depth)
        } else if k == AstKind.forRange() || k == AstKind.forIn() || k == AstKind.forCondition() {
            OwnershipStmts.walkRangeLoop(src, tokens, ast, extra, syms, s, mut names, mut flags, mut owners, mut state, depth: depth)
        } else {
            OwnershipStmts.walkOtherStmt(src, tokens, ast, extra, syms, s, mut names, mut flags, mut owners, mut state, depth: depth)
        }
    }

    private fun walkOtherStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ s: u32,
        mut names: Span<u64>, mut flags: Span<u32>, mut owners: Span<u32>, mut state: Span<u32>, depth: u32
    ) {
        let k: u32 = AstArena.nodeKind(ast, s)
        if k == AstKind.decompStatement() {
            OwnershipStmts.walkDecomp(src, tokens, ast, extra, syms, s, mut names, mut flags, mut owners, mut state)
        } else if k == AstKind.doCatchStatement() {
            OwnershipStmts.walkDoCatch(src, tokens, ast, extra, syms, s, mut names, mut flags, mut owners, mut state, depth: depth)
        } else if k == AstKind.deferStatement() || k == AstKind.block() {
            OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, k == AstKind.block() ? s : AstArena.nodeA(ast, s), mut names, mut flags, mut owners, mut state, depth: depth +% 1)
        } else {
            OwnershipCheck.walkExpr(src, tokens, ast, extra, syms, AstArena.nodeA(ast, s), names, mut flags, owners, mut state, depth: 0)
        }
    }

    /// Checks one function (`functionNode`) whose enclosing type token is `ownerToken`; returns the error count.
    pub fun checkFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symbolCount: u32, functionNode: u32, ownerToken: u32
    ) -> u32 {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body == 0 { return 0 }
        var names: Span<u64> = Span<u64>(stack: 256)
        var flags: Span<u32> = Span<u32>(stack: 256)
        var owners: Span<u32> = Span<u32>(stack: 256)
        var state: Span<u32> = Span<u32>(stack: 4)
        state[0] = 0
        state[1] = 0
        state[2] = symbolCount
        state[3] = ownerToken
        OwnershipStmts.bindParams(src, tokens, ast, extra, functionNode: functionNode, mut names, mut flags, mut owners, mut state)
        OwnershipStmts.walkBlock(src, tokens, ast, extra, syms, body, mut names, mut flags, mut owners, mut state, depth: 0)
        state[1]
    }
}
