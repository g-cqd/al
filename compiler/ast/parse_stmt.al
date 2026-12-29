/// `al` statement & block AST builder (SH1).
///
/// Parses `let`, `var`, assignments, `if`/`if let`/`if case`, `switch`/`case` (incl. `lo..hi`/`lo..=hi`),
/// `for`/`while` (incl. labeled `outer: for`/`while` + `break outer`/`continue outer`), `do`/`catch`
/// (incl. typed `catch .variant`), `guard`, `defer`, `return`, `yield`, and expressions into `AstArena`.
proven mod compiler.ast.parse_stmt

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.parser.cursor

/// Statement & block parser populating the flat SoA `AstArena`.
pub struct AstStmtParser {
    private static fun parseDecompCloseKind(_ tokens: Span<u64>, openTok: u32) -> u8 { ((openTok as usize) < tokens.count && tokenKind(tokens[openTok as usize]) == 35) ? 36 : 38 }
    private static fun rejectSemis(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) == 40 { AstArena.fail(&st)
            while tokenKind(AstArena.cur(tokens, st)) == 40 limit 512 { _ = AstArena.bump(tokens, &st) } }
    }
    private static fun isAssignKind(_ k: u8) -> bool { k == 47 || (k >= 79 && k <= 84) || (k >= 92 && k <= 96) }
    /// Parses `let (a, b, ..rest) = value` / `var [...] = value`; aux: name count, bit 8 rest, bit 9 `var`.
    private static fun parseDecompLet(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, varBit: u32) -> u32 {
        let lb: u32 = AstArena.bump(tokens, &st)
        let closeKind: u8 = AstStmtParser.parseDecompCloseKind(tokens, openTok: lb)
        var names = Span<u32>(stack: 64)
        var pcnt: usize = 0
        var hasRest: u32 = 0
        var restToken: u32 = 0
        while tokenKind(AstArena.cur(tokens, st)) != closeKind && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            if tokenKind(AstArena.cur(tokens, st)) == 76 && tokenKind(AstArena.peek(tokens, st, 1)) == 42 {
                let _dd: u32 = AstArena.bump(tokens, &st)
                let _d: u32 = AstArena.bump(tokens, &st)
                restToken = AstArena.bump(tokens, &st)
                hasRest = 1
            } else {
                let nt: u32 = AstArena.bump(tokens, &st)
                if pcnt < names.count { names[pcnt] = nt
                    pcnt +%= 1 }
            }
            if tokenKind(AstArena.cur(tokens, st)) != 39 { break }
            let _c: u32 = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == closeKind { let _rb: u32 = AstArena.bump(tokens, &st) }
        if tokenKind(AstArena.cur(tokens, st)) == 47 { let _eq: u32 = AstArena.bump(tokens, &st) }
        let valueN: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        if hasRest != 0 && pcnt < names.count { names[pcnt] = restToken }
        let off: u32 = AstArena.commitList(&extra, &st, names, count: hasRest != 0 ? (pcnt +% 1) : pcnt)
        AstArena.alloc(&ast, &st, kind: AstKind.decompStatement, aux: (pcnt as u32) | (hasRest << 8) | varBit, tok: lb, a: valueN, b: off)
    }
    private static fun isDecompOpen(_ tok: u64) -> bool { tokenKind(tok) == 37 || tokenKind(tok) == 35 }
    private static fun parseLetExprRhs(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, isVariable: bool, isAsync: bool, nameToken: u32, typeNode: u32) -> u32 {
        let curV: u64 = AstArena.cur(tokens, st)
        let kind: u32 = isVariable ? AstKind.variableStatement : AstKind.letStatement
        if tokenKind(curV) == 9 { return AstArena.alloc(&ast, &st, kind: kind, aux: 2, tok: nameToken, a: typeNode, b: AstStmtParser.parseSwitch(src, tokens, &ast, &extra, &st)) }
        if tokenKind(curV) == 25 && AstArena.tokenIsWord(src, curV, 0x6F64, len: 2) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            return AstArena.alloc(&ast, &st, kind: kind, aux: 1, tok: nameToken, a: typeNode, b: AstStmtParser.parseDoCatch(src, tokens, &ast, &extra, &st))
        }
        if tokenKind(curV) == 33 && isAsync { return AstArena.alloc(&ast, &st, kind: AstKind.letStatement, aux: 3, tok: nameToken, a: typeNode, b: AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)) }
        AstArena.alloc(&ast, &st, kind: kind, aux: 0, tok: nameToken, a: typeNode, b: AstExprParser.parseExpression(src, tokens, &ast, &extra, &st))
    }
    private static fun parseLetOrVariable(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, isVariable: bool, isAsync: bool) -> u32 {
        let _kw: u32 = AstArena.bump(tokens, &st)
        if AstStmtParser.isDecompOpen(AstArena.cur(tokens, st)) { return AstStmtParser.parseDecompLet(src, tokens, &ast, &extra, &st, varBit: isVariable ? 0x200 : 0) }
        let nameToken: u32 = AstArena.bump(tokens, &st)
        var typeNode: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 41 { let _cl: u32 = AstArena.bump(tokens, &st)
            typeNode = AstExprParser.parseType(src, tokens, &ast, &st) }
        if tokenKind(AstArena.cur(tokens, st)) == 47 { let _eq: u32 = AstArena.bump(tokens, &st)
            return AstStmtParser.parseLetExprRhs(src, tokens, &ast, &extra, &st, isVariable: isVariable, isAsync: isAsync, nameToken: nameToken, typeNode: typeNode) }
        if isVariable && typeNode != 0 && (AstArena.nodeAux(ast, typeNode) & 32) != 0 {
            let nilN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 4, tok: nameToken, a: 0, b: 0)
            return AstArena.alloc(&ast, &st, kind: AstKind.variableStatement, aux: 0, tok: nameToken, a: typeNode, b: nilN)
        }
        AstStmtParser.parseLetExprRhs(src, tokens, &ast, &extra, &st, isVariable: isVariable, isAsync: isAsync, nameToken: nameToken, typeNode: typeNode)
    }
    private static fun parseHeaderExpr(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let saved: u32 = st[5]
        st[5] = 1
        let e: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        st[5] = saved
        e
    }
    private static fun parseEqHeaderExpr(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 { _ = AstArena.bump(tokens, &st)
        AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st) }
    private static fun parseOptElseBlock(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, ifToken: u32, wrapIf: bool) -> u32 {
        if tokenKind(AstArena.cur(tokens, st)) != 15 { return 0 }
        let _el: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 14 { return AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st) }
        let ei: u32 = AstStmtParser.parseIf(src, tokens, &ast, &extra, &st)
        wrapIf ? AstStmtParser.wrapStmtInBlock(&ast, &extra, &st, stmtN: ei, tok: ifToken) : ei
    }
    private static fun parseIfCase(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, ifToken: u32) -> u32 {
        let cTok: u32 = AstArena.bump(tokens, &st)
        let pat: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        let scrut: u32 = tokenKind(AstArena.cur(tokens, st)) == 47
            ? AstStmtParser.parseEqHeaderExpr(src, tokens, &ast, &extra, &st)
            : AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: cTok, a: 0, b: 0)
        let thenBlock: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        let elseBlock: u32 = AstStmtParser.parseOptElseBlock(src, tokens, &ast, &extra, &st, ifToken: ifToken, wrapIf: true)
        let pOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pat)
        let arm0: u32 = AstArena.alloc(&ast, &st, kind: AstKind.caseArm, aux: 1, tok: cTok, a: pOff, b: thenBlock)
        let aOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, arm0)
        if elseBlock != 0 { AstArena.pushExtra(&extra, &st, AstArena.alloc(&ast, &st, kind: AstKind.caseArm, aux: 0, tok: ifToken, a: 0, b: elseBlock)) }
        AstArena.alloc(&ast, &st, kind: AstKind.switchStatement, aux: elseBlock != 0 ? 2 : 1, tok: ifToken, a: scrut, b: aOff)
    }
    private static fun wrapStmtInBlock(_ ast: inout Span<u32>, _ extra: inout Span<u32>, _ st: inout Span<u32>, stmtN: u32, tok: u32) -> u32 {
        let off: u32 = st[2]
        AstArena.pushExtra(&extra, &st, stmtN)
        AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 1, tok: tok, a: off, b: 1)
    }
    private static fun parseCondClause(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, base: usize, fallbackTok: u32, cl: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) == 11 {
            let _lk: u32 = AstArena.bump(tokens, &st)
            let bindTok: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 41 { let _cl: u32 = AstArena.bump(tokens, &st)
                let _ty: u32 = AstExprParser.parseType(src, tokens, &ast, &st) }
            cl[base] = 1
            cl[base +% 1] = bindTok
            cl[base +% 2] = tokenKind(AstArena.cur(tokens, st)) == 47 ? AstStmtParser.parseEqHeaderExpr(src, tokens, &ast, &extra, &st) : AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: bindTok, a: 0, b: 0)
            return
        }
        cl[base] = 0
        cl[base +% 1] = fallbackTok
        cl[base +% 2] = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
    }
    private static fun parseClauseList(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, fallbackTok: u32, cl: inout Span<u32>) -> usize {
        var cnt: usize = 0
        while cnt < 64 && (cnt *% 3 +% 2) < cl.count limit 64 {
            AstStmtParser.parseCondClause(src, tokens, &ast, &extra, &st, base: cnt *% 3, fallbackTok: fallbackTok, &cl)
            cnt +%= 1
            if tokenKind(AstArena.cur(tokens, st)) != 39 { break }
            let _cm: u32 = AstArena.bump(tokens, &st)
        }
        cnt
    }
    private static fun parseIf(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let ifToken: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 8 { return AstStmtParser.parseIfCase(src, tokens, &ast, &extra, &st, ifToken: ifToken) }
        var cl = Span<u32>(stack: 192)
        let cnt: usize = AstStmtParser.parseClauseList(src, tokens, &ast, &extra, &st, fallbackTok: ifToken, &cl)
        let thenBlock: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        let elseNode: u32 = AstStmtParser.parseOptElseBlock(src, tokens, &ast, &extra, &st, ifToken: ifToken, wrapIf: false)
        var cur: u32 = thenBlock
        var i: usize = cnt
        while i > 0 limit 64 {
            i -%= 1
            let pairOffset: u32 = st[2]
            AstArena.pushExtra(&extra, &st, cur)
            AstArena.pushExtra(&extra, &st, elseNode)
            let ifN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ifStatement, aux: cl[i *% 3], tok: cl[i *% 3 +% 1], a: cl[i *% 3 +% 2], b: pairOffset)
            cur = i > 0 ? AstStmtParser.wrapStmtInBlock(&ast, &extra, &st, stmtN: ifN, tok: ifToken) : ifN
        }
        cur
    }
    private static fun parseCasePattern(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let lo: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        let dk: u8 = tokenKind(AstArena.cur(tokens, st))
        if dk != 76 && dk != 77 { return lo }
        let dt: u32 = AstArena.bump(tokens, &st)
        let hi: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        let off: u32 = st[2]
        AstArena.pushExtra(&extra, &st, lo)
        AstArena.pushExtra(&extra, &st, hi)
        AstArena.alloc(&ast, &st, kind: AstKind.sliceExpression, aux: dk == 77 ? 1 : 0, tok: dt, a: 0, b: off)
    }
    private static fun parseCaseArm(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let cToken: u32 = AstArena.bump(tokens, &st)
        var pats = Span<u32>(stack: 128)
        var patternN: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 14 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let p: u32 = AstStmtParser.parseCasePattern(src, tokens, &ast, &extra, &st)
            if patternN < pats.count { pats[patternN] = p
                patternN +%= 1 }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _cm: u32 = AstArena.bump(tokens, &st) }
        }
        var guardExpr: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 14 { let _ik: u32 = AstArena.bump(tokens, &st)
            guardExpr = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st) }
        let patternOffset: u32 = AstArena.commitList(&extra, &st, pats, count: patternN)
        if guardExpr != 0 { AstArena.pushExtra(&extra, &st, guardExpr) }
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.caseArm, aux: (patternN as u32) | (guardExpr != 0 ? 0x100 : 0), tok: cToken, a: patternOffset, b: body)
    }
    private static fun parseSwitch(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let swToken: u32 = AstArena.bump(tokens, &st)
        let scrut: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 33 { _ = AstArena.bump(tokens, &st) }
        var arms = Span<u32>(stack: 256)
        var armN: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 1024 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 8 { let arm: u32 = AstStmtParser.parseCaseArm(src, tokens, &ast, &extra, &st)
                if armN < arms.count { arms[armN] = arm
                    armN +%= 1 } }
            else if k == 10 { let dToken: u32 = AstArena.bump(tokens, &st)
                let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
                if armN < arms.count { arms[armN] = AstArena.alloc(&ast, &st, kind: AstKind.caseArm, aux: 0, tok: dToken, a: 0, b: body)
                    armN +%= 1 } }
            else { _ = AstArena.bump(tokens, &st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { _ = AstArena.bump(tokens, &st) }
        AstArena.alloc(&ast, &st, kind: AstKind.switchStatement, aux: armN as u32, tok: swToken, a: scrut, b: AstArena.commitList(&extra, &st, arms, count: armN))
    }
    private static fun skipUntilLbrace(_ tokens: Span<u64>, st: inout Span<u32>) { while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 { _ = AstArena.bump(tokens, &st) } }
    private static fun parseForInvariant(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var invExpr: u32 = 0
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            if AstArena.tokenMatches(src, AstArena.cur(tokens, st), b"invariant") { _ = AstArena.bump(tokens, &st)
                invExpr = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st) }
            else { _ = AstArena.bump(tokens, &st) }
        }
        invExpr
    }
    private static fun parseFor(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let fk: u32 = AstArena.bump(tokens, &st)
        var isAwait: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x7469617761, len: 5) { let _aw: u32 = AstArena.bump(tokens, &st)
            isAwait = 1 }
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 20 {
            let ivarToken: u32 = AstArena.bump(tokens, &st)
            let _in: u32 = AstArena.bump(tokens, &st)
            let lo: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
            let dk: u8 = tokenKind(AstArena.cur(tokens, st))
            if dk != 76 && dk != 77 {
                AstStmtParser.skipUntilLbrace(tokens, &st)
                return AstArena.alloc(&ast, &st, kind: AstKind.forIn, aux: isAwait, tok: ivarToken, a: lo, b: AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st))
            }
            let isIncl: u32 = dk == 77 ? 1 : 0
            let _dots: u32 = AstArena.bump(tokens, &st)
            let hi: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
            let invExpr: u32 = AstStmtParser.parseForInvariant(src, tokens, &ast, &extra, &st)
            let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
            let off: u32 = st[2]
            AstArena.pushExtra(&extra, &st, lo)
            AstArena.pushExtra(&extra, &st, hi)
            AstArena.pushExtra(&extra, &st, invExpr)
            return AstArena.alloc(&ast, &st, kind: AstKind.forRange, aux: isIncl | (invExpr != 0 ? 2 : 0), tok: ivarToken, a: off, b: body)
        }
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        let hasLimit: u32 = AstTypeParser.skipLoopClausesHasLimit(src, tokens, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.forCondition, aux: hasLimit, tok: fk, a: cond, b: AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st))
    }
    private static fun parseReturn(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let rt: u32 = AstArena.bump(tokens, &st)
        let next: u64 = AstArena.cur(tokens, st)
        let nk: u8 = tokenKind(next)
        let val: u32 = (nk != 34 && nk != 40 && nk != 0 && !tokenNewline(next)) ? AstExprParser.parseExpression(src, tokens, &ast, &extra, &st) : 0
        AstArena.alloc(&ast, &st, kind: AstKind.returnStatement, aux: 0, tok: rt, a: val, b: 0)
    }
    private static fun parseOneCatchArm(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, ck: u32) -> u32 {
        let curK: u8 = tokenKind(AstArena.cur(tokens, st))
        if curK == 33 || (curK == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 33) {
            let bt: u32 = curK == 25 ? AstArena.bump(tokens, &st) : ck
            return AstArena.alloc(&ast, &st, kind: AstKind.caseArm, aux: 0, tok: bt, a: 0, b: AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st))
        }
        var pats = Span<u32>(stack: 64)
        var pn: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let p: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
            if pn < 64 { pats[pn] = p
                pn +%= 1 }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _cm: u32 = AstArena.bump(tokens, &st) }
        }
        let pOff: u32 = AstArena.commitList(&extra, &st, pats, count: pn)
        AstArena.alloc(&ast, &st, kind: AstKind.caseArm, aux: pn as u32, tok: ck, a: pOff, b: AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st))
    }
    private static fun parsePatternCatchArms(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, firstCk: u32, outBindTok: inout Span<u32>) -> u32 {
        var arms = Span<u32>(stack: 256)
        var armN: usize = 0
        var ck: u32 = firstCk
        outBindTok[0] = firstCk +% 1
        while armN < 256 limit 256 {
            let arm: u32 = AstStmtParser.parseOneCatchArm(src, tokens, &ast, &extra, &st, ck: ck)
            arms[armN] = arm
            if AstArena.nodeAux(ast, arm) == 0 && AstArena.nodeToken(ast, arm) != ck { outBindTok[0] = AstArena.nodeToken(ast, arm) +% 1 }
            armN +%= 1
            if !AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6863746163, len: 5) { break }
            ck = AstArena.bump(tokens, &st)
        }
        let swOff: u32 = AstArena.commitList(&extra, &st, arms, count: armN)
        let scrut: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: outBindTok[0] -% 1, a: 0, b: 0)
        AstStmtParser.wrapStmtInBlock(&ast, &extra, &st, stmtN: AstArena.alloc(&ast, &st, kind: AstKind.switchStatement, aux: armN as u32, tok: firstCk, a: scrut, b: swOff), tok: firstCk)
    }
    private static fun parseDoCatch(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _dk: u32 = AstArena.bump(tokens, &st)
        let tryBlock: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        var errorToken: u32 = 0
        var catchBlock: u32 = 0
        var dcAux: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6863746163, len: 5) {
            let ck: u32 = AstArena.bump(tokens, &st)
            let nk: u8 = tokenKind(AstArena.cur(tokens, st))
            if nk == 42 || (nk == 25 && tokenKind(AstArena.peek(tokens, st, 1)) != 33) {
                dcAux = 1
                var btBox = Span<u32>(stack: 1)
                catchBlock = AstStmtParser.parsePatternCatchArms(src, tokens, &ast, &extra, &st, firstCk: ck, &btBox)
                errorToken = btBox[0]
            } else {
                if nk == 25 { errorToken = AstArena.bump(tokens, &st) +% 1 }
                catchBlock = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
            }
        }
        AstArena.alloc(&ast, &st, kind: AstKind.doCatchStatement, aux: dcAux, tok: errorToken, a: tryBlock, b: catchBlock)
    }
    private static fun parseGuardStatement(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let gTok: u32 = AstArena.bump(tokens, &st)
        var cl = Span<u32>(stack: 192)
        let cnt: usize = AstStmtParser.parseClauseList(src, tokens, &ast, &extra, &st, fallbackTok: gTok, &cl)
        if tokenKind(AstArena.cur(tokens, st)) == 15 { let _el: u32 = AstArena.bump(tokens, &st) }
        let elseBlock: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        if !AstTypeParser.blockExitsScope(ast, extra, elseBlock) && st.count > 3 { st[3] +%= 1 }
        var nodes = Span<u32>(stack: 64)
        for i in 0..cnt {
            let pairOff: u32 = st[2]
            if cl[i *% 3] == 1 {
                AstArena.pushExtra(&extra, &st, 0)
                AstArena.pushExtra(&extra, &st, elseBlock)
                nodes[i] = AstArena.alloc(&ast, &st, kind: AstKind.ifStatement, aux: 2, tok: cl[i *% 3 +% 1], a: cl[i *% 3 +% 2], b: pairOff)
            } else {
                AstArena.pushExtra(&extra, &st, elseBlock)
                AstArena.pushExtra(&extra, &st, 0)
                nodes[i] = AstArena.alloc(&ast, &st, kind: AstKind.ifStatement, aux: 0, tok: gTok, a: AstArena.alloc(&ast, &st, kind: AstKind.unary, aux: 71, tok: gTok, a: cl[i *% 3 +% 2], b: 0), b: pairOff)
            }
        }
        if cnt == 1 { return nodes[0] }
        let off: u32 = AstArena.commitList(&extra, &st, nodes, count: cnt)
        AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 0x8000 | (cnt as u32), tok: gTok, a: off, b: cnt as u32)
    }
    private static fun parseWhileLet(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, wk: u32) -> u32 {
        var cl = Span<u32>(stack: 3)
        AstStmtParser.parseCondClause(src, tokens, &ast, &extra, &st, base: 0, fallbackTok: wk, &cl)
        let hasLimit: u32 = AstTypeParser.skipLoopClausesHasLimit(src, tokens, &st)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        let brkBlk: u32 = AstStmtParser.wrapStmtInBlock(&ast, &extra, &st, stmtN: AstArena.alloc(&ast, &st, kind: AstKind.breakStatement, aux: 0, tok: wk, a: 0, b: 0), tok: wk)
        let pairOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, brkBlk)
        let guardN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ifStatement, aux: 2, tok: cl[1], a: cl[2], b: pairOff)
        let bOff = AstArena.nodeA(ast, body) as usize
        let bCnt = AstArena.nodeB(ast, body) as usize
        var stmts = Span<u32>(stack: 512)
        stmts[0] = guardN
        var n: usize = 1
        for i in 0..bCnt { if bOff +% i < extra.count && n < stmts.count { stmts[n] = extra[bOff +% i]
            n +%= 1 } }
        let wrapOff: u32 = AstArena.commitList(&extra, &st, stmts, count: n)
        let wrapBlk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block, aux: n as u32, tok: wk, a: wrapOff, b: n as u32)
        AstArena.alloc(&ast, &st, kind: AstKind.forCondition, aux: hasLimit, tok: wk, a: AstArena.alloc(&ast, &st, kind: AstKind.boolLiteral, aux: 1, tok: wk, a: 0, b: 0), b: wrapBlk)
    }
    private static fun parseWhileStatement(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let wk: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 11 { return AstStmtParser.parseWhileLet(src, tokens, &ast, &extra, &st, wk: wk) }
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        let hasLimit: u32 = AstTypeParser.skipLoopClausesHasLimit(src, tokens, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.forCondition, aux: hasLimit, tok: wk, a: cond, b: AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st))
    }
    private static fun parseBlockKeywordStmt(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, t: u64) -> u32 {
        if tokenKind(AstArena.peek(tokens, st, 1)) != 33 { return 0 }
        if AstArena.tokenIsWord(src, t, 0x6F64, len: 2) { return AstStmtParser.parseDoCatch(src, tokens, &ast, &extra, &st) }
        if AstArena.tokenIsWord(src, t, 0x656661736E75, len: 6) {
            _ = AstArena.bump(tokens, &st)
            let blk: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
            if blk != 0 && ((blk as usize) *% 4) < ast.count { ast[(blk as usize) *% 4] = AstArena.packHeader(AstKind.block, aux: 2) }
            return blk
        }
        if AstArena.tokenMatches(src, t, b"expectTrap") { return AstArena.alloc(&ast, &st, kind: AstKind.deferStatement, aux: 2, tok: AstArena.bump(tokens, &st), a: AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st), b: 0) }
        0
    }
    private static fun isYieldStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, _ t: u64) -> bool {
        if !AstArena.tokenIsWord(src, t, 0x646C656979, len: 5) { return false }
        let nk: u8 = tokenKind(AstArena.peek(tokens, st, 1))
        nk != 47 && nk != 36 && nk != 34 && nk != 39 && nk != 40 && nk != 0 && nk != 42 && (nk < 79 || nk > 84) && (nk < 92 || nk > 96)
    }
    private static fun parseYieldStmt(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let yt: u32 = AstArena.bump(tokens, &st)
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74756D, len: 3) { AstArena.fail(&st) }
        let isMut: bool = tokenKind(AstArena.cur(tokens, st)) == 65
        if isMut { _ = AstArena.bump(tokens, &st) }
        AstArena.alloc(&ast, &st, kind: AstKind.returnStatement, aux: isMut ? 3 : 2, tok: yt, a: AstExprParser.parseExpression(src, tokens, &ast, &extra, &st), b: 0)
    }
    private static fun parseBreakOrContinue(_ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, isBreak: bool) -> u32 {
        let kw: u32 = AstArena.bump(tokens, &st)
        let nx: u64 = AstArena.cur(tokens, st)
        AstArena.alloc(&ast, &st, kind: isBreak ? AstKind.breakStatement : AstKind.continueStatement, aux: (tokenKind(nx) == 25 && !tokenNewline(nx)) ? (AstArena.bump(tokens, &st) +% 1) : 0, tok: kw, a: 0, b: 0)
    }
    private static fun parseLabeledLoop(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let lblTok: u32 = AstArena.bump(tokens, &st)
        _ = AstArena.bump(tokens, &st)
        let loopN: u32 = tokenKind(AstArena.cur(tokens, st)) == 16 ? AstStmtParser.parseFor(src, tokens, &ast, &extra, &st) : AstStmtParser.parseWhileStatement(src, tokens, &ast, &extra, &st)
        let off: u32 = st[2]
        AstArena.pushExtra(&extra, &st, loopN)
        AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 4, tok: lblTok, a: off, b: 1)
    }
    private static fun isLabeledLoopStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, _ t: u64) -> bool {
        if tokenKind(t) != 25 || tokenKind(AstArena.peek(tokens, st, 1)) != 41 { return false }
        let p2: u64 = AstArena.peek(tokens, st, 2)
        tokenKind(p2) == 16 || AstArena.tokenIsWord(src, p2, 0x656C696877, len: 5)
    }
    private static fun parseKeywordStatement(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, _ t: u64) -> u32 {
        if AstStmtParser.isLabeledLoopStart(src, tokens, st, t) { return AstStmtParser.parseLabeledLoop(src, tokens, &ast, &extra, &st) }
        if AstArena.tokenIsWord(src, t, 0x6472617567, len: 5) { return AstStmtParser.parseGuardStatement(src, tokens, &ast, &extra, &st) }
        if AstArena.tokenIsWord(src, t, 0x656C696877, len: 5) { return AstStmtParser.parseWhileStatement(src, tokens, &ast, &extra, &st) }
        if AstArena.tokenIsWord(src, t, 0x6B61657262, len: 5) { return AstStmtParser.parseBreakOrContinue(tokens, &ast, &st, isBreak: true) }
        if AstArena.tokenIsWord(src, t, 0x65756E69746E6F63, len: 8) { return AstStmtParser.parseBreakOrContinue(tokens, &ast, &st, isBreak: false) }
        if AstArena.tokenIsWord(src, t, 0x776F726874, len: 5) { return AstArena.alloc(&ast, &st, kind: AstKind.throwStatement, aux: 0, tok: AstArena.bump(tokens, &st), a: AstExprParser.parseExpression(src, tokens, &ast, &extra, &st), b: 0) }
        if AstStmtParser.isYieldStart(src, tokens, st, t) { return AstStmtParser.parseYieldStmt(src, tokens, &ast, &extra, &st) }
        if AstArena.tokenIsWord(src, t, 0x636E797361, len: 5) && tokenKind(AstArena.peek(tokens, st, 1)) == 11 { _ = AstArena.bump(tokens, &st)
            return AstStmtParser.parseLetOrVariable(src, tokens, &ast, &extra, &st, isVariable: false, isAsync: true) }
        AstStmtParser.parseBlockKeywordStmt(src, tokens, &ast, &extra, &st, t)
    }
    private static fun parseDeferHeader(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, outErrTok: inout Span<u32>) -> u32 {
        outErrTok[0] = 0
        var onErr: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            _ = AstArena.bump(tokens, &st)
            onErr = 1
            while tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 { _ = AstArena.bump(tokens, &st) }
            if tokenKind(AstArena.cur(tokens, st)) == 36 { _ = AstArena.bump(tokens, &st) }
        } else if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x726F7272655F6E6F, len: 8) { _ = AstArena.bump(tokens, &st)
            onErr = 1 }
        if tokenKind(AstArena.cur(tokens, st)) == 33 && tokenKind(AstArena.peek(tokens, st, 1)) == 25 && tokenKind(AstArena.peek(tokens, st, 2)) == 20 {
            _ = AstArena.bump(tokens, &st)
            outErrTok[0] = AstArena.bump(tokens, &st)
            _ = AstArena.bump(tokens, &st)
            return 1
        }
        onErr
    }
    private static fun isDiscardLhs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, ak: u8) -> bool {
        ak == 47 && AstArena.nodeKind(ast, lhs) == AstKind.ident && (AstArena.nodeToken(ast, lhs) as usize) < tokens.count && AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, lhs) as usize], b"_")
    }
    private static fun parseStatement(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        while tokenKind(AstArena.cur(tokens, st)) == 32 limit 32 { let _af: u32 = AstParseExt.parseAttributeFlags(src, tokens, &st) }
        let t: u64 = AstArena.cur(tokens, st)
        switch tokenKind(t) {
            case 11, 12 { return AstStmtParser.parseLetOrVariable(src, tokens, &ast, &extra, &st, isVariable: tokenKind(t) == 12, isAsync: false) }
            case 14 { return AstStmtParser.parseIf(src, tokens, &ast, &extra, &st) }
            case 9 { return AstStmtParser.parseSwitch(src, tokens, &ast, &extra, &st) }
            case 16 { return AstStmtParser.parseFor(src, tokens, &ast, &extra, &st) }
            case 17 { return AstStmtParser.parseReturn(src, tokens, &ast, &extra, &st) }
            case 18 {
                let dt: u32 = AstArena.bump(tokens, &st)
                var errBox = Span<u32>(stack: 1)
                let onErr: u32 = AstStmtParser.parseDeferHeader(src, tokens, &st, &errBox)
                let body: u32 = AstStmtParser.parseBlockBody(src, tokens, &ast, &extra, &st, lbToken: errBox[0] != 0 ? dt : AstArena.bump(tokens, &st))
                return AstArena.alloc(&ast, &st, kind: AstKind.deferStatement, aux: onErr, tok: dt, a: body, b: errBox[0])
            }
            default {}
        }
        let keywordS: u32 = AstStmtParser.parseKeywordStatement(src, tokens, &ast, &extra, &st, t)
        if keywordS != 0 { return keywordS }
        let lhs: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        let ak: u8 = tokenKind(AstArena.cur(tokens, st))
        if AstStmtParser.isAssignKind(ak) {
            let op_tok: u32 = AstArena.bump(tokens, &st)
            let rhs: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if AstStmtParser.isDiscardLhs(src, tokens, ast, lhs: lhs, ak: ak) { return AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement, aux: 1, tok: AstArena.nodeToken(ast, lhs), a: rhs, b: 0) }
            return AstArena.alloc(&ast, &st, kind: AstKind.assignStatement, aux: ak as u32, tok: op_tok, a: lhs, b: rhs)
        }
        AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement, aux: 0, tok: 0, a: lhs, b: 0)
    }
    private static fun appendParsedStmt(_ ast: Span<u32>, _ extra: Span<u32>, s: u32, stmts: inout Span<u32>, nBox: inout Span<usize>) {
        if s == 0 { return }
        if AstArena.nodeKind(ast, s) == AstKind.block && (AstArena.nodeAux(ast, s) & 0x8000) != 0 {
            let off = AstArena.nodeA(ast, s) as usize
            for k in 0..(AstArena.nodeB(ast, s) as usize) {
                if off +% k < extra.count && nBox[0] < stmts.count { stmts[nBox[0]] = extra[off +% k]
                    nBox[0] = nBox[0] +% 1 }
            }
            return
        }
        if nBox[0] < stmts.count { stmts[nBox[0]] = s
            nBox[0] = nBox[0] +% 1 }
    }
    private static fun parseBlockBody(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, lbToken: u32) -> u32 {
        var stmts = Span<u32>(stack: 512)
        var nBox = Span<usize>(stack: 1)
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 1024 {
            AstStmtParser.rejectSemis(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 34 || tokenKind(AstArena.cur(tokens, st)) == 0 { break }
            let before: u32 = st[0]
            let errBefore: u32 = AstArena.errorCount(st)
            let s: u32 = AstStmtParser.parseStatement(src, tokens, &ast, &extra, &st)
            AstStmtParser.appendParsedStmt(ast, extra, s: s, &stmts, &nBox)
            AstStmtParser.rejectSemis(tokens, &st)
            if AstArena.errorCount(st) > errBefore { AstArena.syncToStmtBoundary(tokens, &st) }
            else if st[0] == before { let _adv: u32 = AstArena.bump(tokens, &st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) }
        else if st.count > 3 && st[3] == 0 { st[3] = st[0] +% 1 }
        let off: u32 = AstArena.commitList(&extra, &st, stmts, count: nBox[0])
        AstArena.alloc(&ast, &st, kind: AstKind.block, aux: nBox[0] as u32, tok: lbToken, a: off, b: nBox[0] as u32)
    }
    /// Parses a `{ stmt* }` block into an `AstKind.block` node.
    pub static fun parseBlock(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 { AstStmtParser.parseBlockBody(src, tokens, &ast, &extra, &st, lbToken: AstArena.bump(tokens, &st)) }
}
