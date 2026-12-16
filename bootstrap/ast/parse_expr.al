// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` recursive-descent type & Pratt expression AST builder (SH1).
///
/// Parses the full expression & type grammar used across `bootstrap/`:
/// - Types: primitives, `Span<T>`, generic `Named<T>`
/// - Primary: int/bool/str/char literals, identifiers, `(expr)`, `Type { field: val }`
/// - Postfix: calls with labeled/mut args, indexing `a[i]`, member `a.b`, casts `x as T`
/// - Unary: `-`, `!`, `~`; Binary: full precedence + adjacent `<<`/`>>`; Ternary `c ? t : e`
mod bootstrap.ast.parse_expr

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.ast.parse_ext
use bootstrap.ast.parse_family1

/// Expression & type parser populating the flat SoA `AstArena`.
pub struct AstExprParser {
    /// Synthetic binary operator codes for two-token `<<` (90) and `>>` (91).
    pub fun op_shl() -> u32 { 90 }
    pub fun op_shr() -> u32 { 91 }

    private fun tokenIsUntrusted(_ src: Span<u8>, _ tok: u64) -> bool {
        if tokenKind(tok) != 25 || tokenLength(tok) != 9 { return false }
        let off: usize = tokenOffset(tok)
        if off +% 9 > src.count { return false }
        var lo: u64 = 0
        for i in 0..8 { lo = lo | ((src[off +% i] as u64) << ((i *% 8) as u64)) }
        lo == 0x6574737572746E75 && src[off +% 8] == 100
    }

    private fun parseTypeQualifiers(_ src: Span<u8>, _ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        var qualBits: u32 = 0
        for true limit 4 {
            let curQ: u64 = AstArena.cur(tokens, st)
            if AstArena.tokenIsWord(src, curQ, 0x746572636573, len: 6) {
                let _q: u32 = AstArena.bump(tokens, mut st)
                qualBits = qualBits | 2
            }
            else if AstExprParser.tokenIsUntrusted(src, curQ) {
                let _q1: u32 = AstArena.bump(tokens, mut st)
                qualBits = qualBits | 4
            }
            else if AstArena.tokenIsWord(src, curQ, 0x7261656E696C, len: 6) {
                let _q2: u32 = AstArena.bump(tokens, mut st)
                qualBits = qualBits | 8
            }
            else { break }
        }
        qualBits
    }

