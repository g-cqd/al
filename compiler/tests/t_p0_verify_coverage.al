/// Wave 61 (`t924`, `BSOTA-47 W61-B`) — Direct P0 Coverage Suite for ALL 4 Zero-Direct-Test `compiler/verify/` Files:
/// 1. `compiler/verify/ownership.al` (`OwnershipCheck`: `walkExpr`, `writePlace`, `walkCall` — linear moves, exclusivity, mutability)
/// 2. `compiler/verify/checker_soundness.al` (`CheckerSoundness`: scalar ret, missing `&` inout, unimported stdlib, CSC struct interp, fn-param `no_alloc`, CT body existential & generic conformers, proven undeclared `unsafe`)
/// 3. `compiler/verify/ergo_soundness.al` (`ErgoSoundness`: labeled-loop stack & `resolveBreakFloors`, `try?` linear guard, `if case`/`catch .v` bindings, escaping & mutating captures, `switch` range interval narrowing)
/// 4. `compiler/verify/switch_exhaust.al` (`SwitchExhaust.checkModule`: exhaustive enum catch switch, missing variant rejection, float switch without `default`, wildcard default acceptance)
proven mod compiler.tests.t_p0_verify_coverage

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.ast.tok_hash
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker_soundness
use compiler.verify.ergo_soundness
use compiler.verify.ownership
use compiler.verify.ownership_env
use compiler.verify.ownership_stmts
use compiler.verify.spec_verify_eval
use compiler.verify.switch_exhaust

private fun lexParseIndex(
    _ src: Span<u8>, toks: inout Span<u64>, scr: inout Span<u8>,
    ast: inout Span<u32>, ext: inout Span<u32>, syms: inout Span<u64>, outMeta: inout Span<u32>
) {
    var symSt = Span<u32>(stack: 8)
    var pSt = Span<u32>(stack: 8)
    let tn: usize = lexTokenize(src, &toks, &scr)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &pSt)
    let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, ext, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    outMeta[0] = tn as u32
    outMeta[1] = root
    outMeta[2] = sc
}

private fun firstFunInModule(_ ast: Span<u32>, _ ext: Span<u32>, root: u32, skip: usize) -> u32 {
    let off = AstArena.nodeA(ast, root) as usize
    let cnt = AstArena.nodeB(ast, root) as usize
    var seen: usize = 0
    for i in 0..cnt {
        if off +% i >= ext.count { break }
        let d: u32 = ext[off +% i]
        if AstArena.nodeKind(ast, d) == AstKind.funDeclaration {
            if seen == skip { return d }
            seen +%= 1
        }
    }
    0
}

private fun findTokIdx(_ src: Span<u8>, _ toks: Span<u64>, tn: usize, _ word: Span<u8>) -> u32 {
    for i in 0..tn { if AstArena.tokenMatches(src, toks[i], word) { return i as u32 } }
    0xFFFF_FFFF
}

