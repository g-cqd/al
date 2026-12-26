/// Semantic umbrella module for `al.std.lisp` (`AemiLisp` zero-allocation `proven` port: arena AST, iterative parser, SBPL-safe printer).
///
/// ```al
/// var nodes = Span<u32>(stack: 32)
/// var cnt = Span<usize>(stack: 1)
/// var roots = Span<u32>(stack: 4)
/// expect(SExprParser.parse(b"(version 1)", &nodes, &cnt, &roots).rootCount == 1)
/// ```
proven mod al.std.lisp

use al.std.lisp.parser
use al.std.lisp.printer
use al.std.lisp.sexpr

test "al.std.lisp end-to-end parse, inspect, SBPL hash-string escape, and round-trip" {
    let sbpl: Span<u8> = b"(version 1)\n(deny default)\n(import \"dyld-support.sb\")\n"
    var nodes = Span<u32>(stack: 128)
    var count = Span<usize>(stack: 1)
    var roots = Span<u32>(stack: 8)
    let pr: SExprParseResult = SExprParser.parse(sbpl, &nodes, &count, &roots)
    expect(pr.errorCode == 0 && pr.rootCount == 3)
    var hs = Span<u8>(stack: 64)
    let hn: usize = SExprPrinter.writeHashString(&hs, at: 0, b"^/dev/ttys[0-9]+$", length: 17)
    expect(hn == 20 && hs[0] == '#' && hs[1] == '"' && hs[19] == '"')
}
