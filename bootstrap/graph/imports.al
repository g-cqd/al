/// Pure-`al` Zero-Allocation `use`-Import Discovery Scanner (SH10).
///
/// Scans top-level `use a.b.c` declarations directly from tokenized `.al` source and writes
/// newline-delimited relative `.al` file paths (`std.*` -> `stdlib/*.al`, `a.b.c` -> `a/b/c.al`)
/// into `out[0..cur[0])` without heap allocation.
mod bootstrap.graph.imports

use bootstrap.lexer.token
use bootstrap.lexer.scanners
use bootstrap.lexer.lexer
use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.emit.c11_buf

/// Pure-`al` top-level `use`-import extractor feeding `SelfHostGraph.kahn_topo_sort`.
pub struct ImportScanner {
    private fun emit_segment(
        _ src: Span<u8>, _ tok: u64, is_first: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if is_first && AstArena.tok_is_word(src, tok, 0x647473, len: 3) {
            C11Buf.put_w(mut out, mut cur, 0x62696C647473, len: 6) // "stdlib"
            return
        }
        C11Buf.put_slice(src, off: tok_off(tok), len: tok_len(tok), mut out, mut cur)
    }

    private fun scan_one_use(
        _ src: Span<u8>, _ tokens: Span<u64>, start_i: usize, tn: usize,
        mut out: Span<u8>, mut cur: Span<u32>
    ) -> usize {
        var i: usize = start_i
        if i +% 1 < tn && AstArena.tok_is_word(src, tokens[i], 0x6C61, len: 2) && tok_kind(tokens[i +% 1]) == 42 {
            i = i +% 2
        }
        var emitted: u32 = 0
        for _ in 0..16 {
            if i >= tn || tok_kind(tokens[i]) == 0 || tok_kind(tokens[i]) == 33 { break }
            if emitted > 0 { C11Buf.put_b(mut out, mut cur, 47) } // '/'
            ImportScanner.emit_segment(src, tokens[i], is_first: emitted == 0, mut out, mut cur)
            emitted = emitted +% 1
            i = i +% 1
            if i >= tn || tok_kind(tokens[i]) != 42 { break }
            i = i +% 1
        }
        if emitted > 0 { C11Buf.put_w(mut out, mut cur, 0x0A6C612E, len: 4) } // ".al\n"
        i
    }

    /// Scans `src` for top-level `use` imports and writes `\n`-terminated `.al` paths into `out`.
    /// Returns the number of extracted imports.
    pub fun extract_imports(
        _ src: Span<u8>, mut toks: Span<u64>, mut scratch: Span<u8>,
        mut out: Span<u8>, mut cur: Span<u32>
    ) -> u32 {
        let tn: usize = al_lex_tokenize(src, mut toks, mut scratch)
        if tn == 0 || cur.count == 0 { return 0 }
        cur[0] = 0
        var depth: u32 = 0
        var cnt: u32 = 0
        var i: usize = 0
        for i < tn limit tn {
            let k: u8 = tok_kind(toks[i])
            if k == 0 { break }
            if k == 33 {
                depth = depth +% 1; i = i +% 1
            } else if k == 34 {
                if depth > 0 { depth = depth -% 1 }
                i = i +% 1
            } else if depth == 0 && k == 2 {
                let before: u32 = cur[0]
                i = ImportScanner.scan_one_use(src, toks, start_i: i +% 1, tn: tn, mut out, mut cur)
                if cur[0] > before { cnt = cnt +% 1 }
            } else {
                i = i +% 1
            }
        }
        cnt
    }
}
