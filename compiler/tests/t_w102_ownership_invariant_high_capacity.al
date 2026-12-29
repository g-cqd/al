/// End-to-End Regression Suite — Wave 102 (`v0.102.0`, `t1157`):
/// High-Capacity `SendableScan`, `InvariantVerifier`, `InvariantScan`, `OwnershipEnv`, & `OwnershipStmts`:
/// 1. `SendableCheck` + `SendableScan` catch a non-`Sendable` `*u8` capture at **slot #0** inside an 82-binding
///    scope (requiring `> 64` reverse scan in `SendableScan.lookupOuterKind`, with `async let` returning scalar `1`).
/// 2. `InvariantVerifier` verifies a **48-field** struct (`> 32` old cap) with an invariant on field #47 (`f47`)
///    AND rejects a `pub var f47` encapsulation violation on field #47.
/// 3. `OwnershipStmts` walks **40 nested scopes** (`> 32` old depth cap) catching an immutability write at depth 40,
///    and `OwnershipEnv.placeRoot` resolves a **24-level** member chain (`> 16` old limit) — all with `0` leaks.
proven mod compiler.tests.t_w102_ownership_invariant_high_capacity

use al.std.text.string
use al.std.text.text_stream
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.verify.invariant_verify
use compiler.verify.ownership_env
use compiler.verify.ownership_stmts
use compiler.verify.sendable_check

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

private fun build48FieldStructSrc(pubVar47: bool) -> String {
    var src = String(capacity: 4096)
    src.appendBytes(b"proven mod wide_inv\npub struct Wide48 {\n")
    for i in 0..47 {
        src.appendBytes(b"    let f")
        _ = TextStreamFmt.writeU64(to: &src, i as u64)
        src.appendBytes(b": i64\n")
    }
    src.appendBytes(pubVar47 ? b"    pub var f47: i64\n" : b"    var f47: i64\n")
    src.appendBytes(b"    invariant { self.f47 >= 0 && self.f47 <= 100 }\n")
    src.appendBytes(b"    pub mutating fun set47(_ v: i64) spec { requires v >= 0 && v <= 100 } { self.f47 = v }\n")
    src.appendBytes(b"}\n")
    src
}

test "t1157 #1: SendableScan reverse-scans >64 slots to catch non-Sendable capture at slot #0 (0 leaks)" {
    var src = String(capacity: 4096)
    src.appendBytes(b"proven mod rev_scan\npub fun run(_ bad0: *u8) -> i64 {\n")
    for i in 0..80 {
        src.appendBytes(b"    let v")
        _ = TextStreamFmt.writeU64(to: &src, i as u64)
        src.appendBytes(b": i64 = ")
        _ = TextStreamFmt.writeU64(to: &src, i as u64)
        src.appendBytes(b"\n")
    }
    // `async let` returns scalar `1` (so return-escape is 0); ONLY SendableScan.lookupOuterKind(>64) catches `bad0` at slot #0!
    src.appendBytes(b"    async let hit = {\n        let leak: *u8 = bad0\n        1\n    }\n    v0 +% v79\n}\n")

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

test "t1157 #2: InvariantVerifier handles 48-field struct (>32 cap) and enforces R3 on field #47 (0 leaks)" {
    let goodSrc: String = build48FieldStructSrc(pubVar47: false)
    let badSrc: String = build48FieldStructSrc(pubVar47: true)
    var toks = Span<u64>(heap: 4096)
    var scr = Span<u32>(stack: 16)
    var ast = Span<u32>(heap: 16_384)
    var extra = Span<u32>(heap: 8192)
    var st = Span<u32>(stack: 8)
    var rep = Span<u32>(stack: 12)
    defer {
        toks.deallocate()
        ast.deallocate()
        extra.deallocate()
    }

    let gBytes: Span<u8> = goodSrc.utf8
    let gn: usize = AlLexer.tokenize(gBytes, &toks, &scr)
    st[0] = 0
    st[1] = 1
    st[2] = 0
    st[3] = 0
    let gRoot: u32 = AstModParser.parseModule(gBytes, toks[0..gn], &ast, &extra, &st)
    expect(InvariantVerifier.verifyModuleInvariants(gBytes, toks[0..gn], ast, extra, moduleRoot: gRoot, &rep) == 0)

    let bBytes: Span<u8> = badSrc.utf8
    let bn: usize = AlLexer.tokenize(bBytes, &toks, &scr)
    st[0] = 0
    st[1] = 1
    st[2] = 0
    st[3] = 0
    let bRoot: u32 = AstModParser.parseModule(bBytes, toks[0..bn], &ast, &extra, &st)
    expect(InvariantVerifier.verifyModuleInvariants(bBytes, toks[0..bn], ast, extra, moduleRoot: bRoot, &rep) >= 1)
}

test "t1157 #3: OwnershipStmts checks 40 nested scopes (>32 cap) & OwnershipEnv.placeRoot resolves 24-deep chain (0 leaks)" {
    // 1. 40 nested `if true { ... }` scopes with an illegal write to immutable `let x` at depth 40!
    var src = String(capacity: 2048)
    src.appendBytes(b"proven mod deep_own\npub fun f() -> i64 {\nlet x: i64 = 1\n")
    for _ in 0..40 { src.appendBytes(b"if true {\n") }
    src.appendBytes(b"x = 2\n")
    for _ in 0..40 { src.appendBytes(b"}\n") }
    src.appendBytes(b"x\n}\n")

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
    expect(OwnershipStmts.checkFunction(bytes, toks[0..nTok], ast, extra, syms, symbolCount: 0, functionNode: fnNode, ownerToken: 0xFFFF_FFFF) >= 1)

    // 2. OwnershipEnv.placeRoot traverses 24 nested member projections (past old limit 16!)
    var pAst = Span<u32>(stack: 256)
    var pSt = Span<u32>(stack: 8)
    pSt[1] = 1
    let rootId: u32 = AstArena.alloc(&pAst, &pSt, kind: AstKind.ident, aux: 0, tok: 0, a: 0, b: 0)
    var cur: u32 = rootId
    for _ in 0..24 {
        cur = AstArena.alloc(&pAst, &pSt, kind: AstKind.member, aux: 0, tok: 1, a: cur, b: 0)
    }
    expect(OwnershipEnv.placeRoot(pAst, cur) == rootId)
}
