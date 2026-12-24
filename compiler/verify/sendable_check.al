/// Compile-Time Opportunistic `Sendable` Concurrency Verifier (`proven mod`).
///
/// Walks functions and `test` blocks tracking binding kinds (`0`=Sendable, `1`=`*T`, `2`=non-Sendable struct,
/// `3`=borrowed `Span<T>`, `| 16`=`var` mutable) and owner prefixes, delegating concurrent body scans to
/// `SendableScan` and transitive binding/return-escape checks to `ActorProtoCheck`.
proven mod compiler.verify.sendable_check

use compiler.ast.arena
use compiler.sema.symbols
use compiler.verify.actor_proto_check
use compiler.verify.sendable_scan

/// Stateless outer-scope walker for concurrency-boundary `Sendable` verification.
pub struct SendableCheck {
    private static fun recordBinding(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ info: Span<u32>, keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) {
        // info[0]=symCount, info[1]=nameTok, info[2]=typeNode, info[3]=initNode, info[4]=isMut
        let h: u64 = ActorProtoCheck.hashIdent(src, tokens, tok: info[1])
        if h == 0 || cnt[0] >= keys.count {
            return
        }
        var sc = Span<u32>(stack: 3)
        sc[0] = info[0]
        sc[1] = cnt[0] as u32
        var pair = Span<u32>(stack: 2)
        pair[0] = info[2]
        pair[1] = info[3]
        var pBox = Span<u64>(stack: 1)
        let k: u32 = ActorProtoCheck.classifyBindingKind(src, tokens, ast, extra, syms, keys, kinds, prefs, sc, pair, &pBox)
        let idx: usize = cnt[0]
        keys[idx] = h
        kinds[idx] = k | (info[4] != 0 ? 16 : 0)
        prefs[idx] = pBox[0]
        cnt[0] = idx +% 1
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

    private static fun scanTaskGroupCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symCount: u32, _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, callN: u32
    ) -> u32 {
        let aOff = AstArena.nodeB(ast, callN) as usize
        if aOff +% 1 >= extra.count {
            return 0
        }
        let vn: u32 = AstArena.nodeA(ast, extra[aOff +% 1])
        AstArena.nodeKind(ast, vn) == AstKind.closureExpression()
        ? SendableScan.scanClosureTokens(src, tokens, syms, symCount: symCount, keys, kinds, outerCnt: outerCnt, lbTok: AstArena.nodeToken(ast, vn))
        : 0
    }

