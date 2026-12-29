/// End-to-End Regression Suite — Wave 101 (`v0.101.0`, `t1152`):
/// High-Capacity Formal-Verification & Concurrency-Check Headroom (`64 -> 512`, `32 -> 256`):
/// 1. `SendableCheck.checkFunction` tracks `> 80` local bindings in one scope and catches a non-`Sendable`
///    raw pointer (`*u8`) capture at binding #81 (past the old 64-binding cap!).
/// 2. `SpecEnv` binds, looks up, narrows, and joins `64` variables (2x past the old 32-var cap!).
/// 3. `SelfHostCheckWalk.lookupOwnerForLocal` resolves binding #0 across `120` locals (past old 64-var limit)
///    and `ActorProtoCheck.checkStructOrEnumProtocols` scans a wide conformance header (`> 40` tokens, past old 32-token limit)
///    with `0` leaks.
proven mod compiler.tests.t_w101_verifier_high_capacity

use al.std.text.string
use al.std.text.text_stream
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.actor_proto_check
use compiler.verify.checker_walk
use compiler.verify.sendable_check
use compiler.verify.spec_verify_env

private fun findFirstDecl(_ ast: Span<u32>, _ extra: Span<u32>, modRoot: u32, wantKind: u32) -> u32 {
    let dOff = AstArena.nodeA(ast, modRoot) as usize
    let dCnt = AstArena.nodeB(ast, modRoot) as usize
    for i in 0..dCnt {
        if dOff +% i >= extra.count { break }
        let d: u32 = extra[dOff +% i]
        if AstArena.nodeKind(ast, d) == wantKind { return d }
    }
    0
}

test "t1152 #1: SendableCheck tracks >80 bindings and catches non-Sendable capture at binding #81 (0 leaks)" {
    var src = String(capacity: 4096)
    src.appendBytes(b"proven mod big_scope\npub fun run(_ raw: *u8) -> i64 {\n")
    for i in 0..80 {
        src.appendBytes(b"    let v")
        _ = TextStreamFmt.writeU64(to: &src, i as u64)
        src.appendBytes(b": i64 = ")
        _ = TextStreamFmt.writeU64(to: &src, i as u64)
        src.appendBytes(b"\n")
    }
    src.appendBytes(b"    let bad81: *u8 = raw\n    async let escaped = { bad81 }\n    v0 +% v79\n}\n")

    let bytes: Span<u8> = src.utf8
    var toks = Span<u64>(heap: 4096)
    var scr = Span<u32>(stack: 16)
    var ast = Span<u32>(heap: 16_384)
    var extra = Span<u32>(heap: 8192)
    var syms = Span<u64>(stack: 16)
    var st = Span<u32>(stack: 8)
    defer {
        toks.deallocate()
        ast.deallocate()
        extra.deallocate()
    }
    let nTok: usize = AlLexer.tokenize(bytes, &toks, &scr)
    st[1] = 1
    let modRoot: u32 = AstModParser.parseModule(bytes, toks[0..nTok], &ast, &extra, &st)
    let fnNode: u32 = findFirstDecl(ast, extra, modRoot: modRoot, wantKind: AstKind.funDeclaration)
    expect(fnNode != 0)
    let errs: u32 = SendableCheck.checkFunction(bytes, toks[0..nTok], ast, extra, syms, symbolCount: 0, functionNode: fnNode)
    expect(errs >= 1)
}

