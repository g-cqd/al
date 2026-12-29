/// `al` declaration & module AST builder (SH1/SH6/SH9).
///
/// Parses complete `.al` modules (`mod`, `use`, `struct`, `enum`, `pub`/`private`/`native` `fun`,
/// `throws(E)`, `spec { ... }`, `suite`/`test`) into the flat SoA `AstArena`.
proven mod compiler.ast.parse_mod

use compiler.ast.parse_mod_fn
use compiler.ast.parse_mod_members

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
pub struct AstModParser {
    private static fun skipDottedPath(_ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let startToken: u32 = AstArena.bump(tokens, &st)
        while tokenKind(AstArena.cur(tokens, st)) == 42 limit 128 {
            let _dot: u32 = AstArena.bump(tokens, &st)
            let _seg: u32 = AstArena.bump(tokens, &st)
        }
        startToken
    }

    private static fun parseAtTargetOnly(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        let cur: u64 = AstArena.cur(tokens, st)
        if tokenKind(cur) == 25 && AstArena.tokenMatches(src, cur, b"target") && tokenKind(AstArena.peek(tokens, st, 1)) == 35 {
            AstArena.fail(&st)
            let _bt: u32 = AstArena.bump(tokens, &st)
            return 0
        }
        tokenKind(cur) == 32 && AstArena.tokenMatches(src, cur, b"@target") ? AstModMembers.parseTargetModifier(src, tokens, &st) : 0
    }

    private static fun parseDeclModifiers(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) -> u32 {
        var flags: u32 = 0
        while true limit 128 {
            let prevPos: u32 = st[0]
            let tf: u32 = AstModParser.parseAtTargetOnly(src, tokens, &st)
            if st[0] != prevPos {
                flags |= tf
                continue
            }
            let cur: u64 = AstArena.cur(tokens, st)
            if tokenKind(cur) == 32 {
                flags |= AstParseExt.parseAttributeFlags(src, tokens, &st)
                continue
            }
            let isExtern: bool = AstArena.tokenMatches(src, cur, b"extern")
            let isNativeIntrinsic: bool = AstArena.tokenIsWord(src, cur, 0x65766974616E, len: 6) && tokenKind(AstArena.peek(tokens, st, 1)) == 29
            if AstArena.tokenIsWord(src, cur, 0x65766974616E, len: 6) && !isNativeIntrinsic {
                AstArena.fail(&st)
                let _bn: u32 = AstArena.bump(tokens, &st)
                break
            }
            if AstArena.tokenIsWord(src, cur, 0x64656B636170, len: 6) {
                AstArena.fail(&st)
                let _bp: u32 = AstArena.bump(tokens, &st)
                break
            }
            let f: u32 = (isExtern || isNativeIntrinsic) ? 2 : AstParseExt.matchModifierFlag(src, cur)
            if f == 0 {
                break
            }
            let _m: u32 = AstArena.bump(tokens, &st)
            if f == 2 && tokenKind(AstArena.cur(tokens, st)) == 29 {
                let _abi: u32 = AstArena.bump(tokens, &st)
            }
            flags |= f
        }
        flags
    }

