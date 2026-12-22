/// Dedicated Pure Compiler Unit Test Suite for Lexer Sugar (`+%=`..`>>=`, `#!` shebang, nested interp quotes, `tokenMatches`) (`proven`).
proven mod compiler.tests.t_lexer_sugar_suite

use compiler.ast.arena
use compiler.lexer.lexer
use compiler.lexer.scanners
use compiler.parser.cursor

test "Lexer tokenizes +%=, -%=, *%=, <<=, >>= accurately while preserving >> split for nested generics" {
    let src: Span<u8> = b"+%= -%= *%= <<= >>= Array<Span<u8>>"
    var toks = Span<u64>(stack: 32)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(src, &toks, &scratch)
    expect(tn >= 12)
    expect(tokenKind(toks[0]) == 92 && tokenKind(toks[1]) == 93 && tokenKind(toks[2]) == 94)
    expect(tokenKind(toks[3]) == 95 && tokenKind(toks[4]) == 96)
    // Verify `>>` at the end of `Array<Span<u8>>` splits into two `>` (kind 46) tokens!
    expect(tokenKind(toks[tn -% 3]) == 46 && tokenKind(toks[tn -% 2]) == 46)
}

test "Lexer skips #! shebang, handles nested quotes inside string interpolation & matches words via AstArena.tokenMatches" {
    let script: Span<u8> = b"#!/usr/bin/env al\nlet s = \"a=\\(\"ok\")\"\n"
    var toks = Span<u64>(stack: 32)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(script, &toks, &scratch)
    expect(tn >= 5)
    expect(AstArena.tokenMatches(script, toks[0], b"let"))
    expect(AstArena.tokenMatches(script, toks[1], b"s"))
    expect(!AstArena.tokenMatches(script, toks[1], b"other"))
    expect(skipShebang(script) == 17)
}
