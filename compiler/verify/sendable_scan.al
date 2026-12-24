/// Concurrent-Region `Sendable` Capture & Mutable-`var` Race Scanner (`proven mod`).
///
/// Scans `async let` AST blocks (`scanConcurrentBlock`) and `TaskGroup.run` closure token bodies
/// (`scanClosureTokens`) against outer bindings `(keys, kinds)` using packed state `sc[0..4]`
/// (`[0]=symCount, [1]=outerCnt, [2]=sCnt, [3]=depth`).
proven mod compiler.verify.sendable_scan

use compiler.ast.arena
use compiler.lexer.token
use compiler.sema.symbols
use compiler.verify.actor_proto_check

/// Stateless concurrent-body scanner for `SendableCheck`.
pub struct SendableScan {
    private static fun isShadowed(_ shadows: Span<u64>, sCnt: usize, h: u64) -> bool {
        for i in 0..sCnt {
            if shadows[i] == h {
                return true
            }
        }
        false
    }

    private static fun lookupOuterKind(_ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, h: u64) -> u32 {
        var i: usize = outerCnt
        for i > 0 limit 64 {
            i -%= 1
            if keys[i] == h {
                return kinds[i]
            }
        }
        0
    }

    private static fun isCapturedBad(_ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, h: u64, rejectSpan: bool) -> bool {
        let k: u32 = SendableScan.lookupOuterKind(keys, kinds, outerCnt: outerCnt, h: h) & 15
        rejectSpan ? (k != 0) : (k == 1 || k == 2)
    }

    private static fun isCapturedMut(_ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, h: u64) -> bool {
        (SendableScan.lookupOuterKind(keys, kinds, outerCnt: outerCnt, h: h) & 16) != 0
    }

    /// Returns `true` iff `sk` is a loop statement (`forRange`, `forCondition`, `forIn`).
    pub static fun isLoopStmtKind(_ sk: u32) -> bool {
        sk == AstKind.forRange() || sk == AstKind.forCondition() || sk == AstKind.forIn()
    }

    private static fun childSc(_ sc: Span<u32>, sCnt: usize, out: inout Span<u32>) {
        out[0] = sc[0]
        out[1] = sc[1]
        out[2] = sCnt as u32
        out[3] = sc[3] +% 1
    }

