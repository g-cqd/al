/// Dedicated Pure Compiler Unit Test Suite for `symbols_index`, `symbols_meta`, `symbols_overload`, `symbols_defaults` (`proven`).
proven mod compiler.tests.t_sema_suite

use compiler.ast.parse_mod
use compiler.lexer.lexer
use compiler.sema.symbols

test "SemaTable indexes structs, mutating/const methods, defaults & overloads accurately" {
    let src: Span<u8> = b"mod m\npub struct Box {\n    pub var n: u64\n    pub fun read() -> u64 { self.n }\n    pub mutating fun bump(_ d: u64 = 1) { self.n +%= d }\n}\npub fun pick(_ a: u64) -> u64 { a }\npub fun pick(_ a: u64, _ b: u64) -> u64 { a +% b }\n"
    var toks = Span<u64>(stack: 256)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    var ast = Span<u32>(stack: 1024)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 8)
    let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
    expect(root != 0 && st[3] == 0)

    var syms = Span<u64>(heap: 40_960)
    var symSt = Span<u32>(stack: 4)
    SemaTable.preRegisterModuleTypes(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    expect(sc == 5)

    // Verify `Box.bump` mutating receiver (`symbolMutatesReceiver`) AND default param (`symbolDefaultParameterCount`).
    var occupied: u64 = 0
    var mutCnt: u64 = 0
    var defCnt: u64 = 0
    for i in 0..4096 {
        if syms[i *% 10] != 0 {
            occupied +%= 1
            if SemaTable.symbolMutatesReceiver(syms, i as u32) {
                mutCnt +%= 1
            }
            if SemaTable.symbolDefaultParameterCount(syms, i as u32) > 0 {
                defCnt +%= 1
            }
        }
    }
    expect(occupied == 5 && mutCnt == 1 && defCnt == 1)
}
