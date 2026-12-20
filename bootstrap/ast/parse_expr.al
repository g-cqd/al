// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` recursive-descent type & Pratt expression AST builder (SH1).
///
/// Parses the full expression & type grammar used across `bootstrap/`:
/// - Types: primitives, `Span<T>`, generic `Named<T>`
/// - Primary: int/bool/str/char literals, identifiers, `(expr)`, `Type { field: val }`
/// - Postfix: calls with labeled/mut args, indexing `a[i]`, member `a.b`, casts `x as T`
/// - Unary: `-`, `!`, `~`; Binary: full precedence + adjacent `<<`/`>>`; Ternary `c ? t : e`
mod bootstrap.ast.parse_expr

use bootstrap.abi.wire
use bootstrap.ast.arena
use bootstrap.ast.parse_ext
use bootstrap.ast.parse_family1
use bootstrap.parser.cursor

/// Expression & type parser populating the flat SoA `AstArena`.
pub struct AstExprParser {
    /// Synthetic binary operator codes for two-token `<<` (90) and `>>` (91).
    pub static fun op_shl() -> u32 { 90 }
    pub static fun op_shr() -> u32 { 91 }

    private static fun tokenIsUntrusted(_ src: Span<u8>, _ tok: u64) -> bool {
        if tokenKind(tok) != 25 || tokenLength(tok) != 9 {
            return false
        }
        let off: usize = tokenOffset(tok)
        if off +% 9 > src.count {
            return false
        }
        var lo: u64 = 0
        for i in 0..8 {
            lo = lo | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        lo == 0x6574737572746E75 && src[off +% 8] == 100
    }

    private static fun parseTypeQualifiers(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var qualBits: u32 = 0
        for true limit 4 {
            let curQ: u64 = AstArena.cur(tokens, st)
            if AstArena.tokenIsWord(src, curQ, 0x746572636573, len: 6) {
                let _q: u32 = AstArena.bump(tokens, inout st)
                qualBits = qualBits | 2
            }
            else if AstExprParser.tokenIsUntrusted(src, curQ) {
                let _q1: u32 = AstArena.bump(tokens, inout st)
                qualBits = qualBits | 4
            }
            else if AstArena.tokenIsWord(src, curQ, 0x7261656E696C, len: 6) {
                let _q2: u32 = AstArena.bump(tokens, inout st)
                qualBits = qualBits | 8
            }
            else {
                break
            }
        }
        qualBits
    }

    private static fun consumeOptionalSuffix(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        if tokenKind(AstArena.cur(tokens, st)) == 44 {
            let _opt: u32 = AstArena.bump(tokens, inout st)
            return 32
        }
        0
    }

    private static fun parseParenOrBracketType(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, qualBits: u32, k0: u8
    ) -> u32 {
        let tok0: u32 = st[0]
        AstParseExt.skipDelimPair(tokens, inout st, openKind: k0, closeKind: k0 == 37 ? 38 : 36)
        var rt: u32 = 0
        var fnBit: u32 = 0
        if k0 == 35 && tokenKind(AstArena.cur(tokens, st)) == 72 {
            let _ar: u32 = AstArena.bump(tokens, inout st)
            rt = AstExprParser.parseType(src, tokens, inout ast, inout st)
            fnBit = 16
        }
        let tupBit: u32 = (k0 == 35 && fnBit == 0) ? 64 : 0
        let optBit: u32 = AstExprParser.consumeOptionalSuffix(tokens, inout st)
        AstArena.alloc(inout ast, inout st, kind: AstKind.typeReference(), aux: qualBits | fnBit | tupBit | optBit, tok: tok0, a: rt, b: 0)
    }

    /// Parses a type reference (`u64`, `Span<u8>`, `[T]`, `[K: V]`, `Dictionary<K, V>`, `(A) -> B`, `(A, B)`, `T?`).
    /// `aux`: bit 0 = generic arg, bit 1 = `secret`, bit 2 = `untrusted`, bit 3 = `linear`, bit 4 = fn, bit 5 = `?`, bit 6 = tuple.
    pub static fun parseType(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let qualBits: u32 = AstExprParser.parseTypeQualifiers(src, tokens, inout st)
        let k0: u8 = tokenKind(AstArena.cur(tokens, st))
        if k0 == 37 || k0 == 35 {
            return AstExprParser.parseParenOrBracketType(src, tokens, inout ast, inout st, qualBits: qualBits, k0: k0)
        }
        let nameToken: u32 = AstArena.bump(tokens, inout st)
        var argumentNode: u32 = 0
        var hasArgument: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 45 {
            let _lt: u32 = AstArena.bump(tokens, inout st)
            argumentNode = AstExprParser.parseType(src, tokens, inout ast, inout st)
            hasArgument = 1
            for tokenKind(AstArena.cur(tokens, st)) == 39 limit 8 {
                let _cm: u32 = AstArena.bump(tokens, inout st)
                let _ex: u32 = AstExprParser.parseType(src, tokens, inout ast, inout st)
            }
            if tokenKind(AstArena.cur(tokens, st)) == 46 {
                let _gt: u32 = AstArena.bump(tokens, inout st)
            }
        }
        let optBit: u32 = AstExprParser.consumeOptionalSuffix(tokens, inout st)
        AstArena.alloc(inout ast, inout st, kind: AstKind.typeReference(), aux: hasArgument | qualBits | optBit, tok: nameToken, a: argumentNode, b: 0)
    }

    /// Returns binary operator code (`0` if not binary), plus token width (`1` or `2` for `<<`/`>>`) in `st[6]`.
    private static fun peekBinop(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let t0: u64 = AstArena.cur(tokens, st)
        let k0: u8 = tokenKind(t0)
        st[6] = 1
        if k0 == 45 {
            let t1: u64 = AstArena.peek(tokens, st, 1)
            if tokenKind(t1) == 45 && tokenAdjacent(t1) {
                st[6] = 2
                return AstExprParser.op_shl()
            }
            return 45
        }
        if k0 == 46 {
            let t1: u64 = AstArena.peek(tokens, st, 1)
            if tokenKind(t1) == 46 && tokenAdjacent(t1) {
                st[6] = 2
                return AstExprParser.op_shr()
            }
            return 46
        }
        switch k0 {
            case 68, 66, 67, 69, 65, 48, 49, 50, 51, 52, 53, 57, 58, 60, 61, 54, 55, 56, 59, 62, 63, 64, 78 { k0 as u32 }
            default { 0 }
        }
    }

    /// Returns Pratt binding power (`1..11`) for a binary operator code, or `0`.
    private static fun binaryPrec(_ op: u32) -> u32 {
        switch op {
            case 78 { 1 } // ??
            case 68 { 1 } // ||
            case 66 { 2 } // &&
            case 67 { 3 } // |
            case 69 { 4 } // ^
            case 65 { 5 } // &
            case 48, 49 { 6 } // == !=
            case 45, 50, 46, 51 { 7 } // < <= > >=
            case 90, 91 { 8 } // << >>
            case 52, 53, 57, 58, 60, 61 { 9 } // + - +% -% +| -|
            case 54, 55, 56, 59, 62, 63, 64 { 10 } // * / % *% *| +* ^*
            default { 0 }
        }
    }

    private static fun tryParseTrailingNoop(_ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let trail: u64 = AstArena.cur(tokens, st)
        if st[5] != 0 || tokenNewline(trail) || tokenKind(trail) != 33 {
            return 0
        }
        let k1: u8 = tokenKind(AstArena.peek(tokens, st, 1))
        let isEmpty: bool = k1 == 34
        let isRetOnly: bool = k1 == 17 && tokenKind(AstArena.peek(tokens, st, 2)) == 34
        if isEmpty || isRetOnly {
            let lb: u32 = AstArena.bump(tokens, inout st)
            if isRetOnly {
                let _rt: u32 = AstArena.bump(tokens, inout st)
            }
            let _rb: u32 = AstArena.bump(tokens, inout st)
            let noopVal: u32 = AstArena.alloc(inout ast, inout st, kind: AstKind.intLiteral(), aux: 2, tok: lb, a: 0, b: 0)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.callArgument(), aux: 0, tok: 0, a: noopVal, b: 0)
        }
        let lb2: u32 = st[0]
        AstParseExt.skipBraced(tokens, inout st)
        let clsVal: u32 = AstArena.alloc(inout ast, inout st, kind: AstKind.closureExpression(), aux: 0, tok: lb2, a: 0, b: 0)
        AstArena.alloc(inout ast, inout st, kind: AstKind.callArgument(), aux: 0, tok: 0, a: clsVal, b: 0)
    }