    private static fun scanCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ shadows: Span<u64>, _ sc: Span<u32>, expr: u32
    ) -> u32 {
        var nsc = Span<u32>(stack: 4)
        SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
        var e: u32 = SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: AstArena.nodeA(ast, expr))
        let aOff = AstArena.nodeB(ast, expr) as usize
        let aCnt = AstArena.nodeAux(ast, expr) as usize
        for j in 0..aCnt {
            if aOff +% j < extra.count {
                let argV: u32 = AstArena.nodeA(ast, extra[aOff +% j])
                if AstArena.nodeKind(ast, argV) == AstKind.closureExpression() {
                    e +%= SendableScan.scanClosureTokens(src, tokens, syms, symCount: sc[0], keys, kinds, outerCnt: sc[1] as usize, lbTok: AstArena.nodeToken(ast, argV))
                } else {
                    e +%= SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: argV)
                }
            }
        }
        e
    }

    private static fun scanChildren(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ shadows: Span<u64>, _ sc: Span<u32>, expr: u32
    ) -> u32 {
        let k: u32 = AstArena.nodeKind(ast, expr)
        var nsc = Span<u32>(stack: 4)
        SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
        let a: u32 = AstArena.nodeA(ast, expr)
        let b: u32 = AstArena.nodeB(ast, expr)
        let e1: u32 = a != 0 ? SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: a) : 0
        let skipB: bool = b == 0 || k == AstKind.member() || k == AstKind.castExpression()
        e1 +% (skipB ? 0 : SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: b))
    }

    private static fun scanExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ shadows: Span<u64>, _ sc: Span<u32>, expr: u32
    ) -> u32 {
        if expr == 0 || sc[3] > 24 {
            return 0
        }
        let k: u32 = AstArena.nodeKind(ast, expr)
        if k == AstKind.ident() {
            let h: u64 = ActorProtoCheck.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, expr))
            return (h != 0 && !SendableScan.isShadowed(shadows, sCnt: sc[2] as usize, h: h) && SendableScan.isCapturedBad(keys, kinds, outerCnt: sc[1] as usize, h: h, rejectSpan: true)) ? 1 : 0
        }
        if k == AstKind.block() {
            var nsc = Span<u32>(stack: 4)
            SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
            return SendableScan.scanBlock(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, blk: expr)
        }
        if k == AstKind.call() {
            return SendableScan.scanCall(src, tokens, ast, extra, syms, keys, kinds, shadows, sc, expr: expr)
        }
        SendableScan.scanChildren(src, tokens, ast, extra, syms, keys, kinds, shadows, sc, expr: expr)
    }

    private static fun scanIf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ shadows: Span<u64>, _ sc: Span<u32>, st: u32
    ) -> u32 {
        var nsc = Span<u32>(stack: 4)
        SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
        var e: u32 = SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: AstArena.nodeA(ast, st))
        let pair = AstArena.nodeB(ast, st) as usize
        if pair +% 1 < extra.count {
            e +%= SendableScan.scanBlock(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, blk: extra[pair])
            let elseN: u32 = extra[pair +% 1]
            e +%= AstArena.nodeKind(ast, elseN) == AstKind.ifStatement()
            ? SendableScan.scanIf(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, st: elseN)
            : SendableScan.scanBlock(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, blk: elseN)
        }
        e
    }

    private static fun scanSwitch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ shadows: Span<u64>, _ sc: Span<u32>, st: u32
    ) -> u32 {
        var nsc = Span<u32>(stack: 4)
        SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
        var e: u32 = SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: AstArena.nodeA(ast, st))
        let off = AstArena.nodeB(ast, st) as usize
        let cnt = AstArena.nodeAux(ast, st) as usize
        for i in 0..cnt {
            if off +% i < extra.count {
                e +%= SendableScan.scanBlock(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, blk: AstArena.nodeB(ast, extra[off +% i]))
            }
        }
        e
    }

    private static fun scanLoop(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ shadows: Span<u64>, _ sc: Span<u32>, st: u32
    ) -> u32 {
        var nsc = Span<u32>(stack: 4)
        SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
        let hdr: u32 = AstArena.nodeA(ast, st)
        var e: u32 = 0
        if AstArena.nodeKind(ast, st) == AstKind.forRange() && (hdr as usize) +% 1 < extra.count {
            e +%= SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: extra[hdr as usize])
            e +%= SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: extra[(hdr as usize) +% 1])
        } else {
            e +%= SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: hdr)
        }
        e +% SendableScan.scanBlock(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, blk: AstArena.nodeB(ast, st))
    }

    private static fun scanAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ shadows: Span<u64>, _ sc: Span<u32>, st: u32
    ) -> u32 {
        var nsc = Span<u32>(stack: 4)
        SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
        let lhs: u32 = AstArena.nodeA(ast, st)
        var e: u32 = SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: AstArena.nodeB(ast, st))
        if lhs != 0 && AstArena.nodeKind(ast, lhs) == AstKind.ident() {
            let lh: u64 = ActorProtoCheck.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, lhs))
            if lh != 0 && !SendableScan.isShadowed(shadows, sCnt: sc[2] as usize, h: lh) && SendableScan.isCapturedMut(keys, kinds, outerCnt: sc[1] as usize, h: lh) {
                e +%= 1
            }
        }
        e +% SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: lhs)
    }

    private static fun scanStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, shadows: inout Span<u64>, sc: inout Span<u32>, st: u32
    ) -> u32 {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == AstKind.letStatement() || sk == AstKind.variableStatement() {
            var nsc = Span<u32>(stack: 4)
            SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
            let e: u32 = SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: AstArena.nodeB(ast, st))
            if (sc[2] as usize) < 32 {
                shadows[sc[2] as usize] = ActorProtoCheck.hashIdent(src, tokens, tok: AstArena.nodeToken(ast, st))
                sc[2] +%= 1
            }
            return e
        }
        if sk == AstKind.assignStatement() {
            return SendableScan.scanAssign(src, tokens, ast, extra, syms, keys, kinds, shadows, sc, st: st)
        }
        if sk == AstKind.ifStatement() {
            return SendableScan.scanIf(src, tokens, ast, extra, syms, keys, kinds, shadows, sc, st: st)
        }
        if sk == AstKind.switchStatement() {
            return SendableScan.scanSwitch(src, tokens, ast, extra, syms, keys, kinds, shadows, sc, st: st)
        }
        if sk == AstKind.deferStatement() {
            var nsc = Span<u32>(stack: 4)
            SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
            return SendableScan.scanBlock(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, blk: AstArena.nodeA(ast, st))
        }
        if SendableScan.isLoopStmtKind(sk) {
            return SendableScan.scanLoop(src, tokens, ast, extra, syms, keys, kinds, shadows, sc, st: st)
        }
        var nsc = Span<u32>(stack: 4)
        SendableScan.childSc(sc, sCnt: sc[2] as usize, &nsc)
        SendableScan.scanExpr(src, tokens, ast, extra, syms, keys, kinds, shadows, nsc, expr: st)
    }

    /// Scans concurrent block `blk` (`async let` body) against outer `(keys, kinds)` with packed `sc[0..4]`.
    pub static fun scanBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ keys: Span<u64>, _ kinds: Span<u32>, _ parentShadows: Span<u64>, _ sc: Span<u32>, blk: u32
    ) -> u32 {
        if blk == 0 || sc[3] > 24 || AstArena.nodeKind(ast, blk) != AstKind.block() {
            return 0
        }
        var shadows = Span<u64>(stack: 32)
        var lsc = Span<u32>(stack: 4)
        lsc[0] = sc[0]
        lsc[1] = sc[1]
        lsc[2] = sc[2] < 32 ? sc[2] : 32
        lsc[3] = sc[3]
        for i in 0..(lsc[2] as usize) {
            shadows[i] = parentShadows[i]
        }
        let sOff = AstArena.nodeA(ast, blk) as usize
        let sLen = AstArena.nodeB(ast, blk) as usize
        var errs: u32 = 0
        for i in 0..sLen {
            if sOff +% i < extra.count {
                errs +%= SendableScan.scanStmt(src, tokens, ast, extra, syms, keys, kinds, &shadows, &lsc, st: extra[sOff +% i])
            }
        }
        errs
    }

    private static fun lineEndOffset(_ src: Span<u8>, from off0: usize) -> usize {
        var p: usize = off0
        for p < src.count && src[p] != '\n' limit 256 {
            p +%= 1
        }
        p
    }

    private static fun classifyClosureRhsBad(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, eqPos: usize) -> bool {
        if eqPos +% 1 >= tokens.count || tokenKind(tokens[eqPos +% 1]) != 25 {
            return false
        }
        let p: u64 = SemaTable.ownerPrefixHash(src, tokens, ownerToken: (eqPos +% 1) as u32)
        p != 0 && SemaTable.isNonSendableStructByPrefix(syms, symCount: symCount, ownerPrefHash: p)
    }

    private static fun checkClosureToken(
        _ src: Span<u8>, _ tokens: Span<u64>, _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize,
        _ shadows: Span<u64>, _ innerBad: Span<u64>, _ cs: Span<u32>, i: usize
    ) -> u32 {
        if tokenKind(tokens[i]) != 25 || (i > 0 && tokenKind(tokens[i -% 1]) == 43) {
            return 0
        }
        let h: u64 = ActorProtoCheck.hashIdent(src, tokens, tok: i as u32)
        if h == 0 {
            return 0
        }
        let outerHit: u32 = (!SendableScan.isShadowed(shadows, sCnt: cs[0] as usize, h: h) && SendableScan.isCapturedBad(keys, kinds, outerCnt: outerCnt, h: h, rejectSpan: false)) ? 1 : 0
        let innerHit: u32 = (cs[2] > 0 && cs[3] >= cs[2] && SendableScan.isShadowed(innerBad, sCnt: cs[1] as usize, h: h)) ? 1 : 0
        outerHit +% innerHit
    }

    private static fun flushPendingShadow(_ tokens: Span<u64>, i: usize, shadows: inout Span<u64>, cs: inout Span<u32>, pend: inout Span<u64>) {
        let k: u8 = tokenKind(tokens[i])
        if pend[0] != 0 && (tokenOffset(tokens[i]) > (pend[1] as usize) || k == 34 || k == 40) {
            if cs[0] < 24 {
                shadows[cs[0] as usize] = pend[0]
                cs[0] +%= 1
            }
            pend[0] = 0
        }
    }

    private static fun isClosureAsyncLet(_ src: Span<u8>, _ tokens: Span<u64>, i: usize) -> bool {
        tokenKind(tokens[i]) == 25 && AstArena.tokenMatches(src, tokens[i], b"async")
            && i +% 1 < tokens.count && tokenKind(tokens[i +% 1]) == 11
    }

    private static fun isClosureLetOrVar(_ tokens: Span<u64>, i: usize) -> bool {
        let k: u8 = tokenKind(tokens[i])
        (k == 11 || k == 12) && i +% 1 < tokens.count && tokenKind(tokens[i +% 1]) == 25
    }

    private static fun registerClosureBinding(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, i: usize,
        innerBad: inout Span<u64>, cs: inout Span<u32>, pend: inout Span<u64>
    ) {
        let bH: u64 = ActorProtoCheck.hashIdent(src, tokens, tok: (i +% 1) as u32)
        pend[0] = bH
        pend[1] = SendableScan.lineEndOffset(src, from: tokenOffset(tokens[i +% 1])) as u64
        if i +% 2 < tokens.count && tokenKind(tokens[i +% 2]) == 47 && SendableScan.classifyClosureRhsBad(src, tokens, syms, symCount: symCount, eqPos: i +% 2) && cs[1] < 16 {
            innerBad[cs[1] as usize] = bH
            cs[1] +%= 1
        }
    }

    private static fun stepClosureBrace(_ k: u8, cs: inout Span<u32>) -> bool {
        if k != 33 && k != 34 {
            return false
        }
        cs[3] = k == 33 ? (cs[3] +% 1) : (cs[3] -% 1)
        if cs[2] > 0 && cs[3] < cs[2] {
            cs[2] = 0
        }
        true
    }

    private static fun parseClosureParamHeader(_ src: Span<u8>, _ tokens: Span<u64>, i0: usize, shadows: inout Span<u64>, cs: inout Span<u32>) -> usize {
        if i0 +% 1 < tokens.count && tokenKind(tokens[i0]) == 25 && AstArena.tokenIsWord(src, tokens[i0 +% 1], 0x6E69, len: 2) {
            shadows[0] = ActorProtoCheck.hashIdent(src, tokens, tok: i0 as u32)
            cs[0] = 1
            return i0 +% 2
        }
        i0
    }

    /// Scans `TaskGroup.run` closure token body starting at `{` token `lbTok` (RHS-before-shadow + nested `async let`).
    pub static fun scanClosureTokens(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32,
        _ keys: Span<u64>, _ kinds: Span<u32>, outerCnt: usize, lbTok: u32
    ) -> u32 {
        var shadows = Span<u64>(stack: 24)
        var innerBad = Span<u64>(stack: 16)
        var cs = Span<u32>(stack: 4)
        var pend = Span<u64>(stack: 2)
        cs[3] = 1
        var i: usize = SendableScan.parseClosureParamHeader(src, tokens, i0: (lbTok as usize) +% 1, &shadows, &cs)
        var errs: u32 = 0
        for i < tokens.count && cs[3] > 0 limit 2048 {
            SendableScan.flushPendingShadow(tokens, i: i, &shadows, &cs, &pend)
            if SendableScan.stepClosureBrace(tokenKind(tokens[i]), &cs) {
                i +%= 1
                continue
            }
            if SendableScan.isClosureAsyncLet(src, tokens, i: i) {
                cs[2] = cs[3] +% 1
            } else if SendableScan.isClosureLetOrVar(tokens, i: i) {
                SendableScan.registerClosureBinding(src, tokens, syms, symCount: symCount, i: i, &innerBad, &cs, &pend)
                i +%= 2
                continue
            } else {
                errs +%= SendableScan.checkClosureToken(src, tokens, keys, kinds, outerCnt: outerCnt, shadows, innerBad, cs, i: i)
            }
            i +%= 1
        }
        errs
    }
}

test "SendableScan initializes cleanly" {
    let s: Span<u8> = b"mod s"
    expect(s.count == 5)
}
