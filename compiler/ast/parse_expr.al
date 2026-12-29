/// `al` recursive-descent type & Pratt expression AST builder (SH1).
///
/// Parses the full expression & type grammar used across `bootstrap/`:
/// - Types: primitives, `Span<T>`, generic `Named<T>`
/// - Primary: int/bool/str/char literals, identifiers, `(expr)`, `Type { field: val }`
/// - Postfix: calls with labeled/mut args, indexing `a[i]`, member `a.b`, casts `x as T`
/// - Unary: `-`, `!`, `~`; Binary: full precedence + adjacent `<<`/`>>`; Ternary `c ? t : e`
proven mod compiler.ast.parse_expr

use compiler.ast.parse_type

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_ext
use compiler.ast.parse_family1
use compiler.parser.cursor

/// Expression & type parser populating the flat SoA `AstArena`.
pub struct AstExprParser {
    pub static var opShl: u32 { AstTypeParser.opShl }
    pub static var opShr: u32 { AstTypeParser.opShr }
    pub static fun parseType(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        AstTypeParser.parseType(src, tokens, &ast, &st)
    }

    private static fun parseOneCallArg(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var isMut: u32 = AstTypeParser.parseExclusiveArgPrefix(src, tokens, &st)
        var labelToken: u32 = 0
        if isMut == 0 && tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
            labelToken = AstArena.bump(tokens, &st) +% 1
            let _c: u32 = AstArena.bump(tokens, &st)
            isMut = AstTypeParser.parseExclusiveArgPrefix(src, tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 11 && tokenKind(AstArena.peek(tokens, st, 1)) == 25 {
            let _lk: u32 = AstArena.bump(tokens, &st)
        }
        let val: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.callArgument, aux: isMut, tok: labelToken, a: val, b: 0)
    }

    private static fun parseTrailingClosureArg(_ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let trail: u64 = AstArena.cur(tokens, st)
        if st[5] != 0 || tokenNewline(trail) || tokenKind(trail) != 33 { return 0 }
        let lb: u32 = st[0]
        AstParseExt.skipBraced(tokens, &st)
        let clsVal: u32 = AstArena.alloc(&ast, &st, kind: AstKind.closureExpression, aux: 0, tok: lb, a: 0, b: 0)
        AstArena.alloc(&ast, &st, kind: AstKind.callArgument, aux: 0, tok: 0, a: clsVal, b: 0)
    }

