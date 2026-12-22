/// Pure-`al` recursive-descent type & Pratt expression AST builder (SH1).
///
/// Parses the full expression & type grammar used across `bootstrap/`:
/// - Types: primitives, `Span<T>`, generic `Named<T>`
/// - Primary: int/bool/str/char literals, identifiers, `(expr)`, `Type { field: val }`
/// - Postfix: calls with labeled/mut args, indexing `a[i]`, member `a.b`, casts `x as T`
/// - Unary: `-`, `!`, `~`; Binary: full precedence + adjacent `<<`/`>>`; Ternary `c ? t : e`
proven mod compiler.ast.parse_type

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_ext
use compiler.ast.parse_family1
use compiler.parser.cursor

/// Expression & type parser populating the flat SoA `AstArena`.
pub struct AstTypeParser {
    /// Synthetic binary operator codes for two-token `<<` (90) and `>>` (91).
    pub static fun op_shl() -> u32 { 90 }
    pub static fun op_shr() -> u32 { 91 }

    pub static fun tokenIsUntrusted(_ src: Span<u8>, _ tok: u64) -> bool {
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

    pub static fun parseTypeQualifiers(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var qualBits: u32 = 0
        for true limit 4 {
            let curQ: u64 = AstArena.cur(tokens, st)
            if AstArena.tokenIsWord(src, curQ, 0x746572636573, len: 6) {
                let _q: u32 = AstArena.bump(tokens, &st)
                qualBits |= 2
            }
            else if AstTypeParser.tokenIsUntrusted(src, curQ) {
                let _q1: u32 = AstArena.bump(tokens, &st)
                qualBits |= 4
            }
            else if AstArena.tokenIsWord(src, curQ, 0x7261656E696C, len: 6) {
                let _q2: u32 = AstArena.bump(tokens, &st)
                qualBits |= 8
            }
            else if AstArena.tokenIsWord(src, curQ, 0x656D6F73, len: 4) {
                let _q3: u32 = AstArena.bump(tokens, &st)
                qualBits |= 512
            }
            else {
                break
            }
        }
        qualBits
    }

    pub static fun consumeOptionalSuffix(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        if tokenKind(AstArena.cur(tokens, st)) == 44 {
            let _opt: u32 = AstArena.bump(tokens, &st)
            return 32
        }
        0
    }

    private static fun bracketHasColon(_ tokens: Span<u64>, from start: usize, to end: usize) -> bool {
        var depth: u32 = 0
        for i in start..end {
            let k: u8 = tokenKind(tokens[i])
            if k == 37 || k == 35 || k == 45 {
                depth = depth +% 1
            }
            else if (k == 38 || k == 36 || k == 46) && depth > 0 {
                depth = depth -% 1
            }
            else if k == 41 && depth == 1 {
                return true
            }
        }
        false
    }

    pub static fun parseParenOrBracketType(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, qualBits: u32, k0: u8
    ) -> u32 {
        let tok0: u32 = st[0]
        AstParseExt.skipDelimPair(tokens, &st, openKind: k0, closeKind: k0 == 37 ? 38 : 36)
        var rt: u32 = 0
        var fnBit: u32 = 0
        if k0 == 35 && tokenKind(AstArena.cur(tokens, st)) == 72 {
            let _ar: u32 = AstArena.bump(tokens, &st)
            rt = AstTypeParser.parseType(src, tokens, &ast, &st)
            fnBit = 16
        }
        let brBit: u32 = k0 == 37 ? (AstTypeParser.bracketHasColon(tokens, from: tok0 as usize, to: st[0] as usize) ? 2048 : 1024) : 0
        let tupBit: u32 = (k0 == 35 && fnBit == 0) ? 64 : 0
        let optBit: u32 = AstTypeParser.consumeOptionalSuffix(tokens, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.typeReference(), aux: qualBits | fnBit | tupBit | brBit | optBit, tok: tok0, a: rt, b: 0)
    }

    /// Parses a typed pointer (`*T`, `*void`, `(*T)?`) when `k0 == 54` (`*`).
    private static fun parsePointerType(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, qualBits: u32) -> u32 {
        let starTok: u32 = AstArena.bump(tokens, &st)
        let inner: u32 = AstTypeParser.parseType(src, tokens, &ast, &st)
        let optBit: u32 = AstTypeParser.consumeOptionalSuffix(tokens, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.typeReference(), aux: 128 | qualBits | optBit, tok: starTok, a: inner, b: 0)
    }

    /// Parses a type reference (`u64`, `Span<u8>`, `*T`, `[T]`, `(A) -> B`, `(A, B)`, `T?`).
    /// `aux`: bit 0 = generic arg, bit 1 = `secret`, bit 2 = `untrusted`, bit 3 = `linear`, bit 4 = fn, bit 5 = `?`, bit 6 = tuple, bit 7 = `*T`.
    pub static fun parseType(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let qualBits: u32 = AstTypeParser.parseTypeQualifiers(src, tokens, &st)
        let k0: u8 = tokenKind(AstArena.cur(tokens, st))
        if k0 == 54 {
            return AstTypeParser.parsePointerType(src, tokens, &ast, &st, qualBits: qualBits)
        }
        if k0 == 37 || k0 == 35 {
            return AstTypeParser.parseParenOrBracketType(src, tokens, &ast, &st, qualBits: qualBits, k0: k0)
        }
        let nameToken: u32 = AstArena.bump(tokens, &st)
        var argumentNode: u32 = 0
        var hasArgument: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 45 {
            let _lt: u32 = AstArena.bump(tokens, &st)
            argumentNode = AstTypeParser.parseType(src, tokens, &ast, &st)
            hasArgument = 1
            for tokenKind(AstArena.cur(tokens, st)) == 39 limit 8 {
                let _cm: u32 = AstArena.bump(tokens, &st)
                let _ex: u32 = AstTypeParser.parseType(src, tokens, &ast, &st)
            }
            if tokenKind(AstArena.cur(tokens, st)) == 46 {
                let _gt: u32 = AstArena.bump(tokens, &st)
            }
        }
        let optBit: u32 = AstTypeParser.consumeOptionalSuffix(tokens, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.typeReference(), aux: hasArgument | qualBits | optBit, tok: nameToken, a: argumentNode, b: 0)
    }

    /// Returns binary operator code (`0` if not binary), plus token width (`1` or `2` for `<<`/`>>`) in `st[6]`.
    pub static fun peekBinop(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let t0: u64 = AstArena.cur(tokens, st)
        let k0: u8 = tokenKind(t0)
        st[6] = 1
        if k0 == 45 {
            let t1: u64 = AstArena.peek(tokens, st, 1)
            if tokenKind(t1) == 45 && tokenAdjacent(t1) {
                st[6] = 2
                return AstTypeParser.op_shl()
            }
            return 45
        }
        if k0 == 46 {
            let t1: u64 = AstArena.peek(tokens, st, 1)
            if tokenKind(t1) == 46 && tokenAdjacent(t1) {
                st[6] = 2
                return AstTypeParser.op_shr()
            }
            return 46
        }
        switch k0 {
            case 74, 68, 66, 67, 69, 65, 48, 49, 50, 51, 52, 53, 57, 58, 60, 61, 54, 55, 56, 59, 62, 63, 64, 78 { k0 as u32 }
            default { 0 }
        }
    }

    /// Returns Pratt binding power (`1..10`) for a binary operator code, matching Stage-0 `Parser+Expr.swift`.
    pub static fun binaryPrec(_ op: u32) -> u32 {
        switch op {
            case 74 { 2 } // ==>
            case 68 { 3 } // ||
            case 66 { 4 } // &&
            case 78 { 5 } // ??
            case 48, 49, 45, 50, 46, 51 { 6 } // == != < <= > >=
            case 67, 69, 65 { 7 } // | ^ &
            case 90, 91 { 8 } // << >>
            case 52, 53, 57, 58, 60, 61 { 9 } // + - +% -% +| -|
            case 54, 55, 56, 59, 62, 63, 64 { 10 } // * / % *% *| +* ^*
            default { 0 }
        }
    }

    pub static fun tryParseTrailingNoop(_ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let trail: u64 = AstArena.cur(tokens, st)
        if st[5] != 0 || tokenNewline(trail) || tokenKind(trail) != 33 {
            return 0
        }
        let k1: u8 = tokenKind(AstArena.peek(tokens, st, 1))
        let isEmpty: bool = k1 == 34
        let isRetOnly: bool = k1 == 17 && tokenKind(AstArena.peek(tokens, st, 2)) == 34
        if isEmpty || isRetOnly {
            let lb: u32 = AstArena.bump(tokens, &st)
            if isRetOnly {
                let _rt: u32 = AstArena.bump(tokens, &st)
            }
            let _rb: u32 = AstArena.bump(tokens, &st)
            let noopVal: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 2, tok: lb, a: 0, b: 0)
            return AstArena.alloc(&ast, &st, kind: AstKind.callArgument(), aux: 0, tok: 0, a: noopVal, b: 0)
        }
        let lb2: u32 = st[0]
        AstParseExt.skipBraced(tokens, &st)
        let clsVal: u32 = AstArena.alloc(&ast, &st, kind: AstKind.closureExpression(), aux: 0, tok: lb2, a: 0, b: 0)
        AstArena.alloc(&ast, &st, kind: AstKind.callArgument(), aux: 0, tok: 0, a: clsVal, b: 0)
    }

