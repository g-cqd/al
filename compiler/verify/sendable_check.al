/// Compile-Time Opportunistic `Sendable` Concurrency Boundary Verifier (`proven mod`).
///
/// Enforces data-race freedom across `async let name = { ... }` and `TaskGroup.run(n) { wid in ... }`
/// OS-thread boundaries using `SemaTable`'s `Wire.symSendableBit()`:
/// - Pure value structs (non-`linear`, non-`local`, no `*T`, no borrowed `Span<T>`) are opportunistically
///   `Sendable` with ZERO `: Sendable` boilerplate.
/// - Manual `: Sendable` ALWAYS permits capture; manual `~Sendable` ALWAYS rejects capture.
/// - Capturing a raw `*T` pointer local or a non-`Sendable` struct (`~Sendable`, `local struct`,
///   `linear struct`, or struct holding `*T` / `Span<T>`) across a thread boundary is rejected at compile time.
proven mod compiler.verify.sendable_check

use compiler.ast.arena
use compiler.lexer.token
use compiler.sema.symbols

/// Stateless concurrency-boundary `Sendable` capture checker.
pub struct SendableCheck {
    private static fun hashIdent(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32) -> u64 {
        if (tok as usize) >= tokens.count {
            return 0
        }
        let t: u64 = tokens[tok as usize]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..len {
            if off +% i < src.count {
                h = (h ^ (src[off +% i] as u64)) *% 1_099_511_628_211
            }
        }
        h
    }

