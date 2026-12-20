// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` statement & block AST builder (SH1).
///
/// Parses `let`, `var`, assignments (`=`, `+=`, `-=`, `*=`, `|=`, `&=`, `^=`), `if`/`else`,
/// `switch`/`case`/`default`, `for i in a..b`, `for cond [invariant ...] [limit ...]`,
/// `return`, `break`, `continue`, and expression statements into the flat SoA `AstArena`.
mod bootstrap.ast.parse_stmt

use bootstrap.ast.arena
use bootstrap.ast.parse_expr
use bootstrap.parser.cursor

/// Statement & block parser populating the flat SoA `AstArena`.
pub struct AstStmtParser {
    private static fun rejectSemis(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) == 40 {
            AstArena.fail(inout st)
            for tokenKind(AstArena.cur(tokens, st)) == 40 limit 64 {
                let _s: u32 = AstArena.bump(tokens, inout st)
            }
        }
    }

    private static fun isAssignKind(_ k: u8) -> bool {
        k == 47 || (k >= 79 && k <= 84)
    }

    private static fun parseDecompCloseKind(_ tokens: Span<u64>, openTok: u32) -> u8 {
        if (openTok as usize) < tokens.count && tokenKind(tokens[openTok as usize]) == 35 {
            return 36
        }
        38
    }

    /// Parses `let (a, b, ..rest) = value` / `var [...] = value`; aux: name count, bit 8 rest, bit 9 `var`.
    private static fun parseDecompLet(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, varBit: u32
    ) -> u32 {
        let lb: u32 = AstArena.bump(tokens, inout st)
        let closeKind: u8 = AstStmtParser.parseDecompCloseKind(tokens, openTok: lb)
        var names: Span<u32> = Span<u32>(stack: 16)
        var pcnt: usize = 0
        var hasRest: u32 = 0
        var restToken: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != closeKind && tokenKind(AstArena.cur(tokens, st)) != 0 limit 16 {
            if tokenKind(AstArena.cur(tokens, st)) == 76 && tokenKind(AstArena.peek(tokens, st, 1)) == 42 {
                let _dd: u32 = AstArena.bump(tokens, inout st)
                let _d: u32 = AstArena.bump(tokens, inout st)
                restToken = AstArena.bump(tokens, inout st)
                hasRest = 1
            } else {
                let nt: u32 = AstArena.bump(tokens, inout st)
                if pcnt < names.count {
                    names[pcnt] = nt
                    pcnt = pcnt +% 1
                }
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _c: u32 = AstArena.bump(tokens, inout st) } else {
                break
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == closeKind {
            let _rb: u32 = AstArena.bump(tokens, inout st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, inout st)
        }
        let valueN: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        if hasRest != 0 && pcnt < names.count {
            names[pcnt] = restToken
        }
        let off: u32 = AstArena.commitList(inout extra, inout st, names, count: hasRest != 0 ? (pcnt +% 1) : pcnt)
        AstArena.alloc(inout ast, inout st, kind: AstKind.decompStatement(), aux: (pcnt as u32) | (hasRest << 8) | varBit, tok: lb, a: valueN, b: off)
    }

    private static fun isDecompOpen(_ tok: u64) -> bool {
        let k: u8 = tokenKind(tok)
        k == 37 || k == 35
    }

    private static fun parseLetOrVariable(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>,
        isVariable: bool
    ) -> u32 {
        let _kw: u32 = AstArena.bump(tokens, inout st)
        if AstStmtParser.isDecompOpen(AstArena.cur(tokens, st)) {
            return AstStmtParser.parseDecompLet(src, tokens, inout ast, inout extra, inout st, varBit: isVariable ? 0x200 : 0)
        }
        let nameToken: u32 = AstArena.bump(tokens, inout st)
        var typeNode: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, inout st)
            typeNode = AstExprParser.parseType(src, tokens, inout ast, inout st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, inout st)
        }
        let curV: u64 = AstArena.cur(tokens, st)
        if tokenKind(curV) == 9 {
            let swNode: u32 = AstStmtParser.parseSwitch(src, tokens, inout ast, inout extra, inout st)
            let kindSw: u32 = isVariable ? AstKind.variableStatement() : AstKind.letStatement()
            return AstArena.alloc(inout ast, inout st, kind: kindSw, aux: 2, tok: nameToken, a: typeNode, b: swNode)
        }
        if tokenKind(curV) == 25 && AstArena.tokenIsWord(src, curV, 0x6F64, len: 2) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let dcNode: u32 = AstStmtParser.parseDoCatch(src, tokens, inout ast, inout extra, inout st)
            let kindDc: u32 = isVariable ? AstKind.variableStatement() : AstKind.letStatement()
            return AstArena.alloc(inout ast, inout st, kind: kindDc, aux: 1, tok: nameToken, a: typeNode, b: dcNode)
        }
        let valueNode: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        let kind: u32 = isVariable ? AstKind.variableStatement() : AstKind.letStatement()
        AstArena.alloc(inout ast, inout st, kind: kind, aux: 0, tok: nameToken, a: typeNode, b: valueNode)
    }

    private static fun parseHeaderExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let saved: u32 = st[5]
        st[5] = 1
        let e: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        st[5] = saved
        e
    }

    private static fun parseIf(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let ifToken: u32 = AstArena.bump(tokens, inout st)
        var ifAux: u32 = 0
        var bindTok: u32 = ifToken
        var cond: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 11 {
            let _lk: u32 = AstArena.bump(tokens, inout st)
            bindTok = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 47 {
                let _eq: u32 = AstArena.bump(tokens, inout st)
            }
            cond = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
            ifAux = 1
        } else {
            cond = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
        }
        let thenBlock: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        var elseNode: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 14 {
                elseNode = AstStmtParser.parseIf(src, tokens, inout ast, inout extra, inout st)
            } else {
                elseNode = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
            }
        }
        let pairOffset: u32 = st[2]
        AstArena.pushExtra(inout extra, inout st, thenBlock)
        AstArena.pushExtra(inout extra, inout st, elseNode)
        AstArena.alloc(inout ast, inout st, kind: AstKind.ifStatement(), aux: ifAux, tok: bindTok, a: cond, b: pairOffset)
    }

    private static fun parseGuardLet(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let _gk: u32 = AstArena.bump(tokens, inout st)
        let _lk: u32 = AstArena.bump(tokens, inout st)
        let bindTok: u32 = AstArena.bump(tokens, inout st)
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, inout st)
        }
        let optExpr: u32 = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, inout st)
        }
        let elseBlock: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        if !AstStmtParser.blockExitsScope(ast, extra, elseBlock) && st.count > 3 {
            st[3] = st[3] +% 1
        }
        let pairOffset: u32 = st[2]
        AstArena.pushExtra(inout extra, inout st, 0)
        AstArena.pushExtra(inout extra, inout st, elseBlock)
        AstArena.alloc(inout ast, inout st, kind: AstKind.ifStatement(), aux: 2, tok: bindTok, a: optExpr, b: pairOffset)
    }

    private static fun parseCaseArm(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let cToken: u32 = AstArena.bump(tokens, inout st)
        var pats: Span<u32> = Span<u32>(stack: 32)
        var patternN: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let p: u32 = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
            if patternN < pats.count {
                pats[patternN] = p
                patternN = patternN +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 {
                let _cm: u32 = AstArena.bump(tokens, inout st)
            }
        }
        let patternOffset: u32 = AstArena.commitList(inout extra, inout st, pats, count: patternN)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        AstArena.alloc(inout ast, inout st, kind: AstKind.caseArm(), aux: patternN as u32, tok: cToken, a: patternOffset, b: body)
    }

    private static fun parseSwitch(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let swToken: u32 = AstArena.bump(tokens, inout st)
        let scrut: u32 = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, inout st)
        }
        var arms: Span<u32> = Span<u32>(stack: 64)
        var armN: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 8 {
                let arm: u32 = AstStmtParser.parseCaseArm(src, tokens, inout ast, inout extra, inout st)
                if armN < arms.count {
                    arms[armN] = arm
                    armN = armN +% 1
                }
            } else if k == 10 {
                let dToken: u32 = AstArena.bump(tokens, inout st)
                let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
                let arm: u32 = AstArena.alloc(inout ast, inout st, kind: AstKind.caseArm(), aux: 0, tok: dToken, a: 0, b: body)
                if armN < arms.count {
                    arms[armN] = arm
                    armN = armN +% 1
                }
            } else {
                let _sk: u32 = AstArena.bump(tokens, inout st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, inout st)
        }
        let off: u32 = AstArena.commitList(inout extra, inout st, arms, count: armN)
        AstArena.alloc(inout ast, inout st, kind: AstKind.switchStatement(), aux: armN as u32, tok: swToken, a: scrut, b: off)
    }

    private static fun skipUntilLbrace(_ tokens: Span<u64>, st: inout Span<u32>) {
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let _c: u32 = AstArena.bump(tokens, inout st)
        }
    }

    private static fun skipLoopClausesHasLimit(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var hasLimit: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74696D696C, len: 5) {
                hasLimit = 1
            }
            let _sk: u32 = AstArena.bump(tokens, inout st)
        }
        hasLimit
    }

    private static fun parseFor(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let _fk: u32 = AstArena.bump(tokens, inout st)
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 20 {
            let ivarToken: u32 = AstArena.bump(tokens, inout st)
            let _in: u32 = AstArena.bump(tokens, inout st)
            let lo: u32 = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
            let dk: u8 = tokenKind(AstArena.cur(tokens, st))
            if dk != 76 && dk != 77 {
                AstStmtParser.skipUntilLbrace(tokens, inout st)
                let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
                return AstArena.alloc(inout ast, inout st, kind: AstKind.forIn(), aux: 0, tok: ivarToken, a: lo, b: body)
            }
            let isIncl: u32 = dk == 77 ? 1 : 0
            let _dots: u32 = AstArena.bump(tokens, inout st)
            let hi: u32 = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
            AstStmtParser.skipUntilLbrace(tokens, inout st)
            let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
            let off: u32 = st[2]
            AstArena.pushExtra(inout extra, inout st, lo)
            AstArena.pushExtra(inout extra, inout st, hi)
            return AstArena.alloc(
                inout ast, inout st, kind: AstKind.forRange(), aux: isIncl, tok: ivarToken, a: off, b: body
            )
        }
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
        let hasLimit: u32 = AstStmtParser.skipLoopClausesHasLimit(src, tokens, inout st)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        AstArena.alloc(inout ast, inout st, kind: AstKind.forCondition(), aux: hasLimit, tok: 0, a: cond, b: body)
    }

    private static fun parseReturn(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let rt: u32 = AstArena.bump(tokens, inout st)
        let next: u64 = AstArena.cur(tokens, st)
        let nk: u8 = tokenKind(next)
        let val: u32 = (nk != 34 && nk != 40 && nk != 0 && !tokenNewline(next)) ? AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st) : 0
        AstArena.alloc(inout ast, inout st, kind: AstKind.returnStatement(), aux: 0, tok: rt, a: val, b: 0)
    }

    private static fun parseDoCatch(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _dk: u32 = AstArena.bump(tokens, inout st)
        let tryBlock: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        var errorToken: u32 = 0
        var catchBlock: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6863746163, len: 5) {
            let _ck: u32 = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 25 {
                errorToken = AstArena.bump(tokens, inout st) +% 1
            }
            catchBlock = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        }
        AstArena.alloc(inout ast, inout st, kind: AstKind.doCatchStatement(), aux: 0, tok: errorToken, a: tryBlock, b: catchBlock)
    }

    private static fun blockExitsScope(_ ast: Span<u32>, _ extra: Span<u32>, _ blk: u32) -> bool {
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let cnt: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            let sk: u32 = AstArena.nodeKind(ast, extra[off +% i])
            if sk == AstKind.returnStatement() || sk == AstKind.throwStatement()
                || sk == AstKind.breakStatement() || sk == AstKind.continueStatement() { return true }
        }
        false
    }

    private static fun parseGuardStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        if tokenKind(AstArena.peek(tokens, st, 1)) == 11 {
            return AstStmtParser.parseGuardLet(src, tokens, inout ast, inout extra, inout st)
        }
        let gTok: u32 = AstArena.bump(tokens, inout st)
        let cond: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        let negCond: u32 = AstArena.alloc(inout ast, inout st, kind: AstKind.unary(), aux: 71, tok: gTok, a: cond, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, inout st)
        }
        let elseBlock: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        if !AstStmtParser.blockExitsScope(ast, extra, elseBlock) && st.count > 3 {
            st[3] = st[3] +% 1
        }
        let pairOffset: u32 = st[2]
        AstArena.pushExtra(inout extra, inout st, elseBlock)
        AstArena.pushExtra(inout extra, inout st, 0)
        AstArena.alloc(inout ast, inout st, kind: AstKind.ifStatement(), aux: 0, tok: gTok, a: negCond, b: pairOffset)
    }

    private static fun parseWhileStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let _wk: u32 = AstArena.bump(tokens, inout st)
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, inout ast, inout extra, inout st)
        let hasLimit: u32 = AstStmtParser.skipLoopClausesHasLimit(src, tokens, inout st)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        AstArena.alloc(inout ast, inout st, kind: AstKind.forCondition(), aux: hasLimit, tok: 0, a: cond, b: body)
    }

    private static fun parseKeywordStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, _ t: u64
    ) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x6472617567, len: 5) {
            return AstStmtParser.parseGuardStatement(src, tokens, inout ast, inout extra, inout st)
        }
        if AstArena.tokenIsWord(src, t, 0x656C696877, len: 5) {
            return AstStmtParser.parseWhileStatement(src, tokens, inout ast, inout extra, inout st)
        }
        if AstArena.tokenIsWord(src, t, 0x6B61657262, len: 5) {
            return AstArena.alloc(inout ast, inout st, kind: AstKind.breakStatement(), aux: 0, tok: AstArena.bump(tokens, inout st), a: 0, b: 0)
        }
        if AstArena.tokenIsWord(src, t, 0x65756E69746E6F63, len: 8) {
            return AstArena.alloc(inout ast, inout st, kind: AstKind.continueStatement(), aux: 0, tok: AstArena.bump(tokens, inout st), a: 0, b: 0)
        }
        if AstArena.tokenIsWord(src, t, 0x776F726874, len: 5) {
            let tt: u32 = AstArena.bump(tokens, inout st)
            let val: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.throwStatement(), aux: 0, tok: tt, a: val, b: 0)
        }
        if AstArena.tokenIsWord(src, t, 0x6F64, len: 2) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            return AstStmtParser.parseDoCatch(src, tokens, inout ast, inout extra, inout st)
        }
        if AstArena.tokenIsWord(src, t, 0x6566_6173_6E75, len: 6) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let _uk: u32 = AstArena.bump(tokens, inout st)
            return AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
        }
        if AstArena.tokenIsWord(src, t, 0x636E797361, len: 5) && tokenKind(AstArena.peek(tokens, st, 1)) == 11 {
            let _ak: u32 = AstArena.bump(tokens, inout st)
            return AstStmtParser.parseLetOrVariable(src, tokens, inout ast, inout extra, inout st, isVariable: false)
        }
        0
    }

    private static fun parseStatement(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let t: u64 = AstArena.cur(tokens, st)
        let k: u8 = tokenKind(t)
        switch k {
            case 11 { return AstStmtParser.parseLetOrVariable(src, tokens, inout ast, inout extra, inout st, isVariable: false) }
            case 12 { return AstStmtParser.parseLetOrVariable(src, tokens, inout ast, inout extra, inout st, isVariable: true) }
            case 14 { return AstStmtParser.parseIf(src, tokens, inout ast, inout extra, inout st) }
            case 9 { return AstStmtParser.parseSwitch(src, tokens, inout ast, inout extra, inout st) }
            case 16 { return AstStmtParser.parseFor(src, tokens, inout ast, inout extra, inout st) }
            case 17 { return AstStmtParser.parseReturn(src, tokens, inout ast, inout extra, inout st) }
            case 18 {
                let dt: u32 = AstArena.bump(tokens, inout st)
                var onErr: u32 = 0
                if tokenKind(AstArena.cur(tokens, st)) == 35 {
                    let _lp: u32 = AstArena.bump(tokens, inout st)
                    onErr = 1
                    for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 8 {
                        let _x: u32 = AstArena.bump(tokens, inout st)
                    }
                    if tokenKind(AstArena.cur(tokens, st)) == 36 {
                        let _rp: u32 = AstArena.bump(tokens, inout st)
                    }
                }
                let body: u32 = AstStmtParser.parseBlock(src, tokens, inout ast, inout extra, inout st)
                return AstArena.alloc(inout ast, inout st, kind: AstKind.deferStatement(), aux: onErr, tok: dt, a: body, b: 0)
            }
            default {}
        }
        let keywordS: u32 = AstStmtParser.parseKeywordStatement(src, tokens, inout ast, inout extra, inout st, t)
        if keywordS != 0 {
            return keywordS
        }
        let lhs: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        let ak: u8 = tokenKind(AstArena.cur(tokens, st))
        if AstStmtParser.isAssignKind(ak) {
            let op_tok: u32 = AstArena.bump(tokens, inout st)
            let rhs: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.assignStatement(), aux: ak as u32, tok: op_tok, a: lhs, b: rhs)
        }
        AstArena.alloc(inout ast, inout st, kind: AstKind.expressionStatement(), aux: 0, tok: 0, a: lhs, b: 0)
    }

    /// Parses a `{ stmt* }` block into an `AstKind.block()` node.
    pub static fun parseBlock(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let lbToken: u32 = AstArena.bump(tokens, inout st)
        var stmts: Span<u32> = Span<u32>(stack: 128)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            AstStmtParser.rejectSemis(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 34 || tokenKind(AstArena.cur(tokens, st)) == 0 {
                break
            }
            let before: u32 = st[0]
            let s: u32 = AstStmtParser.parseStatement(src, tokens, inout ast, inout extra, inout st)
            if n < stmts.count && s != 0 {
                stmts[n] = s
                n = n +% 1
            }
            AstStmtParser.rejectSemis(tokens, inout st)
            if st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, inout st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, inout st)
        }
        let off: u32 = AstArena.commitList(inout extra, inout st, stmts, count: n)
        AstArena.alloc(inout ast, inout st, kind: AstKind.block(), aux: n as u32, tok: lbToken, a: off, b: n as u32)
    }
}