    /// Returns `true` when `*` starts a new line AND is tightly attached to its operand (`*p = v`),
    /// so semicolon-free `al` parses it as a new dereference statement rather than binary multiply.
    pub static fun isNewlinePrefixStar(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, op: u32) -> bool {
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

    /// Pops pending binary operators with binding power `>= minPrec` onto `lhs`.
    pub static fun popPendingBinops(
        ast: inout Span<u32>, st: inout Span<u32>, _ valStack: Span<u32>, _ opStack: Span<u32>,
        _ tokStack: Span<u32>, _ precStack: Span<u32>, spBox: inout Span<u64>, minPrec: u32, lhsIn: u32
    ) -> u32 {
        var lhs: u32 = lhsIn
        var sp = spBox[0] as usize
        for sp > 0 && precStack[sp -% 1] >= minPrec limit 64 {
            sp -%= 1
            lhs = AstArena.alloc(&ast, &st, kind: AstKind.binary(), aux: opStack[sp], tok: tokStack[sp], a: valStack[sp], b: lhs)
        }
        spBox[0] = sp as u64
        lhs
    }

    /// Returns `true` iff any top-level statement in block `blk` unconditionally exits the scope.
    pub static fun blockExitsScope(_ ast: Span<u32>, _ extra: Span<u32>, _ blk: u32) -> bool {
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            let sk: u32 = AstArena.nodeKind(ast, extra[off +% i])
            if sk == AstKind.returnStatement() || sk == AstKind.throwStatement()
                || sk == AstKind.breakStatement() || sk == AstKind.continueStatement() {
                return true
            }
        }
        false
    }

