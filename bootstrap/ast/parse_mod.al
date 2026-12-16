// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` declaration & module AST builder (SH1/SH6/SH9).
///
/// Parses complete `.al` modules (`mod`, `use`, `struct`, `enum`, `pub`/`private`/`native` `fun`,
/// `throws(E)`, `spec { ... }`, `suite`/`test`) into the flat SoA `AstArena`.
mod bootstrap.ast.parse_mod

use bootstrap.lexer.token
use bootstrap.lexer.scanners
use bootstrap.lexer.lexer
use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.ast.parse_ext
use bootstrap.ast.parse_family1
use bootstrap.ast.parse_computed
use bootstrap.ast.parse_expr
use bootstrap.ast.parse_stmt

/// Top-level declaration & module parser populating the flat SoA `AstArena`.
pub struct AstModParser {
    private fun skipBraces(_ tokens: Span<u64>, mut st: Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 33 { return }
        let _o: u32 = AstArena.bump(tokens, mut st)
        var depth: u32 = 1
        for depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 33 { depth = depth +% 1 } else if k == 34 { depth = depth -% 1 }
            let _x: u32 = AstArena.bump(tokens, mut st)
        }
    }

    private fun isOpenDelim(_ k: u8) -> bool { k == 35 || k == 37 || k == 33 }
    private fun isCloseDelim(_ k: u8) -> bool { k == 36 || k == 38 || k == 34 }

    private fun isZeroArgFactoryDefault(_ tokens: Span<u64>, firstIdx: u32, count: u32) -> bool {
        if count != 5 || ((firstIdx +% 4) as usize) >= tokens.count { return false }
        tokenKind(tokens[firstIdx as usize]) == 25
            && tokenKind(tokens[(firstIdx +% 1) as usize]) == 42
            && tokenKind(tokens[(firstIdx +% 2) as usize]) == 25
            && tokenKind(tokens[(firstIdx +% 3) as usize]) == 35
            && tokenKind(tokens[(firstIdx +% 4) as usize]) == 36
    }

    private fun recordDefaultLiteral(_ tokens: Span<u64>, firstIdx: u32, count: u32) -> u32 {
        if count == 1 { return firstIdx +% 1 }
        if count == 2 && (firstIdx as usize) < tokens.count {
            let k0: u8 = tokenKind(tokens[firstIdx as usize])
            if k0 == 53 { return (firstIdx +% 2) | 0x8000_0000 }
            if k0 == 42 { return firstIdx +% 2 }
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
    private fun parseDefaultValue(_ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        st[6] = 0
        if tokenKind(AstArena.cur(tokens, st)) != 47 { return 0 }
        let _eq: u32 = AstArena.bump(tokens, mut st)
        let firstIdx: u32 = st[0]
        var count: u32 = 0
        var depth: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if depth == 0 && (k == 39 || k == 36) { break }
            if AstModParser.isOpenDelim(k) { depth = depth +% 1 }
            else if AstModParser.isCloseDelim(k) && depth > 0 { depth = depth -% 1 }
            let _sk: u32 = AstArena.bump(tokens, mut st)
            count = count +% 1
        }
        st[6] = AstModParser.recordDefaultLiteral(tokens, firstIdx: firstIdx, count: count)
        4
    }

    private fun encodeDefaultAux(isMut: u32, defFlag: u32, rawEnc: u32, nameToken: u32) -> u32 {
        let defNeg: u32 = (rawEnc & 0x8000_0000) != 0 ? 8 : 0
        let tokP1: u32 = rawEnc & 0x7FFF_FFFF
        let rel: u32 = (tokP1 > 0 && (tokP1 -% 1) > nameToken) ? ((tokP1 -% 1) -% nameToken) : 0
        isMut | defFlag | defNeg | (rel < 4096 ? (rel << 4) : 0)
    }

    private fun parseOneParameter(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut st: Span<u32>) -> u32 {
        var isMut: u32 = 0
        var owned: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 13 || AstFamily1.isMoveWord(src, AstArena.cur(tokens, st)) {
            isMut = tokenKind(AstArena.cur(tokens, st)) == 13 ? 1 : 0
            owned = isMut == 0 ? AstFamily1.ownedReceiverFlag() : 0
            let _m: u32 = AstArena.bump(tokens, mut st)
        }
        if AstFamily1.isSelfWord(src, AstArena.cur(tokens, st)) {
            let selfToken: u32 = AstArena.bump(tokens, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.parameterDeclaration(), aux: (isMut +% 2) | owned, tok: selfToken, a: 0, b: selfToken)
        }
        let firstToken: u32 = AstArena.bump(tokens, mut st)
        var nameToken: u32 = firstToken
        if tokenKind(AstArena.cur(tokens, st)) == 25 { nameToken = AstArena.bump(tokens, mut st) }
        if tokenKind(AstArena.cur(tokens, st)) == 41 { let _cl: u32 = AstArena.bump(tokens, mut st) }
        let typeMode: u32 = AstFamily1.typePositionMode(src, AstArena.cur(tokens, st), next: AstArena.peek(tokens, st, 1))
        if typeMode != 0 {
            if typeMode == 1 { isMut = 1 }
            let _pm: u32 = AstArena.bump(tokens, mut st)
        }
        let ty: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
        let defFlag: u32 = AstModParser.parseDefaultValue(tokens, mut st)
        let packedAux: u32 = AstModParser.encodeDefaultAux(isMut: isMut, defFlag: defFlag, rawEnc: st[6], nameToken: nameToken)
        AstArena.alloc(mut ast, mut st, kind: AstKind.parameterDeclaration(), aux: packedAux, tok: nameToken, a: ty, b: firstToken)
    }

    private fun parseParameters(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, receiver: u32
    ) -> u32 {
        var params: Span<u32> = Span<u32>(stack: 32)
        var n: usize = 0
        if receiver != 0 {
            params[0] = receiver
            n = 1
        }
        if tokenKind(AstArena.cur(tokens, st)) == 35 { let _lp: u32 = AstArena.bump(tokens, mut st) }
        for tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let pnode: u32 = AstModParser.parseOneParameter(src, tokens, mut ast, mut st)
            if n < params.count {
                params[n] = pnode
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 39 { let _cm: u32 = AstArena.bump(tokens, mut st) } else { break }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
        st[7] = n as u32
        AstArena.commitList(mut extra, mut st, params, count: n)
    }

    private fun skipThrowsClause(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut st: Span<u32>) -> u32 {
        if !AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x73776F726874, len: 6) { return 0 }
        let _th: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, mut st)
            let _et: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
        }
        4
    }

    private fun isSpecClauseKw(_ src: Span<u8>, _ cur: u64) -> bool {
        AstArena.tokenIsWord(src, cur, 0x7365726975716572, len: 8)
            || AstArena.tokenIsWord(src, cur, 0x73657275736E65, len: 7)
    }

    private fun parseSpecStep(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>,
        mut st: Span<u32>, mut clauses: Span<u32>, mut cntBox: Span<u32>
    ) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        if AstModParser.isSpecClauseKw(src, cur) {
            var isEns: u32 = tokenLength(cur) == 7 ? 1 : 0
            let kwTok: u32 = AstArena.bump(tokens, mut st)
            let exprN: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 48 && (st[0] as usize) +% 1 < tokens.count && tokenKind(tokens[(st[0] as usize) +% 1]) == 46 {
                let _e1: u32 = AstArena.bump(tokens, mut st)
                let _e2: u32 = AstArena.bump(tokens, mut st)
                let _rhs: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
                isEns = 2
            }
            let cnt: usize = cntBox[0] as usize
            if exprN != 0 && cnt < clauses.count {
                clauses[cnt] = AstArena.alloc(mut ast, mut st, kind: AstKind.expressionStatement(), aux: isEns, tok: kwTok, a: exprN, b: 0)
                cntBox[0] = (cnt +% 1) as u32
            }
            return 0
        }
        if AstArena.tokenIsWord(src, cur, 0x766964, len: 3) {
            let _d: u32 = AstArena.bump(tokens, mut st)
            return 128
        }
        if AstArena.tokenIsWord(src, cur, 0x636F6C6C615F6F6E, len: 8) {
            let _na: u32 = AstArena.bump(tokens, mut st)
            return 256
        }
        if tokenKind(cur) == 33 { AstParseExt.skipBraced(tokens, mut st) } else { let _x: u32 = AstArena.bump(tokens, mut st) }
        0
    }

    /// Parses a `spec { ... }` block, recording `effects div` (128), `effects no_alloc` (256),
    /// and every `requires <expr>` / `ensures <expr>` clause AST node into `st[6]`.
    private fun parseSpecBlock(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        st[6] = 0
        if tokenKind(AstArena.cur(tokens, st)) != 33 { return 0 }
        let _o: u32 = AstArena.bump(tokens, mut st)
        var clauses: Span<u32> = Span<u32>(stack: 32)
        var cntBox: Span<u32> = Span<u32>(stack: 2)
        cntBox[0] = 0
        var flags: u32 = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let before: u32 = st[0]
            flags = flags | AstModParser.parseSpecStep(src, tokens, mut ast, mut extra, mut st, mut clauses, mut cntBox)
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let cnt: usize = cntBox[0] as usize
        if cnt > 0 {
            let off: u32 = AstArena.commitList(mut extra, mut st, clauses, count: cnt)
            st[6] = AstArena.alloc(mut ast, mut st, kind: AstKind.block(), aux: 0, tok: 0, a: off, b: cnt as u32)
            flags = flags | 512
        }
        flags
    }

    /// Parses `fun name<...>(params) throws -> R spec { ... } { body }`; `selfMode` / `keywordToken` drive
    /// Family 1 receiver synthesis (see `AstFamily1`), and `isStatic` rejects any `self` in a `static fun`.
    private fun parseFun(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>,
        flags: u32, selfMode: u32, keywordToken: u32, isStatic: bool
    ) -> u32 {
        let _fk: u32 = AstArena.bump(tokens, mut st)
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        AstParseExt.skipAngleList(tokens, mut st)
        var selfBox: Span<u32> = Span<u32>(stack: 1)
        let mode: u32 = (flags & 2) != 0 ? 0 : AstFamily1.resolveReceiver(src, tokens, mut st, selfMode: selfMode, isStatic: isStatic, mut selfBox)
        let receiver: u32 = mode != 0 ? AstFamily1.allocReceiver(mut ast, mut st, mode: mode, owned: selfMode == 2, selfToken: selfBox[0], keywordToken: keywordToken) : 0
        let pOffset: u32 = AstModParser.parseParameters(src, tokens, mut ast, mut extra, mut st, receiver: receiver)
        let pCount: u32 = st[7]
        let tf: u32 = AstModParser.skipThrowsClause(src, tokens, mut ast, mut st)
        var returnType: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 72 {
            let _arr: u32 = AstArena.bump(tokens, mut st)
            returnType = AstExprParser.parseType(src, tokens, mut ast, mut st)
        }
        var divFlag: u32 = 0
        var specNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, mut st)
            divFlag = AstModParser.parseSpecBlock(src, tokens, mut ast, mut extra, mut st)
            specNode = st[6]
        }
        var body: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 33 { body = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st) }
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(mut extra, mut st, pOffset)
        AstArena.pushExtra(mut extra, mut st, pCount)
        AstArena.pushExtra(mut extra, mut st, returnType)
        AstArena.pushExtra(mut extra, mut st, specNode)
        AstArena.alloc(mut ast, mut st, kind: AstKind.funDeclaration(), aux: flags | tf | divFlag, tok: nameToken, a: metadataOffset, b: body)
    }

    private fun isKnownUpperType(_ src: Span<u8>, _ tok: u64) -> bool {
        if AstArena.tokenIsWord(src, tok, 0x6E617053, len: 4) { return true }
        let off: usize = tokenOffset(tok)
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    private fun skipOperatorMember(_ src: Span<u8>, _ tokens: Span<u64>, mut st: Span<u32>) {
        let _op: u32 = AstArena.bump(tokens, mut st)
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let _sk: u32 = AstArena.bump(tokens, mut st)
        }
        let hadSpec: bool = st[0] > 0 && AstArena.tokenIsWord(src, tokens[(st[0] -% 1) as usize], 0x63657073, len: 4)
        AstModParser.skipBraces(tokens, mut st)
        if hadSpec && tokenKind(AstArena.cur(tokens, st)) == 33 { AstModParser.skipBraces(tokens, mut st) }
    }

    private fun parseConstAsFun(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, flags: u32
    ) -> u32 {
        let _ck: u32 = AstArena.bump(tokens, mut st)
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) != 41 {
            AstArena.fail(mut st)
            return 0
        }
        let _cl: u32 = AstArena.bump(tokens, mut st)
        let returnType: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
        if tokenKind(AstArena.cur(tokens, st)) != 47 {
            AstArena.fail(mut st)
            return 0
        }
        let _eq: u32 = AstArena.bump(tokens, mut st)
        let valExpr: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
        let es: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.expressionStatement(), aux: 0, tok: nameToken, a: valExpr, b: 0)
        let off: u32 = st[2]
        AstArena.pushExtra(mut extra, mut st, es)
        let body: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.block(), aux: 1, tok: nameToken, a: off, b: 1)
        let metaOff: u32 = st[2]
        AstArena.pushExtra(mut extra, mut st, 0)
        AstArena.pushExtra(mut extra, mut st, 0)
        AstArena.pushExtra(mut extra, mut st, returnType)
        AstArena.pushExtra(mut extra, mut st, 0)
        // Flag bit 11 (`0x800`) marks compile-time `static let` / module-level `let` constant!
        AstArena.alloc(mut ast, mut st, kind: AstKind.funDeclaration(), aux: (flags & 9) | 0x800, tok: nameToken, a: metaOff, b: body)
    }

    private fun parseFieldMember(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut st: Span<u32>, mflags: u32) -> u32 {
        let mk: u8 = tokenKind(AstArena.cur(tokens, st))
        if mk == 11 || mk == 12 { let _kv: u32 = AstArena.bump(tokens, mut st) }
        let ftok: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 { let _c: u32 = AstArena.bump(tokens, mut st) }
        let fty: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
        // Bit 1 (`2`) encodes `var` (mutable field) alongside bit 0 (`pub`) and bit 3 (`private`).
        AstArena.alloc(mut ast, mut st, kind: AstKind.fieldDeclaration(), aux: mflags | (mk == 12 ? 2 : 0), tok: ftok, a: fty, b: 0)
    }

    private fun parseInvariantBlock(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let invTok: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        var preds: Span<u32> = Span<u32>(stack: 32)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let before: u32 = st[0]
            if tokenKind(AstArena.cur(tokens, st)) == 40 {
                let _sc: u32 = AstArena.bump(tokens, mut st)
                continue
            }
            let pred: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            if pred != 0 && n < preds.count {
                preds[n] = pred
                n = n +% 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 40 { let _sc2: u32 = AstArena.bump(tokens, mut st) }
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commitList(mut extra, mut st, preds, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.invariantDeclaration(), aux: 0, tok: invTok, a: off, b: n as u32)
    }

    private fun parseInitMember(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, flags: u32) -> u32 {
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        AstParseExt.skipAngleList(tokens, mut st)
        let pOffset: u32 = AstModParser.parseParameters(src, tokens, mut ast, mut extra, mut st, receiver: 0)
        let pCount: u32 = st[7]
        let tf: u32 = AstModParser.skipThrowsClause(src, tokens, mut ast, mut st)
        var divFlag: u32 = 0
        var specNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, mut st)
            divFlag = AstModParser.parseSpecBlock(src, tokens, mut ast, mut extra, mut st)
            specNode = st[6]
        }
        var body: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 33 { body = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st) }
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(mut extra, mut st, pOffset)
        AstArena.pushExtra(mut extra, mut st, pCount)
        AstArena.pushExtra(mut extra, mut st, 0)
        AstArena.pushExtra(mut extra, mut st, specNode)
        // Flag bit 16 marks `init(...)` so sema/emit give it `Self` (`%al_obj`) return type!
        AstArena.alloc(mut ast, mut st, kind: AstKind.funDeclaration(), aux: flags | tf | divFlag | 16, tok: nameToken, a: metadataOffset, b: body)
    }

    private fun operatorSuffixCode(_ kind: u8) -> u32 {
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

    private fun parseOperatorMember(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, flags: u32) -> u32 {
        let opKw: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) != 4 {
            AstModParser.skipOperatorMember(src, tokens, mut st)
            return 0
        }
        let _fk: u32 = AstArena.bump(tokens, mut st)
        let opKind: u8 = tokenKind(AstArena.cur(tokens, st))
        let opCode: u32 = AstModParser.operatorSuffixCode(opKind)
        if opCode == 0 {
            AstModParser.skipOperatorMember(src, tokens, mut st)
            return 0
        }
        let opTok: u32 = AstArena.bump(tokens, mut st)
        let pOffset: u32 = AstModParser.parseParameters(src, tokens, mut ast, mut extra, mut st, receiver: 0)
        let pCount: u32 = st[7]
        let tf: u32 = AstModParser.skipThrowsClause(src, tokens, mut ast, mut st)
        var returnType: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 72 {
            let _ar: u32 = AstArena.bump(tokens, mut st)
            returnType = AstExprParser.parseType(src, tokens, mut ast, mut st)
        }
        var divFlag: u32 = 0
        var specNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, mut st)
            divFlag = AstModParser.parseSpecBlock(src, tokens, mut ast, mut extra, mut st)
            specNode = st[6]
        }
        var body: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 33 { body = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st) }
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(mut extra, mut st, pOffset)
        AstArena.pushExtra(mut extra, mut st, pCount)
        AstArena.pushExtra(mut extra, mut st, returnType)
        AstArena.pushExtra(mut extra, mut st, specNode)
        let _keep: u32 = opKw
        // Encode operator code (1..6) in aux bits 5..7 (`opCode << 5`)!
        AstArena.alloc(mut ast, mut st, kind: AstKind.funDeclaration(), aux: flags | tf | divFlag | (opCode << 5), tok: opTok, a: metadataOffset, b: body)
    }

    private fun parseStaticMember(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, mflags: u32) -> u32 {
        let _sk: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 11 {
            return AstModParser.parseConstAsFun(src, tokens, mut ast, mut extra, mut st, flags: mflags)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 4 {
            return AstModParser.parseFun(src, tokens, mut ast, mut extra, mut st, flags: mflags, selfMode: 0, keywordToken: 0, isStatic: true)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 12 {
            return AstComputedParser.parseStatic(src, tokens, mut ast, mut extra, mut st, flags: mflags)
        }
        AstArena.fail(mut st)
        let _bad: u32 = AstArena.bump(tokens, mut st)
        0
    }

    private fun parseMemberVis(_ src: Span<u8>, _ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        var f: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 3 {
            let _p: u32 = AstArena.bump(tokens, mut st)
            f = 1
        }
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x65746176697270, len: 7) {
            let _pr: u32 = AstArena.bump(tokens, mut st)
            f = f | 8
        }
        f
    }

    private fun isInvariantBlockStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, _ curM: u64) -> bool {
        AstArena.tokenIsLongWord(src, curM, 0x6E61697261766E69, 0x74, len: 9)
            && tokenKind(AstArena.peek(tokens, st, 1)) == 33
    }

    private fun parseSpecialMember(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, mflags: u32, _ curM: u64) -> u32 {
        if AstModParser.isInvariantBlockStart(src, tokens, st, curM) {
            return AstModParser.parseInvariantBlock(src, tokens, mut ast, mut extra, mut st)
        }
        if AstArena.tokenIsWord(src, curM, 0x74696E69, len: 4) { return AstModParser.parseInitMember(src, tokens, mut ast, mut extra, mut st, flags: mflags) }
        if AstArena.tokenIsWord(src, curM, 0x726F74617265706F, len: 8) { return AstModParser.parseOperatorMember(src, tokens, mut ast, mut extra, mut st, flags: mflags) }
        0
    }

    private fun parseStructMember(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let mflags: u32 = AstModParser.parseMemberVis(src, tokens, mut st)
        let curM: u64 = AstArena.cur(tokens, st)
        if AstArena.tokenIsWord(src, curM, 0x636974617473, len: 6) { return AstModParser.parseStaticMember(src, tokens, mut ast, mut extra, mut st, mflags: mflags) }
        if AstArena.tokenIsWord(src, curM, 0x74736E6F63, len: 5) {
            AstArena.fail(mut st)
            let _bc: u32 = AstArena.bump(tokens, mut st)
            return 0
        }
        let specM: u32 = AstModParser.parseSpecialMember(src, tokens, mut ast, mut extra, mut st, mflags: mflags, curM)
        if specM != 0 { return specM }
        if AstParseExt.isSkippedMemberWord(src, curM) {
            AstModParser.skipOperatorMember(src, tokens, mut st)
            return 0
        }
        if AstArena.tokenIsWord(src, curM, 0x65707974, len: 4) {
            AstParseExt.skipTypeAliasLine(tokens, mut st)
            return 0
        }
        let mk: u8 = tokenKind(curM)
        if mk == 4 { return AstModParser.parseFun(src, tokens, mut ast, mut extra, mut st, flags: mflags, selfMode: 1, keywordToken: 0, isStatic: false) }
        let receiverMode: u32 = AstFamily1.receiverModifierMode(src, curM)
        if receiverMode != 0 { return AstModParser.parseReceiverFun(src, tokens, mut ast, mut extra, mut st, mflags: mflags, mode: receiverMode) }
        if mk == 11 || mk == 12 || mk == 25 { return AstModParser.parseFieldMember(src, tokens, mut ast, mut st, mflags: mflags) }
        let _sk2: u32 = AstArena.bump(tokens, mut st)
        0
    }

    /// Parses one struct/enum member, appending its node(s) to `members` (a computed property may add a getter and a setter).
    private fun appendStructMember(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>,
        mut members: Span<u32>, at n: usize
    ) -> usize {
        if AstFamily1.isComputedVarStart(src, tokens, st) {
            return AstComputedParser.parseInstance(src, tokens, mut ast, mut extra, mut st, mut members, at: n)
        }
        let m: u32 = AstModParser.parseStructMember(src, tokens, mut ast, mut extra, mut st)
        if m == 0 || n >= members.count { return n }
        members[n] = m
        n +% 1
    }

    /// Parses `mutating fun` / `consuming fun`; any other follower (`init`, `static`, a second modifier) is rejected.
    private fun parseReceiverFun(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, mflags: u32, mode: u32
    ) -> u32 {
        let keywordToken: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) != 4 {
            AstArena.fail(mut st)
            return 0
        }
        AstModParser.parseFun(src, tokens, mut ast, mut extra, mut st, flags: mflags, selfMode: mode, keywordToken: keywordToken, isStatic: false)
    }

    private fun parseStruct(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, isPublic: u32) -> u32 {
        let _sk: u32 = AstArena.bump(tokens, mut st)
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 { let _skc: u32 = AstArena.bump(tokens, mut st) }
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        var members: Span<u32> = Span<u32>(stack: 256)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            n = AstModParser.appendStructMember(src, tokens, mut ast, mut extra, mut st, mut members, at: n)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commitList(mut extra, mut st, members, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.structDeclaration(), aux: isPublic, tok: nameToken, a: off, b: n as u32)
    }

    private fun isEnumFunctionStart(_ src: Span<u8>, _ tok: u64) -> bool {
        let k: u8 = tokenKind(tok)
        k == 3 || k == 4 || AstArena.tokenIsWord(src, tok, 0x65746176697270, len: 7) || AstArena.tokenIsWord(src, tok, 0x636974617473, len: 6) || AstArena.tokenIsWord(src, tok, 0x74736E6F63, len: 5)
            || AstFamily1.receiverModifierMode(src, tok) != 0
    }

    private fun parseEnumCase(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let _ck: u32 = AstArena.bump(tokens, mut st)
        let cname: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 { AstModParser.skipParens(tokens, mut st) }
        var valueE: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, mut st)
            valueE = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
        }
        AstArena.alloc(mut ast, mut st, kind: AstKind.enumCase(), aux: 0, tok: cname, a: valueE, b: 0)
    }

    private fun parseEnum(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, isPublic: u32) -> u32 {
        let _ek: u32 = AstArena.bump(tokens, mut st)
        let nameToken: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _c: u32 = AstArena.bump(tokens, mut st)
            let _bt: u32 = AstExprParser.parseType(src, tokens, mut ast, mut st)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        var cases: Span<u32> = Span<u32>(stack: 128)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let before: u32 = st[0]
            let curToken: u64 = AstArena.cur(tokens, st)
            if tokenKind(curToken) == 8 {
                let cn: u32 = AstModParser.parseEnumCase(src, tokens, mut ast, mut extra, mut st)
                if n < cases.count {
                    cases[n] = cn
                    n = n +% 1
                }
            } else if AstModParser.isEnumFunctionStart(src, curToken) || AstFamily1.isComputedVarStart(src, tokens, st) {
                n = AstModParser.appendStructMember(src, tokens, mut ast, mut extra, mut st, mut cases, at: n)
            } else { let _sk: u32 = AstArena.bump(tokens, mut st) }
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commitList(mut extra, mut st, cases, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.enumDeclaration(), aux: isPublic, tok: nameToken, a: off, b: n as u32)
    }

    private fun skipParens(_ tokens: Span<u64>, mut st: Span<u32>) {
        if tokenKind(AstArena.cur(tokens, st)) != 35 { return }
        let _lp: u32 = AstArena.bump(tokens, mut st)
        var depth: u32 = 1
        for depth > 0 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let k: u8 = tokenKind(AstArena.cur(tokens, st))
            if k == 35 { depth = depth +% 1 } else if k == 36 { depth = depth -% 1 }
            let _t: u32 = AstArena.bump(tokens, mut st)
        }
    }

    private fun skipProtocol(_ tokens: Span<u64>, mut st: Span<u32>) {
        for tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 { let _t: u32 = AstArena.bump(tokens, mut st) }
        if tokenKind(AstArena.cur(tokens, st)) == 33 { AstModParser.skipBraces(tokens, mut st) }
    }

    private fun skipDottedPath(_ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        let startToken: u32 = AstArena.bump(tokens, mut st)
        for tokenKind(AstArena.cur(tokens, st)) == 42 limit 16 {
            let _dot: u32 = AstArena.bump(tokens, mut st)
            let _seg: u32 = AstArena.bump(tokens, mut st)
        }
        startToken
    }

    private fun parseDeclModifiers(_ src: Span<u8>, _ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        var flags: u32 = 0
        for true limit 8 {
            let f: u32 = AstParseExt.matchModifierFlag(src, AstArena.cur(tokens, st))
            if f == 0 { break }
            let _m: u32 = AstArena.bump(tokens, mut st)
            flags = flags | f
        }
        flags
    }

    private fun parseTopDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let flags: u32 = AstModParser.parseDeclModifiers(src, tokens, mut st)
        let cur: u64 = AstArena.cur(tokens, st)
        let dk: u8 = tokenKind(cur)
        if dk == 11 { return AstModParser.parseConstAsFun(src, tokens, mut ast, mut extra, mut st, flags: flags) }
        if dk == 12 || AstArena.tokenIsWord(src, cur, 0x74736E6F63, len: 5) {
            AstArena.fail(mut st)
            let _bt: u32 = AstArena.bump(tokens, mut st)
            return 0
        }
        if AstArena.tokenIsWord(src, cur, 0x646E65747865, len: 6) {
            return AstModParser.parseStruct(src, tokens, mut ast, mut extra, mut st, isPublic: flags)
        }
        if AstArena.tokenIsWord(src, cur, 0x6C6F636F746F7270, len: 8) {
            AstModParser.skipProtocol(tokens, mut st)
            return 0
        }
        if dk == 4 { return AstModParser.parseFun(src, tokens, mut ast, mut extra, mut st, flags: flags, selfMode: 0, keywordToken: 0, isStatic: false) }
        if dk == 6 || AstArena.tokenIsWord(src, cur, 0x726F746361, len: 5) { return AstModParser.parseStruct(src, tokens, mut ast, mut extra, mut st, isPublic: flags) }
        if dk == 7 { return AstModParser.parseEnum(src, tokens, mut ast, mut extra, mut st, isPublic: flags & 1) }
        0
    }

    private fun parseTestDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let _tt: u32 = AstArena.bump(tokens, mut st)
        var nameToken: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 29 { nameToken = AstArena.bump(tokens, mut st) }
        if tokenKind(AstArena.cur(tokens, st)) == 16 {
            let _fk: u32 = AstArena.bump(tokens, mut st)
            let varToken: u32 = AstArena.bump(tokens, mut st)
            if tokenKind(AstArena.cur(tokens, st)) == 20 { let _ik: u32 = AstArena.bump(tokens, mut st) }
            let iterExpr: u32 = AstExprParser.parseExpression(src, tokens, mut ast, mut extra, mut st)
            let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
            let paramFor: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.forIn(), aux: 0, tok: varToken, a: iterExpr, b: body)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.testDeclaration(), aux: 1, tok: nameToken, a: paramFor, b: body)
        }
        let body: u32 = AstStmtParser.parseBlock(src, tokens, mut ast, mut extra, mut st)
        AstArena.alloc(mut ast, mut st, kind: AstKind.testDeclaration(), aux: 0, tok: nameToken, a: 0, b: body)
    }

    private fun parseSuiteTests(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>,
        mut st: Span<u32>, mut decls: Span<u32>, at nIn: usize
    ) -> usize {
        var n: usize = nIn
        let _sw: u32 = AstArena.bump(tokens, mut st)
        if tokenKind(AstArena.cur(tokens, st)) == 29 { let _sn: u32 = AstArena.bump(tokens, mut st) }
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        for tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let before: u32 = st[0]
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x73776F726874, len: 6) { let _tw: u32 = AstArena.bump(tokens, mut st) }
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74736574, len: 4) {
                let td: u32 = AstModParser.parseTestDeclaration(src, tokens, mut ast, mut extra, mut st)
                if td != 0 && n < decls.count {
                    decls[n] = td
                    n = n +% 1
                }
            } else { let _sk: u32 = AstArena.bump(tokens, mut st) }
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        n
    }

    private fun parseModuleItem(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>,
        mut st: Span<u32>, mut decls: Span<u32>, at nIn: usize
    ) -> usize {
        var n: usize = nIn
        let cur: u64 = AstArena.cur(tokens, st)
        if tokenKind(cur) == 2 {
            let _u: u32 = AstArena.bump(tokens, mut st)
            let ut: u32 = AstModParser.skipDottedPath(tokens, mut st)
            let un: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.useDeclaration(), aux: 0, tok: ut, a: 0, b: 0)
            if n < decls.count {
                decls[n] = un
                n = n +% 1
            }
            return n
        }
        if AstArena.tokenIsWord(src, cur, 0x74736574, len: 4) {
            let td: u32 = AstModParser.parseTestDeclaration(src, tokens, mut ast, mut extra, mut st)
            if td != 0 && n < decls.count {
                decls[n] = td
                n = n +% 1
            }
            return n
        }
        if AstArena.tokenIsWord(src, cur, 0x6574697573, len: 5) {
            return AstModParser.parseSuiteTests(src, tokens, mut ast, mut extra, mut st, mut decls, at: n)
        }
        let d: u32 = AstModParser.parseTopDeclaration(src, tokens, mut ast, mut extra, mut st)
        if d != 0 && n < decls.count {
            decls[n] = d
            n = n +% 1
        }
        n
    }

    /// Parses an entire tokenized `.al` module into the flat SoA `AstArena`.
    /// Returns the root `AstKind.module_node()` ID (`st[3] == 0` means zero parse errors).
    pub fun parseModule(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        AstArena.initializeState(mut st)
        var moduleToken: u32 = 0
        var decls: Span<u32> = Span<u32>(stack: 256)
        var n: usize = 0
        for tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let before: u32 = st[0]
            if tokenKind(AstArena.cur(tokens, st)) == 1 {
                let _m: u32 = AstArena.bump(tokens, mut st)
                moduleToken = AstModParser.skipDottedPath(tokens, mut st)
            } else {
                n = AstModParser.parseModuleItem(src, tokens, mut ast, mut extra, mut st, mut decls, at: n)
            }
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        let off: u32 = AstArena.commitList(mut extra, mut st, decls, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.moduleNode(), aux: n as u32, tok: moduleToken, a: off, b: n as u32)
    }

    private fun putWord(mut buf: Span<u8>, at pos: usize, _ word: u64, len n: usize) -> usize {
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
pub fun al_parse_module_ast(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
    AstModParser.parseModule(src, tokens, mut ast, mut extra, mut st)
}

test "AstModParser parses mod, use, pub fun with params, let & binary expr into flat SoA AST" {
    var src: Span<u8> = Span<u8>(stack: 80)
    var p: usize = 0
    p = AstModParser.putWord(mut src, at: p, 0x0A6420646F6D, len: 6)
    p = AstModParser.putWord(mut src, at: p, 0x0A6120657375, len: 6)
    p = AstModParser.putWord(mut src, at: p, 0x206E756620627570, len: 8)
    p = AstModParser.putWord(mut src, at: p, 0x75203A782866, len: 6)
    p = AstModParser.putWord(mut src, at: p, 0x3E2D20293436, len: 6)
    p = AstModParser.putWord(mut src, at: p, 0x7B2034367520, len: 6)
    p = AstModParser.putWord(mut src, at: p, 0x20792074656C20, len: 7)
    p = AstModParser.putWord(mut src, at: p, 0x78203D20, len: 4)
    p = AstModParser.putWord(mut src, at: p, 0x3B203120252B, len: 6)
    p = AstModParser.putWord(mut src, at: p, 0x0A7D207920, len: 5)
    var toks: Span<u64> = Span<u64>(stack: 128)
    var scratch: Span<u8> = Span<u8>(stack: 8)
    let tn: usize = al_lex_tokenize(src, mut toks, mut scratch)
    var ast: Span<u32> = Span<u32>(stack: 512)
    var extra: Span<u32> = Span<u32>(stack: 256)
    var st: Span<u32> = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks, mut ast, mut extra, mut st)
    p == 60 && tn > 15 && st[3] == 0 && AstArena.nodeKind(ast, root) == AstKind.moduleNode() && AstArena.nodeB(ast, root) == 2
}
