/// Dedicated Pure Compiler Unit Test Suite for `parse_expr`, `parse_stmt`, and `parse_mod_members` (`proven`).
proven mod compiler.tests.t_ast_parsers_suite

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.lexer.lexer

test "AST parsers handle compound wrapping/shift ops, guard, if-let, for-await & open slices cleanly" {
    let src: Span<u8> = b"mod m\npub fun demo(_ x: u64, _ opt: u64?, _ s: Span<u64>) -> u64 {\n    guard x > 0 else { return 0 }\n    var acc: u64 = x\n    acc +%= 3\n    acc -%= 1\n    acc *%= 2\n    acc <<= 1\n    acc >>= 1\n    let tail = s[1..]\n    let head = s[..2]\n    if let v = opt { acc +%= v }\n    for await item in s { acc +%= item }\n    acc +% tail.count +% head.count\n}\n"
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(root != 0 && st[3] == 0 && AstArena.nodeKind(ast, root) == AstKind.moduleNode())
    expect(AstArena.nodeB(ast, root) == 1)
}

test "parse_mod_members captures @derive(Codable, Observable), @field(N) & @ObservationIgnored flags accurately" {
    let src: Span<u8> = b"mod m\n@derive(Codable, Observable)\npub struct S {\n    @field(5) pub var count: i64\n    @ObservationIgnored var tmp: u64\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(root != 0 && st[3] == 0)
    let dOff = AstArena.nodeA(ast, root) as usize
    let stNode: u32 = extra[dOff]
    expect(AstArena.nodeKind(ast, stNode) == AstKind.structDeclaration())
    expect((AstArena.nodeAux(ast, stNode) & 0xC000) == 0xC000)
    let mOff = AstArena.nodeA(ast, stNode) as usize
    let f0: u32 = extra[mOff]
    let f1: u32 = extra[mOff +% 1]
    expect(((AstArena.nodeAux(ast, f0) >> 8) & 0xFF) == 5 && (AstArena.nodeAux(ast, f0) & 2) != 0)
    expect((AstArena.nodeAux(ast, f1) & 64) != 0)
}
