/// `al` declaration & module AST builder (SH1/SH6/SH9).
///
/// Parses complete `.al` modules (`mod`, `use`, `struct`, `enum`, `pub`/`private`/`native` `fun`,
/// `throws(E)`, `spec { ... }`, `suite`/`test`) into the flat SoA `AstArena`.
proven mod compiler.ast.parse_mod_members

use compiler.ast.parse_mod_fn

use compiler.abi.wire
use compiler.ast.arena
use compiler.ast.parse_computed
use compiler.ast.parse_expr
use compiler.ast.parse_ext
use compiler.ast.parse_family1
use compiler.ast.parse_protocol
use compiler.ast.parse_stmt
use compiler.lexer.lexer
use compiler.lexer.scanners
use compiler.lexer.token
use compiler.parser.cursor

/// Top-level declaration & module parser populating the flat SoA `AstArena`.
pub struct AstModMembers {
    pub static fun isKnownUpperType(_ src: Span<u8>, _ tok: u64) -> bool {
        if AstArena.tokenIsWord(src, tok, 0x6E617053, len: 4) { return true }
        let off: usize = tokenOffset(tok)
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    pub static fun skipOperatorMember(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) {
        let _op: u32 = AstArena.bump(tokens, &st)
        while tokenKind(AstArena.cur(tokens, st)) != 33 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 { let _sk: u32 = AstArena.bump(tokens, &st) }
        let hadSpec: bool = st[0] > 0 && AstArena.tokenIsWord(src, tokens[(st[0] -% 1) as usize], 0x63657073, len: 4)
        AstModFn.skipBraces(tokens, &st)
        if hadSpec && tokenKind(AstArena.cur(tokens, st)) == 33 { AstModFn.skipBraces(tokens, &st) }
    }

    pub static fun parseConstAsFun(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32) -> u32 {
        let _ck: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 41 { AstArena.fail(&st)
            return 0 }
        let _cl: u32 = AstArena.bump(tokens, &st)
        let returnType: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 47 { AstArena.fail(&st)
            return 0 }
        let _eq: u32 = AstArena.bump(tokens, &st)
        let valExpr: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        let es: u32 = AstArena.alloc(&ast, &st, kind: AstKind.expressionStatement, aux: 0, tok: nameToken, a: valExpr, b: 0)
        let off: u32 = st[2]
        AstArena.pushExtra(&extra, &st, es)
        let body: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block, aux: 1, tok: nameToken, a: off, b: 1)
        let metaOff: u32 = st[2]
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, returnType)
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration, aux: (flags & 9) | Wire.funConstFlag, tok: nameToken, a: metaOff, b: body)
    }

    pub static fun parseFieldMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, mflags: u32) -> u32 {
        let mk: u8 = tokenKind(AstArena.cur(tokens, st))
        if mk == 11 || mk == 12 { let _kv: u32 = AstArena.bump(tokens, &st) }
        let ftok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 41 { let _c: u32 = AstArena.bump(tokens, &st) }
        let fty: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        var defExpr: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, &st)
            defExpr = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        }
        // Bit 1 (`2`) encodes `var` (mutable field) alongside bit 0 (`pub`) and bit 3 (`private`).
        AstArena.alloc(&ast, &st, kind: AstKind.fieldDeclaration, aux: mflags | (mk == 12 ? 2 : 0), tok: ftok, a: fty, b: defExpr)
    }

    pub static fun parseInvariantBlock(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let invTok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, &st) }
        var preds = Span<u32>(stack: 32)
        var n: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let before: u32 = st[0]
            if tokenKind(AstArena.cur(tokens, st)) == 40 {
                let _sc: u32 = AstArena.bump(tokens, &st)
                continue
            }
            let pred: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            if pred != 0 && n < preds.count {
                preds[n] = pred
                n +%= 1
            }
            if tokenKind(AstArena.cur(tokens, st)) == 40 { let _sc2: u32 = AstArena.bump(tokens, &st) }
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, &st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) }
        let off: u32 = AstArena.commitList(&extra, &st, preds, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.invariantDeclaration, aux: 0, tok: invTok, a: off, b: n as u32)
    }

    pub static fun parseInitMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32) -> u32 {
        let nameToken: u32 = AstArena.bump(tokens, &st)
        let _q: u32 = tokenKind(AstArena.cur(tokens, st)) == 44 ? AstArena.bump(tokens, &st) : 0
        AstParseExt.skipAngleList(tokens, &st)
        let pOffset: u32 = AstModFn.parseParameters(src, tokens, &ast, &extra, &st, receiver: 0, allowSelf: false)
        let pCount: u32 = st[7]
        let tf: u32 = AstModFn.skipThrowsClause(src, tokens, &ast, &st)
        let throwsTypeNode: u32 = st[6]
        var divFlag: u32 = 0
        var specNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, &st)
            divFlag = AstModFn.parseSpecBlock(src, tokens, &ast, &extra, &st)
            specNode = st[6]
        }
        let body: u32 = tokenKind(AstArena.cur(tokens, st)) == 33 ? AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st) : 0
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pOffset)
        AstArena.pushExtra(&extra, &st, pCount)
        AstArena.pushExtra(&extra, &st, 0)
        AstArena.pushExtra(&extra, &st, specNode)
        AstArena.pushExtra(&extra, &st, throwsTypeNode)
        // Flag bit 16 marks `init(...)` so sema/emit give it `Self` (`%al_obj`) return type.
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration, aux: flags | tf | divFlag | 16, tok: nameToken, a: metadataOffset, b: body)
    }

    pub static fun operatorSuffixCode(_ kind: u8) -> u32 {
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

    private static fun parseOptYieldReturnType(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>) -> u32 {
        if tokenKind(AstArena.cur(tokens, st)) != 72 { return 0 }
        let _ar: u32 = AstArena.bump(tokens, &st)
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x646C656979, len: 5) {
            let _yk: u32 = AstArena.bump(tokens, &st)
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74756D, len: 3) { AstArena.fail(&st) }
        }
        AstExprParser.parseType(src, tokens, &ast, &st)
    }

    private static fun parseOpOrSubscriptBody(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32, opCode: u32, tok: u32, recv: u32, isMutSub: bool) -> u32 {
        let pOffset: u32 = AstModFn.parseParameters(src, tokens, &ast, &extra, &st, receiver: recv, allowSelf: recv == 0)
        let pCount: u32 = st[7]
        let tf: u32 = AstModFn.skipThrowsClause(src, tokens, &ast, &st)
        let throwsTypeNode: u32 = st[6]
        var returnType: u32 = AstModMembers.parseOptYieldReturnType(src, tokens, &ast, &st)
        var divFlag: u32 = 0
        var specNode: u32 = 0
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, &st)
            divFlag = AstModFn.parseSpecBlock(src, tokens, &ast, &extra, &st)
            specNode = st[6]
        }
        let body: u32 = tokenKind(AstArena.cur(tokens, st)) == 33 ? AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st) : 0
        let isMutAddr: bool = opCode == 7 && isMutSub && pCount == 2 && returnType != 0
        if isMutAddr { returnType = AstArena.alloc(&ast, &st, kind: AstKind.typeReference, aux: 128, tok: AstArena.nodeToken(ast, returnType), a: returnType, b: 0) }
        let metadataOffset: u32 = st[2]
        AstArena.pushExtra(&extra, &st, pOffset)
        AstArena.pushExtra(&extra, &st, pCount)
        AstArena.pushExtra(&extra, &st, returnType)
        AstArena.pushExtra(&extra, &st, specNode)
        AstArena.pushExtra(&extra, &st, throwsTypeNode)
        AstArena.alloc(&ast, &st, kind: AstKind.funDeclaration, aux: flags | tf | divFlag | ((isMutAddr ? 0 : opCode) << 5), tok: tok, a: metadataOffset, b: body)
    }

    pub static fun parseSubscriptMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32, selfMode: u32, keywordToken: u32) -> u32 {
        let subTok: u32 = AstArena.bump(tokens, &st)
        var recv: u32 = 0
        if selfMode == 3 {
            recv = AstFamily1.allocReceiver(&ast, &st, mode: 3, owned: false, selfToken: AstFamily1.findSelfToken(src, tokens, from: st[0]), keywordToken: keywordToken)
        } else if !AstFamily1.hasExplicitSelf(src, tokens, st) {
            recv = AstFamily1.allocReceiver(&ast, &st, mode: 2, owned: false, selfToken: AstFamily1.findSelfToken(src, tokens, from: st[0]), keywordToken: subTok)
        }
        AstModMembers.parseOpOrSubscriptBody(src, tokens, &ast, &extra, &st, flags: flags, opCode: 7, tok: subTok, recv: recv, isMutSub: selfMode == 3)
    }

    pub static fun parseOperatorMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, flags: u32) -> u32 {
        let _opKw: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) != 4 { AstModMembers.skipOperatorMember(src, tokens, &st)
            return 0 }
        let _fk: u32 = AstArena.bump(tokens, &st)
        let opCode: u32 = AstModMembers.operatorSuffixCode(tokenKind(AstArena.cur(tokens, st)))
        if opCode == 0 { AstModMembers.skipOperatorMember(src, tokens, &st)
            return 0 }
        let opTok: u32 = AstArena.bump(tokens, &st)
        AstModMembers.parseOpOrSubscriptBody(src, tokens, &ast, &extra, &st, flags: flags, opCode: opCode, tok: opTok, recv: 0, isMutSub: false)
    }

    pub static fun skipConcurrencyModifiers(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) {
        while true limit 8 {
            let cur: u64 = AstArena.cur(tokens, st)
            if AstArena.tokenIsWord(src, cur, 0x636E797361, len: 5) {
                let _a: u32 = AstArena.bump(tokens, &st)
            } else if AstArena.tokenIsWord(src, cur, 0x646574616C6F7369, len: 8) {
                let _iso: u32 = AstArena.bump(tokens, &st)
                AstModFn.skipParens(tokens, &st)
            } else if AstArena.tokenIsLongWord(src, cur, 0x616C6F73696E6F6E, 0x646574, len: 11)
                || AstArena.tokenIsLongWord(src, cur, 0x6E65727275636E6F, 0x74, len: 10)
            {
                let _cm: u32 = AstArena.bump(tokens, &st)
            } else {
                break
            }
        }
    }

    pub static fun parseStaticMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, mflags: u32) -> u32 {
        let _sk: u32 = AstArena.bump(tokens, &st)
        AstModMembers.skipConcurrencyModifiers(src, tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 11 {
            return AstModMembers.parseConstAsFun(src, tokens, &ast, &extra, &st, flags: mflags)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 4 {
            return AstModFn.parseFun(src, tokens, &ast, &extra, &st, flags: mflags, selfMode: 0, keywordToken: 0, isStatic: true)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 12 {
            return AstComputedParser.parseStatic(src, tokens, &ast, &extra, &st, flags: mflags)
        }
        AstArena.fail(&st)
        let _bad: u32 = AstArena.bump(tokens, &st)
        0
    }

    pub static fun skipAttribute(_ tokens: Span<u64>, st: inout Span<u32>) {
        let _at: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 45 {
            let _lt: u32 = AstArena.bump(tokens, &st)
            while tokenKind(AstArena.cur(tokens, st)) != 46 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
                let _ga: u32 = AstArena.bump(tokens, &st)
            }
            if tokenKind(AstArena.cur(tokens, st)) == 46 {
                let _gt: u32 = AstArena.bump(tokens, &st)
            }
        }
        AstModFn.skipParens(tokens, &st)
    }

    private static fun isTargetArchPred(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"scalar") || AstArena.tokenMatches(src, tok, b"neon") || AstArena.tokenMatches(src, tok, b"avx2") || AstArena.tokenMatches(src, tok, b"avx512") || AstArena.tokenMatches(src, tok, b"wasm_simd") || AstArena.tokenMatches(src, tok, b"simd") || AstArena.tokenMatches(src, tok, b"arm64") || AstArena.tokenMatches(src, tok, b"x86_64") || AstArena.tokenMatches(src, tok, b"x86") || AstArena.tokenMatches(src, tok, b"riscv64") || AstArena.tokenMatches(src, tok, b"sme")
    }
    private static fun isTargetExtIsaPred(_ src: Span<u8>, _ tok: u64) -> bool {
        AstArena.tokenMatches(src, tok, b"crc32") || AstArena.tokenMatches(src, tok, b"dotprod") || AstArena.tokenMatches(src, tok, b"i8mm") || AstArena.tokenMatches(src, tok, b"bf16") || AstArena.tokenMatches(src, tok, b"fhm") || AstArena.tokenMatches(src, tok, b"sme2")
    }
    /// Validates a predicate inside `target(...)`: ISA/arch (`scalar|neon|avx2|avx512|wasm_simd|simd|arm64|x86_64|x86|riscv64|rvv|wasm32|crc32|dotprod|i8mm|bf16|fhm|sme|sme2`), OS, or pointer width.
    pub static fun isKnownTargetPredicate(_ src: Span<u8>, _ tok: u64) -> bool {
        if tokenKind(tok) != 25 { return false }
        if AstModMembers.isTargetArchPred(src, tok) || AstModMembers.isTargetExtIsaPred(src, tok) { return true }
        AstArena.tokenMatches(src, tok, b"rvv") || AstArena.tokenMatches(src, tok, b"wasm32") || AstArena.tokenMatches(src, tok, b"macos") || AstArena.tokenMatches(src, tok, b"linux") || AstArena.tokenMatches(src, tok, b"darwin") || AstArena.tokenMatches(src, tok, b"posix") || AstArena.tokenMatches(src, tok, b"ptr64") || AstArena.tokenMatches(src, tok, b"ptr32")
    }

    /// Parses `@target(<predicates>)` or legacy `target(<predicates>)` (single or comma-separated) cleanly without colliding with `Wire.funAccessorMask` (`0x2000`/`0x4000`) on struct methods.
    pub static fun parseTargetModifier(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        let isTgt: bool = AstArena.tokenIsWord(src, cur, 0x746567726174, len: 6) || (tokenKind(cur) == 32 && AstArena.tokenMatches(src, cur, b"@target"))
        if !isTgt || tokenKind(AstArena.peek(tokens, st, 1)) != 35 { return 0 }
        let _tk: u32 = AstArena.bump(tokens, &st)
        let _lp: u32 = AstArena.bump(tokens, &st)
        var saw = false
        while tokenKind(AstArena.cur(tokens, st)) != 36 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let t: u64 = AstArena.cur(tokens, st)
            if tokenKind(t) == 39 { let _c: u32 = AstArena.bump(tokens, &st)
                continue }
            if !AstModMembers.isKnownTargetPredicate(src, t) { AstArena.fail(&st) }
            saw = true
            let _p: u32 = AstArena.bump(tokens, &st)
        }
        if !saw || tokenKind(AstArena.cur(tokens, st)) != 36 { AstArena.fail(&st) }
        if tokenKind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, &st) }
        0
    }

    pub static fun parseMemberVis(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var f: u32 = 0
        while true limit 8 {
            AstModMembers.skipConcurrencyModifiers(src, tokens, &st)
            let prevPos: u32 = st[0]
            let tf: u32 = AstModMembers.parseTargetModifier(src, tokens, &st)
            if st[0] != prevPos {
                f |= tf
                continue
            }
            let cur: u64 = AstArena.cur(tokens, st)
            if tokenKind(cur) == 3 {
                let _p: u32 = AstArena.bump(tokens, &st)
                f |= 1
            } else if AstArena.tokenIsWord(src, cur, 0x65746176697270, len: 7) {
                let _pr: u32 = AstArena.bump(tokens, &st)
                f |= 8
            } else if tokenKind(cur) == 32 {
                f |= AstParseExt.parseAttributeFlags(src, tokens, &st)
            } else {
                break
            }
        }
        f
    }

    pub static fun isInvariantBlockStart(_ src: Span<u8>, _ tokens: Span<u64>, _ st: Span<u32>, _ curM: u64) -> bool {
        AstArena.tokenIsLongWord(src, curM, 0x6E61697261766E69, 0x74, len: 9)
            && tokenKind(AstArena.peek(tokens, st, 1)) == 33
    }

    pub static fun parseSpecialMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, mflags: u32, _ curM: u64) -> u32 {
        if AstModMembers.isInvariantBlockStart(src, tokens, st, curM) {
            return AstModMembers.parseInvariantBlock(src, tokens, &ast, &extra, &st)
        }
        if AstArena.tokenIsWord(src, curM, 0x74696E69, len: 4) {
            return AstModMembers.parseInitMember(src, tokens, &ast, &extra, &st, flags: mflags)
        }
        if AstArena.tokenIsWord(src, curM, 0x726F74617265706F, len: 8) {
            return AstModMembers.parseOperatorMember(src, tokens, &ast, &extra, &st, flags: mflags)
        }
        0
    }

    private static fun parseMemberDispatch(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, mflags: u32, curM: u64) -> u32 {
        let mk: u8 = tokenKind(curM)
        if mk == 4 {
            return AstModFn.parseFun(src, tokens, &ast, &extra, &st, flags: mflags, selfMode: 1, keywordToken: 0, isStatic: false)
        }
        let receiverMode: u32 = AstFamily1.receiverModifierMode(src, curM)
        if receiverMode != 0 {
            return AstModMembers.parseReceiverFun(src, tokens, &ast, &extra, &st, mflags: mflags, mode: receiverMode)
        }
        if mk == 11 || mk == 12 || mk == 25 {
            return AstModMembers.parseFieldMember(src, tokens, &ast, &extra, &st, mflags: mflags)
        }
        let _sk2: u32 = AstArena.bump(tokens, &st)
        0
    }

    pub static fun parseStructMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let mflags: u32 = AstModMembers.parseMemberVis(src, tokens, &st)
        let curM: u64 = AstArena.cur(tokens, st)
        if AstArena.tokenIsWord(src, curM, 0x636974617473, len: 6) { return AstModMembers.parseStaticMember(src, tokens, &ast, &extra, &st, mflags: mflags) }
        if AstArena.tokenIsWord(src, curM, 0x74736E6F63, len: 5) { AstArena.fail(&st)
            let _bc: u32 = AstArena.bump(tokens, &st)
            return 0 }
        let specM: u32 = AstModMembers.parseSpecialMember(src, tokens, &ast, &extra, &st, mflags: mflags, curM)
        if specM != 0 { return specM }
        if AstArena.tokenIsLongWord(src, curM, 0x7069726373627573, 0x74, len: 9) { return AstModMembers.parseSubscriptMember(src, tokens, &ast, &extra, &st, flags: mflags, selfMode: 0, keywordToken: 0) }
        if AstParseExt.isSkippedMemberWord(src, curM) { AstModMembers.skipOperatorMember(src, tokens, &st)
            return 0 }
        if tokenKind(curM) == 5 || AstArena.tokenIsWord(src, curM, 0x65707974, len: 4) { AstParseExt.skipTypeAliasLine(tokens, &st)
            return 0 }
        AstModMembers.parseMemberDispatch(src, tokens, &ast, &extra, &st, mflags: mflags, curM)
    }

    /// Parses one struct/enum member, appending its node(s) to `members` (a computed property may add a getter and a setter).
    pub static fun appendStructMember(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, members: inout Span<u32>, at n: usize) -> usize {
        if AstFamily1.isComputedVarStart(src, tokens, st) { return AstComputedParser.parseInstance(src, tokens, &ast, &extra, &st, &members, at: n) }
        let m: u32 = AstModMembers.parseStructMember(src, tokens, &ast, &extra, &st)
        if m == 0 || n >= members.count { return n }
        members[n] = m
        n +% 1
    }

    /// Parses `mutating fun`, `consuming fun`, or `mutating subscript`; any other follower is rejected.
    pub static fun parseReceiverFun(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, mflags: u32, mode: u32) -> u32 {
        let keywordToken: u32 = AstArena.bump(tokens, &st)
        if mode == 3 && AstArena.tokenIsLongWord(src, AstArena.cur(tokens, st), 0x7069726373627573, 0x74, len: 9) {
            return AstModMembers.parseSubscriptMember(src, tokens, &ast, &extra, &st, flags: mflags, selfMode: 3, keywordToken: keywordToken)
        }
        if tokenKind(AstArena.cur(tokens, st)) != 4 { AstArena.fail(&st)
            return 0 }
        AstModFn.parseFun(src, tokens, &ast, &extra, &st, flags: mflags, selfMode: mode, keywordToken: keywordToken, isStatic: false)
    }

    pub static fun parseStruct(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, isPublic: u32) -> u32 {
        let _sk: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        let isGeneric: u32 = tokenKind(AstArena.cur(tokens, st)) == 45 ? Wire.structGenericFlag : 0
        var members = Span<u32>(stack: 256)
        var n: usize = AstProtocolParser.parseConformances(src, tokens, &ast, &st, &members)
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, &st) }
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
            n = AstModMembers.appendStructMember(src, tokens, &ast, &extra, &st, &members, at: n)
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) }
        AstComputedParser.rejectAccessorClashes(src, tokens, ast, members, count: n, &st)
        let off: u32 = AstArena.commitList(&extra, &st, members, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.structDeclaration, aux: isPublic | isGeneric, tok: nameToken, a: off, b: n as u32)
    }

    pub static fun isEnumFunctionStart(_ src: Span<u8>, _ tok: u64) -> bool {
        let k: u8 = tokenKind(tok)
        k == 3 || k == 4 || AstArena.tokenIsWord(src, tok, 0x65746176697270, len: 7) || AstArena.tokenIsWord(src, tok, 0x636974617473, len: 6) || AstArena.tokenIsWord(src, tok, 0x74736E6F63, len: 5)
            || AstFamily1.receiverModifierMode(src, tok) != 0
    }

    private static fun enumHasPayloadCase(_ ast: Span<u32>, _ cases: Span<u32>, count: usize) -> u32 {
        for ci in 0..count {
            if AstArena.nodeKind(ast, cases[ci]) == AstKind.enumCase && (AstArena.nodeAux(ast, cases[ci]) & 1) != 0 { return 2 }
        }
        0
    }

    private static fun enumRawTypeCode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32) -> u32 {
        if typeNode == 0 { return 0 }
        let ti: u32 = AstArena.nodeToken(ast, typeNode)
        if (ti as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[ti as usize]
        if AstArena.tokenMatches(src, t, b"u8") { return 1 }
        if AstArena.tokenMatches(src, t, b"u16") { return 2 }
        if AstArena.tokenMatches(src, t, b"u32") { return 3 }
        if AstArena.tokenMatches(src, t, b"u64") { return 4 }
        if AstArena.tokenMatches(src, t, b"i8") { return 5 }
        if AstArena.tokenMatches(src, t, b"i16") { return 6 }
        if AstArena.tokenMatches(src, t, b"i32") { return 7 }
        AstArena.tokenMatches(src, t, b"i64") ? 8 : 0
    }

    private static fun parseEnumCaseBody(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let cname: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 35 {
            let pTok: u32 = AstArena.peek(tokens, st, 1) != 0 ? (st[0] +% 1) : 0
            AstModFn.skipParens(tokens, &st)
            return AstArena.alloc(&ast, &st, kind: AstKind.enumCase, aux: 1, tok: cname, a: 0, b: pTok)
        }
        var valueE: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, &st)
            valueE = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        }
        AstArena.alloc(&ast, &st, kind: AstKind.enumCase, aux: 0, tok: cname, a: valueE, b: 0)
    }

    pub static fun parseEnumCase(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _ck: u32 = AstArena.bump(tokens, &st)
        AstModMembers.parseEnumCaseBody(src, tokens, &ast, &extra, &st)
    }

    private static fun appendEnumCases(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>,
        cases: inout Span<u32>, at nIn: usize
    ) -> usize {
        var n: usize = nIn
        let cn: u32 = AstModMembers.parseEnumCase(src, tokens, &ast, &extra, &st)
        if n < cases.count {
            cases[n] = cn
            n +%= 1
        }
        while tokenKind(AstArena.cur(tokens, st)) == 39 && tokenKind(AstArena.peek(tokens, st, 1)) == 25 limit 64 {
            let _cm: u32 = AstArena.bump(tokens, &st)
            let cn2: u32 = AstModMembers.parseEnumCaseBody(src, tokens, &ast, &extra, &st)
            if n < cases.count {
                cases[n] = cn2
                n +%= 1
            }
        }
        n
    }

    pub static fun parseEnum(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, isPublic: u32) -> u32 {
        let _ek: u32 = AstArena.bump(tokens, &st)
        let nameToken: u32 = AstArena.bump(tokens, &st)
        var rawCode: u32 = 0
        if tokenKind(AstArena.cur(tokens, st)) == 41 {
            let _c: u32 = AstArena.bump(tokens, &st)
            rawCode = AstModMembers.enumRawTypeCode(src, tokens, ast, typeNode: AstExprParser.parseType(src, tokens, &ast, &st))
            while tokenKind(AstArena.cur(tokens, st)) == 39 limit 8 {
                let _cm: u32 = AstArena.bump(tokens, &st)
                let _pt: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
            }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, &st) }
        var cases = Span<u32>(stack: 128)
        var n: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let before: u32 = st[0]
            let curToken: u64 = AstArena.cur(tokens, st)
            if tokenKind(curToken) == 8 { n = AstModMembers.appendEnumCases(src, tokens, &ast, &extra, &st, &cases, at: n) }
            else if AstModMembers.isEnumFunctionStart(src, curToken) || AstFamily1.isComputedVarStart(src, tokens, st) {
                n = AstModMembers.appendStructMember(src, tokens, &ast, &extra, &st, &cases, at: n)
            } else { let _sk: u32 = AstArena.bump(tokens, &st) }
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, &st) }
        }
        if tokenKind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, &st) }
        AstComputedParser.rejectAccessorClashes(src, tokens, ast, cases, count: n, &st)
        let off: u32 = AstArena.commitList(&extra, &st, cases, count: n)
        let payloadFlag: u32 = AstModMembers.enumHasPayloadCase(ast, cases, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.enumDeclaration, aux: isPublic | payloadFlag | ((rawCode & 0xF) << 2), tok: nameToken, a: off, b: n as u32)
    }
}
