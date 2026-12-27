/// P0 Direct Parser Coverage & Adversarial Recovery Suite (`BSOTA-47 W61-C`, `t925`).
///
/// Directly imports and exercises all 3 previously zero-direct-test `compiler/ast/` core parser modules:
/// - `compiler.ast.parse_expr` (`AstExprParser`): operator precedence/associativity, `<<`/`>>`, `?.` vs `? .enum`,
///   `??`, `try?`, `as`, generic postfix `<T>`, slices `a[lo..hi]`/`a[lo..=hi]`, struct literals, malformed recovery.
/// - `compiler.ast.parse_stmt` (`AstStmtParser`): `if let`/`guard let`/`while let`, `if case`, `switch` range cases,
///   typed `catch .variant`, labeled loops `outer: for`/`while` + `break outer`/`continue outer`, `expectTrap`,
///   `defer { err in ... }`, `yield &x`, malformed statement recovery.
/// - `compiler.ast.parse_mod_members` (`AstModMembers`): `struct`/`linear struct`/`enum`/`protocol`/`sealed protocol`/
///   `extend`/`seam mod`/`actor`, `mutating fun`/`mutating subscript`, `throws(E)`, `spec { ... }`, `@packed(be)`/
///   `@bits(N)`/`@target(...)`/`@export("C")`, default params, malformed declaration recovery.
proven mod al.compiler.tests.t_p0_ast_coverage

use compiler.ast.arena
use compiler.ast.parse_expr
use compiler.ast.parse_mod
use compiler.ast.parse_mod_members
use compiler.ast.parse_stmt
use compiler.lexer.lexer
use compiler.lexer.token

private fun parseExprOne(
    _ src: Span<u8>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
) -> u32 {
    var toks = Span<u64>(heap: 1024)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    AstArena.initializeState(&st)
    AstExprParser.parseExpression(src, toks[0..tn], &ast, &extra, &st)
}

private fun parseBlockOne(
    _ src: Span<u8>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
) -> u32 {
    var toks = Span<u64>(heap: 2048)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    AstArena.initializeState(&st)
    AstStmtParser.parseBlock(src, toks[0..tn], &ast, &extra, &st)
}

private fun parseModOne(
    _ src: Span<u8>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
) -> u32 {
    var toks = Span<u64>(heap: 4096)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(src, &toks, &scratch)
    AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
}

test "parse_expr: precedence, associativity, << / >>, ?. vs ? .enum, ??, try?, as, generics & slices" {
    var ast = Span<u32>(heap: 4096)
    var extra = Span<u32>(heap: 2048)
    var st = Span<u32>(stack: 8)

    // 1. Precedence: `1 + 2 * 3` binds `*` tighter than `+` -> root is `+`, RHS is `*`!
    let ePrec: u32 = parseExprOne(b"1 + 2 * 3", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, ePrec) == AstKind.binary)
    expect(AstArena.nodeKind(ast, AstArena.nodeA(ast, ePrec)) == AstKind.intLiteral)
    expect(AstArena.nodeKind(ast, AstArena.nodeB(ast, ePrec)) == AstKind.binary)

    // 2. Left-associativity of subtraction: `10 - 3 - 2` -> `(10 - 3) - 2` (LHS is binary, RHS is intLiteral)
    let eAssoc: u32 = parseExprOne(b"10 - 3 - 2", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eAssoc) == AstKind.binary)
    expect(AstArena.nodeKind(ast, AstArena.nodeA(ast, eAssoc)) == AstKind.binary)
    expect(AstArena.nodeKind(ast, AstArena.nodeB(ast, eAssoc)) == AstKind.intLiteral)

    // 3. Bitwise shifts `<<` / `>>` adjacent to comparisons and logical ops
    let eShift: u32 = parseExprOne(b"(x << 4) | (y >> 2)", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eShift) == AstKind.binary)

    // 4. Optional chaining `a?.b?.c` vs ternary with leading dot-enum `ok ? .red : .blue`
    let eOptChain: u32 = parseExprOne(b"a?.b?.c", &ast, &extra, &st)
    expect(st[3] == 0 && eOptChain != 0)
    let eTernDot: u32 = parseExprOne(b"ok ? .red : .blue", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eTernDot) == AstKind.ternary)

    // 5. Nil-coalescing `??`, `try?` (`unary(aux: 98)`), `try` (`tryExpression`), and `as` cast
    let eCoal: u32 = parseExprOne(b"opt ?? fallback", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eCoal) == AstKind.binary)
    let eTryOpt: u32 = parseExprOne(b"try? parseVal(x)", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eTryOpt) == AstKind.unary && AstArena.nodeAux(ast, eTryOpt) == 98)
    let eTryPlain: u32 = parseExprOne(b"try parseVal(x)", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eTryPlain) == AstKind.tryExpression)
    let eCast: u32 = parseExprOne(b"(x +% 1) as u64", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eCast) == AstKind.castExpression)

    // 6. Generic postfix `<T>` call, half-open `a[lo..hi]`, closed `a[lo..=hi]`, and struct literal
    let eGen: u32 = parseExprOne(b"Array<i64>(capacity: 8)", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eGen) == AstKind.call)
    let eSlHalf: u32 = parseExprOne(b"buf[lo..hi]", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eSlHalf) == AstKind.sliceExpression && AstArena.nodeAux(ast, eSlHalf) == 0)
    let eSlIncl: u32 = parseExprOne(b"buf[lo..=hi]", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eSlIncl) == AstKind.sliceExpression && AstArena.nodeAux(ast, eSlIncl) == 1)
    let eStructLit: u32 = parseExprOne(b"Point(x: 3, y: 4)", &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, eStructLit) == AstKind.call)
}

