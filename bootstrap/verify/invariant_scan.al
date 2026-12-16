/// Self-hosted AST traversal helpers (field scan, mutation havoc, early-exit detection) for AX-2 (RT-AX-2P1).
mod bootstrap.verify.invariant_scan

use bootstrap.ast.arena
use bootstrap.verify.invariant_env

/// AST scanning & havoc routines shared by `InvariantVerifier`.
pub struct InvariantScan {
    private fun markHash(_ fHashes: Span<u32>, fCnt: usize, h: u32, mut refFlags: Span<u32>) {
        for i in 0..fCnt {
            if i < fHashes.count && i < refFlags.count && fHashes[i] == h { refFlags[i] = 1 }
        }
    }

    private fun scanList(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        off: usize, n: usize, depth: u32, _ fHashes: Span<u32>, fCnt: usize, mut refFlags: Span<u32>
    ) {
        for i in 0..n {
            if off +% i < extra.count {
                InvariantScan.scanFields(src, tokens, ast, extra, node: extra[off +% i], depth: depth, fHashes, fCnt: fCnt, mut refFlags)
            }
        }
    }

    /// Scans `node` recursively for any referenced struct field (`pub var` R3 check across all expr kinds).
    pub fun scanFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, depth: u32, _ fHashes: Span<u32>, fCnt: usize, mut refFlags: Span<u32>
    ) {
        if node == 0 || depth > 16 { return }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.member() || k == AstKind.ident() {
            let h: u32 = k == AstKind.member()
                ? InvariantEnv.selfFieldHash(src, tokens, ast, node: node)
                : InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node))
            InvariantScan.markHash(fHashes, fCnt: fCnt, h: h, mut refFlags)
            if k == AstKind.member() { InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1, fHashes, fCnt: fCnt, mut refFlags) }
            return
        }
        InvariantScan.scanComposite(src, tokens, ast, extra, node: node, k: k, depth: depth +% 1, fHashes, fCnt: fCnt, mut refFlags)
    }

    private fun scanComposite(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, k: u32, depth: u32, _ fHashes: Span<u32>, fCnt: usize, mut refFlags: Span<u32>
    ) {
        if k == AstKind.binary() || k == AstKind.index() {
            InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, fHashes, fCnt: fCnt, mut refFlags)
            InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth, fHashes, fCnt: fCnt, mut refFlags)
        } else if k == AstKind.unary() || k == AstKind.castExpression() || k == AstKind.callArgument() {
            InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, fHashes, fCnt: fCnt, mut refFlags)
        } else if k == AstKind.ternary() {
            InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, fHashes, fCnt: fCnt, mut refFlags)
            InvariantScan.scanList(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth, fHashes, fCnt: fCnt, mut refFlags)
        } else if k == AstKind.call() {
            InvariantScan.scanList(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth, fHashes, fCnt: fCnt, mut refFlags)
        }
    }

    private fun havocAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, mut env: Span<u64>) -> bool {
        if InvariantEnv.isSelfIdent(src, tokens, ast, node: lhs) {
            InvariantEnv.havocAllFields(mut env)
            return true
        }
        let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        if fh != 0 { InvariantEnv.bindField(mut env, k: fh, lo: 0, hi: 0, ub: 3) }
        fh != 0
    }

    private fun havocMutArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, argNode: u32, mut env: Span<u64>) -> bool {
        if AstArena.nodeKind(ast, argNode) != AstKind.callArgument() || AstArena.nodeAux(ast, argNode) == 0 { return false }
        InvariantScan.havocAssign(src, tokens, ast, lhs: AstArena.nodeA(ast, argNode), mut env)
    }

    private fun havocCallArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callN: u32, depth: u32, mut env: Span<u64>
    ) -> bool {
        let aOff: usize = AstArena.nodeB(ast, callN) as usize
        let aCnt: usize = AstArena.nodeAux(ast, callN) as usize
        var m: bool = false
        for i in 0..aCnt {
            if aOff +% i >= extra.count { break }
            let argN: u32 = extra[aOff +% i]
            if InvariantScan.havocMutArg(src, tokens, ast, argNode: argN, mut env) { m = true }
            if InvariantScan.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeA(ast, argN), depth: depth, mut env) { m = true }
        }
        m
    }

    private fun havocRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, off: usize, n: usize, depth: u32, mut env: Span<u64>
    ) -> bool {
        var m: bool = false
        for i in 0..n {
            if off +% i < extra.count && InvariantScan.havocSubBlock(src, tokens, ast, extra, node: extra[off +% i], depth: depth, mut env) { m = true }
        }
        m
    }

    private fun havocChildStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, k: u32, depth: u32, mut env: Span<u64>
    ) -> bool {
        if InvariantEnv.isLoopOrCase(k) || k == AstKind.letStatement() || k == AstKind.variableStatement() {
            return InvariantScan.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth, mut env)
        }
        if k == AstKind.expressionStatement() || k == AstKind.returnStatement() || k == AstKind.deferStatement() {
            return InvariantScan.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, mut env)
        }
        false
    }

    /// Recursively havocs any `self`, `self.<field>`, or `mut self.<field>` mutations inside `node`.
    pub fun havocSubBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32, mut env: Span<u64>
    ) -> bool {
        if node == 0 || depth > 12 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.assignStatement() { return InvariantScan.havocAssign(src, tokens, ast, lhs: AstArena.nodeA(ast, node), mut env) }
        if k == AstKind.call() { return InvariantScan.havocCallArgs(src, tokens, ast, extra, callN: node, depth: depth +% 1, mut env) }
        if k == AstKind.block() { return InvariantScan.havocRange(src, tokens, ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, depth: depth +% 1, mut env) }
        if k == AstKind.ifStatement() { return InvariantScan.havocRange(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth +% 1, mut env) }
        if k == AstKind.switchStatement() { return InvariantScan.havocRange(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1, mut env) }
        InvariantScan.havocChildStmt(src, tokens, ast, extra, node: node, k: k, depth: depth +% 1, mut env)
    }

    /// Returns `true` iff `node` contains an early `return` or `throw`.
    pub fun hasEarlyExit(_ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32) -> bool {
        if node == 0 || depth > 10 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.returnStatement() || k == AstKind.throwStatement() { return true }
        if k == AstKind.block() { return InvariantScan.rangeHasExit(ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, depth: depth +% 1) }
        if k == AstKind.ifStatement() { return InvariantScan.rangeHasExit(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth +% 1) }
        if k == AstKind.switchStatement() { return InvariantScan.rangeHasExit(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1) }
        InvariantEnv.isLoopOrCase(k) && InvariantScan.hasEarlyExit(ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1)
    }

    private fun rangeHasExit(_ ast: Span<u32>, _ extra: Span<u32>, off: usize, n: usize, depth: u32) -> bool {
        for i in 0..n {
            if off +% i < extra.count && InvariantScan.hasEarlyExit(ast, extra, node: extra[off +% i], depth: depth) { return true }
        }
        false
    }

    /// Applies one top-level statement (`self.f = lit`, `self = ...`, or nested havoc) to `env`.
    pub fun applyOneStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, mut env: Span<u64>
    ) -> bool {
        if AstArena.nodeKind(ast, st) != AstKind.assignStatement() {
            return InvariantScan.havocSubBlock(src, tokens, ast, extra, node: st, depth: 0, mut env)
        }
        let lhs: u32 = AstArena.nodeA(ast, st)
        if InvariantEnv.isSelfIdent(src, tokens, ast, node: lhs) {
            InvariantEnv.havocAllFields(mut env)
            return true
        }
        let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        if fh == 0 { return false }
        var cval: Span<u64> = Span<u64>(stack: 2)
        let okLit: bool = AstArena.nodeAux(ast, st) == 47 && InvariantEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, st), mut cval)
        InvariantEnv.bindField(mut env, k: fh, lo: okLit ? (cval[0] as i64) : 0, hi: okLit ? (cval[0] as i64) : 0, ub: okLit ? 0 : 3)
        true
    }

    /// Applies collected `defer` statements in LIFO order to `env`.
    pub fun applyDefersLifo(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ defers: Span<u32>, deferCnt: usize, mut env: Span<u64>
    ) -> bool {
        var m: bool = false
        var d: usize = deferCnt
        for d > 0 limit 16 {
            d = d -% 1
            if InvariantScan.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeA(ast, defers[d]), depth: 0, mut env) { m = true }
        }
        m
    }

    /// Binds memberwise constructor call arguments into `cEnv` for invariant checking.
    pub fun bindCtorArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        callN: u32, _ fHashes: Span<u32>, fCnt: usize, mut cEnv: Span<u64>
    ) {
        let aOff: usize = AstArena.nodeB(ast, callN) as usize
        let aCnt: usize = AstArena.nodeAux(ast, callN) as usize
        var cval: Span<u64> = Span<u64>(stack: 2)
        for i in 0..aCnt {
            if aOff +% i >= extra.count { break }
            let argN: u32 = extra[aOff +% i]
            let lblTok: u32 = AstArena.nodeToken(ast, argN)
            let fh: u32 = lblTok != 0 ? InvariantEnv.hashTok(src, tokens, lblTok -% 1) : (i < fCnt ? fHashes[i] : 0)
            if fh != 0 {
                let okLit: bool = InvariantEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeA(ast, argN), mut cval)
                InvariantEnv.bindField(mut cEnv, k: fh, lo: okLit ? (cval[0] as i64) : 0, hi: okLit ? (cval[0] as i64) : 0, ub: okLit ? 0 : 3)
            }
        }
    }
}