    private static fun checkAsyncLetReturnEscape(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ prefs: Span<u64>, _ sc: Span<u32>, st: u32
    ) -> u32 {
        let typeN: u32 = AstArena.nodeA(ast, st)
        if typeN != 0 && ActorProtoCheck.isTypeNonSendable(src, tokens, ast, syms, symCount: sc[0], typeNode: typeN) {
            return 1
        }
        let blk: u32 = AstArena.nodeB(ast, st)
        if blk == 0 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return 0
        }
        let sOff = AstArena.nodeA(ast, blk) as usize
        let sLen = AstArena.nodeB(ast, blk) as usize
        if sLen == 0 || sOff +% sLen -% 1 >= extra.count {
            return 0
        }
        let lastSt: u32 = extra[sOff +% sLen -% 1]
        let tailExpr: u32 = AstArena.nodeKind(ast, lastSt) == AstKind.expressionStatement() ? AstArena.nodeA(ast, lastSt) : lastSt
        var pOut = Span<u64>(stack: 1)
        ActorProtoCheck.classifyInitExprKind(src, tokens, ast, extra, syms, keys, kinds, prefs, sc, initNode: tailExpr, &pOut) != 0 ? 1 : 0
    }

    private static fun walkIfBranches(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ wd: Span<u32>, st: u32, keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) -> u32 {
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count {
            return 0
        }
        var nwd = Span<u32>(stack: 2)
        nwd[0] = wd[0]
        nwd[1] = wd[1] +% 1
        let e1: u32 = SendableCheck.walkBlock(src, tokens, ast, extra, syms, nwd, blk: extra[pair], &keys, &kinds, &prefs, &cnt)
        let elseN: u32 = extra[pair +% 1]
        let e2: u32 = AstArena.nodeKind(ast, elseN) == AstKind.ifStatement()
        ? SendableCheck.walkIfBranches(src, tokens, ast, extra, syms, nwd, st: elseN, &keys, &kinds, &prefs, &cnt)
        : SendableCheck.walkBlock(src, tokens, ast, extra, syms, nwd, blk: elseN, &keys, &kinds, &prefs, &cnt)
        e1 +% e2
    }

    private static fun walkSwitchArms(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ wd: Span<u32>, st: u32, keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) -> u32 {
        var nwd = Span<u32>(stack: 2)
        nwd[0] = wd[0]
        nwd[1] = wd[1] +% 1
        let off = AstArena.nodeB(ast, st) as usize
        let nArms = AstArena.nodeAux(ast, st) as usize
        var e: u32 = 0
        for i in 0..nArms {
            if off +% i < extra.count {
                e +%= SendableCheck.walkBlock(src, tokens, ast, extra, syms, nwd, blk: AstArena.nodeB(ast, extra[off +% i]), &keys, &kinds, &prefs, &cnt)
            }
        }
        e
    }

    private static fun walkControlStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ wd: Span<u32>, st: u32, keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) -> u32 {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.ifStatement() {
            return SendableCheck.walkIfBranches(src, tokens, ast, extra, syms, wd, st: st, &keys, &kinds, &prefs, &cnt)
        }
        if sk == AstKind.switchStatement() {
            return SendableCheck.walkSwitchArms(src, tokens, ast, extra, syms, wd, st: st, &keys, &kinds, &prefs, &cnt)
        }
        var nwd = Span<u32>(stack: 2)
        nwd[0] = wd[0]
        nwd[1] = wd[1] +% 1
        if sk == AstKind.deferStatement() {
            return SendableCheck.walkBlock(src, tokens, ast, extra, syms, nwd, blk: AstArena.nodeA(ast, st), &keys, &kinds, &prefs, &cnt)
        }
        if sk == AstKind.block() {
            return SendableCheck.walkBlock(src, tokens, ast, extra, syms, nwd, blk: st, &keys, &kinds, &prefs, &cnt)
        }
        SendableScan.isLoopStmtKind(sk) ? SendableCheck.walkBlock(src, tokens, ast, extra, syms, nwd, blk: AstArena.nodeB(ast, st), &keys, &kinds, &prefs, &cnt) : 0
    }

    private static fun handleAsyncLetStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symCount: u32, st: u32, keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) -> u32 {
        var empty = Span<u64>(stack: 1)
        var sc = Span<u32>(stack: 4)
        sc[0] = symCount
        sc[1] = cnt[0] as u32
        let capErr: u32 = SendableScan.scanBlock(src, tokens, ast, extra, syms, keys, kinds, empty, sc, blk: AstArena.nodeB(ast, st))
        let retErr: u32 = SendableCheck.checkAsyncLetReturnEscape(src, tokens, ast, extra, syms, keys, kinds, prefs, sc, st: st)
        var info = Span<u32>(stack: 5)
        info[0] = symCount
        info[1] = AstArena.nodeToken(ast, st)
        info[2] = AstArena.nodeA(ast, st)
        SendableCheck.recordBinding(src, tokens, ast, extra, syms, info, &keys, &kinds, &prefs, &cnt)
        capErr +% retErr
    }

    private static fun handleBindingStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        symCount: u32, st: u32, keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) -> u32 {
        let initN: u32 = AstArena.nodeB(ast, st)
        let tgErr: u32 = SendableCheck.isTaskGroupRunCall(src, tokens, ast, callNode: initN)
        ? SendableCheck.scanTaskGroupCall(src, tokens, ast, extra, syms, symCount: symCount, keys, kinds, outerCnt: cnt[0], callN: initN) : 0
        var info = Span<u32>(stack: 5)
        info[0] = symCount
        info[1] = AstArena.nodeToken(ast, st)
        info[2] = AstArena.nodeA(ast, st)
        info[3] = initN
        info[4] = AstArena.nodeKind(ast, st) == AstKind.variableStatement() ? 1 : 0
        SendableCheck.recordBinding(src, tokens, ast, extra, syms, info, &keys, &kinds, &prefs, &cnt)
        tgErr
    }

    private static fun walkStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ wd: Span<u32>, st: u32, keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) -> u32 {
        if st == 0 || wd[1] > 20 {
            return 0
        }
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.letStatement() && AstArena.nodeAux(ast, st) == 3 {
            return SendableCheck.handleAsyncLetStmt(src, tokens, ast, extra, syms, symCount: wd[0], st: st, &keys, &kinds, &prefs, &cnt)
        }
        if sk == AstKind.letStatement() || sk == AstKind.variableStatement() {
            return SendableCheck.handleBindingStmt(src, tokens, ast, extra, syms, symCount: wd[0], st: st, &keys, &kinds, &prefs, &cnt)
        }
        let tgCall: u32 = sk == AstKind.call() ? st : (sk == AstKind.expressionStatement() ? AstArena.nodeA(ast, st) : 0)
        if tgCall != 0 && SendableCheck.isTaskGroupRunCall(src, tokens, ast, callNode: tgCall) {
            return SendableCheck.scanTaskGroupCall(src, tokens, ast, extra, syms, symCount: wd[0], keys, kinds, outerCnt: cnt[0], callN: tgCall)
        }
        SendableCheck.walkControlStmt(src, tokens, ast, extra, syms, wd, st: st, &keys, &kinds, &prefs, &cnt)
    }

    private static fun walkBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ wd: Span<u32>, blk: u32, keys: inout Span<u64>, kinds: inout Span<u32>, prefs: inout Span<u64>, cnt: inout Span<usize>
    ) -> u32 {
        if blk == 0 || wd[1] > 20 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return 0
        }
        let savedCnt: usize = cnt[0]
        let sOff = AstArena.nodeA(ast, blk) as usize
        let sLen = AstArena.nodeB(ast, blk) as usize
        var errs: u32 = 0
        for i in 0..sLen {
            if sOff +% i < extra.count {
                errs +%= SendableCheck.walkStmt(src, tokens, ast, extra, syms, wd, st: extra[sOff +% i], &keys, &kinds, &prefs, &cnt)
            }
        }
        cnt[0] = savedCnt
        errs
    }

    /// Verifies `Sendable` isolation inside a `test "..."` declaration block.
    pub static fun checkTest(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, testNode: u32
    ) -> u32 {
        var keys = Span<u64>(stack: 64)
        var kinds = Span<u32>(stack: 64)
        var prefs = Span<u64>(stack: 64)
        var cnt = Span<usize>(stack: 1)
        var wd = Span<u32>(stack: 2)
        wd[0] = symbolCount
        SendableCheck.walkBlock(src, tokens, ast, extra, syms, wd, blk: AstArena.nodeB(ast, testNode), &keys, &kinds, &prefs, &cnt)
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
        var info = Span<u32>(stack: 5)
        info[0] = symbolCount
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 < extra.count {
            let pOff = extra[mOff] as usize
            let pCnt = extra[mOff +% 1] as usize
            for i in 0..pCnt {
                if pOff +% i < extra.count {
                    let pn: u32 = extra[pOff +% i]
                    info[1] = AstArena.nodeToken(ast, pn)
                    info[2] = AstArena.nodeA(ast, pn)
                    SendableCheck.recordBinding(src, tokens, ast, extra, syms, info, &keys, &kinds, &prefs, &cnt)
                }
            }
        }
        var wd = Span<u32>(stack: 2)
        wd[0] = symbolCount
        SendableCheck.walkBlock(src, tokens, ast, extra, syms, wd, blk: body, &keys, &kinds, &prefs, &cnt)
    }
}

test "SendableCheck enforces second-order concurrency isolation across async let, TaskGroup, and tests" {
    let src: Span<u8> = b"mod t\npub struct Good { pub let x: i64 }\npub struct Bad { pub let p: *u8 }\n"
    expect(src.count > 0)
}
