/// `al` statement & block AST builder (SH1).
///
/// Parses `let`, `var`, assignments (`=`, `+=`, `-=`, `*=`, `|=`, `&=`, `^=`), `if`/`else`,
/// `switch`/`case`/`default`, `for i in a..b`, `for cond [invariant ...] [limit ...]`,
/// `return`, `break`, `continue`, and expression statements into the flat SoA `AstArena`.
proven mod compiler.ast.parse_stmt

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.parser.cursor

/// Statement & block parser populating the flat SoA `AstArena`.
pub struct AstStmtParser {
    private static fun rejectSemis(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) == 40 {
            AstArena.fail(&st)
            while tokenKind(AstArena.cur(tokens, st)) == 40 limit 64 { let _s: u32 = AstArena.bump(tokens, &st) }
        }
    }
    private static fun isAssignKind(_ k: u8) -> bool { k == 47 || (k >= 79 && k <= 84) || (k >= 92 && k <= 96) }
    private static fun parseDecompCloseKind(_ tokens: Span<u64>, openTok: u32) -> u8 {
        ((openTok as usize) < tokens.count && tokenKind(tokens[openTok as usize]) == 35) ? 36 : 38
    }
    /// Parses `let (a, b, ..rest) = value` / `var [...] = value`; aux: name count, bit 8 rest, bit 9 `var`.
    private static fun parseDecompLet(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, varBit: u32
    ) -> u32 {
        let lb: u32 = AstArena.bump(tokens, &st)
        let closeKind: u8 = AstStmtParser.parseDecompCloseKind(tokens, openTok: lb)
        var names = Span<u32>(stack: 16)
        var pcnt: usize = 0
        var hasRest: u32 = 0
        var restToken: u32 = 0
        while tokenKind(AstArena.cur(tokens, st)) != closeKind && tokenKind(AstArena.cur(tokens, st)) != 0 limit 16 {
            if tokenKind(AstArena.cur(tokens, st)) == 76 && tokenKind(AstArena.peek(tokens, st, 1)) == 42 {
                let _dd: u32 = AstArena.bump(tokens, &st)
                let _d: u32 = AstArena.bump(tokens, &st)
                restToken = AstArena.bump(tokens, &st)
                hasRest = 1
            } else {
                let nt: u32 = AstArena.bump(tokens, &st)
                if pcnt < names.count {
                    names[pcnt] = nt
                    pcnt +%= 1
                }
            }
            if tokenKind(AstArena.cur(tokens, st)) != 39 {
                break
            }
            let _c: u32 = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == closeKind {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, &st)
        }
        let valueN: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        if hasRest != 0 && pcnt < names.count {
            names[pcnt] = restToken
        }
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
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, &st)
            typeNode = AstExprParser.parseType(src, tokens, &ast, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, &st)
            return AstStmtParser.parseLetExprRhs(src, tokens, &ast, &extra, &st, isVariable: isVariable, isAsync: isAsync, nameToken: nameToken, typeNode: typeNode)
        }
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
    private static fun parseEqHeaderExpr(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _eq: u32 = AstArena.bump(tokens, &st)
        AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
    }
    private static fun parseIf(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let ifToken: u32 = AstArena.bump(tokens, &st)
        var ifAux: u32 = 0
        var bindTok: u32 = ifToken
        var cond: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 11 {
            let _lk: u32 = AstArena.bump(tokens, &st)
            bindTok = AstArena.bump(tokens, &st)
            cond = tokenKind(AstArena.cur(tokens, st)) == 47
                ? AstStmtParser.parseEqHeaderExpr(src, tokens, &ast, &extra, &st)
                : AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: bindTok, a: 0, b: 0)
            ifAux = 1
        } else { cond = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st) }
        let thenBlock: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        var elseNode: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, &st)
            elseNode = tokenKind(AstArena.cur(tokens, st)) == 14
                ? AstStmtParser.parseIf(src, tokens, &ast, &extra, &st)
                : AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        }
        let pairOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, thenBlock)
        AstArena.pushExtra(&extra, &st, elseNode)
        AstArena.alloc(&ast, &st, kind: AstKind.ifStatement, aux: ifAux, tok: bindTok, a: cond, b: pairOffset)
    }
    private static fun parseGuardLet(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _gk: u32 = AstArena.bump(tokens, &st)
        let _lk: u32 = AstArena.bump(tokens, &st)
        let bindTok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, &st)
            let _ty: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        }
        let optExpr: u32 = tokenKind(AstArena.cur(tokens, st)) == 47
            ? AstStmtParser.parseEqHeaderExpr(src, tokens, &ast, &extra, &st)
            : AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: bindTok, a: 0, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 15 { let _el: u32 = AstArena.bump(tokens, &st) }
        let elseBlock: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        if !AstTypeParser.blockExitsScope(ast, extra, elseBlock) && st.count > 3 { st[3] +%= 1 }
        let pairOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, elseBlock)
        AstArena.alloc(&ast, &st, kind: AstKind.ifStatement, aux: 2, tok: bindTok, a: optExpr, b: pairOffset)
    }
    private static fun parseCaseArm(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let cToken: u32 = AstArena.bump(tokens, &st)
        var pats = Span<u32>(stack: 32)
        var patternN: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 14 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let p: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
            if patternN < pats.count {
                pats[patternN] = p
                patternN +%= 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 {
                let _cm: u32 = AstArena.bump(tokens, &st)
            }
        }
        var guardExpr: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 14 {
            let _ik: u32 = AstArena.bump(tokens, &st)
            guardExpr = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        }
        let patternOffset: u32 = AstArena.commitList(&extra, &st, pats, count: patternN)
        if guardExpr != 0 {
            AstArena.pushExtra(&extra, &st, guardExpr)
        }
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.caseArm, aux: (patternN as u32) | (guardExpr != 0 ? 0x100 : 0), tok: cToken, a: patternOffset, b: body)
    }
    private static fun parseSwitch(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let swToken: u32 = AstArena.bump(tokens, &st)
        let scrut: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, &st)
        }
        var arms = Span<u32>(stack: 256)
        var armN: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 8 {
                let arm: u32 = AstStmtParser.parseCaseArm(src, tokens, &ast, &extra, &st)
                if armN < arms.count {
                    arms[armN] = arm
                    armN +%= 1
                }
            } else if k == 10 {
                let dToken: u32 = AstArena.bump(tokens, &st)
                let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
                let arm: u32 = AstArena.alloc(&ast, &st, kind: AstKind.caseArm, aux: 0, tok: dToken, a: 0, b: body)
                if armN < arms.count {
                    arms[armN] = arm
                    armN +%= 1
                }
            } else {
                let _sk: u32 = AstArena.bump(tokens, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        let off: u32 = AstArena.commitList(&extra, &st, arms, count: armN)
        AstArena.alloc(&ast, &st, kind: AstKind.switchStatement, aux: armN as u32, tok: swToken, a: scrut, b: off)
    }
    private static fun skipUntilLbrace(_ tokens: Span<u64>, st: inout Span<u32>) {
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 { let _c: u32 = AstArena.bump(tokens, &st) }
    }
    private static fun parseForInvariant(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var invExpr: u32 = 0
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            if AstArena.tokenMatches(src, AstArena.cur(tokens, st), b"invariant") {
                let _ik: u32 = AstArena.bump(tokens, &st)
                invExpr = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
            } else { let _sk: u32 = AstArena.bump(tokens, &st) }
        }
        invExpr
    }

    private static fun parseFor(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let fk: u32 = AstArena.bump(tokens, &st)
        var isAwait: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x7469617761, len: 5) {
            let _aw: u32 = AstArena.bump(tokens, &st)
            isAwait = 1
        }
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 20 {
            let ivarToken: u32 = AstArena.bump(tokens, &st)
            let _in: u32 = AstArena.bump(tokens, &st)
            let lo: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
            let dk: u8 = tokenKind(AstArena.cur(tokens, st))
            if dk != 76 && dk != 77 {
                AstStmtParser.skipUntilLbrace(tokens, &st)
                let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
                return AstArena.alloc(&ast, &st, kind: AstKind.forIn, aux: isAwait, tok: ivarToken, a: lo, b: body)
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
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.forCondition, aux: hasLimit, tok: fk, a: cond, b: body)
    }

    private static fun parseReturn(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let rt: u32 = AstArena.bump(tokens, &st)
        let next: u64 = AstArena.cur(tokens, st)
        let nk: u8 = tokenKind(next)
        let val: u32 = (nk != 34 && nk != 40 && nk != 0 && !tokenNewline(next)) ? AstExprParser.parseExpression(src, tokens, &ast, &extra, &st) : 0
        AstArena.alloc(&ast, &st, kind: AstKind.returnStatement, aux: 0, tok: rt, a: val, b: 0)
    }

    private static fun parseDoCatch(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _dk: u32 = AstArena.bump(tokens, &st)
        let tryBlock: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        var errorToken: u32 = 0
        var catchBlock: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6863746163, len: 5) {
            let _ck: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 25 {
                errorToken = AstArena.bump(tokens, &st) +% 1
            }
            catchBlock = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        }
        AstArena.alloc(&ast, &st, kind: AstKind.doCatchStatement, aux: 0, tok: errorToken, a: tryBlock, b: catchBlock)
    }

    private static fun parseGuardStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        if tokenKind(AstArena.peek(tokens, st, 1)) == 11 {
            return AstStmtParser.parseGuardLet(src, tokens, &ast, &extra, &st)
        }
        let gTok: u32 = AstArena.bump(tokens, &st)
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        let negCond: u32 = AstArena.alloc(&ast, &st, kind: AstKind.unary, aux: 71, tok: gTok, a: cond, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, &st)
        }
        let elseBlock: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        if !AstTypeParser.blockExitsScope(ast, extra, elseBlock) && st.count > 3 {
            st[3] +%= 1
        }
        let pairOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, elseBlock)
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.alloc(&ast, &st, kind: AstKind.ifStatement, aux: 0, tok: gTok, a: negCond, b: pairOffset)
    }

    private static fun parseWhileLet(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, wk: u32
    ) -> u32 {
        let _lk: u32 = AstArena.bump(tokens, &st)
        let bindTok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, &st)
            let _ty: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        }
        let optExpr: u32 = tokenKind(AstArena.cur(tokens, st)) == 47
            ? AstStmtParser.parseEqHeaderExpr(src, tokens, &ast, &extra, &st)
            : AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: bindTok, a: 0, b: 0)
        let hasLimit: u32 = AstTypeParser.skipLoopClausesHasLimit(src, tokens, &st)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        let brkN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.breakStatement, aux: 0, tok: wk, a: 0, b: 0)
        let brkOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, brkN)
        let brkBlk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 1, tok: wk, a: brkOff, b: 1)
        let pairOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, brkBlk)
        let guardN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ifStatement, aux: 2, tok: bindTok, a: optExpr, b: pairOff)
        let bOff = AstArena.nodeA(ast, body) as usize
        let bCnt = AstArena.nodeB(ast, body) as usize
        var stmts = Span<u32>(stack: 129)
        stmts[0] = guardN
        var n: usize = 1
        for i in 0..bCnt {
            if bOff +% i < extra.count && n < stmts.count {
                stmts[n] = extra[bOff +% i]
                n +%= 1
            }
        }
        let wrapOff: u32 = AstArena.commitList(&extra, &st, stmts, count: n)
        let wrapBlk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block, aux: n as u32, tok: wk, a: wrapOff, b: n as u32)
        let trueN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.boolLiteral, aux: 1, tok: wk, a: 0, b: 0)
        AstArena.alloc(&ast, &st, kind: AstKind.forCondition, aux: hasLimit, tok: wk, a: trueN, b: wrapBlk)
    }

    private static fun parseWhileStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let wk: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 11 {
            return AstStmtParser.parseWhileLet(src, tokens, &ast, &extra, &st, wk: wk)
        }
        let cond: u32 = AstStmtParser.parseHeaderExpr(src, tokens, &ast, &extra, &st)
        let hasLimit: u32 = AstTypeParser.skipLoopClausesHasLimit(src, tokens, &st)
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.forCondition, aux: hasLimit, tok: wk, a: cond, b: body)
    }

    private static fun parseBlockKeywordStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, t: u64
    ) -> u32 {
        if tokenKind(AstArena.peek(tokens, st, 1)) != 33 { return 0 }
        if AstArena.tokenIsWord(src, t, 0x6F64, len: 2) { return AstStmtParser.parseDoCatch(src, tokens, &ast, &extra, &st) }
        if AstArena.tokenIsWord(src, t, 0x6566_6173_6E75, len: 6) {
            let _uk: u32 = AstArena.bump(tokens, &st)
            let blk: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
            if blk != 0 && ((blk as usize) *% 4) < ast.count { ast[(blk as usize) *% 4] = AstArena.packHeader(AstKind.block, aux: 2) }
            return blk
        }
        if AstArena.tokenMatches(src, t, b"expectTrap") {
            let et: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.deferStatement, aux: 2, tok: et, a: AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st), b: 0)
        }
        0
    }

    private static fun isYieldStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, _ t: u64) -> bool {
        if !AstArena.tokenIsWord(src, t, 0x646C656979, len: 5) { return false }
        let nx: u64 = AstArena.peek(tokens, st, 1)
        let nk: u8 = tokenKind(nx)
        nk != 0 && !tokenNewline(nx) && nk != 47 && nk != 35 && nk != 37 && nk != 41 && nk != 39 && nk != 36 && nk != 34 && nk != 40
    }

    private static fun parseYieldStmt(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let yt: u32 = AstArena.bump(tokens, &st)
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74756D, len: 3) { AstArena.fail(&st) }
        let isMut: bool = tokenKind(AstArena.cur(tokens, st)) == 65
        if isMut { let _amp: u32 = AstArena.bump(tokens, &st) }
        AstArena.alloc(&ast, &st, kind: AstKind.returnStatement, aux: isMut ? 3 : 2, tok: yt, a: AstExprParser.parseExpression(src, tokens, &ast, &extra, &st), b: 0)
    }

    private static fun parseKeywordStatement(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, _ t: u64
    ) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x6472617567, len: 5) { return AstStmtParser.parseGuardStatement(src, tokens, &ast, &extra, &st) }
        if AstArena.tokenIsWord(src, t, 0x656C696877, len: 5) { return AstStmtParser.parseWhileStatement(src, tokens, &ast, &extra, &st) }
        if AstArena.tokenIsWord(src, t, 0x6B61657262, len: 5) { return AstArena.alloc(&ast, &st, kind: AstKind.breakStatement, aux: 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
        if AstArena.tokenIsWord(src, t, 0x65756E69746E6F63, len: 8) { return AstArena.alloc(&ast, &st, kind: AstKind.continueStatement, aux: 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
        if AstArena.tokenIsWord(src, t, 0x776F726874, len: 5) {
            let tt: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.throwStatement, aux: 0, tok: tt, a: AstExprParser.parseExpression(src, tokens, &ast, &extra, &st), b: 0)
        }
        if AstStmtParser.isYieldStart(src, tokens, st, t) { return AstStmtParser.parseYieldStmt(src, tokens, &ast, &extra, &st) }
        let blkS: u32 = AstStmtParser.parseBlockKeywordStmt(src, tokens, &ast, &extra, &st, t)
        if blkS != 0 { return blkS }
        if AstArena.tokenIsWord(src, t, 0x636E797361, len: 5) && tokenKind(AstArena.peek(tokens, st, 1)) == 11 {
            let _ak: u32 = AstArena.bump(tokens, &st)
            return AstStmtParser.parseLetOrVariable(src, tokens, &ast, &extra, &st, isVariable: false, isAsync: true)
        }
        0
    }

    private static fun parseDeferHeader(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, outErrTok: inout Span<u32>) -> u32 {
        var onErr: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
            onErr = 1
            while tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 8 {
                let _x: u32 = AstArena.bump(tokens, &st)
            }
            if tokenKind(AstArena.cur(tokens, st)) == 36 {
                let _rp: u32 = AstArena.bump(tokens, &st)
            }
        } else if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x726F7272655F6E6F, len: 8) {
            let _oe: u32 = AstArena.bump(tokens, &st)
            onErr = 1
        }
        if tokenKind(AstArena.cur(tokens, st)) == 33 && tokenKind(AstArena.peek(tokens, st, 1)) == 25 && tokenKind(AstArena.peek(tokens, st, 2)) == 20 {
            let _lb: u32 = AstArena.bump(tokens, &st)
            outErrTok[0] = AstArena.bump(tokens, &st)
            let _inKw: u32 = AstArena.bump(tokens, &st)
            return 1
        }
        onErr
    }

    private static fun parseStatement(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        while tokenKind(AstArena.cur(tokens, st)) == 32 limit 8 {
            let _af: u32 = AstParseExt.parseAttributeFlags(src, tokens, &st)
        }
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
        if keywordS != 0 {
            return keywordS
        }
        let lhs: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        let ak: u8 = tokenKind(AstArena.cur(tokens, st))
        if AstStmtParser.isAssignKind(ak) {
            let op_tok: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.assignStatement, aux: ak as u32, tok: op_tok, a: lhs, b: AstExprParser.parseExpression(src, tokens, &ast, &extra, &st))
        }
        AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement, aux: 0, tok: 0, a: lhs, b: 0)
    }

    private static fun parseBlockBody(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, lbToken: u32) -> u32 {
        var stmts = Span<u32>(stack: 128)
        var n: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            AstStmtParser.rejectSemis(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 34 || tokenKind(AstArena.cur(tokens, st)) == 0 { break }
            let before: u32 = st[0]
            let errBefore: u32 = AstArena.errorCount(st)
            let s: u32 = AstStmtParser.parseStatement(src, tokens, &ast, &extra, &st)
            if n < stmts.count && s != 0 { stmts[n] = s
                n +%= 1 }
            AstStmtParser.rejectSemis(tokens, &st)
            if AstArena.errorCount(st) > errBefore { AstArena.syncToStmtBoundary(tokens, &st) }
            else if st[0] == before { let _adv: u32 = AstArena.bump(tokens, &st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        } else if st.count > 3 && st[3] == 0 {
            st[3] = st[0] +% 1
        }
        let off: u32 = AstArena.commitList(&extra, &st, stmts, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.block, aux: n as u32, tok: lbToken, a: off, b: n as u32)
    }

    /// Parses a `{ stmt* }` block into an `AstKind.block` node.
    pub static fun parseBlock(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        AstStmtParser.parseBlockBody(src, tokens, &ast, &extra, &st, lbToken: AstArena.bump(tokens, &st))
    }
}