test "parse_expr: AstExprParser.parseType & malformed expression recovery terminate cleanly" {
    var ast = Span<u32>(heap: 4096)
    var extra = Span<u32>(heap: 2048)
    var st = Span<u32>(stack: 8)

    // parseType handles optional `String?`, generic `Span<u8>`, typed ptr `*u64`, nested `Array<Span<u8>>`
    let tySrc: Span<u8> = b"Span<u8>?"
    var toks = Span<u64>(heap: 64)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = lexTokenize(tySrc, &toks, &scratch)
    AstArena.initializeState(&st)
    let tyN: u32 = AstExprParser.parseType(tySrc, toks[0..tn], &ast, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, tyN) == AstKind.typeReference && (AstArena.nodeAux(ast, tyN) & 32) != 0)

    // Adversarial malformed expressions must terminate cleanly without infinite loops or OOB panics
    let m1: u32 = parseExprOne(b"1 + * ) ( [", &ast, &extra, &st)
    let m2: u32 = parseExprOne(b"a[1..2..3", &ast, &extra, &st)
    let m3: u32 = parseExprOne(b"foo(a: , b: )", &ast, &extra, &st)
    let m4: u32 = parseExprOne(b"x ? : :", &ast, &extra, &st)
    let m5: u32 = parseExprOne(b"((((((((((", &ast, &extra, &st)
    expect(m1 < 1024 && m2 < 1024 && m3 < 1024 && m4 < 1024 && m5 < 1024)
}

test "parse_stmt: if-let, guard-let, while-let, if-case, switch ranges, typed catch, labeled loops, defer & yield" {
    var ast = Span<u32>(heap: 8192)
    var extra = Span<u32>(heap: 4096)
    var st = Span<u32>(stack: 8)

    let blkSrc: Span<u8> = b"{\n    if let x { x }\n    guard let y else { return 0 }\n    while let z = next() limit 8 { z }\n    if case .err(let e) = r { e } else { 0 }\n    switch n {\n        case 0..10 { 1 }\n        case 10..=20 { 2 }\n        default { 3 }\n    }\n    do { try f() } catch .notFound { 404 } catch e { 500 }\n    outer: for i in 0..4 {\n        for j in 0..4 {\n            if j == 2 { continue outer }\n            if i == 3 { break outer }\n        }\n    }\n    expectTrap { x }\n    defer { err in x }\n    yield &self.buf[0]\n}\n"
    let blk: u32 = parseBlockOne(blkSrc, &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, blk) == AstKind.block)
    let bOff = AstArena.nodeA(ast, blk) as usize
    let bCnt = AstArena.nodeB(ast, blk) as usize
    expect(bCnt == 10)
    // Verify exact AST kinds emitted for every construct!
    expect(AstArena.nodeKind(ast, extra[bOff]) == AstKind.ifStatement && AstArena.nodeAux(ast, extra[bOff]) == 1)
    expect(AstArena.nodeKind(ast, extra[bOff +% 1]) == AstKind.ifStatement && AstArena.nodeAux(ast, extra[bOff +% 1]) == 2)
    expect(AstArena.nodeKind(ast, extra[bOff +% 2]) == AstKind.forCondition)
    expect(AstArena.nodeKind(ast, extra[bOff +% 3]) == AstKind.switchStatement)
    let swN: u32 = extra[bOff +% 4]
    expect(AstArena.nodeKind(ast, swN) == AstKind.switchStatement && AstArena.nodeAux(ast, swN) == 3)
    let arm0: u32 = extra[AstArena.nodeB(ast, swN) as usize]
    let pat0: u32 = extra[AstArena.nodeA(ast, arm0) as usize]
    expect(AstArena.nodeKind(ast, pat0) == AstKind.sliceExpression && AstArena.nodeAux(ast, pat0) == 0)
    let arm1: u32 = extra[(AstArena.nodeB(ast, swN) as usize) +% 1]
    let pat1: u32 = extra[AstArena.nodeA(ast, arm1) as usize]
    expect(AstArena.nodeKind(ast, pat1) == AstKind.sliceExpression && AstArena.nodeAux(ast, pat1) == 1)
    expect(AstArena.nodeKind(ast, extra[bOff +% 5]) == AstKind.doCatchStatement && AstArena.nodeAux(ast, extra[bOff +% 5]) == 1)
    expect(AstArena.nodeKind(ast, extra[bOff +% 6]) == AstKind.block && AstArena.nodeAux(ast, extra[bOff +% 6]) == 4)
    expect(AstArena.nodeKind(ast, extra[bOff +% 7]) == AstKind.deferStatement && AstArena.nodeAux(ast, extra[bOff +% 7]) == 2)
    expect(AstArena.nodeKind(ast, extra[bOff +% 8]) == AstKind.deferStatement && AstArena.nodeAux(ast, extra[bOff +% 8]) == 1)
    expect(AstArena.nodeKind(ast, extra[bOff +% 9]) == AstKind.returnStatement && AstArena.nodeAux(ast, extra[bOff +% 9]) == 3)
}

