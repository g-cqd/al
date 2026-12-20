/// Pure-`al` Zero-Allocation `use`-Import Discovery Scanner (SH10).
///
/// Scans top-level `use a.b.c` declarations directly from tokenized `.al` source and writes
/// newline-delimited relative `.al` file paths (`std.*` -> `std/*.al`, `a.b.c` -> `a/b/c.al`)
/// into `out[0..cur[0])` without heap allocation.
mod bootstrap.graph.imports

use bootstrap.ast.arena
use bootstrap.emit.c11_buf
use bootstrap.lexer.lexer
use bootstrap.lexer.scanners
use bootstrap.lexer.token
use bootstrap.parser.cursor

/// Pure-`al` top-level `use`-import extractor feeding `SelfHostGraph.kahn_topo_sort`.
pub struct ImportScanner {
    private static fun emitSegment(
        _ src: Span<u8>, _ tok: u64, isFirst: bool, out: inout Span<u8>, cur: inout Span<u32>
    ) {
        if isFirst && AstArena.tokenIsWord(src, tok, 0x647473, len: 3) {
            C11Buf.putW(inout out, inout cur, 0x647473, len: 3) // "std"
            return
        }
        C11Buf.putSlice(src, off: tokenOffset(tok), len: tokenLength(tok), inout out, inout cur)
    }

    private static fun scanOneUse(
        _ src: Span<u8>, _ tokens: Span<u64>, startI: usize, tn: usize,
        out: inout Span<u8>, cur: inout Span<u32>
    ) -> usize {
        var i: usize = startI
        if i +% 1 < tn && AstArena.tokenIsWord(src, tokens[i], 0x6C61, len: 2) && tokenKind(tokens[i +% 1]) == 42 {
            i = i +% 2
        }
        var emitted: u32 = 0
        for _ in 0..16 {
            if i >= tn || tokenKind(tokens[i]) == 0 || tokenKind(tokens[i]) == 33 {
                break
            }
            if emitted > 0 { // '/'
                C11Buf.putB(inout out, inout cur, 47)
            }
            ImportScanner.emitSegment(src, tokens[i], isFirst: emitted == 0, inout out, inout cur)
            emitted = emitted +% 1
            i = i +% 1
            if i >= tn || tokenKind(tokens[i]) != 42 {
                break
            }
            i = i +% 1
        }
        if emitted > 0 { // ".al\n"
            C11Buf.putW(inout out, inout cur, 0x0A6C612E, len: 4)
        }
        i
    }

    /// Scans `src` for top-level `use` imports and writes `\n`-terminated `.al` paths into `out`.
    /// Returns the number of extracted imports.
    pub static fun extractImports(
        _ src: Span<u8>, toks: inout Span<u64>, scratch: inout Span<u8>,
        out: inout Span<u8>, cur: inout Span<u32>
    ) -> u32 {
        let tn: usize = al_lex_tokenize(src, inout toks, inout scratch)
        if tn == 0 || cur.count == 0 {
            return 0
        }
        cur[0] = 0
        var depth: u32 = 0
        var cnt: u32 = 0
        var i: usize = 0
        for i < tn limit tn {
            let k: u8 = tokenKind(toks[i])
            if k == 0 {
                break
            }
            if k == 33 {
                depth = depth +% 1
                i = i +% 1
            } else if k == 34 {
                if depth > 0 {
                    depth = depth -% 1
                }
                i = i +% 1
            } else if depth == 0 && k == 2 {
                let before: u32 = cur[0]
                i = ImportScanner.scanOneUse(src, toks, startI: i +% 1, tn: tn, inout out, inout cur)
                if cur[0] > before {
                    cnt = cnt +% 1
                }
            } else {
                i = i +% 1
            }
        }
        cnt
    }
}
