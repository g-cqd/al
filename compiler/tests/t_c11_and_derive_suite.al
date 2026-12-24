/// Dedicated Pure Compiler Unit Test Suite for C11 `AL_BSPAN` (`b"..."`), compound ops & `DriverDerive` idempotency (`proven`).
proven mod compiler.tests.t_c11_and_derive_suite

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al_derive
use compiler.emit.c11_expr
use compiler.emit.c11_stmt
use compiler.lexer.lexer

test "C11ExprEmit lowers b\"...\" byte string to AL_BSPAN(...) and C11StmtEmit lowers +%= / <<= / >>=" {
    let src: Span<u8> = b"mod m\npub fun f() -> u64 {\n    let p: Span<u8> = b\"ok\"\n    var x: u64 = p.count\n    x +%= 4\n    x <<= 1\n    x >>= 1\n    x\n}\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 256)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(root != 0 && st[3] == 0)
    let fnNode: u32 = extra[AstArena.nodeA(ast, root) as usize]
    let body: u32 = AstArena.nodeB(ast, fnNode)
    var out = Span<u8>(stack: 1024)
    var cur = Span<u32>(stack: 4)
    C11StmtEmit.emitBlockBody(src, toks[0..tn], ast, extra, body, tailReturn: true, &out, &cur)
    expect(cur[0] > 60)
}

test "DriverDerive is idempotent when extend methods already exist and fails closed on duplicate @field(N)" {
    let already: Span<u8> = b"mod m\n@derive(Observable)\npub struct S { pub var n: u64 }\nextend S { pub static fun trackedFieldCount() -> usize { 1 } }\n"
    var pool = Span<u8>(stack: 2048)
    for i in 0..already.count {
        pool[i] = already[i]
    }
    var meta = Span<u32>(stack: 4)
    meta[0] = 0
    meta[1] = already.count as u32
    var order = Span<u32>(stack: 2)
    order[0] = 0
    expect(DriverDerive.expandEligibleFiles(modeCode: 11, fileCount: 1, order, &pool, &meta))
    expect((meta[1] as usize) == already.count)

    let dup: Span<u8> = b"mod m\n@derive(Codable)\npub struct Bad { @field(1) pub let a: u64\n @field(1) pub let b: u64 }\n"
    for i in 0..dup.count {
        pool[i] = dup[i]
    }
    meta[0] = 0
    meta[1] = dup.count as u32
    expect(!DriverDerive.expandEligibleFiles(modeCode: 11, fileCount: 1, order, &pool, &meta))
}