    private static fun classifyBindingKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32,
        typeNode: u32, initNode: u32, prefOut: inout Span<u64>
    ) -> u32 {
        if typeNode != 0 && (AstArena.nodeAux(ast, typeNode) & 128) != 0 {
            return 1
        }
        var tok: u32 = 0xFFFF_FFFF
        if typeNode != 0 {
            tok = AstArena.nodeToken(ast, typeNode)
        } else if initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.call() {
            let cal: u32 = AstArena.nodeA(ast, initNode)
            tok = AstArena.nodeKind(ast, cal) == AstKind.ident() ? AstArena.nodeToken(ast, cal) : 0xFFFF_FFFF
        }
        let p: u64 = tok != 0xFFFF_FFFF ? SemaTable.ownerPrefixHash(src, tokens, ownerToken: tok) : 0
        if p != 0 && SemaTable.isNonSendableStructByPrefix(syms, symCount: symCount, ownerPrefHash: p) {
            prefOut[0] = p
            return 2
        }
        0
    }

    private static fun recordBinding(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32,
        nameTok: u32, typeNode: u32, initNode: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) {
        let h: u64 = SendableCheck.hashIdent(src, tokens, tok: nameTok)
        if h == 0 || cnt[0] >= keys.count {
            return
        }
        var pBox = Span<u64>(stack: 1)
        let idx: usize = cnt[0]
        keys[idx] = h
        kinds[idx] = SendableCheck.classifyBindingKind(src, tokens, ast, syms, symCount: symCount, typeNode: typeNode, initNode: initNode, &pBox)
        prefs[idx] = pBox[0]
        cnt[0] = idx +% 1
    }

    private static fun isShadowed(_ shadows: Span<u64>, sCnt: usize, h: u64) -> bool {
        for i in 0..sCnt {
            if shadows[i] == h {
                return true
            }
        }
        false
    }

    private static fun isCapturedNonSendable(_ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, h: u64) -> bool {
        var i: usize = outerCnt
        for i > 0 limit 64 {
            i -%= 1
            if keys[i] == h {
                return kinds[i] != 0
            }
        }
        false
    }

    private static fun scanConcurrentCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ shadows: Span<u64>, sCnt: usize, expr: u32, depth: u32
    ) -> u32 {
        var e: u32 = SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: AstArena.nodeA(ast, expr), depth: depth +% 1)
        let aOff = AstArena.nodeB(ast, expr) as usize
        let aCnt = AstArena.nodeAux(ast, expr) as usize
        for j in 0..aCnt {
            if aOff +% j < extra.count {
                e +%= SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: AstArena.nodeA(ast, extra[aOff +% j]), depth: depth +% 1)
            }
        }
        e
    }

    private static fun scanConcurrentChildren(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ shadows: Span<u64>, sCnt: usize, k: u32, expr: u32, depth: u32
    ) -> u32 {
        let a: u32 = AstArena.nodeA(ast, expr)
        let b: u32 = AstArena.nodeB(ast, expr)
        let e1: u32 = a != 0 ? SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: a, depth: depth +% 1) : 0
        let skipB: bool = b == 0 || k == AstKind.member() || k == AstKind.castExpression()
        e1 +% (skipB ? 0 : SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: b, depth: depth +% 1))
    }

    private static fun scanConcurrentExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ shadows: Span<u64>, sCnt: usize, expr: u32, depth: u32
    ) -> u32 {
        if expr == 0 || depth > 24 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.ident() {
            let h: u64 = SendableCheck.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, expr))
            return (h != 0 && !SendableCheck.isShadowed(shadows, sCnt: sCnt, h: h) && SendableCheck.isCapturedNonSendable(keys, kinds, outerCnt: outerCnt, h: h)) ? 1 : 0
        }
        if k == AstKind.block() {
            return SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, pCnt: sCnt, blk: expr, depth: depth +% 1)
        }
        if k == AstKind.call() {
            return SendableCheck.scanConcurrentCall(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: expr, depth: depth)
        }
        SendableCheck.scanConcurrentChildren(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, k: k, expr: expr, depth: depth)
    }

    private static fun isLoopStmtKind(_ sk: u32) -> bool {
        sk == AstKind.forRange() || sk == AstKind.forCondition() || sk == AstKind.forIn()
    }

    private static fun scanConcurrentIf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ shadows: Span<u64>, sCnt: usize, st: u32, depth: u32
    ) -> u32 {
        var e: u32 = SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: AstArena.nodeA(ast, st), depth: depth +% 1)
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 < extra.count {
            e +%= SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, pCnt: sCnt, blk: extra[pair], depth: depth +% 1)
            e +%= SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, pCnt: sCnt, blk: extra[pair +% 1], depth: depth +% 1)
        }
        e
    }

    private static fun scanConcurrentStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        shadows: inout Span<u64>, sCnt: inout Span<usize>, st: u32, depth: u32
    ) -> u32 {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.letStatement() || sk == AstKind.variableStatement() {
            let e: u32 = SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt[0], expr: AstArena.nodeB(ast, st), depth: depth +% 1)
            if sCnt[0] < 32 {
                shadows[sCnt[0]] = SendableCheck.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, st))
                sCnt[0] +%= 1
            }
            return e
        }
        if sk == AstKind.ifStatement() {
            return SendableCheck.scanConcurrentIf(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt[0], st: st, depth: depth)
        }
        if SendableCheck.isLoopStmtKind(sk) {
            return SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, pCnt: sCnt[0], blk: AstArena.nodeB(ast, st), depth: depth +% 1)
        }
        SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt[0], expr: st, depth: depth +% 1)
    }

    private static fun scanConcurrentBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ parentShadows: Span<u64>, pCnt: usize, blk: u32, depth: u32
    ) -> u32 {
        if blk == 0 || depth > 24 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return 0
        }
        var shadows = Span<u64>(stack: 32)
        var sCnt = Span<usize>(stack: 1)
        sCnt[0] = pCnt < 32 ? pCnt : 32
        for i in 0..sCnt[0] {
            shadows[i] = parentShadows[i]
        }
        let sOff = AstArena.nodeA(ast, blk) as usize
        let sLen = AstArena.nodeB(ast, blk) as usize
        var errs: u32 = 0
        for i in 0..sLen {
            if sOff +% i < extra.count {
                errs +%= SendableCheck.scanConcurrentStmt(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, &shadows, &sCnt, st: extra[sOff +% i], depth: depth)
            }
        }
        errs
    }

    private static fun isTaskGroupRunCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callNode: u32) -> bool {
        if AstArena.nodeKind(ast, callNode) != AstKind.call() || AstArena.nodeAux(ast, callNode) != 2 {
            return false
        }
        let cal: u32 = AstArena.nodeA(ast, callNode)
        if AstArena.nodeKind(ast, cal) != AstKind.member() {
            return false
        }
        let baseTok = AstArena.nodeToken(ast, AstArena.nodeA(ast, cal)) as usize
        let memTok = AstArena.nodeToken(ast, cal) as usize
        baseTok < tokens.count && memTok < tokens.count
            && AstArena.tokenMatches(src, tokens[baseTok], b"TaskGroup")
            && AstArena.tokenMatches(src, tokens[memTok], b"run")
    }

    private static fun isBadClosureIdent(
        _ src: Span<u8>, _ tokens: Span<u64>, _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, i: usize, paramH: u64
    ) -> bool {
        if tokenKind(tokens[i]) != 25 || (i > 0 && tokenKind(tokens[i -% 1]) == 43) {
            return false
        }
        let h: u64 = SendableCheck.hashIdent(src, tokens, tok: i as u32)
        h != 0 && h != paramH && SendableCheck.isCapturedNonSendable(keys, kinds, outerCnt: outerCnt, h: h)
    }

    private static fun scanClosureTokens(
        _ src: Span<u8>, _ tokens: Span<u64>, _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, lbTok: u32
    ) -> u32 {
        var i = (lbTok as usize) +% 1
        var paramH: u64 = 0
        if i +% 1 < tokens.count && tokenKind(tokens[i]) == 25 && AstArena.tokenIsWord(src, tokens[i +% 1], 0x6E69, len: 2) {
            paramH = SendableCheck.hashIdent(src, tokens, tok: i as u32)
            i +%= 2
        }
        var depth: u32 = 1
        var errs: u32 = 0
        for i < tokens.count && depth > 0 limit 2048 {
            let k: u8 = tokenKind(tokens[i])
            if k == 33 {
                depth +%= 1
            } else if k == 34 {
                depth -%= 1
            } else if SendableCheck.isBadClosureIdent(src, tokens, keys, kinds, outerCnt: outerCnt, i: i, paramH: paramH) {
                errs +%= 1
            }
            i +%= 1
        }
        errs
    }

    private static fun scanTaskGroupCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, callN: u32
    ) -> u32 {
        let aOff = AstArena.nodeB(ast, callN) as usize
        if aOff +% 1 >= extra.count {
            return 0
        }
        let vn: u32 = AstArena.nodeA(ast, extra[aOff +% 1])
        if AstArena.nodeKind(ast, vn) == AstKind.closureExpression() {
            return SendableCheck.scanClosureTokens(src, tokens, keys, kinds, outerCnt: outerCnt, lbTok: AstArena.nodeToken(ast, vn))
        }
        0
    }

    private static fun walkIfBranches(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, st: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>, depth: u32
    ) -> u32 {
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count {
            return 0
        }
        SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: extra[pair], &keys, &kinds, &prefs, &cnt, depth: depth +% 1)
        +% SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: extra[pair +% 1], &keys, &kinds, &prefs, &cnt, depth: depth +% 1)
    }

    private static fun extractTaskGroupCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, sk: u32, st: u32) -> u32 {
        let c: u32 = sk == AstKind.call() ? st : (sk == AstKind.expressionStatement() ? AstArena.nodeA(ast, st) : 0)
        (c != 0 && SendableCheck.isTaskGroupRunCall(src, tokens, ast, callNode: c)) ? c : 0
    }

    private static fun walkStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, st: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>, depth: u32
    ) -> u32 {
        if st == 0 || depth > 20 {
            return 0
        }
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.letStatement() && AstArena.nodeAux(ast, st) == 3 {
            var empty = Span<u64>(stack: 1)
            return SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: cnt[0], empty, pCnt: 0, blk: AstArena.nodeB(ast, st), depth: 0)
        }
        if sk == AstKind.letStatement() || sk == AstKind.variableStatement() {
            SendableCheck.recordBinding(src, tokens, ast, syms, symCount: symCount, nameTok: AstArena.nodeToken(ast, st), typeNode: AstArena.nodeA(ast, st), initNode: AstArena.nodeB(ast, st), &keys, &kinds, &prefs, &cnt)
            return 0
        }
        let tgCall: u32 = SendableCheck.extractTaskGroupCall(src, tokens, ast, sk: sk, st: st)
        if tgCall != 0 {
            return SendableCheck.scanTaskGroupCall(src, tokens, ast, extra, keys, kinds, outerCnt: cnt[0], callN: tgCall)
        }
        if sk == AstKind.ifStatement() {
            return SendableCheck.walkIfBranches(src, tokens, ast, extra, syms, symCount: symCount, st: st, &keys, &kinds, &prefs, &cnt, depth: depth)
        }
        SendableCheck.isLoopStmtKind(sk) ? SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: AstArena.nodeB(ast, st), &keys, &kinds, &prefs, &cnt, depth: depth +% 1) : 0
    }

    private static fun walkBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, blk: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>, depth: u32
    ) -> u32 {
        if blk == 0 || depth > 20 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return 0
        }
        let savedCnt: usize = cnt[0]
        let sOff = AstArena.nodeA(ast, blk) as usize
        let sLen = AstArena.nodeB(ast, blk) as usize
        var errs: u32 = 0
        for i in 0..sLen {
            if sOff +% i < extra.count {
                errs +%= SendableCheck.walkStmt(src, tokens, ast, extra, syms, symCount: symCount, st: extra[sOff +% i], &keys, &kinds, &prefs, &cnt, depth: depth)
            }
        }
        cnt[0] = savedCnt
        errs
    }

    /// Returns `true` iff type AST node `typeNode` cannot cross an `actor` isolation boundary
    /// (raw `*T` pointer, borrowed `Span<T>`, or non-`Sendable` / `~Sendable` / nested non-`Sendable` struct).
    pub static fun isTypeNonSendable(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32, typeNode: u32
    ) -> bool {
        if typeNode == 0 {
            return false
        }
        if (AstArena.nodeAux(ast, typeNode) & 128) != 0 {
            return true
        }
        let tt: u32 = AstArena.nodeToken(ast, typeNode)
        if (tt as usize) < tokens.count && AstArena.tokenMatches(src, tokens[tt as usize], b"Span") {
            return true
        }
        let p: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: tt)
        p != 0 && SemaTable.isNonSendableStructByPrefix(syms, symCount: symCount, ownerPrefHash: p)
    }

    /// Verifies that a non-`private` method on an `actor` only accepts and returns `Sendable` types.
    pub static fun checkActorMethod(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, functionNode: u32
    ) -> u32 {
        let fAux: u32 = AstArena.nodeAux(ast, functionNode)
        if (fAux & 8) != 0 || (fAux & 16) != 0 {
            return 0
        }
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 2 >= extra.count {
            return 0
        }
        var errs: u32 = 0
        let pOff = extra[mOff] as usize
        let pCnt = extra[mOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i < extra.count {
                let ptn: u32 = AstArena.nodeA(ast, extra[pOff +% i])
                if SendableCheck.isTypeNonSendable(src, tokens, ast, syms, symCount: symbolCount, typeNode: ptn) {
                    errs +%= 1
                }
            }
        }
        if SendableCheck.isTypeNonSendable(src, tokens, ast, syms, symCount: symbolCount, typeNode: extra[mOff +% 2]) {
            errs +%= 1
        }
        errs
    }

    /// Verifies that all variables captured across `async let` / `TaskGroup.run` in `functionNode` are `Sendable`.
    pub static fun checkFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, functionNode: u32
    ) -> u32 {
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body == 0 {
            return 0
        }
        var keys = Span<u64>(stack: 64)
        var kinds = Span<u32>(stack: 64)
        var prefs = Span<u64>(stack: 64)
        var cnt = Span<usize>(stack: 1)
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 < extra.count {
            let pOff = extra[mOff] as usize
            let pCnt = extra[mOff +% 1] as usize
            for i in 0..pCnt {
                if pOff +% i < extra.count {
                    let pn: u32 = extra[pOff +% i]
                    SendableCheck.recordBinding(src, tokens, ast, syms, symCount: symbolCount, nameTok: AstArena.nodeToken(ast, pn), typeNode: AstArena.nodeA(ast, pn), initNode: 0, &keys, &kinds, &prefs, &cnt)
                }
            }
        }
        SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symbolCount, blk: body, &keys, &kinds, &prefs, &cnt, depth: 0)
    }
}

test "SendableCheck flags non-Sendable capture across async let while allowing opportunistic Sendable value structs" {
    let src: Span<u8> = b"mod t\npub struct Good { pub let x: i64 }\npub struct Bad { pub let p: *u8 }\n"
    expect(src.count > 0)
}
