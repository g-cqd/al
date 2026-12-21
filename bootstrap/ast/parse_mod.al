// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` declaration & module AST builder (SH1/SH6/SH9).
///
/// Parses complete `.al` modules (`mod`, `use`, `struct`, `enum`, `pub`/`private`/`native` `fun`,
/// `throws(E)`, `spec { ... }`, `suite`/`test`) into the flat SoA `AstArena`.
mod bootstrap.ast.parse_mod

use bootstrap.abi.wire
use bootstrap.ast.arena
use bootstrap.ast.parse_computed
use bootstrap.ast.parse_expr
use bootstrap.ast.parse_ext
use bootstrap.ast.parse_family1
use bootstrap.ast.parse_protocol
use bootstrap.ast.parse_stmt
use bootstrap.lexer.lexer
use bootstrap.lexer.scanners
use bootstrap.lexer.token
use bootstrap.parser.cursor

/// Top-level declaration & module parser populating the flat SoA `AstArena`.
pub struct AstModParser {
    private static fun skipBraces(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            return
        }
        let _o: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 1
        for depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 33 { depth = depth +% 1 } else if k == 34 {
                depth = depth -% 1
            }
            let _x: u32 = AstArena.bump(tokens, &st)
        }
    }

    private static fun isOpenDelim(_ k: u8) -> bool { k == 35 || k == 37 || k == 33 }
    private static fun isCloseDelim(_ k: u8) -> bool { k == 36 || k == 38 || k == 34 }

    private static fun isZeroArgFactoryDefault(_ tokens: Span<u64>, firstIdx: u32, count: u32) -> bool {
        if count != 5 || ((firstIdx +% 4) as usize) >= tokens.count {
            return false
        }
        tokenKind(tokens[firstIdx as usize]) == 25
            && tokenKind(tokens[(firstIdx +% 1) as usize]) == 42
            && tokenKind(tokens[(firstIdx +% 2) as usize]) == 25
            && tokenKind(tokens[(firstIdx +% 3) as usize]) == 35
            && tokenKind(tokens[(firstIdx +% 4) as usize]) == 36
    }

    private static fun recordDefaultLiteral(_ tokens: Span<u64>, firstIdx: u32, count: u32) -> u32 {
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
        AstModParser.isZeroArgFactoryDefault(tokens, firstIdx: firstIdx, count: count) ? ((firstIdx +% 3) | 0x8000_0000) : 0
    }

    /// Captures a simple scalar (or negated scalar) default literal token index into `st[6]` (`0` if complex/non-literal)
    /// while advancing past `= <defaultExpr>`. Returns `4` when a default value was present.
    private static fun parseDefaultValue(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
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
            if AstModParser.isOpenDelim(k) {
                depth = depth +% 1
            }
            else if AstModParser.isCloseDelim(k) && depth > 0 {
                depth = depth -% 1
            }
            let _sk: u32 = AstArena.bump(tokens, &st)
            count = count +% 1
        }
        st[6] = AstModParser.recordDefaultLiteral(tokens, firstIdx: firstIdx, count: count)
        4
    }

    private static fun encodeDefaultAux(isMut: u32, defFlag: u32, rawEnc: u32, nameToken: u32) -> u32 {
        let defNeg: u32 = (rawEnc & 0x8000_0000) != 0 ? 8 : 0
        let tokP1: u32 = rawEnc & 0x7FFF_FFFF
        let rel: u32 = (tokP1 > 0 && (tokP1 -% 1) > nameToken) ? ((tokP1 -% 1) -% nameToken) : 0
        isMut | defFlag | defNeg | (rel < 2048 ? (rel << 4) : 0)
    }

    /// Parses one parameter. Family 1: a mode before the name (`mut x: T`, `move x: T`) no longer exists, and `self` is only
    /// written on `operator fun` / `subscript` members (`allowSelf`), which have no implicit receiver.
    private static fun parseOneParameter(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, allowSelf: bool
    ) -> u32 {
        var isMut: u32 = 0
        var owned: u32 = 0
        if allowSelf && AstFamily1.isSelfWord(src, AstArena.cur(tokens, st)) {
            let selfToken: u32 = AstArena.bump(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.parameterDeclaration(), aux: 2, tok: selfToken, a: 0, b: selfToken)
        }
        if AstFamily1.isLegacyParameterStart(src, tokens, st) {
            AstArena.fail(&st)
            return 0
        }
        let firstToken: u32 = AstArena.bump(tokens, &st)
        var nameToken: u32 = firstToken
        if tokenKind(AstArena.cur(tokens, st)) == 25 {
            nameToken = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, &st)
        }
        let typeMode: u32 = AstFamily1.typePositionMode(src, AstArena.cur(tokens, st), next: AstArena.peek(tokens, st, 1))
        if typeMode != 0 {
            if typeMode == 1 {
                isMut = 1
            }
            if typeMode == 3 {
                owned = Wire.paramOwnedFlag()
            }
            let _pm: u32 = AstArena.bump(tokens, &st)
        }
        let ty: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        let defFlag: u32 = AstModParser.parseDefaultValue(tokens, &st)
        let packedAux: u32 = AstModParser.encodeDefaultAux(isMut: isMut, defFlag: defFlag, rawEnc: st[6], nameToken: nameToken)
        AstArena.alloc(&ast, &st, kind: AstKind.parameterDeclaration(), aux: packedAux | owned, tok: nameToken, a: ty, b: firstToken)
    }

    private static fun parseParameters(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, receiver: u32,
        allowSelf: bool
    ) -> u32 {
        var params: Span<u32> = Span<u32>(stack: 32)
        var n: usize = 0
        if receiver != 0 {
            params[0] = receiver
            n = 1
        }
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
        }
        for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let pnode: u32 = AstModParser.parseOneParameter(src, tokens, &ast, &st, allowSelf: allowSelf)
            if n < params.count {
                params[n] = pnode
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _cm: u32 = AstArena.bump(tokens, &st) } else {
                break
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 {
            let _rp: u32 = AstArena.bump(tokens, &st)
        }
        st[7] = n as u32
        AstArena.commitList(&extra, &st, params, count: n)
    }

    private static fun skipThrowsClause(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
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

    private static fun isSpecClauseKw(_ src: Span<u8>, _ cur: u64) -> bool {
        AstArena.tokenIsWord(src, cur, 0x7365726975716572, len: 8)
            || AstArena.tokenIsWord(src, cur, 0x73657275736E65, len: 7)
    }

    private static fun parseSpecStep(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, clauses: inout Span<u32>, cntBox: inout Span<u32>
    ) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        if AstModParser.isSpecClauseKw(src, cur) {
            var isEns: u32 = tokenLength(cur) == 7 ? 1 : 0
            let kwTok: u32 = AstArena.bump(tokens, &st)
            let exprN: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 48 && (st[0] as usize) +% 1 < tokens.count && tokenKind(tokens[(st[0] as usize) +% 1]) == 46 {
                let _e1: u32 = AstArena.bump(tokens, &st)
                let _e2: u32 = AstArena.bump(tokens, &st)
                let _rhs: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
                isEns = 2
            }
            let cnt: usize = cntBox[0] as usize
            if exprN != 0 && cnt < clauses.count {
                clauses[cnt] = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: isEns, tok: kwTok, a: exprN, b: 0)
                cntBox[0] = (cnt +% 1) as u32
            }
            return 0
        }
        if AstArena.tokenIsWord(src, cur, 0x766964, len: 3) {
            let _d: u32 = AstArena.bump(tokens, &st)
            return 128
        }
        if AstArena.tokenIsWord(src, cur, 0x636F6C6C615F6F6E, len: 8) {
            let _na: u32 = AstArena.bump(tokens, &st)
            return 256
        }
        if tokenKind(cur) == 33 { AstParseExt.skipBraced(tokens, &st) } else {
            let _x: u32 = AstArena.bump(tokens, &st)
        }
        0
    }

    /// Parses a `spec { ... }` block, recording `effects div` (128), `effects no_alloc` (256),
    /// and every `requires <expr>` / `ensures <expr>` clause AST node into `st[6]`.
    private static fun parseSpecBlock(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        st[6] = 0
        if tokenKind(AstArena.cur(tokens, st)) != 33 {
            return 0
        }
        let _o: u32 = AstArena.bump(tokens, &st)
        var clauses: Span<u32> = Span<u32>(stack: 32)
        var cntBox: Span<u32> = Span<u32>(stack: 2)
        cntBox[0] = 0
        var flags: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let before: u32 = st[0]
            flags = flags | AstModParser.parseSpecStep(src, tokens, &ast, &extra, &st, &clauses, &cntBox)
            if st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        let cnt: usize = cntBox[0] as usize
        if cnt > 0 {
            let off: u32 = AstArena.commitList(&extra, &st, clauses, count: cnt)
            st[6] = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: off, b: cnt as u32)
            flags = flags | 512
        }
        flags
    }

    /// Parses `fun name<...>(params) throws -> R spec { ... } { body }`; `selfMode` / `keywordToken` drive
    /// Family 1 receiver synthesis (see `AstFamily1`), and `isStatic` rejects any `self` in a `static fun`.
    private static fun parseFun(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        flags: u32, selfMode: u32, keywordToken: u32, isStatic: bool
    ) -> u32 {
        let _fk: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        AstParseExt.skipAngleList(tokens, &st)
        var selfBox: Span<u32> = Span<u32>(stack: 1)
        let mode: u32 = (flags & 2) != 0 ? 0 : AstFamily1.resolveReceiver(src, tokens, &st, selfMode: selfMode, isStatic: isStatic, &selfBox)
        let receiver: u32 = mode != 0 ? AstFamily1.allocReceiver(&ast, &st, mode: mode, owned: selfMode == 2, selfToken: selfBox[0], keywordToken: keywordToken) : 0
        let pOffset: u32 = AstModParser.parseParameters(src, tokens, &ast, &extra, &st, receiver: receiver, allowSelf: false)
        let pCount: u32 = st[7]
        let tf: u32 = AstModParser.skipThrowsClause(src, tokens, &ast, &st)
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
            divFlag = AstModParser.parseSpecBlock(src, tokens, &ast, &extra, &st)
            specNode = st[6]
        }
        var body: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            body = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        }
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pOffset)
        AstArena.pushExtra(&extra, &st, pCount)
        AstArena.pushExtra(&extra, &st, returnType)
        AstArena.pushExtra(&extra, &st, specNode)
        AstArena.pushExtra(&extra, &st, throwsTypeNode)
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration(), aux: flags | tf | divFlag, tok: nameToken, a: metadataOffset, b: body)
    }

    private static fun isKnownUpperType(_ src: Span<u8>, _ tok: u64) -> bool {
        if AstArena.tokenIsWord(src, tok, 0x6E617053, len: 4) {
            return true
        }
        let off: usize = tokenOffset(tok)
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    private static fun skipOperatorMember(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) {
        let _op: u32 = AstArena.bump(tokens, &st)
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let _sk: u32 = AstArena.bump(tokens, &st)
        }
        let hadSpec: bool = st[0] > 0 && AstArena.tokenIsWord(src, tokens[(st[0] -% 1) as usize], 0x63657073, len: 4)
        AstModParser.skipBraces(tokens, &st)
        if hadSpec && tokenKind(AstArena.cur(tokens, st)) == 33 {
            AstModParser.skipBraces(tokens, &st)
        }
    }

    private static fun parseConstAsFun(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32
    ) -> u32 {
        let _ck: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 41 {
            AstArena.fail(&st)
            return 0
        }
        let _cl: u32 = AstArena.bump(tokens, &st)
        let returnType: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 47 {
            AstArena.fail(&st)
            return 0
        }
        let _eq: u32 = AstArena.bump(tokens, &st)
        let valExpr: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        let es: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement(), aux: 0, tok: nameToken, a: valExpr, b: 0)
        let off: u32 = st[2]
        AstArena.pushExtra(&extra, &st, es)
        let body: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 1, tok: nameToken, a: off, b: 1)
        let metaOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, returnType)
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, 0)
        // Flag bit 11 (`0x800`) marks compile-time `static let` / module-level `let` constant!
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration(), aux: (flags & 9) | 0x800, tok: nameToken, a: metaOff, b: body)
    }

    private static fun parseFieldMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, mflags: u32) -> u32 {
        let mk: u8 = tokenKind(AstArena.cur(tokens, st))
        if mk == 11 || mk == 12 {
            let _kv: u32 = AstArena.bump(tokens, &st)
        }
        let ftok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _c: u32 = AstArena.bump(tokens, &st)
        }
        let fty: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        // Bit 1 (`2`) encodes `var` (mutable field) alongside bit 0 (`pub`) and bit 3 (`private`).
        AstArena.alloc(&ast, &st, kind: AstKind.fieldDeclaration(), aux: mflags | (mk == 12 ? 2 : 0), tok: ftok, a: fty, b: 0)
    }

    private static fun parseInvariantBlock(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let invTok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, &st)
        }
        var preds: Span<u32> = Span<u32>(stack: 32)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let before: u32 = st[0]
            if tokenKind(AstArena.cur(tokens, st)) == 40 {
                let _sc: u32 = AstArena.bump(tokens, &st)
                continue
            }
            let pred: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if pred != 0 && n < preds.count {
                preds[n] = pred
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 40 {
                let _sc2: u32 = AstArena.bump(tokens, &st)
            }
            if st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        let off: u32 = AstArena.commitList(&extra, &st, preds, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.invariantDeclaration(), aux: 0, tok: invTok, a: off, b: n as u32)
    }

    private static fun parseInitMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32) -> u32 {
        let nameToken: u32 = AstArena.bump(tokens, &st)
        AstParseExt.skipAngleList(tokens, &st)
        let pOffset: u32 = AstModParser.parseParameters(src, tokens, &ast, &extra, &st, receiver: 0, allowSelf: false)
        let pCount: u32 = st[7]
        let tf: u32 = AstModParser.skipThrowsClause(src, tokens, &ast, &st)
        let throwsTypeNode: u32 = st[6]
        var divFlag: u32 = 0
        var specNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, &st)
            divFlag = AstModParser.parseSpecBlock(src, tokens, &ast, &extra, &st)
            specNode = st[6]
        }
        var body: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            body = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        }
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pOffset)
        AstArena.pushExtra(&extra, &st, pCount)
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, specNode)
        AstArena.pushExtra(&extra, &st, throwsTypeNode)
        // Flag bit 16 marks `init(...)` so sema/emit give it `Self` (`%al_obj`) return type!
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration(), aux: flags | tf | divFlag | 16, tok: nameToken, a: metadataOffset, b: body)
    }

    private static fun operatorSuffixCode(_ kind: u8) -> u32 {
        switch kind {
            case 48 { 1 } // ==
            case 45 { 2 } // <
            case 52 { 3 } // +
            case 53 { 4 } // -
            case 54 { 5 } // *
            case 55 { 6 } // /
            default { 0 }
        }
    }

    private static fun parseOperatorMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32) -> u32 {
        let opKw: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 4 {
            AstModParser.skipOperatorMember(src, tokens, &st)
            return 0
        }
        let _fk: u32 = AstArena.bump(tokens, &st)
        let opKind: u8 = tokenKind(AstArena.cur(tokens, st))
        let opCode: u32 = AstModParser.operatorSuffixCode(opKind)
        if opCode == 0 {
            AstModParser.skipOperatorMember(src, tokens, &st)
            return 0
        }
        let opTok: u32 = AstArena.bump(tokens, &st)
        let pOffset: u32 = AstModParser.parseParameters(src, tokens, &ast, &extra, &st, receiver: 0, allowSelf: true)
        let pCount: u32 = st[7]
        let tf: u32 = AstModParser.skipThrowsClause(src, tokens, &ast, &st)
        let throwsTypeNode: u32 = st[6]
        var returnType: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 72 {
            let _ar: u32 = AstArena.bump(tokens, &st)
            returnType = AstExprParser.parseType(src, tokens, &ast, &st)
        }
        var divFlag: u32 = 0
        var specNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, &st)
            divFlag = AstModParser.parseSpecBlock(src, tokens, &ast, &extra, &st)
            specNode = st[6]
        }
        var body: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            body = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        }
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pOffset)
        AstArena.pushExtra(&extra, &st, pCount)
        AstArena.pushExtra(&extra, &st, returnType)
        AstArena.pushExtra(&extra, &st, specNode)
        AstArena.pushExtra(&extra, &st, throwsTypeNode)
        let _keep: u32 = opKw
        // Encode operator code (1..6) in aux bits 5..7 (`opCode << 5`)!
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration(), aux: flags | tf | divFlag | (opCode << 5), tok: opTok, a: metadataOffset, b: body)
    }

    private static fun skipConcurrencyModifiers(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) {
        for true limit 8 {
            let cur: u64 = AstArena.cur(tokens, st)
            if AstArena.tokenIsWord(src, cur, 0x636E797361, len: 5) {
                let _a: u32 = AstArena.bump(tokens, &st)
            } else if AstArena.tokenIsWord(src, cur, 0x646574616C6F7369, len: 8) {
                let _iso: u32 = AstArena.bump(tokens, &st)
                AstModParser.skipParens(tokens, &st)
            } else if AstArena.tokenIsLongWord(src, cur, 0x616C6F73696E6F6E, 0x646574, len: 11)
                || AstArena.tokenIsLongWord(src, cur, 0x6E65727275636E6F, 0x74, len: 10)
            {
                let _cm: u32 = AstArena.bump(tokens, &st)
            } else {
                break
            }
        }
    }

    private static fun parseStaticMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, mflags: u32) -> u32 {
        let _sk: u32 = AstArena.bump(tokens, &st)
        AstModParser.skipConcurrencyModifiers(src, tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 11 {
            return AstModParser.parseConstAsFun(src, tokens, &ast, &extra, &st, flags: mflags)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 4 {
            return AstModParser.parseFun(src, tokens, &ast, &extra, &st, flags: mflags, selfMode: 0, keywordToken: 0, isStatic: true)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 12 {
            return AstComputedParser.parseStatic(src, tokens, &ast, &extra, &st, flags: mflags)
        }
        AstArena.fail(&st)
        let _bad: u32 = AstArena.bump(tokens, &st)
        0
    }

    private static fun skipAttribute(_ tokens: Span<u64>, st: inout Span<u32>) {
        let _at: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 45 {
            let _lt: u32 = AstArena.bump(tokens, &st)
            for tokenKind(AstArena.cur(tokens, st)) != 46 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
                let _ga: u32 = AstArena.bump(tokens, &st)
            }
            if tokenKind(AstArena.cur(tokens, st)) == 46 {
                let _gt: u32 = AstArena.bump(tokens, &st)
            }
        }
        AstModParser.skipParens(tokens, &st)
    }

    /// Parses `target(scalar|neon|avx2|avx512|...)` and returns a compact code in bits 12..14
    /// (`1`=scalar, `2`=neon, `3`=avx2, `4`=avx512, `5`=other). Returns `0` if not `target(`.
    private static fun parseTargetModifier(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        if !AstArena.tokenIsWord(src, cur, 0x746567726174, len: 6) {
            return 0
        }
        let _tk: u32 = AstArena.bump(tokens, &st)
        var code: u32 = 5
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, &st)
            let archTok: u64 = AstArena.cur(tokens, st)
            if AstArena.tokenIsWord(src, archTok, 0x72616C616373, len: 6) {
                code = 1
            } else if AstArena.tokenIsWord(src, archTok, 0x6E6F656E, len: 4) {
                code = 2
            } else if AstArena.tokenIsWord(src, archTok, 0x32787661, len: 4) {
                code = 3
            } else if AstArena.tokenIsWord(src, archTok, 0x323135787661, len: 6) {
                code = 4
            }
            for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 16 {
                let _sk: u32 = AstArena.bump(tokens, &st)
            }
            if tokenKind(AstArena.cur(tokens, st)) == 36 {
                let _rp: u32 = AstArena.bump(tokens, &st)
            }
        }
        code << 12
    }

    private static fun parseMemberVis(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var f: u32 = 0
        for true limit 8 {
            AstModParser.skipConcurrencyModifiers(src, tokens, &st)
            let tf: u32 = AstModParser.parseTargetModifier(src, tokens, &st)
            if tf != 0 {
                f = f | tf
                continue
            }
            let cur: u64 = AstArena.cur(tokens, st)
            if tokenKind(cur) == 3 {
                let _p: u32 = AstArena.bump(tokens, &st)
                f = f | 1
            } else if AstArena.tokenIsWord(src, cur, 0x65746176697270, len: 7) {
                let _pr: u32 = AstArena.bump(tokens, &st)
                f = f | 8
            } else if tokenKind(cur) == 32 {
                AstModParser.skipAttribute(tokens, &st)
            } else {
                break
            }
        }
        f
    }

    private static fun isInvariantBlockStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, _ curM: u64) -> bool {
        AstArena.tokenIsLongWord(src, curM, 0x6E61697261766E69, 0x74, len: 9)
            && tokenKind(AstArena.peek(tokens, st, 1)) == 33
    }

    private static fun parseSpecialMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, mflags: u32, _ curM: u64) -> u32 {
        if AstModParser.isInvariantBlockStart(src, tokens, st, curM) {
            return AstModParser.parseInvariantBlock(src, tokens, &ast, &extra, &st)
        }
        if AstArena.tokenIsWord(src, curM, 0x74696E69, len: 4) {
            return AstModParser.parseInitMember(src, tokens, &ast, &extra, &st, flags: mflags)
        }
        if AstArena.tokenIsWord(src, curM, 0x726F74617265706F, len: 8) {
            return AstModParser.parseOperatorMember(src, tokens, &ast, &extra, &st, flags: mflags)
        }
        0
    }

    private static fun parseStructMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let mflags: u32 = AstModParser.parseMemberVis(src, tokens, &st)
        let curM: u64 = AstArena.cur(tokens, st)
        if AstArena.tokenIsWord(src, curM, 0x636974617473, len: 6) {
            return AstModParser.parseStaticMember(src, tokens, &ast, &extra, &st, mflags: mflags)
        }
        if AstArena.tokenIsWord(src, curM, 0x74736E6F63, len: 5) {
            AstArena.fail(&st)
            let _bc: u32 = AstArena.bump(tokens, &st)
            return 0
        }
        let specM: u32 = AstModParser.parseSpecialMember(src, tokens, &ast, &extra, &st, mflags: mflags, curM)
        if specM != 0 {
            return specM
        }
        if AstParseExt.isSkippedMemberWord(src, curM) {
            AstModParser.skipOperatorMember(src, tokens, &st)
            return 0
        }
        if AstArena.tokenIsWord(src, curM, 0x65707974, len: 4) {
            AstParseExt.skipTypeAliasLine(tokens, &st)
            return 0
        }
        let mk: u8 = tokenKind(curM)
        if mk == 4 {
            return AstModParser.parseFun(src, tokens, &ast, &extra, &st, flags: mflags, selfMode: 1, keywordToken: 0, isStatic: false)
        }
        let receiverMode: u32 = AstFamily1.receiverModifierMode(src, curM)
        if receiverMode != 0 {
            return AstModParser.parseReceiverFun(src, tokens, &ast, &extra, &st, mflags: mflags, mode: receiverMode)
        }
        if mk == 11 || mk == 12 || mk == 25 {
            return AstModParser.parseFieldMember(src, tokens, &ast, &st, mflags: mflags)
        }
        let _sk2: u32 = AstArena.bump(tokens, &st)
        0
    }

    /// Parses one struct/enum member, appending its node(s) to `members` (a computed property may add a getter and a setter).
    private static fun appendStructMember(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        members: inout Span<u32>, at n: usize
    ) -> usize {
        if AstFamily1.isComputedVarStart(src, tokens, st) {
            return AstComputedParser.parseInstance(src, tokens, &ast, &extra, &st, &members, at: n)
        }
        let m: u32 = AstModParser.parseStructMember(src, tokens, &ast, &extra, &st)
        if m == 0 || n >= members.count {
            return n
        }
        members[n] = m
        n +% 1
    }

    /// Parses `mutating fun` / `consuming fun`; any other follower (`init`, `static`, a second modifier) is rejected.
    private static fun parseReceiverFun(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, mflags: u32, mode: u32
    ) -> u32 {
        let keywordToken: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 4 {
            AstArena.fail(&st)
            return 0
        }
        AstModParser.parseFun(src, tokens, &ast, &extra, &st, flags: mflags, selfMode: mode, keywordToken: keywordToken, isStatic: false)
    }

    private static fun parseStruct(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, isPublic: u32) -> u32 {
        let _sk: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        let isGeneric: u32 = tokenKind(AstArena.cur(tokens, st)) == 45 ? Wire.structGenericFlag() : 0
        var members: Span<u32> = Span<u32>(stack: 256)
        var n: usize = AstProtocolParser.parseConformances(src, tokens, &ast, &st, &members)
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, &st)
        }
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            n = AstModParser.appendStructMember(src, tokens, &ast, &extra, &st, &members, at: n)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        AstComputedParser.rejectAccessorClashes(src, tokens, ast, members, count: n, &st)
        let off: u32 = AstArena.commitList(&extra, &st, members, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.structDeclaration(), aux: isPublic | isGeneric, tok: nameToken, a: off, b: n as u32)
    }

    private static fun isEnumFunctionStart(_ src: Span<u8>, _ tok: u64) -> bool {
        let k: u8 = tokenKind(tok)
        k == 3 || k == 4 || AstArena.tokenIsWord(src, tok, 0x65746176697270, len: 7) || AstArena.tokenIsWord(src, tok, 0x636974617473, len: 6) || AstArena.tokenIsWord(src, tok, 0x74736E6F63, len: 5)
            || AstFamily1.receiverModifierMode(src, tok) != 0
    }

    private static fun parseEnumCase(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _ck: u32 = AstArena.bump(tokens, &st)
        let cname: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            AstModParser.skipParens(tokens, &st)
        }
        var valueE: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, &st)
            valueE = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        }
        AstArena.alloc(&ast, &st, kind: AstKind.enumCase(), aux: 0, tok: cname, a: valueE, b: 0)
    }

    private static fun parseEnum(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, isPublic: u32) -> u32 {
        let _ek: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _c: u32 = AstArena.bump(tokens, &st)
            let _bt: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, &st)
        }
        var cases: Span<u32> = Span<u32>(stack: 128)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let before: u32 = st[0]
            let curToken: u64 = AstArena.cur(tokens, st)
            if tokenKind(curToken) == 8 {
                let cn: u32 = AstModParser.parseEnumCase(src, tokens, &ast, &extra, &st)
                if n < cases.count {
                    cases[n] = cn
                    n = n +% 1
                }
            } else if AstModParser.isEnumFunctionStart(src, curToken) || AstFamily1.isComputedVarStart(src, tokens, st) {
                n = AstModParser.appendStructMember(src, tokens, &ast, &extra, &st, &cases, at: n)
            } else {
                let _sk: u32 = AstArena.bump(tokens, &st)
            }
            if st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 {
            let _rb: u32 = AstArena.bump(tokens, &st)
        }
        AstComputedParser.rejectAccessorClashes(src, tokens, ast, cases, count: n, &st)
        let off: u32 = AstArena.commitList(&extra, &st, cases, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.enumDeclaration(), aux: isPublic, tok: nameToken, a: off, b: n as u32)
    }

    private static fun skipParens(_ tokens: Span<u64>, st: inout Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 35 {
            return
        }
        let _lp: u32 = AstArena.bump(tokens, &st)
        var depth: u32 = 1
        for depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 35 { depth = depth +% 1 } else if k == 36 {
                depth = depth -% 1
            }
            let _t: u32 = AstArena.bump(tokens, &st)
        }
    }

    private static fun skipDottedPath(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let startToken: u32 = AstArena.bump(tokens, &st)
        for tokenKind(AstArena.cur(tokens, st)) == 42 limit 16 {
            let _dot: u32 = AstArena.bump(tokens, &st)
            let _seg: u32 = AstArena.bump(tokens, &st)
        }
        startToken
    }

    private static fun parseDeclModifiers(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var flags: u32 = 0
        for true limit 16 {
            let cur: u64 = AstArena.cur(tokens, st)
            if tokenKind(cur) == 32 {
                AstModParser.skipAttribute(tokens, &st)
                continue
            }
            let tf: u32 = AstModParser.parseTargetModifier(src, tokens, &st)
            if tf != 0 {
                flags = flags | tf
                continue
            }
            let f: u32 = AstParseExt.matchModifierFlag(src, cur)
            if f == 0 {
                break
            }
            let _m: u32 = AstArena.bump(tokens, &st)
            flags = flags | f
        }
        flags
    }

    private static fun parseMacroDecl(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _mk: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 4 {
            return AstModParser.parseFun(src, tokens, &ast, &extra, &st, flags: 0, selfMode: 0, keywordToken: 0, isStatic: false)
        }
        let _mn: u32 = AstArena.bump(tokens, &st)
        AstModParser.skipParens(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, &st)
            let _mb: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        }
        0
    }

    private static fun parseTopDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let flags: u32 = AstModParser.parseDeclModifiers(src, tokens, &st)
        let cur: u64 = AstArena.cur(tokens, st)
        let dk: u8 = tokenKind(cur)
        if dk == 11 {
            return AstModParser.parseConstAsFun(src, tokens, &ast, &extra, &st, flags: flags)
        }
        if dk == 12 || AstArena.tokenIsWord(src, cur, 0x74736E6F63, len: 5) {
            AstArena.fail(&st)
            let _bt: u32 = AstArena.bump(tokens, &st)
            return 0
        }
        if AstArena.tokenIsWord(src, cur, 0x6F7263616D, len: 5) {
            return AstModParser.parseMacroDecl(src, tokens, &ast, &extra, &st)
        }
        if AstArena.tokenIsWord(src, cur, 0x646E65747865, len: 6) {
            return AstModParser.parseStruct(src, tokens, &ast, &extra, &st, isPublic: flags)
        }
        if AstArena.tokenIsWord(src, cur, 0x6C6F636F746F7270, len: 8) {
            return AstProtocolParser.parseProtocol(src, tokens, &ast, &extra, &st)
        }
        if dk == 4 {
            return AstModParser.parseFun(src, tokens, &ast, &extra, &st, flags: flags, selfMode: 0, keywordToken: 0, isStatic: false)
        }
        if dk == 6 || AstArena.tokenIsWord(src, cur, 0x726F746361, len: 5) {
            return AstModParser.parseStruct(src, tokens, &ast, &extra, &st, isPublic: flags)
        }
        if dk == 7 {
            return AstModParser.parseEnum(src, tokens, &ast, &extra, &st, isPublic: flags & 1)
        }
        0
    }

    private static fun parseTestDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _tt: u32 = AstArena.bump(tokens, &st)
        var nameToken: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 29 {
            nameToken = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 16 {
            let _fk: u32 = AstArena.bump(tokens, &st)
            let varToken: u32 = AstArena.bump(tokens, &st)
            if tokenKind(AstArena.cur(tokens, st)) == 20 {
                let _ik: u32 = AstArena.bump(tokens, &st)
            }
            let iterExpr: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
            let paramFor: u32 = AstArena.alloc(&ast, &st, kind: AstKind.forIn(), aux: 0, tok: varToken, a: iterExpr, b: body)
            return AstArena.alloc(&ast, &st, kind: AstKind.testDeclaration(), aux: 1, tok: nameToken, a: paramFor, b: body)
        }
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.testDeclaration(), aux: 0, tok: nameToken, a: 0, b: body)
    }

    private static fun parseSuiteTests(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, decls: inout Span<u32>, at nIn: usize
    ) -> usize {
        var n: usize = nIn
        let _sw: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 29 {
            let _sn: u32 = AstArena.bump(tokens, &st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 33 {
            let _lb: u32 = AstArena.bump(tokens, &st)
        }
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let before: u32 = st[0]
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x73776F726874, len: 6) {
                let _tw: u32 = AstArena.bump(tokens, &st)
            }
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74736574, len: 4) {
                let td: u32 = AstModParser.parseTestDeclaration(src, tokens, &ast, &extra, &st)
                if td != 0 && n < decls.count {
                    decls[n] = td
                    n = n +% 1
                }
            } else {
                let _sk: u32 = AstArena.bump(tokens, &st)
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

    private static fun parseModuleItem(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, decls: inout Span<u32>, at nIn: usize
    ) -> usize {
        var n: usize = nIn
        let cur: u64 = AstArena.cur(tokens, st)
        if tokenKind(cur) == 2 {
            let _u: u32 = AstArena.bump(tokens, &st)
            let ut: u32 = AstModParser.skipDottedPath(tokens, &st)
            let un: u32 = AstArena.alloc(&ast, &st, kind: AstKind.useDeclaration(), aux: 0, tok: ut, a: 0, b: 0)
            if n < decls.count {
                decls[n] = un
                n = n +% 1
            }
            return n
        }
        if AstArena.tokenIsWord(src, cur, 0x74736574, len: 4) {
            let td: u32 = AstModParser.parseTestDeclaration(src, tokens, &ast, &extra, &st)
            if td != 0 && n < decls.count {
                decls[n] = td
                n = n +% 1
            }
            return n
        }
        if AstArena.tokenIsWord(src, cur, 0x6574697573, len: 5) {
            return AstModParser.parseSuiteTests(src, tokens, &ast, &extra, &st, &decls, at: n)
        }
        let d: u32 = AstModParser.parseTopDeclaration(src, tokens, &ast, &extra, &st)
        if d != 0 && n < decls.count {
            decls[n] = d
            n = n +% 1
        }
        n
    }

    /// Parses an entire tokenized `.al` module into the flat SoA `AstArena`.
    /// Returns the root `AstKind.module_node()` ID (`st[3] == 0` means zero parse errors).
    pub static fun parseModule(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        AstArena.initializeState(&st)
        var moduleToken: u32 = 0
        var decls: Span<u32> = Span<u32>(stack: 256)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let before: u32 = st[0]
            if tokenKind(AstArena.cur(tokens, st)) == 1 {
                let _m: u32 = AstArena.bump(tokens, &st)
                moduleToken = AstModParser.skipDottedPath(tokens, &st)
            } else {
                n = AstModParser.parseModuleItem(src, tokens, &ast, &extra, &st, &decls, at: n)
            }
            if st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, &st)
            }
        }
        let off: u32 = AstArena.commitList(&extra, &st, decls, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.moduleNode(), aux: n as u32, tok: moduleToken, a: off, b: n as u32)
    }

    private static fun putWord(buf: inout Span<u8>, at pos: usize, _ word: u64, len n: usize) -> usize {
        var p: usize = pos
        for i in 0..n {
            if p < buf.count {
                buf[p] = ((word >> ((i *% 8) as u64)) & 0xFF) as u8
                p = p +% 1
            }
        }
        p
    }
}

