/// Verification suite for Wave 52 (`t843`):
/// 1. Exact Type-Mismatch Diagnostic (`E0101`) pointing at offending expression token (NOT catch-all `E0100`);
/// 2. Exact `effects no_alloc` Diagnostic (`E0103`) pointing at heap allocation token (NOT catch-all `E0100`);
/// 3. Multi-Error Declaration & Statement Sync Recovery (`AstArena.errorCount` / `errorTokenAt` recording >= 2
///    independent syntax errors in a single parse pass instead of halting after the first!).
mod compiler.tests.t_exact_diag_and_recovery

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al1_driver
use compiler.lexer.lexer
use compiler.parser.cursor
use compiler.sema.symbols

fun checkSrc(_ src: Span<u8>, repOut: inout Span<u32>, toksOut: inout Span<u64>) -> u32 {
    var scratch = Span<u8>(stack: 32)
    var ast = Span<u32>(stack: 512)
    var extra = Span<u32>(stack: 512)
    var st = Span<u32>(stack: 16)
    let tn: usize = lexTokenize(src, &toksOut, &scratch)
    let root: u32 = AstModParser.parseModule(src, toksOut[0..tn], &ast, &extra, &st)
    if root == 0 || st[3] != 0 { return 99 }
    var syms = Span<u64>(stack: 512)
    var symSt = Span<u32>(stack: 4)
    let symCnt: u32 = SemaTable.indexModule(src, toksOut[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
    for i in 0..12 { repOut[i] = 0 }
    driverCheckModule(src, toksOut[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &repOut)
}

suite "Wave 52: Exact Type/Effect Diagnostics & Multi-Error Parser Recovery (t843)" {
    test "arithmetic on Str and bool='str' record exact E0101 (subKind=101) at expression token" {
        var rep = Span<u32>(stack: 12)
        var toks = Span<u64>(stack: 256)

        // 1. `a + b` where `b: Str` -> rep[9] == 101 (`E0101`) pointing at `+` on line 3 (NOT function header!)
        let src1: Span<u8> = b"mod t1\npub fun add(_ a: i64, _ b: Str) -> i64 {\n    let x: i64 = a + b\n    x\n}\n"
        expect(checkSrc(src1, &rep, &toks) > 0 && rep[9] == 101)
        let errTok1: u64 = toks[rep[8] as usize]
        expect(tokenKind(errTok1) == 52 && tokenOffset(errTok1) > 45)

        // 2. `let y: bool = "hello"` -> rep[9] == 101 (`E0101`) pointing at `"hello"`
        let src2: Span<u8> = b"mod t2\npub fun badBool() -> bool {\n    let y: bool = \"hello\"\n    y\n}\n"
        expect(checkSrc(src2, &rep, &toks) > 0 && rep[9] == 101)
        expect(tokenKind(toks[rep[8] as usize]) == 29)
    }

    test "heap allocation inside effects no_alloc records exact E0103 (subKind=1) at Span token" {
        var rep = Span<u32>(stack: 12)
        var toks = Span<u64>(stack: 256)
        let src: Span<u8> = b"proven mod t3\npub fun pureFn() -> u8 spec { effects no_alloc } {\n    var b = Span<u8>(capacity: 16)\n    b[0]\n}\n"
        expect(checkSrc(src, &rep, &toks) > 0 && rep[9] == 1)
        expect(AstArena.tokenMatches(src, toks[rep[8] as usize], b"Span"))
    }

    test "multi-error parser recovery records >= 2 distinct syntax errors in a single pass" {
        // Two independent syntax errors across two statements/functions (`;` + retired `const` at top level)
        let src: Span<u8> = b"mod t4\nconst badTop = 1\npub fun f1(_ x: i64) -> i64 {\n    let a = x;\n    let b = a;\n    b\n}\n"
        var toks = Span<u64>(stack: 256)
        var scratch = Span<u8>(stack: 32)
        var ast = Span<u32>(stack: 512)
        var extra = Span<u32>(stack: 512)
        var st = Span<u32>(stack: 16)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        expect(root != 0)
        // Primary error in st[3] + secondary errors in st[9..12] -> total >= 2 distinct token offsets!
        let errN: u32 = AstArena.errorCount(st)
        let e0: u32 = AstArena.errorTokenAt(st, index: 0)
        let e1: u32 = AstArena.errorTokenAt(st, index: 1)
        expect(errN >= 2 && e0 > 0 && e1 > e0)
    }
}
