/// `al` declaration & module AST builder (SH1/SH6/SH9).
///
/// Parses complete `.al` modules (`mod`, `use`, `struct`, `enum`, `pub`/`private`/`native` `fun`,
/// `throws(E)`, `spec { ... }`, `suite`/`test`) into the flat SoA `AstArena`.
proven mod compiler.ast.parse_mod_fn

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_computed
use compiler.ast.parse_expr
use compiler.ast.parse_ext
use compiler.ast.parse_family1
use compiler.ast.parse_stmt
use compiler.lexer.lexer
use compiler.lexer.scanners
use compiler.lexer.token
use compiler.parser.cursor

/// Top-level declaration & module parser populating the flat SoA `AstArena`.
pub struct AstModFn {
    pub static fun skipBraces(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            return
        }
        let _o: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 1
        for depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 33 {
                depth = depth +% 1
            }
            else if k == 34 {
                depth -%= 1
            }
            let _x: u32 = AstArena.bump(tokens, &st)
        }
    }

    pub static fun isOpenDelim(_ k: u8) -> bool { k == 35 || k == 37 || k == 33 }
    pub static fun isCloseDelim(_ k: u8) -> bool { k == 36 || k == 38 || k == 34 }

    pub static fun isZeroArgFactoryDefault(_ tokens: Span<u64>, firstIdx: u32, count: u32) -> bool {
        if count != 5 || ((firstIdx +% 4) as usize) >= tokens.count {
            return false
        }
        tokenKind(tokens[firstIdx as usize]) == 25
            && tokenKind(tokens[(firstIdx +% 1) as usize]) == 42
            && tokenKind(tokens[(firstIdx +% 2) as usize]) == 25
            && tokenKind(tokens[(firstIdx +% 3) as usize]) == 35
            && tokenKind(tokens[(firstIdx +% 4) as usize]) == 36
    }

    pub static fun recordDefaultLiteral(_ tokens: Span<u64>, firstIdx: u32, count: u32) -> u32 {
        if count == 1 {
            return firstIdx +% 1
        }
        if count == 2 && (firstIdx as usize) < tokens.count {
            let k0: u8 = tokenKind(tokens[firstIdx as usize])
            if k0 == 53 {
                return (firstIdx +% 2) | 0x8000_0000
            }
            if k0 == 42 {
                return firstIdx +% 2
            }
        }
        if count == 3 && ((firstIdx +% 2) as usize) < tokens.count
            && tokenKind(tokens[firstIdx as usize]) == 25
            && tokenKind(tokens[(firstIdx +% 1) as usize]) == 42
            && tokenKind(tokens[(firstIdx +% 2) as usize]) == 25
        {
            return firstIdx +% 3
        }
        AstModFn.isZeroArgFactoryDefault(tokens, firstIdx: firstIdx, count: count) ? ((firstIdx +% 3) | 0x8000_0000) : 0
    }

    /// Captures a simple scalar (or negated scalar) default literal token index into `st[6]` (`0` if complex/non-literal)
    /// while advancing past `= <defaultExpr>`. Returns `4` when a default value was present.
    pub static fun parseDefaultValue(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        st[6] = 0
        if tokenKind(AstArena.cur(tokens, st)) != 47 {
            return 0
        }
        let _eq: u32 = AstArena.bump(tokens, &st)
        let firstIdx: u32 = st[0]
        var count: u32 = 0
        var depth: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if depth == 0 && (k == 39 || k == 36) {
                break
            }
            if AstModFn.isOpenDelim(k) {
                depth +%= 1
            }
            else if AstModFn.isCloseDelim(k) && depth > 0 {
                depth -%= 1
            }
            let _sk: u32 = AstArena.bump(tokens, &st)
            count +%= 1
        }
        st[6] = AstModFn.recordDefaultLiteral(tokens, firstIdx: firstIdx, count: count)
        4
    }

    pub static fun encodeDefaultAux(isMut: u32, defFlag: u32, rawEnc: u32, nameToken: u32) -> u32 {
        let defNeg: u32 = (rawEnc & 0x8000_0000) != 0 ? 8 : 0
        let tokP1: u32 = rawEnc & 0x7FFF_FFFF
        let rel: u32 = (tokP1 > 0 && (tokP1 -% 1) > nameToken) ? ((tokP1 -% 1) -% nameToken) : 0
        isMut | defFlag | defNeg | (rel < 2048 ? (rel << 4) : 0)
    }

    private static fun consumeParamPrefix(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        if AstArena.tokenMatches(src, AstArena.cur(tokens, st), b"consuming") {
            let _ck: u32 = AstArena.bump(tokens, &st)
            return Wire.paramOwnedFlag()
        }
        0
    }

    /// Parses one parameter. Family 1: a mode before the name (`mut x: T`, `move x: T`) no longer exists, and `self` is only
    /// written on `operator fun` / `subscript` members (`allowSelf`), which have no implicit receiver.
    private static fun parseTypePositionMode(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, isMutOut: inout Span<u32>, ownedOut: inout Span<u32>) -> bool {
        let tm: u32 = AstFamily1.typePositionMode(src, AstArena.cur(tokens, st), next: AstArena.peek(tokens, st, 1))
        if tm == 4 {
            AstArena.fail(&st)
            return false
        }
        if tm != 0 {
            if tm == 1 {
                isMutOut[0] = 1
            } else if tm == 3 {
                ownedOut[0] = Wire.paramOwnedFlag()
            }
            let _pm: u32 = AstArena.bump(tokens, &st)
        }
        true
    }

    pub static fun parseOneParameter(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, allowSelf: bool
    ) -> u32 {
        var isMut = Span<u32>(stack: 1)
        if allowSelf && AstFamily1.isSelfWord(src, AstArena.cur(tokens, st)) {
            let selfToken: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.parameterDeclaration(), aux: 2, tok: selfToken, a: 0, b: selfToken)
        }
        if allowSelf && tokenKind(AstArena.cur(tokens, st)) == 13 && AstFamily1.isSelfWord(src, AstArena.peek(tokens, st, 1)) {
            let _mk: u32 = AstArena.bump(tokens, &st)
            let selfToken: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.parameterDeclaration(), aux: 3, tok: selfToken, a: 0, b: selfToken)
        }
        if AstFamily1.isLegacyParameterStart(src, tokens, st) {
            AstArena.fail(&st)
            return 0
        }
        var owned = Span<u32>(stack: 1)
        owned[0] = AstModFn.consumeParamPrefix(src, tokens, &st)
        let firstToken: u32 = AstArena.bump(tokens, &st)
        var nameToken: u32 = firstToken
        if tokenKind(AstArena.cur(tokens, st)) == 25 {
            nameToken = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, &st)
        }
        if !AstModFn.parseTypePositionMode(src, tokens, &st, &isMut, &owned) {
            return 0
        }
        let ty: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        let defFlag: u32 = AstModFn.parseDefaultValue(tokens, &st)
        let packedAux: u32 = AstModFn.encodeDefaultAux(isMut: isMut[0], defFlag: defFlag, rawEnc: st[6], nameToken: nameToken)
        AstArena.alloc(&ast, &st, kind: AstKind.parameterDeclaration(), aux: packedAux | owned[0], tok: nameToken, a: ty, b: firstToken)
    }

    pub static fun parseParameters(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, receiver: u32,
        allowSelf: bool
    ) -> u32 {
        var params = Span<u32>(stack: 32)
        var n: usize = 0
        if receiver != 0 {
            params[0] = receiver
            n = 1
        }
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
        }
        for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let pnode: u32 = AstModFn.parseOneParameter(src, tokens, &ast, &st, allowSelf: allowSelf)
            if n < params.count {
                params[n] = pnode
                n +%= 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 {
                let _cm: u32 = AstArena.bump(tokens, &st)
                if tokenKind(AstArena.cur(tokens, st)) == 36 {
                    break
                }
            } else {
                break
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 {
            let _rp: u32 = AstArena.bump(tokens, &st)
        }
        st[7] = n as u32
        AstArena.commitList(&extra, &st, params, count: n)
    }

    pub static fun skipThrowsClause(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        st[6] = 0
        if !AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x73776F726874, len: 6) {
            return 0
        }
        let _th: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
            st[6] = AstExprParser.parseType(src, tokens, &ast, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 36 {
                let _rp: u32 = AstArena.bump(tokens, &st)
            }
        }
        4
    }

    pub static fun isSpecClauseKw(_ src: Span<u8>, _ cur: u64) -> bool {
        AstArena.tokenIsWord(src, cur, 0x7365726975716572, len: 8)
            || AstArena.tokenIsWord(src, cur, 0x73657275736E65, len: 7)
    }

    /// Matches the 13-byte effect keyword `constant_time` (`"constant"` + `"_time"`).
    pub static fun isConstantTimeWord(_ src: Span<u8>, _ cur: u64) -> bool {
        if tokenKind(cur) != 25 || tokenLength(cur) != 13 {
            return false
        }
        let off: usize = tokenOffset(cur)
        if off +% 13 > src.count {
            return false
        }
        var lo: u64 = 0
        for i in 0..8 {
            lo = lo | ((src[off +% i] as u64) << ((i *% 8) as u64))
        }
        var hi: u64 = 0
        for j in 0..5 {
            hi = hi | ((src[off +% 8 +% j] as u64) << ((j *% 8) as u64))
        }
        lo == 0x746E6174736E6F63 && hi == 0x656D69745F
    }

    private static fun parseSpecEffectFlag(_ src: Span<u8>, _ tokens: Span<u64>, cur: u64, st: inout Span<u32>) -> u32 {
        if AstArena.tokenIsWord(src, cur, 0x766964, len: 3) {
            let _d: u32 = AstArena.bump(tokens, &st)
            return Wire.funDivFlag()
        }
        if AstArena.tokenIsWord(src, cur, 0x636F6C6C615F6F6E, len: 8) {
            let _na: u32 = AstArena.bump(tokens, &st)
            return 256
        }
        if AstArena.tokenMatches(src, cur, b"no_recursion") {
            let _nr: u32 = AstArena.bump(tokens, &st)
            return Wire.funNoRecursionFlag()
        }
        if AstModFn.isConstantTimeWord(src, cur) {
            let _ct: u32 = AstArena.bump(tokens, &st)
            return 1024
        }
        if tokenKind(cur) == 33 {
            AstParseExt.skipBraced(tokens, &st)
        }
        else {
            let _x: u32 = AstArena.bump(tokens, &st)
        }
        0
    }

    pub static fun parseSpecStep(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, clauses: inout Span<u32>, cntBox: inout Span<u32>
    ) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        if !AstModFn.isSpecClauseKw(src, cur) {
            return AstModFn.parseSpecEffectFlag(src, tokens, cur: cur, &st)
        }
        var isEns: u32 = tokenLength(cur) == 7 ? 1 : 0
        let kwTok: u32 = AstArena.bump(tokens, &st)
        let exprN: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 48 && (st[0] as usize) +% 1 < tokens.count && tokenKind(tokens[(st[0] as usize) +% 1]) == 46 {
            let _e1: u32 = AstArena.bump(tokens, &st)
            let _e2: u32 = AstArena.bump(tokens, &st)
            let _rhs: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            isEns = 2
        }
        let cnt = cntBox[0] as usize
        if exprN != 0 && cnt < clauses.count {
            clauses[cnt] = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: isEns, tok: kwTok, a: exprN, b: 0)
            cntBox[0] = (cnt +% 1) as u32
        }
        0
    }

    /// Parses a `spec { ... }` block, recording `effects div` (128), `effects no_alloc` (256),
    /// and every `requires <expr>` / `ensures <expr>` clause AST node into `st[6]`.
    pub static fun parseSpecBlock(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        st[6] = 0
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            return 0
        }
        let _o: u32 = AstArena.bump(tokens, &st)
        var clauses = Span<u32>(stack: 32)
        var cntBox = Span<u32>(stack: 2)
        cntBox[0] = 0
        var flags: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let before: u32 = st[0]
            flags |= AstModFn.parseSpecStep(src, tokens, &ast, &extra, &st, &clauses, &cntBox)
            if st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        let cnt = cntBox[0] as usize
        if cnt > 0 {
            let off: u32 = AstArena.commitList(&extra, &st, clauses, count: cnt)
            st[6] = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: off, b: cnt as u32)
            flags |= 512
        }
        flags
    }

    /// Parses `fun name<...>(params) throws -> R spec { ... } { body }`; `selfMode` / `keywordToken` drive
    /// Family 1 receiver synthesis (see `AstFamily1`), and `isStatic` rejects any `self` in a `static fun`.
    pub static fun parseFun(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        flags: u32, selfMode: u32, keywordToken: u32, isStatic: bool
    ) -> u32 {
        let _fk: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        AstParseExt.skipAngleList(tokens, &st)
        var selfBox = Span<u32>(stack: 1)
        let mode: u32 = (flags & 2) != 0 ? 0 : AstFamily1.resolveReceiver(src, tokens, &st, selfMode: selfMode, isStatic: isStatic, &selfBox)
        let receiver: u32 = mode != 0 ? AstFamily1.allocReceiver(&ast, &st, mode: mode, owned: selfMode == 2, selfToken: selfBox[0], keywordToken: keywordToken) : 0
        let pOffset: u32 = AstModFn.parseParameters(src, tokens, &ast, &extra, &st, receiver: receiver, allowSelf: false)
        let pCount: u32 = st[7]
        let tf: u32 = AstModFn.skipThrowsClause(src, tokens, &ast, &st)
        let throwsTypeNode: u32 = st[6]
        var returnType: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 72 {
            let _arr: u32 = AstArena.bump(tokens, &st)
            returnType = AstExprParser.parseType(src, tokens, &ast, &st)
        }
        var divFlag: u32 = 0
        var specNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, &st)
            divFlag = AstModFn.parseSpecBlock(src, tokens, &ast, &extra, &st)
            specNode = st[6]
        }
        var body: u32 = 0
        if (flags & 2) == 0 && tokenKind(AstArena.cur(tokens, st)) == 33 {
            body = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        }
        if (flags & 2) != 0 && tokenKind(AstArena.cur(tokens, st)) == 40 {
            let _sc: u32 = AstArena.bump(tokens, &st)
        }
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pOffset)
        AstArena.pushExtra(&extra, &st, pCount)
        AstArena.pushExtra(&extra, &st, returnType)
        AstArena.pushExtra(&extra, &st, specNode)
        AstArena.pushExtra(&extra, &st, throwsTypeNode)
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration(), aux: flags | tf | divFlag, tok: nameToken, a: metadataOffset, b: body)
    }

    /// Probes for `[pub|private] [@...] extern ["C"] {`; if matched, consumes header + `{`, stores base flags in `flagBox[0]`, and returns `true`.
    pub static fun tryParseExternBlockHeader(
        _ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, flagBox: inout Span<u32>
    ) -> bool {
        let saved: u32 = st[0]
        var flags: u32 = 2
        for true limit 8 {
            let cur: u64 = AstArena.cur(tokens, st)
            if tokenKind(cur) == 32 {
                flags |= AstParseExt.parseAttributeFlags(src, tokens, &st)
                continue
            }
            if tokenKind(cur) == 3 {
                let _p: u32 = AstArena.bump(tokens, &st)
                flags |= 1
                continue
            }
            if AstArena.tokenIsWord(src, cur, 0x65746176697270, len: 7) {
                let _pr: u32 = AstArena.bump(tokens, &st)
                flags |= 8
                continue
            }
            break
        }
        if !AstArena.tokenMatches(src, AstArena.cur(tokens, st), b"extern") {
            st[0] = saved
            return false
        }
        let _ex: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 29 {
            let _abi: u32 = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            st[0] = saved
            return false
        }
        let _lb: u32 = AstArena.bump(tokens, &st)
        flagBox[0] = flags
        true
    }

    private static fun parseExternItemMods(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var flags: u32 = 0
        for true limit 8 {
            let cur: u64 = AstArena.cur(tokens, st)
            if tokenKind(cur) == 32 {
                flags |= AstParseExt.parseAttributeFlags(src, tokens, &st)
                continue
            }
            let f: u32 = AstParseExt.matchModifierFlag(src, cur)
            if f == 0 { break }
            let _m: u32 = AstArena.bump(tokens, &st)
            if f == 2 && tokenKind(AstArena.cur(tokens, st)) == 29 {
                let _abi: u32 = AstArena.bump(tokens, &st)
            }
            flags |= f
        }
        flags
    }

    /// Parses declarations inside `extern "C" { ... }`, emitting standard `native` `funDeclaration` AST nodes into `decls`.
    pub static fun parseExternBlockBody(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, decls: inout Span<u32>, at nIn: usize, blockFlags: u32
    ) -> usize {
        var n: usize = nIn
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            let before: u32 = st[0]
            if tokenKind(AstArena.cur(tokens, st)) == 40 {
                let _sc: u32 = AstArena.bump(tokens, &st)
                continue
            }
            let itemFlags: u32 = AstModFn.parseExternItemMods(src, tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 4 {
                let fnNode: u32 = AstModFn.parseFun(src, tokens, &ast, &extra, &st, flags: blockFlags | itemFlags | 2, selfMode: 0, keywordToken: 0, isStatic: false)
                if fnNode != 0 && n < decls.count {
                    decls[n] = fnNode
                    n +%= 1
                } else if fnNode != 0 && st.count > 3 && st[3] == 0 {
                    st[3] = st[0] +% 1
                }
            }
            if st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        n
    }

    pub static fun skipParens(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 35 {
            return
        }
        let _lp: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 1
        for depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 35 {
                depth = depth +% 1
            }
            else if k == 36 {
                depth -%= 1
            }
            let _t: u32 = AstArena.bump(tokens, &st)
        }
    }
}

test "AstModFn skipParens advances past balanced nested parentheses" {
    var toks = Span<u64>(stack: 6)
    toks[0] = (35 as u64) << 56
    toks[1] = (35 as u64) << 56
    toks[2] = (36 as u64) << 56
    toks[3] = (36 as u64) << 56
    toks[4] = (25 as u64) << 56
    toks[5] = 0
    var st = Span<u32>(stack: 8)
    AstModFn.skipParens(toks, &st)
    expect(st[0] == 4)
}