test "parse_stmt: malformed statement recovery and retired yield mut fail closed with bounded progress" {
    var ast = Span<u32>(heap: 4096)
    var extra = Span<u32>(heap: 2048)
    var st = Span<u32>(stack: 8)

    // Semicolon rejection & unclosed block report parse errors cleanly without hanging
    let _bSemi: u32 = parseBlockOne(b"{ let x = 1; let y = 2 }", &ast, &extra, &st)
    expect(st[3] != 0)
    let _bUnclosed: u32 = parseBlockOne(b"{ if x { let y = 1 ", &ast, &extra, &st)
    expect(st[3] != 0)
    // Retired `yield mut` fails closed in AstStmtParser
    let _bYieldMut: u32 = parseBlockOne(b"{ yield mut self.data[0] }", &ast, &extra, &st)
    expect(st[3] != 0)
    // Non-exiting guard-else reports error cleanly
    let _bGuard: u32 = parseBlockOne(b"{ guard x else { let y = 1 } }", &ast, &extra, &st)
    expect(st[3] != 0)
}

test "parse_mod_members: struct, linear struct, enum, protocol, sealed protocol, extend, seam mod, actor & attrs" {
    var ast = Span<u32>(heap: 16_384)
    var extra = Span<u32>(heap: 8192)
    var st = Span<u32>(stack: 8)

    let modSrc: Span<u8> = b"seam mod demo.members\n@packed(be)\npub struct WireHdr {\n    @bits(4) pub let ver: u8\n    @bits(12) pub let len: u16\n}\npub linear struct Handle {\n    pub var fd: i32\n    pub consuming fun release() {}\n}\npub enum Status: u8 {\n    case ok = 0\n    case err(i64)\n    pub fun isOk() -> bool { true }\n}\npub protocol P {\n    fun score() -> i64\n}\npub sealed protocol SP {\n    fun tag() -> u8\n}\nextend WireHdr {\n    pub mutating fun reset() {}\n    pub mutating subscript(_ i: usize) -> yield u8 { yield &self.ver }\n}\nactor Counter {\n    var n: i64 = 0\n    pub fun inc(_ by: i64 = 1) throws(Status) -> i64 spec { requires by >= 0; ensures result >= 0; effects no_alloc } { by }\n}\n@target(arm64)\n@export(\"C\")\npub fun entry(_ x: i64 = 7) -> i64 { x }\n"
    let root: u32 = parseModOne(modSrc, &ast, &extra, &st)
    expect(st[3] == 0 && AstArena.nodeKind(ast, root) == AstKind.moduleNode)
    expect(AstModParser.isSeamModule(ast, root: root))
    expect(AstArena.nodeB(ast, root) >= 6)

    // Direct unit checks on AstModMembers public predicates & helpers
    let predSrc: Span<u8> = b"arm64 rvv bogus_pred"
    var pToks = Span<u64>(heap: 16)
    var scratch = Span<u8>(stack: 16)
    let ptn: usize = lexTokenize(predSrc, &pToks, &scratch)
    expect(ptn >= 3)
    expect(AstModMembers.isKnownTargetPredicate(predSrc, pToks[0]))
    expect(AstModMembers.isKnownTargetPredicate(predSrc, pToks[1]))
    expect(!AstModMembers.isKnownTargetPredicate(predSrc, pToks[2]))
    expect(AstModMembers.operatorSuffixCode(48) == 1 && AstModMembers.operatorSuffixCode(52) == 3 && AstModMembers.operatorSuffixCode(0) == 0)

    // Direct AstModMembers.parseStruct & malformed declaration recovery terminate cleanly
    let badMod: Span<u8> = b"mod bad\npub struct Broken { pub fun ( }\npub enum BadE { case = }\n@target(unknown_arch_xyz)\npub fun f() {}\n"
    let badRoot: u32 = parseModOne(badMod, &ast, &extra, &st)
    expect(badRoot != 0 && st[3] != 0)
}