test "t1152 #2: SpecEnv tracks, narrows, and joins 64 variables cleanly (2x past old 32-var limit, 0 leaks)" {
    var envA = Span<u64>(heap: 512)
    var envB = Span<u64>(heap: 512)
    var envOut = Span<u64>(heap: 512)
    defer {
        envA.deallocate()
        envB.deallocate()
        envOut.deallocate()
    }
    for i in 0..64 {
        let key = (1000 +% i) as u32
        expect(SpecEnv.pushVar(&envA, k: key, lo: i as i64, hi: (i +% 10) as i64, ub: 0))
        expect(SpecEnv.pushVar(&envB, k: key, lo: (i +% 2) as i64, hi: (i +% 20) as i64, ub: 0))
    }
    expect((envA[0] as usize) == 64)
    SpecEnv.narrowVar(&envA, k: 1000, nLo: 3, nHi: 8, nUb: 0)
    SpecEnv.narrowVar(&envA, k: 1063, nLo: 65, nHi: 70, nUb: 0)

    let bFirst: usize = SpecEnv.findVar(envA, k: 1000)
    let bLast: usize = SpecEnv.findVar(envA, k: 1063)
    expect(bFirst != 0xFFFF_FFFF && (envA[bFirst +% 1] as i64) == 3 && (envA[bFirst +% 2] as i64) == 8)
    expect(bLast != 0xFFFF_FFFF && (envA[bLast +% 1] as i64) == 65 && (envA[bLast +% 2] as i64) == 70)

    SpecEnv.joinEnvs(&envOut, envA, envB)
    let jFirst: usize = SpecEnv.findVar(envOut, k: 1000)
    let jLast: usize = SpecEnv.findVar(envOut, k: 1063)
    expect(jFirst != 0xFFFF_FFFF && (envOut[jFirst +% 1] as i64) == 2 && (envOut[jFirst +% 2] as i64) == 20)
    expect(jLast != 0xFFFF_FFFF && (envOut[jLast +% 1] as i64) == 65 && (envOut[jLast +% 2] as i64) == 83)
}

test "t1152 #3: SelfHostCheckWalk resolves 120 locals & ActorProtoCheck scans wide >40-token enum header (0 leaks)" {
    // 1. SelfHostCheckWalk.lookupOwnerForLocal across 120 locals (slot 0 + slot 119)
    let identSrc: Span<u8> = b"firstLocal lastLocal"
    var iToks = Span<u64>(stack: 2)
    iToks[0] = (0 as u64) | ((10 as u64) << 32) | ((25 as u64) << 56)
    iToks[1] = (11 as u64) | ((9 as u64) << 32) | ((25 as u64) << 56)
    var lkeys = Span<u32>(stack: 128)
    var lowners = Span<u32>(stack: 128)
    for i in 0..120 {
        lkeys[i] = (50_000 +% i) as u32
        lowners[i] = (200 +% i) as u32
    }
    lkeys[0] = SelfHostCheckWalk.hashIdentTok(identSrc, iToks, tokIdx: 0)
    lowners[0] = 777
    lkeys[119] = SelfHostCheckWalk.hashIdentTok(identSrc, iToks, tokIdx: 1)
    lowners[119] = 888
    expect(SelfHostCheckWalk.lookupOwnerForLocal(identSrc, iToks, lkeys, lowners, lcnt: 120, nameTok: 0) == 777)
    expect(SelfHostCheckWalk.lookupOwnerForLocal(identSrc, iToks, lkeys, lowners, lcnt: 120, nameTok: 1) == 888)

    // 2. ActorProtoCheck catches RawRepresentable on a payload enum after >40 header tokens (past old 32-token cap!)
    var eSrc = String(capacity: 1024)
    eSrc.appendBytes(b"proven mod wide_enum\npub enum WidePayload: ")
    for i in 0..22 {
        eSrc.appendBytes(b"P")
        _ = TextStreamFmt.writeU64(to: &eSrc, i as u64)
        eSrc.appendBytes(b", ")
    }
    eSrc.appendBytes(b"RawRepresentable { case a(i64) case b }\n")
    let eBytes: Span<u8> = eSrc.utf8
    var eToks = Span<u64>(heap: 512)
    var eScr = Span<u32>(stack: 16)
    var eAst = Span<u32>(heap: 2048)
    var eExtra = Span<u32>(heap: 1024)
    var eSyms = Span<u64>(stack: 16)
    var eSt = Span<u32>(stack: 8)
    defer {
        eToks.deallocate()
        eAst.deallocate()
        eExtra.deallocate()
    }
    let en: usize = AlLexer.tokenize(eBytes, &eToks, &eScr)
    eSt[1] = 1
    let eRoot: u32 = AstModParser.parseModule(eBytes, eToks[0..en], &eAst, &eExtra, &eSt)
    let enumNode: u32 = findFirstDecl(eAst, eExtra, modRoot: eRoot, wantKind: AstKind.enumDeclaration)
    expect(enumNode != 0)
    expect(ActorProtoCheck.checkStructOrEnumProtocols(eBytes, eToks[0..en], eAst, eExtra, eSyms, symbolCount: 0, containerNode: enumNode) == 1)
}
