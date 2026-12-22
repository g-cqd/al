/// Pure-`al` recursive-descent type & Pratt expression AST builder (SH1).
///
/// Parses the full expression & type grammar used across `bootstrap/`:
/// - Types: primitives, `Span<T>`, generic `Named<T>`
/// - Primary: int/bool/str/char literals, identifiers, `(expr)`, `Type { field: val }`
/// - Postfix: calls with labeled/mut args, indexing `a[i]`, member `a.b`, casts `x as T`
/// - Unary: `-`, `!`, `~`; Binary: full precedence + adjacent `<<`/`>>`; Ternary `c ? t : e`
mod compiler.ast.parse_expr

use compiler.ast.parse_type

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_ext
use compiler.ast.parse_family1
use compiler.parser.cursor

/// Expression & type parser populating the flat SoA `AstArena`.
pub struct AstExprParser {
    pub static fun op_shl() -> u32 { AstTypeParser.op_shl() }
    pub static fun op_shr() -> u32 { AstTypeParser.op_shr() }
    pub static fun parseType(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        AstTypeParser.parseType(src, tokens, &ast, &st)
    }

    private static fun parseCallArguments(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        var args = Span<u32>(stack: 32)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            var isMut: u32 = AstTypeParser.parseExclusiveArgPrefix(src, tokens, &st)
            var labelToken: u32 = 0
            if isMut == 0 && tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
                labelToken = AstArena.bump(tokens, &st) +% 1
                let _c: u32 = AstArena.bump(tokens, &st)
                isMut = AstTypeParser.parseExclusiveArgPrefix(src, tokens, &st)
            }
            let val: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            let argumentNode: u32 = AstArena.alloc(
                &ast, &st, kind: AstKind.callArgument(), aux: isMut, tok: labelToken, a: val, b: 0
            )
            if n < args.count {
                args[n] = argumentNode
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 {
                let _cm: u32 = AstArena.bump(tokens, &st)
                if tokenKind(AstArena.cur(tokens, st)) == 36 { break }
            } else {
                break
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 {
            let _rp: u32 = AstArena.bump(tokens, &st)
        }
        let trailingArg: u32 = AstTypeParser.tryParseTrailingNoop(tokens, &ast, &st)
        if trailingArg != 0 && n < args.count {
            args[n] = trailingArg
            n = n +% 1
        }
        st[7] = n as u32
        AstArena.commitList(&extra, &st, args, count: n)
    }

    private static fun parseArrayLiteral(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let lb: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, &st) }
            return AstArena.alloc(&ast, &st, kind: AstKind.structLiteral(), aux: 0x8000, tok: lb, a: 0, b: 0)
        }
        var elems = Span<u32>(stack: 512)
        var n: usize = 0
        var isDict: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 38 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            var spreadBit: u32 = 0
            for tokenKind(AstArena.cur(tokens, st)) == 42 || tokenKind(AstArena.cur(tokens, st)) == 76 limit 4 {
                spreadBit = 0x8000_0000
                let _sp: u32 = AstArena.bump(tokens, &st)
            }
            let e: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if n < elems.count {
                elems[n] = e | spreadBit
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 41 {
                isDict = 0x8000
                let _c2: u32 = AstArena.bump(tokens, &st)
                let v: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
                if n < elems.count {
                    elems[n] = v
                    n = n +% 1
                }
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _c: u32 = AstArena.bump(tokens, &st) } else { break }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, &st) }
        let off: u32 = AstArena.commitList(&extra, &st, elems, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.structLiteral(), aux: isDict | (n as u32), tok: lb, a: off, b: n as u32)
    }

    private static fun parseIfExpr(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let ifTok: u32 = AstArena.bump(tokens, &st)
        let savedNT: u32 = st[5]
        st[5] = 1
        let cond: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        st[5] = savedNT
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, &st) }
        var thenVal: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: ifTok, a: 0, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 17 {
            let _rt0: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) != 34 { let _rv0: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st) }
        } else { thenVal = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st) }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) }
        var elseVal: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: ifTok, a: 0, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 14 {
                elseVal = AstExprParser.parseIfExpr(src, tokens, &ast, &extra, &st)
            } else {
                if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb2: u32 = AstArena.bump(tokens, &st) }
                if tokenKind(AstArena.cur(tokens, st)) == 17 {
                    let _rt: u32 = AstArena.bump(tokens, &st)
                    if tokenKind(AstArena.cur(tokens, st)) != 34 { let _rv: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st) }
                } else { elseVal = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st) }
                if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb2: u32 = AstArena.bump(tokens, &st) }
            }
        }
        let pair: u32 = st[2]
        AstArena.pushExtra(&extra, &st, thenVal)
        AstArena.pushExtra(&extra, &st, elseVal)
        AstArena.alloc(&ast, &st, kind: AstKind.ternary(), aux: 0, tok: ifTok, a: cond, b: pair)
    }

    private static fun parseFreestandingMacroExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let atTok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
            let args: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
            let argCount: u32 = st[7]
            if argCount >= 1 && (args as usize) < extra.count && (atTok as usize) < tokens.count {
                let firstArg: u32 = extra[args as usize]
                let innerVal: u32 = AstArena.nodeKind(ast, firstArg) == AstKind.callArgument() ? AstArena.nodeA(ast, firstArg) : firstArg
                let t: u64 = tokens[atTok as usize]
                if AstArena.tokenIsWord(src, t, 0x74636570786540, len: 7)
                    || AstArena.tokenIsWord(src, t, 0x6572697571657240, len: 8)
                    || AstArena.tokenIsWord(src, t, 0x6C727540, len: 4)
                { return innerVal }
            }
            return AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: argCount, tok: atTok, a: 0, b: args)
        }
        let isLine: bool = (atTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[atTok as usize], 0x656E696C40, len: 5)
        AstArena.alloc(&ast, &st, kind: isLine ? AstKind.intLiteral() : AstKind.stringLiteral(), aux: 0, tok: atTok, a: 0, b: 0)
    }

    private static fun parseExtendedPrimary(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, _ k: u8
    ) -> u32 {
        if k == 32 {
            return AstExprParser.parseFreestandingMacroExpr(src, tokens, &ast, &extra, &st)
        }
        if k == 42 {
            let dotTok: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 35 {
                let _lp: u32 = AstArena.bump(tokens, &st)
                let args: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
                return AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: st[7], tok: dotTok, a: 0, b: args)
            }
            return AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 1, tok: AstArena.bump(tokens, &st), a: 0, b: 0)
        }
        if k == 14 {
            return AstExprParser.parseIfExpr(src, tokens, &ast, &extra, &st)
        }
        if k == 33 {
            let lb: u32 = st[0]
            AstParseExt.skipBraced(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.closureExpression(), aux: 0, tok: lb, a: 0, b: 0)
        }
        if k == 9 {
            let kt: u32 = AstParseExt.skipControlExpr(tokens, &st, k)
            return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: Wire.unsupportedExpressionAux(), tok: kt, a: 0, b: 0)
        }
        AstArena.fail(&st)
        let _skip: u32 = AstArena.bump(tokens, &st)
        0
    }

    /// `intLiteral` aux marking an expression form the self-hosted compiler skips (closure literal, `if` / `switch` /
    /// `do` expression): the checker reports it and the emitter rejects it, so it is never lowered as a constant.
    private static fun parsePrimary(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        let k: u8 = tokenKind(cur)
        if k == 25 && AstArena.tokenIsWord(src, cur, 0x6F64, len: 2) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let dt: u32 = AstParseExt.skipDoCatchExpr(src, tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: Wire.unsupportedExpressionAux(), tok: dt, a: 0, b: 0)
        }
        // `unsafe { <expression> }` marks a trusted raw access for the Stage-0 gate; the self-hosted compiler treats it
        // as the wrapped expression (it has no effect checker). A multi-statement `unsafe` block is not supported here.
        if k == 25 && AstArena.tokenIsWord(src, cur, 0x6566_6173_6E75, len: 6) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let _kw: u32 = AstArena.bump(tokens, &st)
            let _lb: u32 = AstArena.bump(tokens, &st)
            let wrapped: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) } else {
                AstArena.fail(&st)
            }
            return wrapped
        }
        switch k {
            case 26 { return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 27 { return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 1, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 23, 24 { return AstArena.alloc(&ast, &st, kind: AstKind.boolLiteral(), aux: k == 23 ? 1 : 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 29, 30 { return AstArena.alloc(&ast, &st, kind: AstKind.stringLiteral(), aux: k == 30 ? 1 : 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 28 { return AstArena.alloc(&ast, &st, kind: AstKind.charLiteral(), aux: 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 25 { return AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 37 { return AstExprParser.parseArrayLiteral(src, tokens, &ast, &extra, &st) }
            case 35 { return AstExprParser.parseParenOrTuple(src, tokens, &ast, &extra, &st) }
            default { return AstExprParser.parseExtendedPrimary(src, tokens, &ast, &extra, &st, k) }
        }
        0
    }

    /// Parses `(expr)` or a tuple literal `(a, b)` / `(label: a, other: b)` into `AstKind.tupleLiteral()`.
    private static fun parseParenOrTuple(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let lp: u32 = AstArena.bump(tokens, &st)
        var hasLabel = false
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
            let _lbl: u32 = AstArena.bump(tokens, &st)
            let _cl: u32 = AstArena.bump(tokens, &st)
            hasLabel = true
        }
        let first: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 39 {
            if tokenKind(AstArena.cur(tokens, st)) == 36 {
                let _rp: u32 = AstArena.bump(tokens, &st)
            }
            if hasLabel {
                AstArena.fail(&st)
                return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: Wire.unsupportedExpressionAux(), tok: lp, a: 0, b: 0)
            }
            return first
        }
        var elems = Span<u32>(stack: 16)
        elems[0] = first
        var cnt: usize = 1
        for tokenKind(AstArena.cur(tokens, st)) == 39 limit 16 {
            let _cm: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 36 {
                break
            }
            if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
                let _lbl2: u32 = AstArena.bump(tokens, &st)
                let _cl2: u32 = AstArena.bump(tokens, &st)
            }
            let next: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if cnt < elems.count {
                elems[cnt] = next
                cnt = cnt +% 1
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 {
            let _rp2: u32 = AstArena.bump(tokens, &st)
        }
        let off: u32 = AstArena.commitList(&extra, &st, elems, count: cnt)
        AstArena.alloc(&ast, &st, kind: AstKind.tupleLiteral(), aux: cnt as u32, tok: lp, a: off, b: 0)
    }

    private static fun parseIndexOrSlice(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, base: u32
    ) -> u32 {
        let lbToken: u32 = AstArena.bump(tokens, &st)
        let nk: u8 = tokenKind(AstArena.cur(tokens, st))
        if nk == 76 || nk == 77 {
            let inc: u32 = nk == 77 ? 1 : 0
            let _d: u32 = AstArena.bump(tokens, &st)
            let hi: u32 = tokenKind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 {
                let _rb: u32 = AstArena.bump(tokens, &st)
            }
            let off: u32 = st[2]
            AstArena.pushExtra(&extra, &st, 0)
            AstArena.pushExtra(&extra, &st, hi)
            return AstArena.alloc(&ast, &st, kind: AstKind.sliceExpression(), aux: inc, tok: lbToken, a: base, b: off)
        }
        let first: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        let dk: u8 = tokenKind(AstArena.cur(tokens, st))
        if dk == 76 || dk == 77 {
            let inc: u32 = dk == 77 ? 1 : 0
            let _d: u32 = AstArena.bump(tokens, &st)
            let hi: u32 = tokenKind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 {
                let _rb: u32 = AstArena.bump(tokens, &st)
            }
            let off: u32 = st[2]
            AstArena.pushExtra(&extra, &st, first)
            AstArena.pushExtra(&extra, &st, hi)
            return AstArena.alloc(&ast, &st, kind: AstKind.sliceExpression(), aux: inc, tok: lbToken, a: base, b: off)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        AstArena.alloc(&ast, &st, kind: AstKind.index(), aux: 0, tok: lbToken, a: base, b: first)
    }

    private static fun parseGenericPostfix(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, base: u32) -> u32 {
        let etok: u32 = st[0] +% 1
        AstParseExt.skipAngleList(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp2: u32 = AstArena.bump(tokens, &st)
            let argumentS2: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: st[7], tok: etok, a: base, b: argumentS2)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 42 {
            let _dot: u32 = AstArena.bump(tokens, &st)
            let mtok: u32 = AstArena.bump(tokens, &st)
            let mem: u32 = AstArena.alloc(&ast, &st, kind: AstKind.member(), aux: 0, tok: mtok, a: base, b: etok)
            if tokenKind(AstArena.cur(tokens, st)) == 35 {
                let _lp3: u32 = AstArena.bump(tokens, &st)
                let args3: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
                return AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: st[7], tok: etok, a: mem, b: args3)
            }
            return mem
        }
        base
    }

    private static fun parseBareTrailingCall(_ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, expr: u32, cur: u64) -> u32 {
        let ek: u32 = AstArena.nodeKind(ast, expr)
        if tokenNewline(cur) || st[5] != 0 || (ek != AstKind.ident() && ek != AstKind.member()) { return 0 }
        let trArg: u32 = AstTypeParser.tryParseTrailingNoop(tokens, &ast, &st)
        if trArg == 0 { return 0 }
        let argOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, trArg)
        AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: 1, tok: AstArena.nodeToken(ast, trArg), a: expr, b: argOff)
    }

    private static fun parsePostfixStep(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, expr: u32, cur: u64, k: u8) -> u32 {
        if k == 42 {
            let _dot: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.member(), aux: 0, tok: AstArena.bump(tokens, &st), a: expr, b: 0)
        }
        if k == 45 && AstParseExt.looksLikeGenericArgs(tokens, st) { return AstExprParser.parseGenericPostfix(src, tokens, &ast, &extra, &st, base: expr) }
        if k == 35 && !tokenNewline(cur) {
            let lpToken: u32 = AstArena.bump(tokens, &st)
            let argumentStart: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
            let calleeN: u32 = AstArena.nodeKind(ast, expr) == AstKind.structLiteral()
            ? AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: (AstArena.nodeAux(ast, expr) & 0x8000) != 0 ? 3 : 2, tok: AstArena.nodeToken(ast, expr), a: 0, b: 0)
            : expr
            return AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: st[7], tok: lpToken, a: calleeN, b: argumentStart)
        }
        if k == 33 { return AstExprParser.parseBareTrailingCall(tokens, &ast, &extra, &st, expr: expr, cur: cur) }
        if k == 37 { return AstExprParser.parseIndexOrSlice(src, tokens, &ast, &extra, &st, base: expr) }
        if k == 21 {
            let asToken: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.castExpression(), aux: 0, tok: asToken, a: expr, b: AstTypeParser.parseType(src, tokens, &ast, &st))
        }
        0
    }

    private static fun parsePostfix(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var expr: u32 = AstExprParser.parsePrimary(src, tokens, &ast, &extra, &st)
        for true limit 64 {
            let cur: u64 = AstArena.cur(tokens, st)
            let next: u32 = AstExprParser.parsePostfixStep(src, tokens, &ast, &extra, &st, expr: expr, cur: cur, k: tokenKind(cur))
            if next == 0 { break }
            expr = next
        }
        expr
    }

    private static fun parseUnary(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let currentT: u64 = AstArena.cur(tokens, st)
        if AstFamily1.isPrefixPassthrough(src, tokens, st) {
            let tt: u32 = AstArena.bump(tokens, &st)
            let sub: u32 = AstExprParser.parseUnary(src, tokens, &ast, &extra, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.tryExpression(), aux: 0, tok: tt, a: sub, b: 0)
        }
        let k: u8 = tokenKind(currentT)
        if k == 53 || k == 54 || k == 71 || k == 70 {
            let opTok: u32 = AstArena.bump(tokens, &st)
            let sub: u32 = AstExprParser.parseUnary(src, tokens, &ast, &extra, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.unary(), aux: k as u32, tok: opTok, a: sub, b: 0)
        }
        AstExprParser.parsePostfix(src, tokens, &ast, &extra, &st)
    }

    private static fun popPendingBinops(
        ast: inout Span<u32>, st: inout Span<u32>, _ valStack: Span<u32>, _ opStack: Span<u32>,
        _ tokStack: Span<u32>, _ precStack: Span<u32>, spBox: inout Span<u64>, minPrec: u32, lhsIn: u32
    ) -> u32 {
        var lhs: u32 = lhsIn
        var sp = spBox[0] as usize
        for sp > 0 && precStack[sp -% 1] >= minPrec limit 64 {
            sp = sp -% 1
            lhs = AstArena.alloc(&ast, &st, kind: AstKind.binary(), aux: opStack[sp], tok: tokStack[sp], a: valStack[sp], b: lhs)
        }
        spBox[0] = sp as u64
        lhs
    }

    /// Returns `true` when `*` starts a new line AND is tightly attached to its operand (`*p = v`),
    /// so semicolon-free `al` parses it as a new dereference statement rather than binary multiply.
    private static fun isNewlinePrefixStar(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, op: u32) -> bool {
        let idx = st[0] as usize
        if op != 54 || idx == 0 || idx +% 1 >= tokens.count || !tokenAdjacent(tokens[idx +% 1]) {
            return false
        }
        let prevEnd: usize = tokenOffset(tokens[idx -% 1]) +% tokenLength(tokens[idx -% 1])
        let curOff: usize = tokenOffset(tokens[idx])
        if curOff > src.count || prevEnd >= curOff {
            return false
        }
        for i in prevEnd..curOff {
            if src[i] == 10 {
                return true
            }
        }
        false
    }

    /// Iterative (ZERO call-stack recursion) Pratt binary precedence parser over explicit stack frames.
    private static fun parseBinaryRight(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, minimumPrec: u32
    ) -> u32 {
        var valStack = Span<u32>(stack: 64)
        var opStack = Span<u32>(stack: 64)
        var tokStack = Span<u32>(stack: 64)
        var precStack = Span<u32>(stack: 64)
        var spBox = Span<u64>(stack: 1)
        spBox[0] = 0
        var lhs: u32 = AstExprParser.parseUnary(src, tokens, &ast, &extra, &st)
        for true limit 256 {
            let op: u32 = AstTypeParser.peekBinop(tokens, &st)
            let prec: u32 = AstTypeParser.binaryPrec(op)
            if prec == 0 || prec < minimumPrec || AstExprParser.isNewlinePrefixStar(src, tokens, st, op: op) {
                break
            }
            lhs = AstExprParser.popPendingBinops(&ast, &st, valStack, opStack, tokStack, precStack, &spBox, minPrec: prec, lhsIn: lhs)
            let width: u32 = st[6]
            let opTok: u32 = AstArena.bump(tokens, &st)
            if width == 2 {
                let _t2: u32 = AstArena.bump(tokens, &st)
            }
            let sp = spBox[0] as usize
            if sp < 64 {
                valStack[sp] = lhs
                opStack[sp] = op
                tokStack[sp] = opTok
                precStack[sp] = prec
                spBox[0] = (sp +% 1) as u64
            }
            lhs = AstExprParser.parseUnary(src, tokens, &ast, &extra, &st)
        }
        AstExprParser.popPendingBinops(&ast, &st, valStack, opStack, tokStack, precStack, &spBox, minPrec: 0, lhsIn: lhs)
    }

    /// Parses a full expression (binary precedence climbing + right-associative ternary `c ? t : e`).
    pub static fun parseExpression(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let cond: u32 = AstExprParser.parseBinaryRight(src, tokens, &ast, &extra, &st, minimumPrec: 1)
        if tokenKind(AstArena.cur(tokens, st)) == 44 {
            let qToken: u32 = AstArena.bump(tokens, &st)
            let thenE: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 41 {
                let _cl: u32 = AstArena.bump(tokens, &st)
            }
            let elseE: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            let pairOffset: u32 = st[2]
            AstArena.pushExtra(&extra, &st, thenE)
            AstArena.pushExtra(&extra, &st, elseE)
            return AstArena.alloc(&ast, &st, kind: AstKind.ternary(), aux: 0, tok: qToken, a: cond, b: pairOffset)
        }
        cond
    }
}
