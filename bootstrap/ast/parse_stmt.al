// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` statement & block AST builder (SH1).
///
/// Parses `let`, `var`, assignments (`=`, `+=`, `-=`, `*=`, `|=`, `&=`, `^=`), `if`/`else`,
/// `switch`/`case`/`default`, `for i in a..b`, `for cond [invariant ...] [limit ...]`,
/// `return`, `break`, `continue`, and expression statements into the flat SoA `AstArena`.
mod bootstrap.ast.parse_stmt

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.ast.parse_expr

/// Statement & block parser populating the flat SoA `AstArena`.
pub struct AstStmtParser {
    private fun skipSemis(_ tokens: Span<u64>, mut st: Span<u32>) {
        for tokenKind(AstArena.cur(tokens, st)) == 40 limit 64 {
            let _s: u32 = AstArena.bump(tokens, mut st)
        }
    }

    private fun isAssignKind(_ k: u8) -> bool {
        k == 47 || (k >= 79 && k <= 84)
    }

    /// Parses `let (a, b, ..rest) = value` / `var (...) = value`; aux: name count, bit 8 rest, bit 9 `var`.
    private fun parseDecompLet(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, varBit: u32
    ) -> u32 {
        let lb: u32 = AstArena.bump(tokens, mut st)
        var names: Span<u32> = Span<u32>(stack: 16)
        var pcnt: usize = 0
        var hasRest: u32 = 0
        var restToken: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 38 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 16 {
            if tokenKind(AstArena.cur(tokens, st)) == 76 && tokenKind(AstArena.peek(tokens, st, 1)) == 42 {
                let _dd: u32 = AstArena.bump(tokens, mut st)
                let _d: u32 = AstArena.bump(tokens, mut st)
                restToken = AstArena.bump(tokens, mut st)
                hasRest = 1
            } else {
                let nt: u32 = AstArena.bump(tokens, mut st)
                if pcnt < names.count {
                    names[pcnt] = nt
                    pcnt = pcnt +% 1
                }
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _c: u32 = AstArena.bump(tokens, mut st) } else { break }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        if tokenKind(AstArena.cur(tokens, st)) == 47 { let _eq: u32 = AstArena.bump(tokens, mut st) }
        let valueN: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
        if hasRest != 0 && pcnt < names.count { names[pcnt] = restToken }
        let off: u32 = AstArena.commitList(mut extra, mut st, names, count: hasRest != 0 ? (pcnt +% 1) : pcnt)
        AstArena.alloc(mut ast, mut st, kind: AstKind.decompStatement(), aux: (pcnt as u32) | (hasRest << 8) | varBit, tok: lb, a: valueN, b: off)
    }

    private fun parseLetOrVariable(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>,
        isVariable: bool
    ) -> u32 {
        let _kw: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 37 {
            return AstStmtParser.parseDecompLet(src, tokens, mut ast, mut extra, mut st, varBit: isVariable ? 0x200 : 0)
        }
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        var typeNode: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, mut st)
            typeNode = AstExprParser.parseType(src, tokens, mut ast, mut st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 47 { let _eq: u32 = AstArena.bump(tokens, mut st) }
        let curV: u64 = AstArena.cur(tokens, st)
        if tokenKind(curV) == 9 {
            let swNode: u32 = AstStmtParser.parseSwitch(src, tokens, mut ast, mut extra, mut st)
            let kindSw: u32 = isVariable ? AstKind.variableStatement() : AstKind.letStatement()
            return AstArena.alloc(mut ast, mut st, kind: kindSw, aux: 2, tok: nameToken, a: typeNode, b: swNode)
        }
        if tokenKind(curV) == 25 && AstArena.tokenIsWord(src, curV, 0x6F64, len: 2) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let dcNode: u32 = AstStmtParser.parseDoCatch(src, tokens, mut ast, mut extra, mut st)
            let kindDc: u32 = isVariable ? AstKind.variableStatement() : AstKind.letStatement()
            return AstArena.alloc(mut ast, mut st, kind: kindDc, aux: 1, tok: nameToken, a: typeNode, b: dcNode)
        }
        let valueNode: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
        let kind: u32 = isVariable ? AstKind.variableStatement() : AstKind.letStatement()
        AstArena.alloc(mut ast, mut st, kind: kind, aux: 0, tok: nameToken, a: typeNode, b: valueNode)
    }

