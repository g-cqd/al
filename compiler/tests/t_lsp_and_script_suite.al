/// Dedicated Pure Compiler Unit Test Suite for `al lsp 1.3`, `al doc`/`al mutate` & `al -e`/`#!/usr/bin/env al` Scripting (`proven`).
proven mod compiler.tests.t_lsp_and_script_suite

use compiler.driver.al_pure_dev_tools
use compiler.driver.al_pure_lsp_ext
use compiler.driver.al_pure_script
use compiler.lexer.lexer

test "PureLspExt resolves al.std.* use-paths to std/*.al and escapes JSON strings safely" {
    let imp: Span<u8> = b"al.std.ui.core.observation"
    var pathBuf = Span<u8>(stack: 64)
    let plen: usize = PureLspExt.resolveUseRelPath(imp, lo: 0, hi: imp.count, &pathBuf)
    expect(plen == 26 && pathBuf[0] == 's' && pathBuf[3] == '/' && pathBuf[plen -% 3] == '.' && pathBuf[plen -% 1] == 'l')

    var jbuf = Span<u8>(stack: 64)
    var jpos = Span<usize>(stack: 1)
    let raw: Span<u8> = b"x=\"y\"\nz"
    PureLspExt.putRangeJson(raw, lo: 0, hi: raw.count, &jbuf, &jpos)
    expect(jpos[0] == 10 && jbuf[2] == '\\' && jbuf[3] == '"' && jbuf[7] == '\\' && jbuf[8] == 'n')
}

test "PureScript wraps shebang scripts with hoisted use imports and PureDevTools scores FormalSAT mutants" {
    expect(PureScript.isAlFilePath("audit.al") && !PureScript.isAlFilePath("build"))
    let script: Span<u8> = b"#!/usr/bin/env al\nuse al.std.io.path\nlet x: u64 = 1\n"
    var wrapped = Span<u8>(stack: 512)
    let wn: usize = PureScript.wrapScriptBody(script, len: script.count, &wrapped)
    expect(wn > 60 && PureScript.hasExplicitMain(wrapped, len: wn))

    expect(PureDevTools.isHtmlPath("site/index.html") && !PureDevTools.isHtmlPath("README.md"))
    let specSrc: Span<u8> = b"proven mod m\npub fun two() -> u64 spec { ensures result == 2 } { 2 }\n"
    var toks = Span<u64>(stack: 64)
    var scratch = Span<u8>(stack: 16)
    let tn: usize = al_lex_tokenize(specSrc, &toks, &scratch)
    var counts = Span<u32>(stack: 2)
    PureDevTools.executeSpecMutants(specSrc, toks[0..tn], maxMutants: 4, &counts)
    expect(counts[0] >= 1 && counts[1] >= 1)
}