    /// Skips trailing loop clauses until `{` and returns `1` if `limit` appears.
    pub static fun skipLoopClausesHasLimit(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var hasLimit: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74696D696C, len: 5) {
                hasLimit = 1
            }
            let _sk: u32 = AstArena.bump(tokens, &st)
        }
        hasLimit
    }

    /// Parses a bare trailing closure call (`foo { ... }`) without parentheses.
    pub static fun parseBareTrailingCall(
        _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, expr: u32, cur: u64
    ) -> u32 {
        let ek: u32 = AstArena.nodeKind(ast, expr)
        if tokenNewline(cur) || st[5] != 0 || (ek != AstKind.ident() && ek != AstKind.member()) {
            return 0
        }
        let trArg: u32 = AstTypeParser.tryParseTrailingNoop(tokens, &ast, &st)
        if trArg == 0 {
            return 0
        }
        let argOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, trArg)
        AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: 1, tok: AstArena.nodeToken(ast, trArg), a: expr, b: argOff)
    }

    pub static fun parseExclusiveArgPrefix(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        if AstFamily1.isExclusiveArgument(tokens, st) {
            let _m: u32 = AstArena.bump(tokens, &st)
            return 1
        }
        if AstFamily1.isLegacyCallArgument(src, tokens, st) {
            AstArena.fail(&st)
            let _bad: u32 = AstArena.bump(tokens, &st)
            return 1
        }
        0
    }
}

test "AstTypeParser recognizes exclusive & prefix and flags legacy inout argument prefix" {
    let src: Span<u8> = "&x inout y"
    var toks = Span<u64>(stack: 5)
    toks[0] = ((65 as u64) << 56) | ((1 as u64) << 32) | 0
    toks[1] = ((25 as u64) << 56) | ((1 as u64) << 32) | 1
    toks[2] = ((25 as u64) << 56) | ((5 as u64) << 32) | 3
    toks[3] = ((25 as u64) << 56) | ((1 as u64) << 32) | 9
    toks[4] = 0
    var st = Span<u32>(stack: 8)
    expect(AstTypeParser.parseExclusiveArgPrefix(src, toks, &st) == 1 && st[3] == 0 && st[0] == 1)
    st[0] = 2
    expect(AstTypeParser.parseExclusiveArgPrefix(src, toks, &st) == 1 && st[3] != 0)
}