    private fun parseHeaderExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>
    ) -> u32 {
        let saved: u32 = st[5]
        st[5] = 1
        let e: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
        st[5] = saved
        e
    }

    private fun parseIf(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let ifToken: u32 = AstArena.bump(tokens, mut st)
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, mut ast, mut extra, mut st)
        let thenBlock: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        var elseNode: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 14 {
                elseNode = AstStmtParser.parseIf(src, tokens, mut ast, mut extra, mut st)
            } else {
                elseNode = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
            }
        }
        let pairOffset: u32 = st[2]
        AstArena.pushExtra(mut extra, mut st, thenBlock)
        AstArena.pushExtra(mut extra, mut st, elseNode)
        AstArena.alloc(mut ast, mut st, kind: AstKind.ifStatement(), aux: 0, tok: ifToken, a: cond, b: pairOffset)
    }

    private fun parseCaseArm(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let cToken: u32 = AstArena.bump(tokens, mut st)
        var pats: Span<u32> = Span<u32>(stack: 32)
        var patternN: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let p: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            if patternN < pats.count {
                pats[patternN] = p
                patternN = patternN +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _cm: u32 = AstArena.bump(tokens, mut st) }
        }
        let patternOffset: u32 = AstArena.commitList(mut extra, mut st, pats, count: patternN)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        AstArena.alloc(mut ast, mut st, kind: AstKind.caseArm(), aux: patternN as u32, tok: cToken, a: patternOffset, b: body)
    }

    private fun parseSwitch(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let swToken: u32 = AstArena.bump(tokens, mut st)
        let scrut: u32 = AstStmtParser.parseHeaderExpr(src, tokens, mut ast, mut extra, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        var arms: Span<u32> = Span<u32>(stack: 64)
        var armN: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 8 {
                let arm: u32 = AstStmtParser.parseCaseArm(src, tokens, mut ast, mut extra, mut st)
                if armN < arms.count {
                    arms[armN] = arm
                    armN = armN +% 1
                }
            } else if k == 10 {
                let dToken: u32 = AstArena.bump(tokens, mut st)
                let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
                let arm: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.caseArm(), aux: 0, tok: dToken, a: 0, b: body)
                if armN < arms.count {
                    arms[armN] = arm
                    armN = armN +% 1
                }
            } else {
                let _sk: u32 = AstArena.bump(tokens, mut st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commitList(mut extra, mut st, arms, count: armN)
        AstArena.alloc(mut ast, mut st, kind: AstKind.switchStatement(), aux: armN as u32, tok: swToken, a: scrut, b: off)
    }

    private fun skipUntilLbrace(_ tokens: Span<u64>, mut st: Span<u32>) {
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let _c: u32 = AstArena.bump(tokens, mut st)
        }
    }

    private fun skipLoopClausesHasLimit(_ src: Span<u8>, _ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        var hasLimit: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74696D696C, len: 5) { hasLimit = 1 }
            let _sk: u32 = AstArena.bump(tokens, mut st)
        }
        hasLimit
    }

    private fun parseFor(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let _fk: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 20 {
            let ivarToken: u32 = AstArena.bump(tokens, mut st)
            let _in: u32 = AstArena.bump(tokens, mut st)
            let lo: u32 = AstStmtParser.parseHeaderExpr(src, tokens, mut ast, mut extra, mut st)
            let dk: u8 = tokenKind(AstArena.cur(tokens, st))
            if dk != 76 && dk != 77 {
                AstStmtParser.skipUntilLbrace(tokens, mut st)
                let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
                return AstArena.alloc(mut ast, mut st, kind: AstKind.forIn(), aux: 0, tok: ivarToken, a: lo, b: body)
            }
            let isIncl: u32 = dk == 77 ? 1 : 0
            let _dots: u32 = AstArena.bump(tokens, mut st)
            let hi: u32 = AstStmtParser.parseHeaderExpr(src, tokens, mut ast, mut extra, mut st)
            AstStmtParser.skipUntilLbrace(tokens, mut st)
            let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
            let off: u32 = st[2]
            AstArena.pushExtra(mut extra, mut st, lo)
            AstArena.pushExtra(mut extra, mut st, hi)
            return AstArena.alloc(
                mut ast, mut st, kind: AstKind.forRange(), aux: isIncl, tok: ivarToken, a: off, b: body
            )
        }
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, mut ast, mut extra, mut st)
        let hasLimit: u32 = AstStmtParser.skipLoopClausesHasLimit(src, tokens, mut st)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        AstArena.alloc(mut ast, mut st, kind: AstKind.forCondition(), aux: hasLimit, tok: 0, a: cond, b: body)
    }

    private fun parseReturn(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let rt: u32 = AstArena.bump(tokens, mut st)
        let next: u64 = AstArena.cur(tokens, st)
        let nk: u8 = tokenKind(next)
        let val: u32 = (nk != 34 && nk != 40 && nk != 0 && !tokenNewline(next)) ? AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st) : 0
        AstArena.alloc(mut ast, mut st, kind: AstKind.returnStatement(), aux: 0, tok: rt, a: val, b: 0)
    }

    private fun parseDoCatch(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let _dk: u32 = AstArena.bump(tokens, mut st)
        let tryBlock: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        var errorToken: u32 = 0
        var catchBlock: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6863746163, len: 5) {
            let _ck: u32 = AstArena.bump(tokens, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 25 { errorToken = AstArena.bump(tokens, mut st) +% 1 }
            catchBlock = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        }
        AstArena.alloc(mut ast, mut st, kind: AstKind.doCatchStatement(), aux: 0, tok: errorToken, a: tryBlock, b: catchBlock)
    }

    private fun blockExitsScope(_ ast: Span<u32>, _ extra: Span<u32>, _ blk: u32) -> bool {
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let cnt: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            let sk: u32 = AstArena.nodeKind(ast, extra[off +% i])
            if sk == AstKind.returnStatement() || sk == AstKind.throwStatement()
                || sk == AstKind.breakStatement() || sk == AstKind.continueStatement() { return true }
        }
        false
    }

    private fun parseGuardStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>
    ) -> u32 {
        let gTok: u32 = AstArena.bump(tokens, mut st)
        let cond: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
        let negCond: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.unary(), aux: 71, tok: gTok, a: cond, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 15 { let _el: u32 = AstArena.bump(tokens, mut st) }
        let elseBlock: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        if !AstStmtParser.blockExitsScope(ast, extra, elseBlock) && st.count > 3 { st[3] = st[3] +% 1 }
        let pairOffset: u32 = st[2]
        AstArena.pushExtra(mut extra, mut st, elseBlock)
        AstArena.pushExtra(mut extra, mut st, 0)
        AstArena.alloc(mut ast, mut st, kind: AstKind.ifStatement(), aux: 0, tok: gTok, a: negCond, b: pairOffset)
    }

    private fun parseWhileStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>
    ) -> u32 {
        let _wk: u32 = AstArena.bump(tokens, mut st)
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, mut ast, mut extra, mut st)
        let hasLimit: u32 = AstStmtParser.skipLoopClausesHasLimit(src, tokens, mut st)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        AstArena.alloc(mut ast, mut st, kind: AstKind.forCondition(), aux: hasLimit, tok: 0, a: cond, b: body)
    }

    private fun parseKeywordStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, _ t: u64
    ) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x6472617567, len: 5) { return AstStmtParser.parseGuardStatement(src, tokens, mut ast, mut extra, mut st) }
        if AstArena.tokenIsWord(src, t, 0x656C696877, len: 5) { return AstStmtParser.parseWhileStatement(src, tokens, mut ast, mut extra, mut st) }
        if AstArena.tokenIsWord(src, t, 0x6B61657262, len: 5) {
            return AstArena.alloc(mut ast, mut st, kind: AstKind.breakStatement(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0)
        }
        if AstArena.tokenIsWord(src, t, 0x65756E69746E6F63, len: 8) {
            return AstArena.alloc(mut ast, mut st, kind: AstKind.continueStatement(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0)
        }
        if AstArena.tokenIsWord(src, t, 0x776F726874, len: 5) {
            let tt: u32 = AstArena.bump(tokens, mut st)
            let val: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.throwStatement(), aux: 0, tok: tt, a: val, b: 0)
        }
        if AstArena.tokenIsWord(src, t, 0x6F64, len: 2) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            return AstStmtParser.parseDoCatch(src, tokens, mut ast, mut extra, mut st)
        }
        0
    }

    private fun parseStatement(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let t: u64 = AstArena.cur(tokens, st)
        let k: u8 = tokenKind(t)
        switch k {
            case 11 { return AstStmtParser.parseLetOrVariable(src, tokens, mut ast, mut extra, mut st, isVariable: false) }
            case 12 { return AstStmtParser.parseLetOrVariable(src, tokens, mut ast, mut extra, mut st, isVariable: true) }
            case 14 { return AstStmtParser.parseIf(src, tokens, mut ast, mut extra, mut st) }
            case 9  { return AstStmtParser.parseSwitch(src, tokens, mut ast, mut extra, mut st) }
            case 16 { return AstStmtParser.parseFor(src, tokens, mut ast, mut extra, mut st) }
            case 17 { return AstStmtParser.parseReturn(src, tokens, mut ast, mut extra, mut st) }
            case 18 {
                let dt: u32 = AstArena.bump(tokens, mut st)
                var onErr: u32 = 0
                if tokenKind(AstArena.cur(tokens, st)) == 35 {
                    let _lp: u32 = AstArena.bump(tokens, mut st)
                    onErr = 1
                    for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 8 { let _x: u32 = AstArena.bump(tokens, mut st) }
                    if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
                }
                let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
                return AstArena.alloc(mut ast, mut st, kind: AstKind.deferStatement(), aux: onErr, tok: dt, a: body, b: 0)
            }
            default {}
        }
        let keywordS: u32 = AstStmtParser.parseKeywordStatement(src, tokens, mut ast, mut extra, mut st, t)
        if keywordS != 0 { return keywordS }
        let lhs: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
        let ak: u8 = tokenKind(AstArena.cur(tokens, st))
        if AstStmtParser.isAssignKind(ak) {
            let op_tok: u32 = AstArena.bump(tokens, mut st)
            let rhs: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.assignStatement(), aux: ak as u32, tok: op_tok, a: lhs, b: rhs)
        }
        AstArena.alloc(mut ast, mut st, kind: AstKind.expressionStatement(), aux: 0, tok: 0, a: lhs, b: 0)
    }

    /// Parses a `{ stmt* }` block into an `AstKind.block()` node.
    pub fun parseBlock(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let lbToken: u32 = AstArena.bump(tokens, mut st)
        var stmts: Span<u32> = Span<u32>(stack: 128)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            AstStmtParser.skipSemis(tokens, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 34 || tokenKind(AstArena.cur(tokens, st)) == 0 { break }
            let before: u32 = st[0]
            let s: u32 = AstStmtParser.parseStatement(src, tokens, mut ast, mut extra, mut st)
            if n < stmts.count && s != 0 {
                stmts[n] = s
                n = n +% 1
            }
            AstStmtParser.skipSemis(tokens, mut st)
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commitList(mut extra, mut st, stmts, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.block(), aux: n as u32, tok: lbToken, a: off, b: n as u32)
    }
}