/// Exported pure-`al` C-ABI AST parser entry point (SH1/SH9).
pub fun al_parse_module_ast(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
    AstModParser.parseModule(src, tokens, &ast, &extra, &st)
}

test "AstModParser parses mod, use, pub fun with params, let & binary expr into flat SoA AST" {
    var src: Span<u8> = Span<u8>(stack: 80)
    var p: usize = 0
    p = AstModParser.putWord(&src, at: p, 0x0A6420646F6D, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x0A6120657375, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x206E756620627570, len: 8)
    p = AstModParser.putWord(&src, at: p, 0x75203A782866, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x3E2D20293436, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x7B2034367520, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x20792074656C20, len: 7)
    p = AstModParser.putWord(&src, at: p, 0x78203D20, len: 4)
    p = AstModParser.putWord(&src, at: p, 0x3B203120252B, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x0A7D207920, len: 5)
    var toks: Span<u64> = Span<u64>(stack: 128)
    var scratch: Span<u8> = Span<u8>(stack: 8)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var ast: Span<u32> = Span<u32>(stack: 512)
    var extra: Span<u32> = Span<u32>(stack: 256)
    var st: Span<u32> = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks, &ast, &extra, &st)
    p == 60 && tn > 15 && st[3] == 0 && AstArena.nodeKind(ast, root) == AstKind.moduleNode() && AstArena.nodeB(ast, root) == 2
}