    private static fun parseCallArguments(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        ast: inout Span<u32>,
        extra: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        var args: Span<u32> = Span<u32>(stack: 32)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            var isMut: u32 = 0
            var labelToken: u32 = 0
            if AstFamily1.isExclusiveArgument(src, tokens, st) {
                let _m: u32 = AstArena.bump(tokens, inout st)
                isMut = 1
            } else if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
                labelToken = AstArena.bump(tokens, inout st) +% 1
                let _c: u32 = AstArena.bump(tokens, inout st)
                if AstFamily1.isExclusiveArgument(src, tokens, st) {
                    let _m2: u32 = AstArena.bump(tokens, inout st)
                    isMut = 1
                }
            }
            let val: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            let argumentNode: u32 = AstArena.alloc(
                inout ast, inout st, kind: AstKind.callArgument(), aux: isMut, tok: labelToken, a: val, b: 0
            )
            if n < args.count {
                args[n] = argumentNode
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 {
                let _cm: u32 = AstArena.bump(tokens, inout st)
            } else {
                break
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 {
            let _rp: u32 = AstArena.bump(tokens, inout st)
        }
        let trailingArg: u32 = AstExprParser.tryParseTrailingNoop(tokens, inout ast, inout st)
        if trailingArg != 0 && n < args.count {
            args[n] = trailingArg
            n = n +% 1
        }
        st[7] = n as u32
        AstArena.commitList(inout extra, inout st, args, count: n)
    }

    private static fun parseArrayLiteral(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let lb: u32 = AstArena.bump(tokens, inout st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 {
                let _rb: u32 = AstArena.bump(tokens, inout st)
            }
            return AstArena.alloc(inout ast, inout st, kind: AstKind.structLiteral(), aux: 0, tok: lb, a: 0, b: 0)
        }
        var elems: Span<u32> = Span<u32>(stack: 512)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 38 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            for tokenKind(AstArena.cur(tokens, st)) == 42 || tokenKind(AstArena.cur(tokens, st)) == 76 limit 4 {
                let _sp: u32 = AstArena.bump(tokens, inout st)
            }
            let e: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 41 {
                let _c2: u32 = AstArena.bump(tokens, inout st)
                let _v: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            }
            if n < elems.count {
                elems[n] = e
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _c: u32 = AstArena.bump(tokens, inout st) } else {
                break
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 {
            let _rb: u32 = AstArena.bump(tokens, inout st)
        }
        let off: u32 = AstArena.commitList(inout extra, inout st, elems, count: n)
        AstArena.alloc(inout ast, inout st, kind: AstKind.structLiteral(), aux: n as u32, tok: lb, a: off, b: n as u32)
    }

    private static fun parseIfExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let ifTok: u32 = AstArena.bump(tokens, inout st)
        let cond: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, inout st)
        }
        var thenVal: u32 = AstArena.alloc(inout ast, inout st, kind: AstKind.intLiteral(), aux: 0, tok: ifTok, a: 0, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 17 {
            let _rt0: u32 = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) != 34 {
                let _rv0: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            }
        } else {
            thenVal = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, inout st)
        }
        var elseVal: u32 = AstArena.alloc(inout ast, inout st, kind: AstKind.intLiteral(), aux: 0, tok: ifTok, a: 0, b: 0)
        if tokenKind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 14 {
                elseVal = AstExprParser.parseIfExpr(src, tokens, inout ast, inout extra, inout st)
            } else {
                if tokenKind(AstArena.cur(tokens, st)) == 33 {
                    let _lb2: u32 = AstArena.bump(tokens, inout st)
                }
                if tokenKind(AstArena.cur(tokens, st)) == 17 {
                    let _rt: u32 = AstArena.bump(tokens, inout st)
                    if tokenKind(AstArena.cur(tokens, st)) != 34 {
                        let _rv: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
                    }
                } else {
                    elseVal = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
                }
                if tokenKind(AstArena.cur(tokens, st)) == 34 {
                    let _rb2: u32 = AstArena.bump(tokens, inout st)
                }
            }
        }
        let pair: u32 = st[2]
        AstArena.pushExtra(inout extra, inout st, thenVal)
        AstArena.pushExtra(inout extra, inout st, elseVal)
        AstArena.alloc(inout ast, inout st, kind: AstKind.ternary(), aux: 0, tok: ifTok, a: cond, b: pair)
    }

    private static fun parseFreestandingMacroExpr(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let atTok: u32 = AstArena.bump(tokens, inout st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, inout st)
            let args: u32 = AstExprParser.parseCallArguments(src, tokens, inout ast, inout extra, inout st)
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
            return AstArena.alloc(inout ast, inout st, kind: AstKind.call(), aux: argCount, tok: atTok, a: 0, b: args)
        }
        let isLine: bool = (atTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[atTok as usize], 0x656E696C40, len: 5)
        AstArena.alloc(inout ast, inout st, kind: isLine ? AstKind.intLiteral() : AstKind.stringLiteral(), aux: 0, tok: atTok, a: 0, b: 0)
    }

    private static fun parseExtendedPrimary(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, _ k: u8
    ) -> u32 {
        if k == 32 {
            return AstExprParser.parseFreestandingMacroExpr(src, tokens, inout ast, inout extra, inout st)
        }
        if k == 42 {
            let dotTok: u32 = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 35 {
                let _lp: u32 = AstArena.bump(tokens, inout st)
                let args: u32 = AstExprParser.parseCallArguments(src, tokens, inout ast, inout extra, inout st)
                return AstArena.alloc(inout ast, inout st, kind: AstKind.call(), aux: st[7], tok: dotTok, a: 0, b: args)
            }
            return AstArena.alloc(inout ast, inout st, kind: AstKind.ident(), aux: 1, tok: AstArena.bump(tokens, inout st), a: 0, b: 0)
        }
        if k == 14 {
            return AstExprParser.parseIfExpr(src, tokens, inout ast, inout extra, inout st)
        }
        if k == 33 {
            let lb: u32 = st[0]
            AstParseExt.skipBraced(tokens, inout st)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.closureExpression(), aux: 0, tok: lb, a: 0, b: 0)
        }
        if k == 9 {
            let kt: u32 = AstParseExt.skipControlExpr(tokens, inout st, k)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.intLiteral(), aux: Wire.unsupportedExpressionAux(), tok: kt, a: 0, b: 0)
        }
        AstArena.fail(inout st)
        let _skip: u32 = AstArena.bump(tokens, inout st)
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
            let dt: u32 = AstParseExt.skipDoCatchExpr(src, tokens, inout st)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.intLiteral(), aux: Wire.unsupportedExpressionAux(), tok: dt, a: 0, b: 0)
        }
        // `unsafe { <expression> }` marks a trusted raw access for the Stage-0 gate; the self-hosted compiler treats it
        // as the wrapped expression (it has no effect checker). A multi-statement `unsafe` block is not supported here.
        if k == 25 && AstArena.tokenIsWord(src, cur, 0x6566_6173_6E75, len: 6) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let _kw: u32 = AstArena.bump(tokens, inout st)
            let _lb: u32 = AstArena.bump(tokens, inout st)
            let wrapped: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, inout st) } else {
                AstArena.fail(inout st)
            }
            return wrapped
        }
        switch k {
            case 26 { return AstArena.alloc(inout ast, inout st, kind: AstKind.intLiteral(), aux: 0, tok: AstArena.bump(tokens, inout st), a: 0, b: 0) }
            case 27 { return AstArena.alloc(inout ast, inout st, kind: AstKind.intLiteral(), aux: 1, tok: AstArena.bump(tokens, inout st), a: 0, b: 0) }
            case 23, 24 { return AstArena.alloc(inout ast, inout st, kind: AstKind.boolLiteral(), aux: k == 23 ? 1 : 0, tok: AstArena.bump(tokens, inout st), a: 0, b: 0) }
            case 29, 30 { return AstArena.alloc(inout ast, inout st, kind: AstKind.stringLiteral(), aux: k == 30 ? 1 : 0, tok: AstArena.bump(tokens, inout st), a: 0, b: 0) }
            case 28 { return AstArena.alloc(inout ast, inout st, kind: AstKind.charLiteral(), aux: 0, tok: AstArena.bump(tokens, inout st), a: 0, b: 0) }
            case 25 { return AstArena.alloc(inout ast, inout st, kind: AstKind.ident(), aux: 0, tok: AstArena.bump(tokens, inout st), a: 0, b: 0) }
            case 37 { return AstExprParser.parseArrayLiteral(src, tokens, inout ast, inout extra, inout st) }
            case 35 { return AstExprParser.parseParenOrTuple(src, tokens, inout ast, inout extra, inout st) }
            default { return AstExprParser.parseExtendedPrimary(src, tokens, inout ast, inout extra, inout st, k) }
        }
        0
    }

    /// Parses `(expr)` or a tuple literal `(a, b)` / `(label: a, other: b)` into `AstKind.tupleLiteral()`.
    private static fun parseParenOrTuple(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> u32 {
        let lp: u32 = AstArena.bump(tokens, inout st)
        var hasLabel: bool = false
        if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
            let _lbl: u32 = AstArena.bump(tokens, inout st)
            let _cl: u32 = AstArena.bump(tokens, inout st)
            hasLabel = true
        }
        let first: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        if tokenKind(AstArena.cur(tokens, st)) != 39 {
            if tokenKind(AstArena.cur(tokens, st)) == 36 {
                let _rp: u32 = AstArena.bump(tokens, inout st)
            }
            if hasLabel {
                AstArena.fail(inout st)
                return AstArena.alloc(inout ast, inout st, kind: AstKind.intLiteral(), aux: Wire.unsupportedExpressionAux(), tok: lp, a: 0, b: 0)
            }
            return first
        }
        var elems: Span<u32> = Span<u32>(stack: 16)
        elems[0] = first
        var cnt: usize = 1
        for tokenKind(AstArena.cur(tokens, st)) == 39 limit 16 {
            let _cm: u32 = AstArena.bump(tokens, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 36 {
                break
            }
            if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
                let _lbl2: u32 = AstArena.bump(tokens, inout st)
                let _cl2: u32 = AstArena.bump(tokens, inout st)
            }
            let next: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            if cnt < elems.count {
                elems[cnt] = next
                cnt = cnt +% 1
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 {
            let _rp2: u32 = AstArena.bump(tokens, inout st)
        }
        let off: u32 = AstArena.commitList(inout extra, inout st, elems, count: cnt)
        AstArena.alloc(inout ast, inout st, kind: AstKind.tupleLiteral(), aux: cnt as u32, tok: lp, a: off, b: 0)
    }

    private static fun parseIndexOrSlice(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, base: u32
    ) -> u32 {
        let lbToken: u32 = AstArena.bump(tokens, inout st)
        let nk: u8 = tokenKind(AstArena.cur(tokens, st))
        if nk == 76 || nk == 77 {
            let inc: u32 = nk == 77 ? 1 : 0
            let _d: u32 = AstArena.bump(tokens, inout st)
            let hi: u32 = tokenKind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 {
                let _rb: u32 = AstArena.bump(tokens, inout st)
            }
            let off: u32 = st[2]
            AstArena.pushExtra(inout extra, inout st, 0)
            AstArena.pushExtra(inout extra, inout st, hi)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.sliceExpression(), aux: inc, tok: lbToken, a: base, b: off)
        }
        let first: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
        let dk: u8 = tokenKind(AstArena.cur(tokens, st))
        if dk == 76 || dk == 77 {
            let inc: u32 = dk == 77 ? 1 : 0
            let _d: u32 = AstArena.bump(tokens, inout st)
            let hi: u32 = tokenKind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 {
                let _rb: u32 = AstArena.bump(tokens, inout st)
            }
            let off: u32 = st[2]
            AstArena.pushExtra(inout extra, inout st, first)
            AstArena.pushExtra(inout extra, inout st, hi)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.sliceExpression(), aux: inc, tok: lbToken, a: base, b: off)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 {
            let _rb: u32 = AstArena.bump(tokens, inout st)
        }
        AstArena.alloc(inout ast, inout st, kind: AstKind.index(), aux: 0, tok: lbToken, a: base, b: first)
    }

    private static fun parseGenericPostfix(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, base: u32) -> u32 {
        let etok: u32 = st[0] +% 1
        AstParseExt.skipAngleList(tokens, inout st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp2: u32 = AstArena.bump(tokens, inout st)
            let argumentS2: u32 = AstExprParser.parseCallArguments(src, tokens, inout ast, inout extra, inout st)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.call(), aux: st[7], tok: etok, a: base, b: argumentS2)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 42 {
            let _dot: u32 = AstArena.bump(tokens, inout st)
            let mtok: u32 = AstArena.bump(tokens, inout st)
            let mem: u32 = AstArena.alloc(inout ast, inout st, kind: AstKind.member(), aux: 0, tok: mtok, a: base, b: 0)
            if tokenKind(AstArena.cur(tokens, st)) == 35 {
                let _lp3: u32 = AstArena.bump(tokens, inout st)
                let args3: u32 = AstExprParser.parseCallArguments(src, tokens, inout ast, inout extra, inout st)
                return AstArena.alloc(inout ast, inout st, kind: AstKind.call(), aux: st[7], tok: etok, a: mem, b: args3)
            }
            return mem
        }
        base
    }

    private static fun parsePostfix(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        var expr: u32 = AstExprParser.parsePrimary(src, tokens, inout ast, inout extra, inout st)
        for true limit 64 {
            let cur: u64 = AstArena.cur(tokens, st)
            let k: u8 = tokenKind(cur)
            if k == 42 {
                let _dot: u32 = AstArena.bump(tokens, inout st)
                let memberToken: u32 = AstArena.bump(tokens, inout st)
                expr = AstArena.alloc(inout ast, inout st, kind: AstKind.member(), aux: 0, tok: memberToken, a: expr, b: 0)
            } else if k == 45 && AstParseExt.looksLikeGenericArgs(tokens, st) {
                expr = AstExprParser.parseGenericPostfix(src, tokens, inout ast, inout extra, inout st, base: expr)
            } else if k == 35 && !tokenNewline(cur) {
                let lpToken: u32 = AstArena.bump(tokens, inout st)
                let argumentStart: u32 = AstExprParser.parseCallArguments(src, tokens, inout ast, inout extra, inout st)
                expr = AstArena.alloc(inout ast, inout st, kind: AstKind.call(), aux: st[7], tok: lpToken, a: expr, b: argumentStart)
            } else if k == 37 {
                expr = AstExprParser.parseIndexOrSlice(src, tokens, inout ast, inout extra, inout st, base: expr)
            } else if k == 21 {
                let asToken: u32 = AstArena.bump(tokens, inout st)
                let ty: u32 = AstExprParser.parseType(src, tokens, inout ast, inout st)
                expr = AstArena.alloc(inout ast, inout st, kind: AstKind.castExpression(), aux: 0, tok: asToken, a: expr, b: ty)
            } else {
                break
            }
        }
        expr
    }

    private static fun parseUnary(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let currentT: u64 = AstArena.cur(tokens, st)
        if AstFamily1.isPrefixPassthrough(src, tokens, st) {
            let tt: u32 = AstArena.bump(tokens, inout st)
            let sub: u32 = AstExprParser.parseUnary(src, tokens, inout ast, inout extra, inout st)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.tryExpression(), aux: 0, tok: tt, a: sub, b: 0)
        }
        let k: u8 = tokenKind(currentT)
        if k == 53 || k == 71 || k == 70 {
            let opTok: u32 = AstArena.bump(tokens, inout st)
            let sub: u32 = AstExprParser.parseUnary(src, tokens, inout ast, inout extra, inout st)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.unary(), aux: k as u32, tok: opTok, a: sub, b: 0)
        }
        AstExprParser.parsePostfix(src, tokens, inout ast, inout extra, inout st)
    }

    private static fun popPendingBinops(
        ast: inout Span<u32>, st: inout Span<u32>, _ valStack: Span<u32>, _ opStack: Span<u32>,
        _ tokStack: Span<u32>, _ precStack: Span<u32>, spBox: inout Span<u64>, minPrec: u32, lhsIn: u32
    ) -> u32 {
        var lhs: u32 = lhsIn
        var sp: usize = spBox[0] as usize
        for sp > 0 && precStack[sp -% 1] >= minPrec limit 64 {
            sp = sp -% 1
            lhs = AstArena.alloc(inout ast, inout st, kind: AstKind.binary(), aux: opStack[sp], tok: tokStack[sp], a: valStack[sp], b: lhs)
        }
        spBox[0] = sp as u64
        lhs
    }

    /// Iterative (ZERO call-stack recursion) Pratt binary precedence parser over explicit stack frames.
    private static fun parseBinaryRight(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, minimumPrec: u32
    ) -> u32 {
        var valStack: Span<u32> = Span<u32>(stack: 64)
        var opStack: Span<u32> = Span<u32>(stack: 64)
        var tokStack: Span<u32> = Span<u32>(stack: 64)
        var precStack: Span<u32> = Span<u32>(stack: 64)
        var spBox: Span<u64> = Span<u64>(stack: 1)
        spBox[0] = 0
        var lhs: u32 = AstExprParser.parseUnary(src, tokens, inout ast, inout extra, inout st)
        for true limit 256 {
            let op: u32 = AstExprParser.peekBinop(tokens, inout st)
            let prec: u32 = AstExprParser.binaryPrec(op)
            if prec == 0 || prec < minimumPrec {
                break
            }
            lhs = AstExprParser.popPendingBinops(inout ast, inout st, valStack, opStack, tokStack, precStack, inout spBox, minPrec: prec, lhsIn: lhs)
            let width: u32 = st[6]
            let opTok: u32 = AstArena.bump(tokens, inout st)
            if width == 2 {
                let _t2: u32 = AstArena.bump(tokens, inout st)
            }
            let sp: usize = spBox[0] as usize
            if sp < 64 {
                valStack[sp] = lhs
                opStack[sp] = op
                tokStack[sp] = opTok
                precStack[sp] = prec
                spBox[0] = (sp +% 1) as u64
            }
            lhs = AstExprParser.parseUnary(src, tokens, inout ast, inout extra, inout st)
        }
        AstExprParser.popPendingBinops(inout ast, inout st, valStack, opStack, tokStack, precStack, inout spBox, minPrec: 0, lhsIn: lhs)
    }

    /// Parses a full expression (binary precedence climbing + right-associative ternary `c ? t : e`).
    pub static fun parseExpression(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let cond: u32 = AstExprParser.parseBinaryRight(src, tokens, inout ast, inout extra, inout st, minimumPrec: 1)
        if tokenKind(AstArena.cur(tokens, st)) == 44 {
            let qToken: u32 = AstArena.bump(tokens, inout st)
            let thenE: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            if tokenKind(AstArena.cur(tokens, st)) == 41 {
                let _cl: u32 = AstArena.bump(tokens, inout st)
            }
            let elseE: u32 = AstExprParser.parseExpression(src, tokens, inout ast, inout extra, inout st)
            let pairOffset: u32 = st[2]
            AstArena.pushExtra(inout extra, inout st, thenE)
            AstArena.pushExtra(inout extra, inout st, elseE)
            return AstArena.alloc(inout ast, inout st, kind: AstKind.ternary(), aux: 0, tok: qToken, a: cond, b: pairOffset)
        }
        cond
    }
}
