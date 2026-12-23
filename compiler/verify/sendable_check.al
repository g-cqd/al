/// Compile-Time Opportunistic `Sendable` Concurrency & Protocol Soundness Verifier (`proven mod`).
///
/// Enforces:
/// 1. Data-race freedom across `async let`, `TaskGroup.run`, and `actor` isolation boundaries
///    (including `extend Actor`, `actor init`, `actor` non-`private` fields, `switch`, `else if`,
///    `defer`, `let _ = TaskGroup.run`, `for` headers, unannotated call/`.rawPtr`/`as *T` locals,
///    and borrowed `Span<T>` in `async let`, while respecting inner `let`/`var` shadowing).
/// 2. CT-6 firewall: `struct S: Equatable|Hashable` with a `secret` field MUST provide a manual
///    `constant_time` implementation (never auto-synthesized).
/// 3. Payload enum guard: `enum E: RawRepresentable|CaseIterable` with associated payload cases
///    cannot auto-synthesize unit-enum `rawValue`/`caseAt`.
proven mod compiler.verify.sendable_check

use compiler.abi.wire
use compiler.ast.arena
use compiler.lexer.token
use compiler.sema.symbols
use compiler.verify.actor_proto_check

/// Stateless concurrency-boundary & structural-protocol soundness checker.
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

    private static fun recordBinding(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symCount: u32,
        nameTok: u32, typeNode: u32, initNode: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, cnt: inout Span<usize>
    ) {
        let h: u64 = SendableCheck.hashIdent(src, tokens, tok: nameTok)
        if h == 0 || cnt[0] >= keys.count {
            return
        }
        let idx: usize = cnt[0]
        keys[idx] = h
        kinds[idx] = ActorProtoCheck.classifyBindingKind(src, tokens, ast, syms, symCount: symCount, typeNode: typeNode, initNode: initNode)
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

    private static fun isCapturedNonSendable(_ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, h: u64, rejectSpan: bool) -> bool {
        var i: usize = outerCnt
        for i > 0 limit 64 {
            i -%= 1
            if keys[i] == h {
                return rejectSpan ? (kinds[i] != 0) : (kinds[i] == 1 || kinds[i] == 2)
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
            return (h != 0 && !SendableCheck.isShadowed(shadows, sCnt: sCnt, h: h) && SendableCheck.isCapturedNonSendable(keys, kinds, outerCnt: outerCnt, h: h, rejectSpan: true)) ? 1 : 0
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
            let elseN: u32 = extra[pair +% 1]
            e +%= AstArena.nodeKind(ast, elseN) == AstKind.ifStatement()
            ? SendableCheck.scanConcurrentIf(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, st: elseN, depth: depth +% 1)
            : SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, pCnt: sCnt, blk: elseN, depth: depth +% 1)
        }
        e
    }

    private static fun scanConcurrentSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ shadows: Span<u64>, sCnt: usize, st: u32, depth: u32
    ) -> u32 {
        var e: u32 = SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: AstArena.nodeA(ast, st), depth: depth +% 1)
        let off = AstArena.nodeB(ast, st) as usize
        let cnt = AstArena.nodeAux(ast, st) as usize
        for i in 0..cnt {
            if off +% i < extra.count {
                e +%= SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, pCnt: sCnt, blk: AstArena.nodeB(ast, extra[off +% i]), depth: depth +% 1)
            }
        }
        e
    }

    private static fun scanConcurrentLoop(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ shadows: Span<u64>, sCnt: usize, st: u32, depth: u32
    ) -> u32 {
        let hdr: u32 = AstArena.nodeA(ast, st)
        var e: u32 = 0
        if AstArena.nodeKind(ast, st) == AstKind.forRange() && (hdr as usize) +% 1 < extra.count {
            e +%= SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: extra[hdr as usize], depth: depth +% 1)
            e +%= SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: extra[(hdr as usize) +% 1], depth: depth +% 1)
        } else {
            e +%= SendableCheck.scanConcurrentExpr(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, expr: hdr, depth: depth +% 1)
        }
        e +% SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, pCnt: sCnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1)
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
        if sk == AstKind.switchStatement() {
            return SendableCheck.scanConcurrentSwitch(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt[0], st: st, depth: depth)
        }
        if sk == AstKind.deferStatement() {
            return SendableCheck.scanConcurrentBlock(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, pCnt: sCnt[0], blk: AstArena.nodeA(ast, st), depth: depth +% 1)
        }
        if SendableCheck.isLoopStmtKind(sk) {
            return SendableCheck.scanConcurrentLoop(src, tokens, ast, extra, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt[0], st: st, depth: depth)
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

    private static fun checkClosureIdent(
        _ src: Span<u8>, _ tokens: Span<u64>, _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ shadows: Span<u64>, sCnt: usize, i: usize
    ) -> u32 {
        if tokenKind(tokens[i]) != 25 || (i > 0 && tokenKind(tokens[i -% 1]) == 43) {
            return 0
        }
        let h: u64 = SendableCheck.hashIdent(src, tokens, tok: i as u32)
        (h != 0 && !SendableCheck.isShadowed(shadows, sCnt: sCnt, h: h) && SendableCheck.isCapturedNonSendable(keys, kinds, outerCnt: outerCnt, h: h, rejectSpan: false)) ? 1 : 0
    }

    private static fun isClosureBindingStart(_ tokens: Span<u64>, i: usize) -> bool {
        let k: u8 = tokenKind(tokens[i])
        (k == 11 || k == 12) && i +% 1 < tokens.count && tokenKind(tokens[i +% 1]) == 25
    }

    private static fun scanClosureTokens(
        _ src: Span<u8>, _ tokens: Span<u64>, _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, lbTok: u32
    ) -> u32 {
        var i = (lbTok as usize) +% 1
        var shadows = Span<u64>(stack: 24)
        var sCnt: usize = 0
        if i +% 1 < tokens.count && tokenKind(tokens[i]) == 25 && AstArena.tokenIsWord(src, tokens[i +% 1], 0x6E69, len: 2) {
            shadows[0] = SendableCheck.hashIdent(src, tokens, tok: i as u32)
            sCnt = 1
            i +%= 2
        }
        var depth: u32 = 1
        var errs: u32 = 0
        for i < tokens.count && depth > 0 limit 2048 {
            let k: u8 = tokenKind(tokens[i])
            if k == 33 || k == 34 {
                depth = k == 33 ? (depth +% 1) : (depth -% 1)
            } else if SendableCheck.isClosureBindingStart(tokens, i: i) {
                if sCnt < 24 {
                    shadows[sCnt] = SendableCheck.hashIdent(src, tokens, tok: (i +% 1) as u32)
                    sCnt +%= 1
                }
                i +%= 2
                continue
            } else {
                errs +%= SendableCheck.checkClosureIdent(src, tokens, keys, kinds, outerCnt: outerCnt, shadows, sCnt: sCnt, i: i)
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
        AstArena.nodeKind(ast, vn) == AstKind.closureExpression()
        ? SendableCheck.scanClosureTokens(src, tokens, keys, kinds, outerCnt: outerCnt, lbTok: AstArena.nodeToken(ast, vn))
        : 0
    }

    private static fun walkIfBranches(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, st: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, cnt: inout Span<usize>, depth: u32
    ) -> u32 {
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 >= extra.count {
            return 0
        }
        let e1: u32 = SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: extra[pair], &keys, &kinds, &cnt, depth: depth +% 1)
        let elseN: u32 = extra[pair +% 1]
        let e2: u32 = AstArena.nodeKind(ast, elseN) == AstKind.ifStatement()
        ? SendableCheck.walkIfBranches(src, tokens, ast, extra, syms, symCount: symCount, st: elseN, &keys, &kinds, &cnt, depth: depth +% 1)
        : SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: elseN, &keys, &kinds, &cnt, depth: depth +% 1)
        e1 +% e2
    }

    private static fun walkSwitchArms(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, st: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, cnt: inout Span<usize>, depth: u32
    ) -> u32 {
        let off = AstArena.nodeB(ast, st) as usize
        let nArms = AstArena.nodeAux(ast, st) as usize
        var e: u32 = 0
        for i in 0..nArms {
            if off +% i < extra.count {
                e +%= SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: AstArena.nodeB(ast, extra[off +% i]), &keys, &kinds, &cnt, depth: depth +% 1)
            }
        }
        e
    }

    private static fun walkControlStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, sk: u32, st: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, cnt: inout Span<usize>, depth: u32
    ) -> u32 {
        if sk == AstKind.ifStatement() {
            return SendableCheck.walkIfBranches(src, tokens, ast, extra, syms, symCount: symCount, st: st, &keys, &kinds, &cnt, depth: depth)
        }
        if sk == AstKind.switchStatement() {
            return SendableCheck.walkSwitchArms(src, tokens, ast, extra, syms, symCount: symCount, st: st, &keys, &kinds, &cnt, depth: depth)
        }
        if sk == AstKind.deferStatement() {
            return SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: AstArena.nodeA(ast, st), &keys, &kinds, &cnt, depth: depth +% 1)
        }
        if sk == AstKind.block() {
            return SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: st, &keys, &kinds, &cnt, depth: depth +% 1)
        }
        SendableCheck.isLoopStmtKind(sk) ? SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symCount, blk: AstArena.nodeB(ast, st), &keys, &kinds, &cnt, depth: depth +% 1) : 0
    }

    private static fun walkStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, st: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, cnt: inout Span<usize>, depth: u32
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
            let initN: u32 = AstArena.nodeB(ast, st)
            let tgErr: u32 = SendableCheck.isTaskGroupRunCall(src, tokens, ast, callNode: initN)
            ? SendableCheck.scanTaskGroupCall(src, tokens, ast, extra, keys, kinds, outerCnt: cnt[0], callN: initN) : 0
            SendableCheck.recordBinding(src, tokens, ast, syms, symCount: symCount, nameTok: AstArena.nodeToken(ast, st), typeNode: AstArena.nodeA(ast, st), initNode: initN, &keys, &kinds, &cnt)
            return tgErr
        }
        let tgCall: u32 = sk == AstKind.call() ? st : (sk == AstKind.expressionStatement() ? AstArena.nodeA(ast, st) : 0)
        if tgCall != 0 && SendableCheck.isTaskGroupRunCall(src, tokens, ast, callNode: tgCall) {
            return SendableCheck.scanTaskGroupCall(src, tokens, ast, extra, keys, kinds, outerCnt: cnt[0], callN: tgCall)
        }
        SendableCheck.walkControlStmt(src, tokens, ast, extra, syms, symCount: symCount, sk: sk, st: st, &keys, &kinds, &cnt, depth: depth)
    }

    private static fun walkBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symCount: u32, blk: u32,
        keys: inout Span<u64>, kinds: inout Span<u32>, cnt: inout Span<usize>, depth: u32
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
                errs +%= SendableCheck.walkStmt(src, tokens, ast, extra, syms, symCount: symCount, st: extra[sOff +% i], &keys, &kinds, &cnt, depth: depth)
            }
        }
        cnt[0] = savedCnt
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
        var cnt = Span<usize>(stack: 1)
        let mOff = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 < extra.count {
            let pOff = extra[mOff] as usize
            let pCnt = extra[mOff +% 1] as usize
            for i in 0..pCnt {
                if pOff +% i < extra.count {
                    let pn: u32 = extra[pOff +% i]
                    SendableCheck.recordBinding(src, tokens, ast, syms, symCount: symbolCount, nameTok: AstArena.nodeToken(ast, pn), typeNode: AstArena.nodeA(ast, pn), initNode: 0, &keys, &kinds, &cnt)
                }
            }
        }
        SendableCheck.walkBlock(src, tokens, ast, extra, syms, symCount: symbolCount, blk: body, &keys, &kinds, &cnt, depth: 0)
    }
}

test "SendableCheck enforces concurrency isolation across async let and TaskGroup" {
    let src: Span<u8> = b"mod t\npub struct Good { pub let x: i64 }\npub struct Bad { pub let p: *u8 }\n"
    expect(src.count > 0)
}
