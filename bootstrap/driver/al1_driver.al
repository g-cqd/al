/// Pure-`al` Stage-1 Self-Hosting Compiler Driver (`al1`, SH4).
///
/// Single-parse per file: lexes & parses each `.al` module ONCE into the flat SoA `AstArena`,
/// indexes its symbols into `SemaTable`, and emits both forward prototypes and C11 definitions.
mod bootstrap.driver.al1_driver

use bootstrap.lexer.token
use bootstrap.lexer.scanners
use bootstrap.lexer.lexer
use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.ast.parse_expr
use bootstrap.ast.parse_stmt
use bootstrap.ast.parse_mod
use bootstrap.sema.symbols
use bootstrap.emit.c11_buf
use bootstrap.emit.c11_rt
use bootstrap.emit.c11_expr
use bootstrap.emit.c11_stmt
use bootstrap.emit.c11_ast
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_render
use bootstrap.emit.llvm_lower_expr
use bootstrap.emit.llvm_ast
use bootstrap.emit.llvm_bin
use bootstrap.graph.scc
use bootstrap.graph.imports
use bootstrap.verify.sat_rup
use bootstrap.verify.checker

/// Stage-1 pure-`al` single-parse compiler driver (`al1`).
pub struct Al1Driver {
    /// Lexes & parses `src` ONCE into `ast`/`extra` and indexes symbols into `syms`.
    /// Returns the root `AstKind.module_node()` ID (`0` on empty/error; `st[3] != 0` indicates error).
    pub fun parse_and_index(
        _ src: Span<u8>,
        file_id: u32,
        mut toks: Span<u64>,
        mut scratch: Span<u8>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>,
        mut syms: Span<u64>,
        mut sym_st: Span<u32>
    ) -> u32 {
        let tn: usize = al_lex_tokenize(src, mut toks, mut scratch)
        if tn == 0 { return 0 }
        let root: u32 = AstModParser.parse_module(src, toks, mut ast, mut extra, mut st)
        if st.count >= 4 && st[3] != 0 { return 0 }
        let _sc: u32 = SemaTable.index_module(
            src, toks, ast, extra, mod_root: root, file_id: file_id, mut syms, mut sym_st
        )
        root
    }

    /// Emits both forward prototypes (`proto_out`/`pcur`) and C11 bodies (`body_out`/`bcur`)
    /// from an already-parsed module AST without re-lexing or re-parsing!
    pub fun emit_both(
        _ src: Span<u8>,
        _ toks: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        mod_root: u32,
        mut proto_out: Span<u8>,
        mut pcur: Span<u32>,
        mut body_out: Span<u8>,
        mut bcur: Span<u32>
    ) {
        if mod_root == 0 { return }
        C11AstEmit.emit_module_pass(
            src, toks, ast, extra, mod_root: mod_root, proto_only: true, mut proto_out, mut pcur
        )
        C11AstEmit.emit_module_pass(
            src, toks, ast, extra, mod_root: mod_root, proto_only: false, mut body_out, mut bcur
        )
    }
}

/// Exported pure-`al` C-ABI Stage-1 parse+index entrypoint (`al1` -> `al2` -> `al3`).
pub fun al1_parse_and_index(
    _ src: Span<u8>,
    file_id: u32,
    mut toks: Span<u64>,
    mut scratch: Span<u8>,
    mut ast: Span<u32>,
    mut extra: Span<u32>,
    mut st: Span<u32>,
    mut syms: Span<u64>,
    mut sym_st: Span<u32>
) -> u32 {
    Al1Driver.parse_and_index(
        src, file_id: file_id, mut toks, mut scratch, mut ast, mut extra, mut st, mut syms, mut sym_st
    )
}

/// Exported pure-`al` C-ABI Stage-1 dual-buffer C11 emit entrypoint (`al1` -> `al2` -> `al3`).
pub fun al1_emit_both(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    mod_root: u32,
    mut proto_out: Span<u8>,
    mut pcur: Span<u32>,
    mut body_out: Span<u8>,
    mut bcur: Span<u32>
) {
    Al1Driver.emit_both(
        src, toks, ast, extra, mod_root: mod_root, mut proto_out, mut pcur, mut body_out, mut bcur
    )
}

/// Exported pure-`al` C-ABI Stage-2 strongly-typed LLVM IR emit entrypoint (SH12).
pub fun al1_emit_llvm(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    sym_cnt: u32,
    mod_root: u32,
    mut out: Span<u8>,
    mut cur: Span<u32>
) -> usize {
    LlvmAstLower.emit_module(src, toks, ast, extra, syms, sym_cnt: sym_cnt, mod_root: mod_root, mut out, mut cur)
}

/// Exported pure-`al` C-ABI zero-text binary typed-IR packer entrypoint (SH16).
pub fun al1_emit_llvm_bin(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    sym_cnt: u32,
    mod_root: u32,
    mut bin_out: Span<u64>,
    mut cur: Span<u32>
) -> usize {
    LlvmBinEmit.emit_module_bin(src, toks, ast, extra, syms, sym_cnt: sym_cnt, mod_root: mod_root, mut bin_out, mut cur)
}

/// Exported pure-`al` C-ABI `use`-import extractor entrypoint (SH10).
pub fun al1_extract_imports(
    _ src: Span<u8>,
    mut toks: Span<u64>,
    mut scratch: Span<u8>,
    mut out: Span<u8>,
    mut cur: Span<u32>
) -> u32 {
    ImportScanner.extract_imports(src, mut toks, mut scratch, mut out, mut cur)
}

/// Exported pure-`al` C-ABI Kahn topological sort entrypoint (SH10).
pub fun al1_topo_sort(
    node_count: usize,
    _ row_ptr: Span<u32>,
    _ col_idx: Span<u32>,
    mut indeg: Span<u32>,
    mut visited: Span<u8>,
    mut out_order: Span<u32>
) -> usize {
    SelfHostGraph.kahn_topo_sort(
        node_count: node_count, row_ptr, col_idx, mut indeg, mut visited, mut out_order
    )
}

/// Exported pure-`al` C-ABI semantic checker entrypoint (`al3 check`, SH18).
pub fun al1_check_module(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    sym_cnt: u32,
    mod_root: u32,
    mut rep: Span<u32>
) -> u32 {
    SelfHostCheck.check_module(src, toks, ast, extra, syms, sym_cnt: sym_cnt, mod_root: mod_root, mut rep)
}

/// Exported pure-`al` C-ABI RUP-certified verifier entrypoint (`al3 verify`, SH18).
pub fun al1_verify_module(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    sym_cnt: u32,
    mod_root: u32,
    mut rep: Span<u32>
) -> u32 {
    SelfHostCheck.verify_module(src, toks, ast, extra, syms, sym_cnt: sym_cnt, mod_root: mod_root, mut rep)
}
