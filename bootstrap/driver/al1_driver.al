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
    /// Lexes & parses `src` into `ast`/`extra` and pre-registers only its top-level `struct`/`enum` type names.
    pub fun parseOnly(
        _ src: Span<u8>,
        fileIdentifier: u32,
        mut toks: Span<u64>,
        mut scratch: Span<u8>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>,
        mut syms: Span<u64>,
        mut symbolState: Span<u32>
    ) -> u32 {
        let tn: usize = al_lex_tokenize(src, mut toks, mut scratch)
        if tn == 0 { return 0 }
        let root: u32 = AstModParser.parseModule(src, toks, mut ast, mut extra, mut st)
        if st.count >= 4 && st[3] != 0 { return 0 }
        SemaTable.preRegisterModuleTypes(src, toks, ast, extra, moduleRoot: root, fileIdentifier: fileIdentifier, mut syms, mut symbolState)
        root
    }

    /// Lexes & parses `src` ONCE into `ast`/`extra` and indexes symbols into `syms`.
    /// Returns the root `AstKind.module_node()` ID (`0` on empty/error; `st[3] != 0` indicates error).
    pub fun parseAndIndex(
        _ src: Span<u8>,
        fileIdentifier: u32,
        mut toks: Span<u64>,
        mut scratch: Span<u8>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>,
        mut syms: Span<u64>,
        mut symbolState: Span<u32>
    ) -> u32 {
        let tn: usize = al_lex_tokenize(src, mut toks, mut scratch)
        if tn == 0 { return 0 }
        let root: u32 = AstModParser.parseModule(src, toks, mut ast, mut extra, mut st)
        if st.count >= 4 && st[3] != 0 { return 0 }
        let _sc: u32 = SemaTable.indexModule(
            src, toks, ast, extra, moduleRoot: root, fileIdentifier: fileIdentifier, mut syms, mut symbolState
        )
        root
    }

    /// Emits both forward prototypes (`proto_out`/`pcur`) and C11 bodies (`body_out`/`bcur`)
    /// from an already-parsed module AST without re-lexing or re-parsing!
    pub fun emitBoth(
        _ src: Span<u8>,
        _ toks: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        moduleRoot: u32,
        mut prototypeOutput: Span<u8>,
        mut pcur: Span<u32>,
        mut bodyOutput: Span<u8>,
        mut bcur: Span<u32>
    ) {
        if moduleRoot == 0 { return }
        C11AstEmit.emitModulePass(
            src, toks, ast, extra, moduleRoot: moduleRoot, prototypeOnly: true, mut prototypeOutput, mut pcur
        )
        C11AstEmit.emitModulePass(
            src, toks, ast, extra, moduleRoot: moduleRoot, prototypeOnly: false, mut bodyOutput, mut bcur
        )
    }
}

/// Exported pure-`al` C-ABI Stage-1 parse+index entrypoint (`al1` -> `al2` -> `al3`).
pub fun al1_parse_and_index(
    _ src: Span<u8>,
    fileIdentifier: u32,
    mut toks: Span<u64>,
    mut scratch: Span<u8>,
    mut ast: Span<u32>,
    mut extra: Span<u32>,
    mut st: Span<u32>,
    mut syms: Span<u64>,
    mut symbolState: Span<u32>
) -> u32 {
    Al1Driver.parseAndIndex(
        src, fileIdentifier: fileIdentifier, mut toks, mut scratch, mut ast, mut extra, mut st, mut syms, mut symbolState
    )
}

/// Exported pure-`al` C-ABI Stage-1 dual-buffer C11 emit entrypoint (`al1` -> `al2` -> `al3`).
pub fun al1_emit_both(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    moduleRoot: u32,
    mut prototypeOutput: Span<u8>,
    mut pcur: Span<u32>,
    mut bodyOutput: Span<u8>,
    mut bcur: Span<u32>
) {
    Al1Driver.emitBoth(
        src, toks, ast, extra, moduleRoot: moduleRoot, mut prototypeOutput, mut pcur, mut bodyOutput, mut bcur
    )
}

/// Exported pure-`al` C-ABI Stage-2 strongly-typed LLVM IR emit entrypoint (SH12).
pub fun al1_emit_llvm(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    symbolCount: u32,
    moduleRoot: u32,
    mut out: Span<u8>,
    mut cur: Span<u32>
) -> usize {
    LlvmAstLower.emitModule(src, toks, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, mut out, mut cur)
}

/// Exported pure-`al` C-ABI zero-text binary typed-IR packer entrypoint (SH16).
pub fun al1_emit_llvm_bin(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    symbolCount: u32,
    moduleRoot: u32,
    mut binaryOutput: Span<u64>,
    mut cur: Span<u32>
) -> usize {
    LlvmBinEmit.emitModuleBinary(src, toks, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, mut binaryOutput, mut cur)
}

/// Exported pure-`al` C-ABI `use`-import extractor entrypoint (SH10).
pub fun al1_extract_imports(
    _ src: Span<u8>,
    mut toks: Span<u64>,
    mut scratch: Span<u8>,
    mut out: Span<u8>,
    mut cur: Span<u32>
) -> u32 {
    ImportScanner.extractImports(src, mut toks, mut scratch, mut out, mut cur)
}

/// Exported pure-`al` C-ABI Kahn topological sort entrypoint (SH10).
pub fun al1_topo_sort(
    nodeCount2: usize,
    _ rowPointer: Span<u32>,
    _ colIndex: Span<u32>,
    mut indeg: Span<u32>,
    mut visited: Span<u8>,
    mut outputOrder: Span<u32>
) -> usize {
    SelfHostGraph.kahnTopoSort(
        nodeCount2: nodeCount2, rowPointer, colIndex, mut indeg, mut visited, mut outputOrder
    )
}

/// Exported pure-`al` C-ABI semantic checker entrypoint (`al3 check`, SH18).
pub fun al1_check_module(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    symbolCount: u32,
    moduleRoot: u32,
    mut rep: Span<u32>
) -> u32 {
    SelfHostCheck.checkModule(src, toks, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, mut rep)
}

/// Exported pure-`al` C-ABI RUP-certified verifier entrypoint (`al3 verify`, SH18).
pub fun al1_verify_module(
    _ src: Span<u8>,
    _ toks: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    _ syms: Span<u64>,
    symbolCount: u32,
    moduleRoot: u32,
    mut rep: Span<u32>
) -> u32 {
    SelfHostCheck.verifyModule2(src, toks, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, mut rep)
}
