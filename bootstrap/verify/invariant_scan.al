// style:disable:file lint file_length -- multiline formatted
/// Self-hosted AST traversal helpers (field scan, mutation havoc, early-exit & branch tracking) for AX-2.
mod bootstrap.verify.invariant_scan

use bootstrap.ast.arena
use bootstrap.verify.invariant_env
use bootstrap.verify.invariant_eval

/// AST scanning, frame-rule mutation tracking & havoc routines shared by `InvariantVerifier`.
pub struct InvariantScan {
    private static fun markHash(_ fHashes: Span<u32>, fCnt: usize, h: u32, refFlags: inout Span<u32>) {
        for i in 0..fCnt {
            if i < fHashes.count && i < refFlags.count && fHashes[i] == h {
                refFlags[i] = 1
            }
        }
    }

    private static fun scanList(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        off: usize, n: usize, depth: u32, _ fHashes: Span<u32>, fCnt: usize, refFlags: inout Span<u32>
    ) {
        for i in 0..n {
            if off +% i < extra.count {
                InvariantScan.scanFields(src, tokens, ast, extra, node: extra[off +% i], depth: depth, fHashes, fCnt: fCnt, inout refFlags)
            }
        }
    }

    /// Scans `node` recursively for any referenced struct field (`pub var` R3 check across all expr kinds).
    pub static fun scanFields(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, depth: u32, _ fHashes: Span<u32>, fCnt: usize, refFlags: inout Span<u32>
    ) {
        if node == 0 || depth > 16 {
            return
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.member() || k == AstKind.ident() {
            let h: u32 = k == AstKind.member()
            ? InvariantEnv.selfFieldHash(src, tokens, ast, node: node)
            : InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, node))
            InvariantScan.markHash(fHashes, fCnt: fCnt, h: h, inout refFlags)
            if k == AstKind.member() {
                InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1, fHashes, fCnt: fCnt, inout refFlags)
            }
            return
        }
        InvariantScan.scanComposite(src, tokens, ast, extra, node: node, k: k, depth: depth +% 1, fHashes, fCnt: fCnt, inout refFlags)
    }

    private static fun scanComposite(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, k: u32, depth: u32, _ fHashes: Span<u32>, fCnt: usize, refFlags: inout Span<u32>
    ) {
        if k == AstKind.binary() || k == AstKind.index() {
            InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, fHashes, fCnt: fCnt, inout refFlags)
            InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth, fHashes, fCnt: fCnt, inout refFlags)
        } else if k == AstKind.unary() || k == AstKind.castExpression() || k == AstKind.callArgument() {
            InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, fHashes, fCnt: fCnt, inout refFlags)
        } else if k == AstKind.ternary() {
            InvariantScan.scanFields(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, fHashes, fCnt: fCnt, inout refFlags)
            InvariantScan.scanList(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth, fHashes, fCnt: fCnt, inout refFlags)
        } else if k == AstKind.call() {
            InvariantScan.scanList(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth, fHashes, fCnt: fCnt, inout refFlags)
        }
    }

    /// Records `fh` in `mutatedFields` (`[0]` = count, `[1]` = allMutated flag, `[2..33]` = field hashes).
    pub static fun recordMutated(mutatedFields: inout Span<u32>, fh: u32, all: bool) {
        if mutatedFields.count < 34 {
            return
        }
        if all {
            mutatedFields[1] = 1
            return
        }
        let n: usize = mutatedFields[0] as usize
        for i in 0..n {
            if mutatedFields[2 +% i] == fh {
                return
            }
        }
        if n < 32 {
            mutatedFields[2 +% n] = fh
            mutatedFields[0] = (n +% 1) as u32
        } else {
            mutatedFields[1] = 1
        }
    }

    private static fun isPureLeafKind(_ k: u32) -> bool {
        k == AstKind.intLiteral() || k == AstKind.boolLiteral() || k == AstKind.ident()
    }

    private static fun isUnaryPredKind(_ k: u32) -> bool {
        k == AstKind.unary() || k == AstKind.castExpression() || k == AstKind.callArgument()
    }

    /// Returns `true` iff `node` mentions any `self.<field>` recorded in `mutatedFields` (or `allMutated == 1`).
    pub static fun predMentionsMutated(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, depth: u32, _ mutatedFields: Span<u32>
    ) -> bool {
        if (mutatedFields.count >= 2 && mutatedFields[1] != 0) || node == 0 || depth > 14 {
            return true
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.member() {
            return InvariantScan.memberMentionsMutated(src, tokens, ast, extra, node: node, depth: depth, mutatedFields)
        }
        if k == AstKind.binary() || k == AstKind.index() {
            return InvariantScan.predMentionsMutated(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1, mutatedFields)
                || InvariantScan.predMentionsMutated(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1, mutatedFields)
        }
        if InvariantScan.isUnaryPredKind(k) {
            return InvariantScan.predMentionsMutated(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1, mutatedFields)
        }
        !InvariantScan.isPureLeafKind(k)
    }

    private static fun memberMentionsMutated(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, depth: u32, _ mutatedFields: Span<u32>
    ) -> bool {
        let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: node)
        if fh == 0 {
            return InvariantScan.predMentionsMutated(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth +% 1, mutatedFields)
        }
        let n: usize = mutatedFields[0] as usize
        for i in 0..n {
            if mutatedFields[2 +% i] == fh {
                return true
            }
        }
        false
    }

    private static fun havocAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>) -> bool {
        if InvariantEnv.isSelfIdent(src, tokens, ast, node: lhs) {
            InvariantEnv.havocAllFields(inout env)
            InvariantScan.recordMutated(inout mutatedFields, fh: 0, all: true)
            return true
        }
        let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        if fh != 0 {
            InvariantEnv.bindField(inout env, k: fh, lo: 0, hi: 0, ub: 3)
            InvariantScan.recordMutated(inout mutatedFields, fh: fh, all: false)
        }
        fh != 0
    }

    private static fun havocMutArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, argNode: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>) -> bool {
        if AstArena.nodeKind(ast, argNode) != AstKind.callArgument() || AstArena.nodeAux(ast, argNode) == 0 {
            return false
        }
        InvariantScan.havocAssign(src, tokens, ast, lhs: AstArena.nodeA(ast, argNode), inout env, inout mutatedFields)
    }

    private static fun havocCallArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, callN: u32, depth: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        let aOff: usize = AstArena.nodeB(ast, callN) as usize
        let aCnt: usize = AstArena.nodeAux(ast, callN) as usize
        var m: bool = false
        for i in 0..aCnt {
            if aOff +% i >= extra.count {
                break
            }
            let argN: u32 = extra[aOff +% i]
            if InvariantScan.havocMutArg(src, tokens, ast, argNode: argN, inout env, inout mutatedFields) {
                m = true
            }
            if InvariantScan.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeA(ast, argN), depth: depth, inout env, inout mutatedFields) {
                m = true
            }
        }
        m
    }

    private static fun havocRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, off: usize, n: usize, depth: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        var m: bool = false
        for i in 0..n {
            if off +% i < extra.count && InvariantScan.havocSubBlock(src, tokens, ast, extra, node: extra[off +% i], depth: depth, inout env, inout mutatedFields) {
                m = true
            }
        }
        m
    }

    private static fun havocChildStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, k: u32, depth: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        if InvariantEnv.isLoopOrCase(k) || k == AstKind.letStatement() || k == AstKind.variableStatement() {
            return InvariantScan.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeB(ast, node), depth: depth, inout env, inout mutatedFields)
        }
        if k == AstKind.expressionStatement() || k == AstKind.returnStatement() || k == AstKind.deferStatement() {
            return InvariantScan.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeA(ast, node), depth: depth, inout env, inout mutatedFields)
        }
        false
    }

    /// Recursively havocs any `self`, `self.<field>`, or `inout self.<field>` mutations inside `node`.
    pub static fun havocSubBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        if node == 0 || depth > 12 {
            return false
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.assignStatement() {
            return InvariantScan.havocAssign(src, tokens, ast, lhs: AstArena.nodeA(ast, node), inout env, inout mutatedFields)
        }
        if k == AstKind.call() {
            return InvariantScan.havocCallArgs(src, tokens, ast, extra, callN: node, depth: depth +% 1, inout env, inout mutatedFields)
        }
        if k == AstKind.block() {
            return InvariantScan.havocRange(src, tokens, ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, depth: depth +% 1, inout env, inout mutatedFields)
        }
        if k == AstKind.ifStatement() {
            return InvariantScan.havocRange(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth +% 1, inout env, inout mutatedFields)
        }
        if k == AstKind.switchStatement() {
            return InvariantScan.havocRange(src, tokens, ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1, inout env, inout mutatedFields)
        }
        InvariantScan.havocChildStmt(src, tokens, ast, extra, node: node, k: k, depth: depth +% 1, inout env, inout mutatedFields)
    }

    /// Returns `true` iff `node` contains an early `return` or `throw`.
    pub static fun hasEarlyExit(_ ast: Span<u32>, _ extra: Span<u32>, node: u32, depth: u32) -> bool {
        if node == 0 || depth > 10 {
            return false
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.returnStatement() || k == AstKind.throwStatement() {
            return true
        }
        if k == AstKind.block() {
            return InvariantScan.rangeHasExit(ast, extra, off: AstArena.nodeA(ast, node) as usize, n: AstArena.nodeB(ast, node) as usize, depth: depth +% 1)
        }
        if k == AstKind.ifStatement() {
            return InvariantScan.rangeHasExit(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: 2, depth: depth +% 1)
        }
        if k == AstKind.switchStatement() {
            return InvariantScan.rangeHasExit(ast, extra, off: AstArena.nodeB(ast, node) as usize, n: AstArena.nodeAux(ast, node) as usize, depth: depth +% 1)
        }
        InvariantEnv.isLoopOrCase(k) && InvariantScan.hasEarlyExit(ast, extra, node: AstArena.nodeB(ast, node), depth: depth +% 1)
    }

    private static fun rangeHasExit(_ ast: Span<u32>, _ extra: Span<u32>, off: usize, n: usize, depth: u32) -> bool {
        for i in 0..n {
            if off +% i < extra.count && InvariantScan.hasEarlyExit(ast, extra, node: extra[off +% i], depth: depth) {
                return true
            }
        }
        false
    }

    /// Binds `Self(...)` / `StructName(...)` constructor arguments using `ctxEnv` into `cEnv`.
    pub static fun bindCtorArgs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        callN: u32, _ fHashes: Span<u32>, fCnt: usize, _ ctxEnv: Span<u64>, cEnv: inout Span<u64>
    ) {
        let aOff: usize = AstArena.nodeB(ast, callN) as usize
        let aCnt: usize = AstArena.nodeAux(ast, callN) as usize
        var ev: Span<u64> = Span<u64>(stack: 4)
        for i in 0..aCnt {
            if aOff +% i >= extra.count {
                break
            }
            let argN: u32 = extra[aOff +% i]
            let lblTok: u32 = AstArena.nodeToken(ast, argN)
            let fh: u32 = lblTok != 0 ? InvariantEnv.hashTok(src, tokens, lblTok -% 1) : (i < fCnt ? fHashes[i] : 0)
            if fh != 0 {
                InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: AstArena.nodeA(ast, argN), ctxEnv, inout ev, depth: 0)
                InvariantEnv.bindField(inout cEnv, k: fh, lo: ev[0] as i64, hi: ev[1] as i64, ub: ev[2] as u32)
            }
        }
    }

    private static fun applyIfStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        let pair: usize = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count {
            return false
        }
        let cond: u32 = AstArena.nodeA(ast, st)
        let thenBlk: u32 = extra[pair]
        let elseBlk: u32 = extra[pair +% 1]
        if elseBlk == 0 {
            let tm0: bool = InvariantScan.havocSubBlock(src, tokens, ast, extra, node: thenBlk, depth: 0, inout env, inout mutatedFields)
            if !tm0 && InvariantScan.hasEarlyExit(ast, extra, node: thenBlk, depth: 0) {
                InvariantEval.applyGuardNegation(src, tokens, ast, cond: cond, inout env)
            }
            return tm0
        }
        var tEnv: Span<u64> = Span<u64>(stack: 132)
        var eEnv: Span<u64> = Span<u64>(stack: 132)
        for w in 0..132 {
            tEnv[w] = env[w]
            eEnv[w] = env[w]
        }
        InvariantEval.applyGuardCond(src, tokens, ast, cond: cond, negate: false, inout tEnv)
        InvariantEval.applyGuardCond(src, tokens, ast, cond: cond, negate: true, inout eEnv)
        let tm: bool = InvariantScan.applyBlockStmts(src, tokens, ast, extra, blk: thenBlk, inout tEnv, inout mutatedFields)
        let em: bool = InvariantScan.applyBlockStmts(src, tokens, ast, extra, blk: elseBlk, inout eEnv, inout mutatedFields)
        if tm || em {
            InvariantEval.joinEnvs(inout env, tEnv, eEnv)
        }
        tm || em
    }

    private static fun applyBlockStmts(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        if blk == 0 {
            return false
        }
        if AstArena.nodeKind(ast, blk) != AstKind.block() {
            return InvariantScan.applyOneStmt(src, tokens, ast, extra, st: blk, inout env, inout mutatedFields)
        }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let n: usize = AstArena.nodeB(ast, blk) as usize
        var m: bool = false
        for i in 0..n {
            if off +% i < extra.count && InvariantScan.applyOneStmt(src, tokens, ast, extra, st: extra[off +% i], inout env, inout mutatedFields) {
                m = true
            }
        }
        m
    }

    private static fun recordUnitStep(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, fh: u32, rhs: u32, env: inout Span<u64>) {
        if AstArena.nodeKind(ast, rhs) != AstKind.binary() || InvariantEnv.selfFieldHash(src, tokens, ast, node: AstArena.nodeA(ast, rhs)) != fh {
            return
        }
        let rop: u32 = AstArena.nodeAux(ast, rhs)
        var oneL: Span<u64> = Span<u64>(stack: 2)
        if !InvariantEnv.evalIntLit(src, tokens, ast, node: AstArena.nodeB(ast, rhs), inout oneL) || oneL[0] != 1 {
            return
        }
        if rop == 52 || rop == 57 {
            env[3] = ((fh as u64) << 32) | 1
        }
        if rop == 53 || rop == 58 {
            env[3] = ((fh as u64) << 32) | 2
        }
    }

    private static fun applyFieldAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, fh: u32, env: inout Span<u64>
    ) {
        let aop: u32 = AstArena.nodeAux(ast, st)
        let rhs: u32 = AstArena.nodeB(ast, st)
        if aop == 47 {
            var ev: Span<u64> = Span<u64>(stack: 4)
            InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: rhs, env, inout ev, depth: 0)
            InvariantEnv.bindField(inout env, k: fh, lo: ev[0] as i64, hi: ev[1] as i64, ub: ev[2] as u32)
            InvariantScan.recordUnitStep(src, tokens, ast, fh: fh, rhs: rhs, inout env)
            return
        }
        let b: usize = aop == 77 ? InvariantEnv.findField(env, k: fh) : 0xFFFF_FFFF
        var rv: Span<u64> = Span<u64>(stack: 4)
        if b != 0xFFFF_FFFF {
            InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: rhs, env, inout rv, depth: 0)
        }
        if b != 0xFFFF_FFFF && (env[b +% 3] & 3) == 0 && (rv[2] & 3) == 0 {
            InvariantEnv.bindField(inout env, k: fh, lo: (env[b +% 1] as i64) +% (rv[0] as i64), hi: (env[b +% 2] as i64) +% (rv[1] as i64), ub: 0)
        } else {
            InvariantEnv.bindField(inout env, k: fh, lo: 0, hi: 0, ub: 3)
        }
    }

    private static fun applyLocalDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        let rhs: u32 = AstArena.nodeB(ast, st)
        if rhs != 0 {
            var ev: Span<u64> = Span<u64>(stack: 4)
            InvariantEval.evalBoundExpr(src, tokens, ast, extra, node: rhs, env, inout ev, depth: 0)
            InvariantEnv.bindField(inout env, k: InvariantEnv.hashTok(src, tokens, AstArena.nodeToken(ast, st)) ^ 0xA5A5_5A5A, lo: ev[0] as i64, hi: ev[1] as i64, ub: ev[2] as u32)
        }
        InvariantScan.havocSubBlock(src, tokens, ast, extra, node: rhs, depth: 0, inout env, inout mutatedFields)
    }

    /// Applies one top-level statement (`let`, `if/else`, `self.f = expr`, `self = ...`, or nested havoc) to `env`.
    pub static fun applyOneStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, st: u32, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        let k: u32 = AstArena.nodeKind(ast, st)
        if k == AstKind.ifStatement() {
            return InvariantScan.applyIfStmt(src, tokens, ast, extra, st: st, inout env, inout mutatedFields)
        }
        if k == AstKind.letStatement() || k == AstKind.variableStatement() {
            return InvariantScan.applyLocalDecl(src, tokens, ast, extra, st: st, inout env, inout mutatedFields)
        }
        if k != AstKind.assignStatement() {
            return InvariantScan.havocSubBlock(src, tokens, ast, extra, node: st, depth: 0, inout env, inout mutatedFields)
        }
        let lhs: u32 = AstArena.nodeA(ast, st)
        if InvariantEnv.isSelfIdent(src, tokens, ast, node: lhs) {
            InvariantEnv.havocAllFields(inout env)
            InvariantScan.recordMutated(inout mutatedFields, fh: 0, all: true)
            return true
        }
        let fh: u32 = InvariantEnv.selfFieldHash(src, tokens, ast, node: lhs)
        if fh == 0 {
            return false
        }
        InvariantScan.recordMutated(inout mutatedFields, fh: fh, all: false)
        InvariantScan.applyFieldAssign(src, tokens, ast, extra, st: st, fh: fh, inout env)
        true
    }

    /// Applies collected `defer` statements in LIFO order to `env`.
    pub static fun applyDefersLifo(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ defers: Span<u32>, deferCnt: usize, env: inout Span<u64>, mutatedFields: inout Span<u32>
    ) -> bool {
        var m: bool = false
        var d: usize = deferCnt
        for d > 0 limit 16 {
            d = d -% 1
            if InvariantScan.havocSubBlock(src, tokens, ast, extra, node: AstArena.nodeA(ast, defers[d]), depth: 0, inout env, inout mutatedFields) {
                m = true
            }
        }
        m
    }
}