    private static fun parseMacroDecl(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let _mk: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 4 {
            return AstModFn.parseFun(src, tokens, &ast, &extra, &st, flags: 0, selfMode: 0, keywordToken: 0, isStatic: false)
        }
        let _mn: u32 = AstArena.bump(tokens, &st)
        AstModFn.skipParens(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, &st)
            let _mb: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
        }
        0
    }

    private static fun parseTypeAliasDecl(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, st: inout Span<u32>, flags: u32) -> u32 {
        let _tk: u32 = AstArena.bump(tokens, &st)
        let nameTok: u32 = AstArena.bump(tokens, &st)
        if tokenKind(AstArena.cur(tokens, st)) == 47 {
            let _eq: u32 = AstArena.bump(tokens, &st)
        }
        let targetTy: u32 = AstExprParser.parseType(src, tokens, &ast, &st)
        let nl: u32 = st[0]
        if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x6572656877, len: 5) {
            while tokenKind(AstArena.cur(tokens, st)) != 0 limit 512 {
                if st[0] > nl && tokenNewline(AstArena.cur(tokens, st)) {
                    break
                }
                let _sk: u32 = AstArena.bump(tokens, &st)
            }
        }
        AstArena.alloc(&ast, &st, kind: AstKind.typeAliasDeclaration, aux: flags & 1, tok: nameTok, a: targetTy, b: 0)
    }

    private static fun isAllowedTopBinding(dk: u8, flags: u32) -> bool {
        dk == 11 || (dk == 12 && (flags & 2048) != 0)
    }

    private static fun parseTopDeclaration(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        let flags: u32 = AstModParser.parseDeclModifiers(src, tokens, &st)
        let cur: u64 = AstArena.cur(tokens, st)
        let dk: u8 = tokenKind(cur)
        if dk == 5 {
            return AstModParser.parseTypeAliasDecl(src, tokens, &ast, &st, flags: flags)
        }
        if AstModParser.isAllowedTopBinding(dk: dk, flags: flags) {
            return AstModMembers.parseConstAsFun(src, tokens, &ast, &extra, &st, flags: flags)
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
            return AstModMembers.parseStruct(src, tokens, &ast, &extra, &st, isPublic: flags | 32)
        }
        if AstArena.tokenIsWord(src, cur, 0x6C6F636F746F7270, len: 8) {
            return AstProtocolParser.parseProtocol(src, tokens, &ast, &extra, &st)
        }
        if dk == 4 {
            return AstModFn.parseFun(src, tokens, &ast, &extra, &st, flags: flags, selfMode: 0, keywordToken: 0, isStatic: false)
        }
        if dk == 6 {
            return AstModMembers.parseStruct(src, tokens, &ast, &extra, &st, isPublic: flags)
        }
        if AstArena.tokenIsWord(src, cur, 0x726F746361, len: 5) {
            return AstModMembers.parseStruct(src, tokens, &ast, &extra, &st, isPublic: flags | Wire.structActorFlag)
        }
        if dk == 7 {
            return AstModMembers.parseEnum(src, tokens, &ast, &extra, &st, isPublic: flags & 1)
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
            let savedNT: u32 = st[5]
            st[5] = 1
            let iterExpr: u32 = AstExprParser.parseExpression(src, tokens, &ast, &extra, &st)
            st[5] = savedNT
            let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
            let paramFor: u32 = AstArena.alloc(&ast, &st, kind: AstKind.forIn, aux: 0, tok: varToken, a: iterExpr, b: body)
            return AstArena.alloc(&ast, &st, kind: AstKind.testDeclaration, aux: 1, tok: nameToken, a: paramFor, b: body)
        }
        let body: u32 = AstStmtParser.parseBlock(src, tokens, &ast, &extra, &st)
        AstArena.alloc(&ast, &st, kind: AstKind.testDeclaration, aux: 0, tok: nameToken, a: 0, b: body)
    }

    private static fun skipSuiteTestModifiers(_ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>) {
        for _ in 0..32 {
            let before: u32 = st[0]
            let _tf: u32 = AstModParser.parseAtTargetOnly(src, tokens, &st)
            if st[0] != before { continue }
            let m0: u64 = AstArena.cur(tokens, st)
            if tokenKind(m0) == 25 && tokenLength(m0) == 10 && tokenOffset(m0) < src.count && src[tokenOffset(m0)] == 115 {
                let _ser: u32 = AstArena.bump(tokens, &st)
            } else if AstArena.tokenIsWord(src, m0, 0x636E797361, len: 5) || AstArena.tokenIsWord(src, m0, 0x73776F726874, len: 6) {
                let _mw: u32 = AstArena.bump(tokens, &st)
            } else {
                break
            }
        }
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
        while tokenKind(AstArena.cur(tokens, st)) != 34 && tokenKind(AstArena.cur(tokens, st)) != 0 limit 1024 {
            let before: u32 = st[0]
            AstModParser.skipSuiteTestModifiers(src, tokens, &st)
            if AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74736574, len: 4) {
                let td: u32 = AstModParser.parseTestDeclaration(src, tokens, &ast, &extra, &st)
                if td != 0 && n < decls.count {
                    decls[n] = td
                    n +%= 1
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

    private static fun tryParseModifiedTest(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, decls: inout Span<u32>, at n: usize
    ) -> u32 {
        let savedPos: u32 = st[0]
        AstModParser.skipSuiteTestModifiers(src, tokens, &st)
        if st[0] != savedPos && AstArena.tokenIsWord(src, AstArena.cur(tokens, st), 0x74736574, len: 4) {
            let td: u32 = AstModParser.parseTestDeclaration(src, tokens, &ast, &extra, &st)
            if td == 0 { return 1 }
            if n < decls.count {
                decls[n] = td
                return 2
            }
            if st.count > 3 && st[3] == 0 { st[3] = st[0] +% 1 }
            return 1
        }
        st[0] = savedPos
        0
    }

    private static fun tryParseTargetExternBlock(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, decls: inout Span<u32>, at nIn: usize, outN: inout Span<usize>
    ) -> bool {
        let saved: u32 = st[0]
        var extFlags = Span<u32>(stack: 1)
        if AstModFn.tryParseExternBlockHeader(src, tokens, &st, &extFlags) {
            outN[0] = AstModFn.parseExternBlockBody(src, tokens, &ast, &extra, &st, &decls, at: nIn, blockFlags: extFlags[0])
            return true
        }
        // Support `@target(...) [pub|private] extern "C" { ... }` (canonical Pillar-2 attribute only)
        let _tf: u32 = AstModParser.parseAtTargetOnly(src, tokens, &st)
        if st[0] != saved && st[3] == 0 && AstModFn.tryParseExternBlockHeader(src, tokens, &st, &extFlags) {
            outN[0] = AstModFn.parseExternBlockBody(src, tokens, &ast, &extra, &st, &decls, at: nIn, blockFlags: extFlags[0])
            return true
        }
        st[0] = saved
        false
    }

    private static fun parseModuleItem(
        _ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>,
        st: inout Span<u32>, decls: inout Span<u32>, at nIn: usize
    ) -> usize {
        let cur: u64 = AstArena.cur(tokens, st)
        if tokenKind(cur) == 2 {
            let _u: u32 = AstArena.bump(tokens, &st)
            let ut: u32 = AstModParser.skipDottedPath(tokens, &st)
            let un: u32 = AstArena.alloc(&ast, &st, kind: AstKind.useDeclaration, aux: 0, tok: ut, a: 0, b: 0)
            return AstModParser.pushDeclBounded(un, n: nIn, &decls, &st)
        }
        if AstArena.tokenIsWord(src, cur, 0x74736574, len: 4) {
            let td: u32 = AstModParser.parseTestDeclaration(src, tokens, &ast, &extra, &st)
            return AstModParser.pushDeclBounded(td, n: nIn, &decls, &st)
        }
        if AstArena.tokenIsWord(src, cur, 0x6574697573, len: 5) {
            return AstModParser.parseSuiteTests(src, tokens, &ast, &extra, &st, &decls, at: nIn)
        }
        let mt: u32 = AstModParser.tryParseModifiedTest(src, tokens, &ast, &extra, &st, &decls, at: nIn)
        if mt != 0 {
            return mt == 2 ? (nIn +% 1) : nIn
        }
        var extN = Span<usize>(stack: 1)
        if AstModParser.tryParseTargetExternBlock(src, tokens, &ast, &extra, &st, &decls, at: nIn, &extN) {
            return extN[0]
        }
        AstModParser.pushDeclBounded(AstModParser.parseTopDeclaration(src, tokens, &ast, &extra, &st), n: nIn, &decls, &st)
    }

    private static fun pushDeclBounded(d: u32, n: usize, decls: inout Span<u32>, st: inout Span<u32>) -> usize {
        if d == 0 { return n }
        if n < decls.count {
            decls[n] = d
            return n +% 1
        }
        if st.count > 3 && st[3] == 0 { st[3] = st[0] +% 1 }
        n
    }

    /// Bit 15 in `AstKind.moduleNode`'s `aux` word marking a `seam mod` hot-reloadable module.
    pub static var seamModuleFlag: u32 { 0x8000 }

    /// Returns `true` iff `root` was declared as `seam mod` (or `proven seam mod` / `seam proven mod`).
    pub static fun isSeamModule(_ ast: Span<u32>, root: u32) -> bool {
        (AstArena.nodeAux(ast, root) & AstModParser.seamModuleFlag) != 0
    }

    private static fun tryParseModHeader(
        _ src: Span<u8>, _ tokens: Span<u64>, st: inout Span<u32>, outTok: inout Span<u32>, outFlags: inout Span<u32>
    ) -> bool {
        let cur: u64 = AstArena.cur(tokens, st)
        if tokenKind(cur) == 1 {
            let _m: u32 = AstArena.bump(tokens, &st)
            outTok[0] = AstModParser.skipDottedPath(tokens, &st)
            return true
        }
        let isSeam: bool = AstArena.tokenIsWord(src, cur, 0x6D616573, len: 4)
        let isProv: bool = AstArena.tokenIsWord(src, cur, 0x6E65766F7270, len: 6)
        if isSeam && tokenKind(AstArena.peek(tokens, st, 1)) == 1 {
            let _s: u32 = AstArena.bump(tokens, &st)
            let _m2: u32 = AstArena.bump(tokens, &st)
            outTok[0] = AstModParser.skipDottedPath(tokens, &st)
            outFlags[0] |= AstModParser.seamModuleFlag
            return true
        }
        let p1: u64 = AstArena.peek(tokens, st, 1)
        let p2IsMod: bool = tokenKind(AstArena.peek(tokens, st, 2)) == 1
        if p2IsMod && ((isSeam && AstArena.tokenIsWord(src, p1, 0x6E65766F7270, len: 6))
            || (isProv && AstArena.tokenIsWord(src, p1, 0x6D616573, len: 4)))
        {
            let _a: u32 = AstArena.bump(tokens, &st)
            let _b: u32 = AstArena.bump(tokens, &st)
            let _m3: u32 = AstArena.bump(tokens, &st)
            outTok[0] = AstModParser.skipDottedPath(tokens, &st)
            outFlags[0] |= AstModParser.seamModuleFlag
            return true
        }
        false
    }

    /// Parses an entire tokenized `.al` module into the flat SoA `AstArena`.
    /// Returns the root `AstKind.moduleNode` ID (`st[3] == 0` means zero parse errors).
    pub static fun parseModule(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
        AstArena.initializeState(&st)
        var modTokBox = Span<u32>(stack: 1)
        var modFlagBox = Span<u32>(stack: 1)
        var decls = Span<u32>(stack: 1024)
        var n: usize = 0
        while tokenKind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let before: u32 = st[0]
            let errBefore: u32 = AstArena.errorCount(st)
            if !AstModParser.tryParseModHeader(src, tokens, &st, &modTokBox, &modFlagBox) {
                n = AstModParser.parseModuleItem(src, tokens, &ast, &extra, &st, &decls, at: n)
            }
            if AstArena.errorCount(st) > errBefore {
                AstArena.syncToTopDecl(src, tokens, &st)
            } else if st[0] == before {
                let _adv: u32 = AstArena.bump(tokens, &st)
            }
        }
        let off: u32 = AstArena.commitList(&extra, &st, decls, count: n)
        AstArena.alloc(&ast, &st, kind: AstKind.moduleNode, aux: (n as u32) | modFlagBox[0], tok: modTokBox[0], a: off, b: n as u32)
    }

    private static fun putWord(buf: inout Span<u8>, at pos: usize, _ word: u64, len n: usize) -> usize {
        var p: usize = pos
        for i in 0..n {
            if p < buf.count {
                buf[p] = ((word >> ((i *% 8) as u64)) & 0xFF) as u8
                p +%= 1
            }
        }
        p
    }
}

/// Exported `al` C-ABI AST parser entry point (SH1/SH9).
pub fun parseModuleAst(_ src: Span<u8>, _ tokens: Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>) -> u32 {
    AstModParser.parseModule(src, tokens, &ast, &extra, &st)
}

test "AstModParser parses mod, use, pub fun with params, let & binary expr into flat SoA AST" {
    var src = Span<u8>(stack: 80)
    var p: usize = 0
    p = AstModParser.putWord(&src, at: p, 0x0A6420646F6D, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x0A6120657375, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x206E756620627570, len: 8)
    p = AstModParser.putWord(&src, at: p, 0x75203A782866, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x3E2D20293436, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x7B2034367520, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x20792074656C20, len: 7)
    p = AstModParser.putWord(&src, at: p, 0x78203D20, len: 4)
    p = AstModParser.putWord(&src, at: p, 0x0A203120252B, len: 6)
    p = AstModParser.putWord(&src, at: p, 0x0A7D207920, len: 5)
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 8)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks, &ast, &extra, &st)
    expect(p == 60)
    expect(tn > 15)
    expect(st[3] == 0)
    expect(AstArena.nodeKind(ast, root) == AstKind.moduleNode)
    expect(AstArena.nodeB(ast, root) == 2)
}