    private static fun parseCallArguments(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var args = Span<u32>(stack: 128)
        var n: usize = 0
        let savedHeader: u32 = st[5]
        st[5] = 0
        while tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            let argumentNode: u32 = AstExprParser.parseOneCallArg(src, tokens, &ast, &extra, &st)
            if n < args.count {
                args[n] = argumentNode
                n +%= 1
            }
            if tokenKind(AstArena.cur(tokens, st)) != 39 { break }
            let _cm: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 36 { break }
        }
        st[5] = savedHeader
        if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, &st) }
        let trailingArg: u32 = AstExprParser.parseTrailingClosureArg(tokens, &ast, &st)
        if trailingArg != 0 && n < args.count {
            args[n] = trailingArg
            n +%= 1
        }
        st[7] = n as u32
        AstArena.commitList(&extra, &st, args, count: n)
    }

    private static fun parseArrayLiteral(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let lb: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, &st) }
            return AstArena.alloc(&ast, &st, kind: AstKind.structLiteral, aux: 0x8000, tok: lb, a: 0, b: 0)
        }
        var elems = Span<u32>(stack: 2048)
        var n: usize = 0
        var isDict: u32 = 0
        while tokenKind(AstArena.cur(tokens, st)) != 38 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 2048 {
            var spreadBit: u32 = 0
            while tokenKind(AstArena.cur(tokens, st)) == 42 || tokenKind(AstArena.cur(tokens, st)) == 76 limit 4 {
                spreadBit = 0x8000_0000
                let _sp: u32 = AstArena.bump(tokens, &st)
            }
            let e: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if n < elems.count {
                elems[n] = e | spreadBit
                n +%= 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 41 {
                isDict = 0x8000
                let _c2: u32 = AstArena.bump(tokens, &st)
                let v: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
                if n < elems.count {
                    elems[n] = v
                    n +%= 1
                }
            }
            if tokenKind(AstArena.cur(tokens, st)) != 39 { break }
            let _c: u32 = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, &st) }
        let off: u32 = AstArena.commitList(&extra, &st, elems, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.structLiteral, aux: isDict | (n as u32), tok: lb, a: off, b: n as u32)
    }

    private static fun parseIfBranchVal(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, ifTok: u32) -> u32 {
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, &st) }
        var val: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: ifTok, a: 0, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 17 {
            let _rt: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) != 34 { let _rv: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st) }
        } else { val = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st) }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) }
        val
    }

    private static fun parseIfExpr(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let ifTok: u32 = AstArena.bump(tokens, &st)
        let savedNT: u32 = st[5]
        st[5] = 1
        let cond: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        st[5] = savedNT
        let thenVal: u32 = AstExprParser.parseIfBranchVal(src, tokens, &ast, &extra, &st, ifTok: ifTok)
        var elseVal: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: ifTok, a: 0, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, &st)
            elseVal = tokenKind(AstArena.cur(tokens, st)) == 14 ? AstExprParser.parseIfExpr(src, tokens, &ast, &extra, &st) : AstExprParser.parseIfBranchVal(src, tokens, &ast, &extra, &st, ifTok: ifTok)
        }
        let pair: u32 = st[2]
        AstArena.pushExtra(&extra, &st, thenVal)
        AstArena.pushExtra(&extra, &st, elseVal)
        AstArena.alloc(&ast, &st, kind: AstKind.ternary, aux: 0, tok: ifTok, a: cond, b: pair)
    }

    private static fun parseFreestandingMacroExpr(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let atTok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
            let args: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
            let argCount: u32 = st[7]
            if argCount >= 1 && (args as usize) < extra.count && (atTok as usize) < tokens.count {
                let firstArg: u32 = extra[args as usize]
                let innerVal: u32 = AstArena.nodeKind(ast, firstArg) == AstKind.callArgument ? AstArena.nodeA(ast, firstArg) : firstArg
                let t: u64 = tokens[atTok as usize]
                if AstArena.tokenIsWord(src, t, 0x74636570786540, len: 7)
                    || AstArena.tokenIsWord(src, t, 0x6572697571657240, len: 8)
                    || AstArena.tokenIsWord(src, t, 0x6C727540, len: 4)
                { return innerVal }
            }
            return AstArena.alloc(&ast, &st, kind: AstKind.call, aux: argCount, tok: atTok, a: 0, b: args)
        }
        let isLine: bool = (atTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[atTok as usize], 0x656E696C40, len: 5)
        AstArena.alloc(&ast, &st, kind: isLine ? AstKind.intLiteral : AstKind.stringLiteral, aux: 0, tok: atTok, a: 0, b: 0)
    }

    private static fun parseExtendedPrimary(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, _ k: u8) -> u32 {
        if k == 32 { return AstExprParser.parseFreestandingMacroExpr(src, tokens, &ast, &extra, &st) }
        if k == 43 {
            let _hashTok: u32 = AstArena.bump(tokens, &st)
            return AstExprParser.parsePrimary(src, tokens, &ast, &extra, &st)
        }
        if k == 42 {
            let dotTok: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 35 {
                let _lp: u32 = AstArena.bump(tokens, &st)
                let args: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
                return AstArena.alloc(&ast, &st, kind: AstKind.call, aux: st[7], tok: dotTok, a: 0, b: args)
            }
            return AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 1, tok: AstArena.bump(tokens, &st), a: 0, b: 0)
        }
        if k == 14 { return AstExprParser.parseIfExpr(src, tokens, &ast, &extra, &st) }
        if k == 33 {
            let lb: u32 = st[0]
            AstParseExt.skipBraced(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.closureExpression, aux: 0, tok: lb, a: 0, b: 0)
        }
        if k == 9 {
            let kt: u32 = AstParseExt.skipControlExpr(tokens, &st, k)
            return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: Wire.unsupportedExpressionAux, tok: kt, a: 0, b: 0)
        }
        AstArena.fail(&st)
        let _skip: u32 = AstArena.bump(tokens, &st)
        0
    }

    /// `intLiteral` aux marking an expression form the self-hosted compiler skips (closure literal, `if` / `switch` /
    /// `do` expression): the checker reports it and the emitter rejects it, so it is never lowered as a constant.
    private static fun parsePrimary(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        let k: u8 = tokenKind(cur)
        if k == 25 && AstArena.tokenIsWord(src, cur, 0x6F64, len: 2) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let dt: u32 = AstParseExt.skipDoCatchExpr(src, tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: Wire.unsupportedExpressionAux, tok: dt, a: 0, b: 0)
        }
        // `unsafe { <expression> }` is preserved in the AST as `AstKind.unary` (`aux: 99`, `a: wrapped`) so
        // verifiers observe the unsafe boundary while LLVM/C11 emitters lower `op == 99` as a zero-cost pass-through.
        if k == 25 && AstArena.tokenIsWord(src, cur, 0x6566_6173_6E75, len: 6) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let kwTok: u32 = AstArena.bump(tokens, &st)
            let _lb: u32 = AstArena.bump(tokens, &st)
            let wrapped: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) } else { AstArena.fail(&st) }
            return AstArena.alloc(&ast, &st, kind: AstKind.unary, aux: 99, tok: kwTok, a: wrapped, b: 0)
        }
        switch k {
            case 26 { return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 27 { return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 1, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 23, 24 { return AstArena.alloc(&ast, &st, kind: AstKind.boolLiteral, aux: k == 23 ? 1 : 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 29, 30 { return AstArena.alloc(&ast, &st, kind: AstKind.stringLiteral, aux: k == 30 ? 1 : 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 28 { return AstArena.alloc(&ast, &st, kind: AstKind.charLiteral, aux: 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 25 { return AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 0, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 31 { return AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: 1, tok: AstArena.bump(tokens, &st), a: 0, b: 0) }
            case 37 { return AstExprParser.parseArrayLiteral(src, tokens, &ast, &extra, &st) }
            case 35 { return AstExprParser.parseParenOrTuple(src, tokens, &ast, &extra, &st) }
            default { return AstExprParser.parseExtendedPrimary(src, tokens, &ast, &extra, &st, k) }
        }
        0
    }

    /// Parses `(expr)` or a tuple literal `(a, b)` / `(label: a, other: b)` into `AstKind.tupleLiteral`.
    private static fun parseParenOrTuple(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let lp: u32 = AstArena.bump(tokens, &st)
        var hasLabel = false
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
            let _lbl: u32 = AstArena.bump(tokens, &st)
            let _cl: u32 = AstArena.bump(tokens, &st)
            hasLabel = true
        }
        let first: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 39 {
            if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, &st) }
            if hasLabel {
                AstArena.fail(&st)
                return AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: Wire.unsupportedExpressionAux, tok: lp, a: 0, b: 0)
            }
            return first
        }
        var elems = Span<u32>(stack: 128)
        elems[0] = first
        var cnt: usize = 1
        while tokenKind(AstArena.cur(tokens, st)) == 39 limit 128 {
            let _cm: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 36 { break }
            if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
                let _lbl2: u32 = AstArena.bump(tokens, &st)
                let _cl2: u32 = AstArena.bump(tokens, &st)
            }
            let next: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if cnt < elems.count {
                elems[cnt] = next
                cnt +%= 1
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp2: u32 = AstArena.bump(tokens, &st) }
        let off: u32 = AstArena.commitList(&extra, &st, elems, count: cnt)
        AstArena.alloc(&ast, &st, kind: AstKind.tupleLiteral, aux: cnt as u32, tok: lp, a: off, b: 0)
    }

    private static fun parseIndexOrSlice(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, base: u32) -> u32 {
        let lbToken: u32 = AstArena.bump(tokens, &st)
        AstParseExt.skipOptionalSubscriptLabel(tokens, &st)
        let nk: u8 = tokenKind(AstArena.cur(tokens, st))
        if nk == 76 || nk == 77 {
            let inc: u32 = nk == 77 ? 1 : 0
            let _d: u32 = AstArena.bump(tokens, &st)
            let hi: u32 = tokenKind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, &st) }
            let off: u32 = st[2]
            AstArena.pushExtra(&extra, &st, 0)
            AstArena.pushExtra(&extra, &st, hi)
            return AstArena.alloc(&ast, &st, kind: AstKind.sliceExpression, aux: inc, tok: lbToken, a: base, b: off)
        }
        let first: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        let dk: u8 = tokenKind(AstArena.cur(tokens, st))
        if dk == 76 || dk == 77 {
            let inc: u32 = dk == 77 ? 1 : 0
            let _d: u32 = AstArena.bump(tokens, &st)
            let hi: u32 = tokenKind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, &st) }
            let off: u32 = st[2]
            AstArena.pushExtra(&extra, &st, first)
            AstArena.pushExtra(&extra, &st, hi)
            return AstArena.alloc(&ast, &st, kind: AstKind.sliceExpression, aux: inc, tok: lbToken, a: base, b: off)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, &st) }
        AstArena.alloc(&ast, &st, kind: AstKind.index, aux: 0, tok: lbToken, a: base, b: first)
    }

    private static fun parseGenericPostfix(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, base: u32) -> u32 {
        let etok: u32 = st[0] +% 1
        AstParseExt.skipAngleList(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp2: u32 = AstArena.bump(tokens, &st)
            let argumentS2: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.call, aux: st[7], tok: etok, a: base, b: argumentS2)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 42 {
            let _dot: u32 = AstArena.bump(tokens, &st)
            let mtok: u32 = AstArena.bump(tokens, &st)
            let mem: u32 = AstArena.alloc(&ast, &st, kind: AstKind.member, aux: 0, tok: mtok, a: base, b: etok)
            if tokenKind(AstArena.cur(tokens, st)) == 35 {
                let _lp3: u32 = AstArena.bump(tokens, &st)
                let args3: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
                return AstArena.alloc(&ast, &st, kind: AstKind.call, aux: st[7], tok: etok, a: mem, b: args3)
            }
            return mem
        }
        base
    }

    private static fun parseBareTrailing(_ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, expr: u32, cur: u64) -> u32 {
        let ek: u32 = AstArena.nodeKind(ast, expr)
        if tokenNewline(cur) || st[5] != 0 || (ek != AstKind.ident && ek != AstKind.member) { return 0 }
        let trArg: u32 = AstExprParser.parseTrailingClosureArg(tokens, &ast, &st)
        if trArg == 0 { return 0 }
        let argOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, trArg)
        AstArena.alloc(&ast, &st, kind: AstKind.call, aux: 1, tok: AstArena.nodeToken(ast, trArg), a: expr, b: argOff)
    }

    /// Wraps `expr?.member[(args...)]` as `(innerBase != nil) ? innerBase.member : nil`, nesting recursively for 3+ hop chains (`a?.b?.c?.d`).
    private static fun wrapChainStep(ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, expr: u32, innerBase: u32, access: u32, qTok: u32, nilNode: u32) -> u32 {
        let cond: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary, aux: 49, tok: qTok, a: innerBase, b: nilNode)
        let pair: u32 = st[2]
        AstArena.pushExtra(&extra, &st, access)
        AstArena.pushExtra(&extra, &st, nilNode)
        let innerTern: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ternary, aux: 1, tok: qTok, a: cond, b: pair)
        if !(AstArena.nodeKind(ast, expr) == AstKind.ternary && AstArena.nodeAux(ast, expr) == 1) { return innerTern }
        // Rebuild the outer chain spine so `a?.b?.c?.d` preserves all outer guards!
        var guards = Span<u32>(stack: 32)
        var gToks = Span<u32>(stack: 32)
        var gCnt: usize = 0
        var cur: u32 = expr
        while AstArena.nodeKind(ast, cur) == AstKind.ternary && AstArena.nodeAux(ast, cur) == 1 && gCnt < 32 limit 32 {
            guards[gCnt] = AstArena.nodeA(ast, cur)
            gToks[gCnt] = AstArena.nodeToken(ast, cur)
            gCnt +%= 1
            cur = extra[AstArena.nodeB(ast, cur) as usize]
        }
        var res: u32 = innerTern
        while gCnt > 0 limit 32 {
            gCnt -%= 1
            let pOut: u32 = st[2]
            AstArena.pushExtra(&extra, &st, res)
            AstArena.pushExtra(&extra, &st, nilNode)
            res = AstArena.alloc(&ast, &st, kind: AstKind.ternary, aux: 1, tok: gToks[gCnt], a: guards[gCnt], b: pOut)
        }
        res
    }

    private static fun isSimpleOptChainBase(_ ast: Span<u32>, base: u32) -> bool {
        let k: u32 = AstArena.nodeKind(ast, base)
        k == AstKind.ident || (k == AstKind.intLiteral && AstArena.nodeAux(ast, base) == 5)
    }

    private static fun parseOptionalChain(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, expr: u32, qTok: u32) -> u32 {
        let _q: u32 = AstArena.bump(tokens, &st)
        let _dot: u32 = AstArena.bump(tokens, &st)
        let mtok: u32 = AstArena.bump(tokens, &st)
        var innerBase: u32 = expr
        while AstArena.nodeKind(ast, innerBase) == AstKind.ternary && AstArena.nodeAux(ast, innerBase) == 1 limit 32 {
            innerBase = extra[AstArena.nodeB(ast, innerBase) as usize]
        }
        let memberRecv: u32 = AstExprParser.isSimpleOptChainBase(ast, base: innerBase)
            ? innerBase
            : AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 5, tok: qTok, a: innerBase, b: 0)
        var access: u32 = AstArena.alloc(&ast, &st, kind: AstKind.member, aux: 0, tok: mtok, a: memberRecv, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 35 && !tokenNewline(AstArena.cur(tokens, st)) {
            let lpToken: u32 = AstArena.bump(tokens, &st)
            let argStart: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
            access = AstArena.alloc(&ast, &st, kind: AstKind.call, aux: st[7], tok: lpToken, a: access, b: argStart)
        }
        let nilNode: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 4, tok: qTok, a: 0, b: 0)
        AstExprParser.wrapChainStep(&ast, &extra, &st, expr: expr, innerBase: innerBase, access: access, qTok: qTok, nilNode: nilNode)
    }

    private static fun parseCallPostfix(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, expr: u32) -> u32 {
        let lpToken: u32 = AstArena.bump(tokens, &st)
        let argumentStart: u32 = AstExprParser.parseCallArguments(src, tokens, &ast, &extra, &st)
        let calleeN: u32 = AstArena.nodeKind(ast, expr) == AstKind.structLiteral
            ? AstArena.alloc(&ast, &st, kind: AstKind.ident, aux: (AstArena.nodeAux(ast, expr) & 0x8000) != 0 ? 3 : 2, tok: AstArena.nodeToken(ast, expr), a: 0, b: 0)
            : expr
        AstArena.alloc(&ast, &st, kind: AstKind.call, aux: st[7], tok: lpToken, a: calleeN, b: argumentStart)
    }

    private static fun parsePostfixStep(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, expr: u32, cur: u64, k: u8) -> u32 {
        if k == 42 {
            let _dot: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.member, aux: 0, tok: AstArena.bump(tokens, &st), a: expr, b: 0)
        }
        if k == 44 && !tokenNewline(cur) && tokenKind(AstArena.peek(tokens, st, 1)) == 42
            && tokenOffset(AstArena.peek(tokens, st, 1)) == tokenOffset(cur) +% 1 {
            return AstExprParser.parseOptionalChain(src, tokens, &ast, &extra, &st, expr: expr, qTok: st[0])
        }
        if k == 45 && AstParseExt.looksLikeGenericArgs(tokens, st) { return AstExprParser.parseGenericPostfix(src, tokens, &ast, &extra, &st, base: expr) }
        if k == 35 && !tokenNewline(cur) { return AstExprParser.parseCallPostfix(src, tokens, &ast, &extra, &st, expr: expr) }
        if k == 33 { return AstExprParser.parseBareTrailing(tokens, &ast, &extra, &st, expr: expr, cur: cur) }
        k == 37 ? AstExprParser.parseIndexOrSlice(src, tokens, &ast, &extra, &st, base: expr) : 0
    }

    private static fun parsePostfix(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var expr: u32 = AstExprParser.parsePrimary(src, tokens, &ast, &extra, &st)
        while true limit 512 {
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
            let isTryOpt: bool = AstArena.tokenIsWord(src, currentT, 0x797274, len: 3) && tokenKind(AstArena.cur(tokens, st)) == 44
            if isTryOpt {
                let _q: u32 = AstArena.bump(tokens, &st)
                let subOpt: u32 = AstExprParser.parseUnary(src, tokens, &ast, &extra, &st)
                return AstArena.alloc(&ast, &st, kind: AstKind.unary, aux: 98, tok: tt, a: subOpt, b: 0)
            }
            let sub: u32 = AstExprParser.parseUnary(src, tokens, &ast, &extra, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.tryExpression, aux: 0, tok: tt, a: sub, b: 0)
        }
        let k: u8 = tokenKind(currentT)
        if k == 53 || k == 54 || k == 71 || k == 70 {
            let opTok: u32 = AstArena.bump(tokens, &st)
            let sub: u32 = AstExprParser.parseUnary(src, tokens, &ast, &extra, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.unary, aux: k as u32, tok: opTok, a: sub, b: 0)
        }
        AstExprParser.parsePostfix(src, tokens, &ast, &extra, &st)
    }

    private static fun parseCast(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var expr: u32 = AstExprParser.parseUnary(src, tokens, &ast, &extra, &st)
        while tokenKind(AstArena.cur(tokens, st)) == 21 limit 64 {
            let asToken: u32 = AstArena.bump(tokens, &st)
            expr = AstArena.alloc(&ast, &st, kind: AstKind.castExpression, aux: 0, tok: asToken, a: expr, b: AstTypeParser.parseType(src, tokens, &ast, &st))
        }
        expr
    }

    /// Iterative (zero call-stack recursion) Pratt binary precedence parser over explicit stack frames.
    private static fun parseBinaryRight(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, minimumPrec: u32) -> u32 {
        var valStack = Span<u32>(stack: 256)
        var opStack = Span<u32>(stack: 256)
        var tokStack = Span<u32>(stack: 256)
        var precStack = Span<u32>(stack: 256)
        var spBox = Span<u64>(stack: 1)
        spBox[0] = 0
        var lhs: u32 = AstExprParser.parseCast(src, tokens, &ast, &extra, &st)
        while true limit 512 {
            let op: u32 = AstTypeParser.peekBinop(tokens, &st)
            let prec: u32 = AstTypeParser.binaryPrec(op)
            if prec == 0 || prec < minimumPrec || AstTypeParser.isNewlinePrefixStar(src, tokens, st, op: op) { break }
            lhs = AstTypeParser.popPendingBinops(&ast, &st, valStack, opStack, tokStack, precStack, &spBox, minPrec: prec, lhsIn: lhs)
            let width: u32 = st[6]
            let opTok: u32 = AstArena.bump(tokens, &st)
            if width == 2 { let _t2: u32 = AstArena.bump(tokens, &st) }
            let sp = spBox[0] as usize
            if sp < 256 {
                valStack[sp] = lhs
                opStack[sp] = op
                tokStack[sp] = opTok
                precStack[sp] = prec
                spBox[0] = (sp +% 1) as u64
            }
            lhs = AstExprParser.parseCast(src, tokens, &ast, &extra, &st)
        }
        AstTypeParser.popPendingBinops(&ast, &st, valStack, opStack, tokStack, precStack, &spBox, minPrec: 0, lhsIn: lhs)
    }

    /// Parses a full expression (binary precedence climbing + right-associative ternary `c ? t : e`).
    pub static fun parseExpression(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let cond: u32 = AstExprParser.parseBinaryRight(src, tokens, &ast, &extra, &st, minimumPrec: 1)
        if tokenKind(AstArena.cur(tokens, st)) == 44 {
            let qToken: u32 = AstArena.bump(tokens, &st)
            let thenE: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 41 { let _cl: u32 = AstArena.bump(tokens, &st) }
            let elseE: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            let pairOffset: u32 = st[2]
            AstArena.pushExtra(&extra, &st, thenE)
            AstArena.pushExtra(&extra, &st, elseE)
            return AstArena.alloc(&ast, &st, kind: AstKind.ternary, aux: 0, tok: qToken, a: cond, b: pairOffset)
        }
        cond
    }
}