    /// Parses a type reference (`u64`, `Span<u8>`, `[T]`, `[K: V]`, `Dictionary<K, V>`, `(A) -> B`).
    /// `aux`: bit 0 = generic arg present, bit 1 = `secret`, bit 2 = `untrusted`, bit 3 = `linear`.
    pub fun parseType(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut st: Span<u32>) -> u32 {
        let qualBits: u32 = AstExprParser.parseTypeQualifiers(src, tokens, mut st)
        let k0: u8 = tokenKind(AstArena.cur(tokens, st))
        if k0 == 37 || k0 == 35 {
            let tok0: u32 = st[0]
            AstParseExt.skipDelimPair(tokens, mut st, openKind: k0, closeKind: k0 == 37 ? 38 : 36)
            var rt: u32 = 0
            var fnBit: u32 = 0
            if k0 == 35 && tokenKind(AstArena.cur(tokens, st)) == 72 {
                let _ar: u32 = AstArena.bump(tokens, mut st)
                rt = AstExprParser.parseType(src, tokens, mut ast, mut st)
                fnBit = 16
            }
            return AstArena.alloc(mut ast, mut st, kind: AstKind.typeReference(), aux: qualBits | fnBit, tok: tok0, a: rt, b: 0)
        }
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        var argumentNode: u32 = 0
        var hasArgument: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 45 {
            let _lt: u32 = AstArena.bump(tokens, mut st)
            argumentNode = AstExprParser.parseType(src, tokens, mut ast, mut st)
            hasArgument = 1
            for tokenKind(AstArena.cur(tokens, st)) == 39 limit 8 {
                let _cm: u32 = AstArena.bump(tokens, mut st)
                let _ex: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
            }
            if tokenKind(AstArena.cur(tokens, st)) == 46 { let _gt: u32 = AstArena.bump(tokens, mut st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 44 { let _opt: u32 = AstArena.bump(tokens, mut st) }
        AstArena.alloc(mut ast, mut st, kind: AstKind.typeReference(), aux: hasArgument | qualBits, tok: nameToken, a: argumentNode, b: 0)
    }

    /// Returns binary operator code (`0` if not binary), plus token width (`1` or `2` for `<<`/`>>`) in `st[6]`.
    private fun peekBinop(_ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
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
    private fun binaryPrec(_ op: u32) -> u32 {
        switch op {
            case 78 { 1 }                         // ??
            case 68 { 1 }                         // ||
            case 66 { 2 }                         // &&
            case 67 { 3 }                         // |
            case 69 { 4 }                         // ^
            case 65 { 5 }                         // &
            case 48, 49 { 6 }                     // == !=
            case 45, 50, 46, 51 { 7 }             // < <= > >=
            case 90, 91 { 8 }                     // << >>
            case 52, 53, 57, 58, 60, 61 { 9 }     // + - +% -% +| -|
            case 54, 55, 56, 59, 62, 63, 64 { 10 }// * / % *% *| +* ^*
            default { 0 }
        }
    }

    private fun tryParseTrailingNoop(_ tokens: Span<u64>, mut ast: Span<u32>, mut st: Span<u32>) -> u32 {
        let trail: u64 = AstArena.cur(tokens, st)
        if st[5] != 0 || tokenNewline(trail) || tokenKind(trail) != 33 { return 0 }
        let k1: u8 = tokenKind(AstArena.peek(tokens, st, 1))
        let isEmpty: bool = k1 == 34
        let isRetOnly: bool = k1 == 17 && tokenKind(AstArena.peek(tokens, st, 2)) == 34
        if !isEmpty && !isRetOnly { return 0 }
        let lb: u32 = AstArena.bump(tokens, mut st)
        if isRetOnly { let _rt: u32 = AstArena.bump(tokens, mut st) }
        let _rb: u32 = AstArena.bump(tokens, mut st)
        let noopVal: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.intLiteral(), aux: 2, tok: lb, a: 0, b: 0)
        AstArena.alloc(mut ast, mut st, kind: AstKind.callArgument(), aux: 0, tok: 0, a: noopVal, b: 0)
    }

    private fun parseCallArguments(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        var args: Span<u32> = Span<u32>(stack: 32)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            var isMut: u32 = 0
            var labelToken: u32 = 0
            if AstFamily1.isExclusiveArgument(src, tokens, st) {
                let _m: u32 = AstArena.bump(tokens, mut st)
                isMut = 1
            } else if tokenKind(AstArena.cur(tokens, st)) == 25 && tokenKind(AstArena.peek(tokens, st, 1)) == 41 {
                labelToken = AstArena.bump(tokens, mut st) +% 1
                let _c: u32 = AstArena.bump(tokens, mut st)
                if AstFamily1.isExclusiveArgument(src, tokens, st) {
                    let _m2: u32 = AstArena.bump(tokens, mut st)
                    isMut = 1
                }
            }
            let val: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            let argumentNode: u32 = AstArena.alloc(
                mut ast, mut st, kind: AstKind.callArgument(), aux: isMut, tok: labelToken, a: val, b: 0
            )
            if n < args.count {
                args[n] = argumentNode
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 {
                let _cm: u32 = AstArena.bump(tokens, mut st)
            } else { break }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
        let trailingArg: u32 = AstExprParser.tryParseTrailingNoop(tokens, mut ast, mut st)
        if trailingArg != 0 && n < args.count {
            args[n] = trailingArg
            n = n +% 1
        }
        st[7] = n as u32
        AstArena.commitList(mut extra, mut st, args, count: n)
    }

    private fun parseArrayLiteral(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>
    ) -> u32 {
        let lb: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
            return AstArena.alloc(mut ast, mut st, kind: AstKind.structLiteral(), aux: 0, tok: lb, a: 0, b: 0)
        }
        var elems: Span<u32> = Span<u32>(stack: 512)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 38 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            for tokenKind(AstArena.cur(tokens, st)) == 42 || tokenKind(AstArena.cur(tokens, st)) == 76 limit 4 { let _sp: u32 = AstArena.bump(tokens, mut st) }
            let e: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 41 {
                let _c2: u32 = AstArena.bump(tokens, mut st)
                let _v: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            }
            if n < elems.count {
                elems[n] = e
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _c: u32 = AstArena.bump(tokens, mut st) } else { break }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commitList(mut extra, mut st, elems, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.structLiteral(), aux: n as u32, tok: lb, a: off, b: n as u32)
    }

    private fun parseExtendedPrimary(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, _ k: u8
    ) -> u32 {
        if k == 42 {
            let dotTok: u32 = AstArena.bump(tokens, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 35 {
                let _lp: u32 = AstArena.bump(tokens, mut st)
                let args: u32 = AstExprParser.parseCallArguments(src, tokens, mut ast, mut extra, mut st)
                return AstArena.alloc(mut ast, mut st, kind: AstKind.call(), aux: st[7], tok: dotTok, a: 0, b: args)
            }
            return AstArena.alloc(mut ast, mut st, kind: AstKind.ident(), aux: 1, tok: AstArena.bump(tokens, mut st), a: 0, b: 0)
        }
        if k == 33 {
            let lb: u32 = st[0]
            AstParseExt.skipBraced(tokens, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.intLiteral(), aux: AstExprParser.unsupportedExpressionAux(), tok: lb, a: 0, b: 0)
        }
        if k == 14 || k == 9 {
            let kt: u32 = AstParseExt.skipControlExpr(tokens, mut st, k)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.intLiteral(), aux: AstExprParser.unsupportedExpressionAux(), tok: kt, a: 0, b: 0)
        }
        AstArena.fail(mut st)
        let _skip: u32 = AstArena.bump(tokens, mut st)
        0
    }

    /// `intLiteral` aux marking an expression form the self-hosted compiler skips (closure literal, `if` / `switch` /
    /// `do` expression): the checker reports it and the emitter rejects it, so it is never lowered as a constant.
    pub fun unsupportedExpressionAux() -> u32 { 3 }

    private fun parsePrimary(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>
    ) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        let k: u8 = tokenKind(cur)
        if k == 25 && AstArena.tokenIsWord(src, cur, 0x6F64, len: 2) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let dt: u32 = AstParseExt.skipDoCatchExpr(src, tokens, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.intLiteral(), aux: AstExprParser.unsupportedExpressionAux(), tok: dt, a: 0, b: 0)
        }
        // `unsafe { <expression> }` marks a trusted raw access for the Stage-0 gate; the self-hosted compiler treats it
        // as the wrapped expression (it has no effect checker). A multi-statement `unsafe` block is not supported here.
        if k == 25 && AstArena.tokenIsWord(src, cur, 0x6566_6173_6E75, len: 6) && tokenKind(AstArena.peek(tokens, st, 1)) == 33 {
            let _kw: u32 = AstArena.bump(tokens, mut st)
            let _lb: u32 = AstArena.bump(tokens, mut st)
            let wrapped: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) } else { AstArena.fail(mut st) }
            return wrapped
        }
        switch k {
            case 26 { return AstArena.alloc(mut ast, mut st, kind: AstKind.intLiteral(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 27 { return AstArena.alloc(mut ast, mut st, kind: AstKind.intLiteral(), aux: 1, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 23, 24 { return AstArena.alloc(mut ast, mut st, kind: AstKind.boolLiteral(), aux: k == 23 ? 1 : 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 29, 30 { return AstArena.alloc(mut ast, mut st, kind: AstKind.stringLiteral(), aux: k == 30 ? 1 : 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 28 { return AstArena.alloc(mut ast, mut st, kind: AstKind.charLiteral(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 25 { return AstArena.alloc(mut ast, mut st, kind: AstKind.ident(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 37 { return AstExprParser.parseArrayLiteral(src, tokens, mut ast, mut extra, mut st) }
            case 35 {
                let _lp: u32 = AstArena.bump(tokens, mut st)
                let inner: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
                if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
                return inner
            }
            default { return AstExprParser.parseExtendedPrimary(src, tokens, mut ast, mut extra, mut st, k) }
        }
        0
    }

    private fun parseIndexOrSlice(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, base: u32
    ) -> u32 {
        let lbToken: u32 = AstArena.bump(tokens, mut st)
        let nk: u8 = tokenKind(AstArena.cur(tokens, st))
        if nk == 76 || nk == 77 {
            let inc: u32 = nk == 77 ? 1 : 0
            let _d: u32 = AstArena.bump(tokens, mut st)
            let hi: u32 = tokenKind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
            let off: u32 = st[2]
            AstArena.pushExtra(mut extra, mut st, 0)
            AstArena.pushExtra(mut extra, mut st, hi)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.sliceExpression(), aux: inc, tok: lbToken, a: base, b: off)
        }
        let first: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
        let dk: u8 = tokenKind(AstArena.cur(tokens, st))
        if dk == 76 || dk == 77 {
            let inc: u32 = dk == 77 ? 1 : 0
            let _d: u32 = AstArena.bump(tokens, mut st)
            let hi: u32 = tokenKind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
            let off: u32 = st[2]
            AstArena.pushExtra(mut extra, mut st, first)
            AstArena.pushExtra(mut extra, mut st, hi)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.sliceExpression(), aux: inc, tok: lbToken, a: base, b: off)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        AstArena.alloc(mut ast, mut st, kind: AstKind.index(), aux: 0, tok: lbToken, a: base, b: first)
    }

    private fun parseGenericPostfix(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, base: u32) -> u32 {
        let etok: u32 = st[0] +% 1
        AstParseExt.skipAngleList(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp2: u32 = AstArena.bump(tokens, mut st)
            let argumentS2: u32 = AstExprParser.parseCallArguments(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.call(), aux: st[7], tok: etok, a: base, b: argumentS2)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 42 {
            let _dot: u32 = AstArena.bump(tokens, mut st)
            let mtok: u32 = AstArena.bump(tokens, mut st)
            let mem: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.member(), aux: 0, tok: mtok, a: base, b: 0)
            if tokenKind(AstArena.cur(tokens, st)) == 35 {
                let _lp3: u32 = AstArena.bump(tokens, mut st)
                let args3: u32 = AstExprParser.parseCallArguments(src, tokens, mut ast, mut extra, mut st)
                return AstArena.alloc(mut ast, mut st, kind: AstKind.call(), aux: st[7], tok: etok, a: mem, b: args3)
            }
            return mem
        }
        base
    }

    private fun parsePostfix(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        var expr: u32 = AstExprParser.parsePrimary(src, tokens, mut ast, mut extra, mut st)
        for true limit 64 {
            let cur: u64 = AstArena.cur(tokens, st)
            let k: u8 = tokenKind(cur)
            if k == 42 {
                let _dot: u32 = AstArena.bump(tokens, mut st)
                let memberToken: u32 = AstArena.bump(tokens, mut st)
                expr = AstArena.alloc(mut ast, mut st, kind: AstKind.member(), aux: 0, tok: memberToken, a: expr, b: 0)
            } else if k == 45 && AstParseExt.looksLikeGenericArgs(tokens, st) {
                expr = AstExprParser.parseGenericPostfix(src, tokens, mut ast, mut extra, mut st, base: expr)
            } else if k == 35 && !tokenNewline(cur) {
                let lpToken: u32 = AstArena.bump(tokens, mut st)
                let argumentStart: u32 = AstExprParser.parseCallArguments(src, tokens, mut ast, mut extra, mut st)
                expr = AstArena.alloc(mut ast, mut st, kind: AstKind.call(), aux: st[7], tok: lpToken, a: expr, b: argumentStart)
            } else if k == 37 {
                expr = AstExprParser.parseIndexOrSlice(src, tokens, mut ast, mut extra, mut st, base: expr)
            } else if k == 21 {
                let asToken: u32 = AstArena.bump(tokens, mut st)
                let ty: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
                expr = AstArena.alloc(mut ast, mut st, kind: AstKind.castExpression(), aux: 0, tok: asToken, a: expr, b: ty)
            } else { break }
        }
        expr
    }

    private fun parseUnary(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let currentT: u64 = AstArena.cur(tokens, st)
        if AstFamily1.isPrefixPassthrough(src, tokens, st) {
            let tt: u32 = AstArena.bump(tokens, mut st)
            let sub: u32 = AstExprParser.parseUnary(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.tryExpression(), aux: 0, tok: tt, a: sub, b: 0)
        }
        let k: u8 = tokenKind(currentT)
        if k == 53 || k == 71 || k == 70 {
            let opTok: u32 = AstArena.bump(tokens, mut st)
            let sub: u32 = AstExprParser.parseUnary(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.unary(), aux: k as u32, tok: opTok, a: sub, b: 0)
        }
        AstExprParser.parsePostfix(src, tokens, mut ast, mut extra, mut st)
    }

    private fun popPendingBinops(
        mut ast: Span<u32>, mut st: Span<u32>, _ valStack: Span<u32>, _ opStack: Span<u32>,
        _ tokStack: Span<u32>, _ precStack: Span<u32>, mut spBox: Span<u64>, minPrec: u32, lhsIn: u32
    ) -> u32 {
        var lhs: u32 = lhsIn
        var sp: usize = spBox[0] as usize
        for sp > 0 && precStack[sp -% 1] >= minPrec limit 64 {
            sp = sp -% 1
            lhs = AstArena.alloc(mut ast, mut st, kind: AstKind.binary(), aux: opStack[sp], tok: tokStack[sp], a: valStack[sp], b: lhs)
        }
        spBox[0] = sp as u64
        lhs
    }

    /// Iterative (ZERO call-stack recursion) Pratt binary precedence parser over explicit stack frames.
    private fun parseBinaryRight(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, minimumPrec: u32
    ) -> u32 {
        var valStack: Span<u32> = Span<u32>(stack: 64)
        var opStack: Span<u32> = Span<u32>(stack: 64)
        var tokStack: Span<u32> = Span<u32>(stack: 64)
        var precStack: Span<u32> = Span<u32>(stack: 64)
        var spBox: Span<u64> = Span<u64>(stack: 1)
        spBox[0] = 0
        var lhs: u32 = AstExprParser.parseUnary(src, tokens, mut ast, mut extra, mut st)
        for true limit 256 {
            let op: u32 = AstExprParser.peekBinop(tokens, mut st)
            let prec: u32 = AstExprParser.binaryPrec(op)
            if prec == 0 || prec < minimumPrec { break }
            lhs = AstExprParser.popPendingBinops(mut ast, mut st, valStack, opStack, tokStack, precStack, mut spBox, minPrec: prec, lhsIn: lhs)
            let width: u32 = st[6]
            let opTok: u32 = AstArena.bump(tokens, mut st)
            if width == 2 { let _t2: u32 = AstArena.bump(tokens, mut st) }
            let sp: usize = spBox[0] as usize
            if sp < 64 {
                valStack[sp] = lhs
                opStack[sp] = op
                tokStack[sp] = opTok
                precStack[sp] = prec
                spBox[0] = (sp +% 1) as u64
            }
            lhs = AstExprParser.parseUnary(src, tokens, mut ast, mut extra, mut st)
        }
        AstExprParser.popPendingBinops(mut ast, mut st, valStack, opStack, tokStack, precStack, mut spBox, minPrec: 0, lhsIn: lhs)
    }

    /// Parses a full expression (binary precedence climbing + right-associative ternary `c ? t : e`).
    pub fun parseExpression(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let cond: u32 = AstExprParser.parseBinaryRight(src, tokens, mut ast, mut extra, mut st, minimumPrec: 1)
        if tokenKind(AstArena.cur(tokens, st)) == 44 {
            let qToken: u32 = AstArena.bump(tokens, mut st)
            let thenE: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 41 { let _cl: u32 = AstArena.bump(tokens, mut st) }
            let elseE: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            let pairOffset: u32 = st[2]
            AstArena.pushExtra(mut extra, mut st, thenE)
            AstArena.pushExtra(mut extra, mut st, elseE)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.ternary(), aux: 0, tok: qToken, a: cond, b: pairOffset)
        }
        cond
    }
}