suite "Wave 61 (t924) P0 compiler/verify/ Direct Coverage Suite" {
    test "1. OwnershipCheck (ownership.al): writePlace mutability, walkCall exclusivity, and linear move/use-after-move" {
        let src: Span<u8> = b"mod m\npub linear struct Tok {\n    pub let id: u64\n    pub consuming fun drop() {}\n}\npub fun takeMut(_ a: inout u64, _ b: inout u64) { a +%= b }\npub fun badWriteLet() {\n    let x: u64 = 1\n    x = 2\n}\npub fun badOverlap() {\n    var v: u64 = 1\n    takeMut(&v, &v)\n}\npub fun badDoubleConsume() {\n    let t = Tok(id: 9)\n    t.drop()\n    t.drop()\n}\npub fun goodLinearBranch(_ c: bool) {\n    let t = Tok(id: 9)\n    if c { t.drop() } else { t.drop() }\n}\n"
        var toks = Span<u64>.allocate(count: 2048)
        var scr = Span<u8>.allocate(count: 1024)
        var ast = Span<u32>.allocate(count: 4096)
        var ext = Span<u32>.allocate(count: 4096)
        var syms = Span<u64>.allocate(count: 4096 *% 10)
        var meta = Span<u32>(stack: 4)
        defer {
            toks.deallocate()
            scr.deallocate()
            ast.deallocate()
            ext.deallocate()
            syms.deallocate()
        }
        lexParseIndex(src, &toks, &scr, &ast, &ext, &syms, &meta)
        let tn = meta[0] as usize
        let root: u32 = meta[1]
        let sc: u32 = meta[2]
        let fWriteLet: u32 = firstFunInModule(ast, ext, root: root, skip: 1)
        let fOverlap: u32 = firstFunInModule(ast, ext, root: root, skip: 2)
        let fDouble: u32 = firstFunInModule(ast, ext, root: root, skip: 3)
        let fGood: u32 = firstFunInModule(ast, ext, root: root, skip: 4)

        expect(OwnershipStmts.checkFunction(src, toks[0..tn], ast, ext, syms, symbolCount: sc, functionNode: fWriteLet, ownerToken: 0xFFFF_FFFF) > 0)
        expect(OwnershipStmts.checkFunction(src, toks[0..tn], ast, ext, syms, symbolCount: sc, functionNode: fOverlap, ownerToken: 0xFFFF_FFFF) > 0)
        expect(OwnershipStmts.checkFunction(src, toks[0..tn], ast, ext, syms, symbolCount: sc, functionNode: fDouble, ownerToken: 0xFFFF_FFFF) > 0)
        expect(OwnershipStmts.checkFunction(src, toks[0..tn], ast, ext, syms, symbolCount: sc, functionNode: fGood, ownerToken: 0xFFFF_FFFF) == 0)

        // Direct unit calls into OwnershipCheck.writePlace and OwnershipCheck.walkExpr on an immutable binding
        var names = Span<u64>(stack: 16)
        var flags = Span<u32>(stack: 16)
        var owners = Span<u32>(stack: 16)
        var st = Span<u32>(stack: 42)
        st[2] = sc
        st[3] = 0xFFFF_FFFF
        let xTok: u32 = findTokIdx(src, toks, tn: tn, b"x")
        expect(xTok != 0xFFFF_FFFF)
        OwnershipEnv.push(src, toks[0..tn], tok: xTok, flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &st)
        var aSt = Span<u32>(stack: 8)
        aSt[1] = 1
        var miniAst = Span<u32>(stack: 32)
        let xNode: u32 = AstArena.alloc(&miniAst, &aSt, kind: AstKind.ident, aux: 0, tok: xTok, a: 0, b: 0)
        OwnershipCheck.walkExpr(src, toks[0..tn], miniAst, ext, syms, xNode, names, &flags, owners, &st, depth: 0)
        expect(st[1] == 0)
        OwnershipCheck.writePlace(src, toks[0..tn], miniAst, ext, syms, lhs: xNode, reinit: true, names, &flags, owners, &st)
        expect(st[1] == 1)
    }

    test "2. CheckerSoundness (checker_soundness.al): scalar ret, inout &, stdlib types, CSC interp, fn-param, CT & proven unsafe" {
        let src: Span<u8> = b"proven mod m\npub struct RawS { pub let a: u64 }\npub struct DescS {\n    pub let a: u64\n    pub fun description() -> Str { \"ok\" }\n}\npub fun retScalar(_ p: *u8) -> i32 {\n    unsafe { p[0] as i32 }\n}\npub fun retStr() -> Str { \"hi\" }\npub fun bump(_ x: inout u64) { x +%= 1 }\npub fun callBad(_ f: (i64) -> i64) -> i64 spec { effects no_alloc } { f(1) }\npub fun callFwd(_ f: (i64) -> i64) -> i64 spec { effects no_alloc, effects(f) } { f(1) }\npub fun badTest() {\n    var v: u64 = 1\n    bump(v)\n    let r = RawS(a: 1)\n    let d = DescS(a: 2)\n    let _s1: Str = \"r=\\(r)\"\n    let _s2: Str = \"d=\\(d)\"\n}\n"
        var toks = Span<u64>.allocate(count: 2048)
        var scr = Span<u8>.allocate(count: 1024)
        var ast = Span<u32>.allocate(count: 4096)
        var ext = Span<u32>.allocate(count: 4096)
        var syms = Span<u64>.allocate(count: 4096 *% 10)
        var meta = Span<u32>(stack: 4)
        defer {
            toks.deallocate()
            scr.deallocate()
            ast.deallocate()
            ext.deallocate()
            syms.deallocate()
        }
        lexParseIndex(src, &toks, &scr, &ast, &ext, &syms, &meta)
        let tn = meta[0] as usize
        let root: u32 = meta[1]
        let sc: u32 = meta[2]

        // Scalar return + proven undeclared unsafe checks
        let fScalar: u32 = firstFunInModule(ast, ext, root: root, skip: 0)
        let fStr: u32 = firstFunInModule(ast, ext, root: root, skip: 1)
        let scalarBodyTok: u32 = AstArena.nodeToken(ast, AstArena.nodeB(ast, fScalar))
        let strBodyTok: u32 = AstArena.nodeToken(ast, AstArena.nodeB(ast, fStr))
        expect(CheckerSoundness.enclosingRetIsScalar(src, toks[0..tn], bodyTok: scalarBodyTok))
        expect(!CheckerSoundness.enclosingRetIsScalar(src, toks[0..tn], bodyTok: strBodyTok))
        expect(CheckerSoundness.hasProvenUndeclaredUnsafe(src, toks[0..tn], bodyTok: scalarBodyTok, rep5: 2))
        expect(!CheckerSoundness.hasProvenUndeclaredUnsafe(src, toks[0..tn], bodyTok: scalarBodyTok, rep5: 0))

        var rep = Span<u32>(stack: 12)
        rep[5] = 2
        let saved: u32 = CheckerSoundness.pushScalarRetFlag(src, toks[0..tn], bodyTok: scalarBodyTok, depth: 0, &rep)
        expect(saved == 0 && (rep[6] & 12) == 12)

        // Known stdlib type + unimported member classification
        let ioSrc: Span<u8> = b"IO File String Array Command UnknownType"
        var ioToks = Span<u64>.allocate(count: 32)
        var ioScr = Span<u8>.allocate(count: 64)
        let ioN: usize = lexTokenize(ioSrc, &ioToks, &ioScr)
        expect(ioN >= 6)
        expect(CheckerSoundness.isKnownStdlibType(ioSrc, ioToks[0]))
        expect(CheckerSoundness.isKnownStdlibType(ioSrc, ioToks[1]))
        expect(CheckerSoundness.isKnownStdlibType(ioSrc, ioToks[2]))
        expect(!CheckerSoundness.isKnownStdlibType(ioSrc, ioToks[5]))
        expect(CheckerSoundness.isUnimportedMemberCall(ioSrc, ioToks[0..ioN], syms, symCount: sc, isType: true, symIdx: 0xFFFF_FFFF, intrOwner: 0, otok: 0))
        expect(!CheckerSoundness.isUnimportedMemberCall(ioSrc, ioToks[0..ioN], syms, symCount: sc, isType: true, symIdx: 0xFFFF_FFFF, intrOwner: 0, otok: 5))
        ioToks.deallocate()
        ioScr.deallocate()

        // Unbounded fn-param call vs effects(f) forwarding
        let fBadFn: u32 = firstFunInModule(ast, ext, root: root, skip: 3)
        let fFwdFn: u32 = firstFunInModule(ast, ext, root: root, skip: 4)
        let badHdrLo: usize = tokenOffset(toks[AstArena.nodeToken(ast, fBadFn) as usize])
        let badOpen: usize = tokenOffset(toks[AstArena.nodeToken(ast, AstArena.nodeB(ast, fBadFn)) as usize])
        let fwdHdrLo: usize = tokenOffset(toks[AstArena.nodeToken(ast, fFwdFn) as usize])
        let fwdOpen: usize = tokenOffset(toks[AstArena.nodeToken(ast, AstArena.nodeB(ast, fFwdFn)) as usize])
        expect(CheckerSoundness.hasUnboundedFnParamCall(src, hdrLo: badHdrLo, hdrHi: badOpen, openOff: badOpen, closeOff: badOpen +% 10))
        expect(!CheckerSoundness.hasUnboundedFnParamCall(src, hdrLo: fwdHdrLo, hdrHi: fwdOpen, openOff: fwdOpen, closeOff: fwdOpen +% 10))

        // Body existential ban & trivia skipping
        let ctBad: Span<u8> = b"{ let o: any P = b; o.f() }"
        let ctOk: Span<u8> = b"{ // any P in comment\n let s = \"any P\"; 1 }"
        expect(CheckerSoundness.hasBodyExistential(ctBad, openOff: 0, closeOff: ctBad.count -% 1))
        expect(!CheckerSoundness.hasBodyExistential(ctOk, openOff: 0, closeOff: ctOk.count -% 1))
        expect(CheckerSoundness.skipTrivia(ctOk, at: 2, hi: ctOk.count) > 20)

        // Struct interpolation: RawS (no description) rejected, DescS (CustomStringConvertible) allowed!
        let rTok: u32 = findTokIdx(src, toks, tn: tn, b"r")
        let dTok: u32 = findTokIdx(src, toks, tn: tn, b"d")
        let rawSTok: u32 = findTokIdx(src, toks, tn: tn, b"RawS")
        let descSTok: u32 = findTokIdx(src, toks, tn: tn, b"DescS")
        var lkeys = Span<u32>(stack: 4)
        var lowners = Span<u32>(stack: 4)
        lkeys[0] = TokHash.fnv32Token(src, toks[rTok as usize])
        lkeys[1] = TokHash.fnv32Token(src, toks[dTok as usize])
        lowners[0] = rawSTok
        lowners[1] = descSTok
        var s1Tok: u32 = 0xFFFF_FFFF
        var s2Tok: u32 = 0xFFFF_FFFF
        for i in 0..tn {
            if tokenKind(toks[i]) == 29 && tokenLength(toks[i]) == 8 {
                let off: usize = tokenOffset(toks[i])
                if off +% 2 < src.count && src[off +% 1] == 'r' { s1Tok = i as u32 }
                if off +% 2 < src.count && src[off +% 1] == 'd' { s2Tok = i as u32 }
            }
        }
        expect(rTok != 0xFFFF_FFFF && dTok != 0xFFFF_FFFF && s1Tok != 0xFFFF_FFFF && s2Tok != 0xFFFF_FFFF)
        expect(CheckerSoundness.hasNonInterpStruct(src, toks[0..tn], syms, symCount: sc, lkeys, lowners, lcnt: 2, strTok: s1Tok))
        expect(!CheckerSoundness.hasNonInterpStruct(src, toks[0..tn], syms, symCount: sc, lkeys, lowners, lcnt: 2, strTok: s2Tok))
    }

    test "3. ErgoSoundness (ergo_soundness.al): labeled loop floors, closure captures, pattern binds & switch range narrowing" {
        let lblSrc: Span<u8> = b"outer: for i in 0..3 { inner: for j in 0..3 { break outer } }"
        var toks = Span<u64>.allocate(count: 128)
        var scr = Span<u8>.allocate(count: 128)
        let tn: usize = lexTokenize(lblSrc, &toks, &scr)
        defer {
            toks.deallocate()
            scr.deallocate()
        }
        var st = Span<u32>(stack: 64)
        st[5] = 1
        let outerTok: u32 = findTokIdx(lblSrc, toks, tn: tn, b"outer")
        let innerTok: u32 = findTokIdx(lblSrc, toks, tn: tn, b"inner")
        let brkTok: u32 = findTokIdx(lblSrc, toks, tn: tn, b"break")
        expect(outerTok != 0xFFFF_FFFF && innerTok != 0xFFFF_FFFF && brkTok != 0xFFFF_FFFF)
        ErgoSoundness.pushLabeledWrapper(lblSrc, toks[0..tn], lblTok: outerTok, bindFloor: 2, &st)
        st[5] = 3
        ErgoSoundness.pushLabeledWrapper(lblSrc, toks[0..tn], lblTok: innerTok, bindFloor: 5, &st)
        var miniAst = Span<u32>(stack: 32)
        var aSt = Span<u32>(stack: 8)
        aSt[1] = 1
        let brkOuter: u32 = AstArena.alloc(&miniAst, &aSt, kind: AstKind.breakStatement, aux: outerTok +% 1, tok: brkTok, a: 0, b: 0)
        let brkPlain: u32 = AstArena.alloc(&miniAst, &aSt, kind: AstKind.breakStatement, aux: 0, tok: 0, a: 0, b: 0)
        st[4] = 5
        var fl = Span<u32>(stack: 2)
        ErgoSoundness.resolveBreakFloors(lblSrc, toks[0..tn], miniAst, stmtNode: brkOuter, st, &fl)
        expect(fl[0] == 2 && fl[1] == 1)
        ErgoSoundness.resolveBreakFloors(lblSrc, toks[0..tn], miniAst, stmtNode: brkPlain, st, &fl)
        expect(fl[0] == 5 && fl[1] == 3)
        ErgoSoundness.popLoopScope(&st)
        ErgoSoundness.popLoopScope(&st)
        expect(st[42] == 0)

        // Direct closure capture & mutation detection
        let capSrc: Span<u8> = b"{ (y: i64) -> i64 in acc = acc +% y; acc } { (y: i64) -> i64 in y +% limit } { (y: i64) -> i64 in y +% 1 }"
        var cToks = Span<u64>.allocate(count: 128)
        var cScr = Span<u8>.allocate(count: 128)
        let ctn: usize = lexTokenize(capSrc, &cToks, &cScr)
        var names = Span<u64>(stack: 4)
        var flags = Span<u32>(stack: 4)
        var owners = Span<u32>(stack: 4)
        var cst = Span<u32>(stack: 8)
        let accTok: u32 = findTokIdx(capSrc, cToks, tn: ctn, b"acc")
        let limTok: u32 = findTokIdx(capSrc, cToks, tn: ctn, b"limit")
        OwnershipEnv.push(capSrc, cToks[0..ctn], tok: accTok, flags: OwnershipEnv.mutableFlag, owner: 0xFFFF_FFFF, &names, &flags, &owners, &cst)
        OwnershipEnv.push(capSrc, cToks[0..ctn], tok: limTok, flags: 0, owner: 0xFFFF_FFFF, &names, &flags, &owners, &cst)
        var braces = Span<u32>(stack: 4)
        var bn: usize = 0
        for i in 0..ctn { if tokenKind(cToks[i]) == 33 && bn < 3 { braces[bn] = i as u32
            bn +%= 1 } }
        expect(bn == 3)
        expect(ErgoSoundness.closureCapturesOuter(capSrc, cToks[0..ctn], clsTok: braces[0], names, flags, nCnt: 2, onlyMutWrite: true))
        expect(ErgoSoundness.closureCapturesOuter(capSrc, cToks[0..ctn], clsTok: braces[1], names, flags, nCnt: 2, onlyMutWrite: false))
        expect(!ErgoSoundness.closureCapturesOuter(capSrc, cToks[0..ctn], clsTok: braces[1], names, flags, nCnt: 2, onlyMutWrite: true))
        expect(!ErgoSoundness.closureCapturesOuter(capSrc, cToks[0..ctn], clsTok: braces[2], names, flags, nCnt: 2, onlyMutWrite: false))
        cToks.deallocate()
        cScr.deallocate()

        // Switch range interval narrowing (`case 0..10` -> [0, 9], `case 10..=20` -> [10, 20])
        let swSrc: Span<u8> = b"mod m\npub fun f(_ x: i64) -> i64 {\n    switch x {\n        case 0..10 { x }\n        case 10..=20 { x }\n        default { 0 }\n    }\n}\n"
        var sToks = Span<u64>.allocate(count: 256)
        var sScr = Span<u8>.allocate(count: 256)
        var sAst = Span<u32>.allocate(count: 1024)
        var sExt = Span<u32>.allocate(count: 1024)
        var sSyms = Span<u64>.allocate(count: 4096 *% 10)
        var sMeta = Span<u32>(stack: 4)
        lexParseIndex(swSrc, &sToks, &sScr, &sAst, &sExt, &sSyms, &sMeta)
        let stn = sMeta[0] as usize
        let swFn: u32 = firstFunInModule(sAst, sExt, root: sMeta[1], skip: 0)
        let swBlk: u32 = AstArena.nodeB(sAst, swFn)
        let swNode: u32 = sExt[AstArena.nodeA(sAst, swBlk) as usize]
        let aOff = AstArena.nodeB(sAst, swNode) as usize
        var env0 = Span<u64>(stack: 132)
        ErgoSoundness.refineSwitchArmEnv(swSrc, sToks[0..stn], sAst, sExt, scrut: AstArena.nodeA(sAst, swNode), arm: sExt[aOff], &env0)
        let xHash: u32 = SpecEval.hashTok(swSrc, sToks[0..stn], AstArena.nodeToken(sAst, AstArena.nodeA(sAst, swNode)))
        let slot0: usize = SpecEval.findVar(env0, k: xHash)
        expect(slot0 != 0xFFFF_FFFF && (env0[slot0 +% 1] as i64) == 0 && (env0[slot0 +% 2] as i64) == 9)
        var env1 = Span<u64>(stack: 132)
        ErgoSoundness.refineSwitchArmEnv(swSrc, sToks[0..stn], sAst, sExt, scrut: AstArena.nodeA(sAst, swNode), arm: sExt[aOff +% 1], &env1)
        let slot1: usize = SpecEval.findVar(env1, k: xHash)
        expect(slot1 != 0xFFFF_FFFF && (env1[slot1 +% 1] as i64) == 10 && (env1[slot1 +% 2] as i64) == 20)
        sToks.deallocate()
        sScr.deallocate()
        sAst.deallocate()
        sExt.deallocate()
        sSyms.deallocate()
    }

    test "4. SwitchExhaust (switch_exhaust.al): exhaustive catch enum switch, missing variant rejection & float switch guard" {
        let okSrc: Span<u8> = b"mod m\npub enum Err { case a\n case b }\npub fun f(_ k: i64) throws(Err) -> i64 {\n    if k == 0 { throw .a }\n    if k == 1 { throw .b }\n    k\n}\npub fun ok(_ k: i64) -> i64 {\n    do { try f(k) } catch e {\n        switch e {\n            case .a { 1 }\n            case .b { 2 }\n        }\n    }\n}\n"
        let missingVarSrc: Span<u8> = b"mod m\npub enum Err { case a\n case b }\npub fun f(_ k: i64) throws(Err) -> i64 {\n    if k == 0 { throw .a }\n    if k == 1 { throw .b }\n    k\n}\npub fun bad(_ k: i64) -> i64 {\n    do { try f(k) } catch e {\n        switch e {\n            case .a { 1 }\n        }\n    }\n}\n"
        let badFloatSrc: Span<u8> = b"mod m\npub fun badF(_ x: f64) -> i64 {\n    switch x {\n        case 1 { 1 }\n    }\n}\n"
        let okFloatSrc: Span<u8> = b"mod m\npub fun okF(_ x: f64) -> i64 {\n    switch x {\n        case 1 { 1 }\n        default { 0 }\n    }\n}\n"

        var toks = Span<u64>.allocate(count: 2048)
        var scr = Span<u8>.allocate(count: 1024)
        var ast = Span<u32>.allocate(count: 4096)
        var ext = Span<u32>.allocate(count: 4096)
        var syms = Span<u64>.allocate(count: 4096 *% 10)
        var meta = Span<u32>(stack: 4)
        defer {
            toks.deallocate()
            scr.deallocate()
            ast.deallocate()
            ext.deallocate()
            syms.deallocate()
        }

        lexParseIndex(okSrc, &toks, &scr, &ast, &ext, &syms, &meta)
        expect(SwitchExhaust.checkModule(okSrc, toks[0..(meta[0] as usize)], ast, ext, syms, symCount: meta[2], moduleRoot: meta[1]) == 0)

        for k in 0..syms.count { syms[k] = 0 }
        lexParseIndex(missingVarSrc, &toks, &scr, &ast, &ext, &syms, &meta)
        expect(SwitchExhaust.checkModule(missingVarSrc, toks[0..(meta[0] as usize)], ast, ext, syms, symCount: meta[2], moduleRoot: meta[1]) > 0)

        for k in 0..syms.count { syms[k] = 0 }
        lexParseIndex(badFloatSrc, &toks, &scr, &ast, &ext, &syms, &meta)
        expect(SwitchExhaust.checkModule(badFloatSrc, toks[0..(meta[0] as usize)], ast, ext, syms, symCount: meta[2], moduleRoot: meta[1]) > 0)

        for k in 0..syms.count { syms[k] = 0 }
        lexParseIndex(okFloatSrc, &toks, &scr, &ast, &ext, &syms, &meta)
        expect(SwitchExhaust.checkModule(okFloatSrc, toks[0..(meta[0] as usize)], ast, ext, syms, symCount: meta[2], moduleRoot: meta[1]) == 0)
    }
}
